// Teste: o lembrete do programa de indicação da RXSync no 21 (DEC-503, DEC-543, trava 168). Só na resposta a uma mensagem, só
// quando o servidor deixa e só com os fatos no conhecimento; o texto aprovado pelo Jean vai como modelo, palavra por palavra; a
// regra manda ficar quieta na resposta que não é boa. Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/lembrete_de_indicacao.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const w21 = JSON.parse(fs.readFileSync('n8n/21 - Conversas - Responder.json', 'utf8'));
const no = nome => { const x = w21.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const nada = { isExecuted: false, first: () => ({ json: {} }) };
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const CON = { marca: 'RXSync', commit: 'abc1234', texto: 'A indicação de outra clínica. O link fica no painel, em Conta › Indicar uma clínica.' };
const montar = (pode, conhecimento = CON, modo = '') => new Function('$', '$input', '$env', no('Montar o pedido').parameters.jsCode)(nome => ({
  'Ler o contexto': mk({ c: { papel: 'negocio', briefing: {}, contato: { tipo: 'pessoa' }, conversa: [], manual: 'm', contato_id: 2, retomada: { gatilho: 'cliente.golive', numero: 2, cliente: true, marca: 'RXSync' } },
    materiais: [], conhecimento, pode_indicacao: pode }),
  'Receber o pedido': mk({ mensagem_id: modo ? '' : '1', modo, relacao_id: modo ? '3' : '' }) })[nome] || nada, mk({}), {})[0].json;

caso('com o servidor deixando, a regra entra com o modelo aprovado, palavra por palavra', () => {
  const r = montar(true).regras_da_conversa;
  assert.match(r, /O PROGRAMA DE INDICAÇÃO \(DEC-503\)/);
  assert.ok(r.includes('"Que bom que está ajudando. Se conhecer outra clínica que possa gostar, tem o link de indicação no painel: quando a clínica indicada paga a primeira mensalidade e passam 7 dias, você ganha 1 mês grátis."'));
  assert.match(r, /Só se a resposta for claramente boa/); assert.match(r, /uma reclamação ou qualquer problema[^.]*não fale de indicação/);
  assert.match(r, /Nunca prometa o mês, não diga se uma indicação vale, não calcule valor nem data/);
});
caso('sem o servidor deixar, sem os fatos no conhecimento ou por iniciativa dela, nada', () => {
  for (const j of [montar(false), montar(null), montar(undefined), montar('true'), montar(true, null), montar(true, { ...CON, texto: 'Outro conhecimento.' }), montar(true, CON, 'retomada')])
    assert.doesNotMatch(j.regras_da_conversa, /PROGRAMA DE INDICAÇÃO/);
});
caso('o servidor é perguntado só na resposta a uma mensagem', () => {
  assert.match(no('Ler o contexto').parameters.query, /CASE WHEN \$3 NOT IN \('lembrar', 'retorno', 'retomada'\) THEN ml\.pode_lembrar_da_indicacao\([^\n]*\) END AS pode_indicacao/);
});
console.log('O lembrete de indicação: ' + n + ' casos certos.');
