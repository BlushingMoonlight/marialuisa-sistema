// Roda ANTES da cópia do n8n (Action "Cópia diária do n8n"). Base: o mesmo script do toada-sistema, sem o Telegram
// (a Action vermelha no GitHub é o aviso).
// Confere as execuções de "Publicar no banco e no n8n" na main desde a última cópia que terminou bem. Se alguma falhou,
// foi cancelada ou ainda não terminou, a cópia NÃO roda: ela gravaria na main as versões antigas do n8n por cima do PR
// que não chegou lá. "Copiar mesmo assim" (Run workflow, à mão) pula esta conferência.
import { pathToFileURL } from 'node:url';

const OK = ['success', 'skipped', 'neutral'];

export function depois(execucoes, desde) {
  const lim = desde ? new Date(desde).getTime() : 0;
  return execucoes.filter(r => new Date(r.created_at).getTime() > lim);
}
export function travas(execucoes, desde) {
  return depois(execucoes, desde).filter(r => r.status !== 'completed' || !OK.includes(r.conclusion));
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
  const ruins = travas(execucoes, desde);
  console.log(`Publicações desde a última cópia (${desde || 'nenhuma cópia achada'}): ${depois(execucoes, desde).length}; com problema: ${ruins.length}.`);
  if (!ruins.length) return;
  for (const r of ruins) console.log(`::error title=Cópia parada::"${String(r.display_title || '').slice(0, 90)}" ${r.status !== 'completed' ? 'ainda não terminou' : r.conclusion === 'cancelled' ? 'foi cancelada' : 'falhou'}: ${r.html_url}`);
  console.log('A cópia não gravou nada na main, para não desfazer o que não chegou ao n8n. Se a publicação mais nova ficar verde (Re-run jobs), a próxima cópia volta a funcionar. Numa publicação antiga, NÃO use Re-run: peça ao Claude para conferir e depois rode a cópia com "Copiar mesmo assim".');
  process.exit(1);
}

if (import.meta.url === pathToFileURL(process.argv[1] || '').href) await principal();
