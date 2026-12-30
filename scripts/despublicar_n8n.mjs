// Arquiva no n8n os workflows cujo arquivo saiu da pasta n8n/ (DEC-114). Antes, apagar o arquivo não mudava o n8n: o
// workflow continuava lá, e o vigia o acusava como "existe no n8n e não no git". Agora a saída também vai pelo
// repositório. Base: o scripts/despublicar_n8n.mjs do rxsync-sistema (DEC-224 de lá).
// Uso: node scripts/despublicar_n8n.mjs <commit_base> <commit_novo>
//   Lista os arquivos n8n/*.json apagados entre os dois commits (git diff --diff-filter=D), lê o id e o nome de cada um
//   no commit base e, no n8n, desliga e arquiva o workflow (a cópia diária e o vigia não leem os arquivados).
// Travas:
//   - acha o workflow pelo id do arquivo; sem id no arquivo, ou com um id que o n8n não conhece (o que nasceu no git e ainda
//     não passou pela cópia, DEC-604), pelo nome, só se houver um com esse nome;
//   - nunca arquiva o 00 (o que recebe os SQL) nem o 01 (o de erro de todos), nem um workflow que ainda é chamado pelo
//     nome por um arquivo que ficou (quem o chama quebraria);
//   - workflow que já não existe no n8n só gera um aviso.
// Se o n8n não tiver o arquivamento pela API, apaga (DELETE): o JSON continua no histórico do git.
// Quem usa: a Action "Publicar no banco e no n8n" (passo 6, depois de publicar os workflows que mudaram).
import fs from 'node:fs'; import path from 'node:path'; import { execFileSync } from 'node:child_process';
import { api, listarWorkflows, exigirConfig, chamadosDaPasta, jaValeu } from './n8n_api.mjs';

const [base, novo] = process.argv.slice(2);
if (!base || !novo || /^0+$/.test(base)) { console.log('Sem commit de comparação: nenhum workflow para arquivar.'); process.exit(0); }
const git = (...a) => execFileSync('git', a, { encoding: 'utf8' });
// O commit de antes pode não existir aqui (depois de um push forçado): avisa e não arquiva nada.
try { git('cat-file', '-e', `${base}^{commit}`); }
catch (e) { console.log(`::warning title=Arquivar::o commit ${base} não existe neste repositório; nenhum workflow foi arquivado (confira à mão)`); process.exit(0); }
const apagados = git('-c', 'core.quotepath=off', 'diff', '--no-renames', '--name-only', '--diff-filter=D', base, novo, '--', 'n8n/')
  .split('\n').map(s => s.trim()).filter(f => f.startsWith('n8n/') && f.endsWith('.json'));
if (!apagados.length) { console.log('Nenhum workflow saiu do repositório.'); process.exit(0); }

const ficaram = fs.readdirSync('n8n').filter(f => f.endsWith('.json')).map(f => JSON.parse(fs.readFileSync(path.join('n8n', f), 'utf8')));
const chamados = chamadosDaPasta();
const idsQueFicaram = new Set(ficaram.map(w => w.id).filter(Boolean));
const nomesQueFicaram = new Set(ficaram.map(w => w.name));
exigirConfig();
const vivos = await listarWorkflows();
let falhas = 0;
for (const arq of apagados) {
  let w;
  try { w = JSON.parse(git('show', `${base}:${arq}`)); } catch (e) { falhas++; console.log(`::error title=Arquivar ${arq}::não consegui ler o arquivo no commit ${base}`); continue; }
  // Renomeado (o git o conta como apagado): o mesmo id, ou o mesmo nome, está num arquivo que ficou.
  if ((w.id && idsQueFicaram.has(w.id)) || nomesQueFicaram.has(w.name)) { console.log(`::notice title=n8n::${w.name}: continua em n8n/; nada a arquivar`); continue; }
  if (/^0[01] - /.test(w.name)) { falhas++; console.log(`::error title=Arquivar ${arq}::o "${w.name}" não é arquivado por aqui`); continue; }
  if (chamados.has(w.name)) { falhas++; console.log(`::error title=Arquivar ${arq}::o "${w.name}" ainda é chamado por um workflow que ficou; não arquivei`); continue; }
  let v = w.id ? vivos.find(x => x.id === w.id) : null;
  if (!v) {
    const mesmos = vivos.filter(x => x.name === w.name);
    if (mesmos.length > 1) { falhas++; console.log(`::error title=Arquivar ${arq}::há ${mesmos.length} workflows chamados "${w.name}" no n8n; não arquivei (confira à mão)`); continue; }
    v = mesmos[0];
  }
  if (!v) { console.log(`::notice title=n8n::${w.name}: já não está no n8n (nada a fazer)`); continue; }
  if (v.name !== w.name) { console.log(`::warning title=Arquivar ${arq}::o id ${v.id} no n8n se chama "${v.name}", não "${w.name}"; não arquivei (confira à mão)`); continue; }
  try {
    // A conexão que cai no meio relê o n8n antes de repetir (DEC-444).
    if (v.active) await api('POST', `/workflows/${v.id}/deactivate`, undefined, { conferir: jaValeu.desligado(v.id) });
    try { await api('POST', `/workflows/${v.id}/archive`, undefined, { conferir: jaValeu.arquivado(v.id) }); console.log(`::notice title=n8n::${w.name} (desligado e arquivado)`); }
    catch (e) {
      if (!/HTTP (404|405)/.test(e.message)) throw e;
      await api('DELETE', `/workflows/${v.id}`, undefined, { conferir: jaValeu.apagado(v.id) }); console.log(`::notice title=n8n::${w.name} (desligado e apagado; esta versão do n8n não arquiva pela API)`);
    }
  } catch (e) { falhas++; console.log(`::error title=Arquivar ${arq}::${String(e.message).replace(/\n/g, ' ')}`); }
}
if (falhas) { console.log(`${falhas} problema(s) ao arquivar. Veja as linhas vermelhas acima.`); process.exit(1); }
