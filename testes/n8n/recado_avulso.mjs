// Teste: o recado avulso a um número novo pelo WhatsApp do Jean (DEC-125). O "pode" mostra o texto e o final do número;
// a recusa de um número só é dita sem "o primeiro da lista"; a IA sabe o formato e o limite da brincadeira.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/recado_avulso.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input, $env = {}) => new Function('$', '$input', '$env', js)($, $input, $env);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)'), w10 = ler('10 - Comandos - Criar missão');
const campos = { briefing: { tipo_lote: 'recado' }, contatos: [{ tipo: 'empresa', nome: 'Pizzaria Um', numero: '11 98765-' + '0711' }], mensagem: 'Oi, aqui é a Maria Luísa, assistente do Jean. Ele mandou dizer que a pizza de ontem estava boa demais' };

caso('o "pode" do recado avulso mostra o texto, o final do número e a origem', () => {
  const $ = nome => ({ 'Ler as instruções': mk({ estado: {} }) })[nome];
  const r = rodar(no(w17, 'Pedir o pode').parameters.jsCode, $, mk({ comando: 'criar_missao', campos: JSON.stringify(campos), o: { ok: true } }))[0].json;
  assert.match(r.texto, /^Mando para Pizzaria Um \(DDD 11, final 0711\) assim, Oi, aqui é a Maria Luísa/);
  assert.match(r.texto, /Fica registrado que o número veio de você\. Pode\?$/);
});
caso('a recusa do recado avulso fala do número, não da lista', () => {
  const js = no(w17, 'Contar ao Jean').parameters.jsCode;
  const $ = r => nome => ({ 'Ver o resultado': mk({ r }), 'Marcar o ponto': mk({ comando: '10', pedido: JSON.stringify(campos) }) })[nome];
  assert.equal(rodar(js, $({ feito: false, motivo: 'contato_recusado', recusas: [{ posicao: 0, motivo: 'bloqueado' }] }), mk({ e: {} }))[0].json.texto,
    'Não mandei. Esse número pediu para não receber mais mensagens.');
  assert.equal(rodar(js, $({ feito: false, motivo: 'contato_recusado', recusas: [{ posicao: 0, motivo: 'numero_invalido' }] }), mk({ e: {} }))[0].json.texto,
    'Não mandei. Esse número não parece telefone.');
  assert.match(rodar(js, $({ feito: false, motivo: 'secretaria_desligada' }), mk({ e: {} }))[0].json.texto, /secretária/);
  assert.match(rodar(js, $({ feito: false, motivo: 'um_numero_por_recado' }), mk({ e: {} }))[0].json.texto, /um de cada vez/);
});
caso('a IA das ordens sabe o formato do recado avulso e o limite da brincadeira', () => {
  const js = no(w17, 'Montar o pedido').parameters.jsCode;
  const r = rodar(js, nome => ({ 'Ler a ordem': mk({ acao: 'ia', texto: 'manda pro ' + '11 98765-' + '0711 que a pizza tava boa' }) })[nome], mk({ estado: {}, manual: 'm' }))[0].json;
  assert.match(r.regras, /o recado avulso a um número novo \(DEC-125\)/);
  assert.match(r.regras, /"tipo_lote": "recado"/);
  assert.match(r.regras, /não ofenda ninguém, não minta sobre quem você é/);
  assert.match(r.regras, /nunca do estado nem de uma conversa/);
});
caso('o número tem de estar escrito na mensagem do Jean e não pode ser o dele (trava 39)', () => {
  const js = no(w17, 'Entender a ordem').parameters.jsCode;
  const num = '11 98765-' + '0711';
  const $ = texto => nome => ({ 'Ler a ordem': mk({ texto }), 'Ler as instruções': mk({}) })[nome];
  const ok = rodar(js, $('manda pro ' + num + ' que a pizza tava boa'), mk({ ok: true, r: { comando: 'criar_missao', campos: JSON.stringify({ ...campos, briefing: { tipo_lote: 'recado', papel: 'secretaria' } }), resposta: '' } }), { ML_JEAN_WHATSAPP: '55' + '4899999' + '0000' })[0].json;
  assert.equal(ok.acao, 'pendente'); assert.ok(!('papel' in JSON.parse(ok.campos).briefing), 'o papel ficou no recado avulso');
  const fora = rodar(js, $('manda pra pizzaria que a pizza tava boa'), mk({ ok: true, r: { comando: 'criar_missao', campos: JSON.stringify(campos), resposta: '' } }))[0].json;
  assert.equal(fora.acao, 'responder'); assert.match(fora.texto, /número escrito/);
  const jean = rodar(js, $('manda pro ' + num + ' oi'), mk({ ok: true, r: { comando: 'criar_missao', campos: JSON.stringify(campos), resposta: '' } }), { ML_JEAN_WHATSAPP: '55' + '1198765' + '0711' })[0].json;
  assert.match(jean.texto, /seu número/);
});
caso('o 10 marca por onde veio o recado: o Projeto ou o WhatsApp, nunca pelo pedido (DEC-169)', () => {
  const js = no(w10, 'Preparar o pedido').parameters.jsCode;
  const pedido = { ...campos, contatos: [{ ...campos.contatos[0], via: 'whatsapp' }] };
  // Pelo Projeto: o corpo do Webhook, e o "via" do pedido não vale.
  const doProjeto = rodar(js, () => undefined, mk({ body: pedido }))[0].json;
  assert.equal(doProjeto.contatos[0].via, 'projeto');
  // Pelo 17.
  const do17 = rodar(js, nome => (nome === 'Receber do 17' ? mk({}) : undefined), mk({ pedido: JSON.stringify({ ...campos, contatos: [{ ...campos.contatos[0], via: 'projeto' }] }) }))[0].json;
  assert.equal(do17.contatos[0].via, 'whatsapp');
  // A hora da ordem (DEC-544) só vale pelo 17: o Projeto não a escolhe.
  const comHora = { ...campos, briefing: { ...campos.briefing, ordem_em: '2026-12-22T18:20:00+00:00' } };
  assert.equal(rodar(js, nome => (nome === 'Receber do 17' ? mk({}) : undefined), mk({ pedido: JSON.stringify(comHora) }))[0].json.briefing.ordem_em, '2026-12-22T18:20:00+00:00');
  assert.equal('ordem_em' in rodar(js, () => undefined, mk({ body: comHora }))[0].json.briefing, false);
  // No n8n, o nó que não rodou vem com isExecuted false (ou dá erro): é o Projeto.
  assert.equal(rodar(js, () => ({ isExecuted: false }), mk({ body: pedido }))[0].json.contatos[0].via, 'projeto');
  assert.equal(rodar(js, () => { throw new Error('não rodou'); }, mk({ body: pedido }))[0].json.contatos[0].via, 'projeto');
  assert.ok(w10.nodes.some(x => x.name === 'Receber do 17'));
});
console.log(`O recado avulso: ${n} casos certos.`);
