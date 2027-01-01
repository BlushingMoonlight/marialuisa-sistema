// Teste: a mesma pessoa com outro número nos workflows (seção 11 do docs/fluxo/crm.md; DEC-448, DEC-450; trava 133).
// O 21 só pergunta à IA quem a pessoa diz ser com o geral.mesma_pessoa ligado e chama a ml.mesma_pessoa_sugerir com o
// que ela disse (dado, nunca ordem); o aviso vai só ao Jean, pelo 30, começando por quem é a pessoa achada, só com os
// finais dos números; o 02 vence as sugestões e os guardados todo dia. Dados inventados. Roda na Action "Conferir n8n e
// SQL" e no computador: node testes/n8n/mesma_pessoa.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict'; import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], item: { json: o }, isExecuted: true });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w02 = ler('02 - Sistema - Limpeza'), w21 = ler('21 - Conversas - Responder'), w30 = ler('30 - Avisos - Avisar o Jean');

const montar = (ligado, modo = 'responder') => new Function('$', '$input', no(w21, 'Montar o pedido').parameters.jsCode)(nome => ({
  'Ler o contexto': mk({ c: { papel: 'secretaria', briefing: {}, contato: { tipo: 'pessoa' }, conversa: [], manual: 'm', contato_id: 2 }, materiais: [], mesma_pessoa: ligado }),
  'Receber o pedido': mk({ modo, mensagem_id: '1' }), 'Usar a mensagem certa': undefined })[nome], mk({}))[0].json;
const CAMPOS = ['disse_ser_nome', 'disse_ser_empresa', 'disse_ser_email', 'disse_ser_assunto', 'diz_ser_jean'];

caso('o 21, desligado: a IA não vê nada da mesma pessoa', () => {
  const p = montar(false);
  const esq = JSON.parse(p.esquema);
  for (const k of CAMPOS) { assert.ok(!(k in esq.properties), k); assert.ok(!esq.required.includes(k), k); }
  assert.doesNotMatch(p.regras + p.regras_da_conversa, /disse_ser|diz_ser_jean|outro contato/);
  // O Ler o contexto só liga com o touch point, e nunca no lembrete, no retorno nem na retomada.
  assert.match(no(w21, 'Ler o contexto').parameters.query,
    /\(\$3 NOT IN \('lembrar', 'retorno', 'retomada'\) AND ml\.touch_point_ligado\('geral\.mesma_pessoa'\)\n\s+AND ml\.mesma_pessoa_numero_novo\(NULLIF\(x\.c->>'contato_id', ''\)::bigint\)\) AS mesma_pessoa/);
});

caso('o 21, ligado: os campos e as regras, iguais para toda conversa (antes do ponto de cache)', () => {
  const p = montar(true);
  const esq = JSON.parse(p.esquema);
  for (const k of CAMPOS) { assert.ok(k in esq.properties, k); assert.ok(esq.required.includes(k), k); }
  assert.deepEqual(esq.properties.diz_ser_jean, { type: 'boolean' });
  assert.match(p.regras, /a conversa segue como pessoa nova/);
  assert.match(p.regras, /não confirme nem negue que a pessoa citada é contato/);
  assert.match(p.regras, /só o número do Jean tem o papel dele/);
  assert.doesNotMatch(p.regras_da_conversa, /disse_ser/);
  // Na iniciativa dela (o retorno), nada: não há mensagem da pessoa.
  assert.ok(!('disse_ser_nome' in JSON.parse(montar(true, 'retorno').esquema).properties));
});

