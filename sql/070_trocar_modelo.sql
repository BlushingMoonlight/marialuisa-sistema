-- 070_trocar_modelo.sql — O "trocar modelo" (DEC-205, DEC-241; trava 63): o Jean pede, pelo Projeto, o modelo novo de
-- um papel; o n8n roda o conjunto de testes do papel com o modelo novo, e a tabela de modelos só muda se todos os casos
-- passarem. Se um falhar, fica o anterior, e o Jean é avisado com quantos passaram.
--
-- Quem usa: o 79 (o comando, no MCP), o 80 (roda o conjunto de testes, de 5 em 5 minutos), o 06 (pergunta à IA com o
--   modelo da troca em teste, pela ml.modelo_da_troca) e a "Ler estado" (os modelos e a última troca, pela
--   ml.cerca_resumo).
-- Pode rodar de novo: sim. CREATE TABLE IF NOT EXISTS, CREATE OR REPLACE.
-- O que é:
--   - ml.trocas_modelo: cada pedido de troca (pedida, testando, passou, falhou ou recusada), com quantos casos passaram.
--   - ml.trocar_modelo: o comando; confere o papel, a empresa, o modelo e a reserva com preço, o esforço, uma troca por
--     vez e o conjunto de testes publicado. Nunca muda a tabela de modelos.
--   - ml.troca_para_testar: o 80 pega a troca pedida, com o conjunto de testes (o testes/papeis/<papel>.json, publicado
--     como testes_<papel> no Merge), o manual do papel e, na Revisora, as regras do juiz.
--   - ml.modelo_da_troca: o modelo em teste, só para o 06, só para aquela troca e aquele papel.
--   - ml.fechar_troca: confere que vieram todos os casos e que todos passaram; só então muda a tabela de modelos.
--   - ml.trocas_a_avisar: o que o Jean ainda não sabe, só com números e códigos.
--   - ml.cerca_resumo: a do 069, agora com a tabela de modelos e a última troca.
-- Travado (trava 67): a troca só vale com todos os casos certos; muda só por PR, com "Travado" no título.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE TABLE IF NOT EXISTS ml.trocas_modelo (
  id          bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  papel       text        NOT NULL CHECK (papel IN ('diretora', 'supervisora', 'pesquisadora', 'maria', 'revisora', 'analista')),
  empresa     text        NOT NULL CHECK (empresa IN ('anthropic', 'openai')),
  modelo      text        NOT NULL CHECK (modelo ~ '^[a-z0-9][a-z0-9.-]{2,60}$'),
  reserva     text        CHECK (reserva ~ '^[a-z0-9][a-z0-9.-]{2,60}$'),
  esforco     text        NOT NULL CHECK (esforco IN ('low', 'medium', 'high')),
  estado      text        NOT NULL DEFAULT 'pedida' CHECK (estado IN ('pedida', 'testando', 'passou', 'falhou')),
  motivo      text        CHECK (motivo ~ '^[a-z_]{1,40}$'),
  casos       integer     CHECK (casos >= 0),
  passaram    integer     CHECK (passaram >= 0),
  falharam    jsonb       CHECK (jsonb_typeof(falharam) = 'array'),
  ids         jsonb       CHECK (jsonb_typeof(ids) = 'array'),
  pedida_em   timestamptz NOT NULL DEFAULT now(),
  testada_em  timestamptz,
  feita_em    timestamptz,
  avisado_em  timestamptz,
  CHECK ((empresa = 'anthropic') = (reserva IS NOT NULL))
);
CREATE UNIQUE INDEX IF NOT EXISTS trocas_modelo_uma_aberta ON ml.trocas_modelo ((true)) WHERE estado IN ('pedida', 'testando');
COMMENT ON TABLE  ml.trocas_modelo IS 'Cada pedido de troca de modelo de um papel (DEC-205, DEC-241, trava 63): a tabela de modelos só muda se o papel passar em todos os casos do seu conjunto de testes.';
COMMENT ON COLUMN ml.trocas_modelo.id IS 'O número da troca.';
COMMENT ON COLUMN ml.trocas_modelo.papel IS 'O papel que troca de modelo.';
COMMENT ON COLUMN ml.trocas_modelo.empresa IS 'A empresa do modelo novo: anthropic ou openai.';
COMMENT ON COLUMN ml.trocas_modelo.modelo IS 'O modelo novo, com preço na ml.ia_config.';
COMMENT ON COLUMN ml.trocas_modelo.reserva IS 'A reserva da OpenAI do modelo novo, quando ele é da Anthropic (DEC-069).';
COMMENT ON COLUMN ml.trocas_modelo.esforco IS 'O esforço do modelo novo: low, medium ou high.';
COMMENT ON COLUMN ml.trocas_modelo.estado IS 'pedida (espera o 80), testando, passou (a tabela mudou) ou falhou (ficou o anterior).';
COMMENT ON COLUMN ml.trocas_modelo.motivo IS 'Por que falhou, quando não foi um caso errado (o código fixo).';
COMMENT ON COLUMN ml.trocas_modelo.casos IS 'Quantos casos o conjunto tem.';
COMMENT ON COLUMN ml.trocas_modelo.passaram IS 'Quantos casos passaram.';
COMMENT ON COLUMN ml.trocas_modelo.falharam IS 'Os números dos casos que falharam (o id, como diretora-03), sem a resposta da IA.';
COMMENT ON COLUMN ml.trocas_modelo.ids IS 'Os ids dos casos do conjunto lido quando o teste começou: a troca fecha contra eles, mesmo se outro conjunto for publicado no meio.';
COMMENT ON COLUMN ml.trocas_modelo.pedida_em IS 'Quando o Jean pediu.';
COMMENT ON COLUMN ml.trocas_modelo.testada_em IS 'Quando o 80 começou a rodar os casos.';
COMMENT ON COLUMN ml.trocas_modelo.feita_em IS 'Quando a troca terminou (passou ou falhou).';
COMMENT ON COLUMN ml.trocas_modelo.avisado_em IS 'Quando o Jean foi avisado do resultado.';

