// Teste: a conferência de que o n8n está no ar e o aviso do 22 na volta (DEC-172). Sem rede.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/no_ar.mjs
import assert from 'node:assert/strict'; import fs from 'node:fs';
import { problemas, ESSENCIAIS } from '../../scripts/conferir_no_ar.mjs';
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const ligados = ESSENCIAIS.map(name => ({ name, active: true }));
caso('tudo no ar: nenhum problema', () => assert.deepEqual(problemas({ prontoStatus: 200, workflows: ligados }), []));
caso('o banco do n8n fora (503): vermelho', () => {
  const p = problemas({ prontoStatus: 503, listaErro: 'GET /workflows?limit=100 -> HTTP 503: Database is not ready!' });
  assert.equal(p.length, 2); assert.match(p[0], /503/); assert.match(p[1], /não devolveu/);
});
caso('o n8n não respondeu: vermelho', () => assert.match(problemas({ prontoErro: 'fetch failed', workflows: ligados })[0], /não respondeu/));
caso('o 22 desligado ou fora do n8n: vermelho', () => {
  assert.deepEqual(problemas({ prontoStatus: 200, workflows: ligados.map(w => w.name.startsWith('22') ? { ...w, active: false } : w) }), ['22 - Conversas - Enviar: está desligado']);
  assert.deepEqual(problemas({ prontoStatus: 200, workflows: ligados.filter(w => !w.name.startsWith('21')) }), ['21 - Conversas - Responder: não está no n8n']);
});
caso('os essenciais existem no git com esse nome', () => {
  for (const nome of ESSENCIAIS) assert.equal(JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8')).name, nome);
});
caso('a Action só lê e roda só na main', () => {
  const y = fs.readFileSync('.github/workflows/no-ar.yml', 'utf8');
  for (const w of [y, fs.readFileSync('.github/workflows/vigiar.yml', 'utf8')]) assert.match(w, /N8N_CONEXAO_S: '30'\n\s+N8N_ESPERA_MAX_S: '120'/, 'a conexão que falha não tenta de novo');
  assert.match(fs.readFileSync('scripts/conferir_no_ar.mjs', 'utf8'), /buscarComNovasTentativas\('GET', BASE \+ '\/healthz\/readiness'/);
  assert.match(y, /contents: read/); assert.doesNotMatch(y, /contents: write/);
  assert.match(y, /refs\/heads\/main/); assert.match(y, /node scripts\/conferir_no_ar\.mjs/);
  assert.doesNotMatch(fs.readFileSync('scripts/conferir_no_ar.mjs', 'utf8'), /deactivate|activate'|POST|PUT|PATCH|DELETE/);
});
caso('o 22 percebe na volta que ficou fora e avisa o Jean com o começo e o fim', () => {
  const w = JSON.parse(fs.readFileSync('n8n/22 - Conversas - Enviar.json', 'utf8'));
  const no = nome => w.nodes.find(x => x.name === nome);
  assert.ok(w.connections['A cada minuto'].main[0].some(x => x.node === 'Ver se fiquei fora'));
  assert.ok(!(w.connections['Enviar agora'] || { main: [[]] }).main[0].some(x => x.node === 'Ver se fiquei fora'), 'o Enviar agora não é a rodada do minuto');
  assert.match(no('Ver se fiquei fora').parameters.query, /ml\.ver_se_fiquei_fora\(\)/);
  assert.equal(no('Ver se fiquei fora').onError, 'continueRegularOutput');
  assert.deepEqual(w.connections['Fiquei fora?'].main[0].map(x => x.node), ['Avisar: fiquei fora']);
  const v = no('Avisar: fiquei fora').parameters.workflowInputs.value;
  assert.equal(v.evento, "={{ 'fora_do_ar' }}");
  const det = f => new Function('$json', 'return ' + v.detalhe.replace(/^=\{\{\s*/, '').replace(/\s*\}\}$/, ''))({ f });
  assert.equal(w.connections['A cada minuto'].main[0][0].node, 'Ver se fiquei fora', 'não é o primeiro ramo: um erro nos outros pareceria queda');
  assert.equal(det({ de: '7h50', ate: '9h25', dias: 0, na_fila: 0 }), 'das 7h50 às 9h25');
  assert.equal(det({ de: '7h50', ate: '9h25', dias: 0, na_fila: 10 }), 'das 7h50 às 9h25 (10 mensagens esperavam na fila)');
  assert.equal(det({ de: '23h10', ate: '6h05', dias: 1, desde: '14', na_fila: 1 }), 'desde o dia 14 às 23h10 até hoje às 6h05 (1 mensagem esperava na fila)', 'a data, nunca ontem (DEC-425)');
  assert.equal(det({ de: '23h10', ate: '6h05', dias: 3, desde: '30', na_fila: 0 }), 'desde o dia 30 às 23h10 até hoje às 6h05');
  for (const d of ['das 7h50 às 9h25 (10 mensagens esperavam na fila)', 'desde o dia 30 às 23h10 até hoje às 6h05'])
    assert.equal(d.replace(/[^\p{L}\p{N} .:()_-]/gu, ''), d, 'a limpeza do 30 mudou o detalhe');
  // O texto do 30: o detalhe passa pela limpeza dele sem perder nada, e o aviso diz o que aconteceu.
  const w30 = JSON.parse(fs.readFileSync('n8n/30 - Avisos - Avisar o Jean.json', 'utf8'));
  const js = w30.nodes.find(x => x.name === 'Montar o aviso').parameters.jsCode;
  assert.match(js, /fora_do_ar: \['Fiquei fora do ar'/);
  assert.equal('das 7h50 às 9h25'.replace(/[^\p{L}\p{N} .:()_-]/gu, ''), 'das 7h50 às 9h25');
});
console.log(`${n} casos.`);
