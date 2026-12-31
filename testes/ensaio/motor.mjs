// O motor do ensaio geral: roda os workflows do n8n/ fora do n8n, nó por nó, contra o Postgres de teste, com o relógio
// do ensaio e os serviços de fora falsos (a Evolution, a IA, a SerpAPI, o Resend, o GitHub e os negócios gravam o que
// seria enviado em vez de enviar). Nada aqui fala com o n8n, o WhatsApp ou o banco de verdade.
// É só para o ensaio (testes/ensaio/): os testes de cada workflow continuam em testes/n8n/.
// O que ele imita do n8n: a ordem v1 (um ramo inteiro antes do outro), o nó de código (todos os itens ou um por item,
// com $input, $, $json, $env, $runIndex), o "se" (versão 2), o Postgres (uma vez por item, ou uma vez só, com os $1..$n
// da lista de substituição), o "chamar workflow" (uma vez ou um por item, devolvendo o que o último nó do chamado
// devolveu), o pedido HTTP (ao serviço falso), a resposta ao webhook, a espera (adianta o relógio), o "um de cada vez"
// (splitInBatches v3), o "parar com erro", o onError (continuar ou a saída de erro) e o workflow de erro (o 01).
import fs from 'node:fs'; import path from 'node:path'; import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
// O nó de código só ganha o crypto (o único que os workflows usam); o resto falha.
const requireDoNo = n => { if (n === 'crypto' || n === 'node:crypto') return require('node:crypto'); throw new Error('módulo sem suporte no ensaio: ' + n); };
// O fetch de verdade só vai à OpenAI, com ENSAIO_IA=openai, ou à Anthropic, com ENSAIO_IA=anthropic (falsos.mjs); qualquer outro pedido falha.
const fetchReal = globalThis.fetch;
globalThis.fetch = (u, o) => {
  let h = ''; try { h = new URL(String(u && u.url ? u.url : u)).host; } catch (e) { h = ''; }
  if (process.env.ENSAIO_IA === 'openai' && h === 'api.openai.com') return fetchReal(u, o);
  if (process.env.ENSAIO_IA === 'anthropic' && h === 'api.anthropic.com') return fetchReal(u, o);
  return Promise.reject(new Error('o ensaio não sai da máquina: ' + h));
};
// Só o banco de ensaio, só no Postgres desta máquina.
function conferirAlvo(nome, host) {
  if (!/^ml_ensaio_[a-z]+$/.test(nome)) throw new Error('nome de banco fora do ensaio: ' + nome);
  if (!['127.0.0.1', 'localhost', '::1'].includes(host) && !String(host).startsWith('/')) throw new Error('o ensaio só roda no Postgres desta máquina, não em ' + host);
}
const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;

