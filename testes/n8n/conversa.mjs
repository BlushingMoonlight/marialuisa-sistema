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
  assert.match(pedido, /Se a pessoa perguntou alguma coisa, responda isso antes de perguntar\. Responda direto o que o conhecimento, o briefing e o manual dizem, sem "vou confirmar"; o que o produto não faz, diga com clareza que não faz \(DEC-346\)/);
  assert.match(pedido, /Uma pergunta por mensagem, no máximo duas curtas \(DEC-174\)\. A ordem: primeiro o preço do que foi pedido/);
  assert.match(pedido, /Antes de dar o contato como completo, passe por tudo o que o briefing pede/);
  assert.match(pedido, /"obrigada pelo retorno" e "fico no aguardo" no máximo uma vez na conversa/);
  // Depois da conferência, a Revisora (o 24, DEC-233); a resposta revisada segue para ser gravada.
  assert.deepEqual(w21.connections['Conferir a conversa'].main[0].map(x => x.node), ['Preparar a revisão']);
  assert.deepEqual(w21.connections['Avisar a retenção?'].main.map(s => s.map(x => x.node)), [['Registrar a retida'], ['É retorno?']]);
  assert.deepEqual(w21.connections['É retorno?'].main.map(s => s.map(x => x.node)), [['Gravar o retorno'], ['Embaralhar o número indicado']]);
  assert.deepEqual(w21.connections['Embaralhar o número indicado'].main[0].map(x => x.node), ['Gravar a resposta']);
});
caso('os casos da revisão: nada de pedaço de frase, nem o número cortado, nem a pergunta do preço tirada', () => {
  // As negações do briefing não viram ordem de desconto.
  for (const objetivo of ['Preço e prazo. Não pode pedir desconto', 'Não peça um desconto', 'nada de desconto', 'não é para pedir desconto'])
    assert.equal(conferir('Tem desconto no Pix?', { briefing: { objetivo } }), '', objetivo);
  const pedido = no('Montar o pedido').parameters.jsCode;
  const pode = objetivo => new Function('$', pedido.slice(0, pedido.indexOf('const ESQUEMA')) + 'return podeDesconto;')(
    nome => ({ 'Ler o contexto': mk({ c: { briefing: { objetivo } } }), 'Usar a mensagem certa': { isExecuted: false }, 'Receber o pedido': mk({}) })[nome]);
  assert.equal(pode('Não peça um desconto'), false); assert.equal(pode('formas de pagamento e desconto no Pix ou à vista'), true);
  assert.equal(pode('sem frete, desconto no Pix'), true, 'a negação de outra coisa');
  // O "fico no aguardo" repetido nunca leva a pergunta junto nem deixa sobra.
  const aguardo = { conversa: [{ de: 'voce', texto: 'Fico no aguardo' }] };
  assert.equal(conferir('Fico no aguardo do valor, mas vocês entregam em Itajaí?', aguardo), 'Fico no aguardo do valor, mas vocês entregam em Itajaí?');
  assert.equal(conferir('Ok, fico no aguardo dos valores e do prazo. Vocês fazem a arte?', aguardo), 'Ok. Vocês fazem a arte?');
  assert.equal(conferir('Fico aguardando a sua resposta', aguardo), '');
  assert.equal(conferir('Combinado. Fico aguardando seu retorno', aguardo), 'Combinado.');
  // O "Obrigada" e o "pelo retorno" saem inteiros, ou não saem.
  const obrigada = { conversa: [{ de: 'voce', texto: 'Obrigada pelo retorno. A madeira é seca?' }] };
  assert.equal(conferir('Obrigada pela informação. Qual o prazo de entrega?', obrigada), 'Obrigada pela informação. Qual o prazo de entrega?');
  assert.equal(conferir('Obrigada por avisar, vou passar ao Jean', { ...obrigada, papel: 'secretaria' }), 'Obrigada por avisar, vou passar ao Jean');
  assert.equal(conferir('Obrigado, Carlos. Qual o prazo?', obrigada), 'Qual o prazo?');
  assert.equal(conferir('Obrigada pelo retorno, Carlos!', obrigada), '');
  assert.equal(conferir('Obrigada pelo retorno e pelas informações. Qual o prazo?', obrigada), 'Qual o prazo?');
  assert.equal(conferir('Obrigada pelo retorno, qual o prazo?', obrigada), 'Qual o prazo?');
  // O ponto entre dígitos não fecha a frase.
  assert.equal(conferir('Qual o prazo? Tem frete? O de R$ 2.500 inclui instalação?'), 'Qual o prazo? Tem frete?');
  assert.equal(conferir('Certo, anotei os R$ 2.500. E no total de R$ 2.500 dá pra melhorar o valor?'), 'Certo, anotei os R$ 2.500.');
  // A pergunta do preço não é desconto.
  assert.equal(conferir('Qual o melhor preço para 50 unidades?'), 'Qual o melhor preço para 50 unidades?');
  // O link, o e-mail e a quebra de linha ficam como estavam, em todos os papéis (segunda passada da revisão).
  assert.equal(conferir('O link é https://rxsync.com.br/precos/?plano=gestao', { papel: 'prospeccao' }), 'O link é https://rxsync.com.br/precos/?plano=gestao');
  assert.equal(conferir('Pode escrever para contato@exemplo.com.br', { papel: 'secretaria' }), 'Pode escrever para contato@exemplo.com.br');
  assert.equal(conferir('Linha um\nlinha dois?'), 'Linha um\nlinha dois?');
  assert.equal(conferir('Certo.\nQual o prazo? E o frete? E a forma de pagamento?'), 'Certo.\nQual o prazo? E o frete?');
  // O que sobra do "fico no aguardo" sem ser frase sai junto; a resposta depois do "pelo retorno" fica.
  assert.equal(conferir('Certo, então fico no aguardo do valor. Vocês cortam na medida?', aguardo), 'Vocês cortam na medida?');
  assert.equal(conferir('Qualquer coisa, fico no aguardo', aguardo), '');
  assert.equal(conferir('Obrigada pelo retorno, a gente precisa até dia 20. Qual o valor?', obrigada), 'A gente precisa até dia 20. Qual o valor?');
  // E a pergunta repetida (DEC-173) também não corta o número.
  const tirar = new Function('$', '$input', no('Tirar a pergunta repetida').parameters.jsCode);
  const r = tirar(nome => ({ 'Ler o contexto': mk({ c: { conversa: [{ de: 'voce', texto: 'Tem frete?' }] } }) })[nome],
    mk({ r: { resposta: 'O de R$ 2.500 inclui instalação? Tem frete?' } }))[0].json.r.resposta;
  assert.equal(r, 'O de R$ 2.500 inclui instalação?');
  const r2 = tirar(nome => ({ 'Ler o contexto': mk({ c: { conversa: [{ de: 'voce', texto: 'O link é https://exemplo.com.br/?a=1 certo?' }] } }) })[nome],
    mk({ r: { resposta: 'O link é https://exemplo.com.br/?a=1 certo?' } }))[0].json.r.resposta;
  assert.equal(r2, '', 'a pergunta com link repetida não saiu inteira');
});
console.log(`${n} casos.`);
