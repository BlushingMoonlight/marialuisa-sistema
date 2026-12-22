// Teste: o resumo do painel pelo WhatsApp do Jean (o 17; DEC-495, DEC-499; docs/fluxo/painel-whatsapp.md; travas 70 e 87).
// A lista fixa reconhece só as frases dela (e não o "resumo" do "mudar avisos"); a leitura é a ml.painel_whatsapp, numa
// leitura só, com a credencial do 17 e até 10 segundos; pela lista, a conversa pendente e o touch point desligado seguem
// para a IA; a IA só escolhe a leitura; a mensagem sai do código, na ordem e no formato do fluxo, e nunca leva nome,
// telefone nem texto de conversa (a trava 70, contra uma leitura cheia de iscas); a falha vira a frase curta e o registro
// técnico, sem número velho. Dados inventados. Roda na Action "Conferir n8n e SQL" e no computador:
// node testes/n8n/painel_whatsapp.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const w = JSON.parse(fs.readFileSync('n8n/17 - Comandos - Ordens do Jean (WhatsApp).json', 'utf8'));
const no = nome => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const liga = (de, saida = 0) => ((w.connections[de] || {}).main || [])[saida]?.map(c => c.node) || [];
const mk = (o, rodou = true) => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: rodou });
const rodar = (js, nos, entrada) => new Function('$', '$input', '$env', js)(n => nos[n] || mk({}, false), mk(entrada), {});
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

const ler = texto => rodar(no('Ler a ordem').parameters.jsCode, {}, { texto, tipo: 'texto', encaminhado: 'false' })[0].json;
caso('a lista fixa: só as frases dela, sem acento, pontuação nem espaço sobrando; o "resumo" sozinho não', () => {
  for (const t of ['painel', 'Painel', 'como tá o painel?', 'Como está o painel', 'e o painel?', 'manda o painel', 'resumo do painel',
    'como ta a empresa', 'Como está a empresa?', '  E a empresa!! ', 'como tão os números?', 'Como estão os números'])
    assert.deepEqual(ler(t), { acao: 'painel', pela: 'lista', texto: t.trim() }, t);
  for (const t of ['resumo', 'resumo às 18h', 'como estão as coisas?', 'painel da TV ligado?', 'touch points', 'liga geral.painel_whatsapp', 'pode'])
    assert.notEqual(ler(t).acao, 'painel', t);
  assert.equal(ler('touch points').acao, 'ia');
  // Encaminhado não é ordem nem pergunta (trava 23).
  assert.equal(rodar(no('Ler a ordem').parameters.jsCode, {}, { texto: 'painel', tipo: 'texto', encaminhado: 'true' })[0].json.acao, 'responder');
});

caso('a IA só escolhe a leitura "resumo_painel"; o servidor lê e escreve', () => {
  assert.match(no('Montar o pedido').parameters.jsCode, /'consultar', 'resumo_painel'\] \}/);
  assert.match(no('Montar o pedido').parameters.jsCode, /- resumo_painel: \{\}: .*você não vê os números/);
  assert.match(no('Montar o pedido').parameters.jsCode, /A lista dos touch points é "touch points"/);
  const ent = rodar(no('Entender a ordem').parameters.jsCode, { 'Ler a ordem': mk({ texto: 'me passa os números' }), 'Ler as instruções': mk({}) },
    { ok: true, r: { comando: 'resumo_painel', campos: '', resposta: '' } });
  assert.deepEqual(ent[0].json, { acao: 'painel', pela: 'ia' });
});

caso('as ligações: a lista e a IA levam à mesma leitura; o resto vai ao Jean pelo "Tirar os sinais"', () => {
  assert.ok(liga('Seguir com a ordem').includes('Resumo do painel?'));
  assert.ok(liga('Entender a ordem').includes('Resumo do painel?'));
  assert.deepEqual(liga('Resumo do painel?'), ['Ler o painel']);
  assert.deepEqual(liga('Resumo do painel?', 1), []);
  assert.deepEqual(liga('Ler o painel'), ['Conferir a leitura do painel']);
  assert.deepEqual(liga('Conferir a leitura do painel').sort(), ['Painel falhou?', 'Painel lido?', 'Painel sem leitura?', 'Pela IA?'].sort());
  assert.deepEqual(liga('Painel lido?'), ['Escrever o painel']);
  assert.deepEqual(liga('Escrever o painel'), ['Tirar os sinais']);
  assert.deepEqual(liga('Painel sem leitura?'), ['Tirar os sinais']);
  assert.deepEqual(liga('Painel falhou?'), ['Anotar a falha do painel']);
  assert.deepEqual(liga('Anotar a falha do painel'), []);
});

