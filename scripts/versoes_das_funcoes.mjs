#!/usr/bin/env node
// Maria Luísa — versoes_das_funcoes.mjs (DEC-585).
// A função do banco recriada num sql/ novo sai da última versão? O arquivo aplicado nunca é editado, e a função que muda é recriada inteira num
// arquivo novo: se ela sair de uma versão antiga, a correção do meio some, e nenhum teste avisa. Só lê os arquivos; não precisa do banco.
//
// Como rodar (na raiz do marialuisa-sistema):
//   node scripts/versoes_das_funcoes.mjs --base <commit>     os sql/ novos desde o commit (a Action, em todo PR com sql/)
//   node scripts/versoes_das_funcoes.mjs --funcao <nome>     a versão que vale de uma função, e em que arquivos ela já esteve
//   node scripts/versoes_das_funcoes.mjs --pasta <pasta>     grava a versão que vale de cada função, um arquivo por função
//
// O que acusa, em cada função que um sql/ novo recria:
//   1. a linha de uma versão antiga que voltou no lugar da de hoje (a cópia saiu do arquivo errado);
//   2. a mudança inteira de uma versão, que a de hoje ainda tem e a nova não tem mais (a correção sumiu);
//   3. a função que também está num sql/ de número maior que já entrou: no banco de teste valeria a de lá, e em produção, a nova.
// Quando é de propósito, o arquivo novo diz no cabeçalho, uma linha por função:
//   -- Sai de propósito: nome_da_funcao — o motivo.
// E mostra no resumo da Action a diferença de cada função contra a versão de antes.
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path';
import { execFileSync, spawnSync } from 'node:child_process'; import { pathToFileURL } from 'node:url';

// Os tipos dos parâmetros, sem os nomes nem os DEFAULT: é o que separa duas funções do mesmo nome.
export function tipos(args) {
  const partes = []; let n = 0, a = '';
  for (const c of args.replace(/--[^\n]*/g, ' ')) { if (c === '(' || c === '[') n++; if (c === ')' || c === ']') n--; if (c === ',' && n === 0) { partes.push(a); a = ''; } else a += c; }
  partes.push(a);
  const curto = { 'timestamp with time zone': 'timestamptz', int: 'integer', int4: 'integer', int8: 'bigint', bool: 'boolean', 'character varying': 'text' };
  return partes.map(p => p.replace(/\s+/g, ' ').trim().replace(/\s+(DEFAULT\b|=).*$/i, '')).filter(p => p && !/^OUT\s/i.test(p))
    .map(p => { const t = p.replace(/^(INOUT|IN|VARIADIC)\s+/i, '').replace(/^[a-z_][a-z_0-9]*\s+(?=\S)/i, '').toLowerCase(); return curto[t] || t; }).join(', ');
}
// As funções que um arquivo cria ou apaga, na ordem.
export function lerSql(texto) {
  const r = []; const re = /CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+ml\.([a-z_0-9]+)\s*\(|DROP\s+FUNCTION\s+(?:IF\s+EXISTS\s+)?((?:ml\.[a-z_0-9]+\s*(?:\([^)]*\))?\s*,?\s*)+)/gi;
  const limpo = texto.replace(/^[ \t]*--.*$/gm, m => ' '.repeat(m.length)); // o comando citado num comentário não conta
  let m;
  while ((m = re.exec(limpo))) {
    if (m[2]) { for (const d of m[2].matchAll(/ml\.([a-z_0-9]+)\s*(?:\(([^)]*)\))?/gi)) r.push({ nome: d[1].toLowerCase(), tipos: d[2] === undefined ? null : tipos(d[2]), sai: true }); continue; }
    let i = re.lastIndex, n = 1; while (n && i < limpo.length) { if (limpo[i] === '(') n++; if (limpo[i] === ')') n--; i++; }
    const args = texto.slice(re.lastIndex, i - 1);
    const aspas = /\bAS\s+(\$[a-z_0-9]*\$)/i.exec(limpo.slice(i)); if (!aspas) continue;
    const ini = i + aspas.index + aspas[0].length, fim = texto.indexOf(aspas[1], ini);
    if (fim < 0) continue;
    r.push({ nome: m[1].toLowerCase(), tipos: tipos(args), texto: texto.slice(m.index, fim + aspas[1].length) + ';' }); re.lastIndex = fim + aspas[1].length;
  }
  return r;
}
// As linhas que dizem algo: sem o comentário, sem a diferença de espaço, sem o "END IF;" e parecidos.
const linhas = t => t.split('\n').map(l => l.replace(/--.*$/, '').replace(/\s+/g, ' ').trim().replace(/[;,]+$/, '')).filter(l => l.length >= 25);
// A linha que só foi mexida continua lá: metade ou mais das palavras dela numa linha da nova.
const DE_SQL = new Set('ml and or not exists select from where join on is null in as case when then else end set update insert into values id true false now interval coalesce if return perform any'.split(' '));
const palavras = l => new Set((l.toLowerCase().match(/[a-zà-ú_0-9]{2,}/g) || []).filter(x => !DE_SQL.has(x)));
const parecida = (l, outras) => { const p = palavras(l); return outras.some(o => { let n = 0; for (const x of p) if (o.has(x)) n++; return p.size > 0 && n >= p.size * 0.5; }); };
const menos = (a, b) => { const s = new Set(b); return [...new Set(a)].filter(x => !s.has(x)); };

