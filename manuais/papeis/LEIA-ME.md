# O manual da Revisora

Para quem mantém os manuais e para o revisor. A Revisora (DEC-204) é a IA que confere a mensagem da Maria antes de ela
sair, e tem o manual dela aqui. A Maria usa os manuais de `manuais/`. O modelo de cada uma está na tabela de modelos
(`ml.modelos`, `sql/062`, DEC-205), e o conjunto de testes em [`testes/papeis/`](../../testes/papeis/LEIA-ME.md).

- **A publicação:** no Merge, a Action "Publicar no banco e no n8n" manda o manual ao 03, com o nome `papel_revisora`
  (`scripts/publicar_manuais.mjs`).
- **O que ela nunca faz** é a regra de ouro (DEC-204) e tem uma seção própria; o `verificar.mjs` confere.
- **Travado** (trava 67, `scripts/travados.json`): guarda as regras dela, e o PR que o muda diz "travado" no título.
