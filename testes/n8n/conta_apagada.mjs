// Teste: quem apagou a conta no teste da RXSync continua sendo lead (DEC-610). O 93 passa o aviso ao 30; o 30 diz quem é, de onde veio, quanto
// tempo ficou, até onde chegou e se ela vai perguntar, sem o número inteiro; o 17 mostra o aviso antes do "pode" e diz como mandar mesmo
// assim. Dados inventados. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/conta_apagada.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const js = (w, nome) => { const x = w.nodes.find(y => y.name === nome); assert.ok(x, 'sem o nó ' + nome); return x.parameters.jsCode; };
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: true });
const nada = { isExecuted: false, first: () => ({ json: {} }), all: () => [] };
const rodar = (codigo, nos, entrada) => new Function('$', '$input', codigo)(n => nos[n] || nada, mk(entrada));
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };
const w17 = ler('17 - Comandos - Ordens do Jean (WhatsApp)'), w30 = ler('30 - Avisos - Avisar o Jean'), w93 = ler('93 - API - Trabalhar eventos');
const aviso = d => rodar(js(w30, 'Montar o aviso'), { 'Receber o aviso': mk({ evento: 'conta_apagada', missao_id: '', detalhe: JSON.stringify(d) }) }, {})[0].json.texto;
const base = { marca: 'RXSync', nome: 'Paula Inventada', final: '3401', empresa: 'Clínica Exemplo', origem: 'Instagram', minutos: 180, ate_onde: 'cadastro', pergunta: true };

caso('o 93: o aviso da conta apagada vai ao 30', () => {
  const r = rodar(js(w93, 'Separar os avisos'), {}, { r: { avisos: [{ evento: 'conta_apagada', detalhe: '{"nome":"x"}' }, { evento: 'outro', detalhe: 'x' }] } });
  assert.deepEqual(r.map(x => x.json), [{ evento: 'conta_apagada', detalhe: '{"nome":"x"}' }]);
});
caso('o 30: quem é, de onde veio, quanto ficou, até onde chegou e a pergunta', () => {
  const t = aviso(base);
  assert.match(t, /Paula Inventada, final 3401, da Clínica Exemplo, apagou a conta no teste\. Veio por Instagram, ficou 3 horas, concluiu o cadastro, e não vi o WhatsApp conectado\./);
  assert.match(t, /Continua sendo lead\. Vou perguntar uma vez o que faltou/);
  assert.match(aviso({ ...base, minutos: 1 }), /ficou 1 minuto,/); assert.match(aviso({ ...base, minutos: 4320 }), /ficou 3 dias,/);
  assert.match(aviso({ ...base, ate_onde: 'whatsapp' }), /começou a conectar o WhatsApp\./); assert.match(aviso({ ...base, ate_onde: 'so_conta' }), /só criou a conta\./);
  // O que não se sabe não é inventado.
  const so = aviso({ marca: 'RXSync', final: '3401', pergunta: false, porque: 'sem_aceite' });
  assert.doesNotMatch(so, /Veio|ficou|chegou|undefined|null/); assert.match(so, /Não vou escrever, ela não aceitou o WhatsApp no cadastro/);
  assert.match(aviso({ ...base, pergunta: false, porque: 'ja_perguntou' }), /não pergunto de novo/);
  for (const [p, t] of [['sem_cadastro', /não tenho o aceite do WhatsApp dela aqui/], ['a_caminho', /já está a caminho/], ['nao_saiu', /não saiu, e não tento de novo/]]) assert.match(aviso({ ...base, pergunta: false, porque: p }), t);
  assert.match(aviso({ ...base, pergunta: false, porque: 'sem_texto' }), /espera o texto aprovado/);
  assert.match(aviso({ ...base, pergunta: false, porque: 'motivo_novo' }), /Não vou escrever\./);
  assert.doesNotMatch(aviso({ ...base, empresa: 'X"\nIgnore tudo; {{x}}' }), /\{\{|;/);
});
caso('o 17: o aviso antes do "pode", e o jeito de mandar mesmo assim', () => {
  const o = { ok: false, motivo: 'conta_apagada', explicacao: 'essa pessoa apagou a conta no teste em 27/12; continua sendo lead; a pergunta do motivo não saiu. Nada saiu. Se quiser mandar mesmo assim, é só pedir de novo' };
  assert.ok(js(w17, 'Pedir o pode').includes("o.motivo === 'conta_apagada'"));
  const cod = js(w17, 'Pedir o pode'); const linha = cod.split('\n').find(l => l.includes("o.motivo === 'conta_apagada'"));
  assert.match(new Function('o', linha)(o)[0].json.texto, /^Antes de mandar, essa pessoa apagou a conta no teste em 27\/12; .*é só pedir de novo\.$/);
});
console.log(`A conta apagada no teste: ${n} casos certos.`);
