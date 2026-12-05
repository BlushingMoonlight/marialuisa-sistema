// Teste: os workflows chamados por outro (sub-workflows) ficam sempre ligados, com a mesma regra na publicação, no
// vigia e no arquivo (DEC-113), e o n8n dela não tem Google (DEC-114): a agenda do Jean só passa pelo Projeto, e o 51
// e o 53 saíram. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/chamados.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { chamadosDaPasta, deveFicarLigado, diferencaDoVivo, nomesChamados } from '../../scripts/n8n_api.mjs';
import { perigos } from '../../scripts/regras_n8n.mjs';

const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const copia = o => JSON.parse(JSON.stringify(o));
const todos = fs.readdirSync('n8n').filter(f => f.endsWith('.json')).map(f => JSON.parse(fs.readFileSync('n8n/' + f, 'utf8')));
const BUSCA = '07 - Sistema - Buscar empresas';
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

// 1. A regra: quem é chamado fica ligado, e o arquivo diz isso.
const chamados = chamadosDaPasta();
caso('a lista dos chamados tem os sub-workflows de hoje', () => {
  for (const nome of ['06 - Sistema - Perguntar à IA', BUSCA, '21 - Conversas - Responder', '30 - Avisos - Avisar o Jean', '50 - Secretária - Lembrete'])
    assert.ok(chamados.has(nome), nome);
});
caso('todo workflow chamado por outro tem "active": true no arquivo, como o 07', () => {
  for (const nome of chamados) assert.equal(ler(nome).active, true, nome);
});
caso('todo nome chamado existe como arquivo (nenhum chamado ficou sem o workflow)', () => {
  const nomes = new Set(todos.map(w => w.name));
  for (const nome of chamados) assert.ok(nomes.has(nome), nome);
});

// 2. O vigia compara com a mesma regra da publicação (com o 07, o modelo).
const vivos = [{ id: 'wf01', name: '01 - Sistema - Falhas' }, { id: 'wf25', name: '25 - Conversas - Falar com a Evolution' }];
function comoONoAr(arq, ligado) {
  const v = copia(arq);
  v.id = 'vivo07'; v.active = ligado; v.settings = { ...v.settings, errorWorkflow: 'wf01' };
  // No n8n, a chamada ao 25 (DEC-261) já tem o id dele, como a publicação deixa.
  for (const n of v.nodes) if (n.parameters?.workflowId?.value === 'nome:25 - Conversas - Falar com a Evolution')
    n.parameters.workflowId = { ...n.parameters.workflowId, value: 'wf25', mode: 'id', cachedResultName: '25 - Conversas - Falar com a Evolution' };
  return v;
}
const arq07 = ler(BUSCA);
caso('o 07 ligado no n8n é igual ao arquivo (o vigia não o derruba)', () => {
  assert.equal(diferencaDoVivo(arq07, comoONoAr(arq07, true), vivos, chamados), '');
});
caso('o 07 desligado no n8n é diferença (o vigia avisa; a publicação o religa)', () => {
  assert.equal(diferencaDoVivo(arq07, comoONoAr(arq07, false), vivos, chamados), 'está desligado no n8n');
});
caso('o erro de 02/12/2026: com o arquivo desligado e sem a regra dos chamados, o vigia via "ligado no n8n"', () => {
  const antigo = { ...copia(arq07), active: false };
  assert.equal(diferencaDoVivo(antigo, comoONoAr(arq07, true), vivos), 'está ligado no n8n');
  assert.equal(deveFicarLigado(antigo, chamados), true);
  assert.equal(diferencaDoVivo(antigo, comoONoAr(arq07, true), vivos, chamados), '');
});

// 3. Sem Google no n8n dela (DEC-114).
caso('o 51 e o 53 saíram, e ninguém os chama', () => {
  for (const f of ['51 - Secretária - Confirmar marcação', '53 - Secretária - Agenda']) assert.ok(!fs.existsSync(`n8n/${f}.json`), f);
  for (const w of todos) for (const nome of nomesChamados(w)) assert.ok(!/^5[13] - /.test(nome), `${w.name} chama ${nome}`);
});
caso('nenhum workflow cita o Google nem uma credencial OAuth2, e as regras de perigo reprovam se citar', () => {
  for (const w of todos) assert.ok(!/googleapis|accounts\.google|oAuth2Api/i.test(JSON.stringify(w)), w.name);
  const teste = { name: '52 - Secretária - Lembrar o Jean', settings: {}, nodes: [{ name: 'Agenda', type: 'n8n-nodes-base.httpRequest',
    parameters: { url: 'https://www.googleapis.com/calendar/v3/freeBusy' }, credentials: { oAuth2Api: { id: 'x', name: 'Google Agenda (Maria Luísa)' } } }] };
  const p = perigos(teste).join(' | ');
  assert.match(p, /chama o Google/); assert.match(p, /credencial do Google ou OAuth2/);
});
caso('o 21 não lê agenda: o pedido de horário vira recado, com a sugestão da pessoa', () => {
  const w21 = ler('21 - Conversas - Responder');
  assert.ok(!w21.nodes.some(x => /agenda/i.test(x.name)), 'um nó de agenda no 21');
  const js = w21.nodes.find(x => x.name === 'Montar o pedido').parameters.jsCode;
  const mk = o => ({ first: () => ({ json: o }), isExecuted: true });
  const $ = nome => ({ 'Ler o contexto': mk({ c: { papel: 'secretaria', briefing: {}, contato: {}, conversa: [], manual: 'm', contato_id: 2 } }),
    'Receber o pedido': mk({ modo: 'responder', mensagem_id: '1' }) })[nome];
  const r = new Function('$', '$input', js)($, mk({}))[0].json;
  assert.match(r.regras, /anote como recado, com a sugestão dela no assunto/);
  assert.match(r.regras, /nunca diga que está marcado/);
  assert.ok(!('marcar_inicio' in JSON.parse(r.esquema).properties), 'o esquema ainda pede a marcação');
});
caso('o 52 só cuida dos lembretes', () => {
  const w52 = ler('52 - Secretária - Lembrar o Jean');
  assert.ok(!/marcac/i.test(JSON.stringify(w52.nodes.filter(x => x.type !== 'n8n-nodes-base.stickyNote'))));
});
console.log(`Chamados e sem Google: ${n} casos certos.`);
