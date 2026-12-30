// Publica no n8n os workflows da pasta n8n/ (Action "Publicar no banco e no n8n", DEC-037).
// Uso: node scripts/publicar_n8n.mjs --lista arquivo.txt [--infra | --falhas | --resto]   (só os arquivos listados, um por linha)
//      node scripts/publicar_n8n.mjs --todos [--infra | --falhas | --resto]
// --infra: só o 00, que recebe os SQL e por isso vai antes deles. --falhas: o 01 (o workflow de erro de todos) e quem ele chama, logo
// depois do SQL que eles usam (DEC-565). --resto: os outros.
// --diferentes: só os que faltam no n8n ou estão diferentes do arquivo (DEC-108), mais os da lista de --alterados
// <arquivo> (os mudados no push), que entram sempre. É o que a Action usa no Merge: o que mudou no push é publicado, e o
// que ficou para trás numa publicação que falhou entra na próxima.
// Acha o workflow pelo id do arquivo; se não achar, pelo nome; se não existir, cria. Se o arquivo diz "active": true,
// o workflow fica ativo (e é religado para valer a versão nova).
// A regra do marcador dos caminhos (DEC-071): o caminho de
// cada gatilho é o que já está no n8n; o workflow novo ganha um caminho aleatório (o orquestrador o copia do n8n para o
// Jean guardar). --trocar <arquivo>: os workflows listados (um nome por linha) ganham um caminho novo (o PR que pede a troca
// muda o n8n/trocar-caminho.txt). O caminho nunca é impresso no log.
import fs from 'node:fs'; import path from 'node:path';
import { api, listarWorkflows, corpoWorkflow, SETTINGS_BASICAS, exigirConfig, resolverNomes, chamaASiMesmo, comProprioId, ordenarPorDependencias, nomesChamados, nomeDoErro, diferencaDoVivo, aplicarCaminhos, chamadosDaPasta, deveFicarLigado, jaValeu } from './n8n_api.mjs';

// O git escreve nomes com acento entre aspas e com códigos ("n8n/30 - Comida - Refei\303\247\303\243o.json").
function desfazerAspasDoGit(s) {
  if (!(s.length > 1 && s.startsWith('"') && s.endsWith('"'))) return s;
  const t = s.slice(1, -1); const bytes = [];
  const ESC = { n: 10, t: 9, '"': 34, '\\': 92, a: 7, b: 8, f: 12, r: 13, v: 11 };
  for (let i = 0; i < t.length; i++) {
    if (t[i] !== '\\') { bytes.push(...Buffer.from(t[i], 'utf8')); continue; }
    const n = t[i + 1];
    if (/[0-7]/.test(n)) { bytes.push(parseInt(t.substr(i + 1, 3), 8)); i += 3; }
    else { bytes.push(ESC[n] ?? n.charCodeAt(0)); i += 1; }
  }
  return Buffer.from(bytes).toString('utf8');
}