// ---------- O banco de teste ----------
// Cria o banco do ensaio (um por ensaio, para rodar em paralelo), aplica os sql/ como o ml_n8n e põe o relógio do
// ensaio: a ml.now() (as funções do ml rodam com search_path = ml, pg_catalog, então a ml.now() vem antes da
// pg_catalog.now()) e os valores padrão das colunas, que passam a usar a ml.now(). Só no banco do ensaio.
export function criarBanco(nome, { pg = process.env } = {}) {
  const host = pg.PGHOST || '127.0.0.1', senhaAdm = pg.PGPASSWORD || 'teste_local', adm = pg.PGUSER || 'postgres';
  const senha = 'teste_local_sem_valor';
  conferirAlvo(nome, host);
  const psqlAdm = (db, sql) => execFileSync('psql', ['-h', host, '-U', adm, '-d', db, '-v', 'ON_ERROR_STOP=1', '-q', '-X'],
    { input: sql, env: { ...process.env, PGPASSWORD: senhaAdm, PGOPTIONS: '-c client_min_messages=warning' }, stdio: ['pipe', 'pipe', 'pipe'] });
  psqlAdm('postgres', `
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ml_n8n') THEN CREATE ROLE ml_n8n LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE PASSWORD '${senha}'; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ml_leitura') THEN CREATE ROLE ml_leitura LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE PASSWORD '${senha}'; END IF;
END $$;
DROP DATABASE IF EXISTS ${nome} WITH (FORCE);
CREATE DATABASE ${nome} OWNER ml_n8n;
REVOKE ALL ON DATABASE ${nome} FROM PUBLIC;
GRANT CONNECT ON DATABASE ${nome} TO ml_leitura;`);
  psqlAdm(nome, `CREATE SCHEMA ml AUTHORIZATION ml_n8n;
REVOKE ALL ON SCHEMA public FROM PUBLIC;
ALTER ROLE ml_n8n IN DATABASE ${nome} SET search_path = ml, pg_catalog, public;
ALTER DEFAULT PRIVILEGES FOR ROLE ml_n8n REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;`);
  const n8nEnv = { ...process.env, PGPASSWORD: senha, PGOPTIONS: '-c client_min_messages=warning' };
  // A ml.now() nasce antes dos sql/: o valor padrão de um argumento (p_agora timestamptz DEFAULT now()) é resolvido
  // quando a função é criada, e com a ml.now() já no ml (o search_path é ml, pg_catalog) ele usa o relógio do ensaio.
  execFileSync('psql', ['-h', host, '-U', 'ml_n8n', '-d', nome, '-v', 'ON_ERROR_STOP=1', '-q', '-X', '-1'], { env: n8nEnv, input: `
CREATE SCHEMA ensaio;
CREATE TABLE ensaio.relogio (agora timestamptz NOT NULL);
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS
  $f$ SELECT COALESCE((SELECT agora FROM ensaio.relogio LIMIT 1), pg_catalog.now()) $f$;`, stdio: ['pipe', 'pipe', 'pipe'] });
  for (const f of fs.readdirSync('sql').filter(x => /^\d{3}_[a-z0-9_]+\.sql$/.test(x)).sort()) {
    execFileSync('psql', ['-h', host, '-U', 'ml_n8n', '-d', nome, '-v', 'ON_ERROR_STOP=1', '-q', '-X', '-1', '-f', `sql/${f}`], { env: n8nEnv, stdio: ['pipe', 'pipe', 'pipe'] });
  }
  execFileSync('psql', ['-h', host, '-U', 'ml_n8n', '-d', nome, '-v', 'ON_ERROR_STOP=1', '-q', '-X', '-1'], { env: n8nEnv, input: `
DO $$ DECLARE r record; BEGIN
  FOR r IN SELECT n.nspname, c.relname, a.attname, pg_get_expr(d.adbin, d.adrelid) AS e
    FROM pg_attrdef d JOIN pg_class c ON c.oid = d.adrelid JOIN pg_namespace n ON n.oid = c.relnamespace
    JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
    WHERE n.nspname = 'ml' AND pg_get_expr(d.adbin, d.adrelid) ~ '\\mnow\\(\\)'
  LOOP
    EXECUTE format('ALTER TABLE %I.%I ALTER COLUMN %I SET DEFAULT %s', r.nspname, r.relname, r.attname,
      regexp_replace(r.e, '(pg_catalog\\.)?\\mnow\\(\\)', 'ml.now()', 'g'));
  END LOOP;
END $$;
-- A tabela e os fatos que cada marca publicou (DEC-573, DEC-631): sem eles, nenhum preço nem resposta pronta passa.
\\set fatos \`cat testes/banco/fatos_publicados.json\`
INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas, textos, fatos) VALUES ('avx', 'abc3700', 'Publicação de teste. O site é https://avxautomacao.com.br.', '{}', 0,
  :'fatos'::jsonb->'avx_textos', :'fatos'::jsonb->'avx');
INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas, fatos) VALUES ('rxsync', 'abc3180', 'Publicação de teste. O site é https://rxsync.com.br, e o teste grátis, https://rxsync.com.br/contratar.',
  '{"essencial.mensal": 299, "essencial.parcelado": 269.1, "essencial.avista": 2990, "gestao.mensal": 599, "gestao.parcelado": 539.1, "gestao.avista": 5990, "implantacao": 999}', 0, :'fatos'::jsonb->'rxsync');`, stdio: ['pipe', 'pipe', 'pipe'] });
  return { host, nome, usuario: 'ml_n8n', senha };
}

