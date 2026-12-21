// Teste: a resposta automática da empresa continua passando pela IA (DEC-500, trava 129). O corte antes da IA (o
// "Pular a IA?", a ml.calar_antes_da_ia) saiu do PR #317: o padrão do boas-vindas engolia até 4 palavras da pessoa
// ("Bem-vindo ao consultório, já temos sistema.") e calava gente de verdade como robô. O 21 vai das fotos ao pedido, a
// IA é chamada como antes, e o "É resposta automática?", depois dela, confere com o sinal de pessoa da IA (DEC-481).
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/automatica_sem_ia.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const w = JSON.parse(fs.readFileSync('n8n/21 - Conversas - Responder.json', 'utf8'));
const liga = nome => (w.connections[nome] || { main: [] }).main.map(s => (s || []).map(c => c.node));
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

caso('o 21 não tem corte antes da IA: das fotos ao pedido, e do pedido à IA', () => {
  for (const nome of ['Pular a IA?', 'Calar antes da IA?']) assert.ok(!w.nodes.some(x => x.name === nome), 'voltou o nó ' + nome);
  assert.ok(!JSON.stringify(w).includes('calar_antes_da_ia'), 'o 21 chama a ml.calar_antes_da_ia');
  assert.deepEqual(liga('Ler as fotos'), [['Montar o pedido']]);
  assert.deepEqual(liga('Montar o pedido'), [['Perguntar à IA (06)']]);
  // A conferência depois da IA continua (o sinal de pessoa da IA, DEC-481).
  assert.deepEqual(liga('A IA respondeu?')[0], ['É resposta automática?']);
});

caso('nenhum SQL cria a ml.calar_antes_da_ia', () => {
  for (const f of fs.readdirSync('sql').filter(f => /^\d{3}_.*\.sql$/.test(f)))
    assert.ok(!/FUNCTION\s+ml\.calar_antes_da_ia/.test(fs.readFileSync('sql/' + f, 'utf8')), 'sql/' + f);
});

caso('o nome do lugar no boas-vindas para na primeira pontuação, e o emoji é sobra (trava 129)', () => {
  const sql = fs.readFileSync('sql/251_automatica_sem_ia.sql', 'utf8');
  assert.ok(!sql.includes('(\\S+ ?){1,4}'), 'o \\S+ voltou ao nome do lugar');
  assert.equal((sql.match(/\(\[\^\[:space:\]\[:punct:\]\]\+ \?\)\{1,4\}\(\?=\[\.!,;:\]\)/g) || []).length, 4);
  const so = sql.slice(sql.indexOf('CREATE OR REPLACE FUNCTION ml.so_texto_pronto'));
  assert.ok(!so.slice(0, so.indexOf('$fn$;', so.indexOf('$fn$') + 4)).includes("'[^[:alnum:]]'"), 'a sobra final tira o emoji');
  // Os casos da revisão estão no teste do banco.
  const teste = fs.readFileSync('testes/banco/251_automatica_sem_ia.sql', 'utf8');
  for (const t of ['Bem-vindo à Clínica Sorriso, não precisamos.', 'Bem-vindo ao consultório, já temos sistema.',
    'Obrigado por entrar em contato com a Clínica, dispensamos.', 'Olá! Seja bem-vindo à Clínica Exemplo. Já temos.',
    'Fora do horário de atendimento 👎', 'Fora do horário de atendimento. Segunda às 10h.'])
    assert.ok(teste.includes(`'${t}'`), 'falta no teste do banco: ' + t);
});

console.log(`${n} casos passaram.`);
