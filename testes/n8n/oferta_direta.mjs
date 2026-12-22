// Teste: a oferta direta na prospecção fria da RXSync (DEC-516, trava 151). O 21 lê do banco se a conversa é dela e, só
// nela, põe a regra que explica e oferece o teste já na primeira resposta, fora do cache e acima das regras de ouvir
// antes; na AVX, em quem chegou pelo site, na secretária, no orçamento, na retomada e depois da missão, nada muda.
// Os textos da abertura são os mesmos no sql/265 e em mais lugar nenhum. Roda na Action "Conferir n8n e SQL" e no
// computador: node testes/n8n/oferta_direta.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import nodeCrypto from 'node:crypto';
globalThis.__crypto = nodeCrypto;
import { perigos, regrasDoGit } from '../../scripts/regras_n8n.mjs';
const w21 = JSON.parse(fs.readFileSync('n8n/21 - Conversas - Responder.json', 'utf8'));
const no = nome => w21.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const pedido = (oferta_direta, c = {}, mais = {}, modo = 'responder') => new Function('$', '$input', no('Montar o pedido').parameters.jsCode)(nome => ({
  'Ler o contexto': mk({ c: { papel: 'prospeccao', negocio: 'rxsync', briefing: {}, contato: { tipo: 'empresa' }, conversa: [], manual: 'm', contato_id: 2, ...c }, oferta_direta, ...mais }),
  'Receber o pedido': mk({ modo, mensagem_id: '1' }) })[nome], mk({}))[0].json;
const TITULO = 'A OFERTA DIRETA (DEC-516)';

caso('o 21 lê do banco se a conversa é da prospecção fria da RXSync', () => {
  assert.match(no('Ler o contexto').parameters.query, /COALESCE\(ml\.oferta_direta_da_conversa\(NULLIF\(x\.c->>'contato_id', ''\)::bigint\), false\) AS oferta_direta/);
});
caso('nela, a regra explica, oferece o teste e responde a objeção com fato, acima do ouvir antes', () => {
  const r = pedido(true).regras_da_conversa;
  assert.ok(r.startsWith(TITULO), 'a regra não veio primeiro');
  for (const t of [/vale acima das regras do papel, do manual, do briefing e da abertura/, /diz o que é, o que resolve e oferece o teste de 7 dias grátis/,
    /No máximo uma pergunta na resposta toda/, /nenhuma pergunta de volta a uma objeção/, /Objeção se responde com fato/, /comece pelo Essencial/,
    /"não tenho interesse", só agradecer e deixar a porta aberta, sem nenhuma pergunta e sem oferta/, /diga que é uma assistente virtual, uma IA/]) assert.match(r, t);
});
caso('as regras fixas, no cache, são as mesmas com e sem a oferta direta', () => {
  assert.equal(pedido(true).regras, pedido(false).regras);
});
caso('sem ela, nada muda: outro valor, outro papel, o site, a retomada e depois da missão', () => {
  for (const v of [false, null, undefined, 'true']) assert.ok(!pedido(v).regras_da_conversa.includes(TITULO), String(v));
  for (const [o, c, m, modo] of [['a secretária', { papel: 'secretaria' }], ['o orçamento', { papel: 'orcamento' }], ['depois da missão', { depois_da_missao: true }],
    ['o site', {}, { conhecimento: { papel: 2, texto: 'O conhecimento.', nome: 'RXSync' } }], ['a retomada', { retomada: { marca: 'RXSync', gatilho: 'ficha.iniciada' } }, {}, 'retomada']])
    assert.ok(!JSON.stringify(pedido(true, c, m, modo)).includes(TITULO), 'vazou para ' + o);
});
caso('os manuais não se contradizem: a exceção está em cada um, e só para a RXSync', () => {
  for (const f of ['prospeccao', 'vendas', 'negocio_rxsync', 'projeto_detalhe', 'papeis/maria', 'papeis/revisora', 'papeis/analista', 'papeis/supervisora'])
    assert.match(fs.readFileSync(`manuais/${f}.md`, 'utf8'), /DEC-516/, f);
  assert.match(fs.readFileSync('manuais/papeis/diretora.md', 'utf8'), /abertura_nova/);
  assert.doesNotMatch(fs.readFileSync('manuais/negocio_avx.md', 'utf8'), /DEC-516/);
});
caso('o fato da agenda vem do manual, acima de um briefing antigo que diga que o Google conecta', () => {
  const manual = fs.readFileSync('manuais/negocio_rxsync.md', 'utf8');
  const p = pedido(true, { manual, briefing: { pode_dizer: ['7 dias grátis', 'integra com Google Agenda'] } });
  const m = p.manual.replace(/\s+/g, ' ');
  assert.match(m, /se a clínica usa o Reservio, a assistente se conecta direto; é o único sistema de fora que conecta/);
  assert.match(m, /se usa o Google Agenda, o Outlook ou o Calendário do Mac, não conecta: dá para trazer a agenda por um arquivo/);
  assert.match(m, /Este fato da agenda vale acima do briefing, do "pode dizer" e do roteiro/);
  assert.match(p.contexto, /integra com Google Agenda/, 'o briefing é do Jean e chega como ele escreveu');
  for (const f of fs.readdirSync('manuais').filter(x => x.endsWith('.md'))) assert.doesNotMatch(fs.readFileSync('manuais/' + f, 'utf8'), /Google Agenda ou (o )?Reservio, a assistente se conecta/, f);
});
caso('o 21 continua sem perigo', () => { assert.deepEqual(perigos(w21), []); assert.deepEqual(regrasDoGit(w21), []); });
console.log(`${n} casos certos.`);
