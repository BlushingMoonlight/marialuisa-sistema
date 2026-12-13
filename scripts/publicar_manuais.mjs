// Manda cada manual de manuais/ ao workflow 03, que grava a cópia no banco (ml.publicar_manual), com o commit de origem
// (Action "Publicar no banco e no n8n", DEC-037, trava 11). O git é a fonte; o banco tem só a cópia do Merge.
// Os manuais dos papéis (manuais/papeis/, DEC-204) vão com o nome papel_<papel>, e os conjuntos de teste deles
// (testes/papeis/<papel>.json) com o nome testes_<papel>: o 80 testa a troca de modelo com eles (DEC-244, trava 63).
// Uso: node scripts/publicar_manuais.mjs --todos | --lista arquivo.txt   (a lista: os arquivos mudados no push)
import fs from 'node:fs'; import path from 'node:path';
import { BASE, TOKEN, pedirWebhook } from './n8n_00.mjs';

const args = process.argv.slice(2);
let arquivos = fs.existsSync('manuais') ? fs.readdirSync('manuais').filter(f => /^[a-z_]+\.md$/.test(f)).map(f => path.join('manuais', f)) : [];
// Os manuais dos papéis da empresa de agentes (DEC-204): manuais/papeis/<papel>.md, publicados como papel_<papel>.
if (fs.existsSync('manuais/papeis')) arquivos.push(...fs.readdirSync('manuais/papeis').filter(f => /^[a-z_]+\.md$/.test(f)).map(f => path.join('manuais', 'papeis', f)));
// Os conjuntos de teste dos papéis (DEC-244): testes/papeis/<papel>.json, publicados como testes_<papel>.
// O catálogo das ordens (DEC-404, trava 115): manuais/ordens.json, publicado como ordens (o banco lê o grupo dele).
if (fs.existsSync('manuais/ordens.json')) arquivos.push(path.join('manuais', 'ordens.json'));
if (fs.existsSync('testes/papeis')) arquivos.push(...fs.readdirSync('testes/papeis').filter(f => /^[a-z_]+\.json$/.test(f)).map(f => path.join('testes', 'papeis', f)));
const nomeDoPapel = f => path.dirname(f) === path.join('testes', 'papeis') ? 'testes_' + path.basename(f, '.json')
  : f === path.join('manuais', 'ordens.json') ? 'ordens'
  : (path.dirname(f) === path.join('manuais', 'papeis') ? 'papel_' : '') + path.basename(f, '.md');
if (args[0] === '--lista') {
  const mudados = new Set(fs.readFileSync(args[1], 'utf8').split('\n').map(s => s.trim()).filter(Boolean));
  arquivos = arquivos.filter(f => mudados.has(f));
} else if (args[0] !== '--todos') { console.log('Uso: node scripts/publicar_manuais.mjs --todos | --lista arquivo.txt'); process.exit(1); }
if (!arquivos.length) { console.log('Nenhum manual para publicar.'); process.exit(0); }
if (!BASE || !TOKEN) { console.log('::error::Faltam os segredos N8N_URL e/ou DEPLOY_TOKEN.'); process.exit(1); }
const commit = process.env.GITHUB_SHA || '';
if (!/^[0-9a-f]{40}$/.test(commit)) { console.log('::error::Sem o commit de origem (GITHUB_SHA).'); process.exit(1); }
let falhas = 0;
for (const f of arquivos) {
  const papel = nomeDoPapel(f);
  let r;
  try { r = await pedirWebhook('publicar-manual', { papel, texto: fs.readFileSync(f, 'utf8'), commit }); }
  catch (e) { console.log(`::error title=Manual ${papel}::${e.message}`); falhas++; continue; }
  if (r.ok) console.log(`::notice title=Manual::${papel} publicado`);
  else { console.log(`::error title=Manual ${papel}::${String(r.j.erro || 'HTTP ' + r.status).replace(/\n/g, ' ')}`); falhas++; }
}
if (falhas) process.exit(1);
