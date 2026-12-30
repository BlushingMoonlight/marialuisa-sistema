// Teste: a agenda de papel em foto (DEC-596, trava 172). O 20 deixa o documento e o vídeo do contato seguirem só com o tipo e não passa a
// imagem adiante quando o banco diz; o 21 diz à IA só quantas chegaram; o 30 conta ao Jean quem, quantas e de que tipo; o 01 junta a leva antes
// da rodada; e a frase "lancei a agenda do contato 37" chega ao 60. Dados inventados. Roda na Action "Conferir n8n e SQL": node testes/n8n/agenda_em_foto.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const w01 = ler('01 - Sistema - Falhas'), w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)'), w20 = ler('20 - Conversas - Receber mensagem'),
  w21 = ler('21 - Conversas - Responder'), w30 = ler('30 - Avisos - Avisar o Jean'), w60 = ler('60 - CRM - Atualizar o CRM');
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const mensagem = message => new Function('$input', no(w20, 'Ler a mensagem').parameters.jsCode)(mk({ body: { event: 'messages.upsert', instance: 'maria-luisa',
  data: { key: { remoteJid: '5511900000001' + '@s.whatsapp.net', fromMe: false }, message } } }))[0].json;
const hmac = l => new Function('$', '$input', '$env', 'require', no(w20, 'Calcular o HMAC').parameters.jsCode)(() => mk(l), mk({ pessoa: l.pessoa ? '5511900000001' : '', jean: '5511900000009', citados: [] }),
  { ML_HMAC_CHAVE: 'chave de teste' }, () => ({ createHmac: () => ({ update: v => ({ digest: () => 'h' + v }) }) }));

caso('o 20: o PDF, o documento e o vídeo do contato seguem só com o tipo; os do grupo ficam de fora', () => {
  const pdf = mensagem({ documentMessage: { mimetype: 'application/pdf', caption: 'a agenda' }, base64: 'JVBERi0x' });
  const r = hmac(pdf)[0].json;
  assert.equal(r.tipo, 'pdf'); assert.ok(!JSON.stringify(r).includes('JVBERi0x'));
  assert.equal(hmac(mensagem({ documentMessage: { mimetype: 'image/jpeg' } }))[0].json.tipo, 'documento');
  assert.equal(hmac(mensagem({ videoMessage: { mimetype: 'video/mp4' } }))[0].json.tipo, 'video');
  assert.equal(hmac(mensagem({ imageMessage: { mimetype: 'image/jpeg' } }))[0].json.tipo, 'foto');
  assert.deepEqual(hmac({ ...pdf, grupo: true, conversa: 'x@g.us' }), []);
});
caso('o 20: a foto da agenda não leva a imagem ao 21; a de sempre leva', () => {
  const v = no(w20, 'Responder (21)').parameters.workflowInputs.value;
  const passa = (r, tipo) => ['imagem', 'imagem_tipo'].map(k => new Function('$', '$json', 'return ' + v[k].replace(/^=\{\{|\}\}$/g, ''))(() => mk({ tipo, base64: 'FOTO', mime: 'image/jpeg' }), { r }));
  assert.deepEqual(passa({ sem_imagem: true }, 'foto'), ['', '']);
  assert.deepEqual(passa({}, 'foto'), ['FOTO', 'image/jpeg']);
  assert.deepEqual(passa({}, 'documento'), ['', '']);
});
caso('o 20: o documento e o vídeo de um LID que não casa não geram aviso nem gastam o do dia', () => {
  const p = no(w20, 'Anotar o aviso do dia').parameters;
  assert.match(p.query, /CASE WHEN \$2 IN \('documento', 'video'\) THEN false ELSE ml\.avisar_sem_numero/);
  assert.deepEqual(new Function('$', '$json', 'return ' + p.options.queryReplacement.replace(/^=\{\{|\}\}$/g, ''))(() => mk({ tipo: 'documento' }), { hmac_lid: 'x' }), ['x', 'documento']);
});
caso('o 21: a IA sabe só quantas chegaram e o que não pode dizer; sem a agenda, nada muda', () => {
  const montar = ag => new Function('$', no(w21, 'Montar o pedido').parameters.jsCode)(nome => ({
    'Ler o contexto': mk({ c: { papel: 'prospeccao', negocio: 'rxsync', briefing: {}, contato: {}, conversa: [{ de: 'contato', tipo: 'foto', texto: '[1 foto recebida para a agenda, sem abrir]' }], contato_id: 1 }, agenda_em_foto: ag }),
    'Usar a mensagem certa': { isExecuted: false }, 'Receber o pedido': mk({ modo: 'nova', mensagem_id: 9, imagem: '', imagem_tipo: '' }), 'Ler as fotos': mk({ fotos: [] }) })[nome])[0].json;
  const r = montar({ espera: true, recebidas: 4 }), regras = [].concat(r.regras_da_conversa).join('\n');
  assert.deepEqual(JSON.parse(r.imagens), []);
  assert.match(regras, /chegaram: 4\./); assert.match(regras, /não diga que lançou, que está pronto nem que já pode conectar o WhatsApp/); assert.match(regras, /nem nome, telefone ou horário de paciente/);
  assert.match([].concat(montar({ espera: false, recebidas: 4 }).regras_da_conversa).join('\n'), /já estão lançadas no painel/);
  assert.doesNotMatch([].concat(montar(null).regras_da_conversa).join('\n'), /agenda em foto/i);
  assert.match(no(w21, 'Ler o contexto').parameters.query, /ml\.agenda_da_conversa\(NULLIF\(x\.c->>'contato_id', ''\)::bigint\) AS agenda_em_foto/);
});
const aviso = d => new Function('$', '$input', no(w30, 'Montar o aviso').parameters.jsCode)(() => mk({ evento: 'arquivos_recebidos', missao_id: '7', detalhe: 'juntas ' + JSON.stringify(['11111111-1111-4111-8111-111111111111:0', { d: JSON.stringify(d) }]) }),
  mk({ nome: 'o atendimento da RXSync', contexto: null }))[0].json;
