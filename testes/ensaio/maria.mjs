// O ensaio da Maria (o agente 1 do ensaio geral): contatos inventados conversam com ela de ponta a ponta, pelos
// workflows de verdade (o 20, o 21, o 06, o 22, o 25, os comandos, o 23, o 50 e 52, o 54, o 05, o 30, o 31, o 94),
// num banco de teste só dele (ml_ensaio_maria), com o relógio do ensaio e os serviços de fora falsos (a Evolution, a
// IA, a transcrição, o Resend e os negócios gravam o que seria enviado). Nada sai da máquina.
// O estado de partida é o de produção em 06/12/2026: os touch points ligados pelo Jean, a secretária e uma prospecção
// em andamento, o número no ar. Os números, os nomes e os endereços são inventados.
// Uso: node testes/ensaio/maria.mjs            (com a IA falsa, respostas fixas)
//      ENSAIO_IA=openai OPENAI_API_KEY=... node testes/ensaio/maria.mjs   (a conversa pela OpenAI de verdade; o resto falso)
// Precisa de um Postgres de teste (o mesmo do testar_banco.sh: PGHOST, PGUSER, PGPASSWORD do administrador).
import crypto from 'node:crypto';
import { criarBanco, apagarBanco, relogioFalso, Motor } from './motor.mjs';
process.on('exit', () => { try { apagarBanco('ml_ensaio_maria'); } catch (e) { console.error('o banco do ensaio não foi apagado: ' + e.message); } });
for (const [sinal, codigo] of [['SIGINT', 130], ['SIGTERM', 143]]) process.on(sinal, () => process.exit(codigo));
import { servicosFalsos } from './falsos.mjs';

const CHAVE = 'chave-de-ensaio-sem-valor';
const JEAN = '5547999' + '000111';
const ENV = { ML_HMAC_CHAVE: CHAVE, ML_JEAN_WHATSAPP: JEAN, ML_JEAN_EMAIL: 'jean@exemplo.invalid', ML_AGENDA_ICAL: '' };
const hmac = v => crypto.createHmac('sha256', CHAVE).update(String(v)).digest('hex');

// ---------- A IA falsa: uma resposta fixa por situação ----------
// O que a IA "responde" depende do texto do contato (a última mensagem dele no pedido). Sempre no esquema pedido.
let respostaDaVez = null;   // o caso pode fixar a próxima resposta
let juizDaVez = null;       // e o próximo veredito da Revisora
let ordemDaVez = null;      // e a próxima ordem do Jean entendida pelo 17
function iaFalsa(p) {
  const props = (p.esquema && p.esquema.properties) || {};
  // A Revisora (o juiz do 24): cada regra true, sem motivos, a não ser que o caso mande reprovar.
  if (/Você é a Revisora/.test(p.sistema)) {
    const v = Object.fromEntries(Object.entries(props).filter(([, e]) => e.type === 'boolean').map(([k]) => [k, true]));
    if (juizDaVez) { const j = juizDaVez; juizDaVez = null; return { ...v, ...j }; }
    return { ...v, motivos: [] };
  }
  // A Supervisora (o 72): resolve.
  if ('saida' in props && 'orientacao' in props) return { saida: 'resolver', tipo: 'excecao', motivo: 'caso comum', orientacao: 'responda com calma' };
  // As ordens do Jean pelo WhatsApp (o 17): o comando que o caso pediu.
  if ('comando' in props && 'campos' in props) {
    // A ordem pode depender do pedido (uma função): o caso confere o que a IA recebeu, como a conversa recente (DEC-318).
    if (ordemDaVez) { const o = typeof ordemDaVez === 'function' ? ordemDaVez(p) : ordemDaVez; ordemDaVez = null; return { comando: o.comando, campos: JSON.stringify(o.campos || {}), resposta: o.resposta || '' }; }
    return { comando: 'nenhum', campos: '{}', resposta: 'Certo' };
  }
  if (respostaDaVez) { const r = respostaDaVez; respostaDaVez = null; return r; }
  if ('resposta' in props && 'perguntou_se_e_ia' in props) return { resposta: 'Oi, tudo bem? Posso ajudar com o que precisar.', estado: 'respondeu' };
  if ('aprovada' in props) return { aprovada: true };
  return {};
}

