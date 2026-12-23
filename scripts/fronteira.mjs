#!/usr/bin/env node
// fronteira.mjs: o contrato das APIs e a fronteira entre a Maria, a RXSync e a AVX (ADR 0026 do saas-standards).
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
//      função (arquivo aplicado nunca é editado) e, no PR, o que um SQL novo traz fora das funções.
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
const linhaDe = (t, i) => t.slice(0, i).split('\n').length;

export function pedacos(escopo, { listar, ler, novos }) {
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
      for (const m of t.matchAll(/DROP\s+FUNCTION\s+(?:IF\s+EXISTS\s+)?([\w.]+)/gi)) atos.push({ i: m.index, sai: m[1] });
      for (const a of atos.sort((x, y) => x.i - y.i)) {
        if (a.sai) ultima.delete(a.sai); else ultima.set(a.f.nome, { onde: a.f.nome, arquivo: f, linha: linhaDe(t, a.f.ini), texto: a.f.corpo });
      }
      if (novos?.has(f)) {
        let resto = t; for (const x of fs_) resto = resto.slice(0, x.ini) + resto.slice(x.ini, x.fim).replace(/[^\n]/g, ' ') + resto.slice(x.fim);
        fora.push({ onde: `${f} (fora das funções)`, arquivo: f, linha: 1, texto: resto });
      }
    }
    return [...ultima.values(), ...fora];
  }
  throw new Error(`escopo desconhecido: ${escopo.tipo}`);
}

export function procurar(cfg, repo) {
  const achados = [], cache = new Map();
  const doEscopo = n => { if (!cache.has(n)) { if (!cfg.escopos[n]) throw new Error(`o escopo "${n}" não existe`); cache.set(n, pedacos(cfg.escopos[n], repo)); } return cache.get(n); };
  for (const r of cfg.regras) for (const e of r.escopos) for (const p of doEscopo(e)) for (const m of p.texto.matchAll(new RegExp(r.procura, r.sinais ?? 'giu'))) {
    const achado = m[0].replace(/\s+/g, ' ').trim().toLowerCase();
    if ((cfg.permitidas || []).some(x => x.regra === r.id && new RegExp(x.onde, 'u').test(p.onde) && (!x.achado || x.achado === achado))) continue;
    achados.push({ regra: r.id, onde: p.onde, achado, arquivo: p.arquivo, lugar: p.linha === null ? `${p.arquivo}, no nó, linha ${linhaDe(p.texto, m.index)}` : `${p.arquivo}:${p.linha + linhaDe(p.texto, m.index) - 1}` });
  }
  return achados;
}
const chaveDe = x => [x.regra, x.onde, x.achado].join(' | ');
export const contar = achados => { const m = new Map(); for (const a of achados) m.set(chaveDe(a), (m.get(chaveDe(a)) || 0) + 1); return m; };

// Lê uma lista no código (a prova): os textos entre aspas dentro do pedaço que a expressão captura, somando os lugares.
export function listaDaProva(prova, cfg, repo) {
  const itens = new Set();
  for (const o of prova.onde) {
    const t = o.funcao ? pedacos(cfg.escopos[o.escopo || 'sql'], repo).find(p => p.onde === o.funcao)?.texto
      : o.no ? pedacos({ tipo: 'n8n', caminhos: [o.arquivo] }, repo).find(p => p.onde.endsWith(`: ${o.no}`))?.texto : repo.ler(o.arquivo);
    const m = t?.match(new RegExp(o.lista, 'su'));
    if (!m) throw new Error(`não achei a lista em ${o.funcao || `${o.arquivo}${o.no ? `, ${o.no}` : ''}`}`);
    // Com o separador, a lista vem sem aspas (o array do Postgres: '{a,b}').
    for (const x of prova.separador ? m[1].split(prova.separador) : [...m[1].matchAll(/['"]([^'"]+)['"]/g)].map(y => y[1])) itens.add(x.trim());
  }
  return ordenar(itens);
}
export function listaDoContrato(ref, ler) {
  const [arq, ponto] = ref.split('#'), v = apontar(json(ler(arq)), `#${ponto}`);
  if (v == null) throw new Error(`${ref} não existe`);
  return ordenar(Array.isArray(v) ? v : Object.keys(v));
}

// ---------- A conferência ----------
export function conferir({ cfg, conhecidas, repo, base }) {
  const erros = [], avisos = [];
  for (const c of cfg.contratos) {
    const t = repo.ler(c); if (t == null) { erros.push(`${c}: não existe`); continue; }
    let doc; try { doc = json(t); } catch (x) { erros.push(`${c}: JSON inválido (${x.message})`); continue; }
    erros.push(...conferirContrato(doc, c, repo.ler));
    const velho = base?.ler(c); if (velho) erros.push(...quebras(json(velho), doc).map(q => `${c}: ${q}. Dentro da mesma versão só se acrescenta; isto pede um arquivo v2 (ADR 0026)`));
  }
  if (base?.ler('scripts/fronteira.json')) {
    for (const c of json(base.ler('scripts/fronteira.json')).contratos) if (!cfg.contratos.includes(c)) erros.push(`${c}: o contrato saiu da lista; ele sai só quando ninguém mais usa a versão (ADR 0026)`);
  }
  for (const p of cfg.provas || []) {
    try {
      const codigo = listaDaProva(p, cfg, repo), contrato = listaDoContrato(p.igual_a, repo.ler);
      const so = (a, b) => a.filter(x => !b.includes(x));
      if (so(codigo, contrato).length) erros.push(`prova "${p.nome}": está no código e falta no contrato: ${so(codigo, contrato).join(', ')}`);
      if (so(contrato, codigo).length) erros.push(`prova "${p.nome}": está no contrato e o código não aceita: ${so(contrato, codigo).join(', ')}`);
    } catch (x) { erros.push(`prova "${p.nome}": ${x.message}`); }
  }
  // O SQL novo que mexe numa lista que a prova lê de arquivos: sem entrar na prova, o contrato ficaria velho sem ninguém ver.
  for (const x of cfg.exige_prova || []) {
    const lidos = new Set((cfg.provas || []).find(p => p.nome === x.prova)?.onde.map(o => o.arquivo));
    for (const f of repo.novos || []) if (f.endsWith('.sql') && !lidos.has(f) && new RegExp(x.procura, 'iu').test(semComentario(repo.ler(f)))) erros.push(`${f}: ${x.porque}`);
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
  const { erros, avisos, achados } = conferir({ cfg, conhecidas: guardada.conhecidas || [], repo, base });
  if (process.argv.includes('--lista')) for (const a of achados) console.log(`${a.regra} | ${a.onde} | ${a.achado} | ${a.lugar}`);
  if (!base) console.log('Aviso: sem a base (a origin/main não está no clone), não comparei o contrato nem a lista com os de antes.');
  for (const a of avisos) console.log(`Aviso: ${a}`);
  if (erros.length) { console.error(`\nA fronteira tem ${erros.length} problema(s):`); for (const e of erros) console.error(`- ${e}`); process.exit(1); }
  console.log(`Fronteira: tudo certo (${cfg.contratos.length} contrato(s), ${(cfg.provas || []).length} prova(s), ${achados.length} achado(s), todos na lista das conhecidas).`);
}
