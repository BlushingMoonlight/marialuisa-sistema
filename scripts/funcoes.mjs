// O estado das funções que o Jean liga e desliga (DEC-575): uma fonte só, o docs/funcoes.json, e as tabelas do
// docs/fluxo/negocios.md (seção 1.3) e do docs/produto/operar.md (seção 4) saem dela. O verificar.mjs confere que estão iguais e que toda
// função criada no sql/ está na fonte.
// Uso: node scripts/funcoes.mjs --gravar              (grava as duas tabelas)
//      node scripts/funcoes.mjs --atualizar <arquivo> (antes, põe o estado lido em produção: a lista [{ nome, ligado, mudado_em }] que a
//                                                      "Consultar os dados" devolve da consulta.touch_points, e a data de hoje)
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const FONTE = 'docs/funcoes.json';
export const DESTINOS = ['docs/fluxo/negocios.md', 'docs/produto/operar.md'];
const COMECO = '<!-- funcoes: gerado por scripts/funcoes.mjs -->', FIM = '<!-- funcoes: fim -->';
const RAIZ = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
const ler = (f) => fs.readFileSync(path.join(RAIZ, f), 'utf8');
const dia = (d) => new Intl.DateTimeFormat('pt-BR', { timeZone: 'America/Sao_Paulo', day: '2-digit', month: '2-digit', year: 'numeric' }).format(d);

const estado = (f) => (f.tipo === 'comando' ? 'pelo comando próprio' : f.tipo === 'saiu' ? 'saiu, não liga' : f.tipo === 'falta' ? 'não construída'
  : f.ligado ? `**ligada**${f.desde ? ` desde ${f.desde.slice(0, 5)}` : ''}` : 'desligada');
// O texto do operar.md não leva os links nem as seções do negocios.md.
const simples = (t) => t.replace(/\[[^\]]*\]\([^)]*\)/g, '').replace(/\s*\((?:,? ?|(?:seç(?:ão|ões)|o workflow) [^)]*|, seção [^)]*)\)/g, '');

export function tabela(destino, d) {
  const aviso = `Lido em produção em ${d.lido_em}. O estado de agora é o que ela responde a "touch points" no WhatsApp ou no Projeto.`;
  const linhas = destino.endsWith('operar.md')
    ? ['| Nome | O que liga | Estado | O que mandar |', '| --- | --- | --- | --- |', ...d.funcoes.map((f) => `| \`${f.nome}\` | ${simples(f.o_que)} | ${estado(f)} | ${
      f.comando || (f.tipo || f.nome === 'geral.lead_novo' ? 'nada' : `"${f.ligado ? 'desliga' : 'liga'} ${f.nome}"`)} |`)]
    : ['| Nome fixo | Empresa | O que liga | Estado | Notas |', '| --- | --- | --- | --- | --- |', ...d.funcoes.map((f) => `| \`${f.nome}\` | ${f.empresa} | ${f.o_que} | ${estado(f)} | ${f.nota || f.comando || ''} |`)];
  return `${COMECO}\n${aviso}\n\n${linhas.join('\n')}\n${FIM}`;
}
export function comTabela(destino, texto, d) {
  const a = texto.indexOf(COMECO), b = texto.indexOf(FIM);
  if (a < 0 || b < a) throw new Error(`${destino}: sem as marcas da tabela das funções`);
  return texto.slice(0, a) + tabela(destino, d) + texto.slice(b + FIM.length);
}
// As funções criadas no sql/ (menos as de teste e as que um arquivo seguinte apagou de vez, como a do painel de TV, DEC-613).
export function doSql() {
  const nomes = new Set();
  for (const f of fs.readdirSync(path.join(RAIZ, 'sql')).filter((x) => x.endsWith('.sql')).sort()) {
    for (const m of ler('sql/' + f).matchAll(/INSERT INTO ml\.touch_points \([\s\S]*?;\s*$/gm)) for (const n of m[0].matchAll(/\('((?:geral|jean|rxsync|avx)\.[a-z_]+)'/g)) nomes.add(n[1]);
    for (const m of ler('sql/' + f).matchAll(/^DELETE FROM ml\.touch_points WHERE nome = '([a-z._]+)';/gm)) nomes.delete(m[1]);
  }
  return nomes;
}
export function conferir() {
  const erros = [], d = JSON.parse(ler(FONTE)), tem = new Set(d.funcoes.map((f) => f.nome));
  if (tem.size !== d.funcoes.length) erros.push([FONTE, 'função repetida']);
  for (const n of doSql()) if (!tem.has(n)) erros.push([FONTE, `falta a função ${n}, criada no sql/`]);
  for (const f of DESTINOS) if (comTabela(f, ler(f), d) !== ler(f)) erros.push([f, 'a tabela das funções está diferente da fonte: rode node scripts/funcoes.mjs --gravar']);
  return erros;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [acao, arquivo] = process.argv.slice(2);
  const texto = ler(FONTE), d = JSON.parse(texto);
  if (acao === '--atualizar') {
    let lista = JSON.parse(fs.readFileSync(arquivo, 'utf8'));
    if (Array.isArray(lista) && lista[0] && Array.isArray(lista[0].resultado)) lista = lista[0].resultado;
    const prod = new Map(lista.map((x) => [x.nome, x]));
    for (const f of d.funcoes) {
      const p = prod.get(f.nome);
      if (!p) { console.error(`${f.nome}: não veio de produção; ficou como estava`); continue; }
      f.ligado = p.ligado === true;
      if (f.ligado) f.desde = dia(new Date(p.mudado_em)); else delete f.desde;
    }
    for (const n of prod.keys()) if (!n.startsWith('teste.') && !d.funcoes.some((f) => f.nome === n)) console.error(`${n}: está em produção e falta no ${FONTE}`);
    d.lido_em = dia(new Date());
    fs.writeFileSync(path.join(RAIZ, FONTE), `{\n  "descricao": ${JSON.stringify(d.descricao)},\n  "lido_em": "${d.lido_em}",\n  "funcoes": [\n${d.funcoes.map((f) => '    ' + JSON.stringify(f)).join(',\n')}\n  ]\n}\n`);
  }
  if (acao === '--gravar' || acao === '--atualizar') for (const f of DESTINOS) fs.writeFileSync(path.join(RAIZ, f), comTabela(f, ler(f), d));
  else { for (const [f, m] of conferir()) console.error(`${f}: ${m}`); }
}