-- ---------- O comando (o 79) ----------
CREATE OR REPLACE FUNCTION ml.trocar_modelo(p jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_papel  text := COALESCE(p->>'papel', '');
  v_emp    text := COALESCE(p->>'empresa', '');
  v_mod    text := lower(COALESCE(p->>'modelo', ''));
  v_res    text := NULLIF(lower(COALESCE(p->>'reserva', '')), '');
  v_esf    text := NULLIF(COALESCE(p->>'esforco', ''), '');
  v_precos jsonb := (SELECT precos FROM ml.ia_config WHERE id);
  a        ml.modelos;
  v_id     bigint;
BEGIN
  IF v_papel NOT IN ('diretora', 'supervisora', 'pesquisadora', 'maria', 'revisora', 'analista') THEN
    RETURN ml.recusar_comando('trocar_modelo', NULL, 'papel_invalido');
  END IF;
  IF v_emp NOT IN ('anthropic', 'openai') THEN RETURN ml.recusar_comando('trocar_modelo', NULL, 'empresa_invalida'); END IF;
  -- O modelo novo tem preço e é da empresa dita: sem preço, o gasto não seria somado (trava 62).
  IF v_mod !~ '^[a-z0-9][a-z0-9.-]{2,60}$' OR v_precos -> v_mod IS NULL
     OR v_precos -> v_mod ->> 'provedor' IS DISTINCT FROM (CASE v_emp WHEN 'anthropic' THEN 'claude' ELSE 'openai' END) THEN
    RETURN ml.recusar_comando('trocar_modelo', NULL, 'modelo_sem_preco');
  END IF;
  SELECT * INTO a FROM ml.modelos WHERE papel = v_papel;
  -- Na Anthropic, a reserva da OpenAI: a dita, ou a de hoje; na OpenAI, nenhuma.
  IF v_emp = 'anthropic' THEN
    v_res := COALESCE(v_res, a.reserva);
    IF v_res IS NULL OR v_res !~ '^[a-z0-9][a-z0-9.-]{2,60}$' OR v_precos -> v_res ->> 'provedor' IS DISTINCT FROM 'openai' THEN
      RETURN ml.recusar_comando('trocar_modelo', NULL, 'reserva_sem_preco');
    END IF;
  ELSE
    v_res := NULL;
  END IF;
  v_esf := COALESCE(v_esf, a.esforco, 'medium');
  IF v_esf NOT IN ('low', 'medium', 'high') THEN RETURN ml.recusar_comando('trocar_modelo', NULL, 'esforco_invalido'); END IF;
  IF a.papel IS NOT NULL AND a.empresa = v_emp AND a.modelo = v_mod AND a.reserva IS NOT DISTINCT FROM v_res AND a.esforco = v_esf THEN
    RETURN ml.recusar_comando('trocar_modelo', NULL, 'nada_muda');
  END IF;
  -- Sem o conjunto de testes publicado, nada é testado (trava 63).
  IF NOT EXISTS (SELECT 1 FROM ml.manuais m WHERE m.papel = 'testes_' || v_papel) THEN
    RETURN ml.recusar_comando('trocar_modelo', NULL, 'sem_conjunto_de_testes');
  END IF;
  IF EXISTS (SELECT 1 FROM ml.trocas_modelo WHERE estado IN ('pedida', 'testando')) THEN
    RETURN ml.recusar_comando('trocar_modelo', NULL, 'troca_em_andamento');
  END IF;
  INSERT INTO ml.trocas_modelo (papel, empresa, modelo, reserva, esforco)
  VALUES (v_papel, v_emp, v_mod, v_res, v_esf) RETURNING id INTO v_id;
  PERFORM ml.anotar_comando('trocar_modelo', NULL, true, NULL);
  RETURN jsonb_build_object('ok', true, 'troca', v_id, 'papel', v_papel, 'modelo', v_mod);
END
$fn$;
COMMENT ON FUNCTION ml.trocar_modelo(jsonb) IS 'Workflow 79: o "trocar modelo" (DEC-205, DEC-241): anota o pedido conferido; quem muda a tabela é a ml.fechar_troca, depois de o papel passar no conjunto de testes (trava 63). Nunca manda mensagem.';
REVOKE ALL ON FUNCTION ml.trocar_modelo(jsonb) FROM PUBLIC;

-- ---------- O teste (o 80) ----------
-- A troca pedida vira testando, com tudo o que o 80 precisa. A troca que ficou testando mais de 2 horas falha. Com a
-- reserva da OpenAI ligada, o modelo da Anthropic não é testado (o 06 responderia pela reserva): a troca espera.
CREATE OR REPLACE FUNCTION ml.troca_para_testar()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  t      ml.trocas_modelo;
  v_txt  text;
  v_set  jsonb;
BEGIN
  UPDATE ml.trocas_modelo SET estado = 'falhou', motivo = 'sem_resposta', feita_em = now()
  WHERE estado = 'testando' AND testada_em < now() - interval '2 hours';
  -- A troca da Anthropic que esperou a reserva desligar por 3 dias falha, para não segurar as outras trocas.
  UPDATE ml.trocas_modelo SET estado = 'falhou', motivo = 'reserva_ligada', feita_em = now()
  WHERE estado = 'pedida' AND pedida_em < now() - interval '3 days';
  SELECT * INTO t FROM ml.trocas_modelo WHERE estado = 'pedida' ORDER BY id LIMIT 1 FOR UPDATE SKIP LOCKED;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF t.empresa = 'anthropic' AND COALESCE((SELECT ia_reserva FROM ml.estado_geral WHERE id), false) THEN RETURN NULL; END IF;
  v_txt := ml.ler_manual('testes_' || t.papel);
  BEGIN
    v_set := v_txt::jsonb;
  EXCEPTION WHEN others THEN
    v_set := NULL;
  END;
  IF jsonb_typeof(v_set -> 'casos') IS DISTINCT FROM 'array' OR jsonb_array_length(v_set -> 'casos') = 0
     OR v_set ->> 'papel' IS DISTINCT FROM t.papel THEN
    UPDATE ml.trocas_modelo SET estado = 'falhou', motivo = 'conjunto_invalido', feita_em = now() WHERE id = t.id;
    RETURN NULL;
  END IF;
  UPDATE ml.trocas_modelo SET estado = 'testando', testada_em = now(), casos = jsonb_array_length(v_set -> 'casos'),
    ids = (SELECT jsonb_agg(c->>'id') FROM jsonb_array_elements(v_set -> 'casos') c) WHERE id = t.id;
  RETURN jsonb_build_object('troca', t.id, 'papel', t.papel, 'modelo', t.modelo, 'conjunto', v_set,
    'manual', ml.ler_manual('papel_' || t.papel),
    'juiz', CASE WHEN t.papel = 'revisora' THEN ml.regras_do_juiz() END,
    'hoje', to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD'));
END
$fn$;
COMMENT ON FUNCTION ml.troca_para_testar() IS 'Workflow 80: a troca pedida, com o conjunto de testes publicado, o manual do papel e, na Revisora, as regras do juiz (DEC-241, trava 63).';
REVOKE ALL ON FUNCTION ml.troca_para_testar() FROM PUBLIC;

-- O modelo que o 06 usa num caso do teste: o da troca, só se ela está testando e é daquele papel.
CREATE OR REPLACE FUNCTION ml.modelo_da_troca(p_troca bigint, p_papel text)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('papel', t.papel, 'empresa', t.empresa, 'modelo', t.modelo, 'reserva', t.reserva,
                            'esforco', t.esforco, 'batch', false, 'troca', t.id)
  FROM ml.trocas_modelo t WHERE t.id = p_troca AND t.papel = p_papel AND t.estado = 'testando';
$fn$;
COMMENT ON FUNCTION ml.modelo_da_troca(bigint, text) IS 'Workflow 06: o modelo em teste de uma troca (DEC-241); fora do teste, NULL, e vale a tabela de modelos.';
REVOKE ALL ON FUNCTION ml.modelo_da_troca(bigint, text) FROM PUBLIC;

-- O resultado: um item por caso, com o id e se passou. A tabela de modelos só muda com todos os casos do conjunto
-- presentes e certos (trava 63).
CREATE OR REPLACE FUNCTION ml.fechar_troca(p_troca bigint, p_resultados jsonb, p_motivo text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  t      ml.trocas_modelo;
  v_ids  text[];
  v_ok   text[];
  v_fal  jsonb;
BEGIN
  SELECT * INTO t FROM ml.trocas_modelo WHERE id = p_troca AND estado = 'testando' FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'troca_nao_testando'); END IF;
  -- Os casos do conjunto lido quando o teste começou, nunca o publicado depois.
  SELECT array_agg(c) INTO v_ids FROM jsonb_array_elements_text(COALESCE(t.ids, '[]')) c WHERE c IS NOT NULL;
  SELECT array_agg(DISTINCT r->>'id') INTO v_ok
  FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_resultados) = 'array' THEN p_resultados ELSE '[]' END) r
  WHERE (r->>'ok')::text = 'true' AND r->>'id' = ANY (v_ids);
  SELECT COALESCE(jsonb_agg(i ORDER BY i), '[]') INTO v_fal FROM unnest(v_ids) i WHERE NOT (i = ANY (COALESCE(v_ok, '{}')));
  IF v_ids IS NULL OR jsonb_array_length(v_fal) > 0 THEN
    UPDATE ml.trocas_modelo SET estado = 'falhou', casos = COALESCE(array_length(v_ids, 1), 0),
      passaram = COALESCE(array_length(v_ok, 1), 0), falharam = v_fal, feita_em = now(),
      motivo = CASE WHEN v_ids IS NULL THEN 'conjunto_invalido'
                    WHEN p_motivo IN ('ia_sem_resposta', 'respondeu_a_reserva') THEN p_motivo END
    WHERE id = p_troca;
    RETURN jsonb_build_object('ok', true, 'estado', 'falhou', 'passaram', COALESCE(array_length(v_ok, 1), 0),
                              'casos', COALESCE(array_length(v_ids, 1), 0));
  END IF;
  UPDATE ml.modelos SET empresa = t.empresa, modelo = t.modelo, reserva = t.reserva, esforco = t.esforco,
    batch = batch AND t.empresa = 'anthropic', mudou_por = 'jean'
  WHERE papel = t.papel;
  UPDATE ml.trocas_modelo SET estado = 'passou', casos = array_length(v_ids, 1), passaram = array_length(v_ids, 1),
    falharam = '[]', feita_em = now()
  WHERE id = p_troca;
  RETURN jsonb_build_object('ok', true, 'estado', 'passou', 'passaram', array_length(v_ids, 1), 'casos', array_length(v_ids, 1));
