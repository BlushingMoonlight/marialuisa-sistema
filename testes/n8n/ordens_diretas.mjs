// Teste: as ordens diretas no 17 (DEC-406, DEC-407; travas 116, 117 e 119). Desligadas, tudo como antes; ligadas, o
// que hoje roda direto passa pela ml.guardar_ordem (o banco decide o grupo), o "desfaz" e o touch point pela IA viram
// ordem, mais de um item que cabe vira pergunta com até 3 opções, e o "pode" diz o desfazer e o limite. Roda na Action
// "Conferir n8n e SQL" e no computador: node testes/n8n/ordens_diretas.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const w17 = JSON.parse(fs.readFileSync('n8n/17 - Comandos - Ordens do Jean (WhatsApp).json', 'utf8'));
const no = nome => w17.nodes.find(x => x.name === nome).parameters;
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input, $env = {}) => new Function('$', '$input', '$env', js)($, $input, $env);
const catalogo = JSON.parse(fs.readFileSync('manuais/ordens.json', 'utf8'));
const LIGADAS = { catalogo, touch_points: [{ nome: 'geral.resumo_dia', o_que: 'o resumo do dia ao Jean', ligado: true }] };
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const entender = (comando, campos, ordens = null, outras) => rodar(no('Entender a ordem').jsCode,
  nome => ({ 'Ler a ordem': mk({ texto: 'ordem do ensaio' }), 'Ler as instruções': mk({ esperando: null, estado: {}, ordens }) })[nome],
  mk({ ok: true, r: { comando, campos: JSON.stringify(campos), resposta: '', ...(outras ? { outras } : {}) } }))[0].json;

caso('desligadas, o que roda direto continua rodando direto, e o desfazer não existe', () => {
  assert.deepEqual([entender('pausar_missao', { missao_id: 1 }).acao, entender('pausar_missao', { missao_id: 1 }).comando], ['rodar', '12']);
  assert.equal(entender('desfazer', {}).acao, 'responder');
  assert.equal(entender('mudar_touch_point', { acao: 'desligar', nome: 'geral.resumo_dia' }).acao, 'responder');
});
caso('ligadas, o que rodava direto vai à ml.guardar_ordem, com o item do catálogo', () => {
  for (const [c, k, item] of [['pausar_missao', { missao_id: 1 }, 'pausar_missao'], ['parar_tudo', { ligado: true }, 'parar_tudo'],
    ['pedir_parecer', { missao_id: 1 }, 'pedir_parecer'], ['mudar_avisos', { resumo: 'whatsapp' }, 'mudar_avisos']]) {
    const r = entender(c, k, LIGADAS);
    assert.equal(r.acao, 'pendente', c); assert.equal(r.comando, item, c);
  }
  // O que já pedia o "pode" continua igual.
  assert.equal(entender('parar_tudo', { ligado: false }, LIGADAS).comando, 'desligar_parar_tudo');
});
caso('ligadas, o "desfaz" e o touch point pela IA viram ordem; o nome fora do formato não', () => {
  const d = entender('desfazer', { qualquer: 1 }, LIGADAS);
  assert.equal(d.comando, 'desfazer'); assert.equal(d.campos, '{}');
  const t = entender('mudar_touch_point', { acao: 'Desligar', nome: 'geral.resumo_dia' }, LIGADAS);
  assert.equal(t.comando, 'mudar_touch_point'); assert.deepEqual(JSON.parse(t.campos), { acao: 'desligar', nome: 'geral.resumo_dia' });
  assert.equal(entender('mudar_touch_point', { acao: 'apagar', nome: 'geral.resumo_dia' }, LIGADAS).acao, 'responder');
  assert.equal(entender('mudar_touch_point', { acao: 'ligar', nome: 'resumo do dia' }, LIGADAS).acao, 'responder');
});
caso('mais de um item que cabe: pergunta com até 3 opções numeradas, e nada roda (trava 117)', () => {
  const r = entender('mudar_touch_point', { acao: 'desligar', nome: 'geral.resumo_dia' }, LIGADAS, ['mudar_avisos', 'pedir_parecer', 'lembrete']);
  assert.equal(r.acao, 'responder');
  assert.match(r.texto, /^Você quer: 1\) .+, 2\) .+, ou 3\) .+\?$/);
  assert.doesNotMatch(r.texto, /4\)/);
  // Só a mesma leitura, ou desligadas: segue sem pergunta.
  assert.equal(entender('pedir_parecer', { missao_id: 1 }, LIGADAS, ['pedir_parecer']).acao, 'pendente');
  assert.equal(entender('pedir_parecer', { missao_id: 1 }, null, ['mudar_avisos']).acao, 'rodar');
});
const pedir = (o, comando = o.comando, campos = o.campos || {}, ordens = LIGADAS) => rodar(no('Pedir o pode').jsCode,
  nome => ({ 'Ler as instruções': mk({ estado: { missoes: [{ id: 1, nome: 'a missão do ensaio' }] }, ordens }), 'Entender a ordem': mk({}) })[nome],
  mk({ o, comando, campos: JSON.stringify(campos) }))[0].json.texto;
