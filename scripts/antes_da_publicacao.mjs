// O "antes" da publicação (DEC-278): o commit de onde a Action "Publicar no banco e no n8n" conta o que mudou. É o
// commit da última publicação VERDE por push na main, e não o commit de antes do push (github.event.before).
// Por quê: a fila "publicar" guarda só uma execução esperando, e a mais nova cancela a que espera (ADR 0016). Com
// Merges seguidos, a publicação seguinte contava só o próprio push e perdia o do push cancelado: o workflow que saiu
// (o arquivamento, passo 5), a linha nova do n8n/trocar-caminho.txt e o workflow mudado que entra sempre (--alterados).
// Contando da última verde, a publicação refaz tudo o que as canceladas e as que falharam deixaram.
// Regras:
//   - só a execução por push que publicou (success) conta; a pulada (o commit [backup]), a cancelada, a que falhou e o
//     "Run workflow" (que não arquiva nem troca caminho) não;
//   - só as de número menor que o da execução atual: o "Re-run jobs" acha o mesmo "antes" da primeira vez;
//   - o commit precisa estar no clone e ser ancestral do atual (depois de um push forçado, não é);
//   - sem nenhuma verde nas últimas 300, vale o commit de antes do push, como antes, com aviso;
//   - sem a API do GitHub, ou com a verde fora do histórico, a publicação para vermelha antes de publicar: o "Re-run
//     jobs" calcula de novo. Assim, toda publicação verde contou da verde anterior, e a cópia diária pode confiar
//     nela (scripts/conferir_publicacao.mjs).
// A linha do trocar-caminho de uma publicação que falhou depois do passo 1 pode ser aplicada de novo na verde
// seguinte: o gatilho ganha outro caminho novo, e o Jean copia o do n8n depois da verde (DEC-278).
// Uso (na Action, com GITHUB_TOKEN, GITHUB_REPOSITORY, GITHUB_SHA e GITHUB_RUN_NUMBER):
//   node scripts/antes_da_publicacao.mjs <arquivo de saída> <github.event.before>
// Grava no arquivo o commit escolhido (ou nada) e diz no log de onde ele veio.
import fs from 'node:fs'; import { execFileSync } from 'node:child_process'; import { pathToFileURL } from 'node:url';

// As candidatas, da mais nova para a mais velha: por push, verdes, de número menor que o atual.
export function candidatas(execucoes, numeroAtual) {
  return (execucoes || [])
    .filter(r => r.event === 'push' && r.status === 'completed' && r.conclusion === 'success'
      && Number(r.run_number) < Number(numeroAtual) && /^[0-9a-f]{40}$/.test(r.head_sha || ''))
    .sort((a, b) => Number(b.run_number) - Number(a.run_number));
}

// Escolhe o "antes": a candidata mais nova que é ancestral do commit atual; sem ela, o do push. eAncestral(sha) diz se
// o commit está no clone e é ancestral do atual. Devolve { sha, origem, execucao }.
export function escolherAntes(execucoes, numeroAtual, doPush, eAncestral) {
  const c = candidatas(execucoes, numeroAtual)[0];
  if (c && eAncestral(c.head_sha)) return { sha: c.head_sha, origem: 'verde', execucao: c };
  return { sha: doPush || '', origem: c ? 'push_nao_ancestral' : 'push_sem_verde', execucao: c || null };
}

async function execucoesDaApi() {
  const lista = [];
  for (let pagina = 1; pagina <= 3; pagina++) {
    const r = await fetch(`https://api.github.com/repos/${process.env.GITHUB_REPOSITORY}/actions/workflows/publicar.yml/runs?branch=main&event=push&status=success&per_page=100&page=${pagina}`, {
      headers: { Authorization: `Bearer ${process.env.GITHUB_TOKEN}`, Accept: 'application/vnd.github+json' },
    });
    if (!r.ok) throw new Error('HTTP ' + r.status);
    const parte = (await r.json()).workflow_runs || [];
    lista.push(...parte);
    if (candidatas(lista, process.env.GITHUB_RUN_NUMBER).length || parte.length < 100) break;
  }
  return lista;
}

async function principal() {
  const [saida, doPush = ''] = process.argv.slice(2);
  if (!saida) { console.log('Uso: node scripts/antes_da_publicacao.mjs <arquivo de saída> <commit de antes do push>'); process.exit(2); }
  const atual = process.env.GITHUB_SHA;
  const eAncestral = sha => {
    try { execFileSync('git', ['merge-base', '--is-ancestor', sha, atual], { stdio: 'ignore' }); return true; }
    catch (e) { return false; }
  };
  let escolha;
  try { escolha = escolherAntes(await execucoesDaApi(), process.env.GITHUB_RUN_NUMBER, doPush, eAncestral); }
  catch (e) { escolha = { sha: doPush, origem: 'sem_api', erro: e.message }; }
  fs.writeFileSync(saida, escolha.sha);
  if (escolha.origem === 'sem_api' || escolha.origem === 'push_nao_ancestral') {
    const porque = escolha.origem === 'sem_api' ? `a API do GitHub não respondeu (${escolha.erro})` : 'o commit da última publicação verde não é ancestral deste (um push forçado?)';
    console.log(`::error title=Publicar::${porque}; nada foi publicado. Use o "Re-run jobs" desta execução; se continuar, peça ao Claude para conferir.`);
    process.exit(1);
  }
  if (escolha.origem === 'verde') {
    console.log(`O "antes" é o commit da última publicação verde (execução ${escolha.execucao.run_number}): ${escolha.sha}.`);
    if (doPush && doPush !== escolha.sha) console.log(`::notice title=Publicar::conta também o que mudou desde a última publicação verde (a execução ${escolha.execucao.run_number}), não só este push: uma publicação no meio foi cancelada na fila ou falhou.`);
  } else {
    console.log('::warning title=Publicar::nenhuma publicação verde por push nas últimas 300; o "antes" é o commit de antes do push. Se uma publicação no meio foi cancelada ou falhou, confira à mão o arquivamento e o n8n/trocar-caminho.txt dela.');
  }
}

if (import.meta.url === pathToFileURL(process.argv[1] || '').href) await principal();
