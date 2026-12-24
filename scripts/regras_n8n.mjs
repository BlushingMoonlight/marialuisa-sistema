// As regras de perigo dos workflows da Maria Luísa (DEC-054, DEC-066, DEC-071; travas 11, 15, 17, 26 e 28). Valem para o
// arquivo do git (scripts/conferir_n8n.mjs, em todo PR, na publicação e na cópia) e para o workflow vivo no n8n
// (scripts/vigiar_n8n.mjs, de hora em hora: o vigia desliga o workflow que cair numa delas).
// perigos(w) devolve a lista dos problemas (vazia: nenhum).
import fs from 'node:fs'; import path from 'node:path'; import { fileURLToPath } from 'node:url';

const AQUI = path.dirname(fileURLToPath(import.meta.url));
export const HOSTS = JSON.parse(fs.readFileSync(path.join(AQUI, 'hosts_permitidos.json'), 'utf8')).hosts;
// As origens que um webhook aceita (allowedOrigins): o webhook não chama a origem, só a aceita; só a da lista e só no
// workflow dela (DEC-296, trava 94).
export const ORIGENS = JSON.parse(fs.readFileSync(path.join(AQUI, 'hosts_permitidos.json'), 'utf8')).origens || [];
// As únicas variáveis do servidor que um workflow lê (DEC-050).
export const VARIAVEIS = ['ML_HMAC_CHAVE', 'ML_JEAN_WHATSAPP', 'ML_JEAN_EMAIL'];
// O endereço secreto da agenda do Jean (DEC-197, trava 56): uma variável só do 09, que só ele lê.
export const VARIAVEL_AGENDA = 'ML_AGENDA_ICAL';
export const AGENDA = '09 - Sistema - Ler a agenda';
// O 09 só lê a agenda e grava no banco: o gatilho de tempo, o código, as decisões, o banco, a leitura do endereço e o
// aviso pelo 30. Nunca a IA, a Evolution, o e-mail nem outro workflow (trava 56).
const TIPOS_09 = ['n8n-nodes-base.stickyNote', 'n8n-nodes-base.scheduleTrigger', 'n8n-nodes-base.code', 'n8n-nodes-base.if',
  'n8n-nodes-base.postgres', 'n8n-nodes-base.httpRequest', 'n8n-nodes-base.executeWorkflow'];
export const CREDENCIAL_LEITURA = 'Banco da Maria Luísa (leitura)';
// A "Ler estado" (DEC-489): o resumo ou, com o completo como parâmetro, o estado inteiro.
export const LEITURAS = ['SELECT ml.ler_estado_do_projeto($1) AS estado;', 'SELECT ml.ler_conversa($1) AS conversa;', 'SELECT ml.ler_crm($1, $2) AS crm;',
  // O detalhe das instruções do Projeto, uma seção por vez (DEC-334): só o projeto_detalhe, nunca outro manual.
  'SELECT ml.ler_o_manual($1) AS manual;'];
