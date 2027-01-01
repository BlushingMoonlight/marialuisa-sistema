// Teste: a biblioteca de material (DEC-199, trava 57). O 20 aceita o documento e o vídeo só do Jean; o 17 guarda o
// arquivo com a legenda "material do RXSync, a apresentação", recusa o encaminhado, pede o "pode" para tirar e tira; o
// 21 mostra à IA só o número, o nome e o tipo dos materiais que cabem e grava o marcado pela ml.enfileirar_material; o
// 22 manda o arquivo pelo sendMedia da instância dela. Roda na Action "Conferir n8n e SQL" e no computador:
// node testes/n8n/biblioteca.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import crypto from 'node:crypto';
import { perigos } from '../../scripts/regras_n8n.mjs';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], item: { json: o }, isExecuted: true });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)'), w20 = ler('20 - Conversas - Receber mensagem');
const w21 = ler('21 - Conversas - Responder'), w22 = ler('22 - Conversas - Enviar');

const JEAN = '5547' + '99876' + '0962', OUTRO = '5547' + '98765' + '0961';
const lerMsg = (message, de = JEAN) => new Function('$input', no(w20, 'Ler a mensagem').parameters.jsCode)(mk({ body: { event: 'messages.upsert', instance: 'maria-luisa',
  data: { key: { remoteJid: de + '@s.whatsapp.net', fromMe: false, id: 'X', addressingMode: 'pn' }, message } } }));
const hmac = (l, pessoa) => new Function('$', '$input', '$env', 'require', no(w20, 'Calcular o HMAC').parameters.jsCode)(
  x => ({ 'Ler a mensagem': mk(l) })[x], mk({ pessoa, jean: JEAN, citados: [] }), { ML_HMAC_CHAVE: 'k' }, () => crypto);

caso('o 20: o documento e o vídeo, com o arquivo, só do Jean', () => {
  const pdf = lerMsg({ documentMessage: { caption: 'material do RXSync, a apresentação', mimetype: 'application/pdf' }, base64: 'JVBERi0x' })[0].json;
  assert.equal(pdf.tipo, 'documento'); assert.equal(pdf.texto, 'material do RXSync, a apresentação'); assert.equal(pdf.arquivo, 'JVBERi0x');
  const comLegenda = lerMsg({ documentWithCaptionMessage: { message: { documentMessage: { caption: 'material da AVX, o catálogo' } } }, base64: 'JVBERi0x' })[0].json;
  assert.equal(comLegenda.tipo, 'documento'); assert.equal(comLegenda.texto, 'material da AVX, o catálogo');
  const video = lerMsg({ videoMessage: { caption: 'material da AVX, o vídeo' }, base64: 'AAAA' })[0].json;
  assert.equal(video.tipo, 'video'); assert.equal(video.arquivo, 'AAAA');
  assert.equal(lerMsg({ videoMessage: {}, base64: 'A'.repeat(22400001) })[0].json.arquivo, '', 'o vídeo grande demais');
  assert.equal(lerMsg({ documentMessage: {}, base64: 'A'.repeat(14000001) })[0].json.arquivo, '', 'o PDF grande demais');
  assert.equal(lerMsg({ conversation: 'oi' })[0].json.arquivo, '', 'o texto com arquivo');
  // O do contato segue só com o tipo, para o aviso (DEC-596): nunca o arquivo; o do Jean, para a biblioteca.
  for (const x of [pdf, { ...video, grupo: false }]) { const r = hmac(x, OUTRO)[0].json; assert.equal(r.eh_jean, false); assert.ok(!('arquivo' in r) && !('base64' in r)); }
  assert.equal(hmac(pdf, JEAN)[0].json.eh_jean, true);
  const ordem = no(w20, 'Ordem do Jean (17)').parameters.workflowInputs;
  assert.match(ordem.value.arquivo, /\['foto', 'documento', 'video'\]\.includes/);
  assert.ok(no(w17, 'Receber a ordem').parameters.workflowInputs.values.some(v => v.name === 'arquivo'));
});

