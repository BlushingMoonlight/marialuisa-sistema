// Teste: a cópia diária e as publicações que não ficaram verdes (DEC-250, seção 13.2 do plano
// docs/planos/maria-funcionaria.md). A cancelada ou falha com uma verde depois não para a cópia, menos a que arquivou um
// workflow ou trocou um caminho no próprio push; a que não terminou para sempre. Execuções inventadas, sem rede.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/copia.mjs
import assert from 'node:assert/strict';
import { aConferir, mexeuNoQueSoElaFaz, tirouChave, travas, cobertasPorVerde } from '../../scripts/conferir_publicacao.mjs';

let n = 0;
const caso = async (nome, f) => { await f(); n++; console.log('✅ ' + nome); };
const ex = (id, min, conclusion, extra = {}) => ({ id, created_at: new Date(Date.UTC(2026, 11, 4, 12, min)).toISOString(),
  status: 'completed', conclusion, event: 'push', head_sha: 'c' + id, display_title: 'Merge ' + id, html_url: 'u' + id, ...extra });
const DESDE = new Date(Date.UTC(2026, 11, 4, 11, 0)).toISOString();
const semNada = async () => [{ filename: 'sql/070_x.sql', status: 'added', additions: 10 },
  { filename: 'n8n/21 - Teste - Responder.json', status: 'modified', additions: 1, deletions: 1,
    patch: '@@ -10 +10 @@\n-        "query": "SELECT 1",\n+        "query": "SELECT 2",' }];
const ids = l => l.map(r => r.id).sort();
// A última publicação antes da cópia: a base do diff da primeira depois dela.
const ANTES = { ...ex(0, 0, 'success'), created_at: new Date(Date.UTC(2026, 11, 4, 10, 30)).toISOString() };

