// A ordem da publicação (scripts/n8n_api.mjs, ordenarPorDependencias): quem é chamado vai antes de quem chama; o
// workflow de erro também, menos quando ele chama este, direto ou por uma corrente de chamadas. Em 05/12/2026 o
// "Publicar" parou com "dependência circular" no 01, no 25 e no 30: o 01 chama o 30, o 30 chama o 25, e o 25 tem o 01
// como workflow de erro. Este teste ordena TODOS os workflows da pasta n8n/ (o pior caso do "Publicar"), para a
// próxima corrente aparecer no PR, e não na publicação.
// Uso: node testes/n8n/ordem_publicacao.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { ordenarPorDependencias } from '../../scripts/n8n_api.mjs';

let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const wf = (name, chama = [], erro = null) => ({ w: {
  name, settings: erro ? { errorWorkflow: 'nome:' + erro } : {},
  nodes: chama.map((c, i) => ({ name: 'Chamar ' + i, type: 'n8n-nodes-base.executeWorkflow',
    parameters: { workflowId: { __rl: true, mode: 'list', value: 'nome:' + c } } })) } });
const ordem = itens => ordenarPorDependencias(itens).map(i => i.w.name);

caso('a corrente 01 → 30 → 25, com o 01 de workflow de erro do 25 e do 30, não é circular', () => {
  const o = ordem([wf('01', ['30']), wf('25', [], '01'), wf('30', ['25'], '01')]);
  assert.ok(o.indexOf('25') < o.indexOf('30') && o.indexOf('30') < o.indexOf('01'), o.join(', '));
});

caso('o workflow de erro que não chama este continua antes dele', () => {
  const o = ordem([wf('40', [], '01'), wf('01')]);
  assert.deepEqual(o, ['01', '40']);
});

caso('uma corrente só de chamadas continua circular', () => {
  assert.throws(() => ordem([wf('A', ['B']), wf('B', ['A'])]), /circular/);
});

caso('todos os workflows da pasta n8n/ se ordenam', () => {
  const itens = fs.readdirSync('n8n').filter(f => f.endsWith('.json')).map(f => ({ w: JSON.parse(fs.readFileSync('n8n/' + f, 'utf8')) }));
  const o = ordem(itens);
  assert.equal(o.length, itens.length);
  // A ordem que o passo 1 precisa: o 25 e o 30 antes do 01.
  const pos = p => o.findIndex(x => x.startsWith(p + ' '));
  assert.ok(pos('25') < pos('30') && pos('30') < pos('01'), 'a ordem do 25, do 30 e do 01');
});

console.log(`A ordem da publicação: ${n} casos certos.`);