caso('o "pode" do desfazer, do limite e o desfazer que não dá', () => {
  assert.equal(pedir({ ok: true, comando: 'retomar_missao', campos: { missao_id: 1 }, desfaz: 'pausar_missao' }, 'desfazer', {}), 'Para desfazer, retomo a missão do ensaio. Pode?');
  assert.match(pedir({ ok: true, comando: 'pausar_missao', campos: { missao_id: 1 }, limite: true }), /^Já fiz 20 ordens direto na última hora, então esta espera o seu ok\. Pauso a missão do ensaio\. Pode\?$/);
  assert.equal(pedir({ ok: false, motivo: 'desfazer_nada_a_desfazer' }, 'desfazer', {}), 'Não tem ordem minha das últimas 24 horas para desfazer.');
  assert.equal(pedir({ ok: true, comando: 'mudar_touch_point', campos: { acao: 'ligar', nome: 'geral.resumo_dia' } }), 'Ligo geral.resumo_dia (o resumo do dia ao Jean). Pode?');
});
caso('a ordem direta roda pelo mesmo caminho do "pode" e diz como desfazer', () => {
  const prep = o => rodar(no('Preparar a ordem confirmada').jsCode, () => null, mk({ o }))[0].json;
  assert.deepEqual(prep({ ok: true, direta: true, desfazivel: true, comando: 'pausar_missao', campos: { missao_id: 1 } }),
    { comando: '12', pedido: JSON.stringify({ missao_id: 1, acao: 'pausar' }), direta: true, desfazivel: true });
  assert.deepEqual(prep({ ok: true, comando: 'retomar_missao', campos: { missao_id: 1 } }), { comando: '12', pedido: JSON.stringify({ missao_id: 1, acao: 'retomar' }) });
  const c = w17.connections;
  assert.deepEqual(c['Guardar a ordem'].main, [[{ node: 'Saiu direto?', type: 'main', index: 0 }]]);
  assert.deepEqual(c['Saiu direto?'].main.map(x => x.map(y => y.node)), [['Preparar a ordem confirmada'], ['Pedir o pode']]);
  assert.match(no('Saiu direto?').conditions.conditions[0].leftValue, /\$json\.o && \$json\.o\.direta === true/);
  assert.match(no('Guardar a ordem').query, /ml\.guardar_ordem\(\$1, \$2::jsonb, \$3\)/);
  assert.match(no('Ler as instruções').query, /ml\.catalogo_das_ordens\(\) AS ordens/);
  assert.match(no('Marcar o ponto').query, /\$4 AS desfazivel/);
});
caso('ligadas, a IA recebe o catálogo e os touch points e devolve as outras leituras; desligadas, o pedido de sempre', () => {
  const montar = ordens => rodar(no('Montar o pedido').jsCode, nome => ({ 'Ler a ordem': mk({ texto: 'para de mandar o resumo do dia' }), 'Ler as instruções': mk({ esperando: null }) })[nome],
    mk({ manual: '', estado: {}, memoria: [], ordens }))[0].json;
  const on = montar(LIGADAS), off = montar(null);
  assert.ok(JSON.parse(on.esquema).required.includes('outras'));
  assert.ok(!JSON.parse(off.esquema).required.includes('outras'));
  assert.match(on.regras, /- desfazer: \{\}/); assert.match(on.regras, /geral\.resumo_dia \(ligado\)/); assert.match(on.regras, /- pausar_missao: /);
  assert.doesNotMatch(on.regras, /- trocar_numero: /, 'o que é só do Projeto não vai');
  assert.doesNotMatch(off.regras, /- desfazer: \{\}/);
});
console.log(`\nAs ordens diretas no 17: ${n} casos certos.`);
