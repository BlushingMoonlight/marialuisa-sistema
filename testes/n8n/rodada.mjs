// Teste: a rodada diária (DEC-299, trava 88). O risco é pelo caminho (na dúvida, alto); uma linha nova com dinheiro,
// dado pessoal ou trava sobe para alto; o que ela nunca toca (os testes, a CI, as travas, os travados, o SQL) e o que
// está fora das pastas permitidas barram o PR; e o verificar.mjs barra, num PR de verdade do ramo "rodada/", o que mexe
// fora da lista ou diz um risco menor. Dados inventados. Roda na Action "Conferir n8n e SQL" e no computador:
// node testes/n8n/rodada.mjs
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { classificar, lista, conferir } from '../../scripts/rodada.mjs';
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const L = lista();
const c = (arquivos, novo = {}) => classificar(arquivos, (a) => novo[a] || '', L);

caso('a lista confere, e a rodada faz no máximo 3 Merges sozinha por dia', () => {
  assert.deepEqual(conferir(), []);
  assert.ok(L.merges_por_dia <= 3);
});

caso('o texto de manual e o plano, sem dinheiro, são baixo risco', () => {
  assert.equal(c(['manuais/secretaria.md'], { 'manuais/secretaria.md': 'Cumprimente pelo nome e seja breve.' }).risco, 'baixo');
  assert.equal(c(['manuais/papeis/maria.md', 'docs/planos/exemplo.md']).risco, 'baixo');
});

caso('na dúvida, alto: workflow, manual de venda, instruções do Projeto e o fluxo', () => {
  for (const a of ['n8n/31 - Avisos - Resumo.json', 'manuais/vendas.md', 'manuais/negocio_avx.md', 'manuais/projeto.md', 'docs/fluxo/negocios.md', 'docs/vendas/x.md', 'docs/novo.md']) {
    assert.equal(c([a]).risco, 'alto', a);
  }
});

caso('uma linha nova com preço, desconto, dado pessoal, apagar ou trava sobe o baixo para alto', () => {
  for (const t of ['O plano custa R$ 99.', 'Dê 10% de desconto.', 'Peça o CPF.', 'Pode apagar o contato.', 'Mude o touch point.', 'Abra uma exceção.']) {
    assert.equal(c(['manuais/secretaria.md'], { 'manuais/secretaria.md': t }).risco, 'alto', t);
  }
});

caso('o que ela nunca toca barra o PR: os testes, a régua, a CI, as travas, os travados, o SQL e os scripts', () => {
  for (const a of ['testes/regua/casos.json', 'testes/banco/01_x.sql', '.github/workflows/verificar.yml', 'docs/travas.md', 'scripts/rodada.json',
    'scripts/travados.json', 'manuais/papeis/revisora.md', 'docs/fluxo/empresa.md', 'sql/200_x.sql', 'n8n/78 - Empresa - Trabalho do dia.json', 'docs/decisoes.md']) {
    const r = c([a]);
    assert.equal(r.risco, 'proibido', a);
    assert.deepEqual(r.nunca, [a], a);
  }
});

caso('o que está fora das pastas permitidas barra o PR: os workflows de conferência e de comando', () => {
  for (const a of ['n8n/22 - Conversas - Enviar.json', 'n8n/24 - Conversas - Revisar a resposta.json', 'n8n/17 - Comandos - Ordens do Jean (WhatsApp).json',
    'n8n/94 - API - Avisar a saída.json', 'n8n/21 - Conversas - Responder.json', 'index.html']) {
    const r = c([a]);
    assert.equal(r.risco, 'proibido', a);
    assert.deepEqual(r.fora, [a], a);
  }
  assert.equal(c([]).risco, 'alto', 'o PR vazio não é baixo');
});

caso('o verificar.mjs barra o PR da rodada fora da lista e o risco dito menor, e deixa o baixo certo passar', () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'rodada-'));
  try {
    execFileSync('git', ['clone', '-q', '--no-hardlinks', '.', tmp]);
    // O clone parte do que está escrito agora, não só do último commit.
    const novos = execFileSync('git', ['ls-files', '-mo', '--exclude-standard'], { encoding: 'utf8' }).split('\n').filter((f) => f && fs.existsSync(f));
    for (const f of novos) { fs.mkdirSync(path.dirname(path.join(tmp, f)), { recursive: true }); fs.copyFileSync(f, path.join(tmp, f)); }
    execFileSync('git', ['-C', tmp, 'add', '-A']);
    const g = (...a) => execFileSync('git', ['-C', tmp, ...a], { encoding: 'utf8' }).trim();
    g('-c', 'user.name=teste', '-c', 'user.email=teste@exemplo.invalid', 'commit', '-q', '-am', 'base', '--allow-empty');
    const base = g('rev-parse', 'HEAD');
    const verificar = (corpo) => spawnSync('node', ['scripts/verificar.mjs'], { cwd: tmp, encoding: 'utf8',
      env: { ...process.env, BASE_SHA: base, PR_TITULO: 'Rodada: o tom da secretária', PR_RAMO: 'rodada/2026-12-07-tom', PR_CORPO: corpo, GITHUB_ACTIONS: '' } });
    const commit = (f, txt) => { fs.appendFileSync(path.join(tmp, f), txt); g('-c', 'user.name=teste', '-c', 'user.email=teste@exemplo.invalid', 'commit', '-q', '-am', 'x'); };
    commit('manuais/secretaria.md', '\nSeja breve na despedida.\n');
    let r = verificar('Rodada diária\n\nRisco: baixo\n');
    assert.equal(r.status, 0, r.stderr);
    r = verificar('Rodada diária\n\nsem o risco\n');
    assert.notEqual(r.status, 0); assert.match(r.stderr, /não diz "Risco: baixo"/);
    commit('manuais/vendas.md', '\nResponda curto.\n');
    r = verificar('Rodada diária\n\nRisco: baixo\n');
    assert.notEqual(r.status, 0); assert.match(r.stderr, /diz baixo, e a lista diz alto/);
    assert.equal(verificar('Rodada diária\n\nRisco: alto\n').status, 0);
    commit('docs/travas.md', '\n');
    r = verificar('Rodada diária\n\nRisco: alto\n');
    assert.notEqual(r.status, 0); assert.match(r.stderr, /nunca toca: docs\/travas\.md/);
    // A descrição que se diz da rodada fora do ramo dela.
    r = spawnSync('node', ['scripts/verificar.mjs'], { cwd: tmp, encoding: 'utf8', env: { ...process.env, BASE_SHA: '', PR_RAMO: 'claude/outro', PR_CORPO: 'Rodada diária\nRisco: baixo', GITHUB_ACTIONS: '' } });
    assert.match(r.stderr, /o ramo não começa com "rodada\/"/);
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
});

console.log(`${n} casos da rodada passaram.`);
