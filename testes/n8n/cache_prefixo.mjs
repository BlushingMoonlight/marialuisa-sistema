// Teste: o cache de prompt de verdade (DEC-330, ADR 0017). Monta o pedido do 21 e o do 06 em situações inventadas e
// prova que o que vem antes do ponto de cache (o modelo, as regras fixas, o manual, o conhecimento e o esquema) é o
// mesmo de uma conversa para outra; que as linhas que mudam (as regras_da_conversa e o contexto) vêm depois do ponto,
// sem nenhuma linha perdida nem repetida; e que o outro modelo recebe o mesmo texto, na mesma ordem (DEC-687). Confere também a
// reescrita e o juiz do 24. Sem banco. Roda na Action "Conferir n8n e SQL" e no computador:
// node testes/n8n/cache_prefixo.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const nada = { isExecuted: false, first: () => ({ json: {} }), all: () => [] };
const rodar = (w, nome, nos, entrada) => new Function('$', '$input', no(w, nome).parameters.jsCode)(n => nos[n] || nada, mk(entrada || {}))[0].json;
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w06 = ler('06 - Sistema - Perguntar à IA'), w21 = ler('21 - Conversas - Responder'), w24 = ler('24 - Conversas - Revisar a resposta');

// Dados inventados: duas conversas da mesma marca, com a biblioteca e os horários.
const mats = [{ material_id: 7, nome: 'a apresentação', tipo: 'pdf' }, { material_id: 9, nome: 'o vídeo', tipo: 'video' }];
const hs = [{ quando: '2026-12-07T10:00', falado: 'segunda, 07/12, às 10h' }];
const kn = { texto: 'Conhecimento inventado.', papel: 2, nome: 'RXSync', marca: 'rxsync', commit: 'abc123', manual: 'Manual do negócio inventado.' };
const montar21 = (modo, extra, ctx) => rodar(w21, 'Montar o pedido', {
  'Ler o contexto': mk({ c: { papel: 'prospeccao', briefing: { objetivo: 'inventado' }, contato: { tipo: 'empresa', estado: 'respondeu' },
    conversa: [{ de: 'contato', tipo: 'texto', em: '2026-12-07T13:00:00Z', texto: 'oi' }], manual: 'Manual inventado.', contato_id: 3, ...extra },
  materiais: mats, horarios: hs, conhecimento: kn, ...ctx }),
  'Receber o pedido': mk({ modo, mensagem_id: '5' }), 'Ler a orientação do Jean': mk({ s: {} }) });
const montar06 = (p, m = { modelo: 'claude-x', empresa: 'anthropic', esforco: 'low', reserva: 'claude-y' }) =>
  rodar(w06, 'Montar os pedidos', { 'Receber o pedido': mk({ papel: 'maria', ...p }) }, { m, ia_reserva: false });
// O prefixo que o cache lê: o modelo, o esquema e os blocos até o último ponto de cache, inclusive.
const prefixo = c => {
  const ult = c.system.map(b => !!b.cache_control).lastIndexOf(true);
  return JSON.stringify({ model: c.model, schema: c.output_config.format, system: c.system.slice(0, ult + 1) });
};
// Duas respostas a contatos diferentes (A e A2) e duas mensagens por iniciativa dela (B e C). A resposta tem o campo
// material no esquema (quando há biblioteca); a iniciativa não tem (nada de material no retorno): são dois prefixos,
// cada um o mesmo em toda conversa da marca.
const A = montar21('nova', {}, {});
const A2 = montar21('nova', { acompanhamento: true, contato_id: 11, contato: { tipo: 'pessoa', estado: 'interessado' } }, { abertura_que_ficou: 'Vocês trabalham com o quê hoje?', horarios: [] });
const B = montar21('retorno', { retorno: { numero: 2, ultimo: true, motivo: 'proposta' }, contato_id: 8 }, { abertura_que_ficou: 'Vocês trabalham com o quê hoje?' });
const C = montar21('retomada', { retomada: { numero: 1, chat: true, marca: 'RXSync', quando: 'hoje', duvida: 'Tem lembrete?' } }, {});

