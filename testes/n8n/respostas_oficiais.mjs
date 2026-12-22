// Teste: o PR automático das respostas "pra todos" e o comando do Jean para ver e tirar uma (DEC-507; travas 74, 79 e
// 87). O 99 só chama os cinco endereços fixos dos dois repositórios de negócio, monta a entrada nova (ou tira a entrada
// pelo id) só em maria/conhecimento.md, sem o nome do Jean, e nasce desligado e sem credencial; o 17 entende
// "respostas oficiais" e "tira a resposta oficial N", que espera o "pode". Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/respostas_oficiais.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { perigos, REPO_RESPOSTAS } from '../../scripts/regras_n8n.mjs';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const liga = (w, de, saida = 0) => ((w.connections[de] || {}).main || [])[saida]?.map(c => c.node) || [];
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w99 = ler('99 - API - PR das respostas oficiais'), w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)');
const copia = o => JSON.parse(JSON.stringify(o));

caso('o 99 nasce desligado, sem credencial do GitHub, fora do MCP, e passa nas regras', () => {
  assert.equal(w99.active, false);
  assert.equal(w99.settings.availableInMCP, false);
  assert.deepEqual(perigos(w99), []);
  const https = w99.nodes.filter(x => x.type === 'n8n-nodes-base.httpRequest');
  assert.equal(https.length, 5);
  for (const x of https) {
    assert.equal(x.credentials, undefined, x.name + ' já tem credencial');
    assert.ok(x.parameters.url.startsWith(REPO_RESPOSTAS), x.name);
  }
  assert.deepEqual(liga(w99, 'Tem o que mudar?', 0), ['Criar o ramo']);
  assert.deepEqual(liga(w99, 'Tem o que mudar?', 1), ['Anotar sem a entrada']);
  assert.deepEqual(liga(w99, 'Abrir o PR'), ['Guardar o PR']);
  assert.doesNotMatch(JSON.stringify(w99), /\/merge|"DELETE"|"PATCH"|auto_merge/);
});

caso('as regras: o 99 não chama outro endereço, outro método nem outro repositório; o token não sai do 99', () => {
  const muda = (nome, f) => { const w = copia(w99); f(no(w, nome)); return perigos(w); };
  assert.ok(muda('Abrir o PR', x => { x.parameters.url = REPO_RESPOSTAS + '/pulls/1/merge'; x.parameters.method = 'PUT'; }).some(p => /trava 79/.test(p)));
  assert.ok(muda('Gravar o arquivo', x => { x.parameters.url = REPO_RESPOSTAS + '/contents/.github/workflows/x.yml'; }).some(p => /trava 79/.test(p)));
  assert.ok(muda('Ler a main', x => { x.parameters.method = 'DELETE'; }).some(p => /trava 79/.test(p)));
  assert.ok(muda('Ler a main', x => { x.parameters.url = '=https://api.github.com/repos/BlushingMoonlight/{{ $json.repo }}/git/ref/heads/main'; }).some(p => /trava 79/.test(p)));
  assert.ok(muda('Ler a main', x => { x.parameters.url = REPO_RESPOSTAS.replace('rxsync-sistema', 'marialuisa-sistema') + '/git/ref/heads/main'; }).some(p => /trava 79/.test(p)));
  // Com o token (o PR que liga a credencial): só nos nós do GitHub do 99.
  const comToken = copia(w99);
  for (const x of comToken.nodes.filter(y => y.type === 'n8n-nodes-base.httpRequest')) x.credentials = { httpHeaderAuth: { id: 'x', name: 'Token das respostas oficiais (GitHub)' } };
  assert.deepEqual(perigos(comToken), []);
  const w17t = copia(w17); no(w17t, 'Ler as respostas oficiais').credentials = { httpHeaderAuth: { id: 'x', name: 'Token das respostas oficiais (GitHub)' } };
  assert.ok(perigos(w17t).some(p => /token das respostas oficiais fora do 99/.test(p)));
  // Nem IA nem outro workflow no 99.
  const outro = copia(w99); outro.nodes.push({ name: 'Avisar', type: 'n8n-nodes-base.executeWorkflow', parameters: {} });
  assert.ok(perigos(outro).some(p => /o 99 só lê o banco/.test(p)));
  assert.doesNotMatch(JSON.stringify(w17), /api\.github\.com/);
});

