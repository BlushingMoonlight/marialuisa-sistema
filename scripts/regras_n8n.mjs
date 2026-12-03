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
export const LEITURAS = ['SELECT ml.ler_estado() AS estado;', 'SELECT ml.ler_conversa($1) AS conversa;', 'SELECT ml.ler_crm($1, $2) AS crm;'];
// A busca de empresas (DEC-108): o 07 é o único que chama a SerpAPI, com a credencial dela, e o 18 só chama o 07.
export const BUSCA = '07 - Sistema - Buscar empresas';
// A pesquisa na internet (DEC-126): o 08 chama a SerpAPI (o motor geral do Google), com a mesma credencial do 07, e o
// 18 só chama o 08 pela "Pesquisar na internet". Os dois são só leitura e não usam o banco.
export const PESQUISA = '08 - Sistema - Pesquisar na internet';
export const CREDENCIAL_BUSCA = 'SerpAPI (busca de empresas)';
// Sem Google no n8n dela (DEC-114): a agenda do Jean só passa pelo conector dele, no Projeto. O endereço do Google
// não está em hosts_permitidos.json, e nenhuma credencial do Google entra em scripts/credenciais.json (trava 40).
const numero = w => Number((String(w.name || '').match(/^(\d{2}) - /) || [])[1]);
const textoDe = n => JSON.stringify(n.parameters || {});

// A "Buscar empresas" chama o 07: no git, pelo nome ("nome:07 - ..."); no n8n, depois da publicação, pelo código do
// 07, com o nome guardado ao lado (cachedResultName). Os dois valem; outro workflow, não.
function chama(alvo, nome) {
  const v = String(alvo?.value || '');
  return v === 'nome:' + nome || (alvo?.cachedResultName === nome && /^[A-Za-z0-9]{8,40}$/.test(v));
}
// As ferramentas do 18 que chamam outro workflow: cada uma só o seu (DEC-108, DEC-126).
const FERRAMENTAS_18 = { 'Buscar empresas': BUSCA, 'Pesquisar na internet': PESQUISA };

