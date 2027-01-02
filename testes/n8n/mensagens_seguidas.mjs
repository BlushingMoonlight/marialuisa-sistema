// Teste: as mensagens seguidas viram uma só (DEC-122). No 17, o pedaço de texto do Jean é guardado, espera o silêncio e
// só o último pedaço segue, com o texto de todos; encaminhado, áudio e foto seguem direto. No 21, a resposta a quem
// escreveu espera o silêncio antes de ler o contexto; o lembrete e os outros modos, não.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/mensagens_seguidas.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input) => new Function('$', '$input', js)($, $input);
// A condição de um IF de um item: avalia a expressão {{ }} com o $json dado.
const condicao = (n, json) => new Function('$json', 'return (' + n.parameters.conditions.conditions[0].leftValue.replace(/^=\{\{\s*|\s*\}\}$/g, '') + ');')(json);
const prox = (w, nome, saida = 0) => ((w.connections[nome] || {}).main || [])[saida]?.[0]?.node;
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)');
caso('o 17: o pedaço de texto espera o silêncio antes de virar ordem', () => {
  assert.equal(prox(w17, 'Receber a ordem'), 'Pedaço de texto?');
  assert.equal(prox(w17, 'Pedaço de texto?', 0), 'Guardar o pedaço');
  assert.equal(prox(w17, 'Guardar o pedaço'), 'Esperar o silêncio');
  const e = no(w17, 'Esperar o silêncio');
  assert.equal(e.type, 'n8n-nodes-base.wait'); assert.equal(e.parameters.unit, 'seconds');
  assert.ok(e.parameters.amount >= 8 && e.parameters.amount <= 10, 'o silêncio fica entre 8 e 10 segundos');
  assert.equal(prox(w17, 'Esperar o silêncio'), 'Juntar os pedaços');
  assert.match(no(w17, 'Juntar os pedaços').parameters.query, /ml\.juntar_pedacos/);
  assert.equal(prox(w17, 'Juntar os pedaços'), 'É o último pedaço?');
  assert.equal(prox(w17, 'É o último pedaço?', 0), 'Ler a ordem');
  assert.equal(prox(w17, 'É o último pedaço?', 1), undefined, 'o pedaço que não é o último para');
});
caso('o 17: só o texto do Jean é juntado; o encaminhado, o áudio e a foto seguem direto', () => {
  const p = no(w17, 'Pedaço de texto?');
  assert.equal(condicao(p, { tipo: 'texto', encaminhado: 'false', texto: 'manda pro fornecedor' }), true);
  assert.equal(condicao(p, { tipo: 'texto', encaminhado: 'true', texto: 'manda pro fornecedor' }), false);
  assert.equal(condicao(p, { tipo: 'audio', encaminhado: 'false', texto: '' }), false);
  assert.equal(prox(w17, 'Pedaço de texto?', 1), 'Ler a ordem');
  const u = no(w17, 'É o último pedaço?');
  assert.equal(condicao(u, { j: { mais_nova: true } }), false);
  assert.equal(condicao(u, { j: { mais_nova: false, texto: null } }), false);
  assert.equal(condicao(u, { j: { mais_nova: false, texto: 'a\nb' } }), true);
});
caso('o 17: a ordem juntada é entendida inteira, e o "pode" sozinho continua sendo o "pode"', () => {
  const js = no(w17, 'Ler a ordem').parameters.jsCode;
  const r = rodar(js, () => null, mk({ j: { mais_nova: false, texto: 'manda pro fornecedor das camisetas\npergunta o prazo', pedacos: 2 } }))[0].json;
  assert.equal(r.acao, 'ia'); assert.equal(r.texto, 'manda pro fornecedor das camisetas\npergunta o prazo');
  assert.equal(rodar(js, () => null, mk({ j: { mais_nova: false, texto: 'pode', pedacos: 1 } }))[0].json.acao, 'confirmar');
  assert.equal(rodar(js, () => null, mk({ tipo: 'texto', encaminhado: 'true', texto: 'oi' }))[0].json.acao, 'responder');
  assert.equal(rodar(js, () => null, mk({ tipo: 'audio', encaminhado: 'false', texto: '' }))[0].json.acao, 'responder');
  // O "pode" seguido de "valeu" ou de outro "pode" continua sendo o "pode"; seguido de uma ordem, vira ordem.
  for (const t of ['pode\nvaleu', 'pode\npode', 'manda\nobrigado!', 'pode\nvaleu, obrigado']) assert.equal(rodar(js, () => null, mk({ j: { mais_nova: false, texto: t } }))[0].json.acao, 'confirmar', t);
  assert.equal(rodar(js, () => null, mk({ j: { mais_nova: false, texto: 'pode\ne pausa a das camisetas' } }))[0].json.acao, 'ia');
});
caso('o 17: quando a mensagem nova descarta a ordem que esperava, ela avisa', () => {
  const js = no(w17, 'Entender a ordem').parameters.jsCode;
  const $ = d => nome => ({ 'Ler as instruções': mk({ descartadas: d }) })[nome];
  const r = rodar(js, $(1), mk({ ok: true, r: { comando: 'nenhum', campos: '{}', resposta: 'Oi' } }))[0].json;
  assert.match(r.texto, /^Oi\. A ordem que esperava o seu ok ficou de lado/);
  assert.equal(rodar(js, $(0), mk({ ok: true, r: { comando: 'nenhum', campos: '{}', resposta: 'Oi' } }))[0].json.texto, 'Oi');
});

