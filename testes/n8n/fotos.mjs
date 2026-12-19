// Teste: até 3 fotos da mesma sequência vão juntas à IA (DEC-168). O 21 guarda cada foto até a resposta, a execução que
// responde tira as do contato e as manda ao 06, que põe até 3 imagens no pedido ao Claude e à OpenAI; a regra diz para
// responder como quem olhou, sem dizer quantas viu. O 01 apaga a que sobrar.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/fotos.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input) => new Function('$', '$input', js)($, $input);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w21 = ler('21 - Conversas - Responder'), w06 = ler('06 - Sistema - Perguntar à IA'), w01 = ler('01 - Sistema - Falhas');
const condicao = (no_, json) => new Function('$json', 'return ' + no_.parameters.conditions.conditions[0].leftValue.replace(/^=\{\{|\}\}$/g, ''))(json);
const ctx = { papel: 'orcamento', briefing: {}, contato: {}, conversa: [{ de: 'contato', quando: '04/12 10:00', tipo: 'foto', texto: '' }], manual: 'm', contato_id: 2 };
const F = i => ({ imagem: 'FOTO' + i, tipo: 'image/jpeg' });

caso('o 21 guarda a foto que chegou, antes de esperar o silêncio', () => {
  assert.deepEqual(w21.connections['Receber o pedido'].main[0].map(c => c.node), ['Tem foto?', 'Esperar o silêncio?']);
  assert.equal(condicao(no(w21, 'Tem foto?'), { modo: 'nova', imagem: 'AAAA', imagem_tipo: 'image/png' }), true);
  assert.equal(condicao(no(w21, 'Tem foto?'), { modo: 'nova', imagem: '', imagem_tipo: '' }), false);
  assert.equal(condicao(no(w21, 'Tem foto?'), { modo: 'responder', imagem: 'AAAA', imagem_tipo: 'image/png' }), false);
  const g = no(w21, 'Guardar a foto');
  assert.equal(w21.connections['Tem foto?'].main[0][0].node, 'Guardar a foto');
  assert.match(g.parameters.query, /ml\.guardar_foto\(NULLIF\(\$1, ''\)::bigint, \$2, \$3\)/);
  assert.equal(g.onError, 'continueRegularOutput');
  // Com o executionOrder v1, o ramo mais acima roda primeiro: a foto é guardada antes dos 9 segundos de espera.
  assert.equal(w21.settings.executionOrder, 'v1');
  const y = nome => no(w21, nome).position[1];
  assert.ok(y('Tem foto?') < y('Esperar o silêncio?') && y('Guardar a foto') < y('Esperar o silêncio?'), 'a foto seria guardada depois da espera');
  // A resposta tira as fotos do banco logo antes de montar o pedido, depois da porta da Supervisora (DEC-241), pelos
  // dois caminhos que seguem; o lembrete não tira. O que para na porta não tira as fotos.
  assert.equal(w21.connections['Tem o que fazer?'].main[0][0].node, 'Ler a supervisão');
  assert.equal(w21.connections['Seguir com a Maria?'].main[0][0].node, 'Ler as fotos');
  assert.equal(w21.connections['Seguir depois da Supervisora?'].main[0][0].node, 'Ler as fotos');
  assert.deepEqual(w21.connections['Seguir depois da Supervisora?'].main[1], []);
  // Entre as fotos e o pedido, a conferência da resposta automática antes da IA (DEC-500): o "não" segue ao pedido.
  assert.equal(w21.connections['Ler as fotos'].main[0][0].node, 'Pular a IA?');
  assert.equal(w21.connections['Calar antes da IA?'].main[1][0].node, 'Montar o pedido');
  const l = no(w21, 'Ler as fotos');
  assert.match(l.parameters.query, /ml\.tirar_fotos_da_vez/);
  assert.equal(l.onError, 'continueRegularOutput');
  const expr = l.parameters.options.queryReplacement.replace(/^=\{\{|\}\}$/g, '');
  const args = modo => new Function('$', '$json', 'return ' + expr)(n => (n === 'Ler o contexto' ? mk({ c: { contato_id: 2 } }) : mk({ modo })), {});
  assert.deepEqual(args('nova'), ['2']);
  assert.deepEqual(args('lembrar'), ['']);
});
caso('o 21 manda ao 06 até 3 fotos, e a regra diz para responder como quem olhou', () => {
  const js = no(w21, 'Montar o pedido').parameters.jsCode;
  const montar = (fotos, pedido = { modo: 'nova', mensagem_id: '9', contato_id: '2' }) => rodar(js, nome => ({ 'Ler o contexto': mk({ c: ctx }),
    'Receber o pedido': mk(pedido), 'Ler as fotos': fotos === undefined ? undefined : mk({ fotos }) })[nome], mk({}))[0].json;
  const r = montar([F(1), F(2), F(3), F(4)]);
  assert.deepEqual(JSON.parse(r.imagens).map(f => f.imagem), ['FOTO1', 'FOTO2', 'FOTO3']);
  assert.equal(r.imagem, '');
  assert.match(r.regras, /responda como quem olhou as fotos\. Não diga que viu só algumas, nem que viu todas, nem quantas viu/);
  // Sem as do banco (o banco falhou), a foto desta execução, como antes.
  assert.deepEqual(JSON.parse(montar(undefined, { modo: 'nova', mensagem_id: '9', imagem: 'SO', imagem_tipo: 'image/png' }).imagens), [{ imagem: 'SO', tipo: 'image/png' }]);
  // O lembrete não leva foto.
  assert.deepEqual(JSON.parse(montar([F(1)], { modo: 'lembrar', contato_id: '2' }).imagens), []);
  const ia = no(w21, 'Perguntar à IA (06)').parameters.workflowInputs;
  assert.equal(ia.value.imagens, '={{ $json.imagens }}');
  assert.ok(ia.schema.some(s => s.id === 'imagens'));
});
caso('o 06 põe até 3 imagens no pedido ao Claude e à OpenAI', () => {
  assert.ok(no(w06, 'Receber o pedido').parameters.workflowInputs.values.some(v => v.name === 'imagens'));
  const js = no(w06, 'Montar os pedidos').parameters.jsCode;
  const montar = p => rodar(js, () => mk({ regras: 'r', manual: 'm', contexto: 'c', pedido: 'p', esquema: '{}', ...p }), mk({ ia_reserva: false, m: { empresa: 'anthropic', modelo: 'claude-sonnet-5-5', reserva: 'gpt-6.2-sol', esforco: 'low' } }))[0].json;
  const r = montar({ imagens: JSON.stringify([F(1), F(2), F(3), F(4), { imagem: 'X', tipo: 'application/pdf' }]) });
  const cl = r.claude.messages[0].content, oa = r.openai.messages[1].content;
  assert.deepEqual(cl.filter(c => c.type === 'image').map(c => c.source.data), ['FOTO1', 'FOTO2', 'FOTO3']);
  assert.equal(cl[cl.length - 1].type, 'text');
  assert.equal(oa.filter(c => c.type === 'image_url').length, 3);
  // Como antes: a imagem sozinha; e nada, sem imagem.
  assert.equal(montar({ imagem: 'SO', imagem_tipo: 'image/png' }).claude.messages[0].content.filter(c => c.type === 'image').length, 1);
  assert.equal(montar({ imagens: 'quebrado' }).claude.messages[0].content.length, 1);
});
caso('o 01 apaga de hora em hora a foto que sobrou', () => {
  assert.ok(w01.connections['De hora em hora'].main[0].some(c => c.node === 'Apagar as fotos velhas'));
  const a = no(w01, 'Apagar as fotos velhas');
  assert.match(a.parameters.query, /ml\.apagar_fotos_velhas\(\)/);
  assert.equal(a.onError, 'continueRegularOutput');
});
console.log(`As fotos: ${n} casos certos.`);
