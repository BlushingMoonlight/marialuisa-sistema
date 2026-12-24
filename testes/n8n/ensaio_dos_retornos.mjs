// Teste: o ensaio do 2º e do 3º retorno (DEC-603, DEC-604). O 87 é o gerado, com o código do 21 de agora; o pedido dele é o que o 21 monta, letra por letra;
// faz no máximo 30 chamadas, só ao 06, sem contato; para antes de chamar com pouca verba; e a exceção das travas 14 e 15 não serve a mais nada.
// Confere também a regra nova do 2º e do 3º no 21 e o que o conferidor do texto acusa. Sem IA. Roda na Action "Conferir n8n e SQL": node testes/n8n/ensaio_dos_retornos.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { ARQUIVO, montar87, igual } from '../../scripts/ensaio_dos_retornos.mjs';
import { perigos, regrasDoGit } from '../../scripts/regras_n8n.mjs';
import { CASOS, QUANDO, nosDoRetorno, lerNo, relogio, defeitos } from '../ensaio/retornos_casos.mjs';
import { doGit, pedidoDoRetorno } from '../ensaio/retornos.mjs';
const w = JSON.parse(fs.readFileSync(ARQUIVO, 'utf8')), w21 = JSON.parse(fs.readFileSync('n8n/21 - Conversas - Responder.json', 'utf8'));
const js = (de, nome) => de.nodes.find(n => n.name === nome).parameters.jsCode;
let n = 0; const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const git = doGit();
const DB = { motivo: '', manuais: git.manuais, commit: 'abcdef0', como_chegou: true, precos: { 'essencial.mensal': 'R$ 299', 'gestao.mensal': 'R$ 599' },
  arquivo: '# Conhecimento\n\nO Essencial custa {{preco:essencial.mensal}}.\n\n## Os modelos de mensagem\nNão vai.\n\n## O que ela nunca diz\n- Nada.\n' };
const BANCO = { manuais: git.manuais, como_chegou: true, conhecimento: { commit: 'abcdef0', texto: '# Conhecimento\n\nO Essencial custa R$ 299.\n\n## O que ela nunca diz\n- Nada.' } };
// O 87 inteiro, nó por nó, com o banco e o 06 falsos.
function rodar(ia, db = DB) {
  const runs = {}, pedidos = [], it = a => a.map(json => ({ json }));
  const $ = nome => ({ isExecuted: !!runs[nome], first: () => runs[nome].at(-1)[0], all: (_, r = runs[nome].length - 1) => { if (!runs[nome][r]) throw new Error('sem a passagem'); return runs[nome][r]; } });
  const code = (nome, entrada) => { const r = (runs[nome] || []).length, s = new Function('$', '$input', '$runIndex', js(w, nome))($, { all: () => entrada, first: () => entrada[0] }, r); (runs[nome] ||= []).push(s); return s; };
  runs['Ler os manuais'] = [it([db])];
  let entrada = runs['Ler os manuais'][0];
  if (db.motivo === '') for (let volta = 0; volta < 5; volta++) {
    const ps = code('Montar os pedidos', entrada); pedidos.push(...ps.map(x => x.json));
    entrada = code('Conferir os textos', ps.map((p, item) => ({ json: ia(p.json), pairedItem: { item } })));
    if (!entrada[0].json.seguir) break;
  }
  return { pedidos, r: code('Montar o resultado', entrada)[0].json };
}
const responde = p => ({ ok: true, modelo: 'm', custo_reais: 0.2, r: { estado: 'respondeu', resposta: p.numero < 3 ? 'Oi, a equipe pode assumir qualquer conversa quando quiser' : 'Dá pra cancelar com 30 dias de aviso. Não vou insistir, é só me chamar' } });

