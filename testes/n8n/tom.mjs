// Teste: o acabamento do tom (DEC-143). O bloco é o mesmo no 21, no 17 e no 24; os 5 exemplos de antes e depois; e o que
// nunca muda: os números, os preços, as horas, os endereços, a frase de que é IA, os limites fixos (sem ":" nem "—"
// a mais) e no máximo três mensagens. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/tom.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const bloco = js => { const i = js.indexOf('// <acabamento>'), f = js.indexOf('// </acabamento>'); return i >= 0 && f > i ? js.slice(i, f) : null; };
const w21 = ler('21 - Conversas - Responder'), w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)');
const w24 = ler('24 - Conversas - Revisar a resposta');
const nos = [[w21, 'Acabar o tom'], [w17, 'Entender a ordem'], [w17, 'Escrever a leitura'], [w17, 'Escrever a pesquisa'], [w24, 'Acabar a reescrita']];
const blocos = nos.map(([w, nome]) => bloco(w.nodes.find(x => x.name === nome).parameters.jsCode));
const acabar = new Function(blocos[0] + '\nreturn acabar;')();

caso('o mesmo bloco nos cinco nós (o 21, o 17 e a reescrita do 24)', () => {
  for (const b of blocos) { assert.ok(b, 'sem o bloco'); assert.equal(b, blocos[0]); }
});
caso('o 21: a resposta da IA passa pelo acabamento antes de gravar', () => {
  // Antes, a conferência do horário pedido escolhe uma das respostas da IA (DEC-197).
  assert.deepEqual(w21.connections['A IA respondeu?'].main[0], [{ node: 'Conferir o horário', type: 'main', index: 0 }]);
  assert.deepEqual(w21.connections['Escolher a resposta do horário'].main[0], [{ node: 'Acabar o tom', type: 'main', index: 0 }]);
  assert.deepEqual(w21.connections['Acabar o tom'].main[0], [{ node: 'Tirar a pergunta repetida', type: 'main', index: 0 }]);
  assert.deepEqual(w21.connections['Tirar a pergunta repetida'].main[0], [{ node: 'Conferir a conversa', type: 'main', index: 0 }]);
  // O retorno (DEC-182) passa pelo mesmo acabamento e grava pela ml.gravar_retorno.
  // Depois, a Revisora (o 24, DEC-233), que dá o mesmo acabamento à reescrita (o bloco é o mesmo, conferido abaixo).
  assert.deepEqual(w21.connections['Conferir a conversa'].main[0], [{ node: 'Preparar a revisão', type: 'main', index: 0 }]);
  assert.deepEqual(w21.connections['Voltar à resposta'].main[0], [{ node: 'É retorno?', type: 'main', index: 0 }]);
  assert.deepEqual(w21.connections['É retorno?'].main, [[{ node: 'Gravar o retorno', type: 'main', index: 0 }], [{ node: 'Embaralhar o número indicado', type: 'main', index: 0 }]]);
  const js = w21.nodes.find(x => x.name === 'Acabar o tom').parameters.jsCode;
  const mk = o => ({ first: () => ({ json: o }) });
  const ctx = c => nome => ({ 'Ler o contexto': mk({ c }) })[nome];
  const r = new Function('$', '$input', js)(ctx({ briefing: {}, conversa: [] }), mk({ ok: true, r: { resposta: 'Estou vendo aqui.', estado: 'respondeu' } }))[0].json;
  assert.match(r.r.resposta, /^[Tt]ô vendo aqui$/); assert.equal(r.r.estado, 'respondeu'); assert.equal(r.ok, true);
});
// Os 5 exemplos: o 1 é a resposta da IA na conversa de teste do número do próprio Jean (sem o nome que estava nela); os
// outros 4 são os textos "robóticos" de teste do guia de tom (docs/pesquisa/vendas/tom_whatsapp.md, seção 5).
const EXEMPLOS = [
  ['Certo, sem notícia dele. Pode apagar as velas. Os planos da clínica não são o que eu tô procurando.',
   'Certo, sem notícia dele. Pode apagar as velas. Os planos da clínica não são o que eu tô procurando'],
  ['Olá! Tudo bem? Meu nome é Maria Luísa e estou entrando em contato para solicitar um orçamento referente aos serviços de marcenaria oferecidos pela sua empresa. O projeto tem três ambientes, cozinha, área de serviço e lavabo, e gostaria de saber se vocês fazem visita técnica no momento.',
   'Oi! Tudo bem? Meu nome é Maria Luísa e tô falando com você pra pedir um orçamento sobre os serviços de marcenaria oferecidos pela sua empresa\n\nO projeto tem três ambientes, cozinha, área de serviço e lavabo, e queria saber se vocês fazem visita técnica agora'],
  ['Agradeço imensamente pelo retorno! Fico no aguardo do orçamento.', 'obrigada pelo retorno! Fico no aguardo do orçamento'],
  ['Entendido. Para confirmar, o prazo é de 30 dias, o valor é R$ 12.000 e o pagamento é em 3 vezes. Está correto?',
   'Entendi. Pra confirmar, o prazo é de 30 dias, o valor é R$ 12.000 e o pagamento é em 3 vezes. Tá correto?'],
  ['Infelizmente, não será possível comparecer à visita técnica agendada. Poderíamos, por gentileza, reagendar para outra data?',
   'Infelizmente, não vai dar pra ir à visita técnica agendada. A gente pode, por favor, reagendar pra outra data?'],
];
caso('os 5 exemplos de antes e depois', () => {
  for (const [antes, depois] of EXEMPLOS) assert.equal(acabar(antes), depois);
});
const numeros = s => (s.match(/[0-9][0-9.,:/h]*/g) || []).map(t => t.replace(/[.,:/]+$/, '')).join(' ');
const ENTRADAS = [...EXEMPLOS.map(e => e[0]),
  'Entendido! Então o valor fica R$ 2.500,00, com entrega em 10 dias, e o pagamento é em 3 vezes. Você poderia me mandar o PIX para verificar com o Jean? Caso queira, eu passo o endereço https://exemplo.com.br/para-voce.',
  'Sou uma assistente virtual, uma IA, e trabalho para o Jean.', 'Às 14:30 está ótimo. Na terça, 09/12, às 8h.',
  'O Essencial fica 299 por mês. O Gestão é R$ 599/mês. Os dois têm 14 dias de teste. A implantação completa é R$ 999, opcional. Quer que eu passe ao Jean? Ele consegue falar com você essa semana.',
  'Oi\n\ntudo bem\n\nposso te ajudar\n\ncom mais alguma coisa\n\nentão'];
