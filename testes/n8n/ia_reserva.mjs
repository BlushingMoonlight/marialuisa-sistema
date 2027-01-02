// Teste: outro modelo do Claude responde a mensagem que o de sempre não conseguiu (DEC-160, DEC-687), e o aviso dos 80% saiu (DEC-161). Roda o
// nó de código do 06 de verdade, com o resto de mentira, e confere as ligações.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/ia_reserva.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }) });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w06 = ler('06 - Sistema - Perguntar à IA');
// O modelo da resposta é o do pedido montado (a tabela de modelos, DEC-205). Os outros nós não rodaram, fora os que o caso passar.
const PEDIDO = { claude: { model: 'claude-sonnet-5-5' }, outro: { model: 'claude-sonnet-5-6' } };
const nosDe = (o = {}) => nome => (nome === 'Montar os pedidos' ? mk({ ...PEDIDO, ...(o.montado || {}) }) : o[nome] ? { ...mk(o[nome]), isExecuted: true } : { isExecuted: false });
const montados = nosDe();
const ver = (r, run, o) => new Function('$input', '$runIndex', '$', no(w06, 'Ver a resposta do Claude').parameters.jsCode)(mk(r), run, nosDe(o))[0].json;
const ok = { statusCode: 200, body: { stop_reason: 'end_turn', content: [{ type: 'text', text: '{"resposta":"oi"}' }], usage: {} } };

