// Teste: o 01, de hora em hora, avisa a falha que continua (DEC-162) e a que voltou a funcionar, só pelo "rodou bem"
// (DEC-405; o 02 e o 23 anotam o sinal no fim) e os comandos demais
// numa hora (DEC-163), um aviso por linha que o banco devolve; o 30 tem o texto de cada um.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/falhas.mjs
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }) });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w01 = ler('01 - Sistema - Falhas'), w30 = ler('30 - Avisos - Avisar o Jean');

caso('o 01 roda de hora em hora e manda ao 30 cada aviso que o banco devolve', () => {
  assert.equal(no(w01, 'De hora em hora').type, 'n8n-nodes-base.scheduleTrigger');
  assert.equal(w01.connections['De hora em hora'].main[0][0].node, 'Ver as falhas e os comandos');
  assert.match(no(w01, 'Ver as falhas e os comandos').parameters.query, /ml\.vigiar_falhas_e_comandos\(\)/);
  assert.equal(w01.connections['Ver as falhas e os comandos'].main[0][0].node, 'Avisar o Jean (de hora em hora)');
  const av = no(w01, 'Avisar o Jean (de hora em hora)');
  assert.equal(av.parameters.mode, 'each');
  assert.equal(av.parameters.workflowInputs.value.evento, '={{ $json.evento }}');
  assert.equal(av.onError, 'continueRegularOutput');
  // O gatilho de erro continua o mesmo.
  assert.equal(w01.connections['Receber o erro'].main[0][0].node, 'Montar a falha');
});
caso('o 30 tem os textos da falha que continua, da que voltou e dos comandos demais', () => {
  const js = no(w30, 'Montar o aviso').parameters.jsCode;
  const aviso = (evento, detalhe) => new Function('$', '$input', js)(nome => ({ 'Receber o aviso': mk({ evento, missao_id: '', detalhe }) })[nome], mk({ nome: null }))[0].json;
  assert.match(aviso('falha', '12 - Comandos - Pausar missão (Erro:500)').texto, /Enquanto ela se repetir, aviso de novo a cada 6 horas, e aviso quando o workflow rodar bem de novo/);
  assert.match(aviso('falha_continua', '12 - Comandos - Pausar missão (Erro:500) 3 vezes').texto, /^A falha continua \(12 - Comandos - Pausar missão \(Erro, 500\) 3 vezes\)\. Aviso de novo daqui a 6 horas/);
  assert.match(aviso('falha_voltou', '12 - Comandos - Pausar missão (Erro:500)').assunto, /Voltou a funcionar/);
  assert.match(aviso('falha_voltou', '12 - Comandos - Pausar missão (Erro:500)').texto, /^O workflow rodou bem de novo depois da falha, então dou como resolvida \(12 - Comandos - Pausar missão/);
  assert.doesNotMatch(aviso('falha_voltou', '12 - Comandos - Pausar missão (Erro:500)').texto, /6 horas/);
  assert.match(aviso('comandos_demais', '23').texto, /Passaram de 20 comandos na última hora \(23\)/);
});
caso('a falha nova diz o nó, e o 30 mantém o nó no texto (DEC-234)', () => {
  const v = no(w01, 'Avisar o Jean').parameters.workflowInputs.value;
  const det = (f, banco_fora) => new Function('$', 'return ' + v.detalhe.slice(3, -2))(nome => ({
    'Montar a falha': mk(f), 'Decidir o aviso': mk({ banco_fora }) })[nome]);
  assert.equal(det({ workflow_nome: '21 - Conversas - Responder', tipo: 'NodeOperationError', no: 'Gravar a resposta' }, false),
    '21 - Conversas - Responder (NodeOperationError) no nó Gravar a resposta');
  assert.equal(det({ workflow_nome: '21 - Conversas - Responder', tipo: 'NodeOperationError', no: '' }, true),
    '21 - Conversas - Responder (NodeOperationError e o banco não respondeu)');
  const js = no(w30, 'Montar o aviso').parameters.jsCode;
  const aviso = (evento, detalhe) => new Function('$', '$input', js)(nome => ({ 'Receber o aviso': mk({ evento, missao_id: '', detalhe }) })[nome], mk({ nome: null }))[0].json;
  assert.match(aviso('falha', '21 - Conversas - Responder (NodeOperationError) no nó Perguntar à IA (06)').texto,
    /^Deu uma falha nova num workflow \(21 - Conversas - Responder \(NodeOperationError\) no nó Perguntar à IA \(06\)\)\./);
  assert.match(aviso('falha_continua', '21 - Conversas - Responder (NodeOperationError) 3 vezes, no nó Usar a revisada').texto,
    /^A falha continua \(21 - Conversas - Responder \(NodeOperationError\) 3 vezes no nó Usar a revisada\)\./);
});
caso('a falha do próprio 30 vai direto por e-mail, sem passar pelo 30 nem pelo WhatsApp (DEC-402)', () => {
  const liga = (w, de, i = 0) => (w.connections[de]?.main[i] || []).map(x => x.node);
  assert.deepEqual(liga(w01, 'Decidir o aviso'), ['Avisar a falha?', 'Falha do 30?']);
  assert.deepEqual(liga(w01, 'Falha do 30?'), ['Mandar por e-mail (falha do 30)']);
  assert.deepEqual(liga(w01, 'Falha do 30?', 1), []);
  assert.match(no(w01, 'Falha do 30?').parameters.conditions.conditions[0].leftValue, /\$json\.por_email === true/);
  const em = no(w01, 'Mandar por e-mail (falha do 30)');
  assert.equal(em.parameters.url, 'https://api.resend.com/emails');
  assert.deepEqual(em.credentials, no(w30, 'Mandar por e-mail').credentials);
  assert.equal(em.onError, 'continueRegularOutput');
  // O e-mail diz só o tipo e o nó, nunca a mensagem do erro (DEC-039), e vai ao e-mail do Jean, nunca ao WhatsApp.
  const corpo = em.parameters.jsonBody;
  assert.match(corpo, /\$env\.ML_JEAN_EMAIL/); assert.doesNotMatch(corpo, /WHATSAPP|message/i);
  const texto = (f, banco_fora) => JSON.parse(new Function('$', '$env', 'return ' + corpo.slice(3, -2))(nome => ({
    'Montar a falha': mk(f), 'Decidir o aviso': mk({ banco_fora }) })[nome], { ML_JEAN_EMAIL: 'jean@exemplo.com' }));
  const e = texto({ workflow_nome: '30 - Avisos - Avisar o Jean', tipo: 'NodeApiError:500', no: 'Mandar pelo WhatsApp (25)' }, false);
  assert.deepEqual(e.to, ['jean@exemplo.com']);
  assert.match(e.subject, /falha no workflow dos avisos/);
  assert.match(e.text, /^Deu uma falha no 30, o workflow que avisa você \(NodeApiError:500\) no nó Mandar pelo WhatsApp \(25\)\./);
  assert.match(texto({ workflow_nome: '30 - Avisos - Avisar o Jean', tipo: 'Erro', no: '' }, true).text, /\(Erro e o banco não respondeu\)\. Enquanto/);
  // Só o 01 sai do Avisar a falha? para o 30; a falha do 30 nunca chama o 30.
  assert.deepEqual(liga(w01, 'Avisar a falha?'), ['Avisar o Jean']);
});
caso('o 02 e o 23 anotam que rodaram bem só no fim do caminho, uma vez por execução (DEC-405, trava 125)', () => {
  const sinal = (w, num) => {
    const a = no(w, 'Anotar que rodou bem');
    assert.ok(a, w.name + ' sem o sinal');
    assert.equal(a.type, 'n8n-nodes-base.postgres');
    assert.match(a.parameters.query, new RegExp('ml\\.marcar_sucesso\\(' + num + '::smallint, \\$1\\)'));
    assert.equal(a.parameters.options.queryReplacement, '={{ [ $execution.id ] }}');
    assert.equal(a.executeOnce, true);
    assert.equal(a.onError, 'continueRegularOutput'); assert.equal(a.alwaysOutputData, true);
    assert.ok(!w.connections['Anotar que rodou bem']);
  };
  const w02 = ler('02 - Sistema - Limpeza'), w23 = ler('23 - Conversas - Lembrar');
  sinal(w02, 2); sinal(w23, 23);
  assert.deepEqual(w02.connections['Limpar o diário'].main[0].map(c => c.node), ['Anotar que rodou bem']);
  // O 23: com quem lembrar, depois do 21; sem ninguém, o item vazio vai direto ao sinal.
  assert.equal(no(w23, 'Quem lembrar').alwaysOutputData, true);
  assert.deepEqual(w23.connections['Tem quem lembrar?'].main.map(s => s.map(c => c.node)), [['Perguntar à IA (21)'], ['Anotar que rodou bem']]);
  assert.deepEqual(w23.connections['Perguntar à IA (21)'].main[0].map(c => c.node), ['Anotar que rodou bem']);
  assert.match(no(w01, 'Leia-me').parameters.content, /nunca pelo silêncio/);
});
caso('todo workflow tem o sinal, menos as exceções explicadas; quem é chamado devolve o mesmo resultado de antes', () => {
  const EXCECOES = ['01', '07', '08', '18', '30', '84'];
  let com = 0;
  for (const f of fs.readdirSync('n8n').filter(x => x.endsWith('.json'))) {
    const w = JSON.parse(fs.readFileSync('n8n/' + f, 'utf8'));
    const num = w.name.slice(0, 2);
    const a = no(w, 'Anotar que rodou bem');
    if (EXCECOES.includes(num)) { assert.ok(!a, w.name + ' é exceção e tem o sinal'); continue; }
    assert.ok(a, w.name + ' sem o sinal');
    assert.match(a.parameters.query, new RegExp('ml\\.marcar_sucesso\\(' + Number(num) + '::smallint, \\$1\\)'), w.name);
    const sub = w.nodes.some(n => n.type === 'n8n-nodes-base.executeWorkflowTrigger');
    const depois = ((w.connections['Anotar que rodou bem'] || {}).main || [[]])[0].map(c => c.node);
    assert.deepEqual(depois, sub ? ['Devolver o resultado'] : [], w.name);
    com++;
  }
  assert.ok(com >= 50, 'poucos workflows com o sinal: ' + com);
  // O "Devolver o resultado" do 06 devolve o que o último fim que rodou devolvia, e nada quando nenhum rodou.
  const w06 = ler('06 - Sistema - Perguntar à IA');
  const cod = no(w06, 'Devolver o resultado').parameters.jsCode;
  const feitos = { 'Devolver a resposta': [{ json: { ok: true, texto: 'resposta inventada' } }] };
  const $ = nome => ({ isExecuted: !!feitos[nome], all: () => feitos[nome] || [] });
  assert.deepEqual(new Function('$', cod)($), [{ json: { ok: true, texto: 'resposta inventada' } }]);
  assert.deepEqual(new Function('$', cod)(() => ({ isExecuted: false, all: () => [] })), []);
});
caso('o sinal que falha (o banco piscou) não muda o resultado de quem é chamado: o 25 e o 06 devolvem o mesmo (DEC-405)', () => {
  for (const [nome, fim, saida] of [['25 - Conversas - Falar com a Evolution', null, null], ['06 - Sistema - Perguntar à IA', 'Devolver a resposta', [{ json: { ok: true, texto: 'resposta inventada' } }]]]) {
    const w = ler(nome);
    const a = no(w, 'Anotar que rodou bem'), d = no(w, 'Devolver o resultado');
    // O sinal segue com o erro e sempre com um item: o "Devolver o resultado" roda de qualquer jeito.
    assert.equal(a.onError, 'continueRegularOutput'); assert.equal(a.alwaysOutputData, true);
    assert.deepEqual(w.connections['Anotar que rodou bem'].main[0].map(c => c.node), ['Devolver o resultado']);
    // O "Devolver o resultado" não lê o que o sinal devolveu (nem o erro dele): só o fim do caminho.
    assert.doesNotMatch(d.parameters.jsCode.split("\n").filter(l => !l.trim().startsWith("//")).join("\n"), /\$input|\$json|Anotar que rodou bem/);
    const fins = JSON.parse(d.parameters.jsCode.match(/const fins = (\[.*\]);/)[1]);
    const f = fim || fins[0];
    const esperado = saida || [{ json: { ok: false, motivo: 'inventado' } }];
    const $ = n => ({ isExecuted: n === f, all: () => (n === f ? esperado : []) });
    // O item que o sinal deixa passar com o erro do banco não entra no resultado.
    const $input = { all: () => [{ json: { error: 'connection terminated' } }] };
    assert.deepEqual(new Function('$', '$input', d.parameters.jsCode)($, $input), esperado, nome);
  }
});
caso('o conferir_n8n.mjs recusa o workflow novo sem o sinal (DEC-405)', () => {
  const d = fs.mkdtempSync(path.join(os.tmpdir(), 'sinal-'));
  const w = JSON.parse(fs.readFileSync('n8n/92 - API - Consultar leads.json', 'utf8'));
  w.nodes = w.nodes.filter(n => n.name !== 'Anotar que rodou bem');
  for (const c of Object.values(w.connections)) for (const o of c.main || []) if (o) o.splice(0, o.length, ...o.filter(x => x.node !== 'Anotar que rodou bem'));
  fs.writeFileSync(path.join(d, w.name + '.json'), JSON.stringify(w));
  const r = spawnSync('node', ['scripts/conferir_n8n.mjs', '--pasta', d], { encoding: 'utf8' });
  fs.rmSync(d, { recursive: true });
  assert.match(r.stdout + r.stderr, /sem o "Anotar que rodou bem"/);
});
console.log(`As falhas e os comandos: ${n} casos certos.`);
