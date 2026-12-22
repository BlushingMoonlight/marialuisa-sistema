// Teste: a operação (a revisão de 02/12/2026, DEC-144). A cópia diária volta os workflows chamados e o de erro para o
// nome (publicar, copiar e conferir dá OK); o 01 avisa com o banco fora, uma vez; guardar o progresso das
// execuções é perigo. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/operacao.mjs
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { resolverNomes, nomesDeVolta, trocarPorMarcador, chamaASiMesmo } from '../../scripts/n8n_api.mjs';
import { perigos } from '../../scripts/regras_n8n.mjs';
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const arquivos = fs.readdirSync('n8n').filter(f => f.endsWith('.json'));
const todos = arquivos.map(f => JSON.parse(fs.readFileSync(path.join('n8n', f), 'utf8')));
const vivos = todos.map((w, i) => ({ id: 'id' + i, name: w.name }));

caso('publicar, copiar e conferir: a cópia volta tudo para o nome, e o conferir_n8n.mjs passa', () => {
  const pasta = fs.mkdtempSync(path.join(os.tmpdir(), 'copia-'));
  for (const [i, w] of todos.entries()) {
    const noAr = resolverNomes(w, vivos);
    assert.ok(!JSON.stringify(noAr).includes('"nome:'), 'a publicação deixou um nome: ' + w.name);
    const volta = trocarPorMarcador(nomesDeVolta({ ...noAr, id: w.id }, vivos));
    assert.deepEqual(volta.settings, w.settings, w.name);
    assert.deepEqual(volta.nodes, w.nodes, w.name);
    fs.writeFileSync(path.join(pasta, arquivos[i]), JSON.stringify(volta, null, 2) + '\n');
  }
  execFileSync('node', ['scripts/conferir_n8n.mjs', '--pasta', pasta], { stdio: 'pipe' });
});
caso('o workflow que chama a si mesmo (o 24) é criado na primeira vez e ganha o próprio id logo depois, na mesma passada (DEC-237)', () => {
  const w24 = todos.find(x => x.name.startsWith('24 '));
  const semEle = vivos.filter(v => v.name !== w24.name);
  assert.ok(chamaASiMesmo(w24, semEle)); assert.ok(!chamaASiMesmo(w24, vivos));
  assert.throws(() => resolverNomes(w24, semEle), /não existe/);
  const primeira = resolverNomes(w24, semEle, true);
  const proprio = primeira.nodes.filter(n => n.parameters?.workflowId?.cachedResultName === w24.name);
  assert.ok(proprio.length >= 1 && proprio.every(n => n.parameters.workflowId.value === ''));
  assert.ok(!JSON.stringify(primeira).includes('"nome:'));
  assert.match(fs.readFileSync('scripts/publicar_n8n.mjs', 'utf8'), /chamaASiMesmo\(lido, vivos\)/);
});
caso('guardar o progresso das execuções é perigo', () => {
  const w = todos.find(x => x.name.startsWith('21 '));
  assert.ok(perigos({ ...w, settings: { ...w.settings, saveExecutionProgress: true } }).some(x => /progresso/.test(x)));
  assert.ok(!perigos(w).some(x => /progresso/.test(x)));
});
caso('o 01: com o banco fora, avisa uma vez; a falha do 30 nunca chama o 30, vai por e-mail', () => {
  const w01 = todos.find(x => x.name.startsWith('01 '));
  const js = w01.nodes.find(x => x.name === 'Decidir o aviso').parameters.jsCode;
  const mk = o => ({ first: () => ({ json: o }) });
  const estatico = {};
  const rodar = (entrada, wf) => new Function('$', '$input', '$getWorkflowStaticData', js)(nome => ({ 'Montar a falha': mk({ workflow_nome: wf, tipo: 'Erro' }) })[nome], mk(entrada), () => estatico)[0].json;
  assert.equal(rodar({ error: { message: 'banco fora' } }, '22 - Conversas - Enviar').avisar, true);
  assert.equal(rodar({ error: { message: 'banco fora' } }, '22 - Conversas - Enviar').avisar, false);
  estatico.banco_fora_em -= 3700000;
  assert.equal(rodar({ error: { message: 'banco fora' } }, '20 - Conversas - Receber mensagem').avisar, false, 'repetiu depois de uma hora');
  estatico.banco_fora_em -= 86400000;
  assert.equal(rodar({ error: { message: 'banco fora' } }, '20 - Conversas - Receber mensagem').avisar, true);
  assert.equal(rodar({ r: { nova: true } }, '21 - Conversas - Responder').avisar, true);
  assert.equal(rodar({ r: { nova: false } }, '21 - Conversas - Responder').avisar, false);
  assert.equal(rodar({ r: { nova: true } }, '30 - Avisos - Avisar o Jean').avisar, false);
  // A do 30 vai direto por e-mail (DEC-402): na falha nova e, com o banco fora, uma vez (DEC-536).
  assert.equal(rodar({ r: { nova: true } }, '30 - Avisos - Avisar o Jean').por_email, true);
  assert.equal(rodar({ r: { nova: false } }, '30 - Avisos - Avisar o Jean').por_email, undefined);
  assert.equal(rodar({ r: { nova: true } }, '21 - Conversas - Responder').por_email, undefined);
  estatico.banco_fora_em -= 86500000;
  const fora = rodar({ error: { message: 'banco fora' } }, '30 - Avisos - Avisar o Jean');
  assert.equal(fora.por_email, true); assert.equal(fora.avisar, false); assert.equal(fora.banco_fora, true);
  assert.equal(rodar({ error: { message: 'banco fora' } }, '30 - Avisos - Avisar o Jean').por_email, undefined);
  assert.equal(w01.nodes.find(x => x.name === 'Gravar a falha').onError, 'continueRegularOutput');
});
caso('o vigia, a publicação e a cópia só rodam na main', () => {
  for (const y of ['vigiar', 'publicar', 'backup']) assert.match(fs.readFileSync(`.github/workflows/${y}.yml`, 'utf8'), /github\.ref == 'refs\/heads\/main'/, y);
  const v = fs.readFileSync('scripts/vigiar_n8n.mjs', 'utf8');
  assert.match(v, /ultimaPublicacaoVerde/); assert.match(v, /Sumiu do n8n/); assert.match(v, /lista de workflows vazia[^\n]*process\.exit\(1\)/);
  // As regras do git desligam sempre; só o "usa o banco" espera a publicação.
  assert.ok(v.indexOf('if (regras.length) { await desligar') < v.indexOf('!publicacaoOk) { vermelho'), 'as regras do git dependem da publicação');
  const b = fs.readFileSync('scripts/backup_n8n.mjs', 'utf8');
  assert.ok(!/unlinkSync/.test(b), 'a cópia ainda apaga arquivo'); assert.match(b, /nomesDeVolta/);
});
console.log(`Operação: ${n} casos certos.`);