caso('a leitura: só a ml.painel_whatsapp, com a credencial do 17, até 10 segundos, e a falha continua', () => {
  const p = no('Ler o painel');
  assert.match(p.parameters.query, /SET LOCAL statement_timeout = '10s';\nSELECT ml\.painel_whatsapp\(NULLIF\(\$1::text, ''\)::boolean\) AS p;$/);
  assert.equal(p.parameters.options.queryReplacement, "={{ [ $json.pela === 'lista' ? 'true' : 'false' ] }}");
  assert.equal(p.credentials.postgres.id, 'WBPjA2uUcyoa1Lpm');
  assert.equal(p.onError, 'continueRegularOutput');
  // A porta da TV só pelo 84 (o ml_painel) e por esta função; nada no 17 chama a ml.painel_numeros direto.
  assert.ok(w.nodes.filter(x => /postgres/.test(x.type)).every(x => !/painel_numeros/.test(x.parameters.query.replace(/--[^\n]*/g, ''))));
  assert.ok(!JSON.stringify(w).includes('2Qd6m77Bz0e2KvwO'));
  const f = no('Anotar a falha do painel');
  assert.equal(f.onError, 'continueRegularOutput');
  assert.match(f.parameters.query, /ml\.registrar_falha\('17 - Comandos - Ordens do Jean \(WhatsApp\)', 'Escrever o painel', 'painel_sem_leitura'\)/);
  assert.equal(w.settings.saveDataSuccessExecution, 'none');
  assert.equal(w.settings.saveDataErrorExecution, 'none');
});

const conferir = (saida, pela = 'lista') => rodar(no('Conferir a leitura do painel').parameters.jsCode,
  { 'Resumo do painel?': mk({ acao: 'painel', pela }), 'Ler a ordem': mk({ acao: 'painel', pela: 'lista', texto: 'painel' }) }, saida)[0].json;
const FALHA = 'Não consegui ler o painel agora. Tente de novo em alguns minutos.';
caso('o que a leitura deu: pendente e desligado seguem para a IA pela lista; pela IA, desligado diz como ligar; a falha', () => {
  assert.deepEqual(conferir({ p: { ok: false, motivo: 'conversa_pendente' } }), { acao: 'ia', texto: 'painel' });
  assert.deepEqual(conferir({ p: { ok: false, motivo: 'desligado' } }), { acao: 'ia', texto: 'painel' });
  assert.equal(conferir({ p: { ok: false, motivo: 'desligado' } }, 'ia').acao, 'painel_desligado');
  assert.match(conferir({ p: { ok: false, motivo: 'desligado' } }, 'ia').texto, /liga geral\.painel_whatsapp/);
  assert.deepEqual(conferir({ error: 'canceling statement due to statement timeout' }), { acao: 'painel_falhou', texto: FALHA });
  assert.deepEqual(conferir({}), { acao: 'painel_falhou', texto: FALHA });
  assert.deepEqual(conferir({ p: { ok: true } }), { acao: 'painel_falhou', texto: FALHA });
  assert.equal(conferir({ p: { ok: true, numeros: { em: '2026-12-19T14:32' } } }).acao, 'painel_lido');
});

