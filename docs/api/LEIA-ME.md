# A API da Maria

O que a RXSync e a AVX podem pedir a ela, e o que ela chama nos negócios. Para quem mexe em qualquer um dos lados. A regra é o ADR 0026
do documento Padrões da operação; aqui, a DEC-572.

**O contrato é o [`maria.v1.json`](maria.v1.json)** (OpenAPI 3.0, versão 1): cada porta, os campos, as respostas e o workflow que atende. O
[`../fluxo/negocios.md`](../fluxo/negocios.md) conta o que ela faz com o que recebe.

## O que ela oferece

| Porta | Quem chama | Chave | Workflow |
| --- | --- | --- | --- |
| `POST /webhook/api/v1/eventos` | a RXSync (o servidor) | `x-ml-chave`, uso eventos | 90 |
| `POST /webhook/api/v1/leads` | ninguém: sem uso desde a DEC-637 | não lê; responde sempre 403, `sem_uso` | 92 |
| `POST /webhook/api/v1/conhecimento` | a Action "Publicar na Maria" da RXSync e da AVX | só a prova do GitHub | 91 |
| a ficha do site | o site da AVX, do navegador | nenhuma: origem, limite e armadilha | 95 |
| o chat e o mordomo do site | o site da AVX, do navegador | nenhuma: origem e limite | 98 |

No contrato, as duas do site aparecem como `/site/ficha` e `/site/chat`: o endereço de verdade não fica neste repositório.

O `aviso.negocio` (1.7.0, DEC-626) é o aviso que a RXSync pede para levar ao Jean: em `dados`, o `aviso` (um dos treze da lista fechada, `x-avisos` no contrato), a
`clinica`, a `clinica_nome` e o `decidir`. O 202 com `jean_avisado` diz que ele já está na fila.

O `/conhecimento` só aceita a prova do GitHub (DEC-630 e, desde a 1.10.0, sem a chave, DEC-637): `Authorization: Bearer <token>`, o token OIDC que a
Action pede com a audiência `maria-conhecimento` (`permissions: id-token: write`). Vale só do `.github/workflows/maria.yml` na `main` de cada
marca, nos eventos `push`, `schedule` e `workflow_dispatch`; a marca sai dela. A que não confere volta 401, e a de quem não pode, 403, com o
erro `prova` e o motivo. No contrato ela está no `x-so-aceita`: o conferidor da fronteira, igual nos três repositórios, toma qualquer
mudança no `security` por quebra.

**Sem uso desde a DEC-637** (1.10.0): a porta `/leads` e os tipos `mensagem.pedido`, `contato.importacao` e `orcamento.pedido`. O código saiu; o nome
fica no contrato até a v2, porque dentro da v1 nada some, e a porta responde 403 (`sem_uso` na `/leads`; `tipo_nao_permitido` nos tipos).

O `/conhecimento` leva o arquivo, os preços e, desde a 1.1.0 (DEC-577), os textos aprovados (`textos`) e os fatos (`fatos`) do negócio. É daqui que
ela lê o que diz de cada marca: os 12 textos da RXSync (DEC-579) e, desde a 1.9.0 (DEC-631), as 6 aberturas da AVX e os fatos, 18 da RXSync e 13 da
AVX. As listas são o `x-momentos` e o `x-fatos` do contrato. O `x-fatos-opcionais` (1.11.0, DEC-641) é o que pode faltar: sem o `mordomo` da AVX, o
assistente da casa de demonstração não usa a IA, e o site responde pela própria página. Eles continuam opcionais no esquema, para não quebrar a v1, mas a versão sem um da
lista é recusada: 400, com o motivo `faltando` e a `chave` ou o `momento`; a de antes segue valendo. Fato novo se acrescenta; fato errado se corrige
e publica de novo.

## O que ela chama

| Porta | De quem | Workflow |
| --- | --- | --- |
| a pessoa saiu, o lead andou, o estado da clínica, o CRM dos leads (contar e ler) | a RXSync; o contrato é dela, no `rxsync-sistema` | 94, 96, 97, 63, 64 |
| o PR das respostas oficiais | o GitHub (ADR 0014, item 5) | 99 |

O 93 é por dentro (trabalha a fila dos eventos).

**O que quem envia um fato faz com a resposta** (DEC-629; ela no 94, no 96 e, desde a DEC-640, no 63, e o negócio na porta dos eventos):

- **entregue:** só o 2xx com `recebido: true`;
- **definitivo:** só o 400, 403, 404, 409, 410 ou 422 com o `erro` do contrato no corpo, salvo o que o contrato trata à parte (no CRM, o 63 faz outra coisa com o 404 e o 409, e também só com o `erro`, DEC-640);
- **todo o resto repete:** sem resposta, 401, 408, 429, 5xx ou sem o corpo do contrato, com o mesmo `evento_id` e espera dobrada, por até 7 dias.
  O 401 e o 403 avisam na primeira vez; o resto, na 5ª;
- o código da pessoa sai da fila só na entrega, no erro definitivo ou na desistência.

## Como mudar

1. **Acrescentar** (campo opcional, tipo, porta): o contrato e o código no mesmo PR, e `info.version` sobe o número do meio (1.1.0). O PR
   de quem recebe entra antes do de quem envia, porque campo desconhecido é recusado com 400.
2. **Quebrar** (tirar, renomear, exigir): arquivo `maria.v2.json` e porta `/v2/`, com a v1 no ar até ninguém mais usar.
3. O `node scripts/fronteira.mjs` confere os dois casos, e a CI também.

## A fronteira

O preço, o link, a etapa, a regra, a tabela e a função de um não moram no outro. O preço, o texto aprovado, o fato do produto e a etapa são do negócio, e chegam pelo
conhecimento publicado ou pelo contrato dele. O jeito de conversar, as travas, a fila e o ritmo são dela. O `scripts/fronteira.mjs`, o mesmo arquivo nos três
repositórios, confere no PR (DEC-640), e a lista `scripts/fronteira_conhecidas.json` está vazia: achado novo é erro.

- **As regras** (`regras`, no `scripts/fronteira.json`) cobrem as seis classes. A exceção vai em `permitidas`, com o motivo e, se for provisória, o prazo (`ate`).
- **A prova de quem envia:** cada porta daqui diz no contrato a prova que pede, e o workflow a lê. A porta sem uso (`x-sem-uso`) só responde 403.
- **O nome de cada campo** (`monta`, DEC-642): o que as funções do banco montam para a RXSync tem de estar no contrato dela, campo por campo, e nenhum nó muda o
  corpo depois. A linha inteira de uma tabela (`to_jsonb(k)`) não entra num corpo.
- **Por onde se sai** (`saidas_livres`, aqui vazia): nó que chama um endereço montado na hora, ou de dentro do código, é erro.
- **O que ela manda** (`usa`): cada porta da RXSync que ela chama, o nó que envia, a prova, quem lê a resposta e as listas do código que têm de caber no contrato de lá,
  lido na `main` dele. Sem rede, só avisa. Para conferir contra um ramo ainda não mergeado: `FRONTEIRA_PASTA=pasta`, com um clone de cada repositório dentro.
