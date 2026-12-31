// O workflow 96 ("API - Contar o lead"), gerado da lista scripts/saida_destinos.json (DEC-396, trava 113). Ele leva o
// lead.atualizado da fila do banco (ml.leads_a_enviar) ao webhook /webhook/maria/lead da RXSync (o workflow 48 de lá,
// rxsync-sistema#447) e grava o código HTTP e o que o contrato usa do corpo (ml.lead_resultado, DEC-629). Só a RXSync recebe o lead.atualizado: o
// destino é a linha "rxsync" da mesma lista do 94, com o mesmo host e a mesma chave da Maria (a credencial "Header
// Auth" do cabeçalho x-ml-chave, pelo nome e pelo id de scripts/credenciais.json). Sem a linha "rxsync", o 96 não existe.
// O 96 espera a resposta até 30 segundos; sem resposta, reenvia. A conferência compara o conteúdo, não o texto (como o
// 94): fica de fora a ordem das chaves, a ordem dos nós e o "id" do workflow.
// Uso: node scripts/lead_negocio.mjs --gravar    (grava ou apaga o n8n/96; o que já bate fica como está)
//      node scripts/lead_negocio.mjs --conferir  (o n8n/96 bate com a lista; roda na Action "Conferir n8n e SQL")
import fs from 'node:fs'; import { aplicar as aplicarSinal } from './sinal_caminho.mjs'; import crypto from 'node:crypto'; import { pathToFileURL } from 'node:url';
import { conferirDestino, destinos, bate, texto } from './saida_negocio.mjs';

export const NOME = '96 - API - Contar o lead';
export const ARQUIVO = `n8n/${NOME}.json`;
export const CAMINHO = '/webhook/maria/lead';

const PARECE_TELEFONE = /(?<![\d/])(?:\+?55[\s.-]?)?\(?[1-9]\d\)?[\s.-]?9?[2-9]\d{3}[\s.-]?\d{4}(?![\d/])/;
const idDe = nome => {
  for (let sal = 0; ; sal++) {
    const h = crypto.createHash('sha256').update('96/' + nome + (sal ? '/' + sal : '')).digest('hex');
    const id = `${h.slice(0, 8)}-${h.slice(8, 12)}-5${h.slice(13, 16)}-a${h.slice(17, 20)}-${h.slice(20, 32)}`;
    if (!PARECE_TELEFONE.test(id)) return id;
  }
};
const BANCO = { postgres: { id: 'WBPjA2uUcyoa1Lpm', name: 'Banco da Maria Luísa' } };

// O destino da RXSync na lista, ou nada.
export const destinoRxsync = lista => (lista || []).find(d => d && d.marca === 'rxsync') || null;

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

