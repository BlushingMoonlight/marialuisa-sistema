// Confere se o n8n dela está no ar (Action "Conferir se o n8n está no ar", DEC-172). Na missão 4, o banco do n8n ficou
// fora ("Database is not ready!") na abertura da janela, e as primeiras mensagens só saíram quando ele voltou, uma hora
// e meia depois, sem ninguém saber. Esta conferência, fora do n8n, lê só:
//   1. o /healthz/readiness do n8n (o n8n e o banco dele prontos);
//   2. a lista de workflows pela API (a mesma chave da cópia e do vigia);
//   3. se os que fazem a conversa andar estão ligados: o 20 (receber), o 21 (responder) e o 22 (enviar).
// A conexão que falha tenta de novo por até 2 minutos (o modo longo do n8n_api.mjs, DEC-536).
// Qualquer falha deixa a Action vermelha, e o GitHub manda e-mail ao Jean. Nunca liga, desliga nem muda nada, e nunca
// imprime caminho de gatilho nem conteúdo de nó. Uso: node scripts/conferir_no_ar.mjs (com N8N_URL e N8N_API_KEY).
import { BASE, buscarComNovasTentativas, exigirConfig, listarWorkflows } from './n8n_api.mjs';

// Os workflows sem os quais nenhuma conversa anda.
export const ESSENCIAIS = ['20 - Conversas - Receber mensagem', '21 - Conversas - Responder', '22 - Conversas - Enviar'];

// O que deu errado, a partir do que foi lido (sem rede, para o teste).
export function problemas({ prontoStatus, prontoErro, workflows, listaErro }) {
  const p = [];
  if (prontoErro) p.push(`o n8n não respondeu (${prontoErro})`);
  else if (prontoStatus !== 200) p.push(`o n8n respondeu ${prontoStatus} no /healthz/readiness (o n8n ou o banco dele não está pronto)`);
  if (listaErro) p.push(`a API do n8n não devolveu os workflows (${listaErro})`);
  else {
    for (const nome of ESSENCIAIS) {
      const w = (workflows || []).find(x => x.name === nome);
      if (!w) p.push(`${nome}: não está no n8n`);
      else if (!w.active) p.push(`${nome}: está desligado`);
    }
  }
  return p;
}

if (import.meta.url === `file://${process.argv[1]}`) {
  exigirConfig();
  const lido = {};
  try {
    const r = await buscarComNovasTentativas('GET', BASE + '/healthz/readiness', () => ({ signal: AbortSignal.timeout(40000) }));
    lido.prontoStatus = r.status;
  } catch (e) { lido.prontoErro = String(e.message || e).slice(0, 120); }
  try { lido.workflows = await listarWorkflows(); } catch (e) { lido.listaErro = String(e.message || e).slice(0, 200); }
  const p = problemas(lido);
  if (p.length) {
    for (const x of p) console.log(`::error title=O n8n não está no ar::${x}`);
    console.log('Sem o n8n, nada sai nem é respondido. Confira o projeto maria no Dokploy (o n8n e o Postgres dele).');
    process.exit(1);
  }
  console.log('O n8n está no ar, e o 20, o 21 e o 22 estão ligados.');
}
