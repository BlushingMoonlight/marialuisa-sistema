-- Teste: o PR 12 liga as entradas do site do RXSync (sql/093, DEC-283): a ficha, a demonstração, o mini teste e a
-- retomada ficam ligados, com o registro; o chat e os casos das clínicas continuam desligados; rodar de novo não muda
-- a escolha que o Jean fez depois pelo comando 81. Dados inventados.
BEGIN;
DO $t$
BEGIN
  ASSERT (SELECT bool_and(construido AND ligado) FROM ml.touch_points
           WHERE nome IN ('rxsync.ficha', 'rxsync.demonstracao', 'rxsync.mini_teste', 'rxsync.retomada')), 'as 4 entradas não ligaram';
  ASSERT (SELECT count(*) = 4 FROM ml.touch_points
           WHERE nome IN ('rxsync.ficha', 'rxsync.demonstracao', 'rxsync.mini_teste', 'rxsync.retomada')), 'faltou um touch point';
  ASSERT (SELECT count(DISTINCT nome) = 4 FROM ml.touch_points_registro
           WHERE nome IN ('rxsync.ficha', 'rxsync.demonstracao', 'rxsync.mini_teste', 'rxsync.retomada') AND NOT de AND para), 'sem o registro';
  ASSERT (SELECT NOT ligado FROM ml.touch_points WHERE nome = 'rxsync.chat'), 'o chat ligou (ele liga só pelo comando 81, DEC-284)';
  ASSERT (SELECT bool_and(NOT ligado) FROM ml.touch_points
           WHERE nome IN ('rxsync.onboarding', 'rxsync.teste_acabando', 'rxsync.whatsapp_caiu', 'rxsync.checkin', 'rxsync.retencao', 'rxsync.cobranca')), 'um caso de clínica ligou';

  -- O Jean desliga a retomada pelo comando 81; o arquivo rodado de novo não religa.
  UPDATE ml.touch_points SET ligado = false, mudado_por = 'jean', mudado_em = now() WHERE nome = 'rxsync.retomada';
  UPDATE ml.touch_points SET ligado = true, mudado_em = now()
   WHERE nome IN ('rxsync.ficha', 'rxsync.demonstracao', 'rxsync.mini_teste', 'rxsync.retomada')
     AND construido AND NOT ligado AND mudado_por = 'pr';
  ASSERT NOT ml.touch_point_ligado('rxsync.retomada'), 'rodar de novo religou o que o Jean desligou';
END
$t$;
ROLLBACK;
