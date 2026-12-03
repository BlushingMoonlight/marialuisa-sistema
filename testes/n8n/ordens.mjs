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
caso('a segunda passada: os números de verdade, o ajuste da lista, a origem do ajuste, o emoji e o "ficou de lado"', () => {
  const avulso = num => ({ briefing: { tipo_lote: 'recado' }, contatos: [{ tipo: 'pessoa', nome: '', numero: num }], mensagem: 'oi' });
  for (const t of ['manda pro 11 98765-' + '4321 2 vezes', 'às 14:30 11 98765-' + '4321 manda oi', 'manda pro +55 (11) 9 8765 - ' + '4321 oi', 'manda pro 011 98765-' + '4321 oi'])
    assert.equal(entender(t, 'criar_missao', avulso('119876' + '54321')).acao, 'pendente', t);
  assert.equal(entender('manda pro 11 98765\n' + '4321 oi', 'criar_missao', avulso('119876' + '54321')).acao, 'responder', 'juntou duas linhas');
  assert.equal(entender('CPF 123.456.' + '789-01, manda oi', 'criar_missao', avulso('123456' + '78901')).acao, 'responder', 'CPF virou telefone');
  // O ajuste da lista usa o número guardado.
  const g = { comando: 'nao_responder', campos: { acao: 'incluir', numero: '11987650' + '101' } };
  const aj = entender('sim, mas põe o rótulo gráfica', 'nao_responder', { acao: 'incluir', rotulo: 'gráfica' }, g);
  assert.equal(aj.acao, 'pendente', JSON.stringify(aj)); assert.equal(JSON.parse(aj.campos).numero, '11987650' + '101');
  // A origem que a IA inventa no ajuste de um recado avulso não entra.
  const ga = { comando: 'criar_missao', campos: { briefing: { tipo_lote: 'recado' }, contatos: [{ tipo: 'pessoa', nome: '', numero: '11987650' + '101' }], mensagem: 'oi' } };
  const ao = entender('sim, mas fala bom dia', 'criar_missao', { briefing: { tipo_lote: 'recado', origem: 3 }, contatos: [{ contato_id: 5 }], mensagem: 'bom dia' }, ga);
  assert.ok(!('origem' in JSON.parse(ao.campos).briefing), 'a origem vazou: ' + ao.campos);
  // O emoji que a conferência do banco retém sai também ("✓ ★"); a mensagem só de emoji pergunta o texto.
  const em = entender('manda pro 11 99999-' + '1234: ok ✓ ★', 'criar_missao', { ...avulso('119999' + '91234'), mensagem: 'ok ✓ ★' });
  assert.equal(JSON.parse(em.campos).mensagem, 'ok'); assert.equal(em.sem_emoji, true);
  assert.match(entender('manda pro 11 99999-' + '1234: 👍', 'criar_missao', { ...avulso('119999' + '91234'), mensagem: '👍' }).texto, /só com emoji/);
  // "Liguei a secretária" e o "ficou de lado".
  const contar = (ponto, r) => rodar(no('Contar ao Jean'), nome => ({ 'Ver o resultado': mk({ r }), 'Marcar o ponto': mk(ponto) })[nome], mk({ e: {} }))[0].json.texto;
  assert.equal(contar({ comando: '10', pedido: JSON.stringify({ briefing: { papel: 'secretaria' } }) }, { feito: true, comando: 'criar_missao' }), 'Liguei a secretária.');
  assert.match(contar({ comando: '12', pedido: JSON.stringify({ acao: 'pausar' }), descartadas: 1 }, { feito: true, comando: 'pausar_missao' }), /^Pausei a missão\. A ordem que esperava o seu ok ficou de lado/);
});
caso('a lista das conversas da revisão não vai à IA do 17 (DEC-198)', () => {
  const pedido = rodar(no('Montar o pedido'), nome => ({ 'Ler a ordem': mk({ texto: 'como estão as missões?' }),
    'Ler as instruções': mk({ instrucoes: 'x', estado: { missoes: [], conversas: [{ contato_id: 1, recebidas: 3 }] } }) })[nome] || mk({}),
    mk({ instrucoes: 'x', estado: { missoes: [], conversas: [{ contato_id: 1, recebidas: 3 }] } }), JEAN);
  const txt = JSON.stringify(pedido);
  assert.ok(!/"conversas"|recebidas/.test(txt), 'a lista chegou ao pedido');
  assert.ok(/missoes/.test(txt), 'o estado sumiu do pedido');
});
console.log(`Ordens: ${n} casos certos.`);
