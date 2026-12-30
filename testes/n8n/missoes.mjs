// Teste: a prospecção sem manual é recusada e o 17 diz isso ao Jean (DEC-164); o 41, de hora em hora, pergunta
// "encerro?" da missão parada há 5 dias, e o 30 tem o texto (DEC-165).
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/missoes.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }) });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)'), w30 = ler('30 - Avisos - Avisar o Jean'), w41 = ler('41 - Parecer - Vigiar prazos');

caso('o 17 explica o sem_manual ao Jean', () => {
  assert.match(no(w17, 'Contar ao Jean').parameters.jsCode, /sem_manual: 'Esse negócio ainda não tem manual.*entra por PR/);
});
caso('o 41 pergunta ao banco as missões paradas e manda cada uma ao 30', () => {
  const ligados = w41.connections['De hora em hora'].main[0].map(c => c.node);
  assert.ok(ligados.includes('Ver os prazos') && ligados.includes('Ver as missões paradas'), ligados.join());
  assert.match(no(w41, 'Ver as missões paradas').parameters.query, /ml\.missoes_paradas\(\)/);
  assert.equal(w41.connections['Ver as missões paradas'].main[0][0].node, 'Perguntar se encerro (30)');
  const av = no(w41, 'Perguntar se encerro (30)');
  assert.equal(av.parameters.mode, 'each');
  assert.equal(av.onError, 'continueRegularOutput');
  assert.equal(av.parameters.workflowInputs.value.evento, "={{ 'missao_parada' }}");
  assert.equal(av.parameters.workflowInputs.value.missao_id, '={{ String($json.missao_id) }}');
});
caso('o 30 pergunta "encerro?" com o nome da missão e os dias parada', () => {
  const js = no(w30, 'Montar o aviso').parameters.jsCode;
  const aviso = (e, nome) => new Function('$', '$input', js)(x => ({ 'Receber o aviso': mk(e) })[x], mk({ nome }))[0].json;
  const a = aviso({ evento: 'missao_parada', missao_id: '12', detalhe: '6' }, 'o orçamento das camisetas');
  assert.match(a.assunto, /Encerro a missão\?$/);
  assert.match(a.texto, /^O orçamento das camisetas está sem movimento há 6 dias\. Encerro\? Se sim, me diga para encerrar, aqui ou no Projeto\. Se não, pergunto de novo daqui a 5 dias/);
  assert.match(aviso({ evento: 'missao_parada', missao_id: '12', detalhe: 'x' }, '').texto, /^Uma missão está sem movimento há 5 dias/);
});
console.log(`As missões: ${n} casos certos.`);
