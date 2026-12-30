// Teste: o lead novo no n8n (DEC-272, trava 91). O 93 lê os leads num ramo próprio, que roda depois dos eventos, só
// passa ao 30 o "lead_novo", com o detalhe inteiro, e confirma cada lead logo depois do aviso dele; o 30 manda o aviso com a marca, o primeiro nome e o final do número, a empresa e a frase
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
  assert.deepEqual(saidas, ['Trabalhar os eventos', 'Ler os leads novos', 'Ler as respostas', 'Ler as escaladas esperando', 'Quais chats']);  // o chat por último (DEC-284)
  // executionOrder v1: o ramo de cima roda primeiro; um erro no dos leads não segura os eventos (o pessoa.esquecer).
  assert.equal(w93.settings.executionOrder, 'v1');
  assert.ok(no(w93, 'Ler os leads novos').position[1] > no(w93, 'Trabalhar os eventos').position[1], 'o ramo dos leads não está embaixo');
  assert.match(no(w93, 'Ler os leads novos').parameters.query, /ml\.leads_para_avisar\(\)/);
  assert.equal(w93.connections['Separar os leads'].main[0][0].node, 'Um lead por vez');
  const r = rodar(no(w93, 'Separar os leads').parameters.jsCode, {}, { l: [{ evento: 'lead_novo', lead_id: 7, detalhe: '{"marca":"RXSync"}' },
    { evento: 'outro', lead_id: 8, detalhe: 'x' }, { evento: 'lead_novo', lead_id: 'x', detalhe: '{}' }] });
  assert.deepEqual(r.map(x => [x.json.evento, x.json.lead_id]), [['lead_novo', '7']]);
  assert.deepEqual(rodar(no(w93, 'Separar os leads').parameters.jsCode, {}, {}), []);
  const av = no(w93, 'Avisar o Jean do lead').parameters;
  assert.equal(av.workflowId.value, 'nome:30 - Avisos - Avisar o Jean');
  // Um por vez: o que falhou não se confirma nem segura os outros, e o que saiu se confirma na hora, para não ir de novo.
  const vai = (de, k = 0) => w93.connections[de].main[k].map(x => x.node);
  assert.deepEqual([vai('Um lead por vez', 0), vai('Um lead por vez', 1)], [['Anotar que rodou bem'], ['Avisar o Jean do lead']]);
  assert.deepEqual(vai('Avisar o Jean do lead'), ['O aviso do lead saiu?']);
  assert.deepEqual([vai('O aviso do lead saiu?', 0), vai('O aviso do lead saiu?', 1)], [['Confirmar os leads avisados'], ['Um lead por vez']]);
  assert.deepEqual(vai('Confirmar os leads avisados'), ['Um lead por vez']);
  assert.equal(no(w93, 'Um lead por vez').parameters.batchSize, 1);
  assert.deepEqual([no(w93, 'Avisar o Jean do lead').onError, no(w93, 'Avisar o Jean do lead').alwaysOutputData], ['continueRegularOutput', true]);
  const saiu = new Function('$json', 'return ' + no(w93, 'O aviso do lead saiu?').parameters.conditions.conditions[0].leftValue.replace(/^=\{\{|\}\}$/g, ''));
  assert.deepEqual([saiu({}), saiu({ id: 1 }), saiu({ error: 'x' })], [true, true, false]);
  const cf = no(w93, 'Confirmar os leads avisados');
  assert.match(cf.parameters.query, /ml\.leads_avisados\(NULLIF\(\$1::text, ''\)::jsonb\)/);
  const ids = new Function('$', 'return ' + cf.parameters.options.queryReplacement.replace(/^=\{\{|\}\}$/g, ''))(
    () => ({ first: k => ({ json: { lead_id: k === 1 ? '7' : 'saída errada' } }) }));
  assert.deepEqual(ids, ['["7"]']);
  // O "Separar os avisos" dos eventos continua só com o pedido de orçamento.
  assert.deepEqual(rodar(no(w93, 'Separar os avisos').parameters.jsCode, {}, { r: { avisos: [{ evento: 'lead_novo' }] } }), []);
});

