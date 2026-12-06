#!/usr/bin/env node
// Maria Luísa — rodada.mjs (DEC-299, trava 88).
// Classifica o risco de um PR da rodada diária pela lista scripts/rodada.json (e pelo scripts/travados.json): o que
// está fora das pastas permitidas, o que a rodada nunca toca e o risco (baixo ou alto; na dúvida, alto). O
// verificar.mjs (seção 11) usa a mesma função em todo PR da rodada, e a rodada roda este script antes de abrir o PR e
// antes do Merge. Só lê o repositório; não fala com o GitHub nem com o banco.
//
// Como rodar (na raiz do marialuisa-sistema):
//   node scripts/rodada.mjs <base>          compara <base>...HEAD e imprime o JSON { risco, fora, nunca, motivos }
//   node scripts/rodada.mjs --conferir      confere a lista (os caminhos existem, nada é permitido e proibido ao mesmo tempo)
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const RAIZ = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const ler = (f) => JSON.parse(fs.readFileSync(path.join(RAIZ, f), 'utf8'));
const casa = (arquivo, c) => (c.endsWith('/') ? arquivo.startsWith(c) : arquivo === c);

export function lista() {
  const r = ler('scripts/rodada.json');
  const travados = ler('scripts/travados.json').caminhos || [];
  return { ...r, nunca: [...r.nunca, ...travados], regex: r.texto_alto.map((t) => new RegExp(t, 'iu')) };
}

// arquivos: os caminhos mudados; acrescentado(arquivo): as linhas acrescentadas no arquivo (texto).
export function classificar(arquivos, acrescentado, L = lista()) {
  const nunca = arquivos.filter((a) => L.nunca.some((c) => casa(a, c)));
  const fora = arquivos.filter((a) => !nunca.includes(a) && !L.permitidos.some((c) => casa(a, c)));
  const motivos = [];
  for (const a of arquivos) {
    if (nunca.includes(a) || fora.includes(a)) continue;
    if (!L.baixo.some((c) => casa(a, c))) { motivos.push(`${a}: fora da lista do baixo risco`); continue; }
    const txt = acrescentado(a) || '';
    const r = L.regex.find((re) => re.test(txt));
    if (r) motivos.push(`${a}: uma linha nova casa com ${r.source}`);
  }
  if (!arquivos.length) motivos.push('o PR não muda nenhum arquivo');
  const risco = nunca.length || fora.length ? 'proibido' : motivos.length ? 'alto' : 'baixo';
  return { risco, nunca, fora, motivos };
}

export function mudancas(base, raiz = RAIZ) {
  const git = (...a) => execFileSync('git', a, { cwd: raiz, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
  const arquivos = git('diff', '--name-only', '--no-renames', `${base}...HEAD`).split('\n').filter(Boolean);
  const acrescentado = (a) => git('diff', '--no-renames', '-U0', `${base}...HEAD`, '--', a)
    .split('\n').filter((l) => l.startsWith('+') && !l.startsWith('+++')).map((l) => l.slice(1)).join('\n');
  return { arquivos, acrescentado };
}

function conferir() {
  const L = lista();
  const erros = [];
  for (const c of [...L.permitidos, ...L.baixo]) if (!fs.existsSync(path.join(RAIZ, c))) erros.push(`o caminho não existe: ${c}`);
  for (const c of L.baixo) if (!L.permitidos.some((p) => casa(c, p) || (c.endsWith('/') && p.endsWith('/') && c.startsWith(p)))) erros.push(`o baixo fora dos permitidos: ${c}`);
  for (const c of [...L.permitidos, ...L.baixo]) {
    const alvo = c.endsWith('/') ? null : c;
    if (alvo && L.nunca.some((n) => casa(alvo, n))) erros.push(`permitido e proibido ao mesmo tempo: ${c}`);
    if (!alvo && L.nunca.some((n) => n === c)) erros.push(`permitido e proibido ao mesmo tempo: ${c}`);
  }
  if (!(Number.isInteger(L.merges_por_dia) && L.merges_por_dia >= 1 && L.merges_por_dia <= 3)) erros.push('merges_por_dia fora de 1 a 3 (trava 88)');
  if (L.ramo !== 'rodada/') erros.push('o ramo da rodada é "rodada/"');
  return erros;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const arg = process.argv[2] || '';
  if (arg === '--conferir') {
    const erros = conferir();
    if (erros.length) { console.error(erros.map((e) => `- ${e}`).join('\n')); process.exit(1); }
    console.log('OK a lista da rodada confere.');
  } else if (/^[0-9a-zA-Z_./-]+$/.test(arg)) {
    const { arquivos, acrescentado } = mudancas(arg);
    console.log(JSON.stringify(classificar(arquivos, acrescentado), null, 2));
  } else {
    console.error('Uso: node scripts/rodada.mjs <base> | --conferir');
    process.exit(2);
  }
}
export { conferir };