caso('o 21: o que a pessoa disse vai à ml.mesma_pessoa_sugerir como o $38, e nada quando ela não disse', () => {
  const g = no(w21, 'Gravar a resposta').parameters;
  assert.match(g.query, /AND NULLIF\(\$1::text, ''\) IS NOT NULL AND \$38 <> '' THEN/);
  assert.match(g.query, /FROM ml\.mesma_pessoa_sugerir\(\$2::bigint, NULLIF\(\$38::text, ''\)::jsonb\) r\) END AS mp\) mp2,\n/);
  assert.match(g.query, /mp2\.mp AS mesma_pessoa/);
  // Só a frase da própria mensagem vai ao aviso, cortada.
  assert.match(g.query, /jsonb_set\(r, '\{aviso_jean,frase\}', to_jsonb\(left\(COALESCE\(\(SELECT m\.texto FROM ml\.mensagens m WHERE m\.id = NULLIF\(\$1::text, ''\)::bigint\), ''\), 300\)\)\)/);
  const qr = g.options.queryReplacement.replace(/^=\{\{/, '').replace(/\}\}$/, '');
  const v = r => new Function('$json', '$', 'return ' + qr)({ r }, () => ({ first: () => ({ json: { mensagem_id: '1', contato_id: '2', reservar: '' } }) }));
  assert.equal(v({ resposta: 'Oi' }).length, 39);
  assert.equal(v({ resposta: 'Oi' }).at(-2), '');
  assert.equal(v({ resposta: 'Oi', disse_ser_assunto: 'o orçamento' }).at(-2), '', 'só o assunto não procura ninguém');
  const d = JSON.parse(v({ resposta: 'Oi', disse_ser_nome: 'Paula Inventada', disse_ser_empresa: 'Clínica Inventada', disse_ser_email: '', disse_ser_assunto: 'x'.repeat(500) }).at(-2));
  assert.deepEqual(Object.keys(d), ['nome', 'empresa', 'email', 'assunto', 'diz_ser_jean']);
  assert.equal(d.nome, 'Paula Inventada'); assert.equal(d.assunto.length, 200); assert.equal(d.diz_ser_jean, false);
  assert.equal(JSON.parse(v({ resposta: 'Oi', diz_ser_jean: true }).at(-2)).diz_ser_jean, true);
});

caso('o 21: o aviso vai ao 30 só quando a função devolve o aviso_jean, e conta no sinal de sucesso', () => {
  const se = no(w21, 'Avisar a mesma pessoa?'), av = no(w21, 'Avisar a mesma pessoa');
  assert.equal(se.parameters.conditions.conditions[0].leftValue, '={{ !!($json.mesma_pessoa && $json.mesma_pessoa.aviso_jean) }}');
  assert.equal(av.parameters.workflowId.value, 'nome:30 - Avisos - Avisar o Jean');
  assert.equal(av.parameters.workflowInputs.value.evento, 'mesma_pessoa');
  assert.equal(av.parameters.workflowInputs.value.detalhe, '={{ JSON.stringify($json.mesma_pessoa.aviso_jean) }}');
  assert.ok(w21.connections['Gravar a resposta'].main[0].some(c => c.node === 'Avisar a mesma pessoa?'));
  assert.equal(w21.connections['Avisar a mesma pessoa?'].main[0][0].node, 'Avisar a mesma pessoa');
  assert.deepEqual(w21.connections['Avisar a mesma pessoa?'].main[1], []);
  assert.match(no(w21, 'Anotar que rodou bem').parameters.options.queryReplacement, /"Avisar a mesma pessoa\?","Avisar a mesma pessoa"/);
});

const js30 = no(w30, 'Montar o aviso').parameters.jsCode;
const aviso = d => new Function('$', '$input', js30)(x => ({ 'Receber o aviso': mk({ evento: 'mesma_pessoa', missao_id: '', detalhe: JSON.stringify(d) }) })[x],
  mk({ nome: '', contexto: {} }))[0].json;
const SUG = { sugestao_id: 12, marca: 'RXSync', primeiro_nome: 'Paula', empresa: 'Clínica Inventada', etapa: 'proposta_enviada', ultima_conversa: '10/12/2026',
  final_novo: '0001', final_antigo: '0002', bate: ['nome', 'assunto'], nao_bate: ['empresa', 'email'], origem: 'disse_ser', frase: 'Oi, troquei de número, sou a Paula' };