// A única ferramenta do 18 que grava, e só protege (DEC-323, trava 104): segurar a conversa de um contato na hora, sem a
// aprovação do execute_workflow. Pelo nome e pela consulta fixa; o contato vai só como parâmetro.
export const PROTECAO_18 = { nome: 'Segurar a conversa', consulta: 'SELECT ml.segurar_conversa($1) AS segurada;' };
// A segunda, e a última (DEC-411, DEC-415, trava 116): a "Proteger" só pausa uma missão, liga o parar tudo ou desliga
// um touch point do grupo direto, com as ordens diretas ligadas, registrada e com o limite (ml.proteger_pelo_projeto).
export const PROTEGER_18 = { nome: 'Proteger', consulta: 'SELECT ml.proteger_pelo_projeto($1, $2::jsonb, $3) AS r;' };
// A busca de empresas (DEC-108): o 07 é o único que chama a SerpAPI, com a credencial dela, e o 18 só chama o 07.
export const BUSCA = '07 - Sistema - Buscar empresas';
// A pesquisa na internet (DEC-126): o 08 chama a SerpAPI (o motor geral do Google), com a mesma credencial do 07, e o
// 18 só chama o 08 pela "Pesquisar na internet". Os dois são só leitura e não usam o banco.
export const PESQUISA = '08 - Sistema - Pesquisar na internet';
export const CREDENCIAL_BUSCA = 'SerpAPI (busca de empresas)';
// A consulta livre (DEC-404; travas 120 a 124): o 56 é o único que entra no banco como o ml_consulta, com a credencial
// dele, só no "Rodar a consulta" e só com a consulta fixa abaixo (o texto que a ml.conferir_consulta devolveu entra só
// como o parâmetro $1:raw); a conferência, os limites, o registro e o dicionário (ml.pode_consultar,
// ml.conferir_consulta, ml.anotar_consulta, ml.dicionario_consulta) também só no 56. Quem chama o 56: só o 18 (a
// "Consultar os dados") e o 17, nunca a IA das conversas nem um workflow que fala com contato (trava 124).
export const CONSULTA_LIVRE = '56 - Secretária - Consultar os dados';
export const CREDENCIAL_CONSULTA = 'Banco da Maria Luísa (consulta)';
// O id da credencial no n8n dela (o mesmo de scripts/credenciais.json): o "Rodar a consulta" usa esta, pelo nome e pelo id.
export const CREDENCIAL_CONSULTA_ID = 'JZIsIX2tuQUIEPOo';
// O parâmetro fixo do "Rodar a consulta": só o texto que a conferência devolveu, nada mais (o $1:raw).
export const PARAMETRO_CONSULTA = '={{ [ $json.consulta ] }}';
export const RODAR_CONSULTA = { nome: 'Rodar a consulta', consulta: "SET TRANSACTION READ ONLY;\nSET LOCAL statement_timeout = '5s';\nSET LOCAL lock_timeout = '1s';\nSELECT COALESCE(json_agg(r), '[]'::json) AS linhas FROM (SELECT * FROM ($1:raw) AS q LIMIT 201) AS r;" };
// O token das melhorias (DEC-294): só Issues e PRs deste repositório, só no 85.
export const CREDENCIAL_MELHORIAS = 'Token das melhorias (GitHub)';
// O PR automático das respostas oficiais (DEC-507, trava 79): o 99 é o único que mexe nos repositórios de negócio, só
// com os pedidos fixos abaixo (o método, o endereço e o corpo por extenso): procurar o PR do ramo, ler a main, ler o
// arquivo padrão, criar o ramo, ler e gravar o arquivo no ramo e abrir o PR. O repositório sai de uma expressão que só dá
// um dos dois, e o ramo começa sempre por maria/ (nunca a main, nunca ausente); nada de Merge, de apagar nem de outro
// arquivo. O token dele só ali.
export const PR_RESPOSTAS = '99 - API - PR das respostas oficiais';
export const CREDENCIAL_RESPOSTAS = 'Token das respostas oficiais (GitHub)';
export const RODADAS_DO_34 = 'https://api.github.com/repos/BlushingMoonlight/marialuisa-sistema/actions/runs?branch=main&per_page=100';
// Os passos de uma rodada que falhou, para saber se foi só a conexão (DEC-556).
export const PASSOS_DO_34 = '=https://api.github.com/repos/BlushingMoonlight/marialuisa-sistema/actions/runs/{{ $json.id }}/jobs?per_page=50';
export const REPO_RESPOSTAS = "=https://api.github.com/repos/BlushingMoonlight/{{ $('Conferir o pedido').first().json.repo === 'avxautomacao' ? 'avxautomacao' : 'rxsync-sistema' }}";
const RAMO_99 = "'maria/resposta-oficial-' + $('Conferir o pedido').first().json.id + '-' + $('Conferir o pedido').first().json.acao";
const ID_99 = "{{ $('Conferir o pedido').first().json.id }}", ARQUIVO_99 = '/contents/maria/conhecimento.md', MONTADO_99 = "$('Montar o arquivo').first().json";
export const PEDIDOS_99 = [
  ['GET', `/pulls?state=all&per_page=100&head=BlushingMoonlight:maria/resposta-oficial-${ID_99}-incluir`],
  ['GET', `/pulls?state=all&per_page=100&head=BlushingMoonlight:maria/resposta-oficial-${ID_99}-tirar`],
  ['GET', '/git/ref/heads/main'], ['GET', ARQUIVO_99],
  ['GET', `${ARQUIVO_99}?ref=maria/resposta-oficial-${ID_99}-{{ $('Conferir o pedido').first().json.acao }}`],
  ['POST', '/git/refs', `={{ JSON.stringify({ ref: 'refs/heads/' + ${RAMO_99}, sha: ${MONTADO_99}.sha_main }) }}`],
  ['PUT', ARQUIVO_99, `={{ JSON.stringify({ message: ${MONTADO_99}.titulo, content: ${MONTADO_99}.conteudo, sha: $('Ler o arquivo do ramo').first().json.body.sha, branch: ${RAMO_99} }) }}`],
  ['POST', '/pulls', `={{ JSON.stringify({ title: ${MONTADO_99}.titulo, body: ${MONTADO_99}.corpo, head: ${RAMO_99}, base: 'main' }) }}`]];
// O pedido do 99 é um dos fixos: o mesmo método, endereço e corpo, sem consulta à parte nem outra forma de corpo.
const pedidoDo99 = p => !p.sendQuery && PEDIDOS_99.some(([m, c, corpo]) => String(p.method || 'GET') === m && String(p.url || '') === REPO_RESPOSTAS + c
  && (corpo ? p.sendBody === true && p.specifyBody === 'json' && (p.contentType === undefined || p.contentType === 'json') && p.jsonBody === corpo : !p.sendBody));
