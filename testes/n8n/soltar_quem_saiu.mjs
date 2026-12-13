// Teste: o "pode" ao aviso da retida de quem já saiu (DEC-371), pelo caminho de verdade do 17: a ordem confirmada vira
// o pedido do 12, o "Ver o resultado" busca o registro pelo nome da ação (soltar_mensagem, não pausar_missao) e o
// "Contar ao Jean" diz o motivo em frase de gente. O banco devolve o motivo e o registro (testes/banco/155).
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/soltar_quem_saiu.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const w17 = JSON.parse(fs.readFileSync('n8n/17 - Comandos - Ordens do Jean (WhatsApp).json', 'utf8'));
const no = nome => w17.nodes.find(x => x.name === nome).parameters;
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

// A ordem confirmada vira o comando e o pedido.
const preparar = o => new Function('$input', no('Preparar a ordem confirmada').jsCode)(mk({ o }))[0].json;
// O nome que o "Ver o resultado" procura no registro.
const expr = no('Ver o resultado').options.queryReplacement.replace(/^=\{\{\s*/, '').replace(/\s*\}\}$/, '');
const buscar = ponto => new Function('$', '$json', 'return ' + expr)(() => mk(ponto), {})[1];
// O que o Jean lê.
const contar = (ponto, r) => new Function('$', '$input', no('Contar ao Jean').jsCode)(
  nome => mk(nome === 'Ver o resultado' ? { r } : ponto), mk({ e: {} }))[0].json.texto;

caso('o soltar busca o registro como soltar_mensagem', () => {
  const p = preparar({ comando: 'soltar_mensagem', campos: { missao_id: 7, mensagem_id: 9 } });
  assert.equal(p.comando, '12');
  assert.equal(buscar({ ponto: 1, ...p }), 'soltar_mensagem');
});
caso('o tirar a marca, o trocar o briefing e o soltar a conversa, pelo nome da ação; o retomar e o encerrar, como antes', () => {
  for (const a of ['tirar_marca', 'trocar_briefing', 'soltar_conversa'])
    assert.equal(buscar({ ponto: 1, comando: '12', pedido: JSON.stringify({ missao_id: 7, acao: a }) }), a);
  for (const o of ['retomar_missao', 'encerrar_missao'])
    assert.equal(buscar({ ponto: 1, ...preparar({ comando: o, campos: { missao_id: 7 } }) }), 'pausar_missao');
  assert.equal(buscar({ ponto: 1, comando: '13', pedido: '{}' }), 'parar_tudo');
  assert.equal(buscar({ ponto: 1, comando: '12', pedido: 'quebrado' }), 'pausar_missao');
});
caso('quem já saiu: o Jean lê o motivo em frase de gente, nunca o "não achei o registro" nem o código', () => {
  const p = { ponto: 1, ...preparar({ comando: 'soltar_mensagem', campos: { missao_id: 7, mensagem_id: 9 } }) };
  for (const motivo of ['contato_saiu', 'contato_bloqueado', 'contato_nao_responder']) {
    const t = contar(p, { comando: 'soltar_mensagem', feito: false, motivo });
    assert.ok(!/_/.test(t) && !/registro/.test(t) && /^[A-ZÁÉÍÓÚ]/.test(t), motivo + ': ' + t);
  }
  assert.match(contar(p, { comando: 'soltar_mensagem', feito: false, motivo: 'contato_saiu' }), /pediu para sair/);
});
console.log(`\n${n} casos certos.`);
