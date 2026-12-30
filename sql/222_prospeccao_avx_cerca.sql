-- 222_prospeccao_avx_cerca.sql — A cerca e a verba da prospecção da AVX (DEC-461, travas 138 e 139; muda as travas 60,
--   108 e 126). Parte 1 de 4 da construção de docs/fluxo/prospeccao-avx.md (seção 13).
-- Quem usa: o 74 (bora trabalhar), o 78 (trabalho do dia), o 76 (gravar o plano) e o 81 (o touch point).
-- Pode rodar de novo: sim (ADD COLUMN IF NOT EXISTS, CREATE TABLE IF NOT EXISTS, CREATE OR REPLACE; o touch point só
--   muda enquanto não está construído, e o ligado nunca muda aqui).
-- Apaga dado: não. Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
-- O que é:
--   - o touch point avx.prospeccao, que saiu com a DEC-331, volta construído e DESLIGADO (trava 87), sem o comando
--     próprio: o Jean liga e desliga pelo 81 ("mudar um touch point"), com o pedido e o "pode";
--   - a ml.bora_trabalhar (sobre a do sql/207) aceita a frente da AVX só com o avx.prospeccao ligado (sai o
--     avx_so_site, entra o avx_prospeccao_desligada); o nicho é o da lista ou o de um roteiro aprovado da RXSync ou da
--     AVX, e o nicho novo entra na lista com o negócio do roteiro (a ml.negocio_do_nicho); a parte da AVX na verba
--     (parte_avx, 30 ao nascer) muda só pelo Jean, no "bora trabalhar" ou no "mudar verba e meta";
--   - a parte da verba por negócio (ml.cerca.parte_avx, a ml.gasto_do_negocio e a ml.verba_do_negocio): a AVX fica com
--     a parte_avx por cento da verba e do teto do dia da cerca; a RXSync, com o resto quando a cerca tem a AVX, ou com
--     tudo quando não tem (como hoje). O gasto de cada parte é o das missões das frentes dela, pelo diário; o gasto sem
--     frente (a Diretora, a pesquisa, o Projeto) conta só no teto total, como hoje;
--   - a ml.frentes_do_dia (sobre a do sql/194) pula a frente da AVX sem o avx.prospeccao e a frente cujo negócio gastou
--     a parte dele; o outro negócio segue, e as respostas também;
--   - a ml.parte_da_verba_acabou: o aviso ao Jean, uma vez por dia por negócio, de que a parte de um negócio acabou (o
--     78 manda pelo 30, evento parte_da_verba);
--   - a ml.gravar_plano (sobre a do sql/107): a Diretora não abre frente nem manda medir cidade da AVX
--     (avx_so_pelo_jean) e não move verba entre os negócios (verba_fora_da_parte);
--   - a ml.relatorio_do_dia (sobre a do sql/080): o gasto de hoje em cada bloco de negócio, nunca somados.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O touch point avx.prospeccao, construído e desligado (trava 87) ----------
-- Sai o comando próprio ("bora trabalhar"): a frente da AVX entra pela cerca, mas quem liga a prospecção da AVX é o
-- touch point, pelo 81. O ligado não muda aqui: nasce e continua desligado até o Jean ligar.
UPDATE ml.touch_points
SET o_que = 'a empresa de agentes prospectando para a AVX: a frente da AVX na cerca e a missão de prospecção da AVX (DEC-461)',
    construido = true, comando = NULL, ligado = false, mudado_em = now(), mudado_por = 'pr'
WHERE nome = 'avx.prospeccao' AND (NOT construido OR comando IS NOT NULL);

-- ---------- 2. A parte da AVX na verba (trava 139) ----------
ALTER TABLE ml.cerca ADD COLUMN IF NOT EXISTS parte_avx integer NOT NULL DEFAULT 30 CHECK (parte_avx BETWEEN 0 AND 100);
COMMENT ON COLUMN ml.cerca.parte_avx IS 'A parte da AVX na verba do mês e no teto do dia da cerca, em por cento (30 ao nascer, DEC-461); a RXSync fica com o resto quando a cerca tem a AVX, ou com tudo. Só o Jean muda, pelo 74.';