// Apaga o banco do ensaio no fim (ENSAIO_GUARDAR=1 deixa o banco para olhar depois). Os papéis ml_n8n e ml_leitura
// são os mesmos do testar_banco.sh, que os recria no começo: um banco de ensaio que fica impede isso. Por isso
// o ensaio e o testar_banco.sh não rodam juntos.
export function apagarBanco(nome, { pg = process.env } = {}) {
  if (process.env.ENSAIO_GUARDAR === '1') return;
  conferirAlvo(nome, pg.PGHOST || '127.0.0.1');
  execFileSync('psql', ['-h', pg.PGHOST || '127.0.0.1', '-U', pg.PGUSER || 'postgres', '-d', 'postgres', '-v', 'ON_ERROR_STOP=1', '-q', '-X'],
    { input: `DROP DATABASE IF EXISTS ${nome} WITH (FORCE);`, env: { ...process.env, PGPASSWORD: pg.PGPASSWORD || 'teste_local' }, stdio: ['pipe', 'pipe', 'pipe'] });
}

// Uma consulta como o nó Postgres do n8n: os $1..$n viram valores (texto; o objeto vai como JSON; o nulo, NULL).
// Devolve as linhas. Uma consulta sem RETURNING (UPDATE, DELETE) devolve [].
export function consultar(conexao, sql, valores = []) {
  let q = String(sql).replace(/\s+$/, '');
  q = q.replace(/;(\s*(--[^\n]*)?\s*)*$/, '');
  const vars = [];
  q = q.replace(/\$(\d+)(?![\d$])/g, (m, i) => {
    const v = valores[Number(i) - 1];
    if (v === null || v === undefined) return 'NULL';
    vars.push('-v', `p${i}=${typeof v === 'object' ? JSON.stringify(v) : String(v)}`);
    return `:'p${i}'`;
  });
  const semRetorno = /^\s*(--[^\n]*\n\s*)*(UPDATE|DELETE|INSERT)\b/i.test(q) && !/\bRETURNING\b/i.test(q);
  const corpo = semRetorno ? `${q};\nSELECT '[]';` : `WITH _q AS (\n${q}\n)\nSELECT COALESCE(jsonb_agg(to_jsonb(_q)), '[]'::jsonb)::text FROM _q;`;
  let saida;
  try {
    saida = execFileSync('psql', ['-h', conexao.host, '-U', conexao.usuario, '-d', conexao.nome, '-v', 'ON_ERROR_STOP=1', '-q', '-X', '-A', '-t', ...vars],
      { input: corpo, env: { ...process.env, PGPASSWORD: conexao.senha, PGOPTIONS: '-c client_min_messages=warning' }, encoding: 'utf8', stdio: ['pipe', 'pipe', 'pipe'], maxBuffer: 64 * 1024 * 1024 });
  } catch (e) {
    const msg = String(e.stderr || e.message).split('\n').find(l => /ERROR|ERRO/.test(l)) || String(e.stderr || e.message).trim();
    throw new Error(msg.replace(/^.*?(ERROR|ERRO):\s*/, ''));
  }
  // O json_agg sai em várias linhas (uma por linha da consulta): o texto inteiro é o JSON.
  return JSON.parse(saida.trim() || '[]');
}

// ---------- As expressões do n8n ----------
// "={{ x }}" devolve o valor de x; "=texto {{ x }} texto" devolve o texto. O fim de cada {{ }} é o primeiro "}}" que
// fecha um JavaScript válido.
function partes(s) {
  const out = []; let i = 0;
  while (i < s.length) {
    const a = s.indexOf('{{', i);
    if (a < 0) { out.push({ t: s.slice(i) }); break; }
    if (a > i) out.push({ t: s.slice(i, a) });
    let b = s.indexOf('}}', a + 2), ok = false;
    while (b >= 0) {
      const js = s.slice(a + 2, b);
      try { new Function('return (' + js + '\n)'); ok = true; break; } catch (e) { b = s.indexOf('}}', b + 1); }
    }
    if (!ok) throw new Error('expressão sem fim: ' + s.slice(a, a + 60));
    out.push({ js: s.slice(a + 2, b) }); i = b + 2;
  }
  return out;
}
const NOMES_CTX = ['$json', '$input', '$', '$env', '$runIndex', '$itemIndex', '$execution', '$workflow', '$now', 'Date', '$node', '$items', '$getWorkflowStaticData', '$fromAI'];
export function avaliar(v, ctx) {
  if (typeof v !== 'string') {
    if (Array.isArray(v)) return v.map(x => avaliar(x, ctx));
    if (v && typeof v === 'object') return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, avaliar(x, ctx)]));
    return v;
  }
  if (!v.startsWith('=')) return v;
  const ps = partes(v.slice(1));
  const run = js => new Function(...NOMES_CTX, 'return (' + js + '\n)')(...NOMES_CTX.map(k => ctx[k]));
  if (ps.length === 1 && ps[0].js !== undefined) return run(ps[0].js);
  return ps.map(p => {
    if (p.t !== undefined) return p.t;
    const r = run(p.js);
    return r === null || r === undefined ? '' : typeof r === 'object' ? JSON.stringify(r) : String(r);
  }).join('');
}

