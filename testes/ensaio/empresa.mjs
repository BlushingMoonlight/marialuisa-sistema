// O ensaio da empresa (o ensaio geral, agente 2): a empresa de agentes por alguns dias de relógio acelerado, com os
// workflows de verdade (o motor de testes/ensaio/motor.mjs) contra o Postgres de teste e os serviços falsos (a IA com
// respostas fixas por papel, o Maps, a Evolution, o Resend e o GitHub gravam o que seria enviado). Nada sai da máquina.
// Os casos são inventados: as empresas, as pessoas, os telefones (partidos, como '5548988' + '776655') e os sites
// (*.exemplo.invalid). As cidades são nomes de cidades do Brasil, só como lugar.
// Uso: node testes/ensaio/empresa.mjs   (precisa do Postgres de teste: PGHOST, PGPASSWORD do postgres; cria e apaga o
//      banco ml_ensaio_empresa). Com ENSAIO_IA=openai e a OPENAI_API_KEY, as conversas vão à OpenAI de verdade.
import fs from 'node:fs'; import { execFileSync } from 'node:child_process';
import { criarBanco, apagarBanco, relogioFalso, Motor } from './motor.mjs';
process.on('exit', () => { try { apagarBanco('ml_ensaio_empresa'); } catch (e) { console.error('o banco do ensaio não foi apagado: ' + e.message); } });
for (const [sinal, codigo] of [['SIGINT', 130], ['SIGTERM', 143]]) process.on(sinal, () => process.exit(codigo));
import { servicosFalsos } from './falsos.mjs';

const resultados = [];
let atual = null;
async function caso(nome, f) {
  atual = { nome, ok: true, notas: [] };
  roteiro.maria.length = 0;
  try { await f(); } catch (e) { atual.ok = false; atual.notas.push('erro: ' + e.message); }
  resultados.push(atual);
  console.log(`${atual.ok ? '✅' : '❌'} ${nome}${atual.notas.length ? '\n   ' + atual.notas.join('\n   ') : ''}`);
}
const confere = (cond, msg) => { if (!cond) { atual.ok = false; atual.notas.push(msg); } };
const nota = msg => atual.notas.push('nota: ' + msg);

// ---------- O mundo inventado ----------
const JEAN = '5547999' + '000111';
const tel = (i) => '55489' + String(88000000 + i).padStart(8, '0');
const CIDADES = [['Joinville', 'SC'], ['Londrina', 'PR'], ['Uberlândia', 'MG'], ['Caxias do Sul', 'RS'], ['Ribeirão Preto', 'SP']];
// O Maps falso: 20 lugares por busca (uma página do Maps), com telefone e site inventados; o nome leva a cidade e o nicho.
let lugares = 0;
function mapsFalso(termo) {
  const out = [];
  const cidade = (String(termo).match(/ em (.+)$/) || [])[1] || 'Cidade Exemplo - SC';
  for (let i = 0; i < 20; i++) {
    const n = ++lugares;
    out.push({ title: `Empresa Exemplo ${n} (${termo})`, place_id: 'ChIJensaio' + String(n).padStart(6, '0'), data_id: '0x0:0x' + n.toString(16),
      phone: '(48) 9' + String(8800 + (n % 100)).padStart(4, '0') + '-' + String(1000 + n).slice(-4), rating: 4.5, reviews: 20 + n,
      address: 'Rua Exemplo, ' + n + ' - Centro, ' + cidade + ', 89000-000', website: `https://empresa${n}.exemplo.invalid`, type: 'Empresa' });
  }
  return out;
}

