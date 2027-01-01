// Teste: toda entrada do site da AVX direto à Maria (DEC-331, trava 108). O 95 tem a proteção que o workflow 10 da AVX
// tinha: a origem conferida, a armadilha contra robô, o limite por hora (o total e o de cada endereço), só os campos da
// ficha com tamanho máximo e nada guardado nas execuções. A regra do banco (o avx.site, a marca, a base legal) fica no
// testes/banco/127_ficha_do_site_avx.sql; aqui, só o workflow. Tudo inventado.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/ficha_avx.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const w = JSON.parse(fs.readFileSync('n8n/95 - API - Ficha do site da AVX.json', 'utf8'));
const no = nome => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

// Roda o "Conferir a ficha" com a memória do workflow (a conta do limite) guardada entre as chamadas.
const memoria = { global: {} };
const conferir = (body, headers = { 'x-avx-origem': 'avx-site-2026', 'x-forwarded-for': '203.0.113.7' }) =>
  new Function('$input', '$getWorkflowStaticData', 'require', no('Conferir a ficha').parameters.jsCode)(
    { first: () => ({ json: { headers, body } }) }, k => memoria[k], require)[0].json;
const ficha = (o = {}) => ({ name: 'Pessoa Inventada', email: 'pessoa@exemplo.com', phone: '', state: 'SC',
  city: 'Cidade Exemplo', subject: 'projeto-residencial', message: 'Quero automatizar a casa nova.', website: '', ...o });

caso('a porta: POST, o caminho fora do repositório, resposta pelo nó, fora do MCP e sem guardar execuções', () => {
  const g = no('Webhook (ficha da AVX)');
  assert.equal(g.parameters.httpMethod, 'POST');
  assert.equal(g.parameters.path, 'caminho-guardado-fora-do-git');
  assert.equal(g.parameters.responseMode, 'responseNode');
  assert.equal(w.settings.availableInMCP, false);
  assert.equal(w.settings.saveDataSuccessExecution, 'none');
  assert.equal(w.settings.saveDataErrorExecution, 'none');
  assert.equal(w.settings.saveManualExecutions, false);
  assert.ok(!('id' in w) || /^[A-Za-z0-9]{16}$/.test(w.id), 'o 95 nasce sem id, e depois da publicação o id é o do n8n (a cópia diária o grava)');
});

caso('a origem errada é recusada', () => {
  assert.equal(conferir(ficha(), {}).caminho, 'recusar');
  assert.equal(conferir(ficha(), { 'x-avx-origem': 'outro-site' }).caminho, 'recusar');
});

caso('a armadilha: o robô recebe ok e nada segue', () => {
  assert.equal(conferir(ficha({ website: 'http://spam.exemplo' })).caminho, 'robo');
});

caso('só os campos conhecidos: campo a mais é recusado', () => {
  assert.equal(conferir(ficha({ senha: 'x' })).caminho, 'recusar');
  assert.equal(conferir(ficha({ name: '' })).caminho, 'recusar');
  assert.equal(conferir(ficha({ email: 'sem-arroba' })).caminho, 'recusar');
  assert.equal(conferir(ficha({ phone: '123' })).caminho, 'recusar');
  assert.equal(conferir(ficha({ message: '' })).caminho, 'recusar');
});

caso('a ficha certa vira o formulario.enviado da AVX, com o pedido do titular e o tamanho máximo', () => {
  memoria.global = {};
  const r = conferir(ficha({ name: 'N'.repeat(500), message: 'M'.repeat(5000), city: 'C'.repeat(300), subject: 'inventado' }));
  assert.equal(r.caminho, 'avisar');
  const c = JSON.parse(r.corpo);
  assert.equal(c.tipo, 'formulario.enviado');
  assert.equal(c.consentimento.base_legal, 'pedido_do_titular');
  assert.equal(c.origem.canal, 'formulario');
  assert.equal(c.pessoa.nome.length, 120);
  assert.equal(c.pessoa.cidade.length, 80);
  assert.ok(c.dados.mensagem.length <= 3000 + 20);
  assert.equal(c.dados.assunto, 'outro');
  assert.ok(r.email && /site da AVX/.test(r.email.subject), 'o e-mail ao Jean continua');
});

caso('o limite: 3 por hora do mesmo endereço e 20 por dia no total (DEC-662)', () => {
  memoria.global = {};
  for (let i = 0; i < 3; i++) assert.equal(conferir(ficha()).caminho, 'avisar');
  assert.equal(conferir(ficha()).caminho, 'limite');
  memoria.global = {};
  for (let i = 0; i < 20; i++) {
    const r = conferir(ficha({ email: `p${i}@exemplo.com` }), { 'x-avx-origem': 'avx-site-2026', 'x-forwarded-for': `198.51.100.${i}` });
    assert.equal(r.caminho, 'avisar');
  }
  // Passou das 20 gravadas: só o e-mail ao Jean, sem gravar, até 60 por dia; depois, o aviso de tentar de novo.
  for (let i = 0; i < 60; i++) {
    const r = conferir(ficha({ email: `q${i}@exemplo.com` }), { 'x-avx-origem': 'avx-site-2026', 'x-forwarded-for': `192.0.2.${i}` });
    assert.equal(r.caminho, 'so_email');
    assert.ok(/não entrou no banco/.test(r.email.text) && /a Maria não vai escrever/.test(r.email.text) && !/A Maria responde/.test(r.email.text));
  }
  assert.equal(conferir(ficha({ email: 'outra@exemplo.com' }), { 'x-avx-origem': 'avx-site-2026', 'x-forwarded-for': '192.0.2.250' }).caminho, 'limite');
  // Uma hora depois, o dia continua valendo; passadas as 24 horas, volta.
  const sozinha = (i, ip) => conferir(ficha({ email: `z${i}@exemplo.com` }), { 'x-avx-origem': 'avx-site-2026', 'x-forwarded-for': ip }).caminho;
  const voltar = ms => { for (const l of Object.values(memoria.global)) for (const e of l) e.h -= ms; };
  voltar(2 * 3600000); assert.equal(sozinha(1, '192.0.2.251'), 'limite');
  voltar(23 * 3600000); assert.equal(sozinha(2, '192.0.2.252'), 'avisar');
  // A conta guarda só a hora e o resumo (hash), nunca o endereço.
  assert.ok(!JSON.stringify(memoria.global).includes('@'));
  assert.ok(!JSON.stringify(memoria.global).includes('198.51.100'));
});

