// Roda ANTES da cópia do n8n (Action "Cópia diária do n8n"). Base: o mesmo script do toada-sistema, sem o Telegram
// (a Action vermelha no GitHub é o aviso).
// Confere as execuções de "Publicar no banco e no n8n" na main desde a última cópia que terminou bem. A que ainda não
// terminou para a cópia sempre. A que foi cancelada ou falhou para a cópia só se nenhuma verde veio depois dela
// (DEC-250): a verde publica tudo o que falta ou está diferente no n8n e cobre a anterior. A exceção é o que a
// publicação faz só pelo diff do próprio push: o arquivamento do workflow cujo arquivo saiu de n8n/ (ou foi renomeado),
// as linhas novas do n8n/trocar-caminho.txt e a chave TIRADA de um workflow (a comparação da verde é "o arquivo cabe no
// n8n", então ela não vê o que saiu; só o --alterados do push publica isso). A cancelada ou falha cujo push mexeu nisso
// continua parando a cópia, mesmo com uma verde depois. Só a execução que publicou (success) cobre; a pulada não. Se parar, a cópia NÃO roda: ela gravaria na main as versões antigas do n8n por cima do PR que não chegou lá.
// "Copiar mesmo assim" (Run workflow, à mão) pula esta conferência.
import { pathToFileURL } from 'node:url';

const OK = ['success', 'skipped', 'neutral'];
const verde = r => r.status === 'completed' && OK.includes(r.conclusion);
const quando = r => new Date(r.created_at).getTime();
const publicou = r => r.status === 'completed' && r.conclusion === 'success';

export function depois(execucoes, desde) {
  const lim = desde ? new Date(desde).getTime() : 0;
  return execucoes.filter(r => quando(r) > lim);
}

// As ruins que uma verde posterior cobriria, com o commit de antes do push de cada uma (o head_sha da execução anterior
// por push na main). Sem a anterior na lista, base fica vazia: não dá para saber o que o push mexeu, e a ruim conta.
export function aConferir(execucoes, desde) {
  const todas = [...execucoes].sort((a, b) => quando(a) - quando(b));
  return depois(todas, desde).filter(r => r.status === 'completed' && !verde(r)
    && todas.some(v => publicou(v) && quando(v) > quando(r)))
    .map(r => {
      const ant = todas.filter(x => x.event === 'push' && quando(x) < quando(r)).pop();
      return { id: r.id, push: r.event === 'push', base: ant ? ant.head_sha : '', head: r.head_sha };
    });
}

// As chaves de JSON ("nome": ...) nas linhas tiradas e nas acrescentadas de um patch do compare.
function chavesDoPatch(patch, sinal) {
  const conta = new Map();
  for (const l of patch.split('\n')) {
    if (!l.startsWith(sinal) || l.startsWith(sinal.repeat(3))) continue;
    for (const m of l.slice(1).matchAll(/"((?:[^"\\]|\\.)*)"\s*:/g)) conta.set(m[1], (conta.get(m[1]) || 0) + 1);
  }
  return conta;
}
// Um n8n/*.json mudado de que saiu uma chave: alguma chave aparece mais vezes nas linhas tiradas que nas acrescentadas.
// Sem o patch (o GitHub não manda o de arquivo grande), conta.
export function tirouChave(f) {
  if (typeof f.patch !== 'string') return true;
  const tiradas = chavesDoPatch(f.patch, '-'), postas = chavesDoPatch(f.patch, '+');
  return [...tiradas].some(([k, n]) => n > (postas.get(k) || 0));
}

// O que o diff de um push mexeu que só aquela publicação faz: um n8n/*.json apagado ou renomeado, linha nova no
// trocar-caminho ou uma chave tirada de um workflow.
export function mexeuNoQueSoElaFaz(arquivos) {
  const wf = n => /^n8n\/.+\.json$/.test(n || '');
  return (arquivos || []).some(f => (f.status === 'removed' && wf(f.filename))
    || (f.status === 'renamed' && (wf(f.previous_filename) || wf(f.filename)))
    || (f.filename === 'n8n/trocar-caminho.txt' && (f.additions || 0) > 0)
    || (f.status === 'modified' && wf(f.filename) && (f.deletions || 0) > 0 && tirouChave(f)));
}

