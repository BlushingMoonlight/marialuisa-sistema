-- Teste: a segunda tentativa do Claude e o cache de 1 hora na conta do gasto (sql/358; DEC-620, DEC-621, travas 62 e 65). Só números inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; ok boolean; v_ult bigint; v_cambio numeric := (SELECT cambio FROM ml.verba WHERE id); v_dia numeric;
  p jsonb := (SELECT precos FROM ml.ia_config WHERE id);
BEGIN
  -- Os ajustes: a segunda tentativa nasce ligada, e o cache de 1 hora, desligado até o sql/416, que o liga (DEC-677).
  ASSERT (SELECT segunda_tentativa AND cache_1h FROM ml.ia_config WHERE id), 'como os dois ajustes estão';
  -- Todo modelo que pode responder no lugar do Sonnet 5.6 e do Opus 5.6 tem preço.
  ASSERT p ?& ARRAY['claude-sonnet-5-5', 'claude-sonnet-5', 'claude-opus-5-5', 'claude-opus-5', 'claude-opus-4-8'], 'falta preço de um modelo da segunda tentativa';

  -- A segunda tentativa só no modelo com a marca: os cinco da documentação, e nenhum fora da lista (o Haiku, o Sonnet 5, o Opus 4.8, a OpenAI).
  ASSERT (SELECT array_agg(x.key ORDER BY x.key) FROM jsonb_each(p) x WHERE (x.value->>'segunda_tentativa')::boolean)
    = ARRAY['claude-opus-5', 'claude-opus-5-5', 'claude-opus-5-6', 'claude-sonnet-5-5', 'claude-sonnet-5-6'], 'os modelos com a marca';
  ASSERT NOT COALESCE((p #>> ARRAY['claude-haiku-5-5', 'segunda_tentativa'])::boolean, false) AND NOT COALESCE((p #>> ARRAY['claude-que-nao-existe', 'segunda_tentativa'])::boolean, false), 'fora da lista';

  -- A conta: 1 milhão de escrita no Sonnet 5.6 (entrada a 2 dólares) custa 2,50 por 5 minutos e 4 por 1 hora; metade de cada, 3,25.
  ASSERT ml.custo_da_resposta(p -> 'claude-sonnet-5-6', 0, 0, 0, 1000000) = 2.5, 'por 5 minutos';
  ASSERT ml.custo_da_resposta(p -> 'claude-sonnet-5-6', 0, 0, 0, 1000000, 1000000) = 4, 'por 1 hora';
  ASSERT ml.custo_da_resposta(p -> 'claude-sonnet-5-6', 0, 0, 0, 1000000, 500000) = 3.25, 'metade de cada';

  -- A chamada do 06 de antes da publicação (10 argumentos) continua valendo, e a escrita é a de 5 minutos.
  PERFORM ml.registrar_ia('maria', 'chat', 'claude-sonnet-5-6', 0::bigint, 0::bigint, 0::bigint, 1000000::bigint, 'ok', NULL::bigint, NULL::bigint);
  ASSERT (SELECT custo_usd = 2.5 AND tokens_cache_escrita_1h = 0 FROM ml.diario ORDER BY id DESC LIMIT 1), 'a chamada antiga';

  -- Uma resposta normal: uma linha.
  v_ult := (SELECT max(id) FROM ml.diario);
  r := ml.registrar_resposta_ia('maria', '[{"modelo": "claude-sonnet-5-6", "entrada": "1000000", "saida": "100000", "cache": "0", "escrita": "1000000", "escrita_1h": "1000000"}]', 'ok', NULL);
  ASSERT (SELECT count(*) = 1 AND bool_and(custo_usd = 2 + 1 + 4 AND tokens_cache_escrita = 1000000 AND tokens_cache_escrita_1h = 1000000 AND resultado = 'ok') FROM ml.diario WHERE id > v_ult), 'a resposta normal';
  ASSERT (r->>'custo_reais')::numeric = round(7 * v_cambio, 4), 'o custo devolvido';

  -- A recusa que outro modelo respondeu, depois de uma resposta cortada: três linhas, cada uma pelo preço do modelo dela, e o custo somado.
  v_ult := (SELECT max(id) FROM ml.diario);
  v_dia := (SELECT sum(custo_reais) FROM ml.diario);
  r := ml.registrar_resposta_ia('maria', '[
    {"modelo": "claude-sonnet-5-6", "entrada": "1000000", "saida": "0", "cache": "0", "escrita": "0", "escrita_1h": "0", "resultado": "descartada"},
    {"modelo": "claude-sonnet-5-6", "entrada": "1000000", "saida": "0", "cache": "0", "escrita": "0", "escrita_1h": "0", "resultado": "recusada"},
    {"modelo": "claude-sonnet-5", "entrada": "0", "saida": "0", "cache": "1000000", "escrita": "0", "escrita_1h": "0"}]', 'teste_de_troca', NULL);
  ASSERT (SELECT array_agg(modelo || ' ' || resultado || ' ' || trim_scale(custo_usd) ORDER BY id) FROM ml.diario WHERE id > v_ult)
    = ARRAY['claude-sonnet-5-6 descartada 2', 'claude-sonnet-5-6 recusada 2', 'claude-sonnet-5 teste_de_troca 0.2'],
    'as três linhas: ' || (SELECT array_agg(modelo || ' ' || resultado || ' ' || custo_usd ORDER BY id) FROM ml.diario WHERE id > v_ult)::text;
  ASSERT (r->>'custo_reais')::numeric = round(2 * v_cambio, 4) * 2 + round(0.2 * v_cambio, 4), 'o custo somado: ' || r::text;
  -- É pelo diário que o teto de verba soma: as três entram.
  ASSERT (SELECT sum(custo_reais) FROM ml.diario) - v_dia = 4.2 * v_cambio, 'o teto não vê as três';

  -- O modelo que a Anthropic escolher e não tiver preço aqui: conta pelo mais caro do Claude, e a resposta não se perde.
  r := ml.registrar_resposta_ia('maria', '[{"modelo": "claude-que-nao-existe", "entrada": "1000000", "saida": "0", "cache": "0", "escrita": "0"}]', 'ok', NULL);
  ASSERT (SELECT modelo ~ '^claude-' AND custo_usd = (SELECT max((x.value->>'entrada')::numeric) FROM jsonb_each(p) x WHERE x.value->>'provedor' = 'claude') FROM ml.diario ORDER BY id DESC LIMIT 1), 'o modelo sem preço';

  -- O que não pode: nenhuma tentativa, e a escrita de 1 hora maior que a escrita.
  BEGIN PERFORM ml.registrar_resposta_ia('maria', '[]', 'ok', NULL); ok := false; EXCEPTION WHEN raise_exception THEN ok := true; END; ASSERT ok, 'sem tentativa';
  BEGIN PERFORM ml.somar_uso('claude-sonnet-5-6', 0, 0, 0, 10, 11); ok := false; EXCEPTION WHEN raise_exception THEN ok := true; END; ASSERT ok, 'a parte maior que o todo';

  -- Uma versão só de cada função, fechada a quem é de fora.
  ASSERT (SELECT count(*) = 4 AND bool_and(NOT has_function_privilege('public', f.oid, 'EXECUTE')) FROM pg_proc f
    WHERE f.pronamespace = 'ml'::regnamespace AND f.proname IN ('custo_da_resposta', 'somar_uso', 'registrar_ia', 'registrar_resposta_ia')), 'sobrou versão antiga, ou ficou aberta';
END
$t$;
ROLLBACK;
