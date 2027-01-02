-- Teste: a tabela de modelos (sql/062; DEC-205, trava 63). Os papéis com o modelo de partida (a geração 5.6 desde o
-- sql/257, DEC-508); o modelo sem preço,
-- da OpenAI ou com a reserva que não é outro modelo do Claude não entra (DEC-687, sql/425); a reserva é obrigatória; o
-- ml.modelo_do_papel devolve a linha. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; ok boolean;
BEGIN
  -- A Maria, a Revisora e o mordomo do site da AVX (sql/226, DEC-468).
  ASSERT (SELECT count(*) FROM ml.modelos WHERE papel IN ('maria', 'revisora', 'mordomo')) = 3, 'os papéis e o mordomo';
  r := ml.modelo_do_papel('maria');
  ASSERT r->>'empresa' = 'anthropic' AND r->>'modelo' = 'claude-sonnet-5-6' AND r->>'reserva' = 'claude-sonnet-5-5'
     AND r->>'esforco' = 'low', 'a Maria: ' || r::text;
  ASSERT ml.modelo_do_papel('ninguem') IS NULL, 'papel que não existe';
  ASSERT (SELECT precos ? 'claude-opus-5-5' FROM ml.ia_config WHERE id), 'o preço do Opus';
  ASSERT (SELECT count(*) FROM ml.modelos WHERE papel IN ('revisora', 'mordomo') AND reserva = 'claude-sonnet-5-6') = 2, 'a reserva do Haiku';
  ASSERT NOT (SELECT ia_reserva FROM ml.estado_geral WHERE id), 'a reserva antiga ficou ligada';
  -- Sem preço, da OpenAI, a reserva da OpenAI ou o próprio modelo: não entra.
  BEGIN UPDATE ml.modelos SET modelo = 'modelo-inventado' WHERE papel = 'revisora'; ok := false;
  EXCEPTION WHEN raise_exception THEN ok := true; END;
  ASSERT ok, 'entrou modelo sem preço';
  BEGIN UPDATE ml.modelos SET modelo = 'gpt-6-luna' WHERE papel = 'revisora'; ok := false;
  EXCEPTION WHEN raise_exception THEN ok := true; END;
  ASSERT ok, 'entrou modelo da OpenAI como da Anthropic';
  BEGIN UPDATE ml.modelos SET reserva = 'gpt-6-luna' WHERE papel = 'revisora'; ok := false;
  EXCEPTION WHEN raise_exception THEN ok := true; END;
  ASSERT ok, 'entrou reserva da OpenAI';
  BEGIN UPDATE ml.modelos SET reserva = modelo WHERE papel = 'revisora'; ok := false;
  EXCEPTION WHEN raise_exception THEN ok := true; END;
  ASSERT ok, 'a reserva é o próprio modelo';
  BEGIN UPDATE ml.modelos SET reserva = NULL WHERE papel = 'revisora'; ok := false;
  EXCEPTION WHEN check_violation OR raise_exception THEN ok := true; END;
  ASSERT ok, 'ficou sem reserva';
  BEGIN UPDATE ml.modelos SET empresa = 'openai', modelo = 'gpt-6-luna', reserva = NULL WHERE papel = 'revisora'; ok := false;
  EXCEPTION WHEN raise_exception THEN ok := true; END;
  ASSERT ok, 'um papel foi para a OpenAI';
  UPDATE ml.modelos SET modelo = 'claude-sonnet-5-5', mudou_por = 'jean' WHERE papel = 'revisora';
  ASSERT ml.modelo_do_papel('revisora')->>'modelo' = 'claude-sonnet-5-5', 'a troca dentro do Claude';
END
$t$;
ROLLBACK;
