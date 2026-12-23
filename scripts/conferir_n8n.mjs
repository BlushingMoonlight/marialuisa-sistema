// Confere os arquivos de n8n/ e de sql/ antes de publicar (Action "Conferir n8n e SQL" em todo PR que mexe neles, a
// "Publicar no banco e no n8n" antes de publicar e a "Cópia diária do n8n" antes de gravar). Sai com código 1 se algo
// não bate. As regras da Maria Luísa estão em scripts/regras_n8n.mjs.
// Uso: node scripts/conferir_n8n.mjs [--pasta n8n]
// O que confere:
//   n8n/: o nome "NN - Área - Nome" e o arquivo com o mesmo nome; "não guardar execuções" no sucesso, no erro e no manual
//   (trava 14); o fuso de Brasília; o 01 como workflow de erro (menos no próprio 01); toda credencial pelo nome e pelo
//   id de scripts/credenciais.json, com o tipo certo (DEC-079), e só no serviço dela: o tipo de nó e, no HTTP, o
//   endereço da lista (DEC-438) e, quando a lista diz, só no caminho e nos workflows dela (DEC-445); nenhum
//   segredo escrito; nenhuma consulta do Postgres por expressão ou com chaves duplas (os valores vão nos parâmetros);
//   o "Criar o aplicador" do 00 com o mesmo texto do sql/001_sistema.sql; o caminho de todo Webhook e do MCP Server
//   Trigger é o marcador, menos no 00 e no 03, nunca igual ao webhookId e sem parâmetro (DEC-071); e as regras de
//   perigo e de quem cita o quê (regras_n8n.mjs: "Available in MCP" só nos 10 a 16, no 19, no 50 e no 54, a leitura só no 18, as variáveis,
//   os endereços, a chave geral da Evolution, a lista dos que ela não responde só no 16, os manuais só no 03); e todo
//   workflow chamado por outro com "active": true (DEC-113); e o "Anotar que rodou bem" em todo workflow, menos nas
//   exceções da SEM_SINAL (DEC-405, trava 125).
//   sql/: o nome NNN_assunto.sql, sem número repetido nem pulado; o cabeçalho (o que é, quem usa, pode rodar de novo);
//   os dois SET LOCAL do começo; nenhum BEGIN/COMMIT; nenhum $1, $2... (o arquivo roda pelo EXECUTE da ml.aplicar_sql).
import fs from 'node:fs'; import path from 'node:path';
import { perigos, regrasDoGit } from './regras_n8n.mjs';
import { conferir as conferirSinal, antesDoSinal, foraDoCaminho, limpar } from './sinal_caminho.mjs';
import { MARCADOR, ehGatilhoComCaminho, caminhoFixo, chamadosDaPasta } from './n8n_api.mjs';
import { mesmoConteudo } from './conteudo_json.mjs';
// As credenciais conhecidas: o nome, o tipo e o id (DEC-079).
const CREDENCIAIS = JSON.parse(fs.readFileSync('scripts/credenciais.json', 'utf8')).credenciais;

const iPasta = process.argv.indexOf('--pasta');
const PASTA = iPasta >= 0 ? process.argv[iPasta + 1] : 'n8n';
const erros = [];
const erro = (onde, msg) => erros.push(`${onde}: ${msg}`);
const ERRO_DE_TODOS = 'nome:01 - Sistema - Falhas';
// Os conferidores comparam JSON pelo conteúdo, não pelo texto (DEC-438): a ordem das chaves não conta, a dos itens conta.
if (!mesmoConteudo({ a: 1, b: { c: [1, { y: 1, x: 2 }] } }, { b: { c: [1, { x: 2, y: 1 }] }, a: 1 }) || mesmoConteudo({ a: [1, 2] }, { a: [2, 1] }))
  erro('scripts/conteudo_json.mjs', 'a comparação por conteúdo não funciona');
