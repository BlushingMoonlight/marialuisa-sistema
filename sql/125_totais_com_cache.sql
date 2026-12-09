-- 125: os totais do diário com a escrita no cache (DEC-332).
-- O que é: desde o sql/123 (DEC-330), o diário guarda à parte os tokens escritos no cache de prompt
-- (tokens_cache_escrita), cobrados a 1,25x a entrada; o custo já os contava, mas os totais por dia e por mês do 22 não
-- somavam a coluna. Agora somam: a medida real do cache, depois do Merge, sai dos totais (a leitura e a escrita) e do
-- diário do 80 (Q-144 → DEC-332).
-- Quem usa: o workflow 22 (a ml.refazer_totais, a cada minuto) e quem lê os totais.
-- Pode rodar de novo: sim (ADD COLUMN IF NOT EXISTS e CREATE OR REPLACE). Os totais de antes ficam com 0 na coluna nova
-- até a próxima rodada do 22, que refaz desde ontem; os mais antigos não tinham escrita no cache separada.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.diario_dias ADD COLUMN IF NOT EXISTS tokens_cache_escrita bigint NOT NULL DEFAULT 0;
COMMENT ON COLUMN ml.diario_dias.tokens_cache_escrita IS 'A soma dos tokens escritos no cache de prompt no dia (ml.diario.tokens_cache_escrita, DEC-330, DEC-332).';
ALTER TABLE ml.diario_meses ADD COLUMN IF NOT EXISTS tokens_cache_escrita bigint NOT NULL DEFAULT 0;
COMMENT ON COLUMN ml.diario_meses.tokens_cache_escrita IS 'A soma dos tokens escritos no cache de prompt no mês (DEC-332).';

-- A ml.refazer_totais do sql/063, com a coluna nova (as colunas agora nomeadas no INSERT).
CREATE OR REPLACE FUNCTION ml.refazer_totais()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  v_de   date;
  v_mes  date;
  n integer;
BEGIN
  -- Uma rodada de cada vez (o minuto e o "Enviar agora" juntos não brigam).
  IF NOT pg_try_advisory_xact_lock(hashtext('ml.refazer_totais')) THEN RETURN 0; END IF;
  -- Desde ontem, ou desde o último dia guardado, se o 22 ficou parado mais tempo (nenhum dia fica de fora); no máximo
  -- os 6 meses que o diário guarda.
  v_de := GREATEST(LEAST(v_hoje - 1, COALESCE((SELECT max(dia) FROM ml.diario_dias), v_hoje - 1)), v_hoje - 186);
  v_mes := date_trunc('month', v_de)::date;
  DELETE FROM ml.diario_dias WHERE dia >= v_de;
  INSERT INTO ml.diario_dias (dia, papel, operacao, resultado, empresa, modelo, frente, missao_id, passos, contatos,
                              tokens_entrada, tokens_saida, tokens_cache, custo_usd, custo_reais, tokens_cache_escrita)
  SELECT (d.em AT TIME ZONE 'America/Sao_Paulo')::date, d.papel, d.operacao, d.resultado, COALESCE(d.empresa, ''),
         COALESCE(d.modelo, ''), COALESCE(d.frente, ''), COALESCE(d.missao_id, 0), count(*), count(DISTINCT d.apelido),
         sum(d.tokens_entrada), sum(d.tokens_saida), sum(d.tokens_cache), sum(d.custo_usd), sum(d.custo_reais),
         sum(d.tokens_cache_escrita)
  FROM ml.diario d
  WHERE d.em >= v_de::timestamp AT TIME ZONE 'America/Sao_Paulo'
  GROUP BY 1, 2, 3, 4, 5, 6, 7, 8;
  GET DIAGNOSTICS n = ROW_COUNT;
  DELETE FROM ml.diario_meses WHERE mes >= v_mes;
  INSERT INTO ml.diario_meses (mes, papel, operacao, resultado, empresa, modelo, frente, passos, tokens_entrada,
                               tokens_saida, tokens_cache, custo_usd, custo_reais, tokens_cache_escrita)
  SELECT date_trunc('month', dia)::date, papel, operacao, resultado, empresa, modelo, frente, sum(passos),
         sum(tokens_entrada), sum(tokens_saida), sum(tokens_cache), sum(custo_usd), sum(custo_reais),
         sum(tokens_cache_escrita)
  FROM ml.diario_dias WHERE dia >= v_mes
  GROUP BY 1, 2, 3, 4, 5, 6, 7;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.refazer_totais() IS 'Workflow 22, a cada minuto: refaz os totais do diário desde ontem (ou desde o último dia guardado, se ficou parado) e os dos meses desses dias, com a escrita no cache (DEC-217, DEC-332).';
REVOKE ALL ON FUNCTION ml.refazer_totais() FROM PUBLIC;
