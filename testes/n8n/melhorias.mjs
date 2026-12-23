// Teste: as melhorias que ela pede (DEC-291, DEC-382, DEC-394; trava 86). O 85 leva ao GitHub só o que o banco escreveu,
// pelos endereços fixos das Issues deste repositório; o resumo do dia leva as melhorias numa linha, em primeira pessoa,
// só com os números das Issues; o ok de PR saiu do 17, do 18 e do 30 (DEC-394). Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/melhorias.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { perigos } from '../../scripts/regras_n8n.mjs';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const liga = (w, de, saida = 0) => ((w.connections[de] || {}).main || [])[saida]?.map(c => c.node) || [];
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const nada = { isExecuted: false, first: () => ({ json: {} }) };
const rodar = (js, nos, entrada) => new Function('$', '$input', js)(n => nos[n] || nada, mk(entrada))[0].json;
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)'), w30 = ler('30 - Avisos - Avisar o Jean');

caso('o ok de PR saiu do 17, do 18 e do 30 (DEC-394)', () => {
  for (const w of [w17, w30, ler('18 - Comandos - Leitura do Projeto')])
    assert.doesNotMatch(JSON.stringify(w), /ok_do_jean|Ler o ok do Jean|ok ao PR|PR de risco alto/, w.name);
  // Nenhuma chamada ao GitHub no 17.
  assert.doesNotMatch(JSON.stringify(w17), /api\.github\.com/);
});
caso('o 30: o resumo do dia leva as melhorias numa linha, em primeira pessoa', () => {
  const aviso = detalhe => rodar(no(w30, 'Montar o aviso').parameters.jsCode,
    { 'Receber o aviso': mk({ evento: 'resumo_dia', missao_id: '', detalhe }) }, { nome: '' }).texto;
  const t = aviso(JSON.stringify({ marcas: [], melhorias: { pedi: [12, 13], tecnicos: 1 } }));
  assert.match(t, /^Nas minhas melhorias, pedi 2 melhorias \(as Issues 12 e 13\) e anotei 1 problema técnico\.\nO resto está no Projeto\.$/);
  // Os PRs não entram mais (DEC-382): a chave antiga é ignorada.
  assert.equal(aviso(JSON.stringify({ marcas: [], melhorias: { esperam: [151], liberados: [150] } })), 'Hoje não teve nada novo.\nO resto está no Projeto.');
  // Sem nada, e sem a chave (o touch point desligado), a linha não aparece.
  assert.equal(aviso(JSON.stringify({ marcas: [], melhorias: { pedi: [], tecnicos: 0 } })), 'Hoje não teve nada novo.\nO resto está no Projeto.');
  assert.equal(aviso(JSON.stringify({ marcas: [] })), 'Hoje não teve nada novo.\nO resto está no Projeto.');
  // Mais de 5 Issues: a conta é de todas, e a lista mostra as 5 primeiras.
  assert.match(aviso(JSON.stringify({ marcas: [], melhorias: { pedi: [1, 2, 3, 4, 5, 6, 7] } })), /^Nas minhas melhorias, pedi 7 melhorias \(as Issues 1, 2, 3, 4 e 5\)\./);
  // Só números: o que não é número sai.
  assert.doesNotMatch(aviso(JSON.stringify({ marcas: [], melhorias: { pedi: ['<b>x</b>', 7] } })), /<b>/);
});
const w85 = ler('85 - Empresa - Melhorias');
const rodarCom = (js, nos, itens) => new Function('$', '$input', js)(n => nos[n] || nada, { first: () => itens[0], all: () => itens });
caso('o 85: as Issues de manhã, com o texto do banco, e nada de PR (DEC-382)', () => {
  assert.deepEqual(perigos(w85), []);
  assert.equal(w85.settings.availableInMCP, false);
  assert.deepEqual(liga(w85, 'Todo dia às 7h'), ['Ver as melhorias']);
  assert.deepEqual(liga(w85, 'Criar ou comentar?', 0), ['Criar a Issue']);
  assert.deepEqual(liga(w85, 'Criar ou comentar?', 1), ['Comentar na Issue']);
  // A parte dos PRs de hora em hora saiu (DEC-382): ela só comenta.
  assert.ok(!w85.nodes.some(n => ['De hora em hora', 'Ligado?', 'Ler os PRs que esperam', 'Marcar o ok', 'Marcar o não'].includes(n.name)), 'o 85 ainda mexe em PR');
  // O corpo e o título da Issue são os do banco (trava 86); o 85 não escreve texto.
  assert.match(no(w85, 'Criar a Issue').parameters.jsonBody, /title: \$json\.titulo, body: \$json\.corpo, labels: \$json\.etiquetas/);
  for (const x of w85.nodes.filter(y => y.type === 'n8n-nodes-base.httpRequest')) {
    assert.deepEqual(x.credentials, { httpHeaderAuth: { id: 'yIb1bZ65Wjmh8pXP', name: 'Token das melhorias (GitHub)' } });
    assert.equal(x.onError, 'continueRegularOutput');
  }
});
caso('o 85: o dia sem nada a mandar também conta como sucesso, e o item vazio não chega ao GitHub (DEC-571)', () => {
  assert.equal(no(w85, 'Ler o que criar').alwaysOutputData, true); assert.deepEqual(liga(w85, 'Ler o que criar'), ['Tem o que mandar?']);
  assert.deepEqual([liga(w85, 'Tem o que mandar?'), liga(w85, 'Tem o que mandar?', 1)], [['Criar ou comentar?'], ['Anotar que rodou bem']]);
  const vai = $json => new Function('$json', 'return ' + no(w85, 'Tem o que mandar?').parameters.conditions.conditions[0].leftValue.slice(3, -2))($json);
  assert.equal(vai({}), false); assert.equal(vai({ acao: 'criar' }), true); assert.equal(vai({ acao: 'comentar' }), true);
  // A Issue que já saiu: guardar o número dela tenta 3 vezes, porque sem ele o 85 a cria de novo no dia seguinte.
  for (const x of ['Guardar a Issue', 'Guardar o comentário']) assert.equal(no(w85, x).retryOnFail, true, x);
});
caso('o 85: só guarda a Issue que o GitHub confirmou, pareadas pela ordem', () => {
  const pedidos = [{ json: { id: 7 } }, { json: { id: 8 } }];
  const criar = rodarCom(no(w85, 'Ver as Issues criadas').parameters.jsCode,
    { 'Criar ou comentar?': { all: b => (b === 0 ? pedidos : []) } }, [{ json: { data: '{"number":40}' } }, { json: { error: { message: 'x' } } }]);
  assert.deepEqual(criar.map(x => x.json), [{ id: 7, issue: 40 }]);
});
caso('a regra: o GitHub e o token só no 85, só nas Issues deste repositório', () => {
  const m = structuredClone(w85); no(m, 'Criar a Issue').parameters.url = '=https://api.github.com/repos/BlushingMoonlight/marialuisa-sistema/pulls/1/merge';
  assert.ok(perigos(m).some(p => /fora das Issues deste repositório/.test(p)));
  const d = structuredClone(w85); no(d, 'Comentar na Issue').parameters.method = 'DELETE';
  assert.ok(perigos(d).some(p => /fora das Issues deste repositório/.test(p)));
  const o = structuredClone(w85); o.name = '83 - Empresa - Analista';
  assert.ok(perigos(o).some(p => /GitHub fora do 34, do 85/.test(p)));
  assert.ok(perigos(o).some(p => /token das melhorias fora do 85/.test(p)));
  // No 85, o token só vai ao GitHub: um nó com ele chamando outro endereço da lista é reprovado.
  const s = structuredClone(w85); no(s, 'Criar a Issue').parameters.url = 'https://serpapi.com/search';
  assert.ok(perigos(s).some(p => /manda o token das melhorias a outro endereço/.test(p)));
});
console.log(`As melhorias: ${n} casos certos.`);
