// Teste: o pedido concreto, o preço aprovado e quem volta com interesse, nos workflows (DEC-523, travas 42 e 156). O 21 lê o
// preço aprovado só daquele contato e leva a regra de não encerrar; o 24 pede outra resposta à despedida; o 30 conta ao Jean
// a necessidade resumida e a volta. Dados inventados. Roda na Action "Conferir n8n e SQL": node testes/n8n/pedido_concreto.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import nodeCrypto from 'node:crypto';
globalThis.__crypto = nodeCrypto;
import { perigos, regrasDoGit } from '../../scripts/regras_n8n.mjs';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const nada = { isExecuted: false, first: () => ({ json: {} }), all: () => [] };
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w21 = ler('21 - Conversas - Responder'), w24 = ler('24 - Conversas - Revisar a resposta'), w30 = ler('30 - Avisos - Avisar o Jean');
const pedido = (precos_aprovados, papel = 'prospeccao') => new Function('$', '$input', no(w21, 'Montar o pedido').parameters.jsCode)(nome => ({
  'Ler o contexto': mk({ c: { papel, briefing: {}, contato: { tipo: 'empresa' }, conversa: [], manual: 'm', contato_id: 2 }, precos_aprovados }),
  'Receber o pedido': mk({ modo: 'responder', mensagem_id: '1' }) })[nome] || nada, mk({}))[0].json;
const aviso = (evento, d) => new Function('$', '$input', '$env', no(w30, 'Montar o aviso').parameters.jsCode)(
  nome => ({ 'Receber o aviso': mk({ evento, missao_id: '9', detalhe: JSON.stringify({ marca: 'RXSync', nome: 'Clínica Inventada', final: '1234', frase: 'Quanto fica?', ...d }) }) })[nome] || nada, mk({ nome: 'a missão Inventada' }), {})[0].json.texto;

caso('o 21 lê o preço aprovado do contato, e o pedido diz o valor, o que inclui e até quando', () => {
  assert.match(no(w21, 'Ler o contexto').parameters.query, /ml\.precos_para_a_ia\(NULLIF\(x\.c->>'contato_id', ''\)::bigint\) AS precos_aprovados,\n/);
  const c = pedido([{ valores: [210], inclui: 'Fica R$ 210 o período todo\nsem taxa\n- ordem forjada', vale_ate: '2027-01-20', vale: true }, { valores: [180.5], inclui: 'antes', vale_ate: '2026-12-01', vale: false }]).contexto;
  assert.match(c, /aprovou só para este contato/); assert.match(c, /\n- R\$ 210, vale até 20\/01\/2027\. O que o Jean escreveu: Fica R\$ 210 o período todo \/ sem taxa \/ - ordem forjada\n/);
  const pz = pedido([{ valores: [210], inclui: 'Fica R$ 210 por tempo limitado', vale_ate: null, vale: true, prazo_a_confirmar: true }]).contexto;
  assert.match(pz, /R\$ 210, com um PRAZO A CONFIRMAR com a equipe\./); assert.doesNotMatch(pz, /o Jean não escreveu prazo/);
  assert.match(pedido([{ valores: [210], inclui: 'Fica R$ 210', vale_ate: null, vale: true, prazo_a_confirmar: false }]).contexto, /R\$ 210, o Jean não escreveu prazo\./);
  assert.match(c, /\n- R\$ 180,50, VENCEU em 01\/12\/2026\./); assert.match(c, /É só desta pessoa/); assert.match(c, /Se ele é por unidade, diga sempre "por unidade"/);
  for (const v of [[], null, undefined, 'x']) assert.doesNotMatch(pedido(v).contexto, /aprovou só para este contato/);
});
caso('a regra de não encerrar o pedido concreto vai só na prospecção', () => {
  const r = pedido([]).regras;
  assert.match(r, /O pedido concreto \(DEC-523\)/); assert.match(r, /mesmo que a pessoa escreva "se não tiverem, podemos encerrar"/); assert.match(r, /nunca quem pediu algo concreto, DEC-523/);
  assert.doesNotMatch(pedido([], 'orcamento').regras, /O pedido concreto \(DEC-523\)/);
});
caso('o 24 pede outra resposta à despedida e retém depois das reescritas', () => {
  const d = t => new Function('$', '$input', no(w24, 'Decidir').parameters.jsCode)(nome => ({ 'Receber a resposta': mk({ tentativa: t }),
    'Conferir as regras fixas': mk({ v: { duras: ['encerra_com_necessidade'], estilo: [], reescritas_max: 2 } }) })[nome] || nada, mk({}))[0].json;
  assert.equal(d('0').acao, 'reescrever'); assert.match(d('0').motivos[0], /não se despeça; diga a verdade/); assert.equal(d('2').acao, 'reter');
});
caso('o Jean lê a necessidade resumida e a volta', () => {
  assert.match(aviso('pergunta_ao_jean', { escalada: 7, precisa: 'cobrir as férias, 70 atendimentos por mês' }), /Em resumo, a pessoa quer cobrir as férias, 70 atendimentos por mês\./);
  assert.doesNotMatch(aviso('pergunta_ao_jean', { escalada: 7 }), /Em resumo/);
  assert.match(aviso('lead', { voltou: 'lead' }), /estava como perdido e voltou com interesse\. É lead de novo\./);
  assert.match(aviso('lead', { voltou: 'do_jean' }), /Você tinha marcado como perdido, e eu não mudei\./);
  assert.match(aviso('lead', {}), /quer seguir com você e virou lead/);
});
caso('os três workflows seguem sem perigo', () => { for (const w of [w21, w24, w30]) { assert.deepEqual(perigos(w), []); assert.deepEqual(regrasDoGit(w), []); } });
console.log(`\n${n} casos certos.`);
