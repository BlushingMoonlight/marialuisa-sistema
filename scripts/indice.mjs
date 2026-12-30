// O índice das decisões e das travas vigentes (ADR 0017, item 9; DEC-328): uma linha por DEC e por trava, com o número,
// o título (ou o começo da regra) e onde está. As sessões leem o índice e buscam o trecho (`grep -n '^## DEC-NNN'
// docs/decisoes.md`, ou a linha `| NNN |` do docs/travas.md), nunca o docs/decisoes.md inteiro. A DEC substituída por
// inteiro não entra; a que mudou em parte entra com a marca "mudou em parte" (as regras em decisoes(), abaixo).
// O resultado fica em docs/indice.md, e o verificar.mjs confere que está igual ao gerado.
// Uso: node scripts/indice.mjs --gravar   (grava o docs/indice.md)
//      node scripts/indice.mjs            (só mostra o índice)
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const DECISOES = 'docs/decisoes.md';
export const TRAVAS = 'docs/travas.md';
export const DESTINO = 'docs/indice.md';

// Uma linha de tabela em Markdown não pode ter a barra nem quebra de linha.
const celula = (s) => s.replace(/\|/g, '/').replace(/\s+/g, ' ').trim();

// O começo de um texto longo, cortado numa palavra, até `max` letras.
function comeco(s, max) {
  const t = s.replace(/\*\*/g, '').replace(/\s+/g, ' ').trim();
  if (t.length <= max) return t;
  const corte = t.slice(0, max);
  return corte.slice(0, corte.lastIndexOf(' ')).replace(/[,;:(]$/, '') + ' (…)';
}

// As decisões: o título; onde se aplica (os sql/, os workflows e as travas citados no parágrafo da data); e as marcas de
// mudança. Uma DEC sai do índice quando foi substituída por inteiro: "(substituída pela DEC-NNN)" no título ou
// "**Substituída pela DEC-NNN**" (sem qualificador) antes da data ou no parágrafo dela. Leva a marca "mudou em parte" quando o corpo
// diz que ela (ou um trecho dela) foi substituída, mudada, ajustada ou saiu por uma DEC mais nova, ou quando uma DEC
// mais nova diz que a substitui, muda ou ajusta.
const MUDOU = /(?:substitu[íi]d[ao]s?|mudad[ao]s?|ajustad[ao]s?|sa[íi]u|sa[íi]ram|mudou|mudaram)(?:\s+(?:em parte|inteira|também|depois|só))?\s+(?:pel[ao]s?|por)\s+(?:a\s+)?DEC-(\d+)/gi;
const MUDA = /\b(?:Substitui|Substituem|Muda|Mudam|Ajusta|Ajustam)(?:\s+(?:em parte|também|só))?\s+(?:a|as)\s+(DEC-\d+[^.]*)/g;
const INTEIRA = /\*\*Substitu[íi]d[ao] (?:inteira )?pela DEC-\d+\.?\*\*|Substituída pela DEC-\d+ \(\d{2}\/\d{2}\/\d{4}\):/;

export function decisoes(md) {
  const partes = md.split(/^(?=## DEC-\d+)/m).filter((p) => /^## DEC-\d+/.test(p));
  const lidas = [];
  const mudadaPor = new Map(); // número → as DEC mais novas que a mudam (pela frase da mais nova)
  for (const p of partes) {
    const linhas = p.split('\n');
    const m = linhas[0].match(/^## DEC-(\d+)\s+—\s+(.*)$/);
    if (!m) continue;
    const [, num, titulo] = m;
    const corpo = linhas.slice(1);
    const plano = corpo.join('\n').replace(/\s*\n\s*/g, ' ');
    const n = Number(num);
    for (const x of plano.matchAll(MUDA)) {
      const trecho = x[1].split(/\b(?:e mantém|mantém|fica|ficam)\b/)[0];
      for (const y of trecho.matchAll(/DEC-(\d+)/g)) {
        const alvo = Number(y[1]);
        if (alvo < n) {
          if (!mudadaPor.has(alvo)) mudadaPor.set(alvo, new Set());
          mudadaPor.get(alvo).add(`DEC-${num}`);
        }
      }
    }
    lidas.push({ num, n, titulo, corpo, plano });
  }
  const out = [];
  for (const { num, n, titulo, corpo, plano } of lidas) {
    if (/\(substituída (inteira )?pela DEC-\d+\)/i.test(titulo)) continue;
    const iData = corpo.findIndex((l) => /^\d{2}\/\d{2}\/\d{4}/.test(l));
    const resto = corpo.slice(iData >= 0 ? iData : 0).join('\n');
    const primeiro = (resto.trim().split(/\n\s*\n/)[0] || '').replace(/\s*\n\s*/g, ' ');
    const antes = iData > 0 ? corpo.slice(0, iData).join(' ') : '';
    if (INTEIRA.test(primeiro) || INTEIRA.test(antes)) continue;
    const mud = new Set();
    // As marcas antes do parágrafo da data ("**Mudada pela DEC-NNN**").
    for (const x of antes.matchAll(/DEC-(\d+)/g)) if (Number(x[1]) > n) mud.add(Number(x[1]));
    for (const x of plano.matchAll(MUDOU)) if (Number(x[1]) > n) mud.add(Number(x[1]));
    for (const x of mudadaPor.get(n) || []) mud.add(Number(x.slice(4)));
    const lista = [...mud].sort((a, b) => a - b).map((x) => `DEC-${String(x).padStart(3, '0')}`);
    const marca = lista.length ? ` (mudou em parte: ${lista.join(', ')})` : '';
    const nums = (txt) => [...txt.matchAll(/\d+/g)].map((x) => x[0]).join(', ');
    const onde = new Set();
    for (const x of primeiro.matchAll(/sql\/(\d{3})/g)) onde.add(`sql/${x[1]}`);
    for (const x of primeiro.matchAll(/\btravas? (\d+(?:(?:, | e | a )\d+)*)/g)) onde.add(`trava ${nums(x[1])}`);
    for (const x of primeiro.matchAll(/\bworkflows? (\d{2}(?:(?:, | e | a )\d{2})*)/g)) onde.add(`workflow ${nums(x[1])}`);
    out.push(`| DEC-${num} | ${celula(comeco(titulo, 150))}${marca} | ${celula([...onde].join('; ')) || '—'} |`);
  }
  return out;
}

// As travas: o número, o começo da regra e onde vive (a terceira coluna, até o primeiro parêntese).
export function travas(md) {
  const out = [];
  for (const l of md.split('\n')) {
    const m = l.match(/^\|\s*(\d+)\s*\|(.*)$/);
    if (!m) continue;
    const cel = m[2].replace(/\|\s*$/, '').split(/\s\|\s/);
    if (cel.length < 2) continue;
    let sem = cel[1];
    while (/\([^()]*\)/.test(sem)) sem = sem.replace(/\([^()]*\)/g, '');
    const onde = sem.split(/[;,]/).map((x) => x.trim()).filter(Boolean);
    let regra = cel[0];
    while (/\([^()]*\)/.test(regra)) regra = regra.replace(/\s*\([^()]*\)/g, '');
    out.push(`| ${m[1]} | ${celula(comeco(regra, 160))} | ${celula([...new Set(onde)].join(', '))} |`);
  }
  return out;
}

export function indice(dec, tra) {
  const d = decisoes(dec);
  const t = travas(tra);
  return [
    '# Índice das decisões e das travas',
    '',
    'Gerado pelo `node scripts/indice.mjs --gravar` (ADR 0017, item 9; DEC-328); não edite à mão. O `verificar.mjs` confere',
    'que está igual ao gerado. Uma linha por decisão e por trava vigente: leia aqui, ache o número e busque só o trecho',
    "(`grep -n '^## DEC-NNN' docs/decisoes.md` ou `grep -n '^| NNN |' docs/travas.md`), nunca o `decisoes.md` inteiro.",
    'A decisão substituída por inteiro não entra; a que mudou em parte leva a marca, e a mais nova vence.',
    '',
    `## Decisões (${d.length})`,
    '',
    '| DEC | Título | Onde se aplica |',
    '| --- | --- | --- |',
    ...d,
    '',
    `## Travas (${t.length})`,
    '',
    '| # | Regra (o começo) | Onde vive |',
    '| --- | --- | --- |',
    ...t,
    '',
  ].join('\n');
}

export function gerar(raiz) {
  return indice(fs.readFileSync(path.join(raiz, DECISOES), 'utf8'), fs.readFileSync(path.join(raiz, TRAVAS), 'utf8'));
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const raiz = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
  const txt = gerar(raiz);
  if (process.argv.includes('--gravar')) {
    fs.writeFileSync(path.join(raiz, DESTINO), txt);
    console.log(`${DESTINO} gravado (${txt.length} letras).`);
  } else process.stdout.write(txt);
}