-- A frente no diário (DEC-461): "<negócio>-<nicho>", o que a parte do negócio soma; nada quando não é uma frente.
CREATE OR REPLACE FUNCTION ml.chave_da_frente(p_negocio text, p_nicho text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_negocio IN ('rxsync', 'avx') AND p_nicho ~ '^[a-z0-9_]{2,60}$' THEN p_negocio || '-' || p_nicho END;
$fn$;
COMMENT ON FUNCTION ml.chave_da_frente(text, text) IS 'A frente como o diário guarda (negócio-nicho), para o gasto da pesquisa contar na parte do negócio (DEC-461, trava 139).';
REVOKE ALL ON FUNCTION ml.chave_da_frente(text, text) FROM PUBLIC;

-- O gasto de hoje e do mês de um negócio, pelo diário das frentes dele (DEC-461): a pesquisa (a busca do Google Maps e
-- as fichas da Pesquisadora, com a frente gravada) e os passos das missões das frentes dele, menos os do contato que
-- respondeu (as respostas contam só no teto total, como o Projeto e a Diretora).
CREATE OR REPLACE FUNCTION ml.gasto_do_negocio(p_negocio text)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH d AS (
    SELECT x.custo_reais, (x.em AT TIME ZONE 'America/Sao_Paulo')::date AS dia FROM ml.diario x
    WHERE x.em >= date_trunc('month', now() AT TIME ZONE 'America/Sao_Paulo') AT TIME ZONE 'America/Sao_Paulo'
      AND (split_part(COALESCE(x.frente, ''), '-', 1) = p_negocio
           OR (x.missao_id IN (SELECT mi.id FROM ml.missoes mi JOIN ml.frentes f ON f.id = mi.frente_id
                               WHERE mi.da_empresa AND f.negocio = p_negocio)
               AND NOT EXISTS (SELECT 1 FROM ml.apelidos a JOIN ml.mensagens m ON m.contato_id = a.contato_id AND m.direcao = 'entrada'
                               WHERE a.apelido = x.apelido))))
  SELECT jsonb_build_object(
    'hoje', round(COALESCE(sum(d.custo_reais) FILTER (WHERE d.dia = (now() AT TIME ZONE 'America/Sao_Paulo')::date), 0), 2),
    'mes', round(COALESCE(sum(d.custo_reais), 0), 2))
  FROM d;
$fn$;
COMMENT ON FUNCTION ml.gasto_do_negocio(text) IS 'O gasto de hoje e do mês de um negócio na empresa de agentes, pelo diário das frentes dele: a pesquisa com a frente gravada e os passos das missões das frentes dele, menos os do contato que respondeu (DEC-461, trava 139). As respostas, a Diretora e o Projeto contam só no teto total (ml.gasto_da_empresa).';
REVOKE ALL ON FUNCTION ml.gasto_do_negocio(text) FROM PUBLIC;

-- A parte de um negócio na verba da cerca, o gasto dela e se acabou (no dia ou no mês). A divisão só vale com a AVX
-- na cerca e o avx.prospeccao ligado; senão, a RXSync tem a verba inteira, como antes. A parte da AVX é arredondada e
-- a da RXSync é o resto: as duas somadas nunca passam do total.
CREATE OR REPLACE FUNCTION ml.verba_do_negocio(p_negocio text)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c      ml.cerca;
  v_div  boolean;
  v_p    integer;
  v_mes  numeric;
  v_dia  numeric;
  v_ames numeric;
  v_adia numeric;
  g      jsonb;
BEGIN
  IF p_negocio NOT IN ('rxsync', 'avx') THEN RETURN NULL; END IF;
  SELECT * INTO c FROM ml.cerca WHERE id;
  v_div := COALESCE(c.aberturas ? 'avx', false) AND ml.touch_point_ligado('avx.prospeccao');
  v_ames := round(COALESCE(c.verba_mes_reais, 0) * c.parte_avx / 100.0, 2);
  v_adia := round(COALESCE(c.teto_dia_reais, 0) * c.parte_avx / 100.0, 2);
  IF p_negocio = 'avx' THEN
    v_p := c.parte_avx; v_mes := v_ames; v_dia := v_adia;
  ELSIF v_div THEN
    v_p := 100 - c.parte_avx; v_mes := COALESCE(c.verba_mes_reais, 0) - v_ames; v_dia := COALESCE(c.teto_dia_reais, 0) - v_adia;
  ELSE
    v_p := 100; v_mes := COALESCE(c.verba_mes_reais, 0); v_dia := COALESCE(c.teto_dia_reais, 0);
  END IF;
  g := ml.gasto_do_negocio(p_negocio);
  RETURN jsonb_build_object('negocio', p_negocio, 'parte', v_p, 'verba_mes', v_mes, 'teto_dia', v_dia,
    'hoje', g->'hoje', 'mes', g->'mes',
    'acabou', CASE WHEN v_p = 0 OR (g->>'mes')::numeric >= v_mes THEN 'mes'
                   WHEN (g->>'hoje')::numeric >= v_dia THEN 'dia' END);
END
$fn$;
COMMENT ON FUNCTION ml.verba_do_negocio(text) IS 'A parte de um negócio na verba da cerca (DEC-461, trava 139): a por cento, a verba do mês e o teto do dia dela, o gasto de hoje e do mês e se acabou (dia ou mes). A AVX tem a parte_avx (arredondada); a RXSync, o resto quando a cerca tem a AVX e o avx.prospeccao está ligado, ou tudo. A soma das partes nunca passa do total.';
REVOKE ALL ON FUNCTION ml.verba_do_negocio(text) FROM PUBLIC;

-- O gasto da pesquisa com a frente: a busca do Google Maps (o 70) e as fichas do Batch (o 71). As fichas pelo 06 levam
-- a frente que o 70 passa (o campo frente do 06).
CREATE OR REPLACE FUNCTION ml.guardar_pagina_frente(p_nicho text, p_cidade text, p_termo text, p_start integer, p_busca jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  b ml.buscas_frente;
  v_start integer := COALESCE(p_start, 0);
  v_itens jsonb := CASE WHEN jsonb_typeof(p_busca->'itens') = 'array' THEN p_busca->'itens' ELSE '[]'::jsonb END;
  v_chamadas integer := CASE WHEN p_busca->>'chamadas' ~ '^[0-9]{1,2}$' THEN LEAST((p_busca->>'chamadas')::integer, 6)
                             WHEN jsonb_array_length(CASE WHEN jsonb_typeof(p_busca->'itens') = 'array' THEN p_busca->'itens' ELSE '[]'::jsonb END) > 0 THEN 1
                             ELSE 0 END;
  v_preco numeric := COALESCE((SELECT (precos -> 'serpapi-maps' ->> 'busca')::numeric FROM ml.ia_config WHERE id), 0);
  v_cambio numeric := (SELECT cambio FROM ml.verba WHERE id);
  v_prox jsonb;
  v_novos jsonb;
BEGIN
  IF v_chamadas > 0 THEN
    -- Com a frente (o negócio e o nicho), para o gasto contar na parte do negócio (DEC-461, trava 139).
    INSERT INTO ml.diario (papel, operacao, resultado, modelo, custo_usd, custo_reais, resumo, frente)
    VALUES ('pesquisadora', 'busca', CASE WHEN v_start = 0 THEN 'primeira_pagina' ELSE 'pagina_seguinte' END, 'serpapi-maps',
            v_chamadas * v_preco, v_chamadas * v_preco * v_cambio, 'chamadas_' || v_chamadas,
            ml.chave_da_frente((SELECT t.negocio FROM ml.testes_li t WHERE t.nicho = p_nicho), p_nicho));
  END IF;
  IF v_start NOT IN (0, 20, 40, 60, 80, 100) OR btrim(COALESCE(p_cidade, '')) = '' OR btrim(COALESCE(p_termo, '')) = '' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'pagina_invalida', 'itens', '[]'::jsonb);
  END IF;
  -- A busca que falhou (sem nenhum item e sem dizer que nada foi achado) não substitui nem junta nada.
  IF jsonb_array_length(v_itens) = 0 AND COALESCE(p_busca->>'motivo', '') <> 'nada_achado' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', COALESCE(NULLIF(p_busca->>'motivo', ''), 'busca_falhou'), 'itens', '[]'::jsonb);
  END IF;
  v_prox := ml.proxima_valida(p_busca->'proxima', v_start);
  IF v_start = 0 THEN
    INSERT INTO ml.buscas_frente (nicho, cidade, termo, itens, buscada_em, proximo_start, ll, paginas, paginada)
    VALUES (p_nicho, p_cidade, p_termo, v_itens, now(), (v_prox->>'start')::integer, v_prox->>'ll', 1, true)
    ON CONFLICT (nicho, cidade, termo) DO UPDATE SET itens = EXCLUDED.itens, buscada_em = now(),
      proximo_start = EXCLUDED.proximo_start, ll = EXCLUDED.ll, paginas = 1, paginada = true;
    RETURN jsonb_build_object('ok', true, 'guardados', jsonb_array_length(v_itens), 'itens', v_itens,
      'proxima', v_prox IS NOT NULL);
  END IF;
  SELECT * INTO b FROM ml.buscas_frente WHERE nicho = p_nicho AND cidade = p_cidade AND termo = p_termo FOR UPDATE;
  IF NOT FOUND OR b.proximo_start IS DISTINCT FROM v_start THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'pagina_fora_de_ordem', 'itens', '[]'::jsonb);
  END IF;
  -- Só os lugares que a busca ainda não tinha (a mesma empresa pode aparecer em duas páginas).
  SELECT COALESCE(jsonb_agg(e), '[]'::jsonb) INTO v_novos
  FROM jsonb_array_elements(v_itens) e
  WHERE NOT EXISTS (SELECT 1 FROM jsonb_array_elements(b.itens) x
                    WHERE x->>'place_id' = e->>'place_id' AND btrim(COALESCE(e->>'place_id', '')) <> '');
  UPDATE ml.buscas_frente SET itens = b.itens || v_novos, proximo_start = (v_prox->>'start')::integer,
         ll = CASE WHEN v_prox IS NOT NULL THEN v_prox->>'ll' ELSE b.ll END, paginas = LEAST(b.paginas + 1, 6)
  WHERE nicho = p_nicho AND cidade = p_cidade AND termo = p_termo;
  RETURN jsonb_build_object('ok', true, 'guardados', jsonb_array_length(v_novos), 'itens', v_novos,
    'proxima', v_prox IS NOT NULL);
END
$fn$;
COMMENT ON FUNCTION ml.guardar_pagina_frente(text, text, text, integer, jsonb) IS 'Workflow 70: grava a página da busca da frente (a primeira substitui e o prazo de 7 dias recomeça; a seguinte junta os lugares novos) e o custo de cada chamada à SerpAPI no diário, na verba da cerca (DEC-240, DEC-325). Desde a DEC-461, a linha do diário leva a frente (negócio-nicho), e o custo conta na parte do negócio.';
REVOKE ALL ON FUNCTION ml.guardar_pagina_frente(text, text, text, integer, jsonb) FROM PUBLIC;

-- O custo do Batch com a frente (o diário só aceita acréscimo, trava 65: a frente entra na mesma linha).
CREATE OR REPLACE FUNCTION ml.registrar_ia_lote(p_papel text, p_modelo text, p_entrada bigint, p_saida bigint, p_cache bigint,
                                                p_cache_escrita bigint, p_resultado text,
                                                p_frente text)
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
  INSERT INTO ml.diario (papel, manual_versao, operacao, de_quem, para_quem, frente, resultado, empresa, modelo,
                         tokens_entrada, tokens_saida, tokens_cache, tokens_cache_escrita, custo_usd, custo_reais, cache_acertou)
  VALUES (p_papel, (SELECT commit_origem FROM ml.manuais WHERE papel = 'papel_' || p_papel), 'batch', p_papel, 'anthropic',
          CASE WHEN p_frente ~ '^[a-z0-9_-]{1,80}$' THEN p_frente END,
          CASE WHEN p_resultado ~ '^[a-z_]{1,40}$' THEN p_resultado ELSE 'ok' END, 'anthropic', p_modelo,
          COALESCE(p_entrada, 0), COALESCE(p_saida, 0), COALESCE(p_cache, 0), COALESCE(p_cache_escrita, 0), v_custo, v_custo * v_cambio,
          COALESCE(p_cache, 0) > 0);
  RETURN r || jsonb_build_object('custo_reais', round(v_custo * v_cambio, 4));
END
$fn$;
COMMENT ON FUNCTION ml.registrar_ia_lote(text, text, bigint, bigint, bigint, bigint, text, text) IS 'O custo de uma resposta do Batch, pela metade do preço, com a escrita no cache à parte e a 1,25x a entrada, no diário (operação batch) e no ciclo dos créditos (DEC-205, DEC-240, DEC-330, travas 62 e 65). Com a frente (negócio-nicho), desde a DEC-461.';
REVOKE ALL ON FUNCTION ml.registrar_ia_lote(text, text, bigint, bigint, bigint, bigint, text, text) FROM PUBLIC;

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
                                   CASE WHEN (x->>'ok') = 'true' THEN 'ok' ELSE 'falhou' END,
                                   -- A frente do lead, para contar na parte do negócio (DEC-461).
                                   (SELECT ml.chave_da_frente(l.negocio, l.nicho) FROM ml.leads l WHERE l.id = v_lead));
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
COMMENT ON FUNCTION ml.fechar_lote_pesquisa(bigint, jsonb) IS 'Workflow 71: grava as fichas e o custo do que voltou do Batch (com a escrita no cache à parte, DEC-330) e fecha o lote; o lead sem resposta boa vira falhou (DEC-240). Desde a DEC-461, cada linha do diário leva a frente do lead (negócio-nicho).';
REVOKE ALL ON FUNCTION ml.fechar_lote_pesquisa(bigint, jsonb) FROM PUBLIC;