// A lista: cada credencial com nome, tipo, id, o serviço, os tipos de nó e os endereços (DEC-438), sem nome nem id repetido.
CREDENCIAIS.forEach((k, i) => {
  if (!k.nome || !k.tipo || !k.servico || !Array.isArray(k.nos) || !k.nos.length || !Array.isArray(k.hosts))
    erro('scripts/credenciais.json', `a credencial ${i + 1} precisa de nome, tipo, servico, nos e hosts (DEC-438)`);
  if (!/^[A-Za-z0-9]{16}$/.test(String(k.id || ''))) erro('scripts/credenciais.json', `"${k.nome}" sem um id válido do n8n`);
  if (CREDENCIAIS.findIndex(x => x.nome === k.nome) !== i || CREDENCIAIS.findIndex(x => x.id === k.id) !== i)
    erro('scripts/credenciais.json', `nome ou id repetido em "${k.nome}"`);
  // O caminho e o workflow de cada uma (DEC-445): opcionais; o caminho exato, começando por "/", e o workflow pelo número.
  if (k.caminhos !== undefined && (!Array.isArray(k.caminhos) || !k.caminhos.length || k.caminhos.some(c => !/^\/[A-Za-z0-9/_.-]{1,200}$/.test(String(c)))))
    erro('scripts/credenciais.json', `"${k.nome}": "caminhos" é uma lista de caminhos exatos, começando por "/" (DEC-445)`);
  if (k.workflows !== undefined && (!Array.isArray(k.workflows) || !k.workflows.length || k.workflows.some(x => !/^[0-9]{2}$/.test(String(x)))))
    erro('scripts/credenciais.json', `"${k.nome}": "workflows" é uma lista dos números dos workflows, com 2 dígitos (DEC-445)`);
  // Duas credenciais no mesmo endereço (a saída e a leitura da RXSync): cada uma com os caminhos dela, sem caminho em comum,
  // senão nada impede a chave de uma de chamar o caminho da outra (DEC-445).
  CREDENCIAIS.slice(0, i).filter(x => (x.hosts || []).some(h => (k.hosts || []).includes(h))).forEach(x => {
    if (!Array.isArray(x.caminhos) || !Array.isArray(k.caminhos))
      erro('scripts/credenciais.json', `"${x.nome}" e "${k.nome}" chamam o mesmo endereço: as duas precisam de "caminhos" (DEC-445)`);
    else if (x.caminhos.some(c => k.caminhos.includes(c)))
      erro('scripts/credenciais.json', `"${x.nome}" e "${k.nome}" têm um caminho em comum: cada caminho é de uma credencial só (DEC-445)`);
  });
});

// Quem é chamado por outro workflow fica sempre ligado (a publicação o liga e o vigia o espera ligado): o arquivo diz
// "active": true, como o 07 (DEC-113).
const CHAMADOS = fs.existsSync(PASTA) ? chamadosDaPasta(PASTA) : new Set();
// As faixas (n8n/LEIA-ME.md): o número diz a área. A 90 a 99 é a API dos negócios (DEC-255, ADR 0014): os negócios
// falam com a Maria só por ela, nunca pelo MCP.
const FAIXAS = [[0, 9, 'Sistema'], [10, 19, 'Comandos'], [20, 29, 'Conversas'], [30, 39, 'Avisos'], [40, 49, 'Parecer'],
  [50, 59, 'Secretária'], [60, 69, 'CRM'], [70, 89, 'Empresa'], [90, 99, 'API']];
