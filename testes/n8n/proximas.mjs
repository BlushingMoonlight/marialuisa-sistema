// Teste: "as próximas" da busca de empresas pelo WhatsApp do Jean (DEC-167). O 17 entende o pedido, manda o
// p_proximas ao banco, põe a busca no briefing (para ela andar quando a prospecção abrir) e diz quais posições no "pode".
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/proximas.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input) => new Function('$', '$input', js)($, $input);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)'), w10 = ler('10 - Comandos - Criar missão');
const camposJean = { quantos: 2, proximas: true, negocio: 'avx', nicho: 'arquitetos', janela: { inicio: '09:00', fim: '18:00' }, ritmo_prospeccao: { intervalo_min: 10 } };
const p = { ok: true, busca_id: 7, termo: 'arquitetos', cidade: 'Cidade Exemplo', pedidos: 2, de: 31, ate: 32, achados: 2, nao_conferidos: 0,
  contatos: [{ tipo: 'empresa', nome: 'Estúdio Um', numero: '55119876' + '50031' }, { tipo: 'empresa', nome: 'Estúdio Dois', numero: '55119876' + '50032' }],
  mensagem: 'Oi, abertura. Se não quiser receber mais, é só me dizer.', roteiro: { nicho: 'arquitetos' }, roteiro_versao: 1, em_nome_de: 'a AVX' };

caso('a IA sabe do "proximas" e o banco o recebe', () => {
  assert.match(no(w17, 'Montar o pedido').parameters.jsCode, /"proximas" \(true quando ele pede as próximas/);
  const q = no(w17, 'Preparar a prospecção');
  assert.match(q.parameters.query, /ml\.preparar_prospeccao\(NULLIF\(\$1::text, ''\)::int, \$2, \$3, NULLIF\(\$4::text, ''\)::boolean\)/);
  const expr = q.parameters.options.queryReplacement.replace(/^=\{\{|\}\}$/g, '');
  const args = new Function('$json', 'return ' + expr)({ campos: JSON.stringify(camposJean) });
  assert.deepEqual(args, ['2', 'avx', 'arquitetos', 'true']);
  assert.equal(new Function('$json', 'return ' + expr)({ campos: JSON.stringify({ ...camposJean, proximas: undefined }) })[3], 'false');
  // O "true" em texto, que a IA pode mandar, também vale.
  assert.equal(new Function('$json', 'return ' + expr)({ campos: JSON.stringify({ ...camposJean, proximas: 'true' }) })[3], 'true');
});
caso('a prospecção leva a busca no briefing, e o "pode" diz quais posições', () => {
  const $ = nome => ({ 'Preparar a prospecção?': mk({ campos: JSON.stringify(camposJean) }), 'Ler as instruções': mk({ estado: {} }) })[nome];
  const r = rodar(no(w17, 'Montar a prospecção').parameters.jsCode, $, mk({ p }))[0].json;
  const c = JSON.parse(r.campos);
  assert.equal(c.briefing.busca_id, '7');
  assert.equal(c.briefing.busca_ate, '32');
  assert.equal(c.resumo_busca.de, 31);
  const pode = rodar(no(w17, 'Pedir o pode').parameters.jsCode, $, mk({ comando: 'criar_missao', campos: r.campos, o: { ok: true } }))[0].json;
  assert.match(pode.texto, /com as empresas de 31 a 32 da pesquisa de arquitetos em Cidade Exemplo/);
  const primeiras = rodar(no(w17, 'Montar a prospecção').parameters.jsCode, $, mk({ p: { ...p, de: 1, ate: 2 } }))[0].json;
  const pode1 = rodar(no(w17, 'Pedir o pode').parameters.jsCode, $, mk({ comando: 'criar_missao', campos: primeiras.campos, o: { ok: true } }))[0].json;
  assert.match(pode1.texto, /com as 2 primeiras da pesquisa de arquitetos/);
  const uma = rodar(no(w17, 'Montar a prospecção').parameters.jsCode, $, mk({ p: { ...p, de: 5, ate: 5, pedidos: 1, achados: 1, contatos: [p.contatos[0]] } }))[0].json;
  const pode5 = rodar(no(w17, 'Pedir o pode').parameters.jsCode, $, mk({ comando: 'criar_missao', campos: uma.campos, o: { ok: true } }))[0].json;
  assert.match(pode5.texto, /com a empresa 5 da pesquisa de arquitetos/);
});
caso('o 10 deixa a busca passar ao banco (o 17 confirma a ordem pelo 10)', () => {
  const $ = nome => ({ 'Preparar a prospecção?': mk({ campos: JSON.stringify(camposJean) }), 'Ler as instruções': mk({ estado: {} }) })[nome];
  const c = JSON.parse(rodar(no(w17, 'Montar a prospecção').parameters.jsCode, $, mk({ p }))[0].json.campos);
  const pedido = JSON.stringify({ briefing: c.briefing, contatos: c.contatos, mensagem: c.mensagem });
  const saida = rodar(no(w10, 'Preparar o pedido').parameters.jsCode, () => undefined, mk({ pedido }))[0].json;
  assert.equal(saida.briefing.busca_id, '7');
  assert.equal(saida.briefing.busca_ate, '32');
  assert.equal(saida.briefing.papel, 'prospeccao');
});
caso('a busca que acabou é dita ao Jean', () => {
  const $ = nome => ({ 'Preparar a prospecção?': mk({ campos: JSON.stringify(camposJean) }) })[nome];
  const r = rodar(no(w17, 'Montar a prospecção').parameters.jsCode, $, mk({ p: { ok: false, motivo: 'busca_acabou' } }))[0].json;
  assert.match(r.texto, /^Já peguei até a última empresa dessa pesquisa/);
  const s = rodar(no(w17, 'Montar a prospecção').parameters.jsCode, $, mk({ p: { ok: false, motivo: 'sem_whatsapp', de: 31, ate: 60 } }))[0].json;
  assert.match(s.texto, /^Da empresa 31 até o fim dessa pesquisa, nenhuma tem WhatsApp/);
});
console.log(`As próximas da busca: ${n} casos certos.`);
