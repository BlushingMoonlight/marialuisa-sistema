# marialuisa-sistema

A Maria Luísa, a agente secretária do Jean, só para uso dele. O Jean pede a missão num Projeto do Claude; ela faz o
briefing, pesquisa, conversa com os contatos pelo WhatsApp dela e entrega um parecer. Privado.

## Onde está cada coisa

- [`docs/produto/visao.md`](docs/produto/visao.md): quem ela é, os papéis, o ciclo de uma missão e as fases.
- [`docs/fluxo/`](docs/fluxo/LEIA-ME.md): o fluxograma de cada missão (o orçamento, a prospecção e a secretária, as três no
  ar).
- [`docs/testes/etapa-6.md`](docs/testes/etapa-6.md): o roteiro dos testes do Jean no iPad.
- [`docs/travas.md`](docs/travas.md): cada regra e a trava técnica que a garante.
- [`docs/fase2/plano.md`](docs/fase2/plano.md): o plano do servidor, passo a passo.
- `manuais/`: as instruções do Projeto (o `projeto.md` e, para o Jean colar no app, o `projeto.txt`, em texto cru) e os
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
