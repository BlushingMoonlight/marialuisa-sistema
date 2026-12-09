// Teste: quem volta depois da missão (DEC-178, trava 47). No 21, a regra do fim da missão vale acima das outras: uma
// resposta curta no assunto da missão e, depois dela, só a cortesia vazia ou o "passo para o Jean"; nada de pergunta,
// negociação, recado nem preço. Sem a marca, nada muda. No 30, o aviso de quem voltou com algo novo.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/depois_da_missao.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const w21 = JSON.parse(fs.readFileSync('n8n/21 - Conversas - Responder.json', 'utf8'));
const no = nome => w21.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), isExecuted: true });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const pedido = (papel, extra) => new Function('$', no('Montar o pedido').parameters.jsCode)(nome => ({
  'Ler o contexto': mk({ c: { papel, briefing: { objetivo: 'madeira' }, conversa: [], contato: { estado: 'proposta_recebida' }, contato_id: 1, ...extra } }),
  'Usar a mensagem certa': { isExecuted: false }, 'Receber o pedido': mk({ modo: 'nova', mensagem_id: 9 }), 'Ler as fotos': { isExecuted: false } })[nome])[0].json;

caso('a primeira resposta depois do fim: curta, no assunto, sem perguntar nem negociar', () => {
  for (const papel of ['orcamento', 'prospeccao']) {
    const p = pedido(papel, { depois_da_missao: true, ja_respondeu_depois: false });
    assert.match(p.regras_da_conversa, /A MISSÃO COM ESTE CONTATO ACABOU \(DEC-178\): a regra daqui vale acima do manual/);
    assert.match(p.regras_da_conversa, /Responda uma vez, curto e natural, dentro do assunto da missão/);
    assert.match(p.regras_da_conversa, /por enquanto a gente segurou a compra, se precisar eu volto a falar contigo/);
    // Na prospecção, para fora, a equipe (DEC-319); no orçamento, o Jean (DEC-032).
    assert.match(p.regras_da_conversa, papel === 'orcamento' ? /diga que passa para o Jean, sem negociar e sem prometer prazo, e marque o estado precisa_do_jean/
      : /diga que passa para a equipe, sem negociar e sem prometer prazo, e marque o estado precisa_do_jean/);
    assert.match(p.regras_da_conversa, /Não pergunte nada, não negocie, não peça preço, desconto nem prazo, não diga para que era o pedido, não anote recado/);
    assert.match(p.pedido, /Tarefa: a missão com este contato acabou, e ele voltou a escrever/);
    // A regra do fim vem depois das do papel (vale acima delas), nas regras desta conversa (DEC-330).
    assert.ok(p.regras_da_conversa.startsWith('A MISSÃO COM ESTE CONTATO ACABOU') && p.regras.includes('Responda só com o JSON pedido') && !p.regras.includes('DEC-178'));
  }
});
caso('depois da resposta: a cortesia vazia, o novo só passa ao Jean', () => {
  const p = pedido('orcamento', { depois_da_missao: true, ja_respondeu_depois: true });
  assert.match(p.regras_da_conversa, /Você já respondeu depois do fim \(ou já mandou o agradecimento do encerramento\)\. Se a mensagem for só cortesia .* deixe a resposta vazia/);
  assert.match(p.regras_da_conversa, /uma foto ou print de orçamento\), diga numa frase curta que passa para o Jean/);
  assert.match(p.regras_da_conversa, /diga numa frase curta que passa para o Jean, sem negociar e sem prometer prazo, e marque o estado precisa_do_jean/);
  assert.doesNotMatch(p.regras_da_conversa, /Responda uma vez, curto e natural/);
  const pr = pedido('prospeccao', { depois_da_missao: true, ja_respondeu_depois: true });
  assert.match(pr.regras_da_conversa, /diga numa frase curta que passa para a equipe, sem negociar/);
  assert.match(pr.regras, /Para fora, a equipe \(DEC-319\)/);
  assert.doesNotMatch(p.regras, /Para fora, a equipe \(DEC-319\)/);
});
caso('quem saiu como "não atende" de uma missão que seguiu: a frase própria', () => {
  const p = pedido('orcamento', { depois_da_missao: true, ja_respondeu_depois: false, missao_encerrada: false });
  assert.match(p.regras_da_conversa, /A CONVERSA DA MISSÃO COM ESTE CONTATO ACABOU \(DEC-178\): ele saiu da missão/);
  assert.match(p.regras_da_conversa, /a gente seguiu com outra opção/);
  assert.doesNotMatch(p.regras_da_conversa, /segurou a compra/);
});
caso('sem a marca, nada muda', () => {
  for (const papel of ['orcamento', 'prospeccao', 'secretaria']) {
    const p = pedido(papel, {});
    assert.doesNotMatch(p.regras + p.regras_da_conversa, /DEC-178/);
    assert.match(p.pedido, /Tarefa: responder à última mensagem do contato/);
  }
});
caso('a secretária: o nome do Jean depende de quem escreve (DEC-333)', () => {
  // A comum fala em nome do Jean, e o cliente ou o lead da AVX ou da RXSync ouve "a equipe" pela regra.
  const s = pedido('secretaria', {});
  assert.match(s.regras, /Se a pessoa disser que é cliente ou lead da AVX ou da RXSync .* diga "a equipe" e nunca o nome do Jean/);
  assert.match(s.regras, /Diga que vai passar ao Jean e que ele confirma/);
  assert.doesNotMatch(s.regras, /Para fora, a equipe \(DEC-319\)/);
  // Quem chegou por indicação para a AVX: a equipe sempre, e a regra da comum não entra.
  const i = pedido('secretaria', { contato: { estado: 'a_contatar', negocio_interesse: 'avx' } });
  assert.match(i.regras, /Para fora, a equipe \(DEC-319\)/);
  assert.match(i.regras, /Diga que vai passar à equipe e que ela confirma/);
  assert.doesNotMatch(i.regras, /Se a pessoa disser que é cliente ou lead da AVX ou da RXSync/);
});
caso('o 30: o aviso de quem voltou depois da missão com algo novo', () => {
  const w30 = JSON.parse(fs.readFileSync('n8n/30 - Avisos - Avisar o Jean.json', 'utf8'));
  const js = w30.nodes.find(x => (x.parameters.jsCode || '').includes('TEXTOS')).parameters.jsCode;
  assert.match(js, /depois_da_missao: \['Um contato voltou depois da missão'/);
  assert.match(js, /Eu disse que passo para você, sem negociar\. A conversa está no Projeto\./);
});
console.log(`Depois da missão: ${n} casos certos.`);
