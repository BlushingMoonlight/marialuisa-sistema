// Teste: a cópia diária e as publicações que não ficaram verdes (DEC-250, seção 13.2 do plano
// docs/planos/maria-funcionaria.md). A cancelada ou falha com uma verde depois não para a cópia, menos a que arquivou um
// workflow ou trocou um caminho no próprio push; a que não terminou para sempre. Execuções inventadas, sem rede.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/copia.mjs
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { aConferir, mexeuNoQueSoElaFaz, tirouDoWorkflow, travas, cobertasPorVerde, soFaltaTerminar, ultimaCopia, esperarPublicacoes, entrou, adiadaVermelha, PASSO_DE_COPIAR } from '../../scripts/conferir_publicacao.mjs';

let n = 0;
const caso = async (nome, f) => { await f(); n++; console.log('✅ ' + nome); };
const ex = (id, min, conclusion, extra = {}) => ({ id, created_at: new Date(Date.UTC(2026, 11, 4, 12, min)).toISOString(),
  status: 'completed', conclusion, event: 'push', head_sha: 'c' + id, display_title: 'Merge ' + id, html_url: 'u' + id, ...extra });
const DESDE = new Date(Date.UTC(2026, 11, 4, 11, 0)).toISOString();
// Um workflow inventado em duas versões; ler(caminho, ref) devolve a de cada commit.
const W = (params, settings = { executionOrder: 'v1' }, extra = []) => ({ name: '21 - Teste - Responder',
  nodes: [{ name: 'Ler', type: 'n8n-nodes-base.postgres', parameters: params }, ...extra], connections: {}, settings });
const MUDOU = { filename: 'n8n/21 - Teste - Responder.json', status: 'modified', additions: 1, deletions: 1 };
const comVersoes = (porRef) => async (caminho, ref) => (porRef[ref] === undefined ? null : porRef[ref]);
const semNada = async () => [{ filename: 'sql/070_x.sql', status: 'added', additions: 10 }, MUDOU];
const lerSoValor = async (c, ref) => W({ query: ref === 'c0' ? 'SELECT 1' : 'SELECT 2', options: {} });
const ids = l => l.map(r => r.id).sort();
// A última publicação antes da cópia: a base do diff da primeira depois dela.
const ANTES = { ...ex(0, 0, 'success'), created_at: new Date(Date.UTC(2026, 11, 4, 10, 30)).toISOString() };

