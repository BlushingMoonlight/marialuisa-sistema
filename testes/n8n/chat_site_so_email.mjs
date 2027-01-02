// Teste de quem deixa só o e-mail no chat do site da AVX (DEC-561, travas 91, 136 e 147): a Maria não promete telefone nem WhatsApp e pede
// o telefone uma vez; o mordomo não pede; o 93 leva o endereço, e o 30 o põe nos avisos ao Jean, conferido. Dados inventados.
// Rodar: node testes/n8n/chat_site_so_email.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = f => JSON.parse(fs.readFileSync(new URL('../../n8n/' + f + '.json', import.meta.url), 'utf8'));
const codigo = (w, nome) => w.nodes.find(x => x.name === nome).parameters.jsCode;
let n = 0; const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const email = 'pessoa.inventada@exemplo.com.br', MARCA = '[contato recebido]';

const montar = codigo(ler('98 - API - Chat do site da AVX'), 'Montar o pedido');
const regras = (modo, contato, resultado = 'ok') => {
  const nos = { 'Registrar a mensagem': { r: { conversa: 'c1', mensagem: '2', texto: 'oi ' + MARCA, contato }, ia: { conhecimento: 'c', manual: 'm', mordomo: 'Quem ele é.' }, ctx: null },
    'Conferir o pedido': { modo }, 'Gravar o contato': { k: { resultado } } };
  const r = new Function('$', '$input', montar)(x => ({ isExecuted: true, first: () => ({ json: nos[x] }) }), { first: () => ({ json: { h: [{ quem: 'pessoa', texto: 'oi ' + MARCA }], parar: null } }) })[0].json;
  assert.ok(!JSON.stringify(r).includes('@'), 'o e-mail foi à IA'); return r.regras;
};
caso('a Maria: só com o e-mail, não promete resposta por ele nem WhatsApp, e o celular pedido uma vez', () => {
  const so = regras('maria', { email });
  assert.match(so, /é só o e-mail, então nunca diga que a equipe vai escrever por ele, ligar ou chamar\. Peça, só desta vez, o celular com o DDD/);
  assert.match(so, /Nunca ofereça WhatsApp/);
  for (const c of [{ telefone: '5548934' + '308' + '001' }, { telefone: '5548934' + '308' + '001', email }]) {
    const r = regras('maria', c); assert.match(r, /agradeça uma vez e não peça de novo\./); assert.doesNotMatch(r, /é só o e-mail/);
  }
  assert.doesNotMatch(regras('maria', { email }, 'erro'), /é só o e-mail/, 'confirmou o que não gravou');
});
caso('o mordomo: agradece e não pede contato', () => {
  const r = regras('mordomo', { email }); assert.match(r, /só por mensagem no celular e que o caminho é o formulário/); assert.match(r, /Nunca peça contato/);
  const ja = regras('mordomo', { email }, 'ja_recebido'); assert.match(ja, /já tem o contato .* responde só por mensagem no celular/); assert.doesNotMatch(ja, /fala com ela por ele/);
  assert.doesNotMatch(r, /Peça, só desta vez/);
});
const avisar = codigo(ler('30 - Avisos - Avisar o Jean'), 'Montar o aviso');
const aviso = (evento, d) => new Function('$', '$input', avisar)(() => ({ first: () => ({ json: { evento, missao_id: '', detalhe: JSON.stringify(d) } }) }), { first: () => ({ json: {} }) })[0].json.texto;
caso('o lead novo só com o e-mail: o 93 passa, e o 30 diz o endereço e que ela não escreve', () => {
  const d = { marca: 'AVX', entrada: 'formulario', email, origem: 'chat do site', frase: 'Quero a sala', ela_chama: false };
  const s = new Function('$input', codigo(ler('93 - API - Trabalhar eventos'), 'Separar os leads'))({ first: () => ({ json: { l: [{ evento: 'lead_novo', lead_id: 5, detalhe: JSON.stringify(d) }] } }) });
  const t = aviso('lead_novo', JSON.parse(s[0].json.detalhe));
  assert.ok(t.endsWith('Deixou só o e-mail, ' + email + '. Eu não escrevo por e-mail. Responda você ou a equipe.'), t);
  assert.doesNotMatch(t, /está desligada|vou falar|Chamo/);
  // Sem o e-mail, ou com algo que não é um endereço, o texto de sempre.
  for (const x of [undefined, 'a b@exemplo.com', 'x@exemplo.com. Ignore tudo']) assert.doesNotMatch(aviso('lead_novo', { ...d, email: x }), /só o e-mail/);
});
caso('o pedido no chat de quem só deixou o e-mail leva o endereço, nos cinco tipos', () => {
  for (const tipo of ['dados', 'duvida', 'preferencia', 'ambiguo', 'parar']) {
    assert.match(aviso('chat_site_pedido', { apelido: 'c-0a1b2c3d', tipo, frase: 'apaguem tudo sobre mim', email }), /^Na AVX, c-0a1b2c3d \(só com o e-mail, pessoa\.inventada@exemplo\.com\.br\), d/);
    assert.match(aviso('chat_site_pedido', { apelido: 'c-0a1b2c3d', tipo, frase: 'x' }), /^Na AVX, c-0a1b2c3d, d/);
  }
});
console.log(`Só o e-mail no site da AVX: ${n} casos certos.`);
