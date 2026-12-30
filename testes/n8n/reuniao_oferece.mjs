// Teste: a reunião pelos horários livres do Jean (DEC-384, trava 112). O 21 lê os dois horários da
// ml.horarios_para_oferecer e leva ao modelo só o "falado" de até 2 horários válidos, nunca a agenda; o sql/166 não liga
// nenhum touch point e só oferece com a agenda lida (ml.agenda_do_jean_lida) ou com a regra de antes.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/reuniao_oferece.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import vm from 'node:vm';
const w = JSON.parse(fs.readFileSync('n8n/21 - Conversas - Responder.json', 'utf8'));
const no = nome => w.nodes.find(n => n.name === nome);
assert.match(no('Ler o contexto').parameters.query, /ml\.horarios_para_oferecer\(/, 'o 21 não lê os horários');
assert.ok(!/agenda_ocupados|agenda_leitura|reuniao_faixas|reuniao_excecoes/.test(JSON.stringify(w.nodes)), 'o 21 lê a agenda');
const sql = fs.readFileSync('sql/166_horarios_da_agenda.sql', 'utf8');
assert.ok(!/UPDATE\s+ml\.touch_points|INSERT\s+INTO\s+ml\.touch_points/i.test(sql), 'o sql/166 mexe nos touch points');
assert.match(sql, /ml\.agenda_do_jean_lida\(\) AND ml\.entrada_que_oferece_horario/, 'a agenda lida não é exigida');
assert.match(sql, /interval '1 hour'/, 'a leitura de até 1 hora');
// O pedaço do "Montar o pedido" que escolhe o que vai ao modelo.
const c = no('Montar o pedido').parameters.jsCode;
const i = c.indexOf('const hs = '); const j = c.indexOf('const DEPOIS = ');
assert.ok(i > 0 && j > i, 'o pedaço dos horários sumiu');
const rodar = (horarios, iniciativa = false) => vm.runInNewContext(c.slice(i, j) + ';OFERECER',
  { $: () => ({ first: () => ({ json: { horarios } }) }), iniciativa });
const bons = [{ quando: '2099-01-05T09:00', falado: 'segunda, 5/1, às 9h', agenda: 'NÃO VAI' },
  { quando: '2099-01-06T09:30', falado: 'terça, 6/1, às 9h30' }, { quando: '2099-01-07T10:00', falado: 'quarta' }];
const o = rodar(bons);
assert.equal(o.length, 1, 'o bloco da reunião');
assert.match(o[0], /segunda, 5\/1, às 9h ou terça, 6\/1, às 9h30/, 'os dois horários: ' + o[0]);
assert.ok(!/quarta|NÃO VAI/.test(o[0]), 'foi mais que os dois horários: ' + o[0]);
assert.equal(rodar([]).length, 0, 'sem horário, a conversa fica como antes');
assert.equal(rodar(bons, true).length, 0, 'na iniciativa dela, nada de horário');
assert.equal(rodar([{ quando: 'amanhã', falado: 'x' }]).length, 0, 'o horário inválido passou');
console.log('✅ a reunião pelos horários livres: o 21 leva só os dois horários, e o sql/166 não liga nada (DEC-384, trava 112)');
