// Teste: as melhorias que ela pede (DEC-291; travas 29 e 86). O "pode" do Jean à ordem ok_do_jean vira o ok gravado
// pelo banco (o 17, sem a etiqueta, que é do 85); o resumo do dia leva as melhorias numa linha, em primeira pessoa, só
// com os números das Issues e dos PRs. Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/melhorias.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const liga = (w, de, saida = 0) => ((w.connections[de] || {}).main || [])[saida]?.map(c => c.node) || [];
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const nada = { isExecuted: false, first: () => ({ json: {} }) };
const rodar = (js, nos, entrada) => new Function('$', '$input', js)(n => nos[n] || nada, mk(entrada))[0].json;
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)'), w30 = ler('30 - Avisos - Avisar o Jean');

caso('o 17: o "pode" à ordem ok_do_jean vira o pedido com o número do PR, e nada mais', () => {
  const r = rodar(no(w17, 'Preparar a ordem confirmada').parameters.jsCode, {}, { o: { ok: true, comando: 'ok_do_jean', campos: { pr: 151, extra: 'x' } } });
  assert.equal(r.comando, 'ok_do_jean'); assert.deepEqual(JSON.parse(r.pedido), { pr: 151 });
});
caso('o 17: o ramo do ok vem depois do touch point, grava pelo banco e conta ao Jean', () => {
  assert.deepEqual(liga(w17, 'É o touch point?', 1), ['É o ok do Jean?']);
  assert.deepEqual(liga(w17, 'É o ok do Jean?'), ['Dar o ok do Jean']);
  assert.match(no(w17, 'Dar o ok do Jean').parameters.query, /SELECT ml\.dar_ok_do_jean\(\$1::jsonb\) AS k;/);
  assert.deepEqual(liga(w17, 'Dar o ok do Jean'), ['Contar o ok do Jean']);
  assert.deepEqual(liga(w17, 'Contar o ok do Jean'), ['Tirar os sinais']);
  const contar = k => rodar(no(w17, 'Contar o ok do Jean').parameters.jsCode, {}, { k }).texto;
  assert.equal(contar({ ok: true, pr: 151 }), 'Anotei o seu ok ao PR 151. A rodada segue com ele.');
  assert.equal(contar({ ok: false, pr: 151, motivo: 'ja_tem_ok' }), 'O PR 151 já tinha o seu ok.');
  assert.equal(contar({ ok: false, pr: '1; drop', motivo: 'pr_invalido' }), 'Não achei esse PR esperando o seu ok.');
  // Nenhuma chamada ao GitHub no 17: a etiqueta é do 85, com o token que só cria e comenta Issue e põe etiqueta.
  assert.doesNotMatch(JSON.stringify(w17), /api\.github\.com/);
});
caso('o 30: o resumo do dia leva as melhorias numa linha, em primeira pessoa', () => {
  const aviso = detalhe => rodar(no(w30, 'Montar o aviso').parameters.jsCode,
    { 'Receber o aviso': mk({ evento: 'resumo_dia', missao_id: '', detalhe }) }, { nome: '' }).texto;
  const t = aviso(JSON.stringify({ marcas: [], melhorias: { pedi: [12, 13], tecnicos: 1, esperam: [151], liberados: [150] } }));
  assert.match(t, /^Nas minhas melhorias, pedi 2 melhorias \(as Issues 12 e 13\), anotei 1 problema técnico, você liberou o PR 150 e o PR 151 espera o seu ok\.\nO resto está no Projeto\.$/);
  // Sem nada, e sem a chave (o touch point desligado), a linha não aparece.
  assert.equal(aviso(JSON.stringify({ marcas: [], melhorias: { pedi: [], tecnicos: 0, esperam: [], liberados: [] } })), 'Hoje não teve nada novo.\nO resto está no Projeto.');
  assert.equal(aviso(JSON.stringify({ marcas: [] })), 'Hoje não teve nada novo.\nO resto está no Projeto.');
  // Mais de 5 Issues: a conta é de todas, e a lista mostra as 5 primeiras.
  assert.match(aviso(JSON.stringify({ marcas: [], melhorias: { pedi: [1, 2, 3, 4, 5, 6, 7] } })), /^Nas minhas melhorias, pedi 7 melhorias \(as Issues 1, 2, 3, 4 e 5\)\./);
  // Só números: o que não é número sai.
  assert.doesNotMatch(aviso(JSON.stringify({ marcas: [], melhorias: { pedi: ['<b>x</b>', 7] } })), /<b>/);
});
console.log(`As melhorias: ${n} casos certos.`);
