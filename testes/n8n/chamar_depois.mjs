// Teste: quem só pediu a resposta e pede para ser chamado depois (DEC-327, trava 107). No 21, a IA marca o chamar_em só
// na prospecção (a missão permanente das marcas também é de prospecção), com a regra de só preencher quando a própria
// pessoa pede; a "Gravar a resposta" manda o chamar_em como o $35 e chama a ml.anotar_retorno_pedido só com a resposta
// gravada. O servidor confere a frase e o "só responder" (testes/banco/125).
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/chamar_depois.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: o !== undefined });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w21 = ler('21 - Conversas - Responder');
const montar = c => new Function('$', '$input', no(w21, 'Montar o pedido').parameters.jsCode)(
  x => ({ 'Receber o pedido': mk({ modo: '' }), 'Ler o contexto': mk({ c, materiais: [] }), 'Ler a orientação do Jean': mk({ s: {} }) }[x]
    || { isExecuted: false, first: () => ({ json: {} }), all: () => [] }), mk({}))[0].json;

caso('na prospecção, a IA marca o chamar_em, só quando a própria pessoa pede', () => {
  const r = montar({ papel: 'prospeccao', briefing: {}, contato: {}, conversa: [], manual: 'M', contato_id: 1 });
  const e = JSON.parse(r.esquema);
  assert.deepEqual(e.properties.chamar_em, { type: 'string' });
  assert.ok(e.required.includes('chamar_em'));
  assert.match(r.regras, /chamar_em \(DEC-327\): só quando a própria pessoa pede/);
  assert.match(r.regras, /Nunca preencha por conta própria: o servidor confere a frase dela/);
});
caso('na prospecção, a IA sabe os dias em que ela não chama, e diz o próximo dia útil (DEC-590)', () => {
  const r = montar({ papel: 'prospeccao', briefing: {}, contato: {}, conversa: [], manual: 'M', contato_id: 1 });
  assert.match(r.regras, /Em 24, 25 e 31\/12 e 1º\/01 você não chama ninguém[^\n]*próximo dia útil[^\n]*na mesma hora[^\n]*sem prometer o que ela pediu/);
  // Os mesmos quatro dias do banco (ml.dia_sem_iniciativa, sql/270): se a lista mudar lá, a regra daqui muda junto.
  const dias = fs.readdirSync('sql').sort().map(f => fs.readFileSync('sql/' + f, 'utf8').match(/FUNCTION ml\.dia_sem_iniciativa\([\s\S]*?IN \(([^)]*)\)/)).filter(Boolean).pop()[1];
  assert.deepEqual(dias.match(/\d\d-\d\d/g), ['12-24', '12-25', '12-31', '01-01']);
});
caso('no orçamento, sem o chamar_em', () => {
  const r = montar({ papel: 'orcamento', briefing: {}, contato: {}, conversa: [], manual: 'M', contato_id: 1 });
  assert.equal(JSON.parse(r.esquema).properties.chamar_em, undefined);
});
caso('a "Gravar a resposta" anota o pedido com o $35, só com a resposta gravada', () => {
  const g = no(w21, 'Gravar a resposta').parameters;
  assert.match(g.query, /LATERAL \(SELECT CASE WHEN num_nulls\(cor2\.cor\) >= 0 AND \(g\.g->>'ok'\)::boolean AND \$35 <> '' THEN ml\.anotar_retorno_pedido\(NULLIF\(\$1::text, ''\)::bigint, \$2::bigint, \$35\) END AS ped\) ped2,/);
  const expr = g.options.queryReplacement.replace(/^=\{\{\s*/, '').replace(/\s*\}\}$/, '');
  const v = new Function('$', '$json', 'return ' + expr)(() => mk({ mensagem_id: '9', contato_id: '1', reservar: '' }),
    { r: { resposta: 'Combinado, te chamo amanhã', estado: 'interessado', chamar_em: '2026-12-25T15:00' } });
  assert.equal(v.length, 39);
  assert.equal(v[34], '2026-12-25T15:00');
  const vazio = new Function('$', '$json', 'return ' + expr)(() => mk({ mensagem_id: '9', contato_id: '1', reservar: '' }), { r: { resposta: 'oi' } });
  assert.equal(vazio[34], '');
});

caso('só um robô respondeu (DEC-370, DEC-372, DEC-373): a IA marca o so_robo; a "Gravar a resposta" chama a ml.marcar_so_robo ou a ml.desmarcar_so_robo com o $36', () => {
  const r = no(w21, 'Montar o pedido').parameters.jsCode;
  assert.match(r, /so_robo: \{ type: 'boolean' \}/);
  assert.match(r, /'desdiz', 'so_robo'/);
  assert.match(r, /so_robo: true só se a última mensagem do contato é automática/);
  const g = no(w21, 'Gravar a resposta').parameters;
  // Só na resposta a uma mensagem do contato ($1) e depois de gravar (g); a pessoa de verdade tira a marca (DEC-372).
  // O sinal de pessoa da IA vai junto (DEC-424, trava 129): perguntou se é IA ($13), pediu para sair ($11) ou qualquer
  // estado além do respondeu ($7, DEC-481); com ele, a mensagem nunca conta como resposta automática.
  const humano = String.raw`$13 = 'true' OR $11 = 'true' OR COALESCE($7, '') NOT IN ('', 'respondeu')`;
  const re = s => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  assert.match(g.query, new RegExp(re(`LATERAL (SELECT CASE WHEN num_nulls(ped2.ped) < 0 OR NULLIF($1::text, '') IS NULL OR g.g IS NULL THEN NULL`) + String.raw`\s+`
    + re(`WHEN $36 = 'true' THEN ml.marcar_so_robo($2::bigint, ${humano})`) + String.raw`\s+`
    + re(`WHEN (g.g->>'ok')::boolean THEN ml.desmarcar_so_robo($2::bigint, ${humano}) END AS robo) robo2,`)));
  const pr = g.options.queryReplacement;
  // As posições dos sinais no queryReplacement: $7 o estado, $11 o pediu_para_sair, $13 o perguntou_se_e_ia.
  const lista = pr.replace(/^=\{\{\s*\[\s*/, '').split(/,\s(?=\$json|String|\$\(|\$json)/);
  assert.match(lista[6], /\$json\.r\.estado/, 'o $7 não é o estado: ' + lista[6]);
  assert.match(lista[10], /pediu_para_sair/, 'o $11 não é o pediu_para_sair: ' + lista[10]);
  assert.match(lista[12], /perguntou_se_e_ia/, 'o $13 não é o perguntou_se_e_ia: ' + lista[12]);
  const expr = g.options.queryReplacement.replace(/^=\{\{\s*/, '').replace(/\s*\}\}$/, '');
  const f = r2 => new Function('$', '$json', 'return ' + expr)(() => mk({ mensagem_id: '9', contato_id: '1', reservar: '' }), { r: r2 });
  assert.equal(f({ resposta: 'oi', so_robo: true })[35], 'true');
  assert.equal(f({ resposta: 'oi' })[35], 'false');
});
console.log(`\n${n} casos certos.`);
