// Teste: todo e-mail que sai daqui leva a Idempotency-Key do Resend (DEC-622): a mesma no mesmo aviso, outra no aviso novo, e sem dado da
// pessoa. O nó novo que chamar o Resend sem ela, em qualquer workflow, reprova aqui. Sem banco e sem envio.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/email_chave.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import cripto from 'node:crypto';
const todos = fs.readdirSync('n8n').filter(f => f.endsWith('.json')).map(f => JSON.parse(fs.readFileSync('n8n/' + f, 'utf8')));
const ler = n => todos.find(w => w.name.startsWith(n + ' - '));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const mk = o => ({ first: () => ({ json: o }) });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

// O que falta num nó que chama o Resend; null se está certo.
function falta(x) {
  const p = x.parameters || {}, s = JSON.stringify(p);
  if (!/resend\.com/.test(s)) return null;
  if (!/httpRequest$/.test(x.type)) return /httpRequest|\bfetch\(/.test(s) ? 'o Resend só pelo nó de pedido HTTP' : null;
  if ((p.method || 'GET').toUpperCase() !== 'POST') return null;
  const h = p.sendHeaders === true && (p.specifyHeaders || 'keypair') === 'keypair' ? ((p.headerParameters || {}).parameters || []).filter(y => y.name === 'Idempotency-Key') : [];
  if (h.length !== 1 || !/^=\{\{[\s\S]*\}\}$/.test(String(h[0].value || ''))) return 'sem a Idempotency-Key';
  // O n8n avalia o valor de novo a cada tentativa: o relógio ou o sorteio nele dá outra chave, e o e-mail sai duas vezes.
  if (x.retryOnFail && /Date|\$now|random/i.test(h[0].value)) return 'a chave muda a cada tentativa';
  if (/email\b(?!_chave)|telefone|\bnome\b|\.texto|\.corpo/i.test(h[0].value)) return 'a chave com dado da pessoa';
  return null;
}
caso('todo envio pelo Resend leva a chave', () => {
  let envios = 0;
  for (const w of todos) for (const x of w.nodes) {
    assert.equal(falta(x), null, `${w.name}, no nó "${x.name}": ${falta(x)}`);
    if (/httpRequest$/.test(x.type) && /resend\.com/.test(JSON.stringify(x.parameters))) envios++;
  }
  assert.equal(envios, 5, 'os envios de hoje: 3 no 95, 1 no 01 e 1 no 30; mudou, confira a chave do novo e acerte o número');
});
caso('o teste acusa o envio sem a chave, a que muda a cada tentativa e a que leva dado da pessoa', () => {
  const com = (h, o = {}) => ({ type: 'n8n-nodes-base.httpRequest', ...o, parameters: { method: 'POST', url: 'https://api.resend.com/emails', ...h } });
  const chave = value => ({ sendHeaders: true, headerParameters: { parameters: [{ name: 'Idempotency-Key', value }] } });
  assert.equal(falta(com({})), 'sem a Idempotency-Key');
  assert.equal(falta(com({ ...chave("={{ 'a' }}"), sendHeaders: false })), 'sem a Idempotency-Key');
  assert.equal(falta(com(chave(''))), 'sem a Idempotency-Key'); assert.equal(falta(com(chave('fixa'))), 'sem a Idempotency-Key');
  assert.equal(falta(com(chave("={{ 'a-' + Date.now() }}"), { retryOnFail: true })), 'a chave muda a cada tentativa');
  assert.equal(falta(com(chave("={{ 'a-' + $json.telefone }}"))), 'a chave com dado da pessoa');
  assert.equal(falta(com(chave("={{ 'a-' + $execution.id }}"))), null);
  assert.equal(falta({ type: 'n8n-nodes-base.code', parameters: { jsCode: "await this.helpers.httpRequest({ url: 'https://api.resend.com/emails' })" } }), 'o Resend só pelo nó de pedido HTTP');
});
caso('o 95: a chave é o número sorteado da entrada, a mesma nos 3 envios; a entrada nova tem outra', () => {
  const w = ler('95');
  const conferir = extra => { const dados = {}; return new Function('$input', 'require', '$getWorkflowStaticData', no(w, 'Conferir a ficha').parameters.jsCode)(
    mk({ headers: { 'x-avx-origem': 'avx-site-2026' }, body: { name: 'Pessoa Inventada', email: 'pessoa@exemplo.com', phone: '', state: 'SC', city: 'Cidade', subject: 'outro', message: 'Oi', ...extra } }),
    m => { assert.equal(m, 'crypto'); return cripto; }, () => dados)[0].json; };
  const a = conferir(), b = conferir();
  assert.match(a.email_chave, /^ficha-avx-[0-9a-f-]{36}$/); assert.equal(a.email_chave, 'ficha-avx-' + JSON.parse(a.corpo).evento_id);
  assert.notEqual(a.email_chave, b.email_chave);
  const envios = w.nodes.filter(x => x.parameters.url === 'https://api.resend.com/emails'); assert.equal(envios.length, 3);
  for (const x of envios) {
    const chave = new Function('$', 'return ' + x.parameters.headerParameters.parameters[0].value.replace(/^=\{\{|\}\}$/g, ''))(nome => { assert.equal(nome, 'Conferir a ficha'); return mk(a); });
    assert.equal(chave, a.email_chave, x.name);
  }
});
caso('o 01: a chave é a execução que falhou; a mesma falha contada de novo não vira outro e-mail', () => {
  const w = ler('01');
  const montar = d => new Function('$input', '$execution', no(w, 'Montar a falha').parameters.jsCode)(mk(d), { id: '900' })[0].json;
  const chave = d => new Function('$', 'return ' + no(w, 'Mandar por e-mail (falha do 30)').parameters.headerParameters.parameters[0].value.replace(/^=\{\{|\}\}$/g, ''))(() => mk(montar(d)));
  const falha = id => ({ workflow: { name: '30 - Avisos - Avisar o Jean' }, execution: { id, error: { name: 'Erro' }, lastNodeExecuted: 'Montar o aviso' } });
  assert.equal(chave(falha('4312')), 'falha-do-30-4312'); assert.equal(chave(falha('4312')), chave(falha('4312'))); assert.notEqual(chave(falha('4313')), chave(falha('4312')));
  // Sem o número da execução (a falha do gatilho), ou com algo estranho nele, vale a do próprio 01.
  assert.equal(chave({ workflow: { name: '30 - x' }, trigger: { error: { name: 'Erro' } } }), 'falha-do-30-01-900'); assert.equal(chave(falha('a b@c')), 'falha-do-30-01-900');
});
console.log(`A chave dos e-mails: ${n} casos certos.`);
