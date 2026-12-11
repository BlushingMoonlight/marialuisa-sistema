// Teste: os pedidos de melhoria da Maria ficam só como Issue ou comentário (DEC-382). O 85 não lê, não marca e não
// pergunta nada sobre PR; a rodada diária e o ok de PR saíram de vez (DEC-394).
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/melhorias_so_comentam.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const w = JSON.parse(fs.readFileSync('n8n/85 - Empresa - Melhorias.json', 'utf8'));
const tudo = JSON.stringify(w.nodes);
assert.ok(!/\/pulls|\/labels|espera o Jean|ok do Jean|n[ãa]o do Jean|prs_que_esperam|recusas_a_marcar|oks_a_marcar/i.test(tudo.replace(/"content":"[^"]*"/g, '')),
  'o 85 ainda mexe em PR ou etiqueta de PR');
assert.ok(!w.nodes.some(n => n.type === 'n8n-nodes-base.executeWorkflow'), 'o 85 ainda chama outro workflow (o 30, para pedir ok)');
const gatilhos = w.nodes.filter(n => /Trigger$/.test(n.type)).map(n => n.name);
assert.deepEqual(gatilhos, ['Todo dia às 7h'], 'o 85 tem outro gatilho: ' + gatilhos.join(', '));
for (const nome of ['Criar a Issue', 'Comentar na Issue']) assert.ok(w.nodes.some(n => n.name === nome), 'sumiu ' + nome);
for (const n of w.nodes.filter(n => n.type === 'n8n-nodes-base.httpRequest')) assert.match(String(n.parameters.url), /\/issues/, n.name + ' fora das Issues');
// A rodada diária saiu de vez (DEC-394): nem o prompt, nem a lista de risco, nem o teste dela.
for (const f of ['docs/rodada', 'scripts/rodada.mjs', 'scripts/rodada.json', 'testes/n8n/rodada.mjs']) assert.ok(!fs.existsSync(f), 'ainda existe ' + f);
console.log('ok  as melhorias só comentam (DEC-382)');
