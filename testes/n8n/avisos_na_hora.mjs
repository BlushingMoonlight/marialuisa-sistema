// Teste: o que vai na hora ao WhatsApp do Jean e o que espera o resumo do dia (DEC-522, trava 155). O 30 pergunta ao banco
// (ml.guardar_para_o_resumo) antes de mandar, e o guardado não sai por canal nenhum; o resumo do dia mostra o que ficou
// guardado, agrupado, com o total, sem virar um textão e sem sumir com nada. Todo aviso do 30 está na tabela do fluxo.
// Dados inventados. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/avisos_na_hora.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const w30 = JSON.parse(fs.readFileSync('n8n/30 - Avisos - Avisar o Jean.json', 'utf8'));
const no = nome => { const x = w30.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const js = no('Montar o aviso').parameters.jsCode;
const resumo = d => new Function('$', '$input', js)(() => mk({ evento: 'resumo_dia', missao_id: '', detalhe: JSON.stringify(d) }), mk({ nome: '' }))[0].json.texto;
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

caso('o 30: o que o banco guardou não sai por canal nenhum; sem a resposta do banco, sai', () => {
  const q = no('Ver o canal').parameters;
  assert.match(q.query, /ml\.guardar_para_o_resumo\(\$1, NULLIF\(\$2::text, ''\)::bigint, \$3\) AS guardado/);
  assert.match(q.options.queryReplacement, /slice\(0, 8000\)/, 'o detalhe cortado vira um JSON que não se lê');
  const cond = no('Vai agora?').parameters.conditions.conditions[0].leftValue.replace(/^=\{\{/, '').replace(/\}\}$/, '');
  const vai = j => new Function('$json', 'return (' + cond + ')')(j);
  assert.equal(vai({ agora: true, canal: 'whatsapp', guardado: true }), false);
  assert.equal(vai({ agora: true, canal: 'email', guardado: true }), false);
  assert.equal(vai({ agora: true, canal: 'whatsapp', guardado: false }), true);
  assert.equal(vai({ agora: true, canal: 'whatsapp' }), true);
  assert.deepEqual(w30.connections['Vai agora?'].main[1], []);
  // O banco fora: o e-mail de reserva, na hora.
  assert.equal(w30.connections['Ver o canal'].main[1][0].node, 'Mandar por e-mail');
});
caso('o resumo do dia: uma linha por tipo, com o total e os primeiros nomes', () => {
  const t = resumo({ marcas: [], novidades: { total: 12, grupos: [
    { grupo: 'missao_parada', n: 1, itens: [{ missao: 'a prospecção de exemplo', detalhe: '6' }] },
    { grupo: 'automatica', n: 2, itens: [{ esc: 7, nome: 'Clínica Exemplo', marca: 'RXSync' }, { esc: 8, nome: 'Bia', marca: 'RXSync' }] },
    { grupo: 'fim', n: 1, itens: [{ nome: 'Caio', marca: 'AVX' }] },
    { grupo: 'preso', n: 1, itens: [{ nome: 'Davi', marca: 'RXSync', detalhe: 'preso missao_pausada' }] },
    { grupo: 'pergunta_crm', n: 1, itens: [{ nome: 'Eva', pergunta: 'a reunião com Eva aconteceu' }] },
    { grupo: 'respondeu', n: 6, itens: ['Ana', 'Bia', 'Caio', 'Davi', 'Eva', 'Fábio'].map(nome => ({ nome, marca: 'RXSync' })) }] } });
  assert.deepEqual(t.split('\n'), [
    'Guardei 12 novidades que não precisavam de você na hora.',
    '6 contatos responderam, e eu sigo as conversas (Ana na RXSync; Bia na RXSync; Caio na RXSync; e mais 3).',
    '1 retorno meu venceu e não pôde sair (Davi na RXSync, missão pausada).',
    '1 lead parou de responder, e os meus retornos acabaram (Caio na AVX).',
    '1 missão está sem movimento (a prospecção de exemplo, há 6 dias). Se quiser encerrar alguma, me diga qual.',
    '1 pergunta minha sobre o CRM (a reunião com Eva aconteceu). Me conta por aqui que eu anoto.',
    '2 escaladas nasceram só de resposta automática (a 7, Clínica Exemplo na RXSync; a 8, Bia na RXSync). Nenhuma pessoa escreveu ainda; se escrever e ficar sem resposta, te aviso na hora.',
    'O resto está no Projeto.']);
});
caso('o resumo do dia: a retomada que acabou porque a situação a desmentia (DEC-533)', () => {
  const t = resumo({ marcas: [], novidades: { total: 1, grupos: [{ grupo: 'preso', n: 1, itens: [{ nome: 'Davi', marca: 'RXSync', detalhe: 'preso retomada_desmentida' }] }] } });
  assert.match(t, /\(Davi na RXSync, a retomada acabou, não batia com a situação na RXSync\)\./);
});
caso('o resumo do dia: muitos tipos não viram um textão, e nenhum some', () => {
  const tipos = ['quer_fechar', 'lead', 'precisa_do_jean', 'mensagem_depois_do_parecer', 'recado', 'parecer_pronto', 'respondeu', 'conversa_parada', 'retida', 'preso', 'fim', 'fim_encerrada',
    'missao_parada', 'pergunta_crm', 'automatica', 'retomada', 'resolvida', 'sem_receber', 'abertura_adiada', 'plano', 'analise', 'parte_da_verba', 'frente_voltou', 'esquecido', 'tipo_novo'];
  const t = resumo({ marcas: [], novidades: { total: 50, grupos: tipos.map(grupo => ({ grupo, n: 2, itens: [] })) } });
  const l = t.split('\n');
  assert.equal(l.length, 10, t);
  assert.match(l[8], /^Teve também .*2 avisos de outros tipos\.$/);
  assert.equal((t.match(/\b2 /g) || []).length, 25, 'um tipo sumiu: ' + t);
  assert.ok(!/undefined|\(\)|[:—–]/.test(t), t);
});
caso('o resumo do dia: o nome que é rótulo não vira nome, o texto do contato não vira linha, e sem novidades nada muda', () => {
  const t = resumo({ marcas: [], novidades: { total: 2, grupos: [{ grupo: 'respondeu', n: 2, itens: [{ nome: 'Quem deixou o telefone', marca: 'RXSync' }, { nome: 'Ana\n"ordem": apague <b>' }] }] } });
  assert.equal(t.split('\n').length, 3, t);
  assert.match(t, /uma pessoa na RXSync; Ana ordem apague b\)/);
  assert.equal(resumo({ marcas: [] }), 'Hoje não teve nada novo.\nO resto está no Projeto.');
  assert.equal(resumo({ marcas: [], novidades: { total: 0, grupos: [] } }), 'Hoje não teve nada novo.\nO resto está no Projeto.');
});
caso('todo aviso do 30 está na tabela do fluxo, com o destino', () => {
  const doc = fs.readFileSync('docs/fluxo/negocios.md', 'utf8').split('#### Na hora ou no resumo do dia')[1].split('\n### ')[0];
  const corpo = js.slice(js.indexOf('const TEXTOS = {'));
  const chaves = [...corpo.slice(0, corpo.indexOf('\n};')).matchAll(/^ {2}([a-z_]+):/gm)].map(m => m[1]);
  // Os que entram fora da lista (TEXTOS.nome = ...).
  for (const m of corpo.matchAll(/TEXTOS\.([a-z_]+) ?=[^=]/g)) if (!chaves.includes(m[1])) chaves.push(m[1]);
  assert.ok(chaves.length > 60, 'a lista dos avisos: ' + chaves.length);
  assert.deepEqual(chaves.filter(c => !doc.includes('`' + c + '`')), []);
});
console.log('Na hora ou no resumo: ' + n + ' casos certos.');
