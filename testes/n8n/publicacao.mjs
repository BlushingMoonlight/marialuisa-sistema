// Teste: a publicação liga de baixo para cima (DEC-237). Roda o scripts/publicar_n8n.mjs de verdade contra um n8n de
// mentira, que faz o que o n8n faz: recusa ligar um workflow que chama outro desligado ("Cannot publish workflow: Node
// ... references workflow ... which is not published"). A cadeia é a do Merge do #95: o 24 (que chama a si mesmo) é
// chamado pelo 21, que é chamado pelo 05 e pelo 22. Workflows inventados, numa pasta temporária.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/publicacao.mjs
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import http from 'node:http';
import assert from 'node:assert/strict'; import { spawn, execFileSync } from 'node:child_process';

const SCRIPT = path.resolve('scripts/publicar_n8n.mjs');
let n = 0;
const caso = async (nome, f) => { await f(); n++; console.log('✅ ' + nome); };

// Os workflows de exemplo: um gatilho de sub-workflow e as chamadas pelo nome.
const chamar = (nome, alvo) => ({ id: 'no-' + nome.length + alvo.length, name: 'Chamar ' + alvo.slice(0, 2), type: 'n8n-nodes-base.executeWorkflow', typeVersion: 1.2,
  position: [200, 0], parameters: { workflowId: { __rl: true, value: 'nome:' + alvo, mode: 'id' } } });
const wf = (nome, chama, active = true) => ({ name: nome, active,
  nodes: [{ id: 'g', name: 'Receber', type: 'n8n-nodes-base.executeWorkflowTrigger', typeVersion: 1.1, position: [0, 0], parameters: {} },
    ...chama.map(a => chamar(nome, a))], connections: {}, settings: { executionOrder: 'v1' } });
const N24 = '24 - Teste - Revisar', N21 = '21 - Teste - Responder', N05 = '05 - Teste - Retomar', N22 = '22 - Teste - Fila';
const ARQUIVOS = [wf(N24, [N24]), wf(N21, [N24]), wf(N05, [N21]), wf(N22, [N21])];

// O n8n de mentira. recusarUmaVez: o nome que o n8n recusa ligar na primeira tentativa (uma falha passageira).
function n8nFalso({ existentes = [], recusarUmaVez = '' } = {}) {
  const ws = new Map(); let seq = 100; const recusou = new Set();
  for (const w of existentes) ws.set(w.id, structuredClone(w));
  const ref = n => n.parameters?.workflowId?.value;
  const srv = http.createServer((req, res) => {
    let corpo = ''; req.on('data', c => { corpo += c; });
    req.on('end', () => {
      const r = (st, j) => { res.writeHead(st, { 'content-type': 'application/json' }); res.end(JSON.stringify(j)); };
      const u = new URL(req.url, 'http://x'); const p = u.pathname.replace(/^\/api\/v1/, '');
      const b = corpo ? JSON.parse(corpo) : {};
      let m;
      if (req.method === 'GET' && p === '/workflows') return r(200, { data: [...ws.values()].map(w => ({ id: w.id, name: w.name, active: w.active })) });
      if (req.method === 'POST' && p === '/workflows') { const id = 'w' + (seq++); ws.set(id, { ...b, id, active: false }); return r(200, { id }); }
      if ((m = p.match(/^\/workflows\/([^/]+)$/))) {
        const w = ws.get(m[1]); if (!w) return r(404, { message: 'not found' });
        if (req.method === 'GET') return r(200, w);
        if (req.method === 'PUT') { ws.set(w.id, { ...w, ...b, id: w.id, active: w.active }); return r(200, ws.get(w.id)); }
      }
      if ((m = p.match(/^\/workflows\/([^/]+)\/(activate|deactivate)$/))) {
        const w = ws.get(m[1]); if (!w) return r(404, { message: 'not found' });
        if (m[2] === 'deactivate') { w.active = false; return r(200, w); }
        if (w.name === recusarUmaVez && !recusou.has(w.name)) { recusou.add(w.name); return r(400, { message: 'erro passageiro' }); }
        for (const no of w.nodes || []) {
          if (!/executeWorkflow$/.test(no.type)) continue;
          const alvo = ref(no);
          if (alvo === w.id) continue;
          if (!alvo || !ws.get(alvo)?.active) return r(400, { message: `Cannot publish workflow: Node "${no.name}" references workflow "${alvo}" which is not published. Please publish all referenced sub-workflows first.` });
        }
        w.active = true; return r(200, w);
      }
      r(404, { message: 'rota desconhecida ' + req.method + ' ' + p });
    });
  });
  return { srv, ws };
}

