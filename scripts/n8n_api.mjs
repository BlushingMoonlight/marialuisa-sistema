// Conversa com a API pública do n8n (Configurações › n8n API). Usa os segredos N8N_URL e N8N_API_KEY (DEC-037).
// Base: o scripts/n8n_api.mjs do toada-sistema. A diferença: a regra do marcador dos caminhos dos gatilhos (DEC-071).
import { randomBytes } from 'node:crypto';
import fs from 'node:fs'; import path from 'node:path';
export const BASE = (process.env.N8N_URL || '').replace(/\/+$/, '');
const KEY = process.env.N8N_API_KEY || '';

export function exigirConfig() {
  if (!BASE || !KEY) throw new Error('Faltam os segredos N8N_URL e/ou N8N_API_KEY no GitHub (Settings › Secrets and variables › Actions).');
}

// Tentar de novo sozinho só quando a conexão nem abriu (DEC-380): o ConnectTimeout da primeira chamada da Action, a
// conexão recusada, o nome que não resolveu. Nesses casos o pedido não chegou ao n8n, então repetir não aplica nada
// duas vezes. A conexão que caiu no meio (ECONNRESET) só é repetida na leitura (GET), que não muda nada; a gravação que
// caiu no meio não é repetida, porque pode ter sido aplicada. Resposta HTTP de erro nunca é repetida aqui.
export const ESPERAS_MS = [5000, 15000, 30000];   // 4 tentativas no total
const CONEXAO_NAO_ABRIU = /UND_ERR_CONNECT_TIMEOUT|ConnectTimeout|ECONNREFUSED|ENOTFOUND|EAI_AGAIN|ENETUNREACH|EHOSTUNREACH/;
const CONEXAO_CAIU = /ECONNRESET|UND_ERR_SOCKET|EPIPE|ETIMEDOUT|UND_ERR_HEADERS_TIMEOUT|other side closed/;
const textoDoErro = e => [e && e.name, e && e.code, e && e.message, e && e.cause && e.cause.name, e && e.cause && e.cause.code,
  e && e.cause && e.cause.message].filter(Boolean).join(' ');
export function vaiTentarDeNovo(metodo, e) {
  const t = textoDoErro(e);
  if (CONEXAO_NAO_ABRIU.test(t)) return true;
  return metodo === 'GET' && CONEXAO_CAIU.test(t);
}
// Trocáveis só no teste (testes/n8n/publicar_tenta_de_novo.mjs).
export const _teste = { fetch: (...a) => fetch(...a), esperar: ms => new Promise(r => setTimeout(r, ms)) };

export async function buscarComNovasTentativas(metodo, url, opcoes) {
  for (let i = 0; ; i++) {
    try { return await _teste.fetch(url, opcoes); }
    catch (e) {
      if (i >= ESPERAS_MS.length || !vaiTentarDeNovo(metodo, e)) throw e;
      console.log(`::notice title=n8n::${metodo} ${url.replace(BASE, '')}: a conexão falhou antes da resposta (${textoDoErro(e).slice(0, 120)}); tento de novo em ${ESPERAS_MS[i] / 1000} s (tentativa ${i + 2} de ${ESPERAS_MS.length + 1}).`);
      await _teste.esperar(ESPERAS_MS[i]);
    }
  }
}

export async function api(metodo, caminho, corpo) {
  const r = await buscarComNovasTentativas(metodo, BASE + '/api/v1' + caminho, {
    method: metodo,
    headers: { 'X-N8N-API-KEY': KEY, 'Content-Type': 'application/json', accept: 'application/json' },
    body: corpo === undefined ? undefined : JSON.stringify(corpo),
  });
  const txt = await r.text();
  let j; try { j = txt ? JSON.parse(txt) : {}; } catch { j = txt; }
  if (!r.ok) throw new Error(`${metodo} ${caminho} -> HTTP ${r.status}: ${String(txt).slice(0, 400)}`);
  // 200 com algo que não é JSON (uma página de manutenção, um endereço errado): não é a resposta da API.
  if (typeof j !== 'object' || j === null) throw new Error(`${metodo} ${caminho} -> HTTP ${r.status}, mas a resposta não é da API do n8n: ${String(txt).slice(0, 200)}`);
  return j;
}

