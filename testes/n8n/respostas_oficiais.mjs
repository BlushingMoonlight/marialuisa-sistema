// Teste: o PR automático das respostas "pra todos" e os comandos do Jean para ver, publicar e tirar uma (DEC-507; travas
// 29, 74, 79 e 87). O 99 roda inteiro contra um GitHub inventado: o ramo fixo e o PR que já existe (nada em dobro), o
// tirar pela linha de origem, a espera pelo PR que inclui e o ok falso do banco como erro. Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/respostas_oficiais.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { perigos, REPO_RESPOSTAS } from '../../scripts/regras_n8n.mjs';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const liga = (w, de, saida = 0) => ((w.connections[de] || {}).main || [])[saida]?.map(c => c.node) || [];
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const copia = o => JSON.parse(JSON.stringify(o));
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w99 = ler('99 - API - PR das respostas oficiais'), w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)'), w73 = ler('73 - Empresa - Liberar contato');
const TOKEN = { httpHeaderAuth: { id: 'x', name: 'Token das respostas oficiais (GitHub)' } };

caso('o 99 nasce desligado, sem credencial do GitHub, fora do MCP, e passa nas regras (também com o token)', () => {
  assert.equal(w99.active, false); assert.equal(w99.settings.availableInMCP, false);
  assert.deepEqual(perigos(w99), []);
  const https = w99.nodes.filter(x => x.type === 'n8n-nodes-base.httpRequest');
  assert.equal(https.length, 8);
  for (const x of https) { assert.equal(x.credentials, undefined, x.name); assert.ok(x.parameters.url.startsWith(REPO_RESPOSTAS), x.name); }
  const com = copia(w99); for (const x of com.nodes.filter(y => y.type === 'n8n-nodes-base.httpRequest')) x.credentials = TOKEN;
  assert.deepEqual(perigos(com), []);
});

caso('as regras: outro endereço, método, repositório, corpo ou ramo do 99 é reprovado; o token não sai dele', () => {
  const ruim = (nome, f, p = /trava 79/) => { const w = copia(w99); f(no(w, nome).parameters); assert.ok(perigos(w).some(x => p.test(x)), nome); };
  ruim('Abrir o PR', p => { p.url = REPO_RESPOSTAS + '/pulls/1/merge'; p.method = 'PUT'; });
  ruim('Gravar o arquivo', p => { p.url = REPO_RESPOSTAS + '/contents/.github/workflows/x.yml'; });
  ruim('Ler a main', p => { p.method = 'DELETE'; });
  ruim('Ler a main', p => { p.url = p.url.replace("'rxsync-sistema'", "'marialuisa-sistema'"); });
  // O corpo do PUT: o ramo é sempre maria/..., nunca a main nem ausente.
  const corpo = no(w99, 'Gravar o arquivo').parameters.jsonBody;
  assert.match(corpo, /branch: 'maria\/resposta-oficial-' \+ /);
  ruim('Gravar o arquivo', p => { p.jsonBody = corpo.replace(/branch: .* \}\) \}\}$/, "branch: 'main' }) }}"); });
  ruim('Gravar o arquivo', p => { p.jsonBody = corpo.replace(/, branch: .* \}\) \}\}$/, ' }) }}'); });
  ruim('Gravar o arquivo', p => { p.specifyBody = 'keypair'; });
  ruim('Gravar o arquivo', p => { p.sendQuery = true; });
  ruim('Criar o ramo', p => { p.jsonBody = p.jsonBody.replace("'refs/heads/' + 'maria/", "'refs/heads/' + '"); });
  ruim('Abrir o PR', p => { p.jsonBody = p.jsonBody.replace("base: 'main'", "base: 'outra'"); });
  ruim('Ler a main', p => { p.url = 'https://api.resend.com/emails'; }, /outro endereço que não o GitHub/);
  const w17t = copia(w17); no(w17t, 'Ler as respostas oficiais').credentials = TOKEN;
  assert.ok(perigos(w17t).some(p => /token das respostas oficiais fora do 99/.test(p)));
  const outro = copia(w99); outro.nodes.push({ name: 'Avisar', type: 'n8n-nodes-base.executeWorkflow', parameters: {} });
  assert.ok(perigos(outro).some(p => /o 99 só lê o banco/.test(p)));
});

// ---------- O 99 inteiro, com um GitHub e um banco inventados ----------
const ARQ = ['# Conhecimento da Maria, inventado', '', '## As respostas', '### Primeira?', '- id: R-001', '- resposta: Uma.', '- site: sim',
  '- revisar em: 2027-01-01', '- origem: inventada', '', '### Segunda', '- id: R-009', '- resposta: Duas.', '- site: não', '- revisar em: 2027-01-01',
  '- origem: inventada', '', '## O que ela nunca diz', '- Nada inventado.', ''].join('\n');
