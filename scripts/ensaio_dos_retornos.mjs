// O workflow 87, o ensaio do 2º e do 3º retorno com a IA de verdade (DEC-604), montado daqui: os nós de código levam a cópia exata do código do 21 (o
// pedido, o acabamento e a conferência da conversa) e os casos inventados do testes/ensaio/retornos_casos.mjs. Mudou um dos dois: --gravar.
// Uso: node scripts/ensaio_dos_retornos.mjs --gravar | --conferir   (o testes/n8n/ensaio_dos_retornos.mjs confere na CI)
// Para apagar depois: tire do repositório o n8n/87, este arquivo, o teste dele e as exceções do 87 em regras_n8n.mjs, conferir_n8n.mjs e fronteira.json; o Merge arquiva o 87.
import fs from 'node:fs'; import path from 'node:path'; import { fileURLToPath } from 'node:url';
import { mesmoConteudo } from './conteudo_json.mjs';
import { CONSULTA_DO_ENSAIO } from './regras_n8n.mjs';
const RAIZ = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
export const ARQUIVO = path.join(RAIZ, 'n8n', '87 - Empresa - Ensaiar os retornos.json');
const w21 = () => JSON.parse(fs.readFileSync(path.join(RAIZ, 'n8n', '21 - Conversas - Responder.json'), 'utf8'));
// O $ do 21 vira um parâmetro: no 87, os nós que ele lê são os do caso inventado.
export const copiaDo21 = (w, nome) => w.nodes.find(n => n.name === nome).parameters.jsCode.replace(/\$\((?=['"])/g, 'no21(');
const funcao = (w, nome, no, extra = '') => `const ${nome} = (no21, $input${extra}) => {\n${copiaDo21(w, no)}\n};\n`;
const casos = () => fs.readFileSync(path.join(RAIZ, 'testes', 'ensaio', 'retornos_casos.mjs'), 'utf8').replace(/^export /gm, '');

const MONTAR = `// Os pedidos, um por texto: na primeira passagem, o 2º retorno dos 5 casos, 3 vezes cada; na segunda, o 3º, em cima do 2º que saiu (DEC-604).
// O teto: 15 pedidos por passagem, duas passagens, 30 no total; cada pedido até 130.000 letras, e a resposta até o limite do 06.
const db = $('Ler os manuais').first().json;
// O conhecimento como a ml.conhecimento_da_conversa manda: sem os modelos de mensagem e com o preço no lugar do marcador.
let texto = '\\n' + String(db.arquivo || '');
const ini = texto.indexOf('\\n## Os modelos de mensagem');
if (ini >= 0) { const resto = texto.slice(ini + 1), fim = resto.indexOf('\\n## '); texto = texto.slice(0, ini) + (fim >= 0 ? resto.slice(fim) : ''); }
for (const [k, v] of Object.entries(db.precos || {})) texto = texto.split('{' + '{preco:' + k + '}}').join(v);
const banco = { manuais: db.manuais, conhecimento: { commit: db.commit, texto: texto.replace(/^\\n+|\\n+$/g, '') }, como_chegou: db.como_chegou === true };
const segundos = $input.all().map(i => i.json || {}).filter(x => x.numero === 2 && x.texto);
const lista = segundos.length ? segundos.map(x => ({ k: CASOS.find(k => k.id === x.caso), volta: x.volta, numero: 3, segundo: x.texto }))
  : CASOS.flatMap(k => [1, 2, 3].map(volta => ({ k, volta, numero: 2, segundo: '' })));
return lista.slice(0, 15).map(({ k, volta, numero, segundo }) => {
  const { conversa, nos } = nosDoRetorno(k, numero, segundo, banco);
  const p = montarDo21(lerNo(nos), {}, relogio(QUANDO[numero]))[0].json;
  if (JSON.stringify(p).length > 130000) throw new Error('pedido_grande_demais');
  return { json: { caso: k.id, volta, numero, conversa, nos: { 'Ler o contexto': { c: { ...nos['Ler o contexto'].c, manual: '' } } }, regras: p.regras, manual: p.manual, conhecimento: p.conhecimento,
    regras_da_conversa: p.regras_da_conversa, contexto: p.contexto, pedido: p.pedido, esquema: p.esquema } };
});
`;
const CONFERIR = `// O texto como sairia (o acabamento do tom e a conferência da conversa, do 21) e o que dá para conferir nele. Se o assunto é mesmo outro, só lendo.
const pedidos = $('Montar os pedidos').all(0, $runIndex).map(i => i.json);
const precos = Object.values($('Ler os manuais').first().json.precos || {});
const porPedido = new Map();
$input.all().forEach((it, i) => {
  const pi = Array.isArray(it.pairedItem) ? it.pairedItem[0] : it.pairedItem;
  const k = typeof pi === 'number' ? pi : (pi && typeof pi.item === 'number') ? pi.item : i;
  if (!porPedido.has(k)) porPedido.set(k, it.json || {});
});
const itens = pedidos.map((p, i) => {
  const r = porPedido.get(i) || {}, base = { caso: p.caso, volta: p.volta, numero: p.numero, modelo: String(r.modelo || ''), custo_reais: Number(r.custo_reais) || 0 };
  if (r.ok !== true || !r.r) return { ...base, texto: '', defeitos: ['sem resposta da IA: ' + String(r.motivo || 'falhou')] };
  const nos = lerNo(p.nos), depois = $x => ({ first: () => ({ json: $x }) });
  const texto = String(conferirDo21(nos, depois(acabarDo21(nos, depois({ r: r.r }))[0].json))[0].json.r.resposta || '');
  const d = defeitos(texto, p.numero, p.conversa, precos);
  if (r.r.estado && r.r.estado !== 'respondeu') d.push('estado ' + r.r.estado);
  return { ...base, texto, defeitos: d };
});
// O 3º só com algum 2º escrito, e só se a primeira passagem custou o esperado.
const custo = itens.reduce((a, x) => a + x.custo_reais, 0);
const seguir = pedidos.length > 0 && pedidos[0].numero === 2 && custo <= 12 && itens.some(x => x.texto);
return itens.map(json => ({ json: { ...json, seguir } }));
`;
const RESULTADO = `// O resultado, num item só, para ler na execução: os textos, os defeitos e o custo.
const feito = $('Conferir os textos').isExecuted;
let textos = [];
if (feito) for (const passagem of [0, 1]) { try { textos = textos.concat($('Conferir os textos').all(0, passagem).map(i => i.json)); } catch (e) { /* a segunda passagem não rodou */ } }
const motivo = String($('Ler os manuais').first().json.motivo || '');
return [{ json: { ok: feito && textos.some(x => x.numero === 3), motivo: feito ? '' : motivo || 'nao_rodou', chamadas: textos.length, custo_reais: Math.round(textos.reduce((a, x) => a + x.custo_reais, 0) * 10000) / 10000,
  modelos: [...new Set(textos.map(x => x.modelo).filter(Boolean))], com_defeito: textos.filter(x => x.defeitos.length).length,
  textos: textos.map(x => x.caso + ', ' + x.volta + 'ª volta, ' + x.numero + 'º' + (x.defeitos.length ? ' [' + x.defeitos.join('; ') + ']' : '') + ': ' + (x.texto || '(vazia)').replace(/\\s*\\n+\\s*/g, ' / ')).sort() } }];
`;
const NOTA = `## Ensaiar os retornos (87)

O ensaio do 2º e do 3º retorno da venda da RXSync com a IA de verdade (DEC-604), só com 5 conversas inventadas. Fica desligado: não tem horário nem endereço, e só roda à mão (execute_workflow, no modo manual).

1. Lê os manuais, o conhecimento e a verba, com uma consulta fixa. Com o parar tudo, a IA na reserva ou parada, ou menos de R$ 25 livres no teto do dia ou do mês, não chama nada.
2. Monta o pedido com o código do 21 e chama o 06, sem contato: até 15 textos do 2º e 15 do 3º, e nunca mais de 30. O gasto conta no teto dela, como teste.
3. "Montar o resultado" traz os textos, os defeitos e o custo.

Não manda mensagem, não lê nem grava contato. Guarda a execução, porque tudo aqui é inventado. Gerado pelo scripts/ensaio_dos_retornos.mjs: não edite aqui.`;

export function montar87() {
  const w = w21(), chamada = JSON.parse(JSON.stringify(w.nodes.find(n => n.name === 'Perguntar à IA (06)')));
  const no = (n, name, type, typeVersion, x, y, parameters, mais = {}) => ({ parameters, id: `87000000-0000-4000-8000-00000000000${n}`, name, type: 'n8n-nodes-base.' + type, typeVersion, position: [x, y], ...mais });
  const se = (n, id, esquerda) => ({ conditions: { options: { caseSensitive: true, leftValue: '', typeValidation: 'loose', version: 2 },
    conditions: [{ id: `87000000-0000-4000-8000-0000000000${id}`, leftValue: esquerda, rightValue: '', operator: { type: 'boolean', operation: 'true', singleValue: true } }], combinator: 'and' }, options: {} });
  const campos = ['regras', 'manual', 'conhecimento', 'regras_da_conversa', 'contexto', 'pedido', 'esquema'];
  const valor = { ...Object.fromEntries(campos.map(c => [c, `={{ $json.${c} }}`])), imagem: '', imagem_tipo: '', imagens: '[]', contato_id: '', papel: 'maria', troca: '0' };
  const p06 = { ...chamada.parameters, mode: 'each', workflowInputs: { ...chamada.parameters.workflowInputs, value: valor,
    schema: Object.keys(valor).map(id => ({ id, displayName: id, required: false, defaultMatch: false, display: true, canBeUsedToMatch: true, type: 'string' })) } };
  const banco = w.nodes.find(n => n.name === 'Ler o contexto').credentials, liga = (...a) => a.map(node => ({ node, type: 'main', index: 0 }));
  return { id: 'EnsaioRetornos87', name: '87 - Empresa - Ensaiar os retornos', active: false,
    nodes: [
      no(1, 'Leia-me', 'stickyNote', 1, -300, -420, { width: 640, height: 400, content: NOTA }),
      no(2, 'Começar o ensaio', 'manualTrigger', 1, 0, 0, {}),
      no(3, 'Ler os manuais', 'postgres', 2.6, 220, 0, { operation: 'executeQuery', query: CONSULTA_DO_ENSAIO, options: {} }, { credentials: banco }),
      no(4, 'Pode ensaiar?', 'if', 2.2, 440, 0, se(4, 41, "={{ $json.motivo === '' }}")),
      no(5, 'Montar os pedidos', 'code', 2, 660, -100, { jsCode: funcao(w, 'montarDo21', 'Montar o pedido', ', Date') + casos() + MONTAR }),
      no(6, 'Perguntar à IA (06)', 'executeWorkflow', chamada.typeVersion, 880, -100, p06, { onError: 'continueRegularOutput' }),
      no(7, 'Conferir os textos', 'code', 2, 1100, -100, { jsCode: funcao(w, 'acabarDo21', 'Acabar o tom') + funcao(w, 'conferirDo21', 'Conferir a conversa') + casos() + CONFERIR }),
      no(8, 'Falta o 3º?', 'if', 2.2, 1320, -100, se(8, 81, '={{ $json.seguir === true }}')),
      no(9, 'Montar o resultado', 'code', 2, 1540, 0, { jsCode: RESULTADO }),
    ],
    connections: {
      'Começar o ensaio': { main: [liga('Ler os manuais')] }, 'Ler os manuais': { main: [liga('Pode ensaiar?')] },
      'Pode ensaiar?': { main: [liga('Montar os pedidos'), liga('Montar o resultado')] }, 'Montar os pedidos': { main: [liga('Perguntar à IA (06)')] },
      'Perguntar à IA (06)': { main: [liga('Conferir os textos')] }, 'Conferir os textos': { main: [liga('Falta o 3º?')] },
      'Falta o 3º?': { main: [liga('Montar os pedidos'), liga('Montar o resultado')] },
    },
    settings: { saveManualExecutions: true, saveDataErrorExecution: 'all', saveDataSuccessExecution: 'all', errorWorkflow: 'nome:01 - Sistema - Falhas', timezone: 'America/Sao_Paulo', executionOrder: 'v1',
      callerPolicy: 'workflowsFromSameOwner', availableInMCP: true } };
}
// Vale o que o workflow faz: o id e o que o n8n acrescenta na cópia diária não contam.
const essencial = w => ({ name: w.name, active: w.active, connections: w.connections, nodes: w.nodes.map(({ name, type, parameters, credentials, onError }) => ({ name, type, parameters, credentials: credentials || null, onError: onError || null })) });
export const igual = (a, b) => mesmoConteudo(essencial(a), essencial(b));
if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const novo = montar87(), atual = fs.existsSync(ARQUIVO) ? JSON.parse(fs.readFileSync(ARQUIVO, 'utf8')) : null;
  if (process.argv[2] === '--gravar') { if (atual) novo.id = atual.id; fs.writeFileSync(ARQUIVO, JSON.stringify(novo, null, 2) + '\n'); console.log('87 gravado'); }
  else if (!atual || !igual(novo, atual)) { console.log('O 87 não é o gerado: rode node scripts/ensaio_dos_retornos.mjs --gravar'); process.exit(1); }
}
