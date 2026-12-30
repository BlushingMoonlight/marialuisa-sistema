// O recado com dia e hora marcados (DEC-568, trava 170): o 10 passa os campos novos ao banco, o 17 nunca manda na hora o que o Jean pediu para
// depois, o 22 olha os marcados antes da fila e o 30 diz por que um não saiu. Rode com: node testes/n8n/recado_marcado.mjs
import fs from 'node:fs';
import assert from 'node:assert/strict';
const ler = n => JSON.parse(fs.readFileSync(new URL('../../n8n/' + fs.readdirSync(new URL('../../n8n/', import.meta.url)).find(f => f.startsWith(n + ' ')), import.meta.url), 'utf8'));
const no = (w, n) => w.nodes.find(x => x.name === n);
const mk = json => ({ first: () => ({ json }), all: () => [{ json }], isExecuted: true });
let certos = 0;
const caso = (n, f) => { try { f(); certos++; } catch (e) { console.error('ERRO ' + n + ': ' + e.message); process.exitCode = 1; } };

caso('o 10 leva o quando, a opção e o cancelar, e chama a função que nunca manda na hora', () => {
  const w = ler('10');
  const f = new Function('$input', '$', no(w, 'Preparar o pedido').parameters.jsCode);
  const j = f(mk({ de: 'projeto', pedido: JSON.stringify({ briefing: { tipo_lote: 'recado', quando: '2027-01-05 09:00', so_se_nao_responder: true, cancelar_agendado: 3, outro: 1 }, contatos: [{ contato_id: 7 }], mensagem: 'Oi' }) }), () => ({ isExecuted: false }))[0].json;
  assert.deepEqual(j.briefing, { tipo_lote: 'recado', quando: '2027-01-05 09:00', so_se_nao_responder: true, cancelar_agendado: 3 });
  assert.match(no(w, 'Criar a missão').parameters.query, /SELECT ml\.criar_missao_ou_agendar\(/);
});
caso('o 17 recusa o recado com hora antes de guardar a ordem', () => {
  const c = no(ler('17'), 'Entender a ordem').parameters.jsCode, i = c.indexOf("'so_se_nao_responder', 'cancelar_agendado'].some");
  assert.ok(i > 0 && i < c.indexOf("pendente = 'criar_missao'"));
  assert.match(no(ler('17'), 'Montar o pedido').parameters.jsCode, /Nunca mande agora o que ele pediu para depois/);
});
caso('o 22 olha os marcados antes da fila', () => {
  const q = no(ler('22'), 'Pegar a fila').parameters.query;
  assert.ok(q.indexOf('ml.soltar_agendados()') > 0 && q.indexOf('ml.soltar_agendados()') < q.indexOf('ml.fila_para_enviar('));
});
caso('o 30 diz qual não saiu e por quê', () => {
  const f = new Function('$', '$input', '$env', no(ler('30'), 'Montar o aviso').parameters.jsCode);
  const e = { evento: 'conferir_resposta', missao_id: '', detalhe: 'recado_agendado Não mandei o recado marcado para Empresa 1, de terça, 05/01, às 9h30, porque a pessoa escreveu antes' };
  const t = JSON.stringify(f(n => n === 'Receber o aviso' ? mk(e) : mk({}), mk({}), {}));
  assert.match(t, /Um recado marcado não saiu/);
  assert.match(t, /de terça, 05\/01, às 9h30, porque a pessoa escreveu antes\. Se ainda quiser mandar, me peça outro pelo Projeto\./);
  assert.doesNotMatch(t, /recado_agendado/);
});
if (!process.exitCode) console.log(certos + ' casos certos.');
