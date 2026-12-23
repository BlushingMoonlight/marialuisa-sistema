// Teste: a venda (DEC-128, DEC-137). Na prospecção, a IA recebe os campos da ficha de passagem; o 21 grava a ficha e
// manda o aviso ao 30; o 30 monta o aviso com a ficha, e o pedido de reunião vira um aviso só (DEC-575).
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/vendas.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input) => new Function('$', '$input', js)($, $input);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w21 = ler('21 - Conversas - Responder');
const pedido = papel => rodar(no(w21, 'Montar o pedido').parameters.jsCode, nome => ({ 'Ler o contexto': mk({ c: { papel, briefing: {}, contato: { tipo: 'empresa' }, conversa: [], manual: 'm', contato_id: 2 } }),
  'Receber o pedido': mk({ modo: 'responder', mensagem_id: '1' }), 'Usar a mensagem certa': undefined })[nome], mk({}))[0].json;

caso('na prospecção, a IA preenche a ficha de passagem; fora dela, não', () => {
  const p = pedido('prospeccao');
  const e = JSON.parse(p.esquema);
  for (const k of ['ficha_dor', 'ficha_orcamento', 'ficha_quem_decide', 'ficha_objecoes', 'ficha_proximo_passo']) assert.ok(e.required.includes(k), k);
  // Ela não oferece horários: pergunta, e o servidor confere na agenda (DEC-197).
  assert.match(p.regras, /termine perguntando que dia e horário ficam bons/);
  assert.doesNotMatch(p.regras, /dois horários dos que estão no "pode dizer"/);
  for (const k of ['horario_pedido', 'resposta_ocupado', 'resposta_sem_horario']) assert.ok(e.required.includes(k), k);
  assert.ok(!JSON.parse(pedido('orcamento').esquema).required.includes('ficha_dor'));
});
caso('a ordem dos planos vem do banco e vai no contexto da IA (DEC-132)', () => {
  const r = rodar(no(w21, 'Montar o pedido').parameters.jsCode, nome => ({ 'Ler o contexto': mk({ c: { papel: 'prospeccao', briefing: {}, contato: { tipo: 'empresa' }, conversa: [], manual: 'm', contato_id: 2, ordem_planos: 'do maior para o menor (o Gestão Inteligente primeiro)' } }),
    'Receber o pedido': mk({ modo: 'responder', mensagem_id: '1' }) })[nome], mk({}))[0].json;
  assert.match(r.contexto, /A ordem dos planos para este contato \(DEC-132\): do maior para o menor/);
});
caso('o 21 grava a ficha e avisa o Jean pelo 30', () => {
  const g = no(w21, 'Gravar a resposta').parameters;
  assert.match(g.query, /ml\.gravar_ficha\(\$2::bigint, \$7, \$14, \$15, \$16, \$17, \$18\) AS fic/);
  assert.match(g.options.queryReplacement, /ficha_proximo_passo/);
  assert.ok(w21.connections['Juntar o pedido de reunião'].main[0].some(x => x.node === 'Avisar a ficha?'));
  assert.equal(w21.connections['Avisar a ficha?'].main[0][0].node, 'Avisar a ficha');
  assert.equal(no(w21, 'Avisar a ficha').parameters.workflowInputs.value.evento, '={{ $json.fic.aviso }}');
});
caso('o 30 manda a ficha sem o checklist e sem o que a pessoa não disse (DEC-575)', () => {
  const w30 = ler('30 - Avisos - Avisar o Jean');
  const $ = nome => ({ 'Receber o aviso': mk({ evento: 'ficha_de_passagem', missao_id: '', detalhe: 'a dor, perdem 30 mensagens por semana. O orçamento, até 400 por mês. Quem decide, não sei. As objeções, nenhuma. O próximo passo, terça às 10h' }) })[nome];
  const r = rodar(no(w30, 'Montar o aviso').parameters.jsCode, $, mk({ nome: null }))[0].json;
  assert.match(r.texto, /um lead quer uma reunião com você/i);
  assert.match(r.texto, /terça às 10h/);
  assert.match(r.texto, /perdem 30 mensagens por semana\. O orçamento, até 400 por mês\. O próximo passo/);
  assert.doesNotMatch(r.texto, /checklist|funcionalidade|não sei|objeções/);
  assert.ok(!/[:—–…]/.test(r.texto), 'o aviso tem sinal proibido');
});
caso('o lead, a ficha e a reserva da mesma resposta viram um aviso só, sem perder nada (DEC-575)', () => {
  const juntar = x => rodar(no(w21, 'Juntar o pedido de reunião').parameters.jsCode, nome => ({ 'Ler o contexto': mk({ c: { contato_id: 7 } }) })[nome], mk(x))[0].json;
  const w30 = ler('30 - Avisos - Avisar o Jean');
  const avisar = (evento, detalhe, banco = {}) => rodar(no(w30, 'Montar o aviso').parameters.jsCode, nome => ({ 'Receber o aviso': mk({ evento, missao_id: '5', detalhe }) })[nome], mk({ nome: 'o atendimento da RXSync', ...banco }))[0].json.texto;
  const g = { ok: true, missao_id: 5, aviso: 'lead', detalhe: JSON.stringify({ marca: 'RXSync', nome: 'Pessoa Inventada', final: '0891', frase: 'pode ser quinta às 10h?' }) };
  const fic = { aviso: 'ficha_de_passagem', missao_id: 5, detalhe: 'a dor, perdem mensagens à noite. O orçamento, não sei. Quem decide, a sócia. As objeções, nenhuma. O próximo passo, quinta às 10h' };
  const reserva = { aviso: 'reuniao', missao_id: 5, lote_id: 42, detalhe: 'Pessoa Inventada pediu uma reunião quinta, 24/12, às 10h. Reservei esse horário. A mensagem de confirmação, que só sai com o seu ok, é esta, Tudo certo, a conversa com a equipe ficou confirmada para quinta, 24/12, às 10h. Até lá (o lote 42)' };
  const avisos = r => ['g', 'fic', 'reserva'].filter(k => r[k] && r[k].aviso);
  let r = juntar({ g, fic, reserva, indi: { aviso: 'x' } });
  assert.deepEqual(avisos(r), ['reserva']); assert.deepEqual(r.indi, { aviso: 'x' }); assert.equal(r.g.ok, true); assert.equal(r.reserva.missao_id, 5);
  let t = avisar('reuniao', r.reserva.detalhe);
  for (const p of [/^N[ao] .*RXSync, /, /Pessoa Inventada/, /0891/, /pediu uma reunião quinta, 24\/12, às 10h/, /Escreveu "pode ser quinta às 10h\?"/, /perdem mensagens à noite/, /Quem decide, a sócia/, /O próximo passo, quinta às 10h/, /Tudo certo, a conversa com a equipe ficou confirmada/, /aprova o lote 42/, /recusa/]) assert.match(t, p);
  assert.doesNotMatch(t, /não sei|nenhuma|checklist/); assert.ok(!/[—–…]/.test(t));
  // Já era lead: a ficha e a reserva juntas; quem é vem do banco, pelo contato.
  r = juntar({ g: { ok: true, aviso: null }, fic, reserva }); assert.deepEqual(avisos(r), ['reserva']); assert.equal(JSON.parse(r.reserva.detalhe).contato, 7);
  t = avisar('reuniao', r.reserva.detalhe, { contexto: { nome: 'Pessoa Inventada', marca: 'RXSync', final: '0891' } }); assert.match(t, /^N[ao] .*RXSync, .*Pessoa Inventada/);
  assert.match(avisar('reuniao', r.reserva.detalhe), /Pessoa Inventada pediu uma reunião quinta/); // com o banco fora, o nome da reserva
  // Sem reserva: o lead e a ficha juntos, com o que voltou.
  r = juntar({ g: { ...g, detalhe: JSON.stringify({ ...JSON.parse(g.detalhe), voltou: 'do_jean' }) }, fic, reserva: null }); assert.deepEqual(avisos(r), ['fic']);
  assert.match(avisar('ficha_de_passagem', r.fic.detalhe), /quer uma reunião com você.*Você tinha marcado como perdido, e eu não mudei/);
  r = juntar({ g, fic: { ...fic, aviso: 'ficha_secretaria' } }); assert.match(avisar('ficha_secretaria', r.fic.detalhe), /chegou por indicação e quer falar com você/);
  // O horário que acabou de ficar ocupado também vai junto, sem o lote.
  t = avisar('reuniao', JSON.stringify({ junto: true, reuniao: 'Pessoa Inventada pediu uma reunião quinta, 24/12, às 10h, mas esse horário acabou de ficar ocupado. Eu disse que confirmava com você', ficha: '' }));
  assert.match(t, /acabou de ficar ocupado/); assert.match(t, /me peça um recado/); assert.doesNotMatch(t, /aprova o lote/);
  // Sozinho, cada um vai como antes; o urgente nunca é juntado.
  for (const s of [{ g }, { fic }, { reserva }, { g: { aviso: 'quer_fechar' }, reserva }, { g: { aviso: 'pergunta_ao_jean' }, fic }]) assert.deepEqual(juntar(s), s);
  r = juntar({ g: { aviso: 'quer_fechar', detalhe: 'a' }, fic, reserva }); assert.deepEqual(avisos(r), ['g', 'reserva']); assert.equal(r.g.detalhe, 'a');
});
console.log(`A venda: ${n} casos certos.`);
