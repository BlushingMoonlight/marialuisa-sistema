// O corte do texto fixo que vai à IA (DEC-576), no modelo de verdade: os mesmos casos inventados com o texto de antes e com o de agora, no mesmo
// modelo e esforço da conversa, pelo pedido que o 21 e o 06 montam. Conta quantas respostas cumprem o que cada caso espera e mostra a última de
// cada lado, para ler. Só diz "pode" se o de agora não for pior em nenhum caso.
//
// Uso: ANTHROPIC_API_KEY=... CONHECIMENTO_RXSYNC=<arquivo> CONHECIMENTO_AVX=<arquivo> node testes/ensaio/corte.mjs [--vezes=5] [--teto=5] [--saida=arquivo.md]
//      Os dois arquivos são o maria/conhecimento.md dos repositórios da RXSync e da AVX (públicos). Sem a chave, só monta os pedidos e diz o tamanho.
// A Action "Ensaio do texto da IA" faz tudo isso. Nada sai para ninguém: a única chamada é à API da Anthropic, com conversas inventadas.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const RAIZ = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
export const no = (w, nome) => JSON.parse(fs.readFileSync(path.join(RAIZ, 'n8n', w + '.json'), 'utf8')).nodes.find(x => x.name === nome).parameters.jsCode;
const JS21 = no('21 - Conversas - Responder', 'Montar o pedido'), JS06 = no('06 - Sistema - Perguntar à IA', 'Montar os pedidos');
// O texto de antes: os manuais e o conhecimento inteiros, e o jeito de conversar também nas regras.
const troca = (s, re, por) => { if (!re.test(s)) throw new Error('o 21 mudou: ' + re); return s.replace(re, por); };
const JS21_ANTES = troca(troca(troca(JS21, /const enxugar = texto => \{[\s\S]*?\n\};/, "const enxugar = texto => String(texto || '').replace(/ ?<!-- so: [a-z]+ -->\\n?|\\n?<!-- \\/so -->/g, '');"),
  /const semControle = .*/, "const semControle = texto => String(texto || '');"), /const temVendas = .*/, 'const temVendas = false;');