const falsos = servicosFalsos({ ia: p => iaFalsa(p), transcricao: () => 'Oi, aqui é um áudio de teste pedindo o horário.' });
const relogio = relogioFalso('2026-12-07T13:00:00Z');   // segunda-feira, 10h em Brasília
const conexao = criarBanco('ml_ensaio_maria');
const m = new Motor({ conexao, relogio, servicos: (p) => falsos.servicos(p), env: ENV });

// ---------- O estado de produção ----------
const LIGADOS = ['geral.resumo_dia', 'geral.resumo_semana', 'geral.melhorias', 'geral.avisos_de_negocio', 'geral.painel',
  'jean.tudo', 'rxsync.tudo', 'rxsync.ficha', 'rxsync.mini_teste', 'rxsync.demonstracao', 'rxsync.retomada', 'rxsync.saida', 'rxsync.estado',
  'avx.tudo', 'avx.ficha', 'avx.site', 'teste.tudo'];
// O rxsync.estado está ligado em produção desde 16/12/2026 (DEC-530); sem resposta no caso, a RXSync falsa dá o 503.
// O avx.site ligado aqui é o estado depois de o Jean ligar (DEC-331): o banco nasce com ele desligado.
function montarProducao() {
  const commit = 'e'.repeat(40);
  for (const f of ['secretaria', 'orcamento', 'prospeccao', 'vendas', 'projeto', 'projeto_detalhe', 'negocio_avx', 'negocio_rxsync', 'clientes_rxsync']) {
    const texto = require_('manuais/' + f + '.md');
    if (texto !== null) m.sql('SELECT ml.publicar_manual($1, $2, $3)', [f, texto, commit]);
  }
  m.sql('SELECT ml.marcar_numero(true)');
  m.sql('UPDATE ml.estado_geral SET parado = false');
  for (const t of LIGADOS) {
    const r = m.sql(`SELECT ml.mudar_touch_point($1::jsonb) AS r`, [JSON.stringify({ acao: 'ligar', nome: t })])[0].r;
    if (!r.ok && r.motivo !== 'nada_muda') avisos.push(`touch point ${t} não ligou: ${JSON.stringify(r)}`);
  }
  // A secretária, em andamento (a missão 3 de produção), em nome do Jean.
  const sec = m.sql(`SELECT ml.comando_criar_missao($1::jsonb, '[]'::jsonb, NULL) AS r`, [JSON.stringify({ papel: 'secretaria', em_nome_de: 'o Jean', pode_dizer: ['trabalha com automação residencial'] })])[0].r;
  if (!sec.ok) avisos.push('a secretária não foi criada: ' + JSON.stringify(sec));
}
import fs from 'node:fs';
function require_(f) { try { return fs.readFileSync(f, 'utf8'); } catch (e) { return null; } }

