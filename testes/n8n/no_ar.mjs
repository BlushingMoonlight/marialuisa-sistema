// Teste: a conferência de que o n8n está no ar e o aviso do 22 na volta (DEC-172). Sem rede.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/no_ar.mjs
import assert from 'node:assert/strict'; import fs from 'node:fs';
import { problemas, ESSENCIAIS } from '../../scripts/conferir_no_ar.mjs';
import { avisar, comecoDaQueda, mensagem, PARA } from '../../scripts/avisar_no_ar.mjs';
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const ligados = ESSENCIAIS.map(name => ({ name, active: true }));
caso('tudo no ar: nenhum problema', () => assert.deepEqual(problemas({ prontoStatus: 200, workflows: ligados }), []));
caso('o banco do n8n fora (503): vermelho', () => {
  const p = problemas({ prontoStatus: 503, listaErro: 'GET /workflows?limit=100 -> HTTP 503: Database is not ready!' });
  assert.equal(p.length, 2); assert.match(p[0], /503/); assert.match(p[1], /não devolveu/);
});
caso('o n8n não respondeu: vermelho', () => assert.match(problemas({ prontoErro: 'fetch failed', workflows: ligados })[0], /não respondeu/));
caso('o 22 desligado ou fora do n8n: vermelho', () => {
  assert.deepEqual(problemas({ prontoStatus: 200, workflows: ligados.map(w => w.name.startsWith('22') ? { ...w, active: false } : w) }), ['22 - Conversas - Enviar: está desligado']);
  assert.deepEqual(problemas({ prontoStatus: 200, workflows: ligados.filter(w => !w.name.startsWith('21')) }), ['21 - Conversas - Responder: não está no n8n']);
});
caso('os essenciais existem no git com esse nome', () => {
  for (const nome of ESSENCIAIS) assert.equal(JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8')).name, nome);
});
caso('a Action só lê e roda só na main', () => {
  const y = fs.readFileSync('.github/workflows/no-ar.yml', 'utf8');
  for (const w of [y, fs.readFileSync('.github/workflows/vigiar.yml', 'utf8')]) assert.match(w, /N8N_CONEXAO_S: '30'\n\s+N8N_ESPERA_MAX_S: '120'/, 'a conexão que falha não tenta de novo');
  assert.match(fs.readFileSync('scripts/conferir_no_ar.mjs', 'utf8'), /buscarComNovasTentativas\('GET', BASE \+ '\/healthz\/readiness'/);
  assert.match(y, /contents: read/); assert.doesNotMatch(y, /contents: write/);
  assert.match(y, /refs\/heads\/main/); assert.match(y, /node scripts\/conferir_no_ar\.mjs/);
  assert.doesNotMatch(fs.readFileSync('scripts/conferir_no_ar.mjs', 'utf8'), /deactivate|activate'|POST|PUT|PATCH|DELETE/);
});
caso('o 22 percebe na volta que ficou fora e avisa o Jean com o começo e o fim', () => {
  const w = JSON.parse(fs.readFileSync('n8n/22 - Conversas - Enviar.json', 'utf8'));
  const no = nome => w.nodes.find(x => x.name === nome);
  assert.ok(w.connections['A cada minuto'].main[0].some(x => x.node === 'Ver se fiquei fora'));
  assert.ok(!(w.connections['Enviar agora'] || { main: [[]] }).main[0].some(x => x.node === 'Ver se fiquei fora'), 'o Enviar agora não é a rodada do minuto');
  assert.match(no('Ver se fiquei fora').parameters.query, /ml\.ver_se_fiquei_fora\(\)/);
  assert.equal(no('Ver se fiquei fora').onError, 'continueRegularOutput');
  assert.deepEqual(w.connections['Fiquei fora?'].main[0].map(x => x.node), ['Avisar: fiquei fora']);
  const v = no('Avisar: fiquei fora').parameters.workflowInputs.value;
  assert.equal(v.evento, "={{ 'fora_do_ar' }}");
  const det = f => new Function('$json', 'return ' + v.detalhe.replace(/^=\{\{\s*/, '').replace(/\s*\}\}$/, ''))({ f });
  assert.equal(w.connections['A cada minuto'].main[0][0].node, 'Ver se fiquei fora', 'não é o primeiro ramo: um erro nos outros pareceria queda');
  assert.equal(det({ de: '7h50', ate: '9h25', dias: 0, na_fila: 0 }), 'das 7h50 às 9h25');
  assert.equal(det({ de: '7h50', ate: '9h25', dias: 0, na_fila: 10 }), 'das 7h50 às 9h25 (10 mensagens esperavam na fila)');
  assert.equal(det({ de: '23h10', ate: '6h05', dias: 1, desde: '14', na_fila: 1 }), 'desde o dia 14 às 23h10 até hoje às 6h05 (1 mensagem esperava na fila)', 'a data, nunca ontem (DEC-425)');
  assert.equal(det({ de: '23h10', ate: '6h05', dias: 3, desde: '30', na_fila: 0 }), 'desde o dia 30 às 23h10 até hoje às 6h05');
  for (const d of ['das 7h50 às 9h25 (10 mensagens esperavam na fila)', 'desde o dia 30 às 23h10 até hoje às 6h05'])
    assert.equal(d.replace(/[^\p{L}\p{N} .:()_-]/gu, ''), d, 'a limpeza do 30 mudou o detalhe');
  // O texto do 30: o detalhe passa pela limpeza dele sem perder nada, e o aviso diz o que aconteceu.
  const w30 = JSON.parse(fs.readFileSync('n8n/30 - Avisos - Avisar o Jean.json', 'utf8'));
  const js = w30.nodes.find(x => x.name === 'Montar o aviso').parameters.jsCode;
  assert.match(js, /fora_do_ar: \['Fiquei fora do ar'/);
  assert.equal('das 7h50 às 9h25'.replace(/[^\p{L}\p{N} .:()_-]/gu, ''), 'das 7h50 às 9h25');
});
caso('o e-mail de emergência: um por queda, contada da primeira vermelha seguida (DEC-626)', () => {
  const r = (id, conclusion, head_branch = 'main') => ({ id, conclusion, head_branch });
  assert.equal(comecoDaQueda([r(9, null), r(8, 'failure'), r(7, 'cancelled'), r(6, 'failure'), r(5, 'success'), r(4, 'failure')], 9), 6);
  assert.equal(comecoDaQueda([r(8, 'success')], 9), 9); assert.equal(comecoDaQueda([r(8, 'failure', 'outro'), r(10, 'failure')], 9), 9); assert.equal(comecoDaQueda(undefined, 9), 9);
  assert.deepEqual(mensagem('x/y').to, [PARA]); assert.equal(JSON.stringify(mensagem('x/y')), JSON.stringify(mensagem('x/y')), 'com a mesma chave, o Resend quer o mesmo texto');
});
{
  const pedidos = [], ok = j => ({ ok: true, status: 200, json: async () => j });
  const rodar = (env, lista = () => ok({ workflow_runs: [{ id: 6, conclusion: 'failure', head_branch: 'main' }] }), resend = () => ok({ id: 'x' })) => { pedidos.length = 0;
    return avisar({ GITHUB_REPOSITORY: 'x/y', GITHUB_RUN_ID: '9', ...env }, async (url, o) => { pedidos.push({ url, o }); return url.includes('resend') ? resend() : lista(); }); };
  assert.match(await rodar({}), /sem o segredo/); assert.equal(pedidos.length, 0, 'sem o segredo, nenhum pedido');
  await rodar({ RESEND_API_KEY: 'inventada' });
  assert.equal(pedidos[1].o.headers['idempotency-key'], 'no-ar-6'); assert.ok(!pedidos[1].o.body.includes('inventada')); assert.ok(!JSON.stringify(pedidos[0]).includes('inventada'), 'a chave só vai ao Resend');
  await rodar({ RESEND_API_KEY: 'inventada' }, () => ({ ok: false, status: 500 })); assert.match(pedidos[1].o.headers['idempotency-key'], /^no-ar-dia-\d{4}-\d\d-\d\d$/);
  await assert.rejects(rodar({ RESEND_API_KEY: 'inventada' }, undefined, () => ({ ok: false, status: 401 })), /HTTP 401/);
  n++; console.log('✅ o e-mail de emergência: sem o segredo, nada; com ele, uma chave por queda');
}
caso('a Action: o e-mail quando a conferência terminou vermelha, e só na main (DEC-626)', () => {
  const y = fs.readFileSync('.github/workflows/no-ar.yml', 'utf8'), job = y.split('\n  avisar:\n')[1];
  assert.match(job, /needs: \[conferir, conferir_2, conferir_3, conferir_4\]/);
  assert.match(job, /!cancelled\(\) && github\.ref == 'refs\/heads\/main'\s+&& contains\(needs\.\*\.result, 'failure'\) \}\}/);
  // A expressão de verdade, com os resultados de cada caso; a máquina que só não conectou termina verde.
  const expr = /if: >-\s+\$\{\{([\s\S]*?)\}\}/.exec(job)[1].replace(/needs\.\*\.result/g, 'res');
  const avisa = (res, ref = 'refs/heads/main', cancelada = false) => new Function('res', 'github', 'cancelled', 'contains', 'return (' + expr + ')')(res, { ref }, () => cancelada, (l, v) => l.includes(v));
  assert.equal(avisa(['success', 'success', 'success', 'failure']), true, 'o n8n totalmente fora: 1 a 3 sem conexão, e a 4 vermelha');
  assert.equal(avisa(['success', 'success', 'skipped', 'skipped']), false, 'a 1 sem conexão, e a 2 verde');
  assert.equal(avisa(['failure', 'skipped', 'skipped', 'skipped']), true, 'conectou, e o banco ou o 22 está fora'); assert.equal(avisa(['success', 'failure', 'skipped', 'skipped']), true, 'a 2 conectou e achou o problema');
  assert.equal(avisa(['success', 'skipped', 'skipped', 'skipped']), false, 'tudo no ar'); assert.equal(avisa(['failure', 'skipped', 'skipped', 'skipped'], 'refs/heads/outro'), false); assert.equal(avisa(['failure', 'skipped', 'skipped', 'skipped'], undefined, true), false, 'cancelada');
  assert.match(job, /RESEND_API_KEY: \$\{\{ secrets\.RESEND_API_KEY \}\}/); assert.doesNotMatch(y.split('\n  avisar:\n')[0], /secrets\.RESEND/);
});
console.log(`${n} casos.`);
