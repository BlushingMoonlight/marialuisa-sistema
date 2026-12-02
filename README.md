# marialuisa-sistema

A Maria Luísa, a agente secretária do Jean, só para uso dele. O Jean pede a missão num Projeto do Claude; ela faz o
briefing, pesquisa, conversa com os contatos pelo WhatsApp dela e entrega um parecer. Privado.

## Onde está cada coisa

- [`docs/produto/visao.md`](docs/produto/visao.md): quem ela é, os papéis, o ciclo de uma missão e as fases.
- [`docs/fluxo/`](docs/fluxo/LEIA-ME.md): o fluxograma de cada missão (o orçamento, no ar; a prospecção e a secretária).
- [`docs/testes/etapa-6.md`](docs/testes/etapa-6.md): o roteiro dos testes do Jean no iPad.
- [`docs/travas.md`](docs/travas.md): cada regra e a trava técnica que a garante.
- [`docs/fase2/plano.md`](docs/fase2/plano.md): o plano do servidor, passo a passo.
- `manuais/`: as instruções do Projeto (o `projeto.md` e, para o Jean colar no app, o `projeto.txt`, em texto cru) e o
  manual de orçamento.
- [`docs/decisoes.md`](docs/decisoes.md) e [`docs/questoes-abertas.md`](docs/questoes-abertas.md).
- [`n8n/`](n8n/LEIA-ME.md) e [`sql/`](sql/LEIA-ME.md): os workflows e o banco; [`testes/banco/`](testes/banco/LEIA-ME.md): um
  teste por trava.
- [`scripts/`](scripts/LEIA-ME.md): a conferência de todo PR (`node scripts/verificar.mjs`), o pipeline e o vigia.

## Stack

Projeto do Claude (as instruções e a pesquisa), n8n próprio no Dokploy (as conversas 24 h), a API do Claude no n8n
(as conversas, pelos créditos do plano Max do Jean) e a OpenAI para o áudio e de reserva quando os créditos acabam (DEC-055, DEC-069), o banco `ml` no Postgres do projeto `ml` do Dokploy (o estado, DEC-064), Evolution própria, no projeto `ml` (o WhatsApp dela, DEC-034) e
Resend (o aviso de reserva). O servidor é a Fase 2, cuja construção começa depois de o pipeline do Toada funcionar no banco
do Dokploy, o que aconteceu em 01/12/2026 (DEC-065).

## Padrões

Este projeto segue os padrões do `saas-standards` (ver o bloco no topo do `CLAUDE.md`).
