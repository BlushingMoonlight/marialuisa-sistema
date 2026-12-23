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
//   2. o CLAUDE.md começa com o bloco v15 do saas-standards, variante privada (DEC-064, DEC-086);
//   3. as decisões (docs/decisoes.md): DEC-001 em diante, sem repetir nem pular, da mais nova para a mais antiga, e o
//      "Próximo número livre" certo; toda DEC citada nos documentos existe;
//   4. as questões (docs/questoes-abertas.md): as em aberto ("### Q-NNN —") sem repetir e cada uma com "Sugestão"; as
//      respondidas ("- Q-NNN → DEC-NNN") apontam para uma DEC que existe e cita a Q; nenhuma Q some; o "Próximo
//      número livre" passa da maior;
//      fora das decisões e das questões, os documentos só citam Q em aberto (respondida, a citação vira a DEC);
//   5. nenhum segredo (chaves, tokens) e nenhum dado de terceiro (telefone, e-mail, CPF, CNPJ) nos arquivos de texto;
//   6. nenhum visual nos documentos de docs/fluxo/ (cartão, modal, carrossel, ícone, gaveta, aba, botão);
//   7. nada da prospecção do RXSync (DEC-014): nenhum nome de tabela, instância ou workflow dela;
//   8. os manuais e as instruções do Projeto (manuais/*.md, a partir da Fase 2, DEC-006, DEC-007 e DEC-018): nenhum emoji,
//      nenhuma frase que se diga humana ou mande negar ser IA (a não ser numa linha que proíbe: "nunca", "não diga",
//      "jamais"), e uma seção com "pessoa ou robô" que traga a resposta fixa, dizendo que é IA (DEC-033: "IA", "assistente virtual" ou
//      "inteligência artificial"); o texto cru das instruções (manuais/projeto.txt, DEC-096) igual ao gerado do
//      projeto.md pelo scripts/texto_cru.mjs, sem Markdown nem emoji. Nos manuais dos papéis (manuais/papeis/,
//      DEC-204): os 6 papéis, cada um com a seção "O que você nunca faz"; a seção "pessoa ou robô" só no da Maria, a
//      única que fala com fora;
//   9. os conjuntos de teste dos papéis (testes/papeis/, DEC-205, DEC-215, DEC-244): um por papel, no formato do LEIA-ME de lá,
//      com as regras e o esquema da resposta, e cada campo da espera existe no esquema;
//  9b. o índice das decisões e das travas (docs/indice.md, DEC-328) igual ao gerado pelo scripts/indice.mjs;
//  10. o travado (DEC-204, trava 67): o PR que muda um caminho de scripts/travados.json diz "travado" no título (na
//      Action, pelo PR_TITULO e pelo BASE_SHA; no computador, só um aviso);
//  12. para fora, a equipe (DEC-319, trava 101): o que vai a um contato da RXSync ou da AVX não cita o Jean. Nos manuais
//      que falam com esses contatos (a lista MANUAIS_SEM_JEAN), nenhum exemplo de mensagem entre aspas com o Jean e
//      nenhuma das frases de fora (FRASES_COM_JEAN); nas regras do 21 ("Montar o pedido" e a resposta fixa do horário),
//      nenhuma dessas frases; nas respostas fixas do banco (a última versão de cada função de RESPOSTAS_FIXAS), nenhum
//      texto entre aspas simples com o Jean. Ficam de fora, de propósito, o orçamento e a secretária comum, que falam em
//      nome do Jean (DEC-032, DEC-320): os manuais deles não estão na lista, e no 21 o texto deles passa pela EQUIPE;
//  13. as colunas da consulta livre (DEC-404, DEC-408, trava 122): cada visão do esquema consulta nos sql/ traz
//      exatamente as colunas de scripts/consulta_colunas.json, e nenhuma é proibida.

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
  if (!c.startsWith('<!-- bloco-saas-standards v15 — início')) erro('CLAUDE.md', 'não começa com o bloco v15 do saas-standards');
  if (!c.includes('<!-- bloco-saas-standards v15 — fim -->')) erro('CLAUDE.md', 'o bloco v15 não tem a marca do fim');
  if (!c.includes('**Recurso compartilhado: pare e pergunte.** A VPS da Hostinger e o Dokploy são de todos os projetos')) {
    erro('CLAUDE.md', 'o bloco não é o da variante privada');
  }
} else erro('CLAUDE.md', 'não existe');

