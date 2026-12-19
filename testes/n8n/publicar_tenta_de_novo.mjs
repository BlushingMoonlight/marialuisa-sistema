// Teste: a publicação tenta de novo sozinha quando a conexão com o n8n nem abriu (scripts/n8n_api.mjs, DEC-380), com
// espera entre as tentativas, e só repete a gravação que pode ter chegado ao n8n quando ela diz como (idempotente, ou
// relendo o estado antes, DEC-444). O modo longo da Action (8 minutos, 30 s de conexão) também. O fetch e a espera são
// de mentira; o tempo de conexão é testado com um servidor local (nada sai do computador). Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/publicar_tenta_de_novo.mjs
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

await caso('o n8n_00 (o SQL e os manuais, DEC-383) também tenta de novo no ConnectTimeout, e repete o que caiu no meio (o 00 relê, DEC-444)', async () => {
  process.env.ACTIONS_ID_TOKEN_REQUEST_URL = 'https://prova.exemplo.invalid/token'; process.env.ACTIONS_ID_TOKEN_REQUEST_TOKEN = 'pedido-de-mentira';
  const z = await import('../../scripts/n8n_00.mjs');
  // A prova do GitHub (GET) e o webhook (POST): o primeiro de cada um esgota o tempo de conexão.
  // Cada tentativa do webhook pede uma prova nova (DEC-444): prova (falha, passa), webhook (falha), prova, webhook.
  let r = preparar([erroDeConexao('UND_ERR_CONNECT_TIMEOUT'), resposta(200, { value: 'prova' }), erroDeConexao('UND_ERR_CONNECT_TIMEOUT'),
    resposta(200, { value: 'prova2' }), resposta(200, { ok: true })]);
  const out = await z.pedir00({ arquivo: 'sql/999_inventado.sql' });
  assert.equal(out.ok, true); assert.equal(r.chamadas.length, 5); assert.equal(r.esperas.length, 2);
  assert.match(r.chamadas[4], /^POST .*\/webhook\/aplicar-sql$/);
  // O webhook que caiu no meio é repetido (DEC-444): o 00 espera a vez e confere a ml.sql_aplicados antes de rodar, e o
  // 03 regrava a mesma cópia. Cada tentativa pede uma prova nova do GitHub.
  r = preparar([resposta(200, { value: 'prova' }), erroDeConexao('ECONNRESET'), resposta(200, { value: 'prova2' }), resposta(200, { ok: true, resultado: 'ja_aplicado' })]);
  const de_novo = await z.pedir00({ arquivo: 'sql/999_inventado.sql' });
  assert.equal(de_novo.ok, true); assert.equal(r.chamadas.length, 4);
  assert.match(r.chamadas[2], /token\?audience=ml-aplicar-sql$/, 'a segunda tentativa não pediu uma prova nova');
});

// --- DEC-444: a conexão que caiu no meio, as respostas do proxy, o modo longo e o tempo de conexão ---

await caso('a gravação que caiu no meio, com "conferir": relê o n8n; se já valeu, não repete', async () => {
  let lidas = 0;
  const { chamadas } = preparar([erroDeConexao('ECONNRESET'), resposta(200, {})]);
  const r = await m.api('POST', '/workflows/x/activate', undefined, { conferir: async () => { lidas++; return { ja: true }; } });
  assert.deepEqual(r, { ja: true }); assert.equal(chamadas.length, 1); assert.equal(lidas, 1);
});

await caso('a gravação que caiu no meio, com "conferir": se não valeu, repete depois de reler', async () => {
  const { chamadas } = preparar([erroDeConexao('UND_ERR_HEADERS_TIMEOUT'), resposta(200, { active: true })]);
  const r = await m.api('POST', '/workflows/x/activate', undefined, { conferir: async () => undefined });
  assert.deepEqual(r, { active: true }); assert.equal(chamadas.length, 2);
});

await caso('a gravação idempotente (o PUT do workflow inteiro) repete sem reler', async () => {
  const { chamadas } = preparar([erroDeConexao('ECONNRESET'), resposta(200, { id: 'x' })]);
  assert.deepEqual(await m.api('PUT', '/workflows/x', { name: 'y' }, { idempotente: true }), { id: 'x' });
  assert.equal(chamadas.length, 2);
});

await caso('o POST que cria: caiu no meio e o workflow já nasceu no n8n; fica com ele e não cria outro (jaValeu.criado)', async () => {
  const { chamadas } = preparar([erroDeConexao('ECONNRESET'),
    resposta(200, { data: [{ id: 'novo1', name: '50 - Teste - Inventado', isArchived: false }] })]);
  const r = await m.api('POST', '/workflows', { name: '50 - Teste - Inventado' }, { conferir: m.jaValeu.criado('50 - Teste - Inventado') });
  assert.equal(r.id, 'novo1');
  assert.equal(chamadas.filter(c => c.startsWith('POST')).length, 1, 'criou duas vezes');
});

