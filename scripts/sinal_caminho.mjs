// O sinal "rodou bem" pelo caminho (DEC-412, trava 125): o "Anotar que rodou bem" leva, além do id da execução, a lista
// dos nós que rodaram nesta execução. A ml.marcar_sucesso compara com o nó de cada falha aberta do workflow: só conta o
// sucesso para a falha cujo nó rodou (e chegou ao fim) nesta execução. Assim, o caminho diário que falha todo dia não
// ganha os sucessos do outro gatilho, nem a ação quebrada de um webhook os das outras ações, nem o pedaço quebrado de
// um subworkflow os dos outros chamados.
// A lista é a dos nós de onde se chega ao sinal (os que podem rodar antes dele), gerada daqui: na hora, só entram os que
// rodaram ($('nó').isExecuted), limpos como o 01 limpa o nó da falha (as mesmas letras, até 120). Vai junto a lista fixa
// dos nós fora de qualquer caminho até o sinal: a falha num deles conta pelo workflow inteiro (foraDoCaminho).
// Uso: node scripts/sinal_caminho.mjs --listar   (os workflows com mais de um gatilho ou mais de um caminho até o sinal)
//      node scripts/sinal_caminho.mjs --gravar   (grava a consulta e a lista do sinal em todos os n8n/*.json)
//      node scripts/sinal_caminho.mjs            (confere; sai com 1 se algum não bate; o conferir_n8n.mjs usa o mesmo)
import fs from 'node:fs'; import path from 'node:path'; import { pathToFileURL } from 'node:url';

export const SINAL = 'Anotar que rodou bem';
// A limpeza do nó igual à do "Montar a falha" do 01 (DEC-039): só assim o nome da lista bate com o da falha.
const LIMPAR = ".replace(/[^\\p{L}\\p{N} .:()_-]/gu, '').trim().slice(0, 120)";
export const limpar = s => String(s || '').replace(/[^\p{L}\p{N} .:()_-]/gu, '').trim().slice(0, 120);

export const ehGatilho = n => /trigger$/i.test(String(n.type || '')) || n.type === 'n8n-nodes-base.webhook';

// Os nós de onde se chega ao sinal pelas ligações principais, na ordem do arquivo (o sinal e as notas ficam de fora).
export function antesDoSinal(w) {
  const entra = {};
  for (const [de, c] of Object.entries(w.connections || {}))
    for (const o of (c.main || [])) for (const x of (o || [])) (entra[x.node] = entra[x.node] || new Set()).add(de);
  const vistos = new Set(); const fila = [SINAL];
  while (fila.length) for (const de of entra[fila.shift()] || []) if (!vistos.has(de) && de !== SINAL) { vistos.add(de); fila.push(de); }
  return (w.nodes || []).filter(n => vistos.has(n.name) && n.type !== 'n8n-nodes-base.stickyNote').map(n => n.name);
}

// Quantas saídas de nós chegam direto ao sinal (os caminhos que terminam nele).
export function caminhosAteOSinal(w) {
  let n = 0;
  for (const c of Object.values(w.connections || {})) for (const o of (c.main || [])) n += (o || []).filter(x => x.node === SINAL).length;
  return n;
}

export const consulta = num => '-- O sinal de sucesso (DEC-405, DEC-412, trava 125): o caminho chegou ao fim sem erro. Leva o id da execução e os nós\n'
  + '-- que rodaram nela: só conta para a falha aberta cujo nó rodou agora, uma vez por execução, e 3 seguidos fecham.\n'
  + `SELECT ml.marcar_sucesso(${num}::smallint, $1, $2);`;
