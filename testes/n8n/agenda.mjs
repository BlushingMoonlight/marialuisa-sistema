// Teste: a leitura da agenda (o 09, DEC-197, trava 56). Do arquivo iCal sai só o começo e o fim de cada compromisso
// que ocupa: o título, a descrição, o lugar e os convidados nunca saem; o "disponível", o cancelado e o de dia inteiro
// não ocupam; as repetições (com as exceções e as mudanças de uma vez só) e os fusos viram UTC; a falha sai só com o
// tipo. E as regras: o endereço só no 09, só num GET sem credencial, e o 09 não chama a IA. Agendas inventadas.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/agenda.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { perigos } from '../../scripts/regras_n8n.mjs';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const w09 = ler('09 - Sistema - Ler a agenda');
const no = nome => w09.nodes.find(x => x.name === nome).parameters.jsCode;
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, entrada, env = {}) => new Function('$input', '$env', 'require', js)(mk(entrada), env, () => { throw new Error('sem require'); })[0].json;
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

// O dia de Brasília daqui a d dias, como AAAAMMDD (Brasília é UTC-3, sem horário de verão).
const diaSP = d => { const t = new Date(Date.now() - 3 * 3600e3 + d * 86400e3); return t.toISOString().slice(0, 10).replace(/-/g, ''); };
const iso = (d, h, m = 0) => { const s = diaSP(d); return new Date(Date.UTC(+s.slice(0, 4), +s.slice(4, 6) - 1, +s.slice(6, 8), h + 3, m)).toISOString(); };
const cal = (...evs) => ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Teste//PT', ...evs.flatMap(e => ['BEGIN:VEVENT', ...e, 'END:VEVENT']), 'END:VCALENDAR'].join('\r\n');
const ocupados = ics => { const r = rodar(no('Tirar só os ocupados'), { data: ics }); assert.equal(r.leu, true); return JSON.parse(r.ocupados); };

