// Teste: as entradas do site do RXSync no n8n (DEC-276). O 21, no modo "retomada", segue a regra da entrada (o cadastro
// que parou, a demonstração pedida, o mini teste e as boas-vindas), não a da retomada nem a do concierge; as boas-vindas
// não vendem nem retomam; o 30 avisa cada entrada pelo que a pessoa fez e diz quantas vezes ela escreve. Dados
// inventados. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/entradas_rxsync.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const nada = { isExecuted: false, first: () => ({ json: {} }) };
const rodar = (js, nos, entrada) => new Function('$', '$input', js)(n => nos[n] || nada, mk(entrada));
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w21 = ler('21 - Conversas - Responder'), w30 = ler('30 - Avisos - Avisar o Jean');

const montar = rm => JSON.stringify(rodar(no(w21, 'Montar o pedido').parameters.jsCode, {
  'Ler o contexto': mk({ c: { papel: 'prospeccao', negocio: 'rxsync', briefing: {}, contato: { tipo: 'pessoa', nome: 'Pessoa Inventada', estado: 'a_contatar' },
    conversa: [], manual: 'M', contato_id: 9, retomada: { numero: 1, ultimo: true, marca: 'RXSync', quando: 'hoje às 10h', gatilho: 'formulario.enviado',
      concierge: false, entrada: true, cliente: false, detalhe: {}, ...rm } }, materiais: [], conhecimento: null }),
  'Receber o pedido': mk({ modo: 'retomada', mensagem_id: '', relacao_id: '3', imagem: '', imagem_tipo: '' }) }, {})[0].json);

caso('o 21: cada entrada segue a regra dela, não a da retomada', () => {
  const d = montar({});
  assert.match(d, /UMA ENTRADA DO SITE DA RXSYNC \(DEC-276\): a pessoa pediu uma demonstração no site/);
  assert.match(d, /sobre o pedido de demonstração e faça só uma pergunta/);
  assert.match(d, /Siga a regra da entrada do site da RXSync/);
  assert.doesNotMatch(d, /UMA RETOMADA \(DEC-260\)|A FICHA DA AVX/);
  assert.match(montar({ gatilho: 'ficha.iniciada' }), /começou o cadastro do teste no site e parou no meio[\s\S]*se pode ajudar com o que faltou/);
  assert.match(montar({ gatilho: 'mini_teste.concluido' }), /fez o mini teste no site[\s\S]*como foi o teste/);
  assert.match(montar({ numero: 2, ultimo: false }), /Ela ainda não respondeu/);
});
caso('o 21: as boas-vindas, uma mensagem, sem venda e sem retomar', () => {
  const t = montar({ gatilho: 'ficha.concluida' });
  assert.match(t, /acabou de concluir o cadastro/); assert.doesNotMatch(t, /cliente nova/); assert.match(t, /Dê as boas-vindas/);
  assert.match(t, /Não venda, não fale de preço nem de plano/); assert.match(t, /Tarefa: as boas-vindas a quem concluiu o cadastro da RXSync/);
  assert.doesNotMatch(montar({ gatilho: 'ficha.concluida', numero: 2 }), /Ela ainda não respondeu/);
});
caso('o 21: sem a marca de entrada, a retomada e o concierge continuam', () => {
  assert.match(montar({ entrada: false }), /UMA RETOMADA \(DEC-260\)/);
  assert.match(montar({ entrada: false, concierge: true, marca: 'AVX' }), /A FICHA DA AVX/);
});

const aviso = d => rodar(no(w30, 'Montar o aviso').parameters.jsCode,
  { 'Receber o aviso': mk({ evento: 'retomada', missao_id: '', detalhe: JSON.stringify({ marca: 'RXSync', nome: 'Pessoa', final: '2981', espera: false, ...d }) }) },
  { nome: 'o atendimento da RXSync' })[0].json.texto;
caso('o 30: cada entrada pelo que a pessoa fez, e quantas vezes', () => {
  assert.match(aviso({ gatilho: 'formulario.enviado', vezes: 1 }), /Na RXSync, Pessoa, do número terminado em 2981, pediu uma demonstração no site agora\. Chamo já, na próxima meia hora, na janela, como o site promete, uma vez\. Para eu não chamar mais quem pede a demonstração, me diga desliga a demonstração do RXSync\./);
  assert.match(aviso({ gatilho: 'mini_teste.concluido', vezes: 3 }), /fez o mini teste no site agora\. Chamo já, na próxima meia hora, na janela, para saber como foi, e retomo uma vez, se a pessoa não responder/);
  assert.match(aviso({ gatilho: 'ficha.iniciada', vezes: 'x' }), /começou o cadastro no site e não terminou\. Chamo agora, na janela[\s\S]*mais uma vez 24 horas depois\. Para eu não chamar mais quem para o cadastro no meio, me diga desliga a ficha do RXSync/);
  assert.match(aviso({ gatilho: 'mini_teste.concluido', espera: true }), /espero essa conversa acabar/);
  // A AVX continua com o texto do concierge.
  assert.match(aviso({ marca: 'AVX', gatilho: 'formulario.enviado' }), /mandou a ficha do site/);
});
console.log(`As entradas do RXSync: ${n} casos certos.`);
