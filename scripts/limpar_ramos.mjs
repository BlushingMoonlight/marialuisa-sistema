// Limpeza única dos ramos velhos, autorizada pelo dono em 31/12/2026; sai do repositório num PR logo depois de rodar.
// Quem usa: a Action "Limpeza única", só na main.
// Uso: node scripts/limpar_ramos.mjs [conferir|apagar] (com GITHUB_TOKEN e GITHUB_REPOSITORY). Sem nada, confere.
// Sai o ramo já juntado (nenhum commit fora da main) ou o do PR fechado, se o último commit é o mesmo do PR.
// Ficam: a main, o protegido, o de PR aberto (de onde ele vem ou para onde vai) e, só listado, o que tem commit fora da main sem PR
// fechado com aquele commit. O commit de um PR fechado continua no GitHub, na página do PR ("Restore branch").
const { GITHUB_TOKEN: TOKEN, GITHUB_REPOSITORY: REPO, GITHUB_API_URL: API = 'https://api.github.com' } = process.env;
process.on('uncaughtException', e => { console.log(`::error title=Parou::${String(e.message).split('\n')[0]}`); process.exit(1); });
const modo = process.argv[2] || 'conferir';
if (!['conferir', 'apagar'].includes(modo) || !TOKEN || !REPO) { console.log('::error::o modo é "conferir" ou "apagar", com GITHUB_TOKEN e GITHUB_REPOSITORY'); process.exit(1); }

async function pedir(metodo, caminho) {
  const r = await fetch(`${API}/repos/${REPO}${caminho}`, { method: metodo, headers: { authorization: `Bearer ${TOKEN}`, accept: 'application/vnd.github+json', 'x-github-api-version': '2022-11-28' } });
  if (!r.ok) throw new Error(`${metodo} ${caminho.split('?')[0]}: HTTP ${r.status}`);
  return r.status === 204 ? null : r.json();
}
async function tudo(caminho) {
  const itens = [];
  for (let p = 1; ; p++) {
    const j = await pedir('GET', `${caminho}${caminho.includes('?') ? '&' : '?'}per_page=100&page=${p}`);
    itens.push(...j); if (j.length < 100) return itens;
  }
}
const lerRamos = async () => (await tudo('/branches')).map(b => ({ nome: b.name, sha: b.commit.sha, protegido: b.protected }));
const daqui = p => p.head.repo?.full_name === REPO;
const lerEmUso = async () => new Set((await tudo('/pulls?state=open')).flatMap(p => [p.base.ref, ...(daqui(p) ? [p.head.ref] : [])]));

const { default_branch: principal } = await pedir('GET', '');
if (principal !== 'main') throw new Error('o ramo principal não é a main');
const ramos = await lerRamos(), emUso = await lerEmUso(), dono = REPO.split('/')[0], sair = [];
for (const r of ramos) {
  let fica = '';
  if (r.nome === principal) fica = 'é a principal';
  else if (r.protegido) fica = 'está protegido';
  else if (emUso.has(r.nome)) fica = 'tem PR aberto';
  else {
    const prs = (await tudo(`/pulls?state=closed&head=${encodeURIComponent(`${dono}:${r.nome}`)}`)).filter(p => daqui(p) && p.head.ref === r.nome);
    const fora = (await pedir('GET', `/compare/${principal}...${r.sha}?per_page=1`)).ahead_by;
    const doPr = prs.find(p => p.head.sha === r.sha);
    if (fora === 0) r.motivo = 'já está na main';
    else if (doPr) r.motivo = `o PR #${doPr.number} fechou, com ${fora} commit(s) fora da main`;
    else fica = `só listado: ${fora} commit(s) fora da main e ${prs.length ? 'nenhum PR fechado com o último' : 'nenhum PR'}`;
  }
  if (fica) console.log(`Fica: ${r.nome} (${fica})`); else sair.push(r);
}
console.log(`Saem ${sair.length} de ${ramos.length} ramos:`);
for (const r of sair) console.log(`- ${r.nome} ${r.sha} (${r.motivo})`);
if (modo === 'conferir') { console.log('Nada foi apagado: este é o modo "conferir".'); process.exit(0); }

let mudaram = 0;
for (const r of sair) {
  // Lido de novo logo antes: o ramo que andou, ou que ganhou um PR, fica.
  const agora = (await lerRamos()).find(x => x.nome === r.nome);
  if (!agora) { console.log(`Já não existe: ${r.nome}`); continue; }
  if (agora.sha !== r.sha || agora.protegido || (await lerEmUso()).has(r.nome)) { mudaram++; console.log(`::warning::Ficou, porque mudou agora: ${r.nome}`); r.ficou = true; continue; }
  await pedir('DELETE', `/git/refs/heads/${r.nome.split('/').map(encodeURIComponent).join('/')}`); console.log(`Apagado: ${r.nome}`);
}
const depois = new Set((await lerRamos()).map(r => r.nome)), apagar = new Set(sair.filter(r => !r.ficou).map(r => r.nome)), erros = [];
for (const r of ramos) if (depois.has(r.nome) === apagar.has(r.nome)) erros.push(apagar.has(r.nome) ? `${r.nome} ainda existe` : `${r.nome} sumiu e não era para sair`);
for (const e of erros) console.log(`::error title=Conferência do fim::${e}`);
if (erros.length) process.exit(1);
console.log(`Conferido: saíram ${apagar.size} ramos; ficaram ${depois.size}${mudaram ? `, ${mudaram} deles porque mudaram no meio` : ''}.`);
