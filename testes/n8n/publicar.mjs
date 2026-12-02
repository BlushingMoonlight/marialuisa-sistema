// Teste: a publicação dos manuais (DEC-138). No "Run workflow" sem "todos", não há o commit de antes, e a lista dos
// manuais mudados fica vazia: os manuais vão todos, para o que mudou não ficar para trás. No push com o commit de
// antes, só os mudados. Simula o passo "Listar" e o passo 4 do publicar.yml com o bash de verdade.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/publicar.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import { execFileSync } from 'node:child_process';
import os from 'node:os'; import path from 'node:path';
const yml = fs.readFileSync('.github/workflows/publicar.yml', 'utf8');
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
// O bloco "run" de um passo, pelo nome.
const bloco = nome => {
  const i = yml.indexOf('- name: ' + nome); assert.ok(i >= 0, 'sem o passo ' + nome);
  const j = yml.indexOf('run: |', i); const fim = yml.indexOf('\n      - ', j + 1);
  return yml.slice(j + 'run: |'.length, fim < 0 ? undefined : fim).split('\n').map(l => l.replace(/^ {10}/, '')).join('\n');
};
const listar = bloco('Listar workflows mudados no push');
const passo4 = bloco('4. Publicar os manuais mudados (o 03)');
// Roda os dois blocos num diretório à parte, com o git e o node trocados por eco, e devolve o que o passo 4 chamaria.
function rodar(antes, todos) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'publicar-'));
  const bin = path.join(dir, 'bin'); fs.mkdirSync(bin);
  fs.writeFileSync(path.join(bin, 'git'), '#!/bin/sh\nexit 0\n', { mode: 0o755 });
  fs.writeFileSync(path.join(bin, 'node'), '#!/bin/sh\necho "node $*" >> ' + path.join(dir, 'chamou.txt') + '\n', { mode: 0o755 });
  const script = (listar + '\n' + passo4).replace(/\$\{\{ github\.event\.before \}\}/g, antes).replace(/\$\{\{ github\.sha \}\}/g, 'b'.repeat(40)).replace(/\/tmp\//g, dir + '/');
  execFileSync('bash', ['-c', script], { env: { PATH: bin + ':/usr/bin:/bin', PUBLICAR_TODOS: todos ? 'true' : 'false' }, stdio: 'pipe' });
  return fs.readFileSync(path.join(dir, 'chamou.txt'), 'utf8');
}
caso('no "Run workflow" sem "todos" (sem o commit de antes), os manuais vão todos', () => {
  assert.match(rodar('', false), /publicar_manuais\.mjs --todos/);
});
caso('no push com o commit de antes, só a lista dos mudados', () => {
  assert.match(rodar('a'.repeat(40), false), /publicar_manuais\.mjs --lista /);
});
caso('com "todos" marcado, todos', () => {
  assert.match(rodar('a'.repeat(40), true), /publicar_manuais\.mjs --todos/);
});
console.log(`A publicação dos manuais: ${n} casos certos.`);
