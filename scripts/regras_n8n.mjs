// As regras de perigo dos workflows da Maria Luísa (DEC-054, DEC-066, DEC-071; travas 11, 15, 17, 26 e 28). Valem para o
// arquivo do git (scripts/conferir_n8n.mjs, em todo PR, na publicação e na cópia) e para o workflow vivo no n8n
// (scripts/vigiar_n8n.mjs, de hora em hora: o vigia desliga o workflow que cair numa delas).
// perigos(w) devolve a lista dos problemas (vazia: nenhum).
import fs from 'node:fs'; import path from 'node:path'; import { fileURLToPath } from 'node:url';

const AQUI = path.dirname(fileURLToPath(import.meta.url));
export const HOSTS = JSON.parse(fs.readFileSync(path.join(AQUI, 'hosts_permitidos.json'), 'utf8')).hosts;
// As únicas variáveis do servidor que um workflow lê (DEC-050).
export const VARIAVEIS = ['ML_HMAC_CHAVE', 'ML_JEAN_WHATSAPP', 'ML_JEAN_EMAIL'];
export const CREDENCIAL_LEITURA = 'Banco da Maria Luísa (leitura)';
export const LEITURAS = ['SELECT ml.ler_estado() AS estado;', 'SELECT ml.ler_conversa($1) AS conversa;'];
// A busca de empresas (DEC-108): o 07 é o único que chama a SerpAPI, com a credencial dela, e o 18 só chama o 07.
export const BUSCA = '07 - Sistema - Buscar empresas';
export const CREDENCIAL_BUSCA = 'SerpAPI (busca de empresas)';
// A agenda do Jean (DEC-102, DEC-111): o 53 é o único que chama o Google, com a credencial dele (trava 40).
export const CREDENCIAL_AGENDA = 'Google Agenda (Maria Luísa)';
const numero = w => Number((String(w.name || '').match(/^(\d{2}) - /) || [])[1]);
const textoDe = n => JSON.stringify(n.parameters || {});

// A "Buscar empresas" chama o 07: no git, pelo nome ("nome:07 - ..."); no n8n, depois da publicação, pelo código do
// 07, com o nome guardado ao lado (cachedResultName). Os dois valem; outro workflow, não.
function chamaABusca(alvo) {
  const v = String(alvo?.value || '');
  return v === 'nome:' + BUSCA || (alvo?.cachedResultName === BUSCA && /^[A-Za-z0-9]{8,40}$/.test(v));
}

