// Teste: os workflows 63 e 64, o CRM dos leads da RXSync (DEC-580, DEC-581, trava 171). O 63 manda só ao /webhook/maria/crm, com a chave de
// contar, e o 64 pergunta só ao /webhook/maria/crm/agenda, com a de ler; nada fica guardado nas execuções; o código e a resposta voltam na ordem;
// a resposta é dado e só vai ao banco; só a falha que continua para com erro, sem dado de pessoa; e a rodada que ainda espera não conta como
// sucesso. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/crm_rxsync.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { perigos } from '../../scripts/regras_n8n.mjs';

let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const mk = lista => ({ first: () => ({ json: lista[0] || {} }), all: () => lista.map(j => ({ json: j })) });
const rodar = (no, $input) => new Function('$input', no.parameters.jsCode)($input);
const exp = (t, $input, $) => new Function('$input', '$', 'return ' + t.replace(/^=\{\{/, '').replace(/\}\}$/, ''))($input, $);
const HOST = 'https://rxsync-n8nwithpostgres-a30144-187-127-49-110.sslip.io';
const W = [
  { w: ler('63 - CRM - Mandar à RXSync'), ler: 'Ler a fila do CRM', separar: 'Separar os envios', mandar: 'Mandar à RXSync', url: '/webhook/maria/crm', cred: 'Saída para o RXSync (x-ml-chave)', ver: /ml\.crm_da_rodada\(\$1::text\)/, grava: /ml\.crm_resultados/, relogio: { field: 'seconds', secondsInterval: 20 } },
  { w: ler('64 - CRM - Ler da RXSync'), ler: 'Ler as perguntas do CRM', separar: 'Separar as perguntas', mandar: 'Perguntar à RXSync', url: '/webhook/maria/crm/agenda', cred: 'Estado da RXSync (x-ml-chave de leitura)', ver: /ml\.crm_perguntas\(\)/, grava: /ml\.crm_respostas/, relogio: { field: 'minutes', minutesInterval: 10 } },
];
const no = (d, nome) => { const x = d.w.nodes.find(y => y.name === nome); assert.ok(x, `${d.w.name}: sem o nó ${nome}`); return x; };

caso('as regras de perigo; sem execuções guardadas e fora do MCP; só estes dois mexem no CRM da RXSync', () => {
  for (const d of W) {
    assert.deepEqual(perigos(d.w), []);
    assert.equal(d.w.settings.availableInMCP, false); assert.equal(d.w.settings.errorWorkflow, 'nome:01 - Sistema - Falhas');
    assert.equal(d.w.settings.saveDataSuccessExecution, 'none'); assert.equal(d.w.settings.saveDataErrorExecution, 'none'); assert.equal(d.w.settings.saveManualExecutions, false);
    assert.deepEqual(d.w.nodes.find(x => /scheduleTrigger/.test(x.type)).parameters.rule.interval, [d.relogio]);
  }
  assert.equal(no(W[0], 'Ler a fila do CRM').parameters.options.queryReplacement, '={{ [ $env.ML_JEAN_WHATSAPP ] }}');
  const outros = fs.readdirSync('n8n').filter(f => f.endsWith('.json') && !/^6[34] /.test(f)).filter(f => /maria\/crm/.test(fs.readFileSync('n8n/' + f, 'utf8')));
  assert.deepEqual(outros, []);
});

caso('cada um no caminho e com a chave dele; o corpo é o do banco', () => {
  for (const d of W) {
    const a = no(d, d.mandar);
    assert.equal(a.parameters.url, HOST + d.url); assert.equal(a.parameters.method, 'POST');
    assert.equal(a.credentials.httpHeaderAuth.name, d.cred);
    assert.equal(a.parameters.jsonBody, '={{ JSON.stringify($json.corpo) }}');
    assert.deepEqual(a.parameters.options.response.response, { fullResponse: true, neverError: true });
    assert.equal(a.onError, 'continueRegularOutput');
    assert.match(no(d, d.ler).parameters.query, d.ver); assert.match(no(d, 'Gravar as respostas').parameters.query, d.grava);
  }
});

caso('separar: só o que tem a forma certa; sem envio, a falha que continua para com erro', () => {
  const s = no(W[0], 'Separar os envios'); const corpo = { versao: 1, tipo: 'crm.atividade' };
  assert.deepEqual(rodar(s, mk([{ s: { envios: [{ id: 'f7', corpo }, { id: 'p8', corpo }, { id: '9', corpo }, { id: 'f1' }], alerta: null } }])), [{ json: { id: 'f7', corpo } }, { json: { id: 'p8', corpo } }]);
  assert.deepEqual(rodar(s, mk([{ s: { envios: [], alerta: null } }])), []);
  assert.throws(() => rodar(s, mk([{ s: { envios: [], alerta: 'O CRM da RXSync não está em dia: 2 recusado(s)' } }])), /não está em dia/);
  const q = no(W[1], 'Separar as perguntas');
  assert.deepEqual(rodar(q, mk([{ s: [{ id: 'agenda', corpo: { tipo: 'agenda', ate: '2026-12-23' } }, { id: 'apagar', corpo: { tipo: 'apagar' } }] }])), [{ json: { id: 'agenda', corpo: { tipo: 'agenda', ate: '2026-12-23' } } }]);
  assert.deepEqual(rodar(q, mk([{ s: [] }])), []);
});

