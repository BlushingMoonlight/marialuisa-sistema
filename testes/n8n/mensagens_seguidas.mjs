// Teste: as mensagens seguidas viram uma só (DEC-122). No 17, o pedaço de texto do Jean é guardado, espera o silêncio e
// só o último pedaço segue, com o texto de todos; encaminhado, áudio e foto seguem direto. No 21, a resposta a quem
// escreveu espera o silêncio antes de ler o contexto; o lembrete e os outros modos, não.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/mensagens_seguidas.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input) => new Function('$', '$input', js)($, $input);
// A condição de um IF de um item: avalia a expressão {{ }} com o $json dado.
const condicao = (n, json) => new Function('$json', 'return (' + n.parameters.conditions.conditions[0].leftValue.replace(/^=\{\{\s*|\s*\}\}$/g, '') + ');')(json);
const prox = (w, nome, saida = 0) => ((w.connections[nome] || {}).main || [])[saida]?.[0]?.node;
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)');
caso('o 17: o pedaço de texto espera o silêncio antes de virar ordem', () => {
  assert.equal(prox(w17, 'Receber a ordem'), 'Pedaço de texto?');
  assert.equal(prox(w17, 'Pedaço de texto?', 0), 'Guardar o pedaço');
  assert.equal(prox(w17, 'Guardar o pedaço'), 'Esperar o silêncio');
  const e = no(w17, 'Esperar o silêncio');
  assert.equal(e.type, 'n8n-nodes-base.wait'); assert.equal(e.parameters.unit, 'seconds');
  assert.ok(e.parameters.amount >= 8 && e.parameters.amount <= 10, 'o silêncio fica entre 8 e 10 segundos');
  assert.equal(prox(w17, 'Esperar o silêncio'), 'Juntar os pedaços');
  assert.match(no(w17, 'Juntar os pedaços').parameters.query, /ml\.juntar_pedacos/);
  assert.equal(prox(w17, 'Juntar os pedaços'), 'É o último pedaço?');
  assert.equal(prox(w17, 'É o último pedaço?', 0), 'Ler a ordem');
  assert.equal(prox(w17, 'É o último pedaço?', 1), undefined, 'o pedaço que não é o último segue');
});
caso('o 17: só o texto do Jean é juntado; o encaminhado, o áudio e a foto seguem direto', () => {
  const p = no(w17, 'Pedaço de texto?');
  assert.equal(condicao(p, { tipo: 'texto', encaminhado: 'false', texto: 'manda pro fornecedor' }), true);
  assert.equal(condicao(p, { tipo: 'texto', encaminhado: 'true', texto: 'manda pro fornecedor' }), false);
  assert.equal(condicao(p, { tipo: 'audio', encaminhado: 'false', texto: '' }), false);
  assert.equal(prox(w17, 'Pedaço de texto?', 1), 'Ler a ordem');
  const u = no(w17, 'É o último pedaço?');
  assert.equal(condicao(u, { j: { mais_nova: true } }), false);
  assert.equal(condicao(u, { j: { mais_nova: false, texto: null } }), false);
  assert.equal(condicao(u, { j: { mais_nova: false, texto: 'a\nb' } }), true);
});
caso('o 17: a ordem juntada é entendida inteira, e o "pode" sozinho continua sendo o "pode"', () => {
  const js = no(w17, 'Ler a ordem').parameters.jsCode;
  const r = rodar(js, () => null, mk({ j: { mais_nova: false, texto: 'manda pro fornecedor das camisetas\npergunta o prazo', pedacos: 2 } }))[0].json;
  assert.equal(r.acao, 'ia'); assert.equal(r.texto, 'manda pro fornecedor das camisetas\npergunta o prazo');
  assert.equal(rodar(js, () => null, mk({ j: { mais_nova: false, texto: 'pode', pedacos: 1 } }))[0].json.acao, 'confirmar');
  assert.equal(rodar(js, () => null, mk({ tipo: 'texto', encaminhado: 'true', texto: 'oi' }))[0].json.acao, 'responder');
  assert.equal(rodar(js, () => null, mk({ tipo: 'audio', encaminhado: 'false', texto: '' }))[0].json.acao, 'responder');
});

const w21 = ler('21 - Conversas - Responder');
caso('o 21: a resposta a quem escreveu espera o silêncio; os outros modos, não', () => {
  assert.equal(prox(w21, 'Receber o pedido'), 'Esperar o silêncio?');
  const p = no(w21, 'Esperar o silêncio?');
  assert.equal(condicao(p, { modo: 'responder' }), true);
  for (const m of ['lembrar', 'reescrever', 'retomar']) assert.equal(condicao(p, { modo: m }), false);
  assert.equal(prox(w21, 'Esperar o silêncio?', 0), 'Esperar o silêncio');
  assert.equal(prox(w21, 'Esperar o silêncio?', 1), 'Ler o contexto');
  const e = no(w21, 'Esperar o silêncio');
  assert.ok(e.parameters.amount >= 8 && e.parameters.amount <= 10 && e.parameters.unit === 'seconds');
  assert.equal(prox(w21, 'Esperar o silêncio'), 'Ler o contexto');
});
console.log(`Mensagens seguidas: ${n} casos certos.`);
