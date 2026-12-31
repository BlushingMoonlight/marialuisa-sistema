// O workflow 94 ("API - Avisar a saída"), gerado da lista scripts/saida_destinos.json (DEC-279, trava 93). Ele leva o
// pessoa.saiu da fila do banco (ml.saidas_a_enviar) ao webhook de cada negócio e grava o código HTTP de volta
// e o que o contrato usa do corpo (ml.saida_resultado, DEC-629). Um ramo por negócio, com o endereço fixo (o host precisa estar em scripts/hosts_permitidos.json,
// trava 26) e a chave da Maria para aquele negócio numa credencial "Header Auth" (cabeçalho x-ml-chave, pelo nome e pelo
// id de scripts/credenciais.json, DEC-079). Com a lista vazia (como entrou), o 94 não existe.
// Para ligar um negócio, num PR: o host em hosts_permitidos.json, a credencial em credenciais.json (com o host em "hosts", DEC-438), a linha em
// saida_destinos.json, `node scripts/saida_negocio.mjs --gravar` e um SQL que marca o touch point <marca>.saida como
// construído. O Jean liga pelo comando 70.
// Os negócios "a ligar" (a_ligar: a marca, o host e o nome da credencial, sem o id) já têm o endereço e o nome
// combinados, mas a credencial ainda não existe no n8n: não entram no 94 até a linha passar para destinos, com o id
// (DEC-297). O 94 espera a resposta até 30 segundos (o n8n do negócio pode levar mais de 15); sem resposta, reenvia.
// A conferência compara o conteúdo, não o texto: a cópia diária do n8n ([backup]) regrava o 94 com o "id" do workflow
// e as chaves dos nós em outra ordem, e isso não muda o que ele faz. Ficam de fora a ordem das chaves, a ordem dos nós
// e o "id" do workflow; um endereço, uma credencial, um nó ou uma configuração diferente continua não batendo.
// Uso: node scripts/saida_negocio.mjs --gravar   (grava ou apaga o n8n/94; o que já bate fica como está, e o "id" da
//                                                  cópia é mantido)
//      node scripts/saida_negocio.mjs --conferir (o n8n/94 bate com a lista; roda na Action "Conferir n8n e SQL")
import fs from 'node:fs'; import { aplicar as aplicarSinal } from './sinal_caminho.mjs'; import crypto from 'node:crypto'; import { pathToFileURL } from 'node:url'; import { canonico } from './conteudo_json.mjs';

export const NOME = '94 - API - Avisar a saída';
export const ARQUIVO = `n8n/${NOME}.json`;
export const CAMINHO = '/webhook/maria/saida';
const ROTULO = { rxsync: 'RXSync', avx: 'AVX' };

// O id fixo de cada nó, do nome: gerar de novo dá o mesmo arquivo.
// O id que, por acaso, parece um telefone (o verificar.mjs recusa) é sorteado de novo, com outro sal: sempre o mesmo.
const PARECE_TELEFONE = /(?<![\d/])(?:\+?55[\s.-]?)?\(?[1-9]\d\)?[\s.-]?9?[2-9]\d{3}[\s.-]?\d{4}(?![\d/])/;
const idDe = nome => {
  for (let sal = 0; ; sal++) {
    const h = crypto.createHash('sha256').update('94/' + nome + (sal ? '/' + sal : '')).digest('hex');
    const id = `${h.slice(0, 8)}-${h.slice(8, 12)}-5${h.slice(13, 16)}-a${h.slice(17, 20)}-${h.slice(20, 32)}`;
    if (!PARECE_TELEFONE.test(id)) return id;
  }
};