export function montar(d) {
  if (!d) return null;
  const e = conferirDestino(d); if (e.length) throw new Error(e.join('; '));
  const nos = [{
    id: idDe('Leia-me'), name: 'Leia-me', type: 'n8n-nodes-base.stickyNote', typeVersion: 1, position: [0, 0],
    parameters: { width: 560, height: 520, content: [
      '## Contar o lead (API da RXSync)',
      '',
      'De minuto em minuto: o `lead.atualizado` (a conversa abriu, respondeu, pediu o link, virou teste, sem interesse) vai ao webhook `' + CAMINHO + '` da RXSync, só do lead que veio do site dela, só com o estado e a hora (DEC-396, trava 113).',
      '',
      '- a fila é do banco: a `ml.leads_a_enviar` devolve o envelope pronto (o código do lead e o estado, nunca a conversa) e já marca a próxima tentativa;',
      '- a chave da Maria vai no cabeçalho `x-ml-chave`, pela credencial (a mesma do 94);',
      '- a `ml.lead_resultado` decide pela resposta (DEC-629): 2xx com `recebido: true` entregue; 400, 403, 404, 409, 410 e 422 com o `erro` do contrato, erro; todo o resto, 401 inclusive, reenvia, com espera dobrada, até 7 dias;',
      '- o erro, a desistência e o reenvio que pede atenção (401 e 403 na primeira vez, o resto na 5ª) param este workflow com erro, sem dado da pessoa, e o 01 avisa; a rodada que ainda espera não conta como sucesso.',
      '',
      'Desligado pelo touch point `rxsync.lead`: nada entra na fila e nada sai.',
      '',
      'Gerado por `node scripts/lead_negocio.mjs --gravar` de `scripts/saida_destinos.json`: não edite à mão.',
    ].join('\n') },
  }, {
    id: idDe('A cada minuto'), name: 'A cada minuto', type: 'n8n-nodes-base.scheduleTrigger', typeVersion: 1.2, position: [620, 200],
    parameters: { rule: { interval: [{ field: 'minutes', minutesInterval: 1 }] } },
  }, {
    id: idDe('Ler os leads'), name: 'Ler os leads', type: 'n8n-nodes-base.postgres', typeVersion: 2.6, position: [840, 200],
    parameters: { operation: 'executeQuery', options: {},
      query: `-- Os lead.atualizado da RXSync na vez, com o envelope pronto (DEC-396); a lista vazia, com o rxsync.lead desligado.\nSELECT ml.leads_a_enviar('rxsync', 20) AS s;` },
    credentials: BANCO,
  }, {
    id: idDe('Separar os leads'), name: 'Separar os leads', type: 'n8n-nodes-base.code', typeVersion: 2, position: [1060, 200],
    parameters: { jsCode: [
      `// Um item por evento, com o id e o envelope que o banco montou (DEC-396); nada, se não houver. A desistência de 7`,
      `// dias, sem evento na vez, para aqui com erro, e o 01 avisa; com evento na vez, quem para é o "Conferir o resultado".`,
      `const s = $input.first().json.s || {};`,
      `const desistiu = Number(s.desistiu) || 0;`,
      `const lista = (Array.isArray(s.avisos) ? s.avisos : [])`,
      `  .filter(a => a && /^[0-9]{1,18}$/.test(String(a.id)) && a.corpo && typeof a.corpo === 'object');`,
      `if (!lista.length && desistiu) throw new Error('O lead.atualizado para a RXSync desistiu de ' + desistiu + ' evento(s) depois de 7 dias sem entregar: confira o endereço e a chave (DEC-396).');`,
      `return lista.map(a => ({ json: { id: String(a.id), corpo: a.corpo, desistiu } }));`,
    ].join('\n') },
  }, {
    id: idDe('Contar à RXSync'), name: 'Contar à RXSync', type: 'n8n-nodes-base.httpRequest', typeVersion: 4.2, position: [1280, 200],
    parameters: {
      method: 'POST', url: `https://${d.host}${CAMINHO}`,
      authentication: 'genericCredentialType', genericAuthType: 'httpHeaderAuth',
      sendBody: true, specifyBody: 'json', jsonBody: '={{ JSON.stringify($json.corpo) }}',
      options: { timeout: 30000, response: { response: { fullResponse: true, neverError: true } } },
    },
    credentials: { httpHeaderAuth: { id: d.credencial.id, name: d.credencial.name } },
    onError: 'continueRegularOutput',
  }, {
    id: idDe('Gravar o resultado'), name: 'Gravar o resultado', type: 'n8n-nodes-base.postgres', typeVersion: 2.6, position: [1500, 200], executeOnce: true,
    parameters: { operation: 'executeQuery',
      query: '-- O código HTTP e o que o contrato usa do corpo de cada envio, na mesma ordem da leitura (0: sem resposta); o banco decide (DEC-629).\nSELECT ml.lead_resultado((x->>\'id\')::bigint, (x->>\'codigo\')::integer, x->\'corpo\') AS estado FROM jsonb_array_elements(NULLIF($1::text, \'\')::jsonb) x;',
      options: { queryReplacement: `={{ [ JSON.stringify($('Separar os leads').all().map((l, n) => { const r = ($input.all()[n] || { json: {} }).json; const b = r.body && typeof r.body === 'object' ? r.body : {}; return { id: l.json.id, codigo: Number(r.statusCode) || 0, corpo: { recebido: b.recebido === true, erro: typeof b.erro === 'string' ? b.erro.slice(0, 60) : null } }; })) ] }}` } },
    credentials: BANCO,
  }, {
    id: idDe('Conferir o resultado'), name: 'Conferir o resultado', type: 'n8n-nodes-base.code', typeVersion: 2, position: [1720, 200],
    parameters: { jsCode: [
      `// O erro, a desistência e o reenvio que pede atenção param com erro, e o 01 avisa (DEC-396, DEC-629): sem o código do lead. A rodada`,
      `// que ainda espera uma resposta termina aqui, sem contar como sucesso.`,
      `const estados = $input.all().map(i => i.json.estado);`,
      `const ruins = estados.filter(e => e === 'erro' || e === 'desistiu');`,
      `const antes = Number(($('Separar os leads').first() || { json: {} }).json.desistiu) || 0;`,
      `for (let k = 0; k < antes; k++) ruins.push('desistiu');`,
      `if (ruins.length) throw new Error('O lead.atualizado para a RXSync não entregou ' + ruins.length + ' evento(s) (' + [...new Set(ruins)].join(' e ') + '): confira o endereço e a chave (DEC-396).');`,
      `const espera = estados.filter(e => e === 'avisa').length;`,
      `if (espera) throw new Error('O lead.atualizado para a RXSync ainda não entrou: ' + espera + ' evento(s) na fila, que tentam sozinhos por até 7 dias; confira o endereço e a chave (DEC-629).');`,
      `return estados.includes('reenvia') ? [] : [{ json: {} }];`,
    ].join('\n') },
  }, noSinal(96, idDe(SINAL), [1940, 200])];
  const conexoes = {
    'A cada minuto': { main: [[{ node: 'Ler os leads', type: 'main', index: 0 }]] },
    'Ler os leads': { main: [[{ node: 'Separar os leads', type: 'main', index: 0 }]] },
    'Separar os leads': { main: [[{ node: 'Contar à RXSync', type: 'main', index: 0 }]] },
    'Contar à RXSync': { main: [[{ node: 'Gravar o resultado', type: 'main', index: 0 }]] },
    'Gravar o resultado': { main: [[{ node: 'Conferir o resultado', type: 'main', index: 0 }]] },
    'Conferir o resultado': { main: [[{ node: SINAL, type: 'main', index: 0 }]] },
  };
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

function principal() {
  const modo = process.argv[2];
  const w = montar(destinoRxsync(destinos()));
  if (modo === '--gravar') {
    const antes = fs.existsSync(ARQUIVO) ? fs.readFileSync(ARQUIVO, 'utf8') : null;
    if (!w) { if (antes !== null) fs.rmSync(ARQUIVO); console.log('Sem a RXSync nos destinos: o 96 não existe.'); return; }
    if (antes !== null && bate(antes, w)) { console.log(`Já bate: ${ARQUIVO} fica como está.`); return; }
    let id; try { id = antes !== null ? JSON.parse(antes).id : undefined; } catch (e) { /* ilegível: sem id */ }
    fs.writeFileSync(ARQUIVO, texto(id ? { id, ...w } : w));
    console.log(`Gravado: ${ARQUIVO}.`);
  } else if (modo === '--conferir') {
    const existe = fs.existsSync(ARQUIVO);
    if (!w && existe) { console.log(`❌ ${ARQUIVO} existe, mas a RXSync não está em scripts/saida_destinos.json`); process.exit(1); }
    if (w && (!existe || !bate(fs.readFileSync(ARQUIVO, 'utf8'), w))) { console.log(`❌ ${ARQUIVO} não bate com scripts/saida_destinos.json: rode node scripts/lead_negocio.mjs --gravar`); process.exit(1); }
    console.log(w ? 'OK o 96 bate com a lista.' : 'OK sem a RXSync, e o 96 não existe.');
  } else { console.log('Uso: node scripts/lead_negocio.mjs --gravar | --conferir'); process.exit(2); }
}

if (import.meta.url === pathToFileURL(process.argv[1] || '').href) principal();
