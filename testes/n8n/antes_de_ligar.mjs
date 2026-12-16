// Teste: os ajustes antes de a primeira marca ligar no aviso do lead novo (DEC-285, trava 91 e 75). O 30 monta o resumo
// do teto (mais N leads da marca nesta hora, por entrada, quantos ela chama) e, quando a vez da entrada já está aberta
// para a mesma pessoa, diz no próprio aviso do lead quando e quantas vezes ela escreve; sem dois-pontos nem texto de
// terceiro solto. O 93 não muda: o resumo vai como um "lead_novo" com o número do primeiro lead do grupo.
// Dados inventados. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/antes_de_ligar.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const nada = { isExecuted: false, first: () => ({ json: {} }) };
const rodar = (js, nos, entrada) => new Function('$', '$input', js)(n => nos[n] || nada, mk(entrada));
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w30 = ler('30 - Avisos - Avisar o Jean'), w93 = ler('93 - API - Trabalhar eventos');
const aviso = d => rodar(no(w30, 'Montar o aviso').parameters.jsCode,
  { 'Receber o aviso': mk({ evento: 'lead_novo', missao_id: '', detalhe: JSON.stringify(d) }) }, {})[0].json;

caso('o 93: o resumo passa como um lead_novo com o número do primeiro lead', () => {
  const r = rodar(no(w93, 'Separar os leads').parameters.jsCode, {}, { l: [{ evento: 'lead_novo', lead_id: 31,
    detalhe: JSON.stringify({ resumo: true, marca: 'RXSync', n: 4, chama: 1, entradas: { formulario: 3, cadastro: 1 } }) }] });
  assert.deepEqual(r.map(x => [x.json.evento, x.json.lead_id]), [['lead_novo', '31']]);
});

caso('o 30: o resumo do teto diz quantos, por onde e quantos ela chama', () => {
  const a = aviso({ resumo: true, marca: 'RXSync', n: 12, chama: 4, entradas: { formulario: 8, cadastro: 4 } });
  assert.equal(a.assunto, 'Maria Luísa, Muitos leads da RXSync nesta hora');
  assert.match(a.texto, /^Passou de 10 leads da RXSync na última hora, e chegaram mais 12 \(4 pelo cadastro e 8 pelo formulário\)\./);
  assert.match(a.texto, /Todos ficaram registrados, e eu chamo 4 deles/);
  assert.match(a.texto, /Os próximos desta hora vêm juntos noutro resumo/);
  assert.doesNotMatch(a.texto, /:/);
  const b = aviso({ resumo: true, marca: 'AVX', n: 1, chama: 0, entradas: { formulario: 1, 'x"\n': 9 } });
  assert.match(b.texto, /mais 1 \(1 pelo formulário\)\. Não te aviso um por um/);
  assert.doesNotMatch(b.texto, /eu chamo|\n/);
});

caso('o 30: com a vez aberta, o aviso do lead diz quando e quantas vezes', () => {
  const base = { marca: 'RXSync', entrada: 'demonstracao', nome: 'Pessoa', final: '0891', ela_chama: true };
  const a = aviso({ ...base, vez: { gatilho: 'formulario.enviado', vezes: 3, espera: false } });
  assert.match(a.texto, /pediu uma demonstração no site agora\. Chamo já, na próxima meia hora, na janela, como o site promete, e retomo uma vez, se a pessoa não responder/);
  assert.match(a.texto, /Para eu não chamar mais quem pede a demonstração, me diga desliga a demonstração do RXSync\.$/);
  assert.doesNotMatch(a.texto, /Eu já vou falar/);
  const b = aviso({ ...base, entrada: 'cadastro', vez: { gatilho: 'ficha.iniciada', vezes: 1 } });
  assert.match(b.texto, /Não mando nada agora, deixo terminar\. Se o cadastro não terminar, chamo meia hora depois, na janela, para ajudar com o que faltou, e, se a pessoa não responder, mais uma vez 24 horas depois\./);
  const c = aviso({ ...base, vez: { gatilho: 'mini_teste.concluido', vezes: 1, espera: true } });
  assert.match(c.texto, /O número já conversa comigo noutro assunto, e eu espero essa conversa acabar para chamar\.$/);
  const d = aviso({ marca: 'AVX', entrada: 'formulario', nome: 'Morador', final: '0892', ela_chama: true,
    vez: { gatilho: 'formulario.enviado', vezes: 1, cidade: 'Cidade Inventada\n{{x}}' } });
  assert.match(d.texto, /A pessoa é de Cidade Inventada x\. Chamo no tom de concierge na próxima meia hora, na janela, com até 3 perguntas/);
  assert.match(d.texto, /Para eu não chamar mais quem manda a ficha, me diga desliga a ficha da AVX\.$/);
  for (const t of [a.texto, b.texto, c.texto, d.texto]) assert.doesNotMatch(t, /:|\n|\{\{/);
  // O último recurso usa as vezes que vieram, não 3 fixo.
  assert.match(aviso({ ...base, marca: 'Outra', vez: { gatilho: 'outro', vezes: 1 } }).texto, /Vou falar com a pessoa na janela, uma vez\.$/);
  // A marca sem a retomada ligada não leva o comando de desligar (DEC-445).
  assert.match(aviso({ ...base, marca: 'Outra', vez: { gatilho: 'outro', vezes: 3 } }).texto, /na janela, até 3 vezes em 5 dias/);
  // A resposta e uma retomada (DEC-364): 2 vezes diz "e retomo uma vez", não "uma vez" (DEC-432).
  assert.match(aviso({ ...base, marca: 'Outra', vez: { gatilho: 'outro', vezes: 2 } }).texto, /Vou falar com a pessoa na janela, e retomo uma vez, se a pessoa não responder\.$/);
  assert.match(aviso({ ...base, marca: 'RXSync', vez: { gatilho: 'formulario.enviado', vezes: 2 } }).texto, /como o site promete, e retomo uma vez, se a pessoa não responder\./);
  // Sem a vez, o aviso de antes.
  assert.match(aviso(base).texto, /Já vou falar com a pessoa e te conto o que disser\./);
});

console.log(`${n} casos dos ajustes antes de ligar passaram.`);
