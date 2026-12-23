// Os serviços de fora, falsos, para o ensaio (testes/ensaio/): a Evolution, a IA (o Claude e a OpenAI), a
// transcrição, a SerpAPI (o Maps e o Google), o Resend, o GitHub e os negócios (a saída). Cada um grava o que seria
// enviado em `enviados`, e nada sai da máquina. Com ENSAIO_IA=openai (e a OPENAI_API_KEY), só o pedido de conversa à
// OpenAI vai à OpenAI de verdade (o ensaio com os modelos reais); o resto continua falso.
// Os números, nomes e endereços aqui são inventados.
import fs from 'node:fs';

// Um objeto mínimo que cabe no esquema (o texto vazio, o falso, o zero, a lista vazia, o primeiro do enum).
export function minimoDoEsquema(e) {
  if (!e || typeof e !== 'object') return null;
  if (Array.isArray(e.type)) return minimoDoEsquema({ ...e, type: e.type.find(t => t !== 'null') || 'null' });
  if (e.enum) return e.enum[0];
  switch (e.type) {
    // Só as chaves pedidas (required), como a IA faz: a opcional fica de fora.
    case 'object': return Object.fromEntries(Object.entries(e.properties || {}).filter(([k]) => (e.required || []).includes(k)).map(([k, v]) => [k, minimoDoEsquema(v)]));
    case 'array': return [];
    case 'string': return '';
    case 'boolean': return false;
    case 'integer': case 'number': return 0;
    case 'null': return null;
    default: return null;
  }
}

// A medida do cache (scripts/medir_cache.mjs): com ENSAIO_PEDIDOS=<arquivo>, cada pedido à IA entra numa linha JSON, com
// o system inteiro em blocos (e o ponto de cache de cada um), o modelo, o esquema e quem chamou. Só dados inventados.
function gravarPedido(p, corpo, lote) {
  const arq = process.env.ENSAIO_PEDIDOS;
  if (!arq) return;
  const c = corpo || {};
  const anthropic = /anthropic\.com/.test(p.url) || lote;
  const linha = anthropic
    ? { empresa: 'anthropic', modelo: c.model, system: typeof c.system === 'string' ? [{ type: 'text', text: c.system }] : (c.system || []),
        esquema: ((c.output_config || {}).format || {}).schema || null }
    : { empresa: 'openai', modelo: c.model, system: [{ type: 'text', text: String(((c.messages || []).find(m => m.role === 'system') || {}).content || '') }],
        esquema: ((c.response_format || {}).json_schema || {}).schema || null };
  fs.appendFileSync(arq, JSON.stringify({ ...linha, workflow: p.workflow || '', chamador: p.chamador || '', papel: p.papel || '', batch: !!lote }) + '\n');
}

// O que a IA recebeu, num formato só: o texto das instruções, o pedido e o esquema.
function pedidoDaIA(p) {
  const c = p.corpo || {};
  if (/anthropic\.com/.test(p.url)) {
    const sistema = typeof c.system === 'string' ? c.system : (c.system || []).map(x => x.text).join('\n\n');
    // O conteúdo pode ser uma lista de partes ou um texto só (o 05 manda 'ok' como texto).
    const ct = (((c.messages || [])[0] || {}).content) || [];
    const pedido = typeof ct === 'string' ? ct : ct.filter(x => x.type === 'text').map(x => x.text).join('\n');
    return { empresa: 'anthropic', modelo: c.model, sistema, pedido, esquema: ((c.output_config || {}).format || {}).schema };
  }
  const msgs = c.messages || [];
  const sistema = String((msgs.find(m => m.role === 'system') || {}).content || '');
  const u = (msgs.find(m => m.role === 'user') || {}).content;
  const pedido = Array.isArray(u) ? u.filter(x => x.type === 'text').map(x => x.text).join('\n') : String(u || '');
  return { empresa: 'openai', modelo: c.model, sistema, pedido, esquema: ((c.response_format || {}).json_schema || {}).schema };
}

