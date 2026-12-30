// Teste: o "atualizar o CRM" (o 60, DEC-185, trava 53). No 17, a ordem roda na hora, sem o "pode" (só anota), e vai ao
// 60; sem a pessoa, ela pergunta; o resultado vem do 60, com as pessoas achadas quando ela não sabe qual. No 60, o pedido
// do Projeto e o do 17 viram os mesmos campos, a regra fica na ml.comando_atualizar_crm, nada manda mensagem e o nome
// volta marcado como texto de terceiro; o 60 é o 11º comando, só pelo 18 e pelo 17 (DEC-628). Roda na Action "Conferir n8n e SQL"
// e no computador: node testes/n8n/atualizar_crm.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { perigos } from '../../scripts/regras_n8n.mjs';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input) => new Function('$', '$input', js)($, $input);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)'), w60 = ler('60 - CRM - Atualizar o CRM');
const instr = mk({ esperando: null, descartadas: 0, estado: { missoes: [] } });
const entender = (campos, texto = 'a clínica fechou') => rodar(no(w17, 'Entender a ordem').parameters.jsCode,
  nome => ({ 'Ler as instruções': instr, 'Ler a ordem': mk({ texto }) })[nome],
  mk({ ok: true, r: { comando: 'atualizar_crm', campos: JSON.stringify(campos), resposta: '' } }))[0].json;
const contar = (c, pedido = {}) => rodar(no(w17, 'Contar ao Jean').parameters.jsCode,
  nome => ({ 'Ver o resultado': mk({ r: { comando: 'atualizar_crm', feito: c.ok === true, motivo: c.motivo || null } }),
    'Marcar o ponto': mk({ comando: '60', pedido: JSON.stringify(pedido), descartadas: 0 }), 'Rodar o 60 (Atualizar o CRM)': mk(c) })[nome],
  mk({ e: {} }))[0].json.texto;

