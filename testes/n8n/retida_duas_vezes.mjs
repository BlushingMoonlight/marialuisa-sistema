// Teste: a resposta que a Revisora reteve duas vezes (DEC-470, trava 142). O 17 separa o "solta a retida da escalada N"
// e o "responde a retida da escalada N: ..." do "libera a escalada N" e do "solta" sozinho; o "pode" vai ao 26 com a ação
// certa; o 26 aceita as duas ações e chama o 21 só no responder; o 30 mostra as duas respostas e as regras; o 24 e o 21
// levam a última retida; o 93 não lembra de novo 2 horas depois (DEC-626). Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/retida_duas_vezes.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)'), w26 = ler('26 - Conversas - Liberar contato');
const w30 = ler('30 - Avisos - Avisar o Jean'), w24 = ler('24 - Conversas - Revisar a resposta'), w21 = ler('21 - Conversas - Responder');
const w93 = ler('93 - API - Trabalhar eventos');
// Só o trecho da retida e do "libera" do "Ler a ordem", com o texto do Jean.
const js17 = no(w17, 'Ler a ordem').parameters.jsCode;
const trecho = js17.slice(js17.indexOf('const retida = texto.match('), js17.indexOf('const libera = texto.match('));
const lerRetida = texto => new Function('texto', trecho + 'return null;')(texto);

caso('o 17 entende a retida só com "retida" e o número da escalada', () => {
  assert.deepEqual(lerRetida('solta a retida da escalada 12')[0].json, { acao: 'liberar_contato', modo: 'soltar', escalada_id: '12', orientacao: '' });
  const r = lerRetida('responde a retida da escalada 7: o prazo é o do projeto')[0].json;
  assert.equal(r.modo, 'responder'); assert.equal(r.escalada_id, '7'); assert.equal(r.orientacao, 'o prazo é o do projeto');
  for (const t of ['solta', 'solta a escalada 4', 'libera a escalada 4, diga que eu ligo', 'solta a retida', 'pode soltar essa mensagem']) assert.equal(lerRetida(t), null, t);
  assert.ok(js17.indexOf('const retida = texto.match(') < js17.indexOf('const libera = texto.match('), 'antes do libera');
});
caso('o "pode" leva o modo ao banco e a ação certa ao 26', () => {
  assert.match(no(w17, 'Pedir para liberar o contato').parameters.query, /ml\.pedir_liberar_contato\(NULLIF\(\$1::text, ''\)::bigint, \$2, \$3\)/);
  const prep = no(w17, 'Preparar a ordem confirmada').parameters.jsCode;
  assert.match(prep, /c\.modo === 'soltar' \? 'soltar_retida' : c\.modo === 'responder' \? 'responder_retida' : 'liberar'/);
  const contar = o => new Function('$input', no(w17, 'Contar a liberação').parameters.jsCode)(mk({ o }))[0].json.texto;
  assert.match(contar({ ok: true, modo: 'soltar', escalada_id: 3 }), /Solto a resposta retida da escalada 3/);
  assert.match(contar({ ok: true, modo: 'responder', escalada_id: 3 }), /do meu jeito/);
  assert.match(contar({ ok: false, motivo: 'nao_e_retida', escalada_id: 3 }), /libera a escalada 3/);
});
caso('o 26 aceita soltar e responder, e só o responder chama o 21', () => {
  const prep = b => new Function('$input', no(w26, 'Preparar o pedido').parameters.jsCode)(mk({ de: 'projeto', pedido: JSON.stringify(b) }))[0].json;
  assert.equal(prep({ acao: 'soltar_retida', escalada_id: '3' }).acao, 'soltar_retida');
  assert.equal(prep({ acao: 'responder_retida', escalada_id: '3', orientacao: 'x' }).acao, 'responder_retida');
  assert.equal(prep({ acao: 'apagar' }).acao, '');
  const q = no(w26, 'Ver ou liberar').parameters.query;
  assert.match(q, /ml\.soltar_resposta_retida\(/); assert.match(q, /ml\.responder_retida\(/);
  assert.match(no(w26, 'Responder agora?').parameters.conditions.conditions[0].leftValue, /\['liberar', 'responder_retida'\]/);
});
caso('o 30 mostra as duas respostas, as regras, a espera das 2 horas e os comandos', () => {
  const js = no(w30, 'Montar o aviso').parameters.jsCode;
  assert.match(js, /pj\.espera_em_2h === true/); assert.match(js, /pj\.retido_antes/);
  assert.match(js, /solta a retida da escalada/); assert.match(js, /responde a retida da escalada/); assert.match(js, /motivoRetida/);
  // Na retida da prospecção, nunca a opção das palavras literais.
  const ramo = js.slice(js.indexOf('pj.espera_em_2h === true'), js.indexOf("    : ['Uma resposta minha não saiu'"));
  assert.doesNotMatch(ramo, /libera a escalada/); assert.match(ramo, /está sem resposta, esperando você/);
  assert.match(ramo, /pj\.lembrete === true/); assert.doesNotMatch(ramo, /espera curta|não precisa responder/);
});
caso('o 30 diz a frase do roteiro posta na fila, e que a escalada volta a esperar se o 22 a segurar (DEC-491, trava 143)', () => {
  const js = no(w30, 'Montar o aviso').parameters.jsCode;
  const ramo = js.slice(js.indexOf(': curto(pj.frase_roteiro, 300)\n'), js.indexOf('    : pj.espera_em_2h === true'));
  assert.ok(ramo.length > 50, 'o ramo da frase do roteiro');
  assert.match(ramo, /pus na fila a frase do roteiro que você aprovou/); assert.match(ramo, /pj\.retido_antes/); assert.match(ramo, /motivoRetida/);
  assert.match(ramo, /volta a esperar você/); assert.match(ramo, /lembrete do dia/); assert.doesNotMatch(ramo, /2 horas/);
  assert.doesNotMatch(ramo, /mandei a frase|libera a escalada|solta a retida|responde a retida/);
});
caso('o 24 e o 21 levam a última retida; o 93 não lembra de novo 2 horas depois (DEC-626)', () => {
  const r = new Function('$', '$input', no(w24, 'Devolver: reteve').parameters.jsCode)(
    x => ({ 'Decidir': mk({ falhas: ['sem_promessa'], avisar: true }), 'Receber a resposta': mk({ resposta: 'a segunda' }) })[x] || { isExecuted: false }, mk({}))[0].json;
  assert.equal(r.ultima, 'a segunda');
  assert.match(no(w21, 'Registrar a retida').parameters.query, /\$6, \$7\) AS q;/);
  assert.doesNotMatch(JSON.stringify(w93), /retidas_para_lembrar/);
});
console.log(`A resposta retida duas vezes: ${n} casos certos.`);
