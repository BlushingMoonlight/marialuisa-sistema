-- 123: a escrita no cache de prompt cobrada certo (DEC-330, travas 62 e 65; ADR 0017, item 10).
-- O que é: a Anthropic cobra a escrita no cache (cache_creation_input_tokens) a 1,25x o preço da entrada, e a leitura
-- (cache_read_input_tokens) pelo preço de leitura de cada modelo. Até aqui, o 06, o 71 e o 76 somavam a escrita na
-- entrada e cobravam a 1,0x (conta a menos). Agora a escrita vem à parte: o diário e o gasto do ciclo guardam os
-- tokens dela, e o custo dela é a entrada vezes 1,25. A leitura do cache do Claude Haiku 5.5 estava igual à entrada
-- (0,10 o milhão); a de verdade é um décimo da entrada (0,01).
-- Quem usa: o workflow 06 (a "Somar o gasto"), o 71 (a ml.fechar_lote_pesquisa) e o 76 (a ml.fechar_plano_lote). O 83
-- (travado) continua chamando a ml.fechar_analise_lote do 091, que usa a assinatura antiga: a escrita dele segue somada
-- na entrada, a 1,0x, até um PR travado dele.
-- Pode rodar de novo: sim (ADD COLUMN IF NOT EXISTS, CREATE OR REPLACE, e o preço por jsonb_set).
-- O que entra:
-- - ml.diario.tokens_cache_escrita e ml.uso_ia.tokens_cache_escrita: os tokens escritos no cache;
-- - ml.somar_uso, ml.registrar_ia e ml.registrar_ia_lote com a escrita à parte (um argumento a mais, sem padrão, para não
--   haver dúvida entre as duas); as assinaturas antigas continuam e chamam as novas com a escrita zero, e o que já chama
--   não quebra;
-- - ml.fechar_lote_pesquisa e ml.fechar_plano_lote: leem a escrita ("escrita") do resultado do Batch;
-- - o preço da leitura do cache do Claude Haiku 5.5.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- As colunas ----------
ALTER TABLE ml.diario ADD COLUMN IF NOT EXISTS tokens_cache_escrita bigint NOT NULL DEFAULT 0 CHECK (tokens_cache_escrita >= 0);
COMMENT ON COLUMN ml.diario.tokens_cache_escrita IS 'Tokens escritos no cache de prompt (cache_creation_input_tokens), cobrados a 1,25x a entrada (DEC-330); fora de tokens_entrada.';
COMMENT ON COLUMN ml.diario.tokens_entrada IS 'Tokens de entrada sem cache (gen_ai.usage.input_tokens); desde a DEC-330, sem a escrita no cache, que fica em tokens_cache_escrita.';

ALTER TABLE ml.uso_ia ADD COLUMN IF NOT EXISTS tokens_cache_escrita bigint NOT NULL DEFAULT 0;
COMMENT ON COLUMN ml.uso_ia.tokens_cache_escrita IS 'Tokens escritos no cache de prompt no ciclo, cobrados a 1,25x a entrada (DEC-330).';