// O 99 só lê o banco, confere, monta o arquivo e chama o GitHub: nunca a IA, a Evolution, o e-mail nem outro workflow.
const TIPOS_99 = ['n8n-nodes-base.stickyNote', 'n8n-nodes-base.scheduleTrigger', 'n8n-nodes-base.postgres', 'n8n-nodes-base.code',
  'n8n-nodes-base.if', 'n8n-nodes-base.httpRequest'];
// Sem Google no n8n dela (DEC-114): marcar e mudar compromisso só passa pelo conector do Jean, no Projeto. Nenhuma API
// do Google, nenhuma credencial do Google entra em scripts/credenciais.json (trava 40). A exceção do ADR 0009 é a
// leitura do endereço secreto iCal (calendar.google.com), só no 09, sem credencial (DEC-197, trava 56).
const numero = w => Number((String(w.name || '').match(/^(\d{2}) - /) || [])[1]);
const textoDe = n => JSON.stringify(n.parameters || {});

// A "Buscar empresas" chama o 07: no git, pelo nome ("nome:07 - ..."); no n8n, depois da publicação, pelo código do
// 07, com o nome guardado ao lado (cachedResultName). Os dois valem; outro workflow, não.
function chama(alvo, nome) {
  const v = String(alvo?.value || '');
  return v === 'nome:' + nome || (alvo?.cachedResultName === nome && /^[A-Za-z0-9]{8,40}$/.test(v));
}
// As ferramentas do 18 que chamam outro workflow: cada uma só o seu (DEC-108, DEC-126).
const FERRAMENTAS_18 = { 'Buscar empresas': BUSCA, 'Pesquisar na internet': PESQUISA, 'Consultar os dados': CONSULTA_LIVRE };

// O ensaio dos retornos (o 87, DEC-604): à mão, desligado, só com dado inventado. É a única exceção da trava 14 (guarda a execução, para o texto ser
// lido) e está na lista da trava 15 só com esta forma: lê os manuais com a consulta fixa, chama só o 06 sem contato e mais nada.
export const CONSULTA_DO_ENSAIO = `-- O que o 21 leria do banco para um retorno da RXSync, sem contato nenhum (DEC-604): só leitura, e só manual, conhecimento e verba.
SELECT CASE WHEN g.parado THEN 'parar_tudo' WHEN g.ia_parada THEN 'ia_parada' WHEN g.ia_reserva THEN 'ia_na_reserva'
            WHEN v.c->>'corta' IS NOT NULL OR LEAST((v.c->>'teto_dia')::numeric - (v.c->>'gasto_dia')::numeric, (v.c->>'teto_mes')::numeric - (v.c->>'gasto_mes')::numeric) < 25 THEN 'pouca_verba'
            WHEN NOT ml.touch_point_ligado('rxsync.conhecimento') OR k.arquivo IS NULL THEN 'sem_conhecimento' ELSE '' END AS motivo,
       jsonb_build_object('prospeccao', ml.ler_manual('prospeccao'), 'vendas', ml.ler_manual('vendas'), 'negocio_rxsync', ml.ler_manual('negocio_rxsync')) AS manuais,
       k.commit_git AS commit, k.arquivo, (SELECT jsonb_object_agg(p.key, ml.preco_em_reais((p.value #>> '{}')::numeric)) FROM jsonb_each(k.precos) p) AS precos,
       ml.touch_point_ligado('rxsync.como_chegou') AS como_chegou
FROM ml.estado_geral g CROSS JOIN (SELECT ml.verba_conta() AS c) v LEFT JOIN ml.conhecimento k ON k.marca = 'rxsync' AND k.atual WHERE g.id;`;
const TIPOS_87 = ['stickyNote', 'manualTrigger', 'postgres', 'if', 'code', 'executeWorkflow'].map(t => 'n8n-nodes-base.' + t);
// O que a regra confere: o nome, desligado, os tipos de nó, a consulta e a credencial do banco, a única chamada ao 06 e, nos outros nós, nada de rede,
// variável do servidor nem módulo. O texto do código não: quem o prende ao gerado é o testes/n8n/ensaio_dos_retornos.mjs (e, no n8n, o vigia, pelo git).
// O texto como ele é: no JSON, a quebra de linha vira "\\n" e gruda na palavra seguinte ("\\nrequire"), que passaria.
const textos = v => (typeof v === 'string' ? [v] : v && typeof v === 'object' ? Object.values(v).flatMap(textos) : []);
export function foraDoEnsaio(w) {
  const out = [], chamadas = (w.nodes || []).filter(n => n.type === 'n8n-nodes-base.executeWorkflow').length;
  if (w.name !== '87 - Empresa - Ensaiar os retornos') out.push('o 87 é só o "87 - Empresa - Ensaiar os retornos" (DEC-604)');
  if (w.active === true) out.push('o 87 fica sempre desligado: roda só à mão (DEC-604)');
  if (chamadas !== 1) out.push(`o 87 tem um nó só que chama outro workflow, não ${chamadas} (DEC-604)`);
  for (const n of w.nodes || []) {
    const p = n.parameters || {}, v = (p.workflowInputs || {}).value || {}, credenciais = Object.entries(n.credentials || {});
    if (!TIPOS_87.includes(n.type)) out.push(`o 87 não pode ter o nó "${n.name}" (${n.type}, DEC-604)`);
    if (n.type === 'n8n-nodes-base.postgres') {
      if (p.operation !== 'executeQuery' || String(p.query || '') !== CONSULTA_DO_ENSAIO || Object.keys(p.options || {}).length) out.push(`o nó "${n.name}" do 87 só faz a consulta fixa do ensaio, sem opção nenhuma (DEC-604)`);
      if (credenciais.length !== 1 || credenciais[0][0] !== 'postgres' || credenciais[0][1]?.name !== 'Banco da Maria Luísa') out.push(`o nó "${n.name}" do 87 só usa a credencial "Banco da Maria Luísa" (DEC-604)`);
    } else if (credenciais.length) out.push(`o nó "${n.name}" do 87 não usa credencial (DEC-604)`);
    if (n.type === 'n8n-nodes-base.executeWorkflow' && (!chama(p.workflowId, '06 - Sistema - Perguntar à IA') || (p.source || 'database') !== 'database' || ['workflowJson', 'workflowPath', 'workflowUrl'].some(k => k in p)
        || v.contato_id !== '' || v.troca !== '0' || v.papel !== 'maria')) out.push(`o nó "${n.name}" do 87 só chama o 06, sem contato, no papel da Maria e como teste (DEC-604)`);
    if (n.type !== 'n8n-nodes-base.stickyNote' && textos(p).some(t => /\bhelpers\b|\$env|\brequire\b/.test(t))) out.push(`o nó "${n.name}" do 87 não usa a rede, a variável do servidor nem módulo (DEC-604)`);
  }
  return out;
}

