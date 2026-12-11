-- Teste do sql/165 (DEC-382): o geral.melhorias diz que as melhorias ficam só como Issue ou comentário.
BEGIN;
DO $t$
BEGIN
  ASSERT (SELECT o_que LIKE 'os pedidos de melhoria dela só como Issue ou comentário%' AND o_que NOT LIKE '%PR%'
          FROM ml.touch_points WHERE nome = 'geral.melhorias'), 'o texto do touch point ainda fala do ok aos PRs';
END
$t$;
ROLLBACK;
