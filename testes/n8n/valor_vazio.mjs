// Teste: o valor vazio nas consultas dos nós Postgres (DEC-498). O n8n escreve cada valor no texto da consulta antes de
// mandar ao Postgres: um "$N::bigint" (ou ::jsonb, ::integer, ::boolean, ::uuid, ::numeric) que recebe '' vira
// "''::bigint", e o Postgres recusa a consulta inteira ao montá-la, antes de o CASE escolher (o defeito do 21 em
// 16/12/2026, DEC-466, e o da DEC-235). Por isso todo "$N::tipo" passa pelo NULLIF($N::text, '') antes do tipo, menos o
// ::text (que aceita o vazio) e o contato ($2) do "Gravar a resposta" do 21, que o teste dele guarda. A ferramenta
// "Proteger" do 18 (a IA do Projeto) fica de fora: a consulta dela é fixa na trava 116 (scripts/regras_n8n.mjs).
// O ::text dentro do NULLIF é obrigatório (DEC-511): o n8n escreve o número e o verdadeiro/falso sem aspas, e em
// "NULLIF(1234, '')" o Postgres lê o '' como número e recusa a consulta. Foi o que parou o 90, o 91 e a consulta livre
// de 19 a 22/12/2026, depois da DEC-498.
// Sem banco (a Action "Conferir n8n e SQL"): só a regra no texto. Com o Postgres de teste (PGHOST, PGUSER e PGPASSWORD
// do administrador, como no ensaio): cria um banco com todos os sql/, põe '' em todos os $N de cada consulta, como o
// n8n faria, e pede ao Postgres o plano (EXPLAIN, que não roda nada): nenhuma pode cair por "invalid input syntax".
// node testes/n8n/valor_vazio.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import { execFileSync } from 'node:child_process';
let n = 0;
const caso = async (nome, f) => { await f(); n++; console.log('✅ ' + nome); };
const consultas = [];
for (const f of fs.readdirSync('n8n').filter(x => x.endsWith('.json')).sort()) {
  const w = JSON.parse(fs.readFileSync('n8n/' + f, 'utf8'));
  for (const no of w.nodes) {
    const q = no.parameters && no.parameters.query;
    if (no.type === 'n8n-nodes-base.postgres' && typeof q === 'string' && /\$\d/.test(q)) consultas.push({ wf: f.slice(0, 2), no: no.name, q });
  }
}

await caso('nenhum "$N::tipo" direto nas consultas, fora o ::text e o contato do 21 (o NULLIF antes do tipo)', () => {
  const diretos = [];
  for (const c of consultas) {
    for (const m of c.q.matchAll(/(?<!NULLIF\()\$(\d+)::(\w+)/g)) {
      if (m[2] === 'text') continue;
      if (c.wf === '21' && c.no === 'Gravar a resposta' && m[1] === '2') continue;
      diretos.push(`${c.wf} "${c.no}": $${m[1]}::${m[2]}`);
    }
  }
  assert.deepEqual(diretos, [], 'vão direto para um tipo:\n' + diretos.join('\n'));
  assert.ok(consultas.length > 100, 'achou poucas consultas: ' + consultas.length);
});

await caso('todo NULLIF de um valor do n8n passa pelo ::text (o número vem sem aspas, DEC-511)', () => {
  const sem = [];
  for (const c of consultas) for (const m of c.q.matchAll(/NULLIF\(\s*\$(\d+)\s*,/g)) sem.push(`${c.wf} "${c.no}": $${m[1]}`);
  assert.deepEqual(sem, [], 'NULLIF sem o ::text:\n' + sem.join('\n'));
});

await caso('os nós que o #282 apontou (17, 20, 24 e 70) protegidos', () => {
  const de = (wf, nome) => consultas.find(c => c.wf === wf && c.no === nome).q;
  assert.match(de('17', 'Guardar a ordem'), /NULLIF\(\$2::text, ''\)::jsonb/);
  assert.match(de('17', 'Preparar a prospecção'), /NULLIF\(\$1::text, ''\)::int\b/);
  assert.match(de('20', 'Decidir'), /NULLIF\(\$6::text, ''\)::jsonb/);
  assert.match(de('24', 'Registrar o veredito'), /NULLIF\(\$4::text, ''\)::integer/);
  assert.match(de('70', 'Escolher os leads'), /NULLIF\(\$6::text, ''\)::integer/);
});

if (process.env.PGHOST) {
  const { criarBanco, apagarBanco } = await import('../ensaio/motor.mjs');
  const banco = 'ml_ensaio_vazio';
  const cx = criarBanco(banco);
  try {
    for (const [nome, valor] of [['vazios', "''"], ['um número, sem aspas', '7'], ['verdadeiro, sem aspas', 'true']]) await caso(`com o Postgres de teste: todos os $N ${nome}, nenhuma consulta cai por "invalid input syntax" do vazio`, () => {
      const caidas = []; let fora = 0;
      for (const c of consultas) {
        // Como o n8n: o valor no texto. O '' cabe onde o texto cabe; o tipo errado cai já no plano.
        // O contato do 21 ($2) nunca vem vazio: vai com um número.
        // O $N comparado com '' é sempre texto no workflow (vem de um String() ou de um campo de texto).
        const texto = new Set([...c.q.matchAll(/\$(\d+)\s*(?:=|<>)\s*''/g)].map(x => x[1]));
        const sql = c.q.replace(/\$(\d+)(?![\d$])/g, (m, i) => (texto.has(i) && valor !== "''" ? `'${valor}'` : c.wf === '21' && c.no === 'Gravar a resposta' && i === '2' ? "'1'" : valor)).replace(/;(\s*(--[^\n]*)?\s*)*$/, '');
        try {
          execFileSync('psql', ['-h', cx.host, '-U', cx.usuario, '-d', cx.nome, '-v', 'ON_ERROR_STOP=1', '-q', '-X'],
            { input: `BEGIN;\nEXPLAIN ${sql};\nROLLBACK;\n`, env: { ...process.env, PGPASSWORD: cx.senha }, stdio: ['pipe', 'pipe', 'pipe'] });
        } catch (e) {
          const msg = String(e.stderr || '').split('\n').find(l => /ERROR/.test(l)) || '';
          // Só o vazio no tipo conta; o que o EXPLAIN não aceita (mais de um comando, um DO) fica de fora.
          if (!/invalid input syntax for type [^:]+: ""/.test(msg)) { fora++; continue; }
          caidas.push(`${c.wf} "${c.no}": ${msg.replace(/^.*ERROR:\s*/, '')}`);
        }
      }
      assert.deepEqual(caidas, [], 'caem:\n' + caidas.join('\n'));
      if (valor === "''") assert.ok(fora < consultas.length / 2, `o EXPLAIN não aceitou ${fora} de ${consultas.length} consultas`);
      console.log(`   (${consultas.length - fora} de ${consultas.length} consultas sem erro do vazio; as outras o EXPLAIN não aceita)`);
    });
  } finally { if (process.env.ENSAIO_GUARDAR !== '1') apagarBanco(banco); }
} else console.log('(sem PGHOST: a parte com o Postgres de teste não rodou)');
console.log(`\n${n} casos do valor vazio passaram.`);