// ---------- O relógio ----------
export function relogioFalso(inicio) {
  let agora = new Date(inicio).getTime();
  const R = { get ms() { return agora; }, set(d) { agora = new Date(d).getTime(); }, avancar(ms) { agora += ms; } };
  const Real = Date;
  class DataFalsa extends Real {
    constructor(...a) { if (a.length) super(...a); else super(agora); }
    static now() { return agora; }
  }
  R.Date = DataFalsa;
  return R;
}

// ---------- O motor ----------
export class Motor {
  // conexao: de criarBanco; relogio: de relogioFalso; servicos(pedido) devolve { status, body, headers } (ou lança);
  // env: as variáveis $env; aoAlarme(falha) é chamado quando um workflow falha (depois de rodar o 01).
  constructor({ conexao, relogio, servicos, env = {}, pasta = 'n8n', rodarFalhas = true }) {
    this.conexao = conexao; this.relogio = relogio; this.servicos = servicos; this.env = env;
    this.rodarFalhas = rodarFalhas;
    this.workflows = new Map();
    for (const f of fs.readdirSync(pasta).filter(x => x.endsWith('.json'))) {
      const w = JSON.parse(fs.readFileSync(path.join(pasta, f), 'utf8'));
      this.workflows.set(w.name, w);
    }
    this.estatico = new Map();
    this.falhas = [];        // { workflow, no, mensagem }
    this.respostas = [];     // as respostas aos webhooks
    this.execucoes = 0;
    this.rastro = [];        // os nós rodados (workflow › nó), para o relatório
    this.guardarRastro = false;
    this.pilha = [];         // os workflows rodando agora, do primeiro ao de agora (quem chamou a IA, scripts/medir_cache.mjs)
    this.sincronizarRelogio();
  }

  sincronizarRelogio() {
    consultar(this.conexao, 'DELETE FROM ensaio.relogio');
    consultar(this.conexao, 'INSERT INTO ensaio.relogio (agora) VALUES ($1::timestamptz)', [new Date(this.relogio.ms).toISOString()]);
  }
  avancar(ms) { this.relogio.avancar(ms); this.sincronizarRelogio(); }
  ajustar(data) { this.relogio.set(data); this.sincronizarRelogio(); }
  sql(q, valores) { return consultar(this.conexao, q, valores); }

  nomeDoWorkflow(ref) {
    const v = ref && typeof ref === 'object' ? ref.value : ref;
    return String(v || '').replace(/^nome:/, '');
  }

  // Roda um workflow a partir de um gatilho (o nome do nó; sem nome, o primeiro gatilho do tipo pedido ou qualquer um).
  async rodar(nome, { gatilho, itens = [{}], tipo } = {}) {
    const w = this.workflows.get(nome);
    if (!w) throw new Error('workflow não existe: ' + nome);
    const inicio = gatilho ? w.nodes.find(n => n.name === gatilho)
      : w.nodes.find(n => tipo ? n.type.endsWith(tipo) : /Trigger$|\.webhook$/.test(n.type));
    if (!inicio) throw new Error(`gatilho não achado em ${nome}: ${gatilho || tipo}`);
    const exec = { w, saidas: new Map(), runs: new Map(), lotes: new Map(), ultimo: null, id: String(++this.execucoes) };
    const its = itens.map(j => (j && j.json ? j : { json: j }));
    this.pilha.push(nome);
    try {
      await this.passar(exec, inicio, its, null);
    } catch (e) {
      const falha = { workflow: nome, no: e.no || '', mensagem: e.message };
      this.falhas.push(falha);
      if (this.rodarFalhas && w.settings && w.settings.errorWorkflow && nome !== '01 - Sistema - Falhas') {
        const ew = this.nomeDoWorkflow(w.settings.errorWorkflow);
        try {
          await this.rodar(ew, { tipo: 'errorTrigger', itens: [{ execution: { id: exec.id, error: { message: e.message, name: 'Error' }, lastNodeExecuted: e.no || '', mode: 'trigger' }, workflow: { id: nome.slice(0, 2), name: nome } }] });
        } catch (e2) { this.falhas.push({ workflow: ew, no: e2.no || '', mensagem: 'o workflow de erro falhou: ' + e2.message }); }
      }
      throw Object.assign(new Error(`${nome} › ${e.no || '?'}: ${e.message}`), { no: e.no, falhaDoWorkflow: true });
    } finally {
      this.pilha.pop();
    }
    return exec.ultimo ? exec.ultimo.itens : [];
  }