caso('o IP é o do último salto: trocar o primeiro do x-forwarded-for não escapa do limite', () => {
  memoria.global = {};
  for (let i = 0; i < 3; i++) {
    const r = conferir(ficha({ email: `r${i}@exemplo.com` }), { 'x-avx-origem': 'avx-site-2026', 'x-forwarded-for': `10.0.0.${i}, 203.0.113.9` });
    assert.equal(r.caminho, 'avisar');
  }
  assert.equal(conferir(ficha({ email: 'r9@exemplo.com' }), { 'x-avx-origem': 'avx-site-2026', 'x-forwarded-for': '10.9.9.9, 203.0.113.9' }).caminho, 'limite');
});

caso('toda entrada do site: o formulário e os campos dele, com limite de chave, quantidade e tamanho', () => {
  memoria.global = {};
  const r = conferir(ficha({ formulario: 'simulador', message: '', email: '', phone: '4893456' + '2129',
    campos: { ambientes: '4', orcamento_faixa: 'X'.repeat(900) } }));
  assert.equal(r.caminho, 'avisar');
  const c = JSON.parse(r.corpo);
  assert.equal(c.dados.formulario, 'simulador');
  assert.equal(c.dados.campos.ambientes, '4');
  assert.equal(c.dados.campos.orcamento_faixa.length, 500);
  assert.equal(c.pessoa.telefone, '55' + '4893456' + '2129');
  assert.ok(!('reply_to' in r.email), 'sem e-mail, o e-mail ao Jean vai sem responder-para');
  assert.ok(/formulário simulador/.test(r.email.subject) && /ambientes: 4/.test(r.email.text));
  assert.equal(JSON.parse(conferir(ficha({ email: 'z1@exemplo.com' })).corpo).dados.formulario, 'contato');
  assert.equal(conferir(ficha({ formulario: 'Com Espaço' })).caminho, 'recusar');
  assert.equal(conferir(ficha({ campos: { 'Chave Ruim': 'x' } })).caminho, 'recusar');
  assert.equal(conferir(ficha({ campos: { a: { b: 1 } } })).caminho, 'recusar');
  assert.equal(conferir(ficha({ campos: Object.fromEntries(Array.from({ length: 13 }, (_, i) => ['c' + i, 'x'])) })).caminho, 'recusar');
  assert.equal(conferir(ficha({ campos: ['x'] })).caminho, 'recusar');
  // Sem e-mail e sem telefone, não há como responder; a mensagem só é obrigatória na ficha de contato.
  assert.equal(conferir(ficha({ email: '', phone: '' })).caminho, 'recusar');
  assert.equal(conferir(ficha({ email: 'z2@exemplo.com', message: '' })).caminho, 'recusar');
});

caso('as ligações: cada caminho termina numa resposta, e a falha do HMAC manda o e-mail sem gravar', () => {
  const saidas = nome => (w.connections[nome] || { main: [] }).main.map(l => l.map(x => x.node));
  assert.equal(no('Calcular o HMAC').onError, 'continueErrorOutput');
  assert.deepEqual(saidas('Calcular o HMAC')[1], ['Enviar e-mail ao Jean (sem gravar)']);
  assert.deepEqual(saidas('Qual resposta?')[4], ['Enviar e-mail ao Jean (muitas entradas)']);
  // Do webhook, todo caminho chega a um nó de resposta (respondToWebhook) antes de acabar.
  const finais = [];
  const andar = (nome, viu = new Set()) => {
    const x = no(nome);
    if (x.type === 'n8n-nodes-base.respondToWebhook') return;
    const s = saidas(nome).flat();
    if (!s.length) return finais.push(nome);
    for (const y of s) if (!viu.has(y)) andar(y, new Set([...viu, y]));
  };
  andar('Webhook (ficha da AVX)');
  assert.deepEqual(finais, [], 'caminho sem resposta: ' + finais.join(', '));
  // Todo nó que pode falhar tem a saída de erro ligada.
  for (const x of w.nodes.filter(y => y.onError === 'continueErrorOutput')) assert.ok(saidas(x.name)[1]?.length, 'sem saída de erro: ' + x.name);
});

caso('as respostas: recusa 400, limite 429, robô 200; a regra fica no banco', () => {
  assert.equal(String(no('Recusar').parameters.options.responseCode), '400');
  assert.equal(String(no('Responder (limite)').parameters.options.responseCode), '429');
  const robo = no('Responder (robô)').parameters.options || {};
  assert.ok(!robo.responseCode || String(robo.responseCode) === '200');
  const q = no('Gravar a ficha').parameters.query;
  assert.match(q, /ml\.site_avx_ficha\(/);
});

console.log(`\n${n} casos verdes.`);
