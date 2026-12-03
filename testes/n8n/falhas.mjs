// Teste: o 01, de hora em hora, avisa a falha que continua e a que voltou a funcionar (DEC-162) e os comandos demais
// numa hora (DEC-163), um aviso por linha que o banco devolve; o 30 tem o texto de cada um.
// Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/falhas.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const no = (w, nome) => w.nodes.find(x => x.name === nome);
const mk = o => ({ first: () => ({ json: o }) });
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w01 = ler('01 - Sistema - Falhas'), w30 = ler('30 - Avisos - Avisar o Jean');

caso('o 01 roda de hora em hora e manda ao 30 cada aviso que o banco devolve', () => {
  assert.equal(no(w01, 'De hora em hora').type, 'n8n-nodes-base.scheduleTrigger');
  assert.equal(w01.connections['De hora em hora'].main[0][0].node, 'Ver as falhas e os comandos');
  assert.match(no(w01, 'Ver as falhas e os comandos').parameters.query, /ml\.vigiar_falhas_e_comandos\(\)/);
  assert.equal(w01.connections['Ver as falhas e os comandos'].main[0][0].node, 'Avisar o Jean (de hora em hora)');
  const av = no(w01, 'Avisar o Jean (de hora em hora)');
  assert.equal(av.parameters.mode, 'each');
  assert.equal(av.parameters.workflowInputs.value.evento, '={{ $json.evento }}');
  assert.equal(av.onError, 'continueRegularOutput');
  // O gatilho de erro continua o mesmo.
  assert.equal(w01.connections['Receber o erro'].main[0][0].node, 'Montar a falha');
});
caso('o 30 tem os textos da falha que continua, da que voltou e dos comandos demais', () => {
  const js = no(w30, 'Montar o aviso').parameters.jsCode;
  const aviso = (evento, detalhe) => new Function('$', '$input', js)(nome => ({ 'Receber o aviso': mk({ evento, missao_id: '', detalhe }) })[nome], mk({ nome: null }))[0].json;
  assert.match(aviso('falha', '12 - Comandos - Pausar missão (Erro:500)').texto, /aviso de novo a cada 6 horas, e aviso quando voltar a funcionar/);
  assert.match(aviso('falha_continua', '12 - Comandos - Pausar missão (Erro:500) 3 vezes').texto, /^A falha continua \(12 - Comandos - Pausar missão \(Erro, 500\) 3 vezes\)\. Aviso de novo daqui a 6 horas/);
  assert.match(aviso('falha_voltou', '12 - Comandos - Pausar missão (Erro:500)').assunto, /Voltou a funcionar/);
  assert.match(aviso('falha_voltou', '12 - Comandos - Pausar missão (Erro:500)').texto, /^Sem a falha há 6 horas, dou como resolvida .*ainda não rodou de novo/);
  assert.match(aviso('comandos_demais', '23').texto, /Passaram de 20 comandos na última hora \(23\)/);
});
console.log(`As falhas e os comandos: ${n} casos certos.`);
