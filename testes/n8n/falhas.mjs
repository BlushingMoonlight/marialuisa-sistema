// Teste: o 01, de hora em hora, avisa a falha que continua (DEC-162) e a que voltou a funcionar, só pelo "rodou bem"
// (DEC-405; o 02 e o 23 anotam o sinal no fim) e os comandos demais
// numa hora (DEC-163), um aviso por linha que o banco devolve; o 30 tem o texto de cada um.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/falhas.mjs
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { conferir as conferirSinal, antesDoSinal, aplicar, ehGatilho, limpar } from '../../scripts/sinal_caminho.mjs';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }) });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w01 = ler('01 - Sistema - Falhas'), w30 = ler('30 - Avisos - Avisar o Jean');

caso('o 01 roda de hora em hora e manda ao 30 cada aviso que o banco devolve', () => {
  assert.equal(no(w01, 'De hora em hora').type, 'n8n-nodes-base.scheduleTrigger');
  assert.equal(w01.connections['De hora em hora'].main[0][0].node, 'Ver as falhas e os comandos');
  assert.match(no(w01, 'Ver as falhas e os comandos').parameters.query, /ml\.vigiar_e_por_na_fila\(\)/);
  assert.deepEqual(w01.connections['Ver as falhas e os comandos'].main[0].map(x => x.node), ['Algum aviso da hora?']);
  assert.deepEqual(w01.connections['Algum aviso da hora?'].main.map(s => s.map(x => x.node)), [['Avisar o Jean (de hora em hora)'], ['Anotar que rodou bem']]);
  const av = no(w01, 'Avisar o Jean (de hora em hora)');
  assert.equal(av.parameters.mode, 'each');
  assert.equal(av.parameters.workflowInputs.value.evento, '={{ $json.evento }}');
  assert.equal(av.onError, 'continueRegularOutput');
  // O gatilho de erro continua o mesmo.
  assert.equal(w01.connections['Receber o erro'].main[0][0].node, 'Montar a falha');
});
caso('o 30 tem os textos da falha que continua, da que voltou e dos comandos demais', () => {
  const js = no(w30, 'Montar o aviso').parameters.jsCode;
  const aviso = (evento, detalhe, fechou) => new Function('$', '$input', js)(nome => ({ 'Receber o aviso': mk({ evento, missao_id: '', detalhe }) })[nome], mk({ nome: null, fechou }))[0].json;
  assert.match(aviso('falha', '12 - Comandos - Pausar missão (Erro:500)').texto, /Aviso de novo só quando ela se resolver/);
  assert.match(aviso('falha_continua', '12 - Comandos - Pausar missão (Erro:500) 3 vezes').texto, /^Uma falha não se resolveu sozinha, Pausar missão \(Comandos, 12\), 3 vezes\. Aviso de novo só quando ela se resolver/);
  assert.match(no(w30, 'Ler o nome da missão').parameters.query, /ml\.como_fechou\(\$2, \$3\) AS fechou/);
  assert.match(aviso('falha_voltou', '12 - Comandos - Pausar missão (Erro:500)', 'caminho').assunto, /Voltou a funcionar/);
  assert.match(aviso('falha_voltou', '12 - Comandos - Pausar missão (Erro:500)', 'caminho').texto, /^Rodou bem de novo depois da falha, Pausar missão \(Comandos, 12\)\.$/);
  assert.doesNotMatch(aviso('falha_voltou', '12 - Comandos - Pausar missão (Erro:500)', 'caminho').texto, /6 horas/);
  assert.match(aviso('comandos_demais', '23').texto, /Passaram de 20 comandos na última hora \(23\)/);
});
caso('o 21: a resposta gravada sem nenhum aviso também anota que rodou bem, por último (DEC-538)', () => {
  const w = ler('21 - Conversas - Responder'), y = nome => no(w, nome).position[1];
  for (const de of ['Gravar a resposta', 'Gravar o retorno']) {
    const filhos = w.connections[de].main[0].map(x => x.node);
    assert.ok(filhos.includes('Anotar que rodou bem'), de);
    // O n8n roda os ramos de cima para baixo: o sinal fica abaixo de todos, e um aviso que falha não conta como sucesso.
    for (const f of filhos) if (f !== 'Anotar que rodou bem') assert.ok(y(f) < y('Anotar que rodou bem'), f);
  }
});
caso('a volta só diz que rodou bem quando o caminho da falha rodou (DEC-538)', () => {
  const js = no(w30, 'Montar o aviso').parameters.jsCode, d = '31 - Avisos - Resumo (NodeOperationError) no nó Um nó';
  const texto = banco => new Function('$', '$input', js)(nome => ({ 'Receber o aviso': mk({ evento: 'falha_voltou', missao_id: '', detalhe: d }) })[nome], mk(banco))[0].json;
  assert.match(texto({ fechou: 'caminho' }).texto, /^Rodou bem de novo depois da falha, Resumo \(Avisos, 31\)\.$/);
  assert.match(texto({ fechou: 'outro_caminho' }).texto, /^A falha não se repetiu em 8 dias, Resumo \(Avisos, 31\)\. O caminho dela não rodou de novo\./);
  assert.match(texto({ fechou: 'sem_sinal' }).texto, /^A falha não se repetiu em 2 dias, Resumo \(Avisos, 31\)\. Essa parte não diz quando roda bem\./);
  // Sem a regra (o banco fora), não afirma.
  for (const b of [{ error: 'x', fechou: 'caminho' }, {}]) assert.match(texto(b).texto, /^Uma falha parou, Resumo \(Avisos, 31\)\./);
  for (const f of ['outro_caminho', 'sem_sinal']) assert.doesNotMatch(texto({ fechou: f }).texto + texto({ fechou: f }).assunto, /rodou bem de novo|Voltou a funcionar/i);
});
caso('a falha nova leva o nó ao registro; no texto ao Jean, só o nome da parte (DEC-575), e tudo com o banco fora', () => {
  const v = no(w01, 'Avisar o Jean').parameters.workflowInputs.value;
  const det = (f, banco_fora) => new Function('$', 'return ' + v.detalhe.slice(3, -2))(nome => ({
    'Montar a falha': mk(f), 'Decidir o aviso': mk({ banco_fora }) })[nome]);
  assert.equal(det({ workflow_nome: '21 - Conversas - Responder', tipo: 'NodeOperationError', no: 'Gravar a resposta' }, false),
    '21 - Conversas - Responder (NodeOperationError) no nó Gravar a resposta');
  assert.equal(det({ workflow_nome: '21 - Conversas - Responder', tipo: 'NodeOperationError', no: '' }, true),
    '21 - Conversas - Responder (NodeOperationError e o banco não respondeu)');
  const js = no(w30, 'Montar o aviso').parameters.jsCode;
  const aviso = (evento, detalhe, efeito) => new Function('$', '$input', js)(nome => ({ 'Receber o aviso': mk({ evento, missao_id: '', detalhe }) })[nome], mk({ nome: null, efeito }))[0].json;
  // O efeito vem do banco, pelo nó (ml.efeito_da_falha, DEC-525): sem efeito, ou com o banco fora, o texto não afirma nada.
  assert.match(no(w30, 'Ler o nome da missão').parameters.query, /ml\.efeito_da_falha\(\$3\) AS efeito/);
  for (const d of ['22 - Conversas - Enviar (Erro) no nó Devolver o resultado', '90 - API - Receber eventos (Erro) no nó Responder'])
    assert.match(aviso('falha', d, null).texto, /\)\. Aviso de novo/);
  assert.match(aviso('falha', '22 - Conversas - Enviar (Erro) no nó Pegar a fila', 'envio').texto, /\. Uma mensagem minha pode não ter saído\. Aviso de novo/);
  assert.match(aviso('falha', '21 - Conversas - Responder (Erro) no nó Avisar o Jean', 'aviso').texto, /\. Um aviso a você pode não ter chegado\. Aviso de novo/);
  // A que pode perder um lead (DEC-514) diz isso no texto do 30; o detalhe não muda, para a volta fechar a linha do registro técnico.
  assert.match(aviso('falha', '90 - API - Receber eventos (NodeOperationError) no nó Gravar o evento', 'lead').texto,
    /^Falhou uma parte minha, Receber eventos \(API, 90\)\. Um lead pode não ter chegado\. Aviso de novo/);
  assert.doesNotMatch(aviso('falha', '12 - Comandos - Pausar missão (NodeOperationError) no nó 20 - x').texto, /lead|sem resposta|chegado/);
  // A de receber e a de responder (DEC-519), cada uma com o seu texto; só na falha nova.
  const t20 = aviso('falha', '20 - Conversas - Receber mensagem (NodeApiError:500) no nó Gravar', 'mensagem').texto, t21 = aviso('falha', '21 - Conversas - Responder (NodeOperationError)', 'resposta').texto;
  assert.match(t20, /\. Uma mensagem pode não ter chegado a mim\. Aviso de novo/); assert.doesNotMatch(t20, /lead|sem resposta/);
  assert.match(t21, /Responder \(Conversas, 21\)\. Alguém pode estar sem resposta\. Aviso de novo/); assert.doesNotMatch(t21, /lead|chegado/);
  assert.match(aviso('falha', '21 - Conversas - Responder (NodeOperationError) no nó Perguntar à IA (06)', 'resposta').texto,
    /^Falhou uma parte minha, Responder \(Conversas, 21\)\. Alguém/);
  // Com o banco fora, não há registro: o aviso leva o detalhe inteiro.
  assert.match(aviso('falha', '21 - Conversas - Responder (NodeOperationError e o banco não respondeu) no nó Gravar a resposta').texto, /NodeOperationError e o banco não respondeu\) no nó Gravar a resposta/);
  assert.match(aviso('falha_continua', '21 - Conversas - Responder (NodeOperationError) 3 vezes, no nó Usar a revisada').texto,
    /^Uma falha não se resolveu sozinha, Responder \(Conversas, 21\), 3 vezes\. Aviso/);
});
caso('a falha do próprio 30 vai direto pelo e-mail de emergência, sem passar pelo 30 (DEC-402, DEC-626)', () => {
  const liga = (w, de, i = 0) => (w.connections[de]?.main[i] || []).map(x => x.node);
  assert.deepEqual(liga(w01, 'Decidir o aviso'), ['Avisar a falha?', 'Falha do 30?']);
  assert.deepEqual(liga(w01, 'Falha do 30?'), ['Mandar por e-mail (falha do 30)']);
  assert.deepEqual(liga(w01, 'Mandar por e-mail (falha do 30)', 1), ['Mandar pelo WhatsApp (falha do 30)']);
  assert.deepEqual(liga(w01, 'Falha do 30?', 1), []);
  assert.match(no(w01, 'Falha do 30?').parameters.conditions.conditions[0].leftValue, /\$json\.por_email === true/);
  const em = no(w01, 'Mandar por e-mail (falha do 30)');
  assert.equal(em.parameters.url, 'https://api.resend.com/emails');
  assert.deepEqual(em.credentials, no(w30, 'Mandar por e-mail').credentials);
  assert.equal(em.onError, 'continueErrorOutput');
  // O e-mail diz só o tipo e o nó, nunca a mensagem do erro (DEC-039), e vai ao e-mail do Jean; o WhatsApp sai por outro nó (DEC-536).
  const corpo = em.parameters.jsonBody;
  assert.match(corpo, /to: \[\$env\.ML_ALERTAS_EMAIL \|\| \$env\.ML_JEAN_EMAIL\]/); assert.doesNotMatch(corpo, /WHATSAPP|message/i);
  const texto = (f, banco_fora, env = { ML_JEAN_EMAIL: 'jean@exemplo.com' }) => JSON.parse(new Function('$', '$env', 'return ' + corpo.slice(3, -2))(nome => ({
    'Montar a falha': mk(f), 'Decidir o aviso': mk({ banco_fora }) })[nome], env));
  const e = texto({ workflow_nome: '30 - Avisos - Avisar o Jean', tipo: 'NodeApiError:500', no: 'Mandar pelo WhatsApp (25)' }, false);
  assert.deepEqual(e.to, ['jean@exemplo.com']);
  // Com o e-mail de emergência no ambiente, vai só para ele; vazio, para o de sempre (DEC-626).
  assert.deepEqual(texto({ tipo: 'Erro', no: '' }, false, { ML_JEAN_EMAIL: 'jean@exemplo.com', ML_ALERTAS_EMAIL: 'emergencia@exemplo.com' }).to, ['emergencia@exemplo.com']);
  assert.match(e.subject, /falha no workflow dos avisos/);
  assert.match(e.text, /^Deu uma falha no 30, o workflow que avisa você \(NodeApiError:500\) no nó Mandar pelo WhatsApp \(25\)\./);
  assert.match(texto({ workflow_nome: '30 - Avisos - Avisar o Jean', tipo: 'Erro', no: '' }, true).text, /\(Erro e o banco não respondeu\)\. Enquanto ele falhar/);
  // Só o 01 sai do Avisar a falha? para o 30; a falha do 30 nunca chama o 30.
  assert.deepEqual(liga(w01, 'Avisar a falha?'), ['Avisar o Jean']);
});
caso('o 01 marca o próprio sucesso, cada caminho só pelos nós dele (DEC-565, trava 125)', () => {
  const liga = (de, i = 0) => (w01.connections[de]?.main[i] || []).map(x => x.node), S = 'Anotar que rodou bem', a = no(w01, S);
  assert.match(a.parameters.query, /ml\.marcar_sucesso\(1::smallint, \$1, \$2\)/); assert.deepEqual(conferirSinal(w01), []); assert.ok(!w01.connections[S], 'o sinal chamou alguém');
  // Sem nada a avisar, a rodada também conta, e o item vazio nunca chama o 30.
  for (const [ler, tem, avisa] of [['Juntar as falhas em sequência', 'Algum aviso?', 'Avisar o Jean (falhas juntas)'], ['Ver as falhas e os comandos', 'Algum aviso da hora?', 'Avisar o Jean (de hora em hora)']]) {
    assert.equal(no(w01, ler).alwaysOutputData, true); assert.deepEqual(liga(ler), [tem]); assert.deepEqual([liga(tem), liga(tem, 1)], [[avisa], [S]]);
    const vai = $json => new Function('$json', 'return ' + no(w01, tem).parameters.conditions.conditions[0].leftValue.slice(3, -2))($json); assert.equal(vai({}), false); assert.equal(vai({ evento: 'falha' }), true);
  }
  // O que rodou: a execução que registra a falha não conta para o nó das rodadas, senão ela se fecharia sozinha.
  const nos = rodaram => JSON.parse(new Function('$', '$execution', 'return ' + a.parameters.options.queryReplacement.slice(3, -2))(x => ({ isExecuted: rodaram.includes(x) }), { id: '9' })[1]);
  const erro = nos(['Receber o erro', 'Montar a falha', 'Gravar a falha', 'Decidir o aviso', 'Avisar a falha?']);
  assert.ok(!erro.rodaram.includes('Juntar as falhas em sequência') && !erro.fora.includes('Juntar as falhas em sequência'), 'a falha se fecharia sozinha');
  assert.ok(nos(['De 20 em 20 segundos', 'Juntar as falhas em sequência', 'Algum aviso?']).rodaram.includes('Juntar as falhas em sequência'));
});
caso('o 02 e o 23 anotam que rodaram bem só no fim do caminho, uma vez por execução (DEC-405, trava 125)', () => {
  const sinal = (w, num) => {
    const a = no(w, 'Anotar que rodou bem');
    assert.ok(a, w.name + ' sem o sinal');
    assert.equal(a.type, 'n8n-nodes-base.postgres');
    assert.match(a.parameters.query, new RegExp('ml\\.marcar_sucesso\\(' + num + '::smallint, \\$1, \\$2\\)'));
    assert.match(a.parameters.options.queryReplacement, /^=\{\{ \[ \$execution\.id, JSON\.stringify\(/);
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
  assert.match(no(w01, 'Leia-me').parameters.content, /só sai das abertas pela `ml\.regra_que_fecha`[\s\S]*só fecha pelo caminho dela/);
});
caso('todo workflow tem o sinal, menos as exceções explicadas; quem é chamado devolve o mesmo resultado de antes', () => {
  const EXCECOES = ['07', '08', '18', '30'];
  let com = 0;
  for (const f of fs.readdirSync('n8n').filter(x => x.endsWith('.json'))) {
    const w = JSON.parse(fs.readFileSync('n8n/' + f, 'utf8'));
    const num = w.name.slice(0, 2);
    const a = no(w, 'Anotar que rodou bem');
    if (EXCECOES.includes(num)) { assert.ok(!a, w.name + ' é exceção e tem o sinal'); continue; }
    assert.ok(a, w.name + ' sem o sinal');
    assert.match(a.parameters.query, new RegExp('ml\\.marcar_sucesso\\(' + Number(num) + '::smallint, \\$1, \\$2\\)'), w.name);
    assert.deepEqual(conferirSinal(w), [], w.name);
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
// O sinal pelo caminho (DEC-412): roda a expressão do sinal com um $ que diz quais nós rodaram nesta execução.
const listaDoSinal = (w, rodaram) => {
  const exp = no(w, 'Anotar que rodou bem').parameters.options.queryReplacement;
  const [id, nos] = new Function('$execution', '$', 'return ' + exp.slice(3, -2))({ id: 'exec-1' }, n => {
    if (!w.nodes.some(x => x.name === n)) throw new Error('nó que não existe: ' + n);
    return { isExecuted: rodaram.includes(n) };
  });
  assert.equal(id, 'exec-1');
  const o = JSON.parse(nos);
  assert.deepEqual(Object.keys(o), ['rodaram', 'fora']);
  return o.rodaram;
};
const foraDoSinal = w => JSON.parse(new Function('$execution', '$', 'return ' + no(w, 'Anotar que rodou bem').parameters.options.queryReplacement.slice(3, -2))({ id: 'x' }, () => ({ isExecuted: false }))[1]).fora;
caso('o sinal leva só os nós que rodaram nesta execução, limpos como o 01 limpa o nó da falha (DEC-412)', () => {
  // O 01 limpa o nó da falha com esta mesma regra: o nome da lista bate com o da falha.
  assert.match(no(w01, 'Montar a falha').parameters.jsCode, /replace\(\/\[\^\\p\{L\}\\p\{N\} \.:\(\)_-\]\/gu, ''\)/);
  for (const f of fs.readdirSync('n8n').filter(x => x.endsWith('.json'))) {
    const w = JSON.parse(fs.readFileSync('n8n/' + f, 'utf8'));
    if (!no(w, 'Anotar que rodou bem')) continue;
    const antes = antesDoSinal(w);
    assert.ok(antes.length > 0 && !antes.includes('Anotar que rodou bem'), w.name);
    // Todo gatilho de onde se chega ao sinal está na lista; nenhum nó rodou, lista vazia.
    for (const g of w.nodes.filter(ehGatilho)) if (antes.includes(g.name)) assert.deepEqual(listaDoSinal(w, [g.name]), [g.name.replace(/[^\p{L}\p{N} .:()_-]/gu, '').trim()], w.name);
    assert.deepEqual(listaDoSinal(w, []), [], w.name);
  }
});
caso('dois gatilhos (o 31): o caminho de um não leva os nós do outro', () => {
  const w = ler('31 - Avisos - Resumo');
  const de = g => { const r = new Set([g]); let mudou = true; while (mudou) { mudou = false; for (const [a, c] of Object.entries(w.connections)) if (r.has(a)) for (const o of c.main || []) for (const x of o || []) if (!r.has(x.node)) { r.add(x.node); mudou = true; } } return [...r]; };
  const hora = de('De hora em hora'), dez = de('De 10 em 10 minutos');
  const soDaHora = hora.filter(x => !dez.includes(x) && x !== 'Anotar que rodou bem');
  assert.ok(soDaHora.length > 0, 'o 31 sem nó só do caminho de hora em hora');
  const lista = listaDoSinal(w, dez);
  for (const x of soDaHora) assert.ok(!lista.includes(x), 'o caminho de 10 minutos levou ' + x);
});
caso('o subworkflow (o 22) e o webhook (o 20): a lista é a dos nós que rodaram, o resto fica de fora', () => {
  for (const nome of ['22 - Conversas - Enviar', '20 - Conversas - Receber mensagem']) {
    const w = ler(nome);
    const antes = antesDoSinal(w);
    const metade = antes.filter((_, i) => i % 2 === 0);
    assert.deepEqual(listaDoSinal(w, metade), metade.map(x => x.replace(/[^\p{L}\p{N} .:()_-]/gu, '').trim()), nome);
  }
});
caso('os nós fora de qualquer caminho até o sinal vão na lista fixa "fora": a falha deles conta pelo workflow (DEC-412)', () => {
  const w95 = ler('95 - API - Ficha do site da AVX'), w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)');
  const alertas = w95.nodes.filter(n => /^Parar com alerta/.test(n.name)).map(n => limpar(n.name));
  assert.ok(alertas.length >= 3, 'o 95 sem os "Parar com alerta"');
  for (const a of alertas) assert.ok(foraDoSinal(w95).includes(a), a);
  assert.ok(foraDoSinal(w17).includes(limpar('Parar: não saiu ao Jean')));
  let devolver = 0;
  for (const f of fs.readdirSync('n8n').filter(x => x.endsWith('.json'))) {
    const w = JSON.parse(fs.readFileSync('n8n/' + f, 'utf8'));
    if (!no(w, 'Anotar que rodou bem')) continue;
    const fora = foraDoSinal(w), antes = antesDoSinal(w).map(limpar);
    // Todo nó (menos as notas e o sinal) está num caminho até o sinal ou na lista "fora", nunca nos dois.
    for (const n of w.nodes) if (n.type !== 'n8n-nodes-base.stickyNote' && n.name !== 'Anotar que rodou bem') assert.ok(antes.includes(limpar(n.name)) !== fora.includes(limpar(n.name)), w.name + ': ' + n.name);
    if (no(w, 'Devolver o resultado')) { assert.ok(fora.includes('Devolver o resultado'), w.name); devolver++; }
  }
  assert.ok(devolver >= 20, 'poucos "Devolver o resultado": ' + devolver);
});
caso('o conferir_n8n.mjs acusa o "Parar com alerta" novo sem nó de prova, no workflow com efeito (DEC-538)', () => {
  const conferir = muda => {
    const w = ler('95 - API - Ficha do site da AVX'), d = fs.mkdtempSync(path.join(os.tmpdir(), 'ml-prova-'));
    muda(w); aplicar(w);
    fs.writeFileSync(path.join(d, w.name + '.json'), JSON.stringify(w));
    const r = spawnSync('node', ['scripts/conferir_n8n.mjs', '--pasta', d], { encoding: 'utf8' });
    fs.rmSync(d, { recursive: true });
    return r.stdout + r.stderr;
  };
  assert.doesNotMatch(conferir(() => {}), /nó de prova/);
  assert.match(conferir(w => w.nodes.push({ ...no(w, 'Parar com alerta (gravar)'), id: 'novo', name: 'Parar com alerta (novo)' })),
    /a falha no nó "Parar com alerta \(novo\)", fora do caminho até o "Anotar que rodou bem", precisa do nó de prova/);
  // A prova que deixou de levar ao sinal também.
  assert.match(conferir(w => { w.connections = JSON.parse(JSON.stringify(w.connections).replaceAll('"Gravar a ficha"', '"Outro nome"')); no(w, 'Gravar a ficha').name = 'Outro nome'; }),
    /o nó de prova "Gravar a ficha" não está no caminho/);
});
caso('o conferir_n8n.mjs recusa o sinal com a lista velha (DEC-412)', () => {
  const d = fs.mkdtempSync(path.join(os.tmpdir(), 'sinal-'));
  const w = JSON.parse(fs.readFileSync('n8n/92 - API - Consultar leads.json', 'utf8'));
  no(w, 'Anotar que rodou bem').parameters.options.queryReplacement = '={{ [ $execution.id ] }}';
  fs.writeFileSync(path.join(d, w.name + '.json'), JSON.stringify(w));
  const r = spawnSync('node', ['scripts/conferir_n8n.mjs', '--pasta', d], { encoding: 'utf8' });
  fs.rmSync(d, { recursive: true });
  assert.match(r.stdout + r.stderr, /não leva a lista dos nós de antes dele/);
});
console.log(`As falhas e os comandos: ${n} casos certos.`);
