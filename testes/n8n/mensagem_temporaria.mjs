// Teste: a conversa com as mensagens temporárias ligadas (DEC-647, trava 1). A Evolution 2.3.8 entrega o que chega nela dentro de um
// "ephemeralMessage", e o 20 jogava fora sem avisar ninguém, também o "pare". Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/mensagem_temporaria.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const w = JSON.parse(fs.readFileSync('n8n/20 - Conversas - Receber mensagem.json', 'utf8'));
const js = w.nodes.find(x => x.name === 'Ler a mensagem').parameters.jsCode;
const ler = (message, key = {}) => new Function('$input', '$env', 'require', js)({ first: () => ({ json: { body: { event: 'messages.upsert', instance: 'maria-luisa',
  data: { key: { remoteJid: '5500900000000' + '@' + 's.whatsapp.net', fromMe: false, id: 'ABC1', ...key }, pushName: 'Pessoa Inventada', messageTimestamp: Math.floor(Date.now() / 1000), message } } } }) }, {}, () => ({}))[0]?.json;
const temporaria = m => ({ ephemeralMessage: { message: m } });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

caso('o texto da conversa temporária chega igual ao da comum', () => {
  for (const m of [{ conversation: 'pare' }, { extendedTextMessage: { text: 'pare' } }]) {
    assert.ok(ler(temporaria(m)), 'a mensagem temporária foi jogada fora');
    assert.deepEqual(ler(temporaria(m)), ler(m));
  }
  assert.equal(ler(temporaria({ conversation: 'pare' })).texto, 'pare');
});
caso('a foto, o áudio e o documento também, com a legenda', () => {
  const foto = ler(temporaria({ imageMessage: { caption: 'não quero mais mensagens', mimetype: 'image/jpeg' } }));
  assert.deepEqual([foto.tipo, foto.texto, foto.base64], ['foto', 'não quero mais mensagens', '']);
  const audio = ler({ ...temporaria({ audioMessage: { seconds: 7, mimetype: 'audio/ogg' } }), base64: 'T2dn' });
  assert.deepEqual([audio.tipo, audio.segundos, audio.base64], ['audio', 7, 'T2dn']);
  assert.equal(ler(temporaria({ documentWithCaptionMessage: { message: { documentMessage: { caption: 'o catálogo' } } } })).texto, 'o catálogo');
});
caso('a encaminhada continua marcada, e não vira ordem nem combinado (trava 23)', () => {
  const m = temporaria({ extendedTextMessage: { text: 'pode', contextInfo: { isForwarded: true } } });
  assert.equal(ler(m).encaminhado, true);
  assert.equal(ler(m, { fromMe: true }), undefined);
});
caso('o que já ficava fora continua fora', () => {
  assert.equal(ler(temporaria({ stickerMessage: {} })), undefined);
  assert.equal(ler({ ephemeralMessage: {} }), undefined);
});
console.log(`${n} casos passaram.`);
