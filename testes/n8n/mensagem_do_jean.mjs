// Teste: só vale como do Jean a mensagem que o WhatsApp entregou direto ao aparelho dela (DEC-649, trava 29). Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/mensagem_do_jean.mjs
import fs from 'node:fs'; import crypto from 'node:crypto'; import assert from 'node:assert/strict';
const w = JSON.parse(fs.readFileSync('n8n/20 - Conversas - Receber mensagem.json', 'utf8'));
const js = nome => w.nodes.find(x => x.name === nome).parameters.jsCode;
const JEAN = '5500900000001', OUTRO = '5500900000002', wa = n => n + '@' + 's.whatsapp.net';
const mk = json => ({ first: () => ({ json }) });
const ler = (message, key) => new Function('$input', js('Ler a mensagem'))(mk({ body: { event: 'messages.upsert', instance: 'maria-luisa',
  data: { key: { remoteJid: wa(JEAN), fromMe: false, id: 'ABC1', ...key }, messageTimestamp: Math.floor(Date.now() / 1000), message } } }));
const calcular = l => new Function('$', '$input', '$env', 'require', js('Calcular o HMAC'))(() => mk(l), mk({ pessoa: l.pessoa, jean: JEAN, citados: [] }), { ML_HMAC_CHAVE: 'k' }, () => crypto);
const passa = (m, key) => { const l = ler(m, key); return l.length ? calcular(l[0].json) : []; };
const joinha = { reactionMessage: { text: '\u{1F44D}', key: { fromMe: true, id: 'DELA1' } } };
const formas = {
  'o texto': { conversation: 'pode' }, 'a resposta citada': { extendedTextMessage: { text: 'pode', contextInfo: { stanzaId: 'X' } } },
  'o áudio': { audioMessage: { seconds: 3, mimetype: 'audio/ogg' }, base64: 'T2dn' }, 'a foto': { imageMessage: { caption: 'guarda', mimetype: 'image/jpeg' }, base64: 'T2dn' },
  'o documento': { documentMessage: { mimetype: 'application/pdf' }, base64: 'T2dn' }, 'o joinha': joinha,
};
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

caso('a mensagem de verdade do Jean vale em toda forma, na conversa comum e na temporária, pelo telefone e pelo LID', () => {
  for (const [nome, m] of Object.entries(formas)) for (const msg of [m, { ephemeralMessage: { message: m } }])
    for (const key of [{ addressingMode: 'pn' }, { addressingMode: 'lid', remoteJid: '99887766@lid', remoteJidAlt: wa(JEAN) }])
      assert.equal(passa(msg, key)[0]?.json.eh_jean, true, nome + ' ' + key.addressingMode);
});
caso('com o número dele e sem a marca da entrega direta, nada vira ordem, e a falha aparece', () => {
  for (const [nome, m] of Object.entries(formas)) for (const key of [{}, { addressingMode: '' }, { addressingMode: null }, { addressingMode: 1 }])
    assert.throws(() => passa(m, key), /^Error: mensagem_do_jean_sem_confirmar$/, nome);
});
caso('a mandada do aparelho dela também precisa da marca', () => {
  const key = { remoteJid: wa(OUTRO), fromMe: true };
  assert.deepEqual(passa({ conversation: 'combinado' }, key), []);
  assert.equal(passa({ conversation: 'combinado' }, { ...key, addressingMode: 'pn' })[0].json.do_aparelho, true);
});
caso('o contato sem a marca continua sendo ouvido, também o "pare", e nunca como o Jean', () => {
  const r = passa({ conversation: 'pare' }, { remoteJid: wa(OUTRO) })[0].json;
  assert.deepEqual([r.eh_jean, r.do_aparelho, r.texto], [false, false, 'pare']);
});
caso('no grupo, o número dele continua sem o papel do Jean', () => {
  for (const extra of [{}, { addressingMode: 'pn' }])
    assert.equal(passa({ conversation: 'pode' }, { remoteJid: '120363000000000001@g.us', participant: wa(JEAN), ...extra })[0].json.eh_jean, false);
});
console.log(`${n} casos passaram.`);
