-- 290_chat_site_no_ar.sql — O chat do site da AVX pronto para o Jean ligar: o site pergunta se a conversa está no ar antes de
-- mostrar o botão, e o avx.chat_site e o avx.mordomo_demo passam a construídos (DEC-541; travas 87, 136 e 137).
-- Quem usa: o 98 (o nó "Ver se está no ar") e o 81 (o "ligar" do Jean).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: só o "construído" dos dois touch points, que continuam desligados.
-- O que é:
--   1. ml.chat_site_no_ar: 'ligado', 'desligado' ou 'limite', com as mesmas condições da ml.chat_site_mensagem para uma
--      conversa nova. Só lê: nada grava, nada conta e nada chama a IA.
--   2. Os dois touch points construídos: o "ligar" do Jean deixa de ser recusado. Nada liga aqui.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.chat_site_no_ar(p_endereco_hash text)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE l jsonb := ml.chat_site_limites(); d ml.chat_site_dia; x jsonb; ia jsonb;
BEGIN
  -- Sem o touch point, sem o conhecimento da AVX ou sem o manual, a Maria não teria como responder.
  IF NOT ml.chat_site_ligado('maria') THEN RETURN 'desligado'; END IF;
  ia := ml.chat_site_ia('maria');
  IF ia->>'conhecimento' IS NULL OR ia->>'manual' IS NULL THEN RETURN 'desligado'; END IF;
  IF COALESCE(p_endereco_hash, '') !~ '^[0-9a-f]{64}$' THEN RETURN 'limite'; END IF;
  -- Os limites de uma conversa nova (trava 136) e o dinheiro (trava 62): os mesmos da ml.chat_site_mensagem.
  IF (SELECT count(*) FROM ml.chat_site_conversas
      WHERE endereco_hash = p_endereco_hash AND aberta_em > now() - interval '24 hours') >= (l->>'por_endereco')::int THEN
    RETURN 'limite';
  END IF;
  SELECT * INTO d FROM ml.chat_site_dia WHERE dia = ml.chat_site_hoje();
  x := ml.verba_conta();
  IF COALESCE(d.conversas, 0) >= (l->>'por_dia')::int OR x->>'corta' IS NOT NULL
     OR COALESCE(d.gasto_reais, 0) >= COALESCE((x->>'teto_dia')::numeric, 40) / 2 THEN
    RETURN 'limite';
  END IF;
  RETURN 'ligado';
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_no_ar(text) IS 'Workflow 98: se a conversa do site da AVX está no ar para uma conversa nova deste endereço (ligado, desligado ou limite), para o site só mostrar o botão com o ligado (DEC-541, trava 136). Só lê.';
REVOKE ALL ON FUNCTION ml.chat_site_no_ar(text) FROM PUBLIC;

UPDATE ml.touch_points SET construido = true WHERE nome IN ('avx.chat_site', 'avx.mordomo_demo') AND NOT construido;
