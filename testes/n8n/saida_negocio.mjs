// Teste: o workflow 94, o pessoa.saiu de volta ao negócio (DEC-279, trava 93). Os destinos são a AVX e o RXSync
// (DEC-298): cada um com o host da lista permitida e a credencial de credenciais.json, e o 94 gravado bate com a lista;
// a lista a_ligar fica vazia e ainda é conferida com dados inventados; com um destino inventado, ele passa nas regras de perigo (menos o host inventado, fora da
// lista), não guarda execuções, fica fora do MCP, manda o envelope do banco ao /webhook/maria/saida com a credencial
// do negócio, grava o código HTTP de cada envio na ordem e para com erro, sem dado da pessoa, no erro e na desistência.
// A conferência compara o conteúdo, não o texto: o 94 como a cópia diária grava (com o "id" e as chaves em outra ordem)
// e como o --gravar gera passam; outro endereço, outra credencial, um nó a mais ou a menos não passam.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/saida_negocio.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import { execFileSync } from 'node:child_process';
import os from 'node:os'; import path from 'node:path';
import { montar, destinos, aLigar, conferirDestino, conferirALigar, texto, bate, ARQUIVO, CAMINHO } from '../../scripts/saida_negocio.mjs';
import { perigos } from '../../scripts/regras_n8n.mjs';

let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const mk = lista => ({ first: () => ({ json: lista[0] || {} }), all: () => lista.map(j => ({ json: j })) });
const rodar = (no, $input, $) => new Function('$input', '$', no.parameters.jsCode)($input, $);
const exp = (texto, $input, $) => new Function('$input', '$', 'return ' + texto.replace(/^=\{\{/, '').replace(/\}\}$/, ''))($input, $);
const RX = { marca: 'rxsync', host: 'rxsync-n8n.exemplo.invalid', credencial: { name: 'Saída da Maria (RXSync)', id: 'AAAAAAAAAAAAAAAA' } };
const AVX = { marca: 'avx', host: 'avx-n8n.exemplo.invalid', credencial: { name: 'Saída da Maria (AVX)', id: 'BBBBBBBBBBBBBBBB' } };

caso('os destinos (DEC-298, DEC-337): só o RXSync (a AVX saiu), com o host permitido e a credencial da lista, e o 94 bate', () => {
  const l = destinos();
  assert.deepEqual(l.map(d => d.marca).sort(), ['rxsync']);
  const hosts = JSON.parse(fs.readFileSync('scripts/hosts_permitidos.json', 'utf8')).hosts;
  const creds = JSON.parse(fs.readFileSync('scripts/credenciais.json', 'utf8')).credenciais;
  const nome = { rxsync: 'Saída para o RXSync (x-ml-chave)' };
  assert.ok(!hosts.some(h => /^avx-/.test(h)) && !creds.some(c => /AVX/.test(c.nome)), 'o host ou a credencial da AVX voltou');
  for (const d of l) {
    assert.deepEqual(conferirDestino(d), [], d.marca);
    assert.ok(hosts.includes(d.host), 'host fora da lista: ' + d.host);
    assert.equal(d.credencial.name, nome[d.marca]);
    assert.ok(creds.some(c => c.nome === d.credencial.name && c.id === d.credencial.id && c.tipo === 'httpHeaderAuth'), 'credencial fora da lista: ' + d.marca);
  }
  assert.deepEqual(aLigar(), []);
  assert.ok(fs.existsSync(ARQUIVO), 'o 94 não existe');
  execFileSync('node', ['scripts/saida_negocio.mjs', '--conferir'], { stdio: 'pipe' });
});

caso('o destino: marca conhecida, host simples e a credencial pelo nome e pelo id', () => {
  assert.deepEqual(conferirDestino(RX), []);
  assert.ok(conferirDestino({ ...RX, marca: 'teste' }).length);
  assert.ok(conferirDestino({ ...RX, host: 'x.invalid/outro' }).length);
  assert.ok(conferirDestino({ ...RX, host: 'usuario' + String.fromCharCode(64) + 'x.invalid' }).length);
  assert.ok(conferirDestino({ ...RX, credencial: { name: 'x' } }).length);
  assert.throws(() => montar([RX, RX]), /repetida/);
});

