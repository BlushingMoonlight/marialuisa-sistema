// Teste: a prova do GitHub na porta do conhecimento (o 91; DEC-630, trava 174). Um par de chaves de teste assina o token
// como o GitHub: o certo das duas marcas chega ao banco com a marca nos campos dele, e cada recusa volta sem nada dele.
// De quem é a prova e o que ela pode, o banco decide (testes/banco/364). Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/prova_do_github.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import crypto from 'node:crypto'; import { createRequire } from 'node:module';
import { perigos, CHAVES_DO_GITHUB } from '../../scripts/regras_n8n.mjs';
const require = createRequire(import.meta.url);
let n = 0; const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const w = ler('91 - API - Receber conhecimento'), no = nome => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }) });
const codigo = (nome, entrada, headers) => new Function('$', '$input', 'require', no(nome).parameters.jsCode)(x => { assert.equal(x, 'Receber o conhecimento'); return mk({ headers }); }, mk(entrada), require)[0].json;

const par = () => crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
const boa = par(), outra = par();
const jwks = { keys: [{ ...boa.publicKey.export({ format: 'jwk' }), kid: 'k1', alg: 'RS256', use: 'sig' }] };
const agora = Math.floor(Date.now() / 1000);
const dados = (repo, mais) => ({ iss: 'https://token.actions.githubusercontent.com', aud: 'maria-conhecimento', iat: agora, nbf: agora - 300, exp: agora + 300,
  sub: 'campo-que-nao-segue', repository: 'BlushingMoonlight/' + repo, repository_owner_id: '223376636', ref: 'refs/heads/main', ref_type: 'branch', event_name: 'push',
  job_workflow_ref: `BlushingMoonlight/${repo}/.github/workflows/maria.yml@refs/heads/main`, workflow_ref: `BlushingMoonlight/${repo}/.github/workflows/maria.yml@refs/heads/main`, ...mais });
const b = o => Buffer.from(typeof o === 'string' ? o : JSON.stringify(o)).toString('base64url');
const token = (cl, cab = {}, chave = boa.privateKey) => { const t = b({ alg: 'RS256', typ: 'JWT', kid: 'k1', ...cab }) + '.' + b(cl); return t + '.' + crypto.sign('RSA-SHA256', Buffer.from(t), chave).toString('base64url'); };
const conferir = (t, chaves = jwks) => codigo('Conferir a prova', chaves, { authorization: 'Bearer ' + t }).prova;
const recusa = (t, motivo) => assert.deepEqual(conferir(t), { conferida: false, motivo });