  // Igual a rodar, mas devolve a falha em vez de lançar (o n8n só registra e chama o 01).
  async tentar(nome, opcoes) {
    try { return { ok: true, itens: await this.rodar(nome, opcoes) }; }
    catch (e) { return { ok: false, erro: e.message, itens: [] }; }
  }

  ctxDe(exec, no, itens, i) {
    const motor = this;
    const acessar = nome => {
      const runs = exec.saidas.get(nome);
      if (!runs) {
        return { isExecuted: false, first: () => { throw new Error(`o nó "${nome}" ainda não rodou (referência em "${no.name}")`); },
          last: () => { throw new Error(`o nó "${nome}" ainda não rodou`); }, all: () => [], get item() { throw new Error(`o nó "${nome}" ainda não rodou`); } };
      }
      const its = runs[runs.length - 1];
      return { isExecuted: true, first: () => its[0], last: () => its[its.length - 1], all: () => its,
        get item() { return its[Math.min(i || 0, its.length - 1)]; }, params: no.parameters };
    };
    const it = itens[i || 0] || { json: {} };
    return {
      $json: it.json, $input: { first: () => itens[0], last: () => itens[itens.length - 1], all: () => itens, item: it },
      $: acessar, $env: this.env, $runIndex: (exec.runs.get(no.name) || 1) - 1, $itemIndex: i || 0,
      $execution: { id: exec.id, mode: 'production', resumeUrl: '' }, $workflow: { id: exec.w.name.slice(0, 2), name: exec.w.name, active: true },
      $now: new this.relogio.Date(), Date: this.relogio.Date, $node: {},
      $items: nome => (nome ? acessar(nome).all() : itens),
      $getWorkflowStaticData: () => { if (!motor.estatico.has(exec.w.name)) motor.estatico.set(exec.w.name, {}); return motor.estatico.get(exec.w.name); },
      $fromAI: () => '',
    };
  }

  async passar(exec, no, itens, de) {
    exec.runs.set(no.name, (exec.runs.get(no.name) || 0) + 1);
    if (this.guardarRastro) this.rastro.push(`${exec.w.name.slice(0, 2)} › ${no.name}`);
    let saidas;
    try {
      saidas = await this.executar(exec, no, itens, de);
    } catch (e) {
      if (no.onError === 'continueRegularOutput') saidas = [[{ json: { error: e.message } }]];
      else if (no.onError === 'continueErrorOutput') {
        const n = this.numSaidas(no); saidas = Array.from({ length: n + 1 }, () => []);
        saidas[n] = itens.map(x => ({ json: { ...x.json, error: e.message } }));
      } else { if (!e.no) e.no = no.name; throw e; }
    }
    if (no.alwaysOutputData && saidas.every(s => !s || !s.length)) saidas = [[{ json: {} }]];
    const principal = saidas.find(s => s && s.length) || saidas[0] || [];
    exec.saidas.set(no.name, [...(exec.saidas.get(no.name) || []), principal]);
    exec.ultimo = { no: no.name, itens: principal };
    const conexoes = (exec.w.connections[no.name] || {}).main || [];
    for (let k = 0; k < conexoes.length; k++) {
      const s = saidas[k];
      if (!s || !s.length) continue;
      // A ordem v1: os filhos da mesma saída pela posição na tela (de cima para baixo, depois da esquerda para a direita).
      const pos = nome => (exec.w.nodes.find(n => n.name === nome) || {}).position || [0, 0];
      const filhos = [...(conexoes[k] || [])].sort((a, b) => (pos(a.node)[1] - pos(b.node)[1]) || (pos(a.node)[0] - pos(b.node)[0]));
      for (const c of filhos) {
        const filho = exec.w.nodes.find(n => n.name === c.node);
        if (!filho) throw new Error('ligação para nó que não existe: ' + c.node);
        if (filho.disabled) continue;
        await this.passar(exec, filho, s, no.name);
      }
    }
  }

