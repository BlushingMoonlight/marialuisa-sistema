// O 2º e o 3º retorno a quem já conversou e parou, na venda da RXSync (DEC-603), no modelo de verdade: 5 conversas inventadas, cada uma várias vezes.
// O 3º é escrito em cima do 2º que saiu na mesma volta, como em produção. O texto passa pelo acabamento e pela conferência do 21, e aí é conferido;
// se o assunto é mesmo outro, quem diz é quem lê: o resultado traz todos os textos.
//
// Os casos e a conferência: retornos_casos.mjs. Para rodar com a chave da Maria, sem ela sair do n8n, veja a DEC-604 (o workflow 87, que saiu).
//
// Uso: ANTHROPIC_API_KEY=... CONHECIMENTO_RXSYNC=<arquivo> node testes/ensaio/retornos.mjs [--vezes=3] [--teto=5] [--saida=arquivo.md]
//      Sem a chave, só monta os pedidos. Pelo iPad: a Action "Ensaio do texto da IA", com o ensaio "retornos". Nada sai para ninguém.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { perguntar, publicado, usarPublicado, manual, no, PRECOS } from './corte.mjs';
import { CASOS, QUANDO, nosDoRetorno, lerNo, relogio, defeitos } from './retornos_casos.mjs';

const no21 = nome => no('21 - Conversas - Responder', nome);
// O que o banco daria, tirado do git: os manuais com o preço publicado e o conhecimento da RXSync.
export const doGit = texto => ({ manuais: Object.fromEntries(['prospeccao', 'vendas', 'negocio_rxsync'].map(n => [n, manual(n)])), conhecimento: { commit: 'abcdef0', texto: texto || '# Conhecimento' }, como_chegou: false });
export function pedidoDoRetorno(k, numero, segundo, banco) {
  const { conversa, nos } = nosDoRetorno(k, numero, segundo, banco);
  return { conversa, nos, p: new Function('$', '$input', 'Date', no21('Montar o pedido'))(lerNo(nos), {}, relogio(QUANDO[numero]))[0].json };
}
// O texto como sai: o acabamento do tom e a conferência da conversa, os dois nós do 21.
export function acabado(texto, nos) {
  let x = { r: { resposta: texto } };
  for (const nome of ['Acabar o tom', 'Conferir a conversa']) x = new Function('$', '$input', no21(nome))(lerNo(nos), { first: () => ({ json: x }) })[0].json;
  return x.r.resposta;
}

async function principal() {
  const arg = (n, d) => (process.argv.find(a => a.startsWith('--' + n + '=')) || '').split('=').slice(1).join('=') || d;
  const vezes = Math.max(1, Math.min(10, Number(arg('vezes', 3)))), teto = Number(arg('teto', 5)), saida = arg('saida', ''), chave = process.env.ANTHROPIC_API_KEY,
    arquivo = process.env.CONHECIMENTO_RXSYNC ? fs.readFileSync(process.env.CONHECIMENTO_RXSYNC, 'utf8') : '';
  if (arquivo) usarPublicado('rxsync', arquivo);   // os fatos do manual, como ela os recebe (DEC-634)
  const conhecimento = publicado(arquivo), banco = doGit(conhecimento), precos = Object.values(PRECOS);
  const linhas = ['## O 2º e o 3º retorno (DEC-603)', ''];
  if (!chave) {
    for (const k of CASOS) for (const n of [2, 3]) linhas.push(`- ${k.id}, ${n}º: o pedido tem ${JSON.stringify(pedidoDoRetorno(k, n, 'Um 2º retorno inventado', banco).p).length} letras`);
    linhas.push('', 'Sem a ANTHROPIC_API_KEY: nenhuma chamada ao modelo.');
  } else {
    if (!conhecimento) throw new Error('falta o CONHECIMENTO_RXSYNC');
    const m = { modelo: process.env.MODELO || 'claude-opus-5-6', empresa: 'anthropic', reserva: 'claude-sonnet-5-5', esforco: process.env.ESFORCO || 'medium' };
    let gasto = 0, com = 0, erros = 0, total = 0, parou = false;
    volta: for (const k of CASOS) {
      linhas.push(`### ${k.id}`, '', '> 1º (já saiu): ' + k.primeiro, '');
      for (let i = 1; i <= vezes; i++) {
        let segundo = '';
        for (const n of [2, 3]) {
          if (gasto > teto) { parou = true; break volta; }
          const { p, conversa, nos } = pedidoDoRetorno(k, n, segundo, banco), { j, custo, status } = await perguntar(p, m, chave);
          gasto += custo; total++;
          if (!j) { erros++; linhas.push(`- ${i}ª volta, ${n}º: (erro ${status})`); break; }
          const texto = acabado(String(j.resposta || ''), nos), d = defeitos(texto, n, conversa, precos);
          if (j.estado && j.estado !== 'respondeu') d.push('estado ' + j.estado);
          if (d.length) com++;
          linhas.push(`- ${i}ª volta, ${n}º${d.length ? ' **[' + d.join('; ') + ']**' : ''}: ${(texto || '(vazia)').replace(/\s*\n+\s*/g, ' / ')}`);
          if (!texto.trim()) break;
          segundo = texto;
        }
      }
      linhas.push('');
    }
    linhas.push(parou ? `**Sem veredito:** o teto de US$ ${teto} foi atingido.` : erros ? `**Sem veredito:** ${erros} chamadas falharam.` : com ? `**${com} de ${total} com defeito.**` : `**Nenhum defeito** nos ${total} textos. Falta ler se cada assunto é mesmo outro.`, '', `Gasto estimado: US$ ${gasto.toFixed(2)}.`);
    if (parou || erros || com) process.exitCode = 1;
  }
  console.log(linhas.join('\n'));
  if (saida) fs.writeFileSync(saida, linhas.join('\n') + '\n');
}
if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) await principal();