const base = { contato: 37, nome: 'Fulana Inventada', empresa: 'Clínica Exemplo', marca: 'RXSync', fotos: 0, pdfs: 0, documentos: 0, videos: 0, com_texto: 0 };
caso('o 30: quem, quantas, de que tipo e o que dizer depois', () => {
  const r = aviso({ ...base, fotos: 4, pdfs: 1, com_texto: 1, agenda: true, total: 5 });
  assert.equal(r.assunto.includes('Chegaram as fotos da agenda'), true, r.assunto);
  assert.match(r.texto, /a Fulana Inventada, da Clínica Exemplo, me mandou 4 fotos e 1 PDF para a agenda\. Um veio com texto junto\./);
  assert.match(r.texto, /me diga que lançou a agenda do contato 37\./); assert.doesNotMatch(r.texto, /no total/);
  assert.match(aviso({ ...base, fotos: 1, agenda: true, total: 6 }).texto, /me mandou 1 foto para a agenda, e já são 6 no total\./);
  const d = aviso({ ...base, documentos: 1, com_texto: 1, agenda: false });
  assert.match(d.texto, /me mandou 1 documento\. Veio com um texto junto\. Eu não abro esse tipo de arquivo/); assert.doesNotMatch(d.texto, /agenda/);
});
caso('o 01: a leva entra na fila antes da rodada', () => {
  assert.match(no(w01, 'Juntar as falhas em sequência').parameters.query, /ml\.avisar_arquivos\(\) AS n OFFSET 0\) a CROSS JOIN LATERAL/);
});
caso('"lancei a agenda do contato 37": o 17 só aceita o número que o Jean escreveu, e o 60 leva; a resposta diz que a clínica não sabe', () => {
  const entender = (campos, texto) => new Function('$', '$input', no(w17, 'Entender a ordem').parameters.jsCode)(nome => ({ 'Ler as instruções': mk({ esperando: null, descartadas: 0, estado: {} }), 'Ler a ordem': mk({ texto }) })[nome],
    mk({ ok: true, r: { comando: 'atualizar_crm', campos: JSON.stringify(campos), resposta: '' } }))[0].json;
  const nota = { acao: 'nota', contato_id: '37', nota: 'Lancei a agenda' };
  assert.deepEqual(JSON.parse(entender(nota, 'lancei a agenda do contato 37').pedido), nota);
  assert.equal(entender(nota, 'lancei a agenda').acao, 'responder');
  assert.equal(entender({ ...nota, acao: 'etapa', etapa: 'ganho' }, 'o contato 37 fechou').acao, 'responder');
  const p = new Function('$input', no(w60, 'Preparar o pedido').parameters.jsCode)(mk({ de: 'projeto', pedido: JSON.stringify(nota) }))[0].json;
  assert.deepEqual(JSON.parse(p.campos), nota);
  const volta = new Function('$', '$input', no(w60, 'Devolver só o resultado').parameters.jsCode)(() => mk({ r: { ok: true, acao: 'nota', pessoa: 'Fulana Inventada', agenda_confirmada: true } }), mk({}))[0].json;
  assert.equal(volta.agenda_confirmada, true);
  const conta = new Function('$', '$input', no(w17, 'Contar ao Jean').parameters.jsCode)(nome => ({ 'Ver o resultado': mk({ r: { comando: 'atualizar_crm', feito: true } }), 'Marcar o ponto': mk({ comando: '60', pedido: '{}', descartadas: 0 }), 'Rodar o 60 (Atualizar o CRM)': mk(volta) })[nome], mk({ e: {} }))[0].json.texto;
  assert.match(conta, /Anotei que a agenda está lançada\. A Fulana Inventada ainda não sabe, e eu não mandei nada\./);
});
console.log(`A agenda em foto: ${n} casos certos.`);