-- ---------- 2b. A frente da AVX só trabalha com o avx.prospeccao ligado (trava 138) ----------
-- A ml.frente_trabalha do sql/071 com o touch point: ela segura o gatilho missoes_da_cerca, a ml.ajustar_missoes_da_empresa
-- e a ml.reservar_envio. Desligado, nada novo da missão da AVX sai, em qualquer estado.
CREATE OR REPLACE FUNCTION ml.frente_trabalha(p_frente bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT c.estado = 'ligada' FROM ml.cerca c WHERE c.id), false)
     AND COALESCE((SELECT f.estado = 'ativa' FROM ml.frentes f WHERE f.id = p_frente), false)
     AND NOT COALESCE((SELECT g.parado FROM ml.estado_geral g WHERE g.id), false)
     AND (COALESCE((SELECT f.negocio FROM ml.frentes f WHERE f.id = p_frente), '') <> 'avx'
          OR ml.touch_point_ligado('avx.prospeccao'));
$fn$;
COMMENT ON FUNCTION ml.frente_trabalha(bigint) IS 'A frente pode trabalhar agora: a cerca ligada, a frente ativa, sem o "parar tudo" (DEC-210, trava 60) e, na frente da AVX, com o avx.prospeccao ligado (DEC-461, trava 138).';
REVOKE ALL ON FUNCTION ml.frente_trabalha(bigint) FROM PUBLIC;

-- Ligar ou desligar o avx.prospeccao (ou o avx.tudo) ajusta na hora as missões da empresa: pausa as da AVX ao desligar
-- e retoma as que a cerca pausou ao ligar.
CREATE OR REPLACE FUNCTION ml.touch_point_ajusta_empresa()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.nome IN ('avx.prospeccao', 'avx.tudo') AND NEW.ligado IS DISTINCT FROM OLD.ligado THEN
    PERFORM ml.ajustar_missoes_da_empresa();
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.touch_point_ajusta_empresa() IS 'Gatilho: o avx.prospeccao ou o avx.tudo mudou, e as missões da empresa se ajustam na hora (DEC-461, trava 138).';
REVOKE ALL ON FUNCTION ml.touch_point_ajusta_empresa() FROM PUBLIC;
DROP TRIGGER IF EXISTS touch_point_ajusta_empresa ON ml.touch_points;
CREATE TRIGGER touch_point_ajusta_empresa AFTER UPDATE OF ligado ON ml.touch_points
  FOR EACH ROW EXECUTE FUNCTION ml.touch_point_ajusta_empresa();

