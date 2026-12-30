// Teste: a retomada e a reunião por marca no n8n (DEC-260; travas 75 e 87). O 61 chama a ml.retomadas_a_fazer, manda o
// aviso do começo ao 30 e o contato ao 21 no modo "retomada"; o 21 lê a ml.contexto_da_retomada, escreve pela regra da
// retomada, sem material, foto nem horário, e grava pela ml.gravar_retomada; nos papéis 2 e 3, os dois horários de
// reunião; o 30 avisa sem o número inteiro; o 55 passa a marca. Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/retomada.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const liga = (w, de, saida = 0) => ((w.connections[de] || {}).main || [])[saida]?.map(c => c.node) || [];
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const nada = { isExecuted: false, first: () => ({ json: {} }) };
const rodar = (js, nos, entrada) => new Function('$', '$input', js)(n => nos[n] || nada, mk(entrada))[0].json;
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w21 = ler('21 - Conversas - Responder'), w61 = ler('61 - CRM - Retornos'), w30 = ler('30 - Avisos - Avisar o Jean');
const w55 = ler('55 - Secretária - Mudar a agenda de reunião');

caso('o 61: a retomada a cada meia hora; o aviso vai ao 30, o contato ao 21 no modo retomada', () => {
  assert.ok(liga(w61, 'De meia em meia hora').includes('Quais retomadas'));
  assert.match(no(w61, 'Quais retomadas').parameters.query, /FROM ml\.retomadas_a_fazer\(5\);/);
  assert.deepEqual(liga(w61, 'Quais retomadas'), ['É o aviso?']);
  assert.deepEqual(liga(w61, 'É o aviso?', 0), ['Avisar o começo']);
  assert.deepEqual(liga(w61, 'É o aviso?', 1), ['Tem contato?']);
  assert.deepEqual(liga(w61, 'Tem contato?', 0), ['Escrever a retomada (21)']);
  const av = no(w61, 'Avisar o começo').parameters;
  assert.match(av.workflowId.value, /30 - Avisos - Avisar o Jean/); assert.equal(av.workflowInputs.value.evento, "={{ 'retomada' }}");
  const es = no(w61, 'Escrever a retomada (21)').parameters;
  assert.match(es.workflowId.value, /21 - Conversas - Responder/);
  assert.equal(es.workflowInputs.value.modo, "={{ 'retomada' }}"); assert.equal(es.workflowInputs.value.relacao_id, '={{ String($json.retomada_id) }}');
});

// O texto que o modelo lê das regras: as fixas e as desta conversa, na ordem (DEC-330); em fixas, só as de antes do ponto de cache.
const tudo = r => ({ ...r, fixas: r.regras, regras: r.regras + (r.regras_da_conversa ? '\n' + r.regras_da_conversa : '') });
const montar = (modo, c = {}, extra = {}) => tudo(rodar(no(w21, 'Montar o pedido').parameters.jsCode, {
  'Ler o contexto': mk({ c: { papel: 'prospeccao', negocio: 'rxsync', briefing: {}, contato: { tipo: 'pessoa', nome: 'Ana Inventada', estado: 'a_contatar' },
    conversa: [], manual: 'M', contato_id: 9, ...c }, materiais: [{ material_id: 1, nome: 'Apresentação', tipo: 'pdf' }], conhecimento: null, ...extra }),
  'Receber o pedido': mk({ modo, mensagem_id: '5', relacao_id: '3', imagem: 'x', imagem_tipo: 'image/png' }) }, {}));
const RM = { numero: 1, ultimo: false, gatilho: 'ficha.iniciada', marca: 'RXSync', quando: 'hoje às 10h' };

