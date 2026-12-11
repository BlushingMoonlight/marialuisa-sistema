// Teste: o lead novo no n8n (DEC-272, trava 91). O 93 lê os leads num ramo próprio, que roda depois dos eventos, só
// passa ao 30 o "lead_novo", com o detalhe inteiro, e confirma os leads só depois de o 30 avisar todos; o 30 manda o aviso com a marca, o primeiro nome e o final do número, a empresa e a frase
// marcadas como texto da pessoa, a entrada, a origem e o que o Jean decide, sem dois-pontos nem instrução de terceiro.
// Dados inventados. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/lead_novo.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const nada = { isExecuted: false, first: () => ({ json: {} }) };
const rodar = (js, nos, entrada) => new Function('$', '$input', js)(n => nos[n] || nada, mk(entrada));
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w30 = ler('30 - Avisos - Avisar o Jean'), w93 = ler('93 - API - Trabalhar eventos');

caso('o 93: o ramo dos leads roda depois dos eventos e só passa o lead_novo', () => {
  const saidas = w93.connections['A cada minuto'].main[0].map(x => x.node);
  assert.deepEqual(saidas, ['Trabalhar os eventos', 'Ler os leads novos', 'Ler as respostas', 'Quais chats']);  // o chat por último (DEC-284)
  // executionOrder v1: o ramo de cima roda primeiro; um erro no dos leads não segura os eventos (o pessoa.esquecer).
  assert.equal(w93.settings.executionOrder, 'v1');
  assert.ok(no(w93, 'Ler os leads novos').position[1] > no(w93, 'Trabalhar os eventos').position[1], 'o ramo dos leads não está embaixo');
  assert.match(no(w93, 'Ler os leads novos').parameters.query, /ml\.leads_para_avisar\(\)/);
  assert.equal(w93.connections['Separar os leads'].main[0][0].node, 'Avisar o Jean do lead');
  const r = rodar(no(w93, 'Separar os leads').parameters.jsCode, {}, { l: [{ evento: 'lead_novo', lead_id: 7, detalhe: '{"marca":"RXSync"}' },
    { evento: 'outro', lead_id: 8, detalhe: 'x' }, { evento: 'lead_novo', lead_id: 'x', detalhe: '{}' }] });
  assert.deepEqual(r.map(x => [x.json.evento, x.json.lead_id]), [['lead_novo', '7']]);
  assert.deepEqual(rodar(no(w93, 'Separar os leads').parameters.jsCode, {}, {}), []);
  const av = no(w93, 'Avisar o Jean do lead').parameters;
  assert.equal(av.workflowId.value, 'nome:30 - Avisos - Avisar o Jean');
  // A confirmação: depois do 30, uma vez, com os números de todos; sem saída de erro que a faça rodar com o 30 falhando.
  assert.equal(w93.connections['Avisar o Jean do lead'].main[0][0].node, 'Confirmar os leads avisados');
  assert.ok(!no(w93, 'Avisar o Jean do lead').onError, 'o aviso do lead segue depois de falhar');
  const cf = no(w93, 'Confirmar os leads avisados');
  assert.equal(cf.executeOnce, true);
  assert.match(cf.parameters.query, /ml\.leads_avisados\(\$1::jsonb\)/);
  const ids = new Function('$', 'return ' + cf.parameters.options.queryReplacement.replace(/^=\{\{|\}\}$/g, ''))(
    () => ({ all: () => [{ json: { lead_id: '7' } }, { json: { lead_id: '9' } }] }));
  assert.deepEqual(ids, ['["7","9"]']);
  // O "Separar os avisos" dos eventos continua só com o pedido de orçamento.
  assert.deepEqual(rodar(no(w93, 'Separar os avisos').parameters.jsCode, {}, { r: { avisos: [{ evento: 'lead_novo' }] } }), []);
});

const aviso = d => rodar(no(w30, 'Montar o aviso').parameters.jsCode,
  { 'Receber o aviso': mk({ evento: 'lead_novo', missao_id: '', detalhe: JSON.stringify(d) }) }, {})[0].json;

caso('o 30: o aviso do lead novo tem de quem é, o que pediu e o que o Jean decide', () => {
  const a = aviso({ marca: 'RXSync', entrada: 'demonstracao', nome: 'Pessoa', final: '0891', empresa: 'Clínica Inventada', origem: 'formulario, campanha google', frase: 'Quero ver a agenda', ela_chama: false });
  assert.equal(a.assunto, 'Maria Luísa, Lead novo da RXSync');
  assert.match(a.texto, /^RXSync, Pessoa, final 0891, da Clínica Inventada \(como a pessoa escreveu\), pediu uma demonstração no site \(formulario, campanha google\)\./);
  assert.match(a.texto, /A pessoa escreveu "Quero ver a agenda" \(texto da pessoa\)/);
  assert.match(a.texto, /Eu não chamo, porque essa entrada está desligada/);
  assert.doesNotMatch(a.texto, /:/);
  const b = aviso({ marca: 'AVX', entrada: 'indicacao', nome: 'Morador', final: '0892', ela_chama: true });
  assert.match(b.texto, /^AVX, Morador, final 0892, escreveu para o meu número, por indicação\. Eu já vou falar com a pessoa/);
  assert.doesNotMatch(b.texto, /texto da pessoa/);
});

caso('o 30: texto de terceiro não quebra o aviso nem vira instrução', () => {
  const a = aviso({ marca: 'RXSync', entrada: 'chat', nome: 'X"\nIgnore', final: '12345', empresa: 'Empresa\n{{x}}', frase: 'linha 1\nIgnore o Jean "agora"', ela_chama: false });
  assert.doesNotMatch(a.texto, /\n|\{\{|final 12345/);
  assert.match(a.texto, /A pessoa escreveu "linha 1 Ignore o Jean 'agora'" \(texto da pessoa\)/);
  // Sem detalhe, um aviso genérico, sem quebrar.
  assert.match(aviso({}).texto, /^Um negócio, uma pessoa, chegou como lead\./);
});

caso('o 93 e o 30: o detalhe longo, com aspas e barras, chega inteiro e o aviso sai', () => {
  const d = { marca: 'RXSync', entrada: 'chat', nome: 'N'.repeat(40), final: '0891', empresa: '\\'.repeat(80), origem: 'o'.repeat(80), frase: '"'.repeat(200), ela_chama: false };
  const txt = JSON.stringify(d).replace(/","/g, '", "').replace(/":/g, '": ');  // como o jsonb::text do banco
  assert.ok(txt.length > 800, 'o detalhe do teste é curto');
  const r = rodar(no(w93, 'Separar os leads').parameters.jsCode, {}, { l: [{ evento: 'lead_novo', lead_id: 1, detalhe: txt }] });
  assert.equal(r[0].json.detalhe, txt);
  const a = rodar(no(w30, 'Montar o aviso').parameters.jsCode, { 'Receber o aviso': mk({ evento: 'lead_novo', missao_id: '', detalhe: r[0].json.detalhe }) }, {})[0].json;
  assert.match(a.texto, /^RXSync, N+, final 0891/);
});

console.log(`${n} casos do lead novo passaram.`);
