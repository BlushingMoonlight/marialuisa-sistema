// As regras e o esquema de cada conjunto de testes (testes/papeis/, DEC-244, trava 63) são os mesmos que o workflow do
// papel manda à IA: este script roda o nó que monta o pedido no workflow de verdade, com dados inventados, e copia as
// regras e o esquema para o conjunto. Assim o 80 testa o modelo novo no pedido de produção, e nada fica para trás.
// - a Maria: o 21 numa conversa de prospecção (sem material, sem retorno, sem o fim da missão);
// - a Pesquisadora: o 70; a Supervisora: o 72; a Diretora: o 76 (a data e a verba da semana vão no contexto, DEC-330, e
//   o 80 monta as mesmas duas linhas com as do caso); a Revisora: as regras do juiz do 24, e o esquema do banco ("juiz"); a
//   Analista: o 83 (o caso num bloco marcado como dado, DEC-280).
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
    const r = rodar(wf('21'), 'Montar o pedido', { 'Receber o pedido': { modo: '' }, 'Ler o contexto': { c, materiais: [] }, 'Ler a supervisão': { s: {} } });
    return { regras: r.regras, esquema: JSON.parse(r.esquema), formato: 'conversa' };
  }
  if (papel === 'pesquisadora') {
    const r = rodar(wf('70'), 'Montar os pedidos', { 'Preparar a frente': { negocio: 'rxsync' } }, { leads: [{ lead_id: 1, nome: 'n', nicho: 'clinicas', cidade: 'c', links: [], dados: [] }],
      m: { modelo: 'm', empresa: 'openai' }, manual: 'M', verba: { ok: true } });
    return { regras: r.pedidos[0].regras, esquema: JSON.parse(r.pedidos[0].esquema), formato: 'empresa' };
  }
  if (papel === 'supervisora') {
    const r = rodar(wf('72'), 'Montar o pedido', { 'Ler o caso': { s: { conversa: [], motivos: [], manual: 'M' } } });
    return { regras: r.regras, esquema: JSON.parse(r.esquema), formato: 'supervisao' };
  }
  if (papel === 'diretora') {
    const r = rodar(wf('76'), 'Montar o pedido', {}, { precisa: { precisa: true, motivo: 'semana', semana: 6 }, m: { modelo: 'm', empresa: 'openai' },
      manual: 'M', verba: { ok: true }, cerca: { verba_mes: 150 }, hoje: '{hoje}', totais: [] });
    // A verba da semana e a data ficam no começo do contexto (DEC-330), fora das regras; o 80 monta as mesmas duas linhas.
    if (/35\.00|\{hoje\}/.test(r.regras)) throw new Error('a verba da semana ou a data voltaram às regras da Diretora no 76');
    const linhas76 = r.contexto.split('\n').slice(0, 2).join('\n');
    if (!/35\.00/.test(linhas76) || !/\{hoje\}/.test(linhas76)) throw new Error('a verba da semana da Diretora mudou de forma no 76');
    const t = { papel: 'diretora', troca: 1, hoje: '{hoje}', manual: 'M', conjunto: { formato: 'totais', regras: r.regras, esquema: {},
      casos: [{ id: 'diretora-01', entrada: { semana: 6, motivo: 'semana', cerca: { verba_mes: 150 } } }] } };
    const c80 = rodar(wf('80'), 'Montar os casos', { 'Ler a troca': { t } }).contexto;
    if (!c80.startsWith(linhas76 + '\n')) throw new Error('o 80 não monta a verba da semana e a data como o 76');
    return { regras: r.regras, esquema: JSON.parse(r.esquema), formato: 'totais' };
  }
  if (papel === 'analista') {
    const r = rodar(wf('83'), 'Montar o pedido', {}, { r: { analise: 1, caso: {} }, m: { modelo: 'm', empresa: 'openai' },
      manual: 'M', verba: { ok: true }, hoje: '{hoje}' });
    return { regras: r.regras, esquema: JSON.parse(r.esquema), formato: 'caso' };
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
  for (const papel of ['maria', 'pesquisadora', 'supervisora', 'diretora', 'revisora', 'analista']) {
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
