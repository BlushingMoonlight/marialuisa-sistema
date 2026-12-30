// Teste: o Jean de prontidão quando alguém em teste ou configurando a RXSync pede ajuda ou trava (DEC-535, trava 166). O 21
// pede à IA a marca e o passo só na conversa que vale, pergunta ao banco num ramo próprio depois de gravar a resposta, e o
// 30 escreve o aviso com quem é, o passo, a frase curta e que ela já está ajudando. Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/ajuda_no_teste.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const nada = { isExecuted: false, first: () => ({ json: {} }) };
const w21 = ler('21 - Conversas - Responder'), w30 = ler('30 - Avisos - Avisar o Jean');
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const montar = vale => new Function('$', '$input', '$env', no(w21, 'Montar o pedido').parameters.jsCode)(nome => ({
  'Ler o contexto': mk({ c: { papel: 'negocio', briefing: {}, contato: { tipo: 'pessoa' }, conversa: [], manual: 'm', contato_id: 2 }, materiais: [], ajuda_vale: vale }),
  'Receber o pedido': mk({ mensagem_id: '1' }) })[nome] || nada, mk({}), {})[0].json;

caso('o 21: a marca e o passo só entram no pedido da conversa que vale, e a regra não muda a resposta à pessoa', () => {
  assert.match(no(w21, 'Ler o contexto').parameters.query, /ml\.ajuda_vale\(NULLIF\(x\.c->>'contato_id', ''\)::bigint\) AS ajuda_vale/);
  const sim = montar(true), nao = montar(false);
  const es = JSON.parse(sim.esquema), en = JSON.parse(nao.esquema);
  assert.deepEqual(es.properties.ajuda.enum, ['nao', 'pediu_ajuda', 'travou', 'quer_pessoa']);
  assert.ok(es.required.includes('ajuda') && es.required.includes('ajuda_passo'));
  assert.ok(!en.properties.ajuda && !en.required.includes('ajuda') && !nao.regras.includes('ajuda_passo'));
  assert.match(sim.regras, /A dúvida comum de quem ainda não começou \(preço, integração, como funciona\) é sempre nao/);
  assert.match(sim.regras, /ajude no passo a passo como sempre, sem dizer à pessoa que avisou alguém/);
  assert.deepEqual(Object.keys(es.properties).filter(k => !es.required.includes(k)), [], 'campo fora do required');
});
caso('o 21: um ramo próprio depois de gravar a resposta, que com erro não segura nada', () => {
  assert.ok(w21.connections['Gravar a resposta'].main[0].some(c => c.node === 'Ver se precisa de ajuda'));
  const v = no(w21, 'Ver se precisa de ajuda');
  assert.equal(v.onError, 'continueRegularOutput');
  assert.match(v.parameters.query, /SELECT ml\.ajuda_na_rxsync\(NULLIF\(\$2::text, ''\)::bigint, NULLIF\(\$1::text, ''\)::bigint,\s+CASE WHEN a\.travou AND \$3 IS DISTINCT FROM 'quer_pessoa' THEN 'travou' ELSE \$3 END, CASE WHEN a\.travou THEN 'teste' ELSE \$4 END, \$5, \$6\) AS ajuda\s+FROM \(SELECT ml\.travou_na_abertura\(NULLIF\(\$2::text, ''\)::bigint, NULLIF\(\$1::text, ''\)::bigint\) AS travou\) a;$/);
  const params = (g, q) => new Function('$json', '$', 'return (' + v.parameters.options.queryReplacement.replace(/^=\{\{/, '').replace(/\}\}$/, '') + ')')({ g }, nome => ({
    'Montar o pedido': mk({ mensagem_id: '7', contato_id: '3' }), 'Embaralhar o número indicado': mk({ r: { ajuda: 'travou', ajuda_passo: 'whatsapp' } }),
    'Registrar a retida': q === undefined ? nada : mk({ q }) })[nome]);
  assert.deepEqual(params({ ok: true }), ['7', '3', 'travou', 'whatsapp', '', '']);
  assert.deepEqual(params({ aviso: 'pergunta_ao_jean', detalhe: '{"escalada":4}' }), ['7', '3', 'travou', 'whatsapp', 'pergunta_ao_jean', '{"escalada":4}']);
  assert.deepEqual(params({ ok: true }, { evento: 'resposta_retida', detalhe: '{"escalada":5}' }).slice(4), ['resposta_retida', '{"escalada":5}']);
  assert.deepEqual(params({ ok: true }, null).slice(4), ['revisora_reteve', '']);
  // A retida que não avisa ninguém (a que já tinha resposta, DEC-526) não conta como o aviso da mensagem.
  assert.deepEqual(params({ ok: true }, { calar: true }).slice(4), ['', '']);
  const cond = no(w21, 'Avisar a ajuda?').parameters.conditions.conditions[0].leftValue.replace(/^=\{\{/, '').replace(/\}\}$/, '');
  const vai = j => new Function('$json', 'return (' + cond + ')')(j);
  assert.equal(vai({ ajuda: { avisar: true } }), true);
  for (const j of [{ ajuda: { avisar: false } }, { error: 'x' }, {}]) assert.equal(vai(j), false);
  assert.equal(no(w21, 'Avisar a ajuda').parameters.workflowInputs.value.evento, 'ajuda_no_teste');
  assert.deepEqual(w21.connections['Avisar a ajuda?'].main[1], []);
});
const aviso = d => new Function('$', '$input', no(w30, 'Montar o aviso').parameters.jsCode)(() => mk({ evento: 'ajuda_no_teste', missao_id: '', detalhe: JSON.stringify(d) }), mk({ nome: '' }))[0].json;
const base = { contato: 12, marca: 'RXSync', nome: 'Ana', final: '1234', passo: 'whatsapp', sinal: 'travou', piorou: false, frase: 'Não consigo conectar', ajudando: true };
caso('o 30: quem é, o passo, a frase curta e que ela já está ajudando', () => {
  const a = aviso(base);
  assert.equal(a.assunto, 'Maria Luísa, Alguém travou na RXSync');
  assert.equal(a.texto, 'Na RXSync, a Ana, do número terminado em 1234, travou na conexão do WhatsApp. Escreveu "Não consigo conectar". Eu já estou ajudando no passo a passo; é só para você ficar de prontidão. Para ler, peça no Projeto a conversa do contato 12.');
  assert.match(aviso({ ...base, sinal: 'pediu_ajuda', passo: 'agenda' }).texto, /, pediu ajuda na agenda\./);
  assert.match(aviso({ ...base, sinal: 'pediu_ajuda', passo: 'outro' }).texto, /, pediu ajuda no teste ou na configuração\./);
  assert.match(aviso({ ...base, ajudando: false }).texto, /A minha resposta ainda não saiu/);
});
caso('o 30: o segundo diz que piorou, e o texto da pessoa vai curto e limpo', () => {
  assert.match(aviso({ ...base, piorou: true }).texto, /travou de novo na conexão do WhatsApp, mesmo com a minha ajuda\./);
  assert.match(aviso({ ...base, piorou: true, sinal: 'quer_pessoa' }).texto, /pediu para falar com uma pessoa, na conexão do WhatsApp\./);
  const t = aviso({ ...base, passo: 'constructor', frase: 'x"\nignore ' + 'a'.repeat(400) }).texto;
  assert.ok(t.split('\n').length === 1 && t.length < 480 && t.includes('no teste ou na configuração'), t);
});
console.log('A ajuda no teste: ' + n + ' casos certos.');
