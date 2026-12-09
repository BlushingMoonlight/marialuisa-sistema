-- 121: a busca da frente lê as páginas seguintes e se renova (DEC-325; o bug D de 07/12/2026).
-- O que é: a busca do Google Maps de uma frente (DEC-240) ficava guardada 7 dias com as mesmas empresas; quando todas
--   já tinham sido pesquisadas, a frente ficava sem lead novo até a busca vencer. Agora, quando a busca guardada não
--   rende lead novo, o 70 pede a página seguinte (de 20 em 20, até a sexta, o "start" 100 da SerpAPI) e, quando as
--   páginas acabam, renova a busca (de novo da primeira página), no máximo uma vez por dia. Uma chamada à SerpAPI por
--   vez, e cada uma entra no diário com o custo, na verba da cerca; sem verba, a frente para.
-- Quem usa: o 70 (a "Ler a busca guardada", a "Guardar a busca", a "Ver a próxima página" e a "Guardar a página").
-- Pode rodar de novo: sim (ADD COLUMN IF NOT EXISTS, CREATE OR REPLACE, o preço só entra se não existir).
-- O que entra:
--   - ml.buscas_frente.proximo_start, ll, paginas e paginada: onde a próxima página começa, o mapa da busca (o "ll" que a
--     SerpAPI devolve no endereço "next") e quantas páginas foram lidas desde a última renovação;
--   - o preço de uma busca da SerpAPI na ml.ia_config (serpapi-maps, em dólar), para o custo em reais no diário;
--   - ml.verba_da_busca: se a verba da cerca deixa mais uma chamada;
--   - ml.guardar_pagina_frente: grava a página (a primeira substitui, a seguinte junta sem repetir o lugar) e o custo;
--   - ml.proxima_da_busca: a página seguinte, a renovação ou parar (sem página e já renovada hoje, sem verba, ou já
--     buscou nesta rodada);
--   - ml.guardar_busca_frente (a da sondagem, o 86): a busca sem o mapa, para a frente renovar quando a primeira
--     página acabar.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.buscas_frente ADD COLUMN IF NOT EXISTS proximo_start integer
  CHECK (proximo_start BETWEEN 20 AND 100 AND proximo_start % 20 = 0);
COMMENT ON COLUMN ml.buscas_frente.proximo_start IS 'Onde a próxima página da busca começa (20, 40... até 100, a sexta página); vazio, as páginas acabaram (DEC-325).';
ALTER TABLE ml.buscas_frente ADD COLUMN IF NOT EXISTS ll text
  CHECK (ll ~ '^@-?[0-9]{1,3}([.][0-9]{1,12})?,-?[0-9]{1,3}([.][0-9]{1,12})?,[0-9]{1,8}([.][0-9]{1,4})?[zm]$');
COMMENT ON COLUMN ml.buscas_frente.ll IS 'O mapa da busca (o "ll" do endereço "next" da SerpAPI), que as páginas seguintes repetem; vazio, a busca guardada sem a paginação (DEC-325).';
ALTER TABLE ml.buscas_frente ADD COLUMN IF NOT EXISTS paginas integer NOT NULL DEFAULT 1 CHECK (paginas BETWEEN 1 AND 6);
COMMENT ON COLUMN ml.buscas_frente.paginas IS 'Quantas páginas da busca foram lidas desde a última renovação (até 6, DEC-325).';
ALTER TABLE ml.buscas_frente ADD COLUMN IF NOT EXISTS paginada boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ml.buscas_frente.paginada IS 'A busca gravada pelo 70, página a página (sabe se há página seguinte); falso, a guardada pela sondagem ou antes do sql/121, que renova quando acabar (DEC-325).';

