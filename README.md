# marialuisa-sistema

A Maria Luísa, a agente secretária do Jean, só para uso dele. O Jean pede a missão num Projeto do Claude; ela faz o
briefing, pesquisa, conversa com os contatos pelo WhatsApp dela e entrega um parecer. Privado.

## Onde está cada coisa

- [`docs/produto/visao.md`](docs/produto/visao.md): quem ela é, os papéis, o ciclo de uma missão e as fases.
- [`docs/fluxo/`](docs/fluxo/LEIA-ME.md): o fluxograma de cada missão (a primeira é o orçamento).
- [`docs/travas.md`](docs/travas.md): cada regra e a trava técnica que a garante.
- [`docs/decisoes.md`](docs/decisoes.md) e [`docs/questoes-abertas.md`](docs/questoes-abertas.md).
- `scripts/verificar.mjs`: a conferência de todo PR (`node scripts/verificar.mjs`).

## Stack

Projeto do Claude (as instruções e a pesquisa), n8n próprio no Dokploy (as conversas 24 h), Supabase (o estado),
Evolution (o WhatsApp dela) e Resend (o aviso de reserva). O servidor só entra na Fase 3, depois do piloto do Supabase
no Boora.

## Padrões

Este projeto segue os padrões do `saas-standards` (ver o bloco no topo do `CLAUDE.md`).
