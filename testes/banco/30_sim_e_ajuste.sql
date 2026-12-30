-- Teste: o ajuste e o "não" da ordem que espera o "pode" (DEC-124). O ajuste lê a ordem sem descartá-la, e a ordem
-- refeita toma o lugar dela; o "não" descarta, e o "pode" depois não acha nada. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb;
BEGIN
  ASSERT ml.ordem_esperando() IS NULL, 'achou ordem sem nenhuma';
  ASSERT ml.recusar_ultima_ordem()->>'motivo' = 'nada_esperando', 'recusou sem ordem';
  -- A ordem espera; o ajuste a lê, e ela continua esperando.
  r := ml.criar_ordem_pendente('retomar_missao', '{"missao_id": 7}');
  ASSERT ml.ordem_esperando()->>'comando' = 'retomar_missao', 'não achou a ordem que espera';
  ASSERT ml.ordem_esperando()->'campos'->>'missao_id' = '7', 'os campos não vieram';
  ASSERT ml.ordem_esperando() IS NOT NULL, 'ler a ordem a descartou';
  -- A ordem refeita (com o ajuste) toma o lugar da de antes, e o "pode" confirma a nova.
  r := ml.criar_ordem_pendente('retomar_missao', '{"missao_id": 8}');
  ASSERT ml.ordem_esperando()->'campos'->>'missao_id' = '8', 'a ordem refeita não tomou o lugar';
  r := ml.confirmar_ultima_ordem();
  ASSERT (r->>'ok')::boolean AND r->'campos'->>'missao_id' = '8', 'o pode não confirmou a ordem refeita';
  ASSERT ml.ordem_esperando() IS NULL, 'a confirmada continua esperando';
  -- O "não" logo depois do "pode": a ordem já rodou, e ele ouve como parar.
  ASSERT ml.recusar_ultima_ordem()->>'motivo' = 'ja_confirmada', 'o não tardio não disse que já rodou';
  -- O "não" descarta a que espera, e o "pode" depois não acha nada.
  r := ml.criar_ordem_pendente('retomar_missao', '{"missao_id": 9}');
  r := ml.recusar_ultima_ordem();
  ASSERT (r->>'ok')::boolean AND r->>'comando' = 'retomar_missao', 'o não não recusou';
  ASSERT ml.confirmar_ultima_ordem()->>'motivo' = 'nada_esperando', 'o pode confirmou a recusada';
  ASSERT ml.recusar_ultima_ordem()->>'motivo' = 'nada_esperando', 'recusou duas vezes';
  -- A vencida não é ajustada nem recusada.
  r := ml.criar_ordem_pendente('retomar_missao', '{"missao_id": 10}');
  UPDATE ml.ordens_pendentes SET expira_em = now() - interval '1 minute' WHERE usada_em IS NULL AND NOT descartada;
  ASSERT ml.ordem_esperando() IS NULL, 'a vencida apareceu para o ajuste';
  ASSERT ml.recusar_ultima_ordem()->>'motivo' = 'nada_esperando', 'recusou a vencida';
END
$t$;
ROLLBACK;