-- O preço de uma busca da SerpAPI, em dólar: o plano Developer, US$ 75 por 5.000 buscas no mês (consultado em
-- 07/12/2026). O custo em reais segue o câmbio da ml.verba, como os outros passos.
UPDATE ml.ia_config SET precos = precos || '{"serpapi-maps": {"provedor": "serpapi", "busca": 0.015}}'::jsonb
WHERE id AND NOT precos ? 'serpapi-maps';

-- A verba da cerca para mais uma chamada à SerpAPI: a mesma conta da ml.frentes_do_dia e da ml.lote_do_dia (o gasto da
-- empresa de hoje e do mês contra o teto do dia e a verba do mês da cerca). Sem a verba na cerca, não busca.
CREATE OR REPLACE FUNCTION ml.verba_da_busca()
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.cerca; g jsonb := ml.gasto_da_empresa();
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id;
  IF NOT FOUND OR c.verba_mes_reais IS NULL OR c.teto_dia_reais IS NULL
     OR (g->>'hoje')::numeric >= c.teto_dia_reais OR (g->>'mes')::numeric >= c.verba_mes_reais THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'verba_da_cerca');
  END IF;
  RETURN jsonb_build_object('ok', true);
END
$fn$;
COMMENT ON FUNCTION ml.verba_da_busca() IS 'Workflow 70: se a verba da cerca deixa mais uma chamada à SerpAPI (a primeira página, a seguinte ou a renovação; DEC-325).';
REVOKE ALL ON FUNCTION ml.verba_da_busca() FROM PUBLIC;

-- O mapa e o começo da página seguinte, pelo que o 07 devolveu (a "proxima"): o start de 20 em 20, depois do que foi
-- lido e até 100; o ll no formato da SerpAPI. Fora disso, as páginas acabaram.
CREATE OR REPLACE FUNCTION ml.proxima_valida(p_proxima jsonb, p_start integer)
RETURNS jsonb
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN jsonb_typeof(p_proxima) = 'object'
               AND p_proxima->>'start' ~ '^[0-9]{2,3}$'
               AND (p_proxima->>'start')::integer BETWEEN GREATEST(COALESCE(p_start, 0) + 20, 20) AND 100
               AND (p_proxima->>'start')::integer % 20 = 0
               AND p_proxima->>'ll' ~ '^@-?[0-9]{1,3}([.][0-9]{1,12})?,-?[0-9]{1,3}([.][0-9]{1,12})?,[0-9]{1,8}([.][0-9]{1,4})?[zm]$'
              THEN jsonb_build_object('start', (p_proxima->>'start')::integer, 'll', p_proxima->>'ll') END;
$fn$;
COMMENT ON FUNCTION ml.proxima_valida(jsonb, integer) IS 'A página seguinte que o 07 devolveu, conferida (o start de 20 em 20 até 100 e o ll da SerpAPI; DEC-325).';
REVOKE ALL ON FUNCTION ml.proxima_valida(jsonb, integer) FROM PUBLIC;

-- A página que o 07 trouxe (p_busca é o que ele devolveu: os itens, a "proxima" e as "chamadas"). Cada chamada à
-- SerpAPI entra no diário com o custo (a Pesquisadora, a busca), e o custo conta na verba da cerca. O start 0 é a
-- primeira página (a busca nova ou a renovação): substitui a guardada e o prazo de 7 dias recomeça. O start da página
-- seguinte junta os lugares novos à guardada, sem mudar o prazo; fora de ordem, não grava (o custo, sim).
-- Devolve os itens da página que ainda não estavam na busca (os que o 70 passa à ml.leads_da_busca).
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
    INSERT INTO ml.diario (papel, operacao, resultado, modelo, custo_usd, custo_reais, resumo)
    VALUES ('pesquisadora', 'busca', CASE WHEN v_start = 0 THEN 'primeira_pagina' ELSE 'pagina_seguinte' END, 'serpapi-maps',
            v_chamadas * v_preco, v_chamadas * v_preco * v_cambio, 'chamadas_' || v_chamadas);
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
COMMENT ON FUNCTION ml.guardar_pagina_frente(text, text, text, integer, jsonb) IS 'Workflow 70: grava a página da busca da frente (a primeira substitui e o prazo de 7 dias recomeça; a seguinte junta os lugares novos) e o custo de cada chamada à SerpAPI no diário, na verba da cerca (DEC-240, DEC-325).';
REVOKE ALL ON FUNCTION ml.guardar_pagina_frente(text, text, text, integer, jsonb) FROM PUBLIC;

