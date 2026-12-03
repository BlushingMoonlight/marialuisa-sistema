// Teste: o sim fraco e o joinha (DEC-154, DEC-155). No 17, "ok", "beleza", "certo", "show" e o joinha são o sim fraco;
// o joinha, sozinho ou junto de um sim, é sempre fraco; o sim vai ao banco dizendo se é forte; o "perguntar de novo"
// ganha a pergunta; a mensagem ao Jean é anotada depois de sair. No 20, a reação de joinha só vale do Jean.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/sim_fraco.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import crypto from 'node:crypto';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input) => new Function('$', '$input', js)($, $input);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)');
const ordem = (t, tipo = 'texto') => rodar(no(w17, 'Ler a ordem').parameters.jsCode, () => null, mk({ tipo, encaminhado: 'false', texto: t }))[0].json;

caso('o sim forte e o sim fraco', () => {
  for (const t of ['pode', 'manda', 'sim', 'confirmo', 'pode sim', 'sim por favor']) assert.deepEqual(ordem(t), { acao: 'confirmar', forte: true }, t);
  for (const t of ['ok', 'beleza', 'certo', 'show', 'ok obrigado', 'blz']) assert.deepEqual(ordem(t), { acao: 'confirmar', forte: false }, t);
});
caso('o joinha é o sim fraco, sozinho ou junto de um sim, com ou sem o tom de pele', () => {
  for (const t of ['\u{1F44D}', '\u{1F44D}\u{1F3FD}', '\u{1F44D}\u{FE0F}', 'sim \u{1F44D}', 'ok\u{1F44D}', 'pode \u{1F44D}', '\u{1F44D}\u{1F44D}', 'sim\n\u{1F44D}'])
    assert.deepEqual(ordem(t), { acao: 'confirmar', forte: false }, t);
  assert.deepEqual(ordem('\u{1F44D}', 'reacao'), { acao: 'confirmar', forte: false }, 'a reação');
  assert.equal(ordem('\u{1F44D}?').acao, 'ajustar', 'a pergunta nunca confirma');
  assert.notEqual(ordem('\u{1F64F}').acao, 'confirmar', 'outro emoji não é sim');
});
caso('o sim vai ao banco dizendo se é forte', () => {
  const c = no(w17, 'Conferir o pode').parameters;
  assert.match(c.query, /ml\.confirmar_ultima_ordem\(\$1::boolean\)/);
  assert.match(c.options.queryReplacement, /forte === true/);
});
caso('o sim fraco depois de outra mensagem: ela pergunta de novo; o fraco sem nada esperando não ganha resposta', () => {
  const js = no(w17, 'Explicar o pode').parameters.jsCode;
  const fraco = nome => ({ 'Ler a ordem': mk({ acao: 'confirmar', forte: false }) })[nome];
  const r = rodar(js, fraco, mk({ o: { ok: false, motivo: 'perguntar_de_novo', comando: 'criar_missao' } }));
  assert.equal(r.length, 1);
  assert.match(r[0].json.texto, /Esse ok foi para o que você me pediu antes, a mensagem que você pediu\? Se for, me manda um pode\./);
  assert.ok(!/:/.test(r[0].json.texto), 'dois-pontos na pergunta');
  assert.deepEqual(rodar(js, fraco, mk({ o: { ok: false, motivo: 'nada_esperando' } })), []);
});
caso('a mensagem ao Jean é anotada depois de sair, sem o texto, e se era o "Pode?"', () => {
  assert.deepEqual(w17.connections['Mandar ao Jean'].main[0].map(x => x.node), ['Anotar a mensagem ao Jean']);
  const a = no(w17, 'Anotar a mensagem ao Jean');
  assert.match(a.parameters.query, /ml\.anotar_ao_jean\(\$1::boolean\)/);
  assert.match(a.parameters.options.queryReplacement, /\$\('Pedir o pode'\)\.isExecuted/);
  assert.match(a.parameters.options.queryReplacement, /perguntar_de_novo/);
  assert.equal(a.onError, 'continueRegularOutput');
});
caso('no 20, a reação de joinha vira o texto do Jean; a dos contatos e as outras reações ficam fora', () => {
  const w20 = ler('20 - Conversas - Receber mensagem');
  const lerJs = no(w20, 'Ler a mensagem').parameters.jsCode;
  const corpo = (m, jid = '55119000' + '00001' + '@s.whatsapp.net') => mk({ body: { event: 'messages.upsert', instance: 'maria-luisa', data: { key: { remoteJid: jid, fromMe: false }, message: m } } });
  const l = rodar(lerJs, () => null, corpo({ reactionMessage: { text: '\u{1F44D}\u{1F3FB}', key: {} } }))[0].json;
  assert.equal(l.tipo, 'reacao'); assert.equal(l.texto, '\u{1F44D}');
  assert.deepEqual(rodar(lerJs, () => null, corpo({ reactionMessage: { text: '\u{2764}\u{FE0F}', key: {} } })), []);
  const hm = no(w20, 'Calcular o HMAC').parameters.jsCode;
  const env = { ML_HMAC_CHAVE: 'chave-de-teste' };
  const calc = (l, nums) => new Function('$', '$input', '$env', 'require', hm)(nome => ({ 'Ler a mensagem': mk(l) })[nome], mk(nums), env, m => (m === 'crypto' ? crypto : null));
  const jean = '11900000' + '001', outro = '11900000' + '002';
  const r = calc({ ...l, grupo: false, conversa: jean }, { pessoa: jean, jean, citados: [] });
  assert.equal(r.length, 1); assert.equal(r[0].json.eh_jean, true); assert.equal(r[0].json.tipo, 'reacao');
  assert.deepEqual(calc({ ...l, grupo: false, conversa: outro }, { pessoa: outro, jean, citados: [] }), [], 'a reação do contato passou');
  // O texto do contato continua passando.
  assert.equal(calc({ ...l, tipo: 'texto', texto: 'oi', grupo: false, conversa: outro }, { pessoa: outro, jean, citados: [] }).length, 1);
});
console.log(`${n} casos.`);
