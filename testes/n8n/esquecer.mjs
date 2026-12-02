// Teste: "esquece o fulano" (DEC-142). No 17, a ordem espera o "pode" com o que vai ser apagado, e a confirmada vai ao
// 54 só com o código; no 54, o pedido do 17 é sempre "apagar", e o do Projeto avisa o Jean com o código; o 54 é o único
// comando novo com "Available in MCP". Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/esquecer.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { perigos } from '../../scripts/regras_n8n.mjs';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input) => new Function('$', '$input', js)($, $input);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)'), w54 = ler('54 - Secretária - Esquecer alguém');
const instr = mk({ esperando: null, descartadas: 0, estado: { missoes: [] } });
caso('o 17: "esquecer" espera o "pode"', () => {
  const r = rodar(no(w17, 'Entender a ordem').parameters.jsCode, nome => ({ 'Ler as instruções': instr, 'Ler a ordem': mk({ texto: 'esquece o Paulo' }) })[nome],
    mk({ ok: true, r: { comando: 'esquecer', campos: '{"contato_id": 12}', resposta: '' } }))[0].json;
  assert.equal(r.acao, 'pendente'); assert.equal(r.comando, 'esquecer');
  const sem = rodar(no(w17, 'Entender a ordem').parameters.jsCode, nome => ({ 'Ler as instruções': instr, 'Ler a ordem': mk({ texto: 'esquece ele' }) })[nome],
    mk({ ok: true, r: { comando: 'esquecer', campos: '{}', resposta: '' } }))[0].json;
  assert.equal(sem.acao, 'responder');
});
caso('o 17: o "pode" mostra o que vai ser apagado', () => {
  const o = { ok: true, codigo: '123456', nao_responder: true, agradecer: false, mensagem: '',
    previa: { nome: 'Paulo', final: '0701', missoes: ['o orçamento das placas'], mensagens: 12, combinados: 1, recados: 0, fichas: 0, pareceres: 1 } };
  const t = rodar(no(w17, 'Pedir o pode').parameters.jsCode, nome => ({ 'Ler as instruções': instr })[nome], mk({ o, comando: 'esquecer', campos: '{}' }))[0].json.texto;
  assert.match(t, /^Esqueço Paulo \(final 0701\), o orçamento das placas\. Encerro a conversa sem agradecer e apago agora 12 mensagens, o que foi combinado e o parecer que cita essa pessoa, e ponho o número na lista dos que eu não respondo\. Isso não volta\. Pode\?$/);
  assert.ok(!t.includes('123456'), 'o código foi ao texto');
  const rec = rodar(no(w17, 'Pedir o pode').parameters.jsCode, nome => ({ 'Ler as instruções': instr })[nome], mk({ o: { ok: false, motivo: 'agradecer_e_nao_responder' }, comando: 'esquecer', campos: '{}' }))[0].json.texto;
  assert.match(rec, /eu não agradeço/);
});
caso('o 17: a ordem confirmada vai ao 54 só com o código', () => {
  const r = rodar(no(w17, 'Preparar a ordem confirmada').parameters.jsCode, () => null, mk({ o: { ok: true, comando: 'esquecer', campos: { contato_id: 12 }, codigo: '123456' } }))[0].json;
  assert.deepEqual(r, { comando: '54', pedido: JSON.stringify({ acao: 'apagar', codigo: '123456' }) });
  assert.ok(w17.nodes.some(x => x.name === 'Rodar o 54 (Esquecer alguém)' && x.parameters.workflowId.value === 'nome:54 - Secretária - Esquecer alguém'));
});
caso('o 54: pelo 17, sempre "apagar"; pelo Projeto, "ver" ou "apagar"', () => {
  const js = no(w54, 'Preparar o pedido').parameters.jsCode;
  assert.equal(rodar(js, () => null, mk({ pedido: JSON.stringify({ acao: 'ver', codigo: '123456' }) }))[0].json.acao, 'apagar');
  const p = rodar(js, () => null, mk({ body: { acao: 'ver', contato_id: '12', nao_responder: true } }))[0].json;
  assert.equal(p.acao, 'ver'); assert.equal(p.origem, 'projeto'); assert.equal(JSON.parse(p.campos).nao_responder, true); assert.equal(JSON.parse(p.campos).origem, 'projeto');
});
caso('o 54: o aviso do Projeto leva o que vai ser apagado e o código, e o 30 deixa os dígitos', () => {
  const r = { ok: true, codigo: '654321', agradecer: false, nao_responder: false, previa: { nome: 'Paulo', final: '0701', missoes: [], mensagens: 3 } };
  const a = rodar(no(w54, 'Montar o aviso').parameters.jsCode, nome => ({ 'Preparar o pedido': mk({ acao: 'ver', origem: 'projeto' }) })[nome], mk({ r }))[0].json;
  assert.equal(a.evento, 'esquecer_pedido');
  const t = rodar(no(ler('30 - Avisos - Avisar o Jean'), 'Montar o aviso').parameters.jsCode, nome => ({ 'Receber o aviso': mk({ evento: a.evento, missao_id: '', detalhe: a.detalhe }) })[nome], mk({}))[0].json.texto;
  assert.match(t, /^O código é 654321/); assert.match(t, /esquecer Paulo \(final 0701\)/); assert.match(t, /apago agora 3 mensagens/);
  // Com muitas missões, o código continua lá (vem primeiro) e o aviso cabe.
  const muitas = { ...r, previa: { ...r.previa, missoes: Array.from({ length: 9 }, (_, i) => 'a missão de teste número ' + i + ' ' + 'x'.repeat(120)) } };
  const a2 = rodar(no(w54, 'Montar o aviso').parameters.jsCode, nome => ({ 'Preparar o pedido': mk({ acao: 'ver', origem: 'projeto' }) })[nome], mk({ r: muitas }))[0].json;
  const t2 = rodar(no(ler('30 - Avisos - Avisar o Jean'), 'Montar o aviso').parameters.jsCode, nome => ({ 'Receber o aviso': mk({ evento: a2.evento, missao_id: '', detalhe: a2.detalhe }) })[nome], mk({}))[0].json.texto;
  assert.match(t2, /^O código é 654321/); assert.match(t2, /mais 6/); assert.match(t2, /Isso não volta/);
});
caso('o 54: a quem chamou volta só o resultado, sem o código', () => {
  const r = rodar(no(w54, 'Devolver só o resultado').parameters.jsCode, nome => ({ 'Ver ou apagar': mk({ r: { ok: true, codigo: '654321', previa: { nome: 'Paulo' } } }) })[nome], mk({}))[0].json;
  assert.deepEqual(r, { ok: true, motivo: '' });
  assert.deepEqual(w54.connections['Avisar o Jean?'].main[1], [{ node: 'Devolver só o resultado', type: 'main', index: 0 }]);
});
caso('o 54: "Available in MCP" vale; fora da lista, não', () => {
  assert.equal(w54.settings.availableInMCP, true);
  assert.ok(!perigos(w54).some(x => /Available in MCP/.test(x)));
  assert.ok(perigos({ ...w54, name: '55 - Secretária - Outro' }).some(x => /Available in MCP/.test(x)));
});
console.log(`Esquecer: ${n} casos certos.`);