export function perigos(w) {
  const out = [];
  const num = numero(w);
  const s = w.settings || {};
  // Só os 10 comandos ficam "Available in MCP": os 10 a 16, o 19 ("mudar janela"), o 50 ("lembrete") e o 51
  // ("confirmar marcação"), os da lista fechada do ADR 0009 (trava 15, DEC-094, DEC-111).
  if (s.availableInMCP === true && !((num >= 10 && num <= 16) || num === 19 || num === 50 || num === 51)) out.push('"Available in MCP" fora dos 10 a 16, do 19, do 50 e do 51 (trava 15)');
  // Guardar execuções põe no n8n o que passou por elas (o código do lote, o texto das conversas): o vigia desliga
  // (trava 14, DEC-080).
  // Só o valor que está lá e não é o "não guardar": a ausência no vivo é conferida no git (conferir_n8n.mjs).
  if (['saveDataSuccessExecution', 'saveDataErrorExecution'].some(k => k in s && s[k] !== 'none') || ('saveManualExecutions' in s && s.saveManualExecutions !== false))
    out.push('guarda execuções (trava 14)');
  for (const n of w.nodes || []) {
    const txt = textoDe(n);
    // O MCP Server Trigger e a credencial da leitura só no 18 (DEC-066).
    if (n.type === '@n8n/n8n-nodes-langchain.mcpTrigger' && num !== 18) out.push(`o nó "${n.name}" é um MCP Server Trigger fora do 18`);
    for (const c of Object.values(n.credentials || {})) {
      if (c && c.name === CREDENCIAL_LEITURA && num !== 18) out.push(`o nó "${n.name}" usa a credencial da leitura fora do 18`);
    }
    if (num === 18 && !['@n8n/n8n-nodes-langchain.mcpTrigger', 'n8n-nodes-base.postgresTool', 'n8n-nodes-base.stickyNote',
        '@n8n/n8n-nodes-langchain.toolWorkflow'].includes(n.type))
      out.push(`o 18 só tem o MCP Server Trigger, os nós do banco e a "Buscar empresas": "${n.name}" (${n.type}) não pode`);
    // A terceira ferramenta do 18 (ADR 0009, DEC-108): só a "Buscar empresas", que chama o 07 e nada mais.
    if (num === 18 && n.type === '@n8n/n8n-nodes-langchain.toolWorkflow'
        && (n.name !== 'Buscar empresas' || !chamaABusca((n.parameters || {}).workflowId)))
      out.push(`o nó "${n.name}" do 18 chama outro workflow que não o ${BUSCA}`);
    // O 07 (a busca) não usa o banco: o que o Projeto pede por ele não grava nada (trava 38).
    if (num === 7 && /postgres/i.test(n.type || '')) out.push(`o nó "${n.name}" do 07 usa o banco (trava 38)`);
    // A SerpAPI só no 07 (trava 38).
    if (num !== 7 && /serpapi\.com/i.test(txt)) out.push(`o nó "${n.name}" chama a SerpAPI fora do 07`);
    for (const c of Object.values(n.credentials || {})) if (c && c.name === CREDENCIAL_BUSCA && num !== 7) out.push(`o nó "${n.name}" usa a credencial da busca fora do 07`);
    if (num === 18) for (const c of Object.values(n.credentials || {})) if (c && c.name !== CREDENCIAL_LEITURA) out.push(`o 18 usa outra credencial: "${c.name}"`);
    // O Google (a agenda do Jean) só no 53, e o 53 não usa o banco para gravar: só lê as regras (trava 40).
    if (num !== 53 && /googleapis\.com/i.test(txt)) out.push(`o nó "${n.name}" chama o Google fora do 53`);
    for (const c of Object.values(n.credentials || {})) if (c && c.name === CREDENCIAL_AGENDA && num !== 53) out.push(`o nó "${n.name}" usa a credencial da agenda fora do 53`);
    if (num === 53 && /postgres/i.test(n.type || '') && String((n.parameters || {}).query || '').trim() !== 'SELECT ml.agenda_regras() AS r;')
      out.push(`o nó "${n.name}" do 53 faz no banco outra coisa que ler as regras da agenda (trava 40)`);
    // No 53, só a leitura de livre e ocupado, a criação da agenda dela e o evento nela: nunca a lista de eventos da
    // agenda principal (trava 40).
    if (num === 53 && n.type === 'n8n-nodes-base.httpRequest') {
      const u = String((n.parameters || {}).url || '');
      if (!(u === 'https://www.googleapis.com/calendar/v3/freeBusy' || u === 'https://www.googleapis.com/calendar/v3/calendars'
            || /^=https:\/\/www\.googleapis\.com\/calendar\/v3\/calendars\/\{\{.*\}\}\/events$/.test(u)) || /primary/.test(u)
          || String((n.parameters || {}).method || 'GET') !== 'POST')
        out.push(`o nó "${n.name}" do 53 chama o Google fora das três chamadas permitidas (trava 40)`);
    }
    // As duas consultas do 18 são fixas (DEC-066): o contato da "Ler conversa" vai só como parâmetro.
    if (num === 18 && n.type === 'n8n-nodes-base.postgresTool' && !LEITURAS.includes(String((n.parameters || {}).query || '').trim()))
      out.push(`o nó "${n.name}" do 18 tem uma consulta fora das duas leituras`);
    // Variáveis do servidor: só as três, sempre pelo nome (DEC-050, DEC-058). $env sem nome (o objeto inteiro, uma
    // chave calculada) é reprovado.
    for (const m of txt.matchAll(/\$env(?:\.([A-Za-z0-9_]+)|\[\s*\\?["']([A-Za-z0-9_]+)\\?["']\s*\])?/g)) {
      const nome = m[1] || m[2];
      if (!nome) out.push(`o nó "${n.name}" usa o $env sem o nome de uma variável`);
      else if (!VARIAVEIS.includes(nome)) out.push(`o nó "${n.name}" lê a variável ${nome}`);
    }
    if (/process\.env/.test(txt)) out.push(`o nó "${n.name}" lê process.env`);
    // Endereços: só os da lista (DEC-054). A nota (sticky note) não chama nada e fica de fora. Usuário e senha no
    // endereço (algo@host) escondem o host de verdade: reprovado.
    if (n.type !== 'n8n-nodes-base.stickyNote') {
      for (const m of txt.matchAll(/https?:\/\/([A-Za-z0-9.-]+)/g)) if (!HOSTS.includes(m[1].toLowerCase())) out.push(`o nó "${n.name}" chama ${m[1]}, fora de scripts/hosts_permitidos.json`);
      if (/https?:\/\/[^\/\s"'\\]*@/.test(txt)) out.push(`o nó "${n.name}" tem um endereço com "@" antes do caminho`);
    }
    if (n.type === 'n8n-nodes-base.httpRequest' && /^=/.test(String((n.parameters || {}).url || '')) && !/^=\s*https:\/\/[A-Za-z0-9.-]+\//.test(String(n.parameters.url)))
      out.push(`o nó "${n.name}" monta o endereço por expressão, sem um endereço fixo da lista na frente`);
    // Código: nada de rede nem de módulo além do crypto.
    if (n.type === 'n8n-nodes-base.code') {
      const js = String((n.parameters || {}).jsCode || (n.parameters || {}).pythonCode || '');
      if (/\bfetch\s*\(|helpers\.httpRequest|XMLHttpRequest|\bimport\s*\(/.test(js)) out.push(`o nó de código "${n.name}" chama a rede`);
      for (const m of js.matchAll(/require\(\s*['"]([^'"]+)['"]\s*\)/g)) if (m[1] !== 'crypto') out.push(`o nó de código "${n.name}" usa o módulo ${m[1]}`);
    }
    // A chave geral da Evolution nunca: nada das rotas de instância (trava 17).
    if (/\/instance\/(create|delete|logout|restart|fetchInstances|setPresence)|\/settings\/set|AUTHENTICATION_API_KEY/i.test(txt)) out.push(`o nó "${n.name}" chama uma rota da chave geral da Evolution`);
  }
  return out;
}

// As regras que só valem para o arquivo do git: quem pode citar o quê.
export function regrasDoGit(w) {
  const out = [];
  const num = numero(w);
  for (const n of w.nodes || []) {
    const txt = textoDe(n);
    if (/ml\.(mudar_nao_responder|nao_responder)\b/.test(txt) && num !== 16) out.push(`o nó "${n.name}" cita a lista dos que ela não responde fora do 16 (trava 28)`);
    if (/ml\.(publicar_manual|manuais)\b/.test(txt) && num !== 3) out.push(`o nó "${n.name}" cita os manuais fora do 03 (trava 11); leia pela ml.ler_manual`);
    // As duas leituras: o 18 (o Projeto) e o 17 (as perguntas do Jean pelo WhatsApp, DEC-095), nunca outro.
    if (/ml\.(ler_estado|ler_conversa)\b/.test(txt) && num !== 18 && num !== 17) out.push(`o nó "${n.name}" usa a leitura do Projeto fora do 18 e do 17`);
  }
  return out;
}

// O que pode mexer em dado ou mandar algo para fora (DEC-054, DEC-075): qualquer credencial (o banco, a Evolution, o
// Resend, a IA), qualquer nó do banco, qualquer chamada HTTP e qualquer chamada a outro workflow (o 30 manda avisos). Um workflow assim, novo ou diferente do git, é desligado
// pelo vigia na hora, mesmo sem cair noutra regra.
export function usaBancoOuEvolution(w) {
  return (w.nodes || []).some(n => /postgres|httpRequest|executeWorkflow$|toolWorkflow$/i.test(n.type || '') || Object.keys(n.credentials || {}).length > 0);
}
