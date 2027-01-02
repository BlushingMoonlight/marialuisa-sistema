// Teste: o conhecimento oficial nas conversas (DEC-258; travas 80, 81 e 82). Sem o conhecimento (o touch point
// desligado), o pedido do 21 fica como antes; com ele, o arquivo da marca vai depois do manual, no cache do 06; nos
// papéis 2 e 3, o manual é o do negócio e à IA vão só o primeiro nome, o tipo e o estado; a resposta passa pela
// conferência de saída, e o que ela segura não sai e vai ao Jean com o motivo. Dados inventados.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/conhecimento.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const liga = (w, de, saida = 0) => ((w.connections[de] || {}).main || [])[saida]?.map(c => c.node) || [];
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const nada = { isExecuted: false, first: () => ({ json: {} }) };
const rodar = (js, nos, entrada) => new Function('$', '$input', js)(n => nos[n] || nada, mk(entrada))[0].json;
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w21 = ler('21 - Conversas - Responder'), w06 = ler('06 - Sistema - Perguntar à IA');
const w24 = ler('24 - Conversas - Revisar a resposta'), w30 = ler('30 - Avisos - Avisar o Jean');

const conversa = [{ de: 'contato', quando: '04/12 10:00', em: new Date().toISOString(), tipo: 'texto', texto: 'quanto custa?' }];
const montar = (conhecimento, contato = { tipo: 'pessoa', nome: 'Ana Inventada da Silva', estado: 'respondeu', versao: 'a' }) =>
  rodar(no(w21, 'Montar o pedido').parameters.jsCode, {
    'Ler o contexto': mk({ c: { papel: 'prospeccao', negocio: 'rxsync', briefing: {}, contato, conversa, manual: 'MANUAL-DA-MISSAO', contato_id: 9 }, conhecimento }),
    'Receber o pedido': mk({ modo: 'responder', mensagem_id: '1' }) }, {});
const CON = { marca: 'rxsync', nome: 'RXSync', papel: 4, commit: 'abc1234', texto: '# Conhecimento\n## As respostas\nR$ 197 por mês', manual: null };

