// Teste: o "antes" da publicação com Merges seguidos (DEC-278). A publicação conta o que mudou desde a última
// publicação verde por push na main, e não só o próprio push: o push cancelado na fila não perde o workflow que saiu, a
// linha nova do n8n/trocar-caminho.txt nem o workflow mudado. Execuções inventadas, sem rede; o caso de ponta a ponta
// roda o passo "Listar" do publicar.yml com um git de verdade num repositório de teste.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/antes_publicacao.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import { execFileSync } from 'node:child_process';
import os from 'node:os'; import path from 'node:path';
import { candidatas, escolherAntes, basesDoMeio } from '../../scripts/antes_da_publicacao.mjs';

let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const sha = c => c.repeat(40);
const ex = (run_number, conclusion, extra = {}) => ({ run_number, event: 'push', status: 'completed', conclusion, head_sha: sha(String(run_number % 10)), ...extra });
const todos = () => true;

caso('a última verde por push, de número menor que o atual', () => {
  const l = [ex(1, 'success'), ex(2, 'success'), ex(3, 'cancelled'), ex(4, 'cancelled'), ex(5, 'failure')];
  assert.deepEqual(escolherAntes(l, 6, sha('5'), todos), { sha: sha('2'), origem: 'verde', execucao: l[1] });
});
caso('a pulada (o commit [backup]), o "Run workflow" e a que ainda roda não contam', () => {
  const l = [ex(1, 'success'), ex(2, 'skipped'), ex(3, 'success', { event: 'workflow_dispatch' }), ex(4, null, { status: 'in_progress' })];
  assert.deepEqual(candidatas(l, 5).map(r => r.run_number), [1]);
});
caso('o "Re-run jobs" acha o mesmo "antes" da primeira vez: as de número maior não contam', () => {
  const l = [ex(1, 'success'), ex(2, 'failure'), ex(3, 'success')];
  assert.equal(escolherAntes(l, 2, sha('1'), todos).sha, sha('1'));
});
caso('sem verde, ou com a verde fora do histórico (push forçado), vale o commit de antes do push', () => {
  assert.deepEqual(escolherAntes([ex(1, 'cancelled')], 2, sha('1'), todos), { sha: sha('1'), origem: 'push_sem_verde', execucao: null });
  const r = escolherAntes([ex(1, 'success')], 2, sha('9'), () => false);
  assert.equal(r.sha, sha('9')); assert.equal(r.origem, 'push_nao_ancestral');
  assert.equal(escolherAntes([], 2, '', todos).sha, '');
});
caso('as bases do meio: as que falharam ou foram canceladas depois da verde e antes da atual', () => {
  const l = [ex(1, 'failure'), ex(2, 'success'), ex(3, 'cancelled'), ex(4, 'skipped'), ex(5, 'failure'), ex(6, 'success', { event: 'workflow_dispatch' }), ex(8, 'failure')];
  assert.deepEqual(basesDoMeio(l, 7, l[1]), [sha('3'), sha('5')]);
  assert.deepEqual(basesDoMeio(l, 7, null), [sha('1'), sha('3'), sha('5')]);
});
caso('o commit inválido da lista não vira "antes"', () => {
  assert.deepEqual(candidatas([ex(1, 'success', { head_sha: 'abc' })], 2), []);
});

