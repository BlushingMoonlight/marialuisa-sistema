-- Teste: a escrita no cache de prompt cobrada certo (sql/123; DEC-330, travas 62 e 65). Dados inventados (nenhum contato).
-- A escrita entra à parte e custa 1,25x a entrada, no diário e no gasto do ciclo; as assinaturas antigas (a do 83 e a
-- do 06 de antes) continuam e gravam a escrita zero; no Batch, a metade; a leitura do cache do Haiku 5.5 é um décimo da
-- entrada; o 71 e o 76 passam a escrita do Batch.
BEGIN;
DO $t$
DECLARE
  r jsonb; d ml.diario; ok boolean; v_antes numeric; v_depois numeric; v_esc bigint;
  v_preco jsonb := (SELECT precos FROM ml.ia_config WHERE id);
  v_ciclo date := ml.ciclo_de(now());
BEGIN
  -- O preço: a leitura do cache do Haiku 5.5 é um décimo da entrada; a do Sonnet 5.5 não mudou.
  ASSERT (v_preco #>> '{claude-haiku-5-5,cache_leitura}')::numeric = (v_preco #>> '{claude-haiku-5-5,entrada}')::numeric / 10,
    'a leitura do cache do Haiku: ' || (v_preco -> 'claude-haiku-5-5')::text;
  ASSERT (v_preco #>> '{claude-sonnet-5-5,cache_leitura}')::numeric = 0.1, 'a leitura do cache do Sonnet mudou';

  -- A conta num lugar só: 1 milhão de escrita no Sonnet 5.5 (entrada a 2 dólares) custa 2,50.
  ASSERT ml.custo_da_resposta(v_preco -> 'claude-sonnet-5-5', 0, 0, 0, 1000000) = 2.5, 'a escrita a 1,25x';
  ASSERT ml.custo_da_resposta(v_preco -> 'claude-sonnet-5-5', 1000000, 100000, 1000000, 0) = 2 + 1 + 0.1, 'a conta sem escrita mudou';

  -- O 06 novo: a escrita à parte, no diário e no ciclo.
  v_antes := COALESCE((SELECT custo_usd FROM ml.uso_ia WHERE modelo = 'claude-sonnet-5-5' AND ciclo = v_ciclo), 0);
  v_esc := COALESCE((SELECT tokens_cache_escrita FROM ml.uso_ia WHERE modelo = 'claude-sonnet-5-5' AND ciclo = v_ciclo), 0);
  r := ml.registrar_ia('maria', 'chat', 'claude-sonnet-5-5', 1000000::bigint, 0::bigint, 0::bigint, 1000000::bigint, 'ok', NULL::bigint, NULL::bigint, NULL::text);
  SELECT * INTO d FROM ml.diario WHERE operacao = 'chat' ORDER BY id DESC LIMIT 1;
  ASSERT d.custo_usd = 2 + 2.5 AND d.tokens_entrada = 1000000 AND d.tokens_cache_escrita = 1000000 AND NOT d.cache_acertou,
    'a linha do 06 com a escrita: ' || row_to_json(d)::text;
  ASSERT d.custo_reais = d.custo_usd * (SELECT cambio FROM ml.verba WHERE id), 'o custo em reais';
  v_depois := (SELECT custo_usd FROM ml.uso_ia WHERE modelo = 'claude-sonnet-5-5' AND ciclo = v_ciclo);
  ASSERT v_depois - v_antes = 4.5, 'o gasto do ciclo: ' || (v_depois - v_antes)::text;
  ASSERT (SELECT tokens_cache_escrita FROM ml.uso_ia WHERE modelo = 'claude-sonnet-5-5' AND ciclo = v_ciclo) = v_esc + 1000000, 'a escrita no ciclo';
  ASSERT (r->>'custo_reais')::numeric = round(4.5 * (SELECT cambio FROM ml.verba WHERE id), 4), 'o retorno: ' || r::text;

  -- A assinatura antiga (6 a 10 argumentos) continua: a escrita zero.
  r := ml.registrar_ia('maria', 'chat', 'claude-sonnet-5-5', 1000000, 0, 0, 0::bigint, 'ok', NULL, NULL, NULL);
  SELECT * INTO d FROM ml.diario WHERE operacao = 'chat' ORDER BY id DESC LIMIT 1;
  ASSERT d.custo_usd = 2 AND d.tokens_cache_escrita = 0, 'a assinatura antiga: ' || row_to_json(d)::text;
  r := ml.registrar_ia('maria', 'chat', 'claude-sonnet-5-5', 1000000, 0, 1000000, 0::bigint, 'teste_de_troca', NULL, NULL, NULL);
  SELECT * INTO d FROM ml.diario WHERE operacao = 'chat' ORDER BY id DESC LIMIT 1;
  ASSERT d.custo_usd = 2.1 AND d.resultado = 'teste_de_troca' AND d.cache_acertou, 'a assinatura antiga com o resultado';
  r := ml.somar_uso('claude-sonnet-5-5', 0, 0, 0, 0);
  ASSERT r ? 'custo_ciclo', 'o somar_uso antigo';

  -- O Batch: a metade, com a escrita a 1,25x; a assinatura antiga (a do 83) com a escrita zero.
  r := ml.registrar_ia_lote('pesquisadora', 'claude-haiku-5-5', 1000000::bigint, 0::bigint, 1000000::bigint, 2000000::bigint, 'ok');
  SELECT * INTO d FROM ml.diario WHERE operacao = 'batch' ORDER BY id DESC LIMIT 1;
  ASSERT d.custo_usd = (0.1 + 0.01 + 2 * 0.1 * 1.25) / 2 AND d.tokens_cache_escrita = 2000000 AND d.papel = 'pesquisadora',
    'a linha do Batch: ' || row_to_json(d)::text;
  r := ml.registrar_ia_lote('analista', 'claude-sonnet-5-5', 1000000, 0, 0);
  SELECT * INTO d FROM ml.diario WHERE operacao = 'batch' ORDER BY id DESC LIMIT 1;
  ASSERT d.custo_usd = 1 AND d.tokens_cache_escrita = 0 AND d.papel = 'analista', 'o Batch antigo: ' || row_to_json(d)::text;

  -- Tokens negativos não entram.
  BEGIN PERFORM ml.registrar_ia('maria', 'chat', 'claude-sonnet-5-5', 1::bigint, 0::bigint, 0::bigint, -1::bigint, 'ok', NULL::bigint, NULL::bigint, NULL::text); ok := false;
  EXCEPTION WHEN raise_exception THEN ok := true; END;
  ASSERT ok, 'a escrita negativa entrou';

  -- O 71 e o 76 passam a escrita do Batch; o 83 (travado) segue na assinatura antiga.
  ASSERT pg_get_functiondef('ml.fechar_lote_pesquisa(bigint, jsonb)'::regprocedure) ~ $r$x->>'escrita'$r$, 'o 71 sem a escrita';
  ASSERT pg_get_functiondef((SELECT p.oid FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                             WHERE n.nspname = 'ml' AND p.proname = 'fechar_plano_lote')) ~ 'escrita', 'o 76 sem a escrita';
  -- Ninguém de fora chama as novas.
  ASSERT NOT has_function_privilege('public', 'ml.registrar_ia(text, text, text, bigint, bigint, bigint, bigint, text, bigint, bigint, text)', 'EXECUTE'),
    'a registrar_ia nova aberta a todos';
END
$t$;
ROLLBACK;
