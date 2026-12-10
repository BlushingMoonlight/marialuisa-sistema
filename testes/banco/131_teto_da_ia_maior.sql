-- Teste: o teto da IA (DEC-343, sql/131): R$ 40 por dia e R$ 600 por mês. Só leitura.
DO $t$
BEGIN
  ASSERT (SELECT teto_dia_reais FROM ml.verba WHERE id) = 40, 'o teto do dia não é 40';
  ASSERT (SELECT teto_mes_reais FROM ml.verba WHERE id) = 600, 'o teto do mês não é 600';
  RAISE NOTICE 'ok: o teto da IA é R$ 40 por dia e R$ 600 por mês';
END $t$;
