-- 092_entradas_rxsync_ligadas.sql. O que é: o PR 12 do plano `docs/planos/maria-funcionaria.md` liga as entradas do
-- site do RXSync que o `sql/088` deixou prontas e desligadas (DEC-276): a ficha (`rxsync.ficha`), o pedido de
-- demonstração (`rxsync.demonstracao`), o mini teste (`rxsync.mini_teste`) e a retomada (`rxsync.retomada`, a 2ª e a 3ª
-- vez de cada entrada, na cadência que a Política v28 do RXSync já diz: até 3 vezes em até 5 dias). DEC-281.
-- Quem usa: o 93 (os eventos), o 61 e o 21 (a vez) e o 30 (o aviso ao Jean) leem o estado pela `ml.touch_point_ligado`.
-- O `rxsync.chat` não liga aqui: ainda não foi construído (trava 87). Os casos das clínicas (onboarding, teste acabando,
-- WhatsApp que caiu, check-in, retenção, cobrança) continuam desligados (DEC-266).
-- Pode rodar de novo: sim. Liga só o que está construído e desligado e ainda tem o estado com que entrou (`mudado_por`
-- = 'pr'): se o Jean já mexeu num deles pelo comando 81 (ligou ou desligou), a escolha dele fica.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- A linha do registro é do PR (o touch point continua com `mudado_por` = 'pr'); o "desfaz a última" do plano é das
-- respostas oficiais, não dos touch points.
WITH ligados AS (
  UPDATE ml.touch_points
     SET ligado = true, mudado_em = now()
   WHERE nome IN ('rxsync.ficha', 'rxsync.demonstracao', 'rxsync.mini_teste', 'rxsync.retomada')
     AND construido AND NOT ligado AND mudado_por = 'pr'
  RETURNING nome
)
INSERT INTO ml.touch_points_registro (nome, de, para)
SELECT nome, false, true FROM ligados;
