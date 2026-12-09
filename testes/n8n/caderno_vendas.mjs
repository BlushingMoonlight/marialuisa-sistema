// Teste: o caderno de vendas (docs/vendas/aprendizados.md, DEC-270). Cada lição tem os campos, a regra num manual, a
// regra no pedido do workflow 21 quando é de conversa, e o caso no conjunto de testes do papel Maria; cada caso citado
// existe e diz a lição que testa. O retorno (L-010) e a abertura do roteiro do nicho (L-002) não cabem no formato
// "conversa" do conjunto, e são conferidos aqui, no texto do pedido e do manual do Projeto.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/caderno_vendas.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const caderno = fs.readFileSync('docs/vendas/aprendizados.md', 'utf8');
const manuais = ['vendas', 'negocio_rxsync', 'negocio_avx', 'projeto', 'projeto_detalhe', 'papeis/maria', 'secretaria'].map(m => fs.readFileSync('manuais/' + m + '.md', 'utf8')).join('\n');
const w21 = JSON.parse(fs.readFileSync('n8n/21 - Conversas - Responder.json', 'utf8'));
const pedido = w21.nodes.find(x => x.name === 'Montar o pedido').parameters.jsCode;
const maria = JSON.parse(fs.readFileSync('testes/papeis/maria.json', 'utf8'));
const licoes = [...caderno.matchAll(/^### (L-\d{3}) — .+\n([\s\S]*?)(?=^### |(?![\s\S]))/gm)].map(m => ({ id: m[1], corpo: m[2] }));

caso('as lições em ordem, sem pular número, e o próximo número livre certo', () => {
  assert.ok(licoes.length >= 15);
  licoes.forEach((l, i) => assert.equal(l.id, 'L-' + String(i + 1).padStart(3, '0')));
  assert.match(caderno, new RegExp('Próximo número livre: \\*\\*L-' + String(licoes.length + 1).padStart(3, '0') + '\\*\\*'));
});

caso('cada lição tem os campos e diz onde foi parar', () => {
  for (const l of licoes) for (const c of ['Data', 'De onde veio', 'A situação', 'O que estava errado', 'A regra nova', 'Antes', 'Depois', 'Onde foi parar'])
    assert.match(l.corpo, new RegExp('^- \\*\\*' + c + ':\\*\\*', 'm'), `${l.id} sem "${c}"`);
});

caso('cada lição está num manual, com o número dela', () => {
  for (const l of licoes) assert.ok(manuais.includes(l.id), `${l.id} em nenhum manual`);
});

caso('cada caso citado existe no conjunto da Maria e diz a lição', () => {
  for (const l of licoes) {
    const casos = [...l.corpo.matchAll(/`(maria-\d{2})`/g)].map(m => m[1]);
    const peloTeste = /testes\/n8n\/caderno_vendas\.mjs/.test(l.corpo);
    assert.ok(casos.length || peloTeste, `${l.id} sem caso de teste`);
    for (const id of casos) {
      const c = maria.casos.find(x => x.id === id);
      assert.ok(c, `${l.id}: o caso ${id} não existe`);
      assert.match(c.o_que_testa, new RegExp('^' + l.id + '\\b'), `${id} não diz que testa a ${l.id}`);
    }
  }
});

caso('as regras de conversa estão no pedido do 21', () => {
  for (const id of ['L-001', 'L-004', 'L-005', 'L-006', 'L-007', 'L-008', 'L-009', 'L-010', 'L-011', 'L-012', 'L-013', 'L-014', 'L-015'])
    assert.ok(pedido.includes(id), `${id} fora do pedido do 21`);
  assert.match(pedido, /no máximo 2 ou 3 perguntas na conversa toda/);
  assert.doesNotMatch(pedido, /a faixa de orçamento\), uma pergunta por vez/, 'a descoberta antiga, com o orçamento, voltou');
  assert.match(pedido, /Nunca fale de bloqueio, Meta, banimento ou risco do número/);
});

const mk = o => ({ first: () => ({ json: o }), isExecuted: true });
const montar = (c, conhecimento) => JSON.stringify(new Function('$', pedido)(nome => ({
  'Ler o contexto': mk({ c: { negocio: 'exemplo', briefing: { objetivo: 'teste' }, conversa: [], contato_id: 7, ...c }, conhecimento }),
  'Usar a mensagem certa': { isExecuted: false }, 'Receber o pedido': mk({ modo: 'nova', mensagem_id: 9, imagem: '', imagem_tipo: '' }),
  'Ler as fotos': { isExecuted: false } })[nome])[0].json);
caso('as regras do caderno só nas conversas de venda: nunca no orçamento nem na secretária comum', () => {
  assert.ok(montar({ papel: 'prospeccao', contato: { estado: 'respondeu' } }).includes('Como você conversa (DEC-270)'), 'faltou na prospecção');
  assert.ok(montar({ papel: 'secretaria', contato: { estado: 'respondeu', negocio_interesse: 'rxsync' } }).includes('Como você conversa (DEC-270)'),
    'faltou na secretária com quem chegou para uma marca');
  assert.ok(!montar({ papel: 'secretaria', contato: { estado: 'respondeu' } }).includes('Como você conversa (DEC-270)'), 'vazou para a secretária comum');
  assert.ok(!montar({ papel: 'orcamento', contato: { estado: 'respondeu' } }).includes('Como você conversa (DEC-270)'), 'vazou para o orçamento');
  assert.ok(montar({ papel: 'secretaria', contato: { estado: 'respondeu' } }, { papel: 2, texto: 'O conhecimento da marca.' }).includes('Como você conversa (DEC-270)'),
    'faltou no papel 2 de uma marca');
});
caso('o próximo passo é o mesmo no pedido e no manual: na RXSync o teste, na AVX o Jean', () => {
  assert.equal((pedido.match(/na RXSync, depois de um sinal de interesse, ofereça o teste de 7 dias/g) || []).length, 2);
  assert.doesNotMatch(pedido, /e o próximo passo é o Jean falar com a pessoa/);
  assert.doesNotMatch(manuais, /O próximo passo é o Jean falar com a pessoa|O próximo passo é\no Jean falar com a pessoa/);
  assert.match(fs.readFileSync('manuais/vendas.md', 'utf8'), /\*\*na RXSync,\*\* ofereça o teste de 7 dias/);
  assert.match(pedido, /nunca vão na ficha nem no recado/);
});

caso('o retorno lembra um detalhe de negócio que a pessoa contou (L-010)', () => {
  assert.match(pedido, /Retome com leveza, lembrando um detalhe de negócio que a pessoa mesma contou nesta conversa \(um só; nunca algo achado na internet nem um detalhe pessoal, L-010\)/);
});

caso('a abertura do roteiro do nicho, no manual do Projeto (L-002)', () => {
  // O roteiro do nicho está no detalhe das instruções do Projeto, seção 10 (DEC-334).
  const p = fs.readFileSync('manuais/projeto.md', 'utf8') + '\n' + fs.readFileSync('manuais/projeto_detalhe.md', 'utf8');
  assert.match(p, /terminando numa pergunta aberta sobre o caso dela; sem link,\n  teste, reunião nem o nome do Jean; a quem pediu contato e esperou, uma desculpa pela demora, sem inventar motivo/);
  assert.doesNotMatch(p, /de 4 a 6/);
  assert.doesNotMatch(manuais, /De quatro a seis perguntas/);
  assert.doesNotMatch(fs.readFileSync('manuais/papeis/maria.md', 'utf8'), /pergunta de sim ou não/);
});

caso('nenhum dado de terceiro no caderno: sem telefone, e-mail ou link de fora', () => {
  assert.doesNotMatch(caderno, /\d{4}[-. ]?\d{4}|@[a-z0-9-]+\.|https?:\/\/(?!\.\.\.)/i);
});

console.log(`O caderno de vendas: ${n} casos certos.`);