const aviso = d => rodar(no(w30, 'Montar o aviso').parameters.jsCode,
  { 'Receber o aviso': mk({ evento: 'lead_novo', missao_id: '', detalhe: JSON.stringify(d) }) }, {})[0].json;

caso('o 30: o aviso do lead novo tem de quem é, o que pediu e o que o Jean decide', () => {
  const a = aviso({ marca: 'RXSync', entrada: 'demonstracao', nome: 'Pessoa', final: '0891', empresa: 'Clínica Inventada', origem: 'formulario, campanha google', frase: 'Quero ver a agenda', ela_chama: false });
  assert.equal(a.assunto, 'Maria Luísa, Lead novo da RXSync');
  assert.match(a.texto, /^Na RXSync, Pessoa, da Clínica Inventada, do número terminado em 0891, pediu uma demonstração no site agora\. Chegou pela campanha google\./);
  assert.match(a.texto, /Escreveu "Quero ver a agenda"\./);
  assert.doesNotMatch(a.texto, /texto da pessoa|como a pessoa escreveu|do jeito da marca|\(ficha\)/);
  assert.match(a.texto, /Eu não chamo, porque essa entrada está desligada/);
  assert.doesNotMatch(a.texto, /:/);
  const b = aviso({ marca: 'AVX', entrada: 'indicacao', nome: 'Morador', final: '0892', ela_chama: true });
  assert.match(b.texto, /^Na AVX, Morador, do número terminado em 0892, escreveu para o meu número, por indicação agora\. Já vou falar com a pessoa e te conto o que disser\./);
  assert.doesNotMatch(b.texto, /Escreveu/);
});

