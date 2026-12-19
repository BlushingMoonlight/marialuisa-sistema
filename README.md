# marialuisa-sistema

A Maria Luísa, a agente do Jean, que trabalha para os negócios dele em quatro papéis (a secretária dele, a contratada
pela RXSync, a contratada pela AVX e a empresa dela, de prospecção e venda; ADR 0014 do `saas-standards`). O Jean dá as
ordens pelo Projeto do Claude e pelo WhatsApp dele; ela conversa com os contatos pelo WhatsApp dela, e os negócios
falam com ela só pela API dela. Público de propósito, sem dado de terceiro.

## Onde está cada coisa

- [`docs/produto/visao.md`](docs/produto/visao.md): quem ela é, os papéis, o ciclo de uma missão e as fases.
- [`docs/produto/operar.md`](docs/produto/operar.md): o manual do Jean para operar a Maria e a empresa de agentes no dia a dia.
- [`docs/fluxo/`](docs/fluxo/LEIA-ME.md): o fluxograma de cada missão (o orçamento, a prospecção e a secretária, as três no
  ar), a empresa de agentes e os negócios ([`docs/fluxo/negocios.md`](docs/fluxo/negocios.md)).
- [`docs/testes/etapa-6.md`](docs/testes/etapa-6.md): o roteiro dos testes do Jean no iPad.
- [`docs/travas.md`](docs/travas.md): cada regra e a trava técnica que a garante.
- [`docs/fase2/plano.md`](docs/fase2/plano.md): o plano do servidor, passo a passo.
- `manuais/`: as instruções do Projeto (o `projeto.md`, com o que vale sempre, e, para o Jean colar no app, o
  `projeto.txt`, em texto cru; o resto no `projeto_detalhe.md`, que o Projeto lê pela "Ler o manual", DEC-334) e os
  manuais de cada papel (orçamento, prospecção, secretária), o de vendas e os de cada negócio.
- [`docs/decisoes.md`](docs/decisoes.md) e [`docs/questoes-abertas.md`](docs/questoes-abertas.md).
- [`n8n/`](n8n/LEIA-ME.md) e [`sql/`](sql/LEIA-ME.md): os workflows e o banco; [`testes/banco/`](testes/banco/LEIA-ME.md): um
  teste por trava; `testes/n8n/`: os testes dos nós de código (a lista no [`scripts/LEIA-ME.md`](scripts/LEIA-ME.md)).
- [`scripts/`](scripts/LEIA-ME.md): a conferência de todo PR (`node scripts/verificar.mjs`), o pipeline e o vigia.

## Stack

Projeto do Claude (as instruções e a pesquisa), n8n próprio no Dokploy (as conversas 24 h), a API do Claude no n8n
(as conversas, pelos créditos do plano Max do Jean) e a OpenAI para o áudio e de reserva quando os créditos acabam (DEC-055, DEC-069), o banco `ml` no Postgres do projeto `ml` do Dokploy (o estado, DEC-064), Evolution própria, no projeto `ml` (o WhatsApp dela, DEC-034) e
Resend (o aviso de reserva) e a SerpAPI (a busca de empresas e a pesquisa na internet, DEC-108, DEC-126). O servidor é a
Fase 2, construída e fechada em 02/12/2026 (DEC-112, DEC-121); antes da primeira missão de verdade, os testes da etapa 6.

## Padrões

Este projeto segue os padrões do `saas-standards` (ver o bloco no topo do `CLAUDE.md`).
