// Teste: como a pessoa chegou no 21 (seção 3.23 do docs/fluxo/negocios.md; DEC-453, DEC-454; trava 135). Desligado
// (a "Ler o contexto" devolve como_chegou vazio), a IA não recebe nem o campo nem a regra; ligado, recebe a lista
// fechada e, só quando o servidor deixa, a regra de perguntar com as palavras dela (sem texto fixo); no lembrete, no
// retorno e na retomada, nada; a "Gravar a resposta" manda só a chave e o "perguntou" à ml.como_chegou_gravar, que
// confere de novo. Dados inventados. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/como_chegou.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], item: { json: o }, isExecuted: true });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w21 = ler('21 - Conversas - Responder');

const montar = (cc, modo = 'responder', ligado = !!(cc && cc.anotar)) => new Function('$', '$input', no(w21, 'Montar o pedido').parameters.jsCode)(nome => ({
  'Ler o contexto': mk({ c: { papel: 'negocio', briefing: {}, contato: { tipo: 'pessoa' }, conversa: [], manual: 'm', contato_id: 2 }, materiais: [], como_chegou: cc, como_chegou_ligado: ligado }),
  'Receber o pedido': mk({ modo, mensagem_id: '1' }), 'Usar a mensagem certa': undefined })[nome], mk({}))[0].json;
const CAMPOS = ['como_chegou_fonte', 'como_chegou_perguntou'];
const todas = p => p.regras + '\n' + p.regras_da_conversa;

caso('desligado: a IA não vê nada', () => {
  for (const cc of [null, undefined, {}, { anotar: false }]) {
    const p = montar(cc); const esq = JSON.parse(p.esquema);
    for (const k of CAMPOS) { assert.ok(!(k in esq.properties), k); assert.ok(!esq.required.includes(k), k); }
    assert.doesNotMatch(todas(p), /como_chegou|conheceu a marca/);
  }
  assert.match(no(w21, 'Ler o contexto').parameters.query, /ml\.touch_point_ligado\(COALESCE\(ml\.marca_do_contato\(NULLIF\(x\.c->>'contato_id', ''\)::bigint\), ''\) \|\| '\.como_chegou'\) AS como_chegou_ligado/);
  assert.match(no(w21, 'Ler o contexto').parameters.query,
    /CASE WHEN \$3 NOT IN \('lembrar', 'retorno', 'retomada'\) THEN ml\.como_chegou_da_conversa\(NULLIF\(x\.c->>'contato_id', ''\)::bigint\) END AS como_chegou/);
});

caso('ligado, fora do momento: os campos ficam no esquema (o mesmo prefixo no cache), sempre vazios', () => {
  const p = montar(null, 'responder', true); const esq = JSON.parse(p.esquema);
  for (const k of CAMPOS) { assert.ok(k in esq.properties, k); assert.ok(esq.required.includes(k), k); }
  assert.deepEqual(esq, JSON.parse(montar({ anotar: true, perguntar: true }).esquema), 'o esquema mudou com o momento');
  assert.match(p.regras_da_conversa, /sempre vazio e false/);
  assert.doesNotMatch(p.regras_da_conversa, /você pode perguntar/);
});

caso('ligado, antes da 2ª mensagem: só anota, nunca pergunta', () => {
  const p = montar({ anotar: true, perguntar: false, esperando: false });
  const esq = JSON.parse(p.esquema);
  for (const k of CAMPOS) assert.ok(esq.required.includes(k), k);
  assert.match(p.regras_da_conversa, /como_chegou_fonte \(DEC-453\).*google, outro_buscador, chatgpt/);
  assert.doesNotMatch(p.regras_da_conversa, /prospeccao/);
  assert.match(p.regras_da_conversa, /como_chegou_perguntou: sempre false/);
  assert.doesNotMatch(p.regras_da_conversa, /você pode perguntar/);
  // As linhas ficam fora do cache (mudam de uma conversa para outra).
  assert.doesNotMatch(p.regras, /como_chegou/);
});

caso('ligado, no momento: pergunta com as palavras dela, sem texto fixo, nunca com o preço, o link ou os horários', () => {
  const p = montar({ anotar: true, perguntar: true, esperando: false });
  assert.match(p.regras_da_conversa, /com as suas palavras, curto e natural/);
  assert.match(p.regras_da_conversa, /nunca numa mensagem só para isso/);
  assert.match(p.regras_da_conversa, /o preço, o link ou os horários/);
  assert.match(p.regras_da_conversa, /Nunca diga de onde o link dela veio/);
  assert.match(p.regras_da_conversa, /sem emojis/);
  assert.doesNotMatch(p.regras_da_conversa, /só por curiosidade|Se me permite/, 'virou texto fixo');
});

caso('depois de perguntar: agradece e não insiste', () => {
  const p = montar({ anotar: true, perguntar: false, esperando: true });
  assert.match(p.regras_da_conversa, /não pergunte de novo nem peça detalhe/);
});

caso('na iniciativa dela (o retorno, a retomada, o lembrete), nada', () => {
  for (const modo of ['retorno', 'retomada', 'lembrar']) {
    let p; try { p = montar({ anotar: true, perguntar: true }, modo); } catch (e) { continue; }
    assert.doesNotMatch(p.regras_da_conversa, /você pode perguntar|já perguntou como ela conheceu/, modo);
  }
});

caso('a "Gravar a resposta" manda só a chave e o "perguntou", e o banco confere', () => {
  const g = no(w21, 'Gravar a resposta').parameters;
  assert.match(g.query, /LATERAL \(SELECT CASE WHEN num_nulls\(mp2\.mp\) >= 0 AND \(g\.g->>'ok'\)::boolean AND NULLIF\(\$1::text, ''\) IS NOT NULL AND \$39 <> '' THEN\n\s+ml\.como_chegou_gravar\(\$2::bigint, NULLIF\(\$1::text, ''\)::bigint, NULLIF\(\$39::text, ''\)::jsonb\) END AS cc\) cc2;$/);
  const qr = g.options.queryReplacement.replace(/^=\{\{/, '').replace(/\}\}$/, '');
  const v = (r, cc) => new Function('$json', '$', 'return ' + qr)({ r }, nome => ({ first: () => ({ json: nome === 'Ler o contexto' ? { como_chegou: cc } : { mensagem_id: '1', contato_id: '2', reservar: '' } }) }));
  assert.equal(v({ resposta: 'Oi', como_chegou_fonte: 'google' }, null).at(-1), '', 'desligado mandou');
  const d = JSON.parse(v({ resposta: 'Oi', como_chegou_fonte: 'x'.repeat(200), como_chegou_perguntou: true }, { anotar: true }).at(-1));
  assert.deepEqual(Object.keys(d).sort(), ['fonte', 'perguntou']);
  assert.equal(d.fonte.length, 30); assert.equal(d.perguntou, true);
});

console.log(`${n} casos passaram.`);