  numSaidas(no) {
    if (no.type.endsWith('.if')) return 2;
    if (no.type.endsWith('.splitInBatches')) return 2;
    return 1;
  }

  async executar(exec, no, itens, de) {
    const t = no.type.split('.').pop();
    const p = no.parameters || {};
    switch (t) {
      case 'webhook': case 'executeWorkflowTrigger': case 'scheduleTrigger': case 'errorTrigger': case 'mcpTrigger': case 'manualTrigger':
        return [itens];
      case 'stickyNote': case 'noOp':
        return [itens];
      case 'code': {
        const modo = p.mode || 'runOnceForAllItems';
        const exe = async (ctx, it) => {
          const f = new AsyncFunction('$input', '$', '$json', '$env', '$runIndex', '$execution', '$workflow', '$getWorkflowStaticData', 'require', 'Date', '$items', 'items', '$node', '$now', '$itemIndex', 'item', p.jsCode);
          return f(ctx.$input, ctx.$, ctx.$json, ctx.$env, ctx.$runIndex, ctx.$execution, ctx.$workflow, ctx.$getWorkflowStaticData, requireDoNo, ctx.Date, ctx.$items, itens, ctx.$node, ctx.$now, ctx.$itemIndex, it);
        };
        const norm = r => (r === undefined || r === null ? [] : (Array.isArray(r) ? r : [r]).map(x => (x && typeof x === 'object' && 'json' in x ? x : { json: x })));
        if (modo === 'runOnceForEachItem') {
          const out = [];
          for (let i = 0; i < itens.length; i++) out.push(...norm(await exe(this.ctxDe(exec, no, itens, i), itens[i])));
          return [out];
        }
        return [norm(await exe(this.ctxDe(exec, no, itens, 0)))];
      }
      case 'if': {
        const sim = [], nao = [];
        itens.forEach((it, i) => (this.condicao(p.conditions, this.ctxDe(exec, no, itens, i)) ? sim : nao).push(it));
        return [sim, nao];
      }
      case 'switch': {
        // O switch no modo das regras (o 95): cada item vai à primeira regra que bate; sem nenhuma, à saída extra, se há.
        if (p.mode && p.mode !== 'rules') throw new Error('modo do switch sem suporte no ensaio: ' + p.mode);
        const regras = (p.rules && p.rules.values) || [];
        const saidas = regras.map(() => []);
        const extra = p.fallbackOutput === 'extra' ? [] : null;
        itens.forEach((it, i) => {
          const k = regras.findIndex(r => this.condicao(r.conditions, this.ctxDe(exec, no, itens, i)));
          if (k >= 0) saidas[k].push(it); else if (extra) extra.push(it);
        });
        return extra ? [...saidas, extra] : saidas;
      }
      case 'postgres': {
        if (p.operation && p.operation !== 'executeQuery') throw new Error('operação do Postgres sem suporte no ensaio: ' + p.operation);
        const out = [];
        for (const i of (no.executeOnce ? [0] : itens.map((_, k) => k))) {
          const ctx = this.ctxDe(exec, no, itens, i);
          const q = avaliar(p.query, ctx);
          let vals = p.options && p.options.queryReplacement !== undefined ? avaliar(p.options.queryReplacement, ctx) : [];
          if (typeof vals === 'string') vals = vals.split(',').map(x => x.trim());
          if (!Array.isArray(vals)) vals = [vals];
          for (const r of consultar(this.conexao, q, vals)) out.push({ json: r, pairedItem: { item: i } });
        }
        return [out];
      }
      case 'executeWorkflow': {
        const nome = this.nomeDoWorkflow(avaliar(p.workflowId, this.ctxDe(exec, no, itens, 0)));
        const montar = i => {
          const ctx = this.ctxDe(exec, no, itens, i);
          const v = (p.workflowInputs && p.workflowInputs.value) || null;
          return v ? avaliar(v, ctx) : itens[i].json;
        };
        // Sem esperar o chamado (waitForSubWorkflow false): o pai segue com os próprios itens, e a falha do chamado fica
        // só nele (o 01 avisa), como no n8n.
        if (((p.options || {}).waitForSubWorkflow) === false) {
          const lista = (p.mode || 'once') === 'each' ? (no.executeOnce ? [0] : itens.map((_, k) => k)).map(i => [montar(i)])
            : [no.executeOnce ? [montar(0)] : itens.map((_, i) => montar(i))];
          for (const ent of lista) await this.tentar(nome, { tipo: 'executeWorkflowTrigger', itens: ent });
          return [itens];
        }
        if ((p.mode || 'once') === 'each') {
          const out = [];
          for (const i of (no.executeOnce ? [0] : itens.map((_, k) => k))) out.push(...(await this.rodar(nome, { tipo: 'executeWorkflowTrigger', itens: [montar(i)] })));
          return [out];
        }
        const entradas = no.executeOnce ? [montar(0)] : itens.map((_, i) => montar(i));
        return [await this.rodar(nome, { tipo: 'executeWorkflowTrigger', itens: entradas })];
      }
      case 'httpRequest': {
        const out = [], erros = [];
        for (const i of (no.executeOnce ? [0] : itens.map((_, k) => k))) {
          const ctx = this.ctxDe(exec, no, itens, i);
          const pedido = this.montarPedido(exec, no, ctx);
          const opc = (((p.options || {}).response || {}).response) || {};
          let r;
          try { r = await this.servicos(pedido); }
          catch (e) { if (no.onError === 'continueErrorOutput') { erros.push({ json: { error: e.message } }); continue; } throw e; }
          r = r || { status: 200, body: {} };
          const status = r.status || 200;
          if (status >= 400 && !opc.neverError) {
            const e = new Error(`${status} - ${typeof r.body === 'string' ? r.body : JSON.stringify(r.body || {})}`);
            if (no.onError === 'continueErrorOutput') { erros.push({ json: { error: e.message, httpCode: String(status) } }); continue; }
            throw e;
          }
          let corpo = r.body;
          if (opc.responseFormat === 'text' && typeof corpo !== 'string') corpo = JSON.stringify(corpo);
          if (opc.fullResponse) out.push({ json: { statusCode: status, headers: r.headers || {}, body: corpo } });
          else if (typeof corpo === 'string') out.push({ json: { [opc.outputPropertyName || 'data']: corpo } });
          else if (Array.isArray(corpo)) out.push(...corpo.map(x => ({ json: x })));
          else out.push({ json: corpo || {} });
        }
        return no.onError === 'continueErrorOutput' ? [out, erros] : [out];
      }
      case 'respondToWebhook': {
        const ctx = this.ctxDe(exec, no, itens, 0);
        this.respostas.push({ workflow: exec.w.name, no: no.name, corpo: avaliar(p.responseBody, ctx), codigo: avaliar(((p.options || {}).responseCode), ctx) || 200 });
        return [itens];
      }
      case 'wait': {
        const ctx = this.ctxDe(exec, no, itens, 0);
        const qt = Number(avaliar(p.amount, ctx) || 0);
        const ms = { seconds: 1e3, minutes: 6e4, hours: 36e5, days: 864e5 }[p.unit || 'seconds'] || 1e3;
        if (qt > 0) this.avancar(qt * ms);
        return [itens];
      }
      case 'splitInBatches': {
        const tam = Number(p.batchSize || 1);
        let st = exec.lotes.get(no.name);
        if (!st) { st = { fila: [...itens], feitos: [] }; exec.lotes.set(no.name, st); }
        if (!st.fila.length) { exec.lotes.delete(no.name); return [st.feitos, []]; }
        const lote = st.fila.splice(0, tam); st.feitos.push(...lote);
        return [[], lote];
      }
      case 'stopAndError': {
        throw new Error(avaliar(p.errorMessage, this.ctxDe(exec, no, itens, 0)) || 'parou com erro');
      }
      default:
        throw new Error(`nó sem suporte no ensaio: ${no.type}`);
    }
  }

