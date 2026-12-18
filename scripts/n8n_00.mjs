// Fala com o workflow 00 ("Aplicar SQL (GitHub)", /webhook/aplicar-sql) e com o 03 ("Publicar manuais (GitHub)",
// /webhook/publicar-manual), da Action "Publicar no banco e no n8n" (DEC-037). O caminho dos dois é fixo e fica no git:
// eles são os únicos fora da regra do marcador (DEC-071), porque já recusam tudo sem o token e a prova do GitHub.
// Cada pedido leva o DEPLOY_TOKEN (cabeçalho X-Deploy-Token, conferido pela credencial "Token do deploy (GitHub)" do
// Webhook) e a prova do GitHub (token OIDC, cabeçalho X-GitHub-OIDC) de que vem desta Action rodando na main. Sem a
// prova, o 00 e o 03 recusam sempre. A prova vale poucos minutos; um pedido novo a cada chamada. Precisa de
// "permissions: id-token: write" no publicar.yml.
// A nova tentativa (DEC-380, DEC-383, DEC-444): a mesma da publicação. Quando a conexão nem abriu, o pedido não chegou ao
// n8n. Quando caiu no meio, o pedido é repetido também, porque os dois webhooks releem o estado antes de gravar: o 00
// roda a ml.aplicar_sql, que espera a vez (pg_advisory_xact_lock) e confere a ml.sql_aplicados, e o arquivo já aplicado
// volta "ja_aplicado" sem rodar de novo; o 03 só regrava a mesma cópia do mesmo manual. Cada tentativa pede uma prova
// nova do GitHub (a prova vale poucos minutos, e as esperas do modo longo passam disso).
import { buscarComNovasTentativas } from './n8n_api.mjs';
export const BASE = (process.env.N8N_URL || '').replace(/\/+$/, '');
export const TOKEN = process.env.DEPLOY_TOKEN || '';

// Uma audiência por webhook: a prova feita para o 00 não vale no 03, e o contrário.
const AUDIENCIA = { 'aplicar-sql': 'ml-aplicar-sql', 'publicar-manual': 'ml-publicar-manual' };
async function provaDoGitHub(audiencia) {
  const url = process.env.ACTIONS_ID_TOKEN_REQUEST_URL, pedido = process.env.ACTIONS_ID_TOKEN_REQUEST_TOKEN;
  if (!url || !pedido) throw new Error('Sem a prova do GitHub (OIDC): o publicar.yml precisa de "permissions: id-token: write".');
  const r = await buscarComNovasTentativas('GET', url + (url.includes('?') ? '&' : '?') + 'audience=' + audiencia, { headers: { Authorization: 'Bearer ' + pedido } });
  const j = await r.json().catch(() => ({}));
  if (!r.ok || !j.value) throw new Error(`O GitHub não deu a prova (OIDC): HTTP ${r.status}.`);
  return j.value;
}

// Manda um pedido a um dos dois webhooks fixos. Devolve { ok, status, j } (j = o JSON da resposta, ou { erro }).
export async function pedirWebhook(caminho, corpo) {
  if (!['aplicar-sql', 'publicar-manual'].includes(caminho)) throw new Error('caminho fora dos dois fixos: ' + caminho);
  const r = await buscarComNovasTentativas('POST', BASE + '/webhook/' + caminho, async () => ({
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-Deploy-Token': TOKEN, 'X-GitHub-OIDC': await provaDoGitHub(AUDIENCIA[caminho]) },
    body: JSON.stringify(corpo),
  }), { idempotente: true });
  let j = {}; const texto = await r.text(); try { j = JSON.parse(texto); } catch { j = { erro: texto.slice(0, 300) }; }
  return { ok: r.ok && !!j.ok, status: r.status, j };
}
export const pedir00 = corpo => pedirWebhook('aplicar-sql', corpo);
