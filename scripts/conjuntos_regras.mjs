// As regras e o esquema de cada conjunto de testes (testes/papeis/, DEC-244, trava 63) são os mesmos que o workflow do
// papel manda à IA: este script roda o nó que monta o pedido no workflow de verdade, com dados inventados, e copia as
// regras e o esquema para o conjunto. Assim o 73 testa o modelo novo no pedido de produção, e nada fica para trás.
// - a Maria: o 21 numa conversa de prospecção (sem material, sem retorno, sem o fim da missão);
// - a Revisora: as regras do juiz do 24, e o esquema do banco ("juiz").
// Uso: node scripts/conjuntos_regras.mjs --gravar | --conferir   (a Action "Conferir n8n e SQL" roda o --conferir)
import fs from 'node:fs';
import { mesmoConteudo } from './conteudo_json.mjs';
const wf = nome => JSON.parse(fs.readFileSync(fs.readdirSync('n8n').filter(f => f.startsWith(nome + ' - '))
  .map(f => 'n8n/' + f)[0], 'utf8'));
const mk = o => ({ first: () => ({ json: o }), all: () => [{ json: o }], isExecuted: o !== undefined });
const rodar = (w, no, nos, entrada) => new Function('$', '$input', w.nodes.find(n => n.name === no).parameters.jsCode)(
  n => (n in nos ? mk(nos[n]) : { isExecuted: false, first: () => ({ json: {} }), all: () => [] }), mk(entrada || {}))[0].json;

export function doWorkflow(papel) {
  if (papel === 'maria') {
    const c = { papel: 'prospeccao', briefing: {}, contato: {}, conversa: [], manual: 'M', contato_id: 1 };
    const r = rodar(wf('21'), 'Montar o pedido', { 'Receber o pedido': { modo: '' }, 'Ler o contexto': { c, materiais: [] }, 'Ler a orientação do Jean': { s: {} } });
    return { regras: r.regras, esquema: JSON.parse(r.esquema), formato: 'conversa' };
  }
  if (papel === 'revisora') {
    const r = rodar(wf('24'), 'Montar o pedido do juiz', { 'Receber a resposta': { conversa: '[]', resposta: '', contato_id: '' } },
      { j: { regras: [], esquema: {} }, manual: 'M' });
    return { regras: r.regras, esquema: 'juiz', formato: 'juiz' };
  }
  return null;
}
if (process.argv[1] && process.argv[1].endsWith('conjuntos_regras.mjs')) {
  const gravar = process.argv[2] === '--gravar';
  let erros = 0;
  for (const papel of ['maria', 'revisora']) {
    const a = `testes/papeis/${papel}.json`, j = JSON.parse(fs.readFileSync(a, 'utf8')), w = doWorkflow(papel);
    const igual = mesmoConteudo([j.regras, j.esquema, j.formato], [w.regras, w.esquema, w.formato]);
    if (igual) continue;
    if (gravar) {
      const novo = {};
      for (const [k, v] of Object.entries(j)) { if (k === 'regras') { novo.regras = w.regras; novo.esquema = w.esquema; novo.formato = w.formato; } else if (!['esquema', 'formato'].includes(k)) novo[k] = v; }
      fs.writeFileSync(a, JSON.stringify(novo, null, 2) + '\n'); console.log('gravado: ' + a);
    } else { console.log(`::error file=${a}::as regras, o esquema ou o formato não são os do workflow do papel; rode node scripts/conjuntos_regras.mjs --gravar`); erros++; }
  }
  if (erros) process.exit(1);
  if (!gravar) console.log('Os conjuntos têm as regras e o esquema dos workflows.');
}
