// Teste: a tabela de modelos no 06 (DEC-205, sql/062). O modelo da Maria vem da ml.modelo_do_papel, nunca do arquivo
// do workflow; a reserva é outro modelo do Claude (DEC-687); o modelo da resposta é o do
// pedido. E os papéis que trocam de modelo têm o conjunto de testes publicado.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/modelos.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const w06 = JSON.parse(fs.readFileSync('n8n/06 - Sistema - Perguntar à IA.json', 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }) });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const montar = linha => new Function('$', '$input', no(w06, 'Montar os pedidos').parameters.jsCode)(
  () => mk({ regras: 'r', manual: 'm', contexto: 'c', pedido: 'p', esquema: '{}' }), mk(linha))[0].json;

caso('o 06 lê o modelo da tabela, e nenhum modelo fica escrito no código', () => {
  assert.match(no(w06, 'Ler a reserva').parameters.query, /ml\.modelo_do_papel\(\$1\)/);
  // O papel que chamou (DEC-233): a Maria ou a Revisora; outro nome, ou nenhum, vale como a Maria.
  const papel = p => new Function('$', 'return ' + no(w06, 'Ler a reserva').parameters.options.queryReplacement.replace(/^=\{\{|\}\}$/g, ''))(() => mk({ papel: p }))[0];
  assert.equal(papel('revisora'), 'revisora'); assert.equal(papel(''), 'maria'); assert.equal(papel('revisora; drop'), 'maria');
  for (const nome of ['Montar os pedidos', 'Ver a resposta do Claude', 'Ver a resposta do outro modelo']) {
    assert.doesNotMatch(no(w06, nome).parameters.jsCode, /'(claude|gpt)-[a-z0-9.-]+'/, nome);
  }
});
caso('o modelo, o esforço e a reserva vêm da linha, e os dois são do Claude (DEC-687)', () => {
  const m = { empresa: 'anthropic', modelo: 'claude-opus-5-5', reserva: 'claude-sonnet-5-6', esforco: 'medium' };
  const r = montar({ m });
  assert.equal(r.claude.model, 'claude-opus-5-5'); assert.equal(r.claude.output_config.effort, 'medium');
  assert.equal(r.outro.model, 'claude-sonnet-5-6'); assert.equal(r.outro.output_config.effort, 'medium'); assert.ok(!('openai' in r));
  // A linha de antes da DEC-687 não vai a ninguém: para e abre a falha.
  for (const x of [{ empresa: 'openai', modelo: 'gpt-6.2-sol', reserva: null }, { ...m, reserva: 'gpt-6.2-sol' }]) assert.throws(() => montar({ m: x }), /modelo_fora_do_claude/);
  // Nenhum workflow chama a OpenAI para escrever: ela fica só com o áudio.
  for (const f of fs.readdirSync('n8n').filter(x => x.endsWith('.json'))) assert.ok(!/api\.openai\.com\/v1\/(chat|responses)/.test(fs.readFileSync('n8n/' + f, 'utf8')), f);
});
caso('sem a linha da Maria, o 06 para (abre a falha no 01)', () => {
  assert.throws(() => montar({ ia_reserva: false, m: null }), /modelo_sem_linha/);
});
caso('o modelo da resposta é o do pedido montado (o gasto soma o modelo certo)', () => {
  const pedido = () => mk({ claude: { model: 'claude-haiku-5-5' }, outro: { model: 'claude-sonnet-5-6' } });
  const c = new Function('$input', '$runIndex', '$', no(w06, 'Ver a resposta do Claude').parameters.jsCode)(
    mk({ statusCode: 200, body: { stop_reason: 'end_turn', content: [{ type: 'text', text: '{"a":1}' }], usage: {} } }), 0, pedido)[0].json;
  assert.equal(c.modelo, 'claude-haiku-5-5');
  const o = new Function('$input', '$runIndex', '$', no(w06, 'Ver a resposta do outro modelo').parameters.jsCode)(
    mk({ statusCode: 200, body: { stop_reason: 'end_turn', content: [{ type: 'text', text: '{"a":1}' }], usage: {} } }), 0, pedido)[0].json;
  assert.equal(o.modelo, 'claude-sonnet-5-6');
});
caso('os papéis que trocam de modelo têm o conjunto de testes, e a Revisora, o manual dela', () => {
  const nomes = (pasta, fim) => fs.readdirSync(pasta).filter(f => f.endsWith(fim) && f !== 'LEIA-ME.md').map(f => f.slice(0, -fim.length)).sort();
  assert.deepEqual(nomes('testes/papeis', '.json'), ['maria', 'revisora']); assert.deepEqual(nomes('manuais/papeis', '.md'), ['revisora']);
  // Publicados como testes_<papel> e papel_<papel> (o nome de manual do banco: ^[a-z_]{1,40}$).
  assert.match(fs.readFileSync('scripts/publicar_manuais.mjs', 'utf8'), /'testes_'[\s\S]*'papel_'/);
});
caso('o mordomo do site da AVX (DEC-468): o 98 chama com o papel mordomo, o 06 aceita e dá a fala curta só a ele', () => {
  const w98 = JSON.parse(fs.readFileSync('n8n/98 - API - Chat do site da AVX.json', 'utf8'));
  const papel98 = modo => new Function('$json', 'return ' + no(w98, 'Perguntar à IA (06)').parameters.workflowInputs.value.papel.replace(/^=\{\{|\}\}$/g, ''))({ modo });
  assert.equal(papel98('mordomo'), 'mordomo'); assert.equal(papel98('maria'), 'maria'); assert.equal(papel98(''), 'maria');
  const papel = (nome, p) => new Function('$', '$json', 'return ' + no(w06, nome).parameters.options.queryReplacement.replace(/^=\{\{|\}\}$/g, ''))(() => mk({ papel: p }), {});
  assert.equal(papel('Ler a reserva', 'mordomo')[0], 'mordomo');
  assert.ok(papel('Somar o gasto', 'mordomo').includes('mordomo'), 'o diário no papel do mordomo');
  const m = { empresa: 'anthropic', modelo: 'claude-haiku-5-5', reserva: 'claude-sonnet-5-6', esforco: 'low' };
  const pedir = p => new Function('$', '$input', no(w06, 'Montar os pedidos').parameters.jsCode)(
    () => mk({ regras: 'r', manual: 'm', contexto: 'c', pedido: 'p', esquema: '{}', papel: p }), mk({ ia_reserva: false, m }))[0].json;
  const mo = pedir('mordomo');
  assert.equal(mo.claude.max_tokens, 600);
  for (const p of ['maria', 'revisora', '']) { const r = pedir(p); assert.equal(r.claude.max_tokens, 8000, p); }
  // O teto do 98: "até 10 ações" nas regras e o corte por código; o esquema NÃO leva maxItems (o Claude recusa, DEC-468).
  const c98 = no(w98, 'Montar o pedido').parameters.jsCode;
  assert.match(c98, /até 10 ações/); assert.ok(!/maxItems/.test(c98), 'o esquema do mordomo sem maxItems');
  assert.match(no(w98, 'Ver a resposta').parameters.jsCode, /x\.r\.acoes\.slice\(0, 10\)/);
  // A linha do mordomo: o Haiku, a reserva do mesmo porte, fora do "trocar modelo".
  const sql = fs.readFileSync('sql/226_papel_mordomo.sql', 'utf8');
  assert.match(sql, /\('mordomo', 'anthropic', 'claude-haiku-5-5', 'gpt-6-luna', 'low', false\)/);
  assert.ok(!fs.existsSync('testes/papeis/mordomo.json') && !fs.existsSync('manuais/papeis/mordomo.md'));
});
caso('o outro modelo tem folga para o raciocínio, também no mordomo, e vai sem o beta e sem o cache de 1 hora (DEC-687)', () => {
  for (const papel of ['mordomo', 'maria', 'revisora']) {
    const r = new Function('$', '$input', no(w06, 'Montar os pedidos').parameters.jsCode)(() => mk({ regras: 'r', manual: 'm', pedido: 'p', esquema: '{}', papel, cache_longo: 'sim' }),
      mk({ segunda_tentativa: true, cache_1h: true, m: { empresa: 'anthropic', modelo: 'claude-haiku-5-5', reserva: 'claude-sonnet-5-6' } }))[0].json;
    assert.equal(r.outro.max_tokens, 8000, papel); assert.ok(!('fallbacks' in r.outro)); assert.equal(r.claude.fallbacks, 'default');
    assert.deepEqual(r.outro.system[1].cache_control, { type: 'ephemeral' }); assert.equal(r.claude.system[1].cache_control.ttl, '1h');
  }
  const h = no(w06, 'Perguntar ao outro modelo').parameters, c = no(w06, 'Perguntar ao Claude');
  assert.equal(h.url, c.parameters.url); assert.match(h.jsonBody, /json\.outro\)/); assert.ok(!/beta/.test(h.jsonHeaders));
  assert.deepEqual(no(w06, 'Perguntar ao outro modelo').credentials, c.credentials);
});
console.log(`A tabela de modelos: ${n} casos certos.`);