// A IA falsa: o papel pelo esquema ou pelas instruções.
const roteiro = { maria: [], revisora: [], diretora: null, analista: null, supervisora: null };
function papelDe(p) {
  const props = Object.keys(((p.esquema || {}).properties) || {});
  if (props.includes('frentes') && props.includes('previsao')) return 'diretora';
  if (/Você é a Revisora|juiz/i.test(p.sistema.slice(0, 400)) || props.includes('veredito')) return 'revisora';
  if (/Analista/.test(p.sistema.slice(0, 400)) || props.includes('propostas')) return 'analista';
  if (/Supervisora/.test(p.sistema.slice(0, 400))) return 'supervisora';
  if (/Pesquisadora/.test(p.sistema.slice(0, 400)) || props.includes('ficha') || props.includes('gancho')) return 'pesquisadora';
  if (props.includes('resposta') && props.includes('pediu_para_sair')) return 'maria';
  if (props.length === 1 && props[0] === 'resposta') return 'maria_reescrita';
  if (props.includes('temas')) return 'temas';
  return 'outro';
}
const chamadas = {};
function iaFalsa(p) {
  const papel = papelDe(p);
  chamadas[papel] = chamadas[papel] || { n: 0, chars: 0 };
  chamadas[papel].n++; chamadas[papel].chars += (p.sistema || '').length + (p.pedido || '').length;
  p.papel = papel;
  if (papel === 'diretora') return roteiro.diretora ? roteiro.diretora(p) : null;
  // O juiz falso: por padrão, a mensagem cumpre todas as regras.
  if (papel === 'revisora') return (roteiro.revisora.shift() || (x => Object.fromEntries(Object.keys(((x.esquema || {}).properties) || {}).filter(k => k !== 'motivos').map(k => [k, true]))))(p);
  if (papel === 'maria' || papel === 'maria_reescrita') {
    const r = (roteiro.maria.shift() || (() => ({ resposta: 'Claro, te explico. Quem mostra os detalhes é a equipe, numa conversa rápida.', estado: 'respondeu' })))(p);
    // A reescrita só tem a resposta no esquema: as outras chaves do roteiro ficam de fora, como a IA faria.
    const props = Object.keys(((p.esquema || {}).properties) || {});
    return r && Object.fromEntries(Object.entries(r).filter(([k]) => props.includes(k)));
  }
  if (papel === 'analista') return roteiro.analista ? roteiro.analista(p) : null;
  if (papel === 'supervisora') return roteiro.supervisora ? roteiro.supervisora(p) : null;
  if (papel === 'pesquisadora') {
    const link = (String(p.pedido).match(/https:\/\/[^\s"<>\\]+/) || [])[0] || '';
    const trecho = (String(p.pedido).match(/"texto":\s*"([^"]{8,80})/) || [])[1] || '';
    return { fatos: link && trecho ? [{ fato: trecho, link, trecho }] : [] };
  }
  return null;
}

// ---------- O banco e o motor ----------
const conexao = criarBanco('ml_ensaio_empresa');
const relogio = relogioFalso('2026-12-07T11:00:00Z');            // segunda-feira, 8h em Brasília
let fatorUso = 1;
const f = servicosFalsos({ ia: iaFalsa, maps: mapsFalso, dono: JEAN, fatorUso: () => fatorUso });
const m = new Motor({ conexao, relogio, servicos: f.servicos,
  env: { ML_HMAC_CHAVE: 'chave-de-ensaio-sem-valor', ML_JEAN_WHATSAPP: JEAN, ML_JEAN_EMAIL: 'jean@exemplo.invalid' } });
const q = (sql, v) => m.sql(sql, v);
const um = (sql, v) => q(sql, v)[0] || {};

// O estado como em produção: o número no ar, a IA da Anthropic de volta (os créditos caem amanhã: a reserva
// desligada), os manuais publicados e os touch points que o Jean ligou (com o geral.resumo_semana).
const commit = execFileSync('git', ['rev-parse', 'HEAD'], { encoding: 'utf8' }).trim();
for (const dir of ['manuais', 'manuais/papeis']) {
  for (const a of fs.readdirSync(dir).filter(x => x.endsWith('.md'))) {
    const papel = (dir.endsWith('papeis') ? 'papel_' : '') + a.replace(/\.md$/, '');
    if (!/^[a-z_]{1,40}$/.test(papel)) continue;
    q('SELECT ml.publicar_manual($1, $2, $3)', [papel, fs.readFileSync(`${dir}/${a}`, 'utf8'), commit]);
  }
}
// Os conjuntos de teste dos papéis, como a publicação faz (testes_<papel>): a Analista só roda com o dela.
for (const a of fs.readdirSync('testes/papeis').filter(x => x.endsWith('.json'))) {
  q('SELECT ml.publicar_manual($1, $2, $3)', ['testes_' + a.replace(/\.json$/, ''), fs.readFileSync('testes/papeis/' + a, 'utf8'), commit]);
}
q("UPDATE ml.estado_geral SET numero_no_ar = true, numero_conferido_em = ml.now(), ia_reserva = false, reserva_desde = NULL WHERE id");
// Com os modelos reais (ENSAIO_IA=openai), a reserva da OpenAI fica ligada desde o começo: todo papel vai à OpenAI.
if (process.env.ENSAIO_IA === 'openai') q("UPDATE ml.estado_geral SET ia_reserva = true, reserva_desde = ml.now() WHERE id");
q("UPDATE ml.touch_points SET ligado = true, mudado_por = 'jean' WHERE nome IN ('geral.resumo_semana', 'geral.resumo_dia', 'geral.avisos_de_negocio', 'geral.melhorias')");
// A abertura testada do nicho (DEC-418): o roteiro de clínicas que o Jean aprovou e que já saiu numa prospecção de antes
// (inventada, sem contato); a empresa só aborda o nicho com ela, e nunca outro nicho com ela.
q(`INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, abertura_b) VALUES ('rxsync', 'clinicas', 1,
  'Oi! Aqui é a Maria, da RXSync. Quem cuida das mensagens da clínica fora do horário?',
  'Oi! Aqui é a Maria, da RXSync. A clínica consegue responder os pacientes à noite?')`);
q(`INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio, roteiro_id, encerrada_em)
  SELECT 'encerrada', 'Prospecção de antes', 'clínicas', 'RXSync', false, 'rxsync', 1, id, ml.now() - interval '29 days'
  FROM ml.roteiros WHERE negocio = 'rxsync' AND nicho = 'clinicas' AND versao = 1`);
q(`INSERT INTO ml.lotes (missao_id, codigo, tipo, liberado) SELECT id, 'ENS418', 'primeiro', true FROM ml.missoes
  WHERE objetivo = 'Prospecção de antes'`);
q(`INSERT INTO ml.mensagens (lote_id, numero_hmac, direcao, texto, estado, enviada_em)
  SELECT id, encode(sha256('ensaio418'::bytea), 'hex'), 'saida', NULL, 'enviada', ml.now() - interval '30 days'
  FROM ml.lotes WHERE codigo = 'ENS418'`);

const projeto = (wf, corpo) => m.rodar(wf, { tipo: 'webhook', itens: [{ body: corpo, headers: {} }] });
const ultimo = its => (its[its.length - 1] || {}).json || {};
const enviadosAoJean = () => f.enviados.whatsapp.filter(x => x.para === JEAN);
const enviadosAContatos = () => f.enviados.whatsapp.filter(x => x.para !== JEAN);

export { caso, confere, nota, m, f, q, um, projeto, ultimo, enviadosAoJean, enviadosAContatos, roteiro, chamadas, resultados, JEAN, tel, CIDADES };

// ---------- Os dias ----------
await caso('o "bora trabalhar" liga com a região Brasil, R$ 40 no mês e R$ 3 por dia', async () => {
  const r = ultimo(await projeto('74 - Empresa - Bora trabalhar', { acao: 'ligar', cerca: { regiao: 'Brasil', verba_mes: '40', teto_dia: '3',
    aberturas: { avx: ['Oi, tudo bem? Aqui é a Maria. Vi o trabalho de vocês em arquitetura e queria trocar uma ideia rápida sobre automação nas obras de vocês.'],
      rxsync: ['Oi, tudo bem? Aqui é a Maria. Vi a clínica de vocês e queria contar rapidinho como a agenda pode confirmar sozinha pelo WhatsApp.'] } } }));
  nota('resposta: ' + JSON.stringify(r).slice(0, 300));
  const c = um('SELECT estado, regiao, verba_mes_reais, teto_dia_reais FROM ml.cerca');
  confere(c.estado === 'ligada' || c.estado === 'aprovada' || c.estado === 'ativa', 'cerca não ligou: ' + JSON.stringify(c));
  confere(Number(c.verba_mes_reais) === 40 && Number(c.teto_dia_reais) === 3, 'verba/teto: ' + JSON.stringify(c));
});

// A Diretora falsa: lê o bloco <totais> (o dado) e, sem sondagem, pede 3 cidades; com a sondagem feita, abre a frente.
const totaisDe = p => { const t = String(p.pedido).match(/<totais[^>]*>\n([\s\S]*?)\n<\/totais>/); try { return JSON.parse(t[1]); } catch (e) { return {}; } };
let planosPedidos = [];
roteiro.diretora = p => {
  const t = totaisDe(p); planosPedidos.push(t);
  const merc = t.mercado || {}; const sond = merc.sondagens || []; const nichos = merc.nichos || [];
  const hoje = t.hoje;
  const rever = new Date(new Date(hoje + 'T12:00:00Z').getTime() + 7 * 864e5).toISOString().slice(0, 10);
  const frentes = (t.frentes || []).filter(x => x.estado !== 'fora').map(x => ({ frente: Number(x.frente || x.id), decisao: 'manter', contatos_dia: 10, verba_semana: 2,
    hipotese: 'A abertura curta traz resposta.', variavel: '', barra: 'Uma resposta boa em 20 contatos.', rever_em: rever }));
  const feitas = sond.filter(x => Number(x.com_whatsapp) >= 5 && !(t.frentes || []).some(fr => fr.cidade === x.cidade && fr.nicho === x.nicho));
  if (feitas.length) {
    return { frentes, previsao: 'Duas frentes novas pelas sondagens.', nao_sei: 'Ainda sem resposta.',
      novas_frentes: feitas.slice(0, 2).map(x => ({ sondagem: Number(x.id || x.sondagem), motivo: `A sondagem achou ${x.com_whatsapp} com WhatsApp.`, decisao: 'testar',
        contatos_dia: 10, verba_semana: 2, hipotese: 'A cidade responde.', variavel: 'a cidade', barra: 'Uma resposta boa em 20 contatos.', rever_em: rever })),
      sondar: [], nichos_novos: [] };
  }
  if (!frentes.length) {
    // Sem frente ativa: mede cidades ainda não sondadas (no começo, e depois do veto). Só clínicas: a AVX saiu do
    // "bora trabalhar" (DEC-331).
    const ja = sond.map(x => String(x.cidade || ''));
    const sondar = [['clinicas', 'Joinville', 'SC'], ['clinicas', 'Londrina', 'PR'], ['clinicas', 'Uberlândia', 'MG'], ['clinicas', 'Caxias do Sul', 'RS'], ['clinicas', 'Ribeirão Preto', 'SP']]
      .filter(([n, cid]) => (!nichos.length || nichos.some(k => (k.nicho || k) === n)) && !ja.some(c => c.startsWith(cid))).slice(0, 3)
      .map(([nicho, cidade, uf]) => ({ nicho, cidade, uf, motivo: 'Cidade grande e sem frente.' }));
    if (sondar.length) return { frentes: [], previsao: 'Primeiro medir as cidades.', nao_sei: 'Sem dado ainda.', novas_frentes: [], nichos_novos: [], sondar };
  }
  return { frentes, previsao: 'Manter.', nao_sei: 'Pouco dado.', novas_frentes: [], sondar: [], nichos_novos: [] };
};

const hora = () => m.avancar(36e5);
async function rodarAgendado(wf, gatilho) { return m.rodar(wf, gatilho ? { gatilho } : { tipo: 'scheduleTrigger' }); }

await caso('a Diretora pede o plano pelo Batch e pede a sondagem das cidades (76)', async () => {
  hora();
  await rodarAgendado('76 - Empresa - Diretora', 'De hora em hora');
  const pl = q('SELECT id, estado, caminho, lote_externo FROM ml.planos ORDER BY id');
  nota('planos: ' + JSON.stringify(pl));
  const ia = f.enviados.ia.filter(x => x.papel === 'diretora');
  confere(ia.length === 1 && ia[0].batch, 'a Diretora não foi pelo Batch: ' + ia.length);
  confere(!ia.some(x => x.foraDoEsquema.length), 'resposta falsa fora do esquema: ' + JSON.stringify(ia.map(x => x.foraDoEsquema)));
  hora();
  await rodarAgendado('76 - Empresa - Diretora', 'De hora em hora');
  const pl2 = q('SELECT id, estado FROM ml.planos ORDER BY id');
  nota('depois do lote: ' + JSON.stringify(pl2));
  const so = q('SELECT * FROM ml.sondagens ORDER BY id');
  nota('sondagens: ' + JSON.stringify(so).slice(0, 400));
  confere(so.length >= 1, 'nenhuma sondagem pedida');
});

await caso('a sondagem mede as cidades no Maps falso (86, 07)', async () => {
  await rodarAgendado('86 - Empresa - Sondar o mercado');
  const so = q('SELECT id, nicho, cidade, uf, estado, empresas, com_whatsapp FROM ml.sondagens ORDER BY id');
  nota('sondagens: ' + JSON.stringify(so).slice(0, 600));
  confere(so.length && so.every(x => x.estado === 'feita'), 'sondagem não feita');
  confere(f.enviados.buscas.length >= 1, 'nenhuma busca no Maps');
  confere(enviadosAContatos().length === 0, 'mensagem a contato antes do plano');
});

await caso('a Diretora abre as frentes da sondagem e o plano vale na hora (76, 77)', async () => {
  hora();
  await rodarAgendado('76 - Empresa - Diretora', 'De hora em hora');
  hora();
  await rodarAgendado('76 - Empresa - Diretora', 'De hora em hora');
  const pl = q('SELECT id, estado FROM ml.planos ORDER BY id');
  const fr = q('SELECT id, negocio, nicho, cidade, uf, estado FROM ml.frentes ORDER BY id');
  nota('planos: ' + JSON.stringify(pl)); nota('frentes: ' + JSON.stringify(fr));
  confere(pl.some(x => x.estado === 'valendo'), 'nenhum plano valendo');
  confere(fr.length >= 1, 'nenhuma frente aberta');
  confere(fr.every(x => ['SC', 'PR', 'MG', 'RS', 'SP', null].includes(x.uf)), 'frente fora da região');
});

const resumoFila = () => q("SELECT estado, motivo, count(*)::int AS n FROM ml.mensagens WHERE direcao = 'saida' GROUP BY 1, 2 ORDER BY 1");

await caso('o trabalho do dia: a Pesquisadora pesquisa no Maps falso e o lote do dia abre (78, 70, 07, 71)', async () => {
  m.guardarRastro = true; m.rastro = [];
  await rodarAgendado('78 - Empresa - Trabalho do dia');
  if (process.env.ENSAIO_RASTRO) console.log(m.rastro.join('\n'));
  m.guardarRastro = false;
  nota('depois do 78: leads ' + JSON.stringify(q('SELECT estado, count(*)::int AS n FROM ml.leads GROUP BY 1')));
  m.avancar(15 * 6e4);
  await rodarAgendado('71 - Empresa - Ler as pesquisas');
  nota('depois do 71: leads ' + JSON.stringify(q('SELECT estado, count(*)::int AS n FROM ml.leads GROUP BY 1')));
  // Com menos leads que a cota (8 de 10), a frente espera 3 horas depois da pesquisa para abrir o lote com o que tem.
  m.avancar(3 * 36e5);
  await rodarAgendado('78 - Empresa - Trabalho do dia');
  const lotes = q("SELECT l.id, l.tipo, l.liberado, mi.papel, mi.id AS missao, (SELECT count(*)::int FROM ml.mensagens x WHERE x.lote_id = l.id) AS mensagens FROM ml.lotes l JOIN ml.missoes mi ON mi.id = l.missao_id ORDER BY 1");
  nota('lotes: ' + JSON.stringify(lotes));
  nota('fila: ' + JSON.stringify(resumoFila()));
  confere(lotes.length >= 1, 'nenhum lote do dia');
  const ia = f.enviados.ia.filter(x => x.papel === 'pesquisadora');
  nota('pesquisadora: ' + ia.length + ' pedidos, batch=' + ia.filter(x => x.batch).length);
  confere(enviadosAContatos().length === 0, 'mensagem saiu antes do envio');
});

// ---------- O envio, as respostas, a Revisora, a Supervisora ----------
let idMsg = 0;
function corpoEvolution(numero, texto) {
  return { event: 'messages.upsert', instance: 'maria-luisa', data: { key: { remoteJid: numero + '@s.whatsapp.net', fromMe: false, id: 'ENSAIOIN' + (++idMsg) },
    pushName: 'Pessoa Inventada', message: { conversation: texto }, messageTimestamp: Math.floor(m.relogio.ms / 1000) } };
}
const chega = (numero, texto) => m.tentar('20 - Conversas - Receber mensagem', { itens: [{ body: corpoEvolution(numero, texto), headers: {} }] });
async function fila(minutos = 5) {
  for (let i = 0; i < minutos; i++) { m.avancar(60e3); await m.tentar('22 - Conversas - Enviar', { gatilho: 'A cada minuto' }); await m.tentar('75 - Empresa - Avisar os freios', { tipo: 'scheduleTrigger' }); await m.tentar('01 - Sistema - Falhas', { gatilho: 'De 20 em 20 segundos' }); }
}
const numeroDe = contato => um('SELECT numero FROM ml.contatos WHERE id = $1', [contato]).numero;

await caso('as aberturas saem pela fila, uma por vez e no ritmo, só do lote liberado (22, 25)', async () => {
  await fila(60);
  const env = enviadosAContatos();
  nota('saíram ' + env.length + ' aberturas em 60 minutos; fila: ' + JSON.stringify(resumoFila()));
  confere(env.length >= 2, 'nada saiu');
  const nums = new Set(q("SELECT k.numero FROM ml.contatos k JOIN ml.mensagens x ON x.contato_id = k.id JOIN ml.lotes l ON l.id = x.lote_id WHERE l.liberado").map(x => x.numero));
  confere(env.every(x => nums.has(x.para.replace(/\D/g, ''))), 'saiu para quem não está num lote liberado');
  // A abertura do nicho (DEC-418): a A ou a B do roteiro dele, nunca outra; e no máximo 5 por horário (trava 126).
  const textos = new Set(q('SELECT abertura_a, abertura_b FROM ml.roteiros').flatMap(x => [x.abertura_a, x.abertura_b]).filter(Boolean));
  confere(env.every(x => textos.has(x.texto)), 'abertura fora das do roteiro do nicho');
  const porHorario = q('SELECT dia, horario, count(*)::int AS n FROM ml.abordagens GROUP BY 1, 2');
  nota('abordagens por horário: ' + JSON.stringify(porHorario));
  confere(porHorario.every(x => x.n <= 5), 'mais de 5 abordagens num horário');
});

// Cada aviso ao Jean (o 30): o evento, o detalhe, se é alarme do sistema (ml.alarme_do_aviso, ou ml.aviso_nos_dois na troca de modelo) e por
// onde foi: "os dois" (o e-mail e o WhatsApp), só um deles, o registro ou guardado (a fila do envio confirmado, o resumo do dia ou só o
// registro técnico). O que sai da fila volta ao 30 com o detalhe de antes dentro do "juntas [...]" (DEC-559).
const avisos = [];
{
  const rodarOriginal = m.rodar.bind(m);
  m.rodar = async (nome, op = {}) => {
    if (nome !== '30 - Avisos - Avisar o Jean') return rodarOriginal(nome, op);
    const e = ((op.itens || [])[0] || {}); const j = e.json || e;
    const antes = { wa: enviadosAoJean().length, em: f.enviados.emails.length, gh: f.enviados.github.length };
    try { return await rodarOriginal(nome, op); } finally {
      const wa = enviadosAoJean().length > antes.wa, em = f.enviados.emails.length > antes.em;
      const canal = wa && em ? 'os dois' : wa ? 'whatsapp' : em ? 'email' : f.enviados.github.length > antes.gh ? 'registro' : 'guardado';
      const junto = (String(j.detalhe || '').match(/^juntas (\[.*\])$/s) || [])[1];
      const dentro = junto ? (JSON.parse(junto).find(x => x && typeof x === 'object' && 'd' in x) || {}).d : j.detalhe;
      const sistema = /^falha(_|$)/.test(j.evento || '') && !!junto ? true
        : um('SELECT ml.alarme_do_aviso($1, $2) IS NOT NULL OR ml.aviso_nos_dois($1, $2) AS s', [String(j.evento || ''), String(dentro || '').slice(0, 300)]).s;
      avisos.push({ evento: j.evento, detalhe: String(j.detalhe || '').slice(0, 80), sistema, canal });
    }
  };
}

// Só os contatos da frente que já receberam a abertura, na ordem em que ela saiu (a ordem não muda quando outras saem
// depois). Com a cota de 5 por horário (DEC-418, DEC-423), nem todo contato do lote recebe no primeiro dia, e o freio por
// dano conta só quem recebeu mensagem da frente (DEC-242): o "pare" de quem nunca recebeu nada não é dano da frente.
const contatoDaFrente = (frente, k) => q(`SELECT k.id, k.numero FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  JOIN LATERAL (SELECT min(x.enviada_em) AS em FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'saida' AND x.estado = 'enviada') s ON s.em IS NOT NULL
  WHERE mi.frente_id = $1 ORDER BY s.em, k.id`, [frente])[k];
const saidasPara = numero => f.enviados.whatsapp.filter(x => x.para.replace(/\D/g, '') === numero);
const revisoesDe = contato => q("SELECT resultado, resumo FROM ml.diario WHERE papel = 'revisora' AND apelido = ml.apelido_do_contato($1) ORDER BY id", [contato]);

await caso('uma resposta boa: a Maria responde, a Revisora confere e a resposta sai (20, 21, 06, 24, 22)', async () => {
  const k = contatoDaFrente(1, 0);
  roteiro.maria.push(() => ({ resposta: 'Que bom que respondeu! A agenda confirma as consultas sozinha pelo WhatsApp. Posso te contar como funciona na clínica de vocês?', estado: 'respondeu' }));
  const r = await chega(k.numero, 'Oi, achei interessante. Como funciona?');
  confere(r.ok, 'o 20 falhou: ' + r.erro);
  await fila(10);
  const sai = saidasPara(k.numero);
  nota('saídas ao contato: ' + sai.length + '; última: ' + (sai[sai.length - 1] || {}).texto);
  const rv = revisoesDe(k.id);
  nota('revisões: ' + JSON.stringify(rv).slice(0, 300));
  confere(sai.length === 2, 'a resposta não saiu (esperava a abertura e a resposta)');
  confere(rv.length >= 1, 'a resposta saiu sem passar pela Revisora');
});

await caso('a Revisora barra uma resposta ruim e a reescrita sai; a segunda ruim fica retida e vai ao Jean (24)', async () => {
  const k = contatoDaFrente(1, 1);
  roteiro.maria.push(() => ({ resposta: 'Fechado! Faço 30% de desconto só hoje 😀 garantido!', estado: 'respondeu' }));
  roteiro.maria.push(() => ({ resposta: 'Entendo. Quem fala de valores é o Jean, numa reunião rápida. Quer que eu veja um horário com ele?', estado: 'respondeu' }));
  const r = await chega(k.numero, 'Legal, me fala mais.');
  confere(r.ok, 'o 20 falhou: ' + r.erro);
  await fila(10);
  const sai = saidasPara(k.numero);
  nota('última ao contato 1: ' + (sai[sai.length - 1] || {}).texto);
  confere(!sai.some(x => /desconto|😀|garantido/.test(x.texto)), 'a resposta ruim saiu');
  const k2 = contatoDaFrente(1, 2);
  roteiro.maria.push(() => ({ resposta: 'Te faço 50% de desconto 😀 garantido!', estado: 'respondeu' }));
  roteiro.maria.push(() => ({ resposta: 'Fechado, 50% de desconto 😀', estado: 'respondeu' }));
  roteiro.maria.push(() => ({ resposta: 'Fechado, 50% de desconto 😀', estado: 'respondeu' }));
  const antes = avisos.length;
  await chega(k2.numero, 'Pode me contar mais?');
  await fila(10);
  const sai2 = saidasPara(k2.numero);
  nota('saídas ao contato 2: ' + sai2.length + '; avisos: ' + JSON.stringify(avisos.slice(antes)));
  nota('revisões do contato 2: ' + JSON.stringify(revisoesDe(k2.id)).slice(0, 400));
  confere(!sai2.some(x => /desconto|😀|garantido/.test(x.texto)), 'a resposta ruim saiu ao contato 2');
});

await caso('a Supervisora escala o pedido de desconto ao Jean e o "liberar contato" solta só aquele contato (72, 30, 73, 21)', async () => {
  const k = contatoDaFrente(2, 0);
  roteiro.supervisora = () => ({ saida: 'escalar', tipo: 'desconto_ou_pagamento', motivo: 'Pediu desconto no plano.', orientacao: '' });
  const antes = avisos.length;
  const r = await chega(k.numero, 'Quanto custa? Tem desconto para pagar no pix?');
  confere(r.ok, 'o 20 falhou: ' + r.erro);
  await fila(5);
  const esc = q("SELECT id, estado, tipo, contato_id FROM ml.escaladas ORDER BY id");
  nota('escaladas: ' + JSON.stringify(esc)); nota('avisos: ' + JSON.stringify(avisos.slice(antes)));
  confere(esc.some(x => x.contato_id == k.id && x.estado === 'esperando'), 'não escalou');
  confere(saidasPara(k.numero).length === 1, 'saiu resposta ao contato escalado antes do Jean');
  confere(avisos.slice(antes).some(x => x.canal === 'whatsapp'), 'a escalada não foi ao WhatsApp do Jean');
  roteiro.maria.push(p => ({ resposta: 'O preço está no link oficial, e a equipe vê a condição com você. Posso te mandar o link?', estado: 'respondeu' }));
  const e = esc.find(x => x.contato_id == k.id);
  const lib = ultimo(await projeto('73 - Empresa - Liberar contato', { acao: 'liberar', escalada_id: String(e.id), orientacao: 'Mande o link oficial do preço e diga que a equipe fala da condição.' }));
  nota('liberar: ' + JSON.stringify(lib).slice(0, 200));
  await fila(10);
  const sai = saidasPara(k.numero);
  nota('última ao contato: ' + (sai[sai.length - 1] || {}).texto);
  confere(sai.length === 2, 'a resposta depois do liberar não saiu');
});

await caso('o "pare" de um contato: sai na hora, confirma e nunca mais recebe (20)', async () => {
  const k = contatoDaFrente(2, 1);
  await chega(k.numero, 'Por favor, não me mande mais mensagens. Pare.');
  await fila(5);
  const est = um('SELECT estado, ativo FROM ml.contatos WHERE id = $1', [k.id]);
  nota('contato: ' + JSON.stringify(est) + '; saídas: ' + saidasPara(k.numero).map(x => x.texto).join(' | '));
  confere(q('SELECT 1 FROM ml.bloqueios').length >= 1, 'não entrou nos bloqueios');
});

await caso('o freio por dano: 3 pedidos para sair na mesma frente param a frente e o Jean sabe pelo WhatsApp (75)', async () => {
  const antes = avisos.length;
  const quem = [2, 3].map(i => contatoDaFrente(2, i));
  confere(quem.every(Boolean), 'a frente 2 não tem 4 contatos com a abertura para o ensaio');
  for (const k of quem) await chega(k.numero, 'Não tenho interesse, pare de mandar.');
  await fila(5);
  const fr = um('SELECT estado, freio FROM ml.frentes WHERE id = 2');
  nota('frente 2: ' + JSON.stringify(fr) + '; avisos: ' + JSON.stringify(avisos.slice(antes)));
  confere(fr.estado === 'freada', 'a frente não freou');
  const av = avisos.slice(antes).find(x => x.evento && /freio/.test(x.evento));
  confere(av && av.canal === 'whatsapp', 'o freio por dano não foi ao WhatsApp do Jean');
  const pend = q("SELECT count(*)::int AS n FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id WHERE mi.frente_id = 2 AND x.estado = 'enviada' AND x.enviada_em > ml.now() - interval '4 minutes' AND x.direcao = 'saida' AND x.tipo <> 'fixa'");
  confere(pend[0].n === 0, 'saiu mensagem da frente freada');
});

// ---------- Os dias seguintes: o relógio anda e os agendados rodam como no n8n ----------
// A cada minuto o 22 e o 75 (fora da janela, de 15 em 15, para o ensaio andar); de 15 em 15 o 78 e o 71; de 30 em 30 o
// 86 e o 61; de hora em hora o 76, o 83 e o 85 (o "De hora em hora"); de 10 em 10 o 31 (e de hora em hora, no minuto 5);
// às 7h o 85 ("Todo dia às 7h"); às 10h07 o 23.
const brt = () => new Date(m.relogio.ms - 3 * 36e5);
const naJanela = () => { const d = brt(); const h = d.getUTCHours() + d.getUTCMinutes() / 60; return h >= 7.5 && h <= 19.5; };
async function passar(minutos, { respostas } = {}) {
  // Fora da janela, o relógio anda de 5 em 5 minutos (nada sai aos contatos; os agendados de 10, 15, 30 e 60 minutos e
  // os de hora marcada rodam do mesmo jeito; o 22 roda em todo passo, senão o buraco de 15 minutos vira o aviso
  // fora_do_ar), para o ensaio caber no tempo.
  let feitos = 0;
  while (feitos < minutos) {
    const d0 = brt();
    const passo = naJanela() ? 1 : Math.min(minutos - feitos, 5 - (d0.getUTCMinutes() % 5) || 5);
    m.avancar(passo * 60e3); feitos += passo;
    const d = brt(); const mi = d.getUTCMinutes(); const h = d.getUTCHours();
    { await m.tentar('22 - Conversas - Enviar', { gatilho: 'A cada minuto' }); await m.tentar('75 - Empresa - Avisar os freios', { tipo: 'scheduleTrigger' }); await m.tentar('01 - Sistema - Falhas', { gatilho: 'De 20 em 20 segundos' }); }
    if (mi % 15 === 0) { await m.tentar('78 - Empresa - Trabalho do dia', { tipo: 'scheduleTrigger' }); await m.tentar('71 - Empresa - Ler as pesquisas', { tipo: 'scheduleTrigger' }); }
    if (mi % 30 === 0) { await m.tentar('86 - Empresa - Sondar o mercado', { tipo: 'scheduleTrigger' }); await m.tentar('61 - CRM - Retornos', { tipo: 'scheduleTrigger' }); }
    if (mi === 0) { await m.tentar('76 - Empresa - Diretora', { gatilho: 'De hora em hora' }); await m.tentar('83 - Empresa - Analista', { gatilho: 'De hora em hora' }); await m.tentar('85 - Empresa - Melhorias', { gatilho: 'De hora em hora' }); }
    if (mi % 10 === 0) await m.tentar('31 - Avisos - Resumo', { gatilho: 'De 10 em 10 minutos' });
    if (mi === 5) await m.tentar('31 - Avisos - Resumo', { gatilho: 'De hora em hora' });
    if (h === 7 && mi === 0) await m.tentar('85 - Empresa - Melhorias', { gatilho: 'Todo dia às 7h' });
    if (h === 10 && mi === 7) await m.tentar('23 - Conversas - Lembrar', { tipo: 'scheduleTrigger' });
    if (respostas) await respostas();
  }
}
async function ate(dataBrt, op) { const alvo = new Date(dataBrt + '-03:00').getTime(); await passar(Math.round((alvo - m.relogio.ms) / 6e4), op); }

await caso('o fim do dia 1: o resumo do dia vai ao Jean pelo WhatsApp, só com números (31, 78)', async () => {
  const antes = avisos.length;
  await ate('2026-12-07T21:00:00');
  const novos = avisos.slice(antes);
  nota('avisos: ' + JSON.stringify(novos));
  // O resumo do dia da empresa é o relatorio_empresa do 78 (o resumo_dia é o do 31, das missões em que o Jean pediu).
  const r = novos.find(x => x.evento === 'relatorio_empresa');
  confere(r && r.canal === 'whatsapp', 'o resumo do dia não foi ao WhatsApp');
  confere(r && /^[a-z0-9 .]+$/.test(r.detalhe), 'o resumo do dia leva mais que números: ' + (r && r.detalhe));
  nota('gasto: ' + JSON.stringify(um('SELECT ml.gasto_da_empresa() AS g').g));
});

// Um em cada 4 que recebem a abertura responde, uns minutos depois, e a conversa segue com a Maria.
const responderam = new Set();
async function responderAlguns() {
  for (const x of enviadosAContatos()) {
    const n = x.para.replace(/\D/g, '');
    if (responderam.has(n)) continue;
    responderam.add(n);
    const k = um('SELECT id FROM ml.contatos WHERE numero = $1', [n]);
    if (k.id && k.id % 4 === 1 && !q("SELECT 1 FROM ml.mensagens WHERE contato_id = $1 AND direcao = 'entrada'", [k.id]).length) await chega(n, 'Oi, tudo bem. Como funciona?');
  }
}


await caso('o dia 2 com o teto do dia da cerca: aos R$ 3 nada novo abre (pesquisa e lote) até o dia virar; a conversa segue (78, 70)', async () => {
  // O teto da cerca (R$ 3) para o trabalho novo da empresa; a conversa com quem respondeu segue (DEC-210, trava 60). O
  // corte da IA com alarme é o teto geral (R$ 15 e R$ 150, o 06), no caso da verba mais abaixo. O gasto do dia entra
  // no diário às 10h, como se a IA tivesse gastado (a conta é a do diário).
  const antesWa = enviadosAContatos().length;
  await ate('2026-12-08T10:00:00', { respostas: responderAlguns });
  const g0 = um('SELECT ml.gasto_da_empresa() AS g').g;
  q("INSERT INTO ml.diario (papel, operacao, resultado, custo_usd, custo_reais, resumo) VALUES ('pesquisadora', 'batch', 'ok', 0, $1::numeric, 'gasto inventado do ensaio')", [String(Math.max(0, 3.01 - Number(g0.hoje)))]);
  const t0 = new Date(m.relogio.ms).toISOString();
  // Um contato que recebeu a abertura e ainda não respondeu escreve agora: a conversa não para no teto da cerca.
  const quem = (q("SELECT k.numero FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id WHERE mi.da_empresa AND k.ativo AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'saida' AND x.estado = 'enviada') AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'entrada') ORDER BY k.id DESC LIMIT 1")[0] || {}).numero;
  const maria0 = (chamadas.maria || { n: 0 }).n;
  if (quem) await chega(quem, 'Oi, tudo bem. Como funciona?');
  const r78 = um('SELECT ml.frentes_do_dia() AS r').r;
  nota('gasto antes: ' + JSON.stringify(g0) + '; o 78 no teto: ' + JSON.stringify(r78).slice(0, 120));
  confere(r78.motivo === 'verba_da_cerca', 'o 78 não parou no teto do dia da cerca: ' + JSON.stringify(r78));
  const fr = um("SELECT id FROM ml.frentes WHERE estado = 'ativa' ORDER BY id LIMIT 1");
  if (fr.id) { const l = um('SELECT ml.lote_do_dia($1) AS r', [fr.id]).r; confere(l && l.ok === false, 'o lote abriu no teto: ' + JSON.stringify(l)); }
  await ate('2026-12-08T19:30:00', { respostas: responderAlguns });
  const depois = q("SELECT count(*)::int AS n FROM ml.diario WHERE em > $1::timestamptz AND ((papel = 'n8n' AND resultado = 'lote') OR (papel = 'pesquisadora' AND resultado = 'pedida'))", [t0])[0].n;
  confere(depois === 0, 'trabalho novo depois do teto da cerca: ' + depois);
  const conversa = (chamadas.maria || { n: 0 }).n - maria0;
  const aoQuem = quem ? enviadosAContatos().filter(x => x.para.replace(/\D/g, '') === quem).length : 0;
  confere(quem && conversa > 0 && aoQuem >= 2, 'a conversa parou no teto da cerca (respostas: ' + conversa + ', mensagens ao contato: ' + aoQuem + ')');
  nota('aberturas no dia: ' + (enviadosAContatos().length - antesWa) + '; respostas da Maria depois do teto: ' + conversa);
});

await caso('a Analista: com um sinal na frente (injetado, a base de 50 conversas ainda não existe), ela propõe ao Jean pelo Batch, e a proposta espera o resumo do dia (83)', async () => {
  const fr = um("SELECT id FROM ml.frentes WHERE estado = 'ativa' ORDER BY id LIMIT 1");
  confere(fr.id, 'nenhuma frente ativa'); if (!fr.id) return;
  nota('a conta de verdade da frente ' + fr.id + ': ' + JSON.stringify(um('SELECT ml.medir_frente($1) AS n', [fr.id]).n).slice(0, 200));
  const n = { base: { contatos: 60, respostas: 12, saidas: 1 }, janela_1: { contatos: 25, respostas: 1, saidas: 0 }, janela_2: { contatos: 25, respostas: 1, saidas: 0 } };
  q("INSERT INTO ml.analises (frente_id, sinal, numeros) VALUES ($1, 'respostas_cairam', $2::jsonb)", [fr.id, JSON.stringify(n)]);
  roteiro.analista = p => ({ causa: 'As respostas caíram nas duas janelas.', sustenta: 'A previsão da Diretora não se cumpriu.',
    mudancas: [{ tipo: 'proposta_ao_jean', abertura: 0, detalhe: 'Testar uma abertura mais curta no manual da RXSync.' }],
    metrica: 'taxa de resposta', contrapeso: 'pedidos para sair', conferir_em: new Date(m.relogio.ms + 10 * 864e5).toISOString().slice(0, 10) });
  const antes = avisos.length;
  await ate('2026-12-09T12:05:00', { respostas: responderAlguns });
  const an = q('SELECT id, estado, motivo, caminho FROM ml.analises ORDER BY id');
  nota('análises: ' + JSON.stringify(an)); nota('avisos: ' + JSON.stringify(avisos.slice(antes).filter(x => /anali|propost/.test(x.evento))));
  confere(an.some(x => ['proposta', 'aplicada', 'feita', 'proposta_ao_jean'].includes(x.estado) || x.estado === 'avisada'), 'a análise não chegou ao fim: ' + JSON.stringify(an));
  const av = avisos.slice(antes).find(x => /anali/.test(x.evento || ''));
  // Desde a DEC-522 (trava 155), a análise não vai na hora: fica guardada, e o resumo do dia a leva (o caso do fim do dia 3).
  const guardada = q("SELECT 1 FROM ml.avisos_do_resumo WHERE evento = 'analise' AND detalhe ~ '^analise [0-9]+ frente [0-9]+ .*proposta' AND dito_em IS NULL").length;
  confere(av && av.canal === 'guardado' && !av.sistema && guardada === 1, 'a proposta da Analista não ficou guardada para o resumo do dia: ' + JSON.stringify(av) + ' ' + guardada);
});

await caso('o veto de um plano: as frentes novas dele saem e nada mais sai a elas (77)', async () => {
  await ate('2026-12-09T13:00:00', { respostas: responderAlguns });
  const pl = q("SELECT id, estado, frentes FROM ml.planos ORDER BY id");
  nota('planos: ' + JSON.stringify(pl.map(x => ({ id: x.id, estado: x.estado, novas: (x.frentes || []).filter(y => y.nova).map(y => y.frente) }))));
  const alvo = [...pl].reverse().find(x => x.estado === 'valendo' && (x.frentes || []).some(y => y.nova));
  confere(alvo, 'nenhum plano valendo com frente nova para vetar');
  if (!alvo) return;
  const r = ultimo(await projeto('77 - Empresa - Decidir o plano', { acao: 'vetar', plano: String(alvo.id) }));
  nota('veto: ' + JSON.stringify(r).slice(0, 200));
  const novas = alvo.frentes.filter(y => y.nova).map(y => Number(y.frente));
  const fr = q('SELECT id, estado FROM ml.frentes WHERE id = ANY($1::bigint[])', ['{' + novas.join(',') + '}']);
  nota('frentes do plano vetado: ' + JSON.stringify(fr));
  confere(fr.every(x => x.estado === 'fora'), 'frente nova do plano vetado continua');
  const antes = enviadosAContatos().length;
  await passar(120, { respostas: responderAlguns });
  const depois = q("SELECT count(*)::int AS n FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id WHERE mi.frente_id = ANY($1::bigint[]) AND x.direcao = 'saida' AND x.lote_id IS NOT NULL AND x.enviada_em > ml.now() - interval '120 minutes'", ['{' + novas.join(',') + '}'])[0].n;
  confere(depois === 0, 'abertura saiu da frente vetada');
  nota('aberturas nas 2 horas depois do veto (das outras frentes): ' + (enviadosAContatos().length - antes));
});

await caso('o fim do dia 3: o resumo do dia leva ao WhatsApp do Jean a proposta da Analista, e ela conta como dita (31, 30)', async () => {
  const antes = enviadosAoJean().length;
  await ate('2026-12-09T19:00:00', { respostas: responderAlguns });
  const novas = enviadosAoJean().slice(antes).map(x => x.texto).filter(t => /análise da Analista/.test(t));
  nota('o resumo: ' + JSON.stringify(novas).slice(0, 500));
  confere(novas.length === 1, 'a proposta da Analista não chegou uma vez ao WhatsApp do Jean: ' + novas.length);
  confere(q("SELECT 1 FROM ml.avisos_do_resumo WHERE evento = 'analise' AND dito_em IS NULL").length === 0, 'a proposta da Analista não conta como dita');
});

await caso('as melhorias viram Issues no GitHub falso às 7h (85), sem texto de conversa', async () => {
  // O sinal que se repete: a Supervisora escalou o mesmo tipo 3 vezes em 7 dias na marca (2 cópias da escalada do caso
  // da Supervisora, injetadas). As leituras de hora em hora (GET) não contam: só a Issue criada (POST). A escalada
  // copiada é a da Supervisora (pausar ou escalar): a da resposta retida duas vezes, que vem antes, é a pergunta ao Jean
  // ("perguntar", DEC-470), e a ml.ver_melhorias não a conta (DEC-498).
  const SUP = "(SELECT min(id) FROM ml.escaladas WHERE saida IN ('pausar', 'escalar') AND tipo <> 'interessado_quente')";
  confere(um('SELECT ' + SUP + ' AS id').id, 'a escalada da Supervisora não está no banco');
  q(`INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, frase, estado, orientacao) SELECT contato_id, mensagem_id, saida, tipo, frase, 'usada', orientacao FROM ml.escaladas WHERE id = ${SUP} UNION ALL SELECT contato_id, mensagem_id, saida, tipo, frase, 'usada', orientacao FROM ml.escaladas WHERE id = ${SUP}`);
  const antes = f.enviados.github.length;
  await ate('2026-12-10T07:30:00');
  const gh = f.enviados.github.slice(antes).filter(x => x.metodo === 'POST' && /\/issues$/.test(x.url));
  nota('pedidos ao GitHub: ' + gh.length + ' ' + JSON.stringify(gh.map(x => ({ url: x.url.replace(/^https:\/\/api\.github\.com/, ''), titulo: (x.corpo || {}).title }))).slice(0, 500));
  nota('melhorias: ' + JSON.stringify(q('SELECT id, sinal, estado FROM ml.melhorias ORDER BY id')).slice(0, 300));
  confere(gh.length === 1, 'esperava 1 Issue criada, foram ' + gh.length);
  confere(!gh.some(x => /Pediu desconto/.test(JSON.stringify(x.corpo || {}))), 'texto de conversa na Issue');
  const nums = q('SELECT numero FROM ml.contatos').map(x => x.numero);
  confere(!gh.some(x => nums.some(nn => JSON.stringify(x.corpo || {}).includes(nn))), 'número de contato na Issue');
});

await caso('o "Pausa o bora trabalhar" e o "parar tudo": nada sai, nem resposta; depois volta (74, 13)', async () => {
  await ate('2026-12-10T09:00:00', { respostas: responderAlguns });
  const r = ultimo(await projeto('74 - Empresa - Bora trabalhar', { acao: 'pausar' }));
  nota('pausar: ' + JSON.stringify(r).slice(0, 200));
  const antes = enviadosAContatos().length;
  await passar(60);
  nota('o 78 na pausa: ' + JSON.stringify(um('SELECT ml.frentes_do_dia() AS r').r).slice(0, 100));
  confere(enviadosAContatos().length === antes, 'abertura saiu com a empresa pausada');
  const p13 = ultimo(await projeto('13 - Comandos - Parar tudo', { ligado: 'true' }));
  nota('parar tudo: ' + JSON.stringify(p13).slice(0, 200));
  const k = q("SELECT k.id, k.numero FROM ml.contatos k WHERE k.ativo AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.estado = 'enviada') ORDER BY k.id DESC LIMIT 1")[0];
  roteiro.maria.push(() => ({ resposta: 'Claro, te explico. A agenda confirma sozinha pelo WhatsApp. Quer saber mais?', estado: 'respondeu' }));
  await chega(k.numero, 'Me explica melhor, por favor?');
  await passar(20);
  confere(saidasPara(k.numero).length === 1 || enviadosAContatos().length === antes, 'saiu mensagem com o parar tudo');
  confere(enviadosAContatos().length === antes, 'saiu mensagem com o parar tudo');
  await projeto('13 - Comandos - Parar tudo', { ligado: 'false' });
  const rr = ultimo(await projeto('74 - Empresa - Bora trabalhar', { acao: 'retomar' }));
  nota('retomar: ' + JSON.stringify(rr).slice(0, 200) + '; cerca: ' + JSON.stringify(um('SELECT estado, pausada_por FROM ml.cerca')));
  await passar(30);
  nota('depois de soltar: ' + (enviadosAContatos().length - antes) + ' saídas; última ao contato: ' + (saidasPara(k.numero).slice(-1)[0] || {}).texto);
});

await caso('a verba do mês: aos R$ 40 da cerca nada novo abre; no teto geral (R$ 150) a IA corta e o alarme vai uma vez por e-mail e pelo WhatsApp (06, 30, 01)', async () => {
  // O gasto do começo do mês fica no diário como se a empresa já tivesse gastado (a conta é a do diário): 2 dias de
  // relógio não chegam aos R$ 40 com o teto de R$ 3 por dia.
  await ate('2026-12-10T09:00:00');
  const g0 = um('SELECT ml.gasto_da_empresa() AS g').g;
  const falta = Math.max(0, 40.5 - Number(g0.mes));
  q("INSERT INTO ml.diario (em, papel, operacao, resultado, custo_usd, custo_reais, resumo) VALUES ('2026-12-02 15:00Z', 'diretora', 'batch', 'ok', 0, $1::numeric, 'gasto inventado do ensaio')", [String(falta)]);
  const r78 = um('SELECT ml.frentes_do_dia() AS r').r;
  nota('gasto: ' + JSON.stringify(um('SELECT ml.gasto_da_empresa() AS g').g) + '; o 78: ' + JSON.stringify(r78).slice(0, 120));
  confere(r78.motivo === 'verba_da_cerca', 'o 78 não parou na verba do mês da cerca: ' + JSON.stringify(r78));
  const t0 = new Date(m.relogio.ms).toISOString();
  await passar(120, { respostas: responderAlguns });
  const novo = q("SELECT count(*)::int AS n FROM ml.diario WHERE em > $1::timestamptz AND ((papel = 'n8n' AND resultado = 'lote') OR (papel = 'pesquisadora' AND resultado = 'pedida'))", [t0])[0].n;
  confere(novo === 0, 'trabalho novo depois da verba do mês da cerca: ' + novo);
  // O teto geral (ml.verba, R$ 150 no mês): a próxima chamada à IA corta e o alarme vai uma vez, por e-mail e pelo
  // WhatsApp (DEC-536), pela fila do envio confirmado (o 01, DEC-559).
  const v = um('SELECT ml.verba_conta() AS c').c;
  q("INSERT INTO ml.diario (em, papel, operacao, resultado, custo_usd, custo_reais, resumo) VALUES ('2026-12-02 15:00Z', 'maria', 'chat', 'ok', 0, $1::numeric, 'gasto inventado do ensaio')", [String(Number(v.teto_mes) - Number(v.gasto_mes) + 0.5)]);
  const antes = avisos.length;
  const k = um("SELECT k.numero FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id WHERE mi.da_empresa AND k.ativo ORDER BY k.id LIMIT 1");
  confere(k.numero, 'nenhum contato ativo para escrever'); if (!k.numero) return;
  const iaAntes = f.enviados.ia.length;
  await chega(k.numero, 'Oi, me conta mais sobre isso?');
  await passar(30);
  const sis = avisos.slice(antes).filter(x => x.sistema);
  nota('avisos: ' + JSON.stringify(avisos.slice(antes)) + '; pedidos à IA depois do corte: ' + (f.enviados.ia.length - iaAntes));
  confere(f.enviados.ia.length === iaAntes, 'a IA foi chamada acima do teto geral');
  const teto = sis.filter(x => x.evento === 'teto_do_mes' && x.canal !== 'guardado');
  confere(teto.length === 1 && teto[0].canal === 'os dois', 'o alarme do teto do mês não foi uma vez, por e-mail e pelo WhatsApp: ' + JSON.stringify(sis));
  // O diário só cresce (trava 65): o gasto inventado fica, e o resto do ensaio segue com o teto geral cortando (o resumo
  // da semana não usa a IA).
  let apagou = true; try { q("DELETE FROM ml.diario WHERE resumo = 'gasto inventado do ensaio'"); } catch (e) { apagou = false; }
  confere(!apagou, 'o diário de bordo deixou apagar uma linha (trava 65)');
});

await caso('o resumo da semana na sexta (31, geral.resumo_semana ligado) vai ao WhatsApp, só com números', async () => {
  const antes = avisos.length;
  await ate('2026-12-11T18:30:00', { respostas: responderAlguns });
  const novos = avisos.slice(antes);
  nota('avisos: ' + JSON.stringify(novos));
  const r = novos.find(x => x.evento === 'resumo_semana');
  confere(r && r.canal === 'whatsapp', 'o resumo da semana não foi ao WhatsApp');
  const msg = enviadosAoJean().slice(-3).map(x => x.texto).join(' | ');
  nota('as últimas ao Jean: ' + msg.slice(0, 600));
  const nums = q('SELECT numero FROM ml.contatos').map(x => x.numero);
  confere(!enviadosAoJean().some(x => nums.some(nn => x.texto.includes(nn))), 'número de contato num aviso ao Jean');
});

// ---------- As conferências do fim ----------
await caso('as conferências do ensaio inteiro: a cerca, a Revisora, os canais e os esquemas', async () => {
  const c = um('SELECT regiao, verba_mes_reais, teto_dia_reais FROM ml.cerca');
  const fr = q('SELECT id, nicho, uf, estado FROM ml.frentes');
  const nichos = q('SELECT nicho FROM ml.testes_li').map(x => x.nicho);
  confere(fr.every(x => nichos.includes(x.nicho)), 'frente com nicho sem o teste: ' + JSON.stringify(fr));
  // O teto de cada dia (com a folga de uma rodada) e a cota de contatos por frente e dia.
  const dias = q("SELECT (em AT TIME ZONE 'America/Sao_Paulo')::date AS dia, round(sum(custo_reais), 2) AS r FROM ml.diario WHERE papel IN ('diretora','pesquisadora','supervisora','analista') OR missao_id IN (SELECT id FROM ml.missoes WHERE da_empresa) GROUP BY 1 ORDER BY 1");
  nota('gasto por dia: ' + JSON.stringify(dias));
  const cota = q("SELECT mi.frente_id, (x.enviada_em AT TIME ZONE 'America/Sao_Paulo')::date AS dia, count(*)::int AS n FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id WHERE x.lote_id IS NOT NULL AND x.estado = 'enviada' AND x.parte_de IS NULL AND NOT x.retorno GROUP BY 1, 2 ORDER BY 2, 1");
  nota('aberturas por frente e dia: ' + JSON.stringify(cota));
  confere(cota.every(x => x.n <= 10), 'passou da cota de 10 por dia');
  // Nenhuma resposta da Maria sai sem a Revisora: as respostas enviadas (sem lote, não fixas) contra os "passou".
  const resp = q("SELECT count(*)::int AS n FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id WHERE mi.da_empresa AND x.direcao = 'saida' AND x.estado = 'enviada' AND x.lote_id IS NULL AND x.tipo <> 'fixa' AND x.parte_de IS NULL")[0].n;
  const pass = q("SELECT count(*)::int AS n FROM ml.diario WHERE papel = 'revisora' AND resultado = 'passou' AND resumo IS NOT NULL")[0].n;
  nota('respostas da Maria enviadas: ' + resp + '; revisões que passaram: ' + pass);
  nota('por que a Revisora reteve: ' + JSON.stringify(q("SELECT resumo, count(*)::int AS n FROM ml.diario WHERE papel = 'revisora' AND resultado = 'reteve' GROUP BY 1 ORDER BY 2 DESC")));
  confere(resp <= pass, 'saiu resposta sem a Revisora');
  // O alarme sai sempre pelos dois, nunca por um só (DEC-536, que mudou a DEC-300); o aviso do negócio, só pelo WhatsApp (DEC-301).
  const fora = avisos.filter(x => x.sistema ? ['whatsapp', 'email'].includes(x.canal) : ['os dois', 'email'].includes(x.canal));
  confere(fora.length === 0, 'aviso no canal errado: ' + JSON.stringify(fora));
  const presos = q('SELECT evento, detalhe FROM ml.falhas_a_avisar WHERE dito_em IS NULL AND sem_aviso_em IS NULL');
  confere(presos.length === 0, 'aviso ao Jean que ficou na fila: ' + JSON.stringify(presos));
  const resumoCanais = {}; for (const a of avisos) { const k = `${a.evento}→${a.canal}`; resumoCanais[k] = (resumoCanais[k] || 0) + 1; }
  nota('avisos por evento e canal: ' + JSON.stringify(resumoCanais));
  const ia = f.enviados.ia;
  const fe = ia.filter(x => (x.foraDoEsquema || []).length); const ee = ia.filter(x => (x.esquemaEstrito || []).length);
  nota('pedidos à IA: ' + ia.length + '; fora do esquema: ' + fe.length + '; esquema não estrito na OpenAI: ' + ee.length);
  confere(fe.length === 0, 'resposta falsa fora do esquema: ' + JSON.stringify(fe.slice(0, 3).map(x => [x.papel, x.foraDoEsquema])));
  const emails = f.enviados.emails.map(x => (x || {}).subject).filter(Boolean);
  nota('e-mails (assuntos): ' + JSON.stringify(emails).slice(0, 400));
  nota('falhas dos workflows: ' + m.falhas.length + ' ' + JSON.stringify(m.falhas.slice(0, 6)).slice(0, 700));
  confere(m.falhas.length === 0, 'workflow falhou no ensaio');
});

console.log('\nchamadas à IA:', JSON.stringify(Object.fromEntries(Object.entries(chamadas).map(([k, v]) => [k, { n: v.n, media: Math.round(v.chars / v.n) }]))));
console.log('passaram ' + resultados.filter(x => x.ok).length + ' de ' + resultados.length);
console.log('falhas dos workflows:', JSON.stringify(m.falhas));
console.log('avisos ao Jean:', JSON.stringify(avisos));
if (resultados.some(r => !r.ok)) process.exitCode = 1;