caso('o token certo das duas marcas passa, só com os campos que o banco lê', () => {
  for (const repo of ['rxsync-sistema', 'avxautomacao-website']) {
    const d = dados(repo), t = token(d), p = conferir(t);
    assert.deepEqual(p, { conferida: true, repository: d.repository, repository_owner_id: '223376636', ref: d.ref, ref_type: 'branch', job_workflow_ref: d.job_workflow_ref, workflow_ref: d.workflow_ref, event_name: 'push' });
  }
});
caso('a assinatura: outra chave, chave que o GitHub não publica, outro algoritmo e o token mexido', () => {
  const d = dados('avxautomacao-website');
  recusa(token(d, {}, outra.privateKey), 'assinatura'); recusa(token(d, { kid: 'k2' }), 'assinatura'); recusa(token(d, { kid: undefined }), 'assinatura');
  for (const alg of ['none', 'HS256', 'RS512', undefined]) recusa(token(d, { alg }), 'assinatura');
  const [a, , c] = token(d).split('.'); recusa([a, b(dados('rxsync-sistema')), c].join('.'), 'assinatura');
  // O HS256 com a chave pública no lugar do segredo.
  const h = b({ alg: 'HS256', kid: 'k1' }) + '.' + b(d); recusa(h + '.' + crypto.createHmac('sha256', boa.publicKey.export({ type: 'spki', format: 'pem' })).update(h).digest('base64url'), 'assinatura');
});
caso('o emissor, o destino e o prazo', () => {
  const t = mais => token(dados('avxautomacao-website', mais));
  recusa(t({ iss: 'https://exemplo.invalid' }), 'emissor');
  for (const aud of ['ml-aplicar-sql', 'ml-publicar-manual', 'https://github.com/BlushingMoonlight', undefined, ['maria-conhecimento', 'outro']]) recusa(t({ aud }), 'destino');
  recusa(t({ exp: agora - 120 }), 'vencida'); recusa(t({ exp: undefined }), 'vencida'); recusa(t({ nbf: agora + 600 }), 'vencida'); recusa(t({ nbf: undefined }), 'vencida');
});
caso('o que não é um token: recusa sem quebrar; sem as chaves do GitHub, erro, nunca um sim', () => {
  for (const x of ['', 'a.b', 'a.b.c', 'a.b.c.d', '....', b('null') + '.' + b('null') + '.x', 'x'.repeat(9000), token(dados('avxautomacao-website')) + '=']) recusa(x, 'formato');
  for (const j of [{}, { keys: [] }, { message: 'fora' }]) assert.throws(() => conferir(token(dados('avxautomacao-website')), j), /sem_chaves_do_github/);
});
caso('o caminho: a chave continua como antes; a prova só sem a chave; o token nunca sai do cabeçalho', () => {
  const pedido = headers => codigo('Conferir o pedido', { headers, body: { commit: 'abc1234' } }, headers), t = token(dados('avxautomacao-website'));
  const chave = 'chave-inventada-com-mais-de-32-letras';
  assert.equal(pedido({ authorization: 'Bearer ' + t }).prova, true); assert.equal(pedido({ authorization: 'bearer ' + t, 'x-ml-chave': '' }).prova, true);
  const so = pedido({ 'x-ml-chave': chave }); assert.equal(so.prova, false); assert.equal(so.chave_hash, crypto.createHash('sha256').update(chave).digest('hex'));
  assert.deepEqual(pedido({ 'x-ml-chave': chave, authorization: 'Bearer ' + t }), so, 'com os dois, vale a chave');
  for (const h of [{}, { authorization: 'Basic abc' }, { authorization: '' }]) { const r = pedido(h); assert.equal(r.prova, false); assert.equal(r.chave_hash, ''); }
  assert.ok(!JSON.stringify(pedido({ authorization: 'Bearer ' + t })).includes(t.slice(0, 40))); assert.ok(!JSON.stringify(conferir(t)).includes(t.slice(0, 40)));
  const vai = (de, i = 0) => w.connections[de].main[i].map(x => x.node);
  assert.deepEqual(vai('Conferir o pedido'), ['Veio com a prova do GitHub?']); assert.deepEqual(vai('Veio com a prova do GitHub?'), ['Buscar chaves do GitHub']); assert.deepEqual(vai('Veio com a prova do GitHub?', 1), ['Publicar o conhecimento']);
  assert.deepEqual(vai('Buscar chaves do GitHub'), ['Conferir a prova']); assert.deepEqual(vai('Conferir a prova'), ['Publicar pela prova do GitHub']); assert.deepEqual(vai('Publicar pela prova do GitHub'), ['Responder']);
  assert.ok(!/authorization/i.test(JSON.stringify(w.nodes.filter(x => !['Conferir o pedido', 'Conferir a prova', 'Leia-me'].includes(x.name)))));
  for (const k of ['saveDataSuccessExecution', 'saveDataErrorExecution']) assert.equal(w.settings[k], 'none');
});
caso('o vigia: as chaves só daquele endereço, sem credencial nem corpo, e só no 00, no 03 e no 91', () => {
  for (const x of ['91 - API - Receber conhecimento', '00 - Sistema - Aplicar SQL (GitHub)', '03 - Sistema - Publicar manuais (GitHub)']) assert.deepEqual(perigos(ler(x)), []);
  const reprova = muda => { const c = structuredClone(w); muda(c, c.nodes.find(x => x.name === 'Buscar chaves do GitHub')); assert.ok(perigos(c).some(p => /trava 174/.test(p))); };
  assert.equal(no('Buscar chaves do GitHub').parameters.url, CHAVES_DO_GITHUB);
  reprova((c, x) => { x.parameters.url = 'https://api.openai.com/jwks'; }); reprova((c, x) => { x.parameters.url += '?a={{ $json.corpo }}'; });
  reprova((c, x) => { x.parameters.sendBody = true; }); reprova((c, x) => { x.parameters.sendHeaders = true; }); reprova((c, x) => { x.parameters.options.proxy = 'http://exemplo.invalid'; });
  reprova((c, x) => { x.credentials = { httpHeaderAuth: { id: 'x', name: 'x' } }; }); reprova(c => { c.name = '92 - API - Consultar leads'; });
});
console.log(`A prova do GitHub: ${n} casos certos.`);