const ordem = e => new Function('$input', no(w17, 'Ler a ordem').parameters.jsCode)(mk(e))[0].json;
caso('o 17: a legenda do Jean guarda; o encaminhado, o sem arquivo e o sem legenda não', () => {
  assert.deepEqual(ordem({ tipo: 'documento', texto: 'material do RXSync, a apresentação', arquivo: 'x', encaminhado: 'false' }),
    { acao: 'guardar_material', negocio: 'rxsync', nome: 'a apresentação' });
  assert.deepEqual(ordem({ tipo: 'foto', texto: 'Material da AVX: a sala de cinema', arquivo: 'x', encaminhado: 'false' }),
    { acao: 'guardar_material', negocio: 'avx', nome: 'a sala de cinema' });
  assert.equal(ordem({ tipo: 'video', texto: 'material AVX - o tour', arquivo: 'x', encaminhado: 'false' }).nome, 'o tour');
  assert.match(ordem({ tipo: 'documento', texto: 'material do RXSync, a apresentação', arquivo: 'x', encaminhado: 'true' }).texto, /encaminhado, então não guardo/);
  assert.match(ordem({ tipo: 'documento', texto: 'material do RXSync, a apresentação', arquivo: '', encaminhado: 'false' }).texto, /não chegou inteiro/);
  assert.match(ordem({ tipo: 'documento', texto: 'olha isso', arquivo: 'x', encaminhado: 'false' }).texto, /material da RXSync, a apresentação/);
  assert.match(ordem({ tipo: 'foto', texto: 'olha isso', arquivo: 'x', encaminhado: 'false' }).texto, /só entendo texto/);
  // "material da Padaria" não é a legenda de um negócio com manual.
  assert.match(ordem({ tipo: 'documento', texto: 'material da Padaria, o cardápio', arquivo: 'x', encaminhado: 'false' }).texto, /Para eu guardar/);
});
caso('o 17: "tira o material N" pede o "pode"; o resto vai à IA', () => {
  assert.deepEqual(ordem({ tipo: 'texto', texto: 'tira o material 3', encaminhado: 'false' }), { acao: 'tirar_material', material_id: '3' });
  assert.deepEqual(ordem({ tipo: 'texto', texto: 'Pode tirar o material nº 12.', encaminhado: 'false' }), { acao: 'tirar_material', material_id: '12' });
  assert.equal(ordem({ tipo: 'texto', texto: 'tira o material antigo da apresentação', encaminhado: 'false' }).acao, 'ia');
  assert.equal(ordem({ tipo: 'texto', texto: 'tira o material 3', encaminhado: 'true' }).acao, 'responder', 'o encaminhado');
  const C = w17.connections;
  assert.ok(C['Seguir com a ordem'].main[0].some(c => c.node === 'Guardar o material?') && C['Seguir com a ordem'].main[0].some(c => c.node === 'Tirar o material?'));
  assert.equal(C['Guardar o material?'].main[0][0].node, 'Guardar o material');
  assert.equal(C['Tirar o material?'].main[0][0].node, 'Pedir para tirar o material');
  assert.match(no(w17, 'Guardar o material').parameters.query, /ml\.guardar_material\(\$1, \$2, \$3\)/);
  assert.match(no(w17, 'Guardar o material').parameters.options.queryReplacement, /\$\('Receber a ordem'\)\.first\(\)\.json\.arquivo/);
  assert.match(no(w17, 'Pedir para tirar o material').parameters.query, /ml\.pedir_tirar_material\(NULLIF\(\$1::text, ''\)::bigint\)/);
  // Depois do "pode": a ordem vira o comando "material", no fim da fila dos "É o NN?".
  const prep = new Function('$input', no(w17, 'Preparar a ordem confirmada').parameters.jsCode)(mk({ o: { comando: 'tirar_material', campos: { material_id: 3, outro: 1 } } }))[0].json;
  assert.deepEqual(prep, { comando: 'material', pedido: JSON.stringify({ material_id: 3 }) });
  assert.deepEqual(C['É o 60?'].main[1], [{ node: 'É o material?', type: 'main', index: 0 }]);
  assert.equal(C['É o material?'].main[0][0].node, 'Tirar o material');
  assert.equal(C['Tirar o material'].main[0][0].node, 'Contar o material');
  assert.equal(C['Contar o material'].main[0][0].node, 'Tirar os sinais');
  // O "Pode?" de tirar conta como o "Pode?" de uma ordem guardada (o sim fraco vale nele).
  assert.match(no(w17, 'Anotar a mensagem ao Jean').parameters.options.queryReplacement, /\$\('Pedir para tirar o material'\)\.isExecuted/);
});
caso('o 17: o que ela diz ao Jean', () => {
  const contar = j => new Function('$input', no(w17, 'Contar o material').parameters.jsCode)(mk(j))[0].json.texto;
  assert.equal(contar({ m: { ok: true, material_id: 4, nome: 'a apresentação', negocio: 'rxsync', tipo: 'pdf', quantos: 4 } }),
    'Guardei o PDF, a apresentação da RXSync (o material 4). Mando nas conversas quando o manual do negócio disser que cabe, uma vez por pessoa. Agora são 4 de 30.');
  for (const [mot, re] of [['grande', /10 MB/], ['cheia', /30 materiais/], ['tipo', /PDF, imagem/], ['negocio', /AVX e da RXSync/], ['nome', /80 letras/]])
    assert.match(contar({ m: { ok: false, motivo: mot } }), re, mot);
  assert.match(contar({ m: { ok: false, motivo: 'ja_existe', material_id: 2, nome: 'o catálogo', negocio: 'avx' } }), /Já tenho o catálogo da AVX \(o material 2\)/);
  assert.equal(contar({ o: { ok: true, material_id: 2, nome: 'o catálogo', negocio: 'avx', na_fila: 1 } }), 'Tiro o catálogo da AVX (o material 2) da biblioteca, e ele não sai mais para quem ainda ia receber. Pode?');
  assert.match(contar({ o: { ok: false, motivo: 'nao_achei' } }), /Não achei esse material/);
  assert.equal(contar({ t: { ok: true, material_id: 2, nome: 'o catálogo', negocio: 'avx' } }), 'Tirei o catálogo da AVX (o material 2) da biblioteca.');
});