-- ---------- 3. O negócio do nicho (trava 138) ----------
-- O da lista dos nichos; sem ele, o do roteiro aprovado de mesma chave (da RXSync ou da AVX), o do negócio que o Jean
-- escreveu quando escreveu; sem os dois, nada (o nicho não tem abertura).
CREATE OR REPLACE FUNCTION ml.negocio_do_nicho(p_chave text, p_negocio text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(
    (SELECT t.negocio FROM ml.testes_li t WHERE t.nicho = p_chave),
    (SELECT r.negocio FROM ml.roteiros r
     WHERE p_chave IS NOT NULL AND ml.chave_do_nicho(r.nicho) = p_chave AND r.negocio IN ('rxsync', 'avx')
       AND (NULLIF(lower(btrim(COALESCE(p_negocio, ''))), '') IS NULL OR r.negocio = lower(btrim(p_negocio)))
     ORDER BY (r.negocio = 'rxsync') DESC, r.id DESC LIMIT 1));
$fn$;
COMMENT ON FUNCTION ml.negocio_do_nicho(text, text) IS 'O negócio de um nicho da cerca (DEC-461, trava 138): o da lista dos nichos ou o do roteiro aprovado de mesma chave, da RXSync ou da AVX; sem os dois, nada.';
REVOKE ALL ON FUNCTION ml.negocio_do_nicho(text, text) FROM PUBLIC;

-- ---------- 4. O aviso da parte que acabou (seção 9 do fluxo) ----------
CREATE TABLE IF NOT EXISTS ml.partes_avisadas (
  dia        date        NOT NULL,
  negocio    text        NOT NULL CHECK (negocio IN ('rxsync', 'avx')),
  avisada_em timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (dia, negocio)
);
COMMENT ON TABLE  ml.partes_avisadas IS 'O aviso ao Jean de que a parte de um negócio na verba acabou, um por dia por negócio (DEC-461). Só números.';
COMMENT ON COLUMN ml.partes_avisadas.dia IS 'O dia, no horário de Brasília.';
COMMENT ON COLUMN ml.partes_avisadas.negocio IS 'O negócio cuja parte acabou.';
COMMENT ON COLUMN ml.partes_avisadas.avisada_em IS 'Quando o aviso saiu para o 30.';

-- Os negócios cuja parte acabou agora, com a cerca ligada e uma frente ativa dele, uma vez por dia: o detalhe do aviso
-- "<negócio> <dia|mes> <o outro negócio que segue, ou nenhum>".
CREATE OR REPLACE FUNCTION ml.parte_da_verba_acabou()
RETURNS SETOF text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  n      text;
  o      text;
  v      jsonb;
  vo     jsonb;
BEGIN
  IF (SELECT estado FROM ml.cerca WHERE id) IS DISTINCT FROM 'ligada' THEN RETURN; END IF;
  FOREACH n IN ARRAY ARRAY['rxsync', 'avx'] LOOP
    CONTINUE WHEN NOT EXISTS (SELECT 1 FROM ml.frentes f WHERE f.negocio = n AND f.estado = 'ativa');
    CONTINUE WHEN n = 'avx' AND NOT ml.touch_point_ligado('avx.prospeccao');
    v := ml.verba_do_negocio(n);
    CONTINUE WHEN v->>'acabou' IS NULL;
    INSERT INTO ml.partes_avisadas (dia, negocio) VALUES (v_hoje, n) ON CONFLICT DO NOTHING;
    CONTINUE WHEN NOT FOUND;
    o := CASE n WHEN 'avx' THEN 'rxsync' ELSE 'avx' END;
    vo := ml.verba_do_negocio(o);
    RETURN NEXT n || ' ' || (v->>'acabou') || ' '
      || CASE WHEN EXISTS (SELECT 1 FROM ml.frentes f WHERE f.negocio = o AND f.estado = 'ativa')
                   AND (o <> 'avx' OR ml.touch_point_ligado('avx.prospeccao')) AND vo->>'acabou' IS NULL
              THEN o ELSE 'nenhum' END;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.parte_da_verba_acabou() IS 'Workflow 78: os negócios cuja parte da verba acabou (DEC-461, trava 139), uma vez por dia por negócio, com a cerca ligada e uma frente ativa dele; o detalhe diz o negócio, se foi o dia ou o mês e o outro negócio que segue. Só números e nomes fixos.';
REVOKE ALL ON FUNCTION ml.parte_da_verba_acabou() FROM PUBLIC;

-- ---------- 5. O "bora trabalhar" com a frente da AVX (travas 60, 108, 126, 138 e 139) ----------
CREATE OR REPLACE FUNCTION ml.bora_trabalhar(p jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_acao text := COALESCE(p->>'acao', '');
  v_cmd  text := CASE WHEN p->>'acao' = 'mudar_verba_meta' THEN 'mudar_verba_meta' ELSE 'bora_trabalhar' END;
  c      ml.cerca;
  v      ml.verba;
  ce     jsonb := p->'cerca';
  f      jsonb;
  v_neg  text;
  v_nic  text;
  v_cid  text;
  v_mot  text;
  v_ab   jsonb := '{}';
  v_negs text[] := '{}';
  v_ids  bigint[] := '{}';
  v_id   bigint;
  v_mes  numeric;
  v_dia  numeric;
  v_jan  jsonb;
  a      jsonb;
  v_reg  text;
  v_parte integer;
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id FOR UPDATE;
  SELECT * INTO v FROM ml.verba WHERE id;

  IF v_acao = 'ligar' THEN
    IF jsonb_typeof(ce) IS DISTINCT FROM 'object' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_incompleta'); END IF;
    -- A região (DEC-304): "Brasil" ou uma UF. Com ela, as frentes do Jean são opcionais e a Diretora escolhe as cidades
    -- e os nichos dentro dela; sem ela, como antes, de 1 a 10 frentes.
    v_reg := CASE WHEN jsonb_typeof(ce->'regiao') = 'string' THEN ml.regiao_normal(ce->>'regiao') END;
    IF COALESCE(jsonb_typeof(ce->'regiao'), 'null') <> 'null' AND v_reg IS NULL THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'regiao_invalida');
    END IF;
    IF COALESCE(jsonb_typeof(ce->'frentes'), 'array') <> 'array'
       OR jsonb_array_length(COALESCE(ce->'frentes', '[]')) > 10
       OR (v_reg IS NULL AND jsonb_array_length(COALESCE(ce->'frentes', '[]')) = 0) THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_incompleta');
    END IF;
    IF (SELECT parado FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'parar_tudo_ligado'); END IF;
    IF NOT (SELECT numero_no_ar FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'numero_fora'); END IF;
    -- As frentes: o nicho e a cidade. Sem o teste de legítimo interesse (DEC-418): o nicho é o da lista dos nichos ou,
    -- novo, o de um roteiro da RXSync que o Jean aprovou (ml.roteiros, pela chave do nicho); sem nenhum dos dois, não
    -- há abertura do nicho, e a cerca recusa.
    FOR f IN SELECT * FROM jsonb_array_elements(COALESCE(ce->'frentes', '[]')) LOOP
      v_nic := ml.chave_do_nicho(f->>'nicho');
      v_cid := btrim(COALESCE(f->>'cidade', ''));
      -- O negócio do nicho (DEC-461): o da lista dos nichos ou o do roteiro aprovado, da RXSync ou da AVX.
      v_neg := ml.negocio_do_nicho(v_nic, f->>'negocio');
      -- O nicho sem abertura diz quais (DEC-445): todos os nichos das frentes que não estão na lista dos nichos nem têm
      -- um roteiro da RXSync de mesma chave, com o nome como o Jean escreveu (curto e sem caractere de controle), para o
      -- Projeto mostrar a ele. A cerca inteira continua não ligando.
      IF v_nic IS NULL OR v_neg IS NULL THEN
        RETURN ml.recusar_comando(v_cmd, NULL, 'nicho_sem_abertura') || jsonb_build_object('nichos', COALESCE((
          SELECT jsonb_agg(DISTINCT x.nome) FROM (
            SELECT left(btrim(regexp_replace(COALESCE(g->>'nicho', ''), '[[:cntrl:]]+', ' ', 'g')), 60) AS nome, ml.chave_do_nicho(g->>'nicho') AS chave
            FROM jsonb_array_elements(ce->'frentes') g) x
          WHERE x.nome <> '' AND ml.negocio_do_nicho(x.chave, NULL) IS NULL),
          '[]'::jsonb));
      END IF;
      IF v_neg IS DISTINCT FROM lower(btrim(COALESCE(f->>'negocio', v_neg))) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'negocio_do_nicho'); END IF;
      -- A frente da AVX só com o avx.prospeccao ligado (DEC-461, travas 108 e 138); sai o avx_so_site.
      IF v_neg = 'avx' AND NOT ml.touch_point_ligado('avx.prospeccao') THEN
        RETURN ml.recusar_comando(v_cmd, NULL, 'avx_prospeccao_desligada');
      END IF;
      IF v_cid !~ '^[[:alpha:]][[:alpha:] .''-]{1,79}$' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cidade_invalida'); END IF;
      IF NOT v_neg = ANY (v_negs) THEN v_negs := v_negs || v_neg; END IF;
    END LOOP;
    -- Com a região, a Diretora escolhe só na RXSync: a frente da AVX vem só das cidades que o Jean dá (DEC-461, trava 138).
    IF v_reg IS NOT NULL AND NOT 'rxsync' = ANY (v_negs) THEN v_negs := v_negs || 'rxsync'::text; END IF;
    IF cardinality(v_negs) = 0 THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_incompleta'); END IF;
    -- A verba e o teto do dia, dentro dos tetos da ml.verba (DEC-206, DEC-238).
    v_mes := CASE WHEN (ce->>'verba_mes') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (ce->>'verba_mes')::numeric END;
    v_dia := CASE WHEN (ce->>'teto_dia') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (ce->>'teto_dia')::numeric END;
    IF v_mes IS NULL OR v_mes <= 0 OR v_mes > v.teto_mes_reais THEN RETURN ml.recusar_comando(v_cmd, NULL, 'verba_fora_do_teto'); END IF;
    IF v_dia IS NULL OR v_dia <= 0 OR v_dia > COALESCE(v.teto_dia_reais, v_mes) OR v_dia > v_mes THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'teto_dia_fora');
    END IF;
    -- A parte da AVX na verba (DEC-461, trava 139): de 0 a 100 por cento; sem ela no pedido, fica a que valia (30 ao
    -- nascer). Só o Jean muda, aqui ou no "mudar verba e meta".
    v_parte := CASE WHEN NOT ce ? 'parte_avx' OR COALESCE(ce->>'parte_avx', '') = '' THEN c.parte_avx
                    WHEN (ce->>'parte_avx') ~ '^[0-9]{1,3}$' AND (ce->>'parte_avx')::int <= 100 THEN (ce->>'parte_avx')::int END;
    IF v_parte IS NULL THEN RETURN ml.recusar_comando(v_cmd, NULL, 'parte_invalida'); END IF;
    -- A janela da cerca: a que o Jean aprovou ou, sem ela, a padrão (DEC-263); uma faixa (início e fim) ou as faixas.
    -- Sem a janela do Jean, a da empresa: a padrão só nos dias úteis, das 8h às 19h (DEC-263, DEC-418), sem o sábado.
    v_jan := CASE WHEN jsonb_typeof(ce->'janela') IS NULL OR jsonb_typeof(ce->'janela') = 'null'
                  THEN '{"faixas": [{"dias": [1, 2, 3, 4, 5], "inicio": "08:00", "fim": "19:00"}]}'::jsonb ELSE ce->'janela' END;
    IF NOT ml.janela_valida(v_jan) OR NOT ((v_jan ? 'inicio' AND v_jan ? 'fim') OR v_jan ? 'faixas') THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'janela_invalida');
    END IF;
    -- As aberturas não vêm mais na cerca (DEC-418): cada nicho usa a abertura testada dele (ml.abertura_do_nicho), no
    -- lote do dia. O manual do negócio continua publicado.
    FOREACH v_neg IN ARRAY v_negs LOOP
      IF ml.ler_manual('negocio_' || v_neg) IS NULL THEN RETURN ml.recusar_comando(v_cmd, NULL, 'sem_manual'); END IF;
      -- A chave do negócio fica na cerca (a Diretora lê dela os negócios da cerca), sem abertura nenhuma.
      v_ab := v_ab || jsonb_build_object(v_neg, '[]'::jsonb);
    END LOOP;
    -- Grava: as frentes da cerca nova (a freada continua freada: só o "retoma a frente" a solta), as de fora saem. A
    -- freada que sai guarda o freio e volta freada: duas cercas seguidas não soltam freio nenhum (trava 61).
    FOR f IN SELECT * FROM jsonb_array_elements(COALESCE(ce->'frentes', '[]')) LOOP
      v_nic := ml.chave_do_nicho(f->>'nicho');
      v_cid := btrim(f->>'cidade');
      v_neg := ml.negocio_do_nicho(v_nic, f->>'negocio');
      -- O nicho novo entra na lista com o negócio do roteiro dele (o mais novo com a mesma chave), sem teste (DEC-418,
      -- DEC-461).
      INSERT INTO ml.testes_li (nicho, negocio, termo, roteiro_nicho)
      SELECT v_nic, r.negocio, CASE WHEN r.nicho ~ '^[^[:cntrl:]<>]{2,60}$' THEN r.nicho END, r.nicho
      FROM ml.roteiros r WHERE r.negocio = v_neg AND ml.chave_do_nicho(r.nicho) = v_nic
      ORDER BY r.id DESC LIMIT 1
      ON CONFLICT (nicho) DO NOTHING;
      -- A mesma cidade escrita com outra maiúscula é a mesma frente.
      v_cid := COALESCE((SELECT x.cidade FROM ml.frentes x WHERE x.nicho = v_nic AND lower(x.cidade) = lower(v_cid) LIMIT 1), v_cid);
      INSERT INTO ml.frentes (negocio, nicho, cidade)
      VALUES ((SELECT t.negocio FROM ml.testes_li t WHERE t.nicho = v_nic), v_nic, v_cid)
      ON CONFLICT (nicho, cidade) DO UPDATE SET estado = CASE WHEN ml.frentes.estado <> 'fora' THEN ml.frentes.estado
                                                              WHEN ml.frentes.freio IS NULL THEN 'ativa' ELSE 'freada' END
      RETURNING id INTO v_id;
      v_ids := v_ids || v_id;
    END LOOP;
    -- As frentes que a Diretora escolheu ficam, se continuam na região e num negócio da cerca.
    UPDATE ml.frentes SET estado = 'fora' WHERE NOT (id = ANY (v_ids)) AND estado <> 'fora'
      AND NOT (v_reg IS NOT NULL AND origem = 'diretora' AND negocio = ANY (v_negs) AND (v_reg = 'Brasil' OR uf = v_reg));
    UPDATE ml.cerca SET estado = 'ligada', pausada_por = NULL, versao = versao + 1, verba_mes_reais = v_mes,
      teto_dia_reais = v_dia, janela = v_jan, aberturas = v_ab, regiao = v_reg, parte_avx = v_parte, primeira_em = COALESCE(primeira_em, now()),
      aprovada_em = now(), mudou_em = now()
    WHERE id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    -- O Projeto mostra ao Jean os nichos da cerca que ainda não têm abertura testada: eles não recebem abordagem.
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'versao', c.versao + 1, 'regiao', v_reg, 'frentes', to_jsonb(v_ids),
      'parte_avx', v_parte,
      'nichos_sem_abertura', COALESCE((SELECT jsonb_agg(DISTINCT x.nicho) FROM ml.frentes x
                                       WHERE x.id = ANY (v_ids) AND ml.abertura_do_nicho(x.nicho) IS NULL), '[]'::jsonb));
  END IF;

  IF v_acao = 'pausar' THEN
    IF c.estado <> 'ligada' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_nao_ligada'); END IF;
    UPDATE ml.cerca SET estado = 'pausada', pausada_por = 'jean', mudou_em = now() WHERE id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao);
  END IF;

  IF v_acao = 'retomar' THEN
    IF c.estado <> 'pausada' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_nao_pausada'); END IF;
    IF (SELECT parado FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'parar_tudo_ligado'); END IF;
    UPDATE ml.cerca SET estado = 'ligada', pausada_por = NULL, mudou_em = now() WHERE id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao,
      'frentes_freadas', (SELECT count(*) FROM ml.frentes WHERE estado = 'freada'));
  END IF;

  IF v_acao = 'retomar_frente' THEN
    v_id := CASE WHEN (p->>'frente') ~ '^[0-9]{1,18}$' THEN (p->>'frente')::bigint END;
    IF NOT EXISTS (SELECT 1 FROM ml.frentes WHERE id = v_id AND estado = 'freada') THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'frente_nao_freada');
    END IF;
    IF NOT (SELECT numero_no_ar FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'numero_fora'); END IF;
    UPDATE ml.frentes SET estado = 'ativa', freio = NULL, retomada_em = now() WHERE id = v_id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'frente', v_id, 'cerca', (SELECT estado FROM ml.cerca WHERE id));
  END IF;

  IF v_acao = 'mudar_verba_meta' THEN
    IF c.estado = 'sem_cerca' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'sem_cerca'); END IF;
    v_mes := COALESCE(CASE WHEN (p->>'verba_mes') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (p->>'verba_mes')::numeric END, c.verba_mes_reais);
    v_dia := COALESCE(CASE WHEN (p->>'teto_dia') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (p->>'teto_dia')::numeric END, c.teto_dia_reais);
    IF (p ? 'verba_mes' AND COALESCE(p->>'verba_mes', '') !~ '^[0-9]{1,4}([.][0-9]{1,2})?$')
       OR v_mes <= 0 OR v_mes > v.teto_mes_reais THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'verba_fora_do_teto');
    END IF;
    IF (p ? 'teto_dia' AND COALESCE(p->>'teto_dia', '') !~ '^[0-9]{1,4}([.][0-9]{1,2})?$')
       OR v_dia <= 0 OR v_dia > COALESCE(v.teto_dia_reais, v_mes) OR v_dia > v_mes THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'teto_dia_fora');
    END IF;
    IF (p ? 'amostra_minima' AND NOT (COALESCE(p->>'amostra_minima', '') ~ '^[0-9]{2,3}$' AND (p->>'amostra_minima')::int BETWEEN 20 AND 200))
       OR (p ? 'resultados_meta' AND NOT (COALESCE(p->>'resultados_meta', '') ~ '^[0-9]{1,2}$' AND (p->>'resultados_meta')::int BETWEEN 1 AND 20)) THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'meta_invalida');
    END IF;
    -- A divisão da verba entre os negócios (DEC-461, trava 139): só o Jean, de 0 a 100 por cento para a AVX.
    v_parte := CASE WHEN NOT p ? 'parte_avx' THEN c.parte_avx
                    WHEN COALESCE(p->>'parte_avx', '') ~ '^[0-9]{1,3}$' AND (p->>'parte_avx')::int <= 100 THEN (p->>'parte_avx')::int END;
    IF v_parte IS NULL THEN RETURN ml.recusar_comando(v_cmd, NULL, 'parte_invalida'); END IF;
    IF NOT (p ? 'verba_mes' OR p ? 'teto_dia' OR p ? 'amostra_minima' OR p ? 'resultados_meta' OR p ? 'parte_avx') THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'nada_para_mudar');
    END IF;
    -- A meta de uma frente só (DEC-288): o número de uma frente da cerca (ativa ou freada) e a amostra ou os resultados.
    IF p ? 'frente' THEN
      v_id := CASE WHEN (p->>'frente') ~ '^[0-9]{1,18}$' THEN (p->>'frente')::bigint END;
      IF NOT EXISTS (SELECT 1 FROM ml.frentes WHERE id = v_id AND estado <> 'fora') THEN
        RETURN ml.recusar_comando(v_cmd, NULL, 'frente_invalida');
      END IF;
      IF NOT (p ? 'amostra_minima' OR p ? 'resultados_meta') THEN
        RETURN ml.recusar_comando(v_cmd, NULL, 'frente_sem_meta');
      END IF;
    END IF;
    -- A verba e o teto são da cerca. A meta sem frente muda a da cerca (o começo de cada frente nova) e a de todas as
    -- frentes da cerca; com a frente, só a dela. Cada frente mudada guarda quem pôs (o Jean) e quando.
    UPDATE ml.cerca SET verba_mes_reais = v_mes, teto_dia_reais = v_dia, parte_avx = v_parte,
      amostra_minima = CASE WHEN v_id IS NULL THEN COALESCE((p->>'amostra_minima')::int, amostra_minima) ELSE amostra_minima END,
      resultados_meta = CASE WHEN v_id IS NULL THEN COALESCE((p->>'resultados_meta')::int, resultados_meta) ELSE resultados_meta END,
      mudou_em = now()
    WHERE id;
    IF p ? 'amostra_minima' OR p ? 'resultados_meta' THEN
      UPDATE ml.frentes SET amostra_minima = COALESCE((p->>'amostra_minima')::int, amostra_minima),
        resultados_meta = COALESCE((p->>'resultados_meta')::int, resultados_meta), meta_por = 'jean', meta_em = now()
      WHERE estado <> 'fora' AND (v_id IS NULL OR id = v_id);
    END IF;
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'verba_mes', v_mes, 'teto_dia', v_dia, 'parte_avx', v_parte,
      'frentes', CASE WHEN p ? 'amostra_minima' OR p ? 'resultados_meta' THEN
        (SELECT count(*) FROM ml.frentes WHERE estado <> 'fora' AND (v_id IS NULL OR id = v_id)) ELSE 0 END);
  END IF;

  RETURN ml.recusar_comando(v_cmd, NULL, 'acao_invalida');
