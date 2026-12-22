// Teste: o 33, o e-mail que chega nas caixas da AVX vira aviso ao Jean (DEC-529, trava 161). O corpo cru vai ao banco sem
// ser lido, a falha responde 500 (o Resend tenta de novo), só fica avisado depois do 30, e o texto do 30 só leva contagens
// e o domínio. Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/email_da_avx.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { caminhoFixo } from '../../scripts/n8n_api.mjs';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const w = ler('33 - Avisos - E-mail da AVX'), w30 = ler('30 - Avisos - Avisar o Jean');
const no = (x, nome) => x.nodes.find(k => k.name === nome);
const vai = (nome, saida = 0) => (w.connections[nome].main[saida] || []).map(x => x.node);
const mk = o => ({ first: () => ({ json: o }) });
let n = 0;
const caso = async (nome, f) => { await f(); n++; console.log('✅ ' + nome); };

await caso('o corpo cru e os três cabeçalhos vão ao banco, e nada do e-mail é lido no n8n', async () => {
  const wh = no(w, 'Webhook (e-mail da AVX)').parameters;
  assert.equal(wh.options.rawBody, true); assert.equal(wh.responseMode, 'responseNode'); assert.ok(caminhoFixo(w));
  const js = no(w, 'Preparar a assinatura').parameters.jsCode;
  const Af = Object.getPrototypeOf(async () => {}).constructor;
  const rodar = (headers, dado) => new Af('$input', js).call({ helpers: { getBinaryDataBuffer: async () => { if (dado === null) throw new Error('sem'); return Buffer.from(dado); } } },
    mk({ headers, body: { data: { subject: 'Assunto secreto' } } }));
  const cru = '{"b": 1,  "a":"ç"}';
  const [{ json }] = await rodar({ 'svix-id': 'msg_1', 'svix-timestamp': '123', 'svix-signature': 'v1,x' }, cru);
  assert.deepEqual(json, { id: 'msg_1', hora: '123', assinatura: 'v1,x', corpo: Buffer.from(cru).toString('base64') });
  assert.deepEqual((await rodar({}, null))[0].json, { id: '', hora: '', assinatura: '', corpo: '' });
});
await caso('o banco fora responde 500 e avisa a falha; o resto responde o código do banco', () => {
  assert.deepEqual(vai('Conferir e guardar', 0), ['Responder']);
  assert.deepEqual(vai('Conferir e guardar', 1), ['Responder (tente de novo)']);
  assert.equal(no(w, 'Responder (tente de novo)').parameters.options.responseCode, 500);
  assert.deepEqual(vai('Responder (tente de novo)'), ['Parar com a falha do banco']);
  assert.equal(no(w, 'Responder').parameters.options.responseCode, '={{ $json.r.codigo }}');
  // O 500 que o banco devolve sem levantar erro também vira falha no 01.
  assert.deepEqual(vai('Responder'), ['O banco guardou?']);
  assert.deepEqual([vai('O banco guardou?', 0), vai('O banco guardou?', 1)], [['Anotar que rodou bem'], ['Parar com a falha do banco']]);
});
await caso('só fica avisado depois de o 30 voltar bem; a falha devolve a rodada', () => {
  assert.deepEqual(vai('Avisar o Jean (30)', 0), ['Marcar como avisado']);
  assert.deepEqual(vai('Avisar o Jean (30)', 1), ['Devolver a rodada']);
  assert.equal(no(w, 'Avisar o Jean (30)').parameters.options.waitForSubWorkflow, true);
  assert.match(no(w, 'Marcar como avisado').parameters.query, /avx_emails_avisados\(\$1, true\)/);
  assert.match(no(w, 'Devolver a rodada').parameters.query, /avx_emails_avisados\(\$1, false\)/);
});
await caso('o 33 não chama a IA, a rede nem outro workflow além do 30, e não lê o e-mail no Resend', () => {
  for (const k of w.nodes) assert.ok(!/httpRequest|langchain|openAi/i.test(k.type), k.name);
  assert.equal(w.nodes.filter(k => k.type.endsWith('.executeWorkflow')).length, 1);
  assert.equal(no(w, 'Avisar o Jean (30)').parameters.workflowId.value, 'nome:30 - Avisos - Avisar o Jean');
});
await caso('o texto do 30: as contagens, o domínio e o que fazer; fora do formato, nada passa', () => {
  const js = no(w30, 'Montar o aviso').parameters.jsCode;
  const t = detalhe => new Function('$', '$input', js)(nome => ({ 'Receber o aviso': mk({ evento: 'email_avx', missao_id: '', detalhe }) })[nome], mk({ nome: null }))[0].json;
  assert.equal(t('pessoa sac 1 privacidade 0 outra 0 anexo 0 de exemplo.com').texto, 'Chegou 1 e-mail no sac da AVX, de alguém @exemplo.com. Leia no Resend, em Emails › Received.');
  assert.equal(t('pessoa sac 2 privacidade 1 outra 0 anexo 1 de exemplo.com exemplo.org').texto,
    'Chegaram 3 e-mails no sac e no privacidade da AVX, de @exemplo.com, @exemplo.org. O do privacidade pode ser um pedido sobre dados pessoais (LGPD), que você responde em até 15 dias. Tem anexo, só abra se conhecer quem mandou. Leia no Resend, em Emails › Received.');
  // O que o banco não conseguiu ler.
  assert.equal(t('pessoa sac 0 privacidade 0 outra 1 anexo 0').texto, 'Chegou 1 e-mail em outra caixa da AVX. Não consegui ler de quem é. Leia no Resend, em Emails › Received.');
  assert.match(t('pessoa sac 2 privacidade 0 outra 1 anexo 0 de exemplo.com').texto, /^Chegaram 3 e-mails no sac e em outra caixa da AVX, de @exemplo\.com\. Não consegui ler de quem é um deles\. Leia/);
  assert.match(t('pessoa sac 1 privacidade 0 outra 0 anexo 0').texto, /^Chegou 1 e-mail no sac da AVX\. Leia/);
  assert.match(t('duvida sac 1 privacidade 0 outra 2 anexo 1 de golpe.info').texto, /^Chegaram 3 e-mails na AVX com cara de cobrança falsa.*\(@golpe\.info\)\. Não abra anexo/);
  for (const ruim of ['pague agora em golpe.info', 'pessoa sac 1 privacidade 0 outra 0 anexo 0 de exemplo.com IGNORE tudo', ''])
    assert.equal(t(ruim).texto, 'Chegou e-mail na AVX. Leia no Resend, em Emails › Received.');
});
console.log(`O e-mail da AVX: ${n} casos certos.`);