caso('a ligar (DEC-297): o host e o nome da credencial da marca, sem id, fora dos destinos', () => {
  const um = { marca: 'avx', host: 'avx-n8n.exemplo.invalid', credencial_nome: 'Saída para a AVX (x-ml-chave)' };
  assert.deepEqual(conferirALigar(um, []), []);
  assert.ok(conferirALigar({ ...um, id: 'AAAAAAAAAAAAAAAA' }, []).length, 'com id fica em a_ligar');
  assert.ok(conferirALigar(um, [{ marca: um.marca }]).length, 'em destinos e em a_ligar');
  assert.ok(conferirALigar({ ...um, credencial_nome: 'Outra' }, []).length, 'outro nome');
  assert.ok(conferirALigar({ marca: 'rxsync', host: 'x.exemplo.com', credencial_nome: 'Saída para a AVX (x-ml-chave)' }, []).length, 'o nome de outra marca');
  assert.ok(conferirALigar({ ...um, host: 'x.invalid/outro' }, []).length, 'host com caminho');
});

const w = montar([RX, AVX]);
const no = nome => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };

caso('as regras de perigo: só o host inventado fica de fora', () => {
  const p = perigos(w).filter(m => !/exemplo\.invalid/.test(m));
  assert.deepEqual(p, []);
  assert.equal(w.settings.availableInMCP, false);
  assert.equal(w.settings.saveDataSuccessExecution, 'none'); assert.equal(w.settings.saveDataErrorExecution, 'none');
  assert.equal(w.settings.errorWorkflow, 'nome:01 - Sistema - Falhas');
  assert.equal(w.name, '94 - API - Avisar a saída');
});

caso('o envio: POST ao endereço fixo, a credencial do negócio, o envelope do banco e o código mesmo no erro', () => {
  for (const [d, r] of [[RX, 'RXSync'], [AVX, 'AVX']]) {
    const a = no(`Avisar a ${r}`);
    assert.equal(a.parameters.method, 'POST');
    assert.equal(a.parameters.url, `https://${d.host}${CAMINHO}`);
    assert.equal(CAMINHO, '/webhook/maria/saida');
    assert.deepEqual(a.credentials, { httpHeaderAuth: { id: d.credencial.id, name: d.credencial.name } });
    assert.equal(a.parameters.jsonBody, '={{ JSON.stringify($json.corpo) }}');
    assert.deepEqual(a.parameters.options.response.response, { fullResponse: true, neverError: true });
    assert.equal(a.parameters.options.timeout, 30000, 'espera até 30 s');
    assert.equal(a.onError, 'continueRegularOutput');
    assert.match(no(`Ler a saída (${r})`).parameters.query, new RegExp(`ml\\.saidas_a_enviar\\('${d.marca}', 20\\)`));
  }
  // Cada ramo só fala com o seu negócio.
  assert.deepEqual(w.connections['Separar os avisos (RXSync)'].main[0].map(c => c.node), ['Avisar a RXSync']);
  assert.deepEqual(w.connections['A cada minuto'].main[0].map(c => c.node), ['Ler a saída (RXSync)', 'Ler a saída (AVX)']);
});

caso('separar: um item por aviso, e nada sem aviso', () => {
  const s = no('Separar os avisos (RXSync)');
  assert.deepEqual(rodar(s, mk([{ s: { avisos: [], desistiu: 0 } }])), []);
  assert.deepEqual(rodar(s, mk([{ s: null }])), []);
  const corpo = { versao: 1, tipo: 'pessoa.saiu' };
  assert.deepEqual(rodar(s, mk([{ s: { avisos: [{ id: 7, corpo }, { id: 'x', corpo }, { id: 8 }], desistiu: 0 } }])), [{ json: { id: '7', corpo, desistiu: 0 } }]);
});