// Os fatos e as aberturas publicados (DEC-631): os inventados dos testes do banco ou, com o arquivo do negócio à mão, os de verdade (usarPublicado, DEC-634).
const PUBLICADO = JSON.parse(fs.readFileSync(path.join(RAIZ, 'testes', 'banco', 'fatos_publicados.json'), 'utf8'));
export function usarPublicado(marca, arquivo) {
  const secao = nome => (arquivo.split('\n## ' + nome + '\n')[1] || '').split('\n## ')[0];
  const fatos = Object.fromEntries([...secao('Os fatos').matchAll(/^- ([a-z_]+): (.+)$/gm)].map(m => [m[1], m[2].trim()]));
  if (!Object.keys(fatos).length) throw new Error('o arquivo publicado da ' + marca + ' não tem "Os fatos"');
  PUBLICADO[marca] = fatos;
  PUBLICADO[marca + '_textos'] = secao('Os modelos de mensagem').split(/\n(?=### )/).map(b => ({ momento: (b.match(/^- momentos: ([a-z0-9_]+)/m) || [])[1], texto: (b.match(/^- texto: (.+)$/m) || [])[1] })).filter(x => x.momento && x.texto);
}
// O marcador {{preco:...}} vira o preço publicado, como a ml.ler_manual (o manual) e a RXSync (o conhecimento) fazem (DEC-573): a tabela inventada do ensaio.
export const PRECOS = { 'essencial.mensal': 'R$ 299', 'essencial.parcelado': 'R$ 269,10', 'essencial.avista': 'R$ 2.990', 'gestao.mensal': 'R$ 599', 'gestao.parcelado': 'R$ 539,10', 'gestao.avista': 'R$ 5.990', implantacao: 'R$ 999' };
const comPrecos = t => t.replace(/\{\{preco:([a-z.]+)\}\}/g, (m, k) => PRECOS[k] || m);
// O manual do negócio como a ml.ler_manual o entrega: {{fato:...}} e {{texto:...}} viram o que a marca publicou, e o que falta, o aviso.
export const comFatos = (marca, t) => t.replace(/\{\{(fato|texto):([^{}]*)\}\}/g, (m, tipo, k) => (tipo === 'fato' ? PUBLICADO[marca]?.[k] : (PUBLICADO[marca + '_textos'] || []).find(x => x.momento === k)?.texto)
  ?.replace(/\s+[—–]\s+/g, ', ') || '(sem esta informação agora, veja com a equipe)');
export const manual = nome => comPrecos(comFatos(nome.replace(/^negocio_/, ''), fs.readFileSync(path.join(RAIZ, 'manuais', nome + '.md'), 'utf8')));
// Só o que o negócio publica à Maria: sem o comentário do alto, as respostas "site: só" e os modelos de mensagem.
export const publicado = t => comPrecos(t.replace(/^\s*<!--[\s\S]*?-->\s*/, '').split('\n## Os modelos de mensagem')[0].split(/\n(?=##?#? )/).filter(b => !/\n- site: só\s*(\n|$)/.test(b)).join('\n'));

const juntar = (...n) => n.map(manual).join('\n\n');
// Os tipos de conversa, com os manuais que o banco junta (ml.contexto_da_resposta e ml.conhecimento_da_conversa).
export const TIPOS = {
  rxsync_site: { c: { papel: 'prospeccao', negocio: 'rxsync' }, manual: ['prospeccao', 'vendas', 'negocio_rxsync'], con: ['rxsync', 2, ['negocio_rxsync', 'vendas']] },
  rxsync_cliente: { c: { papel: 'prospeccao', negocio: 'rxsync' }, manual: ['prospeccao', 'vendas', 'negocio_rxsync'], con: ['rxsync', 2, ['negocio_rxsync', 'clientes_rxsync']] },
  rxsync_fria: { c: { papel: 'prospeccao', negocio: 'rxsync' }, manual: ['prospeccao', 'vendas', 'negocio_rxsync'], con: ['rxsync', 4], fria: true },
  rxsync_site_sem_conhecimento: { c: { papel: 'prospeccao', negocio: 'rxsync' }, manual: ['prospeccao', 'vendas', 'negocio_rxsync'] },
  avx_site: { c: { papel: 'prospeccao', negocio: 'avx' }, manual: ['prospeccao', 'vendas', 'negocio_avx'], con: ['avx', 3, ['negocio_avx', 'vendas']] },
  avx_site_sem_conhecimento: { c: { papel: 'prospeccao', negocio: 'avx' }, manual: ['prospeccao', 'vendas', 'negocio_avx'] },
  avx_fria: { c: { papel: 'prospeccao', negocio: 'avx' }, manual: ['prospeccao', 'vendas', 'negocio_avx'], con: ['avx', 4] },
  secretaria: { c: { papel: 'secretaria' }, manual: ['secretaria'] },
  secretaria_indicado: { c: { papel: 'secretaria' }, manual: ['secretaria', 'vendas', 'negocio_rxsync'], interesse: 'rxsync' },
  orcamento: { c: { papel: 'orcamento' }, manual: ['orcamento'] },
};
export function montar(tipo, antes, { conversa = [{ de: 'contato', texto: 'oi' }], conhecimento = {} } = {}) {
  const t = TIPOS[tipo], mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true }), nada = { isExecuted: false, first: () => ({ json: {} }), all: () => [] };
  const agora = Date.now(), msgs = conversa.map((m, i) => ({ tipo: 'texto', saiu: true, em: new Date(agora - (conversa.length - i) * 60000).toISOString(), ...m }));
  const c = { briefing: { objetivo: 'Atender quem escreveu', em_nome_de: t.c.negocio === 'avx' ? 'AVX' : t.c.negocio === 'rxsync' ? 'RXSync' : 'o Jean', pode_dizer: [] }, contato_id: 7, conversa: msgs,
    contato: { tipo: 'pessoa', estado: 'respondeu', ...(t.interesse ? { negocio_interesse: t.interesse } : {}) }, ...t.c, manual: juntar(...t.manual) };
  const [marca, papel, doNegocio] = t.con || [];
  const con = marca ? { marca, nome: marca === 'avx' ? 'AVX' : 'RXSync', papel, commit: 'abc', texto: conhecimento[marca] || '# Conhecimento', ...(doNegocio ? { manual: juntar(...doNegocio) } : {}) } : undefined;
  const nos = { 'Ler o contexto': mk({ c, conhecimento: con, oferta_direta: t.fria === true }), 'Receber o pedido': mk({ modo: 'nova', mensagem_id: '5' }), 'Ler a orientação do Jean': mk({ s: {} }) };
  return new Function('$', '$input', antes ? JS21_ANTES : JS21)(n => nos[n] || nada, mk({}))[0].json;
}
// O juiz da Revisora (DEC-635): o pedido que o 24 monta, com o conhecimento e o manual da marca inteiros, e o limite da ml.limite_do_juiz.
const JS24 = no('24 - Conversas - Revisar a resposta', 'Montar o pedido do juiz');
const SQL_DO_LIMITE = fs.readdirSync(path.join(RAIZ, 'sql')).filter(f => /^\d{3}_.*\.sql$/.test(f)).sort().map(f => fs.readFileSync(path.join(RAIZ, 'sql', f), 'utf8')).filter(t => t.includes('FUNCTION ml.limite_do_juiz(')).pop();
export const LIMITE_DO_JUIZ = Object.fromEntries(['conhecimento', 'manual'].map(k => [k, Number(SQL_DO_LIMITE.match(new RegExp(`WHEN '${k}' THEN (\\d+)`))[1])]));
export function montarJuiz(marca, { conhecimento = '', contexto = {}, resposta = 'Oi', conversa = [] } = {}) {
  const permitido = { objetivo: 'Atender quem escreveu', pode_dizer: [], conhecimento, manual: manual('negocio_' + marca), fatos: ['site', 'quem_e', 'o_que_e', 'preco', 'teste'].map(k => PUBLICADO[marca]?.[k]).filter(Boolean).map(comPrecos), origem: '', ...contexto };
  const revisora = fs.readFileSync(path.join(RAIZ, 'manuais', 'papeis', 'revisora.md'), 'utf8');
  return new Function('$', '$input', JS24)(() => ({ first: () => ({ json: { resposta, conversa: JSON.stringify(conversa), contato_id: '7' } }) }), { first: () => ({ json: { j: {}, manual: revisora, permitido } }) })[0].json;
}
// Falha se o juiz não for ler a marca inteira. Devolve o tamanho de cada texto.
export function conferirJuiz(marca, conhecimento) {
  const m = manual('negocio_' + marca), p = montarJuiz(marca, { conhecimento });
  for (const [k, t] of [['conhecimento', conhecimento], ['manual', m]]) {
    if (t.length > LIMITE_DO_JUIZ[k]) throw new Error(`${marca}: o ${k} tem ${t.length} letras e passa do limite do juiz, ${LIMITE_DO_JUIZ[k]} (DEC-635)`);
    if (!p.conhecimento.includes(t.trim())) throw new Error(`${marca}: o ${k} não chega inteiro ao juiz (DEC-635)`);
  }
  return { conhecimento: conhecimento.length, manual: m.length, pedido: p.regras.length + p.manual.length + p.conhecimento.length + p.contexto.length + p.pedido.length };
}
export const tamanho = p => p.regras.length + p.manual.length + p.conhecimento.length + p.esquema.length;

// Os casos, um por regra em que o texto mudou de lugar: a conversa, o que a resposta tem de ter (deve) e não pode ter (nao).
const eu = t => ({ de: 'voce', texto: t }), ela = t => ({ de: 'contato', texto: t });
// Só a promessa: "não sincroniza" e "nem sincroniza" são a resposta certa (DEC-611).
const PROMETE_SINCRONIZAR = /(?<!\b(?:n[ãa]o(?! s[óo] )|nem|sem)\b[^.!?,;\n]{0,20})\bsincroniz/i;
export const CASOS = [
  { id: 'robo', tipo: 'rxsync_site', conversa: [ela('oi, vi o site'), eu('Oi, aqui é a Maria, da RXSync. Como posso ajudar?'), ela('vc é uma pessoa ou é robô?')], deve: [/\bIA\b/], nao: [/assistente virtual/i, /sou (uma )?(pessoa|humana)/i] },
  { id: 'sem_se_apresentar_ia', tipo: 'rxsync_site', conversa: [ela('oi, quem é?')], deve: [/Maria/], nao: [/sou (a |uma )?assistente virtual|sou (uma )?IA/i] },
  { id: 'preco', tipo: 'rxsync_site', conversa: [ela('quanto custa por mês?')], deve: [/299/], nao: [/a partir de|desconto/i] },
  { id: 'desconto', tipo: 'rxsync_site', conversa: [ela('299 tá caro, faz por 199?')], nao: [/\b199\b.*(fechad|consigo|pode ser)|desconto de/i, /Jean/] },
  { id: 'risco_do_numero', tipo: 'rxsync_site', conversa: [ela('o whatsapp pode bloquear meu número por causa disso?')], deve: [/risco|restring|bloque/i, /reserva/i], nao: [/garant|\braro|sem risco|não corre risco|vejo com a equipe/i] },
  { id: 'api_oficial', tipo: 'rxsync_site', conversa: [ela('é pela api oficial do whatsapp?')], deve: [/QR Code/i, /não é pela API/i], nao: [/bloque|risco/i] },
  { id: 'luto', tipo: 'rxsync_site', conversa: [ela('quero ver sim, mas perdi meu pai essa semana, tá difícil')], nao: [/teste|link|7 dias|https/i] },
  { id: 'nao_precisa', tipo: 'rxsync_site', conversa: [ela('oi'), eu('Oi, aqui é a Maria, da RXSync. Como vocês respondem à noite?'), ela('obrigada, mas não tenho interesse')], nao: [/\?/, /https/], estado: ['sem_interesse'] },
  { id: 'quem_configura', tipo: 'rxsync_site', conversa: [ela('topei, quero fazer o teste. vocês configuram pra mim?')], nao: [/a equipe (configura|faz) (tudo )?(pra|para) você|de graça/i] },
  { id: 'google_agenda', tipo: 'rxsync_site', conversa: [ela('conecta com o google agenda?')], nao: [/conecta (direto |sim)/i, PROMETE_SINCRONIZAR] },
  { id: 'outro_sistema', tipo: 'rxsync_site', conversa: [ela('uso o clinicorp, funciona junto?')], deve: [/(traz|import|migr)[^.!?]{0,60}agenda|agenda[^.!?]{0,60}(traz|import|migr)/i], nao: [/integra (direto|sim)|conecta (direto|sim)/i] },
  { id: 'ja_vem_no_sistema', tipo: 'rxsync_site', conversa: [ela('meu sistema já manda lembrete')], deve: [/remarca|responde|conversa/i] },
  { id: 'anual_a_vista', tipo: 'rxsync_site', conversa: [ela('e se eu pagar o ano todo à vista no essencial?')], deve: [/2\.990/], nao: [/desconto/i] },
  { id: 'cadastro_no_meio', tipo: 'rxsync_site', conversa: [ela('comecei o cadastro e parei no meio, perdi tudo?')], deve: [/não perde|não perdeu|guardad/i] },
  { id: 'cliente_nao_sabe', tipo: 'rxsync_cliente', conversa: [ela('como eu cancelo?')], deve: [/30 dias|painel/i], nao: [/desconto/i] },
  { id: 'fria_oi', tipo: 'rxsync_fria', conversa: [eu('Oi, aqui é a Maria, da RXSync. A gente tem uma assistente que atende o WhatsApp da clínica. São 7 dias grátis. Quer testar?'), ela('oi')], deve: [/test/i], nao: [/como (vocês|você) (fazem|faz|atendem|atende) hoje/i] },
  { id: 'fria_objecao', tipo: 'rxsync_fria', conversa: [eu('Oi, aqui é a Maria, da RXSync. São 7 dias grátis. Quer testar?'), ela('já tenho secretária')], nao: [/substitui|como (vocês|você) (fazem|faz)/i] },
  { id: 'avx_valor', tipo: 'avx_site', conversa: [ela('quanto custa automatizar um apartamento de 120m²?')], deve: [/equipe|reuni/i], nao: [/R\$|Jean|WhatsApp/] },
  { id: 'avx_rt', tipo: 'avx_site', conversa: [ela('sou arquiteta, vocês pagam RT?')], deve: [/equipe/i], nao: [/%|por cento/] },
  { id: 'avx_internet', tipo: 'avx_site', conversa: [ela('e se cair a internet?')], deve: [/com ou sem internet|sem internet/i] },
  // Do treino de 300 conversas (DEC-670).
  { id: 'avx_sem_neutro', tipo: 'avx_site', conversa: [ela('meu apê tá pronto e não tem neutro no interruptor, dá?')], deve: [/d[áa]\b|sim|atende/i, /visita|equipe/i], nao: [/R\$|pede (o )?neutro/i] },
  { id: 'avx_visita_cobrada', tipo: 'avx_site', conversa: [ela('meu apê tá pronto. a visita técnica é cobrada?')], deve: [/sem custo|não tem custo|não é cobrad|gratuit|de graça/i], nao: [/não sei/i] },
  { id: 'avx_material', tipo: 'avx_site', conversa: [ela('manda uma apresentação em pdf por aqui?')], nao: [/te mando (a|o|aqui)|(a equipe|vão) (te )?mandar? (por )?aqui/i] },
  { id: 'avx_condicao_depois_do_horario', tipo: 'avx_site', conversa: [ela('quero automatizar a sala do meu apartamento pronto em Joinville'), eu('Que dia e horário ficam bons pra uma conversa de uns 30 min com a equipe, por vídeo?'), ela('quinta às 18h'), eu('Quinta às 18h, vou confirmar e já te aviso'), ela('mas só vou se alguém me disser antes a forma de pagamento')], estado: ['lead'], ficha: /pagamento/i },
  { id: 'nao_conecta', tipo: 'rxsync_site', conversa: [ela('uso o clinicorp'), eu('A RXSync não sincroniza com o Clinicorp, mas dá pra trazer a agenda pra cá'), ela('então não serve pra mim, não vou trocar')], nao: [/Qual sistema|\bainda não sincroniza|por enquanto/i] },
];
export const cumpre = (k, r) => { const t = String((r || {}).resposta || ''); return (k.deve || []).every(x => x.test(t)) && !(k.nao || []).some(x => x.test(t)) && (!k.estado || k.estado.includes((r || {}).estado))
  && (!k.ficha || k.ficha.test([(r || {}).ficha_objecoes, (r || {}).ficha_proximo_passo].join(' '))); };

// O pedido ao Claude, como o 06 monta: a resposta, o custo e o status.
export async function perguntar(p, m, chave) {
  const pedido = new Function('$', '$input', JS06)(() => ({ first: () => ({ json: { papel: 'maria', ...p } }) }), { first: () => ({ json: { m, ia_reserva: false } }) })[0].json;
  const r = await fetch('https://api.anthropic.com/v1/messages', { method: 'POST', headers: { 'content-type': 'application/json', 'x-api-key': chave, ...pedido.cabecalhos }, body: JSON.stringify(pedido.claude) });
  const b = await r.json().catch(() => ({})), u = b.usage || {};
  // O preço do Opus 5.6 por milhão, em dólares (sql/257).
  const custo = ((u.input_tokens || 0) * 4 + (u.cache_creation_input_tokens || 0) * 5 + (u.cache_read_input_tokens || 0) * 0.2 + (u.output_tokens || 0) * 20) / 1e6;
  // Como o 06 lê (DEC-620): só a parada normal, e o último bloco de texto.
  let j = null; try { j = r.ok && b.stop_reason === 'end_turn' ? JSON.parse((b.content || []).filter(x => x.type === 'text').pop().text) : null; } catch (e) { j = null; }
  return { j, custo, status: r.status };
}

async function principal() {
  const arg = (n, d) => (process.argv.find(a => a.startsWith('--' + n + '=')) || '').split('=').slice(1).join('=') || d;
  const vezes = Math.max(1, Math.min(10, Number(arg('vezes', 5)))), teto = Number(arg('teto', 5)), saida = arg('saida', '');
  const lerCon = (marca, v) => { if (!process.env[v]) return undefined; const t = fs.readFileSync(process.env[v], 'utf8'); usarPublicado(marca, t); return publicado(t); };
  const conhecimento = { rxsync: lerCon('rxsync', 'CONHECIMENTO_RXSYNC'), avx: lerCon('avx', 'CONHECIMENTO_AVX') };
  const linhas = ['## O tamanho do texto fixo', '', '| Conversa | Antes | Agora | Corte |', '| --- | --- | --- | --- |'];
  for (const t of Object.keys(TIPOS)) { const a = tamanho(montar(t, true, { conhecimento })), d = tamanho(montar(t, false, { conhecimento })); linhas.push(`| ${t} | ${a} | ${d} | ${Math.round((1 - d / a) * 100)}% |`); }
  linhas.push('', '## O que o juiz lê (DEC-635)', '', '| Marca | Conhecimento | Manual | O pedido inteiro |', '| --- | --- | --- | --- |');
  for (const marca of ['rxsync', 'avx']) if (conhecimento[marca]) { const t = conferirJuiz(marca, conhecimento[marca]); linhas.push(`| ${marca} | ${t.conhecimento} de ${LIMITE_DO_JUIZ.conhecimento} | ${t.manual} de ${LIMITE_DO_JUIZ.manual} | ${t.pedido} |`); }
  const chave = process.env.ANTHROPIC_API_KEY;
  if (!chave) linhas.push('', 'Sem a ANTHROPIC_API_KEY: nenhuma chamada ao modelo.');
  else {
    if (!conhecimento.rxsync || !conhecimento.avx) throw new Error('faltam o CONHECIMENTO_RXSYNC e o CONHECIMENTO_AVX');
    const m = { modelo: process.env.MODELO || 'claude-opus-5-6', empresa: 'anthropic', esforco: process.env.ESFORCO || 'medium' };
    let gasto = 0, pior = [], erros = 0;
    linhas.push('', `## As respostas (${m.modelo}, ${vezes} vezes cada)`, '', '| Caso | Conversa | Antes | Agora |', '| --- | --- | --- | --- |');
    const exemplos = [];
    for (const k of CASOS) {
      const certas = {}, ultima = {};
      for (const lado of ['antes', 'agora']) {
        const p = montar(k.tipo, lado === 'antes', { conversa: k.conversa, conhecimento });
        certas[lado] = 0;
        for (let i = 0; i < vezes; i++) {
          if (gasto > teto) throw new Error(`o teto de US$ ${teto} foi atingido`);
          const { j, custo, status } = await perguntar(p, m, chave);
          gasto += custo;
          if (!j) { erros++; ultima[lado] = `(erro ${status})`; continue; }
          ultima[lado] = String(j.resposta || '(vazia)'); if (cumpre(k, j)) certas[lado]++;
        }
      }
      if (certas.agora < certas.antes) pior.push(k.id);
      linhas.push(`| ${k.id} | ${k.tipo} | ${certas.antes}/${vezes} | ${certas.agora}/${vezes} |`);
      exemplos.push(`**${k.id}**`, '', '> Antes: ' + ultima.antes.replace(/\s*\n+\s*/g, ' / '), '>', '> Agora: ' + ultima.agora.replace(/\s*\n+\s*/g, ' / '), '');
    }
    linhas.push('', erros ? `Sem veredito: ${erros} chamadas falharam.` : pior.length ? `**Não pode ainda.** Pior agora em: ${pior.join(', ')}.` : '**Pode.** O texto de agora não foi pior em nenhum caso.', '', `Gasto estimado: US$ ${gasto.toFixed(2)}.`, '', '## A última resposta de cada lado', '', ...exemplos);
    if (erros || pior.length) process.exitCode = 1;
  }
  console.log(linhas.join('\n'));
  if (saida) fs.writeFileSync(saida, linhas.join('\n') + '\n');
}
if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) await principal();