caso('o compromisso simples, no fuso de Brasília, em UTC, e nada além do começo e do fim', () => {
  const ics = cal(['UID:a1', 'SUMMARY:Reunião secreta com a Clínica Exemplo', 'DESCRIPTION:Falar do contrato', 'LOCATION:Rua Inventada 100',
    'ATTENDEE;CN=Fulana:mailto:fulana@exemplo.invalido', 'DTSTART;TZID=America/Sao_Paulo:' + diaSP(2) + 'T100000',
    'DTEND;TZID=America/Sao_Paulo:' + diaSP(2) + 'T110000']);
  const r = rodar(no('Tirar só os ocupados'), { data: ics });
  assert.deepEqual(JSON.parse(r.ocupados), [{ inicio: iso(2, 10), fim: iso(2, 11) }]);
  assert.doesNotMatch(JSON.stringify(r), /secreta|Exemplo|contrato|Inventada|Fulana|exemplo\.invalido/);
  assert.deepEqual(Object.keys(JSON.parse(r.ocupados)[0]).sort(), ['fim', 'inicio']);
});
caso('o "disponível", o cancelado e o de dia inteiro não ocupam; o antigo e o de depois de 31 dias ficam de fora', () => {
  const o = ocupados(cal(
    ['UID:b1', 'TRANSP:TRANSPARENT', 'DTSTART;TZID=America/Sao_Paulo:' + diaSP(2) + 'T090000', 'DTEND;TZID=America/Sao_Paulo:' + diaSP(2) + 'T100000'],
    ['UID:b2', 'STATUS:CANCELLED', 'DTSTART;TZID=America/Sao_Paulo:' + diaSP(2) + 'T140000', 'DTEND;TZID=America/Sao_Paulo:' + diaSP(2) + 'T150000'],
    ['UID:b3', 'DTSTART;VALUE=DATE:' + diaSP(3), 'DTEND;VALUE=DATE:' + diaSP(4)],
    ['UID:b4', 'DTSTART;TZID=America/Sao_Paulo:' + diaSP(-5) + 'T100000', 'DTEND;TZID=America/Sao_Paulo:' + diaSP(-5) + 'T110000'],
    ['UID:b5', 'DTSTART;TZID=America/Sao_Paulo:' + diaSP(40) + 'T100000', 'DTEND;TZID=America/Sao_Paulo:' + diaSP(40) + 'T110000'],
    ['UID:b6', 'DTSTART:' + diaSP(5) + 'T150000Z', 'DURATION:PT1H30M']));
  assert.deepEqual(o, [{ inicio: iso(5, 12), fim: iso(5, 13, 30) }]);
});
caso('o compromisso longo (uma viagem de 9 dias) ocupa inteiro, em pedaços de até 7 dias', () => {
  const o = ocupados(cal(['UID:v1', 'DTSTART;TZID=America/Sao_Paulo:' + diaSP(3) + 'T080000', 'DTEND;TZID=America/Sao_Paulo:' + diaSP(12) + 'T080000']));
  assert.deepEqual(o, [{ inicio: iso(3, 8), fim: iso(10, 8) }, { inicio: iso(10, 8), fim: iso(12, 8) }]);
  // O que começou antes da janela entra cortado no começo dela.
  const o2 = ocupados(cal(['UID:v2', 'DTSTART:' + diaSP(-5) + 'T120000Z', 'DTEND:' + diaSP(2) + 'T120000Z']));
  assert.equal(o2.length, 1); assert.ok(Date.parse(o2[0].inicio) >= Date.now() - 86400e3 - 5000 && o2[0].fim === new Date(Date.UTC(+diaSP(2).slice(0, 4), +diaSP(2).slice(4, 6) - 1, +diaSP(2).slice(6, 8), 12)).toISOString());
});
caso('o fuso de outro lugar vira UTC, e a linha dobrada volta a ser uma', () => {
  const o = ocupados(cal(['UID:c1', 'DTSTART;TZID=America/New_Yo', ' rk:' + diaSP(6) + 'T090000', 'DTEND;TZID=America/New_York:' + diaSP(6) + 'T100000']));
  assert.equal(o.length, 1);
  const h = new Date(o[0].inicio).getUTCHours();
  assert.ok(h === 13 || h === 14, 'Nova York: ' + o[0].inicio);
  assert.equal(new Date(o[0].fim) - new Date(o[0].inicio), 3600e3);
});
// As repetições que outros programas de agenda escrevem (DEC-655), com datas fixas, e o relógio parado em 01/01/2027.
const emJaneiro = (inicio, regra, extra = []) => {
  const T = Date.parse('2027-01-01T12:00:00Z'), D = Date;
  globalThis.Date = class extends D { constructor(...a) { if (a.length) super(...a); else super(T); } static now() { return T; } };
  try { return ocupados(cal(['UID:j1', 'DTSTART;TZID=America/Sao_Paulo:' + inicio + 'T100000', 'DURATION:PT1H', 'RRULE:' + regra, ...extra])).map(x => x.inicio.slice(0, 10)); } finally { globalThis.Date = D; }
};
caso('de 2 em 2 semanas, com o domingo: a semana começa no WKST, e na segunda sem ele', () => {
  assert.deepEqual(emJaneiro('20261221', 'FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,SU'), ['2027-01-04', '2027-01-10', '2027-01-18', '2027-01-24']);
  assert.deepEqual(emJaneiro('20261221', 'FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,SU;WKST=SU'), ['2027-01-03', '2027-01-04', '2027-01-17', '2027-01-18', '2027-01-31']);
});
caso('a 2ª segunda, o último dia útil e a sexta-feira 13 ocupam só o dia certo, e a data a mais ocupa', () => {
  assert.deepEqual(emJaneiro('20260914', 'FREQ=MONTHLY;BYDAY=MO;BYSETPOS=2'), ['2027-01-11']);
  assert.deepEqual(emJaneiro('20260831', 'FREQ=MONTHLY;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=-1;COUNT=12'), ['2026-12-31', '2027-01-29']);
  assert.deepEqual(emJaneiro('20261113', 'FREQ=MONTHLY;BYDAY=FR;BYMONTHDAY=13'), []);
  assert.deepEqual(emJaneiro('20260914', 'FREQ=MONTHLY;BYDAY=MO;BYSETPOS=2', ['RDATE;TZID=America/Sao_Paulo:20270120T100000']), ['2027-01-11', '2027-01-20']);
});
caso('a repetição semanal de anos atrás, com a exceção e a mudança de uma vez só', () => {
  // Toda semana, no mesmo dia da semana de daqui a 7 dias, às 8h, desde 2 anos atrás.
  const inicio = diaSP(7 - 728);
  const o = ocupados(cal(
    ['UID:d1', 'DTSTART;TZID=America/Sao_Paulo:' + inicio + 'T080000', 'DTEND;TZID=America/Sao_Paulo:' + inicio + 'T083000',
      'RRULE:FREQ=WEEKLY', 'EXDATE;TZID=America/Sao_Paulo:' + diaSP(14) + 'T080000'],
    ['UID:d1', 'RECURRENCE-ID;TZID=America/Sao_Paulo:' + diaSP(21) + 'T080000', 'DTSTART;TZID=America/Sao_Paulo:' + diaSP(21) + 'T160000',
      'DTEND;TZID=America/Sao_Paulo:' + diaSP(21) + 'T163000']));
  const comecos = o.map(x => x.inicio);
  assert.ok(comecos.includes(iso(7, 8)), 'a de daqui a 7 dias');
  assert.ok(!comecos.includes(iso(14, 8)), 'a exceção entrou');
  assert.ok(!comecos.includes(iso(21, 8)) && comecos.includes(iso(21, 16)), 'a mudança de uma vez só');
  assert.ok(comecos.includes(iso(28, 8)), 'a de daqui a 28 dias');
});
caso('a repetição diária de 10 anos atrás chega à janela; a de COUNT acabada e a de UNTIL passado, não', () => {
  const o = ocupados(cal(
    ['UID:e1', 'DTSTART;TZID=America/Sao_Paulo:' + diaSP(-3650) + 'T070000', 'DTEND;TZID=America/Sao_Paulo:' + diaSP(-3650) + 'T073000', 'RRULE:FREQ=DAILY;BYDAY=MO,TU,WE,TH,FR'],
    ['UID:e2', 'DTSTART;TZID=America/Sao_Paulo:' + diaSP(-30) + 'T120000', 'DTEND;TZID=America/Sao_Paulo:' + diaSP(-30) + 'T130000', 'RRULE:FREQ=DAILY;COUNT=5'],
    ['UID:e3', 'DTSTART;TZID=America/Sao_Paulo:' + diaSP(-30) + 'T170000', 'DTEND;TZID=America/Sao_Paulo:' + diaSP(-30) + 'T180000', 'RRULE:FREQ=DAILY;UNTIL=' + diaSP(-10) + 'T235959Z']));
  assert.ok(o.length >= 20 && o.length <= 24, 'os dias úteis da janela: ' + o.length);
  assert.ok(o.every(x => new Date(x.inicio).getUTCHours() === 10), 'só a das 7h');
  assert.ok(o.every(x => { const d = new Date(new Date(x.inicio) - 3 * 3600e3).getUTCDay(); return d >= 1 && d <= 5; }), 'caiu no fim de semana');
});
caso('a mensal no n-ésimo dia da semana (como 2TU) e a mensal no dia do mês, sem depender da data de hoje', () => {
  // As regras saem de um dia da janela (até o dia 28, para a regra existir em todo mês) e começam 2 anos antes,
  // no mesmo padrão: a ocorrência desse dia tem de aparecer, e todas as outras seguem o padrão.
  const dt = s => new Date(Date.UTC(+s.slice(0, 4), +s.slice(4, 6) - 1, +s.slice(6, 8)));
  const aaaammdd = t => t.toISOString().slice(0, 10).replace(/-/g, '');
  const dDia = [3, 4, 5, 6, 7, 8, 9, 10].find(d => dt(diaSP(d)).getUTCDate() <= 28);
  const alvo = dt(diaSP(dDia)), semana = Math.ceil(alvo.getUTCDate() / 7), dSem = alvo.getUTCDay();
  const SIGLA = ['SU', 'MO', 'TU', 'WE', 'TH', 'FR', 'SA'][dSem];
  const nEsimo = (ano, mes) => { const p = new Date(Date.UTC(ano, mes, 1)); return new Date(Date.UTC(ano, mes, 1 + ((dSem - p.getUTCDay() + 7) % 7) + 7 * (semana - 1))); };
  const ini1 = aaaammdd(nEsimo(alvo.getUTCFullYear() - 2, alvo.getUTCMonth()));
  const ini2 = aaaammdd(new Date(Date.UTC(alvo.getUTCFullYear() - 2, alvo.getUTCMonth(), alvo.getUTCDate())));
  const o = ocupados(cal(
    ['UID:f1', 'DTSTART;TZID=America/Sao_Paulo:' + ini1 + 'T100000', 'DTEND;TZID=America/Sao_Paulo:' + ini1 + 'T110000', 'RRULE:FREQ=MONTHLY;BYDAY=' + semana + SIGLA],
    ['UID:f2', 'DTSTART;TZID=America/Sao_Paulo:' + ini2 + 'T150000', 'DTEND;TZID=America/Sao_Paulo:' + ini2 + 'T160000', 'RRULE:FREQ=MONTHLY']));
  const local = x => new Date(new Date(x.inicio) - 3 * 3600e3);
  const nEs = o.filter(x => new Date(x.inicio).getUTCHours() === 13);
  const doMes = o.filter(x => new Date(x.inicio).getUTCHours() === 18);
  assert.ok(nEs.some(x => x.inicio === iso(dDia, 10)), 'o ' + semana + SIGLA + ' de daqui a ' + dDia + ' dias: ' + JSON.stringify(nEs));
  assert.ok(nEs.every(x => { const t = local(x); return t.getUTCDay() === dSem && Math.ceil(t.getUTCDate() / 7) === semana; }), 'fora do padrão: ' + JSON.stringify(nEs));
  assert.ok(doMes.some(x => x.inicio === iso(dDia, 15)), 'o dia ' + alvo.getUTCDate() + ': ' + JSON.stringify(doMes));
  assert.ok(doMes.every(x => local(x).getUTCDate() === alvo.getUTCDate()), 'fora do dia do mês: ' + JSON.stringify(doMes));
});
caso('a falha sai só com o tipo, nunca o endereço nem a mensagem', () => {
  const r = rodar(no('Tirar só os ocupados'), { error: { message: 'Request failed https://calendar.google.com/calendar/ical/x/private-abc/basic.ics', httpCode: '404' } });
  assert.deepEqual(r, { leu: false, tipo: 'http 404' });
  assert.deepEqual(rodar(no('Tirar só os ocupados'), { data: '<html>entre na sua conta</html>' }), { leu: false, tipo: 'sem calendario' });
  assert.deepEqual(rodar(no('Tirar só os ocupados'), { error: { message: 'timeout' } }), { leu: false, tipo: 'sem resposta' });
});
caso('o endereço: só a variável, conferida; o endereço inteiro colado também vale', () => {
  const meio = 'jean%40exemplo.invalido/private-' + 'a1b2c3d4e5f6a7b8c9d0';
  assert.deepEqual(rodar(no('Montar o endereço'), {}, {}), { estado: 'sem' });
  assert.deepEqual(rodar(no('Montar o endereço'), {}, { ML_AGENDA_ICAL: meio }), { estado: 'ler', meio });
  assert.deepEqual(rodar(no('Montar o endereço'), {}, { ML_AGENDA_ICAL: ' https://calendar.google.com/calendar/ical/' + meio + '/basic.ics ' }), { estado: 'ler', meio });
  for (const v of ['https://outro.invalido/' + meio + '/basic.ics', meio + '/../x', 'jean/public/basic', meio + '?x=1'])
    assert.equal(rodar(no('Montar o endereço'), {}, { ML_AGENDA_ICAL: v }).estado, 'invalido', v);
  const http = w09.nodes.find(x => x.name === 'Ler a agenda');
  assert.equal(http.parameters.url, '=https://calendar.google.com/calendar/ical/{{ $json.meio }}/basic.ics');
  assert.equal(http.credentials, undefined);
});
caso('as regras: o endereço só no 09, sem credencial, e o 09 não chama a IA nem outro endereço', () => {
  assert.deepEqual(perigos(w09), []);
  const copia = () => JSON.parse(JSON.stringify(w09));
  const outro = ler('61 - CRM - Retornos');
  outro.nodes.push({ name: 'Ler', type: 'n8n-nodes-base.httpRequest', parameters: { method: 'GET', url: 'https://calendar.google.com/calendar/ical/x/basic.ics' } });
  assert.ok(perigos(outro).some(p => /fora do 09/.test(p)), 'a agenda fora do 09');
  const env = ler('61 - CRM - Retornos');
  env.nodes.push({ name: 'Ler', type: 'n8n-nodes-base.code', parameters: { jsCode: 'return [{json:{v:$env.ML_AGENDA_ICAL}}]' } });
  assert.ok(perigos(env).some(p => /endereço da agenda/.test(p)), 'a variável fora do 09');
  const ia = copia(); ia.nodes.find(x => x.name === 'Avisar o Jean').parameters.workflowId.value = 'nome:06 - Sistema - Perguntar à IA';
  assert.ok(perigos(ia).some(p => /que não o 30/.test(p)), 'o 09 chamou a IA');
  const cred = copia(); cred.nodes.find(x => x.name === 'Ler a agenda').credentials = { httpHeaderAuth: { id: 'x', name: 'Outra' } };
  assert.ok(perigos(cred).some(p => /sem credencial|outra credencial/.test(p)), 'o GET com credencial');
  const post = copia(); post.nodes.find(x => x.name === 'Ler a agenda').parameters.method = 'POST';
  assert.ok(perigos(post).some(p => /sem credencial/.test(p)), 'o POST');
  const fora = copia(); fora.nodes.push({ name: 'Mandar', type: 'n8n-nodes-base.httpRequest', parameters: { method: 'POST', url: 'https://api.resend.com/emails' } });
  assert.ok(perigos(fora).some(p => /outro endereço/.test(p)), 'o 09 mandou para fora');
  const proxy = copia(); proxy.nodes.find(x => x.name === 'Ler a agenda').parameters.options.proxy = 'meu-servidor.invalido:8080';
  assert.ok(perigos(proxy).some(p => /sem credencial/.test(p)), 'o proxy');
  const api = copia(); api.nodes.find(x => x.name === 'Ler a agenda').parameters.url = '=https://www.googleapis.com/calendar/v3/{{ $json.meio }}';
  assert.ok(perigos(api).length > 0, 'a API do Google');
});
const w21 = ler('21 - Conversas - Responder');
const no21 = nome => w21.nodes.find(x => x.name === nome);
const escolher = (r, hor, modo = '') => new Function('$', '$input', no21('Escolher a resposta do horário').parameters.jsCode)(
  nome => ({ 'A IA respondeu?': mk({ ok: true, r }), 'Receber o pedido': mk({ modo }) })[nome], mk({ hor }))[0].json;
