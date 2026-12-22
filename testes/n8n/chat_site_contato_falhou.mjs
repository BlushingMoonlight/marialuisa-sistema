// Teste do 98 inteiro com os nós trocados por respostas inventadas (DEC-538): o contato que não entra abre a falha de lead, a
// pessoa recebe a resposta de sempre, e a prova de cada falha só roda quando ela passou de verdade. O $('nó').first() sem número
// segue a regra do n8n (WorkflowDataProxy): a saída do primeiro caminho achado de volta até o nó, que pode ser a de erro.
// Dados inventados. Rodar: node testes/n8n/chat_site_contato_falhou.mjs
import fs from 'node:fs'; import crypto from 'node:crypto'; import assert from 'node:assert/strict';
const w = JSON.parse(fs.readFileSync(new URL('../../n8n/98 - API - Chat do site da AVX.json', import.meta.url), 'utf8'));
const NO = Object.fromEntries(w.nodes.map(n => [n.name, n]));
const ENTRA = {};
for (const [de, c] of Object.entries(w.connections)) c.main.forEach((o, i) => (o || []).forEach(x => (ENTRA[x.node] = ENTRA[x.node] || []).push([de, i])));
const saidaAte = (no, pai, vistos = []) => {
  if (!ENTRA[no] || vistos.includes(no)) return undefined;
  vistos.push(no);
  for (const [de, i] of ENTRA[no]) {
    if (de === pai) return i;
    if (vistos.includes(de)) continue;
    const r = saidaAte(de, pai, vistos);
    if (r !== undefined) return r;
  }
};
// Roda o caminho da pessoa. banco e ia: a resposta de cada nó trocado; o Error cai na saída de erro.
function rodar(trocas, pedido = {}) {
  const dados = {}, ordem = [], fim = { respondeu: null, alerta: null, sinal: null, tentativas: {} };
  const $ = ativo => nome => ({ get isExecuted() { return !!dados[nome]; },
    first: b => { if (!dados[nome]) throw new Error('não rodou: ' + nome); return (dados[nome][b ?? saidaAte(ativo, nome) ?? 0] || [])[0]; } });
  // Na expressão, o n8n engole o TypeError e devolve vazio; no código, ele derruba o nó.
  const valor = (no, e, json) => { if (typeof e !== 'string' || !e.startsWith('=')) return e;
    try { return new Function('$', '$json', '$execution', 'return ' + e.replace(/^=\{\{/, '').replace(/\}\}$/, ''))($(no), json, { id: 'e1' }); }
    catch (x) { if (x instanceof TypeError) return undefined; throw x; } };
  const passa = (no, c, json) => c.conditions.every(k => { const v = valor(no, k.leftValue, json);
    return k.operator.type === 'boolean' ? v === true || v === 'true' : v === valor(no, k.rightValue, json); });
  const fila = [['Webhook (chat do site)', { headers: { 'x-avx-origem': 'avx-site-2026' }, body: { mensagem: 'oi', modo: 'maria', politica_versao: '2026-12-v1', ...pedido } }]];
  while (fila.length) {
    const [nome, json] = fila.shift(), n = NO[nome], tipo = n.type.split('.').pop(), P = n.parameters;
    ordem.push(nome); let sai = [[], []];
    const um = v => { sai = [[{ json: v }], []]; };
    try {
      if (nome in trocas) { fim.tentativas[nome] = n.retryOnFail ? n.maxTries : 1; if (trocas[nome] instanceof Error) throw trocas[nome]; um(trocas[nome]); }
      else if (tipo === 'code') um(new Function('$', '$input', '$env', 'require', P.jsCode)($(nome), { first: () => ({ json }) }, { ML_HMAC_CHAVE: 'inventada' }, () => crypto)[0].json);
      else if (tipo === 'if') { const ok = passa(nome, P.conditions, json); sai = ok ? [[{ json }], []] : [[], [{ json }]]; }
      else if (tipo === 'switch') { const i = P.rules.values.findIndex(r => passa(nome, r.conditions, json)); sai = P.rules.values.map((_, k) => k === i ? [{ json }] : []); }
      else if (tipo === 'respondToWebhook') { assert.equal(fim.respondeu, null, 'respondeu duas vezes'); fim.respondeu = nome; um(json); }
      else if (tipo === 'stopAndError') { fim.alerta = { nome, texto: valor(nome, P.errorMessage, json) }; dados[nome] = sai; continue; }
      else if (nome === 'Anotar que rodou bem') { fim.sinal = JSON.parse(valor(nome, P.options.queryReplacement, json)[1]).rodaram; um(json); }
      else if (tipo === 'webhook' || tipo === 'noOp') um(json);
      else throw new Error('nó sem troca no teste: ' + nome);
    } catch (x) {
      if (n.onError !== 'continueErrorOutput') { fim.caiu = nome + ': ' + x.message; break; }
      sai = [[], [{ json: { error: x.message } }]];
    }
    dados[nome] = sai;
    ((w.connections[nome] || {}).main || []).forEach((o, i) => { if ((sai[i] || []).length) for (const x of o || []) fila.push([x.node, sai[i][0].json]); });
  }
  return { ...fim, ordem };
}
const registrar = contato => ({ r: { resultado: 'ok', conversa: 'c1', mensagem: '2', ...(contato ? { contato } : {}) }, ia: { conhecimento: 'c', manual: 'm' }, ctx: null });
const email = { email: 'pessoa@exemplo.com.br' };
const normal = (contato, mais = {}) => ({ 'Registrar a mensagem': registrar(contato), 'Gravar o contato': { k: { resultado: 'ok' } }, 'Ler o histórico': { h: [], parar: null },
  'Perguntar à IA (06)': { ok: true, r: { fala: 'Oi', sobre_chamar: 'nenhum' }, custo_reais: 0.01 }, 'Conferir a saída': { o: { fala: 'Oi' }, s: { ok: true } },
  'Gravar a resposta': { g: { resultado: 'ok' } }, 'Devolver a vez': { ok: true }, ...mais });