const w21 = ler('21 - Conversas - Responder');
caso('o 21: a resposta a quem escreveu espera o silêncio; os outros modos, não', () => {
  // O pedido vai à espera; a foto, antes, fica guardada até a resposta (DEC-168).
  assert.deepEqual(w21.connections['Receber o pedido'].main[0].map(c => c.node), ['Tem foto?', 'Esperar o silêncio?']);
  const p = no(w21, 'Esperar o silêncio?');
  // Só a mensagem que acabou de chegar (o 20, modo "nova") espera e passa pela escolha; o 05 e o 22 ("responder") e o
  // 23 ("lembrar") seguem direto, porque a execução da foto já não existe.
  assert.equal(condicao(p, { modo: 'nova' }), true);
  assert.equal(condicao(p, { modo: 'responder' }), false);
  assert.equal(condicao(p, { modo: 'lembrar' }), false);
  const w20 = ler('20 - Conversas - Receber mensagem');
  assert.equal(no(w20, 'Responder (21)').parameters.workflowInputs.value.modo, "={{ 'nova' }}");
  // O silêncio vem do banco (DEC-344): de 8 a 12 segundos, de 15 a 20 com áudio; a foto espera 40 (DEC-672).
  // Sempre abaixo dos 65 em que o n8n guarda a execução.
  assert.equal(prox(w21, 'Esperar o silêncio?', 0), 'Quanto esperar');
  assert.match(no(w21, 'Quanto esperar').parameters.query, /ml\.silencio_segundos\(NULLIF\(\$1::text, ''\)::bigint\)/);
  assert.equal(no(w21, 'Quanto esperar').onError, 'continueRegularOutput');
  assert.equal(prox(w21, 'Quanto esperar'), 'Esperar o silêncio');
  assert.equal(prox(w21, 'Esperar o silêncio?', 1), 'Ler o contexto');
  const e = no(w21, 'Esperar o silêncio');
  assert.equal(e.parameters.unit, 'seconds');
  const quanto = (s, imagem = '') => new Function('$json', '$', 'return ' + e.parameters.amount.replace(/^=\{\{\s*/, '').replace(/\s*\}\}$/, ''))({ s }, nome => ({ 'Receber o pedido': mk({ imagem }) })[nome]);
  for (const s of [8, 9, 10, 11, 12, 15, 20]) assert.equal(quanto(s), s, 'o silêncio é o que o banco disse: ' + s);
  assert.equal(quanto(undefined), 10, 'sem o banco, 10');
  assert.equal(quanto(200), 63, 'nunca acima dos 63'); assert.equal(quanto(5), 8, 'nunca abaixo dos 8');
  assert.equal(quanto(9, 'AAAA'), 40, 'a foto espera a pergunta sobre ela'); assert.equal(quanto(undefined, 'AAAA'), 40);
  // Depois da espera, a mensagem vem do pedido (o nó do banco trocou o $json).
  assert.match(no(w21, 'Quem responde').parameters.options.queryReplacement, /\$\('Receber o pedido'\)\.first\(\)\.json\.mensagem_id/);
  assert.match(no(w21, 'Quem responde').parameters.query, /ml\.tirar_respostas_na_fila/);
  // A resposta a uma mensagem tira a que esperava na fila do mesmo contato (o reescrever e o 05 na volta, DEC-176).
  assert.match(no(w21, 'Gravar a resposta').parameters.query, /CASE WHEN \$1 <> '' AND NOT ml\.ia_ja_respondeu\(NULLIF\(\$1::text, ''\)::bigint\) THEN ml\.tirar_respostas_na_fila\(\$2::bigint\) END/);
  assert.equal(prox(w21, 'Esperar o silêncio'), 'Quem responde');
  assert.match(no(w21, 'Quem responde').parameters.query, /ml\.quem_responde/);
  assert.equal(prox(w21, 'Quem responde'), 'Esta responde?');
  assert.equal(prox(w21, 'Esta responde?', 0), 'Usar a mensagem certa');
  assert.equal(prox(w21, 'Esta responde?', 1), undefined);
  assert.equal(prox(w21, 'Usar a mensagem certa'), 'Ler o contexto');
});
caso('o 21: a execução da foto responde pela mensagem mais nova, com a imagem', () => {
  const u = rodar(no(w21, 'Usar a mensagem certa').parameters.jsCode, nome => ({ 'Receber o pedido': mk({ modo: 'responder', mensagem_id: '5', contato_id: '2', imagem: 'AAAA', imagem_tipo: 'image/jpeg' }) })[nome],
    mk({ q: { responder: true, mensagem_id: 7, com_imagem: true } }))[0].json;
  assert.equal(u.mensagem_id, '7'); assert.equal(u.imagem, 'AAAA');
  assert.match(no(w21, 'Montar o pedido').parameters.jsCode, /certa && certa\.isExecuted/);
});
console.log(`Mensagens seguidas: ${n} casos certos.`);
