// Teste: o diário de bordo e o teto de verba nos workflows (DEC-217, DEC-225, travas 62 e 65). O 06 confere a verba
// antes de chamar a IA e grava cada resposta no diário; o 05 só manda de novo as mensagens que esperam com a verba
// livre; o 22 refaz os totais a cada minuto; o 02 limpa os 6 meses; o 30 avisa o teto; o 17 diz ao Jean o que houve.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/diario.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }) });
const liga = (w, de, saida = 0) => ((w.connections[de] || {}).main || [])[saida]?.map(c => c.node) || [];
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w06 = ler('06 - Sistema - Perguntar à IA');

caso('o 06 confere a verba antes de montar o pedido', () => {
  // Só o 06 avisa o teto (DEC-422, trava 128): ele lê com o true; o 70, o 76 e o 83, sem.
  assert.match(no(w06, 'Ler a reserva').parameters.query, /ml\.verba_livre\(true\) AS verba/);
  for (const [arq, nome] of [['70 - Empresa - Pesquisar leads', 'Ler os prontos e a verba'], ['76 - Empresa - Diretora', 'Ler os totais e a verba'], ['83 - Empresa - Analista', 'Fazer a rodada']]) {
    const q = JSON.parse(fs.readFileSync('n8n/' + arq + '.json', 'utf8')).nodes.find(x => x.name === nome).parameters.query;
    assert.match(q, /ml\.verba_livre\(\) AS verba/, arq + ' gastaria o alarme do teto');
  }
  assert.deepEqual(liga(w06, 'Ler a reserva'), ['Dentro da verba?']);
  assert.deepEqual(liga(w06, 'Dentro da verba?', 0), ['Montar os pedidos']);
  assert.deepEqual(liga(w06, 'Dentro da verba?', 1), ['Avisar o teto?']);
  assert.match(no(w06, 'Dentro da verba?').parameters.conditions.conditions[0].leftValue, /verba\.ok === true/);
});
caso('com o teto cortando: o aviso uma vez, e nada vai à IA', () => {
  assert.deepEqual(liga(w06, 'Avisar o teto?', 0), ['Avisar: o teto de verba']);
  assert.deepEqual(liga(w06, 'Avisar o teto?', 1), ['Devolver: o teto de verba']);
  assert.deepEqual(liga(w06, 'Avisar: o teto de verba'), ['Devolver: o teto de verba']);
  assert.equal(no(w06, 'Avisar: o teto de verba').onError, 'continueRegularOutput');
  assert.match(no(w06, 'Avisar: o teto de verba').parameters.workflowInputs.value.evento, /verba\.motivo/);
  const r = new Function('$input', no(w06, 'Devolver: o teto de verba').parameters.jsCode)(mk({}))[0].json;
  assert.deepEqual(r, { ok: false, motivo: 'teto_de_verba' });
  assert.deepEqual(liga(w06, 'Devolver: o teto de verba'), ['Anotar que rodou bem']);
});
caso('cada resposta da IA entra no diário, e a falha da gravação para o passo', () => {
  const s = no(w06, 'Somar o gasto');
  assert.match(s.parameters.query, /ml\.registrar_ia\(\$7, 'chat', \$1/);
  const vals = new Function('$', '$json', 'return ' + s.parameters.options.queryReplacement.replace(/^=\{\{|\}\}$/g, ''))(
    () => mk({ papel: 'revisora', contato_id: '42' }), { modelo: 'm', entrada: 1, saida: 1, cache: 0, r: {} });
  assert.equal(vals[5], '42'); assert.equal(vals[6], 'revisora', 'o papel que chamou vai ao diário');
  assert.equal(vals[7], 'normal', 'sem troca, a chamada é de verdade');
  const v80 = new Function('$', '$json', 'return ' + s.parameters.options.queryReplacement.replace(/^=\{\{|\}\}$/g, ''))(
    () => mk({ papel: 'supervisora', contato_id: '', troca: '7' }), { modelo: 'm', entrada: 1, saida: 1, cache: 0, r: {} });
  assert.equal(v80[7], 'troca', 'o teste de uma troca (o 80) vai marcado');
  assert.match(s.parameters.query, /CASE WHEN \$8 = 'troca' THEN 'teste_de_troca' ELSE 'ok' END/);
  assert.ok(!s.onError || s.onError === 'stopWorkflow', 'a gravação do diário não pode seguir com o erro');
  assert.match(s.parameters.query, /NULLIF\(\$6::text, ''\)::bigint/);
  assert.match(s.parameters.options.queryReplacement, /contato_id/);
  const p21 = no(ler('21 - Conversas - Responder'), 'Perguntar à IA (06)');
  assert.match(p21.parameters.workflowInputs.value.contato_id, /contato_id/, 'o 21 passa o contato ao 06');
});
caso('o 05 manda de novo as mensagens que esperam só com a verba livre', () => {
  const w = ler('05 - Sistema - Voltar à IA');
  assert.match(no(w, 'Ver a verba').parameters.query, /ml\.verba_livre_agora\(\)/);
  assert.deepEqual(liga(w, 'A verba está livre?', 0), ['Ler as que ficaram sem resposta']);
  assert.deepEqual(liga(w, 'A verba está livre?', 1), ['Anotar que rodou bem']);
  // Com a reserva ligada e o Claude fora, a OpenAI responde: as que esperam pelo teto também voltam (a revisão do PR 3).
  assert.deepEqual(liga(w, 'A IA está parada?', 1), ['Ver a verba']);
  for (const [de, saida] of Object.entries(w.connections)) {
    if (de === 'A verba está livre?') continue;
    for (const o of saida.main) for (const c of o) assert.notEqual(c.node, 'Ler as que ficaram sem resposta', de + ' pula a verba');
  }
});
caso('o 22 refaz os totais a cada minuto, sem parar o envio se falhar', () => {
  const w = ler('22 - Conversas - Enviar');
  assert.ok(liga(w, 'A cada minuto').includes('Refazer os totais'));
  assert.match(no(w, 'Refazer os totais').parameters.query, /ml\.refazer_totais\(\)/);
  assert.equal(no(w, 'Refazer os totais').onError, 'continueRegularOutput');
});
caso('o 02 limpa o diário depois da limpeza de sempre', () => {
  const w = ler('02 - Sistema - Limpeza');
  assert.deepEqual(liga(w, 'Limpar o que venceu'), ['Limpar o diário']);
  assert.match(no(w, 'Limpar o diário').parameters.query, /ml\.limpar_diario\(\)/);
});
caso('o 30 tem os avisos do teto, e o 17 diz ao Jean que o teto chegou', () => {
  const js = no(ler('30 - Avisos - Avisar o Jean'), 'Montar o aviso').parameters.jsCode;
  const montar = ev => new Function('$', '$input', js)(() => mk({ evento: ev }), mk({}))[0].json;
  assert.match(montar('teto_do_dia').texto, /teto do dia/); assert.match(montar('teto_do_mes').texto, /somando o Claude e a OpenAI/);
  const w17 = JSON.stringify(ler('17 - Comandos - Ordens do Jean (WhatsApp)'));
  assert.match(w17, /x\.motivo === 'teto_de_verba'/);
});
console.log(`O diário e a verba nos workflows: ${n} casos certos.`);
