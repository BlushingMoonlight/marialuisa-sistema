// Teste: o Jean grava o e-mail de um contato pelo WhatsApp (DEC-474, sql/232). O 17 reconhece a frase ("o e-mail da
// escalada N é ..." e "e-mail do contato N, ..."), vai direto ao banco (sem o "pode": não manda nada a ninguém) e conta
// o que fez sem o nome nem o número do contato.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/email_do_contato.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const w17 = JSON.parse(fs.readFileSync('n8n/17 - Comandos - Ordens do Jean (WhatsApp).json', 'utf8'));
const no = nome => { const x = w17.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], item: { json: o }, isExecuted: true });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const lerOrdem = texto => new Function('$', '$input', no('Ler a ordem').parameters.jsCode)(() => null, mk({ texto, tipo: 'texto', encaminhado: 'false' }))[0].json;
const contar = o => new Function('$', '$input', no('Contar o e-mail do contato').parameters.jsCode)(() => null, mk({ o }))[0].json.texto;

caso('o 17: as frases do e-mail viram a ordem, sem a IA', () => {
  assert.deepEqual(lerOrdem('o e-mail da escalada 4 é fulana@exemplo.com.br'), { acao: 'email_do_contato', ref: 'escalada', id: '4', email: 'fulana@exemplo.com.br' });
  assert.deepEqual(lerOrdem('E-mail do contato 12: Fulana@exemplo.com.br.'), { acao: 'email_do_contato', ref: 'contato', id: '12', email: 'Fulana@exemplo.com.br' });
  assert.deepEqual(lerOrdem('grava o email da escalada nº 7, fulana@exemplo.com'), { acao: 'email_do_contato', ref: 'escalada', id: '7', email: 'fulana@exemplo.com' });
  // O que não é a frase vai ao caminho de sempre.
  assert.equal(lerOrdem('manda um e-mail para a escalada 4').acao, 'ia');
  assert.equal(lerOrdem('o e-mail da escalada 4 é fulana@exemplo.com.br e o outro é x@exemplo.com').acao, 'ia');
  assert.equal(lerOrdem('libera a escalada 4, o e-mail é fulana@exemplo.com.br').acao, 'liberar_contato');
});
caso('o 17: direto ao banco e de volta ao Jean', () => {
  const c = w17.connections;
  assert.ok(c['Seguir com a ordem'].main[0].some(x => x.node === 'E-mail do contato?'));
  assert.equal(no('E-mail do contato?').parameters.conditions.conditions[0].leftValue, "={{ $json.acao === 'email_do_contato' }}");
  assert.deepEqual(c['E-mail do contato?'].main.map(x => x.map(y => y.node)), [['Gravar o e-mail do contato'], []]);
  assert.match(no('Gravar o e-mail do contato').parameters.query, /SELECT ml\.email_do_contato_pelo_jean\(\$1, \$2, \$3\) AS o;$/);
  assert.deepEqual(c['Gravar o e-mail do contato'].main[0].map(x => x.node), ['Contar o e-mail do contato']);
  assert.deepEqual(c['Contar o e-mail do contato'].main[0].map(x => x.node), ['Tirar os sinais']);
  assert.match(no('Anotar que rodou bem').parameters.options.queryReplacement, /Contar o e-mail do contato/);
});
caso('o 17: conta o que fez, sem o nome nem o número', () => {
  assert.match(contar({ ok: true, trocou: false, apelido: 'c-0123abcd', email: 'fulana@exemplo.com.br' }), /^Gravei no cadastro desse contato \(c-0123abcd\) o e-mail fulana@exemplo\.com\.br, informado por você/);
  assert.match(contar({ ok: true, trocou: true, apelido: 'x', email: 'a@exemplo.com' }), /^Troquei o e-mail desse contato por a@exemplo\.com/);
  // Para que serve de verdade: reconhecer a mesma pessoa no site; nada sai a ninguém, e nada do "libera".
  const g = contar({ ok: true, apelido: 'c-0123abcd', email: 'fulana@exemplo.com.br' });
  assert.match(g, /Não mando nada a ele.*reconhecer essa pessoa se ela deixar o mesmo e-mail no site/);
  assert.doesNotMatch(g, /libera/i);
  assert.match(contar({ ok: true, ja_estava: true }), /já estava gravado/);
  assert.match(contar({ ok: false, motivo: 'email_invalido' }), /não parece certo/);
  assert.match(contar({ ok: false, motivo: 'pediu_para_sair' }), /pediu para sair/);
  assert.match(contar({}), /Não consegui/);
});
console.log(`O e-mail do contato: ${n} casos certos.`);
