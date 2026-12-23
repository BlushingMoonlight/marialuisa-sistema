// Teste: a conferência que acusa a correção perdida ao recriar uma função do banco (scripts/versoes_das_funcoes.mjs, DEC-585). Funções inventadas.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/versoes_das_funcoes.mjs
import assert from 'node:assert/strict'; import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import { execFileSync } from 'node:child_process';
import { conferir, explicar, historia, lerSql, tipos } from '../../scripts/versoes_das_funcoes.mjs';
let n = 0; const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const fn = (corpo, args = 'p_contato bigint') => `CREATE OR REPLACE FUNCTION ml.exemplo(${args})\nRETURNS boolean\nLANGUAGE sql\nAS $fn$\n${corpo}\n$fn$;\n`;
const A = '  SELECT EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = p_contato AND k.ativo)';
const BLOQ = "\n    AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.contato = p_contato)";
const JANELA = '\n    AND ml.dentro_da_janela_inventada(p_contato, now())';
const arq = (nome, texto) => ({ nome, texto });
const v1 = arq('001_a.sql', fn(A + ';')), v2 = arq('002_b.sql', fn(A + BLOQ + ';')), v3 = arq('003_c.sql', fn(A.replace('k.ativo', 'k.ativo_na_marca') + BLOQ + ';'));
const que = (antes, novo) => conferir(antes, [novo]).achados.map(a => a.que);
caso('a função recriada da versão de hoje, com a mudança nova, passa', () => assert.deepEqual(que([v1, v2, v3], arq('004_d.sql', fn(A.replace('k.ativo', 'k.ativo_na_marca') + BLOQ + JANELA + ';'))), []));
caso('a que saiu da primeira versão é acusada: a correção sumiu e o texto antigo voltou', () => {
  assert.deepEqual(que([v1, v2], arq('004_d.sql', fn(A + JANELA + ';'))), ['sumiu']);
  const r = conferir([v1, v2, v3], [arq('004_d.sql', fn(A + JANELA + ';'))]).achados;
  assert.ok(r.some(a => a.que === 'voltou' && a.de === '002_b.sql' && a.hoje === '003_c.sql') && r.some(a => a.que === 'sumiu' && a.de === '002_b.sql'), JSON.stringify(r));
  assert.match(r.map(explicar).join('\n'), /Recrie a partir da versão de hoje[\s\S]*Sai de propósito: exemplo/);
});
caso('de propósito, com o motivo no cabeçalho, passa; sem o motivo, não', () => {
  assert.deepEqual(que([v1, v2], arq('004_d.sql', '-- Sai de propósito: exemplo — o bloqueio mudou de lugar.\n' + fn(A + JANELA + ';'))), []);
  assert.deepEqual(que([v1, v2], arq('004_d.sql', '-- Sai de propósito: exemplo — \n' + fn(A + JANELA + ';'))), ['sumiu']);
});
caso('a linha só mexida não conta como perdida', () => assert.deepEqual(que([v1, v2], arq('004_d.sql', fn(A + BLOQ.replace('b.contato = p_contato', 'b.contato = p_contato AND b.vale') + ';'))), []));
caso('o número menor que um que já entrou é acusado: em produção valeria a mais velha', () => assert.deepEqual(que([v1, arq('009_z.sql', fn(A + BLOQ + ';'))], arq('004_d.sql', fn(A + BLOQ + JANELA + ';'))), ['numero']));
caso('as funções do mesmo nome com outros parâmetros são outras', () => {
  assert.deepEqual(que([v1, v2], arq('004_d.sql', fn(A + ';', 'p_contato bigint, p_dia date DEFAULT NULL'))), []);
  assert.equal(tipos("p_a bigint, p_b timestamp with time zone DEFAULT now(), OUT x int, p_c numeric(10,2) = 0"), 'bigint, timestamptz, numeric(10,2)');
});
caso('a apagada sai da conta, e a citada num comentário não entra', () => {
  assert.equal(historia([v1, arq('002_b.sql', 'DROP FUNCTION IF EXISTS ml.exemplo(bigint);')]).size, 0);
  assert.equal(lerSql('-- CREATE OR REPLACE FUNCTION ml.exemplo(p bigint) AS $f$ x $f$\n').length, 0);
});
caso('os sql/ do repositório: todas as funções lidas, e a pasta com a versão que vale', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pasta-'));
  execFileSync('node', ['scripts/versoes_das_funcoes.mjs', '--pasta', dir]);
  assert.ok(fs.readdirSync(dir).length > 900); assert.match(fs.readFileSync(path.join(dir, 'fila_para_enviar.sql'), 'utf8'), /^-- ml\.fila_para_enviar\(.*\), do \d{3}_/);
  fs.rmSync(dir, { recursive: true });
});
console.log(`As versões das funções: ${n} casos certos.`);
