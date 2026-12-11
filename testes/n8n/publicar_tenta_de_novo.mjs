// Teste: a publicação tenta de novo sozinha quando a conexão com o n8n nem abriu (scripts/n8n_api.mjs, DEC-380), com
// espera entre as tentativas, e nunca repete a gravação que pode ter chegado ao n8n. O fetch e a espera são de mentira
// (nada sai do computador). Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/publicar_tenta_de_novo.mjs
import assert from 'node:assert/strict';
process.env.N8N_URL = 'https://n8n.exemplo.invalid'; process.env.N8N_API_KEY = 'chave-de-mentira';
const m = await import('../../scripts/n8n_api.mjs');

let falhas = 0;
const caso = async (nome, f) => { try { await f(); console.log('ok  ' + nome); } catch (e) { falhas++; console.log('FALHA  ' + nome + '\n' + e.stack); } };
const erroDeConexao = (code, name) => { const c = new Error('Connect Timeout Error'); c.code = code; if (name) c.name = name; const e = new TypeError('fetch failed'); e.cause = c; return e; };
const resposta = (status, corpo) => new Response(JSON.stringify(corpo), { status, headers: { 'content-type': 'application/json' } });
// Prepara o fetch de mentira: cada chamada devolve (ou lança) o próximo da lista; conta as chamadas e as esperas.
function preparar(roteiro) {
  const chamadas = [], esperas = [];
  m._teste.fetch = async (url, op) => { chamadas.push(op.method + ' ' + url); const x = roteiro.shift(); if (x instanceof Error) throw x; return x; };
  m._teste.esperar = async ms => { esperas.push(ms); };
  return { chamadas, esperas };
}

await caso('o ConnectTimeout da primeira tentativa: espera e a segunda passa (o caso de 10/12)', async () => {
  const { chamadas, esperas } = preparar([erroDeConexao('UND_ERR_CONNECT_TIMEOUT', 'ConnectTimeoutError'), resposta(200, { data: [] })]);
  const r = await m.api('GET', '/workflows?limit=100');
  assert.deepEqual(r, { data: [] });
  assert.equal(chamadas.length, 2); assert.deepEqual(esperas, [m.ESPERAS_MS[0]]);
  assert.ok(esperas[0] >= 1000, 'sem espera entre as tentativas');
});

await caso('a gravação (POST/PUT) também tenta de novo quando a conexão nem abriu: o pedido não chegou ao n8n', async () => {
  for (const metodo of ['POST', 'PUT']) {
    const { chamadas } = preparar([erroDeConexao('UND_ERR_CONNECT_TIMEOUT'), erroDeConexao('ECONNREFUSED'), resposta(200, { id: 'x' })]);
    assert.deepEqual(await m.api(metodo, '/workflows/x', { name: 'y' }), { id: 'x' });
    assert.equal(chamadas.length, 3, metodo);
  }
});

await caso('a gravação que caiu no meio (ECONNRESET) não é repetida: pode ter sido aplicada', async () => {
  for (const metodo of ['POST', 'PUT', 'DELETE']) {
    const { chamadas, esperas } = preparar([erroDeConexao('ECONNRESET'), resposta(200, {})]);
    await assert.rejects(m.api(metodo, '/workflows/x/activate'), /fetch failed/);
    assert.equal(chamadas.length, 1, metodo + ' repetiu'); assert.equal(esperas.length, 0);
  }
  // A leitura que caiu no meio pode repetir: não muda nada.
  const { chamadas } = preparar([erroDeConexao('ECONNRESET'), resposta(200, { ok: 1 })]);
  assert.deepEqual(await m.api('GET', '/workflows/x'), { ok: 1 });
  assert.equal(chamadas.length, 2);
});

await caso('resposta HTTP de erro nunca é repetida aqui (o n8n respondeu)', async () => {
  const { chamadas } = preparar([resposta(500, { message: 'erro' }), resposta(200, {})]);
  await assert.rejects(m.api('POST', '/workflows', {}), /HTTP 500/);
  assert.equal(chamadas.length, 1);
});

await caso('desiste depois de 4 tentativas, com esperas crescentes, e o erro sobe', async () => {
  const { chamadas, esperas } = preparar([1, 2, 3, 4, 5].map(() => erroDeConexao('UND_ERR_CONNECT_TIMEOUT')));
  await assert.rejects(m.api('GET', '/workflows'), /fetch failed/);
  assert.equal(chamadas.length, m.ESPERAS_MS.length + 1);
  assert.deepEqual(esperas, m.ESPERAS_MS);
  for (let i = 1; i < esperas.length; i++) assert.ok(esperas[i] > esperas[i - 1]);
});

await caso('outro erro (não de conexão) não é repetido', async () => {
  const { chamadas } = preparar([new TypeError('Invalid URL'), resposta(200, {})]);
  await assert.rejects(m.api('GET', '/workflows'), /Invalid URL/);
  assert.equal(chamadas.length, 1);
});

await caso('o n8n_00 (o SQL e os manuais, DEC-383) também tenta de novo no ConnectTimeout, e não repete o que caiu no meio', async () => {
  process.env.ACTIONS_ID_TOKEN_REQUEST_URL = 'https://prova.exemplo.invalid/token'; process.env.ACTIONS_ID_TOKEN_REQUEST_TOKEN = 'pedido-de-mentira';
  const z = await import('../../scripts/n8n_00.mjs');
  // A prova do GitHub (GET) e o webhook (POST): o primeiro de cada um esgota o tempo de conexão.
  let r = preparar([erroDeConexao('UND_ERR_CONNECT_TIMEOUT'), resposta(200, { value: 'prova' }), erroDeConexao('UND_ERR_CONNECT_TIMEOUT'), resposta(200, { ok: true })]);
  const out = await z.pedir00({ arquivo: 'sql/999_inventado.sql' });
  assert.equal(out.ok, true); assert.equal(r.chamadas.length, 4); assert.equal(r.esperas.length, 2);
  assert.match(r.chamadas[3], /^POST .*\/webhook\/aplicar-sql$/);
  // O webhook que caiu no meio pode ter aplicado o SQL: não é repetido.
  r = preparar([resposta(200, { value: 'prova' }), erroDeConexao('ECONNRESET'), resposta(200, { ok: true })]);
  await assert.rejects(z.pedir00({ arquivo: 'sql/999_inventado.sql' }), /fetch failed/);
  assert.equal(r.chamadas.length, 2);
});

if (falhas) { console.log(`\n${falhas} caso(s) falharam.`); process.exit(1); }
console.log('\nTodos os casos passaram.');
