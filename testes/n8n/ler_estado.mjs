// Teste: a "Ler estado" do 18 (DEC-487, DEC-489; travas 9 e 23). Uma ferramenta só, fixa, pela credencial da leitura:
// o resumo é o padrão, e o "completo" vai só como parâmetro; o resumo do estado e o das escaladas não aparecem fora do
// 18; a descrição fala do resumo, do completo, das escaladas e da marca de texto de terceiro.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/ler_estado.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { perigos, regrasDoGit, LEITURAS } from '../../scripts/regras_n8n.mjs';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)'), w18 = ler('18 - Comandos - Leitura do Projeto');

caso('o 18: a "Ler estado" é fixa, pela credencial da leitura, com o completo só como parâmetro', () => {
  const t = no(w18, 'Ler estado');
  assert.equal(t.type, 'n8n-nodes-base.postgresTool');
  assert.equal(t.parameters.query, 'SELECT ml.ler_estado_do_projeto($1) AS estado;');
  assert.ok(LEITURAS.includes(t.parameters.query));
  assert.ok(!LEITURAS.includes('SELECT ml.ler_estado() AS estado;'), 'a leitura inteira sem o parâmetro voltou ao 18');
  assert.match(t.parameters.options.queryReplacement, /^=\{\{ \[ \$fromAI\('completo', '[^']+', 'string'\) \] \}\}$/);
  assert.equal(t.credentials.postgres.name, 'Banco da Maria Luísa (leitura)');
  assert.deepEqual(w18.connections['Ler estado'].ai_tool[0], [{ node: 'Leitura do Projeto', type: 'ai_tool', index: 0 }]);
  for (const s of [/resumo/, /completo/, /escaladas/, /mensagem retida/, /texto de terceiro/, /sem telefone inteiro/]) assert.match(t.parameters.toolDescription, s);
  assert.match(no(w18, 'Leitura do Projeto').parameters.instructions, /o estado \(o resumo; com o completo, o estado inteiro\)/);
  assert.equal(w18.nodes.filter(x => x.type === 'n8n-nodes-base.postgresTool').length, 6, 'uma ferramenta do banco a mais ou a menos');
  assert.deepEqual(perigos(w18), []); assert.deepEqual(regrasDoGit(w18), []);
});

caso('a consulta mudada no 18 e o resumo fora do 18 são reprovados', () => {
  const mudado = { ...w18, nodes: w18.nodes.map(x => x.name === 'Ler estado' ? { ...x, parameters: { ...x.parameters, query: 'SELECT ml.ler_estado_resumo() AS estado;' } } : x) };
  assert.ok(perigos(mudado).some(x => /fora das quatro leituras/.test(x)));
  for (const f of ['ml.ler_estado_do_projeto(null)', 'ml.ler_estado_resumo()', 'ml.escaladas_para_o_projeto(5)']) {
    const fora = { ...w17, nodes: [{ name: 'x', type: 'n8n-nodes-base.postgres', parameters: { query: `SELECT ${f};` } }] };
    assert.ok(regrasDoGit(fora).some(x => /fora do 18 \(DEC-489\)/.test(x)), f);
  }
});

caso('o 17 continua com o estado inteiro', () => {
  assert.ok(!JSON.stringify(w17).includes('ler_estado_do_projeto'));
  assert.deepEqual(regrasDoGit(w17), []);
});

console.log(`A "Ler estado" do Projeto: ${n} casos certos.`);
