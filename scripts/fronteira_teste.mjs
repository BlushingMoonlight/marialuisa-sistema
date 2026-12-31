#!/usr/bin/env node
// Testa o scripts/fronteira.mjs com um repositório inventado, na memória (ADR 0026). O mesmo arquivo nos três
// repositórios. Como rodar: node scripts/fronteira_teste.mjs
import assert from 'node:assert/strict';
import { conferir, conferirContrato, conferirCorpo, contar, listaDoCodigo, objetosDoSql, procurar, quebras } from './fronteira.mjs';

const copia = o => JSON.parse(JSON.stringify(o));
const API = 'docs/api/loja.v1.json', FLUXO = 'n8n/90 - Receber.json';
const contrato = { openapi: '3.0.3', info: { title: 'Loja', version: '1.0.0', 'x-dono': 'loja' }, security: [{ chave: [] }], paths: { '/webhook/api/v1/pedido': { post: {
  operationId: 'pedir', 'x-feito-em': { arquivo: FLUXO }, requestBody: { content: { 'application/json': { schema: { $ref: '#/components/schemas/Pedido' } } } },
  responses: { 200: { description: 'ok', content: { 'application/json': { schema: { $ref: '#/components/schemas/Resposta' } } } } } } } },
components: { securitySchemes: { chave: { type: 'apiKey', in: 'header', name: 'x-chave' }, token: { type: 'http', scheme: 'bearer' } }, schemas: {
  Pedido: { type: 'object', additionalProperties: false, required: ['id'], properties: { id: { type: 'string', maxLength: 10 }, tipo: { type: 'string', enum: ['a', 'b'] }, eu: { $ref: '#/components/schemas/Pedido' } } },
  Resposta: { type: 'object', required: ['ok'], properties: { ok: { type: 'boolean' }, estado: { type: 'string', enum: ['x'] } } } } } };
const fluxo = { active: true, nodes: [{ name: 'Receber', type: 'n8n-nodes-base.webhook', parameters: { httpMethod: 'POST', path: 'api/v1/pedido' } },
  { name: 'Montar', type: 'n8n-nodes-base.code', parameters: { jsCode: '// custa 77 no comentário\nreturn h["x-chave"] && "custa 77";' } }] };
const sql = corpo => `CREATE OR REPLACE FUNCTION l.conta()\nRETURNS text LANGUAGE sql AS $fn$\n${corpo}\n$fn$;\n`;
const cfg = { contratos: [API], escopos: { sql: { tipo: 'sql', caminhos: ['sql/'] }, n8n: { tipo: 'n8n', caminhos: ['n8n/'] }, manuais: { tipo: 'texto', caminhos: ['manuais/'], extensoes: ['.md'] } },
  provas: [{ nome: 'os campos', igual_a: `${API}#/components/schemas/Pedido/properties`, onde: [{ funcao: 'l.campos', lista: 'NOT IN \\(([^)]*)\\)' }] }],
  regras: [{ id: 'preco', classes: ['preco', 'link', 'etapa', 'regra', 'tabela', 'funcao'], escopos: ['sql', 'n8n', 'manuais'], procura: '\\b77\\b', porque: 'O preço é da loja.', conserto: 'Leia da API.' }], permitidas: [] };
const arquivos = { [API]: JSON.stringify(contrato), [FLUXO]: JSON.stringify(fluxo),
  'sql/001_a.sql': `${sql("  SELECT 'custa 77, 77';")}-- 77 no comentário\nCREATE FUNCTION l.campos() RETURNS text AS $$ SELECT x NOT IN ('id', 'tipo', 'eu') $$;`,
  'sql/002_b.sql': sql("  SELECT 'custa 77'; -- o 77 d'antes não conta"), 'manuais/m.md': 'Nada aqui.', 'manuais/x.json': '77' };
