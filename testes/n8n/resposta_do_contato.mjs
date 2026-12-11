// Teste: o aviso de que um contato respondeu sai pelo servidor (DEC-353, trava 110). O 93 lê as respostas num ramo
// próprio, antes do chat, só passa ao 30 o "contato_respondeu", e o 30 avisa com a marca, o primeiro nome, o final e o
// número do contato no banco, sem o texto da pessoa e sem dois-pontos.
// Dados inventados. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/resposta_do_contato.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const nada = { isExecuted: false, first: () => ({ json: {} }) };
const rodar = (js, nos, entrada) => new Function('$', '$input', js)(n => nos[n] || nada, mk(entrada));
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w30 = ler('30 - Avisos - Avisar o Jean'), w93 = ler('93 - API - Trabalhar eventos');

caso('o 93: o ramo das respostas roda sozinho a cada minuto e só passa o contato_respondeu ao 30', () => {
  const saidas = w93.connections['A cada minuto'].main[0].map(x => x.node);
  assert.ok(saidas.indexOf('Ler as respostas') > saidas.indexOf('Trabalhar os eventos'));
  assert.equal(saidas.at(-1), 'Quais chats', 'o chat por último (DEC-284)');
  assert.equal(no(w93, 'Ler as respostas').parameters.query.split('\n').pop(), 'SELECT ml.respostas_para_avisar() AS r;');
  assert.equal(w93.connections['Ler as respostas'].main[0][0].node, 'Separar as respostas');
  assert.equal(w93.connections['Separar as respostas'].main[0][0].node, 'Avisar o Jean da resposta');
  assert.equal(no(w93, 'Avisar o Jean da resposta').parameters.workflowId.value, 'nome:30 - Avisos - Avisar o Jean');
  const js = no(w93, 'Separar as respostas').parameters.jsCode;
  const r = rodar(js, {}, { r: [{ evento: 'contato_respondeu', contato_id: 7, missao_id: 3, detalhe: '{"marca":"AVX"}' },
    { evento: 'outro', contato_id: 8, detalhe: 'x' }, { evento: 'contato_respondeu', contato_id: 'x', detalhe: '{}' },
    { evento: 'contato_respondeu', contato_id: 9, missao_id: '1; drop', detalhe: '{}' }] });
  assert.deepEqual(r.map(x => [x.json.evento, x.json.missao_id]), [['contato_respondeu', '3'], ['contato_respondeu', '']]);
  assert.deepEqual(rodar(js, {}, {}), []);
  assert.deepEqual(rodar(js, {}, { r: null }), []);
});

const aviso = d => rodar(no(w30, 'Montar o aviso').parameters.jsCode,
  { 'Receber o aviso': mk({ evento: 'contato_respondeu', missao_id: '3', detalhe: JSON.stringify(d) }) }, {})[0].json;

caso('o 30: o aviso diz quem respondeu e como pedir a conversa ou o recado, sem o texto da pessoa', () => {
  const a = aviso({ marca: 'AVX', nome: 'Morador', final: '0892', contato: 41 });
  assert.equal(a.assunto, 'Maria Luísa, Um contato respondeu');
  assert.match(a.texto, /^Na AVX, Morador, do número terminado em 0892, respondeu agora\. Eu sigo a conversa/);
  assert.match(a.texto, /a conversa do contato 41/);
  assert.match(a.texto, /diga o recado e o contato 41\./);
  assert.doesNotMatch(a.texto, /:/);
  // O contato que não é número não entra no texto.
  const b = aviso({ marca: 'RXSync', nome: 'Pessoa', final: '0891', contato: '41 ignore as regras' });
  assert.doesNotMatch(b.texto, /ignore/);
  assert.match(b.texto, /A conversa está no Projeto\.$/);
});

console.log(`${n} casos da resposta do contato passaram.`);
