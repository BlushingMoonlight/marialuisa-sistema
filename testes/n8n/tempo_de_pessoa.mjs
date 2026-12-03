// Teste: ela espera a pessoa terminar e responde no tempo de uma pessoa (DEC-173). No 21, a pergunta parecida com uma
// que ela fez nos últimos 15 minutos sai da resposta; a resposta grava o tempo de pessoa. Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/tempo_de_pessoa.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const w21 = JSON.parse(fs.readFileSync('n8n/21 - Conversas - Responder.json', 'utf8'));
const no = nome => w21.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }) });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const js = no('Tirar a pergunta repetida').parameters.jsCode;
const agora = Date.now();
const ha = min => new Date(agora - min * 60000).toISOString();
const tirar = (resposta, conversa) => new Function('$', '$input', js)(nome => ({ 'Ler o contexto': mk({ c: { conversa } }) })[nome], mk({ r: { resposta, preco: '330' } }))[0].json.r;
const conversa = [
  { de: 'voce', texto: 'Você tem 7 peças de 5x5 com 3 m e, no 2,5x7, 13 peças de 3 m e uma de 4 m?', em: ha(2) },
  { de: 'contato', texto: 'Até o fim do mês vale', em: ha(1) },
  { de: 'voce', texto: 'Quanto fica o frete pra Rua das Flores 100, no Centro? Qual o prazo de entrega?', em: ha(10) },
];
caso('a mesma pergunta de 2 minutos atrás sai; o resto fica', () => {
  const r = tirar('Obrigada. Você tem 7 peças de 5x5 com 3 m e, no 2,5x7, 13 peças de 3 m e uma de 4 m?', conversa);
  assert.equal(r.resposta, 'Obrigada.'); assert.equal(r.preco, '330', 'os campos ficam');
});
caso('a pergunta quase igual também sai (frete com a cidade, "qual é o prazo")', () => {
  const r = tirar('Quanto fica o frete pra Rua das Flores 100, no Centro, em Cidade Exemplo?\n\nQual é o prazo de entrega?', conversa);
  assert.equal(r.resposta, '');
});
caso('a pergunta nova fica', () => {
  const r = tirar('O autoclavado é CCA ou CCB?', conversa);
  assert.equal(r.resposta, 'O autoclavado é CCA ou CCB?');
});
caso('a pergunta de mais de 15 minutos pode voltar; a que está na fila, sem hora de saída, conta', () => {
  const velha = [{ de: 'voce', texto: 'Quais as formas de pagamento?', em: ha(40) }];
  assert.equal(tirar('Quais as formas de pagamento?', velha).resposta, 'Quais as formas de pagamento?');
  const na_fila = [{ de: 'voce', texto: 'Quais as formas de pagamento?', em: null }];
  assert.equal(tirar('Quais as formas de pagamento?', na_fila).resposta, '');
});
caso('a pergunta do contato não conta, só as dela', () => {
  assert.equal(tirar('Quais as formas de pagamento?', [{ de: 'contato', texto: 'Quais as formas de pagamento?', em: ha(1) }]).resposta, 'Quais as formas de pagamento?');
});
caso('sem resposta da IA, passa igual', () => {
  const r = new Function('$', '$input', js)(() => mk({ c: {} }), mk({ r: { resposta: '' } }))[0].json;
  assert.deepEqual(r, { r: { resposta: '' } });
});
caso('ao gravar, a resposta ganha o tempo de pessoa', () => {
  assert.match(no('Gravar a resposta').parameters.query, /ml\.dar_um_tempo\(\$2::bigint\) AS tempo/);
});
console.log(`${n} casos.`);
