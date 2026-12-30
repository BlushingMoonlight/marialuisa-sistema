// O texto cru das instruções do Projeto: o manuais/projeto.md a partir da linha "---", sem Markdown (sem #, sem
// negrito, sem crase, sem tabela; cada linha de tabela vira um item de lista), para o Jean colar nas instruções do
// Projeto "Maria Luísa" no app do Claude, pelo iPad. O resultado fica em manuais/projeto.txt, que o 03 não publica (o
// banco recebe o .md) e o verificar.mjs confere que está igual ao gerado.
// Uso: node scripts/texto_cru.mjs --gravar   (grava o manuais/projeto.txt)
//      node scripts/texto_cru.mjs            (só mostra o texto)
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';

export const ORIGEM = 'manuais/projeto.md';
export const DESTINO = 'manuais/projeto.txt';
// O tipo novo de Projeto do Claude aceita até 16.000 letras de instruções (DEC-623). Conta como o app: cada letra, espaço e quebra de linha.
export const LIMITE = 16000;

const limpar = (s) => s
  .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')      // link: fica o texto
  .replace(/\*\*([\s\S]+?)\*\*/g, '$1')          // negrito (pode passar de uma linha)
  .replace(/(?<![\w*])\*([^*\n]+)\*(?![\w*])/g, '$1') // itálico
  .replace(/`([^`]*)`/g, '$1');                   // crase

const celulas = (linha) => linha.trim().replace(/^\|/, '').replace(/\|$/, '').split('|').map((c) => limpar(c.trim()));

export function textoCru(md) {
  const i = md.search(/^---\s*$/m);
  if (i < 0) throw new Error(`${ORIGEM} sem a linha "---"`);
  const linhas = md.slice(i).split('\n').slice(1);
  const out = [];
  for (let n = 0; n < linhas.length; n++) {
    const l = linhas[n];
    // Tabela: o cabeçalho dá o nome de cada coluna; cada linha vira "- primeira: coluna 2: valor; coluna 3: valor".
    if (/^\s*\|/.test(l) && n + 1 < linhas.length && /^\s*\|\s*:?-{3,}/.test(linhas[n + 1])) {
      const cab = celulas(l).map((c) => c.toLowerCase());
      n += 2;
      for (; n < linhas.length && /^\s*\|/.test(linhas[n]); n++) {
        const c = celulas(linhas[n]);
        const resto = c.slice(1).map((v, k) => `${cab[k + 1]}: ${v}`).join('; ');
        out.push(`- ${c[0]}${resto ? ' (' + resto + ')' : ''}`);
      }
      n--;
      continue;
    }
    const h = l.match(/^(#{1,6})\s+(.*)$/);
    if (h) { out.push('', h[1].length <= 2 ? limpar(h[2]).toUpperCase() : limpar(h[2]), ''); continue; }
    out.push(l);
  }
  // Junta as linhas quebradas do Markdown: a continuação de um parágrafo ou de um item vira uma linha só.
  const juntas = [];
  for (const l of out) {
    const ant = juntas.length ? juntas[juntas.length - 1] : '';
    const continua = l.trim() !== '' && ant.trim() !== '' && !/^\s*(- |\d+\. )/.test(l) && !/^[A-ZÀ-Ú0-9 ,"'().-]+$/.test(ant);
    if (continua) juntas[juntas.length - 1] = ant.replace(/\s+$/, '') + ' ' + l.trim();
    else juntas.push(l);
  }
  return limpar(juntas.join('\n')).replace(/\n{3,}/g, '\n\n').trim() + '\n';
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const t = textoCru(fs.readFileSync(ORIGEM, 'utf8'));
  if (process.argv.includes('--gravar')) { fs.writeFileSync(DESTINO, t); console.log(`gravado: ${DESTINO}`); }
  else process.stdout.write(t);
}