// Confere um destino: a marca conhecida, o host só com letras, números, pontos e hífens, a credencial com nome e id.
export function conferirDestino(d) {
  const erros = [];
  if (!d || !ROTULO[d.marca]) erros.push(`marca desconhecida: ${d && d.marca}`);
  if (!/^[a-z0-9-]+(\.[a-z0-9-]+)+$/.test(String(d && d.host || ''))) erros.push(`host inválido: ${d && d.host}`);
  if (!d || !d.credencial || !d.credencial.name || !/^[A-Za-z0-9]{16}$/.test(String(d.credencial.id || ''))) erros.push(`credencial sem nome ou id na marca ${d && d.marca}`);
  return erros;
}

// O sinal de sucesso (DEC-405, trava 125): no fim do caminho, uma vez por execução.
const SINAL = 'Anotar que rodou bem';
const noSinal = (num, id, pos) => ({
  id, name: SINAL, type: 'n8n-nodes-base.postgres', typeVersion: 2.6, position: pos, executeOnce: true,
  // O banco que pisca não vira falha do workflow (DEC-405): o sinal segue, e o resultado não muda.
  alwaysOutputData: true, onError: 'continueRegularOutput',
  parameters: { operation: 'executeQuery',
    query: '-- O sinal de sucesso (DEC-405, trava 125): a rodada chegou ao fim sem erro. Conta uma vez por execução (o id dela),\n-- e só 3 seguidos, sem falha no meio, fecham a falha aberta deste workflow com o "voltou a funcionar".\nSELECT ml.marcar_sucesso(' + num + '::smallint, $1);',
    options: { queryReplacement: '={{ [ $execution.id ] }}' } },
  credentials: { postgres: { id: 'WBPjA2uUcyoa1Lpm', name: 'Banco da Maria Luísa' } },
});

