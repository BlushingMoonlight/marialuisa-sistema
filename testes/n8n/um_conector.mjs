// Teste: o conector único do Projeto (DEC-628; travas 15, 25 e 173). O 18 só atende com o login do n8n, os 16 comandos são
// ferramentas dele, nenhum comando tem porta própria, e o resultado ou a recusa voltam ao Projeto. Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/um_conector.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { perigos, COMANDOS_18, PEDIDO_DO_COMANDO } from '../../scripts/regras_n8n.mjs';
let n = 0; const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const copia = w => structuredClone(w);
const w18 = ler('18 - Comandos - Leitura do Projeto'), w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)');
const GATILHO = 'Leitura do Projeto', TRAVA = /trava 173/;
const recusa = (w, muda, padrao) => { const c = copia(w); muda(c); assert.ok(perigos(c).some(p => padrao.test(p)), `passou: ${padrao}`); };

caso('o 18 só atende com o login do n8n e a permissão de rodar', () => {
  const p = no(w18, GATILHO).parameters;
  assert.equal(p.authentication, 'n8nOAuth2'); assert.equal(p.requireExecuteAccess, true); assert.equal(p.includeUserInOutput, false);
  assert.deepEqual(perigos(w18), []);
  for (const v of [undefined, 'none', 'bearerAuth', 'headerAuth']) recusa(w18, c => { no(c, GATILHO).parameters.authentication = v; }, TRAVA);
  recusa(w18, c => { no(c, GATILHO).typeVersion = 1.1; }, TRAVA);
  recusa(w18, c => { no(c, GATILHO).parameters.requireExecuteAccess = false; }, TRAVA);
});

caso('os 16 comandos são ferramentas do 18, cada uma só com a origem fixa e o pedido', () => {
  const comandos = w18.nodes.filter(x => x.name.startsWith('Comando '));
  assert.deepEqual(comandos.map(x => x.name).sort(), Object.keys(COMANDOS_18).sort()); assert.equal(comandos.length, 16);
  assert.equal(w18.nodes.filter(x => /Tool$|toolWorkflow$/.test(x.type)).length, 25);
  for (const x of comandos) {
    assert.match(x.name, /^[A-Za-z ]{1,64}$/, 'o n8n troca o acento por _ no nome da ferramenta');
    assert.equal(x.parameters.workflowId.value, 'nome:' + COMANDOS_18[x.name]);
    assert.deepEqual(x.parameters.workflowInputs.value, { de: 'projeto', pedido: PEDIDO_DO_COMANDO });
    assert.equal(x.retryOnFail, undefined, 'comando não se repete sozinho');
    assert.deepEqual(w18.connections[x.name].ai_tool[0].map(y => y.node), [GATILHO]);
  }
  const um = 'Comando criar missao';
  recusa(w18, c => { no(c, um).parameters.workflowInputs.value.de = "={{ $fromAI('de', 'x', 'string') }}"; }, TRAVA);
  recusa(w18, c => { no(c, um).parameters.description = 'Cria uma missão.'; }, TRAVA);
  recusa(w18, c => { no(c, um).parameters.workflowId.value = 'nome:22 - Conversas - Enviar'; }, /chama outro workflow/);
  recusa(w18, c => { no(c, um).parameters.workflowId.value = 'nome:' + COMANDOS_18['Comando parar tudo']; }, /chama outro workflow/);
});

caso('nenhum comando tem porta própria, nem pelo MCP da instância', () => {
  for (const nome of Object.values(COMANDOS_18)) {
    const w = ler(nome);
    assert.deepEqual(perigos(w), [], nome);
    assert.deepEqual(w.nodes.filter(x => /trigger$/i.test(x.type) || x.type.endsWith('.webhook')).map(x => x.type), ['n8n-nodes-base.executeWorkflowTrigger'], nome);
    assert.ok(!w.nodes.some(x => x.webhookId), nome); assert.equal(w.settings.callerPolicy, 'workflowsFromSameOwner', nome);
    recusa(w, c => c.nodes.push({ name: 'Porta', type: 'n8n-nodes-base.webhook', typeVersion: 2, parameters: { path: 'x' } }), TRAVA);
    recusa(w, c => c.nodes.push({ name: 'Porta', type: 'n8n-nodes-base.formTrigger', typeVersion: 2, parameters: {} }), TRAVA);
    recusa(w, c => { c.settings.callerPolicy = 'any'; }, TRAVA);
    recusa(w, c => { c.settings.availableInMCP = true; }, /trava 15/);
  }
  for (const f of fs.readdirSync('n8n').filter(x => x.endsWith('.json'))) assert.notEqual(JSON.parse(fs.readFileSync('n8n/' + f, 'utf8')).settings.availableInMCP, true, f);
});

