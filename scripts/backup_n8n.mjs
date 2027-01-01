// Copia todos os workflows do n8n para a pasta n8n/ (um arquivo por workflow). Action "Cópia diária do n8n" (DEC-059, DEC-656).
// O caminho de cada Webhook e do MCP Server Trigger vira o marcador antes de gravar: ele nunca vai para o git (DEC-071).
// Assim, o que for mudado direto na tela do n8n também fica guardado (e aparece no diff do commit [backup]).
// Uso: node scripts/backup_n8n.mjs (com N8N_URL e N8N_API_KEY)
import fs from 'node:fs'; import path from 'node:path';
import { mesmoConteudoTexto } from './conteudo_json.mjs';
import { api, listarWorkflows, nomeArquivo, exigirConfig, trocarPorMarcador, nomesDeVolta } from './n8n_api.mjs';
exigirConfig();
const PASTA = path.resolve('n8n');
fs.mkdirSync(PASTA, { recursive: true });
const lista = await listarWorkflows();
// Lista vazia não é "o n8n não tem workflows": é a API respondendo outra coisa (chave de outro usuário, endereço
// errado). Sem esta parada, a cópia apagaria todos os arquivos da pasta n8n/ e guardaria isso.
if (!lista.length) { console.log('::error title=Cópia::O n8n devolveu a lista de workflows vazia. A cópia parou sem apagar nada: confira os segredos N8N_URL e N8N_API_KEY.'); process.exit(1); }
const usados = new Map();
for (const w of lista) {
  let arq = nomeArquivo(w.name);
  if (usados.has(arq)) { console.log(`⚠️ Nome repetido no n8n: "${w.name}". Guardando com o id no nome. Apague a cópia que sobrou.`); arq = arq.replace(/\.json$/, ` (${w.id}).json`); }
  usados.set(arq, w.id);
  const completo = await api('GET', '/workflows/' + w.id);
  if (!Array.isArray(completo.nodes)) { console.log(`::error title=Cópia::O workflow "${w.name}" veio sem os nós. A cópia parou e não guardou nada no repositório.`); process.exit(1); }
  // O "ligado" do arquivo que já existe fica como está: um workflow desligado no n8n (pelo vigia, por uma falha) não
  // vira "desligado pelo git" (o vigia segue acusando, e a publicação o religa). Só o arquivo novo leva o do n8n.
  const destino = path.join(PASTA, arq);
  let ativo = !!completo.active;
  if (fs.existsSync(destino)) { try { ativo = !!JSON.parse(fs.readFileSync(destino, 'utf8')).active; } catch (e) { /* arquivo ilegível: fica o do n8n */ } }
  if (ativo !== !!completo.active) console.log(`::warning title=Cópia::${w.name} está ${completo.active ? 'ligado' : 'desligado'} no n8n e ${ativo ? 'ligado' : 'desligado'} no git: o arquivo fica como estava.`);
  // Os workflows chamados e o de erro voltam a ficar pelo nome, como no git.
  const salvar = trocarPorMarcador(nomesDeVolta({ id: completo.id, name: completo.name, active: ativo, nodes: completo.nodes, connections: completo.connections, settings: completo.settings || {} }, lista));
  // Só grava quando o conteúdo muda (DEC-438): a mesma cópia com as chaves noutra ordem não vira um commit [backup].
  const texto = JSON.stringify(salvar, null, 2) + '\n';
  if (!(fs.existsSync(destino) && mesmoConteudoTexto(fs.readFileSync(destino, 'utf8'), texto))) fs.writeFileSync(destino, texto);
}
// Workflow que está no git e não no n8n: o arquivo FICA. Um workflow só sai do git por PR (o despublicar_n8n.mjs arquiva
// no n8n o que saiu da pasta); se ele sumiu do n8n por fora, a cópia avisa e o vigia fica vermelho até alguém publicar
// de novo ou tirar por PR.
// Renomeado pela tela: o mesmo id em outro arquivo. Avisa, para o PR tirar o arquivo do nome antigo.
const idsCopiados = new Set(usados.values());
for (const f of fs.readdirSync(PASTA)) if (f.endsWith('.json') && !usados.has(f)) {
  try { const id = JSON.parse(fs.readFileSync(path.join(PASTA, f), 'utf8')).id; if (id && idsCopiados.has(id)) console.log(`::warning title=Cópia::${f} tem o mesmo id de outro workflow do n8n (renomeado pela tela?). Tire o arquivo antigo por PR.`); } catch (e) { /* segue */ }
}
for (const f of fs.readdirSync(PASTA)) if (f.endsWith('.json') && !usados.has(f)) console.log(`::warning title=Cópia::${f} está no git e não no n8n. O arquivo ficou; publique de novo ou tire por PR.`);
console.log(`::notice title=Cópia::${lista.length} workflows copiados.`);