END
$fn$;
COMMENT ON FUNCTION ml.bora_trabalhar(jsonb) IS 'Workflow 74: o "bora trabalhar" (ligar a cerca aprovada, com a região no lugar das cidades, DEC-304, pausar, retomar, retomar uma frente freada) e o "mudar verba e meta" (a verba e o teto da cerca, a parte da AVX na verba; a meta de uma frente ou, sem frente, a de partida e a de todas; DEC-210, DEC-211, DEC-222, DEC-288, DEC-461; travas 60, 61, 138 e 139). Nunca manda mensagem. O nicho é o da lista ou o de um roteiro aprovado da RXSync ou da AVX, com o negócio dele, e cada nicho usa a abertura testada dele (trava 126); a frente da AVX só entra com o avx.prospeccao ligado (DEC-461, no lugar do avx_so_site da DEC-331). O nicho_sem_abertura traz em nichos os nomes recusados, como o Jean escreveu (DEC-445).';
REVOKE ALL ON FUNCTION ml.bora_trabalhar(jsonb) FROM PUBLIC;

-- ---------- 6. O trabalho do dia na parte de cada negócio (travas 138 e 139) ----------
CREATE OR REPLACE FUNCTION ml.frentes_do_dia()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c      ml.cerca;
  g      jsonb := ml.gasto_da_empresa();
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  f      ml.frentes;
  t      ml.trabalho_dia;
  pf     jsonb;
  v_cota integer;
  v_pr   integer;
  v_pes  boolean;
  v_lote boolean;
  v_out  jsonb := '[]';
  v_partes jsonb := '{}';
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id;
  IF c.estado IS DISTINCT FROM 'ligada' THEN RETURN jsonb_build_object('motivo', 'cerca_nao_ligada', 'frentes', '[]'::jsonb); END IF;
  IF NOT ml.dentro_da_janela(c.janela, now()) THEN RETURN jsonb_build_object('motivo', 'fora_da_janela', 'frentes', '[]'::jsonb); END IF;
  IF (g->>'hoje')::numeric >= c.teto_dia_reais OR (g->>'mes')::numeric >= c.verba_mes_reais THEN
    RETURN jsonb_build_object('motivo', 'verba_da_cerca', 'frentes', '[]'::jsonb);
  END IF;
  FOR f IN SELECT * FROM ml.frentes WHERE estado = 'ativa' ORDER BY id LOOP
    CONTINUE WHEN NOT ml.frente_abre_lote(f.id);
    -- A frente da AVX só com o avx.prospeccao ligado (DEC-461, trava 138).
    CONTINUE WHEN f.negocio = 'avx' AND NOT ml.touch_point_ligado('avx.prospeccao');
    -- A parte da verba do negócio (DEC-461, trava 139): acabou, a frente para o trabalho novo; o outro negócio segue, e
    -- as respostas também.
    IF NOT v_partes ? f.negocio THEN v_partes := v_partes || jsonb_build_object(f.negocio, ml.verba_do_negocio(f.negocio)); END IF;
    CONTINUE WHEN (v_partes->f.negocio->>'acabou') IS NOT NULL;
    -- O nicho sem abertura testada não é pesquisado nem recebe lote (DEC-418): nada se gasta nem se grava à toa.
    CONTINUE WHEN ml.abertura_do_nicho(f.nicho) IS NULL;
    pf := ml.plano_da_frente(f.id);
    v_cota := COALESCE((pf->>'contatos_dia')::integer, 0);
    CONTINUE WHEN v_cota = 0;
    INSERT INTO ml.trabalho_dia (dia, frente_id) VALUES (v_hoje, f.id) ON CONFLICT DO NOTHING;
    SELECT * INTO t FROM ml.trabalho_dia WHERE dia = v_hoje AND frente_id = f.id FOR UPDATE;
    v_pr := (SELECT count(*) FROM ml.leads l WHERE l.negocio = f.negocio AND l.nicho = f.nicho AND l.cidade = f.cidade
               AND l.estado IN ('com_ficha', 'sem_ficha') AND l.usado_em IS NULL);
    -- Sem a pesquisa de hoje, a conta de horas é falsa, nunca nula (a frente pesquisa primeiro).
    v_lote := t.lote_em IS NULL AND v_pr > 0 AND (v_pr >= v_cota OR COALESCE(t.pesquisa_em < now() - interval '3 hours', false));
    v_pes := t.lote_em IS NULL AND v_pr < v_cota AND (t.pesquisa_em IS NULL OR t.pesquisa_em < now() - interval '3 hours') AND NOT v_lote;
    IF v_pes THEN UPDATE ml.trabalho_dia SET pesquisa_em = now() WHERE dia = v_hoje AND frente_id = f.id; END IF;
    IF v_pes OR v_lote THEN
      v_out := v_out || jsonb_build_object('frente', f.id, 'negocio', f.negocio, 'nicho', f.nicho, 'cidade', f.cidade,
        'termo', (SELECT termo FROM ml.testes_li WHERE nicho = f.nicho), 'quantos', LEAST(20, v_cota * 2),
        'pesquisar', v_pes, 'lote', v_lote);
    END IF;
  END LOOP;
  RETURN jsonb_build_object('motivo', NULL, 'frentes', v_out);
