# Os manuais dos papéis da empresa de agentes

Para quem mantém os manuais e para o revisor. Um arquivo por papel da empresa de agentes (DEC-204,
[`docs/fluxo/empresa.md`](../../docs/fluxo/empresa.md)): a Diretora, a Supervisora, a Pesquisadora, a Maria e a
Analista (a Revisora saiu, DEC-235; volta só por decisão nova do Jean). O modelo de cada papel está na tabela de modelos (`ml.modelos`, `sql/062`, DEC-205), e o
conjunto de testes de cada um em [`testes/papeis/`](../../testes/papeis/LEIA-ME.md).

- **Em uso com o papel:** cada manual entra em uso no PR que constrói o papel (os PRs 5 a 8 da ordem); até lá, ele
  fica publicado no banco, e nenhum workflow o lê.
- **A publicação:** no Merge, a Action "Publicar no banco e no n8n" manda cada um ao 03, com o nome `papel_<papel>`
  (`scripts/publicar_manuais.mjs`).
- **Curtos** (DEC-204): cada papel lê só o que usa. Os fatos dos negócios ficam nos manuais de venda, que a Maria e a
  Pesquisadora leem.
- **O que cada um nunca faz** é a regra de ouro (DEC-204) e tem uma seção própria; o `verificar.mjs` confere. O da
  Maria, a única que fala com fora, tem também a seção "pessoa ou robô" (DEC-007).
- **Travados** (trava 67, `scripts/travados.json`): o da Diretora, o da Supervisora e o da Analista, porque guardam a
  régua, o que a Analista pode mudar e os freios. O PR que muda um deles diz
  "travado" no título.
