// Teste: a janela padrão nos workflows (DEC-263). O 19 passa o horário de sempre ({"padrao": true}), as faixas ou uma
// faixa só, e o banco confere; o 74 não manda janela quando o Jean não deu (o banco põe a padrão); o 17 não pergunta os
// dias e as horas da prospecção (sem eles, o horário de sempre, dito no "pode"), pergunta a hora pela metade e diz o
// "volto para o de sempre". Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/janela_padrao.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input, $env = {}) => new Function('$', '$input', '$env', js)($, $input, $env);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)'), w19 = ler('19 - Comandos - Mudar janela'), w74 = ler('74 - Empresa - Bora trabalhar');
const SEMPRE = 'de segunda a sexta, das 8h às 19h, e no sábado, das 8h às 12h';

caso('o 19: o horário de sempre, as faixas e a faixa só', () => {
  const pedir = b => { const r = rodar(no(w19, 'Preparar o pedido').parameters.jsCode, () => null, mk({ body: b }))[0].json; return { ...r, janela: JSON.parse(r.janela) }; };
  assert.deepEqual(pedir({ missao_id: 4, janela: { padrao: true, inicio: '07:00' } }).janela, { padrao: true });
  assert.deepEqual(pedir({ missao_id: 4, janela: { padrao: 'sim' } }).janela, { inicio: '', fim: '' }, 'o padrão só com true');
  assert.deepEqual(pedir({ missao_id: 4, janela: { faixas: [{ inicio: '08:00', fim: '12:00', dias: [6], x: 1 }, 'x'] } }).janela,
    { faixas: [{ inicio: '08:00', fim: '12:00', dias: [6] }, {}] });
  assert.deepEqual(pedir({ missao_id: 4, janela: { inicio: '09:00', fim: '18:00', dias: [1, 2] } }).janela, { inicio: '09:00', fim: '18:00', dias: [1, 2] });
  assert.equal(pedir({ missao_id: 'x', janela: {} }).missao_id, '');
  // Pelo 17, o pedido em JSON.
  const r = rodar(no(w19, 'Preparar o pedido').parameters.jsCode, () => null, mk({ pedido: JSON.stringify({ missao_id: 5, janela: { padrao: true } }) }))[0].json;
  assert.equal(r.janela, '{"padrao":true}');
  assert.match(no(w19, 'Leia-me').parameters.content, /DEC-263/);
});

caso('o 74: sem a janela, o pedido vai sem ela; com faixas, as faixas', () => {
  const pedir = b => JSON.parse(rodar(no(w74, 'Preparar o pedido').parameters.jsCode, () => null, mk({ body: b }))[0].json.pedido);
  const cerca = { frentes: [{ negocio: 'rxsync', nicho: 'clinicas', cidade: 'Cidade Exemplo' }], verba_mes: 100, teto_dia: 10, aberturas: { rxsync: ['Oi?'] } };
  assert.equal('janela' in pedir({ acao: 'ligar', cerca }).cerca, false);
  assert.equal('janela' in pedir({ acao: 'ligar', cerca: { ...cerca, janela: {} } }).cerca, false, 'a janela vazia vale a padrão');
  assert.equal('janela' in pedir({ acao: 'ligar', cerca: { ...cerca, janela: { inicio: null, fim: '' } } }).cerca, false, 'a janela nula vale a padrão');
  assert.deepEqual(pedir({ acao: 'ligar', cerca: { ...cerca, janela: { faixas: [{ inicio: '08:00', fim: '19:00', dias: [1, 'x'] }] } } }).cerca.janela,
    { faixas: [{ inicio: '08:00', fim: '19:00', dias: [1] }] });
  assert.deepEqual(pedir({ acao: 'ligar', cerca: { ...cerca, janela: { inicio: '09:00', fim: '18:00' } } }).cerca.janela, { inicio: '09:00', fim: '18:00' });
});

const JEAN = { ML_JEAN_WHATSAPP: '55' + '4899999' + '0000' };
const entender = (comando, campos) => rodar(no(w17, 'Entender a ordem').parameters.jsCode,
  nome => ({ 'Ler a ordem': mk({ texto: 'pega as 30 primeiras e manda' }), 'Ler as instruções': mk({ esperando: null, estado: {} }) })[nome],
  mk({ ok: true, r: { comando, campos: JSON.stringify(campos), resposta: '' } }), JEAN)[0].json;

