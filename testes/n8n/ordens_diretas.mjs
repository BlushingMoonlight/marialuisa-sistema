// Teste: as ordens diretas no 17 (DEC-406, DEC-407; travas 116, 117 e 119). Desligadas, tudo como antes; ligadas, o
// que hoje roda direto passa pela ml.guardar_ordem (o banco decide o grupo), o "desfaz" e o touch point pela IA viram
// ordem, mais de um item que cabe vira pergunta com até 3 opções, e o "pode" diz o desfazer e o limite. Roda na Action
// "Conferir n8n e SQL" e no computador: node testes/n8n/ordens_diretas.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const w17 = JSON.parse(fs.readFileSync('n8n/17 - Comandos - Ordens do Jean (WhatsApp).json', 'utf8'));
const no = nome => w17.nodes.find(x => x.name === nome).parameters;
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input, $env = {}) => new Function('$', '$input', '$env', 'require', js)($, $input, $env, require);
const catalogo = JSON.parse(fs.readFileSync('manuais/ordens.json', 'utf8'));
const LIGADAS = { catalogo, touch_points: [{ nome: 'geral.resumo_dia', o_que: 'o resumo do dia ao Jean', ligado: true }] };
// Um número inventado, montado em pedaços (nenhum telefone de verdade no repositório).
const NUM = '47' + '9999' + '90000', FORMATADO = '(47) 9' + '9999-' + '0000', ESCRITO = '47 9' + '9999-' + '0000';
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const entender = (comando, campos, ordens = null, outras, texto = 'ordem do ensaio', env = {}, pergunta = null) => rodar(no('Entender a ordem').jsCode,
  nome => ({ 'Ler a ordem': mk({ texto }), 'Ler as instruções': mk({ esperando: null, estado: {}, ordens, pergunta }) })[nome],
  mk({ ok: true, r: { comando, campos: JSON.stringify(campos), resposta: '', ...(outras ? { outras } : {}) } }), env)[0].json;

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
  assert.deepEqual(prep({ ok: true, direta: true, desfazivel: true, id: 7, comando: 'pausar_missao', campos: { missao_id: 1 } }),
    { comando: '12', pedido: JSON.stringify({ missao_id: 1, acao: 'pausar' }), direta: true, desfazivel: true, ordem_id: '7' });
  assert.deepEqual(prep({ ok: true, comando: 'retomar_missao', campos: { missao_id: 1 } }), { comando: '12', pedido: JSON.stringify({ missao_id: 1, acao: 'retomar' }) });
  const c = w17.connections;
  assert.deepEqual(c['Guardar a ordem'].main, [[{ node: 'Saiu direto?', type: 'main', index: 0 }]]);
  assert.deepEqual(c['Saiu direto?'].main.map(x => x.map(y => y.node)), [['Preparar a ordem confirmada'], ['Pedir o pode']]);
  assert.match(no('Saiu direto?').conditions.conditions[0].leftValue, /\$json\.o && \$json\.o\.direta === true/);
  assert.match(no('Guardar a ordem').query, /ml\.guardar_ordem\(\$1, NULLIF\(\$2::text, ''\)::jsonb, \$3\)/);
  assert.match(no('Ler as instruções').query, /ml\.catalogo_das_ordens\(\) AS ordens/);
  assert.match(no('Marcar o ponto').query, /\$4 AS desfazivel, \$5 AS ordem_id/);
  assert.match(no('Ver o resultado').query, /ml\.anotar_ordem_direta\(\$3, CASE WHEN \$4 = 'true' THEN '\{"feito": false\}'::jsonb ELSE s\.r END\)/);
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
  // O mudar_touch_point e o desfazer só existem para a IA com o geral.ordens_diretas ligado.
  const enumOn = JSON.parse(on.esquema).properties.comando.enum, enumOff = JSON.parse(off.esquema).properties.comando.enum;
  assert.ok(enumOn.includes('mudar_touch_point') && enumOn.includes('desfazer'));
  assert.ok(!enumOff.includes('mudar_touch_point') && !enumOff.includes('desfazer'));
  assert.ok(JSON.parse(on.esquema).properties.outras.items.enum.includes('retomar_missao'));
});
caso('a pergunta de dúvida pelo item, com a acao: retomar não aparece como pausar, tirar não como pôr', () => {
  const r1 = entender('pausar_missao', { missao_id: 1, acao: 'retomar' }, LIGADAS, ['pausar_missao']).texto;
  assert.match(r1, /1\) retomar uma missão pausada, ou 2\) pausar uma missão\?/);
  const r2 = entender('nao_responder', { acao: 'tirar', numero: NUM }, LIGADAS, ['nao_responder_incluir']).texto;
  assert.match(r2, /1\) tirar um número .+, ou 2\) pôr um número/);
  const r3 = entender('mudar_touch_point', { acao: 'desligar', nome: 'geral.resumo_dia' }, LIGADAS, ['parar_tudo']).texto;
  assert.match(r3, /1\) desligar uma função/);
  // O "desfazer" na dúvida também vira opção.
  assert.match(entender('desfazer', {}, LIGADAS, ['pausar_missao']).texto, /1\) desfazer a última coisa que eu fiz, ou 2\) pausar uma missão\?/);
});
caso('ligadas, o pausar com acao retomar e encerrar vai ao "pode" de cada um', () => {
  assert.equal(entender('pausar_missao', { missao_id: 1, acao: 'retomar' }, LIGADAS).comando, 'retomar_missao');
  assert.equal(entender('pausar_missao', { missao_id: 1, acao: 'encerrar' }, LIGADAS).comando, 'encerrar_missao');
  assert.equal(entender('pausar_missao', { missao_id: 1, acao: 'pausar' }, LIGADAS).comando, 'pausar_missao');
});
caso('ligadas, o número da lista vai com o HMAC e o final (o mesmo do 16); sem a chave, não vai', () => {
  const env = { ML_HMAC_CHAVE: 'chave-inventada' };
  const inc = entender('nao_responder', { acao: 'incluir', numero: FORMATADO }, LIGADAS, undefined, 'não responde o ' + ESCRITO, env);
  const ci = JSON.parse(inc.campos);
  assert.equal(inc.comando, 'nao_responder'); assert.equal(ci.final, '0000'); assert.match(ci.numero_hmac, /^[0-9a-f]{64}$/);
  const tir = JSON.parse(entender('nao_responder', { acao: 'tirar', numero: NUM }, LIGADAS, undefined, 'tira o ' + ESCRITO, env).campos);
  assert.equal(tir.numero_hmac, ci.numero_hmac);
  // O 16 calcula o mesmo HMAC do número normalizado (com o 55).
  const w16 = JSON.parse(fs.readFileSync('n8n/16 - Comandos - Números que ela não responde.json', 'utf8'));
  const no16 = nome => w16.nodes.find(x => x.name === nome).parameters.jsCode;
  const calc = (pedido, numero) => {
    const p = rodar(no16('Preparar o pedido'), () => null, mk({ pedido: JSON.stringify(pedido) }))[0].json;
    return rodar(no16('Calcular o HMAC'), nome => ({ 'Preparar o pedido': mk(p) })[nome], mk({ numero, jean: '55' + '4798888' + '7777' }), env)[0].json;
  };
  assert.equal(calc({ acao: 'incluir', numero: NUM }, '55' + NUM).hmac, ci.numero_hmac);
  // O "desfaz" do incluir vem só com o HMAC e o final, e vale só para tirar.
  assert.deepEqual([calc({ acao: 'tirar', numero_hmac: ci.numero_hmac, final: '0000' }, null).hmac, calc({ acao: 'tirar', numero_hmac: ci.numero_hmac, final: '0000' }, null).final], [ci.numero_hmac, '0000']);
  assert.equal(calc({ acao: 'incluir', numero_hmac: ci.numero_hmac, final: '0000' }, null).hmac, '');
  // Sem a chave, ela não põe na lista por aqui; desligadas, o número segue sem HMAC (como antes).
  assert.equal(entender('nao_responder', { acao: 'incluir', numero: NUM }, LIGADAS, undefined, 'não responde o ' + ESCRITO).acao, 'responder');
  assert.equal(JSON.parse(entender('nao_responder', { acao: 'incluir', numero: NUM }, null, undefined, 'não responde o ' + ESCRITO).campos).numero_hmac, undefined);
});
caso('o "já está assim" e a ordem sem efeito: ela diz, e o "desfaz" só aparece quando mudou algo', () => {
  assert.equal(pedir({ ok: false, motivo: 'ja_esta', item: 'pausar_missao' }), 'Essa missão já está pausada.');
  assert.equal(pedir({ ok: false, motivo: 'ja_esta', item: 'nao_responder_incluir' }), 'Esse número já está na lista dos que eu não respondo.');
  assert.equal(pedir({ ok: false, motivo: 'desfazer_sem_efeito' }, 'desfazer', {}), 'Essa não mudou nada, então não tem o que desfazer.');
  assert.match(pedir({ ok: true, comando: 'nao_responder', campos: { acao: 'tirar', numero_hmac: 'a'.repeat(64), final: '0000' }, desfaz: 'nao_responder_incluir' }, 'desfazer', {}),
    /^Para desfazer, tiro o número que termina em 0000 da lista dos que eu não respondo\. Pode\?$/);
  const contar = desfazivel => rodar(no('Contar ao Jean').jsCode, nome => ({ 'Ver o resultado': mk({ r: { feito: true, comando: 'pausar_missao' }, desfazivel }),
    'Marcar o ponto': mk({ comando: '12', pedido: '{"acao":"pausar"}', desfazivel: 'true' }) })[nome], mk({ e: {} }))[0].json.texto;
  assert.equal(contar(true), 'Pausei a missão. Se quiser desfazer, é só falar.');
  assert.equal(contar(false), 'Pausei a missão.');
});
caso('a resposta à pergunta com opções vale uma vez e por 15 minutos (trava 117, DEC-415)', () => {
  // A pergunta guarda só os itens das opções.
  const q = entender('mudar_touch_point', { acao: 'desligar', nome: 'geral.resumo_dia' }, LIGADAS, ['mudar_avisos']);
  assert.deepEqual(q.pergunta_opcoes, ['desligar_touch_point', 'mudar_avisos']);
  const ops = { opcoes: ['desligar_touch_point', 'mudar_avisos'], vale: true };
  // O número da opção, com a pergunta em vigor e a IA lendo o mesmo item: segue.
  assert.equal(entender('mudar_avisos', { resumo: 'whatsapp' }, LIGADAS, [], '2', {}, ops).acao, 'pendente');
  assert.equal(entender('mudar_touch_point', { acao: 'desligar', nome: 'geral.resumo_dia' }, LIGADAS, [], 'a 1', {}, ops).acao, 'pendente');
  // Os ordinais também (S4 do PR #244): "a segunda", "2ª", "o primeiro", "Terceira".
  for (const t of ['a segunda', '2ª', 'segundo', 'a 2ª.', 'opção 2º']) assert.equal(entender('mudar_avisos', { resumo: 'whatsapp' }, LIGADAS, [], t, {}, ops).acao, 'pendente', t);
  assert.equal(entender('mudar_touch_point', { acao: 'desligar', nome: 'geral.resumo_dia' }, LIGADAS, [], 'A primeira', {}, ops).acao, 'pendente');
  assert.match(entender('mudar_avisos', { resumo: 'whatsapp' }, LIGADAS, [], 'a primeira', {}, ops).texto, /^Não entendi qual das opções/);
  assert.match(entender('mudar_avisos', { resumo: 'whatsapp' }, LIGADAS, [], 'a segunda', {}, null).texto, /^Essa pergunta já passou/);
  assert.match(entender('mudar_avisos', { resumo: 'whatsapp' }, LIGADAS, [], 'terceira', {}, ops).texto, /^Não entendi qual das opções/);
  // A frase que só começa com o ordinal não é a resposta sozinha.
  assert.equal(entender('mudar_avisos', { resumo: 'whatsapp' }, LIGADAS, [], 'a segunda vez que peço: manda o resumo pelo whatsapp', {}, null).acao, 'pendente');
  // O número que não bate com o item que a IA leu: nada roda.
  assert.match(entender('pedir_parecer', { missao_id: 1 }, LIGADAS, [], '2', {}, ops).texto, /^Não entendi qual das opções/);
  // Passou de 15 minutos, ou não havia pergunta: o número sozinho não escolhe nada.
  assert.match(entender('mudar_avisos', { resumo: 'whatsapp' }, LIGADAS, [], '2', {}, { ...ops, vale: false }).texto, /^Essa pergunta já passou/);
  assert.match(entender('mudar_avisos', { resumo: 'whatsapp' }, LIGADAS, [], 'opção 2', {}, null).texto, /^Essa pergunta já passou/);
  // A frase inteira não depende da pergunta; desligadas, nada muda.
  assert.equal(entender('mudar_avisos', { resumo: 'whatsapp' }, LIGADAS, [], 'manda o resumo pelo whatsapp', {}, null).acao, 'pendente');
  assert.equal(entender('pausar_missao', { missao_id: 1 }, null, undefined, '2', {}, null).acao, 'rodar');
  // O Montar o pedido diz à IA a pergunta em vigor, ou que ela passou, só com os itens.
  const montar = pergunta => rodar(no('Montar o pedido').jsCode, nome => ({ 'Ler a ordem': mk({ texto: '2' }), 'Ler as instruções': mk({ esperando: null }) })[nome],
    mk({ manual: '', estado: {}, memoria: [], ordens: LIGADAS, pergunta }))[0].json.contexto;
  assert.match(montar(ops), /numeradas: 1\) desligar_touch_point, 2\) mudar_avisos\./);
  assert.match(montar({ ...ops, vale: false }), /passou de 15 minutos/);
  assert.doesNotMatch(montar(null), /numeradas|15 minutos/);
  // O banco guarda e toma a pergunta.
  assert.match(no('Ler as instruções').query, /ml\.tomar_pergunta_de_ordem\(\) AS pergunta/);
  assert.match(no('Anotar a mensagem ao Jean').query, /ml\.guardar_pergunta_de_ordem\(NULLIF\(\$6::text, ''\)::jsonb\)/);
  assert.match(no('Anotar a mensagem ao Jean').options.queryReplacement, /pergunta_opcoes/);
});
caso('S4: a missão sem envio só com o aprovar_antes true, como no banco', () => {
  const bf = v => ({ briefing: { papel: 'recados', aprovar_antes: v } });
  assert.match(entender('criar_missao', bf(true), LIGADAS, ['pedir_parecer']).texto, /^Você quer: 1\) /);
  assert.deepEqual(entender('criar_missao', bf(true), LIGADAS, ['pedir_parecer']).pergunta_opcoes[0], 'criar_missao_sem_envio');
  assert.deepEqual(entender('criar_missao', bf('true'), LIGADAS, ['pedir_parecer']).pergunta_opcoes[0], 'criar_missao_sem_envio');
  assert.notEqual((entender('criar_missao', bf('sim'), LIGADAS, ['pedir_parecer']).pergunta_opcoes || [])[0], 'criar_missao_sem_envio');
});
caso('S1: o touch point que não mudou e o workflow que deu erro deixam a ordem sem efeito', () => {
  assert.match(no('Mudar o touch point').query, /CASE WHEN \$2 <> '' AND NOT COALESCE\(\(s\.t->>'ok'\)::boolean, false\) THEN ml\.anotar_ordem_direta\(\$2, '\{"feito": false\}'::jsonb\)/);
  assert.match(no('Mudar o touch point').options.queryReplacement, /Marcar o ponto'\)\.isExecuted/);
  assert.match(no('Ver o resultado').options.queryReplacement, /String\(!!\$json\.error\) \] \}\}$/);
  assert.equal(pedir({ ok: false, motivo: 'sem_numero_hmac', item: 'nao_responder_incluir' }, 'nao_responder', { acao: 'incluir' }), 'Agora não consigo pôr esse número na lista por aqui. Faz pelo Projeto?');
});
console.log(`\nAs ordens diretas no 17: ${n} casos certos.`);
