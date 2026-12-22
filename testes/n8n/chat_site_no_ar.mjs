// Teste do 98: o site pergunta se a conversa está no ar (DEC-541, trava 136). Só { modo: "estado" }, com a mesma origem e o
// mesmo HMAC do endereço da mensagem; nada mais entra, e a resposta sai sem a "Registrar a mensagem" nem a IA. E o mordomo
// nunca passa de 10 ações por pedido (trava 137). Dados inventados. Rodar: node testes/n8n/chat_site_no_ar.mjs
import fs from 'node:fs'; import crypto from 'node:crypto'; import assert from 'node:assert/strict';
const w = JSON.parse(fs.readFileSync(new URL('../../n8n/98 - API - Chat do site da AVX.json', import.meta.url), 'utf8'));
const no = n => w.nodes.find(x => x.name === n).parameters;
const conferir = (body, origem = 'avx-site-2026') => new Function('$input', '$env', 'require', no('Conferir o pedido').jsCode)(
  { first: () => ({ json: { headers: { 'x-avx-origem': origem, 'x-forwarded-for': '203.0.113.9, 198.51.100.7' }, body } }) }, { ML_HMAC_CHAVE: 'inventada' }, () => crypto)[0].json;
const estado = conferir({ modo: 'estado' }), mensagem = conferir({ modo: 'maria', mensagem: 'oi' });
assert.equal(estado.caminho, 'estado'); assert.match(estado.endereco_hash, /^[0-9a-f]{64}$/);
assert.equal(estado.endereco_hash, mensagem.endereco_hash, 'o limite por endereço não é o mesmo');
assert.deepEqual(Object.keys(estado).sort(), ['caminho', 'endereco_hash']);
assert.equal(conferir({ modo: 'estado' }, 'outro').caminho, 'recusar');
for (const a of [{ mensagem: 'oi' }, { conversa: 'x' }, { outro: 1 }]) assert.equal(conferir({ modo: 'estado', ...a }).caminho, 'recusar', JSON.stringify(a));
const i = no('Qual caminho?').rules.values.findIndex(r => r.conditions.conditions[0].rightValue === 'estado');
const para = (n, k) => w.connections[n].main[k].map(x => x.node);
assert.deepEqual(para('Qual caminho?', i), ['Ver se está no ar']);
assert.deepEqual([para('Ver se está no ar', 0), para('Ver se está no ar', 1)], [['Responder (estado)'], ['Responder (estado)']]);
assert.ok(!w.connections['Responder (estado)'], 'a resposta do estado segue para outro nó');
const corpo = j => JSON.parse(new Function('$json', 'return ' + no('Responder (estado)').responseBody.replace(/^=\{\{/, '').replace(/\}\}$/, ''))(j));
for (const e of ['ligado', 'desligado', 'limite']) assert.deepEqual(corpo({ estado: e, mordomo: false }), { codigo: e, mordomo: false });
// O mordomo só com o avx.mordomo_demo, e nunca com a conversa fora do ar.
assert.deepEqual(corpo({ estado: 'ligado', mordomo: true }), { codigo: 'ligado', mordomo: true });
for (const e of ['desligado', 'limite']) assert.equal(corpo({ estado: e, mordomo: true }).mordomo, false);
assert.deepEqual(corpo({ error: 'sem conexão' }), { codigo: 'indisponivel', mordomo: false });
assert.match(no('Ver se está no ar').query, /ml\.chat_site_ligado\('mordomo'\) AS mordomo/);
console.log('✅ o 98 diz se a conversa está no ar, sem gravar e sem a IA');

// O contato deixado na demonstração: o mesmo caminho do chat (a "Montar o contato" não olha o modo), e o mordomo confirma.
// Só quando ele foi gravado: com número inválido, limite ou falha, ele nunca diz que a equipe recebeu, e indica o formulário.
const regras = (texto, gravar) => new Function('$', '$input', no('Montar o pedido').jsCode)(n => ({ isExecuted: n !== 'Gravar o contato' || gravar !== undefined,
  first: () => n === 'Gravar o contato' ? (gravar ? { json: { k: gravar } } : undefined) : { json: n === 'Registrar a mensagem'
    ? { r: { conversa: 'c1', mensagem: '2', texto }, ia: { conhecimento: 'c' }, ctx: null } : { modo: 'mordomo' } } }), { first: () => ({ json: { h: [{ quem: 'pessoa', texto }], parar: null } }) })[0].json.regras;
