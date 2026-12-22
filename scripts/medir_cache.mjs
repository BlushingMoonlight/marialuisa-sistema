// Mede o cache de prompt nos pedidos à IA que os ensaios gravaram (DEC-330, ADR 0017). Sem banco e sem API: lê o
// arquivo JSONL que o ensaio grava com ENSAIO_PEDIDOS=<arquivo> (testes/ensaio/LEIA-ME.md) e conta, para cada quem
// pede (o workflow que chamou o 06 e o papel, ou o workflow do Batch), quantas chamadas teriam o prefixo no cache.
//
// O prefixo é o que o cache da Anthropic lê: o modelo, o esquema e os blocos das instruções até o último ponto de
// cache, inclusive. Um prefixo igual a um já pedido antes (em qualquer workflow, com o mesmo modelo) é uma leitura
// (0,05 da entrada no Claude Opus e no Claude Sonnet 5.5 e 5.6, 0,1 nos outros); o primeiro é uma escrita (1,25); abaixo de 512 tokens não há cache (1,0). As instruções depois do
// ponto pagam 1,0 sempre. A conta é só da parte das instruções (o pedido com a conversa é igual antes e depois) e os
// tokens são estimados (letras / 3,5); o ensaio roda em minutos, então a validade de 5 minutos do cache não conta aqui.
// A OpenAI faz o cache sozinha e não entra na conta; aparece só o número de chamadas.
//
// Como rodar: node scripts/medir_cache.mjs <pedidos.jsonl> [<outro.jsonl> ...]
//   ou, para comparar: node scripts/medir_cache.mjs --antes a.jsonl [...] --depois b.jsonl [...]
import fs from 'node:fs';

const MINIMO = 512, ESCRITA = 1.25;
const leitura = modelo => (/^claude-(opus|sonnet)-5-[56]/.test(String(modelo)) ? 0.05 : 0.1);
const tokens = t => Math.round(String(t || '').length / 3.5);

function ler(arquivos) {
  return arquivos.flatMap(a => fs.readFileSync(a, 'utf8').split('\n').filter(Boolean).map(l => JSON.parse(l)));
}

function medir(pedidos) {
  const vistos = new Set(), grupos = new Map(), openai = new Map();
  for (const p of pedidos) {
    const quem = p.batch ? p.workflow + ' (Batch)' : (p.chamador || p.workflow) + (p.papel ? ' / ' + p.papel : '');
    if (p.empresa !== 'anthropic') { openai.set(quem, (openai.get(quem) || 0) + 1); continue; }
    const blocos = Array.isArray(p.system) ? p.system : [];
    const ult = blocos.map(b => !!(b && b.cache_control)).lastIndexOf(true);
    const fixo = blocos.slice(0, ult + 1).map(b => b.text).join('\n') + JSON.stringify(p.esquema || null);
    const resto = blocos.slice(ult + 1).map(b => b.text).join('\n');
    const tf = ult >= 0 ? tokens(fixo) : 0, tr = tokens(resto) + (ult >= 0 ? 0 : tokens(fixo));
    const chave = p.modelo + '\u0000' + fixo;
    let custo = tf + tr, acerto = false;
    if (ult >= 0 && tf >= MINIMO) {
      acerto = vistos.has(chave);
      custo = (acerto ? leitura(p.modelo) : ESCRITA) * tf + tr;
      vistos.add(chave);
    }
    const g = grupos.get(quem) || { chamadas: 0, acertos: 0, fixo: 0, resto: 0, custo: 0, semCache: 0 };
    g.chamadas++; g.acertos += acerto ? 1 : 0; g.fixo += tf; g.resto += tr; g.custo += custo; g.semCache += tf + tr;
    grupos.set(quem, g);
  }
  return { grupos, openai };
}

const pct = (a, b) => (b ? Math.round((100 * a) / b) + '%' : '-');
function linhas(r) {
  const out = [];
  let t = { chamadas: 0, acertos: 0, custo: 0, semCache: 0 };
  for (const [quem, g] of [...r.grupos].sort((a, b) => b[1].semCache - a[1].semCache)) {
    out.push({ quem, ...g });
    for (const k of Object.keys(t)) t[k] += g[k];
  }
  return { out, t };
}

const args = process.argv.slice(2);
if (!args.length) { console.error('Uso: node scripts/medir_cache.mjs <pedidos.jsonl> ... | --antes a.jsonl --depois b.jsonl'); process.exit(2); }
if (args[0] === '--antes') {
  const i = args.indexOf('--depois');
  const A = linhas(medir(ler(args.slice(1, i)))), D = linhas(medir(ler(args.slice(i + 1))));
  const todos = [...new Set([...A.out.map(x => x.quem), ...D.out.map(x => x.quem)])];
  console.log('| Quem pede | Chamadas | Acertos antes | Acertos depois | Instruções (tokens/chamada) | Custo antes | Custo depois |');
  console.log('|---|---:|---:|---:|---:|---:|---:|');
  for (const q of todos) {
    const a = A.out.find(x => x.quem === q) || {}, d = D.out.find(x => x.quem === q) || {};
    const ch = d.chamadas || a.chamadas || 0;
    console.log(`| ${q} | ${ch} | ${a.acertos ?? '-'} | ${d.acertos ?? '-'} | ${Math.round((d.semCache || a.semCache || 0) / (ch || 1))} | ${pct(a.custo, a.semCache)} | ${pct(d.custo, d.semCache)} |`);
  }
  console.log(`| **Total** | ${D.t.chamadas} | ${A.t.acertos} | ${D.t.acertos} | ${Math.round(D.t.semCache / (D.t.chamadas || 1))} | ${pct(A.t.custo, A.t.semCache)} | ${pct(D.t.custo, D.t.semCache)} |`);
  console.log('\nCusto: o das instruções com o cache, sobre o mesmo sem cache (100%). Estimativa sobre os ensaios, sem a API.');
} else {
  const r = medir(ler(args)), { out, t } = linhas(r);
  console.log('| Quem pede | Chamadas | Acertos | Fixo (tokens/chamada) | Variável (tokens/chamada) | Custo |');
  console.log('|---|---:|---:|---:|---:|---:|');
  for (const g of out) console.log(`| ${g.quem} | ${g.chamadas} | ${g.acertos} | ${Math.round(g.fixo / g.chamadas)} | ${Math.round(g.resto / g.chamadas)} | ${pct(g.custo, g.semCache)} |`);
  console.log(`| **Total** | ${t.chamadas} | ${t.acertos} | | | ${pct(t.custo, t.semCache)} |`);
  if (r.openai.size) console.log('\nNa OpenAI (cache automático, fora da conta): ' + [...r.openai].map(([q, n]) => q + ': ' + n).join('; ') + '.');
}
