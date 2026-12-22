// Roda ANTES da cópia do n8n (Action "Cópia diária do n8n"). Sem o Telegram: a Action vermelha
// no GitHub é o aviso.
// Confere as execuções de "Publicar no banco e no n8n" na main desde a última cópia que terminou bem. A que ainda não
// terminou para a cópia sempre. A que foi cancelada ou falhou para a cópia só se nenhuma verde veio depois dela
// (DEC-250): a verde publica tudo o que falta ou está diferente no n8n e cobre a anterior. A exceção é o que a
// publicação faz só pelo diff do próprio push: o arquivamento do workflow cujo arquivo saiu de n8n/ (ou foi renomeado),
// as linhas novas do n8n/trocar-caminho.txt e o parâmetro ou a configuração TIRADOS de um workflow (a comparação da verde é
// "o arquivo cabe no n8n", então ela não vê o que saiu; só o --alterados do push publica isso). A cancelada ou falha cujo push mexeu nisso
// continua parando a cópia, mesmo com uma verde depois. Só a execução que publicou (success) cobre; a pulada não. Se parar, a cópia NÃO roda: ela gravaria na main as versões antigas do n8n por cima do PR que não chegou lá.
// Desde a DEC-278, a publicação conta o que mudou desde a última verde por push (scripts/antes_da_publicacao.mjs):
// a primeira verde por push depois da ruim refaz também o diff do push dela, e cobre tudo. A conferência pelo diff
// fica para a verde que ainda não tinha essa regra (o publicar.yml do commit dela não chama o script).
// A cópia tem a fila dela (o grupo "copia"), porque a do "publicar" guarda um só na espera, e a cópia que entrava nela derrubava
// a publicação que esperava (22/12/2026, DEC-536). Por isso ela espera aqui: enquanto houver publicação na fila ou rodando, até
// 12 minutos; só depois confere, atualiza a main e copia. Se não terminarem, sai com o código 75: não copia e não reprova.
// Com "--entrou <hora>", depois de copiar e antes de gravar: a publicação que entrou ou mexeu desde a hora descarta a cópia.
// Com "--adiada", no fim da cópia adiada: diz se ela sai verde ou vermelha (a adiadaVermelha).
// A "última cópia" é a última rodada verde que copiou de verdade (o passo de copiar rodou), e não a última verde.
// "Copiar mesmo assim" (Run workflow, à mão) pula o julgamento das que falharam, nunca a espera.
import { pathToFileURL } from 'node:url';

const OK = ['success', 'skipped', 'neutral'];
const verde = r => r.status === 'completed' && OK.includes(r.conclusion);
const quando = r => new Date(r.created_at).getTime();
const publicou = r => r.status === 'completed' && r.conclusion === 'success';

export function depois(execucoes, desde) {
  const lim = desde ? new Date(desde).getTime() : 0;
  return execucoes.filter(r => quando(r) > lim);
}

// As ruins que uma verde posterior cobriria, com o commit de antes do push de cada uma (o head_sha da execução anterior
// por push na main). Sem a anterior na lista, base fica vazia: não dá para saber o que o push mexeu, e a ruim conta.
export function aConferir(execucoes, desde) {
  const todas = [...execucoes].sort((a, b) => quando(a) - quando(b));
  return depois(todas, desde).filter(r => r.status === 'completed' && !verde(r)
    && todas.some(v => publicou(v) && quando(v) > quando(r)))
    .map(r => {
      const ant = todas.filter(x => x.event === 'push' && quando(x) < quando(r)).pop();
      return { id: r.id, push: r.event === 'push', base: ant ? ant.head_sha : '', head: r.head_sha };
    });
}

// Os caminhos de chave de um valor (objeto por chave; lista por posição). A lista que muda de tamanho a verde vê (a
// comparação "cabe no n8n" exige o mesmo tamanho), então só se desce nela quando o tamanho é o mesmo dos dois lados.
function caminhosSumidos(antes, depois, pre, out) {
  if (Array.isArray(antes)) {
    if (Array.isArray(depois) && depois.length === antes.length) antes.forEach((x, i) => caminhosSumidos(x, depois[i], pre + '[' + i + ']', out));
    return out;
  }
  if (!antes || typeof antes !== 'object') return out;
  if (!depois || typeof depois !== 'object' || Array.isArray(depois)) return out;   // virou outro tipo: a verde vê
  for (const k of Object.keys(antes)) {
    if (!(k in depois)) out.push(pre + '.' + k);
    else caminhosSumidos(antes[k], depois[k], pre + '.' + k, out);
  }
  return out;
}
// O que saiu de um workflow entre dois commits e que a verde de depois não vê: um caminho tirado dos parâmetros de um
// nó que existe nos dois (pelo nome) ou uma chave tirada das configurações. O nó, a ligação, a credencial e os campos do
// nó que saíram a verde vê (o número de nós, as ligações nos dois sentidos, as credenciais e os campos exatos), e não
// contam. Devolve a lista do que saiu.
export function tirouDoWorkflow(antes, depois) {
  const out = [];
  const nos = new Map(((depois && depois.nodes) || []).map(n => [n.name, n]));
  for (const n of (antes && antes.nodes) || []) {
    const d = nos.get(n.name);
    if (d) caminhosSumidos(n.parameters || {}, d.parameters || {}, `"${n.name}"`, out);
  }
  for (const k of Object.keys((antes && antes.settings) || {})) if (!(k in ((depois && depois.settings) || {}))) out.push('settings.' + k);
  return out;
}