-- ---------- O preço ----------
-- A leitura do cache do Claude Haiku 5.5: um décimo da entrada que está na tabela (0,10 o milhão, então 0,01).
UPDATE ml.ia_config
SET precos = jsonb_set(precos, '{claude-haiku-5-5,cache_leitura}', to_jsonb(round((precos #>> '{claude-haiku-5-5,entrada}')::numeric / 10, 6)))
WHERE id AND precos ? 'claude-haiku-5-5' AND precos #>> '{claude-haiku-5-5,entrada}' IS NOT NULL;

-- ---------- O gasto do ciclo ----------
-- A conta do custo de uma resposta, em dólares, num lugar só: a entrada, a saída, a leitura do cache pelo preço dela e
-- a escrita no cache a 1,25x a entrada (o cache de 5 minutos, o único que os workflows usam).
CREATE OR REPLACE FUNCTION ml.custo_da_resposta(p_preco jsonb, p_entrada bigint, p_saida bigint, p_cache bigint, p_cache_escrita bigint)
RETURNS numeric
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT (COALESCE(p_entrada, 0) * (p_preco->>'entrada')::numeric
        + COALESCE(p_saida, 0) * (p_preco->>'saida')::numeric
        + COALESCE(p_cache, 0) * (p_preco->>'cache_leitura')::numeric
        + COALESCE(p_cache_escrita, 0) * (p_preco->>'entrada')::numeric * 1.25) / 1000000;
$fn$;
COMMENT ON FUNCTION ml.custo_da_resposta(jsonb, bigint, bigint, bigint, bigint) IS 'O custo de uma resposta da IA em dólares pelo preço do modelo: a escrita no cache a 1,25x a entrada (DEC-330).';
REVOKE ALL ON FUNCTION ml.custo_da_resposta(jsonb, bigint, bigint, bigint, bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.somar_uso(p_modelo text, p_entrada bigint, p_saida bigint, p_cache bigint, p_cache_escrita bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_cfg    ml.ia_config;
  v_preco  jsonb;
  v_ciclo  date := ml.ciclo_de(now());
  v_custo  numeric;
  v_total  numeric;
BEGIN
  SELECT * INTO v_cfg FROM ml.ia_config WHERE id;
  v_preco := v_cfg.precos -> p_modelo;
  IF v_preco IS NULL THEN RAISE EXCEPTION 'modelo sem preço na ml.ia_config'; END IF;
  IF p_entrada < 0 OR p_saida < 0 OR p_cache < 0 OR p_cache_escrita < 0 THEN RAISE EXCEPTION 'tokens negativos'; END IF;
  v_custo := ml.custo_da_resposta(v_preco, p_entrada, p_saida, p_cache, p_cache_escrita);
  INSERT INTO ml.uso_ia (ciclo, modelo, tokens_entrada, tokens_saida, tokens_cache, tokens_cache_escrita, custo_usd)
  VALUES (v_ciclo, p_modelo, COALESCE(p_entrada, 0), COALESCE(p_saida, 0), COALESCE(p_cache, 0), COALESCE(p_cache_escrita, 0), v_custo)
  ON CONFLICT (ciclo, modelo) DO UPDATE SET
    tokens_entrada       = ml.uso_ia.tokens_entrada + EXCLUDED.tokens_entrada,
    tokens_saida         = ml.uso_ia.tokens_saida + EXCLUDED.tokens_saida,
    tokens_cache         = ml.uso_ia.tokens_cache + EXCLUDED.tokens_cache,
    tokens_cache_escrita = ml.uso_ia.tokens_cache_escrita + EXCLUDED.tokens_cache_escrita,
    custo_usd            = ml.uso_ia.custo_usd + EXCLUDED.custo_usd;
  SELECT COALESCE(sum(u.custo_usd), 0) INTO v_total FROM ml.uso_ia u WHERE u.ciclo = v_ciclo;
  RETURN jsonb_build_object('custo_ciclo', round(v_total, 4));
END
$fn$;
COMMENT ON FUNCTION ml.somar_uso(text, bigint, bigint, bigint, bigint) IS 'Soma o gasto de uma resposta da IA, em números, com a escrita no cache à parte e a 1,25x a entrada (DEC-069, DEC-330).';
REVOKE ALL ON FUNCTION ml.somar_uso(text, bigint, bigint, bigint, bigint) FROM PUBLIC;

-- A assinatura antiga: a escrita zero.
CREATE OR REPLACE FUNCTION ml.somar_uso(p_modelo text, p_entrada bigint, p_saida bigint, p_cache bigint)
RETURNS jsonb
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.somar_uso(p_modelo, p_entrada, p_saida, p_cache, 0::bigint);
$fn$;
COMMENT ON FUNCTION ml.somar_uso(text, bigint, bigint, bigint) IS 'A assinatura antiga do gasto de uma resposta: a mesma conta, com a escrita no cache zero (DEC-069, DEC-161, DEC-330).';

-- ---------- O registro de cada resposta ----------
-- A nova: a escrita no cache é o sétimo argumento, sem padrão; a antiga (10 argumentos, os 4 últimos com padrão)
-- continua e chama esta com a escrita zero. Com 11 argumentos só esta serve; com menos, só a antiga.
CREATE OR REPLACE FUNCTION ml.registrar_ia(p_papel text, p_operacao text, p_modelo text, p_entrada bigint, p_saida bigint,
                                           p_cache bigint, p_cache_escrita bigint, p_resultado text, p_missao bigint,
                                           p_contato bigint, p_frente text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_preco jsonb; v_custo numeric; v_cambio numeric; r jsonb; v_manual text;
BEGIN
  r := ml.somar_uso(p_modelo, p_entrada, p_saida, p_cache, COALESCE(p_cache_escrita, 0));
  v_preco := (SELECT precos -> p_modelo FROM ml.ia_config WHERE id);
  v_custo := ml.custo_da_resposta(v_preco, p_entrada, p_saida, p_cache, p_cache_escrita);
  v_cambio := (SELECT cambio FROM ml.verba WHERE id);
  v_manual := (SELECT commit_origem FROM ml.manuais WHERE papel = 'papel_' || p_papel);
  -- A missão vem do contato, quando quem chamou passou só o contato (o 21).
  p_missao := COALESCE(p_missao, (SELECT missao_id FROM ml.contatos WHERE id = p_contato));
  INSERT INTO ml.diario (papel, manual_versao, operacao, de_quem, para_quem, missao_id, frente, apelido, resultado, empresa,
                         modelo, tokens_entrada, tokens_saida, tokens_cache, tokens_cache_escrita, custo_usd, custo_reais, cache_acertou)
  VALUES (p_papel, v_manual, p_operacao, p_papel, CASE WHEN v_preco->>'provedor' = 'claude' THEN 'anthropic' ELSE 'openai' END,
          p_missao, p_frente, ml.apelido_do_contato(p_contato), COALESCE(p_resultado, 'ok'),
          CASE WHEN v_preco->>'provedor' = 'claude' THEN 'anthropic' ELSE 'openai' END, p_modelo,
          COALESCE(p_entrada, 0), COALESCE(p_saida, 0), COALESCE(p_cache, 0), COALESCE(p_cache_escrita, 0), v_custo, v_custo * v_cambio,
          COALESCE(p_cache, 0) > 0);
  RETURN r || jsonb_build_object('custo_reais', round(v_custo * v_cambio, 4));
END
$fn$;
COMMENT ON FUNCTION ml.registrar_ia(text, text, text, bigint, bigint, bigint, bigint, text, bigint, bigint, text) IS 'O 06: soma o gasto (ml.somar_uso) e grava a linha do diário com o custo em reais, com a escrita no cache à parte e a 1,25x a entrada (DEC-217, DEC-225, DEC-330).';
REVOKE ALL ON FUNCTION ml.registrar_ia(text, text, text, bigint, bigint, bigint, bigint, text, bigint, bigint, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.registrar_ia(p_papel text, p_operacao text, p_modelo text, p_entrada bigint, p_saida bigint,
                                           p_cache bigint, p_resultado text DEFAULT 'ok', p_missao bigint DEFAULT NULL,
                                           p_contato bigint DEFAULT NULL, p_frente text DEFAULT NULL)
RETURNS jsonb
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.registrar_ia(p_papel, p_operacao, p_modelo, p_entrada, p_saida, p_cache, 0::bigint, p_resultado, p_missao, p_contato, p_frente);
$fn$;
COMMENT ON FUNCTION ml.registrar_ia(text, text, text, bigint, bigint, bigint, text, bigint, bigint, text) IS 'A assinatura antiga: o mesmo registro, com a escrita no cache zero (DEC-217, DEC-225, DEC-330).';

-- ---------- O Batch ----------
CREATE OR REPLACE FUNCTION ml.registrar_ia_lote(p_papel text, p_modelo text, p_entrada bigint, p_saida bigint, p_cache bigint,
                                                p_cache_escrita bigint, p_resultado text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_preco jsonb; v_custo numeric; v_cambio numeric; r jsonb;
BEGIN
  r := ml.somar_uso(p_modelo, ceil(COALESCE(p_entrada, 0) / 2.0)::bigint, ceil(COALESCE(p_saida, 0) / 2.0)::bigint,
                    ceil(COALESCE(p_cache, 0) / 2.0)::bigint, ceil(COALESCE(p_cache_escrita, 0) / 2.0)::bigint);
  v_preco := (SELECT precos -> p_modelo FROM ml.ia_config WHERE id);
  v_custo := ml.custo_da_resposta(v_preco, p_entrada, p_saida, p_cache, p_cache_escrita) / 2;
  v_custo := COALESCE(v_custo, 0);   -- o modelo sem preço não trava o lote; o gatilho da tabela de modelos já exige o preço
  v_cambio := (SELECT cambio FROM ml.verba WHERE id);
  INSERT INTO ml.diario (papel, manual_versao, operacao, de_quem, para_quem, resultado, empresa, modelo,
                         tokens_entrada, tokens_saida, tokens_cache, tokens_cache_escrita, custo_usd, custo_reais, cache_acertou)
  VALUES (p_papel, (SELECT commit_origem FROM ml.manuais WHERE papel = 'papel_' || p_papel), 'batch', p_papel, 'anthropic',
          CASE WHEN p_resultado ~ '^[a-z_]{1,40}$' THEN p_resultado ELSE 'ok' END, 'anthropic', p_modelo,
          COALESCE(p_entrada, 0), COALESCE(p_saida, 0), COALESCE(p_cache, 0), COALESCE(p_cache_escrita, 0), v_custo, v_custo * v_cambio,
          COALESCE(p_cache, 0) > 0);
  RETURN r || jsonb_build_object('custo_reais', round(v_custo * v_cambio, 4));
END
$fn$;
COMMENT ON FUNCTION ml.registrar_ia_lote(text, text, bigint, bigint, bigint, bigint, text) IS 'O custo de uma resposta do Batch, pela metade do preço, com a escrita no cache à parte e a 1,25x a entrada, no diário (operação batch) e no ciclo dos créditos (DEC-205, DEC-240, DEC-330, travas 62 e 65).';
REVOKE ALL ON FUNCTION ml.registrar_ia_lote(text, text, bigint, bigint, bigint, bigint, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.registrar_ia_lote(p_papel text, p_modelo text, p_entrada bigint, p_saida bigint, p_cache bigint,
                                                p_resultado text DEFAULT 'ok')
RETURNS jsonb
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.registrar_ia_lote(p_papel, p_modelo, p_entrada, p_saida, p_cache, 0::bigint, p_resultado);
$fn$;
COMMENT ON FUNCTION ml.registrar_ia_lote(text, text, bigint, bigint, bigint, text) IS 'A assinatura antiga (o 83, pela ml.fechar_analise_lote): o mesmo custo do Batch, com a escrita no cache zero (DEC-205, DEC-240, DEC-330).';

-- ---------- O 71 e o 76: a escrita do Batch ----------
-- A escrita no cache que voltou do Batch ("escrita", só dígitos); sem ela, zero.
CREATE OR REPLACE FUNCTION ml.fechar_lote_pesquisa(p_lote bigint, p_resultados jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE lt ml.pesquisa_lotes; x jsonb; v_lead bigint; v_fichas integer := 0; v_falhas integer := 0; v_vistos bigint[] := '{}';
        num CONSTANT text := '^[0-9]{1,12}$';
BEGIN
  SELECT * INTO lt FROM ml.pesquisa_lotes WHERE id = p_lote FOR UPDATE;
  IF NOT FOUND OR lt.estado <> 'enviado' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'lote_fechado'); END IF;
  FOR x IN SELECT y FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_resultados) = 'array' THEN p_resultados ELSE '[]'::jsonb END) y LOOP
    v_lead := CASE WHEN x->>'lead_id' ~ '^[0-9]{1,18}$' THEN (x->>'lead_id')::bigint END;
    -- Só os leads do lote, cada um uma vez (uma resposta repetida não cobra duas vezes).
    IF v_lead IS NULL OR NOT (v_lead = ANY (lt.leads)) OR v_lead = ANY (v_vistos) THEN CONTINUE; END IF;
    v_vistos := v_vistos || v_lead;
    IF (x->>'entrada') ~ num THEN
      PERFORM ml.registrar_ia_lote('pesquisadora', lt.modelo, (x->>'entrada')::bigint,
                                   CASE WHEN (x->>'saida') ~ num THEN (x->>'saida')::bigint ELSE 0 END,
                                   CASE WHEN (x->>'cache') ~ num THEN (x->>'cache')::bigint ELSE 0 END,
                                   CASE WHEN (x->>'escrita') ~ num THEN (x->>'escrita')::bigint ELSE 0 END,
                                   CASE WHEN (x->>'ok') = 'true' THEN 'ok' ELSE 'falhou' END);
    END IF;
    IF (x->>'ok') = 'true' AND EXISTS (SELECT 1 FROM ml.leads WHERE id = v_lead AND estado = 'pesquisando') THEN
      PERFORM ml.gravar_ficha_lead(v_lead, x->'fatos', lt.modelo);
      v_fichas := v_fichas + 1;
    END IF;
  END LOOP;
  UPDATE ml.leads SET estado = 'falhou', mudou_em = now() WHERE id = ANY (lt.leads) AND estado = 'pesquisando';
  GET DIAGNOSTICS v_falhas = ROW_COUNT;
  UPDATE ml.pesquisa_lotes SET estado = 'fechado', fechado_em = now() WHERE id = p_lote;
  RETURN jsonb_build_object('ok', true, 'fichas', v_fichas, 'falhas', v_falhas);
END
$fn$;
COMMENT ON FUNCTION ml.fechar_lote_pesquisa(bigint, jsonb) IS 'Workflow 71: grava as fichas e o custo do que voltou do Batch (com a escrita no cache à parte, DEC-330) e fecha o lote; o lead sem resposta boa vira falhou (DEC-240).';
REVOKE ALL ON FUNCTION ml.fechar_lote_pesquisa(bigint, jsonb) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.fechar_plano_lote(p_plano bigint, p_resultado jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE pl ml.planos;
BEGIN
  SELECT * INTO pl FROM ml.planos WHERE id = p_plano AND estado = 'pedido' AND caminho = 'batch' FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'plano_nao_pedido'); END IF;
  IF COALESCE((p_resultado->>'entrada')::bigint, 0) + COALESCE((p_resultado->>'saida')::bigint, 0) > 0 THEN
    PERFORM ml.registrar_ia_lote('diretora', pl.modelo, (p_resultado->>'entrada')::bigint, (p_resultado->>'saida')::bigint,
                                 COALESCE((p_resultado->>'cache')::bigint, 0), COALESCE((p_resultado->>'escrita')::bigint, 0),
                                 CASE WHEN (p_resultado->>'ok')::boolean THEN 'ok' ELSE 'falhou' END);
  END IF;
  RETURN ml.gravar_plano(p_plano, p_resultado->'plano', COALESCE((p_resultado->>'ok')::boolean, false));
END
$fn$;
COMMENT ON FUNCTION ml.fechar_plano_lote(bigint, jsonb) IS 'Workflow 76: o plano que voltou do Batch, com o custo no diário pela metade do preço e a escrita no cache à parte (DEC-205, DEC-243, DEC-330, travas 62 e 65).';
REVOKE ALL ON FUNCTION ml.fechar_plano_lote(bigint, jsonb) FROM PUBLIC;
