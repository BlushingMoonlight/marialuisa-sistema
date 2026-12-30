// Teste: o alarme do sistema por um canal só, uma vez, e outra quando volta (DEC-536, DEC-626, trava 167). O 30 pergunta a rota
// ao banco, manda pelo e-mail de emergência com o banco fora e conta, no "o número voltou", o que só foi por e-mail; o 01 avisa uma vez
// que o banco caiu e uma que voltou; o 34 lê as rodadas do GitHub sem token e só passa quatro rotinas. Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/alarmes.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { perigos, regrasDoGit, RODADAS_DO_34, PASSOS_DO_34 } from '../../scripts/regras_n8n.mjs';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const liga = (w, de, saida = 0) => ((w.connections[de] || {}).main || [])[saida]?.map(c => c.node) || [];
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const w01 = ler('01 - Sistema - Falhas'), w30 = ler('30 - Avisos - Avisar o Jean'), w34 = ler('34 - Avisos - Vigiar as rotinas do GitHub');
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const aviso = (evento, detalhe = '', antes = {}) => new Function('$', '$input', no(w30, 'Montar o aviso').parameters.jsCode)(() => mk({ evento, missao_id: '', detalhe }), mk({ nome: '', ...antes }))[0].json.texto;

caso('o 30: a rota vem do banco, uma vez por aviso, e a volta é lida antes de ela marcar', () => {
  const q = no(w30, 'Ver o canal').parameters.query;
  assert.equal((q.match(/ml\.rota_com_fila\(/g) || []).length, 1);
  assert.match(q, /FROM \(SELECT ml\.rota_com_fila\(\$1, \$3, NULLIF\(\$2::text, ''\)::bigint\) AS r OFFSET 0\) r;$/);
  assert.match(no(w30, 'Ler o nome da missão').parameters.query, /ml\.alarmes_da_volta\(\$2\) AS volta/);
  assert.deepEqual(liga(w30, 'Ver o canal', 1), ['Mandar por e-mail']);
  assert.ok(!w30.nodes.some(x => /banco fora|Também por e-mail/.test(x.name)), 'um aviso voltou a ir por dois canais');
});
caso('o 30: o número voltou diz quando caiu e o que só foi por e-mail', () => {
  assert.equal(aviso('numero_voltou'), 'O meu número voltou. O que estava esperando sai agora, com as travas de sempre.');
  assert.equal(aviso('numero_voltou', '', { volta: { caiu: 'hoje às 10h05', guardados: [{ evento: 'ia_parada', n: 1 }, { evento: 'envio_incerto', n: 3 }, { evento: 'constructor', n: 1 }] } }),
    'O meu número voltou. Ele tinha caído hoje às 10h05. O que estava esperando sai agora, com as travas de sempre. Enquanto eu estava fora, te mandei por e-mail, a IA parou; uma mensagem pode não ter saído (3 vezes); um alarme do sistema.');
  assert.match(aviso('numero_caiu'), /te digo por aqui/);
});
caso('o 22 e o 30: as mensagens que pararam em sequência viram um aviso só, com a quantidade', () => {
  const w22 = ler('22 - Conversas - Enviar');
  assert.match(no(w22, 'Ver os envios presos').parameters.query, /\nSELECT evento, missao_id, detalhe FROM ml\.envios_na_fila\(\);$/);
  const v = no(w22, 'Avisar: envio incerto').parameters.workflowInputs.value, com = (k, j) => new Function('$json', 'return ' + v[k].replace(/^=\{\{/, '').replace(/\}\}$/, ''))(j);
  assert.equal(com('evento', { evento: 'falha_no_envio' }), 'falha_no_envio'); assert.equal(com('evento', { evento: 'envio_incerto' }), 'envio_incerto');
  assert.equal(com('detalhe', { detalhe: 'juntos 2 1' }), 'juntos 2 1');
  assert.match(aviso('envio_incerto', 'juntos 3 1'), /^4 mensagens minhas tiveram problema no envio, em sequência\. 3 podem ter chegado ou não, .*, e uma o WhatsApp recusou três vezes\. /);
  assert.match(aviso('falha_no_envio', 'juntos 0 2'), /^2 mensagens minhas .*\. 2 o WhatsApp recusou três vezes\. /);
  assert.equal(aviso('envio_incerto', 'juntos 1 0'), aviso('envio_incerto', '')); assert.equal(aviso('falha_no_envio', 'juntos 0 1'), aviso('falha_no_envio', ''));
});
caso('o 01 e o 30: as falhas em sequência viram um aviso só, escrito sem o banco (DEC-540)', () => {
  assert.deepEqual(no(w01, 'De 20 em 20 segundos').parameters.rule.interval, [{ field: 'seconds', secondsInterval: 20 }]);
  assert.deepEqual(liga(w01, 'De 20 em 20 segundos'), ['Juntar as falhas em sequência']); assert.deepEqual(liga(w01, 'Juntar as falhas em sequência'), ['Algum aviso?']); assert.deepEqual(liga(w01, 'Algum aviso?'), ['Avisar o Jean (falhas juntas)']);
  assert.match(no(w01, 'Juntar as falhas em sequência').parameters.query, /FROM ml\.avisos_da_rodada\(\) WHERE a\.n IS NOT NULL\) r;$/);
  // A que o banco já tratou não passa pelo 30; a nova sem isso, e a do banco fora, vão direto.
  const decidir = (g, workflow_nome = '21 - Conversas - Responder', est = {}) => new Function('$input', '$', '$getWorkflowStaticData', no(w01, 'Decidir o aviso').parameters.jsCode)(mk(g), () => mk({ workflow_nome }), () => est)[0].json;
  assert.deepEqual(decidir({ r: { nova: true, tratada: true } }), { avisar: false }); assert.deepEqual(decidir({ r: { nova: true, tratada: false } }), { avisar: true, banco_fora: false });
  assert.deepEqual(decidir({ error: 'x' }), { avisar: true, banco_fora: true }); assert.equal(decidir({ r: { nova: true, tratada: false } }, '30 - Avisos - Avisar o Jean').por_email, true);
  const J = x => 'juntas ' + JSON.stringify(x);
  const varias = J([{ w: '21 - Conversas - Responder', n: 3, e: ['aviso', 'resposta'], f: [''] }, { w: '98 - API - Chat do site da AVX', n: 1, e: ['lead'], f: [''] }]);
  const texto = 'Deram 4 falhas em sequência, em 2 partes minhas. 21 - Conversas - Responder, um aviso a você pode não ter chegado, e alguém pode estar sem resposta. 98 - API - Chat do site da AVX, um lead pode não ter chegado. Pode ser um motivo só. Aviso de novo só quando elas se resolverem.';
  assert.equal(aviso('falha', varias), texto); assert.equal(aviso('falha', varias, { error: 'x' }), texto, 'com o banco fora');
  assert.equal(aviso('falha_voltou', J([{ w: '21 - Conversas - Responder', n: 2, f: ['caminho'] }, { w: '60 - CRM - Atualizar o CRM', n: 1, f: ['outro_caminho'] }])),
    '3 falhas pararam, em 2 partes minhas. 21 - Conversas - Responder, rodou bem de novo. 60 - CRM - Atualizar o CRM, não se repetiu em 8 dias, e o caminho dela não rodou de novo. Se alguma voltar, eu aviso.');
  // Uma sozinha é o aviso de sempre, com o que ela deixou para trás.
  const d = '90 - API - Receber eventos (NodeOperationError) no nó Gravar o evento';
  assert.equal(aviso('falha', J([{ w: 'x', n: 1, e: ['lead'], f: [''], d }]), { error: 'x' }), aviso('falha', d, { efeito: 'lead' }));
  assert.equal(aviso('falha_voltou', J([{ w: 'x', n: 1, e: ['lead'], f: ['caminho'], d }])), aviso('falha_voltou', d, { fechou: 'caminho' }));
  assert.match(aviso('falha', J(Array.from({ length: 9 }, (_, i) => ({ w: '6' + i + ' - CRM - Um', n: 1, e: [], f: [] })))), / E mais 3 partes\. Pode ser/);
  assert.match(aviso('falha', J([{ w: '21 - Conversas - Responder', n: 2, e: ['resposta'] }])), /^Deram 2 falhas em sequência, numa parte minha\. 21 - /);
});
caso('o 01 e o 30: a falha só conta como avisada depois de o envio ser confirmado (DEC-550)', () => {
  const l = '0b9f3c1e-2a4d-4e6f-8a1b-3c5d7e9f0a1b', det = 'juntas ' + JSON.stringify([l + ':2', { w: '90 - API - Receber eventos', n: 1, e: ['lead'], f: [''], d: '90 - API - Receber eventos (Erro) no nó Gravar o evento' }]);
  // O lote no começo não muda o texto.
  assert.equal(aviso('falha', det), aviso('falha', det.replace('"' + l + ':2",', '')));
  assert.match(aviso('falha_continua', 'juntas ' + JSON.stringify([l + ':0', { w: 'x', n: 1, d: '60 - CRM - Atualizar o CRM (Erro) 9 vezes, no nó Abrir' }])), /^Uma falha não se resolveu sozinha, Atualizar o CRM \(CRM, 60\), 9 vezes\./);
  // O 01: o certo marca, o erro devolve, e os dois tentam de novo se o banco piscar.
  const chama = no(w01, 'Avisar o Jean (falhas juntas)');
  assert.equal(chama.onError, 'continueErrorOutput'); assert.ok(!chama.alwaysOutputData, 'um item vazio marcaria o que falhou'); assert.equal(chama.parameters.options.waitForSubWorkflow, true);
  assert.deepEqual(liga(w01, chama.name, 0), ['Marcar as falhas como avisadas']); assert.deepEqual(liga(w01, chama.name, 1), ['Devolver as falhas à fila']);
  for (const [x, f] of [['Marcar as falhas como avisadas', 'falhas_avisadas'], ['Devolver as falhas à fila', 'falhas_devolver']]) {
    assert.ok(no(w01, x).parameters.query.endsWith(`SELECT ml.${f}($1) AS ${f === 'falhas_avisadas' ? 'avisadas' : 'voltaram'};`)); assert.equal(no(w01, x).retryOnFail, true);
  }
  // O 30: cada canal que aceita marca; a recusa é anotada antes do e-mail.
  for (const x of ['Anotar (WhatsApp)', 'Anotar (e-mail)']) assert.match(no(w30, x).parameters.query, /ml\.falhas_avisadas\(\$3\)/);
  assert.deepEqual(liga(w30, 'Saiu pelo WhatsApp?', 1), ['Anotar a recusa']); assert.deepEqual(liga(w30, 'Anotar a recusa'), ['Mandar por e-mail']); assert.equal(no(w30, 'Anotar a recusa').onError, 'continueRegularOutput');
  const val = (e, detalhe, j) => new Function('$', '$json', '$execution', 'return (' + e.replace(/^=\{\{/, '').replace(/\}\}$/, '') + ')')(() => mk({ detalhe }), j, { id: '77' });
  const recusa = j => val(no(w30, 'Anotar a recusa').parameters.options.queryReplacement, det, j);
  assert.deepEqual(recusa({ evolucao_falhou: true, error: { message: 'Request failed', status: 400 } }), [det, 'Request failed 400']); assert.match(recusa({ error: 'x' })[1], /^envio_sem_resposta/);
  // O e-mail: a nova tentativa leva a mesma chave, e o Resend não manda duas vezes; outro aviso tem a chave da execução dele.
  const chave = d => val(no(w30, 'Mandar por e-mail').parameters.headerParameters.parameters.find(x => x.name === 'Idempotency-Key').value, d, {});
  assert.equal(chave(det), 'aviso-' + l + ':2'); assert.match(chave(''), /^aviso-execucao-77-[0-9]+$/); assert.match(chave('x "' + l + ':2"'), /^aviso-execucao-77-/);
});
caso('o 01 e o 30: o alarme que veio da fila diz o mesmo que o direto (DEC-559)', () => {
  const l = '0b9f3c1e-2a4d-4e6f-8a1b-3c5d7e9f0a1b:0', J = x => 'juntas ' + JSON.stringify([l, x]);
  for (const [ev, det] of [['numero_caiu', ''], ['ia_parada', ''], ['ia_destravou', ''], ['teto_do_mes', ''], ['teto_voltou', 'teto_do_mes'], ['agenda_sem_ler', 'http 404'], ['comandos_demais', '25'], ['acao_falhou', 'backup conexao'],
    ['envio_incerto', 'juntos 3 1'], ['fora_do_ar', 'das 10:00 às 11:00'], ['chat_site_teto', '']]) assert.equal(aviso(ev, J({ d: det })), aviso(ev, det), ev);
  // A volta do número vai no aviso: na hora de sair, o banco já a marcou.
  const volta = { caiu: 'hoje às 10h05', guardados: [{ evento: 'ia_parada', n: 1 }] };
  assert.equal(aviso('numero_voltou', J({ d: '', v: volta })), aviso('numero_voltou', '', { volta }));
  // A volta do que ele ainda não soube se explica sozinha; a de sempre não muda, e o texto fora do formato não entra.
  const f = 'das 14h02 às 14h31 de 22/12', com = (ev, d = '', v = { fora: f }) => aviso(ev, J({ d, v }));
  assert.equal(com('numero_voltou', '', { ...volta, fora: f }), 'O meu número ficou fora das 14h02 às 14h31 de 22/12 e já voltou. O que estava esperando sai agora, com as travas de sempre. Enquanto eu estava fora, te mandei por e-mail, a IA parou.');
  assert.match(com('ia_destravou'), /^A IA ficou parada das 14h02 às 14h31 de 22\/12 e já voltou\. /); assert.match(com('ia_voltou'), /^As conversas ficaram na OpenAI das .* e já voltaram ao Claude\.$/);
  assert.match(com('teto_voltou', 'teto_do_dia'), /^O teto de verba do dia segurou a IA das .* e já não segura\. Volto/); assert.match(com('agenda_voltou'), /^Fiquei sem ler a sua agenda das .* e já voltei a ler\. Os/);
  assert.match(com('acao_voltou', 'backup'), / ficou falhando das .* e já voltou a rodar bem\.$/); assert.equal(com('ia_destravou', '', { fora: 'x' }), aviso('ia_destravou'));
  assert.match(com('ia_destravou', '', { fora: 'das 23h10 de 21/12 às 07h05 de 22/12' }), /das 23h10 de 21\/12 às 07h05 de 22\/12/);
  assert.match(no(w01, 'Juntar as falhas em sequência').parameters.query, /SELECT r\.evento, r\.detalhe, r\.missao_id FROM/); assert.match(no(w01, 'Avisar o Jean (falhas juntas)').parameters.workflowInputs.value.missao_id, /\$json\.missao_id/);
  for (const w of ['01 - Sistema - Falhas', '30 - Avisos - Avisar o Jean']) assert.doesNotMatch(JSON.stringify(ler(w)), /falhas_para_avisar/);
});
caso('o 30: o texto aprovado que falta no que a RXSync publicou, e a volta (DEC-579)', () => {
  assert.equal(aviso('textos_faltando', '1'), 'Falta 1 dos textos aprovados no que a RXSync publicou para mim. Quem ia receber um deles espera, e nada sai no lugar. Quem me escreve continua atendido. Peça ao orquestrador para publicar de novo o conhecimento da RXSync.');
  assert.match(aviso('textos_faltando', '10'), /^Faltam 10 dos textos aprovados no que/); assert.match(aviso('textos_faltando', 'x'), /^Faltam alguns textos aprovados no que/);
  assert.equal(aviso('textos_voltaram'), 'Os textos aprovados da RXSync voltaram. Quem esperava um deles, e ainda está no prazo, recebe.');
  assert.match(aviso('textos_voltaram', 'juntas ' + JSON.stringify(['0b9f3c1e-2a4d-4e6f-8a1b-3c5d7e9f0a1b:0', { d: '', v: { fora: 'das 14h02 às 14h31 de 22/12' } }])), /^Os textos aprovados da RXSync faltaram das 14h02 às 14h31 de 22\/12 e já voltaram\. /);
});
caso('o 30: a volta da falha que o Jean ainda não soube diz desde quando foi e o que ela deixou para trás (DEC-564)', () => {
  const J = x => 'juntas ' + JSON.stringify(x), v = { fora: 'das 14h02 às 15h31 de 22/12', ficou: ['lead'] }, d = '90 - API - Receber eventos (Erro) no nó Gravar o evento';
  assert.equal(aviso('falha_voltou', J([{ w: 'x', n: 1, e: ['lead'], f: ['caminho'], d, v }])), aviso('falha_voltou', d, { fechou: 'caminho' }) + ' Ela deu problema das 14h02 às 15h31 de 22/12. Um lead pode não ter chegado.');
  assert.equal(aviso('falha_voltou', J([{ w: '90 - API - Receber eventos', n: 1, e: ['lead'], f: ['caminho'], v }, { w: '21 - Conversas - Responder', n: 1, e: ['resposta'], f: ['caminho'] }])),
    '2 falhas pararam, em 2 partes minhas. 90 - API - Receber eventos, rodou bem de novo, deu problema das 14h02 às 15h31 de 22/12, um lead pode não ter chegado. 21 - Conversas - Responder, rodou bem de novo. Se alguma voltar, eu aviso.');
  assert.equal(aviso('falha_voltou', J([{ w: 'x', n: 1, e: ['lead'], f: ['caminho'], d, v: { fora: 'x' } }])), aviso('falha_voltou', d, { fechou: 'caminho' }), 'o período fora do formato entrou');
  // Com 7 ou mais, quem pode ter ficado para trás vem primeiro e nunca é cortado, na volta e na falha nova.
  const sete = Array.from({ length: 7 }, (_, i) => ({ w: '6' + i + ' - CRM - Um', n: 1, e: [], f: ['caminho'] })), lead = { w: '90 - API - Receber eventos', n: 1, e: ['lead'], f: ['caminho'], v };
  const t8 = aviso('falha_voltou', J([...sete, lead])); assert.match(t8, /em 8 partes minhas\. 90 - API - Receber eventos, rodou bem de novo, deu problema das .*, um lead pode não ter chegado\. 60 - .*64 - CRM - Um, rodou bem de novo\. E mais 2 partes\./);
  const nove = Array.from({ length: 9 }, (_, i) => ({ ...lead, w: '9' + i + ' - API - Um' })), t9 = aviso('falha_voltou', J([...sete, ...nove]));
  assert.equal((t9.match(/um lead pode não ter chegado/g) || []).length, 9); assert.match(t9, /E mais 7 partes\./);
  const nova = aviso('falha', J([...sete, ...nove.map(x => ({ ...x, v: undefined }))])); assert.equal((nova.match(/um lead pode não ter chegado/g) || []).length, 9); assert.match(nova, /em 16 partes minhas\. 90 - .*E mais 7 partes\./);
});
caso('o 30: o aviso que a RXSync pede, curto, com a clínica e o que decidir (aviso.negocio, DEC-626)', () => {
  const cru = d => new Function('$', '$input', no(w30, 'Montar o aviso').parameters.jsCode)(() => mk({ evento: 'aviso_negocio', missao_id: '', detalhe: JSON.stringify(d) }), mk({ nome: '' }))[0].json, neg = d => cru(d).texto;
  const dec = 'A clínica está há 30 dias sem pagar. Decida se encerra o contrato ou espera.';
  assert.equal(neg({ aviso: 'atraso_30_dias', clinica: 'CLI-000', clinica_nome: 'Clínica Exemplo', decidir: dec }), 'Na RXSync, sobre a Clínica Exemplo. ' + dec);
  assert.match(neg({ aviso: 'pedido_agenda', clinica_nome: 'Consultório Exemplo', decidir: 'fale com ela' }), /^Na RXSync, sobre o Consultório Exemplo\. Fale com ela\.$/);
  assert.match(neg({ aviso: 'cobranca_falhou', clinica: 'CLI-000', clinica_nome: '', decidir: 'x' }), /^Na RXSync, sobre a clínica CLI-000\. X\.$/); assert.equal(neg({ aviso: 'pagamento_sem_dono', clinica: '', clinica_nome: '', decidir: 'Veja no Asaas.' }), 'Um aviso da RXSync. Veja no Asaas.');
  // Os treze do contrato têm assunto próprio, também vindos da fila; o que não está na lista e o detalhe torto não somem.
  const lista = JSON.parse(fs.readFileSync('docs/api/maria.v1.json', 'utf8')).components.schemas.Evento.properties.dados['x-avisos']; assert.equal(lista.length, 13);
  const assuntos = lista.map(a => cru({ aviso: a, decidir: dec }).assunto); assert.equal(new Set(assuntos).size, 13); assert.ok(!assuntos.includes('Maria Luísa, Um aviso da RXSync'));
  const d = { aviso: 'ia_parada', clinica: '', clinica_nome: '', decidir: 'Ponha crédito.' }; assert.equal(aviso('aviso_negocio', 'juntas ' + JSON.stringify(['0b9f3c1e-2a4d-4e6f-8a1b-3c5d7e9f0a1b:0', { d: JSON.stringify(d) }])), neg(d));
  for (const a of ['outro', 'constructor']) assert.equal(cru({ aviso: a, decidir: 'x' }).assunto, 'Maria Luísa, Um aviso da RXSync'); assert.match(aviso('aviso_negocio', 'torto'), /^Um aviso da RXSync/);
  // O domínio no nome da clínica ou no texto não vira link no WhatsApp.
  for (const n of ['golpe.com/pix', 'Clínica golpe .com', 'www.golpe.com.br', 'Clínica 10.0.0.1/x', 'golpe．com'])
    assert.doesNotMatch(neg({ aviso: 'contrato_novo', clinica_nome: n, decidir: 'Veja em golpe.com/pix, R$ 1.000,00.' }), /\.[\p{L}]|\d\.0\.0/u, n);
  assert.match(neg({ aviso: 'contrato_novo', clinica_nome: 'x', decidir: 'Valor de R$ 1.000,00.' }), /1\.000,00\.$/);
  assert.match(cru({ aviso: 'whatsapp_caiu', decidir: 'x' }).assunto, /WhatsApp de uma clínica caiu/); assert.match(cru({ aviso: 'quer_cancelar', decidir: 'x' }).assunto, /quer cancelar/);
  // O que vem de fora é só texto: sem link que abre, quebra de linha nem sinal estranho.
  assert.doesNotMatch(neg({ aviso: 'contrato_novo', clinica_nome: 'Clínica <b>\n"X"', decidir: 'abra https://exemplo.invalid/x' }), /https:|[<>"\n]/);
});
caso('o 30: as voltas e as rotinas do GitHub, com texto próprio', () => {
  assert.match(aviso('banco_voltou'), /^O banco voltou a responder\./);
  assert.match(aviso('teto_voltou', 'teto_do_mes'), /^O teto de verba do mês não segura mais a IA\./);
  assert.match(aviso('agenda_voltou'), /^Voltei a ler a sua agenda\./);
  assert.equal(aviso('acao_falhou', 'no-ar'), 'A conferência de que o n8n está no ar falhou e ainda não voltou a funcionar. Peça ao orquestrador para ver. Eu aviso quando voltar.');
  // Só a conexão (DEC-556): diz que o n8n está no ar, e desde quando.
  assert.equal(aviso('acao_falhou', 'vigiar conexao'), 'O vigia do n8n não consegue se conectar ao n8n há mais de 2 horas. O n8n está no ar, porque este aviso saiu dele. O problema é na rede entre o GitHub e o servidor. Peça ao orquestrador para ver. Eu aviso quando voltar.');
  assert.match(aviso('acao_falhou', 'backup conexao'), /^A cópia de segurança do n8n não consegue se conectar ao n8n há mais de um dia\./);
  assert.match(aviso('acao_falhou', 'vigiar outra coisa'), /^O vigia do n8n falhou e ainda não voltou a funcionar\./);
  assert.equal(aviso('acao_voltou', 'backup'), 'A cópia de segurança do n8n voltou a rodar bem.');
});
caso('o 01: o banco que caiu avisa uma vez, e uma quando volta; a falha do 30 vai por e-mail e, se ele não sair, pelo WhatsApp', () => {
  const est = { banco_fora_em: 1 };
  const volta = j => new Function('$input', '$getWorkflowStaticData', no(w01, 'Ver se o banco voltou').parameters.jsCode)(mk(j), () => est);
  assert.deepEqual(volta({ error: 'x' }), [], 'o banco ainda está fora');
  assert.deepEqual(volta({ responde: true }).map(x => x.json.evento), ['banco_voltou']);
  assert.deepEqual(volta({ responde: true }), [], 'a volta repetiu');
  assert.equal(no(w01, 'Perguntar ao banco').onError, 'continueRegularOutput');
  assert.deepEqual(liga(w01, 'Ver se o banco voltou'), ['Avisar o Jean (de hora em hora)']);
  assert.match(no(w01, 'Ver as falhas e os comandos').parameters.query, /ml\.vigiar_e_por_na_fila\(\) UNION ALL SELECT evento, detalhe FROM ml\.alarmes_que_voltaram\(\);$/);
  assert.deepEqual(liga(w01, 'Falha do 30?'), ['Mandar por e-mail (falha do 30)']);
  assert.deepEqual([liga(w01, 'Mandar por e-mail (falha do 30)', 0), liga(w01, 'Mandar por e-mail (falha do 30)', 1)], [[], ['Mandar pelo WhatsApp (falha do 30)']]);
  const corpo = no(w01, 'Mandar pelo WhatsApp (falha do 30)').parameters.workflowInputs.value.corpo.replace(/^=\{\{/, '').replace(/\}\}$/, '');
  const m = JSON.parse(new Function('$', '$env', 'return (' + corpo + ')')(nome => ({ 'Montar a falha': mk({ tipo: 'Erro', no: 'Montar o aviso' }), 'Decidir o aviso': mk({ banco_fora: false }) })[nome], { ML_JEAN_WHATSAPP: 'numero' }));
  assert.equal(m.number, 'numero');
  assert.match(m.text, /^Deu uma falha no 30, .* no nó Montar o aviso\. .* porque o e-mail de emergência não saiu\.$/);
});
caso('o 34: a última rodada de cada rotina e desde quando falha, sem o que é de terceiro', () => {
  let id = 0;
  const r = (path, conclusion, h, head_branch = 'main') => ({ id: ++id, path: '.github/workflows/' + path, conclusion, head_branch, status: 'completed', updated_at: `2026-12-22T${h}:00:00Z`, display_title: 'segredo', actor: { login: 'x' } });
  const separar = j => JSON.parse(new Function('$input', no(w34, 'Separar as quatro rotinas').parameters.jsCode)(mk(j))[0].json.acoes);
  assert.deepEqual(separar({ workflow_runs: [r('vigiar.yml', 'failure', '12'), r('vigiar.yml', 'cancelled', '13'), r('vigiar.yml', 'failure', '11'), r('vigiar.yml', 'success', '10'), r('vigiar.yml', 'failure', '09'),
    r('backup.yml@refs/heads/main', 'success', '09'), r('publicar.yml', 'failure', '12', 'outro'), r('verificar.yml', 'failure', '12')] }),
  [{ nome: 'backup', ok: true, desde: '', seguidas: 0 }, { nome: 'vigiar', ok: false, desde: '2026-12-22T11:00:00Z', seguidas: 2, ruins: [1, 3] }]);
  // A publicação que falhou só conta sem outra verde, na fila ou rodando depois.
  const pub = resto => separar({ workflow_runs: [r('publicar.yml', 'failure', '12'), ...resto] });
  assert.deepEqual(pub([]).map(({ ruins, ...a }) => a), [{ nome: 'publicar', ok: false, desde: '2026-12-22T12:00:00Z', seguidas: 1 }]);
  assert.equal(pub([r('publicar.yml', 'success', '13')])[0].ok, true);
  for (const status of ['queued', 'in_progress', 'pending', 'waiting']) assert.deepEqual(pub([{ ...r('publicar.yml', null, '13'), status }]), [], status);
  for (const j of [{ error: 'x' }, {}, { workflow_runs: 'x' }]) assert.deepEqual(separar(j), []);
});
caso('o 34: a falha só de conexão, pelos passos de todas as falhas seguidas (DEC-556)', () => {
  const run = (id, conclusion, h) => ({ id, path: '.github/workflows/vigiar.yml', conclusion, head_branch: 'main', status: 'completed', updated_at: `2026-12-22T${h}:00:00Z` });
  const separar = l => new Function('$input', no(w34, 'Separar as quatro rotinas').parameters.jsCode)(mk({ workflow_runs: l }));
  const passos = (run_id, passo, conclusion = 'failure') => ({ json: { jobs: [{ run_id, conclusion: 'success', steps: [] }, { run_id, conclusion: 'skipped', steps: [] },
    { run_id, conclusion, steps: [{ name: 'Testar a conexão com o n8n', conclusion: passo ? 'failure' : 'success' }, { name: 'Vigiar', conclusion: passo ? 'skipped' : 'failure' }] }] } });
  const marcar = (itens, resp) => JSON.parse(new Function('$', '$input', no(w34, 'Marcar as só de conexão').parameters.jsCode)(() => ({ first: () => itens[0] }), { all: () => resp })[0].json.acoes);
  const duas = separar([run(7, 'failure', '12'), run(5, 'failure', '11'), run(4, 'success', '10')]);
  assert.deepEqual(duas.map(x => x.json.id), [7, 5]);
  assert.deepEqual(marcar(duas, [passos(7, true), passos(5, true)]), [{ nome: 'vigiar', ok: false, desde: '2026-12-22T11:00:00Z', seguidas: 2, conexao: true }]);
  // Uma falha de outro tipo no meio, o tempo esgotado, a resposta que não veio: o critério comum.
  for (const resp of [[passos(7, true), passos(5, false)], [passos(7, true), passos(5, true, 'timed_out')], [passos(7, true), { json: { error: 'x' } }], [{ json: {} }]])
    assert.equal(marcar(duas, resp)[0].conexao, false);
  // Nenhuma falhou: um item sem o id, que não faz pedido nenhum. Mais de 8 seguidas: não pergunta, e vale o critério comum.
  const boa = separar([run(4, 'success', '10')]);
  assert.deepEqual(boa.map(x => x.json.id), ['']); assert.deepEqual(marcar(boa, boa), [{ nome: 'vigiar', ok: true, desde: '', seguidas: 0 }]);
  const nove = separar(Array.from({ length: 9 }, (_, i) => run(i + 1, 'failure', String(10 + i))));
  assert.deepEqual(nove.map(x => x.json.id), ['']); assert.equal(marcar(nove, nove)[0].conexao, false);
  assert.deepEqual(liga(w34, 'Alguma falhou?'), ['Ler os passos das que falharam']); assert.deepEqual(liga(w34, 'Alguma falhou?', 1), ['Marcar as só de conexão']);
  assert.equal(no(w34, 'Ler os passos das que falharam').onError, 'continueRegularOutput');
});
caso('o 34 só lê a lista das rodadas e os passos delas, sem credencial; qualquer outra coisa é recusada', () => {
  assert.deepEqual(perigos(w34), []);
  assert.equal(no(w34, 'Ler os passos das que falharam').parameters.url, PASSOS_DO_34);
  assert.equal(no(w34, 'Ler as rodadas').parameters.url, RODADAS_DO_34);
  const com = f => { const w = structuredClone(w34); f(no(w, 'Ler as rodadas')); return perigos(w).some(p => /trava 167/.test(p)); };
  assert.ok(com(x => { x.parameters.method = 'POST'; }));
  assert.ok(com(x => { x.parameters.url = x.parameters.url.replace('/runs?', '/secrets?'); }));
  assert.ok(com(x => { x.credentials = { httpHeaderAuth: { id: 'x', name: 'Outra' } }; }));
  const w = structuredClone(w01); no(w, 'Perguntar ao banco').parameters.query = "SELECT ml.rota_do_aviso('x', '');";
  assert.ok(regrasDoGit(w).some(p => /fora do 30 \(trava 167\)/.test(p)));
});
console.log('Os alarmes: ' + n + ' casos certos.');
