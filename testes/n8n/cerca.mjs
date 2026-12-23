// Teste: a cerca e os freios nos workflows (DEC-210, DEC-211, DEC-242; travas 60 e 61). O 74 é um comando da lista
// fechada (no MCP), passa só os campos que o banco confere e roda a ml.bora_trabalhar; o 75 só lê os freios e avisa
// pelo 30, que diz a frente, o motivo e como retomar, sem dois-pontos.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/cerca.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const liga = (w, de, saida = 0) => ((w.connections[de] || {}).main || [])[saida]?.map(c => c.node) || [];
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (w, nome, nos, entrada) => new Function('$', '$input', no(w, nome).parameters.jsCode)(
  n => nos[n] || { isExecuted: false, first: () => ({ json: {} }), all: () => [] }, entrada || mk({}));
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w74 = ler('74 - Empresa - Bora trabalhar'), w75 = ler('75 - Empresa - Avisar os freios'), w30 = ler('30 - Avisos - Avisar o Jean');

caso('o 74: no MCP, o pedido só com o que o banco confere, e a regra no banco', () => {
  assert.equal(w74.settings.availableInMCP, true);
  assert.deepEqual(liga(w74, 'Receber o comando'), ['Preparar o pedido']);
  assert.deepEqual(liga(w74, 'Preparar o pedido'), ['Rodar o comando']);
  assert.match(no(w74, 'Rodar o comando').parameters.query, /^SELECT ml\.bora_trabalhar\(NULLIF\(\$1::text, ''\)::jsonb\) AS r;$/);
  const pedir = b => JSON.parse(rodar(w74, 'Preparar o pedido', {}, mk({ body: b }))[0].json.pedido);
  const p = pedir({ acao: 'ligar', extra: 'sai', cerca: { frentes: [{ negocio: 'rxsync', nicho: 'clinicas', cidade: 'Cidade Exemplo', x: 1 }],
    verba_mes: 100, teto_dia: 10, janela: { inicio: '09:00', fim: '18:00', dias: [1, 2, 'x'] },
    aberturas: { rxsync: ['Boa tarde! Quem cuida das mensagens?'], outro: ['sai'] }, ferramenta: 'sai' } });
  assert.deepEqual(Object.keys(p), ['acao', 'cerca']);
  assert.deepEqual(p.cerca.frentes, [{ negocio: 'rxsync', nicho: 'clinicas', cidade: 'Cidade Exemplo' }]);
  assert.deepEqual(p.cerca.janela, { inicio: '09:00', fim: '18:00', dias: [1, 2] });
  // A cerca não leva aberturas (DEC-418, DEC-501): cada nicho usa a abertura testada do roteiro dele.
  assert.equal(p.cerca.aberturas, undefined);
  // O nome do nicho vai inteiro até 120 letras, como o do roteiro (DEC-501), não cortado em 40.
  const longo = 'Clínicas de fisioterapia e pilates - zona sul e centro histórico';
  assert.equal(pedir({ acao: 'ligar', cerca: { frentes: [{ negocio: 'rxsync', nicho: longo, cidade: 'Cidade Exemplo' }] } }).cerca.frentes[0].nicho, longo);
  assert.equal(p.cerca.verba_mes, '100');
  assert.equal(p.cerca.regiao, undefined);
  // A região no lugar das cidades (DEC-304): as frentes vão vazias, e o banco confere a região.
  const pr = pedir({ acao: 'ligar', cerca: { regiao: 'Brasil', verba_mes: 40, teto_dia: 3, aberturas: { rxsync: ['Oi?'] } } });
  assert.equal(pr.cerca.regiao, 'Brasil');
  assert.deepEqual(pr.cerca.frentes, []);
  assert.deepEqual(pedir({ acao: 'retomar_frente', frente: 3 }), { acao: 'retomar_frente', frente: '3' });
  assert.deepEqual(pedir({ acao: 'mudar_verba_meta', verba_mes: 80, amostra_minima: '' }), { acao: 'mudar_verba_meta', verba_mes: '80' });
  assert.deepEqual(pedir({ acao: 'mudar_verba_meta', frente: 3, amostra_minima: 80, nicho: 'sai' }),
    { acao: 'mudar_verba_meta', frente: '3', amostra_minima: '80' });
  assert.deepEqual(pedir({ acao: 'mudar_verba_meta', frente: null, resultados_meta: 2 }), { acao: 'mudar_verba_meta', resultados_meta: '2' });
  // A parte da AVX na verba (DEC-461): passa só quando o Jean diz, no ligar e no "mudar verba e meta".
  assert.equal(p.cerca.parte_avx, undefined);
  assert.equal(pedir({ acao: 'ligar', cerca: { regiao: 'Brasil', verba_mes: 40, teto_dia: 3, parte_avx: 40 } }).cerca.parte_avx, '40');
  assert.deepEqual(pedir({ acao: 'mudar_verba_meta', parte_avx: 25 }), { acao: 'mudar_verba_meta', parte_avx: '25' });
  assert.deepEqual(pedir({ acao: 'pausar', cerca: {} }), { acao: 'pausar' });
  assert.doesNotMatch(JSON.stringify(w74), /22 - Conversas|evolution|Evolution/);
});
caso('o 75: a cada minuto, só lê os freios e os põe na fila do aviso, fora do MCP', () => {
  assert.equal(w75.settings.availableInMCP, false);
  assert.deepEqual(liga(w75, 'A cada minuto'), ['Ler os freios']);
  assert.match(no(w75, 'Ler os freios').parameters.query, /ml\.freios_a_avisar\(\)/);
  // O aviso entra na fila do envio confirmado na mesma gravação que o marca como dado (DEC-582, trava 167).
  assert.match(no(w75, 'Ler os freios').parameters.query, /ml\.por_na_fila\(x\.evento, x\.detalhe\)/);
  assert.deepEqual(liga(w75, 'Ler os freios'), ['Anotar que rodou bem']);
  assert.ok(!w75.nodes.some(x => x.type === 'n8n-nodes-base.executeWorkflow'), 'o 75 ainda chama outro workflow depois de marcar');
  // A volta sozinha (DEC-472): a mesma leitura traz as frentes que voltaram, e o evento vem de cada linha.
  assert.match(no(w75, 'Ler os freios').parameters.query, /v\.evento FROM ml\.frentes_voltam_com_o_numero\(\)[\s\S]*UNION ALL[\s\S]*ml\.freios_a_avisar\(\)/);
});
caso('o 30: o freio diz a frente, o motivo e como retomar, sem dois-pontos', () => {
  const js = no(w30, 'Montar o aviso').parameters.jsCode;
  const aviso = e => new Function('$', '$input', js)(nome => (nome === 'Receber o aviso' ? mk(e) : mk({ nome: '' })), mk({ nome: '' }))[0].json;
  const r = aviso({ evento: 'freio', missao_id: '', detalhe: 'frente 3 rxsync clinicas (pedidos_para_sair)' });
  assert.match(r.texto, /A frente 3 \(clínicas, RXSync\) parou por 3 pedidos para sair/);
  assert.match(r.texto, /retomar a frente 3/);
  assert.doesNotMatch(r.texto, /:/);
  const q = aviso({ evento: 'freio', missao_id: '', detalhe: 'frente 4 avx arquitetura (numero_fora)' });
  assert.match(q.texto, /o meu número caiu/);
  // A volta sozinha (DEC-472): os números das frentes, o porquê e o que continua com o Jean, sem dois-pontos.
  const v = aviso({ evento: 'frente_voltou', missao_id: '', detalhe: 'frentes 3 5 8' });
  assert.match(v.texto, /As frentes 3, 5 e 8 voltaram a trabalhar sozinhas/);
  assert.match(v.texto, /meu número caiu/);
  assert.match(v.texto, /pedidos para sair continuam esperando você/);
  assert.doesNotMatch(v.texto, /:/);
  assert.match(aviso({ evento: 'frente_voltou', missao_id: '', detalhe: 'frentes 4' }).texto, /A frente 4 voltou a trabalhar sozinha,/);
  assert.match(aviso({ evento: 'frente_voltou', missao_id: '', detalhe: 'outra coisa' }).texto, /Uma frente voltou/);
  // A que não volta sozinha (DEC-472): a queda longa e o número trocado pedem o "retoma".
  const l = aviso({ evento: 'frente_nao_voltou', missao_id: '', detalhe: 'frentes 3 (queda_longa)' }).texto;
  assert.match(l, /A frente 3 continua parada.*mais de meia hora.*retomar a frente 3/);
  assert.doesNotMatch(l, /:/);
  assert.match(aviso({ evento: 'frente_nao_voltou', missao_id: '', detalhe: 'frentes 3 5 (numero_trocado)' }).texto, /As frentes 3 e 5 continuam paradas.*foi trocado/);
});
console.log(`A cerca e os freios: ${n} casos certos.`);
