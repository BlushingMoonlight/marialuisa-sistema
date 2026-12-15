// Teste: as regras do GitHub Actions econômico (ADR 0016, DEC-269, DEC-275) em todas as Actions deste repositório. Todo job tem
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
// Os valores de um campo do cron: *, número, a-b, a,b e */n.
const campo = (c, lo, hi) => {
  const r = new Set();
  for (const p of c.split(',')) {
    const [base, passo] = p.split('/'); const n = passo ? +passo : 1;
    const [a, b] = base === '*' ? [lo, hi] : base.includes('-') ? base.split('-').map(Number) : [+base, passo ? hi : +base];
    for (let i = a; i <= b; i += n) r.add(i);
  }
  return [...r];
};
// Os jobs: as chaves com 2 espaços dentro de "jobs:".
const jobs = y => { const t = y.split('\njobs:\n')[1] || ''; return [...t.matchAll(/^  ([A-Za-z0-9_-]+):[ \t]*(?:#.*)?\n([\s\S]*?)(?=^  [A-Za-z0-9_-]+:[ \t]*(?:#.*)?\n|(?![\s\S]))/gm)].map(m => ({ nome: m[1], corpo: m[2] })); };

caso('todo job tem limite de tempo', () => {
  for (const { f, y } of todos) {
    const js = jobs(y); assert.ok(js.length > 0, f + ' sem job');
    for (const j of js) assert.match(j.corpo, /^    timeout-minutes: \d+$/m, `${f}, job ${j.nome}, sem timeout-minutes`);
  }
});

caso('os workflows de PR cancelam a rodada velha do mesmo PR', () => {
  for (const { f, y } of todos.filter(x => /^  pull_request:/m.test(x.y))) {
    assert.match(y, /^concurrency:\n(?:  #.*\n)*  group: \$\{\{ github\.workflow \}\}-\$\{\{ github\.head_ref \|\| github\.ref \}\}(?:\$\{\{ github\.event\.action == 'edited' && !github\.event\.changes\.base && format\('-edicao-\{0\}', github\.run_id\) \|\| '' \}\})?\n  cancel-in-progress: true$/m, f);
  }
});

caso('a edição do PR não cancela nem cobre o teste: grupo só dela e o job pulado com outro nome (DEC-431)', () => {
  // A edição só do título ou da descrição roda num grupo com o número da rodada (não cancela a do push nem outra
  // edição) e o job dela, pulado, não tem o nome do teste (no PR vale a última conferência de cada nome). A troca de base
  // fica no grupo do PR e roda tudo.
  for (const [f, job] of [['conferir-n8n.yml', 'conferir'], ['regua.yml', 'regua'], ['testar-banco.yml', 'testar']]) {
    const y = de(f);
    assert.match(y, /^  group: .*github\.event\.action == 'edited' && !github\.event\.changes\.base && format\('-edicao-\{0\}', github\.run_id\)/m, f);
    assert.ok(y.includes(`  ${job}:\n`) && y.includes(`    name: \${{ github.event.action == 'edited' && !github.event.changes.base && '${job} (edição do PR)' || '${job}' }}\n`), f + ' sem o nome da edição');
    assert.match(y, /github\.event\.action != 'edited' \|\| github\.event\.changes\.base != null/, f + ' pulou a troca de base');
  }
  // O Verificar não tem job pulado: a edição confere o mesmo commit com o título novo, e cancelar a rodada do push é o certo.
  assert.match(de('verificar.yml'), /^  group: \$\{\{ github\.workflow \}\}-\$\{\{ github\.head_ref \|\| github\.ref \}\}\n/m);
});

caso('a publicação, a cópia, o vigia e os testes do dia não cancelam', () => {
  for (const f of ['publicar.yml', 'backup.yml', 'vigiar.yml', 'testes-do-dia.yml']) assert.match(de(f), /^concurrency:\n(?:  #.*\n)*  group: .*\n  cancel-in-progress: false$/m, f);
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
    // Cada hora (dia da semana × hora) com no máximo uma rodada, somando todas as linhas de cron do workflow.
    const vezes = new Map();
    for (const [, cron] of y.matchAll(/- cron: '([^']+)'/g)) {
      const [mi, ho, dm, me, ds] = cron.split(' ');
      assert.ok(dm === '*' && me === '*', `${f}: o cron "${cron}" usa dia do mês ou mês, que o teste não conta`);
      for (const d of campo(ds, 0, 6)) for (const h of campo(ho, 0, 23)) {
        const k = d + '-' + h; vezes.set(k, (vezes.get(k) || 0) + campo(mi, 0, 59).length);
      }
    }
    // A exceção do ADR 0016 (item 6), decidida pelo orquestrador (DEC-275): o "no ar" de meia em meia hora.
    const maximo = f === 'no-ar.yml' ? 2 : 1;
    for (const [k, v] of vezes) assert.ok(v <= maximo, `${f}: ${v} rodadas na mesma hora (${k})`);
    const topo = y.split('\non:\n')[0];
    assert.match(topo, /Por que essa frequência/, f + ' sem o motivo da frequência no topo');
  }
  // Os horários da DEC-275 (a frequência decidida pelo orquestrador; mudam aqui e nas Actions, por PR).
  assert.match(de('vigiar.yml'), /- cron: '17 \* \* \* \*'/);
  assert.match(de('no-ar.yml'), /- cron: '10,40 10-23 \* \* \*'\n  workflow_dispatch:/);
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

caso('numa pilha, o pesado só no topo: base na main, fora de rascunho, e o edited só com a base nova (ADR 0016, item 13)', () => {
  for (const f of ['testar-banco.yml', 'conferir-n8n.yml', 'regua.yml']) {
    const y = de(f);
    assert.match(y, /^    types: \[opened, synchronize, reopened, ready_for_review, edited\]$/m, f + ' sem os tipos');
    // A edição sem base nova não cancela o teste do mesmo commit (grupo só dela, DEC-431), e o Run workflow roda sempre.
    assert.match(y, /group: \$\{\{ github\.workflow \}\}-\$\{\{ github\.head_ref \|\| github\.ref \}\}\$\{\{ github\.event\.action == 'edited' && !github\.event\.changes\.base && format\('-edicao-\{0\}', github\.run_id\) \|\| '' \}\}/, f + ': a edição cancelaria o teste');
    for (const j of jobs(y)) {
      assert.match(j.corpo, /github\.event_name != 'pull_request'/, `${f}, job ${j.nome}, o Run workflow deixaria de rodar`);
      assert.match(j.corpo, /github\.event\.pull_request\.base\.ref == 'main'/, `${f}, job ${j.nome}, sem a base na main`);
      assert.match(j.corpo, /github\.event\.pull_request\.draft == false/, `${f}, job ${j.nome}, roda em rascunho`);
      assert.match(j.corpo, /github\.event\.action != 'edited' \|\| github\.event\.changes\.base != null/, `${f}, job ${j.nome}, roda em todo edited`);
    }
  }
  // A leve continua em todo PR, também no rascunho.
  assert.doesNotMatch(de('verificar.yml'), /pull_request\.draft/);
});

caso('a régua roda em todo PR, sem paths, só ela (DEC-299, trava 88)', () => {
  const y = de('regua.yml');
  assert.doesNotMatch(y, /^\s+paths(-ignore)?:/m);
  assert.match(y, /SO_REGUA: '1'/);
  assert.match(y, /run: bash scripts\/testar_banco\.sh/);
});

caso('todo teste de testes/n8n roda no Conferir de cada PR', () => {
  const y = de('conferir-n8n.yml');
  for (const f of fs.readdirSync('testes/n8n').filter(f => f.endsWith('.mjs'))) assert.ok(y.includes('testes/n8n/' + f), 'o Conferir não roda ' + f);
});

console.log(`O Actions econômico: ${n} casos certos.`);
