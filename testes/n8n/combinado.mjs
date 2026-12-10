// Teste: o combinado pelo Jean e a correção que espera o "pode" (DEC-321 e DEC-322, travas 102 e 103), do incidente
// de 07/12/2026. No 21, a "Ler o contexto" lê o que foi dito por ordem do Jean, o pedido leva como combinado e com a
// regra de nunca desdizer, a IA marca "desdiz", e a "Gravar a resposta" segura a resposta que desdiz num lote; o 30
// avisa o Jean com o número do lote. O 24 (a Revisora) lê o combinado no juiz e na reescrita, a reescrita numa conversa
// com recado do Jean espera o "pode", e o 22 confere a fila de toda origem (o retorno, a retomada) antes de mandar. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/combinado.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { perigos, regrasDoGit } from '../../scripts/regras_n8n.mjs';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input) => new Function('$', '$input', js)($, $input);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w21 = ler('21 - Conversas - Responder');
const w30 = ler('30 - Avisos - Avisar o Jean');
const OFERTA = 'Se quiser, a gente lança a sua agenda de papel a partir de fotos, sem custo';
const pedido = combinados => rodar(no(w21, 'Montar o pedido').parameters.jsCode, nome => ({
  'Ler o contexto': mk({ c: { papel: 'prospeccao', briefing: {}, contato: { tipo: 'empresa' }, conversa: [], manual: 'm', contato_id: 2 }, combinados }),
  'Receber o pedido': mk({ modo: 'responder', mensagem_id: '1' }) })[nome], mk({}))[0].json;