const R = { resposta: 'Ótimo, vou confirmar com o Jean e já te aviso', horario_pedido: '2026-12-10T10:00',
  resposta_ocupado: 'Nesse horário o Jean não consegue, [HORARIO] fica bom pra você?', resposta_sem_horario: 'Esse não dá, que outro dia fica bom?' };
caso('o 21: a IA escreve as três respostas, e o servidor escolhe pela agenda, sem a IA ver a agenda', () => {
  let x = escolher(R, { resultado: 'livre', horario: '2026-12-10T10:00', falado: 'quinta, 10/12, às 10h' });
  assert.equal(x.r.resposta, R.resposta); assert.equal(x.reservar, '2026-12-10T10:00');
  assert.ok(!('resposta_ocupado' in x.r) && !('resposta_sem_horario' in x.r), 'as outras respostas seguiram');
  x = escolher(R, { resultado: 'ocupado', sugestao: '2026-12-10T11:00', sugestao_falada: 'quinta, 10/12, às 11h' });
  assert.equal(x.r.resposta, 'Nesse horário o Jean não consegue, quinta, 10/12, às 11h fica bom pra você?'); assert.equal(x.reservar, '');
  for (const res of ['ocupado', 'reservado', 'fora', 'passado', 'invalido'])
    assert.equal(escolher(R, { resultado: res, sugestao: null, sugestao_falada: null }).r.resposta, R.resposta_sem_horario, res);
  // Sem o [HORARIO] na resposta do ocupado, ou com ele sobrando, vai a pergunta de outro horário; nunca o [HORARIO].
  assert.equal(escolher({ ...R, resposta_ocupado: 'Não dá' }, { resultado: 'ocupado', sugestao_falada: 'quinta, 10/12, às 11h' }).r.resposta, R.resposta_sem_horario);
  x = escolher({ ...R, resposta: 'Vou ver [HORARIO]' }, { resultado: 'livre' });
  assert.doesNotMatch(x.r.resposta, /\[HORARIO\]/); assert.equal(x.reservar, '');
  assert.match(escolher({ ...R, resposta_sem_horario: '' }, { resultado: 'fora' }).r.resposta, /que outro dia e horário/);
  // A ficha só vai com o horário livre (trava 32): o que não deu não vira ficha nem reunião.
  const F = { ...R, ficha_dor: 'a dor', ficha_orcamento: '', ficha_quem_decide: 'a dona', ficha_objecoes: '', ficha_proximo_passo: 'quinta às 10h' };
  assert.equal(escolher(F, { resultado: 'livre' }).r.ficha_proximo_passo, 'quinta às 10h');
  for (const res of ['ocupado', 'reservado', 'fora', 'passado', 'invalido']) {
    x = escolher(F, { resultado: res, sugestao_falada: 'quinta, 10/12, às 11h' });
    assert.ok(['ficha_dor', 'ficha_quem_decide', 'ficha_proximo_passo'].every(c => x.r[c] === ''), 'a ficha seguiu no ' + res);
  }
  assert.equal(escolher({ ...F, resposta: 'Vou ver [HORARIO]' }, { resultado: 'livre' }).r.ficha_proximo_passo, '', 'a ficha seguiu com o [HORARIO]');
  // No retorno, nada é conferido nem reservado, e a ficha não vai.
  x = escolher(F, undefined, 'retorno');
  assert.equal(x.r.horario_pedido, ''); assert.equal(x.reservar, ''); assert.equal(x.r.ficha_proximo_passo, '');
  // Sem horário pedido (o servidor não conferiu), nada muda.
  x = escolher({ resposta: 'Oi', horario_pedido: '' }, null);
  assert.equal(x.r.resposta, 'Oi'); assert.equal(x.reservar, '');
});
caso('o 21: a conferência só no pedido de horário, nunca no retorno, e a reserva só com a resposta gravada', () => {
  const c = no21('Conferir o horário').parameters;
  const params = (modo, hp) => new Function('$', '$json', 'return ' + c.options.queryReplacement.replace(/^=\{\{/, '').replace(/\}\}$/, ''))(
    // O pedido de horário vem do item da IA pelo nome do nó (DEC-481: o "É resposta automática?" fica no meio).
    nome => mk(nome === 'Receber o pedido' ? { modo } : nome === 'A IA respondeu?' ? { r: { horario_pedido: hp } } : { contato_id: '7' }), {});
  assert.deepEqual(params('responder', '2026-12-10T10:00'), ['7', '2026-12-10T10:00']);
  assert.deepEqual(params('retorno', '2026-12-10T10:00'), ['7', '']);
  assert.match(c.query, /CASE WHEN \$2 <> '' THEN ml\.conferir_horario/);
  const g = no21('Gravar a resposta').parameters.query;
  assert.match(g, /CASE WHEN num_nulls\(ind2\.ind\) >= 0 AND \(g\.g->>'ok'\)::boolean AND \$32 <> '' AND btrim\(\$3\) <> '' THEN ml\.reservar_horario\(\$2::bigint, \$32\)/, 'a reserva sem a resposta');
  assert.deepEqual(w21.connections['Juntar o pedido de reunião'].main[0].map(x => x.node).filter(x => x === 'Avisar a reserva?'), ['Avisar a reserva?']);
  assert.equal(no21('Avisar a reserva').parameters.workflowId.value, 'nome:30 - Avisos - Avisar o Jean');
  // A agenda e a disponibilidade nunca vão à IA: o pedido não cita as tabelas nem as funções dela.
  assert.doesNotMatch(no21('Montar o pedido').parameters.jsCode, /agenda_ocupados|reuniao_config|conferir_horario/);
});
caso('o 30: os avisos da reunião, com o número do lote, do vencimento e da agenda sem ler', () => {
  const w30 = ler('30 - Avisos - Avisar o Jean');
  const montar = (evento, detalhe) => new Function('$', '$input', w30.nodes.find(x => x.name === 'Montar o aviso').parameters.jsCode)(
    nome => mk({ evento, missao_id: '5', detalhe }), mk({ nome: 'a prospecção de clínicas' }))[0].json;
  let a = montar('reuniao', 'Clínica Exemplo pediu uma reunião quinta, 10/12, às 10h. Reservei esse horário. A mensagem de confirmação, que só sai com o seu ok, é esta, Tudo certo, o Jean confirmou quinta, 10/12, às 10h. Até lá (o lote 42)');
  assert.match(a.texto, /^Na prospecção de clínicas, Clínica Exemplo pediu uma reunião quinta, 10\/12, às 10h\./);
  assert.match(a.texto, /me diga que aprova o lote 42, aqui ou no Projeto/);
  assert.match(a.texto, /Sem resposta em 2 dias úteis, a reserva cai/);
  a = montar('reuniao', 'Clínica Exemplo pediu uma reunião quinta, 10/12, às 10h, mas esse horário acabou de ficar ocupado. Eu disse que confirmava com você');
  assert.doesNotMatch(a.texto, /aprova o lote/); assert.match(a.texto, /me peça um recado/);
  assert.match(montar('reuniao_vencida', 'Clínica Exemplo pediu uma reunião quinta, 10/12, às 10h').texto, /a reserva caiu, sem a confirmação/);
  a = montar('agenda_sem_ler', 'http 404');
  assert.match(a.texto, /Faz mais de 6 horas que não consigo ler a sua agenda\. Enquanto isso/);
  assert.doesNotMatch(a.texto, /calendar|https|404|Dokploy/);
});
console.log(`Agenda: ${n} casos certos.`);