await caso('as canceladas dos Merges encadeados não param a cópia quando a última ficou verde (o caso de 04/12)', async () => {
  const l = [ANTES, ex(1, 1, 'cancelled'), ex(2, 2, 'cancelled'), ex(3, 3, 'failure'), ex(4, 4, 'success')];
  const cob = await cobertasPorVerde(l, DESDE, semNada);
  assert.deepEqual([...cob].sort(), [1, 2, 3]);
  assert.deepEqual(travas(l, DESDE, cob), []);
});
await caso('sem uma verde depois, a cancelada e a falha param a cópia, como antes', async () => {
  const l = [ex(1, 1, 'success'), ex(2, 2, 'cancelled'), ex(3, 3, 'failure')];
  const cob = await cobertasPorVerde(l, DESDE, semNada);
  assert.equal(cob.size, 0);
  assert.deepEqual(ids(travas(l, DESDE, cob)), [2, 3]);
});
await caso('a que ainda não terminou para a cópia, mesmo com uma verde depois', async () => {
  const l = [ex(1, 1, null, { status: 'in_progress' }), ex(2, 2, 'success')];
  assert.deepEqual(aConferir(l, DESDE), []);
  assert.deepEqual(ids(travas(l, DESDE, await cobertasPorVerde(l, DESDE, semNada))), [1]);
});
await caso('a cancelada cujo push apagou um workflow de n8n/ continua parando a cópia', async () => {
  const l = [ex(1, 1, 'success'), ex(2, 2, 'cancelled'), ex(3, 3, 'success')];
  const pedidos = [];
  const comparar = async (base, head) => { pedidos.push(base + '...' + head);
    return head === 'c2' ? [{ filename: 'n8n/42 - Teste - Saiu.json', status: 'removed', additions: 0 }] : []; };
  const cob = await cobertasPorVerde(l, DESDE, comparar);
  assert.deepEqual(pedidos, ['c1...c2'], 'o diff é do commit da execução anterior até o da cancelada');
  assert.deepEqual(ids(travas(l, DESDE, cob)), [2]);
});
await caso('a cancelada que acrescentou linha ao trocar-caminho continua parando; a que só tirou linha não', () => {
  assert.equal(mexeuNoQueSoElaFaz([{ filename: 'n8n/trocar-caminho.txt', status: 'modified', additions: 1, deletions: 0 }]), true);
  assert.equal(mexeuNoQueSoElaFaz([{ filename: 'n8n/trocar-caminho.txt', status: 'modified', additions: 0, deletions: 2 }]), false);
  assert.equal(mexeuNoQueSoElaFaz([{ filename: 'n8n/42 - Teste - Mudou.json', status: 'modified', additions: 3 }]), false);
  assert.equal(mexeuNoQueSoElaFaz([{ filename: 'docs/x.json', status: 'removed' }]), false);
});
await caso('na dúvida conta: sem o commit de antes, o compare que falha e a lista cortada em 300', async () => {
  const l = [ex(2, 2, 'cancelled'), ex(3, 3, 'success')];
  assert.equal(aConferir(l, DESDE)[0].base, '');
  assert.deepEqual(ids(travas(l, DESDE, await cobertasPorVerde(l, DESDE, semNada))), [2]);
  const l2 = [ex(1, 1, 'success'), ex(2, 2, 'cancelled'), ex(3, 3, 'success')];
  assert.deepEqual(ids(travas(l2, DESDE, await cobertasPorVerde(l2, DESDE, async () => { throw new Error('HTTP 500'); }))), [2]);
  const muitos = Array.from({ length: 300 }, (_, i) => ({ filename: 'docs/a' + i + '.md', status: 'modified', additions: 1 }));
  assert.deepEqual(ids(travas(l2, DESDE, await cobertasPorVerde(l2, DESDE, async () => muitos))), [2]);
});
await caso('a cancelada que tirou uma chave de um workflow continua parando (a verde compara "cabe no n8n")', async () => {
  const tirou = { filename: 'n8n/21 - Teste - Responder.json', status: 'modified', additions: 1, deletions: 2,
    patch: '@@ -5,3 +5,2 @@\n         "parameters": {\n-          "options": {},\n-          "query": "SELECT 1"\n+          "query": "SELECT 1"' };
  assert.equal(tirouChave(tirou), true);
  assert.equal(mexeuNoQueSoElaFaz([tirou]), true);
  const config = { filename: 'n8n/21 - Teste - Responder.json', status: 'modified', additions: 0, deletions: 1,
    patch: '@@ -40 +39,0 @@\n-    "callerPolicy": "workflowsFromSameOwner",' };
  assert.equal(mexeuNoQueSoElaFaz([config]), true, 'a configuração tirada também');
  const mudou = { filename: 'n8n/21 - Teste - Responder.json', status: 'modified', additions: 1, deletions: 1,
    patch: '@@ -5 +5 @@\n-          "query": "SELECT 1"\n+          "query": "SELECT 2"' };
  assert.equal(mexeuNoQueSoElaFaz([mudou]), false, 'o valor mudado a verde vê');
  assert.equal(mexeuNoQueSoElaFaz([{ ...mudou, patch: undefined }]), true, 'sem o patch, conta');
  const l = [ANTES, ex(1, 1, 'cancelled'), ex(2, 2, 'success')];
  assert.deepEqual(ids(travas(l, DESDE, await cobertasPorVerde(l, DESDE, async () => [tirou]))), [1]);
});
await caso('o workflow renomeado também conta (a publicação arquiva o nome velho)', () => {
  assert.equal(mexeuNoQueSoElaFaz([{ filename: 'n8n/21 - Teste - Novo.json', previous_filename: 'n8n/21 - Teste - Velho.json', status: 'renamed', additions: 0 }]), true);
});
await caso('só a publicação que publicou cobre: a pulada (o commit [backup]) não', async () => {
  const l = [ANTES, ex(1, 1, 'cancelled'), ex(2, 2, 'skipped')];
  assert.deepEqual(aConferir(l, DESDE), []);
  assert.deepEqual(ids(travas(l, DESDE, await cobertasPorVerde(l, DESDE, semNada))), [1]);
});
await caso('o "Run workflow" cancelado é coberto sem conferir diff (não arquiva nem troca caminho)', async () => {
  const l = [ex(1, 1, 'success'), ex(2, 2, 'cancelled', { event: 'workflow_dispatch' }), ex(3, 3, 'success')];
  const cob = await cobertasPorVerde(l, DESDE, async () => { throw new Error('não devia chamar'); });
  assert.deepEqual([...cob], [2]);
});
await caso('a base é a execução por push anterior, mesmo que seja de antes da última cópia ou pulada', async () => {
  const antes = { ...ex(9, 0, 'skipped'), created_at: new Date(Date.UTC(2026, 11, 4, 10, 0)).toISOString() };
  const l = [ex(3, 3, 'success'), ex(2, 2, 'cancelled'), antes];
  assert.deepEqual(aConferir(l, DESDE), [{ id: 2, push: true, base: 'c9', head: 'c2' }]);
});
await caso('o que veio antes da última cópia não conta', async () => {
  const velho = { ...ex(1, 0, 'failure'), created_at: new Date(Date.UTC(2026, 11, 4, 10, 0)).toISOString() };
  assert.deepEqual(travas([velho], DESDE), []);
});
console.log(`A cópia e as publicações: ${n} casos certos.`);