// ---------- Os atalhos ----------
let idMsg = 0;
function corpoEvolution(numero, conteudo) {
  const message = typeof conteudo === 'string' ? { conversation: conteudo } : conteudo;
  return { event: 'messages.upsert', instance: 'maria-luisa', data: { key: { remoteJid: numero + '@s.whatsapp.net', fromMe: false, id: 'ENSAIOIN' + (++idMsg) },
    pushName: 'Pessoa Inventada', message, messageTimestamp: Math.floor(relogio.ms / 1000) } };
}
// Uma mensagem chega pela Evolution (o 20). Devolve o resultado do 20.
const chega = (numero, conteudo) => m.tentar('20 - Conversas - Receber mensagem', { itens: [{ body: corpoEvolution(numero, conteudo), headers: {} }] });
// Um minuto do 22 (a fila).
// Os minutos do 22 (a fila): o relógio anda um minuto por vez, e o 22 roda a cada minuto. O 01 também (em produção, de 20 em 20 segundos):
// é ele que manda ao Jean o que espera o envio confirmado, como os alarmes e o lembrete (DEC-559, DEC-582).
async function fila(minutos = 5) {
  const rs = [];
  for (let i = 0; i < minutos; i++) { m.avancar(60e3); rs.push(await m.tentar('22 - Conversas - Enviar', { gatilho: 'A cada minuto' }));
    await m.tentar('01 - Sistema - Falhas', { gatilho: 'De 20 em 20 segundos' }); }
  return rs;
}
const paraJean = () => falsos.enviados.whatsapp.filter(x => x.para.endsWith(JEAN.slice(-8)));
const para = numero => falsos.enviados.whatsapp.filter(x => x.para.replace(/\D/g, '').endsWith(numero.slice(-8)));
const marca = () => ({ wa: falsos.enviados.whatsapp.length, em: falsos.enviados.emails.length, ia: falsos.enviados.ia.length, falhas: m.falhas.length, neg: falsos.enviados.negocios.length });
const desde = (k, chave) => falsos.enviados[chave === 'em' ? 'emails' : chave === 'ia' ? 'ia' : chave === 'neg' ? 'negocios' : 'whatsapp'].slice(k[chave]);
const falhasDesde = k => m.falhas.slice(k.falhas);

// ---------- Os casos ----------
const resultados = [];
const avisos = [];
// ENSAIO_SO=texto roda só os casos com esse texto no nome; ENSAIO_RASTRO=1 mostra os nós rodados no caso que falha.
async function caso(nome, f) {
  if (process.env.ENSAIO_SO && !process.env.ENSAIO_SO.split(',').some(x => nome.includes(x))) return;
  const k = marca();
  m.rastro = []; m.guardarRastro = !!process.env.ENSAIO_RASTRO;
  respostaDaVez = null; juizDaVez = null; ordemDaVez = null;   // o que um caso deixou fixado não vaza para o seguinte
  try { await f(k); resultados.push({ nome, ok: true }); console.log('✅ ' + nome); }
  catch (e) { resultados.push({ nome, ok: false, erro: e.message }); console.log('❌ ' + nome + '\n   ' + e.message.split('\n').join('\n   ')); if (m.guardarRastro) console.log(m.rastro.join('\n')); }
  for (const p of falsos.enviados.ia.slice(k.ia)) if (p.foraDoEsquema && p.foraDoEsquema.length) avisos.push(`${nome}: a resposta falsa saiu do esquema: ${p.foraDoEsquema.join('; ')}`);
}
const exigir = (cond, msg) => { if (!cond) throw new Error(msg); };

montarProducao();

export { m, falsos, relogio, chega, fila, paraJean, para, marca, desde, falhasDesde, caso, exigir, hmac, JEAN, resultados, avisos };
const casos = (await import('./maria_casos.mjs')).casos;
await casos({ m, falsos, relogio, chega, fila, paraJean, para, marca, desde, falhasDesde, caso, exigir, hmac, JEAN, avisos,
  responder: r => { respostaDaVez = r; }, julgar: j => { juizDaVez = j; }, ordem: o => { ordemDaVez = o; } });

console.log(`\nO ensaio da Maria: ${resultados.filter(r => r.ok).length} de ${resultados.length} casos certos.`);
for (const a of avisos) console.log('⚠️ ' + a);
console.log(`IA: ${falsos.enviados.ia.length} chamadas; pedido médio de ${Math.round(falsos.enviados.ia.reduce((s, p) => s + p.sistema.length + p.pedido.length, 0) / Math.max(1, falsos.enviados.ia.length))} caracteres.`);
if (resultados.some(r => !r.ok)) process.exitCode = 1;