const b64 = t => Buffer.from(t).toString('base64'), de64 = t => Buffer.from(t, 'base64').toString();
const github = () => ({ main: ARQ, ramos: {}, prs: [], falhar: null, chamadas: [] });
const sha = () => 'a'.repeat(40);
function responder(g, m, url, corpo) {
  const cam = url.replace(/^https:\/\/api\.github\.com\/repos\/BlushingMoonlight\/(rxsync-sistema|avxautomacao)/, '');
  assert.notEqual(cam, url, 'outro endereço: ' + url); g.chamadas.push(m + ' ' + cam.split('?')[0]);
  let x;
  if (m === 'GET' && cam.startsWith('/pulls?')) { const h = cam.match(/head=BlushingMoonlight:(\S+)$/)[1]; return { statusCode: 200, body: g.prs.filter(p => p.head.ref === h).map(copia) }; }
  if (m === 'GET' && cam === '/git/ref/heads/main') return { statusCode: 200, body: { object: { sha: sha() } } };
  if (m === 'GET' && cam === '/contents/maria/conhecimento.md') return { statusCode: 200, body: { sha: sha(), encoding: 'base64', content: b64(g.main) } };
  if (m === 'GET' && (x = cam.match(/^\/contents\/maria\/conhecimento\.md\?ref=(\S+)$/))) { assert.ok(x[1] in g.ramos, 'ramo que não existe'); return { statusCode: 200, body: { sha: 'c'.repeat(40), encoding: 'base64', content: b64(g.ramos[x[1]]) } }; }
  if (m === 'POST' && cam === '/git/refs') { const r = corpo.ref.replace('refs/heads/', ''); if (r in g.ramos) return { statusCode: 422, body: { message: 'Reference already exists' } }; g.ramos[r] = g.main; return { statusCode: 201, body: {} }; }
  if (m === 'PUT') { assert.equal(corpo.sha, 'c'.repeat(40)); assert.match(corpo.branch, /^maria\//); g.ramos[corpo.branch] = de64(corpo.content); return { statusCode: 200, body: {} }; }
  if (m === 'POST' && cam === '/pulls') { assert.equal(corpo.base, 'main'); const p = { number: 30 + g.prs.length, state: 'open', merged_at: null, title: corpo.title, body: corpo.body, head: { ref: corpo.head } }; g.prs.push(p); return { statusCode: 201, body: copia(p) }; }
  assert.fail(m + ' ' + cam);
}
// Roda o workflow pelas ligações dele. `banco` recebe o que o "Guardar o PR" manda e devolve o r.
function rodar99(pedido, g, banco = () => ({ ok: true })) {
  const saiu = {}; let atual = 'Ler a próxima resposta', item = pedido;
  const $ = nome => { assert.ok(nome in saiu, 'leu um nó que não rodou: ' + nome); return mk(saiu[nome]); };
  const exp = t => String(t).replace(/^=/, '').replace(/\{\{([\s\S]+?)\}\}(?!\))/g, (_, e) => new Function('$', '$json', 'return (' + e + ')')($, item));
  for (let k = 0; k < 40; k++) {
    const x = no(w99, atual); let saida = 0;
    if (atual === 'Anotar que rodou bem') return saiu;
    if (x.type.endsWith('.code')) item = new Function('$', '$input', x.parameters.jsCode)($, mk(item))[0].json;
    else if (x.type.endsWith('.if')) saida = exp(x.parameters.conditions.conditions[0].leftValue) === 'true' ? 0 : 1;
    else if (x.type.endsWith('.httpRequest')) {
      if (g.falhar === atual) throw new Error('caiu em ' + atual);
      const p = x.parameters, r = responder(g, p.method, exp(p.url), p.jsonBody ? JSON.parse(new Function('$', '$json', 'return ' + p.jsonBody.slice(3, -2))($, item)) : null);
      if (r.statusCode >= 400 && !p.options.response.response.neverError) throw new Error('HTTP ' + r.statusCode);
      assert.equal(p.options.response.response.fullResponse, true); item = r;
    } else if (atual === 'Guardar o PR') item = { r: banco({ id: item.id, acao: item.acao, pr: item.pr, r_id: item.r_id }) };
    saiu[atual] = item; atual = liga(w99, atual, saida)[0]; assert.ok(atual, 'o caminho acabou');
  }
  assert.fail('o caminho não acaba');
}
const incluir = (id, texto = 'Sim, inventado.', mais = {}) => ({ id, acao: 'incluir', repo: 'rxsync-sistema', texto, data: '21/12/2026', maior_r: 0, ...mais });
const tirar = (id, mais = {}) => ({ id, acao: 'tirar', repo: 'rxsync-sistema', texto: null, data: '21/12/2026', maior_r: 0, ...mais });
const guardou = (p, g) => { let v; rodar99(p, g, x => { v = x; return { ok: true }; }); return v; };

caso('o 99 inclui: o ramo fixo, só o arquivo, o próximo R-NNN depois dos que o banco já deu, e o texto igual ao aprovado (furos 1 e 5)', () => {
  const g = github(), texto = "Sim: a agenda ($& $' $` $1 $$) — inventada.";
  assert.deepEqual(guardou(incluir(7, texto), g), { id: '7', acao: 'incluir', pr: '30', r_id: 'R-010' });
  const novo = g.ramos['maria/resposta-oficial-7-incluir'];
  assert.ok(novo.includes('\n- resposta: ' + texto + '\n- site: não\n'), 'o texto mudou');
  assert.match(novo, /- origem: inventada\n\n### Resposta oficial nº 7 \(21\/12\/2026\)\n- id: R-010\n/);
  assert.match(novo, /\n- origem: o PR automático da Maria, 21\/12\/2026 \(a resposta oficial nº 7\)\n\n## O que ela nunca diz\n/);
  assert.equal(novo.replace(/### Resposta oficial nº 7[\s\S]*?\n\n(?=## O que)/, ''), ARQ, 'mexeu em outra parte');
  assert.doesNotMatch(novo, /Jean|-sistema/); assert.equal(g.main, ARQ);
  const rev = novo.match(/revisar em: (\S+)/g).pop().split(': ')[1]; assert.ok(rev <= new Date(Date.now() + 181 * 864e5).toISOString().slice(0, 10));
  // O segundo, com o primeiro ainda aberto: o banco já deu a R-010, e ele recebe a R-011.
  assert.equal(guardou(incluir(8, 'Outra.', { maior_r: 10 }), g).r_id, 'R-011');
  assert.throws(() => rodar99(incluir(9, 'Uma.\nDuas.'), github()), /texto_fora_do_formato/);
  assert.throws(() => rodar99(incluir(9, 'Uma.', { repo: 'marialuisa-sistema' }), github()), /repositorio_fora_da_lista/);
});

caso('o 99 não abre PR em dobro: a tentativa que caiu em qualquer ponto continua do mesmo ramo (furo 2)', () => {
  for (const onde of ['Ler o arquivo do ramo', 'Gravar o arquivo', 'Abrir o PR']) {
    const g = github(); g.falhar = onde; assert.throws(() => rodar99(incluir(7), g), /caiu em/); assert.equal(g.prs.length, 0);
    g.falhar = null; assert.equal(guardou(incluir(7), g).pr, '30', onde); assert.equal(g.prs.length, 1); assert.equal(Object.keys(g.ramos).length, 1);
    assert.equal(g.ramos['maria/resposta-oficial-7-incluir'].match(/resposta oficial nº 7\)/g).length, 1, 'a entrada em dobro');
  }
  // O PR abriu, mas o banco não guardou: a próxima só guarda o que existe.
  const g = github(); assert.throws(() => rodar99(incluir(7), g, () => ({ ok: false, motivo: 'nao_achei' })), /nao_guardou_nao_achei/);
  assert.deepEqual(guardou(incluir(7), g), { id: '7', acao: 'incluir', pr: '30', r_id: 'R-010' }); assert.equal(g.prs.length, 1);
  g.prs[0].state = 'closed'; assert.equal(guardou(incluir(7), g).pr, '30', 'o fechado sem o Merge não se abre de novo'); assert.equal(g.prs.length, 1);
  // Outro erro ao criar o ramo não passa por "já existe".
  const ramo = r => new Function('$input', no(w99, 'Conferir o ramo').parameters.jsCode)(mk(r));
  assert.throws(() => ramo({ statusCode: 422, body: { message: 'Object does not exist' } }), /ramo_nao_criado_422/); assert.throws(() => ramo({ statusCode: 403, body: {} }), /403/);
});

// Os dois PRs entraram com o mesmo R-010, na ordem 8 e 7, e o orquestrador trocou o título e quebrou a linha de origem.
const entrada = (id, r, origem = `(a resposta oficial nº ${id})`) => `### Assunto ${id}\n- id: ${r}\n- resposta: Texto ${id}, que cita (a resposta oficial nº 7).\n- site: não\n- revisar em: 2027-01-01\n- origem: o PR automático da Maria, 21/12/2026 ${origem}\n\n`;
const comDuas = () => { const g = github(); g.main = ARQ.replace('## O que ela', () => entrada(8, 'R-010') + entrada(7, 'R-010', '(a resposta\n  oficial nº 7)') + entrada(77, 'R-011') + '## O que ela');
  for (const id of [7, 8, 77]) g.prs.push({ number: 30 + id, state: 'closed', merged_at: '2026-12-21', title: 'x', head: { ref: `maria/resposta-oficial-${id}-incluir` } }); return g; };
caso('o 99 tira a entrada da resposta certa, pela origem, mesmo com o R-NNN repetido (furo 1)', () => {
  const g = comDuas(); assert.equal(guardou(tirar(7), g).acao, 'tirar');
  const novo = g.ramos['maria/resposta-oficial-7-tirar'];
  assert.doesNotMatch(novo, /### Assunto 7\n/); for (const t of ['### Assunto 8\n', '### Assunto 77\n', '### Segunda', '## O que ela nunca diz']) assert.ok(novo.includes(t), t);
  assert.match(g.prs.at(-1).body, /do PR #37/);
  assert.deepEqual(guardou(tirar(7), g), { id: '7', acao: 'tirar', pr: '33', r_id: '' }, 'o PR de tirar que já existe só se guarda'); assert.equal(g.prs.length, 4);
  const dobro = comDuas(); dobro.main = dobro.main.replace('## O que ela', () => entrada(7, 'R-012') + '## O que ela'); assert.throws(() => rodar99(tirar(7), dobro), /mais_de_uma_entrada/);
});
caso('o 99 e o tirar: espera o PR aberto, "sem entrada" só com ele fechado sem o Merge ou sem PR, e "não achada" se entrou e sumiu (furo 3)', () => {
  const g = github(); rodar99(incluir(7), g); const antes = g.chamadas.length;
  assert.deepEqual(guardou(tirar(7), g), { id: '7', acao: 'esperar', pr: '30', r_id: '' }); assert.equal(g.chamadas.length, antes + 2, 'mexeu no GitHub esperando');
  g.prs[0].state = 'closed'; assert.deepEqual(guardou(tirar(7), g), { id: '7', acao: 'sem_entrada', pr: '30', r_id: '' });
  assert.equal(guardou(tirar(7), github()).acao, 'sem_entrada');
  g.prs[0].merged_at = '2026-12-21'; assert.equal(guardou(tirar(7), g).acao, 'nao_achada'); assert.equal(g.prs.length, 1);
  g.main = g.ramos['maria/resposta-oficial-7-incluir']; assert.equal(guardou(tirar(7), g).acao, 'tirar'); assert.equal(g.ramos['maria/resposta-oficial-7-tirar'], ARQ, 'incluir e tirar não voltam ao mesmo arquivo');
});

// ---------- O 17 e o 73 ----------
const ordem = t => new Function('$input', no(w17, 'Ler a ordem').parameters.jsCode)(mk({ tipo: 'texto', texto: t, encaminhado: 'false' }))[0].json;
caso('o 17 entende ver, publicar (com o texto novo) e tirar; o resto vai à IA', () => {
  for (const t of ['respostas oficiais', 'Quais são as respostas oficiais?', 'me mostra as respostas oficiais']) assert.deepEqual(ordem(t), { acao: 'ver_respostas_oficiais' }, t);
  assert.deepEqual(ordem('tira a resposta oficial 4'), { acao: 'tirar_resposta_oficial', resposta_id: '4' });
  assert.deepEqual(ordem('Pode apagar a resposta oficial nº 12.'), { acao: 'tirar_resposta_oficial', resposta_id: '12' });
  assert.deepEqual(ordem('Publica a resposta oficial 4.'), { acao: 'publicar_resposta_oficial', resposta_id: '4', texto_novo: '' });
  assert.deepEqual(ordem('Publica a resposta oficial 4'), { acao: 'publicar_resposta_oficial', resposta_id: '4', texto_novo: '' });
  for (const s of [', ', ': ', '\n', '. ', '.', ' . ', '.\n', ' — ', '; ']) assert.equal(ordem('publica a resposta oficial nº 4' + s + 'Sim: a Agenda é — essa.').texto_novo, 'Sim: a Agenda é — essa.');
  for (const t of ['tira a resposta oficial do preço', 'publica a resposta oficial', 'publica a resposta oficial 4 amanhã']) assert.equal(ordem(t).acao, 'ia', t);
  assert.equal(ordem('tira o material 3').acao, 'tirar_material'); assert.match(ordem('pode publicar').comandos, /publicar_resposta_oficial/);
  assert.deepEqual(liga(w17, 'Tirar ou publicar a resposta oficial?'), ['Pedir o pode da resposta oficial']);
  assert.deepEqual(liga(w17, 'É a resposta oficial?'), ['Tirar ou publicar a resposta oficial']);
  const conf = (comando, campos) => new Function('$input', no(w17, 'Preparar a ordem confirmada').parameters.jsCode)(mk({ o: { comando, campos } }))[0].json;
  assert.deepEqual(conf('publicar_resposta_oficial', { resposta_id: 4, texto: 'T: x' }), { comando: 'resposta_oficial', pedido: '{"acao":"publicar","resposta_id":4,"texto":"T: x"}' });
  assert.deepEqual(conf('tirar_resposta_oficial', { resposta_id: 4 }), { comando: 'resposta_oficial', pedido: '{"acao":"tirar","resposta_id":4}' });
});
const contar = j => new Function('$input', no(w17, 'Contar as respostas oficiais').parameters.jsCode)(mk(j))[0].json.texto;
const sinais = (nome, texto) => new Function('$', '$input', no(w17, 'Tirar os sinais').parameters.jsCode)(x => ({ isExecuted: x === nome, first: () => ({ json: {} }) }), mk({ texto }))[0].json.texto;
caso('o "pode" mostra o texto exato que vai a público, letra por letra (furo 4)', () => {
  const texto = 'Sim: a agenda — a mesma… continua, das 8 às 9: assim.';
  const t = sinais('Contar as respostas oficiais', contar({ o: { ok: true, publicar: true, id: 5, marca: 'avx', texto } }));
  assert.ok(t.includes('\n\n' + texto + '\n\n'), t); assert.match(t, /público, exatamente assim/); assert.match(t, /Pode\?$/);
  assert.doesNotMatch(sinais('Contar a busca', texto), /—|…/, 'os outros caminhos perderam o "Tirar os sinais"');
});
caso('o Jean ouve por que o texto não pode ir, sem o dado, no "pra todos" e no publicar (furo 4)', () => {
  const t = contar({ o: { ok: false, motivo: 'segurada', segurada: 'nome', id: 5 } });
  assert.match(t, /tem o nome da pessoa ou da empresa da conversa\. Me manda sem isso, com publica a resposta oficial 5, e o texto novo/);
  const dev = r => new Function('$', '$input', no(w73, 'Devolver só o resultado').parameters.jsCode)(x => mk(x === 'Ver ou liberar' ? { r } : { acao: 'liberar', origem: 'whatsapp' }), mk({}))[0].json;
  assert.deepEqual(dev({ ok: true, escalada_id: 1, oficial: { id: 5, segurada: 'jean' } }).oficial, { id: '5', segurada: 'jean' });
  assert.equal('oficial' in dev({ ok: true, escalada_id: 1 }), false);
  assert.match(no(w73, 'Ver ou liberar').parameters.query, /ml\.resposta_oficial_da_escalada/);
  const aoJean = oficial => { const nos = { 'Marcar o ponto': mk({ comando: '73', pedido: '{"orientacao":"x"}' }), 'Rodar o 73 (Liberar contato)': mk({ respondendo: true, oficial }), 'Ver o resultado': mk({ r: { feito: true } }) };
    return new Function('$', '$input', no(w17, 'Contar ao Jean').parameters.jsCode)(x => nos[x] || { isExecuted: false, first: () => { throw new Error('não rodou'); }, all: () => [] }, mk({ r: { feito: true } }))[0].json.texto; };
  assert.match(aoJean({ id: '5', segurada: 'jean' }), /^Liberei\. .*a resposta oficial 5 não pode ir ao arquivo público porque tem o seu nome\./);
  assert.match(aoJean({ id: '5', segurada: '' }), /me diz publica a resposta oficial 5, e eu te mostro o texto antes/);
  assert.equal(aoJean(undefined), 'Liberei. Respondo agora com o que você disse.');
});
caso('o que passa na conferência do banco aparece igual ao Jean: os dois lados comparados, letra por letra (2ª revisão)', () => {
  const sql = fs.readFileSync('sql/256_respostas_oficiais_pr.sql', 'utf8');
  const lista = sql.match(/!~ '(\^\[.*\]\*\$)'/)[1], passa = new RegExp(lista);
  let quantas = 0;
  for (let c = 0; c <= 0x10FFFF; c++) {
    if (c >= 0xD800 && c <= 0xDFFF) continue;
    const x = String.fromCodePoint(c), texto = 'a' + x + 'b';
    if (!passa.test(x)) continue;
    quantas++;
    assert.equal(sinais('Contar as respostas oficiais', texto), texto, 'o 17 muda o U+' + c.toString(16));
    assert.ok(!/[\p{C}\p{M}\p{Zl}\p{Zp}\p{Extended_Pictographic}*~`]/u.test(x) && (x === ' ' || !/\p{Zs}/u.test(x)), 'passa invisível ou símbolo: U+' + c.toString(16));
  }
  assert.ok(quantas > 200);
  for (const x of ['®', '™', '↔', '⌚', '‼', '\u200B', '\u202E', '\u200D', '\u2060', '\uFEFF', '\u00AD']) assert.ok(!passa.test(x), 'U+' + x.codePointAt(0).toString(16));
  for (const x of 'áàâãéêíóôõúüçÁÇªº°“”–—…€:;()[]/%&') assert.ok(passa.test(x), x);
});
caso('o pedido de mudança não passa pela IA e derruba o "pode" (2ª revisão)', () => {
  assert.equal(ordem('Sim, mas tira o nome da Fulana').acao, 'ajustar'); assert.equal(ordem('tira o nome da Fulana').acao, 'ia');
  assert.match(no(w17, 'Ver se muda a resposta oficial').parameters.query, /ml\.mudar_resposta_oficial\(\)/);
  assert.match(contar({ o: { ok: false, motivo: 'ajuste', id: 5 } }), /^Então não levo aquele texto a público\..*publica a resposta oficial 5, e o texto novo\.$/);
  assert.match(contar({ o: { ok: false, motivo: 'segurada', segurada: 'jean', id: 5, tirou_aprovacao: true } }), /aprovado antes também não vai mais\.$/);
  const recusa = o => new Function('$input', no(w17, 'Contar a recusa').parameters.jsCode)(mk({ o }));
  assert.match(recusa({ ok: false, motivo: 'ajuste', id: 5 })[0].json.texto, /resposta oficial 5 não vai mais a público/); assert.match(recusa({ ok: false, motivo: 'ja_tentada', id: 5 })[0].json.texto, /já comecei/);
  assert.match(no(w17, 'Recusar a ordem').parameters.query, /COALESCE\(ml\.mudar_resposta_oficial\(\), ml\.recusar_ultima_ordem\(\)\)/);
  const explica = new Function('$input', '$', no(w17, 'Explicar o pode').parameters.jsCode)(mk({ o: { ok: false, motivo: 'mostrar_de_novo', resposta_id: 5 } }), () => mk({ forte: false }));
  assert.match(explica[0].json.texto, /não levei nada a público\. Me diz publica a resposta oficial 5/);
  assert.match(no(w17, 'Anotar a mensagem ao Jean').parameters.options.queryReplacement, /Pedir o pode da resposta oficial/);
});
// O caminho da mensagem no 17, com um texto público esperando ou recém-aprovado: os nós de verdade, até a IA ou a resposta.
const separar = t => new Function('$', no(w17, 'Separar a mudança da ordem').parameters.jsCode)(() => mk(ordem(t)))[0].json;
const soDoTexto = (t, o = { ok: false, motivo: 'ajuste', id: 5 }) => new Function('$json', '$', 'return ' + no(w17, 'Muda a resposta oficial?').parameters.conditions.conditions[0].leftValue.slice(3, -2))({ o }, () => mk(separar(t)));
caso('com um texto público esperando o "pode", nenhuma outra ordem se perde; só o que é do texto fica sem a IA (DEC-510)', () => {
  for (const [de, para] of [['Pela IA?', 'Separar a mudança da ordem'], ['O pode vai à IA?', 'Separar a mudança da ordem'], ['Separar a mudança da ordem', 'Ver se muda a resposta oficial'], ['Ver se muda a resposta oficial', 'Muda a resposta oficial?'],
    ['Muda a resposta oficial?', 'Contar as respostas oficiais']]) assert.deepEqual(liga(w17, de), [para], de);
  assert.deepEqual(liga(w17, 'Muda a resposta oficial?', 1), ['Ler as instruções']);
  assert.match(no(w17, 'Ver se muda a resposta oficial').parameters.query, /\$1 = 'true' OR ml\.ordem_esperando\(\)->>'comando' = 'publicar_resposta_oficial'/);
  // Só do texto: sem a IA.
  for (const t of ['Sim, mas tira o nome da Fulana', 'tira o nome da Fulana', 'Tira o nome da Fulana e da Beltrana.', 'não, sem o nome dela', 'sim, mas sem o sobrenome', 'troca a palavra garantia por certeza', 'corrige o texto', 'espera, tá errado', 'errei',
    'tira a última frase'.replace('última ', ''), 'faltou uma vírgula', 'tira o nome da clínica']) { assert.equal(soDoTexto(t), true, t); assert.equal(separar(t).muda, true, t); }
  // Pedido de parar ou de mudar outra coisa: derruba a aprovação e chega à IA. As duas primeiras são da revisão.
  for (const t of ['Não manda mais nada', 'cancela a missão da AVX', 'para tudo', 'Para!', 'pare', 'para de mandar mensagem', 'para com isso', 'pausa a prospecção', 'encerra a missão', 'chega por hoje', 'segura tudo', 'não fala mais com a Fulana',
    'tira a Fulana da lista', 'tira o nome da Fulana da lista', 'tira o nome da Fulana e para tudo', 'tira o nome da Fulana e pausa a missão', 'Sim, mas não manda mais nada', 'sim, mas cancela a missão da AVX', 'mas antes pausa a missão', 'tira o nome dela do CRM',
    'muda o nome da missão', 'muda o texto da mensagem da missão', 'troca o horário para as 9h', 'cancela tudo', 'espera', 'calma aí', 'desliga a secretária', 'não responde a RXSync hoje', 'esquece a Fulana', 'tira o contato', 'tira o nome e encerra', 'corrige o texto. Para tudo',
    'tira o nome, e avisa o fulano', 'sim, mas fala que é de manhã']) { assert.equal(soDoTexto(t), false, t); assert.equal(separar(t).muda, true, t); }
  // A pergunta comum não tira uma aprovação já dada, e também chega à IA.
  for (const t of ['como estão os leads?', 'me lembra amanhã às 9h de ligar para o contador', 'manda um recado para o Fulano']) { assert.deepEqual(separar(t), { muda: false, so_texto: false }, t); assert.equal(soDoTexto(t), false, t); }
  // O "pode" com outro verbo ("pode encerrar") também não se perde.
  assert.equal(ordem('pode encerrar').acao, 'confirmar'); assert.equal(soDoTexto('pode encerrar'), false);
  // Sem texto público no meio, nada muda: tudo segue à IA.
  assert.equal(soDoTexto('tira o nome da Fulana', null), false);
});
caso('o Jean ouve o que houve com o texto e com a outra ordem, e a IA sabe que o texto já parou (DEC-510)', () => {
  const diz = (o, resposta, nome = 'Contar ao Jean', oficial = false) => new Function('$', '$input', no(w17, 'Tirar os sinais').parameters.jsCode)(
    x => ({ isExecuted: x === nome || (x === 'Ver se muda a resposta oficial' && o !== undefined) || (oficial && x === 'Contar as respostas oficiais'), first: () => ({ json: x === 'Ver se muda a resposta oficial' ? { o } : {} }) }), mk({ texto: resposta }))[0].json.texto;
  assert.equal(diz({ motivo: 'ajuste', id: 5 }, 'Encerro a missão da AVX sem agradecer. Pode?', 'Pedir o pode'), 'A resposta oficial 5 não vai mais a público. Se ainda quiser levar, me diz publica a resposta oficial 5.\nEncerro a missão da AVX sem agradecer. Pode?');
  assert.match(diz({ motivo: 'ajuste', id: 5, tirou_aprovacao: true }, 'Segurei todas as mensagens.'), /^A resposta oficial 5 não vai mais a público\..*\nSegurei todas as mensagens\.$/s);
  for (const motivo of ['ja_tentada', 'ja_no_pr']) assert.match(diz({ motivo, id: 5 }, 'Segurei tudo.'), /eu já tinha começado a levar a público, e isso eu não parei\. Para tirar, me diz tira a resposta oficial 5\.\nSegurei tudo\.$/);
  for (const o of [null, undefined]) assert.equal(diz(o, 'Feito.'), 'Feito.');
  assert.equal(diz({ motivo: 'ajuste', id: 5 }, 'Então não levo.', 'nada', true), 'Então não levo.', 'disse duas vezes');
  const montar = o => new Function('$', '$input', no(w17, 'Montar o pedido').parameters.jsCode)(x => { if (x === 'Ver se muda a resposta oficial' && o === undefined) throw new Error('não rodou'); return mk(x === 'Ver se muda a resposta oficial' ? { o } : { acao: 'ia', texto: 'Não manda mais nada' }); }, mk({ manual: 'm', estado: {} }))[0].json;
  const c = montar({ motivo: 'ajuste', id: 5 }); assert.match(c.contexto, /texto da resposta oficial 5[\s\S]*Se a mensagem pede outra coisa \(parar, pausar, encerrar/); assert.match(c.pedido, /Não manda mais nada/);
  for (const o of [null, undefined]) assert.doesNotMatch(montar(o).contexto, /resposta oficial/);
});
caso('o ramo público sem PR aparece na lista, para o orquestrador apagar (2ª revisão)', () => {
  assert.deepEqual(liga(w99, 'Anotar o ramo'), ['Criar o ramo']); assert.deepEqual(liga(w99, 'Tem o que mudar?', 0), ['Anotar o ramo']);
  assert.match(no(w99, 'Anotar o ramo').parameters.query, /ml\.resposta_oficial_ramo/);
  const l = x => contar({ l: { ligado: true, total: 1, lista: [{ id: 5, marca: 'rxsync', data: '20/12', texto: 'Inventada.', com_arquivo: true, estado: 'esperando_pr', ...x }] } }).split('\n')[1];
  const ramo = 'maria/resposta-oficial-5-incluir', aviso = /O ramo maria\/resposta-oficial-5-incluir é público e pode ter sobrado sem PR, e o orquestrador precisa apagar/;
  assert.match(l({ aprovada: true, parou: true, tentada: true, ramo }), aviso); assert.match(l({ tirar: 'sem_entrada', ramo }), aviso);
  assert.match(l({ segurada: 'nome', tentada: true, ramo }), aviso); assert.match(l({ tirar: 'sem_entrada', pr: 30 }), /O ramo maria\/resposta-oficial-5-incluir é público e pode ter sobrado, e/);
  assert.doesNotMatch(l({ aprovada: true }), /ramo/); assert.doesNotMatch(l({ tirar: 'sem_entrada' }), /ramo/); assert.match(l({ segurada: 'nome', tentada: true }), /Me pede para tirar essa/);
});
caso('a lista e as respostas dizem a verdade em cada estado (furo 3)', () => {
  const l = x => contar({ l: { ligado: true, total: 1, lista: [{ id: 5, marca: 'rxsync', data: '20/12', texto: 'Inventada.', com_arquivo: true, ...x }] } }).split('\n')[1];
  const pr = { estado: 'pr_aberto', pr: 30, r_id: 'R-040' }, e = { estado: 'esperando_pr' };
  assert.match(l(pr), /foi ao PR 30 como a R-040, e vale para todos depois que ele entrar/); assert.doesNotMatch(l({ ...pr, r_id: null }), /null/);
  assert.match(l({ ...pr, tirar: 'esperando_inclusao' }), /espero o PR 30, que ainda está aberto/); assert.match(l({ ...pr, tirar: 'pr_aberto', pr_tirar: 31 }), /o PR 31 a tira, e ela sai quando ele entrar/);
  assert.match(l({ ...pr, tirar: 'sem_entrada' }), /nem chegou a entrar/); assert.match(l({ ...pr, tirar: 'nao_achada' }), /não achei a entrada no arquivo/);
  assert.match(l({ ...pr, tirar: 'esperando_pr', parou: true }), /parei depois de 3 tentativas/); assert.match(l({ ...e, tirar: 'esperando_pr' }), /ainda vou ver o PR/);
  assert.match(l(e), /esperando o seu pode/); assert.match(l({ ...e, segurada: 'contato' }), /não pode ir a público porque tem e-mail ou telefone/); assert.match(l({ ...e, aprovada: true }), /aprovada, esperando o PR/);
  assert.match(l({ ...e, aprovada: true, parou: true }), /parei depois de 3 tentativas/); assert.match(l({ estado: 'recusada', motivo: 'desconto' }), /ficou de fora porque fala de desconto/); assert.match(l({ ...e, com_arquivo: false }), /fica só aqui/);
  assert.match(contar({ l: { ligado: false, total: 12, lista: [{ id: 5, marca: 'avx', data: '20/12', texto: 'x '.repeat(80), ...e }] } }), /são 12 ao todo[\s\S]*\(continua\)"\nO PR automático está desligado/);
  assert.match(contar({ o: { ok: true, id: 5, marca: 'rxsync', estado: 'pr_aberto', pr: 30, texto: 'I.' } }), /se ainda está aberto, eu espero ele entrar ou ser fechado\. Pode\?$/);
  assert.match(contar({ o: { ok: true, id: 5, marca: 'rxsync', ...e, tentada: true, texto: 'I.' } }), /já comecei a abrir o PR/); assert.match(contar({ o: { ok: true, id: 5, marca: 'rxsync', ...e, texto: 'I.' } }), /ainda não foi ao GitHub/);
  assert.match(contar({ t: { ok: true, como: 'pr', id: 5, ligado: true } }), /Se ela entrou, abro o PR que a tira/); assert.match(contar({ t: { ok: true, como: 'apagada', id: 5 } }), /não tinha ido ao GitHub/);
  assert.match(contar({ t: { ok: false, motivo: 'segurada', segurada: 'nome', id: 5 } }), /não pode ir/);
});
console.log(`\nAs respostas oficiais: ${n} casos certos.`);
