-- Dados inventados. Teste: a rotina do GitHub que só não conseguiu se conectar ao n8n avisa em 2 horas (a cópia, em 26); a outra
-- falha, em 45 minutos, como antes (DEC-556, trava 167); sql/303.
BEGIN;
CREATE FUNCTION pg_temp.avisa(p_nome text, p_ha interval, p_seguidas int, p_conexao jsonb) RETURNS text LANGUAGE sql AS $f$
  SELECT string_agg(evento || ' ' || detalhe, ',') FROM ml.vigiar_acoes(jsonb_build_array(jsonb_build_object('nome', p_nome, 'ok', false, 'seguidas', p_seguidas,
    'conexao', p_conexao, 'desde', to_char(now() AT TIME ZONE 'UTC' - p_ha, 'YYYY-MM-DD"T"HH24:MI:SS"Z"')))) $f$;
DO $t$
DECLARE v text; j jsonb;
BEGIN
  DELETE FROM ml.alarmes WHERE chave LIKE 'acao:%';
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  FOREACH v IN ARRAY ARRAY['vigiar', 'no-ar', 'publicar'] LOOP
    ASSERT pg_temp.avisa(v, '115 minutes', 5, 'true') IS NULL, v || ': só a conexão avisou cedo';
    ASSERT pg_temp.avisa(v, '121 minutes', 5, 'true') = 'acao_falhou ' || v || ' conexao', v || ': só a conexão, por 2 horas';
    -- Sem a marca (também a que veio torta ou vazia), vale o critério de sempre.
    FOREACH j IN ARRAY ARRAY['false'::jsonb, 'null'::jsonb, '"x"'::jsonb] LOOP
      ASSERT pg_temp.avisa(v, '46 minutes', 2, j) = 'acao_falhou ' || v, v || ': a falha de verdade demorou';
    END LOOP;
  END LOOP;
  ASSERT pg_temp.avisa('vigiar', '3 hours', 1, 'true') IS NULL, 'uma falha só do vigia avisou';
  ASSERT pg_temp.avisa('backup', '25 hours', 1, 'true') IS NULL AND pg_temp.avisa('backup', '27 hours', 2, 'true') = 'acao_falhou backup conexao', 'a cópia';
  -- Um alarme só por rotina, e a volta fecha.
  ASSERT ml.rota_do_aviso('acao_falhou', 'vigiar conexao')->>'so_registro' = 'true', 'a rotina do GitHub foi ao Jean (DEC-626)';
  ASSERT pg_temp.avisa('vigiar', '5 hours', 5, 'true') IS NULL AND pg_temp.avisa('vigiar', '5 hours', 5, 'false') IS NULL, 'repetiu';
  SELECT string_agg(evento || ' ' || detalhe, ',') INTO v FROM ml.vigiar_acoes('[{"nome": "vigiar", "ok": true}]');
  ASSERT v = 'acao_voltou vigiar', 'a volta: ' || COALESCE(v, 'nada');
END
$t$;
ROLLBACK;