const DEU = 'Falem comigo: [contato recebido]', RECEBEU = /já o recebeu: agradeça uma vez, diga que a equipe da AVX vai falar com ela/;
assert.match(regras(DEU, { resultado: 'ok' }), RECEBEU); assert.match(regras(DEU, { resultado: 'ok' }), /Nunca peça contato/);
// O número inválido nem chega à "Gravar o contato"; o null é a gravação que caiu.
for (const g of [undefined, null, { resultado: 'erro', campo: 'evento' }, { resultado: 'limite', codigo: 'pessoa' }, { resultado: 'desligado' }]) {
  const t = regras(DEU, g); assert.doesNotMatch(t, RECEBEU, JSON.stringify(g)); assert.match(t, /NÃO foi registrado.*formulário do site/, JSON.stringify(g));
}
assert.match(regras(DEU, { resultado: 'ja_recebido' }), /já tem o contato que a pessoa deixou antes.*formulário/); assert.doesNotMatch(regras(DEU, { resultado: 'ja_recebido' }), RECEBEU);
assert.doesNotMatch(regras('acende a luz'), /já o recebeu|NÃO foi registrado/);
assert.ok(!/modo/.test(no('Montar o contato').jsCode), 'o contato passou a depender do modo');
console.log('✅ o contato deixado na demonstração segue o caminho do chat, e o mordomo confirma');

// O "não me chamem" na demonstração (DEC-548): quem decide é o banco, e a frase é a fixa, sem a IA.
const parou = new Function('$', '$input', no('Montar o pedido').jsCode)(n => ({ first: () => ({ json: n === 'Registrar a mensagem'
  ? { r: { conversa: 'c1', mensagem: '2' }, ia: { conhecimento: 'c' }, ctx: null } : { modo: 'mordomo' } }) }), { first: () => ({ json: { h: [], parar: 'parar' } }) })[0].json;
assert.ok(parou.parar === true && parou.tem_ia === false && /não vai chamar você/.test(parou.r.fala));

// A limpeza de hora em hora (DEC-547): no gatilho que o 01 já tem, e a de madrugada do 02 continua, com o alarme dela.
const ler = f => JSON.parse(fs.readFileSync(new URL('../../n8n/' + f, import.meta.url), 'utf8'));
const y = (w, n) => w.nodes.find(x => x.name === n).position[1];
const w01 = ler('01 - Sistema - Falhas.json'), w02 = ler('02 - Sistema - Limpeza.json');
const hora = w01.nodes.find(x => x.name === 'De hora em hora').parameters.rule.interval[0];
assert.equal(hora.field, 'hours'); assert.equal(hora.hoursInterval, 1);
assert.ok(w01.connections['De hora em hora'].main[0].some(x => x.node === 'Apagar as conversas vencidas do site'));
assert.match(w01.nodes.find(x => x.name === 'Apagar as conversas vencidas do site').parameters.query, /SELECT ml\.chat_site_limpar\(\)/);
assert.ok(w02.nodes.some(x => /ml\.chat_site_limpar\(\)/.test((x.parameters || {}).query || '')) && w02.settings.errorWorkflow);
assert.ok(y(w01, 'Apagar as conversas vencidas do site') > y(w01, 'Perguntar ao banco'), 'a limpeza roda antes de o 01 perguntar ao banco');
console.log('✅ a conversa vencida do site sai de hora em hora');

const acoes = Array.from({ length: 14 }, (_, k) => ({ tipo: 'luz', comodo: 'sala', valor: k }));
const resposta = new Function('$', '$input', no('Ver a resposta').jsCode)(() => ({ first: () => ({ json: { conversa: 'c1', mensagem: '2', modo: 'mordomo', comodos: ['sala'], cenas: [] } }) }),
  { first: () => ({ json: { ok: true, r: { fala: 'Pronto.', acoes }, custo_reais: 0.01 } }) })[0].json;
assert.equal(resposta.ok, true); assert.deepEqual(resposta.acoes, acoes.slice(0, 10), 'passou de 10 ações');
console.log('✅ o mordomo: 14 ações pedidas pela IA viram 10');