caso('o 21 lê o contexto da retomada pelo número dela, sem a abertura que ficou', () => {
  const q = no(w21, 'Ler o contexto').parameters;
  assert.match(q.query, /WHEN \$3 = 'retomada' THEN ml\.contexto_da_retomada\(NULLIF\(\$4::text, ''\)::bigint\)/);
  assert.match(q.query, /NOT IN \('lembrar', 'retorno', 'retomada'\)/);
  assert.match(q.options.queryReplacement, /\['lembrar', 'retorno', 'retomada'\]\.includes\(\$json\.modo\) \? '' : \$json\.mensagem_id/);
  assert.match(no(w21, 'Ler as fotos').parameters.options.queryReplacement, /'retomada'/);
  assert.match(no(w21, 'Ler a orientação do Jean').parameters.options.queryReplacement, /'retomada'/);
});
caso('o pedido da retomada: a regra, a tarefa, sem material, foto, mensagem nem os horários', () => {
  const r = montar('retomada', { retomada: RM, retomada_id: 7 }, { horarios: [{ quando: '2026-12-07T10:00', falado: 'segunda, 07/12, às 10h' }] });
  assert.match(r.regras, /UMA RETOMADA \(DEC-260\): a pessoa deixou o telefone no site da RXSync \(começou a ficha de cadastro, hoje às 10h\)/);
  assert.match(r.regras, /É o primeiro contato/); assert.match(r.regras, /Não diga que vai escrever de novo/);
  assert.doesNotMatch(r.fixas, /UMA RETOMADA/); assert.match(r.regras_da_conversa, /^UMA RETOMADA \(DEC-260\)/);
  assert.match(r.pedido, /Tarefa: a retomada de quem parou no meio do site \(o 1º contato\)/);
  assert.doesNotMatch(r.regras, /A biblioteca/); assert.doesNotMatch(r.regras, /A REUNIÃO COM O JEAN/);
  assert.equal(r.imagens, '[]'); assert.equal(r.mensagem_id, ''); assert.equal(r.relacao_id, '7'); assert.equal(r.modo, 'retomada');
  const u = montar('retomada', { retomada: { ...RM, numero: 3, ultimo: true, marca: 'AV<X>' }, retomada_id: 7 });
  assert.match(u.regras, /Ela ainda não respondeu/); assert.match(u.regras, /É o último contato/); assert.match(u.regras, /site da AVX \(/);
});
caso('fora da retomada, nada muda; nos papéis 2 e 3, os dois horários da reunião', () => {
  const r = montar('responder');
  assert.doesNotMatch(r.regras, /RETOMADA/); assert.doesNotMatch(r.regras, /A REUNIÃO COM O JEAN/); assert.equal(r.mensagem_id, '5'); assert.equal(r.relacao_id, '');
  const h = montar('responder', {}, { horarios: [{ quando: '2026-12-07T10:00', falado: 'segunda, 07/12, às 10h' }, { quando: '2026-12-08T14:00', falado: 'terça, 08/12, às 14h' }, { quando: 'x', falado: 'y' }] });
  assert.doesNotMatch(h.fixas, /A REUNIÃO COM A EQUIPE/);
  assert.match(h.regras, /ofereça estes dois horários, em dias diferentes, livres agora: segunda, 07\/12, às 10h ou terça, 08\/12, às 14h\./);
  assert.match(no(w21, 'Ler o contexto').parameters.query, /ml\.horarios_para_oferecer\(NULLIF\(x\.c->>'contato_id', ''\)::bigint\) AS horarios/);
});
caso('a retomada grava pela ml.gravar_retomada, sem o horário pedido', () => {
  assert.match(no(w21, 'É retorno?').parameters.conditions.conditions[0].leftValue, /\['retorno', 'retomada'\]\.includes/);
  const g = no(w21, 'Gravar o retorno').parameters;
  assert.match(g.query, /CASE WHEN \$4 = 'retomada' THEN ml\.gravar_retomada\(NULLIF\(\$1::text, ''\)::bigint/);
  // O estado da IA vai junto, no fim (o chat do site, DEC-284).
  assert.match(g.options.queryReplacement, /json\.modo \|\| ''\), String\(\(\$json\.r \|\| \{\}\)\.estado \|\| ''\) \] \}\}$/);
  assert.match(no(w21, 'Conferir o horário').parameters.options.queryReplacement, /\['retorno', 'retomada'\]\.includes/);
  assert.match(no(w21, 'Escolher a resposta do horário').parameters.jsCode, /\['retorno', 'retomada'\]\.includes/);
});
caso('o 30: o aviso da retomada, com o primeiro nome e o final do número, na hora', () => {
  const aviso = detalhe => rodar(no(w30, 'Montar o aviso').parameters.jsCode,
    { 'Receber o aviso': mk({ evento: 'retomada', missao_id: '5', detalhe }) }, { nome: 'o atendimento da RXSync' });
  const a = aviso(JSON.stringify({ marca: 'RXSync', gatilho: 'ficha.iniciada', nome: 'Ana', final: '0981', espera: false, vezes: 3 }));
  assert.match(a.texto, /Na RXSync, a Ana, do número terminado em 0981, começou o cadastro no site e não terminou\. Chamo agora, na janela, para ajudar com o que faltou, e, se a pessoa não responder, mais uma vez 24 horas depois\./);
  const b = aviso(JSON.stringify({ marca: 'AVX', gatilho: 'formulario.enviado', nome: 'Ana"; x', final: '12', espera: true }));
  assert.match(b.texto, /Na AVX, a Ana x mandou a ficha do site agora\. O número já conversa comigo noutro assunto/);
  assert.doesNotMatch(b.texto, /final 12/);
});
caso('o 30: o comando de desligar a retomada só com o touch point da marca existindo e ligado (DEC-445)', () => {
  const ler30 = no(w30, 'Ler o nome da missão').parameters.query;
  assert.match(ler30, /ARRAY\(SELECT t\.marca FROM ml\.touch_points t WHERE t\.nome = t\.marca \|\| '\.retomada' AND t\.ligado AND t\.construido ORDER BY 1\) AS retomadas_ligadas/);
  const aviso = (evento, detalhe, ligadas) => rodar(no(w30, 'Montar o aviso').parameters.jsCode,
    { 'Receber o aviso': mk({ evento, missao_id: '', detalhe }) }, { nome: '', retomadas_ligadas: ligadas });
  // O ramo genérico da retomada (um gatilho fora dos casos fixos), com dados inventados.
  const ger = marca => JSON.stringify({ marca, gatilho: 'chat.iniciado', nome: 'Ana', final: '0981', espera: false });
  const frase = /Para eu não retomar mais, me diga desliga a retomada/;
  assert.match(aviso('retomada', ger('RXSync'), ['rxsync']).texto, /Para eu não retomar mais, me diga desliga a retomada da RXSync\.$/);
  // A da AVX saiu do ar (DEC-331): sem o touch point ligado, a frase sai inteira, e o aviso termina na frase de antes.
  const avx = aviso('retomada', ger('AVX'), ['rxsync']).texto;
  assert.doesNotMatch(avx, frase); assert.match(avx, /se ela não responder\.$/);
  // Desligada, sem a lista (o banco fora) ou com a lista na forma de texto do Postgres.
  assert.doesNotMatch(aviso('retomada', ger('RXSync'), []).texto, frase);
  assert.doesNotMatch(rodar(no(w30, 'Montar o aviso').parameters.jsCode, { 'Receber o aviso': mk({ evento: 'retomada', missao_id: '', detalhe: ger('RXSync') }) },
    { error: 'o banco caiu' }).texto, frase);
  assert.match(aviso('retomada', ger('RXSync'), '{avx,rxsync}').texto, /desliga a retomada da RXSync\.$/);
  // A marca sem nome não vira "da marca".
  assert.doesNotMatch(aviso('retomada', JSON.stringify({ gatilho: 'chat.iniciado', nome: 'Ana' }), ['rxsync']).texto, /da marca/);
  // O mesmo no lead novo com a vez aberta, no ramo genérico.
  const lead = (marca, ligadas) => aviso('lead_novo', JSON.stringify({ marca, entrada: 'chat', nome: 'Ana', final: '0981', ela_chama: true,
    vez: { gatilho: 'chat.iniciado', vezes: 2 } }), ligadas).texto;
  assert.match(lead('RXSync', ['rxsync']), /e retomo uma vez, se a pessoa não responder\. Para eu não retomar mais, me diga desliga a retomada da RXSync\./);
  assert.doesNotMatch(lead('AVX', ['rxsync']), frase);
  assert.match(lead('AVX', ['rxsync']), /e retomo uma vez, se a pessoa não responder\./);
});
caso('o 55 passa a marca da faixa', () => {
  const prep = body => JSON.parse(rodar(no(w55, 'Preparar o pedido').parameters.jsCode, {}, { de: 'projeto', pedido: JSON.stringify(body) }).pedido);
  assert.deepEqual(prep({ acao: 'faixa', marca: 'avx', faixas: [] }), { acao: 'faixa', marca: 'avx', faixas: [] });
  assert.deepEqual(prep({ acao: 'faixa', faixas: [] }), { acao: 'faixa', faixas: [] });
  assert.equal(prep({ acao: 'faixa', marca: 'avxxxxxxxxxxxxxx', faixas: [] }).marca, 'avxxxxxxxx');
});
caso('na retomada, da pessoa só o primeiro nome, mesmo sem o conhecimento (trava 81)', () => {
  const r = montar('retomada', { retomada: RM, contato: { tipo: 'pessoa', nome: 'Ana Inventada da Silva', estado: 'a_contatar' } });
  assert.match(r.pedido, /O primeiro nome da pessoa: Ana\n/); assert.ok(!r.pedido.includes('Silva'), 'o sobrenome foi à IA');
  assert.ok(!r.contexto.includes('Silva'), 'o sobrenome foi no contexto');
});
console.log(`A retomada e a reunião por marca: ${n} casos certos.`);
