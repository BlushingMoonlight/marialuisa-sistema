// Teste: o nome que é rótulo nunca vira nome no aviso, e a marca sai uma vez (DEC-449, trava 134). O caso de 16/12/2026,
// com dados inventados: um lead da RXSync sem nome, no atendimento da RXSync, com o nome fixo do banco ("Quem deixou o
// telefone...") ou o "Quem" sozinho. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/nome_rotulo.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input) => new Function('$', '$input', js)($, $input);
const w30 = ler('30 - Avisos - Avisar o Jean');
const js = no(w30, 'Montar o aviso').parameters.jsCode;
const aviso = (evento, detalhe, contexto, nome, missao = '7') => rodar(js, n => ({ 'Receber o aviso': mk({ evento, missao_id: missao, detalhe: JSON.stringify(detalhe) }) })[n],
  mk({ nome, contexto }))[0].json;
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

caso('o "virou lead" sem nome: uma pessoa, e a marca uma vez', () => {
  for (const nm of ['Quem', 'Quem deixou o telefone no site da RXSync', '']) {
    const r = aviso('lead', { marca: 'RXSync', nome: nm, final: '0000', frase: 'Quero contratar' }, {}, 'o atendimento da RXSync');
    assert.match(r.texto, /^No atendimento da RXSync, uma pessoa, do número terminado em 0000, quer seguir com você e virou lead\./, r.texto);
    assert.doesNotMatch(r.texto, /Quem|na RXSync, na RXSync|RXSync, na RXSync/);
  }
});

caso('o "virou lead" com o nome do contexto que é rótulo: uma pessoa', () => {
  const r = aviso('lead', { marca: 'RXSync', final: '0000' }, { nome: 'Quem', marca: 'RXSync', final: '0000', conhecida: false }, 'o atendimento da RXSync');
  assert.match(r.texto, /^No atendimento da RXSync, uma pessoa, do número terminado em 0000, quer seguir/, r.texto);
});

caso('o "respondeu agora" sem nome: a marca uma vez, uma pessoa', () => {
  const r = aviso('contato_respondeu', { marca: 'RXSync', nome: 'Quem', final: '0000', contato: 77 }, {}, 'o atendimento da RXSync');
  assert.match(r.texto, /^Na RXSync, uma pessoa, do número terminado em 0000, respondeu agora\./, r.texto);
  assert.doesNotMatch(r.texto, /Quem/);
});

caso('a empresa conhecida vem com o artigo certo', () => {
  const r = aviso('lead', { marca: 'RXSync', nome: 'Quem', final: '0000' }, { empresa: 'Consultório Inventado', conhecida: false }, 'o atendimento da RXSync');
  assert.match(r.texto, /^No atendimento da RXSync, uma pessoa, do Consultório Inventado, do número terminado em 0000, quer seguir/, r.texto);
});

caso('o nome de verdade fica, e a missão que não diz a marca mantém a marca', () => {
  const r = aviso('lead', { marca: 'RXSync', nome: 'Ana Inventada', final: '0000' }, {}, 'a prospecção de clínicas');
  assert.match(r.texto, /^Na prospecção de clínicas, na RXSync, a Ana Inventada, do número terminado em 0000, quer seguir/, r.texto);
});

caso('os outros avisos de um contato: a marca uma vez e sem o rótulo', () => {
  const ctx = { nome: 'Quem deixou o telefone no site da RXSync', marca: 'RXSync', final: '0000', conhecida: false };
  for (const [ev, d] of [['precisa_do_jean', { marca: 'RXSync', nome: 'Quem', final: '0000' }], ['escalada', null], ['voltou_a_escrever', { contato: 77 }]]) {
    const r = rodar(js, nn => ({ 'Receber o aviso': mk({ evento: ev, missao_id: '7', detalhe: d ? JSON.stringify(d) : 'escalada 12 c-1a2b3c4d (preco)' }) })[nn],
      mk({ nome: 'o atendimento da RXSync', contexto: ctx }))[0].json;
    assert.doesNotMatch(r.texto, /Quem|RXSync, na RXSync/, ev + ': ' + r.texto);
  }
});
caso('o nome em outro alfabeto fica (não é rótulo)', () => {
  for (const nm of ['Иван', '李明', 'محمد']) {
    const r = aviso('lead', { marca: 'RXSync', nome: nm, final: '0000' }, {}, 'o atendimento da RXSync');
    assert.ok(r.texto.includes(nm), nm + ': ' + r.texto);
    assert.doesNotMatch(r.texto, /uma pessoa/);
  }
});
console.log(n + ' casos');
