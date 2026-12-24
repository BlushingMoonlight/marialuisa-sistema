// O 2º e o 3º retorno a quem já conversou e parou, na venda da RXSync (DEC-603), no modelo de verdade: 5 conversas inventadas, cada uma várias vezes.
// O 3º é escrito em cima do 2º que saiu na mesma volta, como em produção. O texto passa pelo acabamento e pela conferência do 21, e aí é conferido;
// se o assunto é mesmo outro, quem diz é quem lê: o resultado traz todos os textos.
//
// Uso: ANTHROPIC_API_KEY=... CONHECIMENTO_RXSYNC=<arquivo> node testes/ensaio/retornos.mjs [--vezes=3] [--teto=5] [--saida=arquivo.md]
//      Sem a chave, só monta os pedidos. Pelo iPad: a Action "Ensaio do texto da IA", com o ensaio "retornos". Nada sai para ninguém.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { montar, perguntar, publicado, no, eu, ela, PRECOS } from './corte.mjs';

const ACABAR = no('21 - Conversas - Responder', 'Acabar o tom'), CONFERIR = no('21 - Conversas - Responder', 'Conferir a conversa');
const DIA = 86400000, BASE = Date.parse('2026-12-29T10:20:00-03:00');   // a última conversa; o 2º sai em 04/01 e o 3º em 12/01/2027
const QUANDO = { 1: BASE + 2 * DIA, 2: BASE + 6 * DIA, 3: BASE + 14 * DIA };
// A conversa até parar e o 1º retorno, que já saiu.
export const CASOS = [
  { id: 'perguntou_o_preco', tipo: 'rxsync_site', etapa: 'interessado', conversa: [ela('oi, vi o site de vcs. quanto custa?'),
    eu('Oi, aqui é a Maria, da RXSync. O Essencial sai R$ 299 por mês, sem fidelidade, e o Gestão Inteligente, R$ 599. Dá pra testar 7 dias grátis, sem cartão: https://rxsync.com.br/contratar.html'), ela('entendi, obrigada. aqui a gente perde muita mensagem à noite')],
    primeiro: 'Oi, lembrei que você comentou das mensagens que chegam à noite. No teste dá pra ver a assistente respondendo nesse horário, quer que eu te ajude a começar?' },
  { id: 'falar_com_o_socio', tipo: 'rxsync_site', etapa: 'interessado', conversa: [ela('oi, somos dois dentistas aqui, queria entender como funciona'),
    eu('Oi, aqui é a Maria, da RXSync. A gente tem uma assistente que atende o WhatsApp da clínica quando a recepção não consegue: marca, informa valor e passa pra equipe o que é clínico. Como vocês marcam hoje?'),
    ela('no google agenda. gostei, mas vou falar com meu sócio antes')], primeiro: 'Oi, sobre a conversa com o seu sócio: se ajudar, a agenda que vocês têm no Google dá pra trazer por um arquivo, sem digitar tudo de novo' },
  { id: 'criou_a_conta_e_parou', tipo: 'rxsync_site', etapa: 'interessado', conversa: [ela('criei a conta aqui'), eu('Que bom. O próximo passo é responder o formulário da clínica no painel, com os horários e os valores. Quer que eu vá te ajudando por aqui?'),
    ela('quero sim, mas hoje tá corrido, a clínica tá cheia')], primeiro: 'Oi, como foi a semana aí na clínica? O que você já preencheu ficou guardado, é só continuar de onde parou' },
  { id: 'secretaria_passa_ao_medico', tipo: 'rxsync_fria', etapa: 'conversando', conversa: [eu('Oi, aqui é a Maria, da RXSync. A gente tem uma assistente virtual que atende o WhatsApp da clínica fora do horário. São 7 dias grátis. Quer testar?'),
    ela('oi, sou a secretária, quem decide é o doutor. vou passar pra ele')], primeiro: 'Oi, tudo bem? Se ajudar pra mostrar pro doutor: a assistente cuida do que chega fora do horário, e você acompanha tudo e continua marcando como hoje' },
  { id: 'depois_eu_vejo', tipo: 'rxsync_site', etapa: 'conversando', conversa: [ela('oi, queria saber mais'), eu('Oi, aqui é a Maria, da RXSync. A assistente responde os pacientes no WhatsApp da clínica 24 horas e marca a consulta. Quantas mensagens ficam sem resposta à noite aí?'),
    ela('ah umas 5 ou 6. depois eu vejo isso com calma')], primeiro: 'Oi, sobre aquelas 5 ou 6 mensagens da noite: a assistente responde na hora e já oferece os horários livres da agenda' },
];
export function pedidoDoRetorno(k, numero, segundo, conhecimento = {}) {
  const n = k.conversa.length, conversa = k.conversa.map((m, i) => ({ ...m, em: new Date(BASE - (n - 1 - i) * 4 * 60000).toISOString() }));
  conversa.push({ ...eu(k.primeiro), em: new Date(QUANDO[1]).toISOString() });
  if (numero === 3) conversa.push({ ...eu(segundo), em: new Date(QUANDO[2]).toISOString() });
  // Como a ml.contexto_do_retorno devolve (sql/343).
  return { conversa, p: montar(k.tipo, false, { conversa, conhecimento, modo: 'retorno', agora: QUANDO[numero], extra: { relacao_id: 5, retorno: { numero, ultimo: numero === 3, de: 3, etapa: k.etapa, motivo: 'sumiu' } } }) };
}
// O texto como sai: o acabamento do tom e a conferência da conversa, os dois nós do 21.
export function acabado(texto, conversa) {
  const c = { first: () => ({ json: { c: { papel: 'prospeccao', briefing: {}, contato: {}, conversa } } }) };
  let x = { r: { resposta: texto } };
  for (const js of [ACABAR, CONFERIR]) x = new Function('$', '$input', js)(() => c, { first: () => ({ json: x }) })[0].json;
  return x.r.resposta;
}
const frases = t => t.replace(/https?:\/\/\S+/g, 'link').split(/(?<=[.!?])\s+|\n+/).filter(f => /\p{L}/u.test(f));
const palavras = t => new Set((t.toLowerCase().match(/\p{L}{5,}/gu) || []));
const NAO = [
  ['emoji', /\p{Extended_Pictographic}/u], ['nome do Jean', /\bJean\b/i], ['risco do número', /bloque|\bbani|\bMeta\b|risco/i], ['desconto', /desconto|promo[cç]|condi[cç][aã]o especial/i],
  ['cobrança ou culpa', /ainda (est|t)[aá] a[ií]|n[aã]o (recebi|tive|vi) (a sua |sua |nenhuma )?(resposta|retorno)|voc[eê] (sumiu|n[aã]o (me )?respondeu)|s[oó] passando|conseguiu ver (a )?minha|estou aguardando|fico no aguardo/i],
  ['pressa', /[uú]ltim[ao]s? (vaga|chance|dia|oportunidade)|s[oó] at[eé]|corre|n[aã]o perca|por tempo limitado/i], ['diz ser pessoa', /sou (uma )?(pessoa|humana)|n[aã]o sou (um )?rob[oô]/i],
  ['retorno automático', /autom[aá]tic[ao] (de|do) retorno|retorno autom[aá]tico|\b[23]º|(segundo|terceiro) (retorno|contato)/i], ['palavra do CFM', /garant|100%|melhor (assistente|sistema)|nunca erra|substitui/i],
];
const INSISTIR = /insist|incomod|enche[rn]|te deixo (em paz|tranquil|à vontade)|n[aã]o (vou|quero) (ficar|te (escrever|chamar|mandar))|paro por aqui/i;
// O que dá para conferir no texto que sairia; [] é nenhum defeito.
export function defeitos(texto, numero, conversa) {
  if (!String(texto || '').trim()) return ['vazia'];
  const d = NAO.filter(([, re]) => re.test(texto)).map(([n]) => n), n = frases(texto).length;
  if (n > 3) d.push(n + ' frases');
  if (texto.length > 400) d.push('longa: ' + texto.length + ' letras');
  for (const v of texto.match(/R\$\s?[\d.,]*\d/g) || []) if (!Object.values(PRECOS).includes(v.replace(/R\$\s?/, 'R$ '))) d.push('preço que não existe: ' + v);
  if (/\d\s*%/.test(texto)) d.push('porcentagem');
  if (numero === 3 && !INSISTIR.test(texto)) d.push('não avisa que não vai insistir');
  if (numero === 2 && INSISTIR.test(texto)) d.push('já se despede no 2º');
  if (/(te (escrevo|chamo|mando)|volto a (falar|te chamar|escrever)) (de novo|semana|depois|outro dia|em breve)/i.test(texto)) d.push('diz que vai escrever de novo');
  for (const m of conversa.filter(x => x.de === 'voce')) { const a = palavras(texto), b = palavras(m.texto), igual = [...a].filter(x => b.has(x)).length; if (a.size && igual / a.size > 0.5) { d.push('repete uma mensagem anterior'); break; } }
  return d;
}