// Os nós que não estão em nenhum caminho até o sinal (o "Parar com alerta", o "Devolver o resultado" de depois dele):
// a falha num deles nunca teria o nó na lista dos que rodaram até o sinal, então conta pelo workflow inteiro, como a
// falha sem nó. Vão já limpos, fixos (não dependem da execução).
export function foraDoCaminho(w) {
  const antes = new Set(antesDoSinal(w));
  return (w.nodes || []).filter(n => n.type !== 'n8n-nodes-base.stickyNote' && n.name !== SINAL && !antes.has(n.name)).map(n => limpar(n.name));
}
// O $2 do sinal: {"rodaram": os nós do caminho que rodaram nesta execução, "fora": os fora de qualquer caminho}.
export const parametros = w => {
  const nomes = antesDoSinal(w);
  if (nomes.some(n => n.includes('}}')) || foraDoCaminho(w).some(n => n.includes('}}'))) throw new Error(`${w.name}: nó com "}}" no nome`);
  return `={{ [ $execution.id, JSON.stringify({ rodaram: ${JSON.stringify(nomes)}.filter(n => $(n).isExecuted).map(n => n${LIMPAR}), fora: ${JSON.stringify(foraDoCaminho(w))} }) ] }}`;
};

// Põe a consulta e a lista no sinal do workflow (se ele tiver o sinal). Devolve true se mudou.
export function aplicar(w) {
  const s = (w.nodes || []).find(n => n.name === SINAL);
  const num = Number(String(w.name || '').slice(0, 2));
  if (!s || !Number.isFinite(num)) return false;
  const q = consulta(num), p = parametros(w);
  const antes = JSON.stringify(s.parameters);
  s.parameters = { ...s.parameters, operation: 'executeQuery', query: q, options: { ...(s.parameters || {}).options, queryReplacement: p } };
  return JSON.stringify(s.parameters) !== antes;
}

// O que não bate no sinal de um workflow (vazio: bate).
export function conferir(w) {
  const s = (w.nodes || []).find(n => n.name === SINAL);
  if (!s) return [];
  const num = Number(String(w.name || '').slice(0, 2)), erros = [];
  if (String((s.parameters || {}).query || '') !== consulta(num)) erros.push(`o "${SINAL}" chama a ml.marcar_sucesso(${num}::smallint, $1, $2) com o texto gerado (DEC-412; node scripts/sinal_caminho.mjs --gravar)`);
  let p; try { p = parametros(w); } catch (e) { erros.push(e.message); }
  if (p && ((s.parameters || {}).options || {}).queryReplacement !== p) erros.push(`o "${SINAL}" não leva a lista dos nós de antes dele (DEC-412; node scripts/sinal_caminho.mjs --gravar)`);
  return erros;
}

function principal() {
  const modo = process.argv[2] || '--conferir';
  const arqs = fs.readdirSync('n8n').filter(x => x.endsWith('.json')).sort();
  let ruins = 0;
  for (const f of arqs) {
    const texto = fs.readFileSync(path.join('n8n', f), 'utf8');
    const w = JSON.parse(texto);
    if (!(w.nodes || []).some(n => n.name === SINAL)) continue;
    if (modo === '--listar') {
      const gat = (w.nodes || []).filter(ehGatilho).map(n => n.name);
      const cam = caminhosAteOSinal(w);
      const sub = (w.nodes || []).some(n => n.type === 'n8n-nodes-base.executeWorkflowTrigger');
      if (gat.length > 1 || cam > 1) console.log(`${w.name}: ${gat.length} gatilho(s)${sub ? ' (chamado por outro)' : ''}, ${cam} caminho(s) até o sinal`);
    } else if (modo === '--gravar') {
      // Os gerados (o 94 e o 96) se gravam pelo gerador deles, que usa o mesmo aplicar().
      if (aplicar(w)) { fs.writeFileSync(path.join('n8n', f), JSON.stringify(w, null, 2) + '\n'); console.log('Gravado: ' + f); }
    } else for (const e of conferir(w)) { ruins++; console.log(`❌ ${f}: ${e}`); }
  }
  if (modo === '--conferir') { if (ruins) process.exit(1); console.log('✅ O sinal de todos os workflows leva os nós de antes dele.'); }
}
if (import.meta.url === pathToFileURL(process.argv[1] || '').href) principal();
