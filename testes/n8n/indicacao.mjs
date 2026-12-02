// Teste: quem chega por indicação (DEC-141). No 21, a secretária pede quem indicou e o negócio, pode virar lead com a
// ficha, e o "Gravar a resposta" anota a indicação antes da resposta; no 17, o contato aparece como "quem procurou o
// Jean por indicação". Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/indicacao.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input) => new Function('$', '$input', js)($, $input);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w21 = ler('21 - Conversas - Responder');
const pedido = papel => rodar(no(w21, 'Montar o pedido').parameters.jsCode, nome => ({
  'Ler o contexto': mk({ c: { papel, briefing: {}, contato: { tipo: 'pessoa' }, conversa: [], manual: 'm', contato_id: 2 } }),
  'Receber o pedido': mk({ modo: 'responder', mensagem_id: '1' }) })[nome], mk({}))[0].json;
caso('o 21: na secretária, quem indicou, o negócio, o lead e a ficha', () => {
  const r = pedido('secretaria'), e = JSON.parse(r.esquema);
  for (const c of ['indicado_por', 'negocio', 'ficha_dor', 'ficha_proximo_passo']) assert.ok(e.required.includes(c), 'falta ' + c);
  assert.deepEqual(e.properties.negocio.enum, ['', 'avx', 'rxsync']);
  assert.ok(e.properties.estado.enum.includes('lead'));
  assert.match(r.regras, /Quem chega por indicação \(DEC-141\)/);
  assert.match(r.regras, /sem propor horário nem dizer que está marcado/);
});
caso('o 21: o orçamento não ganha os campos da indicação', () => {
  const e = JSON.parse(pedido('orcamento').esquema);
  assert.ok(!('indicado_por' in e.properties) && !('negocio' in e.properties) && !e.properties.estado.enum.includes('lead'));
});
caso('o 21: a indicação é anotada antes da resposta, com os dois valores novos', () => {
  const g = no(w21, 'Gravar a resposta').parameters;
  const q = g.query;
  assert.ok(q.indexOf('ml.marcar_indicacao($2::bigint, NULLIF($19') < q.indexOf('ml.gravar_resposta('), 'a indicação depois da resposta');
  assert.match(g.options.queryReplacement, /\$json\.r\.indicado_por \|\| ''\), String\(\$json\.r\.negocio \|\| ''\) \] \}\}$/);
});
caso('o 17: "quem procurou o Jean por indicação"', () => {
  const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)');
  assert.ok(w17.nodes.some(x => (x.parameters.jsCode || '').includes("k.origem === 'indicacao_terceiro' ? 'quem procurou o Jean por indicação'")));
});
console.log(`Indicação: ${n} casos certos.`);
