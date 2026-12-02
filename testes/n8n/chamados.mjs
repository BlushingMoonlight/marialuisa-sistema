// Teste: os workflows chamados por outro (sub-workflows) ficam sempre ligados, com a mesma regra na publicação, no
// vigia e no arquivo (DEC-113), e a chamada ao 53 (a agenda) funciona no estado em que ele está: os três nós do Google
// desligados até a credencial existir (DEC-111), e, depois, ligados. Roda o 53 nó a nó, com o banco e o Google de
// mentira. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/chamados.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { chamadosDaPasta, deveFicarLigado, diferencaDoVivo, resolverNomes } from '../../scripts/n8n_api.mjs';

const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const copia = o => JSON.parse(JSON.stringify(o));
const AGENDA = '53 - Secretária - Agenda';
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

// 1. A regra: quem é chamado fica ligado, e o arquivo diz isso.
const chamados = chamadosDaPasta();
caso('o 53 e o 07 estão entre os chamados', () => {
  assert.ok(chamados.has(AGENDA)); assert.ok(chamados.has('07 - Sistema - Buscar empresas'));
});
caso('todo workflow chamado por outro tem "active": true no arquivo, como o 07', () => {
  for (const nome of chamados) assert.equal(ler(nome).active, true, nome);
});

// 2. O vigia compara com a mesma regra da publicação.
const vivos = [{ id: 'wf01', name: '01 - Sistema - Falhas' }];
function comoONoAr(arq, ligado) {
  const v = copia(arq);
  v.id = 'vivo53'; v.active = ligado; v.settings = { ...v.settings, errorWorkflow: 'wf01' };
  return v;
}
const arq53 = ler(AGENDA);
caso('o 53 ligado no n8n é igual ao arquivo (o vigia não o derruba)', () => {
  assert.equal(diferencaDoVivo(arq53, comoONoAr(arq53, true), vivos, chamados), '');
});
caso('o 53 desligado no n8n é diferença (o vigia avisa; a publicação o religa)', () => {
  assert.equal(diferencaDoVivo(arq53, comoONoAr(arq53, false), vivos, chamados), 'está desligado no n8n');
});
caso('o erro de 02/12/2026: com o arquivo desligado e sem a regra dos chamados, o vigia via "ligado no n8n"', () => {
  const antigo = { ...copia(arq53), active: false };
  assert.equal(diferencaDoVivo(antigo, comoONoAr(arq53, true), vivos), 'está ligado no n8n');
  // Com a regra, o mesmo arquivo espera o 53 ligado, como a publicação faz.
  assert.equal(deveFicarLigado(antigo, chamados), true);
  assert.equal(diferencaDoVivo(antigo, comoONoAr(arq53, true), vivos, chamados), '');
});

// 3. Quem chama o 53 o acha pelo nome.
for (const quem of ['21 - Conversas - Responder', '51 - Secretária - Confirmar marcação']) {
  caso(`o ${quem.slice(0, 2)} chama o 53 pelo nome, e a publicação troca o nome pelo id do n8n`, () => {
    const w = ler(quem);
    const no = w.nodes.find(x => x.type === 'n8n-nodes-base.executeWorkflow' && x.parameters.workflowId.value === 'nome:' + AGENDA);
    assert.ok(no, 'não achou a chamada ao 53');
    assert.equal(no.onError, 'continueRegularOutput', 'a chamada ao 53 tem de seguir quando ele falha');
    const todos = fs.readdirSync('n8n').filter(f => f.endsWith('.json')).map((f, i) => ({ id: 'wf' + i, name: f.slice(0, -5) }));
    const r = resolverNomes(w, [...todos.filter(t => t.name !== AGENDA), { id: 'clCMEB0EcAsTJAXv', name: AGENDA }], true);
    assert.equal(r.nodes.find(x => x.name === no.name).parameters.workflowId.value, 'clCMEB0EcAsTJAXv');
  });
}

