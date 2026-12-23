// Teste: cada credencial da RXSync só no caminho e nos workflows dela (DEC-445; completa a DEC-438 e a DEC-440). O
// conferir_n8n.mjs acusa a chave de leitura ("Estado da RXSync") no 94 ou no 96, a de escrita ("Saída para o RXSync") no
// 97 ou no caminho /webhook/maria/estado, e a lista em que duas credenciais do mesmo endereço não têm os caminhos dela
// ou dividem um caminho. Endereços e ids são os da lista (o id não é segredo); nenhum valor de chave.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/credenciais.mjs
import fs from 'node:fs'; import path from 'node:path'; import os from 'node:os'; import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const LISTA = JSON.parse(fs.readFileSync('scripts/credenciais.json', 'utf8'));
const cred = nome => { const k = LISTA.credenciais.find(x => x.nome === nome); assert.ok(k, 'sem a credencial ' + nome); return k; };
const LEITURA = cred('Estado da RXSync (x-ml-chave de leitura)'), ESCRITA = cred('Saída para o RXSync (x-ml-chave)');
const HOST = 'https://' + ESCRITA.hosts[0];

// Roda o conferidor numa pasta com só os workflows dados; com a lista trocada, numa cópia do repositório.
const conferir = (workflows, lista) => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'credenciais-'));
  const pasta = path.join(tmp, 'n8n-teste');
  fs.mkdirSync(pasta);
  for (const [arq, w] of Object.entries(workflows)) fs.writeFileSync(path.join(pasta, arq + '.json'), JSON.stringify(w, null, 2));
  let cwd = process.cwd();
  if (lista) {
    cwd = path.join(tmp, 'repo');
    fs.mkdirSync(cwd);
    fs.cpSync('scripts', path.join(cwd, 'scripts'), { recursive: true });
    for (const d of ['sql', 'n8n']) fs.symlinkSync(path.resolve(d), path.join(cwd, d));
    fs.writeFileSync(path.join(cwd, 'scripts', 'credenciais.json'), JSON.stringify(lista, null, 2));
  }
  let saida = '';
  try { saida = execFileSync('node', ['scripts/conferir_n8n.mjs', '--pasta', pasta], { cwd, encoding: 'utf8', stdio: 'pipe' }); }
  catch (e) { saida = String(e.stdout || '') + String(e.stderr || ''); }
  fs.rmSync(tmp, { recursive: true, force: true });
  return saida.split('\n').filter(l => l.startsWith('::error::'));
};
// O workflow real, com o nó HTTP trocado (a credencial e o endereço).
const ler = arq => JSON.parse(fs.readFileSync(`n8n/${arq}.json`, 'utf8'));
const trocar = (arq, noHttp, k, url) => {
  const w = ler(arq);
  const x = w.nodes.find(y => y.name === noHttp); assert.ok(x, 'sem o nó ' + noHttp);
  if (k) x.credentials = { httpHeaderAuth: { id: k.id, name: k.nome } };
  if (url) x.parameters.url = url;
  return w;
};
const W94 = '94 - API - Avisar a saída', W96 = '96 - API - Contar o lead', W97 = '97 - API - Ler estado da RXSync';

caso('a lista: a leitura só no /webhook/maria/estado e no 97; a escrita só na saída e no lead, no 94 e no 96', () => {
  assert.deepEqual(LEITURA.caminhos, ['/webhook/maria/estado', '/webhook/maria/crm/agenda']); assert.deepEqual(LEITURA.workflows, ['97', '64']);
  assert.deepEqual(ESCRITA.caminhos, ['/webhook/maria/saida', '/webhook/maria/lead', '/webhook/maria/crm']); assert.deepEqual(ESCRITA.workflows, ['94', '96', '63']);
});

caso('os três como estão passam', () => {
  assert.deepEqual(conferir({ [W94]: ler(W94), [W96]: ler(W96), [W97]: ler(W97) }), []);
});

caso('a chave de leitura no 94 ou no 96 é acusada, no workflow e no caminho', () => {
  for (const [arq, noHttp] of [[W94, 'Avisar a RXSync'], [W96, 'Contar à RXSync']]) {
    const e = conferir({ [arq]: trocar(arq, noHttp, LEITURA) });
    assert.ok(e.some(l => /no workflow 9[46], que não é dela/.test(l)), e.join('\n'));
    assert.ok(e.some(l => /no caminho \/webhook\/maria\/(saida|lead), que não é dela/.test(l)), e.join('\n'));
  }
});

caso('a chave de escrita no 97 é acusada', () => {
  const e = conferir({ [W97]: trocar(W97, 'Perguntar à RXSync', ESCRITA) });
  assert.ok(e.some(l => /no workflow 97, que não é dela/.test(l)), e.join('\n'));
  assert.ok(e.some(l => /no caminho \/webhook\/maria\/estado, que não é dela/.test(l)), e.join('\n'));
});

caso('no workflow certo, o caminho da outra também é acusado (com a consulta e o # fora)', () => {
  const e = conferir({ [W94]: trocar(W94, 'Avisar a RXSync', null, HOST + '/webhook/maria/estado?x=1') });
  assert.equal(e.length, 1, e.join('\n')); assert.match(e[0], /no caminho \/webhook\/maria\/estado, que não é dela/);
  const l = conferir({ [W97]: trocar(W97, 'Perguntar à RXSync', null, HOST + '/webhook/maria/saida#a') });
  assert.equal(l.length, 1, l.join('\n')); assert.match(l[0], /no caminho \/webhook\/maria\/saida, que não é dela/);
  // O caminho certo, com a consulta, passa.
  assert.deepEqual(conferir({ [W97]: trocar(W97, 'Perguntar à RXSync', null, HOST + '/webhook/maria/estado?tipo=clinica') }), []);
});

caso('a lista: duas do mesmo endereço sem caminhos, ou com um caminho em comum, e a forma errada são acusadas', () => {
  const com = muda => ({ ...LISTA, credenciais: LISTA.credenciais.map(k => k.nome === LEITURA.nome ? muda({ ...k }) : k) });
  const sem = conferir({}, com(k => { delete k.caminhos; return k; }));
  assert.ok(sem.some(l => /chamam o mesmo endereço: as duas precisam de "caminhos"/.test(l)), sem.join('\n'));
  const junto = conferir({}, com(k => ({ ...k, caminhos: ['/webhook/maria/estado', '/webhook/maria/saida'] })));
  assert.ok(junto.some(l => /têm um caminho em comum/.test(l)), junto.join('\n'));
  const forma = conferir({}, com(k => ({ ...k, caminhos: ['webhook/maria/estado'], workflows: ['97a'] })));
  assert.ok(forma.some(l => /"caminhos" é uma lista de caminhos exatos/.test(l)), forma.join('\n'));
  assert.ok(forma.some(l => /"workflows" é uma lista dos números/.test(l)), forma.join('\n'));
  // A lista como está, na cópia, passa.
  assert.deepEqual(conferir({}, LISTA), []);
});

console.log(`As credenciais no caminho e no workflow delas: ${n} casos certos.`);
