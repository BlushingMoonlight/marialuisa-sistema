// Teste: a API dos negócios nos workflows (ADR 0014, DEC-256; travas 71 e 87). O 90, o 91 e o 92 ficam nos endereços
// fixos, fora do MCP. O 90 só calcula o SHA-256 da chave e o HMAC do telefone: quem decide é o banco. O 92 está sem uso e só responde 403 (DEC-637). O 93 só chama a
// ml.api_trabalhar_eventos. O 70 é um comando da lista fechada (no MCP) e só passa a ação e o nome.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/api.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import crypto from 'node:crypto';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }] });
const rodar = (w, nome, entrada, nos = {}, env = {}) => new Function('$', '$input', '$env', 'require', no(w, nome).parameters.jsCode)(
  n => nos[n] || mk({}), mk(entrada), env, require);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w90 = ler('90 - API - Receber eventos'), w91 = ler('91 - API - Receber conhecimento');
const w92 = ler('92 - API - Consultar leads'), w93 = ler('93 - API - Trabalhar eventos');
const w70 = ler('70 - Ajustes - Mudar touch point');
const sha = t => crypto.createHash('sha256').update(t).digest('hex');

caso('as portas: endereço fixo, POST, resposta pelo nó, fora do MCP e sem guardar execuções', () => {
  for (const [w, c] of [[w90, 'api/v1/eventos'], [w91, 'api/v1/conhecimento'], [w92, 'api/v1/leads']]) {
    const g = w.nodes.find(x => x.type === 'n8n-nodes-base.webhook');
    assert.equal(g.parameters.path, c); assert.equal(g.parameters.httpMethod, 'POST');
    assert.equal(g.parameters.responseMode, 'responseNode');
    assert.equal(w.settings.availableInMCP, false); assert.equal(w.settings.saveDataSuccessExecution, 'none');
    if (w !== w92) assert.equal(no(w, 'Responder').parameters.options.responseCode, '={{ $json.r.codigo }}');
  }
  assert.equal(w93.settings.availableInMCP, false);
});

caso('a regra fica no banco: cada porta chama só a sua função', () => {
  const consultas = w => w.nodes.filter(x => x.type === 'n8n-nodes-base.postgres' && x.name !== 'Anotar que rodou bem').map(x => x.parameters.query);
  assert.deepEqual(consultas(w90), ["SELECT ml.normalizar_numero(NULLIF($1::text, '')) AS numero;", 'SELECT ml.api_receber_evento($1, NULLIF($2::text, \'\')::jsonb, NULLIF($3::text, \'\')::integer, $4) AS r;']);
  assert.deepEqual(consultas(w91), ['SELECT ml.api_publicar_conhecimento_github(NULLIF($1::text, \'\')::jsonb, NULLIF($2::text, \'\')::jsonb, NULLIF($3::text, \'\')::integer) AS r;']);
  assert.deepEqual(consultas(w92), []);
  assert.deepEqual(consultas(w93).map(q => q.split('\n').pop()), ['SELECT t.r, ml.mesma_pessoa_do_site() AS mp, ml.textos_fixos_a_enfileirar() AS textos FROM (SELECT ml.api_trabalhar_eventos() AS r OFFSET 0) t;', 'SELECT ml.leads_para_avisar() AS l;',
    'SELECT ml.leads_avisados(NULLIF($1::text, \'\')::jsonb) AS avisados;', 'SELECT retomada_id, missao_id FROM ml.chats_a_fazer(5);',
    'SELECT ml.respostas_para_avisar() AS r;', 'SELECT ml.escaladas_para_lembrar() AS r;']);
  // O "Separar os avisos" só deixa passar a conta apagada (DEC-610), o pedido do chat do site (DEC-506) e a mesma pessoa da ficha do site (DEC-452).
  const separar = j => new Function('$input', no(w93, 'Separar os avisos').parameters.jsCode)({ first: () => ({ json: j }) }).map(x => x.json.evento);
  assert.deepEqual(separar({ r: { avisos: [{ evento: 'conta_apagada', detalhe: 'x' }, { evento: 'orcamento_pedido', detalhe: 'x' }, { evento: 'lead_novo' }, { evento: 'mesma_pessoa', detalhe: { a: 1 } }] },
    mp: { avisos: [{ evento: 'mesma_pessoa', detalhe: { sugestao_id: 1 } }, { evento: 'conta_apagada', detalhe: { a: 1 } }, { evento: 'mesma_pessoa', detalhe: 'texto' }] } }),
    ['conta_apagada', 'mesma_pessoa']);
  // O 93 só chama o 30, com os avisos dos eventos e o lead novo, e o 21, com a vez do chat do site
  // (DEC-284), a resposta de um contato (DEC-353) e o lembrete da escalada esperando (DEC-426); nada de fora.
  assert.deepEqual(w93.nodes.filter(x => x.name !== 'Anotar que rodou bem').map(x => x.type).sort(), ['n8n-nodes-base.code', 'n8n-nodes-base.code', 'n8n-nodes-base.code', 'n8n-nodes-base.code', 'n8n-nodes-base.executeWorkflow', 'n8n-nodes-base.executeWorkflow', 'n8n-nodes-base.executeWorkflow', 'n8n-nodes-base.executeWorkflow', 'n8n-nodes-base.executeWorkflow', 'n8n-nodes-base.if', 'n8n-nodes-base.if', 'n8n-nodes-base.postgres', 'n8n-nodes-base.postgres', 'n8n-nodes-base.postgres', 'n8n-nodes-base.postgres', 'n8n-nodes-base.postgres', 'n8n-nodes-base.postgres', 'n8n-nodes-base.scheduleTrigger', 'n8n-nodes-base.splitInBatches', 'n8n-nodes-base.stickyNote']);
  assert.deepEqual(w93.nodes.filter(x => /executeWorkflow/.test(x.type)).map(x => x.parameters.workflowId.value), ['nome:30 - Avisos - Avisar o Jean', 'nome:30 - Avisos - Avisar o Jean', 'nome:21 - Conversas - Responder', 'nome:30 - Avisos - Avisar o Jean', 'nome:30 - Avisos - Avisar o Jean']);
  // O 91 só busca as chaves públicas do GitHub (DEC-630; o testes/n8n/prova_do_github.mjs).
  for (const w of [w90, w92]) assert.ok(!w.nodes.some(x => /httpRequest|executeWorkflow|evolution/i.test(x.type)), w.name + ' não chama nada de fora');
  assert.ok(!w93.nodes.some(x => /httpRequest|evolution/i.test(x.type)), w93.name + ' não chama nada de fora');
});