// De ponta a ponta: A publicou (verde); B (apagou um workflow, pediu caminho novo e mudou outro) foi cancelada na fila;
// C é a atual. Contando de A, a publicação de C vê o que B fez.
caso('o push cancelado na fila não se perde: o workflow que saiu, o caminho novo e o mudado entram na seguinte', () => {
  const yml = fs.readFileSync('.github/workflows/publicar.yml', 'utf8');
  const i = yml.indexOf('- name: Listar workflows mudados no push'); const j = yml.indexOf('run: |', i);
  const listar = yml.slice(j + 'run: |'.length, yml.indexOf('\n      - ', j + 1)).split('\n').map(l => l.replace(/^ {10}/, '')).join('\n');
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'antes-')); const repo = path.join(dir, 'repo'); fs.mkdirSync(path.join(repo, 'n8n'), { recursive: true });
  const git = (...a) => execFileSync('git', a, { cwd: repo, encoding: 'utf8', env: { ...process.env, GIT_AUTHOR_NAME: 't', GIT_AUTHOR_EMAIL: 't@exemplo.invalid', GIT_COMMITTER_NAME: 't', GIT_COMMITTER_EMAIL: 't@exemplo.invalid' } }).trim();
  const grava = (f, s) => fs.writeFileSync(path.join(repo, f), s);
  git('init', '-q');
  grava('n8n/41 - Teste - Sai.json', '{"name":"41 - Teste - Sai"}\n'); grava('n8n/42 - Teste - Muda.json', '{"name":"42 - Teste - Muda","v":1}\n');
  grava('n8n/trocar-caminho.txt', '# lista\n'); git('add', '-A'); git('commit', '-qm', 'A'); const A = git('rev-parse', 'HEAD');
  fs.rmSync(path.join(repo, 'n8n/41 - Teste - Sai.json')); grava('n8n/42 - Teste - Muda.json', '{"name":"42 - Teste - Muda","v":2}\n');
  grava('n8n/trocar-caminho.txt', '# lista\n42 - Teste - Muda\n'); git('add', '-A'); git('commit', '-qm', 'B'); const B = git('rev-parse', 'HEAD');
  grava('docs.md', 'x\n'); git('add', '-A'); git('commit', '-qm', 'C'); const C = git('rev-parse', 'HEAD');
  const bin = path.join(dir, 'bin'); fs.mkdirSync(bin);
  fs.writeFileSync(path.join(bin, 'node'), '#!/bin/sh\nif [ "$1" = "scripts/antes_da_publicacao.mjs" ]; then printf "%s" "$ANTES_FALSO" > "$2"; printf "%s" "$BASES_FALSO" > "$4"; fi\n', { mode: 0o755 });
  const rodar = (antes, bases = '') => {
    const script = listar.replace(/\$\{\{ github\.event_name \}\}/g, 'push').replace(/\$\{\{ github\.event\.before \}\}/g, B)
      .replace(/\$\{\{ github\.sha \}\}/g, C).replace(/\/tmp\//g, dir + '/');
    execFileSync('bash', ['--noprofile', '--norc', '-eo', 'pipefail', '-c', script], { cwd: repo, env: { PATH: bin + ':' + process.env.PATH, ANTES_FALSO: antes, BASES_FALSO: bases }, encoding: 'utf8' });
    void bases;
    return { alterados: fs.readFileSync(path.join(dir, 'alterados.txt'), 'utf8'), trocar: fs.readFileSync(path.join(dir, 'trocar.txt'), 'utf8'),
      apagados: git('diff', '--no-renames', '--name-only', '--diff-filter=D', fs.readFileSync(path.join(dir, 'antes.txt'), 'utf8'), C, '--', 'n8n/') };
  };
  // Como era (só o próprio push, B..C): nada do que B fez.
  const velho = rodar(B);
  assert.equal(velho.alterados.trim(), ''); assert.equal(velho.trocar.trim(), ''); assert.equal(velho.apagados, '');
  // Agora (da última verde, A..C): o mudado, a linha nova e o que saiu, para o passo 5 arquivar.
  const novo = rodar(A);
  assert.ok(novo.alterados.split('\n').includes('n8n/42 - Teste - Muda.json'), novo.alterados);
  assert.equal(novo.trocar.trim(), '42 - Teste - Muda');
  assert.equal(novo.apagados, 'n8n/41 - Teste - Sai.json');
  // A publicação de B falhou depois de publicar (criou o 43 e pôs um parâmetro no 42); C apaga o 43 e tira o parâmetro.
  // Desde a verde (A) nada disso aparece; com B como base do meio, o 42 entra no --alterados e o 43 sai pelo passo 5.
  grava('n8n/43 - Teste - Novo.json', '{"name":"43 - Teste - Novo"}\n'); grava('n8n/42 - Teste - Muda.json', '{"name":"42 - Teste - Muda","v":2,"x":1}\n');
  git('add', '-A'); git('commit', '-qm', 'B2'); const B2 = git('rev-parse', 'HEAD');
  fs.rmSync(path.join(repo, 'n8n/43 - Teste - Novo.json')); grava('n8n/42 - Teste - Muda.json', '{"name":"42 - Teste - Muda","v":2}\n');
  git('add', '-A'); git('commit', '-qm', 'C2'); const C2 = git('rev-parse', 'HEAD');
  const listar2 = s => listar.replace(/\$\{\{ github\.sha \}\}/g, C2).replace(/\$\{\{ github\.event_name \}\}/g, 'push').replace(/\$\{\{ github\.event\.before \}\}/g, B2).replace(/\/tmp\//g, dir + '/');
  execFileSync('bash', ['--noprofile', '--norc', '-eo', 'pipefail', '-c', listar2()], { cwd: repo, env: { PATH: bin + ':' + process.env.PATH, ANTES_FALSO: B, BASES_FALSO: B2 + '\n' }, encoding: 'utf8' });
  assert.ok(fs.readFileSync(path.join(dir, 'alterados.txt'), 'utf8').split('\n').includes('n8n/42 - Teste - Muda.json'), 'o parâmetro que voltou não entrou');
  assert.equal(git('diff', '--no-renames', '--name-only', '--diff-filter=D', B2, C2, '--', 'n8n/'), 'n8n/43 - Teste - Novo.json');
  const passo5 = yml.slice(yml.indexOf('- name: 5. Arquivar'));
  assert.match(passo5, /for BASE in \$\(cat \/tmp\/antes\.txt\) \$\(cat \/tmp\/bases\.txt\)/, 'o passo 5 arquiva desde cada base');
  fs.rmSync(dir, { recursive: true, force: true });
});
console.log(`O "antes" da publicação: ${n} casos certos.`);
