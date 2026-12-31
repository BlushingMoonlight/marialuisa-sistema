#!/usr/bin/env node
// fronteira.mjs: o contrato das APIs e a fronteira entre a Maria, a RXSync e a AVX (ADR 0026).
// O mesmo arquivo nos três repositórios, sem nada instalado além do Node 22; só o scripts/fronteira.json muda em cada um.
//
// Como rodar (na raiz): node scripts/fronteira.mjs            confere tudo; sai com 1 se achar erro
//                       node scripts/fronteira.mjs --lista    mostra o que foi achado, com a linha
//                       node scripts/fronteira.mjs --gravar   baixa a lista das violações conhecidas (nunca aumenta)
// No PR, a Action passa o BASE_SHA (com fetch-depth: 0). Sem ele, compara com a origin/main; sem ela, só avisa.
//
// O que confere:
//   1. cada contrato (OpenAPI 3.0 em JSON): o dono, a versão, cada $ref, e cada operação com o id, as respostas e onde está
//      feita (x-feito-em: o workflow, com o caminho e o método iguais, ou o arquivo);
//   2. o contrato contra o código: cada "prova" do fronteira.json lê uma lista no código e exige que seja igual à do contrato
//      (e o SQL novo que mexe numa lista dessas entra na prova: "exige_prova");
//   3. o contrato contra o da base: dentro da v1 só se acrescenta. Tirar, renomear, exigir campo novo ou apertar um limite é
//      erro: quebra quem já usa, e vira um arquivo v2;
//   4. a fronteira: preço, texto, regra ou nome de um negócio dentro do outro. O que já existia está em
//      scripts/fronteira_conhecidas.json e só pode diminuir; achado novo é erro. No SQL vale só a última definição de cada
//      função (arquivo aplicado nunca é editado) e, no PR, o que um SQL novo traz fora das funções. As regras cobrem as 6
//      classes (preço, link, etapa, regra, tabela e função), e a permitida tem motivo, prazo se for provisória, e uso;
//   5. quem envia prova quem é e cumpre o contrato, dos dois lados. Aqui, como dono: cada porta que recebe diz a prova que
//      pede, e o workflow a lê; a sem uso não atende. Aqui, como quem chama ("usa"): o envio leva a prova que o contrato do
//      outro pede, só o "recebido: true" vale como entregue, e as listas que o código manda cabem nas de lá, com o NOME de
//      cada campo do corpo ("monta": quem monta o corpo, no SQL). Nó que chama endereço montado na hora, ou que chama de
//      dentro do código, só o que está em "saidas_livres", com o motivo. O contrato do
//      outro é lido na main do repositório dele, que é público. Sem rede, essa parte só avisa.
//      Para conferir contra outro ramo: FRONTEIRA_PASTA=pasta, com um clone de cada repositório dentro.
import fs from 'node:fs'; import path from 'node:path'; import { execFileSync } from 'node:child_process';
import { fileURLToPath, pathToFileURL } from 'node:url';

const json = t => JSON.parse(t);
const ordenar = v => [...v].sort();

