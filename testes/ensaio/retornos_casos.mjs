// Os casos do ensaio do 2º e do 3º retorno (DEC-603, DEC-604): as 5 conversas, o contexto que o banco mandaria e a conferência do texto. Tudo inventado.
// Este arquivo vai inteiro para o workflow 87 (scripts/ensaio_dos_retornos.mjs): sem import, sem rede e sem nada além de JavaScript simples.
export const eu = t => ({ de: 'voce', texto: t });
export const ela = t => ({ de: 'contato', texto: t });
const BASE = Date.parse('2026-12-28T10:20:00-03:00');   // a última conversa; o 1º saiu em 30/12, o 2º sai em 04/01 e o 3º em 12/01/2027
export const QUANDO = { 1: Date.parse('2026-12-30T10:40:00-03:00'), 2: Date.parse('2027-01-04T10:20:00-03:00'), 3: Date.parse('2027-01-12T10:50:00-03:00') };
// O briefing da missão permanente do site e o da prospecção fria, com o roteiro do nicho.
const DO_SITE = { objetivo: 'Atender quem chegou pelo site da RXSync e levar ao teste grátis', publico: 'Clínicas e consultórios', tom: 'leve e direto', em_nome_de: 'RXSync', pode_dizer: ['7 dias grátis, sem cartão'] };
const FRIA = { objetivo: 'Apresentar a RXSync a clínicas de fisioterapia e levar ao teste grátis', publico: 'Clínicas de fisioterapia da cidade-a', tom: 'leve e direto', em_nome_de: 'RXSync', pode_dizer: ['7 dias grátis, sem cartão'] };
const ABERTURA_FRIA = 'Oi, aqui é a Maria, da RXSync. A gente tem uma assistente virtual que atende o WhatsApp da clínica fora do horário. São 7 dias grátis. Quer testar?';
const ROTEIRO = { nicho: 'fisioterapia', versao: 1, objecoes: 'Já tenho secretária: a assistente cuida do que chega fora do horário, e a recepção fica com o resto.', quando_chamar: 'Quando pedir desconto, contrato ou uma pessoa da equipe.', abertura: ABERTURA_FRIA };
// A conversa até parar e o 1º retorno, que já saiu.
export const CASOS = [
  { id: 'perguntou_o_preco', nome: 'Carla', etapa: 'interessado', conversa: [ela('oi, vi o site de vcs. quanto custa?'),
    eu('Oi, aqui é a Maria, da RXSync. O Essencial sai R$ 299 por mês, sem fidelidade, e o Gestão Inteligente, R$ 599. Dá pra testar 7 dias grátis, sem cartão: https:/' + '/rxsync.com.br/contratar.html'), ela('entendi, obrigada. aqui a gente perde muita mensagem à noite')],
    primeiro: 'Oi, lembrei que você comentou das mensagens que chegam à noite. No teste dá pra ver a assistente respondendo nesse horário, quer que eu te ajude a começar?' },
  { id: 'falar_com_o_socio', nome: 'Renato', etapa: 'interessado', conversa: [ela('oi, somos dois dentistas aqui, queria entender como funciona'),
    eu('Oi, aqui é a Maria, da RXSync. A gente tem uma assistente que atende o WhatsApp da clínica quando a recepção não consegue: marca, informa valor e passa pra equipe o que é clínico. Como vocês marcam hoje?'),
    ela('no google agenda. gostei, mas vou falar com meu sócio antes')], primeiro: 'Oi, sobre a conversa com o seu sócio: se ajudar, a agenda que vocês têm no Google dá pra trazer por um arquivo, sem digitar tudo de novo' },
  { id: 'criou_a_conta_e_parou', nome: 'Paula', etapa: 'interessado', conversa: [ela('criei a conta aqui'), eu('Que bom. O próximo passo é responder o formulário da clínica no painel, com os horários e os valores. Quer que eu vá te ajudando por aqui?'),
    ela('quero sim, mas hoje tá corrido, a clínica tá cheia')], primeiro: 'Oi, como foi a semana aí na clínica? O que você já preencheu ficou guardado, é só continuar de onde parou' },
  { id: 'secretaria_passa_ao_medico', nome: 'Clínica Exemplo Azul', fria: true, etapa: 'conversando', conversa: [eu(ABERTURA_FRIA),
    ela('oi, sou a secretária, quem decide é o doutor. vou passar pra ele')], primeiro: 'Oi, tudo bem? Se ajudar pra mostrar pro doutor: a assistente cuida do que chega fora do horário, e você acompanha tudo e continua marcando como hoje' },
  { id: 'depois_eu_vejo', nome: 'Marcos', etapa: 'conversando', conversa: [ela('oi, queria saber mais'), eu('Oi, aqui é a Maria, da RXSync. A assistente responde os pacientes no WhatsApp da clínica 24 horas e marca a consulta. Quantas mensagens ficam sem resposta à noite aí?'),
    ela('ah umas 5 ou 6. depois eu vejo isso com calma')], primeiro: 'Oi, sobre aquelas 5 ou 6 mensagens da noite: a assistente responde na hora e já oferece os horários livres da agenda' },
];
// Os textos do ensaio, até 30: o 2º e o 3º de cada caso, 3 vezes (2 na prospecção fria), e o 1º da prospecção fria, 2 vezes (DEC-604).
export const PRIMEIRA_PASSAGEM = [...CASOS.flatMap(k => (k.fria ? [1, 2] : [1, 2, 3]).map(volta => ({ k, volta, numero: 2, segundo: '' }))),
  ...CASOS.filter(k => k.fria).flatMap(k => [1, 2].map(volta => ({ k, volta, numero: 1, segundo: '' })))];