caso('o 17: a prospecção sem os dias e as horas não pergunta; pela metade, pergunta', () => {
  const base = { quantos: 30, negocio: 'avx', nicho: 'arquitetos', ritmo_prospeccao: { intervalo_min: 10 } };
  const r = entender('prospectar', base);
  assert.equal(r.acao, 'preparar', JSON.stringify(r));
  assert.equal('janela' in JSON.parse(r.campos), false);
  const vazia = entender('prospectar', { ...base, janela: { inicio: '', fim: '' } });
  assert.equal(vazia.acao, 'preparar'); assert.equal('janela' in JSON.parse(vazia.campos), false);
  const nula = entender('prospectar', { ...base, janela: { inicio: null, fim: null, dias: [] } });
  assert.equal(nula.acao, 'preparar', 'a janela nula vale a padrão'); assert.equal('janela' in JSON.parse(nula.campos), false);
  const metade = entender('prospectar', { ...base, janela: { inicio: '09:00' } });
  assert.equal(metade.acao, 'responder'); assert.match(metade.texto, /em que horas começo e paro/);
  assert.equal(entender('prospectar', { ...base, janela: { inicio: '09:00', fim: '17:00' } }).acao, 'preparar');
  assert.match(entender('prospectar', { ...base, negocio: '', ritmo_prospeccao: {} }).texto, /para qual negócio e quanto tempo entre uma mensagem e outra/);
  assert.match(no(w17, 'Montar o pedido').parameters.jsCode, /Sem os dias e as horas, não mande a janela: vale o horário de sempre/);
  assert.match(no(w17, 'Montar o pedido').parameters.jsCode, /\{"padrao": true\} quando ele pede o horário de sempre/);
});

caso('o 17: o "pode" diz o horário de sempre na prospecção e no "mudar janela"', () => {
  const estado = { missoes: [{ id: 5, nome: 'a prospecção dos dentistas', contatos: [] }] };
  const $ = nome => ({ 'Ler as instruções': mk({ estado }), 'Entender a ordem': mk({ sem_emoji: false }) })[nome];
  const pode = (comando, campos) => rodar(no(w17, 'Pedir o pode').parameters.jsCode, $, mk({ o: { ok: true }, comando, campos: JSON.stringify(campos) }))[0].json.texto;
  const prosp = janela => pode('criar_missao', { briefing: { papel: 'prospeccao', negocio: 'avx', em_nome_de: 'a AVX', roteiro: { nicho: 'arquitetos' },
    ritmo_prospeccao: { intervalo_min: 10 }, ...(janela ? { janela } : {}) }, contatos: [{ tipo: 'empresa', nome: 'Estúdio Um', numero: '55119876' + '50031' }], mensagem: 'Oi, tudo bem?' });
  assert.match(prosp(null), new RegExp('com 10 minutos entre uma e outra, no horário de sempre, ' + SEMPRE + '\\. A abertura'));
  assert.match(prosp({ inicio: '09:00', fim: '17:00', dias: [1, 2, 3] }), /, segunda, terça e quarta, das 9h às 17h\. A abertura/);
  assert.match(pode('mudar_janela', { missao_id: 5, janela: { padrao: true } }), new RegExp('^Volto o horário da prospecção dos dentistas para o de sempre, ' + SEMPRE + '\\. Pode\\?$'));
  assert.match(pode('mudar_janela', { missao_id: 5, janela: { inicio: '10:00', fim: '12:00' } }), /^Mudo o horário da prospecção dos dentistas para das 10h às 12h\. Pode\?$/);
  assert.match(pode('mudar_janela', { missao_id: 5, janela: { faixas: [{ inicio: '09:00', fim: '12:00', dias: [6] }] } }), /^Mudo o horário da prospecção dos dentistas para sábado, das 9h às 12h\. Pode\?$/);
  assert.match(no(w17, 'Contar a busca').parameters.jsCode, /o horário é o de sempre, se você não disser outro/);
});

console.log(`A janela padrão: ${n} casos certos.`);
