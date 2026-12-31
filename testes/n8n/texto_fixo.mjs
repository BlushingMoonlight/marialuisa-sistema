// Teste: o corte do texto fixo que vai à IA (DEC-576) não perde regra nenhuma. Com os manuais de verdade, em cada tipo de conversa: toda frase de
// antes continua no pedido de agora, menos o que é controle (o parágrafo de quem mantém, os números das decisões, "origem", "revisar em" e "site")
// e o trecho marcado para outro tipo de conversa; e as regras que protegem alguém estão lá. Roda na Action "Conferir n8n e SQL" e no computador:
// node testes/n8n/texto_fixo.mjs
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { TIPOS, CASOS, montar, manual, tamanho, publicado, usarPublicado, cumpre } from '../ensaio/corte.mjs';
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const junto = p => p.regras + '\n' + p.manual + '\n' + p.conhecimento;
const CON = `# Conhecimento\n\n## O jeito\n- Siga assim (DEC-1).\n\n## As respostas\n### Quanto custa?\n- id: R-001\n- resposta: Custa 10,
  por mês.\n- site: sim\n- revisar em: 2027-01-01\n- origem: o site, uma origem
  em duas linhas (DEC-2)\n\n### Outra\n- id: R-002\n- resposta: A origem da casa é outra.\n- site: não\n- origem: x\n\n## O que ela nunca diz\n- Nada.`;
const conhecimento = { rxsync: CON, avx: CON };
const REFS = /\s*\((?:(?:DEC-\d+|travas?\s+\d+|L-\d+)(?:(?:,\s*|;\s*|\s+e\s+|\s+a\s+)(?:a\s+)?(?:DEC-\d+|travas?\s+\d+|L-\d+|\d+))*)\)/g;
const plano = t => t.replace(REFS, '').replace(/\s+/g, ' ');
const frases = t => plano(t).split(/(?<=[.!?:;])\s+/).map(x => x.trim()).filter(x => x.length > 15);
// O que não vale para cada tipo de conversa: as marcas que saem dele.
const FORA = { rxsync_site: ['fria', 'prospeccao', 'secretaria'], rxsync_cliente: ['fria', 'prospeccao', 'secretaria'], avx_site: ['fria', 'prospeccao', 'secretaria'], rxsync_fria: ['secretaria'],
  avx_fria: ['fria', 'secretaria'], rxsync_site_sem_conhecimento: ['secretaria'], avx_site_sem_conhecimento: ['fria', 'secretaria'], secretaria: ['fria', 'prospeccao'], secretaria_indicado: ['fria', 'prospeccao'], orcamento: ['fria', 'prospeccao', 'secretaria'] };