export function montar(destinos) {
  if (!Array.isArray(destinos) || destinos.length === 0) return null;
  const marcas = destinos.map(d => d.marca);
  if (new Set(marcas).size !== marcas.length) throw new Error('marca repetida em saida_destinos.json');
  for (const d of destinos) { const e = conferirDestino(d); if (e.length) throw new Error(e.join('; ')); }
  const nos = [{
    id: idDe('Leia-me'), name: 'Leia-me', type: 'n8n-nodes-base.stickyNote', typeVersion: 1, position: [0, 0],
    parameters: { width: 560, height: 520, content: [
      '## Avisar a saída (API dos negócios)',
      '',
      'De minuto em minuto, por negócio: o `pessoa.saiu` (o "pare" e o "esquecer" do Jean) vai ao webhook `' + CAMINHO + '` do negócio de onde a pessoa veio (DEC-279, trava 93).',
      '',
      '- a fila é do banco: a `ml.saidas_a_enviar` devolve o envelope pronto (só o código do negócio e o HMAC) e já marca a próxima tentativa;',
      '- a chave da Maria para o negócio vai no cabeçalho `x-ml-chave`, pela credencial;',
      '- a `ml.saida_resultado` decide pela resposta (DEC-629): 2xx com `recebido: true` entregue; 400, 403, 404, 409, 410 e 422 com o `erro` do contrato, erro; todo o resto, 401 inclusive, reenvia, com espera dobrada, até 7 dias;',
      '- o erro, a desistência (a de 7 dias, que a `ml.saidas_a_enviar` conta, e a da `ml.saida_resultado`) e o reenvio que pede atenção (401 e 403 na primeira vez, o resto na 5ª) param este workflow com erro, sem dado da pessoa, e o 01 avisa; a rodada que ainda espera não conta como sucesso.',
      '',
      'Gerado por `node scripts/saida_negocio.mjs --gravar` de `scripts/saida_destinos.json`: não edite à mão.',
    ].join('\n') },
  }, {
    id: idDe('A cada minuto'), name: 'A cada minuto', type: 'n8n-nodes-base.scheduleTrigger', typeVersion: 1.2, position: [620, 200],
    parameters: { rule: { interval: [{ field: 'minutes', minutesInterval: 1 }] } },
  }];
  const conexoes = { 'A cada minuto': { main: [[]] } };
  destinos.forEach((d, i) => {
    const r = ROTULO[d.marca], y = 200 + i * 220;
    const ler = `Ler a saída (${r})`, separar = `Separar os avisos (${r})`, avisar = `Avisar a ${r}`, gravar = `Gravar o resultado (${r})`, conferir = `Conferir o resultado (${r})`;
    nos.push({
      id: idDe(ler), name: ler, type: 'n8n-nodes-base.postgres', typeVersion: 2.6, position: [840, y],
      parameters: { operation: 'executeQuery', options: {},
        query: `-- As pendentes da ${r} na vez, com o envelope pronto (DEC-279); a lista vazia, com a saída desligada.\nSELECT ml.saidas_a_enviar('${d.marca}', 20) AS s;` },
      credentials: { postgres: { id: 'WBPjA2uUcyoa1Lpm', name: 'Banco da Maria Luísa' } },
    }, {
      id: idDe(separar), name: separar, type: 'n8n-nodes-base.code', typeVersion: 2, position: [1060, y],
      parameters: { jsCode: [
        `// Um item por aviso, com o id e o envelope que o banco montou (DEC-279); nada, se não houver. A desistência de 7`,
        `// dias, sem aviso na vez, para aqui com erro, e o 01 avisa; com aviso na vez, quem para é o "Conferir o resultado".`,
        `const s = $input.first().json.s || {};`,
        `const desistiu = Number(s.desistiu) || 0;`,
        `const lista = (Array.isArray(s.avisos) ? s.avisos : [])`,
        `  .filter(a => a && /^[0-9]{1,18}$/.test(String(a.id)) && a.corpo && typeof a.corpo === 'object');`,
        `if (!lista.length && desistiu) throw new Error('A saída para a ${r} desistiu de ' + desistiu + ' aviso(s) depois de 7 dias sem entregar: confira o endereço e a chave (DEC-279).');`,
        `return lista.map(a => ({ json: { id: String(a.id), corpo: a.corpo, desistiu } }));`,
      ].join('\n') },
    }, {
      id: idDe(avisar), name: avisar, type: 'n8n-nodes-base.httpRequest', typeVersion: 4.2, position: [1280, y],
      parameters: {
        method: 'POST', url: `https://${d.host}${CAMINHO}`,
        authentication: 'genericCredentialType', genericAuthType: 'httpHeaderAuth',
        sendBody: true, specifyBody: 'json', jsonBody: '={{ JSON.stringify($json.corpo) }}',
        options: { timeout: 30000, response: { response: { fullResponse: true, neverError: true } } },
      },
      credentials: { httpHeaderAuth: { id: d.credencial.id, name: d.credencial.name } },
      onError: 'continueRegularOutput',
    }, {
      id: idDe(gravar), name: gravar, type: 'n8n-nodes-base.postgres', typeVersion: 2.6, position: [1500, y], executeOnce: true,
      parameters: { operation: 'executeQuery',
        query: '-- O código HTTP e o que o contrato usa do corpo de cada envio, na mesma ordem da leitura (0: sem resposta); o banco decide (DEC-629).\nSELECT ml.saida_resultado((x->>\'id\')::bigint, (x->>\'codigo\')::integer, x->\'corpo\') AS estado FROM jsonb_array_elements(NULLIF($1::text, \'\')::jsonb) x;',
        options: { queryReplacement: `={{ [ JSON.stringify($('${separar}').all().map((l, n) => { const r = ($input.all()[n] || { json: {} }).json; const b = r.body && typeof r.body === 'object' ? r.body : {}; return { id: l.json.id, codigo: Number(r.statusCode) || 0, corpo: { recebido: b.recebido === true, erro: typeof b.erro === 'string' ? b.erro.slice(0, 60) : null } }; })) ] }}` } },
      credentials: { postgres: { id: 'WBPjA2uUcyoa1Lpm', name: 'Banco da Maria Luísa' } },
    }, {
      id: idDe(conferir), name: conferir, type: 'n8n-nodes-base.code', typeVersion: 2, position: [1720, y],
      parameters: { jsCode: [
        `// O erro definitivo, a desistência e o reenvio que pede atenção param com erro, e o 01 avisa (DEC-279, DEC-629): sem o código nem o`,
        `// HMAC da pessoa. A rodada que ainda espera uma resposta termina aqui, sem contar como sucesso.`,
        `const estados = $input.all().map(i => i.json.estado);`,
        `const ruins = estados.filter(e => e === 'erro' || e === 'desistiu');`,
        `const antes = Number(($('${separar}').first() || { json: {} }).json.desistiu) || 0;`,
        `for (let k = 0; k < antes; k++) ruins.push('desistiu');`,
        `if (ruins.length) throw new Error('A saída para a ${r} não entregou ' + ruins.length + ' aviso(s) (' + [...new Set(ruins)].join(' e ') + '): confira o endereço e a chave (DEC-279).');`,
        `const espera = estados.filter(e => e === 'avisa').length;`,
        `if (espera) throw new Error('A saída para a ${r} ainda não entrou: ' + espera + ' aviso(s) na fila, que tentam sozinhos por até 7 dias; confira o endereço e a chave (DEC-629).');`,
        `return estados.includes('reenvia') ? [] : [{ json: {} }];`,
      ].join('\n') },
    });
    conexoes['A cada minuto'].main[0].push({ node: ler, type: 'main', index: 0 });
    conexoes[ler] = { main: [[{ node: separar, type: 'main', index: 0 }]] };
    conexoes[separar] = { main: [[{ node: avisar, type: 'main', index: 0 }]] };
    conexoes[avisar] = { main: [[{ node: gravar, type: 'main', index: 0 }]] };
    conexoes[gravar] = { main: [[{ node: conferir, type: 'main', index: 0 }]] };
    conexoes[conferir] = { main: [[{ node: SINAL, type: 'main', index: 0 }]] };
  });
  nos.push(noSinal(94, idDe(SINAL), [1940, 200]));
  const w = {
    name: NOME, active: true, nodes: nos, connections: conexoes,
    settings: { saveManualExecutions: false, saveDataErrorExecution: 'none', saveDataSuccessExecution: 'none',
      errorWorkflow: 'nome:01 - Sistema - Falhas', timezone: 'America/Sao_Paulo', executionOrder: 'v1',
      callerPolicy: 'workflowsFromSameOwner', availableInMCP: false },
  };
  // O sinal leva os nós de antes dele (DEC-412, trava 125), pelo mesmo gerador dos outros workflows.
  aplicarSinal(w);
  return w;
}

