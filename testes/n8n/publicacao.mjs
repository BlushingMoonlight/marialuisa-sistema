// Teste: a publicação liga de baixo para cima (DEC-237). Roda o scripts/publicar_n8n.mjs de verdade contra um n8n de
// mentira, que faz o que o n8n faz: recusa ligar um workflow que chama outro desligado ("Cannot publish workflow: Node
// ... references workflow ... which is not published"). A cadeia é a do Merge do #95: o 24 (que chama a si mesmo) é
// chamado pelo 21, que é chamado pelo 05 e pelo 22. Workflows inventados, numa pasta temporária.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/publicacao.mjs
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import http from 'node:http';
import assert from 'node:assert/strict'; import { spawn } from 'node:child_process';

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
await caso('o 01 e quem ele chama vão depois do SQL; só na instalação do zero vão com o 00 (DEC-565)', async () => {
  const N00 = '00 - Teste - SQL', N01 = '01 - Teste - Falhas', N25 = '25 - Teste - Falar', N30 = '30 - Teste - Avisar';
  const arqs = [wf(N00, []), wf(N01, [N30, N25]), wf(N25, []), wf(N30, [N25]), wf(N22, [N25])];
  const foi = async (etapa, existentes) => { const s = await publicar(n8nFalso({ existentes }), ['--todos', '--' + etapa], arqs); assert.equal(s.code, 0, s.t); return [...s.t.matchAll(/::notice title=n8n::(\d\d) - /g)].map(m => m[1]).join(' '); };
  const noAr = [N25, N30, N01, N00, N22].map((x, i) => ({ ...wf(x, []), id: 'v' + i }));
  assert.equal(await foi('infra', noAr), '00'); assert.equal(await foi('falhas', noAr), '25 30 01'); assert.equal(await foi('resto', noAr), '22');
  assert.deepEqual((await foi('infra', [])).split(' ').sort(), ['00', '01', '25', '30']);
  // A ordem dos passos da Action.
  const yml = fs.readFileSync('.github/workflows/publicar.yml', 'utf8'), onde = x => { const i = yml.indexOf(x); assert.ok(i > 0, x); return i; };
  assert.ok(onde('--todos --infra') < onde('aplicar_sql.mjs') && onde('aplicar_sql.mjs') < onde('--todos --falhas') && onde('--todos --falhas') < onde('--todos --resto'), 'a ordem dos passos');
});
console.log(`A publicação de baixo para cima: ${n} casos certos.`);
