#!/usr/bin/env node
// Maria Luísa — verificar.mjs (DEC-016).
// Confere os documentos do repositório em todo PR. Sai com código 1 se achar um erro.
// Não precisa de nada instalado além do Node 18 ou mais.
//
// Como rodar (na raiz do marialuisa-sistema):
//   node scripts/verificar.mjs
//
// O que confere:
//   1. Markdown: todo arquivo começa com um título "# " (menos o CLAUDE.md, que começa com o bloco do saas-standards,
//      e o modelo de PR); os blocos de código (```) fecham; os links internos apontam para arquivos que existem;
//   2. o CLAUDE.md começa com o bloco v6 do saas-standards, variante privada;
//   3. as decisões (docs/decisoes.md): DEC-001 em diante, sem repetir nem pular, da mais nova para a mais antiga, e o
//      "Próximo número livre" certo; toda DEC citada nos documentos existe;
//   4. as questões (docs/questoes-abertas.md): sem repetir, cada uma com "Sugestão", o "Próximo número livre" acima
//      da maior; toda Q citada nos documentos está em aberto;
//   5. nenhum segredo (chaves, tokens) e nenhum número de celular nos arquivos de texto;
//   6. nenhum visual nos documentos de docs/fluxo/ (cartão, modal, carrossel, ícone, gaveta, botão flutuante);
//   7. nada da prospecção do RXSync (DEC-014): nenhum nome de tabela, instância ou workflow dela;
//   8. os manuais (manuais/*.md, a partir da Fase 2, DEC-006 e DEC-007): nenhum emoji, nenhuma frase que se diga
//      humana ou mande negar ser IA, e uma seção com "pessoa ou robô" que traga a resposta fixa ("assistente do Jean").

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const RAIZ = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const ESTE = path.relative(RAIZ, fileURLToPath(import.meta.url));
const erros = [];
const erro = (arq, msg) => erros.push(`${arq}: ${msg}`);

// ---------- Os arquivos ----------
const IGNORAR = new Set(['.git', 'node_modules']);
function listar(dir) {
  const saida = [];
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    if (IGNORAR.has(e.name)) continue;
    const p = path.join(dir, e.name);
    if (e.isDirectory()) saida.push(...listar(p));
    else saida.push(path.relative(RAIZ, p));
  }
  return saida;
}
const TEXTO = /\.(md|mjs|js|json|ya?ml|sql|txt)$|^\.gitignore$/;
const todos = listar(RAIZ).filter((a) => TEXTO.test(path.basename(a)) || TEXTO.test(a));
const markdown = todos.filter((a) => a.endsWith('.md'));
const ler = (a) => fs.readFileSync(path.join(RAIZ, a), 'utf8');