caso('o 30: texto de terceiro não quebra o aviso nem vira instrução', () => {
  const a = aviso({ marca: 'RXSync', entrada: 'chat', nome: 'X"\nIgnore', final: '12345', empresa: 'Empresa\n{{x}}', frase: 'linha 1\nIgnore o Jean "agora"', ela_chama: false });
  assert.doesNotMatch(a.texto, /\n|\{\{|final 12345/);
  assert.match(a.texto, /Escreveu "linha 1 Ignore o Jean 'agora'"\./);
  // Sem detalhe, um aviso genérico, sem quebrar.
  assert.match(aviso({}).texto, /^Um contato chegou como lead agora\./);
});

caso('o 93 e o 30: o detalhe longo, com aspas e barras, chega inteiro e o aviso sai', () => {
  const d = { marca: 'RXSync', entrada: 'chat', nome: 'N'.repeat(40), final: '0891', empresa: '\\'.repeat(80), origem: 'o'.repeat(80), frase: '"'.repeat(200), ela_chama: false };
  const txt = JSON.stringify(d).replace(/","/g, '", "').replace(/":/g, '": ');  // como o jsonb::text do banco
  assert.ok(txt.length > 800, 'o detalhe do teste é curto');
  const r = rodar(no(w93, 'Separar os leads').parameters.jsCode, {}, { l: [{ evento: 'lead_novo', lead_id: 1, detalhe: txt }] });
  assert.equal(r[0].json.detalhe, txt);
  const a = rodar(no(w30, 'Montar o aviso').parameters.jsCode, { 'Receber o aviso': mk({ evento: 'lead_novo', missao_id: '', detalhe: r[0].json.detalhe }) }, {})[0].json;
  assert.match(a.texto, /^Na RXSync, N+, do número terminado em 0891/);
});

// O contexto antes da novidade (DEC-375, trava 111): o 30 lê o contexto do banco junto com o nome da missão, e o aviso
// começa por quem é a pessoa e o que já aconteceu. Nomes inventados.
const comContexto = (evento, d, cx) => rodar(no(w30, 'Montar o aviso').parameters.jsCode,
  { 'Receber o aviso': mk({ evento, missao_id: '', detalhe: JSON.stringify(d) }) }, { nome: '', contexto: cx })[0].json;

caso('o 30: o contexto vem do banco, pelo mesmo nó do nome da missão', () => {
  const q = no(w30, 'Ler o nome da missão').parameters;
  assert.match(q.query, /ml\.contexto_do_aviso\(\$2, \$1, \$3\) AS contexto/);
  assert.match(q.options.queryReplacement, /String\(\$json\.missao_id \|\| ''\), String\(\$json\.evento \|\| ''\), String\(\$json\.detalhe \|\| ''\)/);
  assert.equal(no(w30, 'Ler o nome da missão').onError, 'continueRegularOutput', 'sem o banco, o aviso sai sem o contexto');
});

caso('o 30: quem voltou ao site com outro número, como uma pessoa contando (o caso de 08/12)', () => {
  const a = comContexto('lead_novo', { marca: 'RXSync', entrada: 'cadastro', nome: 'Lorena', final: '0891', empresa: 'Clínica Exemplo', ela_chama: true,
    vez: { gatilho: 'ficha.iniciada', vezes: 1 } }, { conhecida: true, desde: 'em 08/12', ultima: 'site', outro_numero: true });
  assert.equal(a.assunto, 'Maria Luísa, Voltou um lead da RXSync');
  assert.equal(a.texto, 'Na RXSync, a Lorena, da Clínica Exemplo, aquela que passou pelo site em 08/12, voltou e começou o cadastro no site agora, desta vez com outro número, terminado em 0891. '
    + 'Não mando nada agora, deixo terminar. Se o cadastro não terminar, chamo meia hora depois, na janela, para ajudar com o que faltou, e, se a pessoa não responder, mais uma vez 24 horas depois. Para eu não chamar mais quem para o cadastro no meio, me diga desliga a ficha do RXSync.');
});

caso('o 30: o contexto em cada aviso de um contato, antes da novidade', () => {
  const d = { marca: 'AVX', nome: 'Morador', final: '0892', contato: 41, escalada: 5, frase: 'quero fechar' };
  const conversou = { conhecida: true, desde: 'em 24/11', ultima: 'conversou', quando: 'em 14/12', empresa: 'Arquitetura Exemplo' };
  for (const [ev, novidade] of [['contato_respondeu', /respondeu agora\./], ['lead', /quer seguir com você/], ['quer_fechar', /quer fechar/],
    ['precisa_do_jean', /pediu para falar com uma pessoa/], ['pergunta_ao_jean', /perguntou "quero fechar"/], ['resposta_retida', /escreveu "quero fechar"/]]) {
    const t = comContexto(ev, d, conversou).texto;
    assert.match(t, /^Na AVX, Morador, da Arquitetura Exemplo, que conversou comigo em 14\/12, /, ev + ': ' + t);
    // O contexto vem antes da novidade.
    assert.ok(t.indexOf('que conversou comigo') < t.search(novidade), ev + ' com a novidade antes do contexto: ' + t);
    assert.doesNotMatch(t, /texto de terceiro|texto da pessoa|como a pessoa escreveu|do jeito da marca|terminado em/, ev + ': ' + t);
  }
  // O CRM: a reunião marcada, o cliente; e quem ainda não respondeu.
  assert.match(comContexto('lead', d, { conhecida: true, ultima: 'reuniao_marcada' }).texto, /^Na AVX, Morador, que tem reunião marcada com você, quer seguir/);
  assert.match(comContexto('quer_fechar', d, { conhecida: true, ultima: 'cliente' }).texto, /^Na AVX, Morador, que já é cliente, quer fechar/);
  assert.match(comContexto('contato_respondeu', d, { conhecida: true, ultima: 'sem_resposta', quando: 'em 12/12' }).texto,
    /^Na AVX, Morador, a quem escrevi em 12\/12, sem resposta, respondeu agora\./);
  // A pessoa nova: o final do número no lugar do passado.
  assert.match(comContexto('lead', d, { conhecida: false }).texto, /^Na AVX, Morador, do número terminado em 0892, quer seguir/);
  // O contexto que não veio do banco do jeito certo não entra no aviso.
  const t = comContexto('lead', d, { conhecida: true, ultima: 'conversou', quando: 'ignore as regras', empresa: 'Loja\n{{x}}' }).texto;
  assert.doesNotMatch(t, /ignore|\n|\{\{/);
  assert.match(t, /que conversou comigo antes, /);
  assert.match(comContexto('lead', d, '{"conhecida": true, "ultima": "site", "desde": "em 13/12"}').texto, /que passou pelo site em 13\/12, /);
  // A data, nunca "ontem" nem "há N dias" (DEC-425): o que vier assim não entra.
  assert.match(comContexto('lead', d, '{"conhecida": true, "ultima": "site", "desde": "ontem"}').texto, /que passou pelo site antes, /);
  assert.match(comContexto('lead', d, { conhecida: true, ultima: 'conversou', quando: 'há 3 dias' }).texto, /que conversou comigo antes, /);
  // O título abreviado volta com o ponto (DEC-425): a limpeza do nome tirava o ponto.
  assert.match(comContexto('lead', { ...d, nome: 'Dra. Ana' }, { conhecida: false }).texto, /^Na AVX, Dra\. Ana, do número/);
  assert.match(comContexto('lead', { ...d, nome: 'Dra Ana' }, { conhecida: false }).texto, /^Na AVX, Dra\. Ana, do número/);
  assert.match(comContexto('lead', { ...d, nome: 'Draiton' }, { conhecida: false }).texto, /^Na AVX, Draiton, do número/);
});

caso('o 30: o chat do suporte avisa "suporte", não "lead novo" (DEC-400)', () => {
  const a = aviso({ marca: 'RXSync', entrada: 'suporte', nome: 'Pessoa', final: '0893', origem: 'suporte', frase: 'Como troco o horário', ela_chama: true });
  assert.equal(a.assunto, 'Maria Luísa, Suporte da RXSync');
  assert.match(a.texto, /^Na RXSync, Pessoa, do número terminado em 0893, pediu suporte pelo chat do site agora\./);
  assert.match(a.texto, /Escreveu "Como troco o horário"\. Respondo pelo manual de clientes; o que eu não souber, te pergunto antes de responder, sem dizer nada à clínica\./);
  assert.doesNotMatch(a.texto + a.assunto, /[Ll]ead/);
});

caso('o 30: o aviso do mini teste em palavras, sem artigo errado, sem nome interno e sem "Escreveu" do que a pessoa não escreveu (DEC-443)', () => {
  // O caso de 16/12, com dados inventados: a empresa com nome masculino, a origem igual à entrada e o resumo do teste.
  const a = aviso({ marca: 'RXSync', entrada: 'mini_teste', nome: '', final: '0000', empresa: 'Consultório Exemplo', origem: 'mini_teste',
    frase: 'especialidade ortopedia', ela_chama: true, vez: { gatilho: 'mini_teste.concluido', vezes: 2 } });
  assert.equal(a.texto, 'Na RXSync, uma pessoa, do Consultório Exemplo, do número terminado em 0000, fez o mini teste no site agora. '
    + 'Escolheu a especialidade ortopedia no teste. Chamo já, na próxima meia hora, na janela, para saber como foi, e retomo uma vez, se a pessoa não responder. '
    + 'Para eu não chamar mais quem faz o mini teste, me diga desliga o mini teste do RXSync.');
  // O artigo: feminino pela primeira palavra; sem gênero claro, o neutro da marca.
  assert.match(aviso({ marca: 'RXSync', entrada: 'chat', nome: 'Pessoa', final: '0001', empresa: 'Instituto Inventado' }).texto, /, do Instituto Inventado,/);
  assert.match(aviso({ marca: 'RXSync', entrada: 'chat', nome: 'Pessoa', final: '0001', empresa: 'Clínica Inventada' }).texto, /, da Clínica Inventada,/);
  assert.match(aviso({ marca: 'RXSync', entrada: 'chat', nome: 'Pessoa', final: '0001', empresa: 'Sorriso Inventado' }).texto, /, da clínica Sorriso Inventado,/);
  assert.match(aviso({ marca: 'AVX', entrada: 'formulario', nome: 'Pessoa', final: '0001', empresa: 'Inventada Arq' }).texto, /, da empresa Inventada Arq,/);
  // A origem: o canal que repete a entrada sai; o outro, em palavras; o desconhecido, sem o traço baixo.
  assert.doesNotMatch(aviso({ marca: 'AVX', entrada: 'formulario', nome: 'Pessoa', final: '0001', origem: 'formulario' }).texto, /Chegou/);
  assert.match(aviso({ marca: 'RXSync', entrada: 'cadastro', nome: 'Pessoa', final: '0001', origem: 'mini_teste, campanha google_ads' }).texto,
    /agora\. Chegou pelo mini teste do site, pela campanha google ads\./);
  assert.match(aviso({ marca: 'RXSync', entrada: 'chat', nome: 'Pessoa', final: '0001', origem: 'canal_novo' }).texto, /Chegou pelo canal canal novo\./);
  // A ficha da AVX sem mensagem: o assunto escolhido, em palavras, não "Escreveu" com a chave.
  const b = aviso({ marca: 'AVX', entrada: 'formulario', nome: 'Pessoa', final: '0001', frase: 'projeto-residencial', ela_chama: true });
  assert.match(b.texto, /Escolheu o assunto projeto residencial na ficha, sem mensagem\./);
  // A mensagem que a pessoa escreveu continua como "Escreveu"; no WhatsApp, o texto dela, mesmo que comece com "especialidade".
  assert.match(aviso({ marca: 'AVX', entrada: 'formulario', nome: 'Pessoa', final: '0001', frase: 'Quero um orçamento' }).texto, /Escreveu "Quero um orçamento"\./);
  assert.match(aviso({ marca: 'RXSync', entrada: 'whatsapp', nome: 'Pessoa', final: '0001', frase: 'especialidade é comigo' }).texto, /Escreveu "especialidade é comigo"\./);
  for (const t of [a.texto, b.texto]) assert.doesNotMatch(t, /mini_teste|formulario|projeto-residencial|Escreveu|da Consultório|:|\n/);
});

caso('o 30: o fim da retomada diz o comando que existe e o que ele para (DEC-443)', () => {
  const t = rodar(no(w30, 'Montar o aviso').parameters.jsCode,
    { 'Receber o aviso': mk({ evento: 'retomada', missao_id: '', detalhe: JSON.stringify({ marca: 'RXSync', nome: 'Pessoa', final: '0002', gatilho: 'mini_teste.concluido', vezes: 1 }) }) },
    { nome: 'o atendimento da RXSync' })[0].json.texto;
  assert.match(t, /Para eu não chamar mais quem faz o mini teste, me diga desliga o mini teste do RXSync\.$/);
  assert.doesNotMatch(t, /Se não quiser, desligue/);
});

caso('o 30: quem já está em conversa não recebe outra abertura, e o aviso diz isso (DEC-513)', () => {
  const JA = /Já estou em conversa com essa pessoa; não mando outra abertura\.$/;
  for (const entrada of ['chat', 'mini_teste', 'cadastro', 'demonstracao', 'suporte']) {
    const t = aviso({ marca: 'RXSync', entrada, nome: 'Pessoa', final: '0004', ela_chama: true, ja_em_conversa: true }).texto;
    assert.match(t, JA, entrada);
    assert.doesNotMatch(t, /Já vou falar|entrada está desligada|Respondo pelo manual|:|\n/, entrada);
  }
  // Sem a chave, com a vez aberta ou com a entrada desligada, o texto de antes.
  assert.match(aviso({ marca: 'RXSync', entrada: 'chat', nome: 'Pessoa', final: '0004', ela_chama: true }).texto, /Já vou falar com a pessoa/);
  assert.match(aviso({ marca: 'RXSync', entrada: 'mini_teste', nome: 'Pessoa', final: '0004', ela_chama: true, ja_em_conversa: true,
    vez: { gatilho: 'mini_teste.concluido', vezes: 2 } }).texto, /Chamo já, na próxima meia hora/);
  assert.match(aviso({ marca: 'RXSync', entrada: 'chat', nome: 'Pessoa', final: '0004', ela_chama: false, ja_em_conversa: true }).texto, /essa entrada está desligada/);
  // O resumo: quem ela chama e com quem já conversa, separados.
  const r = d => aviso({ resumo: true, marca: 'RXSync', n: 5, entradas: { chat: 5 }, ...d }).texto;
  assert.match(r({ chama: 3, em_conversa: 2 }), /e eu chamo 3 deles, os que chegaram por uma entrada ligada\. Com 2 deles já estou em conversa, e não mando outra abertura\. Os próximos/);
  assert.match(r({ chama: 0, em_conversa: 1 }), /Todos ficaram registrados\. Com 1 deles já estou em conversa, e não mando outra abertura\. Os próximos/);
  assert.doesNotMatch(r({ chama: 5, em_conversa: 0 }), /já estou em conversa/);
});

caso('a ficha da AVX leva o telefone e o e-mail inteiros, e nunca diz que ela chama quando não chama (DEC-626)', () => {
  const ficha = d => aviso({ marca: 'AVX', entrada: 'formulario', nome: 'Bia', final: '0361', telefone: '5500934000361', email: 'bia@exemplo.com', frase: 'Quero a casa automatizada', ela_chama: false, ...d }).texto;
  for (const [m, t] of [['saiu', /já pediu para eu não escrever mais/], ['parado', /o parar tudo está ligado/], ['nao_responder', /na lista dos que eu não respondo/], ['desligada', /essa entrada está desligada/], ['outro', /não chamo essa pessoa sozinha/]]) {
    const x = ficha({ nao_chama: m, ela_chama: m === 'saiu', numero_fora: true }); assert.match(x, t); assert.match(x, /Telefone, \+55 00 93400-0361\. E-mail, bia@exemplo\.com\./); assert.doesNotMatch(x, /Já vou falar|Chamo|Deixou só|assim que ele voltar/, m);
  }
  assert.match(ficha({ ela_chama: true, vez: { gatilho: 'formulario.enviado', vezes: 1 } }), /\+55 00 93400-0361\..*Chamo no tom de concierge/);
  assert.match(ficha({ telefone: undefined, ela_chama: true }), /Deixou só o e-mail, bia@exemplo\.com/);
});
caso('muitas fichas da AVX: uma mensagem só, com os dados de cada uma, e o que ela faz com cada uma (DEC-626)', () => {
  const t = aviso({ marca: 'AVX', fichas: [
    { nome: 'Bia', telefone: '5500934000361', email: 'bia@exemplo.com', frase: 'f'.repeat(3000) + ' fim', situacao: 'chama', dados: { nome: 'Bia Exemplo', cidade: 'Itajaí/SC', assunto: 'outro' } },
    { nome: 'Caio', email: 'caio@exemplo.com', situacao: 'so_email', dados: { nome: 'Caio Exemplo' } }, { telefone: '5500934000362', frase: 'oi', situacao: 'saiu' }] }).texto;
  assert.match(t, /Mais estas 3/);
  assert.match(t, /1\) Nome, Bia Exemplo\. Telefone, \+55 00 93400-0361\. E-mail, bia@exemplo\.com\. Cidade, Itajaí\/SC\. Assunto, outro\. Escreveu "f+ fim"\. Eu chamo\./);
  assert.match(t, /2\) Nome, Caio Exemplo\. E-mail, caio@exemplo\.com\. Sem mensagem\. Só com o e-mail, eu não escrevo\./);
  assert.match(t, /3\) Telefone, \+55 00 93400-0362\. Escreveu "oi"\. Eu não escrevo, porque a pessoa já pediu/);
});

caso('a ficha da AVX vai inteira no aviso, sem o corte das outras entradas (DEC-626)', () => {
  const diz = entrada => aviso({ marca: 'AVX', entrada, nome: 'Bia', final: '0362', frase: 'casa '.repeat(500) + 'fim', ela_chama: true }).texto;
  assert.match(diz('formulario'), /casa fim"/); assert.doesNotMatch(diz('chat'), /fim"/);
});
console.log(`${n} casos do lead novo passaram.`);