// As ruins com uma verde depois que ela cobre: o push de cada uma (o compare do GitHub, pela função comparar) diz se
// ela fazia algo que a verde não refaz. Sem resposta, lista cortada em 300 ou sem o commit de antes: conta como ruim.
export async function cobertasPorVerde(execucoes, desde, comparar) {
  const cobertas = new Set();
  for (const c of aConferir(execucoes, desde)) {
    if (!c.push) { cobertas.add(c.id); continue; }   // o "Run workflow" não tem diff: não arquiva nem troca caminho
    if (!c.base) continue;
    try {
      const arquivos = await comparar(c.base, c.head);
      if (arquivos.length >= 300) continue;
      if (!mexeuNoQueSoElaFaz(arquivos)) cobertas.add(c.id);
    } catch (e) { /* conta como ruim */ }
  }
  return cobertas;
}

// cobertas: os ids das ruins que uma verde posterior cobre (conferidas por aConferir e mexeuNoQueSoElaFaz).
export function travas(execucoes, desde, cobertas = new Set()) {
  return depois(execucoes, desde).filter(r => !verde(r) && !(r.status === 'completed' && cobertas.has(r.id)));
}

// O vigia (vigiar_n8n.mjs) pergunta se a última publicação da main terminou verde. Sem o GITHUB_TOKEN ou sem resposta,
// devolve false (o vigia então só avisa, sem desligar o que difere do git).
export async function ultimaPublicacaoVerde() {
  try {
    const r = await fetch(`https://api.github.com/repos/${process.env.GITHUB_REPOSITORY}/actions/workflows/publicar.yml/runs?branch=main&per_page=1`, {
      headers: { Authorization: `Bearer ${process.env.GITHUB_TOKEN}`, Accept: 'application/vnd.github+json' },
    });
    if (!r.ok) return false;
    const u = ((await r.json()).workflow_runs || [])[0];
    return !u || (u.status === 'completed' && OK.includes(u.conclusion));
  } catch (e) { return false; }
}

async function principal() {
  if (process.env.IGNORAR === 'true') { console.log('"Copiar mesmo assim" marcado: conferência das publicações pulada.'); return; }
  const repo = process.env.GITHUB_REPOSITORY;
  const gh = async caminho => {
    const r = await fetch(`https://api.github.com/repos/${repo}/actions/workflows/${caminho}`, {
      headers: { Authorization: `Bearer ${process.env.GITHUB_TOKEN}`, Accept: 'application/vnd.github+json' },
    });
    if (!r.ok) throw new Error('HTTP ' + r.status);
    return (await r.json()).workflow_runs || [];
  };
  let execucoes, desde;
  try {
    desde = ((await gh('backup.yml/runs?status=success&per_page=1'))[0] || {}).created_at || '';
    execucoes = await gh('publicar.yml/runs?branch=main&per_page=50');
  } catch (e) {
    console.log(`::error title=Cópia parada::Não consegui conferir as publicações no GitHub (${e.message}). Por segurança, a cópia não gravou nada; ela tenta de novo na próxima vez.`);
    process.exit(1);
  }
  const comparar = async (base, head) => {
    const r = await fetch(`https://api.github.com/repos/${repo}/compare/${base}...${head}`, {
      headers: { Authorization: `Bearer ${process.env.GITHUB_TOKEN}`, Accept: 'application/vnd.github+json' },
    });
    if (!r.ok) throw new Error('HTTP ' + r.status);
    return (await r.json()).files || [];
  };
  const cobertas = await cobertasPorVerde(execucoes, desde, comparar);
  const ruins = travas(execucoes, desde, cobertas);
  console.log(`Publicações desde a última cópia (${desde || 'nenhuma cópia achada'}): ${depois(execucoes, desde).length}; cobertas por uma verde depois: ${cobertas.size}; com problema: ${ruins.length}.`);
  if (!ruins.length) return;
  const conferidas = new Set(aConferir(execucoes, desde).map(c => c.id));
  for (const r of ruins) console.log(`::error title=Cópia parada::"${String(r.display_title || '').slice(0, 90)}" ${r.status !== 'completed' ? 'ainda não terminou' : r.conclusion === 'cancelled' ? 'foi cancelada' : 'falhou'}${r.status === 'completed' && conferidas.has(r.id) ? ' e o push dela arquivou ou renomeou um workflow, trocou um caminho ou tirou uma chave de um workflow (ou não deu para conferir), o que a verde de depois não refaz' : ''}: ${r.html_url}`);
  console.log('A cópia não gravou nada na main, para não desfazer o que não chegou ao n8n. Se a publicação mais nova ficar verde (Re-run jobs), a próxima cópia volta a funcionar, menos quando a parada arquivou ou renomeou um workflow, trocou um caminho ou tirou uma chave de um workflow. Numa publicação antiga, NÃO use Re-run: peça ao Claude para conferir e depois rode a cópia com "Copiar mesmo assim".');
  process.exit(1);
}

if (import.meta.url === pathToFileURL(process.argv[1] || '').href) await principal();
