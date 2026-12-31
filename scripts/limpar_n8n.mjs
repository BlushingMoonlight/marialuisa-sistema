// Limpeza única do n8n, autorizada pelo Jean em 31/12/2026. Só mexe no que está na LISTA abaixo, pelo nome exato; sai do repositório
// num PR logo depois de rodar. Quem usa: a Action "Limpeza única", só na main.
// Uso: node scripts/limpar_n8n.mjs [conferir|apagar] (com N8N_URL e N8N_API_KEY). Sem nada, confere.
// - conferir: só lê. Diz o que sairia e o que impediria; fica vermelho se algo impediria.
// - apagar: lê tudo antes e, com qualquer impedimento, para sem apagar nada. Depois apaga os workflows, prova de novo que nenhum outro
//   usa as credenciais, apaga as credenciais e confere no fim que saiu só o da lista.
// Impedimentos: o nome com mais de um resultado; o workflow da lista que não está arquivado ou está ligado; a credencial da lista que
// qualquer workflow fora da lista cita (ligado, desligado ou arquivado, no rascunho ou na versão publicada).
// A lista do n8n traz os arquivados (isArchived), e o DELETE da API apaga também o que não está arquivado: por isso cada um é lido de
// novo logo antes de sair. O log é público: só nomes, ids e contagens. A API nunca devolve o valor de uma credencial.
import { api, exigirConfig } from './n8n_api.mjs';

const LISTA = {
  workflows: [
    '70 - Empresa - Pesquisar leads', '71 - Empresa - Ler as pesquisas', '72 - Empresa - Supervisionar', '74 - Empresa - Bora trabalhar',
    '75 - Empresa - Avisar os freios', '76 - Empresa - Diretora', '77 - Empresa - Decidir o plano', '78 - Empresa - Trabalho do dia',
    '83 - Empresa - Analista', '86 - Empresa - Sondar o mercado',
  ],
  credenciais: ['Banco da Maria Luísa (painel)', 'Token das melhorias (GitHub)'],
};

// Só a frase do erro no log, que é público.
process.on('uncaughtException', e => { console.log(`::error title=Parou::${String(e.message).split('\n')[0]}`); process.exit(1); });
const modo = process.argv[2] || 'conferir';
if (!['conferir', 'apagar'].includes(modo)) { console.log('::error::o modo é "conferir" ou "apagar"'); process.exit(1); }
const ler = caminho => api('GET', caminho, undefined, { repetir: true });

// Todas as páginas; com a resposta torta ou sem fim, para: uma lista incompleta provaria menos do que parece.
async function tudo(caminho) {
  const itens = []; let cursor = '';
  for (let i = 0; i < 100; i++) {
    const j = await ler(`${caminho}${caminho.includes('?') ? '&' : '?'}limit=100${cursor ? '&cursor=' + encodeURIComponent(cursor) : ''}`);
    if (!Array.isArray(j.data)) throw new Error(`a lista ${caminho.split('?')[0]} veio sem "data"`);
    itens.push(...j.data); cursor = j.nextCursor;
    if (!cursor) {
      if (new Set(itens.map(x => x.id)).size !== itens.length) throw new Error(`a lista ${caminho.split('?')[0]} mudou durante a leitura; rode de novo`);
      return itens;
    }
  }
  throw new Error(`a lista ${caminho.split('?')[0]} não acaba`);
}
const lerWorkflows = async () => {
  const ws = await tudo('/workflows?excludePinnedData=true');
  for (const w of ws) if (!Array.isArray(w.nodes) || typeof w.active !== 'boolean' || typeof w.isArchived !== 'boolean') throw new Error(`o workflow "${w.name}" veio incompleto; sem ele não há prova`);
  return ws;
};
// Cita a credencial: o id ou o nome dela como valor em qualquer ponto do workflow (os nós, a versão publicada, as configurações).
const cita = (o, c) => (o && typeof o === 'object' ? Object.values(o).some(v => cita(v, c)) : o === c.id || o === c.name);
const pronto = w => w.isArchived === true && w.active === false && !w.activeVersionId;

