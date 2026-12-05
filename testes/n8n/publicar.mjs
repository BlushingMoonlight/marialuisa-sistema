// Teste: a publicação dos manuais (DEC-138). Os manuais vão todos, em toda publicação: no "Run workflow" sem
// "todos" (sem o commit de antes), no push com o commit de antes, sem ele no clone ou só de zeros. Sem o commit de
// antes, a publicação avisa o que não roda. Simula o passo "Listar" e o passo 4 do publicar.yml com o bash como o
// GitHub roda (bash --noprofile --norc -eo pipefail).
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/publicar.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import { execFileSync } from 'node:child_process';
import os from 'node:os'; import path from 'node:path';
const yml = fs.readFileSync('.github/workflows/publicar.yml', 'utf8');
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
// O bloco "run" de um passo, pelo nome.
const bloco = nome => {
  const i = yml.indexOf('- name: ' + nome); assert.ok(i >= 0, 'sem o passo ' + nome);
  const j = yml.indexOf('run:', i);
  // "run: comando" numa linha só, ou "run: |" com o bloco nas linhas de baixo.
  if (!yml.slice(j).startsWith('run: |')) return yml.slice(j + 'run:'.length, yml.indexOf('\n', j)).trim();
  const fim = yml.indexOf('\n      - ', j + 1);
  return yml.slice(j + 'run: |'.length, fim < 0 ? undefined : fim).split('\n').map(l => l.replace(/^ {10}/, '')).join('\n');
};
const listar = bloco('Listar workflows mudados no push');
const passo4 = bloco('4. Publicar os manuais (o 03)');
// Roda os dois blocos num diretório à parte, com o git e o node trocados por eco, e devolve o que o passo 4 chamaria.
// O "antes" vem do scripts/antes_da_publicacao.mjs (DEC-278); aqui, o node falso grava o antes dado no arquivo.
function rodar(antes, todos, temCommit = true, evento = antes ? 'push' : 'workflow_dispatch') {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'publicar-'));
  const bin = path.join(dir, 'bin'); fs.mkdirSync(bin);
  // O git falso: o cat-file diz se o commit de antes está no clone; o resto não faz nada.
  fs.writeFileSync(path.join(bin, 'git'), '#!/bin/sh\nif [ "$1" = "cat-file" ]; then exit ' + (temCommit ? 0 : 1) + '; fi\nexit 0\n', { mode: 0o755 });
  fs.writeFileSync(path.join(bin, 'node'), '#!/bin/sh\necho "node $*" >> ' + path.join(dir, 'chamou.txt') + '\n'
    + 'if [ "$1" = "scripts/antes_da_publicacao.mjs" ]; then printf "%s" "$ANTES_FALSO" > "$2"; fi\n', { mode: 0o755 });
  const script = (listar + '\n' + passo4).replace(/\$\{\{ github\.event\.before \}\}/g, antes).replace(/\$\{\{ github\.event_name \}\}/g, evento).replace(/\$\{\{ github\.sha \}\}/g, 'b'.repeat(40)).replace(/\/tmp\//g, dir + '/');
  const saida = execFileSync('bash', ['--noprofile', '--norc', '-eo', 'pipefail', '-c', script], { env: { PATH: bin + ':/usr/bin:/bin', PUBLICAR_TODOS: todos ? 'true' : 'false', ANTES_FALSO: antes }, encoding: 'utf8' });
  return fs.readFileSync(path.join(dir, 'chamou.txt'), 'utf8') + saida;
}
caso('no "Run workflow" sem "todos" (sem o commit de antes), os manuais vão todos, e ela avisa o que não roda', () => {
  const r = rodar('', false);
  assert.match(r, /publicar_manuais\.mjs --todos/); assert.match(r, /::warning title=Publicar::sem o commit de antes/);
});
caso('no push com o commit de antes, os manuais vão todos, sem aviso', () => {
  const r = rodar('a'.repeat(40), false);
  assert.match(r, /publicar_manuais\.mjs --todos/); assert.doesNotMatch(r, /::warning/);
});
caso('no push com o commit de antes fora do clone, ou só de zeros, os manuais vão todos, com o aviso', () => {
  assert.match(rodar('a'.repeat(40), false, false), /--todos[\s\S]*::warning|::warning[\s\S]*--todos/);
  assert.match(rodar('0'.repeat(40), false), /::warning/);
});
caso('no push, o "antes" vem da última publicação verde (DEC-278); no "Run workflow", o script nem roda', () => {
  assert.match(rodar('a'.repeat(40), false), /node scripts\/antes_da_publicacao\.mjs \S+antes\.txt a{40}/);
  assert.doesNotMatch(rodar('', false), /antes_da_publicacao/);
  // O passo 5 arquiva a partir do mesmo "antes", e a Action pode ler a lista das publicações.
  assert.match(yml, /for BASE in \$\(cat \/tmp\/antes\.txt\) \$\(cat \/tmp\/bases\.txt\); do\n\s+node scripts\/despublicar_n8n\.mjs "\$BASE"/);
  assert.doesNotMatch(yml, /despublicar_n8n\.mjs "\$\{\{ github\.event\.before \}\}"/);
  assert.match(yml, /permissions:\n  contents: read\n  actions: read\n  id-token: write/);
});
caso('com "todos" marcado, todos', () => {
  assert.match(rodar('a'.repeat(40), true), /publicar_manuais\.mjs --todos/);
});
caso('os conjuntos de teste dos papéis vão junto, como testes_<papel> (DEC-244)', () => {
  assert.match(yml, /paths: \[[^\]]*'testes\/papeis\/\*\*'/);
  const js = fs.readFileSync('scripts/publicar_manuais.mjs', 'utf8');
  assert.match(js, /readdirSync\('testes\/papeis'\)/);
  assert.match(js, /'testes_' \+ path\.basename\(f, '\.json'\)/);
  for (const f of fs.readdirSync('testes/papeis').filter(f => f.endsWith('.json'))) assert.match(f, /^[a-z_]+\.json$/);
});
console.log(`A publicação dos manuais: ${n} casos certos.`);
