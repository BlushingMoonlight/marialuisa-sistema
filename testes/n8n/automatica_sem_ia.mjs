// Teste: a resposta automática da empresa não chama a IA (DEC-500, trava 129). O 21 confere antes do pedido à IA
// ("Pular a IA?", a ml.calar_antes_da_ia); calada, vai direto ao "Anotar que rodou bem", sem o 06, sem gravar e sem
// avisar; senão, segue ao "Montar o pedido" como antes, e o "É resposta automática?", depois da IA, continua.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/automatica_sem_ia.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const w = JSON.parse(fs.readFileSync('n8n/21 - Conversas - Responder.json', 'utf8'));
const no = nome => w.nodes.find(x => x.name === nome);
const liga = nome => (w.connections[nome] || { main: [] }).main.map(s => (s || []).map(c => c.node));
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const mk = (o, rodou = true) => ({ first: () => ({ json: o }), isExecuted: rodou });

caso('o "Pular a IA?" fica entre as fotos e o pedido, e o "sim" não chama a IA', () => {
  assert.deepEqual(liga('Ler as fotos'), [['Pular a IA?']]);
  assert.deepEqual(liga('Pular a IA?'), [['Calar antes da IA?']]);
  assert.deepEqual(liga('Calar antes da IA?'), [['Anotar que rodou bem'], ['Montar o pedido']]);
  assert.deepEqual(liga('Montar o pedido'), [['Perguntar à IA (06)']]);
  // A conferência depois da IA continua (o sinal de pessoa da IA, DEC-481).
  assert.deepEqual(liga('A IA respondeu?')[0], ['É resposta automática?']);
  const cond = no('Calar antes da IA?').parameters.conditions.conditions[0].leftValue.replace(/^=\{\{|\}\}$/g, '');
  const f = new Function('$json', 'return ' + cond);
  assert.equal(f({ a: { calar: true, tipo: 'saudacao' } }), true);
  assert.equal(f({ a: { calar: false } }), false);
  assert.equal(f({}), false);
  // Os dois nós contam no sinal de sucesso (DEC-412).
  const q = no('Anotar que rodou bem').parameters.options.queryReplacement;
  assert.ok(q.includes('"Pular a IA?"') && q.includes('"Calar antes da IA?"'));
});

caso('a consulta usa o NULLIF e a mensagem só no modo de responder', () => {
  const p = no('Pular a IA?');
  assert.equal(p.credentials.postgres.name, 'Banco da Maria Luísa');
  assert.match(p.parameters.query, /SELECT ml\.calar_antes_da_ia\(NULLIF\(\$1, ''\)::bigint, NULLIF\(\$2, ''\)::bigint\) AS a;/);
  const expr = p.parameters.options.queryReplacement.replace(/^=\{\{|\}\}$/g, '');
  const args = (pedido, certa) => new Function('$', 'return ' + expr)(nome =>
    nome === 'Ler o contexto' ? mk({ c: { contato_id: 7 } })
      : nome === 'Usar a mensagem certa' ? mk(certa || {}, !!certa) : mk(pedido));
  assert.deepEqual(args({ modo: 'nova', mensagem_id: 41 }), ['41', '7']);
  // Depois do silêncio, a mensagem mais nova (a mesma do "Montar o pedido").
  assert.deepEqual(args({ modo: 'nova', mensagem_id: 41 }, { modo: 'nova', mensagem_id: 42 }), ['42', '7']);
  for (const modo of ['lembrar', 'retorno', 'retomada']) assert.deepEqual(args({ modo, mensagem_id: 41 }), ['', '7']);
});

console.log(`${n} casos passaram.`);