const args = process.argv.slice(2);
let arquivos = [];
if (args[0] === '--todos') arquivos = fs.readdirSync('n8n').filter(f => f.endsWith('.json')).map(f => path.join('n8n', f));
else if (args[0] === '--lista') {
  const linhas = fs.readFileSync(args[1], 'utf8').split('\n').map(s => s.trim()).filter(Boolean).map(desfazerAspasDoGit);
  const perdidos = linhas.filter(f => !fs.existsSync(f));
  if (perdidos.length) {
    for (const f of perdidos) console.log(`::error title=Publicação::Arquivo da lista não encontrado: ${f}`);
    console.log('Nada foi publicado. Confira os nomes acima.');
    process.exit(1);
  }
  arquivos = linhas.filter(f => f.startsWith('n8n/') && f.endsWith('.json'));
} else { console.log('Uso: node scripts/publicar_n8n.mjs --lista arquivo.txt | --todos [--infra | --falhas | --resto] [--diferentes]'); process.exit(1); }
// Quem é chamado como sub-workflow por algum arquivo da pasta n8n/ (esses ficam sempre ligados, a mesma regra do vigia).
const chamados = chamadosDaPasta();
const filtro = ['infra', 'falhas', 'resto'].find(x => args.includes('--' + x)) || '';
// O 00 vai antes do SQL, com quem ele chama. O 01 e quem ele chama (o 30 e o 25) vão depois: o SQL leva minutos para passar, e o 01, que
// roda de 20 em 20 segundos, chamaria uma função que ainda não existe (DEC-565).
const lerArq = nome => { const f = path.join('n8n', nome + '.json'); return fs.existsSync(f) ? JSON.parse(fs.readFileSync(f, 'utf8')) : null; };
const comChamados = inicio => {   // o fecho: os do começo, quem eles chamam, e quem esses chamam
  const todos = new Set(fs.readdirSync('n8n').filter(f => inicio.test(f)).map(f => path.basename(f, '.json'))), fila0 = [...todos];
  while (fila0.length) { const w = lerArq(fila0.shift()); for (const n of w ? nomesChamados(w) : []) if (!todos.has(n)) { todos.add(n); fila0.push(n); } }
  return todos;
};
const doZero = comChamados(/^00 - .*\.json$/), doUm = comChamados(/^01 - .*\.json$/);
const etapa = f => { const nome = path.basename(f, '.json'); return doZero.has(nome) ? 'infra' : doUm.has(nome) ? 'falhas' : 'resto'; };
const antesDoFiltro = arquivos;
if (filtro) arquivos = arquivos.filter(f => etapa(f) === filtro);
if (!arquivos.length && filtro !== 'infra') { console.log('Nenhum workflow para publicar.'); process.exit(0); }
exigirConfig();
const vivos = await listarWorkflows();
// Na instalação do zero, o 00 precisa do workflow de erro: o que falta da etapa do 01 vai com ele. Não há versão no ar para quebrar.
// Pelo id do arquivo ou pelo nome: o renomeado já está no ar, com o nome velho, e espera o SQL como os outros.
if (filtro === 'infra') arquivos.push(...antesDoFiltro.filter(f => { const w = JSON.parse(fs.readFileSync(f, 'utf8')); return etapa(f) === 'falhas' && !vivos.some(v => v.id === w.id || v.name === w.name); }));
if (!arquivos.length) { console.log('Nenhum workflow para publicar.'); process.exit(0); }
const iTrocar = args.indexOf('--trocar');
const trocar = new Set(iTrocar >= 0 && fs.existsSync(args[iTrocar + 1])
  ? fs.readFileSync(args[iTrocar + 1], 'utf8').split('\n').map(s => s.trim()).filter(s => s && !s.startsWith('#')) : []);
for (const nome of trocar) {
  const f = path.join('n8n', nome + '.json');
  if (fs.existsSync(f) && (!filtro || etapa(f) === filtro) && !arquivos.includes(f)) arquivos.push(f);
}

if (args.includes('--diferentes')) {
  const iAlt = args.indexOf('--alterados');
  const alterados = new Set(iAlt >= 0 && fs.existsSync(args[iAlt + 1])
    ? fs.readFileSync(args[iAlt + 1], 'utf8').split('\n').map(s => desfazerAspasDoGit(s.trim())).filter(Boolean) : []);
  const fica = [];
  for (const arq of arquivos) {
    const w = JSON.parse(fs.readFileSync(arq, 'utf8'));
    const mesmos = vivos.filter(x => x.name === w.name);
    const v = (w.id && vivos.find(x => x.id === w.id)) || mesmos[0];
    let motivo;
    if (alterados.has(arq)) motivo = 'mudou neste push';
    else if (trocar.has(w.name)) motivo = 'pedido de caminho novo (n8n/trocar-caminho.txt)';
    else if (mesmos.length > 1) motivo = `existe ${mesmos.length} vezes no n8n`;
    else {
      try { motivo = diferencaDoVivo(w, v ? await api('GET', '/workflows/' + v.id) : null, vivos, chamados); }
      catch (e) { motivo = 'não deu para comparar (' + e.message.slice(0, 120) + ')'; }
    }
    if (motivo) { fica.push(arq); console.log(`• ${w.name}: ${motivo}`); } else console.log(`• ${w.name}: igual no n8n`);
  }
  arquivos = fica;
  if (!arquivos.length) { console.log('Nada a publicar: o n8n já está igual aos arquivos.'); process.exit(0); }
}
console.log('Vou publicar:\n' + arquivos.join('\n'));
let falhas = 0;
const problema = (titulo, msg) => { falhas++; console.log(`::error title=${titulo}::${String(msg).replace(/\n/g, ' ')}`); };
const ativar = async (id, nome) => {
  try { await api('POST', `/workflows/${id}/activate`, undefined, { conferir: jaValeu.ligado(id) }); }
  catch (e) { throw new Error(`"${nome}" ficou DESLIGADO no n8n (o n8n recusou ligar: ${e.message})`); }
  const v = vivos.find(x => x.id === id); if (v) v.active = true;
};

