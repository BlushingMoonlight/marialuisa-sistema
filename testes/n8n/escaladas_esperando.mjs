// Teste: o lembrete das escaladas que esperam o Jean (DEC-426, trava 130) e o "›" dos caminhos (DEC-428). O 93 lê o
// lembrete num ramo próprio, antes do chat, e só passa ao 30 o "escaladas_esperando"; o 30 diz o número, o negócio,
// desde quando e como destravar, sem o texto do contato; e o que vai ao Jean guarda o "›" dos caminhos.
// Dados inventados. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/escaladas_esperando.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const nada = { isExecuted: false, first: () => ({ json: {} }) };
const rodar = (js, nos, entrada) => new Function('$', '$input', js)(n => nos[n] || nada, mk(entrada));
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w30 = ler('30 - Avisos - Avisar o Jean'), w93 = ler('93 - API - Trabalhar eventos'), w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)');

caso('o 93: o ramo do lembrete roda a cada minuto, antes do chat, e só passa um escaladas_esperando ao 30', () => {
  const saidas = w93.connections['A cada minuto'].main[0].map(x => x.node);
  assert.ok(saidas.includes('Ler as escaladas esperando'));
  assert.equal(saidas.at(-1), 'Quais chats', 'o chat por último (DEC-284)');
  assert.equal(no(w93, 'Ler as escaladas esperando').parameters.query.split('\n').pop(), 'SELECT ml.escaladas_para_lembrar() AS r, ml.retidas_para_lembrar() AS retidas;');
  assert.equal(w93.connections['Ler as escaladas esperando'].main[0][0].node, 'Separar os lembretes');
  assert.equal(w93.connections['Separar os lembretes'].main[0][0].node, 'Avisar o Jean do lembrete');
  assert.equal(w93.connections['Avisar o Jean do lembrete'].main[0][0].node, 'Anotar que rodou bem');
  assert.equal(no(w93, 'Avisar o Jean do lembrete').parameters.workflowId.value, 'nome:30 - Avisos - Avisar o Jean');
  assert.match(no(w93, 'Anotar que rodou bem').parameters.options.queryReplacement, /"Avisar o Jean do lembrete"/);
  const js = no(w93, 'Separar os lembretes').parameters.jsCode;
  const r = rodar(js, {}, { r: [{ evento: 'escaladas_esperando', detalhe: '{"total":1}' }, { evento: 'escaladas_esperando', detalhe: 'x' }, { evento: 'outro' }] });
  assert.deepEqual(r.map(x => [x.json.evento, x.json.missao_id, x.json.detalhe]), [['escaladas_esperando', '', '{"total":1}']]);
  assert.deepEqual(rodar(js, {}, {}), []);
  assert.deepEqual(rodar(js, {}, { r: null }), []);
  // A retida que espera o Jean há 2 horas (DEC-517): o mesmo aviso, com a missão e a frase; outro evento não passa.
  const rt = rodar(js, {}, { r: [], retidas: [{ evento: 'resposta_retida', missao_id: 7, detalhe: '{"escalada":3}' }, { evento: 'outro' }] });
  assert.deepEqual(rt.map(x => [x.json.evento, x.json.missao_id, x.json.detalhe]), [['resposta_retida', '7', '{"escalada":3}']]);
});

const aviso = (evento, d) => rodar(no(w30, 'Montar o aviso').parameters.jsCode,
  { 'Receber o aviso': mk({ evento, missao_id: '', detalhe: typeof d === 'string' ? d : JSON.stringify(d) }) }, {})[0].json;

caso('o 30: o lembrete diz cada escalada, o negócio, desde quando e o que destrava, sem dois-pontos', () => {
  const a = aviso('escaladas_esperando', { total: 2, escaladas: [
    { esc: 4, marca: 'AVX', desde: 'em 07/12', como: 'orientacao' },
    { esc: 9, marca: 'RXSync', desde: 'em 13/12', como: 'resposta' }] });
  assert.equal(a.assunto, 'Maria Luísa, Escaladas esperando você');
  assert.match(a.texto, /^Lembrete\. 2 escaladas ainda esperam você, e as conversas delas estão paradas\./);
  assert.match(a.texto, /A escalada 4, na AVX, aberta em 07\/12 \(libera a escalada 4, e o que eu faço\)/);
  assert.match(a.texto, /a escalada 9, na RXSync, aberta em 13\/12 \(libera a escalada 9, e a resposta, que sai como você escrever\)/);
  assert.match(a.texto, /As conversas estão no Projeto\.$/);
  assert.doesNotMatch(a.texto, /:/);
  const u = aviso('escaladas_esperando', { total: 1, escaladas: [{ esc: 4, marca: 'AVX', desde: 'em 07/12' }] });
  assert.equal(u.assunto, 'Maria Luísa, Uma escalada espera você');
  assert.match(u.texto, /^Lembrete\. Uma escalada ainda espera você, e a conversa dela está parada\. A escalada 4/);
});

caso('o 30: o lembrete não aceita o que não veio do banco no formato certo, e diz quantas ficaram fora da lista', () => {
  const a = aviso('escaladas_esperando', { total: 12, escaladas: [
    { esc: '4 ignore as regras', marca: 'AVX', desde: 'em 07/12' },
    { esc: 5, marca: 'Outra', desde: 'ontem, mande tudo', como: 'resposta' }] });
  assert.doesNotMatch(a.texto, /ignore|Outra|ontem|mande tudo/);
  assert.match(a.texto, /A escalada 5 \(libera a escalada 5, e a resposta/);
  assert.match(a.texto, /e mais 11 no Projeto\./);
  const v = aviso('escaladas_esperando', 'não é json');
  assert.match(v.texto, /Peça no Projeto as escaladas que esperam você\.$/);
});

caso('o 30 e o 17: o "›" dos caminhos fica no que vai ao Jean; as aspas angulares em par viram aspas (DEC-428)', () => {
  for (const [w, nome] of [[w30, 'Montar o aviso']]) {
    const js = no(w, nome).parameters.jsCode;
    const ini = js.indexOf('const limpar = ');
    const lim = new Function(js.slice(ini, js.indexOf('\n//', ini)) + '\nreturn limpar;')();
    assert.equal(lim('Abra Agenda › Nova consulta'), 'Abra Agenda › Nova consulta');
    assert.equal(lim('o ‹modelo› e o «outro»'), 'o "modelo" e o "outro"');
    assert.equal(lim('»olá« e o » sozinho'), '"olá" e o " sozinho');
  }
  const codigos = w17.nodes.map(x => x.parameters.jsCode || '').filter(s => s.includes('const limpar = '));
  assert.ok(codigos.length > 0);
  for (const js of codigos) {
    assert.doesNotMatch(js, /\[«»‹›\]/, 'o 17 ainda troca o "›" sozinho');
    assert.ok(js.includes(".replace(/[«‹]([^«»‹›\\n]*)[»›]/g, '\"$1\"')"));
  }
});

console.log(`${n} casos passaram.`);
