-- Teste legado: as funções antigas do "pode" com código (ml.criar_ordem_pendente e ml.confirmar_ordem), que ficam no
-- banco mas o 17 não usa desde a DEC-097 (o "pode" sem código, pela ml.confirmar_ultima_ordem; teste 40_ordens.sql).
-- Continuam conferidas enquanto existirem (DEC-150). Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; c1 text; c2 text;
BEGIN
  c1 := ml.criar_ordem_pendente('criar_missao', '{"x":1}')->>'codigo';
  ASSERT c1 ~ '^[0-9]{6}$', 'código fora do formato';
  ASSERT ml.confirmar_ordem('000000x')->>'motivo' = 'codigo_errado', 'código errado rodou';
  -- Uma ordem nova (um detalhe mudou) descarta a que esperava.
  c2 := ml.criar_ordem_pendente('criar_missao', '{"x":2}')->>'codigo';
  ASSERT ml.confirmar_ordem(c1)->>'motivo' = 'descartada', 'a ordem antiga rodou depois da nova';
  r := ml.confirmar_ordem(c2);
  ASSERT (r->>'ok')::boolean AND r->'campos'->>'x' = '2', 'a ordem certa não rodou';
  ASSERT ml.confirmar_ordem(c2)->>'motivo' = 'ja_usada', 'a ordem rodou duas vezes';
  -- Vencida.
  c1 := ml.criar_ordem_pendente('aprovar_lote', '{}')->>'codigo';
  UPDATE ml.ordens_pendentes SET expira_em = now() - interval '1 second' WHERE codigo = c1;
  ASSERT ml.confirmar_ordem(c1)->>'motivo' = 'vencida', 'ordem vencida rodou';
END
$t$;
ROLLBACK;