// A ordem é de baixo para cima (DEC-237): quem é chamado é gravado e ligado antes de quem o chama, porque o n8n recusa
// ligar um workflow que chama outro desligado. O que o n8n recusar ligar volta para a fila e é tentado de novo depois que
// os outros estão ligados; só o que continuar recusado vira erro.
let fila;
try { fila = ordenarPorDependencias(arquivos.map(arq => ({ arq, w: JSON.parse(fs.readFileSync(arq, 'utf8')) }))); }
catch (e) { console.log(`::error title=Publicação::${e.message}`); process.exit(1); }
const falhou = new Set();
const segundaPassada = [];   // os que foram publicados sem o workflow de erro, porque ele ainda não existia
const ligarDepois = [];      // os que o n8n recusou ligar nesta passada, na ordem de baixo para cima
// Manda as configurações completas; se esta versão do n8n recusar alguma, manda só as básicas.
// A conexão que cai no meio (DEC-444): o PUT grava o mesmo workflow inteiro de novo (gravar duas vezes dá o mesmo); o
// POST, que cria, relê a lista do n8n antes de repetir e, se o workflow já nasceu, fica com ele (nunca cria dois).
const cuidadoDe = (metodo, w) => (metodo === 'POST' ? { conferir: jaValeu.criado(w.name) } : { idempotente: true });
const enviar = async (metodo, caminho, w) => {
  try { return await api(metodo, caminho, corpoWorkflow(w), cuidadoDe(metodo, w)); }
  catch (e) { if (!/HTTP 400/.test(e.message) || !/propert/i.test(e.message)) throw e; return await api(metodo, caminho, corpoWorkflow(w, SETTINGS_BASICAS), cuidadoDe(metodo, w)); }
};
const tentarLigar = async (id, nome, antigo = null) => {
  try { await ativar(id, nome); return true; }
  catch (e) { ligarDepois.push({ id, nome, erro: e.message, antigo }); console.log(`::notice title=n8n::${nome}: o n8n ainda não deixou ligar; tento de novo depois dos outros.`); return false; }
};
for (const { arq, w: lido } of fila) {
  try {
    const proprio = chamaASiMesmo(lido, vivos);   // o 24 na primeira vez: a chamada a si mesmo ganha o id logo depois de criar
    const resolvido = resolverNomes(lido, vivos, true);
    if (nomeDoErro(lido) && !resolvido.settings.errorWorkflow) segundaPassada.push(lido);
    let alvo = resolvido.id && vivos.find(v => v.id === resolvido.id);
    if (!alvo) {
      const mesmos = vivos.filter(v => v.name === resolvido.name);
      if (mesmos.length > 1) throw new Error(`existem ${mesmos.length} workflows chamados "${resolvido.name}" no n8n. Apague as cópias e rode de novo.`);
      alvo = mesmos[0];
      // O id do arquivo não existe no n8n, mas o nome existe: grava por cima pelo nome (nunca cria outro) e avisa, para a
      // próxima cópia gravar o id real no arquivo (a mesma conferência do rxsync-sistema#454, DEC-402).
      if (alvo && resolvido.id) console.log(`::warning title=n8n::${resolvido.name}: o id do arquivo (${resolvido.id}) não existe no n8n; gravei por cima do mesmo nome (id ${alvo.id}). A próxima cópia grava o id real.`);
    }
    // O caminho de cada gatilho: o que já está no n8n, ou um novo (DEC-071). Nunca impresso.
    const noAr = alvo ? await api('GET', '/workflows/' + alvo.id) : null;   // a versão no ar, para voltar a ela se a nova não ligar
    let { w, novos } = aplicarCaminhos(resolvido, noAr, trocar.has(resolvido.name));
    for (const no of novos) console.log(`::notice title=Caminho novo::${w.name} › ${no}: caminho novo gerado. Copie do n8n para o Jean guardar (o caminho não aparece aqui).`);
    let id, estavaAtivo = false;
    if (alvo) {
      id = alvo.id; estavaAtivo = !!alvo.active;
      if (estavaAtivo) {
        try { await api('POST', `/workflows/${id}/deactivate`, undefined, { conferir: jaValeu.desligado(id) }); }
        catch (e) { if (!chamados.has(w.name)) throw e; console.log(`::notice title=n8n::${w.name}: o n8n não deixou desligar (sub-workflow em uso); gravo por cima e publico de novo.`); }
      }
      try { await enviar('PUT', `/workflows/${id}`, w); }
      catch (e) { if (estavaAtivo) await api('POST', `/workflows/${id}/activate`, undefined, { conferir: jaValeu.ligado(id) }).catch(() => {}); throw e; }  // falhou: religa a versão que estava no ar
      alvo.active = false; alvo.name = w.name;   // o renomeado: quem o chama pelo nome novo já o acha
    } else {
      const novo = await enviar('POST', '/workflows', w);
      id = novo.id;
      // O n8n escolhe o id do workflow novo e ignora o do arquivo: avisa com o id que ele deu, até a próxima cópia gravá-lo
      // (DEC-402). Quem chama este o acha pelo nome ("nome:"), então nada quebra no meio tempo.
      if (resolvido.id !== id) console.log(`::warning title=n8n::${w.name}: criado com o id ${id} (o arquivo dizia ${resolvido.id || 'nenhum'}). Peça uma cópia nova para o arquivo ficar com o id real.`);
      vivos.push({ id, name: w.name, active: false });   // quem depende dele pelo nome já o acha
      if (proprio) { w = { ...w, nodes: comProprioId(w.nodes, w.name, id) }; await enviar('PUT', `/workflows/${id}`, w); }
    }
    const ligar = w.active === undefined && !chamados.has(w.name) ? estavaAtivo : deveFicarLigado(w, chamados);
    const ligou = ligar ? await tentarLigar(id, w.name, estavaAtivo ? noAr : null) : false;
    console.log(`::notice title=n8n::${w.name} (${alvo ? 'atualizado' : 'criado'}${ligar ? (ligou ? ', ativo' : ', ligar depois') : ', inativo'})`);
  } catch (e) {
    falhou.add(lido.name);
    problema(`n8n ${arq}`, e.message);
  }
}
// Segunda passada: liga o workflow de erro que agora existe (só a configuração muda).
for (const lido of segundaPassada) {
  if (falhou.has(lido.name)) continue;
  try {
    const vivo = vivos.find(v => v.name === lido.name);
    const atual = await api('GET', '/workflows/' + vivo.id);
    const settings = { ...(atual.settings || {}), errorWorkflow: resolverNomes(lido, vivos).settings.errorWorkflow };
    const ativo = !!atual.active;
    if (ativo) await api('POST', `/workflows/${vivo.id}/deactivate`, undefined, { conferir: jaValeu.desligado(vivo.id) }).catch(() => {});
    await enviar('PUT', `/workflows/${vivo.id}`, { ...atual, settings });
    const ligou = ativo ? await tentarLigar(vivo.id, lido.name, atual) : true;
    console.log(`::notice title=n8n::${lido.name}: workflow de erro posto na segunda passada${ligou ? '' : ' (ligar depois)'}`);
  } catch (e) { problema(`n8n ${lido.name}`, 'segunda passada: ' + e.message); }
}
// De novo, de baixo para cima, enquanto algum ligar: o que foi recusado porque um chamado ainda estava desligado liga
// agora. O que continuar recusado é erro (e fica desligado no n8n: a próxima publicação tenta de novo).
const PAUSA = Number(process.env.PUBLICAR_PAUSA_MS ?? 3000);   // um n8n ocupado por um instante não vira erro
for (let rodada = 0; ligarDepois.length && rodada < 10; rodada++) {
  if (PAUSA > 0) await new Promise(ok => setTimeout(ok, PAUSA));
  const fila2 = ligarDepois.splice(0);
  let algum = false;
  for (const x of fila2) {
    try { await ativar(x.id, x.nome); algum = true; console.log(`::notice title=n8n::${x.nome}: ligado na nova tentativa`); }
    catch (e) { ligarDepois.push({ ...x, erro: e.message }); }
  }
  if (!algum) break;
}
// O que estava no ar e continua recusado volta para a versão que estava no ar e é ligado de novo, para a Maria não
// ficar sem responder até a próxima publicação; o erro fica no log do mesmo jeito.
for (const x of ligarDepois) {
  let voltou = false;
  if (x.antigo) {
    try { await enviar('PUT', `/workflows/${x.id}`, x.antigo); await ativar(x.id, x.nome); voltou = true; }
    catch { /* fica desligado: o erro abaixo diz */ }
  }
  problema(`n8n ${x.nome}`, x.erro + (voltou ? ' A versão que estava no ar foi gravada de volta e ligada.' : ''));
}
if (falhas) { console.log(`${falhas} problema(s) na publicação. Veja as linhas vermelhas acima.`); process.exit(1); }