async function levantar() {
  const ws = await lerWorkflows(), cs = await tudo('/credentials'), impede = [], achar = (lista, nome, tipo) => {
    const a = lista.filter(x => x.name === nome);
    if (a.length > 1) impede.push(`há ${a.length} ${tipo} com o nome "${nome}"`);
    if (!a.length) console.log(`Já não existe: ${nome}`);
    return a.length === 1 ? a : [];
  };
  const sairW = LISTA.workflows.flatMap(n => achar(ws, n, 'workflows')), sairC = LISTA.credenciais.flatMap(n => achar(cs, n, 'credenciais'));
  for (const w of sairW) if (!pronto(w)) impede.push(`o workflow "${w.name}" não está arquivado e desligado`);
  const idsW = new Set(sairW.map(w => w.id));
  for (const c of sairC) for (const w of ws) if (!idsW.has(w.id) && cita(w, c)) impede.push(`a credencial "${c.name}" é usada pelo workflow "${w.name}" (${w.isArchived ? 'arquivado' : w.active ? 'ligado' : 'desligado'})`);
  return { ws, cs, sairW, sairC, impede };
}

exigirConfig();
const a = await levantar();
console.log(`No n8n: ${a.ws.length} workflows (${a.ws.filter(w => w.isArchived).length} arquivados) e ${a.cs.length} credenciais.`);
console.log(`Saem ${a.sairW.length} de ${LISTA.workflows.length} workflows:`); for (const w of a.sairW) console.log(`- ${w.name} (${w.id})`);
console.log(`Saem ${a.sairC.length} de ${LISTA.credenciais.length} credenciais:`); for (const c of a.sairC) console.log(`- ${c.name} (${c.id})`);
// Os outros arquivados, para ver se falta algum na lista; só os do padrão "NN - Área - Nome", porque o log é público.
const outros = a.ws.filter(w => w.isArchived && !a.sairW.includes(w) && /^\d\d - /.test(w.name)).map(w => w.name).sort();
console.log(`Arquivados fora da lista, que ficam: ${outros.join('; ') || 'nenhum com número no nome'}`);
// O que a chave pode fazer (a rota /discover); sem ela, só avisa.
try {
  const { data } = await ler('/discover'), falta = ['workflow:delete', 'credential:delete'].filter(e => !data.scopes.includes(e));
  if (falta.length) a.impede.push(`a chave da API não tem a permissão ${falta.join(' nem ')}`); else console.log('A chave da API pode apagar workflow e credencial.');
} catch (e) { console.log('::warning::não consegui ler as permissões da chave da API'); }
if (a.impede.length) {
  for (const i of a.impede) console.log(`::error title=Impedimento::${i}`);
  console.log('Nada foi apagado.'); process.exit(1);
}
if (modo === 'conferir') { console.log('Nada impede. Nada foi apagado: este é o modo "conferir".'); process.exit(0); }

for (const w of a.sairW) {
  const agora = await ler(`/workflows/${w.id}`);
  if (agora.name !== w.name || !pronto(agora)) throw new Error(`o workflow "${w.name}" mudou desde a leitura; parei antes dele`);
  await api('DELETE', `/workflows/${w.id}`); console.log(`Apagado: ${w.name}`);
}
for (const c of a.sairC) {
  const usos = (await lerWorkflows()).filter(w => cita(w, c)), agora = (await tudo('/credentials')).filter(x => x.name === c.name);
  if (usos.length || agora.length !== 1 || agora[0].id !== c.id) throw new Error(`a credencial "${c.name}" mudou ou passou a ser usada desde a leitura; parei antes dela`);
  await api('DELETE', `/credentials/${c.id}`); console.log(`Apagada: ${c.name}`);
}

// O fim: o da lista não existe mais, e todo o resto continua lá.
const d = { ws: await lerWorkflows(), cs: await tudo('/credentials') }, erros = [];
for (const [antes, depois, sair] of [[a.ws, d.ws, a.sairW], [a.cs, d.cs, a.sairC]]) {
  const ids = new Set(depois.map(x => x.id)), foi = new Set(sair.map(x => x.id));
  for (const x of antes) if (ids.has(x.id) === foi.has(x.id)) erros.push(foi.has(x.id) ? `"${x.name}" ainda está no n8n` : `"${x.name}" sumiu do n8n e não era da lista`);
}
for (const e of erros) console.log(`::error title=Conferência do fim::${e}`);
if (erros.length) process.exit(1);
console.log(`Conferido: saíram ${a.sairW.length} workflows e ${a.sairC.length} credenciais. Ficaram ${d.ws.length} workflows e ${d.cs.length} credenciais.`);
