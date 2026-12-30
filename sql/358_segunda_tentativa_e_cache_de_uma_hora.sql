-- 358_segunda_tentativa_e_cache_de_uma_hora.sql
-- O que é: dois ajustes da IA na ml.ia_config e a conta do gasto certa com eles (DEC-620, DEC-621; travas 62 e 65).
--   1. segunda_tentativa (ligada): na recusa, o próprio Claude tenta com outro modelo dele, no mesmo pedido. É beta: para desligar,
--      UPDATE ml.ia_config SET segunda_tentativa = false WHERE id;   (vale na mensagem seguinte, sem publicar nada)
--      Isso tira o beta e o fallbacks; a versão da API e os 8.000 tokens de saída só voltam por PR.
--   2. cache_1h (DESLIGADO): o texto fixo fica 1 hora no cache, e não 5 minutos. Só liga depois de medir (a consulta está na DEC-621).
--   3. O preço dos modelos que podem responder na segunda tentativa.
--   4. A escrita no cache por 1 hora custa 2x a entrada; a de 5 minutos continua a 1,25x. O diário guarda quanto foi por 1 hora.
--   5. A ml.registrar_resposta_ia soma cada tentativa de uma resposta pelo preço do modelo que rodou.
-- Quem usa: o 06. Pode rodar de novo: sim (não volta o ajuste que já mudou). Apaga dado: não.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. Os ajustes ----------
ALTER TABLE ml.ia_config ADD COLUMN IF NOT EXISTS segunda_tentativa boolean NOT NULL DEFAULT true;
COMMENT ON COLUMN ml.ia_config.segunda_tentativa IS 'Na recusa, o próprio Claude tenta com outro modelo dele no mesmo pedido (beta da Anthropic, DEC-620). Falso desliga na mensagem seguinte.';
ALTER TABLE ml.ia_config ADD COLUMN IF NOT EXISTS cache_1h boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ml.ia_config.cache_1h IS 'O texto fixo do pedido ao Claude fica 1 hora no cache (a escrita a 2x a entrada), e não 5 minutos (1,25x). Desligado até a medida dos intervalos (DEC-621).';

-- ---------- 2. Os preços ----------
-- Por milhão de tokens, em dólares (a tabela da Anthropic, conferida em 29/12/2026): os que a segunda tentativa pode usar no lugar do
-- Sonnet 5.6 (o Sonnet 5.5, que já está aqui, e o Sonnet 5) e do Opus 5.6 (o Opus 5.5, que já está aqui, o Opus 5 e o Opus 4.8).
UPDATE ml.ia_config SET precos = '{
  "claude-sonnet-5-5": {"provedor": "claude", "entrada": 2, "saida": 10, "cache_leitura": 0.1},
  "claude-sonnet-5":   {"provedor": "claude", "entrada": 2, "saida": 10, "cache_leitura": 0.2},
  "claude-opus-5-5":   {"provedor": "claude", "entrada": 4, "saida": 20, "cache_leitura": 0.2},
  "claude-opus-5":     {"provedor": "claude", "entrada": 5, "saida": 25, "cache_leitura": 0.5},
  "claude-opus-4-8":   {"provedor": "claude", "entrada": 5, "saida": 25, "cache_leitura": 0.5}
}'::jsonb || precos
WHERE id;

-- Os modelos que têm reserva na documentação da Anthropic (conferida em 29/12/2026) levam a marca; só a eles o 06 pede a segunda tentativa.
-- O modelo sem a marca (o Haiku, um antigo, um novo) vai sem ela. A marca do modelo novo entra por SQL novo, com o preço dele.
UPDATE ml.ia_config SET precos = (SELECT jsonb_object_agg(p.key, CASE WHEN p.key IN ('claude-sonnet-5-5', 'claude-sonnet-5-6', 'claude-opus-5', 'claude-opus-5-5', 'claude-opus-5-6')
    THEN p.value || '{"segunda_tentativa": true}' ELSE p.value END) FROM jsonb_each(precos) p)
WHERE id;
COMMENT ON COLUMN ml.ia_config.precos IS 'Por modelo: provedor, o preço por milhão de tokens de entrada, de saída e de leitura do cache, e a marca segunda_tentativa no que tem reserva na Anthropic (DEC-620).';

