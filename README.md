# marialuisa-sistema

A Maria Luísa, a agente secretária do Jean, só para uso dele. O Jean pede a missão num Projeto do Claude; ela faz o
briefing, pesquisa, conversa com os contatos pelo WhatsApp dela e entrega um parecer. Privado.

## Onde está cada coisa

- [`docs/produto/visao.md`](docs/produto/visao.md): quem ela é, os papéis, o ciclo de uma missão e as fases.
- [`docs/fluxo/`](docs/fluxo/LEIA-ME.md): o fluxograma de cada missão (a primeira é o orçamento).
- [`docs/travas.md`](docs/travas.md): cada regra e a trava técnica que a garante.
- [`docs/fase2/plano.md`](docs/fase2/plano.md): o plano do servidor, passo a passo.
- `manuais/`: as instruções do Projeto e o manual de orçamento (rascunho).
- [`docs/decisoes.md`](docs/decisoes.md) e [`docs/questoes-abertas.md`](docs/questoes-abertas.md).
- `scripts/verificar.mjs`: a conferência de todo PR (`node scripts/verificar.mjs`).

## Stack

Projeto do Claude (as instruções e a pesquisa), n8n próprio no Dokploy (as conversas 24 h), a API do Claude no n8n
(as conversas, pelos créditos do plano Max do Jean) e a OpenAI só para o áudio (DEC-055), Supabase (o estado), Evolution própria, no projeto `ml` (o WhatsApp dela, DEC-034) e
Resend (o aviso de reserva). O servidor entra na Fase 2, quando o pipeline do Toada aplicar o primeiro SQL sem erro
(DEC-042).

## Padrões

Este projeto segue os padrões do `saas-standards` (ver o bloco no topo do `CLAUDE.md`).