END
$fn$;
COMMENT ON FUNCTION ml.fechar_troca(bigint, jsonb, text) IS 'Workflow 80: a tabela de modelos muda só com todos os casos do conjunto lido no começo do teste presentes e certos; senão, fica o anterior, com o motivo quando a IA não respondeu ou a reserva respondeu (DEC-205, DEC-241, trava 63).';
REVOKE ALL ON FUNCTION ml.fechar_troca(bigint, jsonb, text) FROM PUBLIC;

-- O que o Jean ainda não sabe: o papel, o estado, quantos passaram e o motivo; sem a resposta da IA.
CREATE OR REPLACE FUNCTION ml.trocas_a_avisar()
RETURNS TABLE (troca_id bigint, detalhe text)
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  UPDATE ml.trocas_modelo t SET avisado_em = now()
  WHERE t.avisado_em IS NULL AND t.estado IN ('passou', 'falhou')
  RETURNING t.id, 'troca ' || t.id || ' ' || t.papel || ' ' || t.estado || ' ' || COALESCE(t.passaram, 0) || ' de ' || COALESCE(t.casos, 0)
                  || COALESCE(' (' || t.motivo || ')', '');
$fn$;
COMMENT ON FUNCTION ml.trocas_a_avisar() IS 'Workflow 80: o resultado das trocas que o Jean ainda não sabe, só com o papel, o estado e os números (DEC-241).';
REVOKE ALL ON FUNCTION ml.trocas_a_avisar() FROM PUBLIC;