caso('o 87 do git é o gerado, com o código do 21 de agora (mudou o 21 ou os casos: node scripts/ensaio_dos_retornos.mjs --gravar)', () => assert.ok(igual(w, montar87())));
caso('30 textos: 14 do 2º, 2 do 1º da prospecção fria e, em cima do 2º, 14 do 3º, com o custo e os defeitos', () => {
  const { pedidos, r } = rodar(responde);
  assert.equal(pedidos.length, 30); assert.deepEqual([r.ok, r.chamadas, r.custo_reais], [true, 30, 6]); assert.equal(r.textos.length, 30);
  assert.deepEqual([1, 2, 3].map(x => pedidos.filter(p => p.numero === x).length), [2, 14, 14]); assert.ok(pedidos.slice(16).every(p => p.numero === 3 && p.pedido.includes('a equipe pode assumir qualquer conversa'))); assert.equal(r.com_defeito, 0, r.textos.join('\n'));
});
caso('o pedido é, letra por letra, o que o 21 monta com o que o banco daria', () => {
  for (const p of rodar(responde).pedidos) {
    const k = CASOS.find(x => x.id === p.caso), segundo = p.numero === 3 ? p.conversa.at(-1).texto : '', { nos } = nosDoRetorno(k, p.numero, segundo, BANCO);
    const certo = new Function('$', '$input', 'Date', js(w21, 'Montar o pedido'))(lerNo(nos), {}, relogio(QUANDO[p.numero]))[0].json;
    for (const c of ['regras', 'manual', 'conhecimento', 'regras_da_conversa', 'contexto', 'pedido', 'esquema']) assert.equal(p[c], certo[c], p.caso + ': ' + c);
  }
});
caso('com pouca verba, o parar tudo ou a reserva, nenhuma chamada; caro demais ou sem resposta, sem a segunda passagem', () => {
  const x = rodar(responde, { motivo: 'pouca_verba' }); assert.deepEqual([x.pedidos.length, x.r.ok, x.r.motivo], [0, false, 'pouca_verba']);
  assert.equal(rodar(p => ({ ...responde(p), custo_reais: 1 })).pedidos.length, 16);
  const falhou = rodar(() => ({ ok: false, motivo: 'ia_parada' })); assert.equal(falhou.pedidos.length, 16); assert.equal(falhou.r.ok, false); assert.match(falhou.r.textos[0], /ia_parada/);
});
caso('a exceção é só esta: o nome, desligado, a consulta e a credencial fixas, só o 06 sem contato, sem rede nem outro workflow', () => {
  assert.deepEqual([...perigos(w), ...regrasDoGit(w)], []);
  const com = f => { const c = JSON.parse(JSON.stringify(w)); f(c, nome => c.nodes.find(x => x.name === nome).parameters); return perigos(c).join(' '); };
  assert.match(com(c => { c.active = true; }), /desligado/);
  assert.match(com((c, p) => { p('Ler os manuais').query = 'SELECT * FROM ml.contatos'; }), /consulta fixa/);
  assert.match(com((c, p) => { p('Perguntar à IA (06)').workflowId.value = 'nome:22 - Conversas - Enviar'; }), /só chama o 06/);
  assert.match(com((c, p) => { p('Perguntar à IA (06)').workflowInputs.value.contato_id = '7'; }), /sem contato/);
  assert.match(com(c => { c.nodes.push({ name: 'X', type: 'n8n-nodes-base.httpRequest', parameters: { url: 'https://api.anthropic.com' } }); }), /não pode ter/);
  assert.match(com(c => { c.name = '87 - Empresa - Outro'; }), /é só o "87/);
  const IA = 'Perguntar à IA (06)', banco = c => c.nodes.find(x => x.name === 'Ler os manuais');
  assert.match(com(c => { c.nodes.push({ ...c.nodes.find(x => x.name === IA), name: 'Outra vez' }); }), /um nó só/); assert.match(com(c => { c.nodes = c.nodes.filter(x => x.name !== IA); }), /um nó só/);
  for (const f of [p => { p.source = 'parameter'; }, p => { p.source = 'url'; }, p => { p.workflowJson = '{}'; }, p => { p.workflowPath = '/x'; }, p => { p.workflowUrl = 'https://exemplo.invalid'; },
    p => { p.workflowInputs.value.papel = 'diretora'; }, p => { delete p.workflowInputs.value.papel; }, p => { p.workflowInputs.value.troca = '7'; }]) assert.match(com((c, p) => f(p(IA))), /só chama o 06/);
  assert.match(com((c, p) => { p('Ler os manuais').options = { queryReplacement: 'x' }; }), /sem opção/);
  for (const f of [c => { banco(c).credentials.postgres.name = 'Banco da Maria Luísa (leitura)'; }, c => { delete banco(c).credentials; }, c => { banco(c).credentials.httpHeaderAuth = { name: 'API do Claude (Maria Luísa)' }; }]) assert.match(com(f), /só usa a credencial/);
  assert.match(com(c => { c.nodes.find(x => x.name === IA).credentials = { httpHeaderAuth: { name: 'API do Claude (Maria Luísa)' } }; }), /não usa credencial/);
  for (const t of ['await this.helpers.httpRequest({})', 'return $env.X', "require('crypto')"]) assert.match(com((c, p) => { p('Montar o resultado').jsCode += '\n' + t; }), /não usa a rede/, t);
  assert.match(com((c, p) => { p('Pode ensaiar?').conditions.conditions[0].leftValue = '={{ $env.X }}'; }), /não usa a rede/);
  assert.match(com(c => { c.name = '88 - Empresa - Outro'; }), /Available in MCP[\s\S]*guarda execuções/);
});
caso('no 21, a regra do 2º e do 3º; o 1º fica como estava, e nenhum retorno leva a oferta direta, que diz que a pessoa respondeu', () => {
  const regra = (k, numero) => pedidoDoRetorno(k, numero, 'Um 2º inventado', git).p.regras_da_conversa, fria = CASOS.find(k => k.fria);
  for (const k of CASOS) for (const x of [2, 3]) {
    const r = regra(k, x); assert.doesNotMatch(r, /A OFERTA DIRETA|lembrando um detalhe de negócio/); assert.match(r, /sem repetir o que já disse\. Frases curtas/); assert.match(r, /Não suponha o que a pessoa não contou/);
  }
  assert.match(regra(fria, 2), /não o mesmo com outras palavras.*Não diga que vai escrever de novo/); assert.match(regra(fria, 3), /duas frases no máximo.*Tema já falado \(teste, agenda, preço, noite\) não conta como novo/);
  // O 1º e o último de quem não tem os 3: a regra de sempre, sem a oferta direta. A resposta na prospecção fria continua com ela.
  const com = retorno => { const { nos } = nosDoRetorno(fria, 2, '', BANCO); nos['Ler o contexto'].c.retorno = retorno; return new Function('$', '$input', js(w21, 'Montar o pedido'))(lerNo(nos), {})[0].json.regras_da_conversa; };
  for (const rt of [{ numero: 1, de: 3, ultimo: false, motivo: 'sumiu' }, { numero: 2, ultimo: true, motivo: 'sumiu' }]) { const r = com(rt); assert.match(r, /lembrando um detalhe de negócio/); assert.doesNotMatch(r, /A OFERTA DIRETA|Não suponha|robô \(/); }
  const { nos } = nosDoRetorno(fria, 2, '', BANCO); nos['Receber o pedido'] = { modo: 'nova', mensagem_id: '5' }; delete nos['Ler o contexto'].c.retorno;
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
console.log(`\nO ensaio dos retornos: ${n} casos certos.`);