// O sinal "rodou bem" (DEC-405, trava 125): todo workflow termina o caminho de sucesso no "Anotar que rodou bem", que
// chama a ml.marcar_sucesso com o número dele, o id da execução e os nós que rodaram (DEC-412); os sucessos
// do caminho da falha fecham a falha aberta (a ml.regra_que_fecha, DEC-538). Sem
// o sinal, a falha dele só fecha por não se repetir em 48 horas (DEC-538). As exceções, cada uma com o porquê:
const SEM_SINAL = {
  '01': 'é o próprio workflow de erro: a falha dele não vai a ele mesmo (sem errorWorkflow) e nunca abre em ml.falhas',
  '07': 'a busca de empresas não usa o banco (trava 38): a falha dela fecha com 48 horas sem se repetir (DEC-538)',
  '08': 'a pesquisa na internet não usa o banco (trava 38): a falha dela fecha como a do 07 (DEC-538)',
  '18': 'a leitura do Projeto (MCP Server Trigger): só ferramentas, sem caminho principal onde pôr o sinal; a falha dele fecha como a do 07 (DEC-538)',
  '84': 'o painel de TV entra no banco só com o usuário do painel, pela porta dele (trava 70); a falha dele fecha como a do 07 (DEC-538)',
  '30': 'a falha do 30 nunca dá o "voltou" (DEC-038, DEC-402): fecha em silêncio depois de 6 horas sem se repetir',
};
const SINAL = 'Anotar que rodou bem';
// A falha que pode ter deixado alguém para trás (a ml.efeito_da_falha) num nó fora do caminho até o sinal, como o "Parar com
// alerta", só fecha com o nó de prova da ml.prova_da_falha (DEC-538, trava 125), lida daqui da última versão nos sql/. Os
// dispensados são os sem efeito (o testes/banco/287 confere que são mesmo):
const SEM_EFEITO_FORA = {
  '95': ['Responder (recebido sem e-mail)', 'Parar com alerta (e-mail)', 'Responder (desligado nada saiu)', 'Responder (recebido sem gravar)', 'Responder (nada saiu)'],
  // O site perguntando se a conversa está no ar (DEC-541): sem resposta, o botão não aparece; a pessoa ainda não escreveu nada.
  '98': ['Ver se está no ar', 'Responder (estado)'],
};
const ultimaFuncao = nome => {
  const re = new RegExp('CREATE OR REPLACE FUNCTION ml\\.' + nome + '\\([\\s\\S]*?AS \\$fn\\$([\\s\\S]*?)\\$fn\\$');
  return fs.readdirSync('sql').filter(x => x.endsWith('.sql')).sort().reverse()
    .map(x => (fs.readFileSync(path.join('sql', x), 'utf8').match(re) || [])[1]).find(Boolean) || '';
};
const COM_EFEITO = new Set([...ultimaFuncao('efeito_da_falha').matchAll(/\bw = '(\d{2})'/g)].map(m => m[1]));
const PROVAS = [...ultimaFuncao('prova_da_falha').matchAll(/\('(\d{2})', '([^']*)', ARRAY\[([^\]]+)\]\)/g)]
  .map(m => ({ w: m[1], no: m[2], provas: [...m[3].matchAll(/'([^']+)'/g)].map(x => x[1]) }));
function semProva(w) {
  const num = String(w.name || '').slice(0, 2);
  if (!COM_EFEITO.has(num)) return [];
  const dele = PROVAS.filter(p => p.w === num), fora = foraDoCaminho(w), antes = antesDoSinal(w).map(limpar), erros = [];
  for (const no of ['', ...fora])
    if (no !== 'Devolver o resultado' && !(SEM_EFEITO_FORA[num] || []).includes(no) && !dele.some(p => p.no === no))
      erros.push(`a falha ${no ? `no nó "${no}", fora do caminho até o "${SINAL}",` : 'sem nó'} precisa do nó de prova na ml.prova_da_falha (DEC-538, trava 125), ou da SEM_EFEITO_FORA se não deixa ninguém para trás`);
  for (const p of dele) {
    if (p.no && !fora.includes(p.no)) erros.push(`a ml.prova_da_falha cita "${p.no}", que não é um nó fora do caminho até o "${SINAL}"`);
    for (const prova of p.provas) if (!antes.includes(prova)) erros.push(`o nó de prova "${prova}" não está no caminho até o "${SINAL}"`);
  }
  return erros;
}
const areaDaFaixa = num => (FAIXAS.find(([de, ate]) => num >= de && num <= ate) || [])[2];
for (const f of fs.existsSync(PASTA) ? fs.readdirSync(PASTA).filter(x => x.endsWith('.json')).sort() : []) {
  let w; try { w = JSON.parse(fs.readFileSync(path.join(PASTA, f), 'utf8')); } catch (e) { erro(f, 'JSON inválido'); continue; }
  if (!/^\d{2} - [A-ZÁÉÍÓÚÂÊÔÃÕÇ][^-]* - .+$/.test(w.name || '')) erro(f, `nome fora do padrão "NN - Área - Nome": "${w.name}"`);
  if (f !== String(w.name).replace(/[\/\\:*?"<>|]/g, '_') + '.json') erro(f, `o arquivo não tem o nome do workflow ("${w.name}")`);
  const [, numTxt, area] = String(w.name || '').match(/^(\d{2}) - ([^-]+?) - /) || [];
  if (numTxt && area !== areaDaFaixa(Number(numTxt))) erro(f, `o ${numTxt} é da faixa "${areaDaFaixa(Number(numTxt))}", não "${area}" (n8n/LEIA-ME.md)`);
  if (numTxt && Number(numTxt) >= 90 && (w.settings || {}).availableInMCP === true) erro(f, 'a API dos negócios nunca fica "Available in MCP" (ADR 0014, DEC-255)');
  const s = w.settings || {};
  if (s.saveDataSuccessExecution !== 'none') erro(f, 'precisa de "não guardar execuções que dão certo" (saveDataSuccessExecution: none, trava 14)');
  if (s.saveDataErrorExecution !== 'none') erro(f, 'precisa de "não guardar execuções com erro" (saveDataErrorExecution: none, trava 14)');
  if (s.saveManualExecutions !== false) erro(f, 'precisa de "não guardar execuções manuais" (saveManualExecutions: false, trava 14)');
  if (s.timezone !== 'America/Sao_Paulo') erro(f, 'precisa do fuso de Brasília (timezone: America/Sao_Paulo)');
  const ehErro = /^01 - /.test(w.name || '');
  if (!ehErro && s.errorWorkflow !== ERRO_DE_TODOS) erro(f, `sem workflow de erro (errorWorkflow: "${ERRO_DE_TODOS}")`);
  if (ehErro && s.errorWorkflow) erro(f, 'o 01 não aponta para si mesmo como workflow de erro');
  for (const p of [...perigos(w), ...regrasDoGit(w)]) erro(f, p);
  if (numTxt && !SEM_SINAL[numTxt]) {
    const sinal = (w.nodes || []).find(n => n.name === SINAL);
    const entra = Object.values(w.connections || {}).some(c => (c.main || []).some(o => (o || []).some(x => x.node === SINAL)));
    if (!sinal) erro(f, `sem o "${SINAL}" no fim do caminho de sucesso (DEC-405, trava 125); se ele não precisa, explique na SEM_SINAL do conferir_n8n.mjs`);
    else {
      if (sinal.type !== 'n8n-nodes-base.postgres') erro(f, `o "${SINAL}" é um nó do Postgres (DEC-405)`);
      // A consulta e a lista dos nós de antes dele, gerados pelo scripts/sinal_caminho.mjs (DEC-412): o sucesso conta só
      // para a falha cujo nó rodou nessa execução.
      for (const e of conferirSinal(w)) erro(f, e);
      for (const e of semProva(w)) erro(f, e);
      if (sinal.executeOnce !== true) erro(f, `o "${SINAL}" roda uma vez por passagem (executeOnce, DEC-405)`);
      // A exceção explícita ao "não engolir erro": o sinal é só a anotação do sucesso, depois de o trabalho já ter sido
      // feito. Se o banco piscar nele, o workflow não pode virar falha (o 25 devolveria erro ao 22 com a mensagem já
      // enviada, e o 22 a trataria como falha no envio, com risco de reenvio ao terceiro), e o "Devolver o resultado"
      // tem de rodar sempre: por isso o sinal segue com o erro (continueRegularOutput) e sempre com um item
      // (alwaysOutputData). O pior caso é um sucesso a menos na conta, que só atrasa o "voltou".
      if (sinal.onError !== 'continueRegularOutput' || sinal.alwaysOutputData !== true)
        erro(f, `o "${SINAL}" segue mesmo com o banco fora (onError: continueRegularOutput e alwaysOutputData: true, DEC-405)`);
      if (sinal.disabled) erro(f, `o "${SINAL}" está desligado`);
      if (!entra) erro(f, `nada chega ao "${SINAL}" (DEC-405)`);
      // Depois dele, só o "Devolver o resultado" de quem é chamado por outro workflow.
      const depois = ((w.connections || {})[SINAL] || {}).main || [];
      if (depois.some(o => (o || []).some(x => x.node !== 'Devolver o resultado'))) erro(f, `depois do "${SINAL}", só o "Devolver o resultado" (DEC-405)`);
      const sub = (w.nodes || []).some(n => n.type === 'n8n-nodes-base.executeWorkflowTrigger');
      // O trabalho já foi feito: a falha passageira ao devolver o resultado tenta de novo, em vez de virar erro (DEC-525).
      if ((w.nodes || []).some(n => n.name === 'Devolver o resultado' && !(n.retryOnFail === true && n.maxTries === 3))) erro(f, 'o "Devolver o resultado" tenta 3 vezes (retryOnFail e maxTries, DEC-525)');
      // O fim que chama outro workflow devolve o item com o "metadata", e o nó de código recusa devolvê-lo assim: para, e o
      // resto da rodada não roda (DEC-542, trava 158).
      const devolve = String((((w.nodes || []).find(n => n.name === 'Devolver o resultado') || {}).parameters || {}).jsCode || '');
      if ((w.nodes || []).some(n => n.type === 'n8n-nodes-base.executeWorkflow' && devolve.includes(JSON.stringify(n.name))) && !devolve.includes('.all().map(limpo)'))
        erro(f, 'o "Devolver o resultado" devolve só o dado do item (o .map(limpo), DEC-542): um dos fins chama outro workflow');
      if (sub && !depois.some(o => (o || []).some(x => x.node === 'Devolver o resultado'))) erro(f, `quem é chamado por outro devolve o resultado de antes do sinal ("Devolver o resultado", DEC-405)`);
    }
  }
  if (CHAMADOS.has(w.name) && w.active !== true) erro(f, 'é chamado por outro workflow e fica sempre ligado: o arquivo precisa de "active": true, como o 07 (DEC-113). Se veio desligado da cópia diária, veja por que ele foi desligado (o vigia?), corrija, volte o arquivo para true e republique');
  for (const n of w.nodes || []) {
    for (const [tipo, c] of Object.entries(n.credentials || {})) {
      if (!c || !c.name) { erro(f, `o nó "${n.name}" usa uma credencial ${tipo} sem nome`); continue; }
      // Pelo nome e pelo id da lista: só o nome deixa o n8n ligar o nó a outra credencial do mesmo tipo (DEC-079).
      const conhecida = CREDENCIAIS.find(k => k.nome === c.name);
      if (!conhecida) erro(f, `o nó "${n.name}" usa a credencial "${c.name}", que não está em scripts/credenciais.json`);
      else if (conhecida.tipo !== tipo) erro(f, `o nó "${n.name}" usa "${c.name}" como ${tipo}, mas ela é ${conhecida.tipo}`);
      else if (c.id !== conhecida.id) erro(f, `o nó "${n.name}" cita "${c.name}" sem o id da lista (scripts/credenciais.json): o n8n pode ligar outra credencial do mesmo tipo`);
      // Só no serviço dela (DEC-438): o tipo de nó da lista e, no HTTP, um endereço da lista escrito por extenso.
      if (conhecida && Array.isArray(conhecida.nos)) {
        // Só nos workflows dela, quando a lista diz quais (DEC-445).
        const nw = String(w.name || '').slice(0, 2);
        if (Array.isArray(conhecida.workflows) && !conhecida.workflows.includes(nw))
          erro(f, `o nó "${n.name}" usa "${c.name}" no workflow ${nw || 'sem número'}, que não é dela (só ${conhecida.workflows.join(', ')}; scripts/credenciais.json, DEC-445)`);
        const tn = String(n.type).split('.').pop();
        if (!conhecida.nos.includes(tn)) erro(f, `o nó "${n.name}" (${tn}) usa "${c.name}", que é só de ${conhecida.nos.join(', ')} (serviço: ${conhecida.servico})`);
        else if (tn === 'httpRequest') {
          const u = String(n.parameters?.url || '').replace(/^=/, '').trim(), h = (u.match(/^https?:\/\/([A-Za-z0-9.-]+)/) || [])[1];
          if (!h || !(conhecida.hosts || []).includes(h.toLowerCase())) erro(f, `o nó "${n.name}" usa "${c.name}" em ${h || 'um endereço de expressão'}, fora do serviço dela (${conhecida.servico}; scripts/credenciais.json)`);
          // O caminho dela (DEC-445): o endereço sem a consulta e sem o "#", igual a um da lista.
          else if (Array.isArray(conhecida.caminhos)) {
            const cam = u.replace(/^https?:\/\/[A-Za-z0-9.-]+(:[0-9]+)?/, '').replace(/[?#].*$/, '') || '/';
            if (!conhecida.caminhos.includes(cam)) erro(f, `o nó "${n.name}" usa "${c.name}" no caminho ${cam}, que não é dela (só ${conhecida.caminhos.join(', ')}; scripts/credenciais.json, DEC-445)`);
          }
        }
      }
    }
    if (/postgres/i.test(n.type) && /^=/.test(String(n.parameters?.query || '')))
      erro(f, `o nó "${n.name}" monta a consulta por expressão: passe os valores em "Query Parameters"`);
    if (/postgres/i.test(n.type) && /\{\{/.test(String(n.parameters?.query || '')))
      erro(f, `o nó "${n.name}" tem chaves duplas na consulta: o n8n as trata como expressão`);
    if (ehGatilhoComCaminho(n)) {
      const p = String(n.parameters?.path || '');
      if (!caminhoFixo(w) && p !== MARCADOR) erro(f, `o gatilho "${n.name}" tem um caminho no arquivo: no git vai só o marcador "${MARCADOR}" (DEC-071)`);
      if (p && p === n.webhookId) erro(f, `o gatilho "${n.name}" tem o caminho igual ao webhookId (DEC-071)`);
      if (p.includes(':')) erro(f, `o gatilho "${n.name}" tem parâmetro no caminho, que põe o webhookId no endereço (DEC-071)`);
    }
    if (n.name === 'Criar o aplicador' && fs.existsSync('sql/001_sistema.sql')) {
      const s001 = fs.readFileSync('sql/001_sistema.sql', 'utf8');
      const trecho = (ini, fim) => { const i = s001.indexOf(ini), j = s001.indexOf('\n', s001.indexOf(fim, i)); return i < 0 ? null : s001.slice(i, j + 1); };
      for (const [ini, fim] of [['CREATE TABLE IF NOT EXISTS ml.sql_aplicados', 'COMMENT ON COLUMN ml.sql_aplicados.aplicado_em'], ['CREATE OR REPLACE FUNCTION ml.aplicar_sql', 'COMMENT ON FUNCTION ml.aplicar_sql']]) {
        const t = trecho(ini, fim);
        if (!t || !String(n.parameters?.query || '').includes(t)) erro(f, `o "Criar o aplicador" não tem o mesmo texto do 001 (${ini.split(' ').slice(-1)[0]})`);
      }
    }
    const txt = JSON.stringify(n.parameters || {});
    if (/(sk-[A-Za-z0-9_-]{20,}|ghp_[A-Za-z0-9]{20,}|eyJ[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{20,}|re_[A-Za-z0-9]{8,}_[A-Za-z0-9]{8,}|password["']?\s*[:=]\s*["'][^"']{6,})/i.test(txt)) erro(f, `o nó "${n.name}" parece ter um segredo escrito`);
  }
}

const sqls = fs.existsSync('sql') ? fs.readdirSync('sql').filter(x => x.endsWith('.sql')).sort() : [];
// As faixas que o orquestrador reservou para outra sessão que trabalha ao mesmo tempo (10/12/2026: o sql/134 a 139, do
// conserto das travas e do aviso de IA): o buraco delas não é erro enquanto o PR dela não entra.
// 11/12/2026: o sql/152 a 154 e o 156 a 159, de outras sessões.
const sqlReservados = new Set([134, 135, 136, 137, 138, 139, 141, 142, 143, 144, 148, 149, 152, 153, 154, 156, 157, 158, 159,
  // 11/12/2026: as faixas das sessões em paralelo, até o sql/179 (esta: o sql/175 a 179).
  ...Array.from({ length: 16 }, (_, i) => 164 + i),
  // 17/12/2026: o sql/228 e o 229 ficaram sem uso (a sessão em paralelo da fila da saas-standards#88 usou só o 226 e
  // o 227).
  228, 229,
  // 18/12/2026: o sql/238, o 239, o 242 e o 246 ficaram sem uso (as sessões em paralelo da leva da Maria de 18/12 usaram
  // o 237, o 240, o 241, o 243, o 244 e o 245).
  238, 239, 242, 246,
  // 22/12/2026: o sql/260 está sem uso.
  260,
  // 22/12/2026: do sql/270 ao 280, dos PRs abertos no mesmo dia, enquanto eles não entram.
  ...Array.from({ length: 11 }, (_, i) => 270 + i),
  // 22/12/2026: o sql/287 é do #354, enquanto ele não entra.
  287,
  // 22/12/2026: o sql/289 a 291 são de PRs abertos no mesmo dia, enquanto eles não entram.
  289, 290, 291,
  // 19/12/2026: o sql/249 ficou sem uso (a DEC-498 resolveu sem SQL); o 248 (DEC-497) e o 250 (DEC-499) existem.
  249,
  // 21/12/2026: o 255 é da DEC-506 (a parte da ml.ler_conversa está no 269), o 256, da DEC-507, o 257, da DEC-508 e o
  // 258, da DEC-509.
  // 22/12/2026: os números dos PRs abertos no mesmo dia, enquanto eles não entram.
  270, 271, 272, 273, 274, 275, 277, 279, 280, 281, 282, 283, 284, 285,
  // 22/12/2026: o sql/290 é do #361, enquanto ele não entra.
  290,
  // 22/12/2026: o sql/299 é de um PR aberto no mesmo dia, enquanto ele não entra.
  299,
  // 22/12/2026: o sql/304 é do #373 e o 305, do #375, enquanto eles não entram.
  304, 305,
  // 22/12/2026: o sql/307 a 310 são do #377 ao #380, enquanto eles não entram.
  307, 308, 309, 310]);
let sqlEsperado = 1;
sqls.forEach((f, i) => {
  if (!/^\d{3}_[a-z0-9_]+\.sql$/.test(f)) { erro(f, 'nome fora do padrão NNN_assunto.sql'); return; }
  while (sqlReservados.has(sqlEsperado) && Number(f.slice(0, 3)) !== sqlEsperado) sqlEsperado++;
  if (Number(f.slice(0, 3)) !== sqlEsperado) erro(f, `número fora de ordem (esperado ${String(sqlEsperado).padStart(3, '0')})`);
  sqlEsperado = Number(f.slice(0, 3)) + 1;
  const t = fs.readFileSync(path.join('sql', f), 'utf8');
  const cab = t.split('\n').slice(0, 15).join('\n');
  for (const [r, o] of [[/O que é:/, 'o que é'], [/Quem usa:/, 'quem usa'], [/Pode rodar de novo:/, 'se pode rodar de novo']]) if (!r.test(cab)) erro(f, `o cabeçalho não diz ${o}`);
  const comandos = t.split('\n').filter(l => l.trim() && !l.trim().startsWith('--'));
  if (!/^SET LOCAL lock_timeout/i.test(comandos[0] || '') || !/^SET LOCAL statement_timeout/i.test(comandos[1] || '')) erro(f, 'os dois primeiros comandos são SET LOCAL lock_timeout e SET LOCAL statement_timeout');
  if (/^\s*(BEGIN|COMMIT)\s*;/im.test(t)) erro(f, 'sem BEGIN/COMMIT: o arquivo já roda numa transação');
  if (/\$\d/.test(t.replace(/--.*$/gm, ''))) erro(f, 'tem $1, $2...: use parâmetros com nome dentro das funções');
});

if (erros.length) { for (const e of erros) console.log('::error::' + e); console.log(`\n${erros.length} problema(s).`); process.exit(1); }
console.log(`OK n8n e SQL conferidos: ${fs.existsSync(PASTA) ? fs.readdirSync(PASTA).filter(x => x.endsWith('.json')).length : 0} workflow(s), ${sqls.length} arquivo(s) SQL.`);
