// Teste: a troca do número no n8n (DEC-261, DEC-307; travas 12, 17 e 78). O 25 é o único lugar com o nome da
// instância: uma só, a de sempre (sem reserva), só pelas rotas da instância e com o token dela; a falha da Evolution
// volta como evolucao_falhou, e quem chama segue o caminho de falha dele. O 04, o 07, o 17, o 20, o 22 e o 30 passam
// pelo 25; o 04 confere a troca aberta (o antigo saiu, o novo conectou); o 71 é o comando da lista fechada, sem número
// de telefone. Dados inventados. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/troca_do_numero.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const liga = (w, de, saida = 0) => ((w.connections[de] || {}).main || [])[saida]?.map(c => c.node) || [];
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, nos, entrada) => new Function('$', '$input', js)(n => nos[n], { first: () => ({ json: entrada }), all: () => (Array.isArray(entrada) ? entrada : [entrada]).map(json => ({ json })) });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w25 = ler('25 - Conversas - Falar com a Evolution'), w04 = ler('04 - Sistema - Vigiar o número');
const w71 = ler('71 - Ajustes - Trocar o número');
const montar = pedido => rodar(no(w25, 'Montar a chamada').parameters.jsCode, { 'Receber o pedido': mk(pedido) }, {})[0].json;
const BASE = 'https://maria-evolutionapi-dcafe8-187-127-49-110.sslip.io/';

