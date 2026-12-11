// Teste: os pedidos de melhoria da Maria ficam só como Issue ou comentário (DEC-382). O 85 não lê, não marca e não
// pergunta nada sobre PR; o verificar.mjs barra o ramo "rodada/"; o prompt da rodada só a faz parar.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/melhorias_so_comentam.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import { spawnSync } from 'node:child_process';
const w = JSON.parse(fs.readFileSync('n8n/85 - Empresa - Melhorias.json', 'utf8'));
const tudo = JSON.stringify(w.nodes);
assert.ok(!/\/pulls|\/labels|espera o Jean|ok do Jean|n[ãa]o do Jean|prs_que_esperam|recusas_a_marcar|oks_a_marcar/i.test(tudo.replace(/"content":"[^"]*"/g, '')),
  'o 85 ainda mexe em PR ou etiqueta de PR');
assert.ok(!w.nodes.some(n => n.type === 'n8n-nodes-base.executeWorkflow'), 'o 85 ainda chama outro workflow (o 30, para pedir ok)');
const gatilhos = w.nodes.filter(n => /Trigger$/.test(n.type)).map(n => n.name);
assert.deepEqual(gatilhos, ['Todo dia às 7h'], 'o 85 tem outro gatilho: ' + gatilhos.join(', '));
for (const nome of ['Criar a Issue', 'Comentar na Issue']) assert.ok(w.nodes.some(n => n.name === nome), 'sumiu ' + nome);
for (const n of w.nodes.filter(n => n.type === 'n8n-nodes-base.httpRequest')) assert.match(String(n.parameters.url), /\/issues/, n.name + ' fora das Issues');
// O verificar.mjs barra o ramo "rodada/".
const r = spawnSync('node', ['scripts/verificar.mjs'], { env: { ...process.env, PR_RAMO: 'rodada/inventado', PR_CORPO: 'Risco: baixo', BASE_SHA: '' }, encoding: 'utf8' });
assert.notEqual(r.status, 0, 'o verificar deixou passar o ramo rodada/');
assert.match(r.stdout + r.stderr, /a rodada diária saiu \(DEC-382\)/);
// O prompt da tarefa agendada só a faz parar.
const p = fs.readFileSync('docs/rodada/prompt.md', 'utf8');
const corpo = p.slice(p.indexOf('\n--- começo ---\n'), p.indexOf('\n--- fim ---\n'));
assert.match(corpo, /A rodada diária saiu \(DEC-382\)/); assert.match(corpo, /Não abra, não dê Merge/);
console.log('ok  as melhorias só comentam (DEC-382)');