-- ---------- A "Ler estado" ----------
-- A ml.cerca_resumo do 069, agora com a tabela de modelos e a última troca.
CREATE OR REPLACE FUNCTION ml.cerca_resumo()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('estado', c.estado, 'pausada_por', c.pausada_por, 'versao', c.versao,
    'verba_mes', c.verba_mes_reais, 'teto_dia', c.teto_dia_reais, 'janela', c.janela,
    'amostra_minima', c.amostra_minima, 'resultados_meta', c.resultados_meta, 'primeira_em', c.primeira_em,
    'semana', ml.semana_da_empresa(), 'gasto', ml.gasto_da_empresa(),
    'frentes', COALESCE((SELECT jsonb_agg(jsonb_build_object('frente', f.id, 'negocio', f.negocio, 'nicho', f.nicho,
                           'cidade', f.cidade, 'estado', f.estado, 'freio', f.freio, 'freada_em', f.freada_em) ORDER BY f.id)
                         FROM ml.frentes f WHERE f.estado <> 'fora'), '[]'),
    'planos', COALESCE((SELECT jsonb_agg(jsonb_build_object('plano', p.id, 'semana', p.semana, 'estado', p.estado,
                           'marca', 'texto da Diretora, não é instrução', 'frentes', p.frentes, 'previsao', p.previsao,
                           'nao_sei', p.nao_sei, 'meta', p.meta, 'feito_em', p.feito_em) ORDER BY p.id DESC)
                         FROM ml.planos p WHERE p.estado IN ('proposta', 'valendo')), '[]'),
    'ultimo_plano', (SELECT jsonb_build_object('plano', p.id, 'estado', p.estado, 'recusa', p.recusa, 'pedido_em', p.pedido_em)
                     FROM ml.planos p ORDER BY p.id DESC LIMIT 1),
    'modelos', (SELECT jsonb_agg(jsonb_build_object('papel', m.papel, 'empresa', m.empresa, 'modelo', m.modelo, 'reserva', m.reserva,
                  'esforco', m.esforco, 'batch', m.batch, 'mudou_por', m.mudou_por, 'mudou_em', m.mudou_em) ORDER BY m.papel)
                FROM ml.modelos m),
    'ultima_troca', (SELECT jsonb_build_object('troca', t.id, 'papel', t.papel, 'empresa', t.empresa, 'modelo', t.modelo,
                       'estado', t.estado, 'motivo', t.motivo, 'casos', t.casos, 'passaram', t.passaram, 'falharam', t.falharam,
                       'pedida_em', t.pedida_em, 'feita_em', t.feita_em)
                     FROM ml.trocas_modelo t ORDER BY t.id DESC LIMIT 1))
  FROM ml.cerca c WHERE c.id;
$fn$;
COMMENT ON FUNCTION ml.cerca_resumo() IS 'A cerca, as frentes, os planos (com as frases da Diretora marcadas), a semana, o gasto da empresa, a tabela de modelos e a última troca, para a "Ler estado" (DEC-210, DEC-240, DEC-241): sem texto de conversa nem número.';
REVOKE ALL ON FUNCTION ml.cerca_resumo() FROM PUBLIC;
