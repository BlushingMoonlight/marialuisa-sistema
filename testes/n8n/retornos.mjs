// Teste: os retornos e o acompanhamento do CRM (DEC-182 a DEC-184, DEC-186, DEC-189, DEC-192, trava 52). O 61 fecha os
// que acabaram e chama o 21 no modo retorno; o 21 monta o pedido do retorno (a regra acima do manual, sem foto, sem a
// mensagem) e grava pela ml.gravar_retorno; o acompanhamento depois da missão conversa como na prospecção; o "agora não"
// com a data no prazo; o 30 tem o aviso do fim dos retornos.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/retornos.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const w21 = ler('21 - Conversas - Responder'); const w61 = ler('61 - CRM - Retornos'); const w30 = ler('30 - Avisos - Avisar o Jean');
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), isExecuted: true });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const pedido = (modo, extra, entrada = {}) => new Function('$', no(w21, 'Montar o pedido').parameters.jsCode)(nome => ({
  'Ler o contexto': mk({ c: { papel: 'prospeccao', negocio: 'exemplo', briefing: { objetivo: 'prospecção' }, conversa: [], contato: { estado: 'interessado' }, contato_id: 7, ...extra } }),
  'Usar a mensagem certa': { isExecuted: false }, 'Receber o pedido': mk({ modo, mensagem_id: modo === 'retorno' ? '' : 9, imagem: 'x', imagem_tipo: 'image/png', ...entrada }),
  'Ler as fotos': { isExecuted: false } })[nome])[0].json;

