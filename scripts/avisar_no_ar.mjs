// O e-mail de emergência da Action "Conferir se o n8n está no ar" (DEC-626, trava 167): com o n8n fora, a Maria não avisa, e quem avisa é daqui, pelo
// Resend, sem depender do e-mail de falha do GitHub. Sem o segredo RESEND_API_KEY, não faz nada, e fica só o e-mail do GitHub.
// Um e-mail por queda: a chave do Resend (Idempotency-Key) é a primeira rodada vermelha seguida, lida na lista pública das rodadas. O Resend guarda a
// chave por 24 horas: a queda que passa de um dia avisa de novo, uma vez por dia. Uso: node scripts/avisar_no_ar.mjs
export const PARA = 'alertas@duartecavalheiro.com';

// A primeira rodada vermelha seguida, contando esta: as canceladas não contam, e uma verde encerra a conta.
export function comecoDaQueda(rodadas, atual) {
  let id = Number(atual);
  const antes = (Array.isArray(rodadas) ? rodadas : []).filter(r => r && r.head_branch === 'main' && Number(r.id) < Number(atual)).sort((a, b) => b.id - a.id);
  for (const r of antes) {
    if (r.conclusion === 'success') break;
    if (['failure', 'timed_out', 'startup_failure'].includes(r.conclusion)) id = Number(r.id);
  }
  return id;
}

// O texto é sempre o mesmo: com a mesma chave e outro texto, o Resend recusaria.
export const mensagem = repo => ({
  from: 'Maria Luísa <maria-luisa@duartecavalheiro.com>', to: [PARA], subject: 'Maria Luísa fora do ar',
  text: 'A conferência de fora não achou a Maria no ar. Enquanto isso, nada sai dela, e quem escreve pode ficar sem resposta. '
    + 'Peça ao Claude para ver. Quando ela voltar, ela mesma avisa por e-mail.\n\nhttps://github.com/' + repo + '/actions/workflows/no-ar.yml',
});

export async function avisar(env, pedir = fetch) {
  if (!env.RESEND_API_KEY) return 'sem o segredo RESEND_API_KEY: fica só o e-mail do GitHub';
  const repo = env.GITHUB_REPOSITORY;
  let chave;
  try {
    const r = await pedir('https://api.github.com/repos/' + repo + '/actions/workflows/no-ar.yml/runs?branch=main&per_page=100',
      { headers: { accept: 'application/vnd.github+json', ...(env.GITHUB_TOKEN ? { authorization: 'Bearer ' + env.GITHUB_TOKEN } : {}) }, signal: AbortSignal.timeout(20000) });
    if (!r.ok) throw new Error('HTTP ' + r.status);
    chave = 'no-ar-' + comecoDaQueda((await r.json()).workflow_runs, env.GITHUB_RUN_ID);
  } catch { chave = 'no-ar-dia-' + new Date().toISOString().slice(0, 10); }  // sem a lista, um por dia
  const r = await pedir('https://api.resend.com/emails', { method: 'POST', signal: AbortSignal.timeout(20000),
    headers: { authorization: 'Bearer ' + env.RESEND_API_KEY, 'content-type': 'application/json', 'idempotency-key': chave }, body: JSON.stringify(mensagem(repo)) });
  if (!r.ok) throw new Error('o Resend recusou o e-mail (HTTP ' + r.status + ')');
  return 'o e-mail de emergência saiu, ou já tinha saído nesta queda';
}

if (import.meta.url === `file://${process.argv[1]}`) {
  try { console.log(await avisar(process.env)); } catch (e) { console.log('::error::' + String(e.message || e).slice(0, 200)); process.exit(1); }
}
