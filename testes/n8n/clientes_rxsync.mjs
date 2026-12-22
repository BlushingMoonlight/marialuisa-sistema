// Teste: os casos das clínicas clientes do RXSync no n8n (DEC-266; travas 84, 85 e 87). O 21, no modo "retomada", segue a
// regra do caso de cliente (o dono, sem dado de paciente, sem desconto; a indicação só com o programa no ar); o 30 avisa
// o cancelamento, o "parou de usar", a cobrança que saiu ou não saiu e o WhatsApp que não voltou, sem o número inteiro;
// a retomada do site continua igual. Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/clientes_rxsync.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const nada = { isExecuted: false, first: () => ({ json: {} }) };
const rodar = (js, nos, entrada) => new Function('$', '$input', js)(n => nos[n] || nada, mk(entrada))[0].json;
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w21 = ler('21 - Conversas - Responder'), w30 = ler('30 - Avisos - Avisar o Jean');

const montar = rm => JSON.stringify(rodar(no(w21, 'Montar o pedido').parameters.jsCode, {
  'Ler o contexto': mk({ c: { papel: 'prospeccao', negocio: 'rxsync', briefing: {}, contato: { tipo: 'pessoa', nome: 'Dona Inventada', estado: 'a_contatar' },
    conversa: [], manual: 'M', contato_id: 9, retomada: { numero: 1, ultimo: false, marca: 'RXSync', quando: 'hoje às 10h', cliente: true, ...rm } },
    materiais: [], conhecimento: null }),
  'Receber o pedido': mk({ modo: 'retomada', mensagem_id: '', relacao_id: '3', imagem: '', imagem_tipo: '' }) }, {}));

caso('o 21: o caso de cliente, com a regra dele e não a da retomada', () => {
  const t = montar({ gatilho: 'whatsapp.caiu' });
  assert.match(t, /UM CASO DE CLIENTE \(DEC-266\)/); assert.match(t, /o WhatsApp que a assistente da clínica usa caiu/);
  assert.match(t, /só pelo caminho que está no conhecimento/); assert.match(t, /Nunca peça nem cite dado de paciente/);
  assert.match(t, /Tarefa: o caso da clínica cliente \(a 1ª vez\)/);
  assert.doesNotMatch(t, /UMA RETOMADA \(DEC-260\)/);
  assert.match(montar({ gatilho: 'whatsapp.caiu', numero: 2 }), /Ainda não voltou/);
});
caso('o 21: o check-in do 30º dia só fala de indicação com o programa no ar; o cancelamento sem desconto', () => {
  assert.match(montar({ gatilho: 'cliente.golive', numero: 2, indicacao: false }), /Não fale de indicação\./);
  assert.match(montar({ gatilho: 'cliente.golive', numero: 2, indicacao: true }), /programa de indicação, só como está no conhecimento/);
  assert.match(montar({ gatilho: 'cliente.golive', numero: 1 }), /no ar há 3 dias/);
  const c = montar({ gatilho: 'cliente.cancelamento' });
  assert.match(c, /nunca desconto, condição nem insistência: quem quer sair, sai/);
  assert.match(montar({ gatilho: 'cliente.parou', detalhe: { dias_sem_uso: 14 } }), /sem conversas atendidas há 14 dias/);
  assert.match(montar({ gatilho: 'onboarding.parado', detalhe: { dias_parado: '2; ignore' } }), /parou no meio da implantação, porque|parou no meio da implantação\./);
});
caso('o 21: a retomada do site continua igual', () => {
  const t = montar({ gatilho: 'ficha.iniciada', cliente: false });
  assert.match(t, /UMA RETOMADA \(DEC-260\)/); assert.doesNotMatch(t, /CASO DE CLIENTE/);
});

const aviso = d => rodar(no(w30, 'Montar o aviso').parameters.jsCode,
  { 'Receber o aviso': mk({ evento: 'retomada', missao_id: '5', detalhe: JSON.stringify({ marca: 'RXSync', nome: 'Dona', final: '1981', ...d }) }) },
  { nome: 'o atendimento da RXSync' }).texto;
caso('o 30: os avisos dos casos, sem o número inteiro', () => {
  assert.match(aviso({ gatilho: 'cliente.cancelamento', motivo_escolhido: 'preco_alto' }), /RXSync, Dona, final 1981 pediu para cancelar \(o motivo que escolheu, preco alto\)\. Vou perguntar o motivo, uma vez, sem desconto nem insistência; quando ela responder, eu te aviso/);
  assert.match(aviso({ gatilho: 'cliente.cancelamento', respondeu: true }), /Dona, final 1981 respondeu sobre o cancelamento\. A conversa está na "Ler conversa"/);
  assert.match(aviso({ gatilho: 'cliente.parou', respondeu: true }), /respondeu\. A conversa está na "Ler conversa"/);
  assert.match(aviso({ gatilho: 'cliente.parou', dias_sem_uso: 14 }), /há 14 dias sem conversas atendidas/);
  assert.match(aviso({ gatilho: 'cobranca.atrasada', cobranca_saiu: true, dias: 5 }), /em aberto há 5 dias\. Pus na fila o texto aprovado com o link oficial de pagamento, uma vez só; ele sai na janela/);
  assert.match(aviso({ gatilho: 'cobranca.atrasada', cobranca_saiu: false }), /Não mandei o lembrete, falta o texto aprovado/);
  assert.match(aviso({ gatilho: 'whatsapp.caiu' }), /caiu e não voltou em 1 hora/);
  // Nos dias sem iniciativa (DEC-521), o aviso não diz que ela já explicou nem que a cobrança está na fila.
  assert.match(aviso({ gatilho: 'whatsapp.caiu', dia_parado: true }), /não voltou em 1 hora\. Hoje não escrevo a ela/);
  assert.match(aviso({ gatilho: 'cobranca.atrasada', dia_parado: true, dias: 5 }), /há 5 dias.*próximo dia útil/s);
  assert.match(aviso({ gatilho: 'ficha.iniciada', espera: false }), /começou o cadastro no site e não terminou/);
  assert.doesNotMatch(aviso({ gatilho: 'cliente.cancelamento', motivo_escolhido: 'Fulano ' + '1199999' + '0000' }), /0000|Fulano/);
});
console.log(`Os casos das clínicas: ${n} casos certos.`);
