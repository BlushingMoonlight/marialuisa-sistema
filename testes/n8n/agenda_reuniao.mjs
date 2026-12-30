// Teste: o comando "mudar a agenda de reunião" (o 55, DEC-202). O pedido do Projeto fica só com os campos da ação, cada
// um com tamanho máximo; a regra é do banco (ml.mudar_agenda_reuniao); o 55 é o 12º comando, só pelo 18 (DEC-628).
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/agenda_reuniao.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { perigos } from '../../scripts/regras_n8n.mjs';
const w = JSON.parse(fs.readFileSync('n8n/55 - Secretária - Mudar a agenda de reunião.json', 'utf8'));
const no = nome => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }] });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const preparar = body => JSON.parse(new Function('$input', no('Preparar o pedido').parameters.jsCode)(mk({ de: 'projeto', pedido: JSON.stringify(body) }))[0].json.pedido);

caso('o pedido fica só com os campos da ação', () => {
  assert.deepEqual(preparar({ acao: 'nao_posso', dia: '2026-12-10', inicio: '00:00', fim: '12:00', outro: 'x' }),
    { acao: 'nao_posso', dia: '2026-12-10', inicio: '00:00', fim: '12:00' });
  assert.deepEqual(preparar({ acao: 'nao_posso', dia: '2026-12-10' }), { acao: 'nao_posso', dia: '2026-12-10' });
  assert.deepEqual(preparar({ acao: 'faixa', faixas: [{ dia: 1, inicio: '09:00', fim: '11:00', extra: 1 }], duracao_min: 45 }),
    { acao: 'faixa', faixas: [{ dia: '1', inicio: '09:00', fim: '11:00' }], duracao_min: '45' });
  assert.equal(preparar({ acao: 'faixa', faixas: Array(40).fill({ dia: 1, inicio: '09:00', fim: '10:00' }) }).faixas.length, 21);
  assert.deepEqual(preparar({ acao: 'tirar_excecao', excecao_id: 7 }), { acao: 'tirar_excecao', excecao_id: '7' });
  assert.deepEqual(preparar({ acao: 'x'.repeat(50), missao_id: 3 }), { acao: 'x'.repeat(20) });
  assert.deepEqual(preparar(null), { acao: '' });
});
caso('a regra é do banco, e o 55 só chama a ml.mudar_agenda_reuniao', () => {
  assert.equal(no('Mudar a agenda').parameters.query, 'SELECT ml.mudar_agenda_reuniao(NULLIF($1::text, \'\')::jsonb) AS r;');
  assert.deepEqual(no('Mudar a agenda').credentials, { postgres: { id: 'WBPjA2uUcyoa1Lpm', name: 'Banco da Maria Luísa' } });
  assert.deepEqual(w.nodes.map(x => x.type).sort(), ['n8n-nodes-base.code', 'n8n-nodes-base.code', 'n8n-nodes-base.executeWorkflowTrigger', 'n8n-nodes-base.postgres', 'n8n-nodes-base.postgres', 'n8n-nodes-base.stickyNote']);
});
caso('o 55, o 12º comando, só pelo conector do 18 (trava 15)', () => {
  assert.equal(w.settings.availableInMCP, false);
  assert.deepEqual(perigos(w).filter(p => /Available in MCP/.test(p)), []);
  assert.ok(perigos({ ...w, settings: { ...w.settings, availableInMCP: true } }).some(p => /Available in MCP/.test(p)));
  assert.equal(w.settings.saveDataSuccessExecution, 'none'); assert.equal(w.settings.saveDataErrorExecution, 'none');
});
console.log(`A agenda de reunião: ${n} casos certos.`);
