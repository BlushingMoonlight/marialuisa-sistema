// Teste: o "soltar" de uma retida para quem já saiu (DEC-372). O 17 conta ao Jean o motivo do banco em frase de gente,
// nunca "ok" nem o código. O banco devolve o motivo (testes/banco/155).
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/soltar_quem_saiu.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const w17 = JSON.parse(fs.readFileSync('n8n/17 - Comandos - Ordens do Jean (WhatsApp).json', 'utf8'));
const js = w17.nodes.find(x => x.name === 'Contar ao Jean').parameters.jsCode;
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
caso('cada motivo de quem já saiu tem a sua frase, sem o código', () => {
  for (const motivo of ['contato_saiu', 'contato_bloqueado', 'contato_nao_responder']) {
    const m = js.match(new RegExp(motivo + ": '([^']+)'"));
    assert.ok(m, 'sem frase para ' + motivo);
    assert.ok(!/_/.test(m[1]) && /^[A-ZÁÉÍÓÚ]/.test(m[1]) && m[1].length > 20, 'a frase de ' + motivo + ': ' + m[1]);
  }
});
caso('os outros motivos do soltar também viram frase', () => {
  for (const motivo of ['nao_esta_retida', 'conversa_andou', 'nao_sai_assim', 'conversa_segurada', 'nao_achei'])
    assert.match(js, new RegExp(motivo + ": '[A-ZÁÉÍÓÚ]"), 'sem frase para ' + motivo);
});
console.log(`\n${n} casos certos.`);
