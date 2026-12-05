// Teste: a abertura que saiu cortada antes do sql/065 (DEC-234). O 21 lê a pergunta da abertura que ficou de fora
// (ml.pergunta_da_abertura_que_ficou) e pede à IA que a faça uma vez, como continuação, sem cumprimentar de novo; no
// lembrete e no retorno, nunca. Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/abertura_cortada.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const w21 = ler('21 - Conversas - Responder'); const w22 = ler('22 - Conversas - Enviar');
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), isExecuted: true });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const PERGUNTA = 'Quem responde o WhatsApp do consultório quando você está atendendo?';
const pedido = (modo, ficou, extra = {}) => new Function('$', no(w21, 'Montar o pedido').parameters.jsCode)(nome => ({
  'Ler o contexto': mk({ c: { papel: 'prospeccao', negocio: 'exemplo', briefing: { objetivo: 'prospecção' }, conversa: [], contato: { estado: 'respondeu' }, contato_id: 7, ...extra }, abertura_que_ficou: ficou }),
  'Usar a mensagem certa': { isExecuted: false }, 'Receber o pedido': mk({ modo, mensagem_id: modo === 'retorno' ? '' : 9, imagem: '', imagem_tipo: '' }),
  'Ler as fotos': { isExecuted: false } })[nome])[0].json;

caso('o 21 lê a pergunta da abertura que ficou, fora do lembrete e do retorno', () => {
  const q = no(w21, 'Ler o contexto').parameters.query;
  assert.match(q, /CASE WHEN \$3 NOT IN \('lembrar', 'retorno', 'retomada'\) THEN ml\.pergunta_da_abertura_que_ficou\(NULLIF\(x\.c->>'contato_id', ''\)::bigint\) END AS abertura_que_ficou/);
});
caso('com a pergunta que ficou, o pedido manda fazê-la uma vez, sem cumprimentar de novo', () => {
  const p = pedido('nova', PERGUNTA);
  const t = JSON.stringify(p);
  assert.ok(t.includes('A ABERTURA SAIU CORTADA (DEC-234)'), 'a regra não entrou no pedido');
  assert.ok(t.includes('A pergunta da abertura: ' + PERGUNTA), 'a pergunta não entrou no pedido');
  assert.match(t, /faça essa pergunta uma vez/); assert.match(t, /sem cumprimentar de novo nem se apresentar de novo/);
});
caso('a pergunta que ficou entra limpa e curta (texto do banco, sem quebra nem controle)', () => {
  const t = JSON.stringify(pedido('nova', 'Pergunta\ncom\u0007quebra   e   ' + 'x'.repeat(400)));
  assert.ok(t.includes('A pergunta da abertura: Pergunta com quebra e '), 'a pergunta não foi limpa');
  assert.ok(!t.includes('x'.repeat(301)), 'a pergunta passou de 300 letras');
});
caso('sem pergunta que ficou, no lembrete, no retorno ou depois da missão, o pedido não fala da abertura', () => {
  assert.ok(!JSON.stringify(pedido('nova', null)).includes('ABERTURA SAIU CORTADA'));
  assert.ok(!JSON.stringify(pedido('nova', '')).includes('ABERTURA SAIU CORTADA'));
  assert.ok(!JSON.stringify(pedido('lembrar', PERGUNTA)).includes('ABERTURA SAIU CORTADA'));
  // Depois da missão, a pergunta da prospecção não volta (o pedido já diz para não perguntar nada).
  assert.ok(!JSON.stringify(pedido('nova', PERGUNTA, { depois_da_missao: true })).includes('ABERTURA SAIU CORTADA'));
});
caso('a nota do 22 diz que a abertura sai em balões, sem descartar no meio (DEC-271)', () => {
  const t = JSON.stringify(w22.nodes.filter(x => x.type.endsWith('stickyNote')).map(x => x.parameters.content));
  assert.match(t, /saem um balão por linha, sem descartar balão porque a pessoa respondeu no meio/); assert.ok(!/abertura da prospecção sai em duas/.test(t));
});
console.log(`\n${n} casos da abertura cortada passaram.`);