caso('o Claude ok responde; o crédito que acabou e a chave que não vale são da conta inteira', () => {
  assert.equal(ver(ok, 0).resultado, 'ok');
  assert.equal(ver(ok, 0).modelo, 'claude-sonnet-5-5');
  assert.equal(ver({ statusCode: 400, body: { error: { type: 'billing_error' } } }, 0).resultado, 'conta');
  assert.equal(ver({ statusCode: 402, body: {} }, 1).resultado, 'conta');
  assert.equal(ver({ statusCode: 400, body: { error: { type: 'invalid_request_error', message: 'Your credit balance is too low' } } }, 0).resultado, 'conta');
  assert.equal(ver({ statusCode: 401, body: { error: { type: 'authentication_error' } } }, 0).resultado, 'conta');
});
caso('outro erro tenta de novo uma vez e depois vai ao outro modelo só nesta mensagem', () => {
  // O erro de rede chega sem status: o nó segue com o erro (onError), e o código lê st = 0.
  assert.equal(no(w06, 'Perguntar ao Claude').onError, 'continueRegularOutput');
  assert.equal(no(w06, 'Perguntar ao outro modelo').onError, 'continueRegularOutput');
  const erros = [{ statusCode: 529, body: {} }, { statusCode: 500, body: {} }, { error: { message: 'ETIMEDOUT' } },
    { statusCode: 200, body: { stop_reason: 'max_tokens', content: [{ type: 'text', text: '{"resp' }] } },
    { statusCode: 200, body: { stop_reason: 'end_turn', content: [{ type: 'text', text: 'não é JSON' }] } }];
  for (const e of erros) { assert.equal(ver(e, 0).resultado, 'de_novo', JSON.stringify(e)); assert.equal(ver(e, 1).resultado, 'outro_modelo', JSON.stringify(e)); }
  // O pedido que este modelo recusa vai direto, sem esperar 30 segundos.
  for (const st of [400, 403, 404, 413]) assert.equal(ver({ statusCode: st, body: { error: { type: 'x' } } }, 0).resultado, 'outro_modelo', String(st));
});
const SEM = { 'Ver a resposta do Claude': { resultado: 'outro_modelo', outras: [] } };
const verO = (r, run, o = SEM) => new Function('$input', '$runIndex', '$', no(w06, 'Ver a resposta do outro modelo').parameters.jsCode)(mk(r), run, nosDe({ ...SEM, ...o }))[0].json;
caso('no outro modelo, o pedido recusado abre a falha sem parar a IA; o erro de rede tenta de novo e depois para; a conta parada para na hora', () => {
  for (const st of [400, 403, 404, 413, 422]) assert.throws(() => verO({ statusCode: st, body: { error: {} } }, 0), new RegExp('claude_pedido_recusado_' + st));
  for (const e of [{ error: { message: 'ECONNRESET' } }, { statusCode: 529, body: {} }, { statusCode: 429, body: { error: { type: 'rate_limit_error' } } }]) {
    assert.equal(verO(e, 0).resultado, 'de_novo'); assert.equal(verO(e, 1).resultado, 'parou');
  }
  assert.equal(verO({ statusCode: 401, body: {} }, 0).resultado, 'parou');
  assert.equal(verO({ statusCode: 400, body: { error: { message: 'Your credit balance is too low' } } }, 0).resultado, 'parou');
});
caso('a resposta do outro modelo: o gasto vai no nome e no preço dele, a cortada tenta de novo uma vez e a recusa abre a falha', () => {
  const r = verO({ statusCode: 200, body: { ...ok.body, usage: { input_tokens: 1000, output_tokens: 80, cache_read_input_tokens: 11000, cache_creation_input_tokens: 3000 } } }, 0);
  assert.deepEqual([r.resultado, r.modelo, r.entrada, r.cache, r.escrita, r.escrita_1h, r.saida], ['ok', 'claude-sonnet-5-6', '1000', '11000', '3000', '0', '80']);
  const cortada = { statusCode: 200, body: { ...ok.body, stop_reason: 'max_tokens', usage: { input_tokens: 9, output_tokens: 1 } } };
  const c = verO(cortada, 0);
  assert.equal(c.resultado, 'de_novo'); assert.equal(c.outras.length, 1); assert.equal(c.outras[0].modelo, 'claude-sonnet-5-6'); assert.equal(c.outras[0].resultado, 'descartada');
  assert.deepEqual(verO(ok, 1, { 'Esperar (outro modelo)': c }).outras, c.outras, 'o gasto da cortada vai junto na seguinte');
  assert.throws(() => verO(cortada, 1), /claude_resposta_invalida/);
  assert.throws(() => verO({ statusCode: 200, body: { stop_reason: 'refusal', content: [] } }, 0), /claude_recusou/);
});
caso('a recusa do Claude não vai ao outro modelo: abre a falha', () => {
  assert.throws(() => ver({ statusCode: 200, body: { stop_reason: 'refusal', content: [] } }, 1), /claude_recusou/);
});
caso('o JSON só vale na parada normal: o corte, o formato que falhou e qualquer outra parada tentam de novo (DEC-620)', () => {
  // O JSON inteiro e legível não basta: a parada diz que ele não vale.
  for (const stop_reason of ['schema_enforcement_failed', 'max_tokens', 'model_context_window_exceeded', 'pause_turn', undefined]) {
    const r = { statusCode: 200, body: { ...ok.body, stop_reason, usage: { input_tokens: 10, output_tokens: 5 } } };
    assert.equal(ver(r, 0).resultado, 'de_novo', String(stop_reason)); assert.equal(ver(r, 1).resultado, 'outro_modelo', String(stop_reason));
    assert.deepEqual(ver(r, 0).outras, [{ modelo: 'claude-sonnet-5-5', entrada: '10', escrita: '0', escrita_1h: '0', saida: '5', cache: '0', resultado: 'descartada' }], 'o gasto do que se descartou');
  }
  // O texto é o do último bloco: o anterior pode ser um JSON pela metade, ou o raciocínio.
  const blocos = content => ver({ statusCode: 200, body: { stop_reason: 'end_turn', content, usage: {} } }, 0);
  const texto = t => ({ type: 'text', text: t });
  assert.deepEqual(blocos([{ type: 'thinking', thinking: '' }, texto('{"resposta":"me'), texto('{"resposta":"inteira"}')]).r, { resposta: 'inteira' });
  assert.equal(blocos([texto('{"resposta":"inteira"}'), texto('{"resp')]).resultado, 'de_novo');
  for (const c of [[], [texto('[]')], [texto('"oi"')], [texto('null')]]) assert.equal(blocos(c).resultado, 'de_novo', JSON.stringify(c));
});
caso('o gasto do pedido descartado vai junto na resposta seguinte, do mesmo modelo ou do outro (DEC-620)', () => {
  const cortada = { modelo: 'claude-sonnet-5-5', entrada: '10', escrita: '0', escrita_1h: '0', saida: '5', cache: '0', resultado: 'descartada' };
  const espera = { 'Esperar (Claude)': { resultado: 'de_novo', outras: [cortada] } };
  assert.deepEqual(ver(ok, 1, espera).outras, [cortada]);
  assert.deepEqual(ver({ statusCode: 529, body: {} }, 1, espera).outras, [cortada]);
  assert.deepEqual(ver(ok, 0).outras, []);
  assert.deepEqual(verO(ok, 0, { 'Ver a resposta do Claude': { resultado: 'outro_modelo', outras: [cortada, cortada] } }).outras, [cortada, cortada]);
  // O "Somar o gasto" manda todas ao banco, a que respondeu por último.
  const q = new Function('$', '$json', 'return ' + no(w06, 'Somar o gasto').parameters.options.queryReplacement.replace(/^=\{\{|\}\}$/g, ''))(() => mk({ papel: 'revisora', contato_id: '7' }), ver(ok, 1, espera));
  assert.equal(q[0], 'revisora'); assert.equal(q[2], 'normal'); assert.equal(q[3], '7'); assert.equal(q[4], '{"resposta":"oi"}'); assert.equal(q[5], 'claude-sonnet-5-5');
  const t = JSON.parse(q[1]); assert.equal(t.length, 2); assert.deepEqual(t[0], cortada); assert.equal(t[1].resultado, undefined); assert.equal(t[1].modelo, 'claude-sonnet-5-5');
});
caso('a segunda tentativa do próprio Claude: o pedido, o desligado e o custo pelo modelo que respondeu (DEC-620)', () => {
  const montar = (linha, m = {}) => new Function('$', '$input', no(w06, 'Montar os pedidos').parameters.jsCode)(
    () => mk({ regras: 'r', manual: 'm', conhecimento: 'c', pedido: 'p', esquema: '{}' }), mk({ m: { empresa: 'anthropic', modelo: 'claude-sonnet-5-6', reserva: 'claude-sonnet-5-5', esforco: 'low', ...m }, ...linha }))[0].json;
  const sim = montar({ segunda_tentativa: true });
  assert.equal(sim.claude.fallbacks, 'default');
  assert.deepEqual(sim.cabecalhos, { 'anthropic-version': '2026-10-21', 'anthropic-beta': 'server-side-fallback-2026-07-01' });
  // Desligada, ou no modelo sem a marca (o banco devolve false; testes/banco/358): nem o campo nem o cabeçalho do beta.
  for (const r of [montar({ segunda_tentativa: false }), montar({})]) {
    assert.ok(!('fallbacks' in r.claude)); assert.deepEqual(r.cabecalhos, { 'anthropic-version': '2026-10-21' });
  }
  assert.ok(!('fallbacks' in sim.outro), 'o outro modelo não recebe o campo');
  const h = no(w06, 'Perguntar ao Claude').parameters;
  assert.equal(h.specifyHeaders, 'json'); assert.match(h.jsonHeaders, /cabecalhos/); assert.ok(!h.headerParameters);
  assert.match(no(w06, 'Ler a reserva').parameters.query, /c\.segunda_tentativa AND COALESCE\(\(c\.precos #>> ARRAY\[q\.m->>'modelo', 'segunda_tentativa'\]\)::boolean, false\) AS segunda_tentativa, c\.cache_1h/);
  // O que a versão 2026-10-21 recusa, a Maria não manda.
  for (const k of ['temperature', 'top_p', 'top_k']) assert.ok(!(k in sim.claude), k);
  // O Sonnet 5 respondeu no lugar do que recusou: o de fora do usage é só dele; as duas tentativas contam.
  const it = (type, model, e, s, c = 0, w = 0) => ({ type, model, input_tokens: e, output_tokens: s, cache_read_input_tokens: c, cache_creation_input_tokens: w });
  const volta = iterations => ({ statusCode: 200, body: { model: 'claude-sonnet-5', stop_reason: 'end_turn', content: [{ type: 'fallback', from: { model: 'claude-sonnet-5-5' }, to: { model: 'claude-sonnet-5' } }, ...ok.body.content],
    usage: { input_tokens: 412, output_tokens: 264, iterations } } });
  const r = ver(volta([it('message', 'claude-sonnet-5-5', 535, 3), it('fallback_message', 'claude-sonnet-5', 412, 264, 90, 7)]), 0);
  assert.equal(r.resultado, 'ok'); assert.equal(r.modelo, 'claude-sonnet-5');
  assert.deepEqual([r.entrada, r.saida, r.cache, r.escrita], ['412', '264', '90', '7']);
  assert.deepEqual(r.outras, [{ modelo: 'claude-sonnet-5-5', entrada: '535', escrita: '0', escrita_1h: '0', saida: '3', cache: '0', resultado: 'recusada' }]);
  // Na mesma conversa, ela pode ir direto ao outro modelo (até 1 hora): só a tentativa dele, no preço dele.
  const direto = ver(volta([it('fallback_message', 'claude-sonnet-5', 412, 264)]), 0);
  assert.equal(direto.modelo, 'claude-sonnet-5'); assert.deepEqual(direto.outras, []);
  // Sem troca, o usage de fora vale, com ou sem a lista.
  const normal = ver({ statusCode: 200, body: { ...ok.body, usage: { input_tokens: 9, output_tokens: 1, iterations: [it('message', 'claude-sonnet-5-5', 9, 1)] } } }, 0);
  assert.equal(normal.modelo, 'claude-sonnet-5-5'); assert.equal(normal.entrada, '9'); assert.deepEqual(normal.outras, []);
  // Os dois recusaram: a falha, como hoje.
  const nao = volta([it('message', 'claude-sonnet-5-5', 535, 0), it('fallback_message', 'claude-sonnet-5', 412, 0)]); nao.body.stop_reason = 'refusal';
  assert.throws(() => ver(nao, 0), /claude_recusou/);
});
caso('o cache de 1 hora: desligado, o pedido é o de sempre; ligado e pedido por quem chama, os dois pontos levam 1 hora, e a escrita é contada à parte (DEC-621, DEC-677)', () => {
  const montar = (linha, cache_longo = 'sim') => new Function('$', '$input', no(w06, 'Montar os pedidos').parameters.jsCode)(
    () => mk({ cache_longo, regras: 'r', manual: 'm', conhecimento: 'c', contexto: 'x', pedido: 'p', esquema: '{}' }), mk({ m: { empresa: 'anthropic', modelo: 'claude-sonnet-5-6', reserva: 'claude-sonnet-5-5' }, ...linha }))[0].json;
  const pontos = r => r.claude.system.map(b => b.cache_control);
  // Quem não pede (as ordens do Jean, a iniciativa dela, o juiz, o parecer) fica nos 5 minutos, mesmo com o ajuste ligado.
  for (const quem of ['', undefined, 'nao']) { const x = montar({ cache_1h: true }, quem ?? ''); assert.equal(x.cache_1h, false); assert.deepEqual(pontos(x)[1], { type: 'ephemeral' }); }
  for (const linha of [{}, { cache_1h: false }]) assert.deepEqual(pontos(montar(linha)), [undefined, { type: 'ephemeral' }, { type: 'ephemeral' }, undefined]);
  assert.deepEqual(pontos(montar({ cache_1h: true })), [undefined, { type: 'ephemeral', ttl: '1h' }, { type: 'ephemeral', ttl: '1h' }, undefined]);
  assert.equal(montar({ cache_1h: true }).cache_1h, true); assert.equal(montar({}).cache_1h, false);
  const conta = (usage, cache_1h) => { const r = ver({ statusCode: 200, body: { ...ok.body, usage } }, 0, { montado: { cache_1h } }); return [r.escrita, r.escrita_1h]; };
  // A API separa: vale o que ela diz. Não separa: vale o tempo que o pedido levou.
  assert.deepEqual(conta({ cache_creation_input_tokens: 248, cache_creation: { ephemeral_5m_input_tokens: 148, ephemeral_1h_input_tokens: 100 } }, true), ['248', '100']);
  assert.deepEqual(conta({ cache_creation_input_tokens: 248 }, true), ['248', '248']);
  assert.deepEqual(conta({ cache_creation_input_tokens: 248, cache_creation: { ephemeral_5m_input_tokens: 248, ephemeral_1h_input_tokens: 0 } }, false), ['248', '0']);
  assert.deepEqual(conta({ cache_creation_input_tokens: 248 }, false), ['248', '0']);
});
caso('as ligações: de novo espera; senão o aviso uma vez por dia e o outro modelo; a conta parada para a IA (DEC-687)', () => {
  const vai = (de, saida) => w06.connections[de].main[saida].map(c => c.node);
  assert.deepEqual(vai('Montar os pedidos', 0), ['Perguntar ao Claude']);
  assert.deepEqual(vai('A conta do Claude parou?', 0), ['Parar a IA']); assert.deepEqual(vai('A conta do Claude parou?', 1), ['Tentar o Claude de novo?']);
  assert.match(JSON.stringify(no(w06, 'A conta do Claude parou?').parameters), /resultado === 'conta'/);
  assert.deepEqual(vai('Tentar o Claude de novo?', 0), ['Esperar (Claude)']); assert.deepEqual(vai('Tentar o Claude de novo?', 1), ['Avisar hoje?']);
  assert.match(no(w06, 'Avisar hoje?').parameters.query, /ml\.avisar_claude_falhou\(\)/);
  assert.equal(no(w06, 'Avisar hoje?').onError, 'continueRegularOutput');
  assert.deepEqual(vai('Avisar o Jean hoje?', 0), ['Avisar: o Claude falhou']); assert.deepEqual(vai('Avisar o Jean hoje?', 1), ['Perguntar ao outro modelo']);
  assert.deepEqual(vai('Avisar: o Claude falhou', 0), ['Perguntar ao outro modelo']);
  assert.equal(no(w06, 'Avisar: o Claude falhou').parameters.workflowInputs.value.evento, "={{ 'ia_claude_falhou' }}");
  assert.deepEqual(vai('O outro modelo respondeu?', 0), ['Somar o gasto']); assert.deepEqual(vai('O outro modelo respondeu?', 1), ['Tentar o outro modelo de novo?']);
  assert.deepEqual(vai('Tentar o outro modelo de novo?', 0), ['Esperar (outro modelo)']); assert.deepEqual(vai('Tentar o outro modelo de novo?', 1), ['Parar a IA']);
  assert.ok(!/marcar_reserva/.test(JSON.stringify(w06)), 'a reserva antiga voltou');
});
caso('o 05: só o Claude traz a IA de volta (DEC-687)', () => {
  const w = ler('05 - Sistema - Voltar à IA'), vai = (de, saida) => w.connections[de].main[saida].map(c => c.node);
  assert.deepEqual(vai('A IA está parada?', 0), ['Tentar o Claude']);
  assert.deepEqual(vai('Tentar o Claude', 0), ['Desligar a parada']); assert.deepEqual(vai('Tentar o Claude', 1), ['Anotar que rodou bem']);
  assert.deepEqual(vai('A parada mudou?', 0), ['Avisar que a IA voltou']);
  // Com a IA parada, a tentativa é de 10 em 10 minutos; com ela no ar e nada parado no meio, essa rodada não faz nada.
  assert.deepEqual(vai('De 10 em 10 minutos', 0), ['Recuperar as que pararam no meio']);
  assert.deepEqual(vai('Tem o que retomar?', 0), ['Ler o estado da IA']); assert.deepEqual(vai('Tem o que retomar?', 1), ['Anotar que rodou bem']);
  const cond = new Function('$json', 'return ' + no(w, 'Tem o que retomar?').parameters.conditions.conditions[0].leftValue.replace(/^=\{\{|\}\}$/g, ''));
  assert.deepEqual([[0, false], [2, false], [0, true]].map(([paradas, ia_parada]) => cond({ paradas, ia_parada })), [false, true, true]);
  assert.match(no(w, 'Recuperar as que pararam no meio').parameters.query, /ia_parada FROM ml\.estado_geral/);
  assert.match(no(ler('30 - Avisos - Avisar o Jean'), 'Montar o aviso').parameters.jsCode, /ia_parada: \['A IA parou', '.*a chave não vale.*em até 10 minutos/);
  assert.ok(!/openai/i.test(JSON.stringify(w)));
});
caso('o aviso dos 80% saiu do 06 e do 30', () => {
  assert.ok(!w06.nodes.some(x => /80/.test(x.name)), 'um nó dos 80% ficou');
  assert.ok(!/avisar_80/.test(JSON.stringify(w06)), 'o avisar_80 ficou no 06');
  assert.equal(w06.connections['Somar o gasto'].main[0][0].node, 'Devolver a resposta');
  const js30 = no(ler('30 - Avisos - Avisar o Jean'), 'Montar o aviso').parameters.jsCode;
  assert.ok(!/ia_80|80%/.test(js30), 'o aviso dos 80% ficou no 30');
  assert.match(js30, /ia_claude_falhou: \['O Claude deu erro', '.*passei essa mensagem para outro modelo dele/);
});
console.log(`A reserva por mensagem: ${n} casos certos.`);