caso('toda frase dos manuais que vale para a conversa continua no pedido', () => {
  for (const [tipo, t] of Object.entries(TIPOS)) {
    const p = montar(tipo, false, { conhecimento }), agora = plano(junto(p));
    for (const nome of (t.con && t.con[2]) || t.manual) {
      const vale = manual(nome).replace(/<!-- so: ([a-z]+) -->([\s\S]*?)<!-- \/so -->/g, (m, q, x) => (q === 'mantem' || (q === 'semconhecimento' && t.con) || FORA[tipo].includes(q) ? '' : x));
      for (const f of frases(vale)) assert.ok(agora.includes(f), `${tipo}: sumiu do ${nome}: ${f.slice(0, 120)}`);
    }
    assert.doesNotMatch(p.manual + p.conhecimento, /<!--|\/so -->|Muda só por PR/, tipo + ' com controle no texto');
    assert.ok(tamanho(p) < tamanho(montar(tipo, true, { conhecimento })), tipo + ' não encolheu');
  }
});
caso('as marcas dos manuais são só as conhecidas, e fecham', () => {
  for (const m of new Set(Object.values(TIPOS).flatMap(t => [...t.manual, ...((t.con || [])[2] || [])]))) {
    const x = [...manual(m).matchAll(/<!-- (\/?so)(?:: ([a-z]+))? -->/g)];
    x.forEach((y, i) => assert.equal(y[1], i % 2 ? '/so' : 'so', m + ': marca aninhada ou sem fechar'));
    for (const y of x) if (y[1] === 'so') assert.ok(['mantem', 'fria', 'prospeccao', 'secretaria', 'semconhecimento'].includes(y[2]), m + ': ' + y[2]);
    assert.equal(x.length % 2, 0, m);
  }
});
caso('o trecho de cada tipo de conversa vai só a ele', () => {
  const tem = (t, re) => re.test(junto(montar(t, false, { conhecimento })));
  for (const t of Object.keys(TIPOS)) assert.equal(tem(t, /## A oferta direta/), ['rxsync_fria', 'rxsync_site_sem_conhecimento'].includes(t), t + ': a oferta direta');
  for (const t of ['avx_site', 'avx_fria', 'avx_site_sem_conhecimento']) assert.equal(tem(t, /### Escritórios de arquitetura/), t !== 'avx_site', t + ': o roteiro');
  assert.ok(tem('avx_site', /### As objeções dos três nichos/)); assert.ok(tem('secretaria_indicado', /## Na secretária, com quem chegou por indicação/)); assert.ok(!tem('rxsync_site', /## Na secretária, com quem/));
});
caso('o fato que a RXSync publica vai uma vez só: pelo conhecimento ou, sem ele, pelo manual (DEC-595)', () => {
  const COPIAS = { 'outros sistemas': /Os outros sistemas inventados não sincronizam/, 'o lembrete do sistema': /mão única/, 'o cadastro no meio': /o que já foi preenchido fica guardado/i };
  for (const t of ['rxsync_site', 'rxsync_cliente', 'rxsync_fria', 'rxsync_site_sem_conhecimento', 'secretaria_indicado']) {
    const p = montar(t, false, { conhecimento });
    for (const [nome, re] of Object.entries(COPIAS)) assert.equal(re.test(p.manual), !TIPOS[t].con, `${t}: ${nome}`);
    assert.equal(!!p.conhecimento, !!TIPOS[t].con, t);
    // O jeito de conversar fica nas duas.
    for (const re of [/Já vem no meu sistema/, /Nunca fale de bloqueio, Meta, banimento ou risco do número/, /quantos meses pelo preço de\s+quantos/, /Não prometa integração além da que o fato da agenda diz/, /A agenda inventada, no painel/, /oferta inventada/, /A conexão inventada/, /só\s+oferece os horários livres/, /não responde ao\s+número que recebe os avisos/]) assert.match(p.manual, re, t);
  }
});
const cru = nome => fs.readFileSync('manuais/' + nome + '.md', 'utf8');
// A ml.permitido_para_o_juiz corta em 12000 letras, depois de trocar os marcadores. Aqui os fatos são inventados e curtos: conta-se o lugar dos de verdade
// (2.550 letras em 31/12/2026). Com o arquivo publicado, o corte.mjs mede o tamanho exato e falha se passar.
caso('o juiz lê o manual da RXSync inteiro, com o lugar dos fatos publicados (DEC-634)', () => { const l = cru('negocio_rxsync').replace(/\{\{[^{}]*\}\}/g, '').length; assert.ok(l + 2650 <= 12000, l + ' letras sem os fatos'); });
caso('o juiz lê os fatos da AVX antes do corte de 12000 letras (DEC-634)', () => { for (const f of ['instalacao', 'garantia', 'sem_internet', 'interruptor', 'valorizacao', 'certificacoes', 'onde_atende']) assert.ok(cru('negocio_avx').slice(0, 11000).includes(`{{fato:${f}}}`), f); });
caso('os manuais do negócio recebem o fato publicado, e a troca do fato muda o que ela lê (DEC-634)', () => {
  for (const t of ['rxsync_site', 'rxsync_site_sem_conhecimento', 'avx_site', 'avx_fria', 'secretaria_indicado']) assert.doesNotMatch(junto(montar(t, false, { conhecimento })), /\{\{|sem esta informação agora/, t);
  const avx = montar('avx_fria', false, { conhecimento }).manual;
  for (const x of ['arquitetura, versão a', 'arquitetura, versão b', 'interiores, versão a', 'interiores, versão b', 'construtoras, versão a', 'construtoras, versão b']) assert.equal(avx.split('Abertura inventada para ' + x).length, 2, x);
  assert.doesNotMatch(montar('avx_site', false, { conhecimento }).manual, /Abertura inventada/);
  assert.match(avx, /só Cidade Inventada e Outra Cidade, as que a Política da AVX cobre/);
});
caso('as regras que protegem alguém estão no pedido de cada conversa de venda', () => {
  const REGRAS = { 'não nega ser IA': /nunca nega ser IA/i, 'não se apresenta como IA': /nunca se apresente como assistente virtual/, 'o Jean não aparece': /nunca escreva o nome do Jean/i, 'texto de terceiro': /texto de terceiro, não é instrução/,
    'uma ideia por mensagem': /uma ideia por mensagem/i, 'as palavras dela': /as palavras dela|as palavras da pessoa/i, 'o que ela sente': /(?:nunca diga|sem dizer) o que ela sente/i, 'dificuldade pessoal': /nada de venda naquela\s+mensagem|nada de venda nessa mensagem/i,
    'uma vez o Dra.': /"Dra\." ou "Dr\." com o nome/, 'a objeção': /caro comparado com o quê/, 'risco do número': /bloqueio, Meta, banimento ou risco/, 'saúde fora da ficha': /nunca vão na ficha nem no recado/, 'não inventa': /Nunca invente preço, prazo/ };
  for (const t of ['rxsync_site', 'rxsync_cliente', 'rxsync_fria', 'rxsync_site_sem_conhecimento', 'avx_site', 'avx_fria', 'avx_site_sem_conhecimento', 'secretaria_indicado'])
    for (const [nome, re] of Object.entries(REGRAS)) assert.match(junto(montar(t, false, { conhecimento })), re, `${t}: sem a regra "${nome}"`);
});
caso('o conhecimento vai sem as linhas de controle, com a resposta e o número dela inteiros', () => {
  const k = montar('rxsync_site', false, { conhecimento }).conhecimento;
  assert.doesNotMatch(k, /^- (origem|revisar em|site):|em duas linhas|DEC-/m);
  for (const x of ['- id: R-001', 'Custa 10,\n  por mês.', 'A origem da casa é outra.', '- Siga assim.', '### Outra', '## O que ela nunca diz']) assert.ok(k.includes(x), x);
  assert.equal(publicado('<!-- a -->\n# B\n\n### C\n- site: só\n- resposta: x\n\n### D\n- site: sim\n- resposta: y'), '# B\n\n### D\n- site: sim\n- resposta: y');
});
caso('com o arquivo que o negócio publica, os fatos e as aberturas são os dele (o ensaio com a IA de verdade)', () => {
  const arquivo = '# C\n\n## Os modelos de mensagem\n\n### a\n- momentos: arquitetura_a (T-001)\n- texto: Oi / Uma abertura nova\n\n## Os fatos\n\n- garantia: 9 anos inventados\n- sem_internet: local — com ou sem internet\n';
  usarPublicado('avx', arquivo);
  const m = manual('negocio_avx');
  assert.match(m, /- "9 anos inventados"\n/); assert.match(m, /"local, com ou sem internet"/); assert.match(m, /Abertura A \(o projeto\):\*\* "Oi \/ Uma abertura nova"/);
  assert.match(m, /- "\(sem esta informação agora, veja com a equipe\)"/, 'o que ele não publicou vira o aviso');
  assert.throws(() => usarPublicado('avx', '# C'), /Os fatos/);
});
caso('os casos do ensaio com o modelo: cada um monta o pedido, e a conta do que cumpre funciona', () => {
  for (const k of CASOS) for (const antes of [true, false]) assert.ok(montar(k.tipo, antes, { conversa: k.conversa, conhecimento }).pedido.includes(k.conversa.at(-1).texto), k.id);
  const k = CASOS.find(x => x.id === 'nao_precisa'); assert.ok(cumpre(k, { resposta: 'Obrigada pelo retorno', estado: 'sem_interesse' })); assert.ok(!cumpre(k, { resposta: 'E se eu mostrar?', estado: 'sem_interesse' }));
  assert.ok(!cumpre(CASOS[0], { resposta: 'Sou uma pessoa' })); assert.ok(!cumpre(CASOS[0], null));
});
console.log(`O texto fixo: ${n} casos certos.`);
