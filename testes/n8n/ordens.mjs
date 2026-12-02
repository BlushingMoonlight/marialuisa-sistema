// Teste: a revisão ampla, as ordens do Jean (DEC-147). Pergunta não confirma; "ver", "ir" e "faz" soltos não são sim;
// o recado avulso e a lista só com o número que o Jean escreveu, com o DDD; o ajuste do recado avulso; o contato que não
// está no estado; o "pode" com o final; o emoji fora antes do "pode". Roda na Action "Conferir n8n e SQL" e no
// computador: node testes/n8n/ordens.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)');
const no = nome => w17.nodes.find(x => x.name === nome).parameters.jsCode;
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input, $env = {}) => new Function('$', '$input', '$env', js)($, $input, $env);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const ler17 = texto => rodar(no('Ler a ordem'), () => null, mk({ texto, tipo: 'texto', encaminhado: 'false' }))[0].json;
caso('pergunta não confirma; "ver", "ir", "lá" e "faz" soltos não são sim', () => {
  for (const t of ['sim?', 'pode?', 'vai mandar?', 'confirma?', 'pode ver isso?', 'tá certo isso?', 'certo?', 'ok?']) assert.notEqual(ler17(t).acao, 'confirmar', t);
  for (const t of ['vai lá ver', 'pode ver isso']) assert.notEqual(ler17(t).acao, 'confirmar', t);
  for (const t of ['sim', 'pode', 'manda ver', 'pode ir', 'ok', 'beleza, pode mandar', 'sim por favor']) assert.equal(ler17(t).acao, 'confirmar', t);
  assert.equal(ler17('sim?').acao, 'ajustar');
});
const JEAN = { ML_JEAN_WHATSAPP: '55' + '4899999' + '0000' };
const entender = (texto, comando, campos, esperando = null, estado = {}) => rodar(no('Entender a ordem'),
  nome => ({ 'Ler a ordem': mk({ texto }), 'Ler as instruções': mk({ esperando, estado }) })[nome],
  mk({ ok: true, r: { comando, campos: JSON.stringify(campos), resposta: '' } }), JEAN)[0].json;
caso('o recado avulso só com o número escrito pelo Jean, com o DDD', () => {
  const avulso = num => ({ briefing: { tipo_lote: 'recado' }, contatos: [{ tipo: 'pessoa', nome: '', numero: num }], mensagem: 'oi' });
  assert.equal(entender('manda pro 99999-' + '1234 dizendo oi', 'criar_missao', avulso('55119999' + '91234')).acao, 'responder', 'a IA completou o DDD');
  assert.equal(entender('manda pro 11 99999-' + '1234 dizendo oi', 'criar_missao', avulso('55119999' + '91234')).acao, 'pendente');
  assert.equal(entender('dia 12/03 às 14:30, sala 12, manda oi', 'criar_missao', avulso('120314' + '3012')).acao, 'responder', 'juntou dígitos soltos');
});
caso('a lista "não responde" só com o número que o Jean escreveu', () => {
  assert.equal(entender('não responde mais o cara da gráfica', 'nao_responder', { acao: 'incluir', numero: '11987650' + '101' }).acao, 'responder');
  assert.equal(entender('não responde mais o 11 98765-' + '0101', 'nao_responder', { acao: 'incluir', numero: '11987650' + '101' }).acao, 'pendente');
});
caso('o ajuste do recado avulso usa o número guardado e diz que a de antes continua', () => {
  const g = { comando: 'criar_missao', campos: { briefing: { tipo_lote: 'recado' }, contatos: [{ tipo: 'pessoa', nome: '', numero: '11987650' + '101' }], mensagem: 'oi' } };
  const r = entender('sim, mas fala bom dia antes', 'criar_missao', { briefing: { tipo_lote: 'recado' }, mensagem: 'bom dia, oi' }, g);
  assert.equal(r.acao, 'pendente', JSON.stringify(r)); assert.equal(JSON.parse(r.campos).contatos[0].numero, '11987650' + '101');
});
caso('o recado a quem não está no estado não espera o "pode"', () => {
  const r = entender('diz à Maria que ficou quinta', 'criar_missao', { briefing: { origem: 3, tipo_lote: 'recado' }, contatos: [{ contato_id: 77 }], mensagem: 'ficou quinta' }, null, { missoes: [{ id: 3, contatos: [{ contato_id: 5 }] }] });
  assert.equal(r.acao, 'responder'); assert.match(r.texto, /Não achei esse contato/);
});
caso('o emoji sai antes do "pode", e o "pode" diz', () => {
  const r = entender('manda pro 11 99999-' + '1234: oi 😀 tudo bem', 'criar_missao', { briefing: { tipo_lote: 'recado' }, contatos: [{ tipo: 'pessoa', nome: '', numero: '119999' + '91234' }], mensagem: 'oi 😀 tudo bem' });
  assert.equal(JSON.parse(r.campos).mensagem, 'oi tudo bem'); assert.equal(r.sem_emoji, true);
});
caso('o "pode" mostra o final do contato do estado e o DDD do número novo', () => {
  const estado = { missoes: [{ id: 3, contatos: [{ contato_id: 5, nome: 'Maria', final_numero: '0101' }] }] };
  const pode = (comando, campos) => rodar(no('Pedir o pode'), nome => ({ 'Ler as instruções': mk({ estado }), 'Entender a ordem': mk({ sem_emoji: false }) })[nome], mk({ o: { ok: true }, comando, campos: JSON.stringify(campos) }))[0].json.texto;
  assert.match(pode('criar_missao', { briefing: { origem: 3, tipo_lote: 'recado' }, contatos: [{ contato_id: 5 }], mensagem: 'ficou quinta' }), /Mando para Maria \(final 0101\)/);
  assert.match(pode('nao_responder', { acao: 'incluir', numero: '11987650' + '101' }), /o número de DDD 11 que termina em 0101/);
});
caso('o ajuste que vira outro comando descarta a ordem que esperava', () => {
  const r = entender('sim, mas pausa a missão antes', 'pausar_missao', { missao_id: 3, acao: 'pausar' }, { comando: 'criar_missao', campos: { briefing: {} } });
  assert.equal(r.acao, 'rodar'); assert.equal(r.descartar, true);
  assert.match(w17.nodes.find(x => x.name === 'Marcar o ponto').parameters.query, /descartar_pendentes/);
});
console.log(`Ordens: ${n} casos certos.`);
