// Teste: a comparação do arquivo do git com o workflow vivo (scripts/n8n_api.mjs, diferencaDoVivo), usada pelo
// "Publicar" e pelo vigia (DEC-071, DEC-079). Usa os arquivos de verdade do 30, do 25 e do 05 e monta versões "vivas" de
// mentira, como o n8n as devolve. Roda na Action "Conferir n8n e SQL" e no computador: node testes/n8n/comparacao.mjs
import fs from 'node:fs'; import assert from 'node:assert/strict';
import { diferencaDoVivo, trocarPorMarcador } from '../../scripts/n8n_api.mjs';

const ler = nome => JSON.parse(fs.readFileSync(`n8n/${nome}.json`, 'utf8'));
const copia = o => JSON.parse(JSON.stringify(o));
const WF = ['30 - Avisos - Avisar o Jean', '25 - Conversas - Falar com a Evolution', '05 - Sistema - Voltar à IA'];
// Os vivos que os nomes "nome:..." precisam achar (o 01 é o workflow de erro de todos; o 05 chama o 30 e o 21; o 30
// chama o 25, DEC-261).
const vivos = [{ id: 'wf01', name: '01 - Sistema - Falhas' }, { id: 'wf30', name: '30 - Avisos - Avisar o Jean' }, { id: 'wf21', name: '21 - Conversas - Responder' }, { id: 'wf25', name: '25 - Conversas - Falar com a Evolution' }];
const IDS = Object.fromEntries(vivos.map(v => [v.name, v.id]));

// Como o n8n devolve: os nomes "nome:" trocados pelos códigos, o id do workflow, o caminho de verdade nos gatilhos e
// as credenciais com o id e o nome.
function comoONoAr(arq) {
  const v = copia(arq);
  v.id = 'vivo'; v.settings = { ...v.settings, errorWorkflow: 'wf01' };
  for (const n of v.nodes) {
    const wf = n.parameters && n.parameters.workflowId;
    if (wf && wf.__rl && String(wf.value).startsWith('nome:')) n.parameters.workflowId = { ...wf, value: IDS[wf.value.slice(5)], cachedResultName: wf.value.slice(5) };
  }
  return v;
}
let n = 0;
const caso = (nome, f) => { f(); n++; console.log('✅ ' + nome); };

for (const nomeWf of WF) {
  const arq = ler(nomeWf);
  caso(`${nomeWf.slice(0, 2)}: igual ao vivo, com as credenciais pelo id e pelo nome`, () => {
    assert.equal(diferencaDoVivo(arq, comoONoAr(arq), vivos), '');
  });
  caso(`${nomeWf.slice(0, 2)}: o id do n8n diferente não conta (só o nome e o tipo)`, () => {
    const v = comoONoAr(arq);
    for (const no of v.nodes) for (const c of Object.values(no.credentials || {})) c.id = 'outroIdQualquer';
    assert.equal(diferencaDoVivo(arq, v, vivos), '');
  });
  caso(`${nomeWf.slice(0, 2)}: o arquivo só com o nome e o vivo com o id e o nome: igual`, () => {
    const a = copia(arq);
    for (const no of a.nodes) for (const t of Object.keys(no.credentials || {})) no.credentials[t] = { name: no.credentials[t].name };
    assert.equal(diferencaDoVivo(a, comoONoAr(arq), vivos), '');
  });
  caso(`${nomeWf.slice(0, 2)}: o nó HTTP ligado a OUTRA credencial do mesmo tipo é diferente, com os nomes`, () => {
    const v = comoONoAr(arq);
    const http = v.nodes.find(no => no.type === 'n8n-nodes-base.httpRequest' && no.credentials && no.credentials.httpHeaderAuth);
    http.credentials.httpHeaderAuth = { id: 'cxYBceMCex1EVeB5', name: 'Token do deploy (GitHub)' };
    const d = diferencaDoVivo(arq, v, vivos);
    assert.match(d, /credenciais do nó/);
    assert.match(d, /no n8n: httpHeaderAuth: "Token do deploy \(GitHub\)"/);
  });
  caso(`${nomeWf.slice(0, 2)}: a credencial que sumiu no n8n é diferente`, () => {
    const v = comoONoAr(arq);
    const no = v.nodes.find(x => x.credentials && Object.keys(x.credentials).length);
    delete no.credentials;
    assert.match(diferencaDoVivo(arq, v, vivos), /credenciais do nó/);
  });
}
caso('a cópia do vivo volta para o git igual ao arquivo (o marcador e as credenciais)', () => {
  for (const nomeWf of WF) {
    const arq = ler(nomeWf);
    const volta = trocarPorMarcador(comoONoAr(arq));
    assert.equal(diferencaDoVivo(arq, comoONoAr(trocarPorMarcador(arq)), vivos), '');
    assert.deepEqual(volta.nodes.map(x => x.credentials || null), arq.nodes.map(x => x.credentials || null));
  }
});
console.log(`Comparação: ${n} casos certos.`);