caso('gravar: o código e a resposta na ordem; sem resposta vira 0, e a resposta grande demais não entra', () => {
  for (const d of W) {
    const g = no(d, 'Gravar as respostas'); assert.equal(g.executeOnce, true);
    const lidos = mk([{ id: 'p1' }, { id: 'f2' }, { id: 'f3' }, { id: 'f4' }]);
    const volta = mk([{ statusCode: 202, body: { lead: 'LEAD-000123' } }, { error: { message: 'sem rede' } }, { statusCode: 409, body: { erro: 'versao_velha' } }, { statusCode: 200, body: { x: 'a'.repeat(70000) } }]);
    const [p] = exp(g.parameters.options.queryReplacement, volta, nome => { assert.equal(nome, d.separar); return lidos; });
    assert.deepEqual(JSON.parse(p), [{ id: 'p1', codigo: 202, corpo: { lead: 'LEAD-000123' } }, { id: 'f2', codigo: 0, corpo: null }, { id: 'f3', codigo: 409, corpo: { erro: 'versao_velha' } }, { id: 'f4', codigo: 200, corpo: null }]);
  }
});

caso('conferir: só a falha que continua para com erro; a rodada que espera não conta como sucesso', () => {
  for (const d of W) {
    const c = no(d, 'Conferir as respostas'); assert.notEqual(c.alwaysOutputData, true);
    assert.deepEqual(rodar(c, mk([{ r: { bem: true, alerta: null } }])), [{ json: d === W[0] ? { mais: false } : {} }]);
    assert.deepEqual(rodar(c, mk([{ r: { bem: false, alerta: null, mais: true } }])), []);
    assert.throws(() => rodar(c, mk([{ r: { bem: false, alerta: 'O CRM da RXSync não está em dia: 1 esperando' } }])), /não está em dia/);
    assert.deepEqual(d.w.connections['Conferir as respostas'].main[0].map(x => x.node), [d === W[0] ? 'Tem mais na vez?' : 'Anotar que rodou bem']);
  }
});

caso('o fato seguinte da mesma pessoa vai na mesma rodada, depois da resposta do anterior, até 5 (DEC-602)', () => {
  const t = no(W[0], 'Tem mais na vez?'); const vale = (mais, volta) => new Function('$json', '$runIndex', 'return ' + t.parameters.conditions.conditions[0].leftValue.replace(/^=\{\{/, '').replace(/\}\}$/, ''))({ mais }, volta);
  assert.deepEqual(rodar(no(W[0], 'Conferir as respostas'), mk([{ r: { bem: true, alerta: null, mais: true } }])), [{ json: { mais: true } }]);
  assert.deepEqual([vale(true, 0), vale(true, 3), vale(true, 4), vale(false, 0)], [true, true, false, false]);
  assert.deepEqual(W[0].w.connections['Tem mais na vez?'].main.map(s => s.map(x => x.node)), [['Ler a fila do CRM'], ['Anotar que rodou bem']]);
});

caso('nenhum dos dois chama a IA, a Evolution nem o 30: a ação que venceu não escreve a ninguém', () => {
  for (const d of W) assert.ok(d.w.nodes.every(x => !/executeWorkflow|openAi|langchain/i.test(x.type)) && !/api\.anthropic|api\.openai|evolution/i.test(JSON.stringify(d.w)));
});

caso('o aviso do fim da carga (DEC-597): curto, só com as quantidades, e o que fazer com o que a RXSync recusou', () => {
  const w30 = ler('30 - Avisos - Avisar o Jean');
  const aviso = d => new Function('$', '$input', w30.nodes.find(x => x.name === 'Montar o aviso').parameters.jsCode)(() => mk([{ evento: 'carga_do_crm', missao_id: '', detalhe: 'juntas ' + JSON.stringify(['11111111-1111-4111-8111-111111111111:0', { d: JSON.stringify(d) }]) }]), mk([{}]))[0].json.texto;
  assert.equal(aviso({ quem: 'veio', foram: 25, recusadas: 0, erros: 0 }), 'Terminei de mandar para a Central da RXSync quem veio até nós. Estão lá 25 pessoas. Nenhuma mensagem saiu para ninguém por causa disso.');
  assert.equal(aviso({ quem: 'procurada', foram: 1, recusadas: 0, erros: 0 }), 'Terminei de mandar para a Central da RXSync quem eu procurei. Está lá 1 pessoa. Nenhuma mensagem saiu para ninguém por causa disso.');
  assert.match(aviso({ quem: 'procurada', foram: 0, recusadas: 3, erros: 0 }), /Nenhuma pessoa entrou\. A RXSync recusou 3 pessoas, .* me diga desliga rxsync\.crm_procurados e, em seguida, liga rxsync\.crm_procurados/);
  assert.match(aviso({ quem: 'veio', foram: 2, recusadas: 0, erros: 1 }), /Não deu certo com 1 pessoa\./);
  assert.match(aviso({ quem: 'veio', parada: true }), /^Uma parte de quem veio até nós ainda não entrou na Central da RXSync/);
  assert.doesNotMatch(aviso({ quem: 'veio', foram: 1, nome: 'Fulana Inventada', erros: 0 }), /Fulana/);
});

console.log(`O CRM da RXSync nos workflows: ${n} casos certos.`);