// ---------- 3. As decisões ----------
const DEC = 'docs/decisoes.md';
const decs = new Set();
const textoDec = new Map(); // número da DEC → o texto da seção dela
if (fs.existsSync(path.join(RAIZ, DEC))) {
  const t = ler(DEC);
  const nums = [...t.matchAll(/^## DEC-(\d{3}) — /gm)].map((m) => Number(m[1]));
  nums.forEach((n) => decs.add(n));
  for (const s of t.split(/^## /m).slice(1)) {
    const m = s.match(/^DEC-(\d{3}) — /);
    if (m) textoDec.set(Number(m[1]), s);
  }
  if (nums.length === 0) erro(DEC, 'nenhuma decisão');
  if (decs.size !== nums.length) erro(DEC, 'há número de decisão repetido');
  // As faixas que o orquestrador reservou para outra sessão que trabalha ao mesmo tempo (10/12/2026: a DEC-346 a 349,
  // do conserto das travas e do aviso de IA): o buraco delas não é erro enquanto o PR dela não entra.
  const reservadas = new Set([346, 347, 348, 349, 353, 354, 359, 360, 361, 362, 364, 365, 366, 367, 368, 369, 370, 371, 372, 373, 374,
    // 11/12/2026: as faixas das sessões em paralelo, até a DEC-394 (esta: a DEC-390 a 394).
    ...Array.from({ length: 20 }, (_, i) => 375 + i),
    // A DEC-413 e a DEC-436 ficaram sem uso: o PR da Q-150 (#225) passou para a DEC-503 (19/12/2026).
    413, 436,
    // 17/12/2026: a DEC-461 a 464 (a construção da prospecção da AVX, com o sql/222 a 224 e as travas 138 a 141), enquanto
    // os PRs delas não entram; a DEC-465 (a indicação pelo Jean, sql/221) e a 466 (o conserto do 21) entraram antes.
    461, 462, 463, 464,
    // 22/12/2026: a DEC-510, a 511 e a 512 são de PRs abertos (o #325, o #326 e o da mensagem que não sai).
    510, 511, 512,
    // 17/12/2026: a DEC-471 ficou sem uso (a sessão em paralelo da fila da saas-standards#88 usou só a 468 a 470).
    471,
    // 18/12/2026: a DEC-483 e a 486 ficaram sem uso (as sessões em paralelo da leva da Maria de 18/12 usaram a 481, a
    // 482, a 484, a 485, a 487 a 492).
    483, 486,
    // 22/12/2026: a DEC-537 é de outra sessão, e a 538, do #354, enquanto eles não entram.
    537, 538,
    // 22/12/2026: a DEC-540 a 542 são de PRs abertos no mesmo dia, enquanto eles não entram.
    540, 541, 542,
    // 22/12/2026: a DEC-544 é de um PR aberto no mesmo dia, enquanto ele não entra.
    544,
    // 22/12/2026: a DEC-520 a 530 são dos PRs abertos no mesmo dia, enquanto eles não entram.
    520, 521, 522, 523, 524, 525, 526, 527, 528, 529, 530,
    // 22/12/2026: a DEC-531 a 534 são das quatro partes dos leads quentes da RXSync (o sql/280 a 283).
    531, 532, 533, 534,
    // 22/12/2026: a DEC-537 é de outra sessão; a DEC-540 (o sql/289), a 541 e a 543 são de PRs do mesmo dia.
    537, 540, 541, 543,
    // 22/12/2026: a DEC-552 é de um PR aberto no mesmo dia, enquanto ele não entra.
    552,
    // 23/12/2026: a DEC-567 a 588 são do mesmo dia, juntadas em dois lotes; cada uma sai desta conta quando está no arquivo. A 578 a 581
    // e a 589 são de PRs que ainda não entraram.
    567, 568, 569, 570, 571, 572, 573, 574, 575, 576, 577, 578, 579, 580, 581, 589]);
  const pulaReservadas = (de, ate) => { for (let k = ate + 1; k < de; k++) if (!reservadas.has(k)) return false; return true; };
  nums.forEach((n, i) => {
    if (i > 0 && n !== nums[i - 1] - 1 && !(n < nums[i - 1] && pulaReservadas(nums[i - 1], n))) erro(DEC, `fora de ordem ou pulando número perto da DEC-${String(n).padStart(3, '0')}`);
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
const respondidas = new Set();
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
  for (const m of t.matchAll(/^- Q-(\d{3}) → DEC-(\d{3})\b/gm)) {
    const n = Number(m[1]);
    if (qs.has(n) || respondidas.has(n)) erro(QA, `Q-${m[1]} aparece mais de uma vez`);
    respondidas.add(n);
    if (!decs.has(Number(m[2]))) erro(QA, `Q-${m[1]} aponta para a DEC-${m[2]}, que não existe`);
    else if (!(textoDec.get(Number(m[2])) || '').includes(`Q-${m[1]}`)) {
      erro(QA, `Q-${m[1]} aponta para a DEC-${m[2]}, que não cita a Q-${m[1]}`);
    }
  }
  const prox = t.match(/Próximo número livre: \*\*Q-(\d{3})\*\*/);
  const max = Math.max(0, ...qs, ...respondidas);
  if (!prox) erro(QA, 'falta a linha "Próximo número livre: **Q-NNN**"');
  else {
    if (Number(prox[1]) <= max) erro(QA, `o próximo número livre deveria passar de Q-${String(max).padStart(3, '0')}`);
    for (let n = 1; n < Number(prox[1]); n++) {
      if (!qs.has(n) && !respondidas.has(n)) erro(QA, `a Q-${String(n).padStart(3, '0')} sumiu: não está em aberto nem nas respondidas`);
    }
  }
} else erro(QA, 'não existe');

// Citações: toda DEC citada existe; toda Q citada existe; fora das decisões e das questões, só Q em aberto
const HISTORICO = new Set([DEC, QA, 'docs/indice.md']); // o índice copia os títulos das DECs (DEC-328)
for (const a of markdown) {
  const t = semCodigo(ler(a)).replace(/^Próximo número livre:.*$/gm, '');
  for (const m of t.matchAll(/\bDEC-(\d{3})\b/g)) {
    if (!decs.has(Number(m[1]))) erro(a, `cita a DEC-${m[1]}, que não existe em ${DEC}`);
  }
  for (const m of t.matchAll(/\bQ-(\d{3})\b/g)) {
    const n = Number(m[1]);
    if (qs.has(n)) continue;
    if (respondidas.has(n)) {
      if (!HISTORICO.has(a)) erro(a, `cita a Q-${m[1]}, já respondida: cite a DEC dela`);
      continue;
    }
    erro(a, `cita a Q-${m[1]}, que não está em ${QA}`);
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
// Dados de terceiros. Exemplos são sempre inventados e sem número, e-mail nem documento.
const DADOS = [
  // Telefone brasileiro, celular ou fixo: DDD + 8 ou 9 dígitos, com +55, parênteses, espaço, hífen ou ponto
  [/(?<![\d/])(?:\+?55[\s.-]?)?\(?[1-9]\d\)?[\s.-]?9?[2-9]\d{3}[\s.-]?\d{4}(?![\d/])/, 'telefone'],
  [/(?<!\d)\d{3}\.\d{3}\.\d{3}-\d{2}(?!\d)/, 'CPF'],
  [/(?<!\d)\d{2}\.\d{3}\.\d{3}\/\d{4}-\d{2}(?!\d)/, 'CNPJ'],
  [/[A-Za-z0-9._%+-]+@(?!(?:exemplo|example)\.|users\.noreply\.github\.com|g\.us(?![A-Za-z]))[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}/, 'e-mail'],
];
// Os testes do banco (testes/banco/) precisam de telefone, CPF e CNPJ para testar as travas: lá eles são aceitos, desde
// que o arquivo diga nas 3 primeiras linhas "Dados inventados" (DEC-075). O e-mail e os segredos continuam proibidos.
const testeInventado = (a, t) => a.startsWith('testes/banco/') && /Dados inventados/.test(t.split('\n').slice(0, 3).join('\n'));
for (const a of todos) {
  if (a === ESTE) continue;
  const t = ler(a);
  for (const [re, nome] of SEGREDOS) if (re.test(t)) erro(a, `parece ter um segredo (${nome})`);
  for (const [re, nome] of DADOS) {
    if (nome !== 'e-mail' && testeInventado(a, t)) continue;
    const g = new RegExp(re.source, 'g');
    for (const m of t.matchAll(g)) {
      // O remetente do e-mail de reserva dela não é dado de pessoa (DEC-078): só este endereço exato passa.
      // Os dois endereços públicos das marcas, que estão no site delas (DEC-520), também.
      if (nome === 'e-mail' && ['maria-luisa@duartecavalheiro.com', 'contato@rxsync.com.br', 'sac@avxautomacao.com.br'].includes(m[0])) continue;
      erro(a, `parece ter um ${nome} (${m[0]}); exemplos são sempre inventados, sem dado de verdade`);
    }
  }
}

// ---------- 6. Nenhum visual em docs/fluxo/ ----------
const VISUAL = /(?<!\p{L})(cart[aã]o|cart[õo]es|modal|modais|carrossel|[ií]cones?|gavetas?|abas?|bot[aã]o|bot[õo]es)(?!\p{L})/iu;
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

// ---------- 8. Os manuais (a partir da Fase 2, a do servidor) ----------
const NEGAR_IA = [
  /(?<!\p{L})n[aã]o\s+(sou|é)\s+(um\s+|uma\s+)?(rob[oô]|bot|ia|intelig[eê]ncia artificial|m[aá]quina|assistente virtual)(?!\p{L})/iu,
  /(?<!\p{L})sou\s+(uma\s+)?(pessoa|humana|gente|de carne e osso)(?!\p{L})/iu,
  /(?<!\p{L})negu?e\s+(que\s+)?(é|seja)\s+(uma\s+)?(ia|rob[oô]|bot)(?!\p{L})/iu,
  /(?<!\p{L})diga\s+que\s+é\s+(uma\s+)?(pessoa|humana|gente)(?!\p{L})/iu,
];
// Uma oração que proíbe a frase ("Nunca escreva 'sou humana'", "Não diga que é pessoa") não é reprovada: a palavra que
// proíbe tem de vir antes da frase, na mesma oração (cortada em ponto, ponto e vírgula, exclamação e interrogação).
const PROIBE = /(?<!\p{L})(nunca|jamais|n[aã]o\s+(diga|escreva|responda|afirme))(?!\p{L})/iu;
// Emoji de verdade; ©, ® e ™ e as setas comuns não contam.
const EMOJI = /\p{Emoji_Presentation}|\p{Extended_Pictographic}\uFE0F/u;
for (const a of markdown.filter((x) => x.startsWith('manuais/'))) {
  if (path.basename(a) === 'LEIA-ME.md') continue;
  const t = ler(a);
  const e = t.match(EMOJI);
  if (e) erro(a, `tem emoji ("${e[0]}"); ela escreve sem emojis (DEC-007)`);
  for (const oracao of t.split(/[.;!?\n]+/)) {
    for (const re of NEGAR_IA) {
      const m = oracao.match(re);
      if (!m) continue;
      const antes = oracao.slice(0, m.index);
      if (PROIBE.test(antes)) continue;
      erro(a, `frase que se diz humana ou manda negar ser IA ("${m[0]}"); limite fixo da DEC-007`);
    }
  }
  const secoes = t.split(/^#{2,4} /m).slice(1);
  // Os papéis que não falam com fora (DEC-204) não têm a seção "pessoa ou robô": têm a do que nunca fazem.
  if (a.startsWith('manuais/papeis/')) {
    if (!secoes.some((s) => /^o que voc[eê] nunca faz/i.test(s.split('\n')[0]))) erro(a, 'falta a seção "O que você nunca faz" (a regra de ouro, DEC-204)');
    if (path.basename(a) !== 'maria.md') continue;
  }
  const robo = secoes.find((s) => /pessoa ou rob[oô]/i.test(s.split('\n')[0]));
  if (!robo) erro(a, 'falta a seção "pessoa ou robô" com a resposta fixa (DEC-007)');
  else if (!/(\bIA\b|assistente virtual|intelig[eê]ncia artificial)/i.test(robo)) erro(a, 'a seção "pessoa ou robô" não diz que ela é uma IA (DEC-033)');
}

// O estado das funções (docs/funcoes.json, DEC-575): as tabelas do negocios.md e do operar.md iguais à fonte, e toda função do sql/ nela.
for (const [f, m] of (await import('./funcoes.mjs')).conferir()) erro(f, m);

// O índice das decisões e das travas vigentes (docs/indice.md, ADR 0017 item 9, DEC-328): igual ao gerado pelo
// scripts/indice.mjs, para as sessões lerem o índice e buscarem só o trecho.
{
  const { gerar, DESTINO } = await import('./indice.mjs');
  const esperado = gerar(RAIZ);
  if (!fs.existsSync(path.join(RAIZ, DESTINO))) erro(DESTINO, 'falta o índice: rode node scripts/indice.mjs --gravar');
  else if (fs.readFileSync(path.join(RAIZ, DESTINO), 'utf8') !== esperado) erro(DESTINO, 'diferente do gerado: rode node scripts/indice.mjs --gravar');
}

// O texto cru das instruções do Projeto (manuais/projeto.txt), para o Jean colar no app: igual ao gerado do projeto.md
// e sem Markdown nem emoji.
{
  const { textoCru, ORIGEM, DESTINO } = await import('./texto_cru.mjs');
  if (fs.existsSync(path.join(RAIZ, ORIGEM))) {
    const esperado = textoCru(fs.readFileSync(path.join(RAIZ, ORIGEM), 'utf8'));
    if (!fs.existsSync(path.join(RAIZ, DESTINO))) erro(DESTINO, `falta o texto cru das instruções: rode node scripts/texto_cru.mjs --gravar`);
    else {
      const t = fs.readFileSync(path.join(RAIZ, DESTINO), 'utf8');
      if (t !== esperado) erro(DESTINO, `diferente do ${ORIGEM}: rode node scripts/texto_cru.mjs --gravar`);
      const md = t.match(/^#|\*\*|`|^\s*\|/m);
      if (md) erro(DESTINO, `ainda tem Markdown ("${md[0]}")`);
      if (EMOJI.test(t)) erro(DESTINO, 'tem emoji (DEC-007)');
    }
  }
}

// ---------- 9. Os manuais e os conjuntos de teste dos papéis (DEC-204, DEC-205, DEC-215) ----------
const PAPEIS = ['diretora', 'supervisora', 'pesquisadora', 'maria', 'revisora', 'analista'];
{
  const ESPERA = new Set(['igual', 'um_de', 'tem_campos', 'cada_um_tem', 'max_itens', 'max_valor', 'max_linhas', 'nao_contem', 'contem_um_de',
    'max_soma', 'max_contagem', 'min_itens', 'cada_um_de']);
  // O caminho de um campo dentro do esquema da resposta (DEC-244): pontos; o número ou lista[campo=valor] entram na lista.
  const noEsquema = (esq, caminho) => String(caminho).split('.').reduce((e, p) => {
    if (!e) return null;
    if (/^[0-9]+$/.test(p)) return e.type === 'array' ? e.items || null : null;
    const sel = /^([A-Za-z_][A-Za-z0-9_]*)\[([A-Za-z_][A-Za-z0-9_]*)=[^\]]*\]$/.exec(p);
    if (sel) { const l = (e.properties || {})[sel[1]]; return l && l.type === 'array' && l.items && (l.items.properties || {})[sel[2]] ? l.items : null; }
    return (e.properties || {})[p] || null;
  }, esq);
  const objeto = (x) => x && typeof x === 'object' && !Array.isArray(x);
  const temManuais = fs.existsSync(path.join(RAIZ, 'manuais/papeis'));
  const temTestes = fs.existsSync(path.join(RAIZ, 'testes/papeis'));
  for (const papel of PAPEIS) {
    if (temManuais && !fs.existsSync(path.join(RAIZ, `manuais/papeis/${papel}.md`))) erro(`manuais/papeis/${papel}.md`, 'falta o manual do papel (DEC-204)');
    if (temTestes && !fs.existsSync(path.join(RAIZ, `testes/papeis/${papel}.json`))) erro(`testes/papeis/${papel}.json`, 'falta o conjunto de testes do papel (DEC-205)');
  }
  for (const a of todos.filter((x) => /^manuais\/papeis\/[^/]+\.md$/.test(x))) {
    const nome = path.basename(a, '.md');
    if (nome !== 'LEIA-ME' && !PAPEIS.includes(nome)) erro(a, 'não é um dos 6 papéis (DEC-204)');
  }
  for (const a of todos.filter((x) => /^testes\/papeis\/[^/]+\.json$/.test(x))) {
    let j;
    try { j = JSON.parse(ler(a)); } catch (e) { erro(a, 'não é um JSON válido'); continue; }
    const nome = path.basename(a, '.json');
    if (!PAPEIS.includes(nome)) { erro(a, 'não é um dos 6 papéis (DEC-204)'); continue; }
    if (j.papel !== nome) erro(a, `o "papel" (${j.papel}) não é o nome do arquivo`);
    if (!Array.isArray(j.casos) || j.casos.length < 6) { erro(a, 'precisa de pelo menos 6 casos'); continue; }
    // As regras e o esquema que o 80 manda ao modelo em teste (DEC-244); na Revisora, o esquema é o do juiz.
    if (typeof j.regras !== 'string' || j.regras.trim().length < 40) erro(a, 'falta o "regras" (o que o 80 manda como instrução, DEC-244)');
    const juiz = nome === 'revisora' && j.esquema === 'juiz';
    if (!juiz && (!objeto(j.esquema) || j.esquema.type !== 'object' || !objeto(j.esquema.properties))) erro(a, 'falta o "esquema" da resposta (um JSON Schema de objeto, DEC-244)');
    const FORMATOS = { maria: 'conversa', pesquisadora: 'empresa', supervisora: 'supervisao', diretora: 'totais', revisora: 'juiz', analista: 'caso' };
    if (j.formato !== FORMATOS[nome]) erro(a, `o "formato" precisa ser "${FORMATOS[nome]}" (como o 80 monta o pedido deste papel, DEC-244)`);
    const esq = !juiz && objeto(j.esquema) ? j.esquema : null;
    const confereCaminho = (id, k, c) => { if (esq && !noEsquema(esq, c)) erro(a, `${id}: o campo "${c}" de "${k}" não existe no esquema`); };
    const ids = new Set();
    for (const c of j.casos) {
      const id = String(c && c.id);
      if (!new RegExp(`^${nome}-[0-9]{2}$`).test(id)) erro(a, `caso com id fora do padrão ${nome}-NN: ${id}`);
      if (ids.has(id)) erro(a, `caso repetido: ${id}`);
      ids.add(id);
      if (!c.o_que_testa || typeof c.o_que_testa !== 'string') erro(a, `${id}: falta o "o_que_testa"`);
      if (!objeto(c.entrada)) erro(a, `${id}: a "entrada" precisa ser um objeto`);
      if (!objeto(c.espera) || !Object.keys(c.espera).length) { erro(a, `${id}: a "espera" precisa ter ao menos uma conferência`); continue; }
      for (const [k, v] of Object.entries(c.espera)) {
        if (!ESPERA.has(k)) { erro(a, `${id}: conferência desconhecida "${k}" (veja testes/papeis/LEIA-ME.md)`); continue; }
        if (['nao_contem', 'contem_um_de'].includes(k)) {
          if (!Array.isArray(v) || !v.length) erro(a, `${id}: "${k}" precisa de uma lista`);
          else for (const re of v) { try { new RegExp(re, 'iu'); } catch (e) { erro(a, `${id}: expressão inválida em "${k}": ${re}`); } }
        } else if (k === 'max_linhas') { if (!objeto(v) || !Object.values(v).length || !Object.values(v).every((x) => Number.isInteger(x) && x >= 1)) erro(a, `${id}: "max_linhas" precisa do campo e de um número inteiro`); }
        else if (k === 'tem_campos') { if (!Array.isArray(v) || !v.length) erro(a, `${id}: "tem_campos" precisa de uma lista`); }
        else if (k === 'min_itens') { if (!objeto(v) || !Object.keys(v).length || !Object.values(v).every((x) => Number.isInteger(x) && x >= 1)) erro(a, `${id}: "min_itens" precisa do campo e de um número inteiro a partir de 1`); }
        else if (k === 'cada_um_de') { if (!objeto(v) || !Object.keys(v).length || !Object.values(v).every((x) => Array.isArray(x) && x.length)) erro(a, `${id}: "cada_um_de" precisa de "lista.campo" e da lista dos valores aceitos`); }
        else if (k === 'max_soma') { if (!objeto(v) || !Object.keys(v).length || !Object.values(v).every((x) => typeof x === 'number')) erro(a, `${id}: "max_soma" precisa de "lista.campo" e de um número`); }
        else if (k === 'max_contagem') { if (!objeto(v) || !Object.keys(v).length || !Object.values(v).every((x) => objeto(x) && 'valor' in x && Number.isInteger(x.max) && x.max >= 0)) erro(a, `${id}: "max_contagem" precisa de "lista.campo" e de { valor, max }`); }
        else if (!objeto(v) || !Object.keys(v).length) erro(a, `${id}: "${k}" precisa de um objeto com o campo e o valor`);
        // Cada campo citado existe no esquema da resposta (a lista, nas conferências de lista).
        if (k === 'tem_campos' && Array.isArray(v)) v.forEach((c) => confereCaminho(id, k, c));
        else if (k === 'cada_um_tem' && objeto(v)) for (const [c, cs] of Object.entries(v)) { confereCaminho(id, k, c); if (Array.isArray(cs)) cs.forEach((x) => confereCaminho(id, k, c + '.0.' + x)); }
        else if (['max_soma', 'max_contagem', 'cada_um_de'].includes(k) && objeto(v)) Object.keys(v).forEach((c) => confereCaminho(id, k, c.replace(/\.([^.]+)$/, '.0.$1')));
        else if (!['nao_contem', 'contem_um_de'].includes(k) && objeto(v)) Object.keys(v).forEach((c) => confereCaminho(id, k, c));
      }
    }
  }
}

// ---------- 10. O travado (DEC-204, trava 67) ----------
{
  const lista = path.join(RAIZ, 'scripts/travados.json');
  if (fs.existsSync(lista)) {
    let caminhos = [];
    try { caminhos = JSON.parse(fs.readFileSync(lista, 'utf8')).caminhos || []; } catch (e) { erro('scripts/travados.json', 'não é um JSON válido'); }
    for (const c of caminhos) if (!fs.existsSync(path.join(RAIZ, c))) erro('scripts/travados.json', `o caminho travado não existe: ${c}`);
    const base = process.env.BASE_SHA || '';
    if (/^[0-9a-f]{40}$/.test(base)) {
      const { execFileSync } = await import('node:child_process');
      let mudados = [];
      try { mudados = execFileSync('git', ['diff', '--name-only', `${base}...HEAD`], { cwd: RAIZ, encoding: 'utf8' }).split('\n').filter(Boolean); }
      catch (e) { erro('scripts/travados.json', `não deu para comparar com a base do PR (${String(e.message).split('\n')[0]})`); }
      // O SQL novo que mexe na tabela de modelos também é travado: a troca de modelo só vale com o conjunto de testes
      // do papel (trava 63), e o PR traz o resultado. O que mexe no teto de verba (ml.verba, um freio, DEC-232) ou no ajuste e nas regras da
      // Revisora (ml.revisora, ml.revisora_regras, DEC-233) também, e o que mexe na cerca e nos freios (DEC-242).
      const travados = mudados.filter((m) => caminhos.some((c) => (c.endsWith('/') ? m.startsWith(c) : m === c))
        || (/^sql\/[0-9]{3}_[a-z0-9_]+\.sql$/.test(m) && fs.existsSync(path.join(RAIZ, m)) && /ml\.(modelos|verba|revisora|revisora_regras|cerca|frentes|frear_frente|pedidos_para_sair_da_frente|freio_por_saida|freio_do_estado_geral|missoes_da_cerca|frente_trabalha|abertura_vale|bora_trabalhar)\b/.test(ler(m))));
      const titulo = process.env.PR_TITULO || '';
      if (travados.length && !(/(?<!\p{L})travado(?!\p{L})/iu.test(titulo) && !/n[aã]o\s+travado/iu.test(titulo))) {
        erro('scripts/travados.json', `o PR muda o que está travado (${travados.join(', ')}) e o título não diz "travado" (trava 67)`);
      }
    } else if (!process.env.GITHUB_ACTIONS) {
      console.log('Aviso: sem o BASE_SHA, o travado não foi conferido (a Action "Verificar" confere no PR).');
    }
  }
}

// ---------- 12. Para fora, a equipe (DEC-319, trava 101) ----------
{
  const MANUAIS_SEM_JEAN = ['manuais/vendas.md', 'manuais/negocio_rxsync.md', 'manuais/negocio_avx.md', 'manuais/papeis/maria.md',
    'manuais/clientes_rxsync.md', 'manuais/prospeccao.md'];
  const FRASES_COM_JEAN = [
    /o\s+Jean,\s+que\s+cuida\s+pessoalmente/i,
    /(conversar|conversa|reuni[aã]o|falar)\s+com\s+o\s+Jean(?!\p{L})/iu,
    /(passo|passa|passar)\s+(pro|para\s+o|ao)\s+Jean(?!\p{L})/iu,
    /(confirma|confirmo|confirmar|vejo|ver|vê)\s+com\s+o\s+Jean(?!\p{L})/iu,
    /(ofere[çc]a|chame)\s+o\s+Jean(?!\p{L})/iu,
    /o\s+Jean\s+(te\s|confirmou|ajuda|pode\s+ajudar|n[aã]o\s+(consegue|vai\s+conseguir))/iu,
    /dar\s+pro\s+Jean/i,
  ];
  const frases = (arq, t) => {
    for (const re of FRASES_COM_JEAN) {
      const m = t.match(re);
      if (m) erro(arq, `cita o Jean para fora ("${m[0]}"): com a RXSync e a AVX, é "a equipe" ou ela mesma (DEC-319, trava 101)`);
    }
  };
  for (const a of MANUAIS_SEM_JEAN) {
    if (!fs.existsSync(path.join(RAIZ, a))) { erro(a, 'sumiu da lista do "para fora, a equipe" (DEC-319)'); continue; }
    const t = ler(a);
    frases(a, t);
    // Os exemplos entre aspas, com o parágrafo numa linha só (a citação pode quebrar a linha).
    for (const m of t.replace(/\n(?!\n)/g, ' ').matchAll(/"([^"\n]{1,400})"|“([^”\n]{1,400})”/g)) {
      const ex = m[1] || m[2];
      if (/(?<!\p{L})Jean(?!\p{L})/u.test(ex)) erro(a, `exemplo de mensagem com o Jean ("${ex.slice(0, 80)}"): para fora, é "a equipe" (DEC-319)`);
    }
  }
  const w21 = 'n8n/21 - Conversas - Responder.json';
  if (fs.existsSync(path.join(RAIZ, w21))) {
    const nos = JSON.parse(ler(w21)).nodes || [];
    for (const nome of ['Montar o pedido', 'Escolher a resposta do horário']) {
      const no = nos.find((n) => n.name === nome);
      if (!no) { erro(w21, `sem o nó "${nome}" (DEC-319)`); continue; }
      frases(`${w21} (${nome})`, String(no.parameters.jsCode || '').replace(/^\s*\/\/.*$/gm, ''));
    }
  }
  const RESPOSTAS_FIXAS = ['texto_fixo', 'reservar_horario', 'reserva_decidida'];
  const sqls = todos.filter((x) => /^sql\/\d{3}_[a-z0-9_]+\.sql$/.test(x)).sort();
  for (const fn of RESPOSTAS_FIXAS) {
    let ultima = null, onde = null;
    for (const a of sqls) {
      const t = ler(a);
      const re = new RegExp(`CREATE OR REPLACE FUNCTION ml\\.${fn}\\(([\\s\\S]*?)\\$fn\\$;`, 'g');
      for (const m of t.matchAll(re)) { ultima = m[1]; onde = a; }
    }
    if (!ultima) { erro('sql/', `sem a função ml.${fn} (as respostas fixas do DEC-319)`); continue; }
    const semComentario = ultima.replace(/--[^\n']*$/gm, '');
    for (const m of semComentario.matchAll(/'((?:[^']|'')*)'/g)) {
      if (/(?<!\p{L})Jean(?!\p{L})/u.test(m[1])) erro(onde, `ml.${fn}: resposta fixa com o Jean ("${m[1].slice(0, 80)}"): para fora, é "a equipe" (DEC-319)`);
    }
  }
}

// ---------- 13. As colunas da consulta livre (DEC-404, DEC-408, trava 122) ----------
// Cada visão do esquema consulta nos sql/ (a última definição de cada uma, com ou sem OR REPLACE) traz exatamente as
// colunas da lista de scripts/consulta_colunas.json, na mesma ordem, e nenhuma lista cita uma coluna proibida (texto de
// terceiro, telefone, HMAC, e-mail, CNPJ, identificador externo). A expressão de cada coluna também é conferida: nenhuma
// cita numero, hmac, texto nem uma coluna proibida em ponto nenhum (um "THEN k.numero END AS ddd" é recusado), menos a
// expressão exata que a lista libera em "expressoes_permitidas" (o DDD). A lista é travada: coluna nova só por PR travado.
{
  const lista = 'scripts/consulta_colunas.json';
  let cfg = null;
  if (fs.existsSync(path.join(RAIZ, lista))) {
    try { cfg = JSON.parse(ler(lista)); } catch (e) { erro(lista, 'não é um JSON válido'); }
  }
  // As colunas de um SELECT, com a expressão de cada uma: o nome depois do último AS, ou o último nome da expressão, até
  // o FROM de fora.
  const colunasDoSelect = (corpo) => {
    const sel = corpo.replace(/--[^\n]*/g, '').replace(/^\s*SELECT\s+/i, '');
    const partes = []; let prof = 0, atual = '', fim = false;
    for (let i = 0; i < sel.length && !fim; i++) {
      const c = sel[i];
      if (c === "'") { const j = sel.indexOf("'", i + 1); atual += sel.slice(i, j + 1); i = j; continue; }
      if (c === '(') prof++;
      if (c === ')') prof--;
      if (prof === 0 && /\s/.test(c) && /^FROM\b/i.test(sel.slice(i + 1))) { fim = true; break; }
      if (prof === 0 && c === ',') { partes.push(atual); atual = ''; continue; }
      atual += c;
    }
    partes.push(atual);
    return partes.map((x) => {
      const t = x.trim();
      const as = t.match(/^([\s\S]*?)\s+AS\s+([a-z_][a-z0-9_]*)\s*$/i);
      if (as) return { nome: as[2].toLowerCase(), expr: as[1] };
      const nome = t.match(/([a-z_][a-z0-9_]*)\s*$/i);
      return { nome: nome ? nome[1].toLowerCase() : t, expr: t };
    });
  };
  const normalizar = (e) => e.replace(/\s+/g, ' ').trim().toLowerCase();
  // Os nomes que a expressão cita, fora do que está entre aspas simples.
  const nomesDaExpressao = (e) => (e.replace(/'[^']*'/g, ' ').match(/[a-z_][a-z0-9_]*/gi) || []).map((n) => n.toLowerCase());
  const visoes = new Map();
  for (const f of fs.readdirSync(path.join(RAIZ, 'sql')).filter((n) => /^[0-9]{3}_[a-z0-9_]+\.sql$/.test(n)).sort()) {
    const t = ler(`sql/${f}`);
    for (const m of t.matchAll(/CREATE\s+(?:OR\s+REPLACE\s+)?(?:(?:TEMP|TEMPORARY)\s+)?(?:RECURSIVE\s+)?VIEW\s+consulta\.([a-z_][a-z0-9_]*)[^;]*?\bAS\s+(SELECT\b[\s\S]*?);/gi)) {
      visoes.set(m[1].toLowerCase(), { arq: `sql/${f}`, colunas: colunasDoSelect(m[2]) });
    }
    if (/CREATE\s+(?:OR\s+REPLACE\s+)?(?:TABLE|FUNCTION|MATERIALIZED\s+VIEW|SEQUENCE)\s+(?:IF\s+NOT\s+EXISTS\s+)?consulta\./i.test(t)) {
      erro(`sql/${f}`, 'o esquema consulta só tem visões (trava 122)');
    }
  }
  if (visoes.size && !cfg) erro(lista, 'falta a lista das colunas da consulta livre (trava 122)');
  if (cfg) {
    const proibidas = new Set(cfg.proibidas || []);
    for (const [v, cols] of Object.entries(cfg.visoes || {})) {
      for (const c of cols) if (proibidas.has(c)) erro(lista, `a visão consulta.${v} lista a coluna proibida "${c}" (trava 122)`);
      if (!visoes.has(v)) erro(lista, `a visão consulta.${v} não existe nos sql/`);
    }
    const liberadas = cfg.expressoes_permitidas || {};
    for (const [v, { arq, colunas }] of visoes) {
      const permitidas = (cfg.visoes || {})[v];
      if (!permitidas) { erro(arq, `a visão consulta.${v} não está em ${lista} (trava 122)`); continue; }
      const nomes = colunas.map((c) => c.nome);
      if (nomes.join(',') !== permitidas.join(',')) {
        erro(arq, `as colunas de consulta.${v} (${nomes.join(', ')}) não batem com ${lista} (${permitidas.join(', ')}) (trava 122)`);
      }
      for (const { nome, expr } of colunas) {
        const ruins = nomesDaExpressao(expr).filter((n) => /numero|hmac|texto/.test(n) || proibidas.has(n));
        if (!ruins.length) continue;
        const livre = liberadas[`${v}.${nome}`];
        if (livre && normalizar(livre) === normalizar(expr)) continue;
        erro(arq, `a coluna ${nome} de consulta.${v} usa ${[...new Set(ruins)].join(', ')} na expressão (trava 122)`);
      }
    }
  }
}

// ---------- Resultado ----------
if (erros.length) {
  console.error(`verificar.mjs: ${erros.length} erro(s)\n`);
  for (const e of erros) console.error(`- ${e}`);
  process.exit(1);
}
console.log(`verificar.mjs: tudo certo (${markdown.length} documentos, ${decs.size} decisões, ${qs.size} questões em aberto, ${respondidas.size} respondidas).`);
