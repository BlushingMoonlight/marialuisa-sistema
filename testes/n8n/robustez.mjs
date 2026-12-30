// Teste: o 30 avisa com o banco fora, o 22 guarda o id da Evolution e o LID, e o 20 casa o LID do mesmo jeito (DEC-120).
// Roda os nós de código de verdade, com o resto de mentira. Roda na Action "Conferir n8n e SQL" e no computador:
// node testes/n8n/robustez.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import crypto from 'node:crypto';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input, $env = {}) => new Function('$', '$input', '$env', 'require', js)($, $input, $env, require);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

// 1. O 30 com o banco fora.
const w30 = ler('30 - Avisos - Avisar o Jean');
caso('o 30: o primeiro nó do banco segue com o erro, e o "Ver o canal" manda pelo e-mail quando o banco falha', () => {
  assert.equal(no(w30, 'Ler o nome da missão').onError, 'continueRegularOutput');
  assert.equal(no(w30, 'Ver o canal').onError, 'continueErrorOutput');
  assert.equal(w30.connections['Ver o canal'].main[1][0].node, 'Mandar por e-mail');
});
caso('o 30: com o banco fora, o aviso é montado sem o nome da missão', () => {
  const js = no(w30, 'Montar o aviso').parameters.jsCode;
  const $ = nome => ({ 'Receber o aviso': mk({ evento: 'numero_caiu', missao_id: '', detalhe: '' }) })[nome];
  const r = rodar(js, $, mk({ error: { message: 'connect ECONNREFUSED' } }))[0].json;
  assert.match(r.texto, /O meu número caiu/);
  const r2 = rodar(js, nome => ({ 'Receber o aviso': mk({ evento: 'quer_fechar', missao_id: '7', detalhe: '' }) })[nome], mk({ error: { message: 'x' } }))[0].json;
  assert.match(r2.texto, /^Numa missão, um contato quer fechar/);
});

// 2. O 22 guarda o id da Evolution e o LID; o 20 embaralha o LID do mesmo jeito.
const chave = 'chave-de-teste';
const w22 = ler('22 - Conversas - Enviar');
const w20 = ler('20 - Conversas - Receber mensagem');
caso('o 22: a mensagem fica reservada antes de ir à Evolution, e o erro leva só o código, a mensagem e o status', () => {
  assert.match(no(w22, 'Conferir antes de mandar').parameters.query, /ml\.reservar_envio/);
  // O envio passa pelo 25 (DEC-261); o "Saiu pelo WhatsApp?" separa o que saiu da falha, como antes.
  assert.equal(w22.connections['Mandar pelo WhatsApp (25)'].main[0][0].node, 'Saiu pelo WhatsApp?');
  assert.equal(w22.connections['Saiu pelo WhatsApp?'].main[0][0].node, 'Ler a resposta do envio');
  assert.equal(w22.connections['Saiu pelo WhatsApp?'].main[1][0].node, 'Anotar a falha');
  const q = no(w22, 'Anotar a falha').parameters.options.queryReplacement;
  assert.match(q, /\.code/); assert.match(q, /\.status/); assert.doesNotMatch(q, /JSON\.stringify/);
});
caso('o 22 e o 20 embaralham o LID do mesmo jeito, e o 20 o casa antes de avisar', () => {
  const r = rodar(no(w22, 'Ler a resposta do envio').parameters.jsCode, () => null, mk({ key: { id: 'ABC123', remoteJid: '123456789@lid' } }), { ML_HMAC_CHAVE: chave })[0].json;
  assert.equal(r.evolution_id, 'ABC123');
  assert.equal(r.lid_hmac, crypto.createHmac('sha256', chave).update('lid:123456789').digest('hex'));
  const sem = rodar(no(w22, 'Ler a resposta do envio').parameters.jsCode, () => null, mk({ key: { id: 'X1', remoteJid: 'contato' + '@s.whatsapp.net' } }), { ML_HMAC_CHAVE: chave })[0].json;
  assert.equal(sem.lid_hmac, '');
  const alt = rodar(no(w22, 'Ler a resposta do envio').parameters.jsCode, () => null, mk({ key: { id: 'X2', remoteJid: 'contato' + '@s.whatsapp.net', remoteJidAlt: '123456789@lid' } }), { ML_HMAC_CHAVE: chave })[0].json;
  assert.equal(alt.lid_hmac, r.lid_hmac);
  const l = rodar(no(w20, 'Ler a mensagem').parameters.jsCode, () => null,
    mk({ body: { event: 'messages.upsert', instance: 'maria-luisa', data: { key: { remoteJid: '123456789@lid', fromMe: false }, message: { conversation: 'PARE' } } } }))[0].json;
  assert.equal(l.lid, '123456789'); assert.equal(l.pessoa, '');
  const hm = rodar(no(w20, 'Calcular o HMAC').parameters.jsCode, nome => ({ 'Ler a mensagem': mk(l) })[nome], mk({ pessoa: null, jean: null, citados: [] }), { ML_HMAC_CHAVE: chave })[0].json;
  assert.equal(hm.sem_numero, true); assert.equal(hm.hmac_lid, r.lid_hmac);
  assert.equal(w20.connections['Sem o número?'].main[0][0].node, 'Casar pelo LID');
  assert.equal(w20.connections['Casou com um contato?'].main[0][0].node, 'Seguir com o contato do LID');
  assert.equal(w20.connections['Seguir com o contato do LID'].main[0][0].node, 'Decidir');
  const seg = rodar(no(w20, 'Seguir com o contato do LID').parameters.jsCode, nome => ({ 'Calcular o HMAC': mk(hm) })[nome], mk({ numero: 'a'.repeat(64) }))[0].json;
  // O aviso do dia só é anotado quando o LID não casou.
  assert.equal(w20.connections['Casou com um contato?'].main[1][0].node, 'Anotar o aviso do dia');
  assert.doesNotMatch(no(w20, 'Casar pelo LID').parameters.query, /avisar_sem_numero/);
  assert.equal(seg.hmac_pessoa, 'a'.repeat(64)); assert.equal(seg.hmac_conversa, 'a'.repeat(64)); assert.equal(seg.sem_numero, false);
});
console.log(`Robustez: ${n} casos certos.`);