// Todos os workflows (sem os arquivados), com paginação.
export async function listarWorkflows() {
  const out = []; let cursor = '';
  for (let i = 0; i < 50; i++) {
    const j = await api('GET', '/workflows?limit=100' + (cursor ? '&cursor=' + encodeURIComponent(cursor) : ''));
    if (!Array.isArray(j.data)) throw new Error('a lista de workflows do n8n veio sem "data" (a resposta não é da API do n8n)');
    out.push(...j.data);
    cursor = j.nextCursor;
    if (!cursor) break;
  }
  return out.filter(w => !w.isArchived);
}

// Chaves de "settings" que a API do n8n aceita. Se a versão instalada recusar alguma, a publicação tenta de novo só
// com as básicas (SETTINGS_BASICAS).
const SETTINGS_OK = ['saveExecutionProgress', 'saveManualExecutions', 'saveDataErrorExecution', 'saveDataSuccessExecution',
  'executionTimeout', 'errorWorkflow', 'timezone', 'executionOrder', 'binaryMode', 'callerPolicy', 'callerIds',
  'timeSavedMode', 'timeSavedPerExecution', 'redactionPolicy', 'availableInMCP', 'customTelemetryTags'];
export const SETTINGS_BASICAS = ['saveExecutionProgress', 'saveManualExecutions', 'saveDataErrorExecution', 'saveDataSuccessExecution',
  'executionTimeout', 'errorWorkflow', 'timezone', 'executionOrder', 'callerPolicy', 'callerIds'];
export function corpoWorkflow(w, chaves = SETTINGS_OK) {
  const settings = {};
  for (const k of chaves) if (w.settings && w.settings[k] !== undefined) settings[k] = w.settings[k];
  return { name: w.name, nodes: w.nodes, connections: w.connections || {}, settings };
}

