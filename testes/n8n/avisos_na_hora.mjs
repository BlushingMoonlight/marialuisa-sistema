// Teste: o que sai na hora ao WhatsApp do Jean e o que não sai (DEC-522, DEC-616, trava 155). O 30 pergunta ao banco (ml.aviso_so_informa) antes
// de mandar, e o que só informa não sai por canal nenhum; o resumo do dia e o da semana não existem mais. Todo aviso do 30 está na tabela do fluxo.
// Dados inventados. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/avisos_na_hora.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const w30 = JSON.parse(fs.readFileSync('n8n/30 - Avisos - Avisar o Jean.json', 'utf8'));
const no = nome => { const x = w30.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const js = no('Montar o aviso').parameters.jsCode;
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

caso('o 30: o que só informa não sai por canal nenhum; sem a resposta do banco, sai', () => {
  const q = no('Ver o canal').parameters;
  assert.match(q.query, /ml\.aviso_vai_agora\(\$1, NULLIF\(\$2::text, ''\)::bigint\) AND NOT ml\.aviso_so_informa\(\$1, NULLIF\(\$2::text, ''\)::bigint, \$3\) AS agora,/);
  assert.match(q.options.queryReplacement, /slice\(0, 8000\)/, 'o detalhe cortado vira um JSON que não se lê');
  const cond = no('Vai agora?').parameters.conditions.conditions[0].leftValue.replace(/^=\{\{/, '').replace(/\}\}$/, '');
  const vai = j => new Function('$json', 'return (' + cond + ')')(j);
  assert.equal(vai({ agora: false, canal: 'whatsapp' }), false);
  assert.equal(vai({ agora: false, canal: 'email' }), false);
  assert.equal(vai({ agora: true, canal: 'whatsapp' }), true);
  assert.deepEqual(w30.connections['Vai agora?'].main[1], []);
  // O banco fora: o e-mail de reserva, na hora.
  assert.equal(w30.connections['Ver o canal'].main[1][0].node, 'Mandar por e-mail');
});
caso('os textos do resumo do dia, do da semana, da pergunta do CRM, do e-mail da AVX e do pedido de orçamento saíram do 30', () => {
  const w31 = JSON.parse(fs.readFileSync('n8n/31 - Avisos - Resumo.json', 'utf8'));
  assert.doesNotMatch(JSON.stringify(w30.nodes) + JSON.stringify(w31.nodes), /resumo_dia|resumo_semana|pergunta_crm|email_avx|orcamento_pedido|novidades|resumos_a_mandar|melhorias/);
  // O 31 só manda o resumo da missão em que o Jean pediu.
  assert.deepEqual(w31.nodes.filter(x => /scheduleTrigger/.test(x.type)).map(x => x.name), ['De hora em hora']);
  assert.equal(w31.nodes.find(x => x.name === 'Ver quem pediu resumo').parameters.query, 'SELECT * FROM ml.missoes_para_resumo();');
});
const aviso = (evento, detalhe, nome = '') => new Function('$', '$input', js)(() => mk({ evento, missao_id: nome ? '7' : '', detalhe }), mk({ nome }))[0].json;
caso('o que esperava o resumo do dia e pede uma decisão sai da fila com o texto inteiro (DEC-616)', () => {
  const fila = d => 'juntas ' + JSON.stringify(['3b7e1c2a-9d1f-4c55-8c1e-000000000352:0', { d }]);
  for (const [ev, d] of [['missao_parada', '6'], ['parecer_pronto', ''], ['sem_receber', '3'],
    ['fim_dos_retornos', JSON.stringify({ contato: '4', preso: 'missao_pausada' })], ['fim_dos_retornos', JSON.stringify({ contato: '4', missao_encerrada: true })]])
    assert.deepEqual(aviso(ev, fila(d), 'a missão de exemplo'), aviso(ev, d, 'a missão de exemplo'), ev);
  assert.match(aviso('missao_parada', fila('6'), 'a missão de exemplo').texto, /A missão de exemplo está sem movimento há 6 dias\. Encerro\?/);
});
caso('o aviso junto: 13 missões paradas e 5 retornos presos são uma mensagem, com os nomes (DEC-616)', () => {
  const junto = grupos => aviso('avisos_juntos', 'juntas ' + JSON.stringify(['3b7e1c2a-9d1f-4c55-8c1e-000000000352:0', { d: JSON.stringify({ grupos }) }]));
  const paradas = { g: 'missao_parada', n: 13, i: Array.from({ length: 13 }, (_, i) => ({ det: String(6 + i), missao: 'a missão inventada ' + (i + 1) })) };
  const presos = { g: 'preso', n: 5, i: ['Ana', 'Bia', 'Caio', 'Davi', 'Eva'].map(nome => ({ det: 'missao_pausada', nome, marca: 'RXSync' })) };
  const a = junto([presos, paradas]);
  assert.equal(a.assunto, 'Maria Luísa, O que espera você');
  assert.match(a.texto, /13 missões estão sem movimento \(a missão inventada 1, há 6 dias; .*a missão inventada 13, há 18 dias\)\. Encerro\? Me diga quais, pelo nome, ou encerra todas\./);
  assert.match(a.texto, /\n5 retornos meus venceram e não puderam sair \(Ana na RXSync, missão pausada; .*Eva na RXSync, missão pausada\)\./);
  assert.doesNotMatch(a.texto, /[:—–…]|undefined|null|e mais/);
  // O que passa da lista vira a contagem; o nome com sinal estranho sai limpo; o tipo que não se conhece não some.
  assert.match(junto([{ g: 'preso', n: 14, i: [{ nome: 'Ana: <b>', det: 'x' }] }]).texto, /14 retornos .*\(Ana b; e mais 13\)/);
  assert.match(junto([{ g: 'tipo_novo', n: 2, i: [] }]).texto, /2 avisos de outros tipos\. Veja no Projeto\./);
  for (const g of ['parecer_pronto', 'lead_em_aberto', 'sem_receber'])
    for (const q of [1, 2]) assert.doesNotMatch(junto([{ g, n: q, i: [{ det: '3', missao: 'a missão inventada', nome: 'Ana' }] }]).texto, /[:—–…]|undefined|null|outro/, g);
  assert.match(junto([]).texto, /Veja no Projeto/);
});
caso('o 30: a correção que venceu, só com o apelido do contato (DEC-502)', () => {
  const a = aviso('correcao_vencida', 'c-1a2b3c4d');
  assert.equal(a.assunto, 'Maria Luísa, Uma correção caiu');
  assert.equal(a.texto, 'A resposta que eu segurei para c-1a2b3c4d esperou o seu "pode" por 2 dias úteis e caiu, sem sair. Se ainda quiser responder, me peça um recado para a pessoa.');
});
caso('todo aviso do 30 está na tabela do fluxo, com o destino', () => {
  const doc = fs.readFileSync('docs/fluxo/negocios.md', 'utf8').split('#### Na hora ou não sai')[1].split('\n### ')[0];
  const corpo = js.slice(js.indexOf('const TEXTOS = {'));
  const chaves = [...corpo.slice(0, corpo.indexOf('\n};')).matchAll(/^ {2}([a-z_]+):/gm)].map(m => m[1]);
  // Os que entram fora da lista (TEXTOS.nome = ...).
  for (const m of corpo.matchAll(/TEXTOS\.([a-z_]+) ?=[^=]/g)) if (!chaves.includes(m[1])) chaves.push(m[1]);
  assert.ok(chaves.length > 60, 'a lista dos avisos: ' + chaves.length);
  assert.deepEqual(chaves.filter(c => !doc.includes('`' + c + '`')), []);
});
console.log('Na hora ou não sai: ' + n + ' casos certos.');