caso('o 90: o SHA-256 da chave (nunca a chave), o tamanho e o telefone só com dígitos', () => {
  const corpo = { versao: 1, tipo: 'formulario.enviado', pessoa: { telefone: '5511934560' + '981', nome: 'Pessoa Inventada' } };
  const r = rodar(w90, 'Conferir o pedido', { headers: { 'x-ml-chave': ' chave-inventada-com-mais-de-32-letras ' }, body: corpo })[0].json;
  assert.equal(r.chave_hash, sha('chave-inventada-com-mais-de-32-letras'));
  assert.ok(!JSON.stringify(r).includes('chave-inventada-com'));
  assert.equal(r.tamanho, Buffer.byteLength(JSON.stringify(corpo)));
  assert.equal(r.telefone, '5511934560' + '981');
  const s = rodar(w90, 'Conferir o pedido', { headers: {}, body: { pessoa: { telefone: '+55 (11) 9' } } })[0].json;
  assert.equal(s.chave_hash, ''); assert.equal(s.telefone, '');
  assert.equal(rodar(w90, 'Conferir o pedido', { headers: {}, body: undefined })[0].json.corpo, 'null');
  assert.equal(rodar(w90, 'Conferir o pedido', { headers: { 'x-ml-chave': 'curta' }, body: {} })[0].json.chave_hash, '', 'a chave curta');
  assert.ok(!rodar(w90, 'Conferir o pedido', { headers: {}, body: { dados: { m: 'a\u0000b' } } })[0].json.corpo.includes('\\u0000'), 'o caractere nulo');
});

caso('o 90: o HMAC do número normalizado, com a chave do servidor', () => {
  for (const w of [w90]) {
    const nos = { 'Conferir o pedido': mk({ chave_hash: 'x', corpo: '{}', tamanho: 2 }) };
    const r = rodar(w, 'Calcular o HMAC', { numero: '5511934560' + '981' }, nos, { ML_HMAC_CHAVE: 'k' })[0].json;
    assert.equal(r.telefone_hmac, crypto.createHmac('sha256', 'k').update('5511934560' + '981').digest('hex'));
    assert.equal(rodar(w, 'Calcular o HMAC', { numero: null }, nos, {})[0].json.telefone_hmac, '');
    assert.throws(() => rodar(w, 'Calcular o HMAC', { numero: '5511934560' + '981' }, nos, {}), /sem_chave_hmac/);
  }
});

caso('o 92, sem uso: responde sempre 403, sem ler o pedido nem perguntar nada ao banco (DEC-637)', () => {
  assert.deepEqual(w92.nodes.filter(x => x.type !== 'n8n-nodes-base.stickyNote').map(x => x.name), ['Receber a consulta', 'Responder', 'Anotar que rodou bem']);
  const p = no(w92, 'Responder').parameters;
  assert.equal(p.options.responseCode, 403); assert.deepEqual(JSON.parse(p.responseBody), { erro: 'sem_uso' });
  assert.deepEqual(w92.connections['Receber a consulta'].main, [[{ node: 'Responder', type: 'main', index: 0 }]]); assert.equal(w92.active, true);
  assert.doesNotMatch(JSON.stringify(w92.nodes.filter(x => x.type !== 'n8n-nodes-base.stickyNote')), /x-ml-chave|ML_HMAC_CHAVE|\.body|headers/);
});

caso('o 70: pelo conector do 18, só a ação e o nome, e a regra no banco', () => {
  assert.equal(w70.settings.availableInMCP, false);
  assert.equal(no(w70, 'Rodar o comando').parameters.query, 'SELECT ml.mudar_touch_point(NULLIF($1::text, \'\')::jsonb) AS r;');
  const r = rodar(w70, 'Preparar o pedido', { de: 'projeto', pedido: JSON.stringify({ acao: ' ligar ', nome: 'teste.eventos', marca: 'avx', ligado: true }) })[0].json;
  assert.deepEqual(JSON.parse(r.pedido), { acao: 'ligar', nome: 'teste.eventos' });
});
console.log(`api: ${n} casos certos.`);
