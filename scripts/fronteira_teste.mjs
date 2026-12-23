#!/usr/bin/env node
// Testa o scripts/fronteira.mjs com um repositório inventado, na memória (ADR 0026 do saas-standards). O mesmo arquivo nos três
// repositórios. Como rodar: node scripts/fronteira_teste.mjs
import assert from 'node:assert/strict';
import { conferir, conferirContrato, contar, procurar, quebras } from './fronteira.mjs';

const copia = o => JSON.parse(JSON.stringify(o));
const API = 'docs/api/loja.v1.json', FLUXO = 'n8n/90 - Receber.json';
const contrato = { openapi: '3.0.3', info: { title: 'Loja', version: '1.0.0', 'x-dono': 'loja' }, paths: { '/webhook/api/v1/pedido': { post: {
  operationId: 'pedir', 'x-feito-em': { arquivo: FLUXO }, requestBody: { content: { 'application/json': { schema: { $ref: '#/components/schemas/Pedido' } } } },
  responses: { 200: { description: 'ok', content: { 'application/json': { schema: { $ref: '#/components/schemas/Resposta' } } } } } } } },
components: { schemas: {
  Pedido: { type: 'object', additionalProperties: false, required: ['id'], properties: { id: { type: 'string', maxLength: 10 }, tipo: { type: 'string', enum: ['a', 'b'] }, eu: { $ref: '#/components/schemas/Pedido' } } },
  Resposta: { type: 'object', required: ['ok'], properties: { ok: { type: 'boolean' }, estado: { type: 'string', enum: ['x'] } } } } } };
const fluxo = { active: true, nodes: [{ name: 'Receber', type: 'n8n-nodes-base.webhook', parameters: { httpMethod: 'POST', path: 'api/v1/pedido' } },
  { name: 'Montar', type: 'n8n-nodes-base.code', parameters: { jsCode: '// custa 77 no comentário\nreturn "custa 77";' } }] };
const sql = corpo => `CREATE OR REPLACE FUNCTION l.conta()\nRETURNS text LANGUAGE sql AS $fn$\n${corpo}\n$fn$;\n`;
const cfg = { contratos: [API], escopos: { sql: { tipo: 'sql', caminhos: ['sql/'] }, n8n: { tipo: 'n8n', caminhos: ['n8n/'] }, manuais: { tipo: 'texto', caminhos: ['manuais/'], extensoes: ['.md'] } },
  provas: [{ nome: 'os campos', igual_a: `${API}#/components/schemas/Pedido/properties`, onde: [{ funcao: 'l.campos', lista: 'NOT IN \\(([^)]*)\\)' }] }],
  regras: [{ id: 'preco', escopos: ['sql', 'n8n', 'manuais'], procura: '\\b77\\b', porque: 'O preço é da loja.', conserto: 'Leia da API.' }], permitidas: [] };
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
