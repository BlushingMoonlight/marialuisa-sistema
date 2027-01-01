// Teste: a conversa com as mensagens temporárias ligadas (DEC-647, trava 1). A Evolution 2.3.8 entrega o que chega nela dentro de um
// "ephemeralMessage", e o 20 jogava fora sem avisar ninguém, também o "pare". Dados inventados.
// A foto e o áudio dela chegam sem o arquivo, e o 20 o pede à Evolution pelo 25 (DEC-650).
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/mensagem_temporaria.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const w = JSON.parse(fs.readFileSync('n8n/20 - Conversas - Receber mensagem.json', 'utf8'));
const js = w.nodes.find(x => x.name === 'Ler a mensagem').parameters.jsCode;
const ler = (message, key = {}) => new Function('$input', '$env', 'require', js)({ first: () => ({ json: { body: { event: 'messages.upsert', instance: 'maria-luisa',
  data: { key: { remoteJid: '5500900000000' + '@' + 's.whatsapp.net', fromMe: false, id: 'ABC1', ...key }, pushName: 'Pessoa Inventada', messageTimestamp: Math.floor(Date.now() / 1000), message } } } }) }, {}, () => ({}))[0]?.json;
const temporaria = m => ({ ephemeralMessage: { message: m } });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

caso('o texto da conversa temporária chega igual ao da comum', () => {
  for (const m of [{ conversation: 'pare' }, { extendedTextMessage: { text: 'pare' } }]) {
    assert.ok(ler(temporaria(m)), 'a mensagem temporária foi jogada fora');
    assert.deepEqual(ler(temporaria(m)), ler(m));
  }
  assert.equal(ler(temporaria({ conversation: 'pare' })).texto, 'pare');
});
caso('a foto, o áudio e o documento também, com a legenda', () => {
  const foto = ler(temporaria({ imageMessage: { caption: 'não quero mais mensagens', mimetype: 'image/jpeg' } }));
  assert.deepEqual([foto.tipo, foto.texto, foto.base64], ['foto', 'não quero mais mensagens', '']);
  const audio = ler({ ...temporaria({ audioMessage: { seconds: 7, mimetype: 'audio/ogg' } }), base64: 'T2dn' });
  assert.deepEqual([audio.tipo, audio.segundos, audio.base64], ['audio', 7, 'T2dn']);
  assert.equal(ler(temporaria({ documentWithCaptionMessage: { message: { documentMessage: { caption: 'o catálogo' } } } })).texto, 'o catálogo');
});
caso('a encaminhada continua marcada, e não vira ordem nem combinado (trava 23)', () => {
  const m = temporaria({ extendedTextMessage: { text: 'pode', contextInfo: { isForwarded: true } } });
  assert.equal(ler(m).encaminhado, true);
  assert.equal(ler(m, { fromMe: true }), undefined);
});
caso('o que já ficava fora continua fora', () => {
  assert.equal(ler(temporaria({ stickerMessage: {} })), undefined);
  assert.equal(ler({ ephemeralMessage: {} }), undefined);
});

caso('o caractere invisível sai do texto e do nome, e a mensagem só com ele fica fora (DEC-665)', () => {
  assert.equal(ler({ conversation: 'qu\u200Bero o pre\u{E0061}\u{E0062}ço\u202E' }).texto, 'quero o preço');
  assert.equal(ler({ conversation: '\u200B\u2060' }), undefined);
});

// ---------- O arquivo da foto e do áudio (DEC-650) ----------
const no = (wf, nome) => { const x = wf.nodes.find(y => y.name === nome); assert.ok(x, 'falta o nó ' + nome); return x; };
const conta = (expr, $json) => new Function('$json', 'return (' + expr.replace(/^=\{\{|\}\}$/g, '') + ')')($json);
const corpo = (message, key = {}) => ({ body: { event: 'messages.upsert', instance: 'maria-luisa',
  data: { key: { remoteJid: '5500900000000' + '@' + 's.whatsapp.net', fromMe: false, id: 'ABC1', addressingMode: 'pn', ...key }, pushName: 'Pessoa Inventada', messageTimestamp: Math.floor(Date.now() / 1000), message } } });