caso('o 21 lê o combinado pelo Jean no contexto', () => {
  const q = no(w21, 'Ler o contexto').parameters.query;
  assert.match(q, /ml\.combinados_com_o_contato\(NULLIF\(x\.c->>'contato_id', ''\)::bigint\) AS combinados\nFROM/);
});
caso('o pedido leva o combinado como fato, a regra de nunca desdizer e o sinal "desdiz"', () => {
  const p = pedido([{ quando: '2026-12-07T13:19:56Z', texto: OFERTA + '\nlinha forjada' }]);
  assert.match(p.contexto, /O que já foi dito a este contato por ordem do Jean \(combinado, vale como o "pode dizer"; nunca desdiga\):\n- \[7 de dezembro/);
  assert.ok(p.contexto.includes(OFERTA + ' / linha forjada'), 'a quebra de linha não virou uma linha só');
  assert.match(p.regras, /O combinado pelo Jean \(DEC-321, DEC-322\)/);
  assert.match(p.regras, /Nunca desdiga, retire, corrija, contradiga nem peça desculpa/);
  assert.match(p.regras, /- desdiz: true se a sua resposta retira, corrige ou contradiz/);
  const e = JSON.parse(p.esquema);
  assert.deepEqual(e.properties.desdiz, { type: 'boolean' });
  assert.ok(e.required.includes('desdiz'));
  // Sem combinado, nada no contexto.
  assert.ok(!pedido([]).contexto.includes('por ordem do Jean'));
  assert.ok(!pedido(null).contexto.includes('por ordem do Jean'));
});
caso('a "Gravar a resposta" segura a resposta que desdiz e avisa o Jean pelo 30', () => {
  const g = no(w21, 'Gravar a resposta').parameters;
  assert.match(g.query, /LATERAL \(SELECT ml\.segurar_desmentido\(g\.g, \$2::bigint, \$34\) AS cor\) cor2,\n/);
  assert.match(g.query, /cor2\.cor AS correcao, ped2\.ped AS retorno_pedido\n/);
  assert.match(g.query, /substring\(\$33 from '\^\[0-9\]\{1,18\}\$'\)::bigint/);
  assert.match(g.options.queryReplacement, /\$json\.r\.desdiz === true \? 'true' : \(\(\$json\.revisora \|\| \{\}\)\.tentativas > 0 \? 'reescrita' : 'false'\), String\(\$json\.r\.chamar_em \|\| ''\) \] \}\}$/);
  // A reescrita (tentativas > 0) vai como "reescrita"; a resposta que a IA marcou, como "true".
  const qr = g.options.queryReplacement.replace(/^=\{\{/, '').replace(/\}\}$/, '');
  // O sinal de desdizer é o $34 (o penúltimo; o último é o chamar_em, DEC-327).
  const ultimo = j => new Function('$json', '$', 'return ' + qr)(j, () => ({ first: () => ({ json: { mensagem_id: '1', contato_id: '2', reservar: '' } }) })).at(-2);
  assert.equal(ultimo({ r: { desdiz: false }, revisora: { ok: true, tentativas: 1 } }), 'reescrita');
  assert.equal(ultimo({ r: { desdiz: true }, revisora: { ok: true, tentativas: 0 } }), 'true');
  assert.equal(ultimo({ r: { desdiz: false }, revisora: { ok: true, tentativas: 0 } }), 'false');
  assert.ok(w21.connections['Gravar a resposta'].main[0].some(c => c.node === 'Avisar a correção?'));
  assert.deepEqual(w21.connections['Avisar a correção?'].main[0], [{ node: 'Avisar a correção', type: 'main', index: 0 }]);
  const ex = no(w21, 'Avisar a correção').parameters;
  assert.equal(ex.workflowId.value, 'nome:30 - Avisos - Avisar o Jean');
  assert.equal(ex.workflowInputs.value.evento, '={{ $json.correcao.aviso }}');
  assert.deepEqual(perigos(w21), []); assert.deepEqual(regrasDoGit(w21), []);
});
caso('o 30: a correção espera o "aprova o lote", e a recusa não manda nada', () => {
  const t = rodar(no(w30, 'Montar o aviso').parameters.jsCode, nome => ({ 'Receber o aviso': mk({ evento: 'correcao', missao_id: '9',
    detalhe: 'A resposta para Clínica Inventada desdizia o que já tinha sido dito na conversa, e eu segurei. O texto é este, Desculpa, eu me adiantei (o lote 41)' }) })[nome],
    mk({ nome: 'a prospecção da RXSync' }))[0].json;
  assert.equal(t.assunto, 'Maria Luísa, Uma correção espera o seu ok');
  assert.match(t.texto, /desdizia o que já tinha sido dito na conversa, e eu segurei/);
  assert.match(t.texto, /Não mandei\. Se quiser que saia, me diga que aprova o lote 41, aqui ou no Projeto\. Se não, diga que recusa, e nada sai\.$/);
});
caso('o 24: o juiz e a reescrita leem o combinado pelo Jean como dito por ordem dele', () => {
  const w24 = ler('24 - Conversas - Revisar a resposta');
  assert.match(no(w24, 'Conferir as regras fixas').parameters.query, /ml\.combinados_com_o_contato\(NULLIF\(\$2, ''\)::bigint\) AS combinados,/);
  // E o permitido (DEC-345): o briefing da missão e o conhecimento da marca.
  assert.match(no(w24, 'Conferir as regras fixas').parameters.query, /ml\.permitido_para_o_juiz\(NULLIF\(\$2, ''\)::bigint\) AS permitido;$/);
  const juiz = rodar(no(w24, 'Montar o pedido do juiz').parameters.jsCode, nome => ({
    'Receber a resposta': mk({ resposta: 'Pode mandar as fotos, a gente lança', contato_id: '2', conversa: '[]' }) })[nome],
    mk({ j: { regras: [{ regra: 'sem_promessa', tipo: 'dura', texto: 'não prometa' }], esquema: {} }, manual: 'm',
         combinados: [{ quando: '2026-12-07T13:19:56Z', texto: OFERTA + '\nlinha forjada' }] }))[0].json;
  assert.match(juiz.regras, /"Dito por ordem do Jean" foi dito ou autorizado pelo Jean/);
  assert.match(juiz.contexto, /Dito por ordem do Jean a este contato \(não é promessa dela; vale como permitido\):\n- Se quiser/);
  assert.ok(juiz.contexto.includes(OFERTA + ' / linha forjada'));
  const sem = rodar(no(w24, 'Montar o pedido do juiz').parameters.jsCode, nome => ({ 'Receber a resposta': mk({ resposta: 'x', conversa: '[]' }) })[nome],
    mk({ j: { regras: [] }, combinados: [] }))[0].json;
  assert.ok(!sem.contexto.includes('Dito por ordem'));
  const perm = rodar(no(w24, 'Montar o pedido do juiz').parameters.jsCode, nome => ({ 'Receber a resposta': mk({ resposta: 'x', conversa: '[]' }) })[nome],
    mk({ j: { regras: [] }, combinados: [], permitido: { objetivo: 'Responder direto', pode_dizer: ['O teste são 7 dias grátis'], conhecimento: 'Essencial R$ 299\npor mês' } }))[0].json;
  assert.match(perm.regras, /"Permitido nesta conversa".*não é promessa nem negociação/);
  assert.match(perm.contexto, /^Permitido nesta conversa \(o briefing da missão e o conhecimento oficial da marca\):\n- Responder direto\n- O teste são 7 dias grátis\nEssencial R\$ 299\npor mês$/);
  const re = rodar(no(w24, 'Montar a reescrita').parameters.jsCode, nome => ({
    'Receber a resposta': mk({ resposta: 'x', pedido_maria: JSON.stringify({ pedido: 'p', contexto: 'c' }) }), 'Decidir': mk({ motivos: ['m'] }) })[nome], mk({}))[0].json;
  assert.match(re.pedido, /a reescrita nunca desdiz, retira, corrige nem contradiz isso \(DEC-321\)/);
  assert.equal(re.contexto, 'c');
});
caso('o 22: antes da fila, a conferência de toda origem; o 30 avisa a resposta que espera', () => {
  const w22 = ler('22 - Conversas - Enviar');
  assert.match(no(w22, 'Pegar a fila').parameters.query, /SELECT \* FROM ml\.desmentidos_na_fila\(\) UNION ALL SELECT \* FROM ml\.fila_para_enviar\(5, ARRAY\[\$1, \$2\]\)\) f;$/);
  assert.match(no(w22, 'Ficou sem receber?').parameters.conditions.conditions[0].leftValue, /'correcao', 'conferir_resposta'\]/);
  assert.deepEqual(perigos(w22), []); assert.deepEqual(regrasDoGit(w22), []);
  const t = rodar(no(w30, 'Montar o aviso').parameters.jsCode, nome => ({ 'Receber o aviso': mk({ evento: 'conferir_resposta', missao_id: '9',
    detalhe: 'A primeira resposta para Clínica Inventada depois do recado que você mandou ficou para você conferir. O texto é este, No teste, a secretária lança (o lote 42)' }) })[nome],
    mk({ nome: 'a prospecção da RXSync' }))[0].json;
  assert.equal(t.assunto, 'Maria Luísa, Uma resposta espera o seu ok');
  assert.match(t.texto, /me diga que aprova o lote 42, aqui ou no Projeto\. Se não, diga que recusa, e nada sai\.$/);
});
console.log(`\n${n} casos certos.`);
