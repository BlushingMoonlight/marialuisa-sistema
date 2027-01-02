// Teste: o acabamento do tom (DEC-143, DEC-262). O bloco é o mesmo no 21, no 17 e no 24; os 5 exemplos de antes e depois; e o que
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
  // Antes, a resposta automática da empresa sai do caminho (DEC-481): só a que não é automática segue ao horário.
  assert.deepEqual(w21.connections['A IA respondeu?'].main[0], [{ node: 'É resposta automática?', type: 'main', index: 0 }]);
  assert.deepEqual(w21.connections['É resposta automática?'].main[0], [{ node: 'Calar a automática?', type: 'main', index: 0 }]);
  assert.deepEqual(w21.connections['Calar a automática?'].main[0], [{ node: 'Anotar que rodou bem', type: 'main', index: 0 }]);
  assert.deepEqual(w21.connections['Calar a automática?'].main[1], [{ node: 'Conferir o horário', type: 'main', index: 0 }]);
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
caso('o 21: o sinal de pessoa da IA nunca deixa calar como resposta automática (DEC-481, trava 129)', () => {
  const no = w21.nodes.find(x => x.name === 'É resposta automática?');
  const expr = no.parameters.options.queryReplacement.replace(/^=\{\{/, '').replace(/\}\}$/, '');
  const mk = o => ({ first: () => ({ json: o }) });
  const $ = nome => ({ 'Montar o pedido': mk({ mensagem_id: 7, contato_id: 9 }) })[nome];
  const humano = r => new Function('$', '$json', 'return ' + expr)($, { r })[2];
  // Com qualquer estado além do respondeu (o sem_interesse, o agora_nao, o precisa_do_jean...), nada é calado.
  for (const estado of ['sem_interesse', 'agora_nao', 'precisa_do_jean', 'interessado', 'lead', 'quer_fechar', 'proposta_recebida']) {
    assert.equal(humano({ estado, resposta: '' }), 'true', estado);
  }
  assert.equal(humano({ estado: 'respondeu', pediu_para_sair: true }), 'true');
  assert.equal(humano({ estado: 'respondeu', nao_e_comigo: true }), 'true');
  assert.equal(humano({ estado: 'respondeu', horario_pedido: 'amanhã às 10h' }), 'true');
  // Só o respondeu, sem nenhum sinal: pode ser a resposta automática (o banco confere o texto e a hora).
  assert.equal(humano({ estado: 'respondeu', resposta: 'Oi', horario_pedido: '' }), 'false');
  assert.equal(humano(undefined), 'false');
  // A "Gravar a resposta" manda o mesmo sinal à marca do robô: nenhum estado fixo de fora.
  const q = w21.nodes.find(x => x.name === 'Gravar a resposta').parameters.query;
  assert.ok(!q.includes("$7 IN ('interessado'"), 'a Gravar a resposta ainda tem a lista curta');
  assert.equal(q.split("COALESCE($7, '') NOT IN ('', 'respondeu')").length - 1, 3);
});
// Os 5 exemplos: o 1 é a resposta da IA na conversa de teste do número do próprio Jean (sem o nome que estava nela); os
// outros 4 são os textos "robóticos" de teste do guia de tom (docs/pesquisa/vendas/tom_whatsapp.md, seção 5).
const EXEMPLOS = [
  ['Certo, sem notícia dele. Pode apagar as velas. Os planos da clínica não são o que eu tô procurando.',
   'Certo, sem notícia dele. Pode apagar as velas. Os planos da clínica nao são o que eu tô procurando'],
  ['Olá! Tudo bem? Meu nome é Maria Luísa e estou entrando em contato para solicitar um orçamento referente aos serviços de marcenaria oferecidos pela sua empresa. O projeto tem três ambientes, cozinha, área de serviço e lavabo, e gostaria de saber se vocês fazem visita técnica no momento.',
   'Oi! Tudo bem? Meu nome é Maria e tô falando com você pra pedir um orçamento sobre os serviços de marcenaria oferecidos pela sua empresa\n\no projeto tem três ambientes, cozinha, área de serviço e lavabo e queria saber se vocês fazem visita técnica agora'],
  ['Agradeço imensamente pelo retorno! Fico no aguardo do orçamento.', 'Obrigada pelo retorno! Fico no aguardo do orçamento'],
  ['Entendido. Para confirmar, o prazo é de 30 dias, o valor é R$ 12.000 e o pagamento é em 3 vezes. Está correto?',
   'entendi. Pra confirmar, o prazo é de 30 dias, o valor é R$ 12.000 e o pagamento é em 3 vezes. Tá correto?'],
  ['Infelizmente, não será possível comparecer à visita técnica agendada. Poderíamos, por gentileza, reagendar para outra data?',
   'Infelizmente, não vai dar pra ir à visita técnica agendada. A gente pode, por favor, reagendar pra outra data?'],
];
caso('para fora, um nome só e a marca no feminino (DEC-314)', () => {
  assert.equal(acabar('Aqui é a Maria Luísa, do RXSync, e o RXSync atende pelo WhatsApp.', { formal: true }),
    'Aqui é a Maria, da RXSync, e a RXSync atende pelo WhatsApp');
  assert.equal(acabar('O RXSync é da clínica? Quem fala pelo RXSync e no RXSync é a Maria Luiza. Mando ao RXSync e num AVX.', { formal: true, quebrar: false }),
    'A RXSync é da clínica? Quem fala pela RXSync e na RXSync é a Maria. Mando à RXSync e numa AVX');
  // O produto da AVX fica no masculino; o nome de uma contato "Maria Luísa" não muda; "pro", "deste" e "Num".
  assert.equal(acabar('Na AVX, o AVX-Touchpad e o AVX-IP vêm no AVX-Pro-Server, pelo AVX-Socket.', { formal: true, quebrar: false }),
    'Na AVX, o AVX-Touchpad e o AVX-IP vêm no AVX-Pro-Server, pelo AVX-Socket');
  assert.equal(acabar('Oi, Maria Luísa! Sou a Maria Luísa, do RXSync.', { formal: true, quebrar: false }), 'Oi, Maria Luísa! Sou a Maria, da RXSync');
  assert.equal(acabar('Mando pro RXSync o pedido deste RXSync. Num AVX.', { formal: true, quebrar: false }), 'Mando pra RXSync o pedido desta RXSync. Numa AVX');
  // O endereço e o que está entre aspas ficam como vieram.
  assert.equal(acabar('Veja em https://exemplo.com.br/do RXSync e "o RXSync"', { formal: true }), 'Veja em https://exemplo.com.br/do RXSync e "o RXSync"');
});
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
  // O acento a menos (DEC-262) pode cair no "você": a troca é o que se confere aqui.
  assert.match(acabar('você poderia ter avisado.'), /^vo(?:c|ç)[eê] poderia ter avisado$/);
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
caso('a revisão do tom (DEC-149): "entrando em contato com", "gostaria de"', () => {
  // A primeira letra pode sair minúscula e o "você" sem acento (DEC-262): a troca é o que se confere aqui.
  assert.match(acabar('Estou entrando em contato com o escritório porque vi os projetos de vocês.'), /^[Tt]ô falando com o escritório porque vi os projetos de vocês$/);
  assert.match(acabar('Você gostaria de marcar uma conversa com o Jean essa semana?'), /^[Vv]o(?:c|ç)[eê] quer marcar uma conversa com o Jean essa semana\?$/);
  assert.match(acabar('Eu gostaria de saber o prazo.'), /^Eu queria saber o prazo$/);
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
  assert.match(js, /na RXSync, depois de um sinal de interesse, ofereça o teste grátis[^]*quando for a reunião, termine perguntando que dia e horário ficam bons/);
  assert.match(js, /para quem só pediu o link, nada de horário \(DEC-157, DEC-197\)/);
  assert.match(js, /Desconto \(DEC-159, DEC-174\): o briefing não manda pedir/);
  const man = f => fs.readFileSync('manuais/' + f, 'utf8');
  assert.match(man('negocio_avx.md'), /que cuida pessoalmente de cada projeto/);
  // O tom da AVX num lugar só, leve (DEC-598); o "único App AVX" saiu, e o que vale fora do Sul só a quem pergunta, com o que a AVX publica (DEC-634).
  const avx = man('negocio_avx.md');
  assert.match(avx, /## O tom \(DEC-598\)\s+Leve, como gente no WhatsApp/); assert.doesNotMatch(avx, /registro formal|único App/i);
  assert.match(avx, /app no celular, voz e toque no interruptor/); assert.match(avx, /Só fale disso a quem é de fora do Sul e perguntar/); assert.match(avx, /no Paraná e no Rio Grande do Sul também\), não prometa prazo nem check-up/); assert.doesNotMatch(avx, /modelo misto|pré-montada|viagem curta/i);
  assert.ok(!/cuida pessoalmente da implantação/.test(man('negocio_avx.md')), 'a frase do RXSync na AVX');
  assert.match(man('negocio_avx.md'), /não prometa um nem peça o endereço/);
  // Para fora, a equipe (DEC-319): a frase de apresentação é a da equipe da marca, nunca a do Jean.
  assert.match(man('negocio_avx.md'), /A equipe da AVX, que cuida pessoalmente de cada projeto/);
  assert.match(man('negocio_rxsync.md'), /a equipe da RXSync, que cuida pessoalmente da implantação/);
  assert.ok(!/o Jean, que cuida pessoalmente/i.test(man('negocio_avx.md') + man('negocio_rxsync.md') + man('vendas.md')), 'a frase do Jean voltou');
  assert.match(man('negocio_avx.md'), /o contato vira lead, com o que a pessoa pediu no próximo passo/);
  assert.equal((js.match(/Na AVX, quem pede para receber por e-mail vira lead \(DEC-158\)/g) || []).length, 2, 'a regra do e-mail na prospecção e na secretária');
  assert.match(man('negocio_rxsync.md'), /te passo o link por aqui mesmo/);
  assert.match(man('orcamento.md'), /sem citar valor nem faixa/);
  assert.ok(!/cuida pessoalmente/.test(man('prospeccao.md')), 'o exemplo da prospecção repete a frase do Jean');
});
// O tom novo (DEC-262, seção 14.4 do plano): a imperfeição varia de resposta para resposta, sem padrão fixo.
const RESPOSTAS = Array.from({ length: 400 }, (_, i) => ['Então, tá certo, eu vejo isso com o Jean e te falo.', 'Certo, não tem problema.',
  'Oi, você consegue mandar a foto?', 'Combinado, amanhã eu te chamo e a gente vê.'][i % 4].replace(/\.$|\?$/, m => ' ' + (i + 1) + m));