caso('o 25: uma instância só, a de sempre, e o nome fica só nele', () => {
  assert.ok(!w25.nodes.some(x => /instância ativa|reserva/i.test(x.name)), 'sobrou o nó da reserva');
  assert.deepEqual(liga(w25, 'Receber o pedido'), ['Montar a chamada']);
  assert.deepEqual(liga(w25, 'Montar a chamada'), ['Manda algo?']);
  assert.equal(montar({ acao: 'enviar_texto', lado: 'ativa', corpo: '{"number":"1","text":"oi"}' }).caminho, 'message/sendText/maria-luisa');
  // Um lado antigo ("reserva") nunca muda a instância.
  assert.equal(montar({ acao: 'estado', lado: 'reserva', corpo: '{}' }).caminho, 'instance/connectionState/maria-luisa');
  assert.ok(!JSON.stringify(w25).includes('maria-luisa-reserva'), 'o 25 ainda fala da reserva');
  const m = montar({ acao: 'enviar_midia', lado: 'ativa', corpo: '{"media":"JVBE"}' });
  assert.equal(m.metodo, 'POST'); assert.equal(m.tempo, 120000); assert.equal(m.corpo, '{"media":"JVBE"}');
  assert.equal(montar({ acao: 'estado', lado: 'ativa', corpo: '{}' }).corpo, '');
  assert.throws(() => montar({ acao: 'logout', lado: 'ativa', corpo: '{}' }), /desconhecida/);
  // Nenhum outro workflow escreve o nome da instância nem o endereço da Evolution (o 20 só confere quem mandou).
  for (const f of fs.readdirSync('n8n').filter(x => x.endsWith('.json') && !/^(25|20) /.test(x))) {
    const s = fs.readFileSync('n8n/' + f, 'utf8');
    assert.ok(!/evolutionapi|maria-luisa(?!@)/.test(s), f + ' ainda fala com a Evolution direto');
  }
});
caso('o 25: nenhum número de telefone vai no caminho; o dono só pela instância dela', () => {
  assert.throws(() => montar({ acao: 'conectar', lado: 'ativa', corpo: '{}' }), /desconhecida/);
  const d = montar({ acao: 'dono', lado: 'ativa', corpo: JSON.stringify({ numero: '5511934560' + '999' }) });
  assert.equal(d.caminho, 'instance/fetchInstances?instanceName=maria-luisa'); assert.equal(d.metodo, 'GET'); assert.equal(d.corpo, '');
});
caso('o 25: a instância pelo token dela e o endereço fixo', () => {
  for (const nome of ['Mandar pela principal', 'Perguntar à principal']) {
    const h = no(w25, nome);
    assert.equal(h.parameters.url, '=' + BASE + '{{ $json.caminho }}');
    assert.deepEqual(h.credentials, { httpHeaderAuth: { id: 'MABE8Sna1oYIz2zJ', name: 'Evolution (instância maria-luisa)' } });
    assert.equal(h.onError, 'continueErrorOutput'); assert.deepEqual(liga(w25, nome, 1), ['Devolver a falha']);
  }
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
  assert.deepEqual(liga(w30, 'Saiu pelo WhatsApp?', 1), ['Anotar a recusa']); assert.deepEqual(liga(w30, 'Anotar a recusa'), ['Mandar por e-mail']);
  const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)');
  assert.equal(no(w17, liga(w17, 'Saiu ao Jean?', 1)[0]).type, 'n8n-nodes-base.stopAndError');
});
caso('o 20 aceita só a instância dela', () => {
  const c = no(ler('20 - Conversas - Receber mensagem'), 'Ler a mensagem').parameters.jsCode;
  const msg = instance => rodar(c, {}, { body: { event: 'messages.upsert', instance, data: { key: { remoteJid: '5511934560' + '981' + '@s.whats' + 'app.net' }, message: { conversation: 'oi' } } } });
  assert.equal(msg('maria-luisa').length, 1); assert.equal(msg('maria-luisa-reserva').length, 0);
  assert.equal(msg('outra').length, 0); assert.equal(msg('maria-luisa2').length, 0);
});
caso('o 04: pergunta pelo dono de 5 em 5 minutos, compara só o HMAC e avisa o Jean quando a troca acaba', () => {
  assert.ok(liga(w04, 'A cada 5 minutos').includes('Perguntar pelo dono (25)'));
  assert.ok(!JSON.stringify(w04).includes('Tem troca aberta?'));
  assert.equal(no(w04, 'Perguntar pelo dono (25)').parameters.workflowInputs.value.acao, "={{ 'dono' }}");
  assert.deepEqual(liga(w04, 'Perguntar pelo dono (25)'), ['Ler o dono']);
  assert.deepEqual(liga(w04, 'Ler o dono'), ['Conferir a troca']);
  const q = no(w04, 'Conferir a troca').parameters;
  assert.match(q.query, /ml\.conferir_troca\(\$1, \$2\)/);
  const codigo = no(w04, 'Ler o dono').parameters.jsCode;
  const ler = (itens, chave = 'chave-inventada') => new Function('$input', '$env', 'require', codigo)(
    { all: () => itens.map(json => ({ json })) }, { ML_HMAC_CHAVE: chave }, require)[0].json;
  const tel = '5511934560' + '998';
  const a = ler([{ name: 'maria-luisa', connectionStatus: 'open', ownerJid: tel + '@s.whatsapp.net' }]);
  assert.equal(a.estado, 'open'); assert.match(a.dono, /^[0-9a-f]{64}$/); assert.ok(!JSON.stringify(a).includes(tel), 'o número saiu do 04');
  assert.equal(ler([{ instance: { instanceName: 'maria-luisa', status: 'open', owner: tel } }]).dono, a.dono);
  assert.notEqual(ler([{ connectionStatus: 'open', ownerJid: '5511934560' + '997' + '@s.whatsapp.net' }]).dono, a.dono);
  assert.deepEqual(ler([{ connectionStatus: 'connecting' }]), { estado: 'fechado', dono: '-' });
  assert.equal(ler([{ connectionStatus: 'open', ownerJid: tel }], '').dono, '-');
  // Sem resposta da Evolution não conta como o antigo ter saído.
  assert.deepEqual(ler([{ evolucao_falhou: true, error: {} }]), { estado: 'sem_resposta', dono: '-' });
  assert.equal(ler([{ error: {} }]).estado, 'sem_resposta'); assert.equal(ler([]).estado, 'sem_resposta');
  const av = no(w04, 'Avisar a troca').parameters.workflowInputs.value.evento;
  assert.equal(new Function('$json', 'return ' + av.replace(/^=\{\{/, '').replace(/\}\}$/, ''))({ r: { acao: 'feita' } }), 'numero_trocado');
});
caso('o 30 tem os dois avisos da troca, sem chip reserva e com os 30 minutos', () => {
  const c = no(ler('30 - Avisos - Avisar o Jean'), 'Montar o aviso').parameters.jsCode;
  assert.match(c, /numero_trocado: \[/); assert.match(c, /troca_falhou: \[.*30 minutos/);
  assert.ok(!/chip reserva|(numero_trocado|troca_falhou): \[.*\b10 minutos/.test(c), 'o 30 ainda fala do chip reserva ou dos 10 minutos');
});
caso('o 71: um comando da lista fechada, que ver e trocar; nenhum número de telefone passa por ele', () => {
  assert.equal(w71.settings.availableInMCP, false);
  assert.match(no(w71, 'Ver o número').parameters.query, /ml\.situacao_do_numero\(\)/);
  assert.match(no(w71, 'Pedir a troca').parameters.query, /ml\.pedir_troca_de_numero\(\)/);
  assert.ok(!('queryReplacement' in no(w71, 'Pedir a troca').parameters.options), 'o número foi ao banco');
  const p = rodar(no(w71, 'Preparar o pedido').parameters.jsCode, {}, { de: 'projeto', pedido: JSON.stringify({ acao: 'trocar', numero: '+55 (11) 9' + '3456-0' + '999' }) })[0].json;
  assert.deepEqual(p, { acao: 'trocar' });
  assert.ok(!w71.nodes.some(x => x.type === 'n8n-nodes-base.executeWorkflow'), 'o 71 chama outro workflow');
  assert.deepEqual(liga(w71, 'É para trocar?'), ['Pedir a troca']);
  assert.deepEqual(liga(w71, 'Pedir a troca'), ['Montar a resposta']);
  const resposta = r => rodar(no(w71, 'Montar a resposta').parameters.jsCode, {}, { r })[0].json;
  const aberta = resposta({ ok: true, troca_id: 3, espera_min: 30, antigo_conectado: true });
  assert.equal(aberta.espera_min, 30); assert.match(aberta.passos, /Desconecte o número antigo.*número conectado mudou/); assert.match(aberta.passos, /QR/);
  assert.match(resposta({ ok: true, troca_id: 4, antigo_conectado: false }).passos, /já está fora/);
  assert.deepEqual(resposta({ ok: false, motivo: 'desligado' }), { ok: false, motivo: 'desligado' });
  assert.ok(!/maria-luisa-reserva|chip|pareamento/i.test(JSON.stringify(w71)), 'o 71 ainda fala da reserva');
});
caso('a falha do próprio 25 (o banco, a publicação) nunca vira sucesso: o 04, o 17, o 22 e o 30 conferem o error também', () => {
  for (const nome of ['04 - Sistema - Vigiar o número', '17 - Comandos - Ordens do Jean (WhatsApp)', '22 - Conversas - Enviar', '30 - Avisos - Avisar o Jean']) {
    const txt = JSON.stringify(ler(nome));
    assert.ok(!/evolucao_falhou !== true(?! && !\$json\.error)/.test(txt), nome);
    assert.ok(txt.includes('evolucao_falhou !== true && !$json.error'), nome);
  }
  for (const nome of ['Perguntar à Evolution (25)', 'Perguntar pelo dono (25)']) assert.equal(no(w04, nome).onError, 'continueRegularOutput', nome);
});
console.log(`A troca do número: ${n} casos certos.`);