-- Quando a busca guardada não rendeu lead novo: a página seguinte, se houver; senão, a renovação (de novo da primeira
-- página), no máximo uma vez por dia; a busca guardada sem o mapa (a da sondagem) renova na hora. Uma chamada por vez:
-- se o 70 já buscou nesta rodada, para. Sem verba da cerca, para.
CREATE OR REPLACE FUNCTION ml.proxima_da_busca(p_nicho text, p_cidade text, p_termo text, p_ja_buscou boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE b ml.buscas_frente; v jsonb;
BEGIN
  IF COALESCE(p_ja_buscou, false) THEN RETURN jsonb_build_object('acao', 'parar', 'motivo', 'uma_busca_por_vez'); END IF;
  SELECT * INTO b FROM ml.buscas_frente WHERE nicho = p_nicho AND cidade = p_cidade AND termo = p_termo;
  IF FOUND AND b.buscada_em > now() - interval '7 days' AND b.proximo_start IS NOT NULL AND b.ll IS NOT NULL THEN
    v := jsonb_build_object('acao', 'pagina', 'start', b.proximo_start, 'll', b.ll);
  ELSIF NOT FOUND OR NOT b.paginada OR b.buscada_em <= now() - interval '1 day' THEN
    v := jsonb_build_object('acao', 'renovar', 'start', 0);
  ELSE
    RETURN jsonb_build_object('acao', 'parar', 'motivo', 'busca_esgotada');
  END IF;
  IF NOT (ml.verba_da_busca()->>'ok')::boolean THEN
    RETURN jsonb_build_object('acao', 'parar', 'motivo', 'verba_da_cerca');
  END IF;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.proxima_da_busca(text, text, text, boolean) IS 'Workflow 70: sem lead novo na busca guardada, a página seguinte, a renovação (uma vez por dia) ou parar (esgotada, sem verba da cerca, ou já buscou nesta rodada; DEC-325).';
REVOKE ALL ON FUNCTION ml.proxima_da_busca(text, text, text, boolean) FROM PUBLIC;

-- A busca guardada pela sondagem (o 86, pela ml.gravar_sondagem): sem o mapa, a frente renova quando ela acabar.
CREATE OR REPLACE FUNCTION ml.guardar_busca_frente(p_nicho text, p_cidade text, p_termo text, p_itens jsonb)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF jsonb_typeof(p_itens) IS DISTINCT FROM 'array' THEN RETURN 0; END IF;
  INSERT INTO ml.buscas_frente (nicho, cidade, termo, itens, buscada_em, proximo_start, ll, paginas, paginada)
  VALUES (p_nicho, p_cidade, p_termo, p_itens, now(), NULL, NULL, 1, false)
  ON CONFLICT (nicho, cidade, termo) DO UPDATE SET itens = EXCLUDED.itens, buscada_em = now(),
    proximo_start = NULL, ll = NULL, paginas = 1, paginada = false;
  RETURN jsonb_array_length(p_itens);
END
$fn$;
COMMENT ON FUNCTION ml.guardar_busca_frente(text, text, text, jsonb) IS 'Workflow 86 (a sondagem): guarda a busca do Maps 7 dias para a frente, sem o mapa da paginação; quando ela acabar, a frente renova (DEC-240, DEC-325).';
REVOKE ALL ON FUNCTION ml.guardar_busca_frente(text, text, text, jsonb) FROM PUBLIC;