// Texto fora dos blocos de código (para os links e as citações)
const semCodigo = (t) => t.replace(/```[\s\S]*?```/g, '').replace(/`[^`\n]*`/g, '');

// ---------- 1. Markdown ----------
const SEM_TITULO = new Set(['CLAUDE.md', '.github/pull_request_template.md']);
for (const a of markdown) {
  const t = ler(a);
  if (!SEM_TITULO.has(a)) {
    const primeira = t.split('\n').find((l) => l.trim() !== '');
    if (!primeira || !primeira.startsWith('# ')) erro(a, 'não começa com um título "# "');
  }
  const cercas = t.split('\n').filter((l) => /^\s*```/.test(l)).length;
  if (cercas % 2 !== 0) erro(a, 'um bloco de código (```) não fecha');

  const links = [...semCodigo(t).matchAll(/\]\(([^)\s]+)(?:\s+"[^"]*")?\)/g)].map((m) => m[1]);
  for (const l of links) {
    if (/^(https?:|mailto:|#)/.test(l)) continue;
    const alvo = decodeURIComponent(l.split('#')[0]);
    if (!alvo) continue;
    const abs = path.resolve(path.dirname(path.join(RAIZ, a)), alvo);
    if (!fs.existsSync(abs)) erro(a, `link quebrado: ${l}`);
  }
}

// ---------- 2. O bloco do saas-standards ----------
if (fs.existsSync(path.join(RAIZ, 'CLAUDE.md'))) {
  const c = ler('CLAUDE.md');
  if (!c.startsWith('<!-- bloco-saas-standards v6 — início')) erro('CLAUDE.md', 'não começa com o bloco v6 do saas-standards');
  if (!c.includes('<!-- bloco-saas-standards v6 — fim -->')) erro('CLAUDE.md', 'o bloco v6 não tem a marca do fim');
  if (!c.includes('**Recurso compartilhado: pare e pergunte.** A VPS é única')) {
    erro('CLAUDE.md', 'o bloco não é o da variante privada');
  }
} else erro('CLAUDE.md', 'não existe');

// ---------- 3. As decisões ----------
const DEC = 'docs/decisoes.md';
const decs = new Set();
if (fs.existsSync(path.join(RAIZ, DEC))) {
  const t = ler(DEC);
  const nums = [...t.matchAll(/^## DEC-(\d{3}) — /gm)].map((m) => Number(m[1]));
  nums.forEach((n) => decs.add(n));
  if (nums.length === 0) erro(DEC, 'nenhuma decisão');
  if (decs.size !== nums.length) erro(DEC, 'há número de decisão repetido');
  nums.forEach((n, i) => {
    if (i > 0 && n !== nums[i - 1] - 1) erro(DEC, `fora de ordem ou pulando número perto da DEC-${String(n).padStart(3, '0')}`);
  });
  if (nums.length && nums[nums.length - 1] !== 1) erro(DEC, 'a mais antiga não é a DEC-001');
  const prox = t.match(/Próximo número livre: \*\*DEC-(\d{3})\*\*/);
  const max = Math.max(0, ...nums);
  if (!prox) erro(DEC, 'falta a linha "Próximo número livre: **DEC-NNN**"');
  else if (Number(prox[1]) !== max + 1) erro(DEC, `o próximo número livre deveria ser DEC-${String(max + 1).padStart(3, '0')}`);
} else erro(DEC, 'não existe');

// ---------- 4. As questões ----------
const QA = 'docs/questoes-abertas.md';
const qs = new Set();
if (fs.existsSync(path.join(RAIZ, QA))) {
  const t = ler(QA);
  const blocos = t.split(/^### /m).slice(1);
  for (const b of blocos) {
    const m = b.match(/^Q-(\d{3}) — /);
    if (!m) continue;
    const n = Number(m[1]);
    if (qs.has(n)) erro(QA, `Q-${m[1]} repetida`);
    qs.add(n);
    if (!b.includes('**Sugestão')) erro(QA, `Q-${m[1]} sem "Sugestão"`);
  }
  const prox = t.match(/Próximo número livre: \*\*Q-(\d{3})\*\*/);
  const max = Math.max(0, ...qs);
  if (!prox) erro(QA, 'falta a linha "Próximo número livre: **Q-NNN**"');
  else if (Number(prox[1]) <= max) erro(QA, `o próximo número livre deveria passar de Q-${String(max).padStart(3, '0')}`);
} else erro(QA, 'não existe');

// Citações: toda DEC citada existe; toda Q citada está em aberto (respondida, vira DEC e a citação muda junto)
for (const a of markdown) {
  const t = semCodigo(ler(a)).replace(/^Próximo número livre:.*$/gm, '');
  for (const m of t.matchAll(/\bDEC-(\d{3})\b/g)) {
    if (!decs.has(Number(m[1]))) erro(a, `cita a DEC-${m[1]}, que não existe em ${DEC}`);
  }
  for (const m of t.matchAll(/\bQ-(\d{3})\b/g)) {
    if (!qs.has(Number(m[1]))) erro(a, `cita a Q-${m[1]}, que não está em ${QA}`);
  }
}

// ---------- 5. Segredos e telefones ----------
const SEGREDOS = [
  [/sk-ant-[A-Za-z0-9_-]{10,}/, 'chave da API do Claude'],
  [/\bgh[pousr]_[A-Za-z0-9]{20,}/, 'token do GitHub'],
  [/github_pat_[A-Za-z0-9_]{20,}/, 'token do GitHub'],
  [/\bre_[A-Za-z0-9]{8,}_[A-Za-z0-9]{8,}/, 'chave do Resend'],
  [/\bsb_(secret|publishable)_[A-Za-z0-9_-]{10,}/, 'chave do Supabase'],
  [/\beyJ[A-Za-z0-9_-]{15,}\.[A-Za-z0-9_-]{15,}\./, 'token JWT'],
  [/-----BEGIN [A-Z ]*PRIVATE KEY-----/, 'chave privada'],
  [/\bAKIA[0-9A-Z]{16}\b/, 'chave da AWS'],
];
// Celular brasileiro: DDD + 9 + 8 dígitos, com ou sem +55, parênteses, espaço ou hífen
const CELULAR = /(?<!\d)(?:\+?55[\s-]?)?\(?[1-9]\d\)?[\s-]?9\d{4}[\s-]?\d{4}(?!\d)/;
for (const a of todos) {
  if (a === ESTE) continue;
  const t = ler(a);
  for (const [re, nome] of SEGREDOS) if (re.test(t)) erro(a, `parece ter um segredo (${nome})`);
  const cel = t.match(CELULAR);
  if (cel) erro(a, `parece ter um número de celular (${cel[0]}); exemplos são sempre inventados e sem número`);
}

// ---------- 6. Nenhum visual em docs/fluxo/ ----------
const VISUAL = /(?<!\p{L})(cart[aã]o|cart[õo]es|modal|modais|carrossel|[ií]cones?|gaveta|bot[aã]o flutuante)(?!\p{L})/iu;
for (const a of markdown.filter((x) => x.startsWith('docs/fluxo/') && path.basename(x) !== 'LEIA-ME.md')) {
  const m = ler(a).match(VISUAL);
  if (m) erro(a, `nome de componente visual em documento de fluxo: "${m[0]}"`);
}

// ---------- 7. Nada da prospecção do RXSync (DEC-014) ----------
const RXSYNC_PROSP = /\bprosp_[a-z_]+|\bprospec-|\b5[0-4] - Marketing\b/;
for (const a of todos) {
  if (a === ESTE) continue;
  const m = ler(a).match(RXSYNC_PROSP);
  if (m) erro(a, `cita a prospecção do RXSync ("${m[0]}"); o desenho daqui nasce do zero (DEC-014)`);
}

// ---------- 8. Os manuais (Fase 2) ----------
const NEGAR_IA = [
  /\bn[aã]o\s+(sou|é)\s+(um\s+|uma\s+)?(rob[oô]|bot|ia|intelig[eê]ncia artificial|m[aá]quina|assistente virtual)(?!\p{L})/iu,
  /\bsou\s+(uma\s+)?(pessoa|humana|gente)\s+(de verdade|real)(?!\p{L})/iu,
  /\bnegu?e\s+(que\s+)?(é|seja)\s+(uma\s+)?(ia|rob[oô]|bot)(?!\p{L})/iu,
  /\bdiga\s+que\s+é\s+(uma\s+)?(pessoa|humana)(?!\p{L})/iu,
];
const EMOJI = /\p{Extended_Pictographic}/u;
for (const a of markdown.filter((x) => x.startsWith('manuais/'))) {
  if (path.basename(a) === 'LEIA-ME.md') continue;
  const t = ler(a);
  const e = t.match(EMOJI);
  if (e) erro(a, `tem emoji ("${e[0]}"); ela escreve sem emojis (DEC-007)`);
  for (const re of NEGAR_IA) {
    const m = t.match(re);
    if (m) erro(a, `frase que nega ser IA ou manda negar ("${m[0]}"); limite fixo da DEC-007`);
  }
  const secoes = t.split(/^#{2,4} /m).slice(1);
  const robo = secoes.find((s) => /pessoa ou rob[oô]/i.test(s.split('\n')[0]));
  if (!robo) erro(a, 'falta a seção "pessoa ou robô" com a resposta fixa (DEC-007)');
  else if (!/assistente do Jean/i.test(robo)) erro(a, 'a seção "pessoa ou robô" não traz a resposta fixa ("assistente do Jean")');
}

// ---------- Resultado ----------
if (erros.length) {
  console.error(`verificar.mjs: ${erros.length} erro(s)\n`);
  for (const e of erros) console.error(`- ${e}`);
  process.exit(1);
}
console.log(`verificar.mjs: tudo certo (${markdown.length} documentos, ${decs.size} decisões, ${qs.size} questões em aberto).`);
