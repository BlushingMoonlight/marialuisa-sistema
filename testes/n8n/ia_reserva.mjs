// Teste: a OpenAI responde a mensagem que o Claude não conseguiu (DEC-160), e o aviso dos 80% saiu (DEC-161). Roda o
// nó de código do 06 de verdade, com o resto de mentira, e confere as ligações.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/ia_reserva.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }) });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w06 = ler('06 - Sistema - Perguntar à IA');
// O modelo da resposta é o do pedido montado (a tabela de modelos, DEC-205).
const montados = () => mk({ claude: { model: 'claude-sonnet-5-5' }, openai: { model: 'gpt-6.2-sol' } });
const ver = (r, run) => new Function('$input', '$runIndex', '$', no(w06, 'Ver a resposta do Claude').parameters.jsCode)(mk(r), run, montados)[0].json;
const ok = { statusCode: 200, body: { stop_reason: 'end_turn', content: [{ type: 'text', text: '{"resposta":"oi"}' }], usage: {} } };

caso('o Claude ok responde; o erro de cobrança liga a reserva', () => {
  assert.equal(ver(ok, 0).resultado, 'ok');
  assert.equal(ver(ok, 0).modelo, 'claude-sonnet-5-5');
  assert.equal(ver({ statusCode: 400, body: { error: { type: 'billing_error' } } }, 0).resultado, 'cobranca');
  assert.equal(ver({ statusCode: 402, body: {} }, 1).resultado, 'cobranca');
});
caso('outro erro tenta de novo uma vez e depois vai à OpenAI só nesta mensagem', () => {
  // O erro de rede chega sem status: o nó segue com o erro (onError), e o código lê st = 0.
  assert.equal(no(w06, 'Perguntar ao Claude').onError, 'continueRegularOutput');
  assert.equal(no(w06, 'Perguntar à OpenAI').onError, 'continueRegularOutput');
  const erros = [{ statusCode: 529, body: {} }, { statusCode: 500, body: {} }, { error: { message: 'ETIMEDOUT' } },
    { statusCode: 200, body: { stop_reason: 'max_tokens', content: [{ type: 'text', text: '{"resp' }] } },
    { statusCode: 200, body: { stop_reason: 'end_turn', content: [{ type: 'text', text: 'não é JSON' }] } }];
  for (const e of erros) { assert.equal(ver(e, 0).resultado, 'de_novo', JSON.stringify(e)); assert.equal(ver(e, 1).resultado, 'outra_ia', JSON.stringify(e)); }
  // O pedido ou a chave recusados vão direto, sem esperar 30 segundos.
  for (const st of [400, 401, 403, 404, 413]) assert.equal(ver({ statusCode: st, body: { error: { type: 'x' } } }, 0).resultado, 'outra_ia', String(st));
});
caso('na OpenAI, o pedido recusado abre a falha sem parar a IA; o erro de rede tenta de novo e depois para', () => {
  const verO = (r, run) => new Function('$input', '$runIndex', '$', no(w06, 'Ver a resposta da OpenAI').parameters.jsCode)(mk(r), run, montados)[0].json;
  assert.throws(() => verO({ statusCode: 400, body: { error: {} } }, 0), /openai_pedido_recusado_400/);
  assert.equal(verO({ error: { message: 'ECONNRESET' } }, 0).resultado, 'de_novo');
  assert.equal(verO({ error: { message: 'ECONNRESET' } }, 1).resultado, 'parou');
  assert.equal(verO({ statusCode: 429, body: { error: { code: 'insufficient_quota' } } }, 0).resultado, 'parou');
});
caso('o gasto da OpenAI: a leitura e a escrita no cache saem da entrada e vão à parte (DEC-509)', () => {
  const uso = usage => { const r = new Function('$input', '$runIndex', '$', no(w06, 'Ver a resposta da OpenAI').parameters.jsCode)(
    mk({ statusCode: 200, body: { choices: [{ message: { content: '{"resposta":"oi"}' } }], usage } }), 0, montados)[0].json;
    return [r.entrada, r.cache, r.escrita, r.saida]; };
  assert.deepEqual(uso({ prompt_tokens: 15000, completion_tokens: 80, prompt_tokens_details: { cached_tokens: 11000, cache_write_tokens: 3000 } }), ['1000', '11000', '3000', '80']);
  // Sem o detalhe, tudo é entrada: a conta não quebra.
  assert.deepEqual(uso({ prompt_tokens: 500, completion_tokens: 10 }), ['500', '0', '0', '10']);
});
caso('a recusa do Claude não vai à OpenAI: abre a falha', () => {
  assert.throws(() => ver({ statusCode: 200, body: { stop_reason: 'refusal', content: [] } }, 1), /claude_recusou/);
});
caso('as ligações: de novo espera; senão o aviso uma vez por dia e a OpenAI, sem ligar a reserva', () => {
  const C = w06.connections;
  assert.equal(C['Os créditos acabaram?'].main[0][0].node, 'Ligar a reserva');
  assert.equal(C['Os créditos acabaram?'].main[1][0].node, 'Tentar o Claude de novo?');
  assert.equal(C['Tentar o Claude de novo?'].main[0][0].node, 'Esperar (Claude)');
  assert.equal(C['Tentar o Claude de novo?'].main[1][0].node, 'Avisar hoje?');
  assert.match(no(w06, 'Avisar hoje?').parameters.query, /ml\.avisar_claude_falhou\(\)/);
  assert.equal(no(w06, 'Avisar hoje?').onError, 'continueRegularOutput');
  assert.equal(C['Avisar o Jean hoje?'].main[0][0].node, 'Avisar: o Claude falhou');
  assert.equal(C['Avisar o Jean hoje?'].main[1][0].node, 'Perguntar à OpenAI');
  assert.equal(C['Avisar: o Claude falhou'].main[0][0].node, 'Perguntar à OpenAI');
  assert.equal(no(w06, 'Avisar: o Claude falhou').parameters.workflowInputs.value.evento, "={{ 'ia_claude_falhou' }}");
});
caso('o aviso dos 80% saiu do 06 e do 30', () => {
  assert.ok(!w06.nodes.some(x => /80/.test(x.name)), 'um nó dos 80% ficou');
  assert.ok(!/avisar_80/.test(JSON.stringify(w06)), 'o avisar_80 ficou no 06');
  assert.equal(w06.connections['Somar o gasto'].main[0][0].node, 'Devolver a resposta');
  const js30 = no(ler('30 - Avisos - Avisar o Jean'), 'Montar o aviso').parameters.jsCode;
  assert.ok(!/ia_80|80%/.test(js30), 'o aviso dos 80% ficou no 30');
  assert.match(js30, /ia_claude_falhou: \['O Claude deu erro', '.*passei essa mensagem para a OpenAI/);
});
console.log(`A reserva por mensagem: ${n} casos certos.`);