caso('o tom novo: a minúscula varia (nem sempre, nem nunca, e não mais em 1 de cada 3)', () => {
  const min = RESPOSTAS.filter(r => /^[a-zà-ú]/.test(acabar(r))).length / RESPOSTAS.length;
  assert.ok(min > 0.15 && min < 0.6, 'minúscula em ' + min);
  // Também em mensagem longa (a regra de até 60 letras saiu).
  const longas = RESPOSTAS.map(r => 'Certo, ' + r + ' E depois disso a gente combina o resto com calma, sem pressa nenhuma, do jeito que ficar melhor.');
  assert.ok(longas.some(r => /^certo/.test(acabar(r))), 'nunca em mensagem longa');
});
caso('o tom novo: um acento a menos só em "tá", "não" e "você", de vez em quando e no máximo uma vez', () => {
  const com = RESPOSTAS.map(acabar).filter(d => /(?<![\p{L}])(?:ta|nao|voce)(?![\p{L}])/u.test(d));
  assert.ok(com.length > RESPOSTAS.length * 0.1 && com.length < RESPOSTAS.length * 0.45, 'acento a menos em ' + com.length);
  for (const d of RESPOSTAS.map(acabar)) assert.ok((d.match(/(?<![\p{L}])(?:ta|nao|voce)(?![\p{L}])/gu) || []).length <= 1, d);
  // Nunca em outra palavra, nunca entre aspas, nunca no formal.
  for (const r of RESPOSTAS) {
    assert.ok(!/(?<![\p{L}])(?:ta|nao|voce)(?![\p{L}])/u.test(acabar(r, { formal: true })), 'formal: ' + r);
    assert.ok(acabar('Ele disse "não, você tá certo" ' + r).includes('"não, você tá certo"'));
  }
  assert.ok(RESPOSTAS.map(acabar).every(d => !/(?<![\p{L}])(?:ja|so|voces)(?![\p{L}])/u.test(d)), 'acento a menos fora da lista');
});
caso('o tom novo: o "né" e menos vírgulas no informal; o formal fica como era', () => {
  assert.equal(acabar('É a primeira vez com isso, não é?'), 'é a primeira vez com isso né?');
  assert.match(acabar('Fica pronto na terça, não é mesmo?'), /terça né\?$/);
  assert.equal(acabar('O prazo é de 30 dias, e o pagamento é em 3 vezes.', { formal: true }), 'O prazo é de 30 dias, e o pagamento é em 3 vezes');
  assert.match(acabar('O prazo é de 30 dias, e o pagamento é em 3 vezes.'), /30 dias e o pagamento/);
  assert.match(acabar('É a primeira vez, não é?', { formal: true }), /não é\?$/);
  // O "né" só depois da vírgula: o "ou não é?", o "por que não é?" e a frase solta ficam.
  assert.match(acabar('O plano inclui a implantação ou não é?'), /ou não é\?$/);
  assert.match(acabar('Por que não é?'), /^[Pp]or que não é\?$/);
  assert.match(acabar('Quanto custa? Não é?'), /Não é\?$/);
  // A vírgula antes do "e" fica depois de um número (o endereço).
  assert.match(acabar('Fica na Rua das Flores, 123, e o portão é azul.'), /Rua das Flores, 123, e o portão/);
  // A vírgula depois da primeira palavra comum varia; a do meio da frase fica.
  const tira = RESPOSTAS.filter(r => r.startsWith('Então,')).map(acabar);
  assert.ok(tira.some(d => /^[Ee]ntão tá/.test(d)) && tira.some(d => /^[Ee]ntão, /.test(d)), 'a vírgula não variou');
  assert.ok(tira.every(d => /certo, eu vejo|certo eu vejo/.test(d)));
});
console.log(`Tom: ${n} casos certos.`);
