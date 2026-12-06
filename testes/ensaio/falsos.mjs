// Os serviços de fora, falsos, para o ensaio (testes/ensaio/): a Evolution, a IA (o Claude e a OpenAI), a
// transcrição, a SerpAPI (o Maps e o Google), o Resend, o GitHub e os negócios (a saída). Cada um grava o que seria
// enviado em `enviados`, e nada sai da máquina. Com ENSAIO_IA=openai (e a OPENAI_API_KEY), só o pedido de conversa à
// OpenAI vai à OpenAI de verdade (o ensaio com os modelos reais); o resto continua falso.
// Os números, nomes e endereços aqui são inventados.

// Um objeto mínimo que cabe no esquema (o texto vazio, o falso, o zero, a lista vazia, o primeiro do enum).
export function minimoDoEsquema(e) {
  if (!e || typeof e !== 'object') return null;
  if (Array.isArray(e.type)) return minimoDoEsquema({ ...e, type: e.type.find(t => t !== 'null') || 'null' });
  if (e.enum) return e.enum[0];
  switch (e.type) {
    case 'object': return Object.fromEntries(Object.entries(e.properties || {}).map(([k, v]) => [k, minimoDoEsquema(v)]));
    case 'array': return [];
    case 'string': return '';
    case 'boolean': return false;
    case 'integer': case 'number': return 0;
    case 'null': return null;
    default: return null;
  }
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

// servicosFalsos({ ia, maps, google, transcricao, claude, evolution, negocio })
//  ia(pedido) devolve um objeto parcial (por cima do mínimo do esquema) ou null; pedido = { empresa, modelo, sistema,
//    pedido, esquema };
//  claude: 'ok' | 'sem_credito' | 'fora' (como o Claude responde; 'sem_credito' é o 402 de cobrança);
//  maps(termo) e google(termo) devolvem os resultados; transcricao() devolve o texto do áudio;
//  evolution(pedido) pode devolver { status, body } para mudar a resposta (o número sem WhatsApp, o envio que falha).
export function servicosFalsos(opcoes = {}) {
  const o = { claude: 'ok', ...opcoes };
  const enviados = { whatsapp: [], evolution: [], emails: [], negocios: [], github: [], ia: [], buscas: [], transcricoes: [], outros: [] };
  let id = 0;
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
    if (h === 'api.anthropic.com' || (h === 'api.openai.com' && /chat\/completions/.test(url.pathname))) {
      const ped = pedidoDaIA(p);
      enviados.ia.push(ped);
      if (ped.empresa === 'anthropic' && o.claude === 'sem_credito') return { status: 400, body: { type: 'error', error: { type: 'invalid_request_error', message: 'Your credit balance is too low to access the Anthropic API.' } } };
      if (ped.empresa === 'anthropic' && o.claude === 'fora') return { status: 529, body: { type: 'error', error: { type: 'overloaded_error', message: 'Overloaded' } } };
      if (real && ped.empresa === 'openai') return chamarOpenAIDeVerdade(p);
      const base = minimoDoEsquema(ped.esquema) || {};
      const resp = { ...base, ...((o.ia && o.ia(ped)) || {}) };
      ped.resposta = resp;
      ped.foraDoEsquema = conferirEsquema(resp, ped.esquema);
      const texto = JSON.stringify(resp);
      if (ped.empresa === 'anthropic') return { status: 200, body: { content: [{ type: 'text', text: texto }], stop_reason: 'end_turn', usage: { input_tokens: 1000, output_tokens: 100 } } };
      return { status: 200, body: { choices: [{ message: { content: texto } }], usage: { prompt_tokens: 1000, completion_tokens: 100 } } };
    }
    if (h === 'api.openai.com' && /audio\/transcriptions/.test(url.pathname)) {
      const t = o.transcricao ? o.transcricao(p) : 'Oi, aqui é um áudio de teste.';
      enviados.transcricoes.push(t);
      return { status: 200, body: { text: t } };
    }
    if (h === 'serpapi.com') {
      const q = Object.fromEntries(url.searchParams); Object.assign(q, p.consulta || {});
      enviados.buscas.push(q);
      if (q.engine === 'google_maps') return { status: 200, body: { local_results: (o.maps ? o.maps(q.q || '', q) : []) } };
      return { status: 200, body: { organic_results: (o.google ? o.google(q.q || '', q) : []) } };
    }
    if (h === 'api.resend.com') { enviados.emails.push(p.corpo); return { status: 200, body: { id: 'email-ensaio-' + (++id) } }; }
    if (h === 'api.github.com') { enviados.github.push(p); return { status: 201, body: { number: 1, html_url: 'https://github.invalid/ensaio/1' } }; }
    if (/n8n/.test(h) && /maria\/saida/.test(url.pathname)) { enviados.negocios.push({ host: h, corpo: p.corpo }); return { status: 202, body: { ok: true } }; }
    enviados.outros.push(p);
    if (o.outro) { const r = o.outro(p); if (r) return r; }
    return { status: 200, body: {} };
  }
  // opcoes: o caso muda o comportamento no meio (por exemplo, o Claude volta: falsos.opcoes.claude = 'ok').
  return { servicos, enviados, opcoes: o };
}

async function chamarOpenAIDeVerdade(p) {
  const r = await fetch(p.url, { method: 'POST', headers: { 'content-type': 'application/json', authorization: 'Bearer ' + process.env.OPENAI_API_KEY }, body: JSON.stringify(p.corpo) });
  const body = await r.json().catch(() => ({}));
  return { status: r.status, body };
}
