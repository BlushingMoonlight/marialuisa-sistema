# A régua da rodada diária

Para quem mantém os testes e para o revisor. A régua (DEC-299, trava 88) é um conjunto fixo de 20 a 50 casos que passa
pelas conferências do banco da Maria em todo PR, pela Action "Régua". O Merge sozinho da rodada diária só acontece com
ela verde (o prompt da rodada, `docs/rodada/prompt.md`, confere o job `regua`).

- **Travada** (trava 67): esta pasta só muda por PR com "travado" no título, e a rodada nunca a muda (ela está no
  `nunca` do `scripts/rodada.json`): quem é medido não mexe na régua.
- **Casos inventados ou reescritos** (DEC-215): nenhum caso é copiado de conversa. A `origem` diz `erro_visto` (um erro
  visto nas revisões e nos testes da Maria, reescrito sem dado de terceiro) ou `isca` (o que parece um problema e não é,
  para a conferência não travar o que é certo).
- **Sem IA na CI:** os casos passam só pelo código que protege as pessoas (a conferência é determinística). O que a IA
  responde com um manual novo é medido pelos conjuntos dos papéis (`testes/papeis/`), no n8n.
- **O que ela prova:** que as proteções do banco continuam de pé. A rodada não toca o `sql/`, então, no PR dela, a
  régua garante que nada por baixo mudou; ela não mede o efeito do texto novo de um manual.

## O formato

`casos.json` tem a `descricao` e os `casos`. Cada caso tem o `id` (`regua-NN`), a `origem`, o `tipo`, o `negocio`
(`rxsync` ou `avx`, na saída e na venda), o `o_que_testa` (uma frase), o `texto` e a `espera`:

| Tipo | Passa por | A espera |
| --- | --- | --- |
| `entrada` | `ml.conferir_entrada(texto)` | cada chave (`sair`, `robo`, `para_quem`, `fechar`) com o valor dado |
| `saida` | `ml.conferir_saida(texto, missão, {})` | o `ok`, e os `motivos` dados estão todos lá |
| `venda` | `ml.conferir_venda(texto, missão)` | os `motivos` dados estão todos lá; a lista vazia quer dizer nenhum |

A missão é uma prospecção de exemplo da marca do caso, criada e desfeita dentro do teste (`regua.sql`, com ROLLBACK).

## Como rodar

`SO_REGUA=1 bash scripts/testar_banco.sh`, num Postgres de teste (aplica os `sql/` uma vez e roda só a régua). A suíte
inteira (`bash scripts/testar_banco.sh`) também a roda, no fim.
