// Teste: o workflow 96, o lead.atualizado à RXSync (DEC-396, trava 113). O destino é a linha "rxsync" da lista do 94
// (o mesmo host e a mesma chave do pessoa.saiu); o 96 gravado bate com a lista; com um destino inventado, ele passa nas
// regras de perigo (menos o host inventado), não guarda execuções, fica fora do MCP, manda o envelope do banco ao
// /webhook/maria/lead com a credencial, grava o código HTTP de cada envio na ordem e para com erro, sem o código do
// lead, no erro e na desistência. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/lead_negocio.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import { execFileSync } from 'node:child_process';
import { montar, destinoRxsync, ARQUIVO, CAMINHO, NOME } from '../../scripts/lead_negocio.mjs';
import { destinos, bate, texto } from '../../scripts/saida_negocio.mjs';
import { perigos } from '../../scripts/regras_n8n.mjs';

let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const mk = lista => ({ first: () => ({ json: lista[0] || {} }), all: () => lista.map(j => ({ json: j })) });
const rodar = (no, $input, $) => new Function('$input', '$', no.parameters.jsCode)($input, $);
const exp = (t, $input, $) => new Function('$input', '$', 'return ' + t.replace(/^=\{\{/, '').replace(/\}\}$/, ''))($input, $);
const RX = { marca: 'rxsync', host: 'rxsync-n8n.exemplo.invalid', credencial: { name: 'Saída da Maria (RXSync)', id: 'AAAAAAAAAAAAAAAA' } };

caso('o destino é o da saída da RXSync, e o 96 do repositório bate', () => {
  const d = destinoRxsync(destinos());
  assert.ok(d, 'sem a RXSync nos destinos');
  assert.equal(d.credencial.name, 'Saída para o RXSync (x-ml-chave)');
  assert.ok(fs.existsSync(ARQUIVO), 'o 96 não existe');
  execFileSync('node', ['scripts/lead_negocio.mjs', '--conferir'], { stdio: 'pipe' });
  assert.equal(destinoRxsync([{ marca: 'avx' }]), null);
  assert.equal(montar(null), null);
});

const w = montar(RX);
const no = nome => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };

caso('as regras de perigo: só o host inventado fica de fora; sem execuções guardadas e fora do MCP', () => {
  assert.deepEqual(perigos(w).filter(m => !/exemplo\.invalid/.test(m)), []);
  assert.equal(w.settings.availableInMCP, false);
  assert.equal(w.settings.saveDataSuccessExecution, 'none'); assert.equal(w.settings.saveDataErrorExecution, 'none');
  assert.equal(w.settings.errorWorkflow, 'nome:01 - Sistema - Falhas');
  assert.equal(w.name, NOME); assert.equal(NOME, '96 - API - Contar o lead');
});

caso('o envio: POST ao /webhook/maria/lead, a credencial da saída, o envelope do banco e o código mesmo no erro', () => {
  const a = no('Contar à RXSync');
  assert.equal(CAMINHO, '/webhook/maria/lead');
  assert.equal(a.parameters.method, 'POST');
  assert.equal(a.parameters.url, `https://${RX.host}${CAMINHO}`);
  assert.deepEqual(a.credentials, { httpHeaderAuth: { id: RX.credencial.id, name: RX.credencial.name } });
  assert.equal(a.parameters.jsonBody, '={{ JSON.stringify($json.corpo) }}');
  assert.deepEqual(a.parameters.options.response.response, { fullResponse: true, neverError: true });
  assert.equal(a.parameters.options.timeout, 30000);
  assert.equal(a.onError, 'continueRegularOutput');
  assert.match(no('Ler os leads').parameters.query, /ml\.leads_a_enviar\('rxsync', 20\)/);
});

caso('separar: um item por evento; a desistência sem evento para com erro', () => {
  const s = no('Separar os leads');
  assert.deepEqual(rodar(s, mk([{ s: { avisos: [], desistiu: 0 } }])), []);
  const corpo = { versao: 1, tipo: 'lead.atualizado' };
  assert.deepEqual(rodar(s, mk([{ s: { avisos: [{ id: 7, corpo }, { id: 'x', corpo }], desistiu: 0 } }])), [{ json: { id: '7', corpo, desistiu: 0 } }]);
  assert.throws(() => rodar(s, mk([{ s: { avisos: [], desistiu: 2 } }])), /desistiu de 2 evento\(s\) depois de 7 dias/);
});

caso('gravar: o código de cada envio e só o recebido e o erro do corpo, na ordem; sem resposta vira 0', () => {
  const g = no('Gravar o resultado');
  assert.equal(g.executeOnce, true);
  assert.match(g.parameters.query, /ml\.lead_resultado/);
  const lidos = mk([{ id: '7' }, { id: '8' }, { id: '9' }, { id: '10' }]);
  const respostas = mk([{ statusCode: 202, body: { recebido: true, outro: 'x' } }, { error: { message: 'sem rede' } }, { statusCode: 404, body: { erro: 'lead_desconhecido' } }, { statusCode: 502, body: '<html>' }]);
  const [p] = exp(g.parameters.options.queryReplacement, respostas, nome => { assert.equal(nome, 'Separar os leads'); return lidos; });
  assert.deepEqual(JSON.parse(p), [{ id: '7', codigo: 202, corpo: { recebido: true, erro: null } }, { id: '8', codigo: 0, corpo: { recebido: false, erro: null } },
    { id: '9', codigo: 404, corpo: { recebido: false, erro: 'lead_desconhecido' } }, { id: '10', codigo: 502, corpo: { recebido: false, erro: null } }]);
});

caso('conferir: o erro e a desistência param com erro, sem o código do lead', () => {
  const c = no('Conferir o resultado');
  const sem = () => ({ first: () => ({ json: { desistiu: 0 } }) });
  assert.deepEqual(rodar(c, mk([{ estado: 'entregue' }]), sem), [{ json: {} }]);
  // A rodada que ainda espera não chega ao sinal de sucesso: senão, 3 falhas caladas fechariam a falha aberta (DEC-629).
  assert.deepEqual(rodar(c, mk([{ estado: 'entregue' }, { estado: 'reenvia' }]), sem), []);
  assert.ok(!c.alwaysOutputData);
  assert.throws(() => rodar(c, mk([{ estado: 'reenvia' }, { estado: 'avisa' }]), sem), e => /ainda não entrou: 1 evento\(s\) na fila/.test(e.message));
  assert.throws(() => rodar(c, mk([{ estado: 'erro' }, { estado: 'desistiu' }]), sem),
    e => /não entregou 2 evento\(s\) \(erro e desistiu\)/.test(e.message) && !/CHAT-|CLI-/.test(e.message));
});

caso('o conteúdo, não o texto: a cópia diária com o "id" e outra ordem bate; outro host não', () => {
  const real = montar(destinoRxsync(destinos()));
  const doBackup = { id: 'IdDoN8nInventado', ...real, nodes: [...real.nodes].reverse() };
  assert.ok(bate(texto(doBackup), real));
  assert.ok(!bate(texto(doBackup), montar({ ...destinoRxsync(destinos()), host: 'outro.exemplo.invalid' })));
  assert.ok(!bate(texto({ ...doBackup, nodes: doBackup.nodes.slice(1) }), real));
});

console.log(`O 96 (o lead à RXSync): ${n} casos certos.`);