export function perigos(w) {
  const out = [];
  const num = numero(w);
  const s = w.settings || {};
  // Só os 11 comandos ficam "Available in MCP": os 10 a 16, o 19 ("mudar janela"), o 50 ("lembrete"), o 54 ("esquecer
  // alguém") e o 60 ("atualizar o CRM"), os da lista fechada do ADR 0009 (trava 15, DEC-094, DEC-111, DEC-142, DEC-185;
  // o 51, "confirmar marcação", saiu com a DEC-114).
  if (s.availableInMCP === true && !((num >= 10 && num <= 16) || num === 19 || num === 50 || num === 54 || num === 60)) out.push('"Available in MCP" fora dos 10 a 16, do 19, do 50, do 54 e do 60 (trava 15)');
  // Guardar execuções põe no n8n o que passou por elas (o texto das conversas, os números): o vigia desliga
  // (trava 14, DEC-080).
  // Só o valor que está lá e não é o "não guardar": a ausência no vivo é conferida no git (conferir_n8n.mjs).
  if (['saveDataSuccessExecution', 'saveDataErrorExecution'].some(k => k in s && s[k] !== 'none') || ('saveManualExecutions' in s && s.saveManualExecutions !== false))
    out.push('guarda execuções (trava 14)');
  // Guardar o progresso grava os dados de cada nó durante a execução (o texto, os números): também não (trava 14).
  if (s.saveExecutionProgress === true) out.push('guarda o progresso das execuções (trava 14)');
  for (const n of w.nodes || []) {
    const txt = textoDe(n);
    // O MCP Server Trigger e a credencial da leitura só no 18 (DEC-066).
    if (n.type === '@n8n/n8n-nodes-langchain.mcpTrigger' && num !== 18) out.push(`o nó "${n.name}" é um MCP Server Trigger fora do 18`);
    for (const c of Object.values(n.credentials || {})) {
      if (c && c.name === CREDENCIAL_LEITURA && num !== 18) out.push(`o nó "${n.name}" usa a credencial da leitura fora do 18`);
    }
    if (num === 18 && !['@n8n/n8n-nodes-langchain.mcpTrigger', 'n8n-nodes-base.postgresTool', 'n8n-nodes-base.stickyNote',
        '@n8n/n8n-nodes-langchain.toolWorkflow'].includes(n.type))
      out.push(`o 18 só tem o MCP Server Trigger, os nós do banco, a "Buscar empresas" e a "Pesquisar na internet": "${n.name}" (${n.type}) não pode`);
    // As ferramentas do 18 que chamam outro workflow (ADR 0009, DEC-108, DEC-126): a "Buscar empresas", que chama o 07, e
    // a "Pesquisar na internet", que chama o 08; nada mais.
    if (num === 18 && n.type === '@n8n/n8n-nodes-langchain.toolWorkflow'
        && (!Object.hasOwn(FERRAMENTAS_18, n.name) || !chama((n.parameters || {}).workflowId, FERRAMENTAS_18[n.name])))
      out.push(`o nó "${n.name}" do 18 chama outro workflow que não o ${BUSCA} nem o ${PESQUISA}`);
    // O 07 (a busca) e o 08 (a pesquisa) não usam o banco: o que o Projeto pede por eles não grava nada (trava 38).
    if ((num === 7 || num === 8) && /postgres/i.test(n.type || '')) out.push(`o nó "${n.name}" do 0${num} usa o banco (trava 38)`);
    // A SerpAPI só no 07 e no 08 (trava 38).
    if (num !== 7 && num !== 8 && /serpapi\.com/i.test(txt)) out.push(`o nó "${n.name}" chama a SerpAPI fora do 07 e do 08`);
    for (const c of Object.values(n.credentials || {})) if (c && c.name === CREDENCIAL_BUSCA && num !== 7 && num !== 8) out.push(`o nó "${n.name}" usa a credencial da busca fora do 07 e do 08`);
    if (num === 18) for (const c of Object.values(n.credentials || {})) if (c && c.name !== CREDENCIAL_LEITURA) out.push(`o 18 usa outra credencial: "${c.name}"`);
    // Nenhum Google no n8n dela (DEC-114, trava 40): nem o endereço, nem uma credencial do Google.
    if (/googleapis\.com|accounts\.google\.com|oauth2\.googleapis/i.test(txt)) out.push(`o nó "${n.name}" chama o Google: a agenda do Jean só passa pelo Projeto (trava 40)`);
    for (const [t, c] of Object.entries(n.credentials || {})) if (/google|oAuth2Api/i.test(t) || /google/i.test((c && c.name) || '')) out.push(`o nó "${n.name}" usa uma credencial do Google ou OAuth2: a agenda do Jean só passa pelo Projeto (trava 40)`);
    // As três consultas do 18 são fixas (DEC-066, DEC-185): o contato da "Ler conversa" vai só como parâmetro.
    if (num === 18 && n.type === 'n8n-nodes-base.postgresTool' && !LEITURAS.includes(String((n.parameters || {}).query || '').trim()))
      out.push(`o nó "${n.name}" do 18 tem uma consulta fora das três leituras`);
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
    // As leituras: o 18 (o Projeto) e o 17 (as perguntas do Jean pelo WhatsApp, DEC-095; o CRM, DEC-185), nunca outro.
    if (/ml\.(ler_estado|ler_conversa|ler_crm)\b/.test(txt) && num !== 18 && num !== 17) out.push(`o nó "${n.name}" usa a leitura do Projeto fora do 18 e do 17`);
    // As perguntas do CRM ao Jean gravam cada pergunta como feita: só o 62 as chama, uma vez por dia útil (trava 54).
    if (/ml\.perguntas_do_dia\b/.test(txt) && num !== 62) out.push(`o nó "${n.name}" chama as perguntas do CRM fora do 62 (trava 54)`);
  }
  return out;
}

// O que pode mexer em dado ou mandar algo para fora (DEC-054, DEC-075): qualquer credencial (o banco, a Evolution, o
// Resend, a IA), qualquer nó do banco, qualquer chamada HTTP e qualquer chamada a outro workflow (o 30 manda avisos). Um workflow assim, novo ou diferente do git, é desligado
// pelo vigia na hora, mesmo sem cair noutra regra.
export function usaBancoOuEvolution(w) {
  return (w.nodes || []).some(n => /postgres|httpRequest|executeWorkflow$|toolWorkflow$/i.test(n.type || '') || Object.keys(n.credentials || {}).length > 0);
}
