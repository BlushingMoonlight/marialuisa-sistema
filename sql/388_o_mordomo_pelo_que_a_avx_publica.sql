-- 388_o_mordomo_pelo_que_a_avx_publica.sql — Quem é o Mordomo e do que ele fala vem do que a AVX publica (DEC-641; trava 137).
-- Quem usa: o 98, na pergunta "está no ar?" e na mensagem da casa de demonstração.
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: não. Nada sai a contato e nada liga.
-- O que é: o texto do Mordomo estava escrito no 98. Agora é o fato "mordomo" da AVX. Sem ele publicado, o modo mordomo fica desligado, e o site
--   responde pela própria página, como já faz com o touch point desligado. A Maria do site não muda.
-- Funções recriadas a partir da última versão: chat_site_ligado (218), chat_site_ia (219).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.chat_site_ligado(p_modo text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.touch_point_ligado('avx.chat_site')
     AND (p_modo = 'maria' OR (p_modo = 'mordomo' AND ml.touch_point_ligado('avx.mordomo_demo') AND ml.fato_publicado('avx', 'mordomo') IS NOT NULL));
$fn$;
COMMENT ON FUNCTION ml.chat_site_ligado(text) IS 'O modo da conversa do site está ligado? O mordomo, só com o touch point dele e com o texto dele publicado pela AVX (DEC-456, DEC-641; travas 136 e 137).';

CREATE OR REPLACE FUNCTION ml.chat_site_ia(p_modo text)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.conhecimento; v_txt text; v_resto text; v_ini integer; p record;
BEGIN
  IF p_modo NOT IN ('maria', 'mordomo') OR NOT ml.touch_point_ligado('avx.conhecimento') THEN RETURN NULL; END IF;
  SELECT * INTO c FROM ml.conhecimento x WHERE x.marca = 'avx' AND x.atual;
  IF NOT FOUND THEN RETURN NULL; END IF;
  v_txt := E'\n' || c.arquivo;
  v_ini := strpos(v_txt, E'\n## Os modelos de mensagem');
  IF v_ini > 0 THEN
    v_resto := substr(v_txt, v_ini + 1);
    v_txt := left(v_txt, v_ini - 1) || COALESCE(substr(v_resto, NULLIF(strpos(v_resto, E'\n## '), 0)), '');
  END IF;
  FOR p IN SELECT x.key, x.value FROM jsonb_each(c.precos) x LOOP
    v_txt := replace(v_txt, '{{preco:' || p.key || '}}', ml.preco_em_reais((p.value #>> '{}')::numeric));
  END LOOP;
  RETURN jsonb_build_object('conhecimento', btrim(v_txt, E'\n'),
    'manual', CASE WHEN p_modo = 'maria' THEN ml.ler_manual('negocio_avx') END,
    'mordomo', CASE WHEN p_modo = 'mordomo' THEN ml.fato_publicado('avx', 'mordomo') END);
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_ia(text) IS 'O que vai à IA na conversa do site: o conhecimento da AVX e o manual, no modo maria; no mordomo, o texto que a AVX publicou para ele (DEC-459, DEC-641).';