-- ---------- 3. A escrita no cache por 1 hora ----------
ALTER TABLE ml.diario ADD COLUMN IF NOT EXISTS tokens_cache_escrita_1h bigint NOT NULL DEFAULT 0;
COMMENT ON COLUMN ml.diario.tokens_cache_escrita_1h IS 'Dos tokens_cache_escrita, quantos foram por 1 hora, cobrados a 2x a entrada; o resto, a 1,25x (DEC-621).';

-- As três de antes saem: o argumento novo é o último e tem padrão, e a chamada antiga (a do 06 até a publicação) continua valendo.
DROP FUNCTION IF EXISTS ml.custo_da_resposta(jsonb, bigint, bigint, bigint, bigint);
CREATE OR REPLACE FUNCTION ml.custo_da_resposta(p_preco jsonb, p_entrada bigint, p_saida bigint, p_cache bigint, p_cache_escrita bigint,
                                                p_cache_escrita_1h bigint DEFAULT 0)
RETURNS numeric
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A escrita é o total; a de 1 hora é a parte dela que custa 2x, e não 1,25x: a diferença entra por cima.
  SELECT (COALESCE(p_entrada, 0) * (p_preco->>'entrada')::numeric
        + COALESCE(p_saida, 0) * (p_preco->>'saida')::numeric
        + COALESCE(p_cache, 0) * (p_preco->>'cache_leitura')::numeric
        + COALESCE(p_cache_escrita, 0) * (p_preco->>'entrada')::numeric * 1.25
        + COALESCE(p_cache_escrita_1h, 0) * (p_preco->>'entrada')::numeric * 0.75) / 1000000;
$fn$;
COMMENT ON FUNCTION ml.custo_da_resposta(jsonb, bigint, bigint, bigint, bigint, bigint) IS 'O custo de uma resposta da IA em dólares pelo preço do modelo: a escrita no cache a 1,25x a entrada (DEC-330), e a parte dela que é por 1 hora, a 2x (DEC-621).';
REVOKE ALL ON FUNCTION ml.custo_da_resposta(jsonb, bigint, bigint, bigint, bigint, bigint) FROM PUBLIC;

DROP FUNCTION IF EXISTS ml.somar_uso(text, bigint, bigint, bigint, bigint);
CREATE OR REPLACE FUNCTION ml.somar_uso(p_modelo text, p_entrada bigint, p_saida bigint, p_cache bigint, p_cache_escrita bigint,
                                        p_cache_escrita_1h bigint DEFAULT 0)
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
  IF p_cache_escrita_1h < 0 OR p_cache_escrita_1h > COALESCE(p_cache_escrita, 0) THEN RAISE EXCEPTION 'a escrita de 1 hora é parte da escrita'; END IF;
  v_custo := ml.custo_da_resposta(v_preco, p_entrada, p_saida, p_cache, p_cache_escrita, p_cache_escrita_1h);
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
COMMENT ON FUNCTION ml.somar_uso(text, bigint, bigint, bigint, bigint, bigint) IS 'Soma o gasto de uma resposta da IA, em números, com a escrita no cache à parte (DEC-069, DEC-330) e a de 1 hora dentro dela (DEC-621).';
REVOKE ALL ON FUNCTION ml.somar_uso(text, bigint, bigint, bigint, bigint, bigint) FROM PUBLIC;

DROP FUNCTION IF EXISTS ml.registrar_ia(text, text, text, bigint, bigint, bigint, bigint, text, bigint, bigint);
CREATE OR REPLACE FUNCTION ml.registrar_ia(p_papel text, p_operacao text, p_modelo text, p_entrada bigint, p_saida bigint,
                                           p_cache bigint, p_cache_escrita bigint, p_resultado text, p_missao bigint,
                                           p_contato bigint, p_cache_escrita_1h bigint DEFAULT 0)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_preco jsonb; v_custo numeric; v_cambio numeric; r jsonb; v_manual text;