// Cabe no esquema? (as chaves pedidas, nenhuma a mais, o tipo e o enum). Devolve a lista do que não cabe.
export function conferirEsquema(v, e, caminho = '') {
  const erros = [];
  if (!e) return erros;
  const tipos = Array.isArray(e.type) ? e.type : [e.type];
  const tipoDe = x => (x === null ? 'null' : Array.isArray(x) ? 'array' : Number.isInteger(x) ? 'integer' : typeof x);
  const t = tipoDe(v);
  if (e.type && !tipos.includes(t) && !(t === 'integer' && tipos.includes('number'))) { erros.push(`${caminho || '(raiz)'}: ${t} em vez de ${tipos.join('|')}`); return erros; }
  if (e.enum && !e.enum.includes(v)) erros.push(`${caminho}: "${v}" fora do enum`);
  if (t === 'object') {
    for (const k of e.required || []) if (!(k in v)) erros.push(`${caminho}.${k}: falta`);
    for (const k of Object.keys(v)) {
      if (!(e.properties || {})[k]) { if (e.additionalProperties === false) erros.push(`${caminho}.${k}: a mais`); continue; }
      erros.push(...conferirEsquema(v[k], e.properties[k], `${caminho}.${k}`));
    }
  }
  if (t === 'array' && e.items) v.forEach((x, i) => erros.push(...conferirEsquema(x, e.items, `${caminho}[${i}]`)));
  return erros;
}

// O esquema estrito da OpenAI (response_format json_schema com strict: true): todo objeto com additionalProperties
// false e todas as chaves em required. Fora disso, a OpenAI de verdade recusa o pedido com 400. Devolve o que falta.
export function conferirEstrito(e, caminho = '') {
  const erros = [];
  if (!e || typeof e !== 'object') return erros;
  const tipos = Array.isArray(e.type) ? e.type : [e.type];
  if (tipos.includes('object')) {
    if (e.additionalProperties !== false) erros.push(`${caminho || '(raiz)'}: sem additionalProperties false`);
    const props = Object.keys(e.properties || {});
    const falta = props.filter(k => !(e.required || []).includes(k));
    if (falta.length) erros.push(`${caminho || '(raiz)'}: fora do required: ${falta.join(', ')}`);
    for (const k of props) erros.push(...conferirEstrito(e.properties[k], `${caminho}.${k}`));
  }
  if (e.items) erros.push(...conferirEstrito(e.items, `${caminho}[]`));
  for (const k of ['anyOf', 'oneOf', 'allOf']) for (const x of e[k] || []) erros.push(...conferirEstrito(x, caminho));
  return erros;
}