caso('o 21: as regras fixas e o esquema são os mesmos em toda conversa da marca; o que muda fica nas regras_da_conversa', () => {
  assert.equal(A.regras, A2.regras); assert.equal(A.regras, B.regras); assert.equal(B.regras, C.regras);
  assert.equal(A.esquema, A2.esquema); assert.equal(B.esquema, C.esquema);
  assert.notEqual(A2.regras_da_conversa, A.regras_da_conversa);
  assert.equal(A.manual, B.manual); assert.equal(A.conhecimento, B.conhecimento);
  assert.notEqual(B.regras_da_conversa, ''); assert.notEqual(C.regras_da_conversa, ''); assert.notEqual(B.regras_da_conversa, C.regras_da_conversa);
  assert.match(B.regras_da_conversa, /^UM RETORNO \(DEC-182\)/); assert.match(C.regras_da_conversa, /DEC-/);
  for (const r of [A, A2, B, C]) {
    // Nenhuma linha nas duas partes: o texto de antes é as fixas + "\n" + as da conversa, sem perder nem repetir.
    const fixas = new Set(r.regras.split('\n').filter(Boolean));
    for (const l of r.regras_da_conversa.split('\n').filter(Boolean)) assert.ok(!fixas.has(l), 'linha nas duas partes: ' + l.slice(0, 60));
    // Os cabeçalhos do que muda de uma conversa para outra só nas regras_da_conversa.
    assert.doesNotMatch(r.regras, /^(UM RETORNO|UMA RETOMADA)/m);
  }
  // O material é um texto: a lista de números fica nas regras_da_conversa, e o servidor confere o número (sql/059).
  const esq = JSON.parse(A.esquema);
  assert.deepEqual(esq.properties.material, { type: 'string' });
  assert.doesNotMatch(A.esquema, /"enum"\s*:\s*\[\s*"7"/);
});
caso('o 06: o prefixo é igual entre as conversas e o variável vem depois do ponto de cache', () => {
  const [a, a2, b, c] = [A, A2, B, C].map(r => montar06(r));
  assert.equal(prefixo(a.claude), prefixo(a2.claude)); assert.equal(prefixo(b.claude), prefixo(c.claude));
  assert.doesNotMatch(prefixo(a2.claude), /Vocês trabalham com o quê hoje/);
  // A ordem: as regras, o manual (ponto), o conhecimento (ponto), as regras desta conversa e o contexto, sem ponto.
  const s = b.claude.system;
  assert.deepEqual(s.map(x => x.text), [B.regras, B.manual, B.conhecimento, B.regras_da_conversa, B.contexto]);
  assert.deepEqual(s.map(x => !!x.cache_control), [false, true, true, false, false]);
  // Nada de uma conversa antes do ponto: o contato, o retorno e a abertura que ficou só depois.
  assert.doesNotMatch(prefixo(b.claude), /UM RETORNO|Vocês trabalham com o quê hoje/);
  // O outro modelo recebe o mesmo texto, na mesma ordem.
  assert.deepEqual(b.outro.system.map(x => x.text), s.map(x => x.text));
  // Sem regras_da_conversa nem contexto, os blocos vazios não vão.
  const v = montar06({ regras: 'R', manual: 'M', pedido: 'P', esquema: '{}' });
  assert.deepEqual(v.claude.system.map(x => x.text), ['R', 'M']);
  assert.deepEqual(v.outro.system.map(x => x.text), ['R', 'M']);
});
caso('o cache de 1 hora: só o 21 que responde a uma pessoa pede; a iniciativa e os outros workflows, não (DEC-677)', () => {
  const expr = no(w21, 'Perguntar à IA (06)').parameters.workflowInputs.value.cache_longo;
  const pede = modo => new Function('$', 'return ' + expr.replace(/^=\{\{|\}\}$/g, ''))(() => mk({ modo }));
  for (const m of ['nova', '', undefined]) assert.equal(pede(m), 'sim');
  for (const m of ['lembrar', 'retorno', 'retomada']) assert.equal(pede(m), '');
  assert.ok(no(w06, 'Receber o pedido').parameters.workflowInputs.values.some(v => v.name === 'cache_longo'));
  for (const f of fs.readdirSync('n8n').filter(x => x.endsWith('.json') && !/^(06|21) /.test(x))) assert.ok(!fs.readFileSync('n8n/' + f, 'utf8').includes('cache_longo'), f);
});
caso('o 24: a reescrita usa o mesmo pedido e o mesmo esquema do 21 (e lê o mesmo cache)', () => {
  const pm = { regras: B.regras, manual: B.manual, conhecimento: B.conhecimento, regras_da_conversa: B.regras_da_conversa,
    contexto: B.contexto, pedido: B.pedido, esquema: B.esquema };
  const r = rodar(w24, 'Montar a reescrita', { 'Receber a resposta': mk({ pedido_maria: JSON.stringify(pm), resposta: 'Oi', contato_id: '8' }),
    'Decidir': mk({ motivos: ['uma_pergunta: duas perguntas'] }) });
  assert.equal(r.esquema, B.esquema);
  assert.equal(prefixo(montar06(r).claude), prefixo(montar06(B).claude));
  // Sem o esquema do 21 (um pedido de antes), o de só a resposta.
  const s = rodar(w24, 'Montar a reescrita', { 'Receber a resposta': mk({ pedido_maria: JSON.stringify({ ...pm, esquema: undefined }) }), 'Decidir': mk({ motivos: [] }) });
  assert.deepEqual(JSON.parse(s.esquema), { type: 'object', additionalProperties: false, required: ['resposta'], properties: { resposta: { type: 'string' } } });
  // O 21 passa o pedido inteiro, com o esquema, ao 24.
  assert.match(no(w21, 'Preparar a revisão').parameters.jsCode, /regras_da_conversa: p\.regras_da_conversa \|\| .., contexto: p\.contexto, pedido: p\.pedido, esquema: p\.esquema/);
});
caso('o 24: AS REGRAS do juiz antes do ponto; o combinado de cada contato depois', () => {
  const j = { regras: [{ regra: 'uma_pergunta', tipo: 'estilo', texto: 'Uma pergunta.' }], esquema: { type: 'object' } };
  const juiz = comb => rodar(w24, 'Montar o pedido do juiz', { 'Receber a resposta': mk({ resposta: 'Oi', contato_id: '3', conversa: '[]' }) },
    { j, manual: 'manual da revisora', combinados: comb });
  const a = juiz([]), b = juiz([{ texto: 'O Jean disse que dá para testar 7 dias.' }]);
  const m = { modelo: 'claude-h', empresa: 'anthropic', esforco: 'low', reserva: 'claude-y' };
  assert.equal(prefixo(montar06(a, m).claude), prefixo(montar06(b, m).claude));
  assert.match(a.manual, /\n\nAS REGRAS:\n- uma_pergunta/); assert.equal(a.contexto, '');
  assert.match(b.contexto, /^Dito por ordem do Jean a este contato[^\n]*\n- O Jean disse que dá para testar 7 dias\.$/);
});
caso('o 24: o conhecimento e o manual da marca vão inteiros ao juiz, no cache, iguais de um contato para outro, e a reserva recebe o mesmo (DEC-635)', () => {
  const j = { regras: [{ regra: 'nao_inventa', tipo: 'dura', texto: 'Não inventa.' }], esquema: { type: 'object' } };
  const grande = 'Uma resposta inventada. '.repeat(5000) + 'FIM', manual = 'Uma regra inventada. '.repeat(1900) + 'FIM-M', fato = 'f'.repeat(1000);
  const juiz = (contato, objetivo, origem, conhecimento = grande) => rodar(w24, 'Montar o pedido do juiz', { 'Receber a resposta': mk({ resposta: 'Oi ' + contato, contato_id: contato, conversa: '[]' }) },
    { j, manual: 'manual da revisora', combinados: [{ texto: 'Combinado ' + contato }], permitido: { objetivo, pode_dizer: [], conhecimento, manual, fatos: [fato], origem } });
  const m = { modelo: 'claude-h', empresa: 'anthropic', esforco: 'low', reserva: 'claude-y' };
  const a = juiz('3', 'Objetivo de um', 'Do site.'), b = juiz('4', 'Objetivo de outro', 'Do Google.'), pa = montar06(a, m), pb = montar06(b, m);
  for (const t of [grande, manual, fato]) assert.ok(a.conhecimento.includes(t), 'chegou cortado');
  assert.equal(prefixo(pa.claude), prefixo(pb.claude)); assert.notEqual(a.contexto, b.contexto);
  assert.deepEqual(pa.claude.system.map(x => [x.text, !!x.cache_control]), [[a.regras, false], [a.manual, true], [a.conhecimento, true], [a.contexto, false]]);
  for (const x of ['Objetivo de um', 'Do site.', 'Combinado 3', 'Oi 3']) assert.ok(!a.conhecimento.includes(x), 'dado do contato no cache: ' + x);
  assert.deepEqual(pa.outro.system.map(x => x.text), [a.regras, a.manual, a.conhecimento, a.contexto]);
  // O nó que chama o 06 passa o campo, e sem nada da marca o bloco não vai.
  const w = no(w24, 'Perguntar ao juiz (06)').parameters.workflowInputs;
  assert.equal(w.value.conhecimento, '={{ $json.conhecimento }}'); assert.ok(w.schema.some(x => x.id === 'conhecimento'));
  const v = rodar(w24, 'Montar o pedido do juiz', { 'Receber a resposta': mk({ resposta: 'Oi', conversa: '[]' }) }, { j, manual: 'm', permitido: null });
  assert.equal(v.conhecimento, ''); assert.equal(montar06(v, m).claude.system.length, 2);
});
console.log(`\n${n} casos certos.`);