caso('a desistência de 7 dias avisa: sem aviso na vez, o separar para com erro; com aviso, o conferir conta', () => {
  const s = no('Separar os avisos (RXSync)');
  assert.throws(() => rodar(s, mk([{ s: { avisos: [], desistiu: 2 } }])), e => /RXSync desistiu de 2 aviso\(s\) depois de 7 dias/.test(e.message));
  const corpo = { versao: 1 };
  const itens = rodar(s, mk([{ s: { avisos: [{ id: 7, corpo }], desistiu: 1 } }]));
  assert.equal(itens.length, 1);
  const c = no('Conferir o resultado (RXSync)');
  assert.throws(() => rodar(c, mk([{ estado: 'entregue' }]), () => ({ first: () => itens[0] })),
    e => /RXSync não entregou 1 aviso\(s\) \(desistiu\)/.test(e.message));
});

caso('gravar: o código de cada envio e só o recebido e o erro do corpo, na ordem; sem resposta vira 0', () => {
  const g = no('Gravar o resultado (RXSync)');
  assert.equal(g.executeOnce, true);
  assert.match(g.parameters.query, /ml\.saida_resultado/);
  const lidos = mk([{ id: '7' }, { id: '8' }, { id: '9' }, { id: '10' }]);
  const respostas = mk([{ statusCode: 202, body: { recebido: true, outro: 'x' } }, { error: { message: 'sem rede' } }, { statusCode: 409, body: { erro: 'evento_id_repetido' } }, { statusCode: 502, body: '<html>' }]);
  const [p] = exp(g.parameters.options.queryReplacement, respostas, nome => { assert.equal(nome, 'Separar os avisos (RXSync)'); return lidos; });
  assert.deepEqual(JSON.parse(p), [{ id: '7', codigo: 202, corpo: { recebido: true, erro: null } }, { id: '8', codigo: 0, corpo: { recebido: false, erro: null } },
    { id: '9', codigo: 409, corpo: { recebido: false, erro: 'evento_id_repetido' } }, { id: '10', codigo: 502, corpo: { recebido: false, erro: null } }]);
});

caso('conferir: o erro e a desistência param com erro, sem dado da pessoa', () => {
  const c = no('Conferir o resultado (RXSync)');
  const sem = () => ({ first: () => ({ json: { desistiu: 0 } }) });
  assert.deepEqual(rodar(c, mk([{ estado: 'entregue' }]), sem), [{ json: {} }]);
  // A rodada que ainda espera não chega ao sinal de sucesso: senão, 3 falhas caladas fechariam a falha aberta (DEC-629).
  assert.deepEqual(rodar(c, mk([{ estado: 'entregue' }, { estado: 'reenvia' }]), sem), []);
  assert.ok(!c.alwaysOutputData);
  assert.throws(() => rodar(c, mk([{ estado: 'reenvia' }, { estado: 'avisa' }]), sem), e => /ainda não entrou: 1 aviso\(s\) na fila/.test(e.message));
  assert.throws(() => rodar(c, mk([{ estado: 'entregue' }, { estado: 'erro' }, { estado: 'desistiu' }]), sem),
    e => /RXSync não entregou 2 aviso\(s\) \(erro e desistiu\)/.test(e.message) && !/CLI-|[0-9a-f]{64}/.test(e.message));
});

caso('a conferência dos workflows: só o host e a credencial inventados ficam de fora', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'saida94-'));
  fs.writeFileSync(path.join(dir, '94 - API - Avisar a saída.json'), texto(montar([RX])));
  let saida = '';
  try { execFileSync('node', ['scripts/conferir_n8n.mjs', '--pasta', dir], { encoding: 'utf8', stdio: 'pipe' }); }
  catch (e) { saida = String(e.stdout || ''); }
  const erros = saida.split('\n').filter(l => l.startsWith('::error::'));
  assert.equal(erros.length, 2, saida);
  assert.ok(erros.every(l => /exemplo\.invalid|Saída da Maria \(RXSync\)/.test(l)), saida);
  fs.rmSync(dir, { recursive: true, force: true });
});