const ARQ = ['<!-- comentário inventado -->', '# Conhecimento da Maria: Inventada', '', '## As respostas', '### Primeira?', '- id: R-001',
  '- resposta: Uma.', '- site: sim', '- revisar em: 2027-01-01', '- origem: inventada', '', '### Segunda', '- id: R-009', '- resposta: Duas.',
  '- site: não', '- revisar em: 2027-01-01', '- origem: inventada', '', '## O que ela nunca diz', '- Nada inventado.', ''].join('\n');
const SHA = 'a'.repeat(40);
const montar = pedido => {
  const nos = { 'Conferir o pedido': mk(pedido), 'Ler a main': mk({ object: { sha: 'b'.repeat(40) } }) };
  return new Function('$', '$input', no(w99, 'Montar o arquivo').parameters.jsCode)(x => nos[x], mk({ sha: SHA, encoding: 'base64', content: Buffer.from(ARQ).toString('base64') }))[0].json;
};
const conferir = j => new Function('$input', no(w99, 'Conferir o pedido').parameters.jsCode)(mk(j))[0].json;

caso('o 99 confere o pedido: só os dois repositórios, só incluir ou tirar, o tirar com o id', () => {
  assert.equal(conferir({ id: 3, acao: 'incluir', repo: 'avxautomacao', texto: 'x' }).repo, 'avxautomacao');
  assert.throws(() => conferir({ id: 3, acao: 'incluir', repo: 'marialuisa-sistema', texto: 'x' }), /repositorio_fora_da_lista/);
  assert.throws(() => conferir({ id: 3, acao: 'apagar', repo: 'rxsync-sistema', texto: 'x' }), /acao_desconhecida/);
  assert.throws(() => conferir({ id: 3, acao: 'tirar', repo: 'rxsync-sistema' }), /sem_o_id_da_entrada/);
});

