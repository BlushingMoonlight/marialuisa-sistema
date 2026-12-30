// Teste: a conexão com o n8n testada antes do trabalho, e outra máquina quando ela falha (DEC-556). Sem rede de fora: um servidor
// local que responde, um que recusa, um que abre a porta e não fala. E as quatro Actions: os 4 jobs iguais, em fila, e nenhum
// passo que fala com o n8n antes do teste ou sem ele.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/conexao.mjs
import assert from 'node:assert/strict'; import fs from 'node:fs'; import http from 'node:http'; import net from 'node:net'; import os from 'node:os'; import path from 'node:path';
import { execFile } from 'node:child_process';
import { PASSO, tentar, testar } from '../../scripts/testar_conexao.mjs';
let n = 0;
const caso = async (nome, f) => { await f(); n++; console.log('✅ ' + nome); };
const ouvir = s => new Promise(ok => s.listen(0, '127.0.0.1', () => ok(s.address().port)));

await caso('qualquer resposta HTTP é conexão, também o 503', async () => {
  for (const status of [200, 404, 503]) {
    const s = http.createServer((q, r) => { r.statusCode = status; r.end(); }); const p = await ouvir(s);
    assert.equal((await tentar(`http://127.0.0.1:${p}/healthz`, 2000)).conectou, true, String(status)); s.close();
  }
});
await caso('a conexão aberta com a resposta lenta é conexão: quem espera é o trabalho', async () => {
  const s = http.createServer(() => {}); const p = await ouvir(s);
  assert.deepEqual(await tentar(`http://127.0.0.1:${p}/`, 300), { conectou: true, etapa: 'segura' }); s.closeAllConnections(); s.close();
});
await caso('a porta recusada e a conexão segura que nunca vem não são conexão, e desiste no tempo', async () => {
  const s = net.createServer(() => {}); const p = await ouvir(s);
  assert.deepEqual(await tentar(`https://127.0.0.1:${p}/`, 300), { conectou: false, etapa: 'porta' });
  s.close();
  const f = net.createServer(); const livre = await ouvir(f); await new Promise(x => f.close(x));
  const antes = Date.now();
  assert.equal((await testar(`http://127.0.0.1:${livre}/`, { tentativas: 3, limiteMs: 300, esperaMs: 10 })).conectou, false);
  assert.ok(Date.now() - antes < 3000);
});
await caso('o que o job grava: sim e nao; só o último job fica vermelho, e o log não mostra o endereço', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'conexao-')), saida = path.join(dir, 'saida');
  const rodar = (url, job) => new Promise(ok => { fs.writeFileSync(saida, '');
    // O proxy de fora do teste não entra; o IP da máquina é só um extra e pode não vir.
    execFile('node', ['scripts/testar_conexao.mjs'], { env: { PATH: process.env.PATH, N8N_URL: url, GITHUB_JOB: job, GITHUB_OUTPUT: saida } },
      (e, out) => ok({ codigo: e ? e.code : 0, out, gravou: fs.readFileSync(saida, 'utf8') })); });
  const s = http.createServer((q, r) => r.end('ok')); const p = await ouvir(s);
  assert.deepEqual({ ...(await rodar(`http://127.0.0.1:${p}`, 'vigiar')), out: '' }, { codigo: 0, out: '', gravou: 'conectou=sim\n' });
  await new Promise(x => s.close(x));
  const um = await rodar(`http://127.0.0.1:${p}`, 'vigiar_3'), quatro = await rodar(`http://127.0.0.1:${p}`, 'vigiar_4');
  assert.deepEqual([um.codigo, um.gravou, quatro.codigo, quatro.gravou], [0, 'conectou=nao\n', 1, 'conectou=nao\n']);
  assert.match(quatro.out, /^::error title=Sem conexão/); for (const x of [um, quatro]) assert.ok(!x.out.includes('127.0.0.1:' + p));
  // Sem o segredo, ou com ele torto: passa ao trabalho, que fica vermelho pelo motivo certo, e não como falha de conexão.
  for (const url of ['', 'torto']) { const r = await rodar(url, 'vigiar_4'); assert.deepEqual([r.codigo, r.gravou], [0, 'conectou=sim\n']); assert.ok(!r.out.includes('torto')); }
  for (const f of ['publicar_n8n', 'backup_n8n', 'vigiar_n8n', 'conferir_no_ar']) assert.match(fs.readFileSync(`scripts/${f}.mjs`, 'utf8'), /^\s*exigirConfig\(\);/m, f);
});

for (const [arquivo, job] of [['publicar', 'publicar'], ['backup', 'copiar'], ['vigiar', 'vigiar'], ['no-ar', 'conferir']]) await caso(`${arquivo}.yml: 4 máquinas, em fila, e nada antes do teste`, () => {
  const y = fs.readFileSync(`.github/workflows/${arquivo}.yml`, 'utf8'), [topo, tudo] = y.split('\njobs:\n');
  // O "avisar" do no-ar (DEC-626) não é uma máquina: só manda o e-mail, depois delas (testes/n8n/no_ar.mjs).
  const resto = arquivo === 'no-ar' ? tudo.split('\n  # O e-mail de emergência (DEC-626)')[0] + '\n' : tudo;
  assert.match(topo, /\nconcurrency:\n/, 'a fila é da rodada inteira, e não de cada job'); assert.doesNotMatch(resto, /^    concurrency:/m);
  assert.deepEqual([...resto.matchAll(/^  ([a-z0-9_-]+):$/gm)].map(m => m[1]), [job, job + '_2', job + '_3', job + '_4']);
  const tempo = /^    timeout-minutes: \d+$/m.exec(resto)[0];
  for (let i = 2; i <= 4; i++) { const antes = i === 2 ? job : `${job}_${i - 1}`;
    assert.ok(resto.includes(`  ${job}_${i}:\n    needs: ${antes}\n    if: \${{ needs.${antes}.outputs.conectou == 'nao' }}\n    runs-on: ubuntu-latest\n${tempo}\n    outputs: *saidas\n    env: *ambiente\n    steps: *passos\n`), job + '_' + i); }
  assert.ok(resto.includes('    outputs: &saidas\n      conectou: ${{ steps.conexao.outputs.conectou }}\n    env: &ambiente\n')); assert.match(resto, /^    if: .*github\.ref == 'refs\/heads\/main'/m);
  const passos = resto.split('    steps: &passos\n')[1].split(`\n  ${job}_2:\n`)[0].split(/^      - /m).slice(1);
  const k = passos.findIndex(p => p.startsWith(`name: ${PASSO}\n        id: conexao\n        run: node scripts/testar_conexao.mjs\n`));
  assert.equal(k, 2); for (const p of passos.slice(0, k)) assert.match(p, /^uses: actions\/(checkout|setup-node)@/);
  // Os dois últimos da cópia dependem do que o passo de copiar gravou, que só roda com a conexão.
  for (const p of passos.slice(k + 1)) { assert.doesNotMatch(p, /continue-on-error|always\(\)/); if (/^        if: steps\.copia\.outputs\.(copiou|reprovou) == 'sim'$/m.test(p)) continue;
    assert.match(p, /^        if: \$\{\{ (?:!cancelled\(\) && )?steps\.conexao\.outputs\.conectou == 'sim'(?: && [^|]+)? \}\}$/m, p.split('\n')[0]); }
});
await caso('o 34 conhece a falha pelo nome do passo', () => assert.ok(fs.readFileSync('n8n/34 - Avisos - Vigiar as rotinas do GitHub.json', 'utf8').includes(`const PASSO = '${PASSO}';`)));
console.log(`A conexão com o n8n: ${n} casos certos.`);
