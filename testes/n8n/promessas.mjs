// Teste: a promessa vira pendência (DEC-527, trava 160). O 61 traz os avisos do banco; o 30 diz quem é, o que ela
// prometeu e desde quando; o pedido por e-mail leva o endereço e o texto pronto, sem mandar nada. E os manuais dizem que
// quem manda o e-mail é a equipe. Dados inventados. Roda na Action "Conferir n8n e SQL": node testes/n8n/promessas.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const js = no(ler('30 - Avisos - Avisar o Jean'), 'Montar o aviso').parameters.jsCode;
const aviso = (evento, detalhe) => new Function('$', '$input', js)(n => ({ 'Receber o aviso': mk({ evento, missao_id: '7', detalhe: JSON.stringify(detalhe) }) })[n],
  mk({ nome: 'o atendimento da RXSync', contexto: null }))[0].json;
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const pessoa = { contato: 5, nome: 'Fulana Inventada', final: '4321', marca: 'RXSync' };
const endereco = 'fulana.inventada@exemplo.com';
caso('o prazo que passou: quem é, a frase dela e desde quando', () => {
  const r = aviso('promessa_vencida', { ...pessoa, prometido: 'Vou confirmar com a equipe e te aviso.', desde: 'em 18/12', quantas: 1 });
  assert.match(r.texto, /^No atendimento da RXSync, a Fulana Inventada, do número terminado em 4321, espera uma resposta desde 18\/12\. Eu disse "Vou confirmar com a equipe e te aviso", e já passou de 1 dia útil\. Me diga o que responder/);
  assert.ok(!/mais de uma promessa/.test(r.texto));
  const d = aviso('promessa_vencida', { ...pessoa, prometido: 'Volto a falar com vocês no dia 18/01.', desde: 'em 28/12', quantas: 1, dia: '18/01' }).texto;
  assert.ok(/Eu disse "Volto a falar com vocês no dia 18\/01", e o prazo era 18\/01\. Me diga/.test(d) && !/1 dia útil/.test(d), 'o dia prometido: ' + d);
  assert.match(aviso('promessa_vencida', { ...pessoa, prometido: 'Já te retorno.', desde: 'hoje', quantas: 2 }).texto, /desde hoje\..*mais de uma promessa/);
});
caso('o pedido por e-mail: o endereço, o texto pronto, e nada mandado', () => {
  const r = aviso('promessa_email', { ...pessoa, email: endereco, pedido: 'proposta' });
  assert.match(r.texto, /pediu a proposta por e-mail, e eu disse que a equipe manda\. O endereço é fulana\.inventada@exemplo\.com/);
  assert.match(r.texto, /Assunto, "A proposta da RXSync"\. Texto, "Olá, Fulana Inventada\. Aqui é a equipe da RXSync\. Segue a proposta, como combinado na nossa conversa\. Se ficar alguma dúvida, é só responder este e-mail\."/);
  assert.match(r.texto, /Eu não mandei nada\. Para sair, abra o Projeto/);
  assert.ok(!/Jean/.test(r.texto) && !r.assunto.includes('@'), 'o nome do Jean no texto, ou o endereço no assunto');
  const s = aviso('promessa_email', { ...pessoa, marca: undefined, email: endereco });
  assert.ok(!/texto pronto/.test(s.texto) && /pediu para receber por e-mail/.test(s.texto), 'sem a marca, sem texto pronto: ' + s.texto);
  assert.match(aviso('promessa_email', { ...pessoa, email: 'não é "endereço' }).texto, /O endereço está na conversa\./);
});
caso('o 61 traz as promessas do banco pelo caminho do aviso, sem guardar execução', () => {
  const w = ler('61 - CRM - Retornos');
  assert.match(no(w, 'Quais promessas').parameters.query, /FROM ml\.promessas_a_avisar\(\) a;$/);
  // Num caminho só dela, o último (o mais baixo na tela roda por último): uma falha aqui não para os retornos.
  assert.ok(!/promessas/.test(no(w, 'Fechar os que acabaram').parameters.query), 'as promessas na consulta do fim dos retornos');
  const saidas = w.connections['De meia em meia hora'].main[0].map(x => x.node);
  assert.equal(saidas.at(-1), 'Quais promessas');
  assert.ok(saidas.slice(0, -1).every(x => no(w, x).position[1] < no(w, 'Quais promessas').position[1]), 'as promessas não são o último caminho');
  assert.deepEqual(w.connections['Quais promessas'].main[0].map(x => x.node), ['Avisar o Jean?']);
  for (const x of [w, ler('30 - Avisos - Avisar o Jean')]) assert.equal(x.settings.saveDataSuccessExecution + x.settings.saveDataErrorExecution, 'nonenone', 'o endereço ficaria na execução');
});
caso('os manuais: no WhatsApp ela não manda e-mail, a equipe manda', () => {
  for (const f of ['negocio_rxsync', 'negocio_avx', 'vendas']) {
    const t = fs.readFileSync(`manuais/${f}.md`, 'utf8').replace(/\s+/g, ' ');
    assert.match(t, /quem manda o e-mail é a equipe/i, f);
    assert.ok(!/Você não manda e-mail/.test(t), f + ' ainda diz só que ela não manda');
  }
  assert.match(fs.readFileSync('manuais/negocio_rxsync.md', 'utf8').replace(/\s+/g, ' '), /"passo pra equipe te mandar"/);
});
console.log(`As promessas: ${n} casos certos.`);
