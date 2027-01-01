// A cópia diária do n8n fica no ramo "copia-n8n", nunca na main (DEC-656), que só muda por PR.
// O ramo tem só a pasta n8n/ como está no n8n e o arquivo COPIA.txt, com o commit da main de onde a cópia partiu. O que
// difere daquele commit foi mudado na tela do n8n, e só entra na main por PR.
//   node scripts/guardar_copia.mjs guardar   depois do backup_n8n.mjs: grava a pasta n8n/ no ramo (Action "Cópia diária do n8n")
//   node scripts/guardar_copia.mjs conferir  no PR: recusa o que passaria por cima de uma mudança feita na tela do n8n
// Teste: testes/n8n/guardar_copia.mjs
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import { execFileSync, spawnSync } from 'node:child_process';
const RAMO = 'copia-n8n', VEIO_DE = 'COPIA.txt';
const git = (args, extra = {}) => execFileSync('git', ['-c', 'core.quotePath=false', ...args], { encoding: 'utf8', maxBuffer: 256 * 1024 * 1024, stdio: ['pipe', 'pipe', 'inherit'], ...extra }).trim();
const lista = (de, para) => git(['diff', '--no-renames', '--name-only', '-z', de, para, '--', 'n8n/']).split('\0').filter(Boolean);
// O texto de um arquivo num commit; vazio quando ele não existe lá.
const texto = (ref, arq) => { const r = spawnSync('git', ['show', `${ref}:${arq}`], { encoding: 'utf8', maxBuffer: 256 * 1024 * 1024 }); return r.status === 0 ? r.stdout : ''; };
// Traz o ramo da cópia. Devolve o commit, ou vazio se ele ainda não existe; sem resposta do GitHub, para com erro.
function buscar() {
  const r = spawnSync('git', ['ls-remote', '--exit-code', 'origin', `refs/heads/${RAMO}`], { encoding: 'utf8' });
  if (r.status === 2) return '';
  if (r.status !== 0) throw new Error(`não consegui procurar o ramo ${RAMO}: ${r.stderr}`);
  git(['fetch', '-q', '--no-tags', 'origin', `refs/heads/${RAMO}`]);
  return git(['rev-parse', 'FETCH_HEAD']);
}

function guardar() {
  const base = git(['rev-parse', 'HEAD']), antes = buscar();
  const pasta = fs.mkdtempSync(path.join(os.tmpdir(), 'copia-'));
  const env = { ...process.env, GIT_INDEX_FILE: path.join(pasta, 'indice') };   // índice à parte: o da main não muda
  git(['read-tree', '--empty'], { env });
  git(['add', '-A', '--', 'n8n'], { env });
  const marca = git(['hash-object', '-w', '--stdin'], { input: base + '\n' });
  git(['update-index', '--add', '--cacheinfo', `100644,${marca},${VEIO_DE}`], { env });
  const arvore = git(['write-tree'], { env });
  fs.rmSync(pasta, { recursive: true, force: true });
  if (antes && git(['rev-parse', `${antes}^{tree}`]) === arvore) console.log('Nada mudou no n8n nem na main desde a última cópia.');
  else {
    const hora = new Date().toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo', dateStyle: 'short', timeStyle: 'short' });
    const novo = git(['commit-tree', arvore, ...(antes ? ['-p', antes] : []), '-m', `[backup] cópia do n8n ${hora}`]);
    git(['push', '-q', 'origin', `${novo}:refs/heads/${RAMO}`]);
    console.log(`Cópia guardada no ramo ${RAMO}.`);
  }
  const mudou = lista(base, arvore);
  if (mudou.length) console.log(`::warning title=Cópia::O n8n está diferente da main em ${mudou.length} arquivo(s): ${mudou.join(', ')}. Alguém mudou pela tela: traga do ramo ${RAMO} por PR, ou desfaça no n8n.`);
  else console.log('O n8n está igual à main.');
}

// O PR (HEAD é a junção com a base, HEAD^1 é a base) mexe num workflow que tinha sido mudado na tela do n8n? Só passa se já
// traz aquela mudança: juntar os três textos não pode mudar o arquivo do PR. Se a main já andou naquele arquivo depois
// da cópia, a cópia é velha para ele e não conta.
function conferir() {
  const copia = buscar();
  if (!copia) { console.log(`O ramo ${RAMO} ainda não existe: nada a conferir.`); return; }
  const base = texto(copia, VEIO_DE).trim();
  if (!/^[0-9a-f]{40}$/.test(base) || spawnSync('git', ['cat-file', '-e', `${base}^{commit}`]).status !== 0) {
    console.log('::warning title=Cópia::Não achei o commit de onde a última cópia partiu. Peça uma cópia nova antes de mexer num workflow.'); return;
  }
  const daTela = new Set(lista(base, copia)), ruins = [];
  for (const arq of lista('HEAD^1', 'HEAD').filter(a => daTela.has(a))) {
    const b = texto(base, arq), c = texto(copia, arq), p = texto('HEAD', arq);
    if (texto('HEAD^1', arq) !== b || p === c) continue;
    const pasta = fs.mkdtempSync(path.join(os.tmpdir(), 'junta-'));
    const [fp, fb, fc] = [['pr', p], ['base', b], ['copia', c]].map(([n, t]) => { const f = path.join(pasta, n); fs.writeFileSync(f, t); return f; });
    const r = spawnSync('git', ['merge-file', '-p', fp, fb, fc], { encoding: 'utf8', maxBuffer: 256 * 1024 * 1024 });
    fs.rmSync(pasta, { recursive: true, force: true });
    if (r.status !== 0 || r.stdout !== p) ruins.push(arq);
  }
  if (!ruins.length) { console.log('Nenhuma mudança feita na tela do n8n se perde com este PR.'); return; }
  for (const arq of ruins) console.log(`::error title=Cópia::${arq} foi mudado na tela do n8n, e este PR passaria por cima. Traga a mudança do ramo ${RAMO} para o PR, ou desfaça no n8n e peça uma cópia nova.`);
  process.exitCode = 1;
}

const fazer = { guardar, conferir }[process.argv[2]];
if (!fazer) { console.log('Uso: node scripts/guardar_copia.mjs guardar | conferir'); process.exit(2); }
fazer();
