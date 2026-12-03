// Teste: a venda (DEC-128, DEC-137). Na prospecção, a IA recebe os campos da ficha de passagem; o 21 grava a ficha e
// manda o aviso ao 30; o 30 monta o aviso com a ficha e o checklist da reunião.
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
  assert.ok(w21.connections['Gravar a resposta'].main[0].some(x => x.node === 'Avisar a ficha?'));
  assert.equal(w21.connections['Avisar a ficha?'].main[0][0].node, 'Avisar a ficha');
  assert.equal(no(w21, 'Avisar a ficha').parameters.workflowInputs.value.evento, '={{ $json.fic.aviso }}');
});
caso('o 30 manda a ficha com o checklist da reunião', () => {
  const w30 = ler('30 - Avisos - Avisar o Jean');
  const $ = nome => ({ 'Receber o aviso': mk({ evento: 'ficha_de_passagem', missao_id: '', detalhe: 'a dor, perdem 30 mensagens por semana. O orçamento, até 400 por mês. O próximo passo, terça às 10h' }) })[nome];
  const r = rodar(no(w30, 'Montar o aviso').parameters.jsCode, $, mk({ nome: null }))[0].json;
  assert.match(r.texto, /um lead quer uma reunião com você/i);
  assert.match(r.texto, /terça às 10h/);
  assert.match(r.texto, /orçamento antes do preço, o preço da tabela, o próximo passo com data, nenhum número sem fonte e nenhuma funcionalidade prometida/);
  assert.ok(!/[:—–…]/.test(r.texto), 'o aviso tem sinal proibido');
});
console.log(`A venda: ${n} casos certos.`);
