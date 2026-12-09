-- Teste: os totais do diário somam a escrita no cache (sql/125, DEC-332). Dados inventados.
BEGIN;
DO $t$
DECLARE hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  INSERT INTO ml.diario (papel, operacao, resultado, empresa, modelo, tokens_entrada, tokens_saida, tokens_cache, tokens_cache_escrita, custo_usd, custo_reais)
  VALUES ('maria', 'chat', 'ok', 'anthropic', 'modelo-inventado', 100, 20, 900, 0, 0.01, 0.05),
         ('maria', 'chat', 'ok', 'anthropic', 'modelo-inventado', 100, 20, 0, 900, 0.02, 0.10),
         ('maria', 'chat', 'ok', 'anthropic', 'modelo-inventado', 50, 10, 0, 300, 0.01, 0.05);
  PERFORM ml.refazer_totais();
  ASSERT (SELECT tokens_cache_escrita = 1200 AND tokens_cache = 900 AND tokens_entrada = 250
          FROM ml.diario_dias WHERE dia = hoje AND papel = 'maria' AND operacao = 'chat' AND empresa = 'anthropic'),
    'os totais do dia: ' || (SELECT jsonb_agg(to_jsonb(d)) FROM ml.diario_dias d WHERE dia = hoje)::text;
  ASSERT (SELECT tokens_cache_escrita = 1200 FROM ml.diario_meses
          WHERE mes = date_trunc('month', hoje)::date AND papel = 'maria' AND operacao = 'chat' AND empresa = 'anthropic'), 'os totais do mês';
  -- Refazer de novo não soma duas vezes.
  PERFORM ml.refazer_totais();
  ASSERT (SELECT sum(tokens_cache_escrita) FROM ml.diario_dias WHERE dia = hoje AND papel = 'maria') = 1200, 'somou duas vezes';
END
$t$;
ROLLBACK;
