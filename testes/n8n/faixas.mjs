// Teste: as faixas de número dos workflows (DEC-255). O conferir_n8n.mjs recusa o workflow cuja área no nome não é a da
// faixa e o da faixa 90 a 99 (API) com "Available in MCP" (a API nunca é MCP, ADR 0014). Monta uma pasta temporária
// com uma cópia de um workflow que existe e roda o conferidor nela.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/faixas.mjs
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
const base = JSON.parse(fs.readFileSync('n8n/30 - Avisos - Avisar o Jean.json', 'utf8'));
let n = 0;
const conferir = (nome, ajuste) => {
  const d = fs.mkdtempSync(path.join(os.tmpdir(), 'faixas-'));
  const w = structuredClone(base); w.name = nome; w.id = 'teste' + n; w.settings = { ...w.settings }; ajuste?.(w);
  fs.writeFileSync(path.join(d, nome + '.json'), JSON.stringify(w));
  const r = spawnSync('node', ['scripts/conferir_n8n.mjs', '--pasta', d], { encoding: 'utf8' });
  fs.rmSync(d, { recursive: true });
  return r.stdout + r.stderr;
};
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

caso('a área errada para a faixa é recusada', () => {
  assert.match(conferir('90 - Empresa - Receber eventos'), /faixa "API", não "Empresa"/);
});
caso('a faixa 90 com "Available in MCP" é recusada', () => {
  assert.match(conferir('91 - API - Receber conhecimento', w => { w.settings.availableInMCP = true; }), /MCP/);
});
caso('a faixa 90 certa e sem MCP não leva erro de faixa', () => {
  const s = conferir('92 - API - Consultar leads', w => { w.settings.availableInMCP = false; });
  assert.match(s, /^OK /m);
});
console.log(`faixas: ${n} casos certos.`);