BEGIN
  r := ml.somar_uso(p_modelo, p_entrada, p_saida, p_cache, COALESCE(p_cache_escrita, 0), COALESCE(p_cache_escrita_1h, 0));
  v_preco := (SELECT precos -> p_modelo FROM ml.ia_config WHERE id);
  v_custo := ml.custo_da_resposta(v_preco, p_entrada, p_saida, p_cache, p_cache_escrita, p_cache_escrita_1h);
  v_cambio := (SELECT cambio FROM ml.verba WHERE id);
  v_manual := (SELECT commit_origem FROM ml.manuais WHERE papel = 'papel_' || p_papel);
  -- A missão vem do contato, quando quem chamou passou só o contato (o 21).
  p_missao := COALESCE(p_missao, (SELECT missao_id FROM ml.contatos WHERE id = p_contato));
  INSERT INTO ml.diario (papel, manual_versao, operacao, de_quem, para_quem, missao_id, apelido, resultado, empresa,
                         modelo, tokens_entrada, tokens_saida, tokens_cache, tokens_cache_escrita, tokens_cache_escrita_1h, custo_usd, custo_reais, cache_acertou)
  VALUES (p_papel, v_manual, p_operacao, p_papel, CASE WHEN v_preco->>'provedor' = 'claude' THEN 'anthropic' ELSE 'openai' END,
          p_missao, ml.apelido_do_contato(p_contato), COALESCE(p_resultado, 'ok'),
          CASE WHEN v_preco->>'provedor' = 'claude' THEN 'anthropic' ELSE 'openai' END, p_modelo,
          COALESCE(p_entrada, 0), COALESCE(p_saida, 0), COALESCE(p_cache, 0), COALESCE(p_cache_escrita, 0), COALESCE(p_cache_escrita_1h, 0), v_custo, v_custo * v_cambio,
          COALESCE(p_cache, 0) > 0);
  RETURN r || jsonb_build_object('custo_reais', round(v_custo * v_cambio, 4));
END
$fn$;
COMMENT ON FUNCTION ml.registrar_ia(text, text, text, bigint, bigint, bigint, bigint, text, bigint, bigint, bigint) IS 'Soma o gasto de uma chamada à IA (ml.somar_uso) e grava a linha do diário com o custo em reais, com a escrita no cache à parte (DEC-217, DEC-225, DEC-330) e a de 1 hora dentro dela (DEC-621).';
REVOKE ALL ON FUNCTION ml.registrar_ia(text, text, text, bigint, bigint, bigint, bigint, text, bigint, bigint, bigint) FROM PUBLIC;

-- ---------- 4. As tentativas de uma resposta ----------
CREATE OR REPLACE FUNCTION ml.registrar_resposta_ia(p_papel text, p_tentativas jsonb, p_resultado text, p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  x jsonb; r jsonb; v_reais numeric := 0; v_modelo text;
  v_precos jsonb := (SELECT precos FROM ml.ia_config WHERE id);
BEGIN
  IF jsonb_typeof(p_tentativas) IS DISTINCT FROM 'array' OR jsonb_array_length(p_tentativas) = 0 THEN RAISE EXCEPTION 'resposta sem tentativa'; END IF;
  FOR x IN SELECT t FROM jsonb_array_elements(p_tentativas) WITH ORDINALITY AS q(t, n) ORDER BY q.n LOOP
    v_modelo := x->>'modelo';
    -- O modelo da segunda tentativa quem escolhe é a Anthropic: se vier um sem preço aqui, conta pelo mais caro do Claude (a mais, nunca a
    -- menos), e a resposta não se perde. O modelo pedido sempre tem preço (trava 63).
    IF NOT v_precos ? COALESCE(v_modelo, '') THEN
      v_modelo := (SELECT p.key FROM jsonb_each(v_precos) p WHERE p.value->>'provedor' = 'claude' ORDER BY (p.value->>'saida')::numeric DESC, p.key LIMIT 1);
    END IF;
    r := ml.registrar_ia(p_papel, 'chat', v_modelo, (x->>'entrada')::bigint, (x->>'saida')::bigint, (x->>'cache')::bigint, (x->>'escrita')::bigint,
                         COALESCE(x->>'resultado', p_resultado), NULL::bigint, p_contato, COALESCE((x->>'escrita_1h')::bigint, 0));
    v_reais := v_reais + (r->>'custo_reais')::numeric;
  END LOOP;
  RETURN r || jsonb_build_object('custo_reais', v_reais);
END
$fn$;
COMMENT ON FUNCTION ml.registrar_resposta_ia(text, jsonb, text, bigint) IS 'O 06: uma linha do diário por tentativa paga de uma resposta (a recusada, a descartada e a que respondeu), cada uma pelo preço do modelo que rodou; devolve o custo somado (DEC-620, trava 62).';
REVOKE ALL ON FUNCTION ml.registrar_resposta_ia(text, jsonb, text, bigint) FROM PUBLIC;
