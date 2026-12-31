// Teste: a apresentação consertada e a pergunta simples nos workflows (DEC-517, trava 152). O 24 usa o texto que o servidor
// consertou e dá ao juiz os fatos, o manual e a origem; o 10 confere a mensagem do comando; o 17 e o 30 contam ao Jean.
// Dados inventados. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/apresentacao.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const nada = { isExecuted: false, first: () => ({ json: {} }), all: () => [] };
const rodar = (w, nome, nos, entrada) => new Function('$', '$input', no(w, nome).parameters.jsCode)(n => nos[n] || nada, mk(entrada))[0].json;
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w10 = ler('10 - Comandos - Criar missão'), w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)'), w21 = ler('21 - Conversas - Responder');
const w24 = ler('24 - Conversas - Revisar a resposta'), w30 = ler('30 - Avisos - Avisar o Jean');

caso('o 24 segue com o texto consertado: para o juiz, na saída e na retida', () => {
  const nos = { 'Receber a resposta': mk({ resposta: 'antes', conversa: '[]' }), 'Conferir as regras fixas': mk({ v: { texto: 'depois' } }), 'Decidir': mk({ falhas: ['longa'], avisar: true }) };
  assert.equal(rodar(w24, 'Devolver: passou', nos, {}).resposta, 'depois');
  assert.equal(rodar(w24, 'Devolver: reteve', nos, {}).ultima, 'depois');
  assert.match(rodar(w24, 'Montar o pedido do juiz', nos, { v: { texto: 'depois' }, j: {} }).pedido, /texto de terceiro>>\ndepois\n/);
  // Sem a conferência (a resposta vazia), o que chegou.
  assert.equal(rodar(w24, 'Devolver: passou', { 'Receber a resposta': mk({ resposta: 'antes' }) }, {}).resposta, 'antes');
});
caso('o juiz recebe os fatos oficiais, a origem e o manual do negócio', () => {
  const j = rodar(w24, 'Montar o pedido do juiz', { 'Receber a resposta': mk({ resposta: 'x', conversa: '[]' }) },
    { j: {}, permitido: { fatos: ['O site da RXSync, rxsync.com.br'], origem: 'A pessoa fez o teste no site da marca.', manual: '# Manual' } });
  assert.match(j.conhecimento, /Fatos oficiais[^\n]*\n- O site da RXSync, rxsync\.com\.br/);
  assert.match(j.contexto, /De onde este contato veio \(do banco, verdade\): A pessoa fez o teste/); assert.match(j.conhecimento, /O manual do negócio[^\n]*\n# Manual/);
});
caso('a reescrita não manda mais ela dizer que é uma assistente virtual', () => {
  const js = no(w24, 'Decidir').parameters.jsCode;
  assert.doesNotMatch(js, /uma pessoa: você é uma assistente virtual/); assert.match(js, /se_apresenta_ia: 'apresente-se só pelo nome e pela marca/);
  assert.match(js, /se_declara_ia: 'se a pessoa perguntou, de qualquer jeito[^']*mantenha a verdade/);
  // A declaração é estilo: depois das 2 reescritas, a verdade sai; nunca fica retida por isso.
  const d = t => rodar(w24, 'Decidir', { 'Receber a resposta': mk({ tentativa: t }), 'Conferir as regras fixas': mk({ v: { duras: [], estilo: ['se_declara_ia'], reescritas_max: 2 } }) }, {}).acao;
  assert.equal(d('0'), 'reescrever'); assert.equal(d('2'), 'passou');
});
caso('o 21 põe a resposta pronta inteira no lugar da retida', () => {
  const t = 'O Essencial é R$ 299 por mês e o Gestão Inteligente é R$ 599 por mês, os dois sem fidelidade. Antes tem 7 dias grátis, sem cartão, e a resposta não pode sair cortada no meio, por isso o limite do texto pronto é maior que o da espera curta';
  assert.equal(rodar(w21, 'Voltar à resposta', { 'Segurar a saída': mk({ r: { resposta: '', estado: 'respondeu' } }), 'Registrar a retida': mk({ q: { espera: t } }) }, {}).r.resposta, t);
});
caso('o 10 confere a mensagem do comando, e o 17 diz o ajuste e a recusa', () => {
  assert.match(no(w10, 'Criar a missão').parameters.query, /SELECT ml\.criar_missao_ou_agendar\(NULLIF\(\$1::text, ''\)::jsonb, NULLIF\(\$2::text, ''\)::jsonb, \$3\) AS r;$/);
  const js = no(w17, 'Contar ao Jean').parameters.jsCode;
  assert.match(js, /apresenta_como_ia: /); assert.match(js, /apresentacao_ajustada/);
});
const aviso = d => rodar(w30, 'Montar o aviso', { 'Receber o aviso': mk({ evento: 'resposta_retida', missao_id: '', detalhe: JSON.stringify(d) }) }, {}).texto;
caso('o 30: a pergunta simples respondida, a pessoa que espera e o lembrete', () => {
  const base = { marca: 'RXSync', nome: 'Clínica Inventada', final: '0000', frase: 'Que site?', motivo: 'nao_inventa' };
  const p = aviso({ ...base, resposta_pronta: 'O site da RXSync, rxsync.com.br' });
  assert.match(p, /perguntou "Que site\?"/); assert.match(p, /respondi com o texto pronto do manual, "O site da RXSync, rxsync\.com\.br"/); assert.doesNotMatch(p, /esperando você/);
  const e = aviso({ ...base, frase: 'integra com o meu sistema?', escalada: 5, retido: 'b', retido_antes: 'a', espera_em_2h: true });
  assert.match(e, /escreveu "integra com o meu sistema\?" e está sem resposta, esperando você\./); assert.match(e, /responde a retida da escalada 5/); assert.doesNotMatch(e, /vou confirmar|espera curta/);
  assert.match(aviso({ ...base, escalada: 5, retido: 'b', espera_em_2h: true, lembrete: true }), /^Lembrete, faz 2 horas\. .*ainda está sem resposta/);
});
console.log(`A apresentação e a pergunta simples: ${n} casos certos.`);
