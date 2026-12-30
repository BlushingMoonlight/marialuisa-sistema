// Teste: a citação na leitura pelo WhatsApp do Jean (DEC-317, trava 99). O 17 manda a pessoa como o Jean disse, o banco
// acha o contato (ml.contato_da_leitura) e a conversa lida é só dele; a resposta só cita, entre aspas, o que está numa
// mensagem dessa conversa, com o nome e o final; a frase de outro contato nunca sai; sem a pessoa, ela diz que não
// achou ou pergunta qual. O estado que vai à IA traz as missões abertas, mesmo com muitas encerradas.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/citacao.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { perigos, regrasDoGit } from '../../scripts/regras_n8n.mjs';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input) => new Function('$', '$input', js)($, $input);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)');
const DE_OUTRO = 'Bom dia. Não estou precisando mais';
const entender = (campos, texto = 'e a Fulana?') => rodar(no(w17, 'Entender a ordem').parameters.jsCode,
  nome => ({ 'Ler as instruções': mk({ esperando: null, descartadas: 0, estado: { missoes: [] } }), 'Ler a ordem': mk({ texto }) })[nome],
  mk({ ok: true, r: { comando: 'ler_conversa', campos: JSON.stringify(campos), resposta: '' } }))[0].json;
const montar = x => rodar(no(w17, 'Montar a leitura').parameters.jsCode, nome => ({ 'Ler a ordem': mk({ texto: 'a Fulana falou isso?' }) })[nome], mk(x))[0].json;
const escrever = (resposta, conferir) => rodar(no(w17, 'Escrever a leitura').parameters.jsCode,
  nome => (nome === 'Montar a leitura' ? (conferir ? mk({ conferir }) : { isExecuted: false, first: () => { throw new Error('não rodou'); } }) : undefined),
  mk({ ok: true, r: { resposta } }))[0].json.texto;
// A conversa da Fulana (inventada), e a de outro contato, que tem a frase do caso de produção.
const estado = { missoes: [{ id: 9, nome: 'a prospecção de teste', papel: 'prospeccao', estado: 'em_andamento',
  contatos: [{ contato_id: 37, nome: 'uma empresa da pesquisa, final 6655', final_numero: '6655' }, { contato_id: 38, nome: 'outra', final_numero: '1122' }] }] };
const conversaFulana = { contato_id: 37, mensagens: [
  { direcao: 'saida', estado: 'enviada', quando: '2026-12-04T19:59:03Z', enviada_em: '2026-12-04T19:59:16Z', texto: 'Oi, tudo bem? Ficou alguma dúvida?' },
  { direcao: 'entrada', quando: '2026-12-04T20:55:10Z', texto: 'Papel e caneta' },
  { direcao: 'entrada', quando: '2026-12-07T13:02:02Z', texto: 'Faz sentido sim' }] };

