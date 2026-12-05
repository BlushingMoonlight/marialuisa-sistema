// Teste: as melhorias que ela pede (DEC-291, DEC-294; travas 29 e 86). O 85 leva ao GitHub só o que o banco escreveu,
// pelos endereços fixos das Issues deste repositório; o "não" do Jean fica gravado; o ok que venceu tem texto próprio. O "pode" do Jean à ordem ok_do_jean vira o ok gravado
// pelo banco (o 17, sem a etiqueta, que é do 85); o resumo do dia leva as melhorias numa linha, em primeira pessoa, só
// com os números das Issues e dos PRs. Dados inventados.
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
  assert.match(aviso(JSON.stringify({ marcas: [], melhorias: { recusados: [149], esperam: [151] } })), /^Nas minhas melhorias, você não liberou o PR 149 e o PR 151 espera o seu ok\./);
  // Sem nada, e sem a chave (o touch point desligado), a linha não aparece.
  assert.equal(aviso(JSON.stringify({ marcas: [], melhorias: { pedi: [], tecnicos: 0, esperam: [], liberados: [] } })), 'Hoje não teve nada novo.\nO resto está no Projeto.');
  assert.equal(aviso(JSON.stringify({ marcas: [] })), 'Hoje não teve nada novo.\nO resto está no Projeto.');
  // Mais de 5 Issues: a conta é de todas, e a lista mostra as 5 primeiras.
  assert.match(aviso(JSON.stringify({ marcas: [], melhorias: { pedi: [1, 2, 3, 4, 5, 6, 7] } })), /^Nas minhas melhorias, pedi 7 melhorias \(as Issues 1, 2, 3, 4 e 5\)\./);
  // Só números: o que não é número sai.
  assert.doesNotMatch(aviso(JSON.stringify({ marcas: [], melhorias: { pedi: ['<b>x</b>', 7] } })), /<b>/);
});
const w85 = ler('85 - Empresa - Melhorias');
const rodarCom = (js, nos, itens) => new Function('$', '$input', js)(n => nos[n] || nada, { first: () => itens[0], all: () => itens });
caso('o 85: as Issues de manhã, com o texto do banco, e os PRs de hora em hora, só com o touch point ligado', () => {
  assert.deepEqual(perigos(w85), []);
  assert.equal(w85.settings.availableInMCP, false);
  assert.deepEqual(liga(w85, 'Todo dia às 7h'), ['Ver as melhorias']);
  assert.deepEqual(liga(w85, 'Criar ou comentar?', 0), ['Criar a Issue']);
  assert.deepEqual(liga(w85, 'Criar ou comentar?', 1), ['Comentar na Issue']);
  assert.deepEqual(liga(w85, 'De hora em hora'), ['Ligado?']);
  assert.deepEqual(liga(w85, 'Está ligado?', 0).sort(), ['Ler as recusas a marcar', 'Ler os PRs que esperam', 'Ler os oks a marcar']);
  assert.deepEqual(liga(w85, 'Está ligado?', 1), []);
  // O corpo e o título da Issue são os do banco (trava 86); o 85 não escreve texto.
  assert.match(no(w85, 'Criar a Issue').parameters.jsonBody, /title: \$json\.titulo, body: \$json\.corpo, labels: \$json\.etiquetas/);
  for (const x of w85.nodes.filter(y => y.type === 'n8n-nodes-base.httpRequest')) {
    assert.deepEqual(x.credentials, { httpHeaderAuth: { id: 'yIb1bZ65Wjmh8pXP', name: 'Token das melhorias (GitHub)' } });
    assert.equal(x.onError, 'continueRegularOutput');
  }
  assert.equal(no(w85, 'Perguntar ao Jean (30)').parameters.workflowInputs.value.evento, "={{ 'ok_do_jean' }}");
});
caso('o 85: a lista do GitHub vira só os PRs; a leitura que falhou vai como null (nada sai da lista)', () => {
  const sep = it => JSON.parse(rodarCom(no(w85, 'Separar os PRs').parameters.jsCode, {}, [{ json: it }])[0].json.abertos);
  const lista = [{ number: 151, title: 'Afinar a conferência', pull_request: {} }, { number: 12, title: 'Uma Issue' }, { number: -1, pull_request: {} }];
  assert.deepEqual(sep({ data: JSON.stringify(lista) }), [{ pr: 151, titulo: 'Afinar a conferência' }]);
  assert.deepEqual(sep({ data: '[]' }), []);
  assert.equal(sep({ error: { message: 'Bad credentials' } }), null);
  assert.equal(sep({ data: '<html>' }), null);
  // 100 ou mais: pode ser só a primeira página, e nada sai da lista.
  assert.equal(sep({ data: JSON.stringify(Array.from({ length: 100 }, (_, i) => ({ number: i + 1, title: 'x', pull_request: {} }))) }), null);
});
caso('o 85: só guarda a Issue e a etiqueta que o GitHub confirmou, pareadas pela ordem', () => {
  const pedidos = [{ json: { id: 7 } }, { json: { id: 8 } }];
  const criar = rodarCom(no(w85, 'Ver as Issues criadas').parameters.jsCode,
    { 'Criar ou comentar?': { all: b => (b === 0 ? pedidos : []) } }, [{ json: { data: '{"number":40}' } }, { json: { error: { message: 'x' } } }]);
  assert.deepEqual(criar.map(x => x.json), [{ id: 7, issue: 40 }]);
  const oks = rodarCom(no(w85, 'Ver os nãos marcados').parameters.jsCode,
    { 'Ler as recusas a marcar': { all: () => [{ json: { pr: 151 } }, { json: { pr: 152 } }] } }, [{ json: { error: {} } }, { json: { data: '[]' } }]);
  assert.deepEqual(oks.map(x => x.json), [{ pr: 152, ok: true }]);
});
caso('a regra: o GitHub e o token só no 85, só nas Issues deste repositório', () => {
  const m = structuredClone(w85); no(m, 'Marcar o ok').parameters.url = '=https://api.github.com/repos/BlushingMoonlight/marialuisa-sistema/pulls/{{ $json.pr }}/merge';
  assert.ok(perigos(m).some(p => /fora das Issues deste repositório/.test(p)));
  const d = structuredClone(w85); no(d, 'Marcar o não').parameters.method = 'DELETE';
  assert.ok(perigos(d).some(p => /fora das Issues deste repositório/.test(p)));
  const o = structuredClone(w85); o.name = '83 - Empresa - Analista';
  assert.ok(perigos(o).some(p => /GitHub fora do 85/.test(p)));
  assert.ok(perigos(o).some(p => /token das melhorias fora do 85/.test(p)));
  // No 85, o token só vai ao GitHub: um nó com ele chamando outro endereço da lista é reprovado.
  const s = structuredClone(w85); no(s, 'Marcar o ok').parameters.url = 'https://serpapi.com/search';
  assert.ok(perigos(s).some(p => /manda o token das melhorias a outro endereço/.test(p)));
});
caso('o 17: o "não" ao ok de um PR fica gravado e é dito; o ok que venceu diz que pergunta amanhã', () => {
  const recusa = o => (new Function('$', '$input', no(w17, 'Contar a recusa').parameters.jsCode)(() => nada, mk({ o }))[0] || { json: {} }).json.texto;
  assert.equal(recusa({ ok: true, comando: 'ok_do_jean', pr: 151 }), 'Tá, o PR 151 fica parado, e eu não pergunto mais dele.');
  assert.equal(recusa({ ok: true, comando: 'criar_missao' }), 'Tá, não faço.');
  const pode = o => new Function('$', '$input', no(w17, 'Explicar o pode').parameters.jsCode)(n => n === 'Ler a ordem' ? mk({ forte: true }) : nada, mk({ o }))[0].json.texto;
  assert.equal(pode({ ok: false, motivo: 'vencida', comando: 'ok_do_jean' }), 'Passou o tempo do ok ao PR, então não liberei. Pergunto de novo amanhã.');
  assert.equal(pode({ ok: false, motivo: 'vencida', comando: 'criar_missao' }), 'Passou um tempo desde que você pediu, então não fiz. Me pede de novo?');
  assert.equal(pode({ ok: false, motivo: 'vencida' }), 'Passou um tempo desde que você pediu, então não fiz. Me pede de novo?');
});
caso('o 30: a pergunta do ok ao Jean, com o número e o título do PR', () => {
  const aviso = detalhe => rodar(no(w30, 'Montar o aviso').parameters.jsCode,
    { 'Receber o aviso': mk({ evento: 'ok_do_jean', missao_id: '', detalhe }) }, { nome: '' }).texto;
  assert.equal(aviso('151 Afinar a conferência'), 'Abri o PR 151 (Afinar a conferência). É de risco alto, então espera você. Posso seguir? Se puder, responda pode em 15 minutos. Se responder não, ele fica parado de vez. Sem resposta, pergunto de novo amanhã.');
  assert.match(aviso('x'), /^Abri um PR\. É de risco alto/);
});
console.log(`As melhorias: ${n} casos certos.`);
