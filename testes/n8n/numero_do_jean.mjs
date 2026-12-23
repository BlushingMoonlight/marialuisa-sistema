// Teste: o número que o Jean passou para uma prospecção (DEC-501, trava 18). No 21, a "Ler o contexto" lê se o contato
// é um número que o Jean passou, e o pedido diz à IA que o número veio de uma indicação, não do Google, sem dizer de
// quem; nos outros contatos, nada muda. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/numero_do_jean.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import nodeCrypto from 'node:crypto';
globalThis.__crypto = nodeCrypto;
import { perigos, regrasDoGit } from '../../scripts/regras_n8n.mjs';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input) => new Function('$', '$input', js)($, $input);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w21 = ler('21 - Conversas - Responder');
const pedido = numero_do_jean => rodar(no(w21, 'Montar o pedido').parameters.jsCode, nome => ({
  'Ler o contexto': mk({ c: { papel: 'prospeccao', briefing: {}, contato: { tipo: 'empresa' }, conversa: [], manual: 'm', contato_id: 2 }, numero_do_jean }),
  'Receber o pedido': mk({ modo: 'responder', mensagem_id: '1' }) })[nome], mk({}))[0].json;

caso('o 21 lê se o número veio do Jean', () => {
  assert.match(no(w21, 'Ler o contexto').parameters.query, /ml\.numero_que_o_jean_passou\(NULLIF\(x\.c->>'contato_id', ''\)::bigint\) AS numero_do_jean,\n/);
});
caso('o pedido diz que veio de uma indicação, sem dizer de quem, e nunca do Google', () => {
  const p = pedido(true);
  assert.match(p.contexto, /De onde veio o número deste contato: de uma indicação, não do Google\./);
  assert.match(p.contexto, /sem dizer de quem e sem citar ninguém pelo nome; nunca diga que achou no Google/);
  assert.ok(!/Jean/.test(p.contexto.split('De onde veio')[1].split('\n')[0]), 'a linha cita o Jean');
});
caso('nos outros contatos, nada muda', () => {
  for (const v of [false, null, undefined, 'true']) assert.ok(!pedido(v).contexto.includes('De onde veio o número'), String(v));
});
caso('o 21 continua sem perigo', () => { assert.deepEqual(perigos(w21), []); assert.deepEqual(regrasDoGit(w21), []); });
console.log(`${n} casos certos.`);
