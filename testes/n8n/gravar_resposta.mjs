// Teste: o nó "Gravar a resposta" do 21 (DEC-235). Com o material vazio, o "$33::bigint" falhava em toda resposta: o n8n
// escreve os valores no texto da consulta, e o Postgres recusa o "''::bigint" antes de o CASE escolher. E a resposta com
// vírgula, aspas e quebra de linha chega inteira no $3. E o "''::jsonb" da mesma pessoa e de como chegou (DEC-466): o
// $38 e o $39 vazios falhavam em toda resposta desde 16/12/2026, e a Maria parou de responder. E a Revisora voltou (DEC-236): o 21 chama o 24. Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/gravar_resposta.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const w21 = JSON.parse(fs.readFileSync('n8n/21 - Conversas - Responder.json', 'utf8'));
const no = nome => w21.nodes.find(x => x.name === nome);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const g = no('Gravar a resposta');
const RESPOSTA = 'Entendi, obrigada. Quem cuida da agenda, a recepção ou você? Pergunto porque o "fim do dia", à noite,\ncostuma ser corrido; o RXSync responde enquanto você atende.';
// Avalia a expressão do n8n ({{ ... }}) com o $json e o $() de um item inventado.
const avaliar = (expr, json) => {
  const corpo = expr.replace(/^=\{\{/, '').replace(/\}\}$/, '');
  const $ = nome => ({ first: () => ({ json: nome === 'Montar o pedido' ? { mensagem_id: 9, contato_id: 7 } : { reservar: '' } }) });
  return new Function('$', '$json', `return (${corpo});`)($, json);
};
caso('a resposta com vírgula, aspas e quebra de linha chega inteira no $3', () => {
  const p = avaliar(g.parameters.options.queryReplacement, { r: { resposta: RESPOSTA, preco: '', prazo: '', condicoes: '', estado: 'respondeu' } });
  assert.ok(Array.isArray(p), 'os parâmetros não vão numa lista');
  assert.equal(p[2], RESPOSTA);
  // Um valor por $N da consulta, nem mais nem menos.
  const maior = Math.max(...[...g.parameters.query.matchAll(/\$(\d+)/g)].map(x => Number(x[1])));
  assert.equal(p.length, maior, `a consulta usa até $${maior}, e a lista tem ${p.length}`);
  assert.ok(p.every(v => typeof v === 'string' || typeof v === 'number'), 'um parâmetro não é texto nem número');
});
caso('a resposta vazia (a IA não respondeu) também vai como texto, sem quebrar a lista', () => {
  const p = avaliar(g.parameters.options.queryReplacement, { r: { resposta: '', estado: 'respondeu' } });
  assert.equal(p[2], '');
});
caso('o material vazio não quebra a consulta: nada de "$33::bigint" (o n8n põe o valor no texto, DEC-235)', () => {
  // O n8n escreve cada valor na consulta antes de mandar ao Postgres: com o material vazio, o "''::bigint" falhava antes
  // de o CASE escolher, em toda resposta sem material ("invalid input syntax for type bigint").
  assert.ok(!/\$33::/.test(g.parameters.query), 'o material vai direto para bigint');
  assert.match(g.parameters.query, /substring\(\$33 from '\^\[0-9\]\{1,18\}\$'\)::bigint/);
});
caso('nenhum parâmetro que pode vir vazio vai direto para um tipo: nada de "$N::" fora o contato ($2), DEC-466', () => {
  // O n8n escreve o valor no texto: "''::jsonb" e "''::bigint" falham antes de o CASE escolher, em toda resposta. O que
  // pode vir vazio passa pelo NULLIF (ou pelo substring, no $33) antes do tipo.
  const diretos = [...g.parameters.query.matchAll(/(?<!NULLIF\()\$(\d+)::/g)].map(x => Number(x[1])).filter(n => n !== 2);
  assert.deepEqual(diretos, [], `parâmetros que vão direto para um tipo: ${diretos.map(n => '$' + n).join(', ')}`);
  assert.match(g.parameters.query, /ml\.mesma_pessoa_sugerir\(\$2::bigint, NULLIF\(\$38::text, ''\)::jsonb\)/);
  assert.match(g.parameters.query, /NULLIF\(\$39::text, ''\)::jsonb/);
});
caso('a Revisora voltou (DEC-236): o 21 chama o 24 depois de conferir a conversa', () => {
  const t = JSON.stringify(w21);
  assert.ok(t.includes('nome:24 - Conversas - Revisar a resposta'), 'o 21 não chama o 24');
  assert.ok(fs.existsSync('n8n/24 - Conversas - Revisar a resposta.json'), 'o 24 não está na pasta');
});
console.log(`\n${n} casos do "Gravar a resposta" passaram.`);
