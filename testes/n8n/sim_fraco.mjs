// Teste: o sim fraco e o joinha (DEC-154, DEC-155); o esquecer só com o sim forte (DEC-171); o "pode" no meio da frase (DEC-326). No 17, "ok", "beleza", "certo", "show" e o joinha são o sim fraco;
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
const ordemTudo = (t, tipo = 'texto', reacao_a = '') => rodar(no(w17, 'Ler a ordem').parameters.jsCode, () => null, mk({ tipo, encaminhado: 'false', texto: t, reacao_a }));
const ordem = (t, tipo, reacao_a) => ordemTudo(t, tipo, reacao_a)[0].json;

caso('o sim forte e o sim fraco', () => {
  for (const t of ['pode', 'manda', 'sim', 'confirmo', 'pode sim', 'sim por favor']) assert.deepEqual(ordem(t), { acao: 'confirmar', forte: true, reacao_a: '' }, t);
  for (const t of ['ok', 'beleza', 'certo', 'show', 'ok obrigado', 'blz']) assert.deepEqual(ordem(t), { acao: 'confirmar', forte: false, reacao_a: '' }, t);
});
caso('o joinha é o sim fraco, sozinho ou junto de um sim, com ou sem o tom de pele', () => {
  for (const t of ['\u{1F44D}', '\u{1F44D}\u{1F3FD}', '\u{1F44D}\u{FE0F}', 'sim \u{1F44D}', 'ok\u{1F44D}', 'pode \u{1F44D}', '\u{1F44D}\u{1F44D}', 'sim\n\u{1F44D}'])
    assert.deepEqual(ordem(t), { acao: 'confirmar', forte: false, reacao_a: '' }, t);
  assert.deepEqual(ordem('\u{1F44D}', 'reacao', 'ID1'), { acao: 'confirmar', forte: false, reacao_a: 'ID1' }, 'a reação');
  assert.deepEqual(ordemTudo('\u{1F44D}', 'reacao', ''), [], 'a reação sem a mensagem a que foi');
  assert.equal(ordem('\u{1F44D}?').acao, 'ajustar', 'a pergunta nunca confirma');
  assert.notEqual(ordem('\u{1F64F}').acao, 'confirmar', 'outro emoji não é sim');
});
caso('o sim vai ao banco dizendo se é forte', () => {
  const c = no(w17, 'Conferir o pode').parameters;
  assert.match(c.query, /ml\.confirmar_ultima_ordem\(NULLIF\(\$1::text, ''\)::boolean, NULLIF\(\$2::text, ''\)\)/);
  assert.match(c.options.queryReplacement, /reacao_a/);
  assert.match(c.options.queryReplacement, /forte === true/);
});
caso('o sim fraco depois de outra mensagem: ela pergunta de novo; o fraco sem nada esperando não ganha resposta', () => {
  const js = no(w17, 'Explicar o pode').parameters.jsCode;
  const fraco = nome => ({ 'Ler a ordem': mk({ acao: 'confirmar', forte: false }) })[nome];
  const r = rodar(js, fraco, mk({ o: { ok: false, motivo: 'perguntar_de_novo', comando: 'criar_missao' } }));
  assert.equal(r.length, 1);
  assert.match(r[0].json.texto, /Isso foi para o que você me pediu antes, a mensagem que você pediu\? Se for, me manda um pode\./);
  assert.ok(!/:/.test(r[0].json.texto), 'dois-pontos na pergunta');
  assert.deepEqual(rodar(js, fraco, mk({ o: { ok: false, motivo: 'nada_esperando' } })), []);
});
caso('o "pode" no meio da frase confirma como sim forte; a negação, a dúvida e o adiar não (DEC-326)', () => {
  for (const t of ['sim, pode apagar', 'pode sim', 'ok pode mandar', 'beleza, pode', 'pode apagar sim', 'claro, pode encerrar',
    'isso, pode seguir', 'Sim, pode enviar', 'pode apagar tudo', 'pode mandar agora', 'certo, pode continuar', 'fechado, pode soltar',
    'sim pode encerrar por favor', 'pode excluir sim'])
    assert.deepEqual([ordem(t).acao, ordem(t).forte], ['confirmar', true], t);
  // O sim fraco continua fraco, e o joinha continua tirando a força do "pode" no meio da frase.
  assert.deepEqual([ordem('pode apagar \u{1F44D}').acao, ordem('pode apagar \u{1F44D}').forte], ['confirmar', false], 'o joinha');
  // Não confirmam: a negação, a dúvida, a pergunta, o adiar, o verbo fora da lista e o que diz o quê ("a missão").
  for (const t of ['não pode', 'não, pode deixar', 'pode ser que não', 'pode ser', 'acho que pode', 'pode?', 'pode esperar',
    'pode deixar pra depois', 'como pode?', 'não sei se pode', 'pode apagar?', 'não pode apagar', 'talvez pode mandar', 'pode ser sim',
    'pode apagar amanhã', 'pode esquecer', 'pode ver isso', 'será que pode?', 'pode não', 'nem pode', 'Sim, pode apagar a missão das camisetas'])
    assert.notEqual(ordem(t).acao, 'confirmar', t);
  // "Pode deixar" é o "deixa": recusa a ordem que espera. "Pode deixar pra depois" é adiar e vai à IA.
  for (const t of ['pode deixar', 'não, pode deixar', 'Pode deixar.', 'pode deixar pra lá', 'não pode deixar']) assert.equal(ordem(t).acao, 'recusar', t);
  assert.equal(ordem('pode deixar pra depois').acao, 'ia');
  assert.equal(ordem('pode esperar').acao, 'ia');
  // Com o verbo, só confirma a ordem daquele tipo: o banco confere a que espera; sem ela, vai à IA como ordem nova.
  assert.equal(ordem('claro, pode encerrar').comandos, 'encerrar_missao');
  assert.equal(ordem('sim, pode apagar').comandos, 'esquecer,tirar_material,nao_responder,tirar_resposta_oficial');
  assert.equal(ordem('sim, pode apagar').texto, 'sim, pode apagar');
  for (const t of ['pode sim', 'isso, pode seguir', 'ok pode mandar', 'pode continuar']) assert.equal(ordem(t).comandos, undefined, t);
  const c = no(w17, 'Conferir o pode').parameters;
  assert.match(c.query, /WHEN \$3 = '' OR \(ml\.ordem_esperando\(\)->>'comando'\) = ANY \(string_to_array\(\$3, ','\)\)/);
  assert.match(c.query, /ELSE jsonb_build_object\('ok', false, 'motivo', 'pela_ia'\)/);
  assert.match(c.options.queryReplacement, /json\.comandos \|\| ''/);
  assert.deepEqual(w17.connections['O pode valeu?'].main[1].map(x => x.node), ['O pode vai à IA?']);
  assert.deepEqual(w17.connections['O pode vai à IA?'].main.map(s => s.map(x => x.node)), [['Ler as instruções'], ['Explicar o pode']]);
  const se = no(w17, 'O pode vai à IA?').parameters.conditions.conditions[0].leftValue;
  assert.equal(new Function('$json', 'return ' + se.replace(/^=\{\{\s*/, '').replace(/\s*\}\}$/, ''))({ o: { ok: false, motivo: 'pela_ia' } }), true);
  assert.equal(new Function('$json', 'return ' + se.replace(/^=\{\{\s*/, '').replace(/\s*\}\}$/, ''))({ o: { ok: false, motivo: 'nada_esperando' } }), false);
  // O "tira o material" com o "pode" na frente continua sendo a ordem dele (DEC-199).
  assert.deepEqual(ordem('pode tirar o material 3'), { acao: 'tirar_material', material_id: '3' });
});
caso('o esquecer só com o sim forte: o fraco e o joinha ganham o pedido do pode escrito (DEC-171)', () => {
  const js = no(w17, 'Explicar o pode').parameters.jsCode;
  for (const forte of [false, true]) {
    const r = rodar(js, nome => ({ 'Ler a ordem': mk({ acao: 'confirmar', forte }) })[nome], mk({ o: { ok: false, motivo: 'so_sim_forte', comando: 'esquecer' } }));
    assert.equal(r.length, 1);
    assert.match(r[0].json.texto, /preciso que você escreva pode ou confirmo, sem o joinha\./);
    assert.ok(!/:/.test(r[0].json.texto), 'dois-pontos no pedido');
  }
  const expr = no(w17, 'Anotar a mensagem ao Jean').parameters.options.queryReplacement.replace(/^=\{\{\s*/, '').replace(/\s*\}\}$/, '');
  // Os dois primeiros são o "Pode?" e o id na Evolution; os três seguintes, a conversa recente com o Jean (DEC-318).
  const avaliar = (nos, json) => new Function('$', '$json', 'return ' + expr)(nome => nos[nome] || { isExecuted: false, first: () => ({ json: {} }) }, json).slice(0, 2);
  assert.deepEqual(avaliar({ 'Conferir o pode': mk({ o: { ok: false, motivo: 'so_sim_forte' } }) }, { key: { id: 'Z' } }), ['true', 'Z'], 'o pedido do pode não contou como Pode?');
});
caso('a mensagem ao Jean é anotada depois de sair, sem o texto, e se era o "Pode?"', () => {
  assert.deepEqual(w17.connections['Mandar ao Jean (25)'].main[0].map(x => x.node), ['Saiu ao Jean?']);
  assert.deepEqual(w17.connections['Saiu ao Jean?'].main[0].map(x => x.node), ['Anotar a mensagem ao Jean']);
  const a = no(w17, 'Anotar a mensagem ao Jean');
  assert.match(a.parameters.query, /ml\.anotar_ao_jean\(NULLIF\(\$1::text, ''\)::boolean, NULLIF\(\$2::text, ''\)\)/);
  // A expressão de verdade, com o resto de mentira: a recusa do "Pedir o pode" não conta como "Pode?".
  const expr = a.parameters.options.queryReplacement.replace(/^=\{\{\s*/, '').replace(/\s*\}\}$/, '');
  const avaliar = (nos, json) => new Function('$', '$json', 'return ' + expr)(nome => nos[nome] || { isExecuted: false, first: () => ({ json: {} }) }, json).slice(0, 2);
  assert.deepEqual(avaliar({ 'Pedir o pode': mk({}), 'Guardar a ordem': mk({ o: { ok: true } }) }, { key: { id: 'ABC' } }), ['true', 'ABC']);
  assert.deepEqual(avaliar({ 'Pedir o pode': mk({}), 'Guardar a ordem': mk({ o: { ok: false, motivo: 'contato_invalido' } }) }, {}), ['false', '']);
  assert.deepEqual(avaliar({ 'Conferir o pode': mk({ o: { ok: false, motivo: 'perguntar_de_novo' } }) }, { key: { id: 'X' } }), ['true', 'X']);
  assert.deepEqual(avaliar({}, { key: { id: 'Y' } }), ['false', 'Y']);
  assert.equal(a.onError, 'continueRegularOutput');
});
caso('no 20, a reação de joinha vira o texto do Jean; a dos contatos e as outras reações ficam fora', () => {
  const w20 = ler('20 - Conversas - Receber mensagem');
  const lerJs = no(w20, 'Ler a mensagem').parameters.jsCode;
  const corpo = (m, jid = '55119000' + '00001' + '@s.whatsapp.net') => mk({ body: { event: 'messages.upsert', instance: 'maria-luisa', data: { key: { remoteJid: jid, fromMe: false, addressingMode: 'pn' }, message: m } } });
  const l = rodar(lerJs, () => null, corpo({ reactionMessage: { text: '\u{1F44D}\u{1F3FB}', key: { fromMe: true, id: 'MSG1' } } }))[0].json;
  assert.equal(l.tipo, 'reacao'); assert.equal(l.texto, '\u{1F44D}'); assert.equal(l.reacao_a, 'MSG1');
  // A reação a uma mensagem do próprio Jean, ou sem o id, não vira sim.
  for (const key of [{ fromMe: false, id: 'MSG2' }, { fromMe: true }, {}])
    assert.notEqual((rodar(lerJs, () => null, corpo({ reactionMessage: { text: '\u{1F44D}', key } }))[0] || { json: {} }).json.tipo, 'reacao', JSON.stringify(key));
  assert.match(JSON.stringify(no(w20, 'Ordem do Jean (17)').parameters.workflowInputs.value), /reacao_a/);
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