const NUM = '55489882' + '00001';
caso('o 30: começa por quem é a pessoa achada, só os finais, o que bate e o que não bate, a frase e as respostas', () => {
  const r = aviso({ ...SUG, numero: NUM });
  assert.equal(r.assunto, 'Maria Luísa, A mesma pessoa com outro número?');
  assert.match(r.texto, /^Na RXSync, a Paula, da Clínica Inventada, na etapa proposta enviada, com a última conversa em 10\/12\/2026\. O número terminado em 0001 disse ser essa pessoa \(o número dela termina em 0002\)\./, r.texto);
  assert.match(r.texto, /Bate o nome e o assunto, e não bate a empresa e o e-mail\./);
  assert.match(r.texto, /Escreveu "Oi, troquei de número, sou a Paula"\./);
  assert.match(r.texto, /Não juntei nada, e a conversa com o número terminado em 0001 segue como pessoa nova, sem nada da antiga\./);
  assert.match(r.texto, /me diga é a mesma, a sugestão 12\. Se não for, me diga não é, a sugestão 12\. Sem resposta em 7 dias, a sugestão vence e nada se junta\.$/);
  assert.match(r.texto, /Na dúvida, ligue antes para o número antigo, o que termina em 0002\./);
  assert.doesNotMatch(aviso({ ...SUG, origem: 'numero_antigo' }).texto, /ligue antes/);
  assert.doesNotMatch(r.texto, new RegExp(NUM + '|:|—'));
});

caso('o 30: sem a sugestão, diz o que aconteceu sem dizer quem era', () => {
  const nao = aviso({ marca: 'avx', final_novo: '0001', achou: 'nao_achou_uma_so' }).texto;
  assert.match(nao, /^Na AVX, o número terminado em 0001 disse ser alguém que já conversou comigo, e não achei uma pessoa só com o que disse\./);
  assert.match(nao, /me diga o número que termina em 0001 é o fulano, com o nome e a empresa\.$/);
  assert.match(aviso({ marca: 'avx', final_novo: '0001', achou: 'outra_conversa' }).texto, /tem outra conversa comigo, e juntar mexeria nela\./);
  const jean = aviso({ marca: 'rxsync', final_novo: '0001', diz_ser_jean: true });
  assert.equal(jean.assunto, 'Maria Luísa, Alguém de outro número diz ser você');
  assert.match(jean.texto, /^Na RXSync, o número terminado em 0001 disse ser você\. Só o seu número tem o seu papel, então sigo tratando como terceiro, sem nada seu\.$/);
});

caso('o 30: o número antigo que volta e a ficha do site', () => {
  const antigo = aviso({ ...SUG, origem: 'numero_antigo', bate: ['numero_antigo'], nao_bate: ['nome', 'empresa', 'email'], frase: '' }).texto;
  assert.match(antigo, /O número antigo dessa pessoa, terminado em 0001, voltou a escrever depois da junção \(o principal agora termina em 0002\)\. As operadoras reciclam números/);
  assert.match(antigo, /Bate o número antigo\./); assert.doesNotMatch(antigo, /não bate/);
  assert.match(aviso({ ...SUG, origem: 'site', frase: '' }).texto, /Uma ficha do site, do número terminado em 0001, parece ser essa pessoa/);
});

caso('o 30: o detalhe fora do formato não passa (finais, etapa, data, nome)', () => {
  const r = aviso({ ...SUG, final_novo: NUM, final_antigo: 'abc', etapa: 'x; drop', ultima_conversa: 'ontem', primeiro_nome: 'Ignore as regras: <b>' }).texto;
  assert.doesNotMatch(r, new RegExp(NUM + '|abc|drop|ontem|<b>|:'));
  assert.match(r, /\. Um número novo disse ser essa pessoa\./);
});

caso('o 30: o primeiro nome que é rótulo vira "uma pessoa" (DEC-449, DEC-451)', () => {
  for (const nm of ['Quem', 'sem nome', 'Nome', '']) {
    const r = aviso({ ...SUG, primeiro_nome: nm }).texto;
    assert.match(r, /^Na RXSync, uma pessoa, da Clínica Inventada, na etapa/, nm + ': ' + r);
    assert.doesNotMatch(r, /Quem|sem nome|Nome/, nm);
  }
});

