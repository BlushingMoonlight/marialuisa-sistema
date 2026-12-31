// Testa se esta máquina do GitHub consegue se conectar ao n8n, antes de qualquer trabalho (DEC-556). A conexão que falha,
// falha em todas as tentativas da mesma máquina e costuma passar em outra: de 65 rodadas com falha de conexão, de 01 a
// 22/12/2026, nenhuma se recuperou na mesma máquina, em até 16 minutos. Por isso as Actions que falam com o n8n têm 4 jobs
// iguais, cada um numa máquina nova: este passo tenta por uns 50 segundos e, sem conexão, grava "conectou=nao", o job acaba
// sem fazer nada, e o seguinte começa. O que conectou faz o trabalho, e os outros nem começam.
// - Qualquer resposta HTTP conta como conexão, também o erro do n8n ou do proxy (503): aí o trabalho roda e diz o que houve.
// - Só o job final (o nome termina em _4) fica vermelho aqui. O 34 conhece a falha só de conexão pelo nome deste passo,
//   "Testar a conexão com o n8n" (não mude um sem o outro; testes/n8n/conexao.mjs confere).
// - O log é público: mostra a etapa que falhou e o IP da máquina do GitHub (para procurar no firewall da VPS), nunca o endereço do
//   n8n. A nuvem e a região da máquina estão no "Set up job".
// Uso: node scripts/testar_conexao.mjs (com N8N_URL; na Action, GITHUB_OUTPUT e GITHUB_JOB)
import fs from 'node:fs'; import http from 'node:http'; import https from 'node:https'; import { pathToFileURL } from 'node:url';
import { tipoDaFalha } from './n8n_api.mjs';

export const PASSO = 'Testar a conexão com o n8n';
export const TENTATIVAS = 3, CONEXAO_MS = 15000, ESPERA_MS = 3000;

// Uma tentativa: { conectou, etapa }. A etapa é a última que deu certo: 'nada', 'nome' (o DNS), 'porta' (o TCP) ou 'segura' (o TLS).
export function tentar(url, limiteMs = CONEXAO_MS) {
  return new Promise(ok => {
    const u = new URL(url), seguro = u.protocol === 'https:';
    let etapa = 'nada', fim = false;
    const acabar = conectou => { if (fim) return; fim = true; clearTimeout(relogio); req.destroy(); ok({ conectou, etapa }); };
    const req = (seguro ? https : http).request(u, { method: 'GET', agent: false }, () => acabar(true));
    // Aberta a conexão, a demora é do n8n, não da rede: o trabalho roda e espera por ela.
    const relogio = setTimeout(() => acabar(etapa === 'segura'), limiteMs);
    req.on('socket', s => {
      s.once('lookup', e => { if (!e) etapa = 'nome'; });
      s.once('connect', () => { etapa = seguro ? 'porta' : 'segura'; });
      s.once('secureConnect', () => { etapa = 'segura'; });
    });
    // O erro que não é de conexão (o certificado, por exemplo) não muda com a máquina: o trabalho roda e mostra.
    req.on('error', e => acabar(tipoDaFalha(e) === 'abriu'));
    req.end();
  });
}

export async function testar(url, { tentativas = TENTATIVAS, limiteMs = CONEXAO_MS, esperaMs = ESPERA_MS } = {}) {
  let r;
  for (let i = 1; i <= tentativas; i++) {
    r = await tentar(url, limiteMs);
    if (r.conectou) return r;
    if (i < tentativas) await new Promise(x => setTimeout(x, esperaMs));
  }
  return r;
}

async function ipDaMaquina() {
  try {
    const t = (await (await fetch('https://checkip.amazonaws.com', { signal: AbortSignal.timeout(5000) })).text()).trim();
    return /^[0-9a-f.:]{3,45}$/i.test(t) ? t : 'não descobri';
  } catch (e) { return 'não descobri'; }
}

if (import.meta.url === pathToFileURL(process.argv[1] || '').href) {
  const base = (process.env.N8N_URL || '').replace(/\/+$/, '');
  // Sem o segredo, ou com ele torto, não é falha de conexão: o trabalho roda, para na conferência dos segredos e fica vermelho ali, e o
  // 34 avisa no prazo comum.
  if (!URL.canParse(base)) { console.log('::warning title=Conexão::O segredo N8N_URL falta ou não é um endereço (Settings › Secrets and variables › Actions).'); if (process.env.GITHUB_OUTPUT) fs.appendFileSync(process.env.GITHUB_OUTPUT, 'conectou=sim\n'); process.exit(0); }
  const r = await testar(base + '/healthz');
  if (process.env.GITHUB_OUTPUT) fs.appendFileSync(process.env.GITHUB_OUTPUT, `conectou=${r.conectou ? 'sim' : 'nao'}\n`);
  if (r.conectou) { console.log('Esta máquina se conecta ao n8n.'); process.exit(0); }
  const onde = { nada: 'o nome do servidor não resolveu, ou a porta não abriu', nome: 'o nome resolveu, e a porta não abriu', porta: 'a porta abriu, e a conexão segura não' }[r.etapa];
  const texto = `Esta máquina do GitHub não se conecta ao n8n em ${TENTATIVAS} tentativas (${onde}). IP da máquina: ${await ipDaMaquina()}.`;
  if (/_4$/.test(process.env.GITHUB_JOB || '')) {
    console.log(`::error title=Sem conexão com o n8n::${texto} As 4 máquinas falharam, e nada foi feito. Se o n8n abre no navegador, o bloqueio é na rede entre o GitHub e a VPS; se não abre, confira o projeto maria no Dokploy.`);
    process.exit(1);
  }
  console.log(`::notice title=Sem conexão com o n8n::${texto} Nada foi feito aqui; outra máquina tenta.`);
}