export const texto = w => JSON.stringify(w, null, 2) + '\n';
// O conteúdo que importa, normalizado (a canonico do conteudo_json.mjs, DEC-438): as chaves em ordem, os nós pelo nome e sem o "id" do workflow (o n8n dá o id
// e a cópia diária o grava; ele não muda o que o 94 faz).
export function normal(w) {
  if (!w || typeof w !== 'object') return JSON.stringify(w);
  const { id, ...resto } = w;
  if (Array.isArray(resto.nodes)) resto.nodes = [...resto.nodes].sort((a, b) => String(a && a.name).localeCompare(String(b && b.name)));
  return JSON.stringify(canonico(resto));
}
// O texto do arquivo bate com o workflow montado? (JSON inválido não bate.)
export function bate(textoDoArquivo, w) {
  try { return normal(JSON.parse(textoDoArquivo)) === normal(w); } catch (e) { return false; }
}
export const destinos = () => JSON.parse(fs.readFileSync('scripts/saida_destinos.json', 'utf8')).destinos;
export const aLigar = () => JSON.parse(fs.readFileSync('scripts/saida_destinos.json', 'utf8')).a_ligar || [];

// Confere um negócio a ligar: a marca conhecida e fora dos destinos, o host e o nome da credencial "(x-ml-chave)", sem id.
export function conferirALigar(a, lista) {
  const erros = [];
  if (!a || !ROTULO[a.marca]) erros.push(`marca desconhecida em a_ligar: ${a && a.marca}`);
  else if ((lista || []).some(d => d.marca === a.marca)) erros.push(`a marca ${a.marca} está em destinos e em a_ligar`);
  if (!/^[a-z0-9-]+(\.[a-z0-9-]+)+$/.test(String(a && a.host || ''))) erros.push(`host inválido em a_ligar: ${a && a.host}`);
  const artigo = { avx: 'a', rxsync: 'o' };
  if (String(a && a.credencial_nome || '') !== `Saída para ${artigo[a && a.marca]} ${ROTULO[a && a.marca]} (x-ml-chave)`) erros.push(`credencial sem o nome combinado na marca ${a && a.marca}`);
  if (a && 'id' in a) erros.push(`a_ligar não leva id (marca ${a.marca}): com o id, a linha passa para destinos`);
  return erros;
}