// O que o diff de um push mexeu que só aquela publicação faz: um n8n/*.json apagado ou renomeado ou linha nova no
// trocar-caminho. A chave tirada de um workflow mudado é conferida à parte, lendo o arquivo nos dois commits.
const ehWorkflow = n => /^n8n\/.+\.json$/.test(n || '');
export function mexeuNoQueSoElaFaz(arquivos) {
  return (arquivos || []).some(f => (f.status === 'removed' && ehWorkflow(f.filename))
    || (f.status === 'renamed' && (ehWorkflow(f.previous_filename) || ehWorkflow(f.filename)))
    || (f.filename === 'n8n/trocar-caminho.txt' && (f.additions || 0) > 0));
}

// As ruins com uma verde depois que ela cobre: o push de cada uma (o compare do GitHub, pela função comparar, e o
// arquivo de cada workflow mudado nos dois commits, pela função ler, que devolve o JSON ou null) diz se ela fazia algo
// que a verde não refaz. Sem resposta, lista cortada em 300, arquivo que não deu para ler ou sem o commit de antes:
// conta como ruim. contaDaVerde(execucao) diz se aquela publicação já contava da última verde (DEC-278): se a primeira
// verde por push depois da ruim conta, ela refez o push da ruim, e a ruim fica coberta sem olhar o diff.
export async function cobertasPorVerde(execucoes, desde, comparar, ler, contaDaVerde = async () => false) {
  const cobertas = new Set();
  const todas = [...execucoes].sort((a, b) => quando(a) - quando(b));
  for (const c of aConferir(execucoes, desde)) {
    const ruim = todas.find(x => x.id === c.id);
    const verde = todas.find(v => publicou(v) && v.event === 'push' && quando(v) > quando(ruim));
    try { if (verde && await contaDaVerde(verde)) { cobertas.add(c.id); continue; } } catch (e) { /* olha o diff */ }
    if (!c.push) { cobertas.add(c.id); continue; }   // o "Run workflow" não tem diff: não arquiva nem troca caminho
    if (!c.base) continue;
    try {
      const arquivos = await comparar(c.base, c.head);
      if (arquivos.length >= 300 || mexeuNoQueSoElaFaz(arquivos)) continue;
      let tirou = false;
      for (const f of arquivos.filter(x => !['added', 'removed', 'renamed'].includes(x.status) && ehWorkflow(x.filename))) {
        const antes = await ler(f.filename, c.base), depois = await ler(f.filename, c.head);
        if (!antes || !depois || tirouDoWorkflow(antes, depois).length) { tirou = true; break; }
      }
      if (!tirou) cobertas.add(c.id);
    } catch (e) { /* conta como ruim */ }
  }
  return cobertas;
}

// cobertas: os ids das ruins que uma verde posterior cobre (conferidas por aConferir e mexeuNoQueSoElaFaz).
export function travas(execucoes, desde, cobertas = new Set()) {
  return depois(execucoes, desde).filter(r => !verde(r) && !(r.status === 'completed' && cobertas.has(r.id)));
}

// Só falta a publicação mais nova terminar? As que travam são as que não terminaram e as canceladas com uma dessas depois.
export function soFaltaTerminar(ruins) {
  const esperando = ruins.filter(r => r.status !== 'completed');
  return esperando.length > 0 && ruins.every(r => r.status !== 'completed'
    || (r.conclusion === 'cancelled' && esperando.some(e => quando(e) > quando(r))));
}

// Quando foi a última cópia de verdade: a rodada verde, da mais nova para a mais velha, em que o passo de copiar rodou. A que
// só esperou não conta: a publicação de antes dela sairia da conta. Nenhuma: vazio, e todas contam.
export const PASSO_DE_COPIAR = 'A cópia foi feita';
const PASSO_ANTIGO = 'Copiar workflows do n8n';   // o nome até 22/12/2026
export async function ultimaCopia(rodadas, passos) {
  for (const r of [...rodadas].sort((a, b) => quando(b) - quando(a)))
    if ((await passos(r.id)).some(p => [PASSO_DE_COPIAR, PASSO_ANTIGO].includes(p.name) && p.conclusion === 'success')) return r.created_at;
  return '';
}

