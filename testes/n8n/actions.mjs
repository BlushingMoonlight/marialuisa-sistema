// Teste: as regras do GitHub Actions econômico (ADR 0016, DEC-269) em todas as Actions deste repositório. Todo job tem
// limite de tempo; os workflows de PR cancelam a rodada velha do mesmo PR; a publicação e a cópia só enfileiram; o
// Verificar roda em todo PR, sem paths; nenhuma rotina roda mais que de hora em hora, e cada uma diz no topo por que
// tem aquela frequência; os testes completos do dia rodam na main e abrem a Issue da falha.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/actions.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const DIR = '.github/workflows/';
const todos = fs.readdirSync(DIR).filter(f => f.endsWith('.yml')).map(f => ({ f, y: fs.readFileSync(DIR + f, 'utf8') }));
const de = f => todos.find(x => x.f === f).y;
// Os jobs: as chaves com 2 espaços dentro de "jobs:".
const jobs = y => { const t = y.split('\njobs:\n')[1] || ''; return [...t.matchAll(/^  ([a-z_-]+):\n([\s\S]*?)(?=^  [a-z_-]+:\n|(?![\s\S]))/gm)].map(m => ({ nome: m[1], corpo: m[2] })); };

caso('todo job tem limite de tempo', () => {
  for (const { f, y } of todos) {
    const js = jobs(y); assert.ok(js.length > 0, f + ' sem job');
    for (const j of js) assert.match(j.corpo, /^    timeout-minutes: \d+$/m, `${f}, job ${j.nome}, sem timeout-minutes`);
  }
});

caso('os workflows de PR cancelam a rodada velha do mesmo PR', () => {
  for (const { f, y } of todos.filter(x => /^  pull_request:/m.test(x.y))) {
    assert.match(y, /^concurrency:\n(?:  #.*\n)*  group: \$\{\{ github\.workflow \}\}-\$\{\{ github\.head_ref \|\| github\.ref \}\}\n  cancel-in-progress: true$/m, f);
  }
});

caso('a publicação, a cópia, o vigia e os testes do dia não cancelam', () => {
  for (const f of ['publicar.yml', 'backup.yml', 'vigiar.yml', 'testes-do-dia.yml']) assert.match(de(f), /cancel-in-progress: false/, f);
});

caso('o Verificar roda em todo PR, sem paths', () => {
  assert.match(de('verificar.yml'), /^  pull_request:\n    types: \[opened, synchronize, reopened, edited\]\n/m);
  assert.doesNotMatch(de('verificar.yml'), /^\s+paths(-ignore)?:/m);
});

caso('o Testar o banco e o Conferir só com o que importa', () => {
  const caminhos = y => (y.match(/^    paths:\n((?:      - .*\n)+)/m) || [, ''])[1].split('\n').filter(Boolean).map(l => l.trim().slice(3, -1));
  const banco = caminhos(de('testar-banco.yml'));
  for (const c of ['sql/**', 'testes/banco/**', 'n8n/**']) assert.ok(banco.includes(c), 'o Testar o banco sem ' + c);
  const conferir = caminhos(de('conferir-n8n.yml'));
  for (const c of ['n8n/**', 'sql/**', 'testes/n8n/**', '.github/workflows/**', 'scripts/regras_n8n.mjs']) assert.ok(conferir.includes(c), 'o Conferir sem ' + c);
});

caso('nenhuma rotina mais que de hora em hora, e o motivo no topo', () => {
  for (const { f, y } of todos.filter(x => /^  schedule:/m.test(x.y))) {
    for (const [, cron] of y.matchAll(/- cron: '([^']+)'/g)) {
      const min = cron.split(' ')[0];
      assert.match(min, /^\d+$/, `${f}: o minuto "${min}" roda mais de uma vez por hora`);
    }
    const topo = y.split('\non:\n')[0];
    assert.match(topo, /todo dia|Todo dia|uma vez por dia|Uma vez por dia|Por que essa frequência/, f + ' sem o motivo da frequência no topo');
  }
  // Os horários que o Jean aprovou (DEC-269).
  assert.match(de('vigiar.yml'), /- cron: '17 0,10,12,14,16,18,20,22 \* \* \*'/);
  assert.match(de('no-ar.yml'), /- cron: '40 10-22 \* \* 1-5'\n    - cron: '40 10-15 \* \* 6'/);
});

caso('os testes do dia: na main, só com Merge, e a falha abre a Issue', () => {
  const y = de('testes-do-dia.yml');
  assert.match(y, /refs\/heads\/main/);
  assert.match(y, /- cron: '20 9 \* \* \*'/, 'depois da cópia das 6h (9h UTC)');
  assert.match(y, /issues: write/); assert.doesNotMatch(y, /contents: write/);
  assert.match(y, /grep -cv '\^ml-backup\|\\\[backup\\\]'/, 'a cópia não conta como Merge');
  for (const p of ['node scripts/verificar.mjs', 'node scripts/conferir_n8n.mjs', 'testes/n8n/\\*\\.mjs', 'bash scripts/testar_banco.sh']) assert.match(y, new RegExp(p));
  assert.match(y, /repos\/\$REPO\/issues"? -f title="Testes completos do dia falharam/);
  assert.match(y, /exit 1\n?$/, 'a Action fica vermelha depois de abrir a Issue');
});

console.log(`O Actions econômico: ${n} casos certos.`);
