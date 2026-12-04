// Teste: a tabela de modelos no 06 (DEC-205, sql/062). O modelo da Maria vem da ml.modelo_do_papel, nunca do arquivo
// do workflow; a OpenAI responde quando a reserva está ligada ou quando o papel é dela; o modelo da resposta é o do
// pedido. E os 6 papéis são os mesmos na tabela, nos manuais e nos conjuntos de teste.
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
  assert.equal(papel('revisora'), 'revisora'); assert.equal(papel(''), 'maria'); assert.equal(papel('diretora; drop'), 'maria');
  for (const nome of ['Montar os pedidos', 'Ver a resposta do Claude', 'Ver a resposta da OpenAI']) {
    assert.doesNotMatch(no(w06, nome).parameters.jsCode, /'(claude|gpt)-[a-z0-9.-]+'/, nome);
  }
});
caso('na Anthropic: o modelo e o esforço da tabela, a reserva da linha, e a OpenAI só com a reserva ligada', () => {
  const m = { empresa: 'anthropic', modelo: 'claude-opus-5-5', reserva: 'gpt-6-luna', esforco: 'medium' };
  const r = montar({ ia_reserva: false, m });
  assert.equal(r.claude.model, 'claude-opus-5-5'); assert.equal(r.claude.output_config.effort, 'medium');
  assert.equal(r.openai.model, 'gpt-6-luna'); assert.equal(r.reserva, false);
  assert.equal(montar({ ia_reserva: true, m }).reserva, true);
});
caso('na OpenAI: a OpenAI responde sempre, com o modelo da linha', () => {
  const r = montar({ ia_reserva: false, m: { empresa: 'openai', modelo: 'gpt-6.2-sol', reserva: null, esforco: 'low' } });
  assert.equal(r.reserva, true); assert.equal(r.openai.model, 'gpt-6.2-sol');
});
caso('sem a linha da Maria, o 06 para (abre a falha no 01)', () => {
  assert.throws(() => montar({ ia_reserva: false, m: null }), /modelo_sem_linha/);
});
caso('o modelo da resposta é o do pedido montado (o gasto soma o modelo certo)', () => {
  const pedido = () => mk({ claude: { model: 'claude-haiku-5-5' }, openai: { model: 'gpt-6-luna' } });
  const c = new Function('$input', '$runIndex', '$', no(w06, 'Ver a resposta do Claude').parameters.jsCode)(
    mk({ statusCode: 200, body: { stop_reason: 'end_turn', content: [{ type: 'text', text: '{"a":1}' }], usage: {} } }), 0, pedido)[0].json;
  assert.equal(c.modelo, 'claude-haiku-5-5');
  const o = new Function('$input', '$runIndex', '$', no(w06, 'Ver a resposta da OpenAI').parameters.jsCode)(
    mk({ statusCode: 200, body: { choices: [{ message: { content: '{"a":1}' } }], usage: {} } }), 0, pedido)[0].json;
  assert.equal(o.modelo, 'gpt-6-luna');
});
caso('os 6 papéis são os mesmos na tabela, nos manuais e nos conjuntos de teste', () => {
  const sql = fs.readFileSync('sql/062_tabela_de_modelos.sql', 'utf8');
  const check = sql.match(/papel\s+text\s+PRIMARY KEY CHECK \(papel IN \(([^)]*)\)\)/)[1].match(/'([a-z_]+)'/g).map(s => s.slice(1, -1)).sort();
  const manuais = fs.readdirSync('manuais/papeis').filter(f => /^[a-z_]+\.md$/.test(f)).map(f => f.slice(0, -3)).sort();
  const testes = fs.readdirSync('testes/papeis').filter(f => f.endsWith('.json')).map(f => f.slice(0, -5)).sort();
  assert.deepEqual(manuais, check); assert.deepEqual(testes, check);
  // Publicados como papel_<papel>: cabem no nome de manual do banco (^[a-z_]{1,40}$).
  for (const p of check) assert.match('papel_' + p, /^[a-z_]{1,40}$/);
  assert.match(fs.readFileSync('scripts/publicar_manuais.mjs', 'utf8'), /'papel_'/);
});
console.log(`A tabela de modelos: ${n} casos certos.`);
