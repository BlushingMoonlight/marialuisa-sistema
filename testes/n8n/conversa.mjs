// Teste: como uma pessoa conversa (DEC-174). No 21, as regras (responder antes de perguntar, uma pergunta por vez no
// orçamento, o desconto só com a ordem do briefing) e o nó "Conferir a conversa", com casos parecidos com os da
// missão 4, com dados inventados. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/conversa.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const w21 = JSON.parse(fs.readFileSync('n8n/21 - Conversas - Responder.json', 'utf8'));
const no = nome => w21.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), isExecuted: true });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const js = no('Conferir a conversa').parameters.jsCode;
const SEM = { objetivo: 'Orçamento de 10 tábuas de pinus, preço, prazo e frete' };
const COM = { objetivo: 'Orçamento de 10 tábuas de pinus, preço, prazo, frete e desconto no Pix ou à vista' };
const conferir = (resposta, { papel = 'orcamento', briefing = SEM, conversa = [], estado = 'respondeu', preco = '' } = {}) =>
  new Function('$', '$input', js)(nome => ({ 'Ler o contexto': mk({ c: { papel, briefing, conversa, contato: { estado } } }) })[nome],
    mk({ r: { resposta, preco, estado: 'respondeu' } }))[0].json.r.resposta;

caso('uma pergunta por mensagem; duas só se forem curtas', () => {
  assert.equal(conferir('Quanto fica o frete pra Rua das Flores 100, no Centro, em Cidade Exemplo? Qual o prazo de entrega com o corte das peças?'),
    'Quanto fica o frete pra Rua das Flores 100, no Centro, em Cidade Exemplo?');
  assert.equal(conferir('Qual o prazo? E o frete?'), 'Qual o prazo? E o frete?');
  assert.equal(conferir('A madeira é seca ou verde? As peças são retas? Tem CCA ou CCB?'), 'A madeira é seca ou verde? As peças são retas?');
  assert.equal(conferir('Qual o prazo?\n\nE o frete?\n\nE o pagamento?'), 'Qual o prazo?\n\nE o frete?');
});
caso('na prospecção e na secretária, o limite de perguntas fica com o manual de lá', () => {
  assert.equal(conferir('Qual o prazo? E o frete? E o pagamento?', { papel: 'secretaria' }), 'Qual o prazo? E o frete? E o pagamento?');
});
caso('o "obrigada pelo orçamento" só depois de um preço', () => {
  assert.equal(conferir('Obrigada pelo orçamento. Quanto fica o frete?'), 'Quanto fica o frete?');
  assert.equal(conferir('Obrigada pelo orçamento. Quanto fica o frete?', { estado: 'proposta_recebida' }), 'Obrigada pelo orçamento. Quanto fica o frete?');
  assert.equal(conferir('Obrigada pelos valores. Quanto fica o frete?', { preco: '330' }), 'Obrigada pelos valores. Quanto fica o frete?');
});
caso('o desconto sem a ordem do briefing sai; com a ordem, uma vez só', () => {
  assert.equal(conferir('As peças são retas? Consegue melhorar esse valor à vista?'), 'As peças são retas?');
  assert.equal(conferir('Qual seria o prazo de entrega? Consegue melhorar esse valor?'), 'Qual seria o prazo de entrega?');
  assert.equal(conferir('Tem desconto no Pix ou à vista?', { briefing: COM }), 'Tem desconto no Pix ou à vista?');
  assert.equal(conferir('Tem desconto no Pix?', { briefing: { objetivo: 'Preço e prazo, sem desconto' } }), '', 'o "sem desconto" virou ordem');
  assert.equal(conferir('Tem desconto no Pix?', { briefing: { objetivo: 'Preço', pode_dizer: ['não peça desconto'] } }), '');
  assert.equal(conferir('Tem desconto no Pix?', { briefing: COM, conversa: [{ de: 'voce', texto: 'Tem desconto no Pix ou à vista?' }] }), '');
  const pedido = no('Montar o pedido').parameters.jsCode;
  assert.match(pedido, /o briefing não manda pedir\. Não peça desconto/);
  assert.match(pedido, /o briefing manda perguntar\. Pergunte uma vez, nos termos do briefing/);
});
caso('"obrigada pelo retorno" e "fico no aguardo" uma vez; o "Obrigada" do começo não se repete', () => {
  const conversa = [{ de: 'voce', texto: 'Obrigada pelo retorno, fico no aguardo' }];
  assert.equal(conferir('Obrigada pelo retorno. Qual o prazo?', { conversa: [{ de: 'voce', texto: 'Oi' }] }), 'Obrigada pelo retorno. Qual o prazo?');
  assert.equal(conferir('Obrigada pelo retorno. Qual o prazo?', { conversa }), 'Qual o prazo?');
  assert.equal(conferir('Tá bom, fico no aguardo dos valores do natural', { conversa }), 'Tá bom');
  assert.equal(conferir('Obrigada. Vocês cortam na medida?', { conversa: [{ de: 'voce', texto: 'Obrigada. A madeira é seca?' }] }), 'Vocês cortam na medida?');
  assert.equal(conferir('Obrigada. Vocês cortam na medida?', { conversa: [{ de: 'voce', texto: 'A madeira é seca?' }] }), 'Obrigada. Vocês cortam na medida?');
});
caso('sem nada que conferir, passa igual; sem sobrar nada, não manda nada', () => {
  assert.equal(conferir('vou confirmar aqui e já volto a falar com você'), 'vou confirmar aqui e já volto a falar com você');
  assert.equal(conferir('Consegue melhorar o valor?'), '');
});
caso('as regras: responder antes de perguntar, o preço primeiro, o que falta do briefing, uma pergunta por vez', () => {
  const pedido = no('Montar o pedido').parameters.jsCode;
  assert.match(pedido, /Se a pessoa perguntou alguma coisa, responda isso antes de perguntar\. Se não souber/);
  assert.match(pedido, /Uma pergunta por mensagem, no máximo duas curtas \(DEC-174\)\. A ordem: primeiro o preço do que foi pedido/);
  assert.match(pedido, /Antes de dar o contato como completo, passe por tudo o que o briefing pede/);
  assert.match(pedido, /"obrigada pelo retorno" e "fico no aguardo" no máximo uma vez na conversa/);
  assert.deepEqual(w21.connections['Conferir a conversa'].main[0].map(x => x.node), ['Gravar a resposta']);
});
console.log(`${n} casos.`);
