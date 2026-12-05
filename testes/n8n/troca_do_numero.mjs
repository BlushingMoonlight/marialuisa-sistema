// Teste: a troca do número no n8n (DEC-261; travas 12, 17 e 78). O 25 é o único lugar com os nomes das instâncias:
// fala com a ativa do banco, só pelas rotas da instância e com o token dela; a falha da Evolution volta como
// evolucao_falhou, e quem chama segue o caminho de falha dele; a reserva, sem credencial, não chama nada. O 04, o 07,
// o 17, o 20, o 22 e o 30 passam pelo 25; o 04 confere a troca aberta; o 82 é o comando da lista fechada. Dados
// inventados. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/troca_do_numero.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const liga = (w, de, saida = 0) => ((w.connections[de] || {}).main || [])[saida]?.map(c => c.node) || [];
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, nos, entrada) => new Function('$', '$input', js)(n => nos[n], { first: () => ({ json: entrada }), all: () => (Array.isArray(entrada) ? entrada : [entrada]).map(json => ({ json })) });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w25 = ler('25 - Conversas - Falar com a Evolution'), w04 = ler('04 - Sistema - Vigiar o número');
const w82 = ler('82 - Empresa - Trocar o número');
const montar = (pedido, ativa) => rodar(no(w25, 'Montar a chamada').parameters.jsCode, { 'Receber o pedido': mk(pedido) }, { ativa })[0].json;
const N = '5511934560' + '999';
const BASE = 'https://ml-evolutionapi-7ab61e-187-127-49-110.sslip.io/';