export function perigos(w) {
  const out = [];
  const num = numero(w);
  const s = w.settings || {};
  // Só os 19 comandos e o ensaio (o 87, DEC-604) ficam "Available in MCP": os 10 a 16, o 19 ("mudar janela"), o 50 ("lembrete"), o 54 ("esquecer
  // alguém"), o 55 ("mudar a agenda de reunião"), o 60 ("atualizar o CRM"), o 73 ("liberar contato", DEC-227), o 74 ("bora trabalhar" e "mudar verba e meta", DEC-242), o 77 ("aprovar e vetar o plano", DEC-243), o 79 ("trocar modelo", DEC-244), o 81 ("mudar um touch point", ADR 0014, DEC-256) e o 82 ("trocar o número", ADR 0014, DEC-261), os da lista fechada do ADR 0009 (trava 15,
  // DEC-094, DEC-111, DEC-142, DEC-185, DEC-202; o 51, "confirmar marcação", saiu com a DEC-114).
  if (s.availableInMCP === true && !((num >= 10 && num <= 16) || num === 19 || num === 50 || num === 54 || num === 55 || num === 60 || num === 73 || num === 74 || num === 77 || num === 79 || num === 81 || num === 82 || num === 87)) out.push('"Available in MCP" fora dos 10 a 16, do 19, do 50, do 54, do 55, do 60, do 73, do 74, do 77, do 79, do 81, do 82 e do 87 (trava 15)');
  if (num === 87) out.push(...foraDoEnsaio(w));
  // Guardar execuções põe no n8n o que passou por elas (o texto das conversas, os números): o vigia desliga
  // (trava 14, DEC-080).
  // Só o valor que está lá e não é o "não guardar": a ausência no vivo é conferida no git (conferir_n8n.mjs).
  if (num !== 87 && (['saveDataSuccessExecution', 'saveDataErrorExecution'].some(k => k in s && s[k] !== 'none') || ('saveManualExecutions' in s && s.saveManualExecutions !== false)))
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
      out.push(`o 18 só tem o MCP Server Trigger, os nós do banco, a "Buscar empresas", a "Pesquisar na internet" e a "Consultar os dados": "${n.name}" (${n.type}) não pode`);
    // As ferramentas do 18 que chamam outro workflow (ADR 0009, DEC-108, DEC-126): a "Buscar empresas", que chama o 07, e
    // a "Pesquisar na internet", que chama o 08; nada mais.
    if (num === 18 && n.type === '@n8n/n8n-nodes-langchain.toolWorkflow'
        && (!Object.hasOwn(FERRAMENTAS_18, n.name) || !chama((n.parameters || {}).workflowId, FERRAMENTAS_18[n.name])))
      out.push(`o nó "${n.name}" do 18 chama outro workflow que não o ${BUSCA}, o ${PESQUISA} nem o ${CONSULTA_LIVRE}`);
    // A consulta livre (trava 120): a credencial do ml_consulta só no "Rodar a consulta" do 56, com a consulta fixa, na
    // transação (queryBatching), e o texto da IA só como o $1:raw; o 56 não chama outro workflow nem a rede.
    for (const c of Object.values(n.credentials || {})) if (c && (c.name === CREDENCIAL_CONSULTA || c.id === CREDENCIAL_CONSULTA_ID)
        && (num !== 56 || n.name !== RODAR_CONSULTA.nome || n.type !== 'n8n-nodes-base.postgres'
            || String((n.parameters || {}).query || '') !== RODAR_CONSULTA.consulta
            || ((n.parameters || {}).options || {}).queryBatching !== 'transaction'))
      out.push(`o nó "${n.name}" usa a credencial da consulta livre fora do "${RODAR_CONSULTA.nome}" do 56, com a consulta fixa e na transação (trava 120)`);
    // O "Rodar a consulta" do 56: só a credencial da consulta (o nome e o id), o parâmetro fixo e nenhum outro nó do 56
    // com o :raw (o texto entra cru só ali, depois da conferência; trava 123).
    if (num === 56 && n.name === RODAR_CONSULTA.nome) {
      const cs = Object.values(n.credentials || {});
      if (cs.length !== 1 || cs[0]?.name !== CREDENCIAL_CONSULTA || cs[0]?.id !== CREDENCIAL_CONSULTA_ID)
        out.push(`o "${RODAR_CONSULTA.nome}" do 56 não usa só a credencial "${CREDENCIAL_CONSULTA}" (o nome e o id; trava 120)`);
      if (((n.parameters || {}).options || {}).queryReplacement !== PARAMETRO_CONSULTA)
        out.push(`o "${RODAR_CONSULTA.nome}" do 56 não usa o parâmetro fixo ${PARAMETRO_CONSULTA} (trava 123)`);
    } else if (num === 56 && n.type !== 'n8n-nodes-base.stickyNote' && /:raw\b/.test(txt)) out.push(`o nó "${n.name}" do 56 usa o :raw fora do "${RODAR_CONSULTA.nome}" (trava 123)`);
    if (num === 56 && /^(n8n-nodes-base\.(httpRequest|executeWorkflow)$|@n8n\/n8n-nodes-langchain\.)/.test(n.type || ''))
      out.push(`o 56 não chama outro workflow, a rede nem a IA: "${n.name}" (${n.type}) não pode (trava 124)`);
    // O 07 (a busca) e o 08 (a pesquisa) não usam o banco: o que o Projeto pede por eles não grava nada (trava 38).
    if ((num === 7 || num === 8) && /postgres/i.test(n.type || '')) out.push(`o nó "${n.name}" do 0${num} usa o banco (trava 38)`);
    // A SerpAPI só no 07 e no 08 (trava 38).
    if (num !== 7 && num !== 8 && /serpapi\.com/i.test(txt)) out.push(`o nó "${n.name}" chama a SerpAPI fora do 07 e do 08`);
    for (const c of Object.values(n.credentials || {})) if (c && c.name === CREDENCIAL_BUSCA && num !== 7 && num !== 8) out.push(`o nó "${n.name}" usa a credencial da busca fora do 07 e do 08`);
    if (num === 18) for (const c of Object.values(n.credentials || {})) if (c && c.name !== CREDENCIAL_LEITURA) out.push(`o 18 usa outra credencial: "${c.name}"`);
    // O GitHub só no 85 (DEC-294, trava 86): as Issues e os PRs deste repositório, pelo endereço fixo, com o token das
    // melhorias; nada de Contents, Merge nem outro repositório. E o token só no 85.
    if (/api\.github\.com/i.test(txt) && n.type !== 'n8n-nodes-base.stickyNote' && num === 99) {
      const p = n.parameters || {};
      if (n.type !== 'n8n-nodes-base.httpRequest' || !pedidoDo99(p))
        out.push(`o nó "${n.name}" do 99 faz ao GitHub um pedido fora dos fixos (o método, o endereço e o corpo; o ramo sempre maria/; trava 79)`);
    } else if (/api\.github\.com/i.test(txt) && n.type !== 'n8n-nodes-base.stickyNote') {
      // O 34 (DEC-536, trava 167): só ler a lista pública das rodadas deste repositório e os passos delas, sem token nenhum.
      if (num === 34) {
        const p = n.parameters || {};
        if (n.type !== 'n8n-nodes-base.httpRequest' || String(p.method || 'GET') !== 'GET' || ![RODADAS_DO_34, PASSOS_DO_34].includes(p.url) || Object.keys(n.credentials || {}).length || (p.authentication && p.authentication !== 'none') || p.sendBody || p.sendHeaders)
          out.push(`o nó "${n.name}" do 34 faz ao GitHub um pedido fora da leitura das rodadas, ou com credencial (trava 167)`);
      } else if (num !== 85) out.push(`o nó "${n.name}" chama o GitHub fora do 34, do 85 e do 99 (travas 79, 86 e 167)`);
      else if (n.type !== 'n8n-nodes-base.httpRequest' || !/^=?https:\/\/api\.github\.com\/repos\/BlushingMoonlight\/marialuisa-sistema\/issues(\/\{\{ \$json\.(issue|pr) \}\}\/(comments|labels))?$/.test(String((n.parameters || {}).url || ''))
               || !['GET', 'POST'].includes(String((n.parameters || {}).method || 'GET')))
        out.push(`o nó "${n.name}" do 85 chama o GitHub fora das Issues deste repositório (trava 86)`);
    }
    for (const c of Object.values(n.credentials || {})) if (c && c.name === CREDENCIAL_MELHORIAS) {
      if (num !== 85) out.push(`o nó "${n.name}" usa o token das melhorias fora do 85 (trava 86)`);
      // No 85, o token só vai ao GitHub: o nó com ele chama o endereço fixo das Issues (o token é um cabeçalho e iria junto).
      else if (n.type !== 'n8n-nodes-base.httpRequest' || !/api\.github\.com/i.test(txt)) out.push(`o nó "${n.name}" do 85 manda o token das melhorias a outro endereço (trava 86)`);
    }
    for (const c of Object.values(n.credentials || {})) if (c && c.name === CREDENCIAL_RESPOSTAS) {
      if (num !== 99) out.push(`o nó "${n.name}" usa o token das respostas oficiais fora do 99 (trava 79)`);
      else if (n.type !== 'n8n-nodes-base.httpRequest' || !/api\.github\.com/i.test(txt)) out.push(`o nó "${n.name}" do 99 manda o token das respostas oficiais a outro endereço (trava 79)`);
    }
    if (num === 99 && n.type === 'n8n-nodes-base.httpRequest' && !/api\.github\.com/i.test(txt)) out.push(`o nó "${n.name}" do 99 chama outro endereço que não o GitHub (trava 79)`);
    if (num === 99 && !TIPOS_99.includes(n.type)) out.push(`o 99 só lê o banco, monta o arquivo e chama o GitHub: "${n.name}" (${n.type}) não pode (trava 79)`);
    if (num === 99) for (const c of Object.values(n.credentials || {})) if (c && ![CREDENCIAL_RESPOSTAS, 'Banco da Maria Luísa'].includes(c.name)) out.push(`o 99 usa outra credencial: "${c.name}" (trava 79)`);
    // Nenhum Google no n8n dela (DEC-114, trava 40): nem o endereço, nem uma credencial do Google.
    if (/googleapis\.com|accounts\.google\.com|oauth2\.googleapis/i.test(txt)) out.push(`o nó "${n.name}" chama o Google: a agenda do Jean só passa pelo Projeto (trava 40)`);
    for (const [t, c] of Object.entries(n.credentials || {})) if (/google|oAuth2Api/i.test(t) || /google/i.test((c && c.name) || '')) out.push(`o nó "${n.name}" usa uma credencial do Google ou OAuth2: a agenda do Jean só passa pelo Projeto (trava 40)`);
    // A agenda em iCal (DEC-197, trava 56): o endereço só no 09, só num GET sem credencial, com o começo fixo; o 09 só
    // tem os nós da lista, e o executeWorkflow dele só chama o 30.
    if (/calendar\.google\.com/i.test(txt) && n.type !== 'n8n-nodes-base.stickyNote') {
      if (num !== 9) out.push(`o nó "${n.name}" lê a Google Agenda fora do 09 (trava 56)`);
      else if (n.type !== 'n8n-nodes-base.httpRequest' || String((n.parameters || {}).method || 'GET') !== 'GET'
               || Object.keys(n.credentials || {}).length || (n.parameters || {}).authentication && n.parameters.authentication !== 'none'
               || (n.parameters || {}).sendBody || (n.parameters || {}).sendQuery || (n.parameters || {}).sendHeaders
               // Só o tempo, o redirecionamento e o formato da resposta: nada de proxy nem de outra opção.
               || Object.keys((n.parameters || {}).options || {}).some(o => !['timeout', 'redirect', 'response'].includes(o))
               || !/^=https:\/\/calendar\.google\.com\/calendar\/ical\/\{\{ \$json\.meio \}\}\/basic\.ics$/.test(String((n.parameters || {}).url || '')))
        out.push(`o nó "${n.name}" do 09 não é só a leitura do endereço iCal, sem credencial (trava 56)`);
    }
    if (num === 9) {
      if (!TIPOS_09.includes(n.type)) out.push(`o 09 só lê a agenda e grava no banco: "${n.name}" (${n.type}) não pode (trava 56)`);
      if (n.type === 'n8n-nodes-base.httpRequest' && !/calendar\.google\.com/i.test(txt)) out.push(`o nó "${n.name}" do 09 chama outro endereço (trava 56)`);
      if (n.type === 'n8n-nodes-base.executeWorkflow' && !chama((n.parameters || {}).workflowId, '30 - Avisos - Avisar o Jean'))
        out.push(`o nó "${n.name}" do 09 chama outro workflow que não o 30 (trava 56)`);
      for (const c of Object.values(n.credentials || {})) if (c && c.name !== 'Banco da Maria Luísa') out.push(`o 09 usa outra credencial: "${c.name}" (trava 56)`);
    }
    // O usuário do painel (DEC-296, DEC-298, trava 70): o 84 entra no banco só com a "(painel)", e ela só serve ao 84.
    for (const c of Object.values(n.credentials || {})) {
      if (num === 84 && c && n.type === 'n8n-nodes-base.postgres' && c.name !== 'Banco da Maria Luísa (painel)')
        out.push(`o nó "${n.name}" do 84 entra no banco com "${c.name}", não com a do painel (trava 70)`);
      if (num !== 84 && c && c.name === 'Banco da Maria Luísa (painel)') out.push(`o nó "${n.name}" usa a credencial do painel fora do 84 (trava 70)`);
    }
    // As quatro consultas do 18 são fixas (DEC-066, DEC-185, DEC-334): o contato da "Ler conversa" vai só como parâmetro.
    if (num === 18 && n.type === 'n8n-nodes-base.postgresTool' && !LEITURAS.includes(String((n.parameters || {}).query || '').trim())
        && !(n.name === PROTECAO_18.nome && String((n.parameters || {}).query || '').trim() === PROTECAO_18.consulta)
        && !(n.name === PROTEGER_18.nome && String((n.parameters || {}).query || '').trim() === PROTEGER_18.consulta))
      out.push(`o nó "${n.name}" do 18 tem uma consulta fora das quatro leituras, da "Segurar a conversa" e da "Proteger"`);
    // A "Proteger" só pelo 18 (DEC-415, trava 116).
    if (/ml\.proteger_pelo_projeto\b/.test(txt) && num !== 18) out.push(`o nó "${n.name}" chama a "Proteger" fora do 18 (trava 116)`);
    // Segurar a conversa só pelo 18, a ferramenta de proteção do Projeto (DEC-323, trava 104).
    if (/ml\.segurar_conversa\b/.test(txt) && num !== 18) out.push(`o nó "${n.name}" segura a conversa fora do 18 (trava 104)`);
    // Variáveis do servidor: só as três, sempre pelo nome (DEC-050, DEC-058). $env sem nome (o objeto inteiro, uma
    // chave calculada) é reprovado.
    for (const m of txt.matchAll(/\$env(?:\.([A-Za-z0-9_]+)|\[\s*\\?["']([A-Za-z0-9_]+)\\?["']\s*\])?/g)) {
      const nome = m[1] || m[2];
      if (!nome) out.push(`o nó "${n.name}" usa o $env sem o nome de uma variável`);
      else if (nome === VARIAVEL_AGENDA) { if (num !== 9 || n.type !== 'n8n-nodes-base.code') out.push(`o nó "${n.name}" lê o endereço da agenda fora do código do 09 (trava 56)`); }
      else if (!VARIAVEIS.includes(nome)) out.push(`o nó "${n.name}" lê a variável ${nome}`);
    }
    if (/process\.env/.test(txt)) out.push(`o nó "${n.name}" lê process.env`);
    // Endereços: só os da lista (DEC-054). A nota (sticky note) não chama nada e fica de fora. Usuário e senha no
    // endereço (algo@host) escondem o host de verdade: reprovado.
    // A origem aceita pelo webhook não é um endereço chamado: sai do texto conferido e é conferida na lista das origens.
    let txtHosts = txt;
    if (n.type === 'n8n-nodes-base.webhook' && (n.parameters?.options || {}).allowedOrigins !== undefined) {
      const origem = String(n.parameters.options.allowedOrigins);
      if (!ORIGENS.some(o => o.origem === origem && o.workflow === num)) out.push(`o nó "${n.name}" aceita a origem ${origem}, fora das origens de scripts/hosts_permitidos.json`);
      txtHosts = textoDe({ parameters: { ...n.parameters, options: { ...n.parameters.options, allowedOrigins: undefined } } });
    }
    if (n.type !== 'n8n-nodes-base.stickyNote') {
      for (const m of txtHosts.matchAll(/https?:\/\/([A-Za-z0-9.-]+)/g)) if (!HOSTS.includes(m[1].toLowerCase())) out.push(`o nó "${n.name}" chama ${m[1]}, fora de scripts/hosts_permitidos.json`);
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
  // No 56, o "Rodar a consulta" só vem do "Rodar?", que só vem do "Preparar a consulta" (depois da conferência,
  // trava 123): nenhuma ligação pula a conferência.
  if (num === 56) {
    const de = alvo => Object.entries(w.connections || {}).flatMap(([orig, c]) => ((c || {}).main || [])
      .flatMap((saida, i) => (saida || []).filter(l => l && l.node === alvo).map(() => orig + '#' + i)));
    if (de(RODAR_CONSULTA.nome).join() !== 'Rodar?#0') out.push(`o "${RODAR_CONSULTA.nome}" do 56 recebe de outro nó que não o "Rodar?" (trava 123)`);
    if (de('Rodar?').join() !== 'Preparar a consulta#0') out.push('o "Rodar?" do 56 recebe de outro nó que não o "Preparar a consulta" (trava 123)');
    if (de('Preparar a consulta').join() !== 'Pode consultar e conferir#0') out.push('o "Preparar a consulta" do 56 não vem da conferência (trava 123)');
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
    if (/ml\.(ler_estado|ler_conversa|ler_crm)\b/.test(txt) && num !== 18 && num !== 17)
      out.push(`o nó "${n.name}" usa a leitura do Projeto fora do 18 e do 17`);
    // O resumo do estado é só do 18 (DEC-489); o 17 lê o estado inteiro pela ml.ler_estado.
    if (/ml\.(ler_estado_do_projeto|ler_estado_resumo|escaladas_para_o_projeto)\b/.test(txt) && num !== 18)
      out.push(`o nó "${n.name}" usa a "Ler estado" do Projeto fora do 18 (DEC-489)`);
    // O detalhe das instruções do Projeto só pela "Ler o manual" do 18 (DEC-334); o 17 lê o manual inteiro pela ml.ler_manual.
    // A conferência, os limites, o registro e o dicionário da consulta livre só no 56 (trava 123, DEC-404).
    if (/ml\.(pode_consultar|conferir_consulta|anotar_consulta|dicionario_consulta)\b/.test(txt) && num !== 56)
      out.push(`o nó "${n.name}" usa a consulta livre fora do 56 (trava 123)`);
    // Quem chama o 56: só o 18 e o 17 (trava 124), nunca a IA das conversas (o 21) nem quem fala com contato. Em todo
    // executeWorkflow e toolWorkflow, pelo nome (o git) e pelo id com o nome guardado (o n8n), como a chama() confere.
    const alvo = (n.parameters || {}).workflowId;
    const chamaO56 = chama(alvo, CONSULTA_LIVRE) || (typeof alvo === 'object' && alvo?.cachedResultName === CONSULTA_LIVRE)
      || String(typeof alvo === 'object' ? alvo?.value || '' : alvo || '').includes(CONSULTA_LIVRE);
    if (/^(n8n-nodes-base\.executeWorkflow|@n8n\/n8n-nodes-langchain\.toolWorkflow)$/.test(n.type || '') && chamaO56 && num !== 18 && num !== 17)
      out.push(`o nó "${n.name}" chama a consulta livre fora do 18 e do 17 (trava 124)`);
    else if (txt.includes(CONSULTA_LIVRE) && num !== 18 && num !== 17 && n.type !== 'n8n-nodes-base.stickyNote')
      out.push(`o nó "${n.name}" chama a consulta livre fora do 18 e do 17 (trava 124)`);
    if (/ml\.ler_o_manual\b/.test(txt) && num !== 18) out.push(`o nó "${n.name}" usa a "Ler o manual" fora do 18 (DEC-334)`);
    // As perguntas do CRM ao Jean gravam cada pergunta como feita: só o 62 as chama, uma vez por dia útil (trava 54).
    if (/ml\.perguntas_do_dia\b/.test(txt) && num !== 62) out.push(`o nó "${n.name}" chama as perguntas do CRM fora do 62 (trava 54)`);
    // Por onde o aviso vai (DEC-536, trava 167): só o 30 pergunta, pela ml.rota_com_fila (DEC-559), que marca o alarme como avisado.
    if (/ml\.canal_do_aviso\b/.test(txt)) out.push(`o nó "${n.name}" pergunta o canal do aviso por fora da ml.rota_do_aviso: o alarme sairia por um canal só ou repetido (trava 167)`);
    if (/ml\.(rota_do_aviso|rota_com_fila)\b/.test(txt) && num !== 30) out.push(`o nó "${n.name}" usa a ml.rota_do_aviso fora do 30 (trava 167)`);
  }
  if (num === 30 && !(w.nodes || []).some(n => /ml\.rota_com_fila\(\$1, \$3, /.test(textoDe(n)))) out.push('o 30 não pergunta por onde o aviso vai com o evento e o detalhe (trava 167)');
  return out;
}

// O que pode mexer em dado ou mandar algo para fora (DEC-054, DEC-075): qualquer credencial (o banco, a Evolution, o
// Resend, a IA), qualquer nó do banco, qualquer chamada HTTP e qualquer chamada a outro workflow (o 30 manda avisos). Um workflow assim, novo ou diferente do git, é desligado
// pelo vigia na hora, mesmo sem cair noutra regra.
export function usaBancoOuEvolution(w) {
  return (w.nodes || []).some(n => /postgres|httpRequest|executeWorkflow$|toolWorkflow$/i.test(n.type || '') || Object.keys(n.credentials || {}).length > 0);
}