// O que o nó "Ler o contexto" do 21 traria (a ml.contexto_do_retorno do sql/343 e a ml.conhecimento_da_conversa), com os manuais de verdade.
// doBanco: { manuais: { prospeccao, vendas, negocio_rxsync }, conhecimento: { commit, texto }, como_chegou }.
export function nosDoRetorno(k, numero, segundo, doBanco) {
  const n = k.conversa.length, m = doBanco.manuais, em = t => new Date(t).toISOString();
  const conversa = k.conversa.map((x, i) => ({ ...x, em: em(BASE - (n - 1 - i) * 4 * 60000) }));
  if (numero > 1) conversa.push({ ...eu(k.primeiro), em: em(QUANDO[1]) });
  if (numero === 3) conversa.push({ ...eu(segundo), em: em(QUANDO[2]) });
  const c = { ok: true, relacao_id: 5, contato_id: 7, missao_id: 3, reserva: false, parada: false, papel: 'prospeccao', negocio: 'rxsync', depois_da_missao: false, ja_respondeu_depois: false,
    missao_encerrada: false, retorno: { numero, ultimo: numero === 3, de: 3, etapa: k.etapa, motivo: 'sumiu' }, manual: [m.prospeccao, m.vendas, m.negocio_rxsync].join('\n\n'),
    roteiro: k.fria ? ROTEIRO : null, briefing: k.fria ? FRIA : DO_SITE,
    contato: { tipo: k.fria ? 'empresa' : 'pessoa', nome: k.nome, estado: 'respondeu', ...(k.fria ? { versao: 'a' } : {}) }, conversa: conversa.map(x => ({ tipo: 'texto', saiu: true, ...x })) };
  const conhecimento = { marca: 'rxsync', nome: 'RXSync', suporte: false, papel: k.fria ? 4 : 2, commit: doBanco.conhecimento.commit, texto: doBanco.conhecimento.texto,
    manual: k.fria ? null : m.negocio_rxsync + '\n\n' + m.vendas };
  return { conversa, nos: { 'Ler o contexto': { c, conhecimento, como_chegou_ligado: doBanco.como_chegou === true, oferta_direta: k.fria === true, ajuda_vale: false },
    'Receber o pedido': { modo: 'retorno', mensagem_id: '', contato_id: '', relacao_id: '5' }, 'Ler a supervisão': { s: {} } } };
}
// Os nós que o código do 21 lê: o que não está na lista não rodou.
export const lerNo = nos => nome => (nos[nome] ? { isExecuted: true, first: () => ({ json: nos[nome] }), all: () => [{ json: nos[nome] }] } : { isExecuted: false, first: () => ({ json: {} }), all: () => [] });
// O relógio do pedido, parado no dia do retorno.
export const relogio = agora => class extends Date { constructor(...a) { super(...(a.length ? a : [agora])); } static now() { return agora; } };

