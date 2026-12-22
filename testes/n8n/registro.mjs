// Teste: o registro do preço (DEC-175). No 21, os campos novos só no orçamento, as regras, o preço que só vai à
// ml.gravar_resposta com "claro" e a ml.registrar_proposta depois dela, sem tirar a linha quando a resposta não grava.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/registro.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const w21 = JSON.parse(fs.readFileSync('n8n/21 - Conversas - Responder.json', 'utf8'));
const no = nome => w21.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), isExecuted: true });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const pedido = papel => new Function('$', no('Montar o pedido').parameters.jsCode)(nome => ({
  'Ler o contexto': mk({ c: { papel, briefing: { objetivo: 'madeira' }, conversa: [], contato: { estado: 'contatado' }, contato_id: 1 } }),
  'Usar a mensagem certa': { isExecuted: false }, 'Receber o pedido': mk({ modo: 'nova', mensagem_id: 9 }), 'Ler as fotos': { isExecuted: false } })[nome])[0].json;
const CAMPOS = ['preco_confere', 'preco_cobre', 'frete', 'fora_do_pedido', 'nao_atende'];

caso('os campos do registro só no orçamento, obrigatórios', () => {
  const e = JSON.parse(pedido('orcamento').esquema);
  for (const c of CAMPOS) { assert.ok(c in e.properties, c); assert.ok(e.required.includes(c), c); }
  assert.deepEqual(e.properties.preco_confere.enum, ['', 'claro', 'a_confirmar', 'corrigido']);
  assert.deepEqual(e.properties.frete.enum, ['', 'incluso', 'nao_incluso', 'gratis', 'a_combinar']);
  for (const papel of ['prospeccao', 'secretaria']) {
    const p = JSON.parse(pedido(papel).esquema);
    for (const c of CAMPOS) assert.ok(!(c in p.properties) && !p.required.includes(c), papel + ' ' + c);
  }
});
caso('as regras: confirmar o que o preço cobre, o total calculado, o "sem frete", o que foge do pedido e quem não atende', () => {
  const r = pedido('orcamento').regras;
  assert.match(r, /O preço só entra no registro com claro/);
  assert.match(r, /os 330 são das 7 de 5x5 e das 14 de 2,5x7\?/);
  assert.match(r, /Um total que você mesma calculou só vale se a pessoa confirmar/);
  assert.match(r, /"sem frete" é ambíguo/);
  assert.match(r, /é pinus ou araucária\?/);
  assert.match(r, /- nao_atende: .*Quem não atende sai da missão e não conta como resposta/);
  assert.doesNotMatch(pedido('secretaria').regras, /preco_confere/);
});
caso('o "Gravar a resposta": o preço só com "claro"; o registro depois, sem tirar a linha', () => {
  const g = no('Gravar a resposta').parameters;
  assert.match(g.query, /ml\.gravar_resposta\(NULLIF\(\$1::text, ''\)::bigint, \$2::bigint, \$3, CASE WHEN \$21 = 'claro' THEN \$4 ELSE '' END, \$5, \$6, \$7\)/);
  assert.match(g.query, /LEFT JOIN LATERAL \(SELECT CASE WHEN \(g\.g->>'ok'\)::boolean THEN ml\.registrar_proposta\(NULLIF\(\$1::text, ''\)::bigint, \$2::bigint, \$21, \$22, \$23, \$24, \$25, \$4\) END AS reg\s+WHERE \(g\.g->>'ok'\)::boolean\) rg ON true/);
  assert.ok(g.query.indexOf('ml.gravar_resposta(') < g.query.indexOf('ml.registrar_proposta('));
  const expr = g.options.queryReplacement.replace(/^=\{\{\s*/, '').replace(/\s*\}\}$/, '');
  const v = new Function('$', '$json', 'return ' + expr)(() => mk({ mensagem_id: '9', contato_id: '1', reservar: '' }),
    { r: { resposta: 'oi', preco: '330', estado: 'respondeu', preco_confere: 'a_confirmar', preco_cobre: 'as 7', frete: 'gratis', fora_do_pedido: '', nao_atende: '' } });
  assert.equal(v.length, 39);
  assert.deepEqual(v.slice(20, 25), ['a_confirmar', 'as 7', 'gratis', '', '']);
  // Sem os campos (prospecção, secretária, lembrete), vão vazios.
  const v2 = new Function('$', '$json', 'return ' + expr)(() => mk({ mensagem_id: '', contato_id: '1' }), { r: { resposta: 'oi', preco: '', estado: 'respondeu' } });
  assert.deepEqual(v2.slice(20, 25), ['', '', '', '', '']);
});
caso('o parecer (o 40): a alternativa nunca é a recomendação só por ser mais barata; quem não atende à parte', () => {
  const w40 = JSON.parse(fs.readFileSync('n8n/40 - Parecer - Montar parecer.json', 'utf8'));
  const js = w40.nodes.find(x => x.name === 'Montar o pedido').parameters.jsCode;
  assert.match(js, /fora_do_pedido é uma alternativa.*nunca é a recomendação principal só por ser mais barata/);
  assert.match(js, /menor_preco e o menor_prazo já contam só as propostas dentro do pedido/);
  assert.match(js, /nao_atendem não vende o que foi pedido/);
  assert.match(js, /quem não atende o pedido, com o motivo/);
});
console.log(`Registro do preço: ${n} casos certos.`);