const montar = (materiais, modo = 'responder') => new Function('$', '$input', no(w21, 'Montar o pedido').parameters.jsCode)(nome => ({
  'Ler o contexto': mk({ c: { papel: 'prospeccao', briefing: {}, contato: { tipo: 'empresa' }, conversa: [], manual: 'm', contato_id: 2 }, materiais }),
  'Receber o pedido': mk({ modo, mensagem_id: '1' }), 'Usar a mensagem certa': undefined })[nome], mk({}))[0].json;
caso('o 21: a IA vê só o número, o nome e o tipo dos materiais que cabem, e marca um', () => {
  const sem = montar([]);
  assert.ok(!('material' in JSON.parse(sem.esquema).properties)); assert.doesNotMatch(sem.regras + sem.regras_da_conversa, /biblioteca/);
  const com = montar([{ material_id: 7, nome: 'a apresentação', tipo: 'pdf' }, { material_id: 'x; drop', nome: 'falso', tipo: 'pdf' }]);
  const esq = JSON.parse(com.esquema);
  // Sem a lista dos números no esquema (DEC-330): o esquema fica igual para todo contato com material, e o servidor
  // confere o número (ml.enfileirar_material só põe na fila um de ml.materiais_da_conversa daquela pessoa).
  assert.deepEqual(esq.properties.material, { type: 'string' }); assert.ok(esq.required.includes('material'));
  assert.equal(com.esquema, montar([{ material_id: 9, nome: 'outro', tipo: 'video' }]).esquema);
  // A lista vai nas regras desta conversa, depois do ponto de cache.
  assert.match(com.regras_da_conversa, /\[7\] a apresentação \(PDF\)/); assert.doesNotMatch(com.regras + com.regras_da_conversa, /falso/);
  assert.doesNotMatch(com.regras, /biblioteca/);
  // No retorno, nada: a ml.gravar_retorno não põe material na fila, e a IA não promete o que não vai.
  const ret = montar([{ material_id: 7, nome: 'a apresentação', tipo: 'pdf' }], 'retorno');
  assert.ok(!('material' in JSON.parse(ret.esquema).properties)); assert.doesNotMatch(ret.regras + ret.regras_da_conversa, /biblioteca/);
  assert.match(no(w21, 'Ler o contexto').parameters.query, /ml\.materiais_da_conversa\(/);
  const g = no(w21, 'Gravar a resposta').parameters;
  assert.match(g.query, /\$33 ~ '\^\[0-9\]\{1,18\}\$' AND btrim\(\$3\) <> '' THEN ml\.enfileirar_material\(\$2::bigint, substring\(\$33 from '\^\[0-9\]\{1,18\}\$'\)::bigint\)/);
  assert.match(g.options.queryReplacement, /String\(\$json\.r\.material \|\| ''\), \$json\.r\.desdiz === true \? 'true' : \(\(\$json\.revisora \|\| \{\}\)\.tentativas > 0 \? 'reescrita' : 'false'\), String\(\$json\.r\.chamar_em \|\| ''\), String\(\$json\.r\.so_robo === true\), String\(\$json\.r\.nao_e_comigo === true\), /);
  // O campo passa pela escolha do horário.
  const x = new Function('$', '$input', no(w21, 'Escolher a resposta do horário').parameters.jsCode)(
    nome => ({ 'A IA respondeu?': mk({ ok: true, r: { resposta: 'Te mando aqui', material: '7' } }), 'Receber o pedido': mk({ modo: '' }) })[nome], mk({}))[0].json;
  assert.equal(x.r.material, '7');
});
caso('o 22: o material sai pelo sendMedia da instância dela, o texto pelo sendText', () => {
  const C = w22.connections;
  assert.deepEqual(C['Pode mandar agora?'].main[0], [{ node: 'Ler o material', type: 'main', index: 0 }]);
  // O material tirado no meio do envio: o banco descarta, e o 22 segue para a próxima, sem mandar o nome como texto.
  assert.equal(C['Ler o material'].main[0][0].node, 'Material tirado?');
  assert.equal(C['Material tirado?'].main[0][0].node, 'Uma de cada vez'); assert.equal(C['Material tirado?'].main[1][0].node, 'É material?');
  assert.match(no(w22, 'Material tirado?').parameters.conditions.conditions[0].leftValue, /\$json\.mat\.descartada/);
  assert.equal(C['É material?'].main[0][0].node, 'Mandar o material (25)'); assert.equal(C['É material?'].main[1][0].node, 'Mandar pelo WhatsApp (25)');
  assert.deepEqual(C['Mandar o material (25)'], C['Mandar pelo WhatsApp (25)'], 'o resultado do envio');
  // O 25 fala com a instância ativa (DEC-261): o material pelo enviar_midia (o sendMedia), o texto pelo enviar_texto.
  const m = no(w22, 'Mandar o material (25)');
  assert.equal(m.parameters.workflowInputs.value.acao, "={{ 'enviar_midia' }}"); assert.equal(no(w22, 'Mandar pelo WhatsApp (25)').parameters.workflowInputs.value.acao, "={{ 'enviar_texto' }}");
  m.parameters.jsonBody = m.parameters.workflowInputs.value.corpo;
  const corpo = mat => JSON.parse(new Function('$', '$json', 'return ' + m.parameters.jsonBody.replace(/^=\{\{/, '').replace(/\}\}$/, ''))(
    () => mk({ destino: OUTRO }), { mat }));
  assert.deepEqual(corpo({ tipo: 'pdf', mime: 'application/pdf', base64: 'JVBE', arquivo: 'a-apresentacao.pdf' }),
    { number: OUTRO, mediatype: 'document', mimetype: 'application/pdf', media: 'JVBE', caption: '', fileName: 'a-apresentacao.pdf', delay: 4000 });
  assert.equal(corpo({ tipo: 'video', mime: 'video/mp4', base64: 'AAAA' }).mediatype, 'video');
  assert.ok(!('fileName' in corpo({ tipo: 'imagem', mime: 'image/png', base64: 'AAAA' })));
  assert.match(no(w22, 'Ler o material').parameters.query, /ml\.material_da_mensagem\(NULLIF\(\$1::text, ''\)::bigint\)/);
  for (const w of [w17, w20, w21, w22]) assert.deepEqual(perigos(w), [], w.name);
});
console.log(`Biblioteca: ${n} casos certos.`);
