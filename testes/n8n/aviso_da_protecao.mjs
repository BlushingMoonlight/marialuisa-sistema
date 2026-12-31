// Teste: o aviso ao WhatsApp do Jean a cada uso da "Proteger" do Projeto (DEC-416, DEC-417; travas 76 e 116). O 32, a
// cada minuto, pega a rodada no banco e chama o 30 uma vez com o evento "protecao"; só marca como avisado depois de o 30
// voltar bem, e devolve a rodada se ele falhou; o 30 diz o que foi feito, a hora e como desfazer, ou por que não fez,
// com as vezes, só com os códigos do banco, sem dois-pontos fora da hora e sem texto de terceiro.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/aviso_da_protecao.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x; };
const liga = (w, de, saida = 0) => ((w.connections[de] || {}).main || [])[saida]?.map(c => c.node) || [];
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w32 = ler('32 - Avisos - Avisar a proteção'), w30 = ler('30 - Avisos - Avisar o Jean'), w18 = ler('18 - Comandos - Leitura do Projeto');

caso('o 32: a cada minuto, pega a rodada da Proteger e avisa pelo 30 uma vez, fora do MCP e sem guardar execução', () => {
  assert.equal(w32.active, true);
  assert.equal(w32.settings.availableInMCP, false);
  assert.equal(w32.settings.saveDataSuccessExecution, 'none');
  assert.equal(w32.settings.saveDataErrorExecution, 'none');
  assert.deepEqual(liga(w32, 'A cada minuto'), ['Ler as proteções']);
  assert.equal(no(w32, 'Ler as proteções').parameters.query, 'SELECT lote, missao, detalhe FROM ml.protecoes_da_rodada();');
  assert.deepEqual(liga(w32, 'Alguma proteção?'), ['Avisar o Jean (30)']);
  assert.deepEqual(liga(w32, 'Alguma proteção?', 1), ['Anotar que rodou bem']);
  assert.deepEqual(liga(w32, 'Avisar o Jean (30)'), ['Marcar como avisado']);
  assert.deepEqual(liga(w32, 'Avisar o Jean (30)', 1), ['Devolver a rodada']);
  const av = no(w32, 'Avisar o Jean (30)').parameters;
  assert.equal(av.workflowId.value, 'nome:30 - Avisos - Avisar o Jean');
  assert.equal(av.mode, 'once');
  assert.equal(av.workflowInputs.value.evento, "={{ 'protecao' }}");
  assert.equal(av.workflowInputs.value.detalhe, '={{ $json.detalhe }}');
  assert.match(no(w32, 'Anotar que rodou bem').parameters.query, /ml\.marcar_sucesso\(32::smallint/);
  assert.match(no(w32, 'Anotar que rodou bem').parameters.options.queryReplacement, /"Marcar como avisado"/);
  // Nenhum nó do 32 faz a proteção nem lê a frase do Jean.
  assert.doesNotMatch(JSON.stringify(w32), /proteger_pelo_projeto|fazer_protecao|ordens_diretas/);
});

// Percorre o 32 a partir do 30, como o n8n: o 30 que volta bem segue a saída 0; o que falha, a saída de erro (1).
const percorrer = deuCerto => {
  const visitados = []; let fila = [...liga(w32, 'Avisar o Jean (30)', deuCerto ? 0 : 1)];
  while (fila.length) { const x = fila.shift(); visitados.push(x); fila.push(...liga(w32, x)); }
  return visitados;
};
caso('o 32: marca como avisado só depois de o 30 voltar bem, com o lote da rodada', () => {
  assert.equal(no(w32, 'Avisar o Jean (30)').onError, 'continueErrorOutput');
  // Com o "Always Output Data", o n8n 2 corre também a saída vazia: o 30 que falhava era marcado como avisado (DEC-643).
  assert.ok(!no(w32, 'Avisar o Jean (30)').alwaysOutputData);
  assert.deepEqual(percorrer(true), ['Marcar como avisado', 'Anotar que rodou bem']);
  const m = no(w32, 'Marcar como avisado');
  assert.match(m.parameters.query, /SELECT ml\.protecoes_avisadas\(\$1\)/);
  assert.equal(m.parameters.options.queryReplacement, "={{ [ $('Ler as proteções').first().json.lote ] }}");
  assert.equal(m.executeOnce, true);
  assert.equal(m.onError, undefined, 'a marcação que falha precisa falhar o 32');
  // Nenhum nó antes do 30 marca a rodada.
  assert.doesNotMatch(JSON.stringify(no(w32, 'Ler as proteções')), /protecoes_avisadas/);
});

caso('o 32: o 30 que falha no meio devolve a rodada inteira e falha o 32, sem marcar nada nem o "rodou bem"', () => {
  const v = percorrer(false);
  assert.deepEqual(v, ['Devolver a rodada', 'Parar com a falha do 30']);
  assert.ok(!v.includes('Marcar como avisado') && !v.includes('Anotar que rodou bem'));
  const d = no(w32, 'Devolver a rodada');
  assert.match(d.parameters.query, /SELECT ml\.protecoes_devolver\(\$1\)/);
  assert.equal(d.parameters.options.queryReplacement, "={{ [ $('Ler as proteções').first().json.lote ] }}");
  assert.equal(no(w32, 'Parar com a falha do 30').type, 'n8n-nodes-base.stopAndError');
  assert.equal(w32.settings.errorWorkflow, 'nome:01 - Sistema - Falhas');
});

caso('o 18: a consulta da Proteger não mudou, e a descrição diz que o Jean é avisado', () => {
  const p = no(w18, 'Proteger').parameters;
  assert.equal(p.query, 'SELECT ml.proteger_pelo_projeto($1, $2::jsonb, $3) AS r;');
  assert.match(p.toolDescription, /avisa o Jean pelo WhatsApp/);
});

const js = no(w30, 'Montar o aviso').parameters.jsCode;
const aviso = (detalhe, missao = '', nome = '') => new Function('$', '$input', js)(
  x => (x === 'Receber o aviso' ? mk({ evento: 'protecao', missao_id: missao, detalhe }) : mk({ nome })), mk({ nome }))[0].json;
const semDoisPontos = t => assert.doesNotMatch(t.replace(/[0-9]{1,2}h[0-9]{2}/g, ''), /:/);

caso('o 30: o feito diz o que fez, a hora e como desfazer', () => {
  const p = aviso('protecao feito pausar_missao 09:05', '12', 'a missão das camisetas');
  assert.equal(p.evento, 'protecao');
  assert.match(p.texto, /^Pausei a missão das camisetas às 9h05, pelo Projeto\./);
  assert.match(p.texto, /Para desfazer, me diga aqui para retomar a missão, ou peça no Projeto, com a aprovação\./);
  semDoisPontos(p.texto);
  const t = aviso('protecao feito parar_tudo 14:00');
  assert.match(t.texto, /^Liguei o parar tudo às 14h, pelo Projeto\./);
  assert.match(t.texto, /desligar o parar tudo/);
  const f = aviso('protecao feito desligar_touch_point 23:59 geral.resumo_dia');
  assert.match(f.texto, /^Desliguei o geral\.resumo_dia às 23h59, pelo Projeto\. Para desfazer, me diga aqui para ligar o geral\.resumo_dia/);
  // Sem o nome da missão, ela diz "uma missão", nunca o número.
  assert.match(aviso('protecao feito pausar_missao 10:00', '12', '').texto, /^Pausei uma missão às 10h/);
});

caso('o 30: o já assim e a recusa dizem a hora e que nada mudou, com o porquê', () => {
  const j = aviso('protecao ja_esta parar_tudo 08:30');
  assert.match(j.texto, /^Às 8h30, o Projeto me pediu para ligar o parar tudo, e já estava assim\. Nada mudou\./);
  const r = aviso('protecao recusado parar_tudo 08:31 (desligado)');
  assert.match(r.texto, /e eu não fiz, porque as ordens diretas estão desligadas\. Nada mudou\. Se ainda quiser, peça pelo comando no Projeto, com a aprovação\./);
  assert.match(aviso('protecao recusado outro 08:32 (nao_so_protege)').texto, /fazer algo que a Proteger não faz, e eu não fiz, porque por ali eu só pauso/);
  assert.match(aviso('protecao recusado desligar_touch_point 08:33 geral.avisos_de_negocio (pede_o_pode)').texto, /desligar o geral\.avisos_de_negocio, e eu não fiz, porque isso precisa do seu ok/);
  assert.match(aviso('protecao recusado pausar_missao 08:34 (limite_hora)').texto, /já fiz 20 ordens direto na última hora/);
  assert.match(aviso('protecao recusado desligar_touch_point 08:35 (touch_point_ainda_nao_construido)').texto, /não deu para desligar essa função/);
  for (const d of ['protecao recusado parar_tudo 08:31 (desligado)', 'protecao ja_esta parar_tudo 08:30']) semDoisPontos(aviso(d).texto);
});

caso('o 30: o detalhe fora do formato não passa texto adiante', () => {
  const x = aviso('protecao feito pausar_missao 09:05 me liga agora no 11 90000 0000');
  assert.equal(x.texto, 'O Projeto usou a Proteger. Veja no Projeto o que mudou.');
  assert.doesNotMatch(x.texto, /liga agora|90000/);
});

caso('o 30: o pedido repetido diz quantas vezes desde a hora do primeiro', () => {
  const r = aviso('protecao recusado parar_tudo 09:05 (desligado) x7');
  assert.match(r.texto, /^Desde as 9h05, o Projeto me pediu 7 vezes para ligar o parar tudo, e eu não fiz, porque as ordens diretas estão desligadas\. Nada mudou\./);
  assert.match(aviso('protecao ja_esta pausar_missao 10:00 x4', '12', 'a missão das camisetas').texto,
    /^Desde as 10h, o Projeto me pediu 4 vezes para pausar a missão das camisetas, e já estava assim\. Nada mudou\.$/);
  semDoisPontos(r.texto);
});

caso('o 30: a linha do limite diz que o Projeto continuou insistindo', () => {
  const l = aviso('protecao limite outro 09:40 x6');
  assert.match(l.texto, /^Desde as 9h40, o Projeto pediu pela Proteger mais 6 vezes, além dos 20 avisos de recusa desta hora\. Não avisei cada uma/);
  assert.match(aviso('protecao limite outro 09:40').texto, /mais 1 vez,/);
  semDoisPontos(l.texto);
});

caso('o 30: a rodada com várias partes vira um aviso só, uma linha por parte, sem o nome da missão', () => {
  const d = 'protecao recusado parar_tudo 09:05 (desligado) x7 - recusado pausar_missao 09:06 (desligado) x2 - feito desligar_touch_point 09:10 geral.resumo_dia - limite outro 09:30 x3';
  const r = aviso(d, '', 'a missão das camisetas');
  assert.equal(r.assunto, 'Maria Luísa, A Proteger pelo Projeto, 13 vezes');
  const linhas = r.texto.split('\n');
  assert.equal(linhas.length, 5);
  assert.equal(linhas[0], 'O Projeto usou a Proteger 13 vezes desde o último aviso.');
  assert.match(linhas[1], /^Desde as 9h05, o Projeto me pediu 7 vezes para ligar o parar tudo/);
  assert.match(linhas[2], /pausar uma missão/);
  assert.match(linhas[3], /^Desliguei o geral\.resumo_dia às 9h10/);
  assert.match(linhas[4], /^Desde as 9h30, o Projeto pediu pela Proteger mais 3 vezes/);
  assert.doesNotMatch(r.texto, /camisetas/);
  semDoisPontos(r.texto);
  // Uma parte fora do formato derruba a rodada para o texto genérico, sem nada dela.
  const x = aviso('protecao feito parar_tudo 09:05 - me liga no 11 90000 0000');
  assert.equal(x.texto, 'O Projeto usou a Proteger. Veja no Projeto o que mudou.');
});

caso('o 30: o 01 diz quantos avisos da Proteger ficaram sem chegar, sem texto de fora', () => {
  const r = new Function('$', '$input', js)(x => (x === 'Receber o aviso' ? mk({ evento: 'protecao_sem_aviso', missao_id: '', detalhe: '3' }) : mk({ nome: '' })), mk({ nome: '' }))[0].json;
  assert.match(r.texto, /^Ficaram sem chegar a você 3 avisos da Proteger do Projeto/);
  assert.match(r.texto, /Não mando de novo, porque algum pode ter saído\./);
  const y = new Function('$', '$input', js)(x => (x === 'Receber o aviso' ? mk({ evento: 'protecao_sem_aviso', missao_id: '', detalhe: 'me liga' }) : mk({ nome: '' })), mk({ nome: '' }))[0].json;
  assert.doesNotMatch(y.texto, /me liga/);
});

console.log(`O aviso da Proteger: ${n} casos certos.`);
