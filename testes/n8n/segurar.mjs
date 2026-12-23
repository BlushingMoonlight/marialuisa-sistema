// Teste: segurar a conversa na hora e reler antes de responder ao lead quente (DEC-323 e DEC-324, travas 104 e 105), do
// incidente de 07/12/2026. O 18 tem a "Segurar a conversa", fixa, pela credencial da leitura, e nada mais grava; a
// consulta mudada e a segurar_conversa fora do 18 são reprovadas. O 21 faz a resposta ao lead quente esperar; o 22 relê
// antes da fila. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/segurar.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { perigos, regrasDoGit, PROTECAO_18 } from '../../scripts/regras_n8n.mjs';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w18 = ler('18 - Comandos - Leitura do Projeto'), w21 = ler('21 - Conversas - Responder'), w22 = ler('22 - Conversas - Enviar');

caso('o 18: a "Segurar a conversa" é fixa, pela credencial da leitura, e só protege', () => {
  const t = no(w18, 'Segurar a conversa');
  assert.equal(t.type, 'n8n-nodes-base.postgresTool');
  assert.equal(t.parameters.query, PROTECAO_18.consulta);
  assert.equal(t.parameters.query, 'SELECT ml.segurar_conversa($1) AS segurada;');
  assert.match(t.parameters.options.queryReplacement, /\$fromAI\('contato_id'/);
  assert.equal(t.credentials.postgres.name, 'Banco da Maria Luísa (leitura)');
  assert.deepEqual(w18.connections['Segurar a conversa'].ai_tool[0], [{ node: 'Leitura do Projeto', type: 'ai_tool', index: 0 }]);
  assert.match(t.parameters.toolDescription, /Só protege: não manda mensagem, não solta nada e não mexe em outro contato/);
  assert.deepEqual(perigos(w18), []); assert.deepEqual(regrasDoGit(w18), []);
  // Outra consulta com o mesmo nome, ou a mesma consulta noutro nó, é reprovada.
  const mudar = (nome, query) => ({ ...w18, nodes: w18.nodes.map(x => x.name === 'Segurar a conversa' ? { ...x, name: nome, parameters: { ...x.parameters, query } } : x) });
  assert.ok(regrasDoGit(mudar('Segurar a conversa', 'SELECT ml.comando_pausar_missao($1, \'retomar\', false, \'{}\', NULL);')).length + perigos(mudar('Segurar a conversa', 'SELECT 1;')).length > 0);
  assert.ok([...regrasDoGit(mudar('Outra', PROTECAO_18.consulta)), ...perigos(mudar('Outra', PROTECAO_18.consulta))].length > 0);
  // A segurar_conversa fora do 18 é reprovada.
  const fora = { ...w21, nodes: [{ name: 'x', type: 'n8n-nodes-base.postgres', parameters: { query: "SELECT ml.segurar_conversa('1');" } }] };
  assert.ok(perigos(fora).some(x => /segura a conversa fora do 18/.test(x)));
});
caso('o 21: a resposta ao lead quente espera e fica para reler, com a mensagem que ela responde ($1)', () => {
  assert.match(no(w21, 'Gravar a resposta').parameters.query, /ml\.dar_um_tempo\(\$2::bigint\) AS tempo,\n(--[^\n]*\n)+\s*ml\.esperar_o_lead_quente\(\$2::bigint, \$1\) AS quente, rg\.reg,/);
});
caso('o 21: a conversa segurada para na "Ler a supervisão", antes da IA', () => {
  const q = no(w21, 'Ler a supervisão').parameters.query;
  assert.match(q, /SELECT CASE WHEN ml\.contato_segurado\(NULLIF\(\$2::text, ''\)::bigint\)\s+THEN jsonb_build_object\('caminho', 'parar', 'avisar', false, 'motivo', 'contato_segurado'\)\s+ELSE ml\.supervisao\(/);
});
caso('o 22: relê a resposta ao lead quente antes da fila, e o "reescrever" volta ao 21', () => {
  const q = no(w22, 'Pegar a fila').parameters.query;
  assert.match(q, /FROM \(SELECT \* FROM ml\.soltar_agendados\(\) UNION ALL SELECT \* FROM ml\.reler_quentes\(\) UNION ALL SELECT \* FROM ml\.desmentidos_na_fila\(\) UNION ALL SELECT \* FROM ml\.fila_para_enviar\(5, ARRAY\[\$1, \$2\]\)\) f;$/);
  assert.ok(q.indexOf('reler_quentes') < q.indexOf('desmentidos_na_fila') && q.indexOf('desmentidos_na_fila') < q.indexOf('fila_para_enviar'));
  assert.match(JSON.stringify(no(w22, 'Escrever de novo?').parameters), /acao === 'reescrever'/);
  assert.deepEqual(perigos(w22), []); assert.deepEqual(regrasDoGit(w22), []);
});
console.log(`\n${n} casos certos.`);