function principal() {
  const modo = process.argv[2];
  const lista = destinos();
  const hosts = JSON.parse(fs.readFileSync('scripts/hosts_permitidos.json', 'utf8')).hosts;
  const creds = JSON.parse(fs.readFileSync('scripts/credenciais.json', 'utf8')).credenciais;
  const erros = [];
  const marcas = new Set();
  for (const a of aLigar()) { erros.push(...conferirALigar(a, lista)); if (a && marcas.has(a.marca)) erros.push(`marca repetida em a_ligar: ${a.marca}`); if (a) marcas.add(a.marca); }
  for (const d of lista) {
    erros.push(...conferirDestino(d));
    if (d && !hosts.includes(d.host)) erros.push(`o host de ${d.marca} não está em scripts/hosts_permitidos.json (trava 26)`);
    const c = d && d.credencial && creds.find(x => x.nome === d.credencial.name);
    if (!c || c.id !== d.credencial.id || c.tipo !== 'httpHeaderAuth') erros.push(`a credencial de ${d && d.marca} não está em scripts/credenciais.json como httpHeaderAuth`);
  }
  if (erros.length) { for (const e of erros) console.log('❌ ' + e); process.exit(1); }
  const w = montar(lista);
  if (modo === '--gravar') {
    const antes = fs.existsSync(ARQUIVO) ? fs.readFileSync(ARQUIVO, 'utf8') : null;
    if (!w) { if (antes !== null) fs.rmSync(ARQUIVO); console.log('Sem destino: o 94 não existe.'); return; }
    if (antes !== null && bate(antes, w)) { console.log(`Já bate: ${ARQUIVO} fica como está.`); return; }
    let id; try { id = antes !== null ? JSON.parse(antes).id : undefined; } catch (e) { /* ilegível: sem id */ }
    fs.writeFileSync(ARQUIVO, texto(id ? { id, ...w } : w));
    console.log(`Gravado: ${ARQUIVO} (${lista.map(d => d.marca).join(', ')}).`);
  } else if (modo === '--conferir') {
    const existe = fs.existsSync(ARQUIVO);
    if (!w && existe) { console.log(`❌ ${ARQUIVO} existe, mas scripts/saida_destinos.json está vazia`); process.exit(1); }
    if (w && (!existe || !bate(fs.readFileSync(ARQUIVO, 'utf8'), w))) { console.log(`❌ ${ARQUIVO} não bate com scripts/saida_destinos.json: rode node scripts/saida_negocio.mjs --gravar`); process.exit(1); }
    console.log(w ? `OK o 94 bate com a lista (${lista.length} negócio(s)).` : 'OK sem destino, e o 94 não existe.');
  } else { console.log('Uso: node scripts/saida_negocio.mjs --gravar | --conferir'); process.exit(2); }
}

if (import.meta.url === pathToFileURL(process.argv[1] || '').href) principal();
