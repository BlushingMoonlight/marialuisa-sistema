// Copia todos os workflows do n8n para a pasta n8n/ (um arquivo por workflow). Action "Cópia diária do n8n" (DEC-059).
// O caminho de cada Webhook e do MCP Server Trigger vira o marcador antes de gravar: ele nunca vai para o git (DEC-071).
// Base: o mesmo script do toada-sistema.
// Assim, o que for mudado direto na tela do n8n também fica guardado (e aparece no diff do commit [backup]).
// Uso: node scripts/backup_n8n.mjs (com N8N_URL e N8N_API_KEY)
import fs from 'node:fs'; import path from 'node:path';
import { api, listarWorkflows, nomeArquivo, exigirConfig, trocarPorMarcador } from './n8n_api.mjs';
exigirConfig();
const PASTA = path.resolve('n8n');
fs.mkdirSync(PASTA, { recursive: true });
const lista = await listarWorkflows();
// Lista vazia não é "o n8n não tem workflows": é a API respondendo outra coisa (chave de outro usuário, endereço
// errado). Sem esta parada, a cópia apagaria todos os arquivos da pasta n8n/ e gravaria isso na main.
if (!lista.length) { console.log('::error title=Cópia::O n8n devolveu a lista de workflows vazia. A cópia parou sem apagar nada: confira os segredos N8N_URL e N8N_API_KEY.'); process.exit(1); }
const usados = new Map();
for (const w of lista) {
  let arq = nomeArquivo(w.name);
  if (usados.has(arq)) { console.log(`⚠️ Nome repetido no n8n: "${w.name}". Guardando com o id no nome. Apague a cópia que sobrou.`); arq = arq.replace(/\.json$/, ` (${w.id}).json`); }
  usados.set(arq, w.id);
  const completo = await api('GET', '/workflows/' + w.id);
  if (!Array.isArray(completo.nodes)) { console.log(`::error title=Cópia::O workflow "${w.name}" veio sem os nós. A cópia parou e não guardou nada no repositório.`); process.exit(1); }
  const salvar = trocarPorMarcador({ id: completo.id, name: completo.name, active: !!completo.active, nodes: completo.nodes, connections: completo.connections, settings: completo.settings || {} });
  fs.writeFileSync(path.join(PASTA, arq), JSON.stringify(salvar, null, 2) + '\n');
}
// Workflow apagado no n8n: tira o arquivo daqui também (fica no histórico do Git). O LEIA-ME.md fica.
for (const f of fs.readdirSync(PASTA)) if (f.endsWith('.json') && !usados.has(f)) { fs.unlinkSync(path.join(PASTA, f)); console.log('removido do repositório (não existe mais no n8n):', f); }
console.log(`::notice title=Cópia::${lista.length} workflows copiados.`);
