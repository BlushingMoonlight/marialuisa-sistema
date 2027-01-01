// Teste: a cópia do n8n no ramo dela, nunca na main, e o PR que passaria por cima do que foi mudado na tela (DEC-656).
// Dois repositórios git de mentira, sem rede. Uso: node testes/n8n/guardar_copia.mjs
import assert from 'node:assert/strict'; import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import { execFileSync, spawnSync } from 'node:child_process';
const SCRIPT = path.resolve('scripts/guardar_copia.mjs');
const T = fs.mkdtempSync(path.join(os.tmpdir(), 'teste-copia-')), casa = path.join(T, 'casa');
const env = { ...process.env, GIT_AUTHOR_NAME: 't', GIT_AUTHOR_EMAIL: 't@exemplo.com', GIT_COMMITTER_NAME: 't', GIT_COMMITTER_EMAIL: 't@exemplo.com' };
const git = (...a) => execFileSync('git', a, { cwd: casa, env, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
const roda = modo => { const r = spawnSync('node', [SCRIPT, modo], { cwd: casa, env, encoding: 'utf8' }); return { ok: r.status === 0, saida: r.stdout + r.stderr }; };
const A = 'n8n/21 - Área - Ação.json', B = 'n8n/22 - Teste - B.json';
const J = (a, z) => JSON.stringify({ a, b: 1, c: 1, d: 1, e: 1, f: 1, g: 1, z }, null, 2) + '\n';
const grava = (arq, t) => fs.writeFileSync(path.join(casa, arq), t);
const main = () => execFileSync('git', ['rev-parse', 'main'], { cwd: path.join(T, 'origem.git'), encoding: 'utf8' }).trim();
// Um PR sobre a main, já juntado como o GitHub junta (HEAD^1 é a base).
const pr = (arq, t) => { git('checkout', '-q', '-B', 'pr', 'main'); grava(arq, t); git('commit', '-qam', 'pr'); git('checkout', '-q', '--detach', 'main'); git('merge', '-q', '--no-ff', '-m', 'junta', 'pr'); const r = roda('conferir'); git('checkout', '-q', 'main'); return r; };
let n = 0; const caso = (nome, f) => { f(); n++; console.log('✓ ' + nome); };
try {
  execFileSync('git', ['init', '-q', '--bare', '-b', 'main', path.join(T, 'origem.git')]);
  execFileSync('git', ['init', '-q', '-b', 'main', casa]);
  git('remote', 'add', 'origin', path.join(T, 'origem.git'));
  fs.mkdirSync(path.join(casa, 'n8n')); fs.mkdirSync(path.join(casa, '.github')); grava('.github/x.yml', 'x\n');
  grava(A, J(1, 1)); grava(B, J(1, 1)); git('add', '-A'); git('commit', '-qm', 'início'); git('push', '-q', 'origin', 'main');
  const inicio = main();
  caso('sem o ramo da cópia, o PR passa', () => assert.ok(pr(A, J(5, 1)).ok));
  caso('a cópia igual cria o ramo, só com n8n/ e a origem, sem mexer na main', () => {
    const r = roda('guardar'); assert.ok(r.ok, r.saida); assert.match(r.saida, /igual à main/);
    git('fetch', '-q', 'origin'); assert.equal(main(), inicio);
    assert.deepEqual(git('ls-tree', '--name-only', 'origin/copia-n8n').split('\n'), ['COPIA.txt', 'n8n']);
    assert.equal(git('status', '--porcelain'), '');
  });
  caso('a segunda cópia igual não grava nada', () => assert.match(roda('guardar').saida, /Nada mudou/));
  caso('o que mudou na tela vai só para o ramo, com o nome no aviso', () => {
    grava(A, J(1, 9)); grava('n8n/23 - Novo.json', '{}\n');
    const r = roda('guardar'); assert.ok(r.ok, r.saida); assert.match(r.saida, /diferente da main em 2 arquivo/); assert.ok(r.saida.includes('Área - Ação'));
    git('checkout', '-q', '--', '.'); git('clean', '-fdq'); assert.equal(main(), inicio);
    git('fetch', '-q', 'origin'); assert.equal(git('rev-list', '--count', 'origin/copia-n8n'), '2');
  });
  caso('o PR que passaria por cima da mudança da tela é recusado', () => { const r = pr(A, J(5, 1)); assert.ok(!r.ok); assert.match(r.saida, /passaria por cima/); });
  caso('o PR que traz a mudança da tela passa, sozinha ou com outra', () => { assert.ok(pr(A, J(1, 9)).ok); const r = pr(A, J(5, 9)); assert.ok(r.ok, r.saida); });
  caso('o PR em outro workflow passa', () => assert.ok(pr(B, J(5, 1)).ok));
  caso('a main andou naquele arquivo depois da cópia: a cópia velha não trava', () => {
    grava(A, J(7, 9)); git('commit', '-qam', 'merge'); git('push', '-q', 'origin', 'main'); assert.ok(pr(A, J(8, 9)).ok);
  });
  caso('sem o GitHub, para com erro e não diz que passou', () => { git('remote', 'set-url', 'origin', path.join(T, 'nada')); assert.ok(!roda('guardar').ok); assert.ok(!roda('conferir').ok); });
  caso('a Action da cópia não grava na main', () => {
    const y = fs.readFileSync('.github/workflows/backup.yml', 'utf8');
    assert.match(y, /guardar_copia\.mjs guardar/); assert.doesNotMatch(y, /git push|git commit/);
  });
} finally { fs.rmSync(T, { recursive: true, force: true }); }
console.log(`A cópia no ramo dela: ${n} casos certos.`);