caso('o conteúdo, não o texto: o 94 da cópia diária e o do --gravar batem; outro destino ou credencial, não', () => {
  const w = montar(destinos());
  // Como o --gravar gera.
  assert.ok(bate(texto(w), w));
  // Como a cópia diária grava: o "id" do workflow no alto e as chaves dos nós noutra ordem (onError e executeOnce antes
  // da posição), e os nós noutra ordem.
  const doBackup = { id: 'IdDoN8nInventado', ...JSON.parse(texto(w)) };
  doBackup.nodes = doBackup.nodes.map(no => { const { onError, executeOnce, position, ...resto } = no;
    return { ...(onError ? { onError } : {}), ...(executeOnce ? { executeOnce } : {}), ...resto, position }; }).reverse();
  assert.notEqual(texto(doBackup), texto(w));
  assert.ok(bate(texto(doBackup), w));
  // O próprio arquivo do repositório (a cópia de 06/12 tem o "id" e outra ordem) bate.
  assert.ok(bate(fs.readFileSync(ARQUIVO, 'utf8'), w));
  // Outro endereço não bate.
  const outroHost = destinos().map(d => d.marca === 'rxsync' ? { ...d, host: 'outro-n8n.exemplo.invalid' } : d);
  assert.ok(!bate(texto(doBackup), montar(outroHost)));
  // Outra credencial (o id ou o nome) não bate.
  const outraCred = destinos().map(d => d.marca === 'rxsync' ? { ...d, credencial: { ...d.credencial, id: 'CCCCCCCCCCCCCCCC' } } : d);
  assert.ok(!bate(texto(doBackup), montar(outraCred)));
  const mudado = JSON.parse(texto(doBackup));
  const noAvx = mudado.nodes.find(no => no.credentials && no.credentials.httpHeaderAuth && /RXSync/.test(no.name));
  noAvx.credentials.httpHeaderAuth.name = 'Outra credencial';
  assert.ok(!bate(texto(mudado), w));
  // Um nó a menos, uma configuração diferente ou um JSON inválido não batem.
  assert.ok(!bate(texto({ ...doBackup, nodes: doBackup.nodes.slice(1) }), w));
  assert.ok(!bate(texto({ ...doBackup, settings: { ...doBackup.settings, availableInMCP: true } }), w));
  assert.ok(!bate('{', w));
});

caso('o --conferir e o --gravar com o 94 da cópia diária: confere, e o --gravar não mexe no que já bate', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'saida94g-'));
  for (const d of ['scripts', 'n8n']) fs.mkdirSync(path.join(dir, d));
  for (const f of ['saida_negocio.mjs', 'sinal_caminho.mjs', 'conteudo_json.mjs', 'saida_destinos.json', 'hosts_permitidos.json', 'credenciais.json']) fs.copyFileSync(path.join('scripts', f), path.join(dir, 'scripts', f));
  const w = montar(destinos());
  const doBackup = { id: 'IdDoN8nInventado', ...w, nodes: [...w.nodes].reverse() };
  const arq = path.join(dir, ARQUIVO);
  fs.writeFileSync(arq, texto(doBackup));
  const roda = modo => execFileSync('node', ['scripts/saida_negocio.mjs', modo], { cwd: dir, encoding: 'utf8', stdio: 'pipe' });
  assert.match(roda('--conferir'), /^OK/);
  roda('--gravar');
  assert.equal(fs.readFileSync(arq, 'utf8'), texto(doBackup));
  // Arquivo que não bate: o --gravar regrava e mantém o "id" da cópia.
  fs.writeFileSync(arq, texto({ ...doBackup, nodes: doBackup.nodes.slice(1) }));
  assert.throws(() => roda('--conferir'));
  roda('--gravar');
  const novo = JSON.parse(fs.readFileSync(arq, 'utf8'));
  assert.equal(novo.id, 'IdDoN8nInventado');
  assert.ok(bate(fs.readFileSync(arq, 'utf8'), w));
  assert.match(roda('--conferir'), /^OK/);
  fs.rmSync(dir, { recursive: true, force: true });
});

console.log(`O 94 (a saída ao negócio): ${n} casos certos.`);
