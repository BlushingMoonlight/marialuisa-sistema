// Manda ao workflow 00 cada arquivo da pasta sql/, em ordem (Action "Publicar no banco e no n8n", DEC-005).
// O banco anota o que já rodou (ml.sql_aplicados): arquivo já aplicado não roda de novo; se ele mudou depois, só
// avisa. Se um falhar, para tudo (nada dele fica no banco). O resumo é o SHA-256 do texto mandado.
// O 001 vai sempre, e a resposta dele traz o que o banco já aplicou, com os resumos (DEC-565): o que já está lá não é mandado de novo. Sem
// essa lista (o 00 de antes), vai um a um, como sempre.
// O arquivo que tira o que um workflow de antes ainda chama traz "-- Roda: depois dos workflows" no cabeçalho (DEC-615): o passo 2 o deixa, e
// o passo 7 o manda com --depois, quando os workflows novos já subiram e os que saíram já estão arquivados. Assim nenhuma execução falha no meio.
// Uso: node scripts/aplicar_sql.mjs [--depois]
import fs from 'node:fs'; import path from 'node:path'; import { createHash } from 'node:crypto';
import { BASE, TOKEN, pedir00 } from './n8n_00.mjs';

const arquivos = fs.existsSync('sql') ? fs.readdirSync('sql').filter(f => /^\d{3}_[a-z0-9_]+\.sql$/.test(f)).sort() : [];
if (!arquivos.length) { console.log('Nenhum SQL para aplicar.'); process.exit(0); }
if (!BASE || !TOKEN) { console.log('::error::Faltam os segredos N8N_URL e/ou DEPLOY_TOKEN.'); process.exit(1); }
const jaAplicado = (f, igual) => console.log(igual ? `• ${f} já estava aplicado`
  : `::warning title=SQL ${f}::já tinha sido aplicado e foi alterado depois. Ele não roda de novo: para mudar o banco, crie um arquivo novo.`);
const DEPOIS = process.argv.includes('--depois');
const eDepois = sql => /^-- Roda: depois dos workflows\b/m.test(sql);
let aplicados = {};
for (const f of arquivos) {
  // O arquivo inteiro já roda numa transação só; BEGIN/COMMIT soltos são tirados.
  const sql = fs.readFileSync(path.join('sql', f), 'utf8').replace(/^\s*(BEGIN|COMMIT)\s*;\s*$/gim, '');
  const resumo = createHash('sha256').update(sql, 'utf8').digest('hex');
  if (Object.hasOwn(aplicados, f)) { jaAplicado(f, aplicados[f] === resumo); continue; }
  if (f !== '001_sistema.sql' && eDepois(sql) !== DEPOIS) {
    if (!DEPOIS) { console.log(`• ${f} fica para depois dos workflows (o passo 7)`); continue; }
    // No passo 7, um arquivo comum que ainda falta é de um passo 2 que não terminou: nada passa na frente dele.
    if (Object.keys(aplicados).length) { console.log(`::error title=SQL ${f}::ainda não foi aplicado; os de depois dos workflows não podem passar na frente dele`); process.exit(1); }
    continue;
  }
  let r;
  try { r = await pedir00({ arquivo: f, sql, resumo }); } catch (e) { console.log('::error::' + e.message); process.exit(1); }
  const j = r.j;
  if (!r.ok) {
    // A resposta pode trazer o erro como objeto: nunca imprimir [object Object] (DEC-107).
    const comoTexto = v => (typeof v === 'string' ? v : JSON.stringify(v));
    const txt = (j.erro !== undefined && j.erro !== null && j.erro !== '' ? comoTexto(j.erro) : '') || comoTexto(j.message || '') || ('HTTP ' + r.status);
    console.log(`::error title=SQL ${f}::${String(txt).replace(/\n/g, ' ')}`);
    console.log(`❌ ${f}: ${txt}`);
    console.log('Nada deste arquivo ficou anotado no banco (no 001, o aplicador pode ter ficado: é esperado). Corrija com um PR e publique de novo.');
    process.exit(1);
  }
  if (j.resultado === 'aplicado') console.log(`::notice title=SQL::${f} aplicado`);
  else jaAplicado(f, j.resultado !== 'ja_aplicado_diferente');
  if (f === '001_sistema.sql' && j.aplicados && typeof j.aplicados === 'object' && !Array.isArray(j.aplicados)) aplicados = j.aplicados;
}
