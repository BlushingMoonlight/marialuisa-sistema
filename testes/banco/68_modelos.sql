-- Teste: a tabela de modelos (sql/062; DEC-205, trava 63). Os 6 papéis com o modelo de partida (a geração 5.6 desde o
-- sql/257, DEC-508); o modelo sem preço,
-- da empresa errada ou com a reserva que não é da OpenAI não entra; a Anthropic tem reserva e a OpenAI não; o
-- ml.modelo_do_papel devolve a linha. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; ok boolean;
BEGIN
  -- Os 6 papéis da empresa e o mordomo do site da AVX (sql/226, DEC-468), fora da empresa.
  ASSERT (SELECT count(*) FROM ml.modelos WHERE papel <> 'mordomo') = 6 AND (SELECT count(*) FROM ml.modelos) = 7, 'os 6 papéis e o mordomo';
  r := ml.modelo_do_papel('maria');
  ASSERT r->>'empresa' = 'anthropic' AND r->>'modelo' = 'claude-sonnet-5-6' AND r->>'reserva' = 'gpt-6.2-sol'
     AND r->>'esforco' = 'low' AND NOT (r->>'batch')::boolean, 'a Maria: ' || r::text;
  ASSERT (ml.modelo_do_papel('diretora')->>'batch')::boolean AND ml.modelo_do_papel('diretora')->>'modelo' = 'claude-opus-5-6', 'a Diretora';
  ASSERT ml.modelo_do_papel('ninguem') IS NULL, 'papel que não existe';
  ASSERT (SELECT precos ? 'claude-opus-5-5' FROM ml.ia_config WHERE id), 'o preço do Opus';
  -- Sem preço, da empresa errada, a reserva da Anthropic: não entra.
  BEGIN UPDATE ml.modelos SET modelo = 'modelo-inventado' WHERE papel = 'revisora'; ok := false;
  EXCEPTION WHEN raise_exception THEN ok := true; END;
  ASSERT ok, 'entrou modelo sem preço';
  BEGIN UPDATE ml.modelos SET modelo = 'gpt-6-luna' WHERE papel = 'revisora'; ok := false;
  EXCEPTION WHEN raise_exception THEN ok := true; END;
  ASSERT ok, 'entrou modelo da OpenAI como da Anthropic';
  BEGIN UPDATE ml.modelos SET reserva = 'claude-haiku-5-5' WHERE papel = 'revisora'; ok := false;
  EXCEPTION WHEN raise_exception THEN ok := true; END;
  ASSERT ok, 'entrou reserva da Anthropic';
  BEGIN UPDATE ml.modelos SET reserva = NULL WHERE papel = 'revisora'; ok := false;
  EXCEPTION WHEN check_violation THEN ok := true; END;
  ASSERT ok, 'a Anthropic ficou sem reserva';
  -- A Revisora na OpenAI (outra empresa que não a da Maria, DEC-205): sem reserva.
  BEGIN UPDATE ml.modelos SET empresa = 'openai', modelo = 'gpt-6-luna' WHERE papel = 'revisora'; ok := false;
  EXCEPTION WHEN check_violation THEN ok := true; END;
  ASSERT ok, 'a OpenAI ficou com reserva';
  UPDATE ml.modelos SET empresa = 'openai', modelo = 'gpt-6-luna', reserva = NULL, mudou_por = 'jean' WHERE papel = 'revisora';
  ASSERT ml.modelo_do_papel('revisora')->>'empresa' = 'openai', 'a troca para a OpenAI';
END
$t$;
ROLLBACK;