await caso('as canceladas dos Merges encadeados não param a cópia quando a última ficou verde (o caso de 04/12)', async () => {
  const l = [ANTES, ex(1, 1, 'cancelled'), ex(2, 2, 'cancelled'), ex(3, 3, 'failure'), ex(4, 4, 'success')];
  const cob = await cobertasPorVerde(l, DESDE, semNada, lerSoValor);
  assert.deepEqual([...cob].sort(), [1, 2, 3]);
  assert.deepEqual(travas(l, DESDE, cob), []);
});
await caso('sem uma verde depois, a cancelada e a falha param a cópia, como antes', async () => {
  const l = [ex(1, 1, 'success'), ex(2, 2, 'cancelled'), ex(3, 3, 'failure')];
  const cob = await cobertasPorVerde(l, DESDE, semNada, lerSoValor);
  assert.equal(cob.size, 0);
  assert.deepEqual(ids(travas(l, DESDE, cob)), [2, 3]);
});
await caso('a que ainda não terminou para a cópia, mesmo com uma verde depois', async () => {
  const l = [ex(1, 1, null, { status: 'in_progress' }), ex(2, 2, 'success')];
  assert.deepEqual(aConferir(l, DESDE), []);
  assert.deepEqual(ids(travas(l, DESDE, await cobertasPorVerde(l, DESDE, semNada, lerSoValor))), [1]);
});
await caso('a cancelada com outra mais nova na fila ou rodando não reprova a cópia (DEC-536)', async () => {
  const falta = l => soFaltaTerminar(travas(l, DESDE));
  for (const status of ['queued', 'in_progress', 'pending']) assert.equal(falta([ex(1, 1, 'cancelled'), ex(2, 2, 'cancelled'), ex(3, 3, null, { status })]), true, status);
  assert.equal(falta([ex(1, 1, null, { status: 'queued' })]), true, 'só a na fila');
  assert.equal(falta([ex(1, 1, 'cancelled')]), false, 'a cancelada sem outra depois');
  assert.equal(falta([ex(1, 1, null, { status: 'in_progress' }), ex(2, 2, 'cancelled')]), false, 'a cancelada é a mais nova');
  assert.equal(falta([ex(1, 1, 'failure'), ex(2, 2, null, { status: 'queued' })]), false, 'a que falhou continua vermelha');
  assert.equal(falta([]), false);
});
await caso('a cópia que só esperou não conta como a última cópia (DEC-536)', async () => {
  const passos = { 1: 'success', 2: 'skipped', 3: 'skipped' }, ler = async id => [{ name: 'Conferir', conclusion: 'success' }, { name: PASSO_DE_COPIAR, conclusion: passos[id] }];
  const l = [ex(3, 3, 'success'), ex(2, 2, 'success'), ex(1, 1, 'success')];
  assert.equal(await ultimaCopia(l, ler), l[2].created_at);
  assert.equal(await ultimaCopia(l.slice(0, 2), ler), '');
  assert.equal(await ultimaCopia([ex(9, 9, 'success')], async () => [{ name: 'Copiar workflows do n8n', conclusion: 'success' }]), ex(9, 9, 'success').created_at, 'as cópias de antes contam');
});
await caso('a cópia espera as publicações terminarem, e descarta se outra entrar no meio (DEC-536)', async () => {
  const roda = ex(1, 1, null, { status: 'in_progress' }), fila = ex(2, 2, null, { status: 'pending' }), feita = ex(1, 1, 'success');
  const leituras = [[roda, fila], [feita, fila], [feita, ex(2, 2, 'success')]]; let k = 0, esperas = 0;
  const l = await esperarPublicacoes(async () => leituras[k++], async () => { esperas++; });
  assert.equal(esperas, 2); assert.ok(l.every(r => r.status === 'completed'));
  esperas = 0; assert.deepEqual(await esperarPublicacoes(async () => [fila], async () => { esperas++; }, 3), [fila]); assert.equal(esperas, 3, 'espera para sempre');
  const u = (r, min) => ({ ...r, updated_at: new Date(Date.UTC(2026, 11, 4, 12, min)).toISOString() }), h = new Date(Date.UTC(2026, 11, 4, 12, 10)).toISOString();
  assert.equal(entrou([u(feita, 5)], h), false); assert.equal(entrou([], h), false);
  assert.equal(entrou([u(feita, 11)], h), true, 'entrou e terminou no meio'); assert.equal(entrou([u(fila, 5)], h), true, 'na fila');
  assert.equal(entrou([u(feita, 5)], ''), true, 'sem a hora'); assert.equal(entrou([feita], h), true, 'sem a hora dela');
});
await caso('a espera aguenta algumas respostas ruins do GitHub, e desiste na sexta seguida (DEC-536)', async () => {
  const feita = ex(1, 1, 'success'); let k = 0;
  assert.deepEqual(await esperarPublicacoes(async () => { if (k++ < 5) throw new Error('HTTP 502'); return [feita]; }, async () => {}), [feita]);
  k = 0; await assert.rejects(esperarPublicacoes(async () => { k++; throw new Error('HTTP 502'); }, async () => {}), /502/); assert.equal(k, 6);
});
await caso('a cópia adiada sai vermelha com a última cópia de mais de 36 horas, ou sem nenhuma (DEC-536)', async () => {
  const h = n => Date.UTC(2026, 11, 4, 12 + n, 1), passos = async id => [{ name: PASSO_DE_COPIAR, conclusion: id === 1 ? 'success' : 'skipped' }];
  assert.equal(await adiadaVermelha([ex(1, 1, 'success'), ex(2, 2, 'success')], passos, h(36)), '');
  assert.match(await adiadaVermelha([ex(1, 1, 'success'), ex(2, 2, 'success')], passos, h(37)), /mais de 36 horas/, 'a adiada verde contou como cópia');
  assert.match(await adiadaVermelha([ex(2, 2, 'success')], passos, h(1)), /nenhuma cópia/); assert.match(await adiadaVermelha([], passos, h(1)), /nenhuma cópia/);
});
await caso('a cópia adiada sai vermelha enquanto a última rodada que não foi adiada tiver falhado (DEC-536)', async () => {
  const agora = Date.UTC(2026, 11, 4, 13), copiou = l => async id => [{ name: PASSO_DE_COPIAR, conclusion: l.includes(id) ? 'success' : 'skipped' }];
  for (const ruim of ['failure', 'timed_out', 'startup_failure'])
    assert.match(await adiadaVermelha([ex(1, 1, 'success'), ex(2, 2, ruim), ex(3, 3, 'success'), ex(4, 4, 'cancelled')], copiou([1]), agora), /não foi adiada falhou/, ruim);
  assert.equal(await adiadaVermelha([ex(1, 1, 'success'), ex(2, 2, 'failure'), ex(3, 3, 'success')], copiou([1, 3]), agora), '', 'a cópia feita depois da falha libera');
  assert.equal(await adiadaVermelha([ex(1, 1, 'success'), ex(2, 2, 'cancelled'), ex(3, 3, null, { status: 'in_progress' })], copiou([1]), agora), '', 'a cancelada e a de agora não contam');
  const y = fs.readFileSync('.github/workflows/backup.yml', 'utf8');
  assert.match(y, /          done\n(?:          #.*\n)*          node scripts\/conferir_publicacao\.mjs --adiada\n/); assert.match(y, /= 75 \]; then break; fi/);
  assert.match(y, /N8N_CONEXAO_S: '30'\n\s+N8N_ESPERA_MAX_S: '120'/);
});
await caso('a cópia tem fila própria e a ordem certa: esperar, atualizar a main, copiar, conferir de novo, gravar (DEC-536)', () => {
  const y = fs.readFileSync('.github/workflows/backup.yml', 'utf8'), grupo = a => /^  group: (.*)$/m.exec(fs.readFileSync(`.github/workflows/${a}.yml`, 'utf8'))[1];
  assert.notEqual(grupo('backup'), grupo('publicar'));
  const ordem = ['node scripts/conferir_publicacao.mjs ||', 'inicio=$(date', 'git reset -q --hard origin/main', 'node scripts/backup_n8n.mjs', 'conferir_publicacao.mjs --entrou "$inicio"', 'git push -q origin HEAD:main', 'copiou=sim'].map(x => y.indexOf(x));
  assert.ok(ordem.every((x, i) => x > 0 && (!i || x > ordem[i - 1])), ordem.join());
  assert.match(y, new RegExp('- name: ' + PASSO_DE_COPIAR + "\\n\\s+if: steps\\.copia\\.outputs\\.copiou == 'sim'"));
  assert.doesNotMatch(y, /--force|push -f/);
});
await caso('a cancelada cujo push apagou um workflow de n8n/ continua parando a cópia', async () => {
  const l = [ex(1, 1, 'success'), ex(2, 2, 'cancelled'), ex(3, 3, 'success')];
  const pedidos = [];
  const comparar = async (base, head) => { pedidos.push(base + '...' + head);
    return head === 'c2' ? [{ filename: 'n8n/42 - Teste - Saiu.json', status: 'removed', additions: 0 }] : []; };
  const cob = await cobertasPorVerde(l, DESDE, comparar, lerSoValor);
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
  assert.deepEqual(ids(travas(l, DESDE, await cobertasPorVerde(l, DESDE, semNada, lerSoValor))), [2]);
  const l2 = [ex(1, 1, 'success'), ex(2, 2, 'cancelled'), ex(3, 3, 'success')];
  assert.deepEqual(ids(travas(l2, DESDE, await cobertasPorVerde(l2, DESDE, async () => { throw new Error('HTTP 500'); }, lerSoValor))), [2]);
  const muitos = Array.from({ length: 300 }, (_, i) => ({ filename: 'docs/a' + i + '.md', status: 'modified', additions: 1 }));
  assert.deepEqual(ids(travas(l2, DESDE, await cobertasPorVerde(l2, DESDE, async () => muitos, lerSoValor))), [2]);
});
await caso('a cancelada que tirou um parâmetro ou uma configuração continua parando (a verde compara "cabe no n8n")', async () => {
  assert.deepEqual(tirouDoWorkflow(W({ query: 'SELECT 1', options: { x: 1 } }), W({ query: 'SELECT 1' })), ['"Ler".options']);
  assert.deepEqual(tirouDoWorkflow(W({ query: 'SELECT 1', options: { x: 1 } }), W({ query: 'SELECT 1', options: {} })), ['"Ler".options.x']);
  assert.deepEqual(tirouDoWorkflow(W({}, { executionOrder: 'v1', callerPolicy: 'x' }), W({})), ['settings.callerPolicy']);
  const l = [ANTES, ex(1, 1, 'cancelled'), ex(2, 2, 'success')];
  const ler = comVersoes({ c0: W({ query: 'SELECT 1', options: { x: 1 } }), c1: W({ query: 'SELECT 1' }) });
  assert.deepEqual(ids(travas(l, DESDE, await cobertasPorVerde(l, DESDE, async () => [MUDOU], ler))), [1]);
});
await caso('o parâmetro tirado de um nó junto com um nó novo com a mesma chave também conta', () => {
  const novo = { name: 'Novo', type: 'n8n-nodes-base.code', parameters: { options: { y: 1 } } };
  assert.deepEqual(tirouDoWorkflow(W({ query: 'SELECT 1', options: { x: 1 } }), W({ query: 'SELECT 1' }, undefined, [novo])), ['"Ler".options']);
});
await caso('o que a verde vê não para a cópia: o nó tirado, a ligação, a credencial, a lista de outro tamanho e o valor', () => {
  const outro = { name: 'Outro', type: 'n8n-nodes-base.code', parameters: { jsCode: 'x' }, credentials: { a: { id: '1', name: 'A' } } };
  assert.deepEqual(tirouDoWorkflow(W({ q: 1 }, undefined, [outro]), W({ q: 1 })), []);
  assert.deepEqual(tirouDoWorkflow({ ...W({ q: 1 }), connections: { Ler: { main: [[{ node: 'Outro' }]] } } }, W({ q: 1 })), []);
  assert.deepEqual(tirouDoWorkflow(W({ lista: [{ a: 1 }, { a: 2 }] }), W({ lista: [{ a: 1 }] })), []);
  assert.deepEqual(tirouDoWorkflow(W({ query: 'SELECT 1' }), W({ query: 'SELECT 2' })), []);
  assert.deepEqual(tirouDoWorkflow(W({ lista: [{ a: 1, b: 2 }] }), W({ lista: [{ a: 1 }] })), ['"Ler".lista[0].b'], 'na lista do mesmo tamanho, desce');
});
await caso('o arquivo que não deu para ler conta', async () => {
  const l = [ANTES, ex(1, 1, 'cancelled'), ex(2, 2, 'success')];
  assert.deepEqual(ids(travas(l, DESDE, await cobertasPorVerde(l, DESDE, async () => [MUDOU], async () => null))), [1]);
});
await caso('o workflow renomeado também conta (a publicação arquiva o nome velho)', () => {
  assert.equal(mexeuNoQueSoElaFaz([{ filename: 'n8n/21 - Teste - Novo.json', previous_filename: 'n8n/21 - Teste - Velho.json', status: 'renamed', additions: 0 }]), true);
});
await caso('a verde que já conta da última verde (DEC-278) cobre a cancelada, mesmo a que apagou um workflow', async () => {
  const l = [ex(1, 1, 'success'), ex(2, 2, 'cancelled'), ex(3, 3, 'failure'), ex(4, 4, 'success')];
  const apagou = async () => [{ filename: 'n8n/42 - Teste - Saiu.json', status: 'removed', additions: 0 }];
  const vistas = [];
  const conta = async v => { vistas.push(v.id); return v.id === 4; };
  assert.deepEqual(travas(l, DESDE, await cobertasPorVerde(l, DESDE, apagou, lerSoValor, conta)), []);
  assert.deepEqual([...new Set(vistas)], [4], 'olha a primeira verde por push depois da ruim');
  // A verde antiga (sem o script) não cobre pelo atalho: o diff ainda manda.
  assert.deepEqual(ids(travas(l, DESDE, await cobertasPorVerde(l, DESDE, apagou, lerSoValor, async () => false))), [2, 3]);
  // Só a primeira verde por push depois da ruim vale: o "Run workflow" verde não.
  const l2 = [ex(1, 1, 'success'), ex(2, 2, 'cancelled'), ex(3, 3, 'success', { event: 'workflow_dispatch' }), ex(4, 4, 'success')];
  const vistas2 = []; await cobertasPorVerde(l2, DESDE, apagou, lerSoValor, async v => { vistas2.push(v.id); return true; });
  assert.deepEqual(vistas2, [4]);
  // A pergunta que falha olha o diff, como antes.
  assert.deepEqual(ids(travas(l, DESDE, await cobertasPorVerde(l, DESDE, apagou, lerSoValor, async () => { throw new Error('HTTP 500'); }))), [2, 3]);
});
await caso('só a publicação que publicou cobre: a pulada (o commit [backup]) não', async () => {
  const l = [ANTES, ex(1, 1, 'cancelled'), ex(2, 2, 'skipped')];
  assert.deepEqual(aConferir(l, DESDE), []);
  assert.deepEqual(ids(travas(l, DESDE, await cobertasPorVerde(l, DESDE, semNada, lerSoValor))), [1]);
});
await caso('o "Run workflow" cancelado é coberto sem conferir diff (não arquiva nem troca caminho)', async () => {
  const l = [ex(1, 1, 'success'), ex(2, 2, 'cancelled', { event: 'workflow_dispatch' }), ex(3, 3, 'success')];
  const cob = await cobertasPorVerde(l, DESDE, async () => { throw new Error('não devia chamar'); }, lerSoValor);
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