caso('o 17: o "ler_conversa" leva a pessoa como o Jean disse, com ou sem o número interno', () => {
  assert.deepEqual(entender({ pessoa: 'a Fulana' }), { acao: 'ler', contato_id: '', pessoa: 'a Fulana' });
  assert.deepEqual(entender({ pessoa: 'Fulana\n6655', contato_id: 38 }), { acao: 'ler', contato_id: '38', pessoa: 'Fulana 6655' });
  assert.deepEqual(entender({ contato_id: 'x' }).acao, 'responder');
  assert.match(no(w17, 'Montar o pedido').parameters.jsCode, /- ler_conversa: \{"pessoa"/);
});
caso('o 17: a conversa lida é a do contato que o banco achou pela pessoa, nunca a do número que a IA escolheu', () => {
  const q = no(w17, 'Ler a conversa e o estado').parameters;
  assert.match(q.query, /FROM ml\.contato_da_leitura\(NULLIF\(\$1::text, ''\)::bigint, NULLIF\(\$2::text, ''\)\) AS a;$/);
  assert.match(q.query, /ml\.ler_conversa\(\(a->>'contato_id'\)::bigint\)/);
  assert.ok(!/ml\.ler_conversa\(\$1/.test(q.query), 'a conversa ainda vem do número da IA');
  assert.match(q.options.queryReplacement, /\$json\.pessoa/);
  assert.deepEqual(w17.connections['Ler a conversa e o estado'].main[0], [{ node: 'Montar a leitura', type: 'main', index: 0 }]);
  assert.deepEqual(perigos(w17), []); assert.deepEqual(regrasDoGit(w17), []);
});
caso('o 17: o registro leva o nome e o final do banco, e a regra de citar só dele', () => {
  const l = montar({ achado: { ok: true, contato_id: 37, nome: 'Fulana Inventada', final: '6655' }, conversa: conversaFulana, estado });
  assert.match(l.pedido, /"nome":"Fulana Inventada","final_numero":"6655"/);
  assert.match(l.regras, /entre aspas as palavras exatas dela e diga de quem são, com o nome e o final do número/);
  assert.ok(!l.regras.includes('Fulana'), 'o nome de terceiro foi nas instruções');
  assert.deepEqual(l.conferir, { ok: true, contato_id: '37', nome: 'Fulana Inventada', final: '6655', textos: conversaFulana.mensagens.map(m => m.texto) });
});
caso('o caso de produção: a frase de outro contato nunca sai como se fosse da pessoa perguntada', () => {
  const c = montar({ achado: { ok: true, contato_id: 37, nome: 'Fulana Inventada', final: '6655' }, conversa: conversaFulana, estado }).conferir;
  for (const r of [`Ela disse "${DE_OUTRO}" hoje cedo.`, `Ela me respondeu “${DE_OUTRO}”.`, `A Fulana, final 6655, escreveu "Faz sentido sim" e depois "${DE_OUTRO}".`]) {
    const t = escrever(r, c);
    assert.ok(!t.includes('precisando'), 'citou o texto de outro contato: ' + t);
    assert.match(t, /^Não achei essas palavras na conversa com Fulana Inventada, final 6655/);
  }
  // A citação certa fica, com de quem é.
  const ok = escrever('Ela respondeu "faz sentido, sim!" hoje de manhã.', c);
  assert.match(ok, /^Na conversa com Fulana Inventada, final 6655\. Ela respondeu "faz sentido, sim!"/);
  assert.equal(escrever('A Fulana, final 6655, escreveu "Papel e caneta".', c), 'A Fulana, final 6655, escreveu "Papel e caneta"');
  // Sem citação, a resposta sai como veio (com o acabamento).
  assert.equal(escrever('Ela ainda não respondeu desde segunda.', c), 'Ela ainda não respondeu desde segunda');
  // Sem mensagem nenhuma, qualquer citação é de fora.
  assert.match(escrever(`Ela disse "${DE_OUTRO}".`, { ok: true, nome: 'Fulana Inventada', final: '6655', textos: [] }), /^Não achei essas palavras/);
});
caso('sem achar a pessoa: diz que não achou ou pergunta qual, sem chamar a conversa de ninguém', () => {
  const nada = montar({ achado: { ok: false, motivo: 'nenhum', opcoes: [] }, conversa: null, estado });
  assert.equal(nada.pedido, 'ok'); assert.ok(!('mensagens' in nada));
  assert.match(escrever(`Ela disse "${DE_OUTRO}".`, nada.conferir), /^Não achei essa pessoa nas conversas/);
  const varias = montar({ achado: { ok: false, motivo: 'varios', opcoes: [{ nome: 'Fulana A', final: '1111' }, { nome: 'Fulana B', final: '2222' }] }, conversa: null, estado }).conferir;
  assert.equal(escrever('qualquer', varias), 'Achei mais de uma pessoa com esse nome, Fulana A, final 1111 e Fulana B, final 2222. De qual você quer saber?');
});
caso('a leitura do CRM passa pelo mesmo nó sem a conferência da conversa', () => {
  assert.equal(escrever('No CRM, a "Clínica Exemplo" tá em proposta enviada.', null), 'No CRM, a "Clínica Exemplo" tá em proposta enviada');
});
caso('o estado à IA: as missões abertas cabem, mesmo depois de muitas encerradas', () => {
  const grande = { geral: {}, empresa: { x: 'e'.repeat(9000) }, missoes: [] };
  for (let i = 40; i >= 10; i--) grande.missoes.push({ id: i, nome: 'encerrada ' + i, papel: 'prospeccao', estado: 'encerrada', roteiro: { nicho: 'r'.repeat(1500) }, objetivo: 'o'.repeat(300),
    contatos: Array.from({ length: 3 }, (_, j) => ({ contato_id: i * 10 + j, nome: 'c', final_numero: '0000', condicoes: 'x', preco: 1 })) });
  grande.missoes.push({ id: 9, nome: 'a aberta antiga', papel: 'prospeccao', estado: 'em_andamento', roteiro: { nicho: 'r'.repeat(1500) }, contatos: [{ contato_id: 37, nome: 'a', final_numero: '6655' }] });
  grande.missoes.push({ id: 2, nome: 'o orçamento antigo', papel: 'orcamento', estado: 'em_andamento', contatos: [{ contato_id: 3, nome: 'b', final_numero: '7788' }] });
  const p = rodar(no(w17, 'Montar o pedido').parameters.jsCode, nome => ({ 'Ler a ordem': mk({ texto: 'oi' }) })[nome], mk({ estado: grande, manual: 'm' }))[0].json;
  assert.match(p.contexto, /"contato_id":37/); assert.match(p.contexto, /"id":2,"nome":"o orçamento antigo"/);
  assert.ok(p.contexto.indexOf('"id":9,') < p.contexto.indexOf('"id":40,'), 'a aberta não veio antes');
  assert.ok(!p.contexto.includes('rrrrr'), 'o roteiro foi junto');
  assert.match(p.contexto, /"id":40,"nome":"encerrada 40","papel":"prospeccao","estado":"encerrada","contatos":\[\{"contato_id":400,"nome":"c","final_numero":"0000"\}/);
});
console.log(`A citação: ${n} casos certos.`);