// 4. O 53 rodando nó a nó: o gatilho, o banco de mentira, os nós de código de verdade, os IF pela expressão, e o nó
// desligado repassando a entrada, como o n8n faz.
function rodar(w, entrada, { regras, google }) {
  const porNome = new Map(w.nodes.map(x => [x.name, x]));
  const saidas = new Map();
  const executado = nome => saidas.has(nome);
  const $ = nome => ({ first: () => ({ json: saidas.get(nome)[0] }), get isExecuted() { return executado(nome); } });
  const avaliar = (expr, json) => new Function('$json', '$', 'return (' + String(expr).replace(/^=\{\{\s*/, '').replace(/\s*\}\}$/, '') + ');')(json, $);
  let atual = w.nodes.find(x => x.type === 'n8n-nodes-base.executeWorkflowTrigger').name;
  let json = entrada, ultimo = null;
  for (let passos = 0; atual && passos < 30; passos++) {
    const no = porNome.get(atual);
    let saida = 0;
    if (no.disabled) { /* repassa a entrada */ }
    else if (no.type === 'n8n-nodes-base.executeWorkflowTrigger') { /* a entrada */ }
    else if (no.type === 'n8n-nodes-base.postgres') json = { r: regras };
    else if (no.type === 'n8n-nodes-base.code') {
      const r = new Function('$', '$input', no.parameters.jsCode)($, { first: () => ({ json }) });
      json = r[0].json;
    } else if (no.type === 'n8n-nodes-base.httpRequest') json = google(no, json);
    else if (no.type === 'n8n-nodes-base.if') {
      // Só o IF simples (uma condição booleana "é verdadeiro"); outro formato pede um simulador melhor.
      const cs = no.parameters.conditions.conditions;
      if (cs.length !== 1 || cs[0].operator.type !== 'boolean' || cs[0].operator.operation !== 'true') throw new Error('IF que o teste não simula: ' + no.name);
      saida = avaliar(cs[0].leftValue, json) ? 0 : 1;
    }
    else throw new Error('tipo de nó sem simulação: ' + no.type);
    saidas.set(atual, [json]); ultimo = atual;
    const prox = ((w.connections[atual] || {}).main || [])[saida] || [];
    if (prox.length > 1) throw new Error('saída com mais de uma ligação, que o teste não simula: ' + atual);
    atual = prox.length ? prox[0].node : null;
  }
  return { json, ultimo };
}
const REGRAS = { dias: [1, 2, 3, 4, 5, 6, 7], inicio: '09:00', fim: '18:00', duracao_min: 60, calendario_id: null, tomados: [] };
const hoje = new Date(Date.now() + 2 * 86400000);
const inicio = new Date(Date.UTC(hoje.getUTCFullYear(), hoje.getUTCMonth(), hoje.getUTCDate(), 13)).toISOString();
const fim = new Date(Date.UTC(hoje.getUTCFullYear(), hoje.getUTCMonth(), hoje.getUTCDate(), 14)).toISOString();
const MARCAR = { op: 'marcar', inicio, fim, titulo: 'Horário marcado pela Maria Luísa', descricao: 'teste' };
const semGoogle = () => { throw new Error('chamou o Google com o nó desligado'); };

caso('hoje (os nós do Google desligados): os três nós estão desligados e sem credencial', () => {
  const http = arq53.nodes.filter(x => x.type === 'n8n-nodes-base.httpRequest');
  assert.equal(http.length, 3);
  for (const x of http) { assert.equal(x.disabled, true, x.name); assert.equal(x.credentials, undefined, x.name); }
});
caso('hoje: pedir os horários livres devolve ok falso, sem erro (o 21 anota como recado)', () => {
  const r = rodar(arq53, { op: 'livres' }, { regras: REGRAS, google: semGoogle });
  assert.equal(r.ultimo, 'Devolver a resposta'); assert.equal(r.json.ok, false);
});
caso('hoje: marcar devolve ok falso, sem erro (o 51 grava "falhou", e a marcação continua pendente)', () => {
  const r = rodar(arq53, MARCAR, { regras: REGRAS, google: semGoogle });
  assert.equal(r.ultimo, 'Devolver a resposta'); assert.equal(r.json.ok, false);
});
caso('hoje: o 21 recebe o ok falso e manda anotar como recado, sem horários', () => {
  const w21 = ler('21 - Conversas - Responder');
  const js = w21.nodes.find(x => x.name === 'Montar o pedido').parameters.jsCode;
  const agenda = rodar(arq53, { op: 'livres' }, { regras: REGRAS, google: semGoogle }).json;
  const mk = o => ({ first: () => ({ json: o }), isExecuted: true });
  const $ = nome => ({ 'Ler o contexto': mk({ c: { papel: 'secretaria', briefing: {}, contato: {}, conversa: [], manual: 'm', contato_id: 2 } }),
    'Receber o pedido': mk({ modo: 'responder', mensagem_id: '1' }), 'Ver a agenda (53)': mk(agenda) })[nome];
  const r = new Function('$', '$input', js)($, mk({}))[0].json;
  assert.equal(r.livres, '[]'); assert.match(r.regras, /anote como recado/);
});

// Depois do PR da credencial: os nós ligados, com o Google de mentira.
const ligado = copia(arq53);
for (const x of ligado.nodes) if (x.type === 'n8n-nodes-base.httpRequest') delete x.disabled;
const google = (no, entrada) => {
  if (/freeBusy$/.test(no.parameters.url)) return { calendars: { primary: { busy: [] } } };
  if (/calendars$/.test(no.parameters.url)) return { id: 'agenda-da-maria-luisa' };
  return { id: 'evento-1' };
};
caso('depois da credencial: os horários livres saem, com a grade inteira para o banco conferir', () => {
  const r = rodar(ligado, { op: 'livres' }, { regras: REGRAS, google });
  assert.equal(r.json.ok, true); assert.ok(r.json.livres.length > 0); assert.ok(r.json.validos.length >= r.json.livres.length);
});
caso('depois da credencial: marcar cria a agenda dela na primeira vez e põe o evento nela', () => {
  const r = rodar(ligado, MARCAR, { regras: REGRAS, google });
  assert.equal(r.ultimo, 'Devolver o evento');
  assert.deepEqual(r.json, { ok: true, op: 'marcar', ocupado: false, evento_id: 'evento-1', calendario_id: 'agenda-da-maria-luisa' });
});
caso('depois da credencial: o Google sem acesso vira falha (o 01 avisa o Jean)', () => {
  assert.throws(() => rodar(ligado, { op: 'livres' }, { regras: REGRAS, google: () => ({ error: { message: '401 - invalid_grant' } }) }), /agenda_sem_acesso/);
});
console.log(`Chamados e a agenda: ${n} casos certos.`);
