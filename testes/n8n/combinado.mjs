// Teste: o combinado pelo Jean e a correção que espera o "pode" (DEC-321 e DEC-322, travas 102 e 103), do incidente
// de 07/12/2026. No 21, a "Ler o contexto" lê o que foi dito por ordem do Jean, o pedido leva como combinado e com a
// regra de nunca desdizer, a IA marca "desdiz", e a "Gravar a resposta" segura a resposta que desdiz num lote; o 30
// avisa o Jean com o número do lote. O 24 (a Revisora) lê o combinado no juiz e na reescrita, a reescrita numa conversa
// com recado do Jean espera o "pode", e o 22 confere a fila de toda origem (o retorno, a retomada) antes de mandar. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/combinado.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import nodeCrypto from 'node:crypto';
globalThis.__crypto = nodeCrypto;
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
  assert.match(q, /ml\.combinados_com_o_contato\(NULLIF\(x\.c->>'contato_id', ''\)::bigint\) AS combinados,\n/);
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
  assert.match(g.query, /LATERAL \(SELECT CASE WHEN num_nulls\(mat2\.mat\) >= 0 THEN ml\.segurar_desmentido\(g\.g, \$2::bigint, \$34\) END AS cor\) cor2,\n/);
  assert.match(g.query, /ml\.correcao_com_robo\(cor2\.cor, \$2::bigint, \$1 <> '' AND \$36 = 'true', \$13 = 'true' OR \$11 = 'true' OR COALESCE\(\$7, ''\) NOT IN \('', 'respondeu'\)\) AS correcao, ped2\.ped AS retorno_pedido, mp2\.mp AS mesma_pessoa\n/);
  // O aviso da correção diz quando do outro lado pode ser um robô (DEC-480): escolhido no SELECT do alto, depois da marca do robô.
  assert.ok(g.query.indexOf('ml.correcao_com_robo(') < g.query.indexOf('FROM (SELECT ml.saida_pela_ia'), 'a escolha do texto fora do SELECT do alto');
  assert.match(g.query, /substring\(\$33 from '\^\[0-9\]\{1,18\}\$'\)::bigint/);
  assert.match(g.options.queryReplacement, /\$json\.r\.desdiz === true \? 'true' : \(\(\$json\.revisora \|\| \{\}\)\.tentativas > 0 \? 'reescrita' : 'false'\), String\(\$json\.r\.chamar_em \|\| ''\), String\(\$json\.r\.so_robo === true\), String\(\$json\.r\.nao_e_comigo === true\), /);
  // A reescrita (tentativas > 0) vai como "reescrita"; a resposta que a IA marcou, como "true".
  const qr = g.options.queryReplacement.replace(/^=\{\{/, '').replace(/\}\}$/, '');
  // O sinal de desdizer é o $34 (o sexto de trás para a frente; depois vêm o chamar_em, DEC-327, o so_robo, DEC-370, o nao_e_comigo, DEC-386, o que a pessoa disse ser, DEC-450, e como a pessoa chegou, DEC-454).
  const ultimo = j => new Function('$json', '$', 'return ' + qr)(j, () => ({ first: () => ({ json: { mensagem_id: '1', contato_id: '2', reservar: '' } }) })).at(-6);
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
  assert.match(no(w24, 'Conferir as regras fixas').parameters.query, /ml\.combinados_com_o_contato\(NULLIF\(\$2::text, ''\)::bigint\) AS combinados,/);
  // E o permitido (DEC-345): o briefing da missão e o conhecimento da marca.
  assert.match(no(w24, 'Conferir as regras fixas').parameters.query, /ml\.permitido_para_o_juiz\(NULLIF\(\$2::text, ''\)::bigint\) AS permitido;$/);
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
  assert.match(perm.contexto, /^Permitido nesta conversa \(o briefing da missão\):\n- Responder direto\n- O teste são 7 dias grátis$/);
  assert.match(perm.conhecimento, /^Permitido nesta conversa \(o conhecimento oficial da marca\):\nEssencial R\$ 299\npor mês$/);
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
caso('o 30: as perguntas de mais de 24 horas num aviso só, com quantas e quais, também quando são muitas (DEC-557)', () => {
  const aviso = (detalhe, missao = '') => rodar(no(w30, 'Montar o aviso').parameters.jsCode, nome => ({ 'Receber o aviso': mk({ evento: 'conferir_resposta', missao_id: missao, detalhe }) })[nome], mk(missao ? { nome: 'o orçamento do piso' } : {}))[0].json;
  const um = aviso('perguntas_ao_jean 1. Pergunta de mais de 24 horas, Empresa Inventada (20 dias)', '9');
  assert.equal(um.assunto, 'Maria Luísa, Uma conversa espera você');
  assert.equal(um.texto, 'No orçamento do piso, não respondi sozinha a esta conversa. Pergunta de mais de 24 horas, Empresa Inventada (20 dias). Para responder, me peça um recado para a pessoa. Se ela escrever de novo, eu respondo.');
  const muitas = aviso('perguntas_ao_jean 150. Pergunta de mais de 24 horas, ' + Array.from({ length: 150 }, (_, i) => 'Empresa Inventada Número ' + (i + 1) + ' (20 dias)').join(', '));
  assert.match(muitas.texto, /^Não respondi sozinha a estas 150 conversas\. /);
  const ditas = (muitas.texto.match(/\(20 dias\)/g) || []).length;
  assert.ok(ditas > 60 && muitas.texto.includes('(20 dias), e mais ' + (150 - ditas) + '. Para responder'), muitas.texto.slice(-200)); assert.ok(muitas.texto.length < 3300);
});
caso('o 30: os textos velhos que uma pausa deixou para trás, num aviso só, com o "pode" ou o número do lote (DEC-560)', () => {
  const aviso = detalhe => rodar(no(w30, 'Montar o aviso').parameters.jsCode, nome => ({ 'Receber o aviso': mk({ evento: 'conferir_resposta', missao_id: '', detalhe }) })[nome], mk({}))[0].json;
  const base = 'textos_velhos 12 mensagens escritas há mais de 24 horas estão presas, de a prospecção A (8 aberturas), a prospecção B (4 aberturas). Com o seu pode, eu acerto a data';
  const pode = aviso(base + ' (o lote 42, pode)');
  assert.equal(pode.assunto, 'Maria Luísa, Mensagens antigas esperam o seu ok');
  assert.equal(pode.texto, base.slice(14) + '. Se puder, me responda pode. Depois de um dia, ou de outra ordem sua, me diga que aprova o lote 42, aqui ou no Projeto. Se não, diga que recusa o lote 42. Sem isso, nada sai.');
  assert.equal(aviso(base + ' (o lote 42)').texto, base.slice(14) + '. Para liberar, me diga que aprova o lote 42, aqui ou no Projeto. Se não, diga que recusa o lote 42. Sem isso, nada sai.');
});
caso('no 20, a mensagem do Jean mandada do aparelho dela: só o texto novo, na conversa individual, sem encaminhada (DEC-345)', () => {
  const crypto = globalThis.__crypto;
  const w20 = ler('20 - Conversas - Receber mensagem');
  const lerJs = no(w20, 'Ler a mensagem').parameters.jsCode;
  const agora = Math.floor(Date.now() / 1000);
  const contato = '55119000' + '00009', dela = '55119000' + '00008';
  const corpo = (o = {}) => mk({ body: { event: 'messages.upsert', instance: 'maria-luisa', data: {
    key: { remoteJid: contato + '@s.whatsapp.net', fromMe: true, id: 'ABC123', addressingMode: 'pn', ...(o.key || {}) },
    message: o.message || { conversation: 'pode ficar com 30 dias grátis' }, messageTimestamp: o.ts ?? agora } } });
  const l = rodar(lerJs, () => null, corpo())[0].json;
  assert.equal(l.do_aparelho, true); assert.equal(l.evolution_id, 'ABC123'); assert.equal(l.pessoa, contato); assert.equal(l.tipo, 'texto');
  // Encaminhada, antiga, sem hora, em grupo e com foto: fora.
  assert.deepEqual(rodar(lerJs, () => null, corpo({ message: { extendedTextMessage: { text: '50% de desconto', contextInfo: { isForwarded: true } } } })), [], 'a encaminhada');
  assert.deepEqual(rodar(lerJs, () => null, corpo({ ts: agora - 3600 })), [], 'a antiga');
  assert.deepEqual(rodar(lerJs, () => null, corpo({ ts: '' })), [], 'sem a hora');
  assert.equal(rodar(lerJs, () => null, corpo({ ts: { low: agora, high: 0 } })).length, 1, 'a hora como Long');
  assert.deepEqual(rodar(lerJs, () => null, corpo({ key: { remoteJid: '1203630' + '00000001@g.us' } })), [], 'o grupo');
  assert.deepEqual(rodar(lerJs, () => null, corpo({ message: { imageMessage: { caption: 'x' } } })), [], 'a foto');
  // Na conversa só por LID, o contato vem do remoteJidAlt, nunca do senderPn (o número dela).
  const lid = rodar(lerJs, () => null, corpo({ key: { remoteJid: '99887766' + '@lid', senderPn: dela + '@s.whatsapp.net', remoteJidAlt: contato + '@s.whatsapp.net' } }))[0].json;
  assert.equal(lid.pessoa, contato); assert.ok(lid.lid);
  // A conversa com o próprio Jean (os avisos dela a ele) fica fora no "Calcular o HMAC"; a com o contato segue.
  const hm = no(w20, 'Calcular o HMAC').parameters.jsCode;
  const env = { ML_HMAC_CHAVE: 'chave-de-teste' };
  const calc = (ll, nums) => new Function('$', '$input', '$env', 'require', hm)(nome => ({ 'Ler a mensagem': mk(ll) })[nome], mk(nums), env, m => (m === 'crypto' ? crypto : null));
  assert.deepEqual(calc(l, { pessoa: contato, jean: contato, citados: [] }), [], 'a conversa com o Jean');
  const r = calc(l, { pessoa: contato, jean: '11900000' + '001', citados: [] });
  assert.equal(r.length, 1); assert.equal(r[0].json.do_aparelho, true); assert.equal(r[0].json.evolution_id, 'ABC123');
  // E vai à "Anotar a mensagem do aparelho", que só chama a função do banco.
  assert.match(no(w20, 'Anotar a mensagem do aparelho').parameters.query, /\nSELECT ml\.jean_escreveu_do_aparelho\(NULLIF\(\$1::text, ''\), NULLIF\(\$2::text, ''\), \$3, \$4\) AS r;$/);
});
console.log(`\n${n} casos certos.`);
