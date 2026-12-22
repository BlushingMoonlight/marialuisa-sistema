// Teste: quem decide, indicado pela empresa na prospecção (DEC-196, trava 55). No 21, a IA marca o nome, o número, o
// papel e a primeira mensagem só na prospecção; o número é normalizado como no banco e embaralhado com a chave do
// servidor; a "Gravar a resposta" chama a ml.registrar_indicacao com os valores; o aviso vai ao 30, que diz o que o
// Jean faz pelo número do lote. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/quem_decide.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import crypto from 'node:crypto';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w21 = ler('21 - Conversas - Responder'), w30 = ler('30 - Avisos - Avisar o Jean');
const CHAVE = 'chave-de-teste';
const embaralhar = r => new Function('$input', '$env', 'require', no(w21, 'Embaralhar o número indicado').parameters.jsCode)(
  mk({ r, outro: 1 }), { ML_HMAC_CHAVE: CHAVE }, x => (x === 'crypto' ? crypto : null))[0].json;

caso('o número indicado é normalizado como no banco e embaralhado', () => {
  const casos = [['(47) 99876-' + '0962', '5547' + '99876' + '0962'], ['47 9876-' + '0962', '5547' + '99876' + '0962'], ['47 3456-' + '0961', '5547' + '3456' + '0961'],
    ['+55 47 99876 ' + '0962', '5547' + '99876' + '0962'], ['0 47 99876-' + '0962', '5547' + '99876' + '0962'], ['99876-' + '0962', ''], ['', '']];
  for (const [bruto, norm] of casos) {
    const x = embaralhar({ indicou_nome: 'Fulana', indicou_numero: bruto });
    assert.equal(x.ind.normalizado, norm, bruto);
    assert.equal(x.ind.hmac, norm ? crypto.createHmac('sha256', CHAVE).update(norm).digest('hex') : '', bruto);
    assert.equal(x.outro, 1);
  }
  assert.equal(embaralhar({ indicou_nome: '', indicou_numero: '47 99876-' + '0962' }).ind.hmac, '', 'sem o nome, nada');
});
caso('a IA marca a indicação só na prospecção', () => {
  const js = no(w21, 'Montar o pedido').parameters.jsCode;
  assert.match(js, /\.\.\.\(prospeccao \? \{ indicou_nome: \{ type: 'string' \}, indicou_numero/);
  assert.match(js, /\.\.\.\(prospeccao \? \['indicou_nome', 'indicou_numero', 'indicou_papel', 'indicou_mensagem'/);
  assert.match(js, /Nunca invente o número/);
});
caso('a "Gravar a resposta" chama a ml.registrar_indicacao, com os valores', () => {
  const g = no(w21, 'Gravar a resposta').parameters;
  assert.match(g.query, /ml\.registrar_indicacao\(\$2::bigint, NULLIF\(\$26::text, ''\), NULLIF\(\$27::text, ''\), NULLIF\(\$28::text, ''\), NULLIF\(\$29::text, ''\), \$30, \$31\)/);
  const valores = new Function('$', '$json', 'return ' + g.options.queryReplacement.replace(/^=\{\{/, '').replace(/\}\}$/, ''))(
    () => mk({ mensagem_id: '1', contato_id: '2', reservar: '' }), { r: { indicou_nome: 'Fulana', indicou_mensagem: 'Oi' }, ind: { normalizado: '5547', hmac: 'h' } });
  assert.equal(valores.length, 39); assert.deepEqual(valores.slice(25, 31), ['Fulana', '', '5547', 'h', '', 'Oi']);
  assert.ok(w21.connections['É retorno?'].main[1].some(c => c.node === 'Embaralhar o número indicado'));
  assert.equal(w21.connections['Embaralhar o número indicado'].main[0][0].node, 'Gravar a resposta');
  assert.ok(w21.connections['Gravar a resposta'].main[0].some(c => c.node === 'Avisar a indicação?'));
  assert.equal(w21.connections['Avisar a indicação?'].main[0][0].node, 'Avisar a indicação');
});
caso('o "não é comigo" sem o número (DEC-386): a IA marca o nao_e_comigo e a "Gravar a resposta" chama a ml.marcar_nao_e_comigo com o $37', () => {
  const js = no(w21, 'Montar o pedido').parameters.jsCode;
  assert.match(js, /\.\.\.\(prospeccao \? \{ nao_e_comigo: \{ type: 'boolean' \} \} : \{\}\)/);
  assert.match(js, /'resposta_sem_horario', 'chamar_em', 'nao_e_comigo'\] : \[\]\)/);
  assert.match(js, /- nao_e_comigo \(DEC-386\): true quando a última mensagem da empresa diz que o assunto não é com quem respondeu/);
  const g = no(w21, 'Gravar a resposta').parameters;
  assert.match(g.query, /LATERAL \(SELECT CASE WHEN num_nulls\(robo2\.robo\) >= 0 AND \(g\.g->>'ok'\)::boolean AND \$37 = 'true' AND \$26 = '' THEN ml\.marcar_nao_e_comigo\(\$2::bigint\) END AS comigo\) comigo2,\n/);
  const valores = (r) => new Function('$', '$json', 'return ' + g.options.queryReplacement.replace(/^=\{\{/, '').replace(/\}\}$/, ''))(
    () => mk({ mensagem_id: '1', contato_id: '2', reservar: '' }), { r, ind: {} });
  assert.equal(valores({ nao_e_comigo: true })[36], 'true');
  assert.equal(valores({})[36], 'false');
});
caso('o 30 diz o que o Jean faz, pelo número do lote', () => {
  const js = no(w30, 'Montar o aviso').parameters.jsCode;
  const aviso = (detalhe, nome) => new Function('$', '$input', js)(x => ({ 'Receber o aviso': mk({ evento: 'indicacao', missao_id: '5', detalhe }) })[x], mk({ nome }))[0].json;
  const a = aviso('Clínica Exemplo indicou Fulana (comercial) como quem decide, final 0962. A primeira mensagem para Fulana, que só sai com o seu ok, é esta, Oi, Fulana, tudo bem? (o lote 12)', 'a prospecção das clínicas');
  assert.match(a.assunto, /Indicaram quem decide$/);
  assert.match(a.texto, /^Na prospecção das clínicas, Clínica Exemplo indicou Fulana \(comercial\) como quem decide, final 0962\. .*\(o lote 12\)\. Se quiser que eu chame, me diga que aprova o lote 12, aqui ou no Projeto\. Se não, que recusa\.$/);
  assert.match(aviso('Clínica Exemplo indicou Fulana como quem decide. Não posso chamar, porque o número não está na conversa', '').texto, /Se quiser falar com essa pessoa, me diga como\.$/);
});
console.log(`Quem decide: ${n} casos certos.`);