// servicosFalsos({ ia, maps, google, transcricao, claude, evolution, negocio })
//  ia(pedido) devolve um objeto parcial (por cima do mínimo do esquema) ou null; pedido = { empresa, modelo, sistema,
//    pedido, esquema };
//  claude: 'ok' | 'sem_credito' | 'fora' (como o Claude responde; 'sem_credito' é o 402 de cobrança);
//  maps(termo) e google(termo) devolvem os resultados; transcricao() devolve o texto do áudio;
//  evolution(pedido) pode devolver { status, body } para mudar a resposta (o número sem WhatsApp, o envio que falha).
export function servicosFalsos(opcoes = {}) {
  // Com ENSAIO_IA=anthropic, a conversa vai ao Claude de verdade (DEC-576). Com ENSAIO_IA=openai, o Claude responde "sem crédito" (como amanhã cedo, antes de os créditos caírem): a Maria liga
  // a reserva e cada papel vai à OpenAI de verdade.
  const o = { claude: process.env.ENSAIO_IA === 'openai' ? 'sem_credito' : 'ok', ...opcoes };
  const enviados = { whatsapp: [], evolution: [], emails: [], negocios: [], github: [], ia: [], buscas: [], transcricoes: [], outros: [] };
  let id = 0;
  const lotes = new Map();
  // Os tokens do uso: uns 3,5 caracteres por token, do pedido (as instruções e o pedido) e da resposta; o fatorUso()
  // multiplica (para o ensaio chegar ao teto da verba).
  const uso = (ped, texto) => { const k = o.fatorUso ? o.fatorUso() : 1;
    return { entrada: Math.ceil(((ped.sistema || '').length + (ped.pedido || '').length) / 3.5 * k), saida: Math.ceil(String(texto).length / 3.5 * k) }; };
  const real = process.env.ENSAIO_IA === 'openai';
  async function servicos(p) {
    const url = new URL(p.url);
    const h = url.host;
    if (/evolutionapi/.test(h)) {
      enviados.evolution.push(p);
      const mudou = o.evolution && o.evolution(p);
      if (mudou) return mudou;
      if (/message\/send(Text|Media)/.test(url.pathname)) {
        enviados.whatsapp.push({ para: String((p.corpo || {}).number || ''), texto: String((p.corpo || {}).text || (p.corpo || {}).caption || ''), midia: /sendMedia/.test(url.pathname), workflow: p.workflow });
        return { status: 201, body: { key: { id: 'ENSAIO' + (++id), remoteJid: String((p.corpo || {}).number || '') + '@s.whatsapp.net', fromMe: true }, status: 'PENDING' } };
      }
      if (/connectionState/.test(url.pathname)) return { status: 200, body: { instance: { instanceName: 'maria-luisa', state: 'open' } } };
      if (/whatsappNumbers/.test(url.pathname)) return { status: 200, body: ((p.corpo || {}).numbers || []).map(n => ({ exists: true, jid: n + '@s.whatsapp.net', number: n })) };
      if (/fetchInstances/.test(url.pathname)) return { status: 200, body: [{ name: 'maria-luisa', connectionStatus: 'open', ownerJid: (o.dono || '0000') + '@s.whatsapp.net' }] };
      return { status: 200, body: {} };
    }
    // O Batch da Anthropic (a Diretora, a Pesquisadora e a Analista com o batch ligado): o lote termina na hora e
    // cada pedido é respondido pela mesma IA falsa.
    if (h === 'api.anthropic.com' && /\/v1\/messages\/batches/.test(url.pathname)) {
      const m = url.pathname.match(/batches\/([^/]+)(\/results)?$/);
      if (p.metodo === 'POST' && !m) {
        if (o.claude === 'sem_credito') return { status: 400, body: { type: 'error', error: { type: 'invalid_request_error', message: 'Your credit balance is too low to access the Anthropic API.' } } };
        const lid = 'msgbatch_ensaio' + (++id);
        const linhas = [];
        for (const req of ((p.corpo || {}).requests || [])) {
          const ped = pedidoDaIA({ url: 'https://api.anthropic.com/v1/messages', corpo: req.params });
          ped.batch = true;
          gravarPedido(p, req.params, true);
          enviados.ia.push(ped);
          const resp = { ...(minimoDoEsquema(ped.esquema) || {}), ...((o.ia && o.ia(ped)) || {}) };
          ped.resposta = resp; ped.foraDoEsquema = conferirEsquema(resp, ped.esquema);
          const u = uso(ped, JSON.stringify(resp));
          linhas.push(JSON.stringify({ custom_id: req.custom_id, result: { type: 'succeeded', message: { content: [{ type: 'text', text: JSON.stringify(resp) }], stop_reason: 'end_turn', usage: { input_tokens: u.entrada, output_tokens: u.saida } } } }));
        }
        lotes.set(lid, linhas.join('\n') + '\n');
        return { status: 200, body: { id: lid, type: 'message_batch', processing_status: 'in_progress' } };
      }
      if (m && m[2]) return { status: lotes.has(m[1]) ? 200 : 404, body: lotes.get(m[1]) || { error: { type: 'not_found_error' } } };
      if (m) return { status: lotes.has(m[1]) ? 200 : 404, body: { id: m[1], processing_status: lotes.has(m[1]) ? 'ended' : 'canceling' } };
    }
    if (h === 'api.anthropic.com' || (h === 'api.openai.com' && /chat\/completions/.test(url.pathname))) {
      const ped = pedidoDaIA(p);
      enviados.ia.push(ped);
      gravarPedido(p, p.corpo, false);
      if (ped.empresa === 'anthropic' && o.claude === 'sem_credito') return { status: 400, body: { type: 'error', error: { type: 'invalid_request_error', message: 'Your credit balance is too low to access the Anthropic API.' } } };
      if (ped.empresa === 'anthropic' && o.claude === 'fora') return { status: 529, body: { type: 'error', error: { type: 'overloaded_error', message: 'Overloaded' } } };
      const rf = ((p.corpo || {}).response_format || {}).json_schema || {};
      if (ped.empresa === 'openai' && rf.strict === true) {
        ped.esquemaEstrito = conferirEstrito(rf.schema);
        if (ped.esquemaEstrito.length) return { status: 400, body: { error: { message: "Invalid schema for response_format 'resposta': " + ped.esquemaEstrito.join('; '), type: 'invalid_request_error', code: 'invalid_json_schema' } } };
      }
      if (real && ped.empresa === 'openai') return chamarOpenAIDeVerdade(p);
      if (process.env.ENSAIO_IA === 'anthropic' && ped.empresa === 'anthropic') return chamarClaudeDeVerdade(p);
      const base = minimoDoEsquema(ped.esquema) || {};
      const resp = { ...base, ...((o.ia && o.ia(ped)) || {}) };
      ped.resposta = resp;
      ped.foraDoEsquema = conferirEsquema(resp, ped.esquema);
      const texto = JSON.stringify(resp);
      const u = uso(ped, texto);
      if (ped.empresa === 'anthropic') return { status: 200, body: { content: [{ type: 'text', text: texto }], stop_reason: 'end_turn', usage: { input_tokens: u.entrada, output_tokens: u.saida } } };
      return { status: 200, body: { choices: [{ message: { content: texto } }], usage: { prompt_tokens: u.entrada, completion_tokens: u.saida } } };
    }
    if (h === 'api.openai.com' && /audio\/transcriptions/.test(url.pathname)) {
      const t = o.transcricao ? o.transcricao(p) : 'Oi, aqui é um áudio de teste.';
      enviados.transcricoes.push(t);
      return { status: 200, body: { text: t } };
    }
    if (h === 'serpapi.com') {
      const q = Object.fromEntries(url.searchParams); Object.assign(q, p.consulta || {});
      enviados.buscas.push(q);
      // O modo lugar (type=place): o que o Maps publicou de um lugar (place_results).
      if (q.engine === 'google_maps' && q.type === 'place') return { status: 200, body: { place_results: (o.lugar ? o.lugar(q.place_id || '', q)
        : { title: 'Empresa Exemplo', type: ['Empresa'], description: 'Atendimento de segunda a sexta, com agendamento pelo site.', address: 'Rua Exemplo, 1 - Centro, Cidade Exemplo - SC', website: 'https://empresa.exemplo.invalid', rating: 4.6, reviews: 31 }) } };
      if (q.engine === 'google_maps') return { status: 200, body: { local_results: (o.maps ? o.maps(q.q || '', q) : []) } };
      return { status: 200, body: { organic_results: (o.google ? o.google(q.q || '', q) : []) } };
    }
    if (h === 'api.resend.com') { enviados.emails.push(p.corpo); return { status: 200, body: { id: 'email-ensaio-' + (++id) } }; }
    // O GitHub: a leitura (GET) devolve a lista vazia; a criação, a Issue nova.
    if (h === 'api.github.com') { enviados.github.push(p); if (p.metodo === 'GET') return { status: 200, body: [] };
      return { status: 201, body: { number: 1, html_url: 'https://github.invalid/ensaio/1' } }; }
    // A porta de leitura da RXSync (o POST /webhook/maria/estado do n8n de lá, DEC-439): o caso escolhe a resposta (o.estado); sem ele, 503 (desligada).
    if (/n8n/.test(h) && /maria\/estado/.test(url.pathname)) { enviados.negocios.push({ host: h, caminho: url.pathname, corpo: p.corpo });
      // A prova do dia (DEC-562): a RXSync não conhece esse código, e é isso que prova o caminho.
      if ((p.corpo || {}).ref === 'prova-do-caminho') return { status: 404, body: { erro: 'desconhecido' } };
      return o.estado ? o.estado(p.corpo) : { status: 503, body: { erro: 'desligado' } }; }
    if (/n8n/.test(h) && /maria\/saida/.test(url.pathname)) { enviados.negocios.push({ host: h, corpo: p.corpo }); return { status: 202, body: { ok: true } }; }
    enviados.outros.push(p);
    if (o.outro) { const r = o.outro(p); if (r) return r; }
    return { status: 200, body: {} };
  }
  // opcoes: o caso muda o comportamento no meio (por exemplo, o Claude volta: falsos.opcoes.claude = 'ok').
  return { servicos, enviados, opcoes: o };
}

async function chamarClaudeDeVerdade(p) {
  const r = await fetch('https://api.anthropic.com/v1/messages', { method: 'POST', headers: { 'content-type': 'application/json', 'x-api-key': process.env.ANTHROPIC_API_KEY, 'anthropic-version': '2023-06-01' }, body: JSON.stringify(p.corpo) });
  return { status: r.status, body: await r.json().catch(() => ({})) };
}
async function chamarOpenAIDeVerdade(p) {
  const r = await fetch(p.url, { method: 'POST', headers: { 'content-type': 'application/json', authorization: 'Bearer ' + process.env.OPENAI_API_KEY }, body: JSON.stringify(p.corpo) });
  const body = await r.json().catch(() => ({}));
  return { status: r.status, body };
}