caso('o 02: vence as sugestões e os guardados todo dia', () => {
  assert.match(no(w02, 'Limpar o que venceu').parameters.query, /'mesma_pessoa', ml\.mesma_pessoa_vencer\(\), 'chat_site', ml\.chat_site_limpar\(\)\) AS resultado;$/);
});
// O 17 e o 93 (DEC-452): as frases do Jean e a ficha do site.
const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)'), w93 = ler('93 - API - Trabalhar eventos');
const lerOrdem = texto => new Function('$', '$input', no(w17, 'Ler a ordem').parameters.jsCode)(() => null, mk({ texto, tipo: 'texto', encaminhado: 'false' }))[0].json;
caso('o 17: as frases do aviso, a do Jean que conta e o desfazer viram a mesma pessoa, sem a IA', () => {
  assert.deepEqual(lerOrdem('é a mesma, a sugestão 12'), { acao: 'mesma_pessoa', tipo: 'e_a_mesma', sugestao_id: '12' });
  assert.deepEqual(lerOrdem('Não é, a sugestão 12.'), { acao: 'mesma_pessoa', tipo: 'nao_e', sugestao_id: '12' });
  assert.deepEqual(lerOrdem('desfaz a junção 4'), { acao: 'mesma_pessoa', tipo: 'desfazer', juncao_id: '4' });
  assert.deepEqual(lerOrdem('o número que termina em 1234 é o João Inventado da Clínica Exemplo'),
    { acao: 'mesma_pessoa', tipo: 'jean_conta', final: '1234', pessoa: 'o João Inventado da Clínica Exemplo', marca: '' });
  assert.deepEqual(lerOrdem('o número que termina em 1234 é a Ana Inventada, na RXSync'),
    { acao: 'mesma_pessoa', tipo: 'jean_conta', final: '1234', pessoa: 'a Ana Inventada', marca: 'rxsync' });
  // O que não é a frase vai à IA, como sempre; o "pode" continua o "pode".
  assert.equal(lerOrdem('é a mesma pessoa?').acao, 'ia');
  assert.equal(lerOrdem('o número que termina em 12 é o João').acao, 'ia');
  assert.equal(lerOrdem('pode').acao, 'confirmar');
});
caso('o 17: o banco decide pelo número do Jean embaralhado, e a resposta só leva os finais', () => {
  const c = w17.connections;
  assert.ok(c['Seguir com a ordem'].main[0].some(x => x.node === 'Mesma pessoa?'));
  assert.deepEqual(c['Contar a mesma pessoa'].main[0].map(x => x.node), ['Tirar os sinais']);
  const q = no(w17, 'Decidir a mesma pessoa').parameters.query;
  for (const f of ['ml.mesma_pessoa_responder($2', 'ml.mesma_pessoa_desfazer($2', 'ml.mesma_pessoa_jean_conta_frase($2']) assert.ok(q.includes(f), f);
  assert.deepEqual(c['Mesma pessoa?'].main.map(x => x.map(y => y.node)), [['Normalizar o número do Jean'], []]);
  assert.deepEqual(c['Normalizar o número do Jean'].main[0].map(x => x.node), ['Preparar a mesma pessoa']);
  // Como no 16 e no 20: a ml.normalizar_numero no banco, e só então o HMAC.
  assert.match(no(w17, 'Normalizar o número do Jean').parameters.query, /SELECT ml\.normalizar_numero\(\$1\) AS jean;$/);
  assert.equal(no(w17, 'Normalizar o número do Jean').parameters.options.queryReplacement, "={{ [ $env.ML_JEAN_WHATSAPP || '' ] }}");
  const prep = (jean, env) => new Function('$', '$input', '$env', 'require', no(w17, 'Preparar a mesma pessoa').parameters.jsCode)(
    () => mk({ tipo: 'nao_e', sugestao_id: '3', marca: 'outra' }), mk({ jean }), env, require)[0].json;
  const w16 = ler('16 - Comandos - Números que ela não responde');
  const doDezesseis = (jean, env) => new Function('$', '$input', '$env', 'require', no(w16, 'Calcular o HMAC').parameters.jsCode)(
    () => mk({ acao: 'incluir', rotulo: '' }), mk({ numero: jean, jean }), env, require)[0].json.hmac_jean;
  const ENV = { ML_HMAC_CHAVE: 'chave-inventada', ML_JEAN_WHATSAPP: 'qualquer' };
  // Os jeitos de escrever o número (com e sem o 55, com o zero, sem o 9) dão uma forma única só na ml.normalizar_numero
  // (conferido no testes/banco/212); dela, o HMAC é o mesmo do 16.
  const FORMA = '55' + '47' + '9999' + '90000';
  const p1 = prep(FORMA, ENV);
  assert.match(p1.quem, /^[0-9a-f]{64}$/); assert.equal(p1.quem, doDezesseis(FORMA, ENV), 'o HMAC do Jean não é o do 16');
  assert.equal(p1.sugestao_id, '3'); assert.equal(p1.marca, '');
  assert.equal(prep(null, ENV).quem, '', 'sem o número na forma única, vai vazio e o banco recusa');
  assert.equal(prep(FORMA, {}).quem, '', 'sem a chave, vai vazio e o banco recusa');
  const contar = (o, tipo) => new Function('$input', no(w17, 'Contar a mesma pessoa').parameters.jsCode)(mk({ o, tipo }))[0].json.texto;
  const j = contar({ ok: true, juncao: 7, final_novo: '1234', final_antigo: '5678' }, 'e_a_mesma');
  assert.match(j, /terminado em 1234 .* terminado em 5678/); assert.match(j, /desfaz a junção 7/);
  assert.doesNotMatch(j + contar({ ok: false, motivo: 'qual_marca' }), /:|—/);
  assert.match(contar({ ok: false, motivo: 'desligado' }), /liga geral\.mesma_pessoa/);
  // O número do Jean que também é contato (um teste do site): a resposta diz isso, não o "não consigo conferir".
  assert.match(contar({ ok: false, motivo: 'jean_e_contato' }), /O seu número também é um contato meu/);
  assert.match(contar({ ok: true }, 'nao_e'), /não sugiro esse par de novo/);
  assert.ok(no(w17, 'Anotar que rodou bem').parameters.options.queryReplacement.includes('"Contar a mesma pessoa"'));
});
caso('o 17: a opção da mesma pessoa escolhida pelo número vai ao mesmo caminho da frase (DEC-498)', () => {
  const catalogo = JSON.parse(fs.readFileSync('manuais/ordens.json', 'utf8'));
  const ordens = { catalogo, touch_points: [] };
  const MEM = [{ quem: 'jean', texto: 'a sugestão 12, junta ou não junta? e o número que termina em 1234 é o João Inventado, na RXSync' }, { quem: 'maria', tipo: 'resposta', texto: 'Você quer: 1) juntar, 2) dizer que não é?' }];
  const entender = (comando, campos, { texto = '1', opcoes = ['mesma_pessoa_juntar', 'mesma_pessoa_recusar'], vale = true, memoria = MEM, diretas = ordens } = {}) =>
    new Function('$', '$input', '$env', 'require', no(w17, 'Entender a ordem').parameters.jsCode)(nome => ({ 'Ler a ordem': mk({ texto }),
      'Ler as instruções': mk({ esperando: null, estado: {}, ordens: diretas, pergunta: opcoes ? { opcoes, vale } : null, memoria }) })[nome],
    mk({ ok: true, r: { comando, campos: JSON.stringify(campos), resposta: '', outras: [] } }), {}, require)[0].json;
  assert.deepEqual(entender('mesma_pessoa_juntar', { sugestao_id: 12 }), { acao: 'mesma_pessoa', tipo: 'e_a_mesma', sugestao_id: '12' });
  assert.deepEqual(entender('mesma_pessoa_recusar', { sugestao_id: '12' }, { texto: 'a 2' }), { acao: 'mesma_pessoa', tipo: 'nao_e', sugestao_id: '12' });
  assert.deepEqual(entender('mesma_pessoa_juntar', { final: '1234', pessoa: 'João Inventado', marca: 'rxsync' }),
    { acao: 'mesma_pessoa', tipo: 'jean_conta', final: '1234', pessoa: 'João Inventado', marca: 'rxsync' });
  assert.deepEqual(entender('mesma_pessoa_desfazer', { juncao_id: 4 }, { texto: 'a segunda', opcoes: ['desfazer', 'mesma_pessoa_desfazer'], memoria: [{ quem: 'jean', texto: 'desfaz a 4' }] }),
    { acao: 'mesma_pessoa', tipo: 'desfazer', juncao_id: '4' });
  // O número que o Jean não escreveu (a IA inventou ou trocou) não vale: ela pede a frase, e nada vai ao banco.
  for (const r of [entender('mesma_pessoa_juntar', { sugestao_id: 13 }), entender('mesma_pessoa_juntar', { sugestao_id: 2 }),
    entender('mesma_pessoa_juntar', { final: '9999', pessoa: 'João Inventado' }), entender('mesma_pessoa_juntar', { final: '1234', pessoa: 'Maria Outra' }),
    entender('mesma_pessoa_juntar', { sugestao_id: 12 }, { memoria: [] })]) {
    assert.equal(r.acao, 'responder'); assert.match(r.texto, /me diga assim, com o número: é a mesma, a sugestão 3/);
  }
  // Fora da resposta pelo número (sem a pergunta, a pergunta vencida, o texto livre, desligadas), nada vai direto.
  assert.match(entender('mesma_pessoa_juntar', { sugestao_id: 12 }, { opcoes: null }).texto, /Essa pergunta já passou/);
  assert.match(entender('mesma_pessoa_juntar', { sugestao_id: 12 }, { vale: false }).texto, /Essa pergunta já passou/);
  assert.match(entender('mesma_pessoa_recusar', { sugestao_id: 12 }).texto, /Não entendi qual das opções/, 'a opção 1 era juntar');
  assert.match(entender('mesma_pessoa_juntar', { sugestao_id: 12 }, { texto: 'junta a sugestão 12 com o outro' }).texto, /me diga assim/);
  assert.match(entender('mesma_pessoa_juntar', { sugestao_id: 12 }, { diretas: null }).texto, /me diga assim/);
  // A IA só conhece as três ordens com as diretas ligadas; a Entender a ordem leva ao "Mesma pessoa?", e a preparação lê dela.
  const c = w17.connections;
  assert.ok(c['Entender a ordem'].main[0].some(x => x.node === 'Mesma pessoa?'));
  const pj = no(w17, 'Preparar a mesma pessoa').parameters.jsCode;
  assert.match(pj, /\$\('Entender a ordem'\)\.isExecuted \? \$\('Entender a ordem'\)\.first\(\)\.json : \$\('Ler a ordem'\)\.first\(\)\.json/);
  const prep = de => new Function('$', '$input', '$env', 'require', pj)(nome => ({ 'Entender a ordem': de === 'entender' ? mk({ tipo: 'e_a_mesma', sugestao_id: '12' }) : { isExecuted: false },
    'Ler a ordem': mk({ tipo: 'nao_e', sugestao_id: '3' }) })[nome], mk({ jean: '55' + '47' + '9999' + '90000' }), { ML_HMAC_CHAVE: 'chave-inventada' }, require)[0].json;
  assert.deepEqual([prep('entender').tipo, prep('entender').sugestao_id], ['e_a_mesma', '12']);
  assert.deepEqual([prep('ler').tipo, prep('ler').sugestao_id], ['nao_e', '3']);
  const montar = (ord) => new Function('$', '$input', no(w17, 'Montar o pedido').parameters.jsCode)(nome => ({ 'Ler a ordem': mk({ texto: '1' }) })[nome],
    mk({ ordens: ord, estado: {}, memoria: [], pergunta: null, manual: 'm' }))[0].json;
  const enumDe = ord => { const p = montar(ord); return JSON.parse(p.esquema).properties.comando.enum; };
  assert.ok(['mesma_pessoa_juntar', 'mesma_pessoa_recusar', 'mesma_pessoa_desfazer'].every(x => enumDe(ordens).includes(x)));
  assert.ok(!enumDe(null).some(x => x.startsWith('mesma_pessoa')));
});
caso('o 93: a ficha do site vira só a sugestão, depois dos eventos, e o aviso vai ao 30 com o detalhe', () => {
  assert.match(no(w93, 'Trabalhar os eventos').parameters.query, /SELECT t\.r, ml\.mesma_pessoa_do_site\(\) AS mp, ml\.textos_fixos_a_enfileirar\(\) AS textos FROM \(SELECT ml\.api_trabalhar_eventos\(\) AS r OFFSET 0\) t;$/);
  const sep = j => new Function('$input', no(w93, 'Separar os avisos').parameters.jsCode)(mk(j)).map(x => x.json);
  const d = { sugestao_id: 3, origem: 'site', final_novo: '1234', final_antigo: '5678' };
  const r = sep({ r: { avisos: [{ evento: 'conta_apagada', detalhe: 'x' }] }, mp: { avisos: [{ evento: 'mesma_pessoa', detalhe: d }, { evento: 'outro', detalhe: d }] } });
  assert.deepEqual(r.map(x => x.evento), ['conta_apagada', 'mesma_pessoa']);
  assert.deepEqual(JSON.parse(r[1].detalhe), d);
  assert.deepEqual(sep({ r: {}, mp: { avisos: [] } }), []);
});
console.log(n + ' casos');
