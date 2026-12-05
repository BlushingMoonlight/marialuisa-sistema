// O vigia do n8n (Action "Vigiar o n8n", de 2 em 2 horas, das 7h às 21h, DEC-269; DEC-054, DEC-059, trava 26). Fora do n8n e sem escrever no
// git: lê todos os workflows vivos e
//   1. roda neles as regras de perigo (scripts/regras_n8n.mjs): o que cair numa delas é DESLIGADO na hora, mesmo que já
//      esteja no git pela cópia. É a única escrita em produção fora do Merge, e só desliga, nunca cria nem muda;
//   2. compara cada um com o arquivo do git (sem contar o caminho dos gatilhos, DEC-071): mudança feita fora do pipeline
//      (pela tela do n8n) deixa a Action vermelha, e o GitHub manda e-mail ao Jean. O workflow novo (fora do git) ou
//      diferente do git que usa uma credencial, o banco ou uma chamada HTTP, ou que cite o que só um workflow pode
//      citar, também é DESLIGADO (DEC-054, DEC-075);
//   3. no n8n 2.x, a versão no ar pode ser outra que o rascunho: se a API trouxer a versão publicada (activeVersion),
//      as regras rodam nela também (a construção confere o formato na 2.40.5).
// Se o desligado for um workflow do pipeline (que existe no git), ele volta quando o orquestrador republica a versão do
// git (o "Publicar" com "Publicar TODOS"). Nunca imprime caminho de gatilho nem conteúdo de nó.
// Uso: node scripts/vigiar_n8n.mjs (com N8N_URL e N8N_API_KEY)
import fs from 'node:fs'; import path from 'node:path';
import { api, listarWorkflows, exigirConfig, nomeArquivo, diferencaDoVivo, chamadosDaPasta } from './n8n_api.mjs';
import { perigos, regrasDoGit, usaBancoOuEvolution } from './regras_n8n.mjs';
import { ultimaPublicacaoVerde } from './conferir_publicacao.mjs';

exigirConfig();
// Os sub-workflows (chamados por outro arquivo do git) ficam sempre ligados: a mesma regra da publicação.
const chamados = chamadosDaPasta();
const vivos = await listarWorkflows();
// Lista vazia é a API respondendo outra coisa (chave de outro usuário, endereço errado), não "nada no ar": vermelho.
if (!vivos.length) { console.log('::error title=Vigia::O n8n devolveu a lista de workflows vazia. Confira os segredos N8N_URL e N8N_API_KEY e se o n8n está no ar.'); process.exit(1); }
let vermelho = false;
// A publicação da main que ainda não terminou (ou falhou no meio) deixa o git na frente do n8n: nessa hora, o diferente
// do git só avisa, sem desligar (o perigoso continua sendo desligado). Sem conseguir conferir, também só avisa.
const publicacaoOk = await ultimaPublicacaoVerde();
// O que está no git e sumiu do n8n (arquivado, apagado pela tela): vermelho, um por um.
const nomesVivos = new Set(vivos.map(v => v.name));
for (const f of fs.readdirSync('n8n').filter(f => f.endsWith('.json'))) {
  let nome = ''; try { nome = JSON.parse(fs.readFileSync(path.join('n8n', f), 'utf8')).name; } catch (e) { nome = f; }
  // Logo depois de um Merge que cria um workflow, com a publicação ainda rodando, o arquivo novo ainda não está no n8n:
  // aí só avisa.
  if (!nomesVivos.has(nome) && !publicacaoOk) { console.log(`::warning title=Ainda não está no n8n::${nome}: a última publicação da main não ficou verde; confira depois dela.`); continue; }
  if (!nomesVivos.has(nome)) { vermelho = true; console.log(`::error title=Sumiu do n8n::${nome}: está no git e não no n8n (arquivado ou apagado fora do pipeline). Publique de novo com o "Publicar TODOS".`); }
}
// Dois workflows com o mesmo nome no n8n: um sobrou (um segundo 20 recebendo pelo mesmo número, por exemplo).
for (const [nome, qtd] of Object.entries(vivos.reduce((o, v) => ({ ...o, [v.name]: (o[v.name] || 0) + 1 }), {}))) if (qtd > 1) { vermelho = true; console.log(`::error title=Nome repetido::${nome}: ${qtd} workflows com esse nome no n8n. Arquive o que sobrou.`); }
async function desligar(w, problemas, noGit) {
  vermelho = true;
  if (w.active) {
    try { await api('POST', `/workflows/${w.id}/deactivate`); console.log(`::error title=Vigia desligou::${w.name}: ${problemas.join('; ')}`); }
    catch (e) { console.log(`::error title=Vigia NÃO conseguiu desligar::${w.name}: ${problemas.join('; ')} (${e.message.slice(0, 120)})`); }
  } else console.log(`::error title=Vigia::${w.name} (já desligado): ${problemas.join('; ')}`);
  if (noGit) console.log(`::warning title=Vigia::${w.name} é do pipeline: volta com o "Publicar TODOS", depois de conferir o que mudou.`);
}
for (const resumo of vivos) {
  const w = await api('GET', '/workflows/' + resumo.id);
  // A versão no ar, quando a API a traz separada do rascunho (n8n 2.x).
  const publicada = w.activeVersion && Array.isArray(w.activeVersion.nodes) ? { ...w, nodes: w.activeVersion.nodes, connections: w.activeVersion.connections || w.connections } : null;
  const arq = path.join('n8n', nomeArquivo(w.name));
  const noGit = fs.existsSync(arq);
  const problemas = [...new Set([...perigos(w), ...(publicada ? perigos(publicada) : [])])];
  if (problemas.length) { await desligar(w, problemas, noGit); continue; }
  let motivo = '';
  if (!noGit) motivo = 'existe no n8n e não no git (criado pela tela do n8n?)';
  else {
    try { motivo = diferencaDoVivo(JSON.parse(fs.readFileSync(arq, 'utf8')), publicada || w, vivos, chamados); }
    catch (e) { motivo = 'não deu para comparar (' + e.message.slice(0, 120) + ')'; }
  }
  if (!motivo) continue;
  // Fora do pipeline: desliga se cita o que só um workflow pode citar (travas 11 e 28, as leituras: o git nunca passa
  // nisso, então é sempre mudança por fora), e se mexe no banco ou fala com a Evolution.
  const regras = [...new Set([...regrasDoGit(w), ...(publicada ? regrasDoGit(publicada) : [])])];
  if (regras.length) { await desligar(w, [motivo, ...regras], noGit); continue; }
  const usa = usaBancoOuEvolution(w) || (publicada && usaBancoOuEvolution(publicada));
  // Só o "usa o banco" do workflow que está no git espera a publicação ficar verde (o git pode estar na frente do n8n).
  if (usa && noGit && !publicacaoOk) { vermelho = true; console.log(`::error title=Fora do pipeline (não desliguei)::${w.name}: ${motivo}. A última publicação da main não ficou verde: o git pode estar na frente do n8n. Confira a publicação.`); continue; }
  if (usa) { await desligar(w, [motivo, 'usa uma credencial, o banco ou uma chamada HTTP'], noGit); continue; }
  vermelho = true; console.log(`::error title=Fora do pipeline::${w.name}: ${motivo}`);
}
if (vermelho) { console.log('O n8n tem mudança fora do pipeline ou workflow perigoso. Veja as linhas acima.'); process.exit(1); }
console.log(`::notice title=Vigia::${vivos.length} workflows conferidos; nada fora do pipeline.`);