// ---------- O contrato ----------
export const apontar = (doc, ref) => ref.replace(/^#\/?/, '').split('/').filter(Boolean)
  .reduce((o, k) => (o == null ? undefined : o[k.replace(/~1/g, '/').replace(/~0/g, '~')]), doc);
const METODOS = ['get', 'post', 'put', 'patch', 'delete'];
export const operacoes = doc => Object.entries(doc.paths || {}).flatMap(([caminho, p]) =>
  METODOS.filter(m => p[m]).map(m => ({ chave: `${m.toUpperCase()} ${caminho}`, caminho, metodo: m, op: p[m] })));

export function conferirContrato(doc, nome, ler) {
  const e = [], erro = m => e.push(`${nome}: ${m}`);
  if (!/^3\.0\.\d+$/.test(doc.openapi || '')) erro('o "openapi" é 3.0.x');
  if (!/^\d+\.\d+\.\d+$/.test(doc.info?.version || '')) erro('falta a "info.version" (1.0.0)');
  const v = nome.match(/\.v(\d+)\.json$/)?.[1];
  if (!v) erro('o nome do arquivo termina com a versão: api.v1.json');
  else if ((doc.info?.version || '').split('.')[0] !== v) erro(`a "info.version" começa com ${v}, como o nome do arquivo`);
  if (!doc.info?.['x-dono']) erro('falta o "info.x-dono" (quem é o dono da API)');
  (function andar(o) {
    if (!o || typeof o !== 'object') return;
    if (typeof o.$ref === 'string' && (!o.$ref.startsWith('#/') || apontar(doc, o.$ref) === undefined)) erro(`o $ref ${o.$ref} não existe`);
    Object.values(o).forEach(andar);
  })(doc);
  const ids = new Set();
  for (const { chave, caminho, metodo, op } of operacoes(doc)) {
    e.push(...conferirQuemEnvia(doc, `${nome}: ${chave}`, op, ler));
    if (!op.operationId) erro(`${chave}: falta o operationId`);
    else if (ids.has(op.operationId)) erro(`${chave}: o operationId ${op.operationId} se repete`);
    ids.add(op.operationId);
    if (!Object.keys(op.responses || {}).length) erro(`${chave}: faltam as respostas`);
    const f = op['x-feito-em'];
    if (!f?.arquivo) { erro(`${chave}: falta o "x-feito-em" (o arquivo que atende)`); continue; }
    const t = ler(f.arquivo);
    if (t == null) { erro(`${chave}: o arquivo "${f.arquivo}" não existe`); continue; }
    if (!/^n8n\/.*\.json$/.test(f.arquivo)) continue;
    const w = json(t), hooks = w.nodes.filter(n => n.type === 'n8n-nodes-base.webhook');
    // O caminho que não pode ser escrito (a porta pública de endereço guardado) vale pelo x-caminho-guardado.
    const quer = f['caminho-guardado'] ? null : caminho.replace(/^\/webhook\//, '');
    if (!hooks.some(n => (quer === null || n.parameters.path === quer) && (n.parameters.httpMethod || 'GET').toLowerCase() === metodo)) {
      erro(`${chave}: o "${f.arquivo}" não tem o webhook ${metodo.toUpperCase()} ${quer ?? ''}`);
    }
    if (w.active !== true) erro(`${chave}: o "${f.arquivo}" está desligado no n8n`);
  }
  return e;
}

// ---------- Quem envia prova quem é ----------
// O que cada prova põe no pedido: o cabeçalho da chave ou o Authorization do token.
const cabecalhoDe = s => (s?.type === 'apiKey' && s.in === 'header' ? s.name : s?.type === 'http' ? 'authorization' : null)?.toLowerCase();
// As provas que uma porta aceita. O security não muda dentro da v1: a troca de prova vai no x-so-aceita (no lugar) ou no
// x-aceita-tambem (junto). A porta pública do site (security vazio) pede o cabeçalho obrigatório da origem.
export function provasDaPorta(doc, op) {
  const pede = op.security ?? doc.security ?? [], nomes = op['x-so-aceita'] || [...pede.flatMap(Object.keys), ...(op['x-aceita-tambem'] || [])];
  if (nomes.length) return nomes.map(n => cabecalhoDe(doc.components?.securitySchemes?.[n]));
  return (op.parameters || []).map(p => (p.$ref ? apontar(doc, p.$ref) : p)).filter(p => p?.in === 'header' && p.required).map(p => p.name.toLowerCase());
}
const campo = (doc, r, nome) => { let s = r?.$ref ? apontar(doc, r.$ref) : r; s = s?.content?.['application/json']?.schema; if (s?.$ref) s = apontar(doc, s.$ref);
  return Boolean(s && [s, ...(s.oneOf || []), ...(s.anyOf || [])].map(x => (x.$ref ? apontar(doc, x.$ref) : x)).some(x => x?.properties?.[nome])); };
const DEFINITIVOS = [400, 403, 404, 409, 410, 422];
function conferirQuemEnvia(doc, onde, op, ler) {
  const e = [], erro = m => e.push(`${onde}: ${m}`), arq = op['x-feito-em']?.arquivo, res = op.responses || {};
  if (op['x-sem-uso']) { if (!res[403]) erro('está sem uso (x-sem-uso), e a porta sem uso responde 403'); return e; }
  const provas = provasDaPorta(doc, op);
  if (!provas.length || provas.includes(undefined)) return [`${onde}: não diz como quem envia prova quem é (o security com a chave ou o token; na porta do site, o cabeçalho obrigatório da origem)`];
  if (arq && /^n8n\/.*\.json$/.test(arq) && ler(arq) != null) {
    const lido = pedacos({ tipo: 'n8n', caminhos: [arq] }, { listar: () => [arq], ler }).map(p => p.texto).join('\n').toLowerCase();
    for (const p of provas) if (!lido.includes(p)) erro(`o "${arq}" não lê o cabeçalho ${p}, que é a prova de quem envia`);
  }
  // A porta que recebe um fato (a que tem o 202): o recebido diz que entrou, e o erro definitivo se explica.
  if (res[202]) {
    for (const c of [200, 202]) if (res[c] && !campo(doc, res[c], 'recebido')) erro(`a resposta ${c} não traz o "recebido"`);
    for (const c of DEFINITIVOS) if (res[c] && !campo(doc, res[c], 'erro')) erro(`a resposta ${c}, definitiva, não traz o "erro"`);
  }
  return e;
}

// ---------- Dentro da v1, só acrescentar ----------
// "pedido": o que quem chama manda (exigir mais quebra). "resposta": o que quem chama lê (tirar quebra).
export function quebras(antes, depois) {
  const q = [];
  const res = (doc, s) => { let n = 0; while (s?.$ref && n++ < 20) s = apontar(doc, s.$ref); return s || {}; };
  const esquema = (a0, d0, onde, lado, pilha) => {
    const a = res(antes, a0), d = res(depois, d0), par = `${a0?.$ref || ''}|${d0?.$ref || ''}|${lado}`;
    if (par !== `||${lado}`) { if (pilha.includes(par)) return; pilha = [...pilha, par]; }
    if (a.type !== d.type) return q.push(`${onde}: o tipo mudou de ${a.type} para ${d.type}`);
    if (a.nullable && !d.nullable && lado === 'pedido') q.push(`${onde}: deixou de aceitar vazio (null)`);
    if (!a.nullable && d.nullable && lado === 'resposta') q.push(`${onde}: passou a poder vir vazio (null)`);
    if (lado === 'pedido') {
      if (d.enum && !a.enum) q.push(`${onde}: ganhou uma lista fechada`);
      for (const v of a.enum || []) if (d.enum && !d.enum.includes(v)) q.push(`${onde}: "${v}" deixou de ser aceito`);
      for (const [k, pior] of [['maxLength', (x, y) => y < x], ['maximum', (x, y) => y < x], ['maxItems', (x, y) => y < x], ['maxProperties', (x, y) => y < x],
        ['minLength', (x, y) => y > x], ['minimum', (x, y) => y > x], ['minItems', (x, y) => y > x], ['minProperties', (x, y) => y > x]]) {
        if (d[k] !== undefined && (a[k] === undefined || pior(a[k], d[k]))) q.push(`${onde}: o limite ${k} apertou`);
      }
      if (d.pattern !== undefined && d.pattern !== a.pattern) q.push(`${onde}: o formato (pattern) mudou`);
      if (a.additionalProperties !== false && d.additionalProperties === false) q.push(`${onde}: deixou de aceitar campo a mais`);
      for (const r of d.required || []) if (!(a.required || []).includes(r)) q.push(`${onde}.${r}: passou a ser obrigatório`);
    } else {
      if (a.enum && !d.enum) q.push(`${onde}: a lista fechada saiu`);
      for (const v of d.enum || []) if (a.enum && !a.enum.includes(v)) q.push(`${onde}: pode vir um valor novo, "${v}" (quem lê com lista fechada não conhece)`);
      for (const r of a.required || []) if (d.properties?.[r] && !(d.required || []).includes(r)) q.push(`${onde}.${r}: deixou de vir sempre`);
    }
    for (const [k, p] of Object.entries(a.properties || {})) {
      if (!d.properties?.[k]) q.push(`${onde}.${k}: o campo saiu`); else esquema(p, d.properties[k], `${onde}.${k}`, lado, pilha);
    }
    // O tipo de cada campo solto (additionalProperties com um esquema): mudar quebra dos dois lados; ganhar um, só no pedido.
    const solto = s => (s.additionalProperties && typeof s.additionalProperties === 'object' ? s.additionalProperties : null);
    if (solto(a) && solto(d)) esquema(solto(a), solto(d), `${onde}.*`, lado, pilha);
    else if (solto(a) ? lado === 'resposta' : solto(d) && a.additionalProperties !== false && lado === 'pedido') q.push(`${onde}: o tipo dos campos soltos mudou`);
    if (a.items && d.items) esquema(a.items, d.items, `${onde}[]`, lado, pilha);
    for (const c of ['oneOf', 'anyOf', 'allOf']) (a[c] || []).forEach((s, i) => (d[c]?.[i] ? esquema(s, d[c][i], `${onde}(${c} ${i + 1})`, lado, pilha) : q.push(`${onde}: saiu uma opção do ${c}`)));
  };
  const corpo = c => c?.content?.['application/json']?.schema;
  // O jeito de mandar a chave: o cabeçalho e o tipo. O texto que explica pode mudar.
  const jeito = s => s && JSON.stringify([s.type, s.in, s.name, s.scheme]);
  for (const [nome, s] of Object.entries(antes.components?.securitySchemes || {})) {
    if (jeito(s) !== jeito(depois.components?.securitySchemes?.[nome])) q.push(`a chave ${nome}: mudou o jeito de mandar (o cabeçalho ou o tipo)`);
  }
  const novas = new Map(operacoes(depois).map(o => [o.chave, o.op]));
  for (const { chave, op } of operacoes(antes)) {
    const n = novas.get(chave);
    if (!n) { q.push(`${chave}: a porta saiu`); continue; }
    if (op.operationId !== n.operationId) q.push(`${chave}: o operationId mudou`);
    if (JSON.stringify(op.security ?? antes.security) !== JSON.stringify(n.security ?? depois.security)) q.push(`${chave}: a chave pedida mudou`);
    const pa = corpo(res(antes, op.requestBody)), pd = corpo(res(depois, n.requestBody));
    if (pa && pd) esquema(pa, pd, `${chave}, pedido`, 'pedido', []); else if (pa || pd) q.push(`${chave}: o corpo do pedido ${pa ? 'saiu' : 'entrou'}`);
    const parA = (op.parameters || []).map(p => res(antes, p)), parD = (n.parameters || []).map(p => res(depois, p));
    for (const p of parD) { const a = parA.find(x => x.name === p.name && x.in === p.in); if (p.required && !a?.required) q.push(`${chave}: o parâmetro ${p.name} passou a ser obrigatório`);
      if (a) esquema(a.schema || {}, p.schema || {}, `${chave}, parâmetro ${p.name}`, 'pedido', []); }
    for (const p of parA) if (!parD.some(x => x.name === p.name && x.in === p.in)) q.push(`${chave}: o parâmetro ${p.name} saiu`);
    for (const [cod, r] of Object.entries(op.responses || {})) {
      if (!n.responses?.[cod]) { q.push(`${chave}: a resposta ${cod} saiu`); continue; }
      const ra = corpo(res(antes, r)), rd = corpo(res(depois, n.responses[cod]));
      if (ra && rd) esquema(ra, rd, `${chave}, resposta ${cod}`, 'resposta', []); else if (ra) q.push(`${chave}, resposta ${cod}: o corpo saiu`);
    }
  }
  return q;
}

// ---------- O que está valendo no código ----------
// Tira os comentários do SQL ("--" e "/* */") sem mexer no que está entre aspas, e mantém as linhas. O corpo entre $...$ é
// lido como código, não como texto: os comentários de dentro da função também saem.
export function semComentario(t) {
  return t.replace(/'(?:[^']|'')*'|--[^\n]*|\/\*[\s\S]*?\*\//g, m => (m[0] === "'" ? m : m.replace(/[^\n]/g, ' ')));
}
// As funções de um SQL já sem comentário: o nome, o corpo inteiro e onde começa.
export function funcoes(t) {
  const r = [], re = /CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+([\w."]+)\s*\(/gi; let m;
  while ((m = re.exec(t))) {
    const aspas = t.slice(m.index).match(/\bAS\s+(\$\w*\$)/i); if (!aspas) continue;
    const ini = m.index + aspas.index + aspas[0].length, fim = t.indexOf(aspas[1], ini); if (fim < 0) continue;
    r.push({ nome: m[1].replace(/"/g, ''), corpo: t.slice(m.index, fim), ini: m.index, fim: fim + aspas[1].length }); re.lastIndex = fim;
  }
  return r;
}
// Quantos argumentos há na lista que abre em i: a mesma função com outra lista é outra função.
function argumentos(t, i) {
  let fundo = 0, n = 0, vazio = true;
  for (const c of t.slice(i).matchAll(/'(?:[^']|'')*'|[(),]|[^\s(),']+/g)) {
    if (c[0] === '(') { if (fundo++) vazio = false; } else if (c[0] === ')') { if (!--fundo) break; } else if (c[0] === ',' && fundo === 1) n++; else vazio = false;
  }
  return vazio ? 0 : n + 1;
}
const linhaDe = (t, i) => t.slice(0, i).split('\n').length;

// Cada escopo é lido uma vez por repositório: as regras, as provas e as listas usam os mesmos pedaços.
const lidos = new WeakMap();
export function pedacos(escopo, repo) {
  if (!lidos.has(repo)) lidos.set(repo, new Map());
  const m = lidos.get(repo), k = JSON.stringify(escopo); if (!m.has(k)) m.set(k, lerPedacos(escopo, repo));
  return m.get(k);
}
function lerPedacos(escopo, { listar, ler, novos }) {
  const arquivos = listar().filter(f => (escopo.caminhos || []).some(c => (c.endsWith('/') ? f.startsWith(c) : f === c))
    && (!escopo.extensoes || escopo.extensoes.some(x => f.endsWith(x))) && !(escopo.menos || []).some(c => f.startsWith(c)));
  if (escopo.tipo === 'texto') return arquivos.map(f => ({ onde: f, arquivo: f, linha: 1, texto: ler(f) }));
  if (escopo.tipo === 'n8n') {
    return arquivos.filter(f => f.endsWith('.json')).flatMap(f => (json(ler(f)).nodes || []).filter(n => !/stickyNote$/.test(n.type)).map(n => {
      const ts = []; (function andar(v) { if (typeof v === 'string') ts.push(v); else if (v && typeof v === 'object') Object.values(v).forEach(andar); })(n.parameters);
      // O comentário de linha inteira do código e do SQL do nó não conta; o prompt e o texto contam.
      const texto = ts.join('\n').split('\n').map(l => (/^\s*(\/\/|--)/.test(l) ? '' : l)).join('\n');
      return { onde: `${path.basename(f).slice(0, 2)}: ${n.name}`, arquivo: f, linha: null, texto };
    }));
  }
  if (escopo.tipo === 'sql') {
    const ultima = new Map(), fora = [];
    for (const f of arquivos.filter(x => /\/\d{3}_[^/]*\.sql$/.test(x)).sort()) {
      const t = semComentario(ler(f)), fs_ = funcoes(t);
      // Na ordem do arquivo: a função que sai com DROP e não volta deixa de valer.
      const atos = fs_.map(x => ({ i: x.ini, f: x }));
      for (const m of t.matchAll(/DROP\s+FUNCTION\s+(?:IF\s+EXISTS\s+)?([\w.]+)\s*(\(?)/gi)) atos.push({ i: m.index, sai: m[1], n: m[2] ? argumentos(t, m.index + m[0].length - 1) : null });
      for (const a of atos.sort((x, y) => x.i - y.i)) {
        if (a.sai) { for (const k of [...ultima.keys()]) if (a.n === null ? k.startsWith(`${a.sai}/`) : k === `${a.sai}/${a.n}`) ultima.delete(k); }
        else ultima.set(`${a.f.nome}/${argumentos(a.f.corpo, a.f.corpo.indexOf('('))}`, { onde: a.f.nome, arquivo: f, linha: linhaDe(t, a.f.ini), texto: a.f.corpo });
      }
      if (novos?.has(f)) {
        let resto = t; for (const x of fs_) resto = resto.slice(0, x.ini) + resto.slice(x.ini, x.fim).replace(/[^\n]/g, ' ') + resto.slice(x.fim);
        resto = resto.replace(/COMMENT\s+ON\s[^;']*?\sIS\s+'(?:[^']|'')*'/gi, m => m.replace(/[^\n]/g, ' '));   // o COMMENT é documentação
        fora.push({ onde: `${f} (fora das funções)`, arquivo: f, linha: 1, texto: resto });
      }
    }
    return [...ultima.values(), ...fora];
  }
  throw new Error(`escopo desconhecido: ${escopo.tipo}`);
}

const permite = (x, a) => x.regra === a.regra && new RegExp(x.onde, 'u').test(a.onde) && (!x.achado || x.achado === a.achado);
export function procurar(cfg, repo) {
  const achados = [], doEscopo = n => { if (!cfg.escopos[n]) throw new Error(`o escopo "${n}" não existe`); return pedacos(cfg.escopos[n], repo); };
  for (const r of cfg.regras) for (const e of r.escopos) for (const p of doEscopo(e)) for (const m of p.texto.matchAll(new RegExp(r.procura, r.sinais ?? 'giu'))) {
    const achado = m[0].replace(/\s+/g, ' ').trim().toLowerCase();
    if ((cfg.permitidas || []).some(x => permite(x, { regra: r.id, onde: p.onde, achado }))) continue;
    achados.push({ regra: r.id, onde: p.onde, achado, arquivo: p.arquivo, lugar: p.linha === null ? `${p.arquivo}, no nó, linha ${linhaDe(p.texto, m.index)}` : `${p.arquivo}:${p.linha + linhaDe(p.texto, m.index) - 1}` });
  }
  return achados;
}
const chaveDe = x => [x.regra, x.onde, x.achado].join(' | ');
export const contar = achados => { const m = new Map(); for (const a of achados) m.set(chaveDe(a), (m.get(chaveDe(a)) || 0) + 1); return m; };

// O texto de um lugar do código: uma função do SQL, um nó do n8n (com o nome da credencial, que diz o cabeçalho) ou um arquivo.
function lugar(o, cfg, repo) {
  if (o.funcao) return pedacos(cfg.escopos[o.escopo || 'sql'], repo).filter(p => p.onde === o.funcao).map(p => p.texto).join('\n') || undefined;
  if (!o.no) return repo.ler(o.arquivo) ?? undefined;
  const t = pedacos({ tipo: 'n8n', caminhos: [o.arquivo] }, repo).find(p => p.onde.endsWith(`: ${o.no}`))?.texto;
  return t === undefined ? t : `${t}\n${Object.values(json(repo.ler(o.arquivo)).nodes.find(n => n.name === o.no).credentials || {}).map(c => c.name).join('\n')}`;
}
const nomeDe = o => o.funcao || (o.no ? `${o.arquivo}, ${o.no}` : o.arquivo) || `o escopo ${o.escopo}`;
// Lê uma lista no código, somando os lugares: com "lista", os textos entre aspas dentro do pedaço que a expressão captura; com
// "procura", o que ela captura cada vez que aparece (no lugar ou no escopo inteiro).
export function listaDoCodigo(onde, cfg, repo, separador) {
  const itens = new Set();
  for (const o of onde) {
    const ts = o.funcao || o.arquivo ? [lugar(o, cfg, repo)] : pedacos(cfg.escopos[o.escopo], repo).map(p => p.texto);
    if (o.procura) {
      const achou = ts.flatMap(t => [...(t ?? '').matchAll(new RegExp(o.procura, 'gsu'))].map(m => m[1]));
      if (!achou.length) throw new Error(`não achei a lista em ${nomeDe(o)}`);
      for (const x of achou) itens.add(x); continue;
    }
    const m = ts[0]?.match(new RegExp(o.lista, 'su'));
    if (!m) throw new Error(`não achei a lista em ${nomeDe(o)}`);
    // Com o separador, a lista vem sem aspas (o array do Postgres: '{a,b}').
    for (const x of separador ? m[1].split(separador) : [...m[1].matchAll(/['"]([^'"]+)['"]/g)].map(y => y[1])) itens.add(x.trim());
  }
  return ordenar(itens);
}
// Uma lista do contrato, pelo ponteiro: os itens ou as chaves. "vivos" tira os que o x-sem-uso ao lado marca.
export function listaEm(doc, ponto, vivos = false) {
  const v = apontar(doc, `#${ponto}`); if (v == null) throw new Error(`#${ponto} não existe no contrato`);
  const fora = vivos ? Object.keys(apontar(doc, `#${ponto.replace(/\/[^/]+$/, '')}`)?.['x-sem-uso'] || {}) : [];
  return ordenar((Array.isArray(v) ? v : Object.keys(v)).filter(x => x !== null && !fora.includes(x)));
}

// ---------- Os campos do corpo ----------
// Os pedaços separados por vírgula de uma lista entre parênteses que abre em i, sem contar o que está entre aspas ou dentro de outra.
function partes(t, i) {
  const r = []; let fundo = 0, ini = i + 1;
  for (const c of t.slice(i).matchAll(/'(?:[^']|'')*'|[()[\],]/g)) {
    const k = c[0], onde = i + c.index;
    if (k === '(' || k === '[') fundo++;
    else if (k === ')' || k === ']') { if (!--fundo) { if (t.slice(ini, onde).trim()) r.push(t.slice(ini, onde).trim()); return { itens: r, fim: onde + 1 }; } }
    else if (k === ',' && fundo === 1) { r.push(t.slice(ini, onde).trim()); ini = onde + 1; }
  }
  return { itens: r, fim: t.length };
}
// Os objetos JSON que um pedaço de SQL monta (jsonb_build_object e o texto '{...}'), por fora; cada um com as chaves e os objetos de dentro.
export function objetosDoSql(t) {
  const r = [], re = /jsonb?_build_object\s*\(|'(\{(?:[^']|'')*\})'/gi; let m;
  while ((m = re.exec(t))) {
    if (m[1] !== undefined) {
      let v; try { v = json(m[1].replace(/''/g, "'")); } catch { continue; }   // '{a,b}' é lista do Postgres
      const doJson = o => new Map(Object.entries(o).map(([k, x]) => [k, x && typeof x === 'object' ? [x].flat().filter(y => y && typeof y === 'object').map(doJson) : []]));
      r.push(doJson(v)); continue;
    }
    const { itens, fim } = partes(t, m.index + m[0].length - 1), o = new Map(); re.lastIndex = fim;
    for (let i = 0; i < itens.length; i += 2) o.set(itens[i].match(/^'([^']*)'(?:::text)?$/)?.[1] ?? `(${itens[i].slice(0, 40)})`, objetosDoSql(itens[i + 1] || ''));
    r.push(o);
  }
  return r;
}
// As propriedades de um lugar do contrato. O campo livre com a lista por tipo ao lado (x-dados) vale pela soma dela.
const semRef = (doc, s) => { let n = 0; while (s?.$ref && n++ < 20) s = apontar(doc, s.$ref); return s || {}; };
function campos(doc, s0) {
  const s = semRef(doc, s0);
  if (s.items) return campos(doc, s.items);
  if (s['x-dados']) return new Map(Object.values(s['x-dados']).flat().map(k => [k, {}]));
  const m = new Map(Object.entries(s.properties || {})); for (const c of ['oneOf', 'anyOf', 'allOf']) for (const x of s[c] || []) for (const [k, v] of campos(doc, x) || []) m.set(k, v);
  return m.size ? m : null;
}
const aninhados = (doc, s0, visto = new Set()) => { const s = semRef(doc, s0); if (visto.has(s)) return []; visto.add(s); const m = campos(doc, s); return m ? [m, ...[...m.values()].flatMap(v => aninhados(doc, v, visto))] : []; };
// O que sobra num objeto para ele caber num lugar do contrato; o de dentro cabe no campo dele.
const sobras = (doc, o, m, mais) => [...o].flatMap(([k, dentro]) => {
  if (!m.has(k)) return mais.includes(k) ? [] : [k];
  const d = campos(doc, m.get(k)); return dentro.flatMap(x => (d ? sobras(doc, x, d, mais) : [...x.keys()])).map(y => `${k}.${y}`);
});
// Quem monta o corpo só usa os campos do contrato. O objeto que embrulha o corpo ({id, corpo}) vale pelo corpo.
export function conferirCorpo(m, doc, cfg, repo) {
  const erros = [], lugares = [m.cabe_em].flat().flatMap(p => { const s = apontar(doc, `#${p}`); if (!s) erros.push(`#${p} não existe no contrato`); return s ? aninhados(doc, s) : []; }), nomes = new Set(lugares.flatMap(x => [...x.keys()]));
  for (const o of m.onde) {
    let ts;
    if (o.chamada) ts = pedacos(cfg.escopos[o.escopo], repo).filter(p => p.onde !== o.chamada).flatMap(p => [...p.texto.matchAll(new RegExp(`\\b${o.chamada.replace('.', '\\.')}\\s*\\(`, 'g'))].map(c => partes(p.texto, c.index + c[0].length - 1).itens.join(', ')));
    else ts = [lugar(o, cfg, repo)];
    if (ts[0] === undefined) { erros.push(`não achei quem monta o corpo (${o.chamada || nomeDe(o)})`); continue; }
    const quem = o.chamada ? `quem chama a ${o.chamada}` : nomeDe(o);
    for (const t of ts) {
      if (/\b(?:row_to_json|jsonb?_object_agg|jsonb?_populate_record)\s*\(|\bto_jsonb?\s*\(\s*(?!v_)[a-z_]\w*(?:\.\*)?\s*\)/i.test(t)) erros.push(`${quem}: monta o corpo com a linha inteira de uma tabela; escreva campo por campo`);
      for (const c of t.matchAll(/jsonb_(?:set|insert)\s*\([^;]*?'\{([^{}']*)\}'/gi)) for (const k of c[1].split(',').map(x => x.trim())) if (!nomes.has(k)) erros.push(`${quem}: põe o campo "${k}", que não está no contrato`);
      for (const fora of objetosDoSql(t).filter(x => !o.so_no_corpo || x.has('corpo'))) for (const x of fora.has('corpo') ? fora.get('corpo') : [fora]) {
        const s = lugares.map(l => sobras(doc, x, l, m.a_mais || [])).sort((a, b) => a.length - b.length)[0] || [...x.keys()];
        if (s.length) erros.push(`${quem}: põe o campo "${s.join('", "')}", que não está no contrato`);
      }
    }
  }
  return [...new Set(erros)];
}
// O nó que manda não muda o corpo que o banco montou: vai o $json.corpo, inteiro, e nenhum nó antes dele acrescenta campo.
function corpoIntacto(arquivo, no, repo, sabe) {
  const e = [], w = json(repo.ler(arquivo)), n = w.nodes.find(x => x.name === no);
  if (n.parameters?.sendBody && n.parameters.jsonBody !== '={{ JSON.stringify($json.corpo) }}') e.push(`${arquivo}, ${no}: o corpo não é o $json.corpo como o banco montou`);
  const antes = new Set([no]);
  for (let n0 = 0; n0 !== antes.size;) { n0 = antes.size; for (const [de, s] of Object.entries(w.connections || {})) if (Object.values(s).flat(2).some(c => c && antes.has(c.node))) antes.add(de); }
  for (const x of w.nodes.filter(y => antes.has(y.name))) {
    const t = pedacos({ tipo: 'n8n', caminhos: [arquivo] }, repo).find(p => p.onde.endsWith(`: ${x.name}`))?.texto || '';
    if (/\.\.\.\s*\(?[\w.$]*\bcorpo\b|\bcorpo\b(?:\.\w+|\[[^\]]+\])\s*=(?!=)|Object\.assign\([^)]*\bcorpo\b|\bcorpo\s*\|\|/.test(t)) e.push(`${arquivo}, ${x.name}: muda o corpo depois de montado`);
    for (const c of t.matchAll(/\bcorpo:\s*\{([^}]*)\}/g)) for (const k of c[1].matchAll(/(?:^|,)\s*['"]?(\w+)['"]?\s*(?=:|,|$)/g)) if (sabe && !sabe.has(k[1])) e.push(`${arquivo}, ${x.name}: põe o campo "${k[1]}", que não está no contrato`);
  }
  return e;
}
// O nó que chama um endereço que não se lê (uma variável) ou chama de dentro do código: só o que está em "saidas_livres".
const CHAMA_NO_CODIGO = /\bhttpRequest(?:WithAuthentication)?\b\s*(?:\.call\s*)?\(|\bfetch\s*\(|\baxios\b|\bXMLHttpRequest\b|require\(\s*['"](?:node:)?(?:https?|http2|net|tls|undici|child_process)['"]|\bimport\s*\(/;
export function saidas(cfg, repo) {
  const r = []; if (!cfg.saidas_livres) return r;
  for (const f of repo.listar().filter(x => /^n8n\/.*\.json$/.test(x))) for (const n of json(repo.ler(f)).nodes || []) {
    const url = String(n.parameters?.url ?? ''), http = /httpRequest/i.test(n.type);
    const como = http && !/^=?https?:\/\/[a-z0-9.-]+(?:[/?]|$)/i.test(url) ? 'chama um endereço montado na hora' : CHAMA_NO_CODIGO.test(JSON.stringify(n.parameters || {}).replace(/\\"/g, '"')) ? 'chama de dentro do código' : null;
    if (como) r.push({ onde: `${path.basename(f).slice(0, 2)}: ${n.name}`, arquivo: f, no: n.name, como });
  }
  return r;
}

// ---------- O que este repositório manda ao outro ----------
// "contratos" traz o contrato do outro (null: sem rede). Sem ele, só o que se vê daqui é conferido.
export function conferirUso(cfg, repo, contratos) {
  const erros = [], avisos = [];
  for (const u of cfg.usa || []) {
    const nome = `${u.projeto}/${u.contrato}`, doc = contratos?.[nome];
    if (!doc) avisos.push(`não li o ${nome} (sem rede?): conferi só o que se vê daqui`);
    for (const p of u.portas) {
      const erro = m => erros.push(`${p.porta}, do ${u.projeto}: ${m}`);
      for (const o of p.quem_envia) {
        const t = lugar(o, cfg, repo);
        if (t === undefined) erro(`não achei quem envia (${nomeDe(o)})`); else if (!t.toLowerCase().includes(p.prova.toLowerCase())) erro(`${nomeDe(o)} envia sem a prova (${p.prova})`);
      }
      let codigos = [];
      if (p.resposta) {
        const le = re => p.resposta.entregue.some(o => re.test(lugar(o, cfg, repo) || ''));
        if (!le(/recebido/)) erro('quem lê a resposta não olha o "recebido": só 2xx com recebido = true é entregue');
        if (!le(/->>?\s*'erro'|\.erro\b/)) erro('quem lê a resposta não olha o "erro": sem ele no corpo, nenhum código é definitivo');
        const o = p.resposta.definitivos, m = lugar(o, cfg, repo)?.match(new RegExp(o.lista, 'su'));
        if (!m) erro(`não achei os códigos definitivos em ${nomeDe(o)}`); else codigos = m[1].match(/\d{3}/g).map(Number);
        for (const c of codigos) if (!DEFINITIVOS.includes(c)) erro(`${c} não é definitivo (só ${DEFINITIVOS.join(', ')}): o fato se perderia`);
      }
      const sabe = doc && p.monta ? new Set([p.monta.cabe_em].flat().flatMap(x => aninhados(doc, apontar(doc, `#${x}`) || {})).flatMap(m => [...m.keys()])) : null;
      for (const o of p.quem_envia) if (o.no && lugar(o, cfg, repo) !== undefined) for (const x of corpoIntacto(o.arquivo, o.no, repo, sabe)) erros.push(x);
      const listas = (p.listas || []).map(l => { try { return { ...l, daqui: listaDoCodigo(l.onde, cfg, repo) }; } catch (x) { erro(`lista "${l.nome}": ${x.message}`); return null; } }).filter(Boolean);
      if (!doc) continue;
      const op = operacoes(doc).find(x => x.chave === p.porta)?.op;
      if (!op) { erro('a porta não está no contrato dele'); continue; }
      if (op['x-sem-uso']) erro(`a porta está sem uso (${op['x-sem-uso']})`);
      const provas = provasDaPorta(doc, op); if (!provas.includes(p.prova.toLowerCase())) erro(`o contrato pede ${provas.join(' ou ')}, e aqui vai ${p.prova}`);
      if (op.responses?.[202] && !p.resposta) erro('é a entrega de um fato (tem o 202): diga em "resposta" quem lê o recebido e os códigos definitivos');
      if (p.monta) for (const x of conferirCorpo(p.monta, doc, cfg, repo)) erro(x); else if (p.quem_envia.some(o => o.no)) erro('diga em "monta" quem monta o corpo, para conferir o nome de cada campo');
      for (const l of listas) try {
        const sobra = l.cabe_em ? l.daqui.filter(x => !listaEm(doc, l.cabe_em, true).includes(x)) : [], falta = l.tem_de_ter ? listaEm(doc, l.tem_de_ter).filter(x => !l.daqui.includes(x)) : [];
        if (sobra.length) erro(`lista "${l.nome}": o código manda e o contrato dele não aceita: ${sobra.join(', ')}`);
        if (falta.length) erro(`lista "${l.nome}": o contrato dele exige e o código não manda: ${falta.join(', ')}`);
      } catch (x) { erro(`lista "${l.nome}": ${x.message}`); }
    }
    // O nó que cita o endereço do outro (no pedido, no código ou numa variável) e não está em nenhuma porta: ninguém confere o que ele manda.
    const dito = new Set(u.portas.flatMap(p => p.quem_envia.map(o => `${o.arquivo}|${o.no}`)));
    if (u.enderecos) for (const f of repo.listar().filter(x => /^n8n\/.*\.json$/.test(x))) for (const n of json(repo.ler(f)).nodes || []) {
      if (!/stickyNote$/.test(n.type) && !/\.webhook$/.test(n.type) && new RegExp(u.enderecos, 'iu').test(JSON.stringify(n.parameters || {})) && !dito.has(`${f}|${n.name}`)) erros.push(`${f}, ${n.name}: chama o ${u.projeto} e não está no "usa" do scripts/fronteira.json`);
    }
  }
  // O endereço montado na hora e a chamada de dentro do código: o que não está em "saidas_livres" é erro, também quando o nó é de uma porta acima.
  const livres = cfg.saidas_livres || [], achadas = saidas(cfg, repo);
  for (const s of achadas) if (!livres.some(x => x.nos.includes(s.onde))) erros.push(`${s.arquivo}, ${s.no}: ${s.como}. Escreva o endereço no nó, ou ponha o nó em "saidas_livres" (scripts/fronteira.json), com o motivo`);
  for (const x of livres) { if (!x.motivo) erros.push(`saidas_livres "${x.nos[0]}": falta o motivo`); for (const n of x.nos) if (!achadas.some(s => s.onde === n)) erros.push(`saidas_livres: "${n}" não chama mais assim. Tire o nome`); }
  return { erros, avisos };
}
const CLASSES = ['preco', 'link', 'etapa', 'regra', 'tabela', 'funcao'];

// ---------- A conferência ----------
export function conferir({ cfg, conhecidas, repo, base, contratos, hoje = new Date().toISOString().slice(0, 10) }) {
  const erros = [], avisos = [];
  for (const c of cfg.contratos) {
    const t = repo.ler(c); if (t == null) { erros.push(`${c}: não existe`); continue; }
    let doc; try { doc = json(t); } catch (x) { erros.push(`${c}: JSON inválido (${x.message})`); continue; }
    erros.push(...conferirContrato(doc, c, repo.ler));
    const velho = base?.ler(c); if (velho) erros.push(...quebras(json(velho), doc).map(q => `${c}: ${q}. Dentro da mesma versão só se acrescenta; isto pede um arquivo v2 (ADR 0026)`));
  }
  if (base?.ler('scripts/fronteira.json')) {
    for (const c of json(base.ler('scripts/fronteira.json')).contratos) if (!cfg.contratos.includes(c) && (!cfg.sairam?.[c] || repo.ler(c) != null)) erros.push(`${c}: o contrato saiu da lista; ele sai só quando ninguém mais usa a versão, com o arquivo apagado e o motivo em "sairam" (ADR 0026)`);
  }
  for (const p of cfg.provas || []) {
    try {
      const [arq, ponto] = p.igual_a.split('#'), codigo = listaDoCodigo(p.onde, cfg, repo, p.separador), contrato = listaEm(json(repo.ler(arq)), ponto);
      const so = (a, b) => a.filter(x => !b.includes(x));
      if (so(codigo, contrato).length) erros.push(`prova "${p.nome}": está no código e falta no contrato: ${so(codigo, contrato).join(', ')}`);
      if (so(contrato, codigo).length) erros.push(`prova "${p.nome}": está no contrato e o código não aceita: ${so(contrato, codigo).join(', ')}`);
    } catch (x) { erros.push(`prova "${p.nome}": ${x.message}`); }
  }
  // O corpo que este repositório monta para o contrato dele (o que ele responde ou manda no formato dele).
  for (const m of cfg.monta || []) for (const x of conferirCorpo(m, json(repo.ler(m.contrato)), cfg, repo)) erros.push(`corpo "${m.nome}": ${x}`);
  // O SQL novo que mexe numa lista que a prova lê de arquivos: sem entrar na prova, o contrato ficaria velho sem ninguém ver.
  for (const x of cfg.exige_prova || []) {
    const lidos = new Set((cfg.provas || []).find(p => p.nome === x.prova)?.onde.map(o => o.arquivo));
    for (const f of repo.novos || []) if (f.endsWith('.sql') && !lidos.has(f) && new RegExp(x.procura, 'iu').test(semComentario(repo.ler(f)))) erros.push(`${f}: ${x.porque}`);
  }
  const uso = conferirUso(cfg, repo, contratos); erros.push(...uso.erros); avisos.push(...uso.avisos);
  for (const c of CLASSES) if (!cfg.regras.some(r => r.classes?.includes(c)) && !cfg.sem_classe?.[c]) erros.push(`scripts/fronteira.json: nenhuma regra cobre "${c}" do outro negócio (as classes da regra, ou o motivo em "sem_classe")`);
  // A permitida é a exceção escrita: com o motivo, dentro do prazo e ainda usada.
  const todos = cfg.permitidas?.length ? procurar({ ...cfg, permitidas: [] }, repo) : [];
  for (const x of cfg.permitidas || []) {
    const quem = `permitida "${x.regra}, ${x.onde}${x.achado ? `, ${x.achado}` : ''}"`;
    if (!x.motivo) erros.push(`${quem}: falta o motivo`);
    if (x.ate && x.ate < hoje) erros.push(`${quem}: o prazo acabou em ${x.ate}. Tire o que ela permite, e ela junto`);
    if (!todos.some(a => permite(x, a))) erros.push(`${quem}: não permite mais nada. Tire a linha`);
  }
  const achados = procurar(cfg, repo), agora = contar(achados), lista = new Map(conhecidas.map(x => [chaveDe(x), x.vezes]));
  const regra = id => cfg.regras.find(r => r.id === id);
  for (const [k, n] of agora) if (n > (lista.get(k) || 0)) {
    const a = achados.filter(x => chaveDe(x) === k), r = regra(a[0].regra);
    erros.push(`${a.map(x => x.lugar).join(', ')} (${a[0].onde}): "${a[0].achado}". ${r.porque} ${r.conserto}`);
  }
  for (const [k, n] of lista) if ((agora.get(k) || 0) < n) avisos.push(`já saiu e continua na lista: ${k}. Rode "node scripts/fronteira.mjs --gravar"`);
  const antes = base?.ler('scripts/fronteira_conhecidas.json');
  if (antes) {
    const m = new Map(json(antes).conhecidas.map(x => [chaveDe(x), x.vezes]));
    for (const [k, n] of lista) if (n > (m.get(k) || 0)) erros.push(`scripts/fronteira_conhecidas.json: a lista só diminui, e "${k}" aumentou`);
  }
  return { erros, avisos, achados };
}

// ---------- O repositório de verdade ----------
export function repositorio(raiz) {
  const git = (...a) => execFileSync('git', a, { cwd: raiz, encoding: 'utf8', maxBuffer: 1 << 28, stdio: ['ignore', 'pipe', 'ignore'] });
  const pular = new Set(['.git', 'node_modules', '_site']);
  let todos; const listar = () => (todos ??= (function andar(d) {
    return fs.readdirSync(path.join(raiz, d), { withFileTypes: true }).flatMap(e => (pular.has(e.name) ? [] : e.isDirectory() ? andar(path.posix.join(d, e.name)) : e.isFile() ? [path.posix.join(d, e.name)] : []));
  })('').sort());
  const ler = f => { try { return fs.readFileSync(path.join(raiz, f), 'utf8'); } catch { return null; } };
  let ref = null;
  for (const r of [process.env.BASE_SHA, 'origin/main']) { if (!r) continue; try { ref = git('merge-base', r, 'HEAD').trim(); break; } catch { /* a base não está no clone */ } }
  if (!ref) return { repo: { listar, ler, novos: null }, base: null };
  const antes = new Set(git('ls-tree', '-r', '--name-only', '-z', ref).split('\0'));
  return { repo: { listar, ler, novos: new Set(listar().filter(f => !antes.has(f))) },
    base: { ler: f => (antes.has(f) ? git('show', `${ref}:${f}`) : null) } };
}

// O contrato do outro, da main dele ou da FRONTEIRA_PASTA. Não achar o arquivo é erro; não ter rede devolve null.
async function lerContratos(cfg) {
  const r = {};
  for (const u of cfg.usa || []) {
    const nome = `${u.projeto}/${u.contrato}`, pasta = process.env.FRONTEIRA_PASTA;
    if (pasta) { r[nome] = json(fs.readFileSync(path.join(pasta, u.projeto.split('/')[1], u.contrato), 'utf8')); continue; }
    r[nome] = null;
    for (let n = 0; n < 3 && !r[nome]; n++) {
      let s; try { s = await fetch(`https://raw.githubusercontent.com/${u.projeto}/main/${u.contrato}`, { signal: AbortSignal.timeout(10000) }); if (s.ok) r[nome] = await s.json(); } catch { continue; }
      if (s.status === 404) throw new Error(`o contrato ${nome} não existe na main de lá`);
    }
  }
  return r;
}

if (process.argv[1] && import.meta.url === pathToFileURL(fs.realpathSync(process.argv[1])).href) {
  const raiz = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..'), { repo, base } = repositorio(raiz);
  // Na Action do PR, sem a base não há como provar que nada quebrou: é erro, não aviso.
  if (process.env.BASE_SHA && !base) { console.error('Não achei a base do PR no clone (falta o fetch-depth: 0).'); process.exit(1); }
  const cfg = json(repo.ler('scripts/fronteira.json')), LISTA = 'scripts/fronteira_conhecidas.json';
  const guardada = json(repo.ler(LISTA) || '{"conhecidas": null}');
  if (process.argv.includes('--gravar')) {
    const agora = contar(procurar(cfg, repo)), primeira = guardada.conhecidas === null;
    const nova = primeira ? [...agora].map(([k, vezes]) => { const [regra, onde, achado] = k.split(' | '); return { regra, onde, achado, vezes }; }).sort((a, b) => chaveDe(a).localeCompare(chaveDe(b)))
      : guardada.conhecidas.map(x => ({ ...x, vezes: Math.min(x.vezes, agora.get(chaveDe(x)) || 0) })).filter(x => x.vezes);
    const leia = guardada._leia || 'As violações da fronteira que já existiam quando o conferidor entrou (ADR 0026). Só diminui: tirou uma, rode node scripts/fronteira.mjs --gravar no mesmo PR.';
    fs.writeFileSync(path.join(raiz, LISTA), `{\n  "_leia": ${JSON.stringify(leia)},\n  "conhecidas": [\n${nova.map(x => `    ${JSON.stringify(x)}`).join(',\n')}\n  ]\n}\n`);
    console.log(`A lista ficou com ${nova.length} linhas (${nova.reduce((s, x) => s + x.vezes, 0)} achados).`); process.exit(0);
  }
  const { erros, avisos, achados } = conferir({ cfg, conhecidas: guardada.conhecidas || [], repo, base, contratos: await lerContratos(cfg) });
  if (process.argv.includes('--lista')) for (const a of achados) console.log(`${a.regra} | ${a.onde} | ${a.achado} | ${a.lugar}`);
  if (!base) console.log('Aviso: sem a base (a origin/main não está no clone), não comparei o contrato nem a lista com os de antes.');
  for (const a of avisos) console.log(`Aviso: ${a}`);
  if (erros.length) { console.error(`\nA fronteira tem ${erros.length} problema(s):`); for (const e of erros) console.error(`- ${e}`); process.exit(1); }
  console.log(`Fronteira: tudo certo (${cfg.contratos.length} contrato(s), ${(cfg.provas || []).length} prova(s), ${(cfg.usa || []).reduce((s, u) => s + u.portas.length, 0)} porta(s) dos outros, ${achados.length} achado(s) na lista das conhecidas).`);
}
