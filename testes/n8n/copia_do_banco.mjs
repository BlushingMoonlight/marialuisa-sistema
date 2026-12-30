// Teste: a cópia do banco (DEC-624, DEC-625; travas 1, 83 e 167). O trecho do Compose igual ao copia.sh, o copia.sh sem erro de escrita, e o que o 30 diz ao Jean.
// A cópia de verdade, com o Docker: testes/copia/docker.sh. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/copia_do_banco.mjs
import assert from 'node:assert/strict'; import fs from 'node:fs'; import { execFileSync } from 'node:child_process';
import { trecho, DESTINO } from '../../scripts/copia_compose.mjs';
const sh = fs.readFileSync('instalacao/copia.sh', 'utf8');
assert.equal(fs.readFileSync(DESTINO, 'utf8'), trecho(sh), 'o trecho não bate: node scripts/copia_compose.mjs --gravar');
execFileSync('sh', ['-n', 'instalacao/copia.sh']); execFileSync('bash', ['-n', 'testes/copia/docker.sh']);
// Os motivos do copia.sh são os da tabela (sql/359), e o 30 conhece todos.
const sql = fs.readFileSync('sql/359_registro_da_copia.sql', 'utf8');
const motivos = [...new Set([...sh.matchAll(/falhou ([a-z0-9_]+) "/g)].map(m => m[1]))].sort();
assert.deepEqual(motivos, /falha IN \('', ([^)]+)\)/.exec(sql)[1].split(', ').map(x => x.replace(/'/g, '')).sort());
const js = JSON.parse(fs.readFileSync('n8n/30 - Avisos - Avisar o Jean.json', 'utf8')).nodes.find(n => n.name === 'Montar o aviso').parameters.jsCode;
const aviso = (evento, detalhe) => { const no = d => ({ first: () => ({ json: d }), isExecuted: true });
  return JSON.stringify(new Function('$', '$input', '$json', '$execution', '$env', js)(() => no({ evento, detalhe, missao_id: '' }), no({}), {}, { id: '1' }, {})); };
const fila = (d, v) => 'juntas ' + JSON.stringify(['0b9f3c1e-2a4d-4e6f-8a1b-3c5d7e9f0a1b:0', { d, ...(v ? { v } : {}) }]);
assert.match(aviso('copia_com_problema', fila('atrasada 2912 0347 espaco')), /A cópia do meu banco está atrasada\. Falta espaço no servidor\. A última cópia boa é de 29\/12 às 03h47\. As conversas continuam normais\. Peça ao orquestrador para ver\./);
assert.match(aviso('copia_com_problema', 'prova 2912 0347'), /a prova da volta falhou, e ela pode não voltar\. A última cópia boa é de 29\/12/);
assert.match(aviso('copia_com_problema', 'parou 2912 0347 copia_ml'), /parou de rodar há mais de 6 horas\. A última/);
assert.match(aviso('copia_com_problema', 'sobrou 2912 0347'), /precisa ser apagado/);
assert.match(aviso('copia_com_problema', 'qualquer coisa'), /tem um problema\. As conversas/); assert.doesNotMatch(aviso('copia_com_problema', 'qualquer coisa'), /qualquer coisa/);
assert.match(aviso('copia_em_dia', ''), /está em dia de novo/); assert.match(aviso('copia_em_dia', fila('', { fora: 'das 14h02 às 14h31 de 22/12' })), /teve um problema das 14h02 às 14h31 de 22\/12 e já está em dia/);
for (const m of motivos) assert.match(aviso('copia_com_problema', 'atrasada 2912 0347 ' + m), /atrasada\. (A lista|Falta|A parte)/, m);
console.log('A cópia do banco: tudo certo.');