const repo = (muda = {}, novos = null) => { const a = { ...arquivos, ...muda }; return { listar: () => Object.keys(a).sort(), ler: f => a[f] ?? null, novos: novos && new Set(novos) }; };
const conhecidas = [{ regra: 'preco', onde: 'l.conta', achado: '77', vezes: 1 }, { regra: 'preco', onde: '90: Montar', achado: '77', vezes: 1 }];
const rodar = (o = {}) => conferir({ cfg, conhecidas, repo: repo(), base: null, ...o });
let n = 0; const caso = (nome, f) => { try { f(); n++; } catch (e) { console.error(`Falhou: ${nome}`); throw e; } };
const tem = (erros, re) => assert.ok(erros.some(e => re.test(e)), `faltou ${re} em:\n${erros.join('\n')}`);

caso('o que já é conhecido passa, só a última função conta e o comentário não', () => {
  assert.deepEqual(rodar().erros, []); assert.deepEqual([...contar(procurar(cfg, repo())).values()], [1, 1]);
});
caso('o achado novo é erro: no manual, a mais na mesma função e num SQL novo fora das funções', () => {
  tem(rodar({ repo: repo({ 'manuais/m.md': 'linha\nfica 77' }) }).erros, /manuais\/m\.md:2.*O preço é da loja/);
  tem(rodar({ repo: repo({ 'sql/003_c.sql': sql("  SELECT '77 77'") }) }).erros, /003_c\.sql/);
  tem(rodar({ repo: repo({ 'sql/003_c.sql': 'UPDATE l.t SET preco = 77;' }, ['sql/003_c.sql']) }).erros, /fora das funções/);
  assert.deepEqual(rodar({ repo: repo({ 'sql/003_c.sql': 'UPDATE l.t SET preco = 77;' }, []) }).erros, []);
});
caso('o que saiu vira aviso; o DROP tira a função', () => {
  const r = rodar({ repo: repo({ 'sql/003_c.sql': 'DROP FUNCTION IF EXISTS l.conta();' }) }); assert.deepEqual(r.erros, []); assert.equal(r.avisos.length, 1);
});
caso('a lista só diminui', () => {
  const base = { ler: f => (f.endsWith('conhecidas.json') ? JSON.stringify({ conhecidas: conhecidas.slice(0, 1) }) : null) };
  tem(rodar({ base }).erros, /a lista só diminui/);
  assert.deepEqual(rodar({ base: { ler: f => (f.endsWith('conhecidas.json') ? JSON.stringify({ conhecidas }) : null) } }).erros, []);
});
caso('a permitida vale só no lugar dela', () => {
  const c = { ...cfg, permitidas: [{ regra: 'preco', onde: '^manuais/m', motivo: 'teste' }] };
  const p = (muda, o) => rodar({ cfg: { ...c, permitidas: [{ ...c.permitidas[0], ...muda }] }, repo: repo({ 'manuais/m.md': '77' }), ...o }).erros;
  tem(p({ motivo: '' }), /falta o motivo/); tem(p({ onde: '^manuais/z' }), /não permite mais nada/);
  tem(p({ ate: '2027-06-30' }, { hoje: '2027-07-01' }), /o prazo acabou em 2027-06-30/); assert.deepEqual(p({ ate: '2027-06-30' }, { hoje: '2027-06-30' }), []);
  assert.deepEqual(rodar({ cfg: c, repo: repo({ 'manuais/m.md': '77' }) }).erros, []);
  tem(rodar({ cfg: c, repo: repo({ 'manuais/n.md': '77' }) }).erros, /manuais\/n\.md/);
});
caso('a prova: o código e o contrato têm os mesmos campos', () => {
  const com = l => repo({ 'sql/003_c.sql': `CREATE OR REPLACE FUNCTION l.campos() RETURNS text AS $$ SELECT x NOT IN (${l}) $$;` });
  tem(rodar({ repo: com("'id', 'tipo', 'eu', 'novo'") }).erros, /falta no contrato: novo/); tem(rodar({ repo: com("'id', 'eu'") }).erros, /o código não aceita: tipo/);
  tem(rodar({ repo: repo({ 'sql/003_c.sql': 'DROP FUNCTION l.campos();' }) }).erros, /não achei a lista/);
});
caso('o contrato: a porta existe no workflow, ligada, e os $ref resolvem', () => {
  const ver = (muda, w = fluxo) => { const d = copia(contrato); muda(d); return conferirContrato(d, API, f => (f === FLUXO ? JSON.stringify(w) : null)); };
  assert.deepEqual(ver(() => {}), []);
  tem(ver(() => {}, { ...fluxo, active: false }), /desligado/); tem(ver(() => {}, { ...fluxo, nodes: [] }), /não tem o webhook/);
  tem(ver(d => { d.components.schemas.Pedido.properties.z = { $ref: '#/components/schemas/Nada' }; }), /não existe/);
  tem(ver(d => { d.info.version = '2.0.0'; }), /começa com 1/); tem(ver(d => { delete d.info['x-dono']; }), /x-dono/);
});
caso('acrescentar não quebra', () => {
  const d = copia(contrato), s = d.components.schemas; s.Pedido.properties.novo = { type: 'string' }; s.Pedido.properties.tipo.enum.push('c'); s.Pedido.properties.id.maxLength = 20;
  s.Resposta.properties.mais = { type: 'string' }; d.paths['/webhook/api/v1/outra'] = { get: { operationId: 'outra', responses: {} } }; assert.deepEqual(quebras(contrato, d), []);
});
caso('o que quebra quem já usa é erro', () => {
  const q = f => { const d = copia(contrato); f(d.components.schemas, d); return quebras(contrato, d); };
  tem(q(s => { delete s.Pedido.properties.tipo; }), /tipo: o campo saiu/); tem(q(s => { s.Pedido.required.push('tipo'); }), /tipo: passou a ser obrigatório/);
  tem(q(s => { s.Pedido.properties.tipo.enum.pop(); }), /"b" deixou de ser aceito/); tem(q(s => { s.Pedido.properties.id.maxLength = 5; }), /maxLength apertou/);
  tem(q(s => { s.Pedido.properties.id.type = 'integer'; }), /o tipo mudou/); tem(q(s => { delete s.Resposta.properties.estado; }), /estado: o campo saiu/);
  tem(q(s => { s.Resposta.required = []; }), /ok: deixou de vir sempre/); tem(q(s => { s.Resposta.properties.estado.enum.push('y'); }), /pode vir um valor novo, "y"/);
  tem(q((s, d) => { d.paths = {}; }), /a porta saiu/); tem(q((s, d) => { d.paths['/webhook/api/v1/pedido'].post.responses = { 201: {} }; }), /a resposta 200 saiu/);
});
caso('a quebra e o contrato que some aparecem na conferência do PR', () => {
  const velho = copia(contrato); velho.components.schemas.Pedido.properties.antigo = { type: 'string' };
  tem(rodar({ base: { ler: f => (f === API ? JSON.stringify(velho) : null) } }).erros, /antigo: o campo saiu.*arquivo v2/);
  tem(rodar({ base: { ler: f => (f === 'scripts/fronteira.json' ? JSON.stringify({ contratos: [API, 'docs/api/x.v1.json'] }) : null) } }).erros, /x\.v1\.json: o contrato saiu/);
});
caso('o contrato que sai da lista precisa do motivo e do arquivo apagado', () => {
  const base = { ler: f => (f === 'scripts/fronteira.json' ? JSON.stringify({ contratos: [API, 'docs/api/x.v1.json'] }) : null) }, c = { ...cfg, sairam: { 'docs/api/x.v1.json': 'ninguém lia' } };
  assert.deepEqual(rodar({ cfg: c, base }).erros, []); tem(rodar({ cfg: c, base, repo: repo({ 'docs/api/x.v1.json': '{}' }) }).erros, /o contrato saiu/);
});
caso('as seis classes têm regra, ou o motivo de não ter', () => {
  const c = { ...cfg, regras: [{ ...cfg.regras[0], classes: ['preco', 'link', 'etapa', 'regra', 'tabela'] }] };
  tem(rodar({ cfg: c }).erros, /nenhuma regra cobre "funcao"/); assert.deepEqual(rodar({ cfg: { ...c, sem_classe: { funcao: 'não há' } } }).erros, []);
});
caso('o COMMENT do SQL novo é documentação; a mesma função com outra lista é outra função', () => {
  assert.deepEqual(rodar({ repo: repo({ 'sql/003_c.sql': "COMMENT ON TABLE l.t IS 'custa 77';" }, ['sql/003_c.sql']) }).erros, []);
  const duas = "CREATE FUNCTION l.x(a int, b numeric(4,2)) RETURNS int AS $$ SELECT 77 $$;\nCREATE FUNCTION l.x(a int) RETURNS int AS $$ SELECT 1 $$;\n";
  tem(rodar({ repo: repo({ 'sql/003_c.sql': duas }) }).erros, /l\.x/); tem(rodar({ repo: repo({ 'sql/003_c.sql': `${duas}DROP FUNCTION l.x(int);` }) }).erros, /l\.x/);
  assert.deepEqual(rodar({ repo: repo({ 'sql/003_c.sql': `${duas}DROP FUNCTION IF EXISTS l.x(int, numeric);` }) }).erros, []);
});
caso('quem recebe pede a prova, e o workflow a lê', () => {
  const ver = (muda, w = fluxo) => { const d = copia(contrato); muda(d.paths['/webhook/api/v1/pedido'].post, d); return conferirContrato(d, API, f => (f === FLUXO ? JSON.stringify(w) : null)); };
  tem(ver((o, d) => { delete d.security; }), /não diz como quem envia prova quem é/); tem(ver(o => { o.security = [{ outra: [] }]; }), /não diz como/);
  tem(ver(() => {}, { ...fluxo, nodes: fluxo.nodes.slice(0, 1) }), /não lê o cabeçalho x-chave/); tem(ver(o => { o['x-so-aceita'] = ['token']; }), /não lê o cabeçalho authorization/);
  assert.deepEqual(ver(o => { o.security = []; o.parameters = [{ name: 'X-Chave', in: 'header', required: true }]; }), []);
  tem(ver(o => { o['x-sem-uso'] = 'DEC-1'; }), /responde 403/); assert.deepEqual(ver(o => { o['x-sem-uso'] = 'DEC-1'; o.responses[403] = {}; }, { ...fluxo, nodes: fluxo.nodes.slice(0, 1) }), []);
  tem(ver(o => { o.responses[202] = o.responses[200]; o.responses[400] = o.responses[200]; }), /resposta 202 não traz o "recebido"/);
  tem(ver(o => { o.responses[202] = o.responses[200]; o.responses[400] = o.responses[200]; }), /resposta 400, definitiva, não traz o "erro"/);
});
caso('quem envia leva a prova, lê o recebido e manda só o que o contrato do outro aceita', () => {
  const de = copia(contrato), porta = de.paths['/webhook/api/v1/pedido'].post; porta.responses[202] = porta.responses[200]; de.components.schemas.Pedido.properties.tipo['x-sem-uso'] = { b: 'DEC-1' };
  const ENVIO = 'n8n/10 - Mandar.json', envio = { nodes: [{ name: 'Mandar', type: 'n8n-nodes-base.httpRequest', parameters: { url: 'https://loja/x', sendBody: true, jsonBody: '={{ JSON.stringify($json.corpo) }}' }, credentials: { h: { name: 'Loja (x-chave)' } } }] };
  const L = { nome: 'os tipos', cabe_em: '/components/schemas/Pedido/properties/tipo/enum', onde: [{ arquivo: 'e.js', procura: "tipo: '(\\w+)'" }] };
  const P = { porta: 'POST /webhook/api/v1/pedido', prova: 'x-chave', quem_envia: [{ arquivo: ENVIO, no: 'Mandar' }], listas: [L],
    resposta: { entregue: [{ arquivo: 'e.js' }], definitivos: { arquivo: 'e.js', lista: 'fim = \\[([\\d, ]*)\\]' } },
    monta: { cabe_em: '/components/schemas/Pedido', onde: [{ funcao: 'l.corpo' }] } };
  const CORPO = c => `CREATE FUNCTION l.corpo() RETURNS jsonb AS $$ SELECT jsonb_build_object(${c}) $$;`;
  const ver = ({ p = {}, corpo = CORPO("'id', 1, 'tipo', x"), js = "tipo: 'a'; r.recebido; r.erro; fim = [400, 409]", w = envio, doc = de } = {}) => rodar({ cfg: { ...cfg, usa: [{ projeto: 'x/loja', contrato: 'c.json', enderecos: '//loja/', portas: [{ ...P, ...p }] }] },
    repo: repo({ [ENVIO]: JSON.stringify(w), 'e.js': js, 'sql/009_corpo.sql': corpo }), contratos: { 'x/loja/c.json': doc } });
  assert.deepEqual(ver().erros, []);
  tem(ver({ w: { nodes: [{ ...envio.nodes[0], credentials: {} }] } }).erros, /envia sem a prova/); tem(ver({ js: "tipo: 'c'; r.recebido; fim = [400]" }).erros, /não aceita: c/);
  tem(ver({ js: "tipo: 'b'; r.recebido; fim = [400]" }).erros, /não aceita: b/); tem(ver({ js: "tipo: 'a'; r.erro; fim = [400]" }).erros, /não olha o "recebido"/); tem(ver({ js: "tipo: 'a'; r.recebido; fim = [400]" }).erros, /não olha o "erro"/);
  // O nome de cada campo, e o corpo que ninguém muda depois.
  tem(ver({ corpo: CORPO("'id', 1, 'cpf', k.cpf") }).erros, /l\.corpo: põe o campo "cpf"/); tem(ver({ p: { monta: undefined } }).erros, /diga em "monta"/);
  const com = no => ({ nodes: [...envio.nodes, { name: 'Antes', type: 'n8n-nodes-base.code', parameters: { jsCode: no } }], connections: { Antes: { main: [[{ node: 'Mandar' }]] } } });
  for (const no of ['x.corpo.cpf = 1;', 'return { corpo: { ...a.corpo, cpf } };', "a.corpo['cpf'] = 1", 'Object.assign(a.corpo, { cpf })']) tem(ver({ w: com(no) }).erros, /Antes: muda o corpo/);
  tem(ver({ w: com('return { corpo: { id: 1, cpf: 2 } };') }).erros, /Antes: põe o campo "cpf"/); assert.deepEqual(ver({ w: com('return { corpo: a.corpo };') }).erros, []);
  tem(ver({ w: { nodes: [{ ...envio.nodes[0], parameters: { ...envio.nodes[0].parameters, jsonBody: '={{ JSON.stringify({ ...$json.corpo, cpf: 1 }) }}' } }] } }).erros, /o corpo não é o \$json\.corpo/);
  tem(ver({ w: { nodes: [...envio.nodes, { name: 'Código', type: 'n8n-nodes-base.code', parameters: { jsCode: "const u = 'https://loja/x';" } }] } }).erros, /Código: chama o x\/loja/);
  tem(ver({ js: "tipo: 'a'; r.recebido; fim = [401]" }).erros, /401 não é definitivo/); tem(ver({ p: { resposta: undefined } }).erros, /entrega de um fato/);
  tem(ver({ p: { listas: [{ ...L, cabe_em: undefined, tem_de_ter: L.cabe_em }] } }).erros, /exige e o código não manda: b/); tem(ver({ p: { porta: 'POST /nada' } }).erros, /a porta não está no contrato/);
  tem(ver({ w: { nodes: [...envio.nodes, { ...envio.nodes[0], name: 'Outro' }] } }).erros, /Outro: chama o x\/loja/);
  const velho = copia(de); velho.paths['/webhook/api/v1/pedido'].post['x-so-aceita'] = ['token']; tem(ver({ doc: velho }).erros, /o contrato pede authorization/);
  const so = ver({ doc: null, js: "tipo: 'c'; r.recebido; r.erro; fim = [400]" }); assert.deepEqual(so.erros, []); assert.match(so.avisos[0], /sem rede/);
  assert.deepEqual(listaDoCodigo([{ escopo: 'manuais', procura: '(\\w+) aqui' }], cfg, repo()), ['Nada']);
});
caso('os objetos que o SQL monta: o que está dentro, o texto JSON e a linha inteira', () => {
  const o = objetosDoSql("SELECT jsonb_build_object('a', f(1, 'x,)'), 'b', jsonb_build_object('c', 1), k, 2) || '{\"d\": {\"e\": 1}}'::jsonb || '{x,y}'");
  assert.deepEqual([...o[0].keys()], ['a', 'b', '(k)']); assert.deepEqual([...o[0].get('b')[0].keys()], ['c']); assert.deepEqual([...o[1].get('d')[0].keys()], ['e']); assert.equal(o.length, 2);
  const doc = { components: { schemas: { P: { type: 'object', properties: { id: { type: 'string' }, dados: { type: 'object', properties: {}, 'x-dados': { a: ['x'], b: ['y'] } }, lista: { type: 'array', items: { type: 'object', properties: { n: {} } } } } } } } };
  const ver = (t, m = {}) => conferirCorpo({ cabe_em: '/components/schemas/P', onde: [{ funcao: 'l.p' }], ...m }, doc, cfg, repo({ 'sql/005_p.sql': `CREATE FUNCTION l.p() RETURNS jsonb AS $$ ${t} $$;` }));
  assert.deepEqual(ver("SELECT jsonb_build_object('id', 1, 'dados', jsonb_build_object('x', 1, 'y', 2), 'lista', jsonb_build_array(jsonb_build_object('n', 1)))"), []);
  tem(ver("SELECT jsonb_build_object('dados', jsonb_build_object('cpf', 1))"), /"dados\.cpf"/); tem(ver("SELECT jsonb_build_object('lista', jsonb_agg(jsonb_build_object('cpf', 1)))"), /"lista\.cpf"/);
  assert.deepEqual(ver("SELECT jsonb_build_object('dados', jsonb_build_object('z', 1))", { a_mais: ['z'] }), []); tem(ver("SELECT x || '{\"cpf\": 1}'::jsonb"), /"cpf"/);
  tem(ver("SELECT jsonb_set(v, '{dados,cpf}', '1')"), /"cpf"/); tem(ver('SELECT to_jsonb(k) FROM l.t k'), /linha inteira/); tem(ver("SELECT jsonb_build_object(chave, 1)"), /"\(chave\)"/);
  assert.deepEqual(ver("SELECT jsonb_build_object('n0', 1, 'corpo', jsonb_build_object('id', 1))"), []); tem(ver("SELECT jsonb_build_object('n0', 1, 'corpo', jsonb_build_object('cpf', 1))"), /"cpf"/);
  const chama = v => conferirCorpo({ cabe_em: '/components/schemas/P', onde: [{ chamada: 'l.p', escopo: 'sql' }] }, doc, cfg, repo({ 'sql/005_p.sql': `CREATE FUNCTION l.q() RETURNS void AS $$ SELECT l.p('a', jsonb_build_object('${v}', 1)) $$;` }));
  assert.deepEqual(chama('x'), []); tem(chama('cpf'), /quem chama a l\.p: põe o campo "cpf"/);
});
caso('o endereço montado na hora e a chamada no código só com o motivo', () => {
  const S = 'n8n/11 - Sair.json', w = (type, parameters) => ({ [S]: JSON.stringify({ nodes: [{ name: 'Sair', type: `n8n-nodes-base.${type}`, parameters }] }) });
  const ver = (a, livres = []) => rodar({ cfg: { ...cfg, saidas_livres: livres }, repo: repo(a) }).erros, http = url => w('httpRequest', { url }), code = jsCode => w('code', { jsCode });
  for (const u of ['={{ $json.url }}', '={{ $env.LOJA }}/x', '=https://{{ $json.casa }}/x']) tem(ver(http(u)), /Sair: chama um endereço montado na hora/);
  for (const c of ["await this.helpers.httpRequest({ url })", 'await fetch(u)', "require('https').get(u)", "const a = require('axios')"]) tem(ver(code(c)), /Sair: chama de dentro do código/);
  for (const a of [http('https://banco.exemplo/x'), http('=https://banco.exemplo/{{ $json.x }}'), code('return fetchado;')]) assert.deepEqual(ver(a), []);
  const livre = { motivo: 'teste', nos: ['11: Sair'] }; assert.deepEqual(ver(http('={{ $json.url }}'), [livre]), []);
  tem(ver(http('https://banco.exemplo/x'), [livre]), /não chama mais assim/); tem(ver(http('={{ $json.url }}'), [{ ...livre, motivo: '' }]), /falta o motivo/);
});
// A loja com a chave, um cabeçalho fixo e uma tabela de números, para as quebras de fora do corpo comum.
const cheio = (() => { const d = copia(contrato), s = d.components.schemas, op = d.paths['/webhook/api/v1/pedido'].post;
  d.components.securitySchemes = { chave: { type: 'apiKey', in: 'header', name: 'x-chave', description: 'a' } }; op.security = [{ chave: [] }];
  op.parameters = [{ name: 'x-origem', in: 'header', required: true, schema: { type: 'string', enum: ['loja-1'] } }];
  s.Pedido.minProperties = 1; s.Pedido.properties.precos = { type: 'object', additionalProperties: { type: 'number' } }; s.Pedido.properties.livre = { type: 'object' };
  s.Resposta.properties.totais = { type: 'object', additionalProperties: { type: 'number' } }; return d; })();