// A leitura de exemplo do fluxo (seção 5), com números inventados.
const EXEMPLO = {
  em: '2026-12-19T14:32',
  esperam: { conversas: 2, lotes: 1, plano: 0, frentes_freadas: 0 },
  empresa: { cerca: 'ligada', frentes_ativas: 3, frentes_freadas: 0 },
  andamento: { parar_tudo: false, cerca: 'ligada', cerca_desde: '2026-12-19T08:00', janela: 'dentro', janela_fim: '18:00',
    plano: { numero: 12, estado: 'valendo', decidido_em: '2026-12-19T09:15' }, plano_valendo: 12, sondagens_pedidas: 0,
    na_fila: 4, saidas_hoje: 9, ultima_saida_em: '2026-12-19T14:10', verba: null, falhas_abertas: 0 },
  marcas: [{ marca: 'rxsync', abordados_hoje: 9, leads_30_dias: 14, reunioes_proximos_7_dias: 3 },
    { marca: 'avx', abordados_hoje: 4, leads_30_dias: 5, reunioes_proximos_7_dias: 1 }],
  frentes: [
    { frente: 1, negocio: 'rxsync', nicho: 'dentistas', cidade: 'Blumenau - SC', estado: 'ativa', amostra_minima: 60, resultados_meta: 3, contatos: 41, resultados: 2 },
    { frente: 2, negocio: 'rxsync', nicho: 'psicologos', cidade: 'Joinville', estado: 'ativa', amostra_minima: 60, resultados_meta: 3, contatos: 18, resultados: 0 },
    { frente: 3, negocio: 'avx', nicho: 'arquitetos', cidade: 'Itajaí', estado: 'freada', amostra_minima: 60, resultados_meta: 2, contatos: 60, resultados: 1 }],
  verba: { gasto_hoje: 11.9, gasto_mes: 212.4, verba_mes: 600, teto_dia: 40 }
};
const escrever = numeros => rodar(no('Escrever o painel').parameters.jsCode, {}, { acao: 'painel_lido', p: { ok: true, numeros } })[0].json;
caso('a mensagem: a ordem e o formato do fluxo, em blocos, texto puro e curta', () => {
  const r = escrever(EXEMPLO);
  assert.equal(r.acao, 'painel');
  assert.equal(r.texto, [
    'Painel às 14h32', '',
    'Esperam você: 3', '2 conversas escaladas', '1 lote a aprovar', '',
    'Agora', 'Cerca ligada às 08h00 · 3 ativas', 'Plano 12 valendo desde 09h15', 'Abordagens: 9 saíram hoje (a última às 14h10), 4 na fila, até as 18h00', '',
    'RXSync', 'Abordados hoje: 9', 'Leads em 30 dias: 14', 'Reuniões em 7 dias: 3', '',
    'AVX', 'Abordados hoje: 4', 'Leads em 30 dias: 5', 'Reuniões em 7 dias: 1', '',
    'Frentes', '1 RXSync · dentistas · Blumenau · ativa · 41 de 60 contatos · 2 de 3 resultados',
    '2 RXSync · psicologos · Joinville · ativa · 18 de 60 contatos · 0 de 3 resultados',
    '3 AVX · arquitetos · Itajaí · freada · 60 de 60 contatos · 1 de 2 resultados', '',
    'Verba da IA', 'Mês: R$ 212 de R$ 600', 'Hoje: R$ 11 de R$ 40'].join('\n'));
  assert.ok(r.texto.split('\n').length <= 30 && r.texto.length <= 1200);
  assert.doesNotMatch(r.texto, /[*_~`]|https?:|\p{Extended_Pictographic}/u);
});

caso('nada espera, o campo que falta sai com "—", mais de 6 frentes e o teto que corta', () => {
  const sem = escrever({ em: '2026-12-19T07:05', esperam: { conversas: 0, lotes: 0, plano: 0, frentes_freadas: 0 } });
  assert.match(sem.texto, /^Painel às 07h05\n\nNada espera por você\n\nAgora\n—\n\nRXSync\nAbordados hoje: —\n/);
  assert.match(sem.texto, /Frentes\nNenhuma frente\n\nVerba da IA\nMês: — de —\nHoje: — de —$/);
  const muitas = escrever({ ...EXEMPLO, frentes: Array.from({ length: 9 }, (_, i) => ({ ...EXEMPLO.frentes[0], frente: i + 1 })),
    andamento: { ...EXEMPLO.andamento, verba: 'ia_dia' } });
  assert.match(muitas.texto, /\n6 RXSync · dentistas[^\n]*\ne mais 3\n/);
  assert.doesNotMatch(muitas.texto, /\n7 RXSync/);
  assert.match(muitas.texto, /Teto da IA do dia atingido: tudo parado até a meia-noite/);
  assert.match(muitas.texto, /Hoje: R\$ 11 de R\$ 40 · teto do dia atingido$/);
  const parada = escrever({ ...EXEMPLO, andamento: { cerca: 'pausada', pausada_por: 'parar_tudo', parar_tudo: true, cerca_desde: '2026-12-18T19:40', falhas_abertas: 2 } });
  assert.match(parada.texto, /\nAgora\nParar tudo ligado: nada sai até você retomar · Cerca pausada pelo “parar tudo” às 19h40 de 18\/12 · 2 falhas abertas\n\n/);
});

caso('trava 70: nenhum nome, telefone ou texto de conversa, mesmo com a leitura cheia de iscas', () => {
  const ISCAS = ['Fulana de Tal', 'Clínica Exemplo', '47 9999' + '9-0000', '479999' + '0000', 'oi, quero saber o preço', 'segredo', 'causa da Analista'];
  const isca = { nome: ISCAS[0], telefone: ISCAS[3], texto: ISCAS[4], resumo: ISCAS[5], causa: ISCAS[6], empresa: ISCAS[1] };
  const r = escrever({
    ...EXEMPLO, ...isca,
    esperam: { ...EXEMPLO.esperam, ...isca },
    empresa: { ...EXEMPLO.empresa, ...isca },
    andamento: { ...EXEMPLO.andamento, ...isca, plano: { ...EXEMPLO.andamento.plano, ...isca, estado: 'valendo' }, verba: ISCAS[4] },
    marcas: [{ ...EXEMPLO.marcas[0], ...isca }, { ...isca, marca: ISCAS[0] }],
    frentes: [{ ...EXEMPLO.frentes[0], ...isca, nicho: ISCAS[0], cidade: ISCAS[2], estado: ISCAS[5], negocio: ISCAS[1] },
      { ...EXEMPLO.frentes[1], nicho: 'oi, quero saber', cidade: 'Rua 479999' + '0000' }],
    verba: { ...EXEMPLO.verba, ...isca }
  });
  for (const s of ISCAS) assert.ok(!r.texto.includes(s), 'vazou: ' + s);
  // Nenhuma sequência de 8 dígitos ou mais (um telefone), nem com espaço ou traço no meio.
  assert.doesNotMatch(r.texto.replace(/[ .()-]/g, ''), /[0-9]{8,}/);
  // Cada linha é uma das formas da lista fixa: o título do bloco, um número com o rótulo, uma frente ou uma frase da TV.
  const FORMAS = [/^Painel às \d{2}h\d{2}$/, /^(Esperam você: (\d+|—)|Nada espera por você)$/, /^\d+ (conversas? escaladas?|lotes? a aprovar|planos? a decidir|frentes? freadas?)$/,
    /^(Agora|RXSync|AVX|Frentes|Verba da IA|Nenhuma frente|—)$/, /^(Abordados hoje|Leads em 30 dias|Reuniões em 7 dias): (\d+|—)$/,
    /^(\d+ )?(RXSync|AVX|—)( · [a-z ]{2,40})?( · [\p{L} .'-]{2,80})? · (ativa|freada|—) · (\d+|—) de (\d+|—) contatos · (\d+|—) de (\d+|—) resultados$/u,
    /^e mais \d+$/, /^(Mês|Hoje): (R\$ \d+|—) de (R\$ \d+|—)( · [a-zçãí ]+)?$/u,
    /^(Cerca|Parar tudo|Sem cerca|Plano|Abordagens|Lote do dia|Pesquisa das empresas|Fichas lidas|Fora do horário|Teto|Verba do mês|Próximo|Depois|\d+ sondag)/];
  for (const l of r.texto.split('\n').filter(Boolean)) assert.ok(FORMAS.some(f => f.test(l)), 'linha fora da lista: ' + l);
  // A frente com nicho e cidade fora da forma sai só com o número e o negócio; o negócio fora da lista, com "—".
  assert.match(r.texto, /\n1 — · — · 41 de 60 contatos · 2 de 3 resultados\n2 RXSync · ativa · 18 de 60 contatos/);
});

caso('o "Tirar os sinais": o resumo sai como o código escreveu (os dois-pontos da TV ficam); o resto, limpo como sempre', () => {
  const js = no('Tirar os sinais').parameters.jsCode;
  const tirar = (texto, painel) => rodar(js, painel ? { 'Escrever o painel': mk({}) } : {}, { texto })[0].json;
  const t = escrever(EXEMPLO).texto;
  assert.deepEqual(tirar(t, true), { texto: t, tipo: 'outra', contato_id: '' });
  assert.equal(tirar('Esperam você: 3', false).texto, 'Esperam você, 3');
  assert.equal(tirar(FALHA, false).texto, FALHA);
});

console.log(`\n${n} casos do resumo do painel pelo WhatsApp passaram.`);