caso('só o 18 e o 17 chamam comando, e o 17 não se passa pelo Projeto', () => {
  assert.deepEqual(perigos(w17), []);
  const chamada = nome => ({ name: 'Chamar', type: 'n8n-nodes-base.executeWorkflow', typeVersion: 1.2, parameters: { workflowId: { __rl: true, value: 'nome:' + nome, mode: 'id' }, workflowInputs: { value: {} } } });
  const w21 = ler('21 - Conversas - Responder');
  for (const nome of Object.values(COMANDOS_18)) recusa(w21, c => c.nodes.push(chamada(nome)), TRAVA);
  for (const nome of Object.values(COMANDOS_18).filter(x => /^(55|70|71|72)/.test(x))) recusa(w17, c => c.nodes.push(chamada(nome)), TRAVA);
  recusa(w17, c => { no(c, 'Rodar o 10 (Criar missão)').parameters.workflowInputs.value.de = 'projeto'; }, TRAVA);
});

caso('a origem vem de fora do pedido, e o pedido quebrado não vira ordem', () => {
  const preparar = (nome, e) => new Function('$input', '$', no(ler(nome), 'Preparar o pedido').parameters.jsCode)({ first: () => ({ json: e }), all: () => [{ json: e }] }, () => undefined)[0].json;
  const pt = '13 - Comandos - Parar tudo';
  assert.equal(preparar(pt, { de: 'projeto', pedido: '{"ligado":true}' }).ligado, 'true');
  for (const ruim of ['', 'liga', '[true]', 'null', '"x"', undefined]) assert.equal(preparar(pt, { de: 'projeto', pedido: ruim }).ligado, '', String(ruim));
  // O preço combinado é só do Projeto: o pedido que diz "de" por dentro continua do 17.
  const preco = { acao: 'preco_combinado', contato_id: '5', valor: '250', de: 'projeto' };
  assert.equal(JSON.parse(preparar('60 - CRM - Atualizar o CRM', { pedido: JSON.stringify(preco) }).campos).acao, 'so_pelo_projeto');
  assert.equal(JSON.parse(preparar('60 - CRM - Atualizar o CRM', { de: 'projeto', pedido: JSON.stringify(preco) }).campos).acao, 'preco_combinado');
  // Os que o 17 não chama não aceitam pedido sem a origem.
  assert.deepEqual(JSON.parse(preparar('70 - Ajustes - Mudar touch point', { pedido: '{"acao":"ligar","nome":"x"}' }).pedido), { acao: '', nome: '' });
});

caso('o resultado do banco volta ao Projeto, também a recusa e com nada para enviar', () => {
  for (const [nome, banco, fim] of [['10 - Comandos - Criar missão', 'Criar a missão', 'Enviar agora (22)'], ['12 - Comandos - Pausar missão', 'Pausar, retomar ou encerrar', 'Enviar agora (22)'],
    ['14 - Comandos - Pedir parecer', 'Pedir o parecer', 'Montar o parecer (40)'], ['19 - Comandos - Mudar janela', 'Mudar a janela', 'Enviar agora (22)']]) {
    const w = ler(nome), js = no(w, 'Devolver o resultado').parameters.jsCode;
    const $ = de => x => ({ isExecuted: x === fim, first: () => ({ json: { de } }), all: () => [{ json: x === banco ? { r: { ok: false, motivo: 'inventado' } } : { envio: 1 } }] });
    assert.deepEqual(new Function('$', js)($('projeto')), [{ json: { r: { ok: false, motivo: 'inventado' } } }], nome);
    assert.deepEqual(new Function('$', js)($(undefined)), [{ json: { envio: 1 } }], nome);
    assert.equal(no(w, fim).alwaysOutputData, true, nome + ': sem nada para enviar, o caminho ainda chega ao fim');
  }
  assert.deepEqual(ler('14 - Comandos - Pedir parecer').connections['Pode fazer?'].main[1].map(x => x.node), ['Devolver o resultado']);
  for (const nome of Object.values(COMANDOS_18)) assert.ok(no(ler(nome), 'Devolver o resultado'), nome);
});
console.log(`O conector único: ${n} casos certos.`);