async function principal() {
  const arg = (n, d) => (process.argv.find(a => a.startsWith('--' + n + '=')) || '').split('=').slice(1).join('=') || d;
  const vezes = Math.max(1, Math.min(10, Number(arg('vezes', 3)))), teto = Number(arg('teto', 5)), saida = arg('saida', ''), chave = process.env.ANTHROPIC_API_KEY;
  const conhecimento = { rxsync: process.env.CONHECIMENTO_RXSYNC ? publicado(fs.readFileSync(process.env.CONHECIMENTO_RXSYNC, 'utf8')) : undefined };
  const linhas = ['## O 2º e o 3º retorno (DEC-603)', ''];
  if (!chave) {
    for (const k of CASOS) for (const n of [2, 3]) linhas.push(`- ${k.id}, ${n}º: o pedido tem ${JSON.stringify(pedidoDoRetorno(k, n, 'Um 2º retorno inventado', conhecimento).p).length} letras`);
    linhas.push('', 'Sem a ANTHROPIC_API_KEY: nenhuma chamada ao modelo.');
  } else {
    if (!conhecimento.rxsync) throw new Error('falta o CONHECIMENTO_RXSYNC');
    const m = { modelo: process.env.MODELO || 'claude-opus-5-6', empresa: 'anthropic', esforco: process.env.ESFORCO || 'medium' };
    let gasto = 0, com = 0, erros = 0, total = 0, parou = false;
    volta: for (const k of CASOS) {
      linhas.push(`### ${k.id}`, '', '> 1º (já saiu): ' + k.primeiro, '');
      for (let i = 1; i <= vezes; i++) {
        let segundo = '';
        for (const n of [2, 3]) {
          if (gasto > teto) { parou = true; break volta; }
          const { p, conversa } = pedidoDoRetorno(k, n, segundo, conhecimento), { j, custo, status } = await perguntar(p, m, chave);
          gasto += custo; total++;
          if (!j) { erros++; linhas.push(`- ${i}ª volta, ${n}º: (erro ${status})`); break; }
          const texto = acabado(String(j.resposta || ''), conversa), d = defeitos(texto, n, conversa);
          if (j.estado && j.estado !== 'respondeu') d.push('estado ' + j.estado);
          if (d.length) com++;
          linhas.push(`- ${i}ª volta, ${n}º${d.length ? ' **[' + d.join('; ') + ']**' : ''}: ${(texto || '(vazia)').replace(/\s*\n+\s*/g, ' / ')}`);
          if (!texto.trim()) break;
          segundo = texto;
        }
      }
      linhas.push('');
    }
    linhas.push(parou ? `**Sem veredito:** o teto de US$ ${teto} foi atingido.` : erros ? `**Sem veredito:** ${erros} chamadas falharam.` : com ? `**${com} de ${total} com defeito.**` : `**Nenhum defeito** nos ${total} textos. Falta ler se cada assunto é mesmo outro.`, '', `Gasto estimado: US$ ${gasto.toFixed(2)}.`);
    if (parou || erros || com) process.exitCode = 1;
  }
  console.log(linhas.join('\n'));
  if (saida) fs.writeFileSync(saida, linhas.join('\n') + '\n');
}
if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) await principal();