END
$fn$;
COMMENT ON FUNCTION ml.frentes_do_dia() IS 'Desde a DEC-418, só a frente cujo nicho tem abertura testada. Workflow 78: o que cada frente faz agora (pesquisar, o lote), só com a cerca ligada, a frente ativa no plano que vale e fora da pausa da Analista, na janela e na verba da cerca (DEC-210, DEC-243, DEC-280, trava 60). Desde a DEC-461: a frente da AVX só com o avx.prospeccao ligado, e a frente cujo negócio gastou a parte dele na verba para (travas 138 e 139).';
REVOKE ALL ON FUNCTION ml.frentes_do_dia() FROM PUBLIC;

-- ---------- 7. A Diretora sem frente da AVX e sem mover verba entre os negócios (travas 138 e 139) ----------
CREATE OR REPLACE FUNCTION ml.gravar_plano(p_plano bigint, p_resposta jsonb, p_ok boolean)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  pl     ml.planos;
  c      ml.cerca;
  f      jsonb;
  l      jsonb;
  fr     ml.frentes;
  so     ml.sondagens;
  v_fr   jsonb;
  v_nov  jsonb;
  v_son  jsonb;
  v_nn   jsonb;
  v_out  jsonb := '[]';
  v_novs jsonb := '[]';
  v_sons jsonb := '[]';
  v_nns  jsonb := '[]';
  v_vis  bigint[] := '{}';
  v_svis bigint[] := '{}';
  v_id   bigint;
  v_soma numeric := 0;
  v_test integer := 0;
  v_mot  text;
  v_meta jsonb;
  v_neg  text;
  v_nic  text;
  v_cid  text;
  v_uf   text;
  v_txt  text;
  v_negs text[];
  v_somas jsonb := '{}';