// A cópia adiada sai vermelha? Devolve o motivo, ou vazio (verde). Vermelha quando a última cópia de verdade tem mais de 36
// horas ou não existe, e enquanto a última rodada que não foi adiada tiver falhado: a verde fecharia o alarme aberto (o 34).
export const HORAS_SEM_COPIA = 36;
const FALHOU = ['failure', 'timed_out', 'startup_failure'];
export async function adiadaVermelha(rodadas, passos, agora = Date.now()) {
  const fim = rodadas.filter(r => r.status === 'completed').sort((a, b) => quando(b) - quando(a));
  const copia = await ultimaCopia(fim.filter(r => r.conclusion === 'success'), passos);
  if (!copia) return 'não achei nenhuma cópia feita';
  if (agora - new Date(copia).getTime() > HORAS_SEM_COPIA * 3600000) return `a última cópia feita tem mais de ${HORAS_SEM_COPIA} horas`;
  // Depois da última cópia de verdade, a verde foi adiada, e a cancelada não conta.
  if (fim.some(r => FALHOU.includes(r.conclusion) && quando(r) > new Date(copia).getTime())) return 'a última rodada que não foi adiada falhou';
  return '';
}

// Espera as publicações na fila ou rodando terminarem. Devolve a última lista lida, terminadas ou não. A resposta ruim do
// GitHub conta como mais uma espera; a sexta seguida desiste.
export async function esperarPublicacoes(listar, esperar, vezes = 24, ruins = 5) {
  for (let i = 0, erros = 0; ; i++) {
    let l;
    try { l = await listar(); erros = 0; } catch (e) {
      if (++erros > ruins || i >= vezes) throw e;
      await esperar(); continue;
    }
    if (i >= vezes || l.every(r => r.status === 'completed')) return l;
    await esperar();
  }
}

// Alguma publicação entrou, ou mexeu, desde a hora em que a cópia começou a ler o n8n? Na dúvida, sim.
export function entrou(execucoes, inicio) {
  const lim = new Date(inicio).getTime();
  return !(lim > 0) || execucoes.some(r => r.status !== 'completed' || !(new Date(r.updated_at).getTime() < lim));
}

// O vigia (vigiar_n8n.mjs) pergunta se a última publicação da main terminou verde. Sem o GITHUB_TOKEN ou sem resposta,
// devolve false (o vigia então só avisa, sem desligar o que difere do git).
export async function ultimaPublicacaoVerde() {
  try {
    const r = await fetch(`https://api.github.com/repos/${process.env.GITHUB_REPOSITORY}/actions/workflows/publicar.yml/runs?branch=main&per_page=1`, {
      headers: { Authorization: `Bearer ${process.env.GITHUB_TOKEN}`, Accept: 'application/vnd.github+json' },
    });
    if (!r.ok) return false;
    const u = ((await r.json()).workflow_runs || [])[0];
    return !u || (u.status === 'completed' && OK.includes(u.conclusion));
  } catch (e) { return false; }
}