caso('o 99 inclui: o próximo R-NNN, "site: não", a resposta numa linha, sem o nome do Jean no arquivo, num ramo maria/', () => {
  const m = montar({ id: '7', acao: 'incluir', repo: 'rxsync-sistema', texto: 'Sim, inventado.\nNa outra linha {{preco:x}} <!-- y -->', data: '21/12/2026' });
  assert.equal(m.mudar, true); assert.equal(m.r_id, 'R-010'); assert.match(m.ramo, /^maria\/resposta-oficial-7-incluir-\d+$/);
  assert.equal(m.sha_arquivo, SHA); assert.equal(m.sha_main, 'b'.repeat(40));
  const novo = Buffer.from(m.conteudo, 'base64').toString('utf8');
  assert.match(novo, /- origem: inventada\n\n### Resposta oficial nº 7 \(21\/12\/2026\)\n- id: R-010\n- resposta: Sim, inventado\. Na outra linha preco:x y\n- site: não\n- revisar em: \d{4}-\d{2}-\d{2}\n- origem: o PR automático da Maria, 21\/12\/2026 \(a resposta oficial nº 7\)\n\n## O que ela nunca diz\n/);
  assert.doesNotMatch(novo, /Jean|-sistema/);
  assert.equal(novo.replace(/### Resposta oficial nº 7[\s\S]*?\n\n(?=## O que)/, ''), ARQ, 'mexeu em outra parte do arquivo');
  const rev = novo.match(/revisar em: (\S+)/g).pop().split(': ')[1];
  assert.ok(rev <= new Date(Date.now() + 183 * 864e5).toISOString().slice(0, 10), 'revisar passa de 6 meses');
  assert.match(m.titulo, /R-010 \(RXSync\)$/); assert.match(m.corpo, /perguntas\.json/);
});

caso('o 99 tira só a entrada do id, dentro de "As respostas"; sem ela, não muda nada', () => {
  const m = montar({ id: '7', acao: 'tirar', repo: 'avxautomacao', r_id: 'R-009', pr_numero: '12', data: '21/12/2026' });
  assert.equal(m.mudar, true);
  const novo = Buffer.from(m.conteudo, 'base64').toString('utf8');
  assert.doesNotMatch(novo, /R-009|Segunda/); assert.match(novo, /R-001/); assert.match(novo, /## O que ela nunca diz/);
  assert.match(m.titulo, /tira a R-009/); assert.match(m.corpo, /PR #12/);
  assert.equal(montar({ id: '7', acao: 'tirar', repo: 'avxautomacao', r_id: 'R-050' }).mudar, false);
});

const ordem = t => new Function('$input', no(w17, 'Ler a ordem').parameters.jsCode)(mk({ tipo: 'texto', texto: t, encaminhado: 'false' }))[0].json;
caso('o 17: "respostas oficiais" lista; "tira a resposta oficial N" pede o "pode"; o resto vai à IA', () => {
  for (const t of ['respostas oficiais', 'Quais são as respostas oficiais?', 'me mostra as respostas oficiais']) assert.deepEqual(ordem(t), { acao: 'ver_respostas_oficiais' }, t);
  assert.deepEqual(ordem('tira a resposta oficial 4'), { acao: 'tirar_resposta_oficial', resposta_id: '4' });
  assert.deepEqual(ordem('Pode apagar a resposta oficial nº 12.'), { acao: 'tirar_resposta_oficial', resposta_id: '12' });
  assert.equal(ordem('tira a resposta oficial do preço').acao, 'ia');
  assert.equal(ordem('tira o material 3').acao, 'tirar_material');
  assert.deepEqual(liga(w17, 'Tirar a resposta oficial?'), ['Pedir para tirar a resposta oficial']);
  assert.deepEqual(liga(w17, 'É a resposta oficial?'), ['Tirar a resposta oficial']);
  assert.match(no(w17, 'Preparar a ordem confirmada').parameters.jsCode, /tirar_resposta_oficial: \['resposta_oficial', \{ resposta_id: c\.resposta_id \}\]/);
});

const contar = j => new Function('$input', no(w17, 'Contar as respostas oficiais').parameters.jsCode)(mk(j))[0].json.texto;
caso('o 17 conta a lista, o pedido e o que tirou, sem a frase da pessoa', () => {
  assert.match(contar({ l: { ligado: false, total: 0, lista: [] } }), /^Ainda não tenho nenhuma resposta oficial/);
  const t = contar({ l: { ligado: false, total: 12, lista: [
    { id: 5, marca: 'rxsync', estado: 'pr_aberto', r_id: 'R-040', pr: 30, data: '20/12', texto: 'Resposta inventada.' },
    { id: 4, marca: 'avx', estado: 'recusada', motivo: 'desconto', data: '19/12', texto: 'Outra inventada.' },
    { id: 3, marca: 'avx', estado: 'esperando_pr', parou: true, data: '18/12', texto: 'x '.repeat(80) }] } });
  assert.match(t, /^As respostas oficiais mais novas \(são 12 ao todo\)\.\nA 5 da RXSync, de 20\/12, no PR 30, como a R-040\. "Resposta inventada\."\nA 4 da AVX, de 19\/12, ficou de fora porque fala de desconto\./);
  assert.match(t, /parou depois de 3 tentativas/); assert.match(t, /\(continua\)"/);
  assert.match(t, /O PR automático ainda está desligado, então nada foi ao GitHub\. Para tirar uma, me diz tira a resposta oficial e o número\.$/);
  assert.match(contar({ o: { ok: true, id: 5, marca: 'rxsync', estado: 'pr_aberto', pr: 30, r_id: 'R-040', texto: 'Inventada.' } }), /no PR 30 como a R-040, então eu abro o PR que a tira do arquivo do negócio\. Pode\?$/);
  assert.match(contar({ o: { ok: true, id: 6, marca: 'avx', estado: 'esperando_pr', texto: 'Inventada.' } }), /ainda não foi ao GitHub, então só sai daqui\. Pode\?$/);
  assert.equal(contar({ o: { ok: false, motivo: 'nao_achei', id: 99 } }), 'Não achei a resposta oficial 99. Me pede respostas oficiais para ver a lista.');
  assert.equal(contar({ t: { ok: true, como: 'apagada', id: 6 } }), 'Tirei a resposta oficial 6. Ela não tinha ido ao GitHub.');
  assert.equal(contar({ t: { ok: true, como: 'pr', id: 5, r_id: 'R-040', marca: 'rxsync', ligado: true } }), 'Combinado. Abro o PR que tira a R-040 do arquivo da RXSync na próxima meia hora. O orquestrador revisa antes de entrar.');
});
console.log(`\nAs respostas oficiais: ${n} casos certos.`);