// A história de cada função: as versões, da mais antiga para a de hoje.
export function historia(arquivos) {
  const h = new Map();
  for (const { nome: arq, texto } of arquivos) for (const f of lerSql(texto)) {
    if (f.sai) { for (const k of [...h.keys()]) if (k === `${f.nome}(${f.tipos})` || (f.tipos === null && k.startsWith(f.nome + '('))) h.delete(k); continue; }
    const k = `${f.nome}(${f.tipos})`; if (!h.has(k)) h.set(k, []); h.get(k).push({ arq, texto: f.texto });
  }
  return h;
}
// O que se perdeu entre a versão que vale e a nova.
export function perdas(versoes, nova) {
  if (!versoes.length) return [];
  const hoje = linhas(versoes.at(-1).texto), n = linhas(nova), novas = n.map(palavras), r = [];
  const antigas = menos(n, hoje).map(l => ({ l, v: versoes.slice(0, -1).filter(x => linhas(x.texto).includes(l)).at(-1) })).filter(x => x.v);
  if (antigas.length) r.push({ que: 'voltou', de: antigas[0].v.arq, hoje: versoes.at(-1).arq, linhas: antigas.map(x => x.l) });
  for (let i = 1; i < versoes.length; i++) {
    const trouxe = menos(linhas(versoes[i].texto), linhas(versoes[i - 1].texto)).filter(l => hoje.includes(l));
    if (trouxe.length && trouxe.every(l => !n.includes(l) && !parecida(l, novas))) r.push({ que: 'sumiu', de: versoes[i].arq, linhas: trouxe });
  }
  return r;
}
export function conferir(antes, novos) {
  const achados = []; const mudancas = []; const arqs = [...antes];
  const num = a => Number(path.basename(a).slice(0, 3));
  for (const novo of novos) {
    const h = historia([...arqs].sort((a, b) => (a.nome < b.nome ? -1 : 1)).filter(a => a.nome < novo.nome || antes.includes(a)));
    const deProposito = new Set([...novo.texto.matchAll(/^-- Sai de propósito: ([a-z_0-9]+)(?:\([^)]*\))? [—-] \S.*$/gm)].map(m => m[1]));
    for (const f of lerSql(novo.texto)) {
      if (f.sai) continue;
      const v = h.get(`${f.nome}(${f.tipos})`) || [];
      mudancas.push({ arq: novo.nome, nome: f.nome, tipos: f.tipos, antes: v.at(-1), depois: f.texto });
      if (deProposito.has(f.nome)) continue;
      const depois = antes.filter(a => num(a.nome) > num(novo.nome) && lerSql(a.texto).some(x => !x.sai && x.nome === f.nome && x.tipos === f.tipos));
      if (depois.length) achados.push({ arq: novo.nome, nome: f.nome, que: 'numero', hoje: depois.at(-1).nome });
      for (const p of perdas(v, f.texto)) achados.push({ arq: novo.nome, nome: f.nome, ...p });
    }
    arqs.push(novo);
  }
  return { achados, mudancas };
}
export const explicar = a => `${a.arq}: a ml.${a.nome} ` + ({
  numero: `também está no ${a.hoje}, de número maior, que já entrou. No banco de teste vale a de lá; em produção valeria esta. Use o próximo número livre`,
  voltou: `trouxe de volta o texto do ${a.de}, que a versão de hoje (${a.hoje}) já tinha trocado. Recrie a partir da versão de hoje`,
  sumiu: `perdeu tudo o que o ${a.de} tinha mudado nela. Recrie a partir da versão de hoje`,
})[a.que] + ` (se for de propósito, escreva no cabeçalho "-- Sai de propósito: ${a.nome} — o motivo.")`
  + (a.linhas || []).slice(0, 5).map(l => `\n    ${a.que === 'voltou' ? 'voltou' : 'falta'}: ${l.slice(0, 160)}`).join('');

