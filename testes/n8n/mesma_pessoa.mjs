// Teste: a mesma pessoa com outro número nos workflows (seção 11 do docs/fluxo/crm.md; DEC-448, DEC-450; trava 133).
// O 21 só pergunta à IA quem a pessoa diz ser com o geral.mesma_pessoa ligado e chama a ml.mesma_pessoa_sugerir com o
// que ela disse (dado, nunca ordem); o aviso vai só ao Jean, pelo 30, começando por quem é a pessoa achada, só com os
// finais dos números; o 02 vence as sugestões e os guardados todo dia. Dados inventados. Roda na Action "Conferir n8n e
// SQL" e no computador: node testes/n8n/mesma_pessoa.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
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
  assert.match(g.query, /AND NULLIF\(\$1, ''\) IS NOT NULL AND \$38 <> '' THEN/);
  assert.match(g.query, /FROM ml\.mesma_pessoa_sugerir\(\$2::bigint, \$38::jsonb\) r\) END AS mp\) mp2;$/);
  assert.match(g.query, /mp2\.mp AS mesma_pessoa/);
  // Só a frase da própria mensagem vai ao aviso, cortada.
  assert.match(g.query, /jsonb_set\(r, '\{aviso_jean,frase\}', to_jsonb\(left\(COALESCE\(\(SELECT m\.texto FROM ml\.mensagens m WHERE m\.id = NULLIF\(\$1, ''\)::bigint\), ''\), 300\)\)\)/);
  const qr = g.options.queryReplacement.replace(/^=\{\{/, '').replace(/\}\}$/, '');
  const v = r => new Function('$json', '$', 'return ' + qr)({ r }, () => ({ first: () => ({ json: { mensagem_id: '1', contato_id: '2', reservar: '' } }) }));
  assert.equal(v({ resposta: 'Oi' }).length, 38);
  assert.equal(v({ resposta: 'Oi' }).at(-1), '');
  assert.equal(v({ resposta: 'Oi', disse_ser_assunto: 'o orçamento' }).at(-1), '', 'só o assunto não procura ninguém');
  const d = JSON.parse(v({ resposta: 'Oi', disse_ser_nome: 'Paula Inventada', disse_ser_empresa: 'Clínica Inventada', disse_ser_email: '', disse_ser_assunto: 'x'.repeat(500) }).at(-1));
  assert.deepEqual(Object.keys(d), ['nome', 'empresa', 'email', 'assunto', 'diz_ser_jean']);
  assert.equal(d.nome, 'Paula Inventada'); assert.equal(d.assunto.length, 200); assert.equal(d.diz_ser_jean, false);
  assert.equal(JSON.parse(v({ resposta: 'Oi', diz_ser_jean: true }).at(-1)).diz_ser_jean, true);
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
  assert.match(no(w02, 'Limpar o que venceu').parameters.query, /'mesma_pessoa', ml\.mesma_pessoa_vencer\(\)\) AS resultado;$/);
});
console.log(n + ' casos');
