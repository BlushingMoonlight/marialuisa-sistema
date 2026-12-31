# marialuisa-sistema

A Maria Luísa, a agente do Jean, que trabalha para os negócios dele em três papéis (a secretária dele, a contratada
pela RXSync e a contratada pela AVX; ADR 0014 do documento Padrões da operação), e prospecta quando ele manda. O Jean dá as
ordens pelo projeto "Orquestrador" do Claude (DEC-644) e pelo WhatsApp dele; ela conversa com os contatos pelo WhatsApp dela, e os negócios
falam com ela só pela API dela. Público de propósito, sem dado de terceiro.

## Onde está cada coisa

- [`docs/produto/visao.md`](docs/produto/visao.md): quem ela é, os papéis, o ciclo de uma missão e as fases.
- [`docs/produto/operar.md`](docs/produto/operar.md): o manual do Jean para operar a Maria no dia a dia.
- [`docs/fluxo/`](docs/fluxo/LEIA-ME.md): o fluxograma de cada missão (o orçamento, a prospecção e a secretária, as três no
  ar), os mecanismos comuns e os negócios ([`docs/fluxo/negocios.md`](docs/fluxo/negocios.md)).
- [`docs/testes/etapa-6.md`](docs/testes/etapa-6.md): o roteiro dos testes do Jean no iPad.
- [`docs/travas.md`](docs/travas.md): cada regra e a trava técnica que a garante.
- [`docs/fase2/plano.md`](docs/fase2/plano.md): o plano do servidor, passo a passo (concluído, histórico).
- `manuais/`: as instruções do Projeto (o "Orquestrador": o `projeto.md`, com o que vale sempre, que ele lê aqui; o resto no
  `projeto_detalhe.md`, que ele lê pela "Ler o manual", DEC-334) e os
  manuais de cada papel (orçamento, prospecção, secretária), o de vendas e os de cada negócio.
- [`docs/decisoes.md`](docs/decisoes.md) e [`docs/questoes-abertas.md`](docs/questoes-abertas.md).
- [`n8n/`](n8n/LEIA-ME.md) e [`sql/`](sql/LEIA-ME.md): os workflows e o banco; [`testes/banco/`](testes/banco/LEIA-ME.md): um
  teste por trava; `testes/n8n/`: os testes dos nós de código (a lista no [`scripts/LEIA-ME.md`](scripts/LEIA-ME.md)).
- [`scripts/`](scripts/LEIA-ME.md): a conferência de todo PR (`node scripts/verificar.mjs`), o pipeline e o vigia.

## Stack

O projeto "Orquestrador" do Claude (a conversa com o Jean e a pesquisa), n8n próprio no Dokploy (as conversas 24 h), a API do Claude no n8n
(as conversas, pelos créditos do plano Max do Jean) e a OpenAI para o áudio e de reserva quando os créditos acabam (DEC-055, DEC-069), o banco `ml` no Postgres do projeto `maria` do Dokploy (o estado, DEC-064), Evolution própria, no projeto `maria` (o WhatsApp dela, DEC-034) e
Resend (o aviso de reserva) e a SerpAPI (a busca de empresas e a pesquisa na internet, DEC-108, DEC-126). O servidor é a
Fase 2, construída e fechada em 02/12/2026 (DEC-112, DEC-121).

## Padrões

Este projeto segue os padrões do documento Padrões da operação (ver o bloco no topo do `CLAUDE.md`).