  montarPedido(exec, no, ctx) {
    const p = no.parameters || {};
    const pedido = { workflow: exec.w.name, no: no.name, metodo: (p.method || 'GET').toUpperCase(), url: avaliar(p.url, ctx), cabecalhos: {}, consulta: {}, corpo: undefined,
      credenciais: no.credentials || {} };
    // Quem chamou (o workflow antes deste na pilha) e, no 06, o papel do pedido: só para a medida do cache.
    pedido.chamador = this.pilha.length > 1 ? this.pilha[this.pilha.length - 2] : '';
    const rp = exec.saidas.get('Receber o pedido');
    pedido.papel = rp && rp.length && rp[rp.length - 1][0] ? String(rp[rp.length - 1][0].json.papel || '') : '';
    if (p.sendHeaders && p.specifyHeaders === 'json') pedido.cabecalhos = JSON.parse(avaliar(p.jsonHeaders, ctx));
    else if (p.sendHeaders) for (const h of ((p.headerParameters || {}).parameters || [])) pedido.cabecalhos[h.name] = avaliar(h.value, ctx);
    if (p.sendQuery) for (const h of ((p.queryParameters || {}).parameters || [])) pedido.consulta[h.name] = avaliar(h.value, ctx);
    if (p.sendBody) {
      if (p.specifyBody === 'json') {
        const b = avaliar(p.jsonBody, ctx);
        try { pedido.corpo = typeof b === 'string' ? JSON.parse(b) : b; } catch (e) { pedido.corpo = b; }
      } else if (p.contentType === 'multipart-form-data') {
        pedido.corpo = {};
        for (const h of ((p.bodyParameters || {}).parameters || [])) pedido.corpo[h.name] = h.parameterType === 'formBinaryData' ? '(arquivo)' : avaliar(h.value, ctx);
      } else {
        pedido.corpo = {};
        for (const h of ((p.bodyParameters || {}).parameters || [])) pedido.corpo[h.name] = avaliar(h.value, ctx);
      }
    }
    return pedido;
  }

