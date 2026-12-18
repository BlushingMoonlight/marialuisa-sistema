-- Dados inventados. Teste: o papel mordomo na tabela de modelos (sql/226, DEC-468): a linha do Haiku com a reserva do
-- mesmo porte; o diário aceita o papel e soma o gasto dele; o "trocar modelo" continua recusando o mordomo; um papel
-- que não existe continua fora da tabela.
BEGIN;
DO $t$
DECLARE r jsonb; d ml.diario;
BEGIN
  -- 1. A linha do mordomo.
  r := ml.modelo_do_papel('mordomo');
  ASSERT r->>'empresa' = 'anthropic' AND r->>'modelo' = 'claude-haiku-5-5' AND r->>'reserva' = 'gpt-6-luna'
     AND r->>'esforco' = 'low' AND NOT (r->>'batch')::boolean, 'a linha do mordomo: ' || COALESCE(r::text, 'nenhuma');
  -- 2. O diário aceita o papel mordomo, com o custo.
  PERFORM ml.registrar_ia('mordomo', 'chat', 'claude-haiku-5-5', 1000::bigint, 200::bigint, 0::bigint, 0::bigint, 'ok', NULL::bigint, NULL::bigint, NULL::text);
  SELECT * INTO d FROM ml.diario WHERE papel = 'mordomo' ORDER BY id DESC LIMIT 1;
  ASSERT FOUND AND d.modelo = 'claude-haiku-5-5' AND d.custo_usd > 0, 'o diário do mordomo: ' || COALESCE(row_to_json(d)::text, 'nenhum');
  -- 3. O "trocar modelo" não troca o mordomo (só por PR).
  ASSERT ml.trocar_modelo('{"papel": "mordomo", "empresa": "anthropic", "modelo": "claude-sonnet-5-5"}')->>'motivo' = 'papel_invalido', 'o trocar modelo aceitou o mordomo';
  -- 4. Papel fora da lista continua recusado.
  BEGIN
    INSERT INTO ml.modelos (papel, empresa, modelo, reserva) VALUES ('mordomo2', 'anthropic', 'claude-haiku-5-5', 'gpt-6-luna');
    RAISE EXCEPTION 'aceitou um papel fora da lista';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
END
$t$;
ROLLBACK;