let n = 0; const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

caso('sem contato, a "Gravar o contato" não roda e não conta como prova; com contato, roda e conta', () => {
  const sem = rodar(normal(null)), com = rodar(normal(email));
  for (const r of [sem, com]) { assert.equal(r.respondeu, 'Responder (fala)'); assert.equal(r.alerta, null); assert.equal(r.caiu, undefined); }
  assert.ok(sem.sinal.length && !sem.sinal.includes('Gravar o contato'), 'o vazio provou');
  assert.ok(com.sinal.includes('Gravar o contato'), 'o contato gravado não provou');
  // Sem a versão da Política, o contato não vai ao banco, como antes, e não é falha.
  const p = rodar(normal(email), { politica_versao: '' });
  assert.ok(!p.ordem.includes('Gravar o contato') && p.alerta === null && p.respondeu === 'Responder (fala)');
});
caso('o "Montar o contato" que cai abre a falha de lead, sem o contato no erro, e a pessoa recebe a resposta de sempre', () => {
  const r = rodar(normal(email, { 'Montar o contato': new Error('sem_chave_hmac pessoa@exemplo.com.br') }));
  assert.equal(r.respondeu, 'Responder (fala)'); assert.equal(r.sinal, null); assert.equal(r.tentativas['Montar o contato'], 3);
  assert.deepEqual(r.alerta, { nome: 'Parar com alerta (contato)', texto: 'chat_site_contato_montar' });
  // Sem contato na mensagem, ninguém ficou para trás.
  const v = rodar(normal(null, { 'Montar o contato': new Error('x') }));
  assert.equal(v.alerta, null); assert.ok(!v.sinal.includes('Gravar o contato'));
});
caso('o banco que cai, ou recusa, na "Gravar o contato" também abre a falha', () => {
  const caiu = rodar(normal(email, { 'Gravar o contato': new Error('sem conexão') }));
  assert.equal(caiu.respondeu, 'Responder (fala)'); assert.equal(caiu.sinal, null); assert.equal(caiu.alerta?.texto, 'chat_site_contato_banco');
  assert.equal(rodar(normal(email, { 'Gravar o contato': { k: { resultado: 'erro', campo: 'evento' } } })).alerta?.texto, 'chat_site_contato_evento');
});
caso('o contato e a IA que falham na mesma mensagem: o contato avisa primeiro, e a falha só da IA continua avisando (DEC-540)', () => {
  for (const cai of ['Montar o contato', 'Gravar o contato']) {
    const r = rodar(normal(email, { [cai]: new Error('x'), 'Perguntar à IA (06)': new Error('x') }));
    assert.equal(r.respondeu, 'Responder (IA fora do ar)'); assert.equal(r.alerta?.nome, 'Parar com alerta (contato)', cai); assert.equal(r.sinal, null);
  }
  assert.equal(rodar(normal(email, { 'Perguntar à IA (06)': new Error('x') })).alerta?.nome, 'Parar com alerta (IA)');
});
caso('a frase fixa do "não me chamem" grava a resposta sem a IA, e não prova a falha da IA', () => {
  const fixa = rodar(normal(null, { 'Ler o histórico': { h: [], parar: 'parar' } })).sinal, ia = rodar(normal(null)).sinal;
  assert.ok(fixa.includes('Gravar a resposta') && !fixa.includes('Perguntar à IA (06)'));
  assert.ok(ia.includes('Gravar a resposta') && ia.includes('Perguntar à IA (06)'));
});
caso('sem a fala, a pessoa recebe o código certo: a verba, a IA fora, a fala segurada e o banco', () => {
  const r = mais => rodar(normal(null, mais));
  const verba = r({ 'Perguntar à IA (06)': { ok: false, motivo: 'teto_de_verba' } });
  assert.equal(verba.respondeu, 'Responder (verba)', verba.caiu); assert.equal(verba.alerta, null);
  assert.equal(r({ 'Conferir a saída': { o: { fala: 'x' }, s: { ok: false } } }).respondeu, 'Responder (segurou)');
  const parada = r({ 'Perguntar à IA (06)': { ok: false, motivo: 'ia_parada' } });
  assert.equal(parada.respondeu, 'Responder (IA fora do ar)'); assert.equal(parada.alerta, null);
  for (const [no, texto] of [['Perguntar à IA (06)', 'chat_site_ia_subworkflow'], ['Ler o histórico', 'chat_site_ia_banco'], ['Conferir a saída', 'chat_site_ia_banco'], ['Gravar a resposta', 'chat_site_ia_banco']]) {
    const f = r({ [no]: new Error('caiu') });
    assert.equal(f.respondeu, 'Responder (IA fora do ar)', no); assert.deepEqual(f.alerta, { nome: 'Parar com alerta (IA)', texto }, no);
  }
});
console.log(`O contato do chat do site: ${n} casos certos.`);