BEGIN
  SELECT * INTO pl FROM ml.planos WHERE id = p_plano AND estado = 'pedido' FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'plano_nao_pedido'); END IF;
  IF NOT COALESCE(p_ok, false) OR jsonb_typeof(p_resposta) IS DISTINCT FROM 'object' THEN
    UPDATE ml.planos SET estado = 'falhou', recusa = 'sem_resposta', feito_em = now() WHERE id = p_plano;
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_resposta');
  END IF;
  SELECT * INTO c FROM ml.cerca WHERE id;
  v_negs := ARRAY(SELECT jsonb_object_keys(CASE WHEN jsonb_typeof(c.aberturas) = 'object' THEN c.aberturas ELSE '{}' END));
  v_fr := COALESCE(p_resposta->'frentes', '[]');
  v_nov := COALESCE(p_resposta->'novas_frentes', '[]');
  v_son := COALESCE(p_resposta->'sondar', '[]');
  v_nn := COALESCE(p_resposta->'nichos_novos', '[]');
  <<conferir>>
  BEGIN
    IF c.estado IS DISTINCT FROM 'ligada' THEN v_mot := 'cerca_nao_ligada'; EXIT conferir; END IF;
    IF jsonb_typeof(v_fr) IS DISTINCT FROM 'array' OR jsonb_typeof(v_nov) IS DISTINCT FROM 'array'
       OR jsonb_typeof(v_son) IS DISTINCT FROM 'array' OR jsonb_typeof(v_nn) IS DISTINCT FROM 'array' THEN
      v_mot := 'sem_frentes'; EXIT conferir;
    END IF;
    IF jsonb_array_length(v_fr) + jsonb_array_length(v_nov) + jsonb_array_length(v_son) = 0 THEN v_mot := 'sem_frentes'; EXIT conferir; END IF;
    -- Sem a região, a Diretora não escolhe frente nem manda medir cidade (só o Jean, na cerca).
    IF c.regiao IS NULL AND jsonb_array_length(v_nov) + jsonb_array_length(v_son) > 0 THEN v_mot := 'sem_regiao'; EXIT conferir; END IF;
    IF jsonb_array_length(v_nov) > 3 THEN v_mot := 'novas_demais'; EXIT conferir; END IF;
    IF jsonb_array_length(v_son) > 5 THEN v_mot := 'sondagens_demais'; EXIT conferir; END IF;
    IF jsonb_array_length(v_nn) > 3 THEN v_mot := 'nichos_demais'; EXIT conferir; END IF;
    -- As frentes de hoje: uma linha por frente ativa.
    FOR f IN SELECT * FROM jsonb_array_elements(v_fr) LOOP
      v_id := CASE WHEN jsonb_typeof(f) = 'object' AND (f->>'frente') ~ '^[0-9]{1,18}$' THEN (f->>'frente')::bigint END;
      SELECT * INTO fr FROM ml.frentes WHERE id = v_id AND estado IN ('ativa', 'freada');
      IF NOT FOUND THEN v_mot := 'frente_fora_da_cerca'; EXIT conferir; END IF;
      IF v_id = ANY (v_vis) THEN v_mot := 'frente_repetida'; EXIT conferir; END IF;
      v_vis := v_vis || v_id;
      l := ml.linha_do_plano(f);
      IF l ? 'motivo' THEN v_mot := l->>'motivo'; EXIT conferir; END IF;
      IF l->>'decisao' = 'testar' THEN v_test := v_test + 1; END IF;
      v_soma := v_soma + (l->>'verba_semana')::numeric;
      v_somas := v_somas || jsonb_build_object(fr.negocio, COALESCE((v_somas->>fr.negocio)::numeric, 0) + (l->>'verba_semana')::numeric);
      v_out := v_out || (jsonb_build_object('frente', v_id, 'negocio', fr.negocio, 'nicho', fr.nicho, 'cidade', fr.cidade) || l);
    END LOOP;
    -- Toda frente ativa tem a sua linha: nada anda sem plano.
    IF EXISTS (SELECT 1 FROM ml.frentes WHERE estado = 'ativa' AND NOT (id = ANY (v_vis))) THEN
      v_mot := 'frente_faltando'; EXIT conferir;
    END IF;
    -- As frentes novas: cada uma de uma sondagem feita nos 30 dias, na região, de um negócio da cerca, com pelo menos 5
    -- empresas com WhatsApp e o motivo; nunca a frente que já existe.
    FOR f IN SELECT * FROM jsonb_array_elements(v_nov) LOOP
      v_id := CASE WHEN jsonb_typeof(f) = 'object' AND (f->>'sondagem') ~ '^[0-9]{1,18}$' THEN (f->>'sondagem')::bigint END;
      SELECT * INTO so FROM ml.sondagens WHERE id = v_id AND estado = 'feita' AND feita_em > now() - interval '30 days';
      IF NOT FOUND THEN v_mot := 'sondagem_invalida'; EXIT conferir; END IF;
      -- A mesma cidade com ou sem a UF ("Cidade" do Jean e "Cidade - UF" dela) é a mesma frente.
      IF v_id = ANY (v_svis) OR EXISTS (SELECT 1 FROM ml.frentes x WHERE x.nicho = so.nicho AND x.estado <> 'fora'
                                          AND lower(x.cidade) IN (lower(so.cidade), lower(regexp_replace(so.cidade, ' - [A-Z]{2}$', '')))) THEN
        v_mot := 'frente_repetida'; EXIT conferir;
      END IF;
      -- A frente que o Jean vetou não volta pela Diretora por 30 dias (DEC-305).
      IF EXISTS (SELECT 1 FROM ml.frentes x WHERE x.nicho = so.nicho AND lower(x.cidade) = lower(so.cidade)
                   AND x.vetada_em > now() - interval '30 days') THEN
        v_mot := 'frente_vetada'; EXIT conferir;
      END IF;
      v_svis := v_svis || v_id;
      IF NOT so.negocio = ANY (v_negs) THEN v_mot := 'negocio_fora_da_cerca'; EXIT conferir; END IF;
      -- A Diretora não abre frente da AVX: só o Jean, nas cidades dele (DEC-461, trava 138).
      IF so.negocio = 'avx' THEN v_mot := 'avx_so_pelo_jean'; EXIT conferir; END IF;
      IF c.regiao <> 'Brasil' AND so.uf <> c.regiao THEN v_mot := 'fora_da_regiao'; EXIT conferir; END IF;
      IF COALESCE(so.com_whatsapp, 0) < 5 THEN v_mot := 'mercado_pequeno'; EXIT conferir; END IF;
      v_txt := ml.frase_limpa(f->>'motivo', 300);
      IF v_txt IS NULL THEN v_mot := 'sem_motivo'; EXIT conferir; END IF;
      l := ml.linha_do_plano(f);
      IF l ? 'motivo' THEN v_mot := l->>'motivo'; EXIT conferir; END IF;
      IF l->>'decisao' = 'parar' THEN v_mot := 'decisao_invalida'; EXIT conferir; END IF;
      IF l->>'decisao' = 'testar' THEN v_test := v_test + 1; END IF;
      v_soma := v_soma + (l->>'verba_semana')::numeric;
      v_somas := v_somas || jsonb_build_object(so.negocio, COALESCE((v_somas->>so.negocio)::numeric, 0) + (l->>'verba_semana')::numeric);
      v_novs := v_novs || (jsonb_build_object('sondagem', so.id, 'negocio', so.negocio, 'nicho', so.nicho, 'cidade', so.cidade,
        'uf', so.uf, 'motivo', v_txt, 'empresas', so.empresas, 'com_whatsapp', so.com_whatsapp) || l);
    END LOOP;
    IF (SELECT count(*) FROM ml.frentes WHERE estado IN ('ativa', 'freada')) + jsonb_array_length(v_novs) > 10 THEN
      v_mot := 'frentes_demais'; EXIT conferir;
    END IF;
    -- As cidades que ela manda medir: o nicho com o teste de um negócio da cerca, a cidade e a UF na região, o motivo. A
    -- que já é frente ou foi medida nos 30 dias fica de fora, sem recusar o plano.
    FOR f IN SELECT * FROM jsonb_array_elements(v_son) LOOP
      v_nic := lower(btrim(COALESCE(f->>'nicho', '')));
      SELECT t.negocio INTO v_neg FROM ml.testes_li t WHERE t.nicho = v_nic;
      IF v_neg IS NULL THEN v_mot := 'nicho_sem_teste'; EXIT conferir; END IF;
      IF NOT v_neg = ANY (v_negs) THEN v_mot := 'negocio_fora_da_cerca'; EXIT conferir; END IF;
      -- Nem manda medir cidade para a AVX (DEC-461, trava 138).
      IF v_neg = 'avx' THEN v_mot := 'avx_so_pelo_jean'; EXIT conferir; END IF;
      v_uf := upper(btrim(COALESCE(f->>'uf', '')));
      IF ml.regiao_normal(v_uf) IS NULL OR v_uf = 'BRASIL' THEN v_mot := 'uf_invalida'; EXIT conferir; END IF;
      IF c.regiao <> 'Brasil' AND v_uf <> c.regiao THEN v_mot := 'fora_da_regiao'; EXIT conferir; END IF;
      v_cid := btrim(regexp_replace(COALESCE(f->>'cidade', ''), '\s+', ' ', 'g'));
      IF v_cid !~ '^[[:alpha:]][[:alpha:] .''-]{1,73}$' THEN v_mot := 'cidade_invalida'; EXIT conferir; END IF;
      v_cid := v_cid || ' - ' || v_uf;
      v_txt := ml.frase_limpa(f->>'motivo', 300);
      IF v_txt IS NULL THEN v_mot := 'sem_motivo'; EXIT conferir; END IF;
      IF NOT EXISTS (SELECT 1 FROM ml.frentes x WHERE x.nicho = v_nic AND x.estado <> 'fora'
                       AND lower(x.cidade) IN (lower(v_cid), lower(regexp_replace(v_cid, ' - [A-Z]{2}$', ''))))
         AND NOT EXISTS (SELECT 1 FROM ml.frentes x WHERE x.nicho = v_nic AND lower(x.cidade) = lower(v_cid)
                           AND x.vetada_em > now() - interval '30 days')
         AND NOT EXISTS (SELECT 1 FROM ml.sondagens x WHERE x.nicho = v_nic AND lower(x.cidade) = lower(v_cid)
                           AND x.pedida_em > now() - interval '30 days' AND x.estado <> 'falhou')
         AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_sons) x WHERE x->>'nicho' = v_nic AND lower(x->>'cidade') = lower(v_cid)) THEN
        v_sons := v_sons || jsonb_build_object('negocio', v_neg, 'nicho', v_nic, 'cidade', v_cid, 'uf', v_uf, 'motivo', v_txt);
      END IF;
    END LOOP;
    -- Os nichos sem o teste: só a pergunta ao Jean (DEC-218). O nicho que já tem o teste não é pergunta.
    FOR f IN SELECT * FROM jsonb_array_elements(v_nn) LOOP
      v_nic := ml.frase_limpa(f->>'nicho', 60);
      v_txt := ml.frase_limpa(f->>'motivo', 300);
      IF v_nic IS NULL OR v_txt IS NULL THEN v_mot := 'sem_motivo'; EXIT conferir; END IF;
      IF NOT EXISTS (SELECT 1 FROM ml.testes_li t WHERE t.nicho = lower(v_nic)) THEN
        v_nns := v_nns || jsonb_build_object('nicho', v_nic, 'motivo', v_txt);
      END IF;
    END LOOP;
    -- No máximo 2 testes por semana (DEC-208), e a verba da semana cabe na do mês (7 dias de 30).
    IF v_test > 2 THEN v_mot := 'testes_demais'; EXIT conferir; END IF;
    IF v_soma > round(c.verba_mes_reais * 7 / 30, 2) THEN v_mot := 'verba_fora_da_cerca'; EXIT conferir; END IF;
    -- E a de cada negócio cabe na parte dele: a Diretora move verba entre as frentes de um negócio, nunca entre os
    -- negócios (DEC-461, trava 139).
    IF EXISTS (SELECT 1 FROM jsonb_each_text(v_somas) s
               WHERE s.value::numeric > round(COALESCE((ml.verba_do_negocio(s.key)->>'verba_mes')::numeric, 0) * 7 / 30, 2)) THEN
      v_mot := 'verba_fora_da_parte'; EXIT conferir;
    END IF;
    IF ml.frase_limpa(p_resposta->>'previsao', 600) IS NULL OR ml.frase_limpa(p_resposta->>'nao_sei', 600) IS NULL THEN
      v_mot := 'sem_previsao'; EXIT conferir;
    END IF;
    -- A meta que ela propõe (DEC-209, DEC-222): vale com o plano (DEC-305).
    IF p_resposta ? 'amostra_minima' OR p_resposta ? 'resultados_meta' THEN
      IF (p_resposta ? 'amostra_minima' AND NOT ((p_resposta->>'amostra_minima') ~ '^[0-9]{2,3}$'
                                                AND (p_resposta->>'amostra_minima')::int BETWEEN 20 AND 200))
         OR (p_resposta ? 'resultados_meta' AND NOT ((p_resposta->>'resultados_meta') ~ '^[0-9]{1,2}$'
                                                    AND (p_resposta->>'resultados_meta')::int BETWEEN 1 AND 20)) THEN
        v_mot := 'meta_invalida'; EXIT conferir;
      END IF;
      v_meta := jsonb_strip_nulls(jsonb_build_object('amostra_minima', (p_resposta->>'amostra_minima')::int,
                                                     'resultados_meta', (p_resposta->>'resultados_meta')::int));
    END IF;
  END;
  IF v_mot IS NOT NULL THEN
    UPDATE ml.planos SET estado = 'recusado', recusa = v_mot, feito_em = now() WHERE id = p_plano;
    RETURN jsonb_build_object('ok', false, 'motivo', v_mot, 'plano', p_plano);
  END IF;
  -- O plano vale na hora, desde a primeira semana (DEC-305): substitui o que valia e a proposta antiga.
  UPDATE ml.planos SET estado = 'substituido' WHERE estado IN ('proposta', 'valendo');
  -- As frentes novas entram ativas (a que estava fora volta; a freada continua freada: só o "retoma a frente" a solta).
  FOR l IN SELECT * FROM jsonb_array_elements(v_novs) LOOP
    INSERT INTO ml.frentes (negocio, nicho, cidade, uf, origem, motivo, sondagem_id)
    VALUES (l->>'negocio', l->>'nicho', l->>'cidade', l->>'uf', 'diretora', l->>'motivo', (l->>'sondagem')::bigint)
    ON CONFLICT (nicho, cidade) DO UPDATE SET estado = CASE WHEN ml.frentes.freio IS NULL THEN 'ativa' ELSE 'freada' END,
      origem = 'diretora', uf = EXCLUDED.uf, motivo = EXCLUDED.motivo, sondagem_id = EXCLUDED.sondagem_id
    RETURNING id INTO v_id;
    v_out := v_out || (jsonb_build_object('frente', v_id, 'nova', true) || (l - 'uf'));
  END LOOP;
  FOR l IN SELECT * FROM jsonb_array_elements(v_sons) LOOP
    INSERT INTO ml.sondagens (plano_id, negocio, nicho, cidade, uf, termo, motivo)
    VALUES (p_plano, l->>'negocio', l->>'nicho', l->>'cidade', l->>'uf',
            COALESCE((SELECT t.termo FROM ml.testes_li t WHERE t.nicho = l->>'nicho'), l->>'nicho'), l->>'motivo')
    ON CONFLICT DO NOTHING;
  END LOOP;
  -- A meta dela vale para a cerca e para cada frente, marcada como dela (DEC-288).
  IF v_meta IS NOT NULL THEN
    UPDATE ml.cerca SET amostra_minima = COALESCE((v_meta->>'amostra_minima')::int, amostra_minima),
      resultados_meta = COALESCE((v_meta->>'resultados_meta')::int, resultados_meta), mudou_em = now() WHERE id;
    UPDATE ml.frentes SET amostra_minima = COALESCE((v_meta->>'amostra_minima')::int, amostra_minima),
      resultados_meta = COALESCE((v_meta->>'resultados_meta')::int, resultados_meta), meta_por = 'diretora', meta_em = now()
    WHERE estado <> 'fora' AND meta_por IS DISTINCT FROM 'jean';  -- a meta que o Jean pôs numa frente fica (DEC-288)
  END IF;
  UPDATE ml.planos SET estado = 'valendo', frentes = v_out, sondar = v_sons, nichos_novos = v_nns,
    previsao = ml.frase_limpa(p_resposta->>'previsao', 600), nao_sei = ml.frase_limpa(p_resposta->>'nao_sei', 600),
    meta = v_meta, feito_em = now(), decidido_em = now()
  WHERE id = p_plano;
  RETURN jsonb_build_object('ok', true, 'plano', p_plano, 'estado', 'valendo', 'frentes_novas', jsonb_array_length(v_novs),
                            'sondagens', jsonb_array_length(v_sons), 'nichos_novos', jsonb_array_length(v_nns));