caso('o 61: de meia em meia hora, o fim dos retornos e os retornos, sem guardar execuções', () => {
  assert.equal(w61.active, true);
  assert.equal(w61.settings.saveDataSuccessExecution, 'none'); assert.equal(w61.settings.saveDataErrorExecution, 'none');
  assert.equal(w61.settings.availableInMCP, false);
  assert.deepEqual(no(w61, 'De meia em meia hora').parameters.rule.interval[0], { field: 'minutes', minutesInterval: 30 });
  assert.match(no(w61, 'Fechar os que acabaram').parameters.query, /ml\.retornos_a_fazer\(0\)[\s\S]*ml\.fim_dos_retornos\(r\.relacao_id\)[\s\S]*r\.acao = 'fim'/);
  assert.match(no(w61, 'Quais retornos').parameters.query, /ml\.retornos_a_fazer\(10\) WHERE acao = 'retorno'/);
  const e = no(w61, 'Escrever o retorno (21)').parameters;
  assert.equal(e.workflowId.value, 'nome:21 - Conversas - Responder'); assert.equal(e.mode, 'each');
  assert.equal(e.workflowInputs.value.modo, "={{ 'retorno' }}"); assert.match(e.workflowInputs.value.relacao_id, /relacao_id/);
  assert.equal(no(w61, 'Avisar o Jean').parameters.workflowId.value, 'nome:30 - Avisos - Avisar o Jean');
});
caso('o 21 recebe a relação e lê o contexto do retorno', () => {
  assert.ok(no(w21, 'Receber o pedido').parameters.workflowInputs.values.some(v => v.name === 'relacao_id'));
  const l = no(w21, 'Ler o contexto').parameters;
  assert.match(l.query, /WHEN \$3 = 'retorno' THEN ml\.contexto_do_retorno\(NULLIF\(\$4::text, ''\)::bigint\)/);
  const r = new Function('$json', 'return ' + l.options.queryReplacement.slice(3, -2))({ modo: 'retorno', relacao_id: 5, mensagem_id: 'x', contato_id: 'y' });
  assert.deepEqual(r, ['', '', 'retorno', '5']);
});
caso('o pedido do retorno: a regra acima do manual, sem foto, sem a mensagem, e a relação junto', () => {
  const p = pedido('retorno', { relacao_id: 5, retorno: { numero: 1, ultimo: false, motivo: 'sumiu' } }, { relacao_id: '5' });
  // A regra do retorno vai nas regras desta conversa, depois do ponto de cache (DEC-330).
  assert.match(p.regras_da_conversa, /UM RETORNO \(DEC-182\): a pessoa conversou com você antes e parou de responder/);
  assert.match(p.regras_da_conversa, /sem cobrar a resposta, sem "só passando para lembrar"/);
  assert.match(p.regras_da_conversa, /Nunca diga que é um retorno automático/);
  assert.doesNotMatch(p.regras, /UM RETORNO/);
  assert.match(p.pedido, /Tarefa: um retorno a quem parou de responder \(o 1º\)/);
  assert.equal(p.imagens, '[]'); assert.equal(p.mensagem_id, ''); assert.equal(p.relacao_id, '5'); assert.equal(p.modo, 'retorno');
  assert.match(p.regras, /Responda só com o JSON pedido/);
});
caso('o retorno da proposta pergunta se viu, sem negociar; o do "agora não", na data; o último fecha sem pressão', () => {
  assert.match(pedido('retorno', { retorno: { numero: 1, motivo: 'proposta' } }).regras_da_conversa, /se a pessoa conseguiu ver e se ficou alguma dúvida, sem negociar/);
  assert.match(pedido('retorno', { retorno: { numero: 1, motivo: 'agora_nao' } }).regras_da_conversa, /a data chegou/);
  const u = pedido('retorno', { retorno: { numero: 2, ultimo: true, motivo: 'sumiu' } }).regras_da_conversa;
  assert.match(u, /É o último retorno: feche sem pressão/); assert.match(u, /Não diga que é o último/);
});
caso('o 21 grava o retorno pela ml.gravar_retorno, e com compromisso nada sai', () => {
  const g = no(w21, 'Gravar o retorno').parameters;
  assert.match(g.query, /ml\.gravar_retorno\(NULLIF\(\$1::text, ''\)::bigint, CASE WHEN \$3 = 'true' THEN '' ELSE \$2 END\)/);
  assert.deepEqual(no(w21, 'Gravar o retorno').credentials, no(w21, 'Gravar a resposta').credentials);
  assert.match(no(w21, 'É retorno?').parameters.conditions.conditions[0].leftValue, /\['retorno', 'retomada'\]\.includes\(\$\('Montar o pedido'\)\.first\(\)\.json\.modo\)/);
});
caso('fora do retorno, nada muda: a foto e a mensagem continuam', () => {
  const p = pedido('nova', {});
  assert.doesNotMatch(p.regras + p.regras_da_conversa, /UM RETORNO|DEC-184/);
  assert.equal(JSON.parse(p.imagens).length, 1); assert.equal(p.mensagem_id, '9'); assert.equal(p.relacao_id, '');
});
caso('o acompanhamento depois da missão conversa como na prospecção, sem a regra do fim da missão', () => {
  const p = pedido('nova', { acompanhamento: true, depois_da_missao: false });
  assert.match(p.regras_da_conversa, /continua acompanhando a conversa \(DEC-184\)/);
  assert.doesNotMatch(p.regras + p.regras_da_conversa, /A MISSÃO COM ESTE CONTATO ACABOU/);
});
caso('o "agora não" na prospecção, com a data no prazo', () => {
  const p = pedido('nova', {});
  assert.ok(JSON.parse(p.esquema).properties.estado.enum.includes('agora_nao'));
  assert.match(p.regras, /agora_nao \(disse que agora não, mas que pode ser mais para a frente; .* ponha em prazo o dia em que você volta, AAAA-MM-DD, DEC-189\)/);
  assert.ok(!JSON.parse(pedido('nova', { papel: 'orcamento' }).esquema).properties.estado.enum.includes('agora_nao'));
});
caso('o 30: o aviso do fim dos retornos de um lead', () => {
  const js = w30.nodes.find(x => (x.parameters.jsCode || '').includes('TEXTOS')).parameters.jsCode;
  assert.match(js, /fim_dos_retornos: fimNaEncerrada\n\s+\? \['A missão acabou com um lead em aberto',[\s\S]*: \['Um lead parou de responder', \(sabe \? maiuscula\(naCom\(quem\)\) : na \+ 'um lead'\) \+ ' parou de responder, e os meus retornos acabaram\. Não marquei como perdido: o próximo passo é seu/);
});
{
  // Os 3 retornos da venda da RXSync (DEC-603): um assunto diferente em cada, e só o 3º diz que não vai insistir; nos outros, como antes.
  const js = JSON.parse(fs.readFileSync('n8n/21 - Conversas - Responder.json', 'utf8')).nodes.map(n => n.parameters.jsCode || '').find(c => c.includes('const RETORNO = !retorno'));
  const regra = rt => new Function('rt', 'retorno', js.slice(js.indexOf('const outroRetorno ='), js.indexOf('\n];', js.indexOf('const RETORNO = !retorno')) + 3) + '\nreturn RETORNO.join(" ");')(rt, true);
  assert.doesNotMatch(regra({ numero: 1, de: 3, ultimo: false }), /insistir|o assunto é outro/); assert.match(regra({ numero: 2, de: 3, ultimo: false }), /É o 2º retorno: o assunto é outro.*Não diga que vai escrever de novo/);
  assert.match(regra({ numero: 3, de: 3, ultimo: true }), /ainda não apareceu nesta conversa.*você não vai insistir/); assert.doesNotMatch(regra({ numero: 3, de: 3, ultimo: true }), /Não diga que é o último/);
  assert.match(regra({ numero: 1, de: null, ultimo: true }), /Não diga que é o último nem que não vai mais escrever/); assert.doesNotMatch(regra({ numero: 1, ultimo: true }), /insistir/);
}
// O 2º e o 3º da venda da RXSync (DEC-604), com os casos inventados do testes/ensaio/retornos_casos.mjs: a regra no pedido do 21 e o conferidor do texto.
const { CASOS, nosDoRetorno, lerNo, defeitos } = await import('../ensaio/retornos_casos.mjs');
const { doGit, pedidoDoRetorno } = await import('../ensaio/retornos.mjs');
const git = doGit(), js = (w, nome) => no(w, nome).parameters.jsCode;
caso('no 21, a regra do 2º e do 3º; o 1º fica como estava, e nenhum retorno leva a oferta direta, que diz que a pessoa respondeu', () => {
  const regra = (k, numero) => pedidoDoRetorno(k, numero, 'Um 2º inventado', git).p.regras_da_conversa, fria = CASOS.find(k => k.fria);
  for (const k of CASOS) for (const x of [2, 3]) {
    const r = regra(k, x); assert.doesNotMatch(r, /A OFERTA DIRETA|lembrando um detalhe de negócio/); assert.match(r, /sem repetir o que já disse\. Frases curtas/); assert.match(r, /Não suponha o que a pessoa não contou/);
  }
  assert.match(regra(fria, 2), /No máximo três frases curtas/); assert.doesNotMatch(regra(fria, 3), /três frases/); assert.match(regra(fria, 2), /não o mesmo com outras palavras.*Não diga que vai escrever de novo/); assert.match(regra(fria, 3), /duas frases no máximo.*Tema já falado \(teste, agenda, preço, noite\) não conta como novo/);
  // O 1º e o último de quem não tem os 3: a regra de sempre, sem a oferta direta. A resposta na prospecção fria continua com ela.
  const com = retorno => { const { nos } = nosDoRetorno(fria, 2, '', git); nos['Ler o contexto'].c.retorno = retorno; return new Function('$', '$input', js(w21, 'Montar o pedido'))(lerNo(nos), {})[0].json.regras_da_conversa; };
  for (const rt of [{ numero: 1, de: 3, ultimo: false, motivo: 'sumiu' }, { numero: 2, ultimo: true, motivo: 'sumiu' }]) { const r = com(rt); assert.match(r, /lembrando um detalhe de negócio/); assert.doesNotMatch(r, /A OFERTA DIRETA|Não suponha|robô \(/); }
  const { nos } = nosDoRetorno(fria, 2, '', git); nos['Receber o pedido'] = { modo: 'nova', mensagem_id: '5' }; delete nos['Ler o contexto'].c.retorno;
  assert.match(new Function('$', '$input', js(w21, 'Montar o pedido'))(lerNo(nos), {})[0].json.regras_da_conversa, /A OFERTA DIRETA/);
});
caso('o conferidor acusa o texto ruim e deixa passar o bom', () => {
  const precos = ['R$ 299', 'R$ 2.990'], conversa = [{ de: 'voce', texto: CASOS[0].primeiro }], d = (t, x = 2) => defeitos(t, x, conversa, precos);
  for (const t of ['Oi, a recepção pode assumir qualquer conversa quando quiser. Quer ver como fica?', 'É só preencher os horários no painel', 'Na correria do dia, a recepção fica com o resto', 'No painel dá pra bloquear um horário da agenda',
    'O Essencial custa R$ 299 por mês', 'São 299 por mês, sem fidelidade', 'Com o Google Agenda não conecta, mas dá pra trazer por arquivo', 'O teste sai em 15 minutos', 'O painel mostra a meta do mês']) assert.deepEqual(d(t), [], t);
  for (const t of ['Dá pra cancelar com 30 dias de aviso. Não vou insistir, é só me chamar', 'A equipe acompanha tudo. Não te chamo de novo, fica à vontade pra me procurar']) assert.deepEqual(d(t, 3), [], t);
  for (const t of ['Ainda tá aí?', 'Oi, não recebi resposta', 'Pensou no assunto?', 'Imagino que você não teve tempo de me responder', 'Te chamo na sexta', 'Escrevo de novo semana que vem', 'Ela integra direto com o Google Agenda',
    'Fica por 199 no primeiro mês', 'São 250 reais', 'Consigo um desconto pra você', 'Oi 😊', 'O Jean mandou um oi', 'Sai por R$ 199', 'Uma. Duas. Três. Quatro.', 'O WhatsApp pode bloquear o número', 'A Meta não gosta disso',
    'Corre que acaba', 'Vale saber que a equipe acompanha', 'Não vou insistir', CASOS[0].primeiro, '']) assert.notDeepEqual(d(t), [], t);
  assert.notDeepEqual(d('A recepção pode assumir', 3), []);
});
console.log(`\n${n} casos do retorno passaram.`);
