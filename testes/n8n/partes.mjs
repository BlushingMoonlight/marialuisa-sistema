// Teste: a missão que acaba com alguém sem a primeira mensagem (DEC-195) e a janela que acaba com aberturas na fila
// (DEC-229). O 22 manda o "sem_receber" e o "abertura_adiada" ao 30, que diz quantos; no encerrar, a resposta do 17 diz quantos. Roda na Action "Conferir n8n e SQL" e no
// computador: node testes/n8n/partes.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const rodar = (js, $, $input) => new Function('$', '$input', js)($, $input);
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)'), w22 = ler('22 - Conversas - Enviar'), w30 = ler('30 - Avisos - Avisar o Jean');

caso('o 22 manda o "sem_receber" ao 30, com a missão e quantos', () => {
  assert.ok(w22.connections['Pegar a fila'].main[0].some(c => c.node === 'Ficou sem receber?'));
  assert.match(JSON.stringify(no(w22, 'Ficou sem receber?').parameters), /\['sem_receber', 'abertura_adiada', 'correcao', 'conferir_resposta'\]\.includes\(\$json\.acao\)/);
  assert.equal(w22.connections['Ficou sem receber?'].main[0][0].node, 'Avisar: sem receber');
  const v = no(w22, 'Avisar: sem receber').parameters.workflowInputs.value;
  assert.equal(v.evento, '={{ $json.acao }}'); assert.match(v.detalhe, /\$json\.motivo/); assert.match(v.missao_id, /missao_id/);
});
caso('o 30 diz quantos ficaram sem a primeira mensagem', () => {
  const js = no(w30, 'Montar o aviso').parameters.jsCode;
  const aviso = (e, nome) => rodar(js, x => ({ 'Receber o aviso': mk(e) })[x], mk({ nome }))[0].json;
  const a = aviso({ evento: 'sem_receber', missao_id: '5', detalhe: '1' }, 'a prospecção dos dentistas');
  assert.match(a.assunto, /Alguém ficou sem a primeira mensagem$/);
  assert.match(a.texto, /^Na prospecção dos dentistas, uma empresa ficou sem a primeira mensagem, porque a missão parou antes da vez dela\./);
  assert.match(aviso({ evento: 'sem_receber', missao_id: '5', detalhe: '3' }, '').texto, /^Numa missão, 3 empresas ficaram sem a primeira mensagem, porque a missão parou antes da vez delas\./);
});
caso('o 30 diz quantas aberturas ficaram para a próxima janela', () => {
  const js = no(w30, 'Montar o aviso').parameters.jsCode;
  const aviso = (e, nome) => rodar(js, x => ({ 'Receber o aviso': mk(e) })[x], mk({ nome }))[0].json;
  const a = aviso({ evento: 'abertura_adiada', missao_id: '5', detalhe: '1' }, 'a prospecção dos dentistas');
  assert.match(a.assunto, /Aberturas para a próxima janela$/);
  assert.match(a.texto, /^Na prospecção dos dentistas, uma empresa ficou para a próxima janela, porque a de hoje acabou antes da vez dela\. Ela sai no começo da próxima/);
  assert.match(aviso({ evento: 'abertura_adiada', missao_id: '5', detalhe: '2' }, '').texto, /^Numa missão, 2 empresas ficaram para a próxima janela/);
});
caso('o encerrar diz quantos ficaram sem a primeira mensagem', () => {
  const contar = r => rodar(no(w17, 'Contar ao Jean').parameters.jsCode,
    nome => ({ 'Ver o resultado': mk({ r }), 'Marcar o ponto': mk({ comando: '12', pedido: JSON.stringify({ acao: 'encerrar' }), descartadas: 0 }) })[nome],
    mk({ e: {} }))[0].json.texto;
  assert.equal(contar({ comando: 'pausar_missao', feito: true, sem_receber: 0 }), 'Encerrei a missão.');
  assert.equal(contar({ comando: 'pausar_missao', feito: true, sem_receber: 1 }), 'Encerrei a missão. Uma empresa ficou sem a primeira mensagem, porque a missão parou antes da vez.');
  assert.match(contar({ comando: 'pausar_missao', feito: true, sem_receber: 2 }), / 2 empresas ficaram sem/);
});
console.log(`As partes e a janela: ${n} casos certos.`);