caso('o 25: a instância ativa vem do banco, e os nomes ficam só nele', () => {
  assert.match(no(w25, 'Ler a instância ativa').parameters.query, /SELECT ml\.instancia_ativa\(\) AS ativa;/);
  assert.equal(montar({ acao: 'enviar_texto', lado: 'ativa', corpo: '{"number":"1","text":"oi"}' }, 'principal').caminho, 'message/sendText/maria-luisa');
  assert.equal(montar({ acao: 'enviar_texto', lado: 'ativa', corpo: '{}' }, 'reserva').lado, 'reserva');
  assert.equal(montar({ acao: 'estado', lado: 'reserva', corpo: '{}' }, 'principal').caminho, 'instance/connectionState/maria-luisa-reserva');
  assert.equal(montar({ acao: 'estado', lado: 'principal', corpo: '{}' }, 'reserva').caminho, 'instance/connectionState/maria-luisa');
  const m = montar({ acao: 'enviar_midia', lado: 'ativa', corpo: '{"media":"JVBE"}' }, 'principal');
  assert.equal(m.metodo, 'POST'); assert.equal(m.tempo, 120000); assert.equal(m.corpo, '{"media":"JVBE"}');
  assert.equal(montar({ acao: 'estado', lado: 'ativa', corpo: '{}' }, 'principal').corpo, '');
  assert.throws(() => montar({ acao: 'logout', lado: 'ativa', corpo: '{}' }, 'principal'), /desconhecida/);
  // Nenhum outro workflow escreve o nome da instância nem o endereço da Evolution (o 20 só confere quem mandou).
  for (const f of fs.readdirSync('n8n').filter(x => x.endsWith('.json') && !/^(25|20) /.test(x))) {
    const s = fs.readFileSync('n8n/' + f, 'utf8');
    assert.ok(!/evolutionapi|maria-luisa(?!@)/.test(s), f + ' ainda fala com a Evolution direto');
  }
});
caso('o 25: o código de pareamento só com o número do chip, que vai só à Evolution', () => {
  assert.equal(montar({ acao: 'conectar', lado: 'reserva', corpo: JSON.stringify({ numero: N }) }, 'principal').caminho,
    'instance/connect/maria-luisa-reserva?number=' + N);
  assert.equal(montar({ acao: 'conectar', lado: 'reserva', corpo: '{"numero":"55; rm"}' }, 'principal').caminho, 'instance/connect/maria-luisa-reserva');
});
caso('o 25: a principal pelo token dela e o endereço fixo; a reserva, sem credencial, não chama nada', () => {
  for (const nome of ['Mandar pela principal', 'Perguntar à principal']) {
    const h = no(w25, nome);
    assert.equal(h.parameters.url, '=' + BASE + '{{ $json.caminho }}');
    assert.deepEqual(h.credentials, { httpHeaderAuth: { id: 'MABE8Sna1oYIz2zJ', name: 'Evolution (instância maria-luisa)' } });
    assert.equal(h.onError, 'continueErrorOutput'); assert.deepEqual(liga(w25, nome, 1), ['Devolver a falha']);
  }
  assert.deepEqual(liga(w25, 'Pela principal?', 1), ['Sem a reserva']);
  const r = rodar(no(w25, 'Sem a reserva').parameters.jsCode, {}, {})[0].json;
  assert.equal(r.evolucao_falhou, true); assert.equal(r.error.code, 'sem_reserva');
  const f = rodar(no(w25, 'Devolver a falha').parameters.jsCode, {}, { error: { code: 'ECONNRESET', message: 'x' } })[0].json;
  assert.deepEqual(f, { evolucao_falhou: true, error: { code: 'ECONNRESET', message: 'x' } });
  assert.equal(w25.settings.availableInMCP, false);
});
caso('os seis passam pelo 25, e a falha segue o caminho de antes', () => {
  const chamada = (wf, nome, acao) => {
    const x = no(ler(wf), nome);
    assert.equal(x.parameters.workflowId.value, 'nome:25 - Conversas - Falar com a Evolution', wf);
    assert.equal(x.parameters.workflowInputs.value.acao, `={{ '${acao}' }}`, wf);
  };
  chamada('04 - Sistema - Vigiar o número', 'Perguntar à Evolution (25)', 'estado');
  chamada('07 - Sistema - Buscar empresas', 'Conferir o WhatsApp (25)', 'numeros');
  chamada('17 - Comandos - Ordens do Jean (WhatsApp)', 'Mandar ao Jean (25)', 'enviar_texto');
  chamada('20 - Conversas - Receber mensagem', 'Mandar a confirmação (25)', 'enviar_texto');
  chamada('22 - Conversas - Enviar', 'Mandar pelo WhatsApp (25)', 'enviar_texto');
  chamada('22 - Conversas - Enviar', 'Mandar o material (25)', 'enviar_midia');
  chamada('30 - Avisos - Avisar o Jean', 'Mandar pelo WhatsApp (25)', 'enviar_texto');
  assert.deepEqual(liga(w04, 'A Evolution respondeu?', 1), ['Sem resposta da Evolution']);
  const w30 = ler('30 - Avisos - Avisar o Jean');
  assert.deepEqual(liga(w30, 'Saiu pelo WhatsApp?', 1), ['Mandar por e-mail']);
  const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)');
  assert.equal(no(w17, liga(w17, 'Saiu ao Jean?', 1)[0]).type, 'n8n-nodes-base.stopAndError');
});
caso('o 20 aceita só as duas instâncias dela', () => {
  const c = no(ler('20 - Conversas - Receber mensagem'), 'Ler a mensagem').parameters.jsCode;
  const msg = instance => rodar(c, {}, { body: { event: 'messages.upsert', instance, data: { key: { remoteJid: '5511934560' + '981' + '@s.whats' + 'app.net' }, message: { conversation: 'oi' } } } });
  assert.equal(msg('maria-luisa').length, 1); assert.equal(msg('maria-luisa-reserva').length, 1);
  assert.equal(msg('outra').length, 0); assert.equal(msg('maria-luisa-reserva2').length, 0);
});
caso('o 04: a troca aberta pergunta pela nova e avisa o Jean quando acaba', () => {
  assert.ok(liga(w04, 'A cada 5 minutos').includes('Tem troca aberta?'));
  assert.match(no(w04, 'Tem troca aberta?').parameters.query, /ml\.troca_pendente\(\)/);
  assert.deepEqual(liga(w04, 'Esperando conectar?'), ['Perguntar pela nova (25)']);
  assert.equal(no(w04, 'Perguntar pela nova (25)').parameters.workflowInputs.value.lado, '={{ $json.para }}');
  const q = no(w04, 'Conferir a troca').parameters;
  assert.match(q.query, /ml\.conferir_troca\(\$1\)/);
  const estado = json => new Function('$json', 'return ' + q.options.queryReplacement.replace(/^=\{\{/, '').replace(/\}\}$/, ''))(json)[0];
  assert.equal(estado({ instance: { state: 'open' } }), 'open'); assert.equal(estado({ state: 'connecting' }), 'fechado');
  assert.equal(estado({ evolucao_falhou: true, error: {} }), 'fechado');
  const av = no(w04, 'Avisar a troca').parameters.workflowInputs.value.evento;
  assert.equal(new Function('$json', 'return ' + av.replace(/^=\{\{/, '').replace(/\}\}$/, ''))({ r: { acao: 'feita' } }), 'numero_trocado');
});
caso('o 30 tem os dois avisos da troca', () => {
  const c = no(ler('30 - Avisos - Avisar o Jean'), 'Montar o aviso').parameters.jsCode;
  assert.match(c, /numero_trocado: \[/); assert.match(c, /troca_falhou: \[/);
});
caso('o 82: um comando da lista fechada, que ver e trocar; o código volta ao Projeto, o número não vai ao banco', () => {
  assert.equal(w82.settings.availableInMCP, true);
  assert.match(no(w82, 'Ver o número').parameters.query, /ml\.situacao_do_numero\(\)/);
  assert.match(no(w82, 'Pedir a troca').parameters.query, /ml\.pedir_troca_de_numero\(\)/);
  assert.ok(!('queryReplacement' in no(w82, 'Pedir a troca').parameters.options), 'o número foi ao banco');
  const p = rodar(no(w82, 'Preparar o pedido').parameters.jsCode, {}, { body: { acao: 'trocar', numero: '+55 (11) 9' + '3456-0' + '999' } })[0].json;
  assert.deepEqual(p, { acao: 'trocar', numero: N });
  const resposta = e => rodar(no(w82, 'Montar a resposta').parameters.jsCode, { 'Pedir a troca': mk({ r: { ok: true, troca_id: 3, conectar: 'reserva' } }) }, e)[0].json;
  assert.equal(resposta({ pairingCode: 'AB12-CD34', base64: 'data:image/png' }).codigo_de_pareamento, 'AB12-CD34');
  assert.ok(!('base64' in resposta({ pairingCode: 'AB12-CD34', base64: 'x' })));
  assert.equal(resposta({ evolucao_falhou: true }).motivo, 'reserva_nao_respondeu');
});
caso('a falha do próprio 25 (o banco, a publicação) nunca vira sucesso: o 04, o 17, o 22 e o 30 conferem o error também', () => {
  for (const nome of ['04 - Sistema - Vigiar o número', '17 - Comandos - Ordens do Jean (WhatsApp)', '22 - Conversas - Enviar', '30 - Avisos - Avisar o Jean']) {
    const txt = JSON.stringify(ler(nome));
    assert.ok(!/evolucao_falhou !== true(?! && !\$json\.error)/.test(txt), nome);
    assert.ok(txt.includes('evolucao_falhou !== true && !$json.error'), nome);
  }
  for (const nome of ['Perguntar à Evolution (25)', 'Perguntar pela nova (25)']) assert.equal(no(w04, nome).onError, 'continueRegularOutput', nome);
  assert.match(no(w82, 'Montar a resposta').parameters.jsCode, /e\.evolucao_falhou === true \|\| e\.error/);
});
caso('o 82 sem o número do chip recusa antes de abrir a troca no banco', () => {
  assert.deepEqual(liga(w82, 'É para trocar?'), ['Tem o número?']);
  assert.deepEqual(liga(w82, 'Tem o número?', 0), ['Pedir a troca']);
  assert.deepEqual(liga(w82, 'Tem o número?', 1), ['Recusar sem o número']);
  assert.deepEqual(rodar(no(w82, 'Recusar sem o número').parameters.jsCode, {}, {})[0].json, { ok: false, motivo: 'sem_numero' });
});
console.log(`A troca do número: ${n} casos certos.`);