export function diferenca(antes, depois, pasta) {
  const a = path.join(pasta, 'antes.sql'), d = path.join(pasta, 'depois.sql');
  fs.writeFileSync(a, antes + '\n'); fs.writeFileSync(d, depois + '\n');
  return spawnSync('diff', ['-U2', a, d], { encoding: 'utf8' }).stdout.split('\n').slice(2).join('\n').trimEnd();
}
const PASTA_SQL = path.join(path.dirname(new URL(import.meta.url).pathname), '..', 'sql');
const ler = (dir = PASTA_SQL) => fs.readdirSync(dir).filter(f => /^\d{3}_.*\.sql$/.test(f)).sort().map(nome => ({ nome, texto: fs.readFileSync(path.join(dir, nome), 'utf8') }));

function principal() {
  const arg = n => { const i = process.argv.indexOf(n); return i < 0 ? null : process.argv[i + 1]; };
  const todos = ler();
  if (arg('--funcao')) {
    for (const [k, v] of historia(todos)) if (k.startsWith(arg('--funcao') + '(')) console.log(`-- ml.${k}: vale a do ${v.at(-1).arq}; já esteve em ${v.map(x => x.arq.slice(0, 3)).join(', ')}\n${v.at(-1).texto}\n`);
    return 0;
  }
  if (arg('--pasta')) {
    fs.mkdirSync(arg('--pasta'), { recursive: true }); const por = {};
    for (const [k, v] of historia(todos)) (por[k.split('(')[0]] = por[k.split('(')[0]] || []).push(`-- ml.${k}, do ${v.at(-1).arq}\n${v.at(-1).texto}\n`);
    for (const [n, t] of Object.entries(por)) fs.writeFileSync(path.join(arg('--pasta'), n + '.sql'), t.join('\n'));
    console.log(`${Object.keys(por).length} funções em ${arg('--pasta')}.`); return 0;
  }
  const base = arg('--base');
  if (!base) { console.error('Diga --base <commit>, --funcao <nome> ou --pasta <pasta>.'); return 2; }
  const novos = new Set(execFileSync('git', ['diff', '--no-renames', '--diff-filter=A', '--name-only', base, 'HEAD', '--', 'sql/'], { encoding: 'utf8' }).split('\n').map(f => path.basename(f)));
  const { achados, mudancas } = conferir(todos.filter(a => !novos.has(a.nome)), todos.filter(a => novos.has(a.nome)));
  const pasta = fs.mkdtempSync(path.join(os.tmpdir(), 'funcoes-'));
  let resumo = `## As funções do banco neste PR\n\n${mudancas.length ? '' : 'Nenhuma função recriada.\n'}`;
  for (const m of mudancas) {
    const d = m.antes ? diferenca(m.antes.texto, m.depois, pasta) : '';
    resumo += `<details><summary>ml.${m.nome} (${m.arq}): ${m.antes ? 'antes, no ' + m.antes.arq : 'nova'}</summary>\n\n\`\`\`diff\n${m.antes ? d || 'igual' : m.depois.split('\n').map(l => '+' + l).join('\n')}\n\`\`\`\n\n</details>\n`;
  }
  fs.rmSync(pasta, { recursive: true, force: true });
  if (process.env.GITHUB_STEP_SUMMARY) fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, resumo.slice(0, 900000));
  for (const a of achados) console.log('::error::' + explicar(a).replace(/\n/g, '%0A'));
  console.log(achados.length ? `${achados.length} problema(s).` : `OK: ${mudancas.length} função(ões) recriada(s) ou nova(s), nenhuma correção perdida.`);
  return achados.length ? 1 : 0;
}
if (process.argv[1] && import.meta.url === pathToFileURL(fs.realpathSync(process.argv[1])).href) process.exit(principal());