  condicao(conds, ctx) {
    const lista = (conds && conds.conditions) || [];
    const res = lista.map(c => {
      const a = avaliar(c.leftValue, ctx), b = avaliar(c.rightValue, ctx);
      const op = c.operator || {};
      const vazio = x => x === undefined || x === null || x === '' || (Array.isArray(x) && !x.length) || (typeof x === 'object' && !Array.isArray(x) && !Object.keys(x).length);
      switch (`${op.type}:${op.operation}`) {
        case 'boolean:true': return a === true || a === 'true';
        case 'boolean:false': return a === false || a === 'false';
        case 'boolean:equals': return String(a) === String(b);
        case 'boolean:exists': case 'string:exists': case 'number:exists': case 'object:exists': case 'array:exists': return a !== undefined && a !== null;
        case 'boolean:notExists': case 'string:notExists': case 'number:notExists': case 'object:notExists': case 'array:notExists': return a === undefined || a === null;
        case 'string:equals': return String(a ?? '') === String(b ?? '');
        case 'string:notEquals': return String(a ?? '') !== String(b ?? '');
        case 'string:contains': return String(a ?? '').includes(String(b ?? ''));
        case 'string:notContains': return !String(a ?? '').includes(String(b ?? ''));
        case 'string:startsWith': return String(a ?? '').startsWith(String(b ?? ''));
        case 'string:empty': case 'array:empty': case 'object:empty': return vazio(a);
        case 'string:notEmpty': case 'array:notEmpty': case 'object:notEmpty': return !vazio(a);
        case 'string:regex': return new RegExp(b).test(String(a ?? ''));
        case 'number:equals': return Number(a) === Number(b);
        case 'number:notEquals': return Number(a) !== Number(b);
        case 'number:gt': return Number(a) > Number(b);
        case 'number:gte': return Number(a) >= Number(b);
        case 'number:lt': return Number(a) < Number(b);
        case 'number:lte': return Number(a) <= Number(b);
        case 'array:contains': return Array.isArray(a) && a.includes(b);
        case 'array:lengthGt': return Array.isArray(a) && a.length > Number(b);
        default: throw new Error(`condição sem suporte no ensaio: ${op.type}:${op.operation}`);
      }
    });
    return (conds && conds.combinator) === 'or' ? res.some(Boolean) : res.every(Boolean);
  }
}