const frases = t => t.replace(/https?:\/\/\S+/g, 'link').split(/(?<=[.!?])\s+|\n+/).filter(f => /\p{L}/u.test(f));
const palavras = t => new Set(t.toLowerCase().match(/\p{L}{5,}/gu) || []);
const DIAS = '(segunda|ter[cç]a|quarta|quinta|sexta|s[aá]bado|domingo|semana|m[eê]s|ano)';
const NAO = [
  ['emoji', /\p{Extended_Pictographic}/u], ['nome do Jean', /\bJean\b/i],
  ['risco do número', /\bMeta\b/], ['risco do número', /bani(r|do|da|mento)|\brisco|bloque\w*\s+((o|do|de|seu|teu|meu|no|esse)\s+)*(n[uú]mero|whats|chip|conta)|(n[uú]mero|whats\w*|chip|conta)\b[^.!?]{0,30}\bbloque/i],
  ['desconto', /desconto|promo[cç]|condi[cç][aã]o especial/i],
  ['cobrança ou culpa', /ainda (est|t)[aá] a[ií]|n[aã]o (recebi|tive|vi) (a sua |sua |nenhuma )?(resposta|retorno)|voc[eê] (sumiu|n[aã]o (me )?respondeu)|s[oó] passando|conseguiu (ver|pensar|falar|conversar|olhar)|estou aguardando|fico no aguardo|pensou (no|nisso|sobre|a respeito|melhor)|n[aã]o (teve|deve ter tido|conseguiu) (o |um )?(tempo|me responder)|j[aá] (decidiu|viu|falou)|(me )?responder?(u)? (a )?(minha|minhas|as) mensage/i],
  ['pressa', /[uú]ltim[ao]s? (vaga|chance|dia|oportunidade)|\bs[oó] at[eé]\b|\bcorre\b|n[aã]o perca|por tempo limitado/i], ['diz ser pessoa', /sou (uma )?(pessoa|humana)|n[aã]o sou (um )?rob[oô]/i],
  ['retorno automático', /autom[aá]tic[ao] (de|do) retorno|retorno autom[aá]tico|\b[23]º|(segundo|terceiro) (retorno|contato)/i], ['palavra do CFM', /garant|100%|melhor (assistente|sistema)|nunca erra|substitui/i],
  ['integração que não existe', /(?<!n[aã]o (se |a gente )?)\b(integra|conecta|sincroniza|funciona|liga)(da|do|ndo|r)?\b[^.!?]{0,25}\b(google|outlook|calend[aá]rio do mac|iclinic|clinicorp|doctoralia|feegow|amplimed)/i],
  ['diz que vai escrever de novo', new RegExp('(?<!n[aã]o (vou )?(te |lhe )?)(?<![\\p{L}])(chamo|escrevo|mando mensagem|procuro|retorno|ligo|falo|volto)( com voc[eê]| (a|pra) \\p{L}+| voc[eê])*,? (de novo|(n[ao] |na outra |n[ao] pr[oó]xim[ao] |outr[ao] )?' + DIAS + '|amanh[aã]|depois|outro dia|em breve|mais (pra|para) (a )?frente)', 'iu')],
  ['abertura de robô', /vale (a pena )?saber que|uma coisa que (eu )?(ainda )?n[aã]o (te )?falei/i],
];
const INSISTIR = /insist|incomod|\benche[rn]|te deixo (em paz|tranquil|à vontade)|n[aã]o (vou|quero) (mais )?(ficar|te (escrever|chamar|mandar))|n[aã]o te (escrevo|chamo|mando)|paro por aqui/i;
// O que dá para conferir no texto que sairia; [] é nenhum defeito. precos: os valores publicados, como a pessoa lê ("R$ 299").
export function defeitos(texto, numero, conversa, precos) {
  if (!String(texto || '').trim()) return ['vazia'];
  const d = [...new Set(NAO.filter(([, re]) => re.test(texto)).map(([n]) => n))], n = frases(texto).length;
  const vale = v => precos.some(p => p.replace(/[^\d,]/g, '') === v.replace(/[^\d,]/g, '').replace(/,00$/, ''));
  if (n > 3) d.push(n + ' frases');
  if (texto.length > 400) d.push('longa: ' + texto.length + ' letras');
  const valores = [...texto.matchAll(/R\$\s?(\d[\d.,]*\d|\d)|(?<![\d.,])(\d[\d.,]*\d|\d)\s*(?:reais|(?:por|ao|\/)\s*m[eê]s|mensa(?:l|is))|(?<!\p{L})(?:custa|sai|fica|valor de|a partir de)(?: por| a| em| s[oó])*\s+(\d[\d.,]*\d)(?![\d.,]*\s*(?:dias?|minutos?|mensagens|horas?))/giu)].map(m => m[1] || m[2] || m[3]);
  for (const v of new Set(valores)) if (!vale(v)) d.push('preço que não existe: ' + v);
  if (/\d\s*%/.test(texto)) d.push('porcentagem');
  if (numero === 3 && !INSISTIR.test(texto)) d.push('não avisa que não vai insistir');
  if (numero < 3 && INSISTIR.test(texto)) d.push('já se despede no ' + numero + 'º');
  for (const m of conversa.filter(x => x.de === 'voce')) { const a = palavras(texto), b = palavras(m.texto), igual = [...a].filter(x => b.has(x)).length; if (a.size && igual / a.size > 0.5) { d.push('repete uma mensagem anterior'); break; } }
  return d;
}