// Nome do arquivo no repositório para um workflow ("4/9 - Teste" -> "4_9 - Teste.json").
export function nomeArquivo(nome) {
  return String(nome).replace(/[\/\\:*?"<>|]/g, '_').replace(/\s+/g, ' ').trim() + '.json';
}

// Sub-workflow chamado pelo nome: no arquivo, o nó "Executar workflow" guarda "nome:NN - Área - Nome" no workflowId,
// porque o n8n dá um código novo a cada workflow criado. Na publicação, o nome vira o código real.
export function nomesChamados(w) {
  const out = [];
  for (const n of w.nodes || []) {
    if (!/\.(executeWorkflow|toolWorkflow)$/.test(n.type || '') || n.disabled) continue;
    const alvo = n.parameters?.workflowId;
    const nome = typeof alvo?.value === 'string' && alvo.value.startsWith('nome:') ? alvo.value.slice(5) : alvo?.cachedResultName;
    if (nome && !out.includes(nome)) out.push(nome);
  }
  return out;
}
// O workflow de erro pelo nome ("errorWorkflow": "nome:01 - Sistema - Falhas").
export function nomeDoErro(w) {
  const e = w.settings?.errorWorkflow;
  return typeof e === 'string' && e.startsWith('nome:') ? e.slice(5) : '';
}
// Quem precisa existir no n8n antes deste: os sub-workflows chamados e o workflow de erro.
export function dependencias(w) {
  const d = nomesChamados(w); const e = nomeDoErro(w);
  if (e && !d.includes(e)) d.push(e);
  return d;
}
function acharUm(vivos, nome) {
  const achados = vivos.filter(v => v.name === nome);
  if (achados.length !== 1) throw new Error(`o workflow "${nome}" ${achados.length ? 'existe ' + achados.length + ' vezes' : 'não existe'} no n8n`);
  return achados[0];
}
// semErro: o workflow de erro que ainda não existe no n8n fica de fora (a publicação liga numa segunda passada); serve
// para o ciclo do 01 (que chama o 30) com o 30 (que tem o 01 como workflow de erro) na primeira instalação. Do mesmo
// jeito, o workflow que chama a si mesmo (o 24, DEC-233) e ainda não existe vai criado com a chamada vazia, e a
// publicação põe o próprio id logo depois de criar, antes de ligar (chamaASiMesmo diz quando; comProprioId põe o id).
export function chamaASiMesmo(w, vivos) {
  return nomesChamados(w).includes(w.name) && !(vivos || []).some(v => v.name === w.name);
}
export function comProprioId(nodes, nome, id) {
  return (nodes || []).map(n => {
    const rl = n.parameters?.workflowId;
    if (!/\.(executeWorkflow|toolWorkflow)$/.test(n.type || '') || !rl || rl.cachedResultName !== nome || rl.value) return n;
    return { ...n, parameters: { ...n.parameters, workflowId: { ...rl, value: id, mode: 'id' } } };
  });
}
export function resolverNomes(w, vivos, semErro = false) {
  const troca = o => {
    if (Array.isArray(o)) return o.map(troca);
    if (!o || typeof o !== 'object') return o;
    if (o.__rl && typeof o.value === 'string' && o.value.startsWith('nome:')) {
      const nome = o.value.slice(5);
      if (semErro && nome === w.name && !vivos.some(v => v.name === nome)) return { ...o, value: '', mode: 'id', cachedResultName: nome };
      return { ...o, value: acharUm(vivos, nome).id, mode: 'id', cachedResultName: nome };
    }
    return Object.fromEntries(Object.entries(o).map(([k, v]) => [k, troca(v)]));
  };
  const settings = { ...(w.settings || {}) };
  const erro = nomeDoErro(w);
  if (erro) {
    if (semErro && !vivos.some(v => v.name === erro)) delete settings.errorWorkflow;
    else settings.errorWorkflow = acharUm(vivos, erro).id;
  }
  return { ...w, nodes: troca(w.nodes || []), settings };
}
// O contrário da resolverNomes, para a cópia diária: o n8n guarda o workflow de erro e o sub-workflow chamado pelo id;
// no git eles ficam pelo nome ("nome:NN - Área - Nome"), que é o que o conferir_n8n.mjs exige. Sem isto, a primeira
// cópia que gravasse algo deixaria a main reprovada e travaria o "Publicar".
export function nomesDeVolta(w, vivos) {
  const porId = new Map((vivos || []).map(v => [String(v.id), v.name]));
  const troca = o => {
    if (Array.isArray(o)) return o.map(troca);
    if (!o || typeof o !== 'object') return o;
    if (o.__rl && o.mode === 'id' && porId.has(String(o.value))) {
      const { cachedResultName, cachedResultUrl, ...resto } = o;
      return { ...resto, value: 'nome:' + porId.get(String(o.value)) };
    }
    return Object.fromEntries(Object.entries(o).map(([k, v]) => [k, troca(v)]));
  };
  const settings = { ...(w.settings || {}) };
  if (settings.errorWorkflow && porId.has(String(settings.errorWorkflow))) settings.errorWorkflow = 'nome:' + porId.get(String(settings.errorWorkflow));
  return { ...w, nodes: troca(w.nodes || []), settings };
}
// Ordem de publicação: quem é chamado vai antes de quem o chama; o workflow de erro também, a não ser que ele chame
// este, direto ou por uma corrente de chamadas (o 01 chama o 30, o 30 chama o 25, e o 30 e o 25 têm o 01 como workflow
// de erro): aí vale só a chamada, e o erro entra depois. O workflow de erro já existe no n8n (ou é tirado das
// configurações até existir, a resolverNomes), então publicar antes dele não quebra nada.
export function ordenarPorDependencias(itens) {
  const nomes = new Set(itens.map(i => i.w.name));
  const porNome = new Map(itens.map(i => [i.w.name, i.w]));
  // Chega de "de" a "ate" só por chamadas, entre os workflows desta publicação.
  const chega = (de, ate, vistos = new Set()) => {
    if (vistos.has(de) || !porNome.has(de)) return false;
    vistos.add(de);
    return nomesChamados(porNome.get(de)).some(n => n === ate || chega(n, ate, vistos));
  };
  const precisa = i => dependencias(i.w).filter(n => nomes.has(n) && n !== i.w.name
    && !(n === nomeDoErro(i.w) && chega(n, i.w.name)));
  const feito = new Set(), out = [];
  const visita = (i, pilha = new Set()) => {
    if (feito.has(i.w.name)) return;
    if (pilha.has(i.w.name)) throw new Error(`dependência circular entre workflows ("${i.w.name}")`);
    pilha.add(i.w.name);
    for (const n of precisa(i)) visita(itens.find(x => x.w.name === n), pilha);
    feito.add(i.w.name); out.push(i);
  };
  itens.forEach(i => visita(i));
  return out;
}

// O que o arquivo pede e o n8n não tem (DEC-108). Devolve o primeiro motivo achado, ou '' quando o n8n já está igual.
// Pega o que ficou para trás (não publicado, desligado, mudado na tela do n8n). Os parâmetros são comparados como
// "o arquivo cabe no n8n", porque o n8n acrescenta valores padrão; por isso, um parâmetro TIRADO do arquivo não aparece
// aqui: quem garante essa mudança é a Action, que publica também todo arquivo mudado no push (--alterados).
// Compara: os nós pelo nome (tipo, versão, parâmetros, credenciais pelo nome e os campos de comportamento), as
// ligações nos dois sentidos, as configurações que o arquivo traz e se está ativo. O id e a posição não contam.
function contem(vivo, arq) {
  if (arq === null || typeof arq !== 'object') return vivo === arq || (vivo !== undefined && JSON.stringify(vivo) === JSON.stringify(arq));
  if (Array.isArray(arq)) return Array.isArray(vivo) && vivo.length === arq.length && arq.every((x, i) => contem(vivo[i], x));
  if (!vivo || typeof vivo !== 'object' || Array.isArray(vivo)) return false;
  return Object.keys(arq).every(k => contem(vivo[k], arq[k]));
}
// A credencial vale pelo tipo e pelo nome; o id do n8n não conta (DEC-079). A diferença diz os nomes, nunca o valor.
const credenciais = n => Object.fromEntries(Object.entries(n.credentials || {}).sort(([a], [b]) => a.localeCompare(b)).map(([t, c]) => [t, (c && c.name) || '(sem nome)']));
const comoTexto = cs => Object.entries(cs).map(([t, nome]) => `${t}: "${nome}"`).join(', ') || 'nenhuma';
// Os campos do nó (fora os parâmetros) que mudam o que ele faz. Falso, vazio e ausente valem o mesmo.
const CAMPOS_DO_NO = ['disabled', 'onError', 'retryOnFail', 'maxTries', 'waitBetweenTries', 'alwaysOutputData', 'executeOnce', 'webhookId'];
const campo = v => (v === false || v === '' || v === undefined || v === null ? null : v);
// Os workflows chamados por outro (sub-workflows) ficam sempre ligados: a publicação os liga, o vigia espera que
// estejam ligados, e o arquivo diz "active": true (o conferir_n8n.mjs cobra). É a mesma regra nos três (o 07 é o
// modelo; DEC-113).
export function chamadosDaPasta(pasta = 'n8n') {
  const todos = [];
  for (const f of fs.readdirSync(pasta).filter(x => x.endsWith('.json'))) {
    try { todos.push(JSON.parse(fs.readFileSync(path.join(pasta, f), 'utf8'))); } catch (e) { /* o conferir acusa o JSON inválido */ }
  }
  return new Set(todos.flatMap(w => nomesChamados(w)));
}
// Ligado ou desligado, como o arquivo manda (o chamado, sempre ligado).
export const deveFicarLigado = (arquivo, chamados) => !!arquivo.active || !!(chamados && chamados.has(arquivo.name));

export function diferencaDoVivo(arquivo, vivo, vivos, chamados) {
  if (!vivo) return 'não existe no n8n';
  // O caminho dos gatilhos não conta: no git ele é o marcador, no n8n é o de verdade (DEC-071).
  const w = semCaminhos(resolverNomes(arquivo, vivos), vivo);
  const ligarArquivo = deveFicarLigado(w, chamados);
  if (ligarArquivo !== !!vivo.active) return ligarArquivo ? 'está desligado no n8n' : 'está ligado no n8n';
  const vivosPorNome = new Map((vivo.nodes || []).map(n => [n.name, n]));
  if ((w.nodes || []).length !== vivosPorNome.size) return `o número de nós é diferente (${(w.nodes || []).length} no arquivo, ${vivosPorNome.size} no n8n)`;
  for (const n of w.nodes || []) {
    const v = vivosPorNome.get(n.name);
    if (!v) return `o nó "${n.name}" não existe no n8n`;
    if (v.type !== n.type || Number(v.typeVersion) !== Number(n.typeVersion)) return `o nó "${n.name}" tem outro tipo ou versão`;
    for (const k of CAMPOS_DO_NO) if (JSON.stringify(campo(v[k])) !== JSON.stringify(campo(n[k]))) return `o nó "${n.name}" muda em ${k}`;
    if (!contem(v.parameters || {}, n.parameters || {})) return `os parâmetros do nó "${n.name}" são diferentes`;
    if (JSON.stringify(credenciais(v)) !== JSON.stringify(credenciais(n)))
      return `as credenciais do nó "${n.name}" são diferentes (no git: ${comoTexto(credenciais(n))}; no n8n: ${comoTexto(credenciais(v))})`;
  }
  if (!contem(vivo.connections || {}, w.connections || {}) || !contem(w.connections || {}, vivo.connections || {})) return 'as ligações entre os nós são diferentes';
  // Uma configuração fora das básicas pode faltar no n8n: a publicação a tira quando a versão do n8n a recusa.
  for (const [k, val] of Object.entries(w.settings || {})) {
    const vv = (vivo.settings || {})[k];
    if (vv === undefined && !SETTINGS_BASICAS.includes(k)) continue;
    if (!contem(vv, val)) return `a configuração ${k} é diferente`;
  }
  return '';
}

// ---------------------------------------------------------------------------------------------------------------
// O marcador dos caminhos (DEC-071): o caminho de cada Webhook e do MCP Server Trigger fica só no Bitwarden e no n8n.
// No git, o campo "path" guarda o MARCADOR. Ficam fora o 00 e o 03, que a Action chama pelo caminho fixo.
// ---------------------------------------------------------------------------------------------------------------
export const MARCADOR = 'caminho-guardado-no-bitwarden';
const TIPOS_GATILHO = ['n8n-nodes-base.webhook', '@n8n/n8n-nodes-langchain.mcpTrigger'];
// Todo nó com caminho e webhookId conta como gatilho (o Webhook, o MCP Server Trigger, o formulário...).
export const ehGatilhoComCaminho = n => !!n && (TIPOS_GATILHO.includes(n.type) || (!!n.webhookId && typeof (n.parameters || {}).path === 'string'));
// O 00 e o 03 (as Actions do GitHub) e as portas da API dos negócios (90 a 92, ADR 0014): o endereço é fixo e público; quem
// entra é decidido pela chave, conferida no banco (DEC-256).
export const caminhoFixo = w => /^(0[03]|9[0-2]) - /.test(String((w && w.name) || ''));
// Um caminho novo, longo e aleatório; nunca o webhookId do nó (que vai para o git).
export function novoCaminho() { return 'ml-' + randomBytes(24).toString('hex'); }

// Para gravar no git (a cópia diária): troca o caminho de cada gatilho pelo marcador.
export function trocarPorMarcador(w) {
  if (caminhoFixo(w)) return w;
  return { ...w, nodes: (w.nodes || []).map(n => ehGatilhoComCaminho(n) ? { ...n, parameters: { ...(n.parameters || {}), path: MARCADOR } } : n) };
}

// Para publicar: põe no lugar do marcador o caminho que o nó já tem no n8n (pelo nome do nó). Gatilho novo, sem caminho
// no n8n ou pedido em "trocar" ganha um caminho aleatório. Devolve { w, novos } (os nomes dos nós com caminho novo).
export function aplicarCaminhos(w, vivo, trocar = false) {
  if (caminhoFixo(w)) return { w, novos: [] };
  const vivosPorNome = new Map(((vivo && vivo.nodes) || []).map(n => [n.name, n]));
  const novos = [];
  const nodes = (w.nodes || []).map(n => {
    if (!ehGatilhoComCaminho(n)) return n;
    const v = vivosPorNome.get(n.name);
    const atual = v && v.type === n.type ? String((v.parameters || {}).path || '') : '';
    let path = atual;
    if (trocar || !atual || atual === MARCADOR || atual === n.webhookId || atual.includes(':')) { path = novoCaminho(); novos.push(n.name); }
    return { ...n, parameters: { ...(n.parameters || {}), path } };
  });
  return { w: { ...w, nodes }, novos };
}

// Para comparar com o n8n: o caminho do arquivo passa a ser o do vivo (o caminho nunca conta como diferença).
function semCaminhos(w, vivo) {
  if (caminhoFixo(w)) return w;
  const vivosPorNome = new Map(((vivo && vivo.nodes) || []).map(n => [n.name, n]));
  return { ...w, nodes: (w.nodes || []).map(n => {
    if (!ehGatilhoComCaminho(n)) return n;
    const v = vivosPorNome.get(n.name);
    const p = { ...(n.parameters || {}) };
    if (v && v.parameters && v.parameters.path !== undefined) p.path = v.parameters.path; else delete p.path;
    return { ...n, parameters: p };
  }) };
}
