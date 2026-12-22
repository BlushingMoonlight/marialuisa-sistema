// Teste: a porta do painel de TV no n8n (o 84; DEC-282; travas 70 e 94). O n8n faz o SHA-256 do que chega e nunca
// manda o valor em texto ao banco; só chama a ml.painel_pedido; o código vai só ao número do Jean, pelo 25, e nunca
// volta à página; com o WhatsApp fora, a página ouve "espere"; o caminho fica guardado (DEC-071); as execuções não
// guardam nada e o 84 nunca é MCP; o webhook aceita só a origem da página (DEC-296). Dados inventados. Roda na Action
// "Conferir n8n e SQL" e no computador:
// node testes/n8n/painel.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import crypto from 'node:crypto';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const w = JSON.parse(fs.readFileSync('n8n/84 - Empresa - Painel de TV.json', 'utf8'));
const no = nome => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const liga = (de, saida = 0) => ((w.connections[de] || {}).main || [])[saida]?.map(c => c.node) || [];
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }] });
const rodar = (js, nos, entrada) => new Function('$', '$input', 'require', js)(n => { if (!nos[n]) throw new Error('nó não rodou'); return nos[n]; }, mk(entrada), require);
const sha = s => crypto.createHash('sha256').update(s).digest('hex');
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const conferir = b => rodar(no('Conferir o pedido').parameters.jsCode, {}, { body: b })[0].json;
const T = 'ab'.repeat(32);

caso('o pedido: só o SHA-256 vai ao banco, e o que não confere vira um hash que nunca confere', () => {
  assert.deepEqual(conferir({ acao: 'codigo' }), { acao: 'codigo', hash: '' });
  assert.deepEqual(conferir({ acao: 'entrar', codigo: '123456' }), { acao: 'entrar', hash: sha('123456') });
  assert.deepEqual(conferir({ acao: 'renovar', lembranca: T }), { acao: 'renovar', hash: sha(T) });
  assert.deepEqual(conferir({ acao: 'ler', sessao: T }), { acao: 'ler', hash: sha(T) });
  assert.equal(conferir({ acao: 'entrar', codigo: '12a456' }).hash, sha('nada'));
  assert.equal(conferir({ acao: 'ler', sessao: 'curta' }).hash, sha('nada'));
  assert.equal(conferir({ acao: 'apagar' }).acao, 'nenhuma');
  assert.equal(conferir(undefined).acao, 'nenhuma');
});
caso('o banco: só a porta do painel, com os valores em parâmetros e a credencial do banco', () => {
  const pg = w.nodes.filter(x => /postgres/.test(x.type));
  assert.equal(pg.length, 1);
  assert.equal(pg[0].parameters.query, "SELECT ml.painel_pedido($1, NULLIF($2::text, '')) AS r;");
  assert.equal(pg[0].credentials.postgres.id, '2Qd6m77Bz0e2KvwO');
});
caso('o código vai só ao número do Jean, pelo 25, e nunca volta à página', () => {
  const m = no('Mandar ao Jean (25)');
  assert.equal(m.parameters.workflowId.value, 'nome:25 - Conversas - Falar com a Evolution');
  assert.match(m.parameters.workflowInputs.value.corpo, /number: \$env\.ML_JEAN_WHATSAPP,/);
  assert.deepEqual(liga('Mandar ao Jean?', 0), ['Mandar ao Jean (25)']);
  assert.deepEqual(liga('Mandar ao Jean?', 1), ['Montar a resposta']);
  const resp = (r, envio) => rodar(no('Montar a resposta').parameters.jsCode,
    Object.assign({ 'Atender o painel': mk({ r }) }, envio ? { 'Mandar ao Jean (25)': mk(envio) } : {}), {})[0].json;
  assert.deepEqual(resp({ ok: true, codigo: '654321' }, { key: 'x' }), { ok: true });
  assert.deepEqual(resp({ ok: true, codigo: '654321' }, { evolucao_falhou: true }), { ok: false, motivo: 'espere' });
  assert.deepEqual(resp({ ok: true, codigo: '654321' }), { ok: false, motivo: 'espere' });
  assert.deepEqual(resp({ ok: false, motivo: 'desligado' }), { ok: false, motivo: 'desligado' });
  assert.deepEqual(resp({ ok: true, sessao: T, lembranca: T }), { ok: true, sessao: T, lembranca: T });
  assert.ok(!JSON.stringify(resp({ ok: true, codigo: '654321' }, {})).includes('654321'));
});
caso('o caminho guardado, as execuções sem nada e nunca MCP', () => {
  const g = no('Receber o pedido');
  assert.equal(g.parameters.path, 'caminho-guardado-no-bitwarden');
  assert.equal(g.parameters.httpMethod, 'POST');
  assert.equal(g.parameters.responseMode, 'responseNode');
  assert.equal(w.settings.saveDataSuccessExecution, 'none');
  assert.equal(w.settings.saveDataErrorExecution, 'none');
  assert.equal(w.settings.availableInMCP, false);
});
const { regrasDoGit, perigos } = await import('../../scripts/regras_n8n.mjs');
caso('a origem: só a página do GitHub Pages, e a regra recusa outra origem ou outro workflow (DEC-296)', () => {
  const g = no('Receber o pedido');
  assert.deepEqual(g.parameters.options, { allowedOrigins: 'https://blushingmoonlight.github.io' });
  const todas = x => [...regrasDoGit(x), ...perigos(x)].join(' | ');
  assert.ok(!/origem|hosts_permitidos/.test(todas(w)), todas(w));
  const outra = structuredClone(w); outra.nodes.find(y => y.name === 'Receber o pedido').parameters.options.allowedOrigins = '*';
  assert.match(todas(outra), /aceita a origem \*/);
  const fora = structuredClone(w); fora.nodes.find(y => y.name === 'Receber o pedido').parameters.options.allowedOrigins = 'https://exemplo.invalid';
  assert.match(todas(fora), /aceita a origem https:\/\/exemplo\.invalid/);
  const noutro = structuredClone(w); noutro.name = '83 - Empresa - Outro';
  assert.match(todas(noutro), /aceita a origem/);
});
caso('a credencial do painel (DEC-298): o 84 só com a "(painel)", e ela só no 84 (trava 70)', () => {
  const todas = x => [...regrasDoGit(x), ...perigos(x)].join(' | ');
  assert.ok(!/credencial do painel|não com a do painel/.test(todas(w)), todas(w));
  const geral = structuredClone(w); geral.nodes.find(y => y.name === 'Atender o painel').credentials.postgres = { id: 'WBPjA2uUcyoa1Lpm', name: 'Banco da Maria Luísa' };
  assert.match(todas(geral), /não com a do painel/);
  const noutro = structuredClone(w); noutro.name = '83 - Empresa - Outro';
  assert.match(todas(noutro), /credencial do painel fora do 84/);
});
console.log(`\n${n} casos do painel de TV.`);
