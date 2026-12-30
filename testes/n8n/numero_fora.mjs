// Teste: o número dela fora do ar (DEC-606). O 20 leva ao banco a hora em que a pessoa escreveu; o 30 escreve o lembrete do dia, a primeira linha do
// resumo, o lead que venceu (sem o telefone) e o lead novo que espera o número voltar. Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/numero_fora.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const nada = { isExecuted: false, first: () => ({ json: {} }) };
const rodar = (js, nos, entrada) => new Function('$', '$input', js)(n => nos[n] || nada, mk(entrada));
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w20 = ler('20 - Conversas - Receber mensagem'), w30 = ler('30 - Avisos - Avisar o Jean');
const aviso = (evento, detalhe) => rodar(no(w30, 'Montar o aviso').parameters.jsCode,
  { 'Receber o aviso': mk({ evento, missao_id: '', detalhe: typeof detalhe === 'string' ? detalhe : JSON.stringify(detalhe) }) }, { nome: '' })[0].json;
const TS = 1766 * 1e6 + 6e5, CONTATO = '55' + '009' + '00000000' + '@' + 's.whatsapp.net';
const FORA = 'O meu número está fora do ar desde 24/12 às 14h45, e nada sai até ele voltar. ';

caso('o 20: a hora da mensagem vai ao banco, também a do Long; sem ela, vazio', () => {
  const le = ts => rodar(no(w20, 'Ler a mensagem').parameters.jsCode, {}, { body: { event: 'messages.upsert', instance: 'maria-luisa',
    data: { key: { remoteJid: CONTATO, fromMe: false }, message: { conversation: 'Oi' }, messageTimestamp: ts } } })[0].json.escrita_em;
  assert.equal(le(TS), TS); assert.equal(le(String(TS)), TS); assert.equal(le({ low: TS, high: 0 }), TS);
  assert.equal(le(undefined), ''); assert.equal(le(0), '');
  const d = no(w20, 'Decidir').parameters;
  assert.match(d.query, /ml\.receber_com_hora\(.*NULLIF\(\$9::text, ''\)::bigint\) AS r;/s);
  assert.match(d.options.queryReplacement, /escrita_em \|\| ''\) \] \}\}$/);
});
caso('o 30: o lembrete diz desde quando e o que fazer, numa linha', () => {
  const a = aviso('numero_fora', 'em 24/12 às 14h45');
  assert.equal(a.assunto, 'Maria Luísa, O meu número continua fora do ar');
  assert.ok(a.texto.startsWith(FORA + 'Para ele voltar, no celular do número, abra WhatsApp › Aparelhos conectados › Conectar um aparelho'), a.texto);
  assert.doesNotMatch(a.texto, /\n/);
  assert.match(aviso('numero_fora', 'qualquer <b>').texto, /continua fora do ar, e nada sai até ele voltar/);
});
caso('o 30: o lead novo com o número fora não diz "já vou falar"', () => {
  const base = { marca: 'RXSync', entrada: 'formulario', nome: 'Pessoa', final: '0001', ela_chama: true };
  for (const x of [{}, { vez: { gatilho: 'formulario.enviado', vezes: 2 } }, { entrada: 'chat' }]) {
    const t = aviso('lead_novo', { ...base, ...x, numero_fora: true }).texto;
    assert.match(t, /O meu número está fora do ar\. Falo com a pessoa assim que ele voltar e te conto o que disser\./); assert.doesNotMatch(t, /Já vou falar|Chamo já|meia hora/);
  }
  assert.match(aviso('lead_novo', { ...base, entrada: 'suporte', numero_fora: true }).texto, /Respondo assim que ele voltar/);
  assert.match(aviso('lead_novo', { ...base, ela_chama: false, numero_fora: true }).texto, /Eu não chamo, porque essa entrada está desligada/);
  assert.match(aviso('lead_novo', { ...base, entrada: 'chat' }).texto, /Já vou falar com a pessoa/);
  const r = { resumo: true, marca: 'RXSync', n: 3, chama: 2, entradas: { chat: 3 } };
  assert.match(aviso('lead_novo', { ...r, numero_fora: true }).texto, /assim que o meu número, que está fora do ar, voltar/); assert.doesNotMatch(aviso('lead_novo', { ...r, numero_fora: false }).texto, /fora do ar/);
});
caso('o 30: o lead que venceu diz quem é e onde achar, sem o telefone', () => {
  const a = aviso('lead_venceu', { n: 1, leads: [{ marca: 'rxsync', gatilho: 'formulario.enviado', nome: 'Pessoa Inventada 5500900000000', quando: 'em 24/12', contato: 7 }] });
  assert.equal(a.assunto, 'Maria Luísa, Um lead do site venceu sem a minha mensagem');
  assert.match(a.texto, /Pessoa Inventada, da RXSync, mandou o formulário em 24\/12 \(contato 7\)\. Para achar a pessoa, abra Leads na Central da RXSync/);
  assert.doesNotMatch(a.texto, /[0-9]{4,}|:/);
  const b = aviso('lead_venceu', { n: 12, leads: [{ marca: 'rxsync', gatilho: 'chat.iniciado', nome: 'Ana', quando: 'hoje', contato: 1 }, { marca: 'avx', gatilho: 'formulario.enviado', nome: '', contato: 2 }] });
  assert.match(b.assunto, /12 leads do site venceram/); assert.match(b.texto, /E mais 10\./); assert.match(b.texto, /quem é da AVX, peça no Projeto/); assert.match(b.texto, /Uma pessoa sem o nome, da AVX/);
});
console.log('O número fora do ar: ' + n + ' casos certos.');
