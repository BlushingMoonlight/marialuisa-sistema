# A API da Maria

O que a RXSync e a AVX podem pedir a ela, e o que ela chama nos negócios. Para quem mexe em qualquer um dos lados. A regra é o ADR 0026
do documento Padrões da operação; aqui, a DEC-572.

**O contrato é o [`maria.v1.json`](maria.v1.json)** (OpenAPI 3.0, versão 1): cada porta, os campos, as respostas e o workflow que atende. O
[`../fluxo/negocios.md`](../fluxo/negocios.md) conta o que ela faz com o que recebe.

## O que ela oferece

| Porta | Quem chama | Chave | Workflow |
| --- | --- | --- | --- |
| `POST /webhook/api/v1/eventos` | a RXSync (o servidor) | `x-ml-chave`, uso eventos | 90 |
| `POST /webhook/api/v1/leads` | a RXSync (o servidor) | `x-ml-chave`, uso consulta | 92 |
| `POST /webhook/api/v1/conhecimento` | a Action "Publicar na Maria" da RXSync e da AVX | `x-ml-chave`, uso conhecimento | 91 |
| a ficha do site | o site da AVX, do navegador | nenhuma: origem, limite e armadilha | 95 |
| o chat e o mordomo do site | o site da AVX, do navegador | nenhuma: origem e limite | 98 |

No contrato, as duas do site aparecem como `/site/ficha` e `/site/chat`: o endereço de verdade não fica neste repositório.

O `aviso.negocio` (1.7.0, DEC-626) é o aviso que a RXSync pede para levar ao Jean: em `dados`, o `aviso` (um dos treze da lista fechada, `x-avisos` no contrato), a
`clinica`, a `clinica_nome` e o `decidir`. O 202 com `jean_avisado` diz que ele já está na fila.

O `/conhecimento` leva o arquivo, os preços e, desde a 1.1.0 (DEC-577), os textos aprovados (`textos`) e os fatos (`fatos`) do negócio. É daqui que
ela lê o que diz de cada marca: os 12 textos da RXSync (DEC-579) e, desde a 1.9.0 (DEC-631), as 6 aberturas da AVX e os fatos, 18 da RXSync e 13 da
AVX. As listas são o `x-momentos` e o `x-fatos` do contrato. Eles continuam opcionais no esquema, para não quebrar a v1, mas a versão sem um da
lista é recusada: 400, com o motivo `faltando` e a `chave` ou o `momento`; a de antes segue valendo. Fato novo se acrescenta; fato errado se corrige
e publica de novo.

## O que ela chama

| Porta | De quem | Workflow |
| --- | --- | --- |
| a pessoa saiu, o lead andou, o estado da clínica, o CRM dos leads (contar e ler) | a RXSync; o contrato é dela, no `rxsync-sistema` | 94, 96, 97, 63, 64 |
| o PR das respostas oficiais | o GitHub (ADR 0014, item 5) | 99 |

O 93 é por dentro (trabalha a fila dos eventos).

## Como mudar

1. **Acrescentar** (campo opcional, tipo, porta): o contrato e o código no mesmo PR, e `info.version` sobe o número do meio (1.1.0). O PR
   de quem recebe entra antes do de quem envia, porque campo desconhecido é recusado com 400.
2. **Quebrar** (tirar, renomear, exigir): arquivo `maria.v2.json` e porta `/v2/`, com a v1 no ar até ninguém mais usar.
3. O `node scripts/fronteira.mjs` confere os dois casos, e a CI também.

## A fronteira

O preço, o texto aprovado, o fato do produto e a etapa são do negócio, e chegam pelo conhecimento publicado ou pelo contrato dele. O jeito
de conversar, as travas, a fila e o ritmo são dela. O que ainda está escrito aqui e é deles fica em
`scripts/fronteira_conhecidas.json`, que só diminui: tirou uma, `node scripts/fronteira.mjs --gravar` no mesmo PR.