caso('o 21 lê o conhecimento da marca do contato, no mesmo nó do contexto', () => {
  assert.match(no(w21, 'Ler o contexto').parameters.query, /ml\.conhecimento_da_conversa\(NULLIF\(x\.c->>'contato_id', ''\)::bigint\) AS conhecimento/);
  assert.equal(no(w21, 'Perguntar à IA (06)').parameters.workflowInputs.value.conhecimento, '={{ $json.conhecimento }}');
});
caso('desligado, o pedido fica como antes: sem conhecimento, o manual da missão, o nome inteiro', () => {
  const r = montar(null);
  assert.equal(r.conhecimento, ''); assert.equal(r.manual, 'MANUAL-DA-MISSAO');
  assert.doesNotMatch(r.regras, /CONHECIMENTO OFICIAL/);
  assert.match(r.pedido, /Ana Inventada da Silva/);
});
caso('ligado no papel 4: o arquivo da marca, as regras do conhecimento e a conversa só da marca (trava 82)', () => {
  const r = montar(CON);
  assert.match(r.conhecimento, /^O conhecimento oficial da RXSync \(o arquivo padrão do negócio, versão abc1234\):\n# Conhecimento/);
  assert.equal(r.manual, 'MANUAL-DA-MISSAO');
  assert.match(r.regras, /O CONHECIMENTO OFICIAL DA RXSYNC/); assert.match(r.regras, /o preço só como está lá, o link só o de lá/);
  assert.match(r.regras, /Esta conversa é só da RXSync \(trava 82\)/); assert.match(r.regras, /parte "O jeito"/);
  // O conhecimento vai como instrução, nunca dentro do bloco de terceiro.
  assert.ok(!r.pedido.includes('R$ 197'), 'o conhecimento foi para o pedido');
});
caso('ligado nos papéis 2 e 3: o manual do negócio e, da pessoa, só o primeiro nome, o tipo e o estado (trava 81)', () => {
  const r = montar({ ...CON, papel: 2, manual: 'MANUAL-DO-NEGOCIO' });
  assert.equal(r.manual, 'MANUAL-DO-NEGOCIO');
  assert.match(r.pedido, /O primeiro nome da pessoa: Ana\n/); assert.ok(!r.pedido.includes('Silva'), 'o sobrenome foi à IA');
  assert.match(r.contexto, /O contato: \{"tipo":"pessoa","estado":"respondeu"\}/);
  // A empresa vai pelo nome dela.
  const e = montar({ ...CON, papel: 3, manual: 'M' }, { tipo: 'empresa', nome: 'Arquitetura Inventada', estado: 'respondeu' });
  assert.match(e.pedido, /O nome do contato: Arquitetura Inventada/);
  // Sem o manual do negócio publicado, fica o da missão.
  assert.equal(montar({ ...CON, papel: 2, manual: null }).manual, 'MANUAL-DA-MISSAO');
});
caso('o 06 põe o conhecimento depois do manual, no cache, e o outro modelo recebe o mesmo', () => {
  assert.ok(no(w06, 'Receber o pedido').parameters.workflowInputs.values.some(v => v.name === 'conhecimento'));
  const linha = { m: { modelo: 'claude-x', empresa: 'anthropic', reserva: 'claude-y' }, ia_reserva: false };
  const pedir = conhecimento => rodar(no(w06, 'Montar os pedidos').parameters.jsCode,
    { 'Receber o pedido': mk({ regras: 'R', manual: 'M', conhecimento, contexto: 'C', pedido: 'P', esquema: '{}' }) }, linha);
  let p = pedir('K');
  assert.deepEqual(p.claude.system.map(s => s.text), ['R', 'M', 'K', 'C']);
  assert.deepEqual(p.claude.system[2].cache_control, { type: 'ephemeral' });
  assert.deepEqual(p.outro.system.map(s => s.text), ['R', 'M', 'K', 'C']);
  p = pedir('');
  assert.deepEqual(p.claude.system.map(s => s.text), ['R', 'M', 'C']); assert.deepEqual(p.outro.system.map(s => s.text), ['R', 'M', 'C']);
});
caso('a reescrita da Revisora leva o mesmo conhecimento', () => {
  assert.equal(no(w24, 'Pedir a reescrita (06)').parameters.workflowInputs.value.conhecimento, '={{ $json.conhecimento }}');
  const r = rodar(no(w24, 'Montar a reescrita').parameters.jsCode, {
    'Receber a resposta': mk({ pedido_maria: JSON.stringify({ regras: 'R', manual: 'M', conhecimento: 'K', contexto: 'C', pedido: 'P' }), resposta: 'x', contato_id: '9' }),
    'Decidir': mk({ motivos: ['longa'] }) }, {});
  assert.equal(r.conhecimento, 'K');
});
caso('a conferência de saída (trava 80): depois da revisão, antes do aviso; o que ela segura não sai', () => {
  assert.deepEqual(liga(w21, 'Fechar a revisão'), ['Conferir a saída']);
  assert.match(no(w21, 'Conferir a saída').parameters.query, /SELECT ml\.conferir_resposta_na_saida\(NULLIF\(\$1::text, ''\)::bigint, \$2, \$3\) AS s;/);
  // O horário que a pessoa pediu vai junto, para o servidor conferir de novo na agenda (DEC-290).
  assert.match(no(w21, 'Conferir a saída').parameters.options.queryReplacement, /\$json\.r\.horario_pedido/);
  const x = { r: { resposta: 'custa R$ 150', estado: 'respondeu' }, revisora: { ok: true, avisar: false } };
  const segurar = s => rodar(no(w21, 'Segurar a saída').parameters.jsCode, { 'Fechar a revisão': mk(x) }, { s });
  assert.deepEqual(segurar({ ok: true }), x);
  const y = segurar({ ok: false, problemas: ['preco_fora_da_tabela', 'outra_marca', 'texto<script>'] });
  assert.equal(y.r.resposta, ''); assert.equal(y.r.estado, 'respondeu'); assert.equal(y.revisora.avisar, true);
  assert.equal(y.saida.problemas, 'preco_fora_da_tabela outra_marca');
  const av = no(w21, 'Avisar a retenção').parameters.workflowInputs.value;
  assert.match(av.evento, /saida_retida/); assert.match(av.detalhe, /\.problemas/);
});
caso('o 30: o aviso da resposta que não saiu diz o motivo, nunca o texto', () => {
  const montarAviso = (evento, detalhe) => rodar(no(w30, 'Montar o aviso').parameters.jsCode,
    { 'Receber o aviso': mk({ evento, missao_id: '5', detalhe }) }, { nome: 'a prospecção de clínicas' });
  const a = montarAviso('saida_retida', 'preco_fora_da_tabela outra_marca');
  assert.match(a.texto, /escrevi uma resposta com um preço fora da tabela e o nome de outra marca, e não mandei/);
  assert.match(montarAviso('saida_retida', '').texto, /algo fora do arquivo oficial/);
  // O nome e a data (DEC-290): o motivo certo, nunca "algo fora do arquivo".
  assert.match(montarAviso('saida_retida', 'nome_fora_do_dado data_fora_do_dado').texto, /um nome que não é o da pessoa e uma data ou hora que não veio da agenda nem da conversa, e não mandei/);
});
console.log(`O conhecimento nas conversas: ${n} casos certos.`);