async function publicar(estado, args = ['--todos'], arquivos = ARQUIVOS) {
  const pasta = fs.mkdtempSync(path.join(os.tmpdir(), 'publicacao-'));
  fs.mkdirSync(path.join(pasta, 'n8n'));
  for (const w of arquivos) fs.writeFileSync(path.join(pasta, 'n8n', w.name + '.json'), JSON.stringify(w, null, 2));
  await new Promise(ok => estado.srv.listen(0, '127.0.0.1', ok));
  const url = 'http://127.0.0.1:' + estado.srv.address().port;
  const saida = await new Promise(ok => {
    const p = spawn(process.execPath, [SCRIPT, ...args], { cwd: pasta, env: { ...process.env, N8N_URL: url, N8N_API_KEY: 'teste', PUBLICAR_PAUSA_MS: '0' } });
    let t = ''; p.stdout.on('data', d => { t += d; }); p.stderr.on('data', d => { t += d; });
    p.on('close', code => ok({ code, t }));
  });
  estado.srv.close(); estado.srv.closeAllConnections?.(); fs.rmSync(pasta, { recursive: true, force: true });
  return saida;
}
const porNome = ws => Object.fromEntries([...ws.values()].map(w => [w.name, w]));

await caso('o 24 novo (que chama a si mesmo) liga antes do 21, e o 21 antes do 05 e do 22, como no Merge do #95', async () => {
  // Antes: o 21, o 05 e o 22 no ar; o 21 ainda sem chamar o 24, que não existe.
  const antes = [
    { ...wf(N21, []), id: 'a21', active: true }, { ...wf(N05, []), id: 'a05', active: true }, { ...wf(N22, []), id: 'a22', active: true }];
  antes[1].nodes.push({ ...chamar(N05, N21), parameters: { workflowId: { __rl: true, value: 'a21', mode: 'id' } } });
  antes[2].nodes.push({ ...chamar(N22, N21), parameters: { workflowId: { __rl: true, value: 'a21', mode: 'id' } } });
  const est = n8nFalso({ existentes: antes });
  const s = await publicar(est);
  assert.equal(s.code, 0, s.t);
  const w = porNome(est.ws);
  for (const nome of [N24, N21, N05, N22]) assert.equal(w[nome].active, true, nome + ' ficou desligado\n' + s.t);
  // A chamada do 24 a si mesmo tem o próprio id; a do 21, o id do 24.
  assert.equal(w[N24].nodes.find(x => /executeWorkflow$/.test(x.type)).parameters.workflowId.value, w[N24].id);
  assert.equal(w[N21].nodes.find(x => /executeWorkflow$/.test(x.type)).parameters.workflowId.value, w[N24].id);
  // De baixo para cima: o 24 é gravado antes do 21, e o 21 antes do 05 e do 22.
  const ordem = [...s.t.matchAll(/::notice title=n8n::(\d\d) - /g)].map(m => m[1]);
  assert.ok(ordem.indexOf('24') < ordem.indexOf('21') && ordem.indexOf('21') < ordem.indexOf('05') && ordem.indexOf('21') < ordem.indexOf('22'), ordem.join(' '));
  assert.doesNotMatch(s.t, /::error/);
});
await caso('o workflow desligado no arquivo e no n8n (como o 99) é gravado e continua desligado, sem nenhum pedido de ligar', async () => {
  const N99 = '99 - Teste - Desligado', novo = { ...wf(N99, []), id: 'a99', active: false }; novo.nodes[0].parameters = { inputSource: 'passthrough' };
  for (const args of [['--todos'], ['--todos', '--diferentes']]) {
    const est = n8nFalso({ existentes: [{ ...wf(N99, []), id: 'a99', active: false }] });
    const pedidos = []; est.srv.prependListener('request', req => pedidos.push(req.method + ' ' + req.url));
    const s = await publicar(est, args, [novo]);
    assert.equal(s.code, 0, s.t); assert.equal(est.ws.get('a99').nodes[0].parameters.inputSource, 'passthrough', 'não gravou\n' + s.t);
    assert.equal(est.ws.get('a99').active, false, s.t); assert.ok(!pedidos.some(p => /\/activate$/.test(p)), pedidos.join(' ')); assert.match(s.t, /\(atualizado, inativo\)/);
  }
});
await caso('tudo novo, numa instalação do zero: os quatro ficam ligados', async () => {
  const est = n8nFalso();
  const s = await publicar(est);
  assert.equal(s.code, 0, s.t);
  for (const w of est.ws.values()) assert.equal(w.active, true, w.name);
});
await caso('o que o n8n recusou ligar é tentado de novo depois dos chamados, antes de dar erro', async () => {
  // O 24 é recusado uma vez: o 21, o 05 e o 22 também não ligam na primeira passada; na nova tentativa, todos ligam.
  const est = n8nFalso({ recusarUmaVez: N24 });
  const s = await publicar(est);
  assert.equal(s.code, 0, s.t);
  for (const w of est.ws.values()) assert.equal(w.active, true, w.name);
  assert.match(s.t, /ligado na nova tentativa/);
});
await caso('o que continua recusado vira erro, e a publicação sai com falha', async () => {
  const est = n8nFalso();
  const orig = est.srv.listeners('request')[0];
  est.srv.removeAllListeners('request');
  est.srv.on('request', (req, res) => {
    if (req.method === 'POST' && /\/activate$/.test(req.url)) {
      // O n8n recusa ligar o 24 sempre.
      const id = req.url.split('/').slice(-2)[0];
      if ([...est.ws.values()].find(w => w.id === id)?.name === N24) { req.resume(); res.writeHead(400, { 'content-type': 'application/json' }); return res.end('{"message":"recusado"}'); }
    }
    orig(req, res);
  });
  const s = await publicar(est);
  assert.equal(s.code, 1);
  assert.match(s.t, /::error title=n8n 24 - Teste - Revisar::/);
  assert.match(s.t, /::error title=n8n 21 - Teste - Responder::/);
});
await caso('o que estava no ar e continua recusado volta para a versão do ar e fica ligado (a Maria não para)', async () => {
  const antes = [
    { ...wf(N21, []), id: 'a21', active: true }, { ...wf(N05, []), id: 'a05', active: true }, { ...wf(N22, []), id: 'a22', active: true }];
  antes[1].nodes.push({ ...chamar(N05, N21), parameters: { workflowId: { __rl: true, value: 'a21', mode: 'id' } } });
  const est = n8nFalso({ existentes: antes });
  const orig = est.srv.listeners('request')[0];
  est.srv.removeAllListeners('request');
  est.srv.on('request', (req, res) => {
    const id = req.url.split('/').slice(-2)[0];
    if (req.method === 'POST' && /\/activate$/.test(req.url) && [...est.ws.values()].find(w => w.id === id)?.name === N24) {
      req.resume(); res.writeHead(400, { 'content-type': 'application/json' }); return res.end('{"message":"recusado"}');
    }
    orig(req, res);
  });
  const s = await publicar(est);
  assert.equal(s.code, 1);
  const w = porNome(est.ws);
  for (const nome of [N21, N05, N22]) assert.equal(w[nome].active, true, nome + ' ficou desligado\n' + s.t);
  // O 21 voltou para a versão do ar, que não chama o 24.
  assert.equal(w[N21].nodes.some(x => /executeWorkflow$/.test(x.type)), false);
  assert.match(s.t, /21 - Teste - Responder::.*foi gravada de volta e ligada/);
  assert.equal(w[N24].active, false);
});
await caso('o workflow criado avisa o id que o n8n deu, e o id do arquivo que não existe grava por cima pelo nome (DEC-402)', async () => {
  // O 21 está no ar com o id a21, e o arquivo diz outro id; o 24 é novo, e o arquivo dele diz um id que o n8n ignora.
  const antes = [{ ...wf(N21, []), id: 'a21', active: true }, { ...wf(N05, []), id: 'a05', active: true }, { ...wf(N22, []), id: 'a22', active: true }];
  const est = n8nFalso({ existentes: antes });
  const guardados = ARQUIVOS.map(w => w.id);
  ARQUIVOS.find(w => w.name === N21).id = 'id-velho-21';
  ARQUIVOS.find(w => w.name === N24).id = 'id-do-arquivo-24';
  try {
    const s = await publicar(est);
    assert.equal(s.code, 0, s.t);
    const w = porNome(est.ws);
    assert.equal(w[N21].id, 'a21');
    assert.equal([...est.ws.values()].filter(x => x.name === N21).length, 1, 'criou um segundo 21');
    assert.match(s.t, new RegExp(`::warning title=n8n::${N21}: o id do arquivo \\(id-velho-21\\) não existe no n8n; gravei por cima do mesmo nome \\(id a21\\)`));
    assert.match(s.t, new RegExp(`::warning title=n8n::${N24}: criado com o id ${w[N24].id} \\(o arquivo dizia id-do-arquivo-24\\)`));
    // O 05 e o 22, sem id no arquivo e achados pelo nome, não avisam.
    assert.doesNotMatch(s.t, /::warning title=n8n::05 - /);
  } finally { ARQUIVOS.forEach((w, i) => { if (guardados[i] === undefined) delete w.id; else w.id = guardados[i]; }); }
});
await caso('o workflow renomeado: quem o chama pelo nome novo o acha na mesma publicação, com o mesmo id (DEC-617)', async () => {
  const velho = '73 - Teste - Nome velho', novo = '26 - Teste - Nome novo', outro = '80 - Teste - Outro velho', vira = '73 - Teste - Outro novo', N17 = '17 - Teste - Ordens';
  const est = n8nFalso({ existentes: [{ ...wf(velho, []), id: 'a73', active: true }, { ...wf(outro, []), id: 'a80', active: true }, { ...wf(N17, [velho]), id: 'a17', active: true }] });
  const s = await publicar(est, ['--todos'], [{ ...wf(novo, []), id: 'a73' }, { ...wf(vira, []), id: 'a80' }, { ...wf(N17, [novo]), id: 'a17' }]);
  assert.equal(s.code, 0, s.t);
  const w = porNome(est.ws);
  assert.equal(est.ws.size, 3); assert.equal(w[novo].id, 'a73'); assert.equal(w[vira].id, 'a80');
  assert.equal(w[N17].nodes.find(x => /executeWorkflow$/.test(x.type)).parameters.workflowId.value, 'a73');
  for (const nome of [novo, vira, N17]) assert.equal(w[nome].active, true, nome + ' ficou desligado');
});
await caso('o 01 e quem ele chama vão depois do SQL; só na instalação do zero vão com o 00 (DEC-565)', async () => {
  const N00 = '00 - Teste - SQL', N01 = '01 - Teste - Falhas', N25 = '25 - Teste - Falar', N30 = '30 - Teste - Avisar';
  const arqs = [wf(N00, []), wf(N01, [N30, N25]), wf(N25, []), wf(N30, [N25]), wf(N22, [N25])];
  const foi = async (etapa, existentes) => { const s = await publicar(n8nFalso({ existentes }), ['--todos', '--' + etapa], arqs); assert.equal(s.code, 0, s.t); return [...s.t.matchAll(/::notice title=n8n::(\d\d) - /g)].map(m => m[1]).join(' '); };
  const noAr = [N25, N30, N01, N00, N22].map((x, i) => ({ ...wf(x, []), id: 'v' + i }));
  assert.equal(await foi('infra', noAr), '00'); assert.equal(await foi('falhas', noAr), '25 30 01'); assert.equal(await foi('resto', noAr), '22');
  assert.deepEqual((await foi('infra', [])).split(' ').sort(), ['00', '01', '25', '30']);
  // O 30 renomeado no arquivo, com o id do que está no ar, não vai antes do SQL.
  arqs[3].id = 'v1'; assert.equal(await foi('infra', noAr.map(w => w.id === 'v1' ? { ...w, name: '30 - Teste - Nome velho' } : w)), '00'); delete arqs[3].id;
  // A ordem dos passos da Action.
  const yml = fs.readFileSync('.github/workflows/publicar.yml', 'utf8'), onde = x => { const i = yml.indexOf(x); assert.ok(i > 0, x); return i; };
  assert.ok(onde('--todos --infra') < onde('aplicar_sql.mjs') && onde('aplicar_sql.mjs') < onde('--todos --falhas') && onde('--todos --falhas') < onde('--todos --resto')
    && onde('--todos --resto') < onde('despublicar_n8n.mjs') && onde('despublicar_n8n.mjs') < onde('aplicar_sql.mjs --depois'), 'a ordem dos passos');
});
await caso('o 01 que não sobe deixa a publicação vermelha, e os outros sobem com o banco novo; sem o SQL, nada sobe (DEC-565)', async () => {
  // Os passos da Action como o GitHub decide: sem uma função de estado no "if", o passo só roda se nada antes falhou.
  const yml = fs.readFileSync('.github/workflows/publicar.yml', 'utf8'), rodaram = falha => {
    const passos = [...yml.slice(yml.indexOf('- name: 1. Publicar'), yml.indexOf('  publicar_2:')).matchAll(/- name: (\d)\. [^\n]*\n(?:        id: (\w+)\n)?        if: \$\{\{ (.*) \}\}\n/g)];
    assert.equal(passos.length, 7); const steps = { conexao: { outputs: { conectou: 'sim' } } }, foram = []; let mal = false;
    for (const [, num, id, se] of passos) {
      const vai = new Function('steps', 'cancelled', 'github', 'return ' + se)(steps, () => false, { event_name: 'push' }) && (/cancelled\(\)/.test(se) || !mal);
      if (vai) { foram.push(num); if (num === falha) mal = true; } if (id) steps[id] = { outcome: !vai ? 'skipped' : num === falha ? 'failure' : 'success' };
    }
    return foram.join('');
  };
  assert.equal(rodaram(''), '1234567'); assert.equal(rodaram('4'), '1234', 'tirou do banco com um workflow velho no ar'); assert.equal(rodaram('6'), '123456', 'tirou do banco sem arquivar'); assert.equal(rodaram('3'), '1234', 'o banco novo ficou com os workflows velhos'); assert.equal(rodaram('2'), '12', 'subiu sem o SQL'); assert.equal(rodaram('1'), '1');
  // E a etapa dos outros, com o n8n recusando o 25: a dela falha, e a seguinte publica o que mudou.
  const N01 = '01 - Teste - Falhas', N25 = '25 - Teste - Falar', arqs = [wf(N01, [N25]), wf(N25, []), wf(N24, [])];
  const est = etapa => { const e = n8nFalso({ existentes: arqs.map((w, i) => ({ ...wf(w.name, []), id: 'v' + i })) }), orig = e.srv.listeners('request')[0]; e.srv.removeAllListeners('request');
    e.srv.on('request', (req, res) => { if (req.method === 'PUT' && req.url.endsWith('/v1')) { req.resume(); res.writeHead(400, { 'content-type': 'application/json' }); return res.end('{"message":"recusado"}'); } orig(req, res); });
    return publicar(e, ['--todos', '--' + etapa], arqs); };
  assert.equal((await est('falhas')).code, 1); const s = await est('resto'); assert.equal(s.code, 0, s.t); assert.match(s.t, /::notice title=n8n::24 - /);
});
await caso('o SQL: a lista do que o banco já tem vem na resposta do 001, e só o que falta é mandado (DEC-565)', async () => {
  const { createHash } = await import('node:crypto'), sqls = { '001_sistema.sql': 'SELECT 1;', '002_b.sql': 'SELECT 2;', '003_c.sql': 'SELECT 3;', '004_d.sql': 'SELECT 4;' }, R = t => createHash('sha256').update(t).digest('hex');
  const rodar = async (aplicados, falha = '', depois = false) => {
    const foram = [], srv = http.createServer((req, res) => { let c = ''; req.on('data', x => { c += x; }); req.on('end', () => { res.setHeader('content-type', 'application/json');
      if (req.url.startsWith('/prova')) return res.end('{"value":"x"}');
      const b = JSON.parse(c); foram.push(b.arquivo.slice(0, 3)); assert.equal(b.resumo, R(b.sql)); if (b.arquivo === falha) { res.statusCode = 500; return res.end('{"ok":false,"erro":"quebrou"}'); }
      res.end(JSON.stringify({ ok: true, resultado: aplicados && b.arquivo in aplicados ? 'ja_aplicado' : 'aplicado', ...(b.arquivo.startsWith('001') && aplicados ? { aplicados } : {}) })); }); });
    await new Promise(ok => srv.listen(0, '127.0.0.1', ok)); const url = 'http://127.0.0.1:' + srv.address().port, pasta = fs.mkdtempSync(path.join(os.tmpdir(), 'sql-')); fs.mkdirSync(path.join(pasta, 'sql'));
    for (const [f, t] of Object.entries(sqls)) fs.writeFileSync(path.join(pasta, 'sql', f), t);
    const s = await new Promise(ok => { const p = spawn(process.execPath, [path.resolve('scripts/aplicar_sql.mjs'), ...(depois ? ['--depois'] : [])], { cwd: pasta, env: { ...process.env, N8N_URL: url, DEPLOY_TOKEN: 'teste', ACTIONS_ID_TOKEN_REQUEST_URL: url + '/prova', ACTIONS_ID_TOKEN_REQUEST_TOKEN: 'teste' } });
      let t = ''; p.stdout.on('data', x => { t += x; }); p.stderr.on('data', x => { t += x; }); p.on('close', code => ok({ code, t })); });
    srv.close(); srv.closeAllConnections?.(); fs.rmSync(pasta, { recursive: true, force: true }); return { ...s, foram: foram.join(' ') };
  };
  const tem = { '001_sistema.sql': R('SELECT 1;'), '002_b.sql': R('SELECT 2;'), '003_c.sql': R('outro texto') };
  const a = await rodar(tem); assert.equal(a.code, 0, a.t); assert.equal(a.foram, '001 004'); assert.match(a.t, /• 002_b\.sql já estava aplicado/); assert.match(a.t, /::warning title=SQL 003_c\.sql::/); assert.match(a.t, /::notice title=SQL::004_d\.sql aplicado/);
  assert.equal((await rodar(null)).foram, '001 002 003 004', 'sem a lista, um a um'); const f = await rodar(tem, '004_d.sql'); assert.equal(f.code, 1); assert.match(f.t, /quebrou/);
  // O que tira o que os workflows de antes chamavam espera o passo 7, e nele só vai o marcado (DEC-615).
  sqls['003_c.sql'] = '-- 003_c.sql. O que é: a sobra.\n-- Roda: depois dos workflows (o passo 7).\nSELECT 3;';
  const semC = { '001_sistema.sql': R('SELECT 1;'), '002_b.sql': R('SELECT 2;') }, um = await rodar(semC); assert.equal(um.code, 0, um.t); assert.equal(um.foram, '001 004', um.t); assert.match(um.t, /003_c\.sql fica para depois dos workflows/);
  const dois = await rodar({ ...semC, '004_d.sql': R('SELECT 4;') }, '', true); assert.equal(dois.code, 0, dois.t); assert.equal(dois.foram, '001 003', dois.t);
  const cedo = await rodar(semC, '', true); assert.equal(cedo.code, 1, cedo.t); assert.match(cedo.t, /ainda não foi aplicado/);
  // O 00 só devolve a lista no 001.
  const w00 = JSON.parse(fs.readFileSync('n8n/00 - Sistema - Aplicar SQL (GitHub).json', 'utf8')), no = x => w00.nodes.find(y => y.name === x).parameters;
  assert.match(no('Aplicar no banco').query, /CASE WHEN \$1 = '001_sistema\.sql' THEN \(SELECT jsonb_object_agg\(s\.arquivo, s\.resumo\) FROM ml\.sql_aplicados s\) END AS aplicados;$/); assert.match(no('Responder ok').responseBody, /aplicados: \$json\.aplicados \|\| undefined/);
});
await caso('o workflow que sai do git é arquivado pelo id ou, se o n8n não conhece o id do arquivo, pelo nome único (DEC-604)', async () => {
  const pasta = fs.mkdtempSync(path.join(os.tmpdir(), 'arquivar-')), git = (...a) => execFileSync('git', ['-c', 'user.name=t', '-c', 'user.email=t@exemplo.invalid', ...a], { cwd: pasta, encoding: 'utf8' }).trim();
  const por = (nome, id) => fs.writeFileSync(path.join(pasta, 'n8n', nome + '.json'), JSON.stringify({ ...wf(nome, [], false), id }));
  fs.mkdirSync(path.join(pasta, 'n8n')); git('init', '-q');
  por('40 - Teste - Fica', 'f1'); por('41 - Teste - Id certo', 'w41'); por('42 - Teste - Id do git', 'InventadoNoGit'); por('43 - Teste - Dois', 'OutroInventado'); git('add', '-A'); git('commit', '-qm', 'a');
  for (const x of ['41 - Teste - Id certo', '42 - Teste - Id do git', '43 - Teste - Dois']) fs.rmSync(path.join(pasta, 'n8n', x + '.json'));
  git('add', '-A'); git('commit', '-qm', 'b');
  const vivos = [['f1', '40 - Teste - Fica'], ['w41', '41 - Teste - Id certo'], ['w42', '42 - Teste - Id do git'], ['w43', '43 - Teste - Dois'], ['w44', '43 - Teste - Dois']].map(([id, name]) => ({ id, name, active: false })), arquivados = [];
  const srv = http.createServer((req, res) => { const m = req.url.match(/workflows\/([^/]+)\/archive$/); if (m) arquivados.push(m[1]); res.writeHead(200, { 'content-type': 'application/json' }); res.end(JSON.stringify(m ? {} : { data: vivos })); });
  await new Promise(ok => srv.listen(0, '127.0.0.1', ok));
  const r = await new Promise(ok => { let t = ''; const f = spawn('node', [path.resolve('scripts/despublicar_n8n.mjs'), git('rev-parse', 'HEAD~1'), git('rev-parse', 'HEAD')], { cwd: pasta, env: { ...process.env, N8N_URL: `http://127.0.0.1:${srv.address().port}`, N8N_API_KEY: 'teste' } });
    f.stdout.on('data', d => { t += d; }); f.stderr.on('data', d => { t += d; }); f.on('close', c => ok({ c, t })); });
  srv.close(); fs.rmSync(pasta, { recursive: true });
  assert.deepEqual(arquivados.sort(), ['w41', 'w42'], r.t); assert.equal(r.c, 1); assert.match(r.t, /há 2 workflows chamados "43 - Teste - Dois"/);
});
await caso('o marcador do git nunca vira caminho: o que está no ar fica, e só o gatilho novo ganha um (DEC-071)', async () => {
  const { MARCADOR, aplicarCaminhos, trocarPorMarcador } = await import(new URL('../../scripts/n8n_api.mjs', import.meta.url));
  const g = (nome, caminho) => ({ id: nome, name: nome, type: 'n8n-nodes-base.webhook', webhookId: 'w-' + nome, parameters: { path: caminho } });
  const w = p => ({ name: '10 - Teste - Comando', nodes: [g('Webhook', p)] });
  const caminho = r => r.w.nodes[0].parameters.path;
  const git = trocarPorMarcador(w('ml-no-ar')); assert.equal(git.nodes[0].parameters.path, MARCADOR);
  const r = aplicarCaminhos(git, w('ml-no-ar')); assert.equal(caminho(r), 'ml-no-ar'); assert.deepEqual(r.novos, []);
  // Outra palavra no marcador do git não muda nada: o caminho sai sempre do que está no ar.
  assert.equal(caminho(aplicarCaminhos(w('outro-marcador'), w('ml-no-ar'))), 'ml-no-ar');
  for (const vivo of [null, w(MARCADOR)]) { const x = aplicarCaminhos(git, vivo); assert.match(caminho(x), /^ml-[0-9a-f]{48}$/); assert.deepEqual(x.novos, ['Webhook']); }
  // Nenhum arquivo do n8n leva um marcador que não seja este.
  for (const f of fs.readdirSync('n8n').filter(f => f.endsWith('.json'))) for (const m of fs.readFileSync('n8n/' + f, 'utf8').matchAll(/caminho-guardado[\w-]*/g)) assert.equal(m[0], MARCADOR, f);
});

console.log(`A publicação de baixo para cima: ${n} casos certos.`);