caso('nunca muda número, preço, hora, data nem endereço', () => {
  for (const e of ENTRADAS) { const d = acabar(e); assert.equal(numeros(d), numeros(e), e); for (const u of e.match(/https?:\/\/\S+?(?=[.,]?(\s|$))/g) || []) assert.ok(d.includes(u), u); }
});
caso('a frase de que é IA fica; sem ponto final; nada de ":" ou "—" a mais; até três mensagens', () => {
  assert.match(acabar('Sou uma assistente virtual, uma IA, e trabalho para o Jean.'), /assistente virtual, uma IA/);
  for (const e of ENTRADAS) {
    const d = acabar(e);
    for (const b of d.split('\n\n')) assert.ok(!/(?<![.])\.$/.test(b), 'ponto final: ' + b);
    assert.ok(d.split('\n\n').length <= 3, 'mais de três: ' + d);
    assert.equal((d.match(/[—–]/g) || []).length, 0);
    assert.ok((d.match(/:/g) || []).length <= (e.match(/:/g) || []).length);
  }
});
caso('minúscula só nas palavras comuns, nunca num nome', () => {
  for (const nome of ['Jean', 'Paulo', 'AVX', 'RXSync', 'Florianópolis']) for (let i = 0; i < 12; i++) {
    const d = acabar(nome + ' pediu ' + 'x'.repeat(i) + '.');
    assert.ok(d.startsWith(nome), d);
  }
});
caso('a revisão: abreviação, "no momento da", endereço sem https, e-mail, aspas, "para" como verbo', () => {
  const longo = 'Combinado então, o orçamento fica pronto amanhã cedo e eu te mando por aqui mesmo assim que sair. Quem cuida da medição é o Sr. Paulo Henrique da equipe técnica, que chega na terça às 9h para medir tudo com calma.';
  assert.ok(!/Sr\n|Sr$/m.test(acabar(longo)) && acabar(longo).includes('o Sr. Paulo Henrique'), acabar(longo));
  const end = 'O endereço é a Av. Governador Irineu Bornhausen, 3500, e a gente chega por volta das dez da manhã pra conversar com calma sobre o projeto inteiro. A visita leva umas duas horas no total. Depois disso a gente fecha o orçamento.';
  assert.ok(acabar(end).includes('a Av. Governador Irineu Bornhausen, 3500'), acabar(end));
  assert.equal(acabar('Fica com o Sr.'), 'Fica com o Sr.');
  assert.match(acabar('O pagamento é no momento da entrega.'), /no momento da entrega$/);
  assert.match(acabar('No momento em que a peça chegar, eu te aviso.'), /^No momento em que/);
  assert.match(acabar('No momento não tenho essa informação.'), /^[Aa]gora não tenho/);
  assert.equal(acabar('Veja em exemplo.com.br/estou-aqui ou mande para estou@exemplo.com.'), 'Veja em exemplo.com.br/estou-aqui ou mande para estou@exemplo.com');
  assert.match(acabar('Ele disse "está ótimo, para mim serve" e estou esperando.'), /"está ótimo, para mim serve" e tô esperando$/);
  assert.equal(acabar('Ele para o serviço às 18h.'), 'Ele para o serviço às 18h');
  assert.equal(acabar('você poderia ter avisado.'), 'você poderia ter avisado');
  assert.match(acabar('Você poderia me mandar a foto?'), /consegue me mandar/);
});
caso('o 17: sem quebrar nem juntar (o relato ao Jean vai numa mensagem só)', () => {
  assert.equal(acabar('Linha um.\nLinha dois está aqui.\n\nP2.\n\nP3.\n\nP4 para você.', { quebrar: false }), 'Linha um.\nLinha dois tá aqui.\n\nP2.\n\nP3.\n\nP4 pra você');
  for (const nome of ['Entender a ordem', 'Escrever a leitura', 'Escrever a pesquisa'])
    assert.match(w17.nodes.find(x => x.name === nome).parameters.jsCode, /\{ quebrar: false \}\)/, nome);
});
caso('o 17: a resposta da IA ganha o acabamento, e a frase do código depois dela fecha com ponto', () => {
  const js = w17.nodes.find(x => x.name === 'Entender a ordem').parameters.jsCode;
  assert.match(js, /const resp = acabar\(/);
  assert.match(js, /fecha\(resp\)/);
});
caso('a revisão do tom (DEC-149): "entrando em contato com", "gostaria de", a minúscula só em mensagem curta', () => {
  assert.equal(acabar('Estou entrando em contato com o escritório porque vi os projetos de vocês.'), 'Tô falando com o escritório porque vi os projetos de vocês');
  assert.equal(acabar('Você gostaria de marcar uma conversa com o Jean essa semana?'), 'Você quer marcar uma conversa com o Jean essa semana?');
  assert.match(acabar('Eu gostaria de saber o prazo.'), /^Eu queria saber o prazo$/);
  const longa = 'Obrigada pelo retorno, Marcos. Vou comparar com as outras propostas e volto a falar com você.';
  assert.ok(acabar(longa).startsWith('Obrigada'), 'minúscula em mensagem longa');
});
caso('o registro formal (DEC-156): sem "tô", "tá", "pro" nem minúscula; o resto continua', () => {
  const f = t => acabar(t, { formal: true });
  assert.equal(f('Estou vendo aqui. Está tudo certo para o senhor?'), 'Estou vendo aqui. Está tudo certo para o senhor?');
  assert.equal(f('Entendido. Agradeço imensamente pelo retorno.'), 'Entendi. Obrigada pelo retorno');
  assert.equal(f('Não será possível comparecer amanhã, para mim fica difícil.'), 'Não vai dar pra ir amanhã, pra mim fica difícil');
  // Nenhuma mensagem curta começa com minúscula no formal (no informal, uma a cada três).
  for (let i = 0; i < 40; i++) assert.match(f('Obrigada pelo retorno ' + i + '.'), /^O/);
  const js = w21.nodes.find(x => x.name === 'Acabar o tom').parameters.jsCode;
  const mk = o => ({ first: () => ({ json: o }) });
  const roda = (c, resposta) => new Function('$', '$input', js)(nome => ({ 'Ler o contexto': mk({ c }) })[nome], mk({ ok: true, r: { resposta } }))[0].json.r.resposta;
  assert.equal(roda({ briefing: { tom: 'formal' }, conversa: [] }, 'Estou vendo.'), 'Estou vendo');
  assert.equal(roda({ briefing: { tom: 'Bem formal, é um médico' }, conversa: [] }, 'Estou vendo.'), 'Estou vendo');
  assert.equal(roda({ briefing: { tom: 'direto' }, conversa: [{ de: 'contato', texto: 'Prezada, boa tarde' }] }, 'Estou vendo.'), 'Estou vendo');
  assert.equal(roda({ briefing: {}, conversa: [{ de: 'contato', texto: 'O senhor Jean pode ligar?' }] }, 'Está certo.'), 'Está certo');
  // O que não conta: "informal", a negação, "semi-formal", "senhorio", "Nossa Senhora", "sim senhor" e o "senhor" dela.
  const informal = (tom, conversa = []) => assert.equal(roda({ briefing: { tom }, conversa }, 'Estou vendo.').toLowerCase(), 'tô vendo', tom + JSON.stringify(conversa));
  for (const tom of ['informal', 'nada formal', 'sem formalidade', 'não precisa ser formal', 'descontraído, não formal', 'semi-formal']) informal(tom);
  informal('direto', [{ de: 'voce', texto: 'O senhor prefere?' }]);
  for (const texto of ['falei com o senhorio', 'Nossa Senhora, que caro', 'sim senhor!', 'meu senhor do céu']) informal('', [{ de: 'contato', texto }]);
  assert.match(w21.nodes.find(x => x.name === 'Montar o pedido').parameters.jsCode, /fique no registro dele: sem "tô", "tá" nem "pro"/);
});
caso('as respostas do Jean de 03/12/2026: a frase do Jean uma vez, os horários depois do interesse, o e-mail e o desconto', () => {
  const js = w21.nodes.find(x => x.name === 'Montar o pedido').parameters.jsCode;
  assert.match(js, /depois de um sinal de interesse, termine perguntando que dia e horário ficam bons/);
  assert.match(js, /para quem só pediu o link, nada de horário \(DEC-157, DEC-197\)/);
  assert.match(js, /Desconto \(DEC-159, DEC-174\): o briefing não manda pedir/);
  const man = f => fs.readFileSync('manuais/' + f, 'utf8');
  assert.match(man('negocio_avx.md'), /que cuida pessoalmente de cada projeto/);
  assert.ok(!/cuida pessoalmente da implantação/.test(man('negocio_avx.md')), 'a frase do RXSync na AVX');
  assert.match(man('negocio_avx.md'), /passo\s+pro Jean te mandar"/);
  assert.match(man('negocio_avx.md'), /o contato vira lead, e o e-mail vai\s+na ficha/);
  assert.equal((js.match(/Na AVX, quem pede para receber por e-mail vira lead \(DEC-158\)/g) || []).length, 2, 'a regra do e-mail na prospecção e na secretária');
  assert.match(man('negocio_rxsync.md'), /te passo o link por aqui mesmo/);
  assert.match(man('orcamento.md'), /sem citar valor nem faixa/);
  assert.ok(!/cuida pessoalmente/.test(man('prospeccao.md')), 'o exemplo da prospecção repete a frase do Jean');
});
console.log(`Tom: ${n} casos certos.`);
