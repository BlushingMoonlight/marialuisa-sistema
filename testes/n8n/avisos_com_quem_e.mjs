// Teste: os avisos que diziam só "um contato" ou o apelido contam quem é (DEC-435, trava 111). Com o contexto do banco
// (o nome, o negócio, o final do número e o que já aconteceu), o 30 começa por quem é; sem ele, o texto de antes, sem
// inventar nada. Dados inventados. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/avisos_com_quem_e.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input) => new Function('$', '$input', js)($, $input);
const w30 = ler('30 - Avisos - Avisar o Jean');
const js = no(w30, 'Montar o aviso').parameters.jsCode;
const aviso = (evento, detalhe, contexto, nome = 'a prospecção de clínicas') => rodar(js, n => ({ 'Receber o aviso': mk({ evento, missao_id: '7', detalhe }) })[n],
  mk({ nome, contexto }))[0].json;
const cx = { nome: 'Clínica Inventada', marca: 'RXSync', final: '4321', conhecida: true, ultima: 'conversou', quando: '2026-12-10', desde: '2026-12-01' };
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
caso('a escalada: quem é antes da novidade, sem o apelido', () => {
  const r = aviso('escalada', 'escalada 12 c-1a2b3c4d (preco)', cx);
  assert.match(r.texto, /^Na prospecção de clínicas, na RXSync, Clínica Inventada, que conversou comigo [^,]*, precisa de você, porque a conversa tem uma pergunta de preço\./);
  assert.match(r.texto, /libera a escalada 12/);
  assert.ok(!r.texto.includes('c-1a2b3c4d'), 'o apelido ficou no aviso');
});
caso('a escalada sem o banco: o texto de antes', () => {
  const r = aviso('escalada', 'escalada 12 c-1a2b3c4d (preco)', null);
  assert.match(r.texto, /^Na prospecção de clínicas, a conversa c-1a2b3c4d tem uma pergunta de preço\./);
});
caso('a pausa da Supervisora', () => {
  const r = aviso('contato_pausado', 'escalada 13 c-1a2b3c4d (hostil)', cx);
  assert.match(r.texto, /^Na prospecção de clínicas, na RXSync, Clínica Inventada, .*está com a conversa pausada pela Supervisora, porque a conversa tem uma resposta hostil\. Nada sai ao contato/);
});
caso('o teto de respostas, o fim dos retornos e a mensagem depois do parecer', () => {
  const s = { nome: 'Pessoa Inventada', marca: 'AVX', final: '1234', conhecida: false };
  assert.match(aviso('teto_de_respostas', '{"contato":5}', s).texto, /^Na prospecção de clínicas, na AVX, Pessoa Inventada, do número terminado em 1234, me mandou mensagens demais/);
  assert.match(aviso('fim_dos_retornos', '{"contato":5}', cx).texto, /^Na prospecção de clínicas, na RXSync, Clínica Inventada, .* parou de responder, e os meus retornos acabaram\./);
  assert.match(aviso('mensagem_depois_do_parecer', '{"contato":5}', cx).texto, /^Na prospecção de clínicas, na RXSync, Clínica Inventada, .* me escreveu depois do parecer\./);
  // Sem o banco, como antes.
  assert.match(aviso('fim_dos_retornos', '', null).texto, /^Na prospecção de clínicas, um lead parou de responder/);
  assert.match(aviso('teto_de_respostas', '', null).texto, /^Na prospecção de clínicas, um contato me mandou mensagens demais/);
});
caso('quem volta depois da missão e o "voltou a escrever"', () => {
  assert.match(aviso('depois_da_missao', '{"contato":5}', cx).texto, /^Na prospecção de clínicas, na RXSync, Clínica Inventada, .* voltou a escrever depois do fim da missão, com algo novo/);
  assert.match(aviso('voltou_a_escrever', '{"contato":5}', cx, 'o orçamento das placas').texto, /^No orçamento das placas, na RXSync, Clínica Inventada, .* voltou a escrever\. Não respondi/);
  assert.match(aviso('voltou_a_escrever', '', null, 'o orçamento das placas').texto, /^Quem conversou comigo no orçamento das placas voltou a escrever/);
});
// A expressão do n8n ("={{ ... }}") rodada de verdade, com o $json e o $ de mentira.
const expr = (v, $json, $ = () => ({ first: () => ({ json: {} }) })) => new Function('$json', '$', 'return (' + v.replace(/^=\{\{/, '').replace(/\}\}$/, '') + ');')($json, $);
caso('o 20, o 21 e o 61 mandam o número do contato no detalhe', () => {
  const d20 = no(ler('20 - Conversas - Receber mensagem'), 'Avisar o Jean').parameters.workflowInputs.value.detalhe;
  assert.equal(expr(d20, { r: { aviso: 'teto_de_respostas', contato_id: 5 } }), '{"contato":5}');
  assert.equal(expr(d20, { r: { aviso: 'voltou_a_escrever', contato_antigo: 6 } }), '{"contato":6}');
  assert.equal(expr(d20, { r: { aviso: 'mensagem_depois_do_parecer', contato_do_aviso: 7 } }), '{"contato":7}');
  assert.equal(expr(d20, { r: { aviso: 'mensagem_de_fora' } }), '');
  // O detalhe que o banco já mandou pronto (a escalada de LGPD na chegada, DEC-558) passa como veio.
  assert.equal(expr(d20, { r: { aviso: 'escalada', contato_id: 9, detalhe: 'escalada 4 c-1a2b3c4d (lgpd)' } }), 'escalada 4 c-1a2b3c4d (lgpd)');
  const d21 = no(ler('21 - Conversas - Responder'), 'Avisar o Jean').parameters.workflowInputs.value.detalhe;
  const ctx = () => ({ first: () => ({ json: { c: { contato_id: 8 } } }) });
  assert.equal(expr(d21, { g: { aviso: 'depois_da_missao' } }, ctx), '{"contato":8}');
  assert.equal(expr(d21, { g: { aviso: 'outro', detalhe: 'x' } }, ctx), 'x');
  assert.equal(expr(d21, { g: { aviso: 'outro' } }, ctx), '');
  const d61 = JSON.stringify(ler('61 - CRM - Retornos').nodes.map(x => x.parameters));
  assert.match(d61, /jsonb_build_object\('contato', rl\.contato_id\)/);
});
caso('o fim dos retornos porque a missão de prospecção acabou (DEC-437)', () => {
  // O 61 manda o "missao_encerrada" (o jsonb do banco tem o espaço depois dos dois-pontos).
  const r = aviso('fim_dos_retornos', '{"contato": 5, "missao_encerrada": true}', cx);
  assert.match(r.texto, /^Na prospecção de clínicas, na RXSync, Clínica Inventada, .* ainda estava em aberto quando a missão acabou\. Como a missão encerrada só responde, não faço mais retornos\. Se a pessoa escrever, eu respondo\. Não marquei como perdido, o próximo passo é seu\./);
  assert.ok(!r.texto.includes('parou de responder'), 'o aviso disse que a pessoa parou de responder');
  // Sem o banco, quem é some, e a novidade fica.
  assert.match(aviso('fim_dos_retornos', '{"missao_encerrada":true}', null).texto, /^Na prospecção de clínicas, um lead ainda estava em aberto quando a missão acabou\./);
  // O "false" ou outra chave não mudam o aviso.
  assert.match(aviso('fim_dos_retornos', '{"contato": 5, "missao_encerrada": false}', cx).texto, /parou de responder/);
  const d61 = no(ler('61 - CRM - Retornos'), 'Fechar os que acabaram').parameters.query;
  assert.match(d61, /f\.f->>'missao_encerrada'[\s\S]*jsonb_build_object\('missao_encerrada', true\)/);
});
caso('o retorno vencido que não pode sair (DEC-512): quem é e o motivo, só da lista fixa', () => {
  const r = aviso('fim_dos_retornos', '{"preso": "so_responder", "contato": 5}', cx);
  assert.match(r.assunto, /Um retorno não pôde sair/);
  assert.match(r.texto, /^Na prospecção de clínicas, na RXSync, Clínica Inventada, .*venceu e não saiu, porque ela só pediu uma resposta pelo site e não aceitou ser procurada\./);
  assert.match(aviso('fim_dos_retornos', '{"preso": "cerca_pausada", "contato": 5}', cx).texto, /o bora trabalhar está pausado por você/);
  assert.match(aviso('fim_dos_retornos', '{"preso": "contato_pausado", "contato": 5}', cx).texto, /a conversa está pausada, esperando você/);
  // O que caiu 3 vezes porque a situação na RXSync o desmentia espera uma data do Jean (DEC-533).
  assert.match(aviso('fim_dos_retornos', '{"preso": "situacao_desmente", "contato": 5}', cx).texto, /Clínica Inventada, .*porque nas 3 vezes em que tentei, o que eu ia dizer não batia com a situação dela na RXSync\. Parei, e nada saiu\. Para eu tentar de novo, me diga uma data nova/);
  // Um motivo de fora da lista não passa.
  assert.match(aviso('fim_dos_retornos', '{"preso": "inventado", "contato": 5}', cx).texto, /parou de responder/);
  const q = no(ler('61 - CRM - Retornos'), 'Fechar os que acabaram').parameters.query;
  assert.match(q, /UNION ALL[\s\S]*'preso', p\.motivo[\s\S]*ml\.retornos_presos_a_avisar\(\)/);
});
caso('o 17 conta ao Jean por que a mensagem não saiu (DEC-512)', () => {
  const contar = (r, e, pedido) => rodar(no(ler('17 - Comandos - Ordens do Jean (WhatsApp)'), 'Contar ao Jean').parameters.jsCode,
    x => ({ 'Ver o resultado': mk({ r }), 'Marcar o ponto': mk({ comando: '10', pedido: JSON.stringify(pedido) }) })[x], mk({ e }))[0].json.texto;
  const pedido = { briefing: { origem: 1, tipo_lote: 'retomada' } };
  const fora = { posicao: 0, contato_id: 5, motivo: 'so_responder', explicacao: 'A pessoa só pediu uma resposta pelo site (trava 95). Só o recado passa.' };
  assert.match(contar({ comando: 'criar_missao', feito: false, motivo: 'contato_recusado', recusas: [fora] }, {}, pedido), /^Não consegui\. O primeiro da lista só pediu uma resposta pelo site e não aceitou ser procurado/);
  const p = contar({ comando: 'criar_missao', feito: true, recusas: [fora] }, { horario: ['Fulana'], descartadas: ['Beltrana'] }, pedido);
  assert.match(p, /Para Beltrana não mandei\. A pessoa só pediu uma resposta pelo site\. Só o recado passa\.$/);
  assert.doesNotMatch(p, /deixei de fora|trava 95/i);
  // A busca que pulou empresas segue como antes.
  assert.match(contar({ comando: 'criar_missao', feito: true, recusas: [{ posicao: 1, motivo: 'bloqueado' }] }, { horario: ['Fulana'] }, pedido), /Deixei de fora uma empresa/);
});
console.log(`Os avisos com quem é: ${n} casos certos.`);