const falta = c => conta(no(w, 'Falta o arquivo?').parameters.conditions.conditions[0].leftValue, c);
const juntar = (c, r) => new Function('$', '$input', no(w, 'Juntar o arquivo').parameters.jsCode)(() => ({ first: () => ({ json: c }) }), { first: () => ({ json: r }) })[0].json;
const lerCorpo = c => new Function('$input', js)({ first: () => ({ json: c }) })[0].json;
const foto = { imageMessage: { caption: 'olha', mimetype: 'image/jpeg', mediaKey: { 0: 1, 1: 2 } } };
const audio = { audioMessage: { seconds: 7, mimetype: 'audio/ogg', mediaKey: { 0: 1, 1: 2 } } };
caso('só a foto e o áudio da conversa temporária, sem o arquivo, são pedidos à Evolution', () => {
  for (const m of [foto, audio]) assert.equal(falta(corpo(temporaria(m))), true);
  assert.equal(falta(corpo({ ...temporaria(foto), base64: 'T2dn' })), false, 'já veio com o arquivo');
  for (const m of [foto, audio, { conversation: 'oi' }, temporaria({ conversation: 'oi' }), temporaria({ videoMessage: {} }), {}]) assert.equal(falta(corpo(m)), false);
  assert.equal(falta(corpo(temporaria(foto), { fromMe: true })), false, 'a mandada do aparelho dela');
  for (const c of [{}, { body: {} }, { body: { event: 'outro' } }, { body: { ...corpo(temporaria(foto)).body, instance: 'outra' } }]) assert.equal(falta(c), false);
});
caso('o pedido leva a mensagem inteira (a Evolution não guarda nenhuma) e sai pela rota da instância', () => {
  const c = corpo(temporaria(foto)), v = no(w, 'Buscar o arquivo (25)').parameters.workflowInputs.value;
  const mandado = conta(v.corpo, c);
  assert.deepEqual(JSON.parse(mandado), { message: { key: c.body.data.key, message: c.body.data.message } });
  const w25 = JSON.parse(fs.readFileSync('n8n/25 - Conversas - Falar com a Evolution.json', 'utf8'));
  const r = new Function('$', no(w25, 'Montar a chamada').parameters.jsCode)(() => ({ first: () => ({ json: { acao: conta(v.acao, c), lado: 'ativa', corpo: mandado } }) }))[0].json;
  assert.deepEqual([r.metodo, r.caminho, r.corpo], ['POST', 'chat/getBase64FromMediaMessage/maria-luisa', mandado]);
});
caso('com o arquivo, a foto e o áudio da temporária ficam iguais aos da comum', () => {
  for (const m of [foto, audio]) {
    const c = corpo(temporaria(m)), igual = lerCorpo(corpo({ ...m, base64: 'T2dn' }));
    assert.equal(igual.base64, 'T2dn');
    assert.deepEqual(lerCorpo(juntar(c, { mediaType: 'imageMessage', base64: 'T2dn', buffer: null })), igual);
    assert.equal(c.body.data.message.base64, undefined, 'mexeu no que chegou');
  }
});
caso('se a Evolution não achar o arquivo, a mensagem segue como veio, com a legenda', () => {
  for (const r of [{ evolucao_falhou: true, error: {} }, {}, { base64: '' }, { error: 'x' }]) {
    const l = lerCorpo(juntar(corpo(temporaria(foto)), r));
    assert.deepEqual([l.tipo, l.texto, l.base64], ['foto', 'olha', '']);
  }
});
caso('o caminho: tudo passa pela pergunta, e os dois lados chegam ao "Ler a mensagem"', () => {
  const vai = (de, s = 0) => w.connections[de].main[s].map(x => x.node);
  assert.deepEqual(vai('Receber da Evolution'), ['Falta o arquivo?']);
  assert.deepEqual([vai('Falta o arquivo?'), vai('Falta o arquivo?', 1)], [['Buscar o arquivo (25)'], ['Ler a mensagem']]);
  assert.deepEqual([vai('Buscar o arquivo (25)'), vai('Juntar o arquivo')], [['Juntar o arquivo'], ['Ler a mensagem']]);
  const b = no(w, 'Buscar o arquivo (25)');
  assert.deepEqual([b.onError, b.alwaysOutputData, b.parameters.options.waitForSubWorkflow], ['continueRegularOutput', true, true], 'a falha da busca não pode parar a mensagem');
});
console.log(`${n} casos passaram.`);
