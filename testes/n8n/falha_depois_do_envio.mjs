// Teste: uma falha em qualquer nó do 22 depois de a Evolution aceitar o envio nunca manda a mensagem de novo nem a deixa sem
// registro (DEC-525, trava 158), e o "Devolver o resultado" tenta de novo em todo workflow chamado por outro.
// Anda pelas ligações do 22 de verdade, com cada nó falhando de cada vez; o que o banco faz com cada chamada está no
// testes/banco/274_falha_depois_do_envio.sql. Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/falha_depois_do_envio.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import crypto from 'node:crypto';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const w22 = ler('22 - Conversas - Enviar'), w25 = ler('25 - Conversas - Falar com a Evolution');
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const expr = (e, amb) => new Function(...Object.keys(amb), 'return (' + String(e).replace(/^=\{\{/, '').replace(/\}\}$/, '') + ')')(...Object.values(amb));

// O banco de brincadeira, com as mesmas regras (a mensagem reservada só sai da reserva enviada, retida ou recusada).
const rodada = (saida, { cai = '', caiSempre = true } = {}) => {
  const b = { estado: 'na_fila', reservada: true, id: null };
  const item = { mensagem_id: 7, missao_id: 3 };
  const $ = () => ({ item: { json: item } });
  let nome = 'Saiu pelo WhatsApp?', j = saida;
  for (let passos = 0; passos < 20; passos++) {
    const x = no(w22, nome);
    // Falha em todas as tentativas, ou só na primeira (e o que tenta de novo se recupera).
    const falhou = nome === cai && (caiSempre || !x.retryOnFail);
    if (falhou && x.onError !== 'continueRegularOutput') break;
    let sai = 0;
    if (x.type === 'n8n-nodes-base.if') sai = expr(x.parameters.conditions.conditions[0].leftValue, { $json: j, $ }) === true ? 0 : 1;
    else if (nome === 'Ler a resposta do envio') {
      j = falhou ? { error: 'Node execution failed' }
        : new Function('$input', '$env', 'require', x.parameters.jsCode)({ first: () => ({ json: j }) }, { ML_HMAC_CHAVE: 'chave-de-teste' }, () => crypto)[0].json;
    } else if (nome === 'Marcar enviada') {
      const [id, evo, lid] = expr(x.parameters.options.queryReplacement, { $json: j, $ });
      assert.equal(id, 7); assert.equal(typeof evo, 'string'); assert.equal(typeof lid, 'string');
      Object.assign(b, { estado: 'enviada', reservada: false, id: evo });
    } else if (nome === 'Anotar a falha') {
      const [id, , erro] = expr(x.parameters.options.queryReplacement, { $json: j, $ });
      assert.equal(id, 7); b.erro = erro;
      const incerto = /envio_sem_resposta|timeout|timed out|econnaborted|econnreset/i.test(erro);
      Object.assign(b, incerto ? { estado: 'retida', reservada: false } : { estado: 'na_fila', reservada: false });
      j = { f: { retida: incerto, motivo: 'envio_incerto' }, missao_id: '3' };
    } else if (nome === 'Uma de cada vez' || nome.startsWith('Avisar')) break;
    nome = (w22.connections[nome].main[sai] || [])[0].node;
  }
  // O que ficou reservado vira envio incerto em 5 minutos (ml.envios_presos); só a "na_fila" sem reserva sai de novo.
  b.saiDeNovo = b.estado === 'na_fila' && !b.reservada;
  b.registrada = b.estado !== 'na_fila' || b.reservada;
  return b;
};
const ACEITOU = { key: { id: 'ABC123', remoteJid: '123456789@lid' } };