END
$fn$;
COMMENT ON FUNCTION ml.gravar_plano(bigint, jsonb, boolean) IS 'Workflow 76: confere o plano da Diretora com a cerca (as frentes, as frentes novas de uma sondagem feita na região, as sondagens pedidas, os nichos novos como pergunta ao Jean, até 40 contatos por dia, até 2 testes, a verba da semana dentro da do mês) e grava; vale na hora, e a meta dela também (DEC-208 a DEC-210, DEC-243, DEC-304, DEC-305, trava 60). Desde a DEC-461: nenhuma frente nova nem sondagem da AVX (trava 138), e a verba da semana de cada negócio dentro da parte dele (trava 139).';
REVOKE ALL ON FUNCTION ml.gravar_plano(bigint, jsonb, boolean) FROM PUBLIC;

-- ---------- 8. O relatório do dia com o gasto de cada negócio ----------
CREATE OR REPLACE FUNCTION ml.relatorio_do_dia()
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c      ml.cerca;
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  v_det  text := '';
  n      text;
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id;
  IF NOT EXISTS (SELECT 1 FROM ml.trabalho_dia WHERE dia = v_hoje) OR EXISTS (SELECT 1 FROM ml.relatorios_dia WHERE dia = v_hoje) THEN
    RETURN NULL;
  END IF;
  -- Depois do fim da janela da cerca de hoje (a faixa do dia, DEC-263; sem fim, às 20h).
  IF (now() AT TIME ZONE 'America/Sao_Paulo')::time < LEAST(COALESCE(ml.fim_da_janela(c.janela, now()), time '20:00'), time '23:30') THEN RETURN NULL; END IF;
  FOREACH n IN ARRAY ARRAY['rxsync', 'avx'] LOOP
    CONTINUE WHEN NOT EXISTS (SELECT 1 FROM ml.trabalho_dia t JOIN ml.frentes f ON f.id = t.frente_id WHERE t.dia = v_hoje AND f.negocio = n);
    v_det := v_det || n || ' '
      || (SELECT count(DISTINCT k.id) FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id JOIN ml.frentes f ON f.id = mi.frente_id
          WHERE f.negocio = n AND (SELECT min(m.enviada_em) FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida'
                                     AND m.estado = 'enviada') >= v_hoje::timestamp AT TIME ZONE 'America/Sao_Paulo') || ' '
      || (SELECT count(DISTINCT k.id) FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id JOIN ml.frentes f ON f.id = mi.frente_id
          WHERE f.negocio = n AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada'
                                            AND m.criada_em >= v_hoje::timestamp AT TIME ZONE 'America/Sao_Paulo')) || ' '
      || (SELECT count(DISTINCT r.pessoa_id) FROM ml.relacoes r JOIN ml.missoes mi ON mi.id = r.missao_origem_id JOIN ml.frentes f ON f.id = mi.frente_id
          WHERE f.negocio = n AND ml.ordem_da_etapa(r.etapa) >= 3
            AND r.atualizada_em >= v_hoje::timestamp AT TIME ZONE 'America/Sao_Paulo') || ' '
      -- O gasto de hoje do negócio, da parte dele (DEC-461): um bloco por negócio, nunca somados.
      || to_char((ml.gasto_do_negocio(n)->>'hoje')::numeric, 'FM9990.00') || ' ';
  END LOOP;
  v_det := v_det || 'gasto ' || to_char((ml.gasto_da_empresa()->>'hoje')::numeric, 'FM9990.00');
  INSERT INTO ml.relatorios_dia (dia, detalhe) VALUES (v_hoje, v_det) ON CONFLICT DO NOTHING;
  RETURN v_det;
END
$fn$;
COMMENT ON FUNCTION ml.relatorio_do_dia() IS 'Workflow 78: o relatório do dia, uma vez, depois do fim da janela do dia: por negócio, os contatos novos, as respostas, os resultados e o gasto de hoje, e o gasto da empresa; só números, nunca somados entre os negócios (DEC-207, DEC-210, DEC-243, DEC-263, DEC-461).';
REVOKE ALL ON FUNCTION ml.relatorio_do_dia() FROM PUBLIC;