const quebra = f => { const d = copia(cheio); f(d, d.components.schemas, d.paths['/webhook/api/v1/pedido'].post); return quebras(cheio, d); };
caso('a chave: mudar o cabeçalho é erro, mudar a explicação não', () => {
  tem(quebra(d => { d.components.securitySchemes.chave.name = 'x-outra'; }), /a chave chave: mudou o jeito de mandar/);
  tem(quebra(d => { delete d.components.securitySchemes.chave; }), /a chave chave/); assert.deepEqual(quebra(d => { d.components.securitySchemes.chave.description = 'b'; }), []);
});
caso('o parâmetro: mudar o valor aceito é erro, aceitar mais um não', () => {
  tem(quebra((d, s, op) => { op.parameters[0].schema.enum = ['loja-2']; }), /parâmetro x-origem: "loja-1" deixou de ser aceito/);
  assert.deepEqual(quebra((d, s, op) => { op.parameters[0].schema.enum.push('loja-2'); }), []);
});
caso('o minProperties: aumentar é erro, diminuir não', () => {
  tem(quebra((d, s) => { s.Pedido.minProperties = 2; }), /minProperties apertou/); assert.deepEqual(quebra((d, s) => { delete s.Pedido.minProperties; }), []);
});
caso('os campos soltos: mudar o tipo é erro no pedido e na resposta, e ganhar um tipo no pedido também', () => {
  tem(quebra((d, s) => { s.Pedido.properties.precos.additionalProperties.type = 'string'; }), /precos\.\*: o tipo mudou de number para string/);
  tem(quebra((d, s) => { s.Resposta.properties.totais.additionalProperties = true; }), /totais: o tipo dos campos soltos mudou/);
  tem(quebra((d, s) => { s.Pedido.properties.livre.additionalProperties = { type: 'number' }; }), /livre: o tipo dos campos soltos mudou/);
  assert.deepEqual(quebra((d, s) => { s.Pedido.properties.precos.additionalProperties = true; }), []);
});
caso('o SQL novo que mexe numa lista da prova tem de entrar nela', () => {
  const c = { ...cfg, exige_prova: [{ prova: 'os campos', procura: 'update\\s+l\\.tipos\\b', porque: 'ponha na prova.' }] };
  const f = 'sql/003_c.sql', com = (t, novos = [f]) => ({ cfg: c, repo: repo({ [f]: t }, novos) });
  tem(rodar(com("UPDATE l.tipos SET a = 'x';")).erros, /003_c\.sql: ponha na prova/);
  assert.deepEqual(rodar(com("-- UPDATE l.tipos SET a = 'x';")).erros, []); assert.deepEqual(rodar(com("UPDATE l.tipos SET a = 'x';", [])).erros, []);
  const na = { ...c, provas: [{ ...cfg.provas[0], onde: [...cfg.provas[0].onde, { arquivo: f, lista: "SET a = ('eu')" }] }] };
  assert.deepEqual(rodar({ ...com("UPDATE l.tipos SET a = 'eu';"), cfg: na }).erros, []);
});
console.log(`Fronteira: ${n} casos certos.`);