await caso('o POST que cria: caiu no meio e o workflow não nasceu; cria de novo', async () => {
  const { chamadas } = preparar([erroDeConexao('ECONNRESET'), resposta(200, { data: [] }), resposta(200, { id: 'novo2' })]);
  const r = await m.api('POST', '/workflows', { name: '50 - Teste - Inventado' }, { conferir: m.jaValeu.criado('50 - Teste - Inventado') });
  assert.equal(r.id, 'novo2'); assert.equal(chamadas.filter(c => c.startsWith('POST')).length, 2);
});

await caso('o 503 do proxy (o n8n não está atrás) repete até a gravação; o 502 e o 504 só a leitura ou quem diz como', async () => {
  let r = preparar([resposta(503, {}), resposta(200, { id: 'x' })]);
  assert.deepEqual(await m.api('POST', '/workflows', {}), { id: 'x' }); assert.equal(r.chamadas.length, 2);
  for (const st of [502, 504]) {
    r = preparar([resposta(st, {}), resposta(200, {})]);
    await assert.rejects(m.api('POST', '/workflows/x/activate'), new RegExp('HTTP ' + st));
    assert.equal(r.chamadas.length, 1, st + ' repetiu a gravação sem cuidado');
    r = preparar([resposta(st, {}), resposta(200, { ok: 1 })]);
    assert.deepEqual(await m.api('GET', '/workflows/x'), { ok: 1 });
  }
});

await caso('o modo longo (a Action): esperas crescentes, 8 tentativas, até 8 minutos no total do processo', async () => {
  m.config.esperaMaxMs = 480000; m._zerarEspera();
  try {
    const roteiro = Array.from({ length: 9 }, () => erroDeConexao('UND_ERR_CONNECT_TIMEOUT'));
    let r = preparar(roteiro);
    await assert.rejects(m.api('GET', '/workflows'), /fetch failed/);
    assert.equal(r.chamadas.length, m.ESPERAS_LONGAS_MS.length + 1);
    const total = r.esperas.reduce((a, b) => a + b, 0);
    assert.ok(total <= 480000 && total >= 420000, 'o total das esperas foi ' + total);
    for (let i = 1; i < r.esperas.length; i++) assert.ok(r.esperas[i] >= r.esperas[i - 1]);
    // O teto é do processo: com os 8 minutos gastos, a próxima falha não espera mais.
    r = preparar([erroDeConexao('UND_ERR_CONNECT_TIMEOUT'), resposta(200, {})]);
    await assert.rejects(m.api('GET', '/workflows'), /fetch failed/);
    assert.equal(r.esperas.length, 0);
    // Um passo que voltou depois de 3 falhas passa, gastando só o que esperou.
    m._zerarEspera();
    r = preparar([erroDeConexao('UND_ERR_CONNECT_TIMEOUT'), erroDeConexao('ECONNREFUSED'), resposta(503, {}), resposta(200, { data: [] })]);
    assert.deepEqual(await m.api('GET', '/workflows'), { data: [] });
    assert.deepEqual(r.esperas, m.ESPERAS_LONGAS_MS.slice(0, 3));
  } finally { m.config.esperaMaxMs = 0; m._zerarEspera(); }
});

await caso('o tempo de conexão escolhido (N8N_CONEXAO_S): o servidor que não completa a conexão vira ConnectTimeout', async () => {
  const net = await import('node:net'); const http = await import('node:http');
  // Aceita a conexão TCP e nunca responde ao TLS: a conexão segura nunca abre.
  const mudo = net.createServer(() => {}); await new Promise(ok => mudo.listen(0, '127.0.0.1', ok));
  // Um servidor HTTP que responde, para ver o pedido que dá certo.
  const certo = http.createServer((req, res) => { let b = ''; req.on('data', c => b += c); req.on('end', () => { res.setHeader('content-type', 'application/json'); res.end(JSON.stringify({ metodo: req.method, corpo: b })); }); });
  await new Promise(ok => certo.listen(0, '127.0.0.1', ok));
  m.config.conexaoMs = 300;
  try {
    const t0 = Date.now();
    await assert.rejects(m._buscarComTempoDeConexao(`https://127.0.0.1:${mudo.address().port}/api/v1/workflows`, { method: 'GET' }),
      e => m.tipoDaFalha(e) === 'nao_abriu' && e.code === 'UND_ERR_CONNECT_TIMEOUT');
    assert.ok(Date.now() - t0 < 5000, 'o tempo de conexão não valeu');
    const r = await m._buscarComTempoDeConexao(`http://127.0.0.1:${certo.address().port}/x`, { method: 'POST', body: JSON.stringify({ a: 1 }) });
    assert.equal(r.status, 200); assert.deepEqual(await r.json(), { metodo: 'POST', corpo: '{"a":1}' });
  } finally { m.config.conexaoMs = 0; mudo.close(); certo.close(); }
});

if (falhas) { console.log(`\n${falhas} caso(s) falharam.`); process.exit(1); }
console.log('\nTodos os casos passaram.');