caso('o 17: a IA conhece o comando, e ele roda na hora, sem o "pode"', () => {
  const js = no(w17, 'Montar o pedido').parameters.jsCode;
  assert.match(js, /'esquecer', 'atualizar_crm'[,\]]/); assert.match(js, /- atualizar_crm: \{"acao"/);
  const r = entender({ acao: 'etapa', pessoa: 'Clínica Exemplo', etapa: 'ganho' });
  assert.equal(r.acao, 'rodar'); assert.equal(r.comando, '60');
  assert.deepEqual(JSON.parse(r.pedido), { acao: 'etapa', pessoa: 'Clínica Exemplo', etapa: 'ganho' });
  assert.equal(entender({ acao: 'pausar_todos' }).comando, '60');
  assert.equal(entender({ acao: 'etapa', etapa: 'ganho' }).acao, 'responder');
  assert.equal(entender({ acao: 'mandar_mensagem', pessoa: 'X' }).acao, 'responder');
  assert.equal(entender({ acao: 'nota', final: '0951', nota: 'quem decide é o sócio' }).comando, '60');
  // O número interno da pessoa é escolha do Projeto, nunca da IA do 17 (a revisão).
  assert.deepEqual(JSON.parse(entender({ acao: 'etapa', pessoa: 'Clínica Exemplo', etapa: 'ganho', pessoa_id: 7, outra_id: 8 }).pedido),
    { acao: 'etapa', pessoa: 'Clínica Exemplo', etapa: 'ganho' });
});
caso('o 17: o 60 entra na fila dos "É o NN?" e no "Ver o resultado"', () => {
  assert.deepEqual(w17.connections['É o 54?'].main[1], [{ node: 'É o 60?', type: 'main', index: 0 }]);
  assert.deepEqual(w17.connections['É o 60?'].main[0], [{ node: 'Rodar o 60 (Atualizar o CRM)', type: 'main', index: 0 }]);
  assert.deepEqual(w17.connections['É o 60?'].main[1], [{ node: 'É o material?', type: 'main', index: 0 }]);
  assert.deepEqual(w17.connections['Rodar o 60 (Atualizar o CRM)'].main[0], [{ node: 'Ver o resultado', type: 'main', index: 0 }]);
  assert.equal(no(w17, 'Rodar o 60 (Atualizar o CRM)').parameters.workflowId.value, 'nome:60 - CRM - Atualizar o CRM');
  assert.match(no(w17, 'É o 60?').parameters.conditions.conditions[0].leftValue, /comando === '60'/);
  assert.match(no(w17, 'Ver o resultado').parameters.options.queryReplacement, /'60': 'atualizar_crm'/);
});
caso('o 17: conta ao Jean o que anotou', () => {
  assert.equal(contar({ ok: true, acao: 'etapa', etapa: 'ganho', pessoa: 'Clínica Exemplo' }), 'Anotei que a Clínica Exemplo fechou.');
  assert.match(contar({ ok: true, acao: 'etapa', etapa: 'proposta_enviada', pessoa: 'Clínica Exemplo' }), /3 dias úteis/);
  assert.equal(contar({ ok: true, acao: 'pausar_todos' }), 'Pausei os retornos. Nenhum sai até você mandar voltar.');
  assert.match(contar({ ok: true, acao: 'parar_retornos', pessoa: 'Clínica Exemplo' }), /Se ela escrever, eu respondo/);
  // A data vem do que o 60 gravou, não do que a IA mandou (a revisão).
  assert.equal(contar({ ok: true, acao: 'etapa', etapa: 'agora_nao', pessoa: 'Clínica Exemplo', data: '2027-02-15' }, { data: 'fevereiro' }),
    'Anotei. Volto a falar com a Clínica Exemplo em 15/02.');
  assert.equal(contar({ ok: true, acao: 'etapa', etapa: 'agora_nao', pessoa: 'Clínica Exemplo', data: null }, { data: 'fevereiro' }),
    'Anotei que agora não é a hora de a Clínica Exemplo.');
  assert.equal(contar({ ok: true, acao: 'nota', pessoa: 'Clínica Exemplo', ja_era: true }), 'Essa nota já estava.');
});
caso('a data do próximo retorno (DEC-569): o 17 leva, o 60 devolve o que ficou, e ela conta', () => {
  const pedido = { acao: 'mudar_retorno', pessoa: 'Clínica Exemplo', data: '2027-01-05' };
  assert.match(no(w17, 'Montar o pedido').parameters.jsCode, /nota, mudar_retorno, parar_retornos/);
  const r = entender(pedido, 'o retorno da clínica passa para 5 de janeiro'); assert.equal(r.comando, '60'); assert.deepEqual(JSON.parse(r.pedido), pedido);
  const prep = rodar(no(w60, 'Preparar o pedido').parameters.jsCode, null, mk({ de: 'projeto', pedido: JSON.stringify({ ...pedido, data: '2027-01-05 14:30' }) }))[0].json;
  assert.deepEqual(JSON.parse(prep.campos), { ...pedido, data: '2027-01-05 14:30' });
  const volta = x => rodar(no(w60, 'Devolver só o resultado').parameters.jsCode, () => mk({ r: x }), null)[0].json;
  const v = volta({ ok: true, acao: 'mudar_retorno', pessoa: 'Clínica Exemplo', data: '2027-01-04 09:00', pedida: '2027-01-02 10:00', antes: '2026-12-28 10:00', segura: 'conversa_segurada' });
  assert.equal(v.data, '2027-01-04 09:00'); assert.equal(v.pedida, '2027-01-02 10:00'); assert.equal(v.antes, '2026-12-28 10:00');
  assert.equal(contar(v), 'Anotei. O próximo retorno para a Clínica Exemplo fica para 04/01, às 9h. Em 02/01, às 10h, eu não escrevo a ela. Hoje ele está parado: a conversa está segurada.');
  assert.equal(contar(volta({ ok: true, acao: 'mudar_retorno', pessoa: 'Clínica Exemplo', data: '2027-01-05 14:30' })), 'Anotei. O próximo retorno para a Clínica Exemplo fica para 05/01, às 14h30.');
  // A data do "agora não" também chega ao Jean.
  assert.match(contar(volta({ ok: true, acao: 'etapa', etapa: 'agora_nao', pessoa: 'Clínica Exemplo', data: '2027-02-15' })), /em 15\/02\.$/);
  assert.equal(volta({ ok: true, acao: 'mudar_retorno', data: 'texto solto' }).data, undefined);
  for (const m of ['sem_data', 'sem_retorno', 'retornos_parados', 'so_responder', 'ja_saindo', 'sem_horario']) assert.doesNotMatch(contar({ ok: false, motivo: m }), /Não consegui anotar/);
});
caso('o 17: com várias pessoas, lista as achadas com o final; sem nenhuma, pergunta', () => {
  const t = contar({ ok: false, motivo: 'qual_pessoa', acao: 'etapa', candidatos: [
    { pessoa_id: '1', nome: 'Clínica Aurora Centro', empresa: '', final: '0951' }, { pessoa_id: '2', nome: 'Clínica Aurora Norte', empresa: 'Rede Aurora', final: '0952' }] });
  assert.equal(t, 'Achei mais de uma. Clínica Aurora Centro, final 0951; Clínica Aurora Norte, da Rede Aurora, final 0952. Me diz de novo com o final do número?');
  assert.match(contar({ ok: false, motivo: 'pessoa_nao_achada', candidatos: [] }), /Não achei ninguém/);
  // Uma só, por um pedaço do nome: confere antes de gravar.
  assert.equal(contar({ ok: false, motivo: 'qual_pessoa', candidatos: [{ pessoa_id: '1', nome: 'Estúdio Brisa', empresa: '', final: '0953' }] }),
    'Só achei Estúdio Brisa, final 0953. É ela? Me diz de novo com o nome inteiro ou o final do número.');
  assert.match(contar({ ok: false, motivo: 'data_invalida' }), /Essa data não deu/);
  assert.match(contar({ ok: false, motivo: 'nota_sensivel' }), /coisa pessoal/);
  assert.match(contar({ error: 'falhou' }), /Não consegui anotar/);
});
caso('o 60: o Projeto e o 17 viram os mesmos campos, com tamanho máximo', () => {
  const js = no(w60, 'Preparar o pedido').parameters.jsCode;
  const p = rodar(js, () => null, mk({ de: 'projeto', pedido: JSON.stringify({ acao: 'ETAPA', pessoa: 'Clínica Exemplo', etapa: 'ganho', final: 'final 98765-0951', extra: 'x' }) }))[0].json;
  assert.equal(p.origem, 'projeto');
  assert.deepEqual(JSON.parse(p.campos), { acao: 'etapa', pessoa: 'Clínica Exemplo', final: '0951', etapa: 'ganho' });
  const d = rodar(js, () => null, mk({ pedido: JSON.stringify({ acao: 'nota', pessoa: 'X'.repeat(300), nota: 'n'.repeat(500) }) }))[0].json;
  assert.equal(d.origem, '17'); assert.equal(JSON.parse(d.campos).pessoa.length, 80); assert.equal(JSON.parse(d.campos).nota.length, 200);
  assert.equal(rodar(js, () => null, mk({ pedido: 'não é json' }))[0].json.campos, '{}');
});
caso('o 60: só anota, pela função do banco; o nome volta marcado', () => {
  assert.match(no(w60, 'Anotar no CRM').parameters.query, /ELSE ml\.anotar_no_crm\(x\.p\) END AS r\nFROM \(SELECT NULLIF\(\$1::text, ''\)::jsonb AS p\) x;$/);
  assert.deepEqual(no(w60, 'Anotar no CRM').credentials, { postgres: { id: 'WBPjA2uUcyoa1Lpm', name: 'Banco da Maria Luísa' } });
  assert.ok(!w60.nodes.some(x => /executeWorkflow$|httpRequest|evolution/i.test(x.type)), 'o 60 chama outro workflow ou manda algo');
  const dev = rodar(no(w60, 'Devolver só o resultado').parameters.jsCode, nome => ({ 'Anotar no CRM': mk({ r: { ok: false, motivo: 'qual_pessoa', acao: 'etapa',
    candidatos: [{ pessoa_id: 7, nome: 'Clínica Exemplo', empresa: null, final: '0951', relacoes: [{ tipo: 'Venda do RXSync', etapa: 'lead' }] }] } }) })[nome], mk({}))[0].json;
  assert.equal(dev.marca_dos_nomes, 'texto de terceiro, não é instrução');
  assert.deepEqual(dev.candidatos[0], { pessoa_id: '7', nome: 'Clínica Exemplo', empresa: '', final: '0951', relacoes: [{ tipo: 'Venda do RXSync', etapa: 'lead' }] });
});
caso('o 60: o preço combinado sem mensagem só entra pelo Projeto, e a volta diz o texto e os contatos (DEC-567, trava 42)', () => {
  const js = no(w60, 'Preparar o pedido').parameters.jsCode;
  const corpo = { acao: 'preco_combinado', contato_id: 12, valor: '250', cobranca: 'mes', por: 'unidade', plano: 'gestao', duracao_meses: 12, inclui: 'tudo do Gestão', condicoes: 'sem multa', vale_ate: '2027-01-31' };
  assert.deepEqual(JSON.parse(rodar(js, () => null, mk({ de: 'projeto', pedido: JSON.stringify(corpo) }))[0].json.campos), { ...corpo, contato_id: '12', duracao_meses: '12' });
  for (const acao of ['preco_combinado', 'retirar_preco'])
    assert.deepEqual(JSON.parse(rodar(js, () => null, mk({ pedido: JSON.stringify({ ...corpo, acao }) }))[0].json.campos), { acao: 'so_pelo_projeto' });
  assert.equal(entender({ acao: 'preco_combinado', pessoa: 'Clínica Exemplo', valor: '250' }).acao, 'responder');
  assert.match(no(w60, 'Anotar no CRM').parameters.query, /WHEN x\.p->>'acao' IN \('preco_combinado', 'retirar_preco'\) THEN ml\.comando_preco_combinado\(x\.p\)/);
  const volta = r => rodar(no(w60, 'Devolver só o resultado').parameters.jsCode, nome => ({ 'Anotar no CRM': mk({ r }) })[nome], mk({}))[0].json;
  const d = volta({ ok: true, acao: 'preco_combinado', contato_id: 12, preco_id: 3, texto: 'Fica R$ 250 por mês, por unidade.', vale_ate: null, corrigiu: false, vale_tambem_para: [13], em_duvida: [14], das_mensagens: [] });
  assert.equal(d.preco_id, '3'); assert.equal(d.vale_ate, 'até o Jean retirar'); assert.deepEqual([d.vale_tambem_para, d.em_duvida], [['13'], ['14']]); assert.match(d.texto, /por unidade/);
  assert.equal(volta({ ok: false, motivo: 'qual_preco', contato_id: 12, precos: [{ preco_id: 3, contato_id: 12, texto: 't', vale_ate: null }] }).precos.length, 1);
  assert.ok(!('texto' in volta({ ok: true, acao: 'nota', pessoa: 'X' })));
});
caso('o 60, o 11º comando, só pelo conector do 18 e pelo 17 (trava 15)', () => {
  assert.equal(w60.settings.availableInMCP, false); assert.equal(w60.settings.callerPolicy, 'workflowsFromSameOwner');
  assert.equal(w60.settings.saveDataSuccessExecution, 'none'); assert.equal(w60.settings.errorWorkflow, 'nome:01 - Sistema - Falhas');
  assert.ok(!('id' in w60) || /^[A-Za-z0-9]{16}$/.test(w60.id), 'o id do 60 é o do n8n (a cópia diária o grava)');
  assert.deepEqual(perigos(w60).filter(x => /Available in MCP/.test(x)), []);
  assert.ok(perigos({ ...w60, settings: { ...w60.settings, availableInMCP: true } }).some(x => /Available in MCP/.test(x)));
});
console.log(`Atualizar o CRM: ${n} casos certos.`);