caso('o envio aceito, com cada nó de depois falhando de cada vez: nunca sai de novo e sempre fica registrado', () => {
  const certo = rodada(ACEITOU);
  assert.deepEqual([certo.estado, certo.id, certo.saiDeNovo], ['enviada', 'ABC123', false]);
  // Todos os nós de onde o 22 anda depois da resposta da Evolution, tirados das ligações.
  const depois = new Set(), fila = ['Mandar pelo WhatsApp (25)', 'Mandar o material (25)'];
  while (fila.length) for (const o of (w22.connections[fila.shift()] || { main: [] }).main) for (const c of o || []) if (!depois.has(c.node) && c.node !== 'Uma de cada vez') { depois.add(c.node); fila.push(c.node); }
  for (const x of ['Saiu pelo WhatsApp?', 'Ler a resposta do envio', 'Marcar enviada', 'Anotar que rodou bem', 'Devolver o resultado']) assert.ok(depois.has(x), x);
  for (const x of depois) for (const caiSempre of [true, false]) {
    const b = rodada(ACEITOU, { cai: x, caiSempre });
    assert.equal(b.saiDeNovo, false, x + ': saiu de novo'); assert.equal(b.registrada, true, x + ': ficou sem registro');
  }
  // A leitura do id que falha não para o caminho: enviada, sem o id.
  assert.deepEqual([rodada(ACEITOU, { cai: 'Ler a resposta do envio' }).estado, rodada(ACEITOU, { cai: 'Ler a resposta do envio' }).id], ['enviada', '']);
});
caso('o 25 que para no meio é envio incerto; só a recusa que a Evolution devolveu volta à fila', () => {
  const parou = rodada({ error: { message: 'Node execution failed' } });
  assert.deepEqual([parou.estado, parou.saiDeNovo], ['retida', false]); assert.match(parou.erro, /^envio_sem_resposta/);
  assert.equal(rodada({ error: 'texto solto' }).saiDeNovo, false);
  const recusou = rodada({ evolucao_falhou: true, error: { code: 'ERR_BAD_REQUEST', message: 'Request failed with status code 400', status: 400 } });
  assert.deepEqual([recusou.estado, recusou.saiDeNovo], ['na_fila', true]); assert.doesNotMatch(recusou.erro, /envio_sem_resposta/);
  assert.equal(rodada({ evolucao_falhou: true, error: { code: 'ECONNABORTED', message: 'timeout of 45000ms exceeded' } }).saiDeNovo, false);
  // No 25, depois de a Evolution aceitar, nenhum nó roda: a resposta dela é o resultado.
  assert.deepEqual(w25.connections['Mandar pela principal'].main[0] || [], []);
  assert.equal(no(w25, 'Mandar pela principal').retryOnFail, undefined, 'o envio nunca tenta de novo sozinho');
});
caso('o "Devolver o resultado" tenta 3 vezes em todo workflow chamado, e só lê o fim que rodou', () => {
  let quantos = 0;
  for (const f of fs.readdirSync('n8n').filter(x => x.endsWith('.json'))) {
    const w = JSON.parse(fs.readFileSync('n8n/' + f, 'utf8')), d = no(w, 'Devolver o resultado');
    if (!d) continue;
    quantos++;
    assert.deepEqual([d.retryOnFail, d.maxTries, d.waitBetweenTries], [true, 3, 1000], w.name);
    // O $('nó').all() de um nó que não rodou estoura no n8n: todo fim é conferido antes.
    const fins = JSON.parse(d.parameters.jsCode.match(/const fins = (\[.*\]);/)[1]);
    for (const rodou of [null, ...fins]) {
      const $ = nome => ({ isExecuted: nome === rodou, first: () => ({ json: {} }), all: () => { if (nome !== rodou) throw new Error(`Node '${nome}' hasn't been executed`); return [{ json: { fim: nome } }]; } });
      assert.deepEqual(new Function('$', d.parameters.jsCode)($), rodou ? [{ json: { fim: rodou } }] : [], w.name);
    }
  }
  assert.ok(quantos >= 20, 'poucos: ' + quantos);
  for (const [w, x] of [[w22, 'Ler a resposta do envio'], [w22, 'Marcar enviada'], [w22, 'Anotar a falha'], [w25, 'Montar a chamada'], [w25, 'Devolver a falha']]) assert.equal(no(w, x).retryOnFail, true, x);
});
caso('o fim que chama outro workflow deixa o "metadata" no item, e o "Devolver o resultado" devolve sem ele (DEC-542)', () => {
  // A regra do nó de código do n8n (2.40.5, o validateTopLevelKeys): com "json" no item, só estas chaves passam.
  const ACEITAS = ['json', 'binary', 'pairedItem', 'error', 'index'];
  let quantos = 0;
  for (const f of fs.readdirSync('n8n').filter(x => x.endsWith('.json'))) {
    const w = JSON.parse(fs.readFileSync('n8n/' + f, 'utf8')), d = no(w, 'Devolver o resultado');
    if (!d) continue;
    for (const fim of JSON.parse(d.parameters.jsCode.match(/const fins = (\[.*\]);/)[1])) {
      if (no(w, fim).type !== 'n8n-nodes-base.executeWorkflow') continue;
      quantos++;
      const item = { json: { ok: true }, pairedItem: { item: 0 }, metadata: { subExecution: { executionId: '1', workflowId: 'inventado' } } };
      const $ = nome => ({ isExecuted: nome === fim, first: () => ({ json: {} }), all: () => [item] });
      const saiu = new Function('$', d.parameters.jsCode)($);
      for (const i of saiu) for (const c of Object.keys(i)) assert.ok(ACEITAS.includes(c), `${w.name}, ${fim}: o n8n recusa "${c}"`);
      assert.deepEqual(saiu, [{ json: { ok: true }, pairedItem: { item: 0 } }], w.name);
    }
  }
  assert.ok(quantos >= 20, 'poucos: ' + quantos);
});
console.log(`A falha depois do envio: ${n} casos certos.`);