async function principal() {
  const repo = process.env.GITHUB_REPOSITORY;
  const gh = async caminho => {
    const r = await fetch(`https://api.github.com/repos/${repo}/actions/workflows/${caminho}`, {
      headers: { Authorization: `Bearer ${process.env.GITHUB_TOKEN}`, Accept: 'application/vnd.github+json' },
    });
    if (!r.ok) throw new Error('HTTP ' + r.status);
    return (await r.json()).workflow_runs || [];
  };
  const passosDe = async id => {
    const r = await fetch(`https://api.github.com/repos/${repo}/actions/runs/${id}/jobs`, {
      headers: { Authorization: `Bearer ${process.env.GITHUB_TOKEN}`, Accept: 'application/vnd.github+json' },
    });
    if (!r.ok) throw new Error('HTTP ' + r.status);
    return ((await r.json()).jobs || []).flatMap(j => j.steps || []);
  };
  const pausa = s => new Promise(r => setTimeout(r, s * 1000));
  // Fora da espera, até 4 vezes, com 10 segundos entre elas.
  const insistir = async f => { for (let i = 0; ; i++) { try { return await f(); } catch (e) { if (i >= 3) throw e; await pausa(10); } } };
  if (process.argv[2] === '--adiada') {
    let motivo;
    try { motivo = await insistir(async () => adiadaVermelha(await gh('backup.yml/runs?branch=main&status=completed&per_page=50'), passosDe)); }
    catch (e) { motivo = `não consegui ver as cópias anteriores (${e.message})`; }
    const texto = 'Havia publicação na fila ou rodando, ou a main andou. Não gravei nada; a próxima cópia leva tudo. Se precisar já, peça outra quando terminarem.';
    console.log(motivo ? `::error title=Cópia adiada::${texto} Fica vermelha porque ${motivo}.` : `::warning title=Cópia adiada::${texto}`);
    process.exit(motivo ? 1 : 0);
  }
  const publicacoes = () => gh('publicar.yml/runs?branch=main&per_page=50');
  if (process.argv[2] === '--entrou') {
    let sim = true;
    try { sim = entrou(await insistir(publicacoes), process.argv[3]); } catch (e) { console.log(`Não consegui ver as publicações (${e.message}).`); }
    process.exit(sim ? 75 : 0);
  }
  let execucoes, desde;
  try {
    execucoes = await esperarPublicacoes(publicacoes, () => { console.log('Há publicação na fila ou rodando, ou o GitHub não respondeu; espero.'); return pausa(30); });
    desde = await insistir(async () => ultimaCopia(await gh('backup.yml/runs?status=success&per_page=20'), passosDe));
  } catch (e) {
    console.log(`::error title=Cópia parada::Não consegui conferir as publicações no GitHub (${e.message}). Por segurança, a cópia não gravou nada; ela tenta de novo na próxima vez.`);
    process.exit(1);
  }
  const comparar = async (base, head) => {
    const r = await fetch(`https://api.github.com/repos/${repo}/compare/${base}...${head}`, {
      headers: { Authorization: `Bearer ${process.env.GITHUB_TOKEN}`, Accept: 'application/vnd.github+json' },
    });
    if (!r.ok) throw new Error('HTTP ' + r.status);
    return (await r.json()).files || [];
  };
  // O arquivo num commit, pela API (até 1 MB vem o conteúdo; maior, null, e conta).
  const ler = async (caminho, ref) => {
    const r = await fetch(`https://api.github.com/repos/${repo}/contents/${caminho.split('/').map(encodeURIComponent).join('/')}?ref=${ref}`, {
      headers: { Authorization: `Bearer ${process.env.GITHUB_TOKEN}`, Accept: 'application/vnd.github+json' },
    });
    if (!r.ok) return null;
    const j = await r.json();
    if (j.encoding !== 'base64' || !j.content) return null;
    try { return JSON.parse(Buffer.from(j.content, 'base64').toString('utf8')); } catch (e) { return null; }
  };
  // A publicação daquele commit já contava da última verde (DEC-278): o publicar.yml dele chama o script.
  const contaDaVerde = async v => {
    const r = await fetch(`https://api.github.com/repos/${repo}/contents/.github/workflows/publicar.yml?ref=${v.head_sha}`, {
      headers: { Authorization: `Bearer ${process.env.GITHUB_TOKEN}`, Accept: 'application/vnd.github.raw+json' },
    });
    return r.ok && (await r.text()).includes('node scripts/antes_da_publicacao.mjs');
  };
  if (process.env.IGNORAR === 'true') {
    console.log('"Copiar mesmo assim" marcado: não julgo as publicações que falharam.');
    process.exit(execucoes.some(r => r.status !== 'completed') ? 75 : 0);
  }
  const cobertas = await cobertasPorVerde(execucoes, desde, comparar, ler, contaDaVerde);
  const ruins = travas(execucoes, desde, cobertas);
  console.log(`Publicações desde a última cópia (${desde || 'nenhuma cópia achada'}): ${depois(execucoes, desde).length}; cobertas por uma verde depois: ${cobertas.size}; com problema: ${ruins.length}.`);
  if (!ruins.length) return;
  if (soFaltaTerminar(ruins)) process.exit(75);
  const conferidas = new Set(aConferir(execucoes, desde).map(c => c.id));
  for (const r of ruins) console.log(`::error title=Cópia parada::"${String(r.display_title || '').slice(0, 90)}" ${r.status !== 'completed' ? 'ainda não terminou' : r.conclusion === 'cancelled' ? 'foi cancelada' : 'falhou'}${r.status === 'completed' && conferidas.has(r.id) ? ' e o push dela arquivou ou renomeou um workflow, trocou um caminho ou tirou um parâmetro ou uma configuração de um workflow (ou não deu para conferir), o que a verde de depois não refaz' : ''}: ${r.html_url}`);
  console.log('A cópia não gravou nada na main, para não desfazer o que não chegou ao n8n. Se a publicação mais nova ficar verde (Re-run jobs), a próxima cópia volta a funcionar, menos quando a parada arquivou ou renomeou um workflow, trocou um caminho ou tirou um parâmetro ou uma configuração de um workflow. Numa publicação antiga, NÃO use Re-run: peça ao Claude para conferir e depois rode a cópia com "Copiar mesmo assim".');
  process.exit(1);
}

if (import.meta.url === pathToFileURL(process.argv[1] || '').href) await principal();
