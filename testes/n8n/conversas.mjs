// Teste: a revisão ampla, as conversas (DEC-145). A IA que falha não perde a mensagem (o 21 guarda para depois, o 05
// retoma com a IA no ar); os avisos do 06 não derrubam a resposta; o áudio que não deu para ouvir não se perde.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/conversas.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
caso('o 21: a IA que falha vai para "Guardar para depois"', () => {
  const w = ler('21 - Conversas - Responder');
  assert.equal(no(w, 'Perguntar à IA (06)').onError, 'continueRegularOutput');
  assert.deepEqual(w.connections['Perguntar à IA (06)'].main[0], [{ node: 'A IA respondeu?', type: 'main', index: 0 }]);
  assert.deepEqual(w.connections['A IA respondeu?'].main[1], [{ node: 'Guardar para depois', type: 'main', index: 0 }]);
  assert.match(JSON.stringify(no(w, 'A IA respondeu?').parameters), /\$json\.ok === true/);
});
caso('o 05: com a IA no ar, retoma as que ficaram sem resposta (depois de ver a verba)', () => {
  const w = ler('05 - Sistema - Voltar à IA');
  assert.deepEqual(w.connections['Reserva ou parada?'].main[1], [{ node: 'Ver a verba', type: 'main', index: 0 }]);
  assert.deepEqual(w.connections['A verba está livre?'].main[0], [{ node: 'Ler as que ficaram sem resposta', type: 'main', index: 0 }]);
});
caso('o 06: os avisos não derrubam a resposta', () => {
  const w = ler('06 - Sistema - Perguntar à IA');
  const av = w.nodes.filter(x => x.name.startsWith('Avisar:'));
  assert.equal(av.length, 4); // a OpenAI assumiu, a IA parou, o Claude falhou e o teto de verba (DEC-225)
  for (const a of av) assert.equal(a.onError, 'continueRegularOutput', a.name);
});
caso('o 20: o áudio que não deu para ouvir vira um aviso à IA, sem cair', () => {
  const w = ler('20 - Conversas - Receber mensagem');
  assert.equal(no(w, 'Transcrever o áudio').onError, 'continueRegularOutput');
  const js = no(w, 'Juntar o texto').parameters.jsCode;
  const r = new Function('$', '$input', js)(() => ({ isExecuted: true, first: () => ({ json: { error: { message: 'fora' } } }) }), { first: () => ({ json: { uso: {} } }) })[0].json;
  assert.equal(r.texto, '[áudio que não deu para ouvir]'); assert.equal(r.numeros, '[]');
  assert.match(no(ler('21 - Conversas - Responder'), 'Montar o pedido').parameters.jsCode, /\[áudio que não deu para ouvir\]/);
});
caso('o 20: o áudio fora do limite não vai à OpenAI, e entra como o que não deu para ouvir (DEC-663)', () => {
  const w = ler('20 - Conversas - Receber mensagem');
  const liga = (de, s = 0) => (w.connections[de].main[s] || []).map(c => c.node);
  assert.deepEqual(liga('Transcrever?'), ['Conferir o limite do áudio']);
  assert.deepEqual(liga('Conferir o limite do áudio'), ['Áudio dentro do limite?']);
  assert.deepEqual([liga('Áudio dentro do limite?'), liga('Áudio dentro do limite?', 1)], [['Preparar o áudio'], ['Juntar o texto']]);
  assert.match(no(w, 'Conferir o limite do áudio').parameters.query, /ml\.pode_transcrever\(/);
  assert.ok(!no(w, 'Conferir o limite do áudio').onError, 'sem a conta, o áudio não pode seguir');
  const r = new Function('$', '$input', no(w, 'Juntar o texto').parameters.jsCode)(() => ({ isExecuted: false, first: () => { throw new Error('não rodou'); } }), {})[0].json;
  assert.equal(r.texto, '[áudio que não deu para ouvir]');
});
caso('o 20: a transcrição pede o gpt-transcribe com languages[], nunca com o language antigo (DEC-509)', () => {
  const t = no(ler('20 - Conversas - Receber mensagem'), 'Transcrever o áudio');
  assert.equal(t.parameters.url, 'https://api.openai.com/v1/audio/transcriptions');
  assert.equal(t.parameters.contentType, 'multipart-form-data');
  const c = t.parameters.bodyParameters.parameters.map(x => [x.name, x.value ?? x.inputDataFieldName]);
  assert.deepEqual(c, [['file', 'audio'], ['model', 'gpt-transcribe'], ['languages[]', 'pt']]);
});
caso('o 20: a transcrição soma os segundos e o custo no teto (DEC-239), antes de juntar o texto', () => {
  const w = ler('20 - Conversas - Receber mensagem');
  const liga = de => w.connections[de].main[0].map(c => c.node);
  assert.deepEqual(liga('Transcrever o áudio'), ['Somar o áudio no teto']);
  assert.deepEqual(liga('Somar o áudio no teto'), ['Juntar o texto']);
  const s = no(w, 'Somar o áudio no teto');
  assert.match(s.parameters.query, /ml\.registrar_transcricao\(/);
  assert.ok(!s.onError, 'a gravação no diário não pode seguir com o erro (trava 65)');
  // Só o erro da transcrição entra sem custo; o áudio mudo, que a OpenAI transcreveu vazio e cobrou, conta.
  const q = s.parameters.options.queryReplacement;
  assert.match(q, /\.error \? 'falhou' : 'ok'/);
  assert.doesNotMatch(q, /\.text/);
  // Os segundos: os do WhatsApp; sem eles, pelo tamanho do arquivo; fora do áudio, zero.
  const ler1 = msg => new Function('$input', no(w, 'Ler a mensagem').parameters.jsCode)({ first: () => ({ json: { body: {
    event: 'messages.upsert', instance: 'maria-luisa', data: { key: { remoteJid: ['55', '0000', '0000', '@s.what', 'sapp.net'].join('') }, message: msg } } } }) })[0].json;
  assert.equal(ler1({ audioMessage: { seconds: 42, mimetype: 'audio/ogg' }, base64: 'AAAA' }).segundos, 42);
  assert.equal(ler1({ audioMessage: { mimetype: 'audio/ogg' }, base64: 'A'.repeat(80000) }).segundos, 30);
  // O arquivo bem maior do que o tempo dito conta pelo tamanho (DEC-663).
  const gr = ler1({ audioMessage: { seconds: 1, mimetype: 'audio/ogg' }, base64: 'A'.repeat(1600000) });
  assert.deepEqual([gr.segundos, gr.bytes], [300, 1200000]);
  assert.equal(ler1({ conversation: 'oi' }).segundos, 0);
});
console.log(`Conversas: ${n} casos certos.`);
