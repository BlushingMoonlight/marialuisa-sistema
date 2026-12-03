-- 045_fiquei_fora.sql — Ela percebe, na volta, que ficou fora do ar.
--
-- Quem usa: o 22 (enviar), a cada minuto.
-- Pode rodar de novo: sim. CREATE OR REPLACE.
-- O que é: a análise da missão 4 (DEC-172). O banco do n8n ficou fora na abertura da janela, e as primeiras mensagens
--   só saíram quando ele voltou, uma hora e meia depois, sem ninguém saber. O 22 roda a cada minuto: se a rodada
--   anterior foi há 15 minutos ou mais, ela ficou fora do ar nesse tempo, e o 22 avisa o Jean (o aviso fora_do_ar do 30)
--   com o começo e o fim, em Brasília.
--   - ml.ver_se_fiquei_fora(): anota a rodada do 22 (ml.estado_workflows, workflow 22, ultima_rodada) e diz se houve o
--     buraco, com o "de" e o "até" em HHhMM e quantas mensagens esperavam na fila.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.ver_se_fiquei_fora()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_antes timestamptz;
  v_fila  integer;
  hm CONSTANT text := 'FMHH24"h"MI';
BEGIN
  SELECT atualizado_em INTO v_antes FROM ml.estado_workflows WHERE workflow = 22 AND chave = 'ultima_rodada' FOR UPDATE;
  PERFORM ml.marcar_rodada(22::smallint);
  -- A primeira rodada (sem a anterior) e a rodada normal (de minuto em minuto, com folga) não avisam.
  IF v_antes IS NULL OR v_antes > now() - interval '15 minutes' THEN
    RETURN jsonb_build_object('avisar', false);
  END IF;
  SELECT count(*) INTO v_fila FROM ml.mensagens WHERE estado = 'na_fila' AND direcao = 'saida';
  RETURN jsonb_build_object('avisar', true,
    'de', to_char(v_antes AT TIME ZONE 'America/Sao_Paulo', hm),
    'ate', to_char(now() AT TIME ZONE 'America/Sao_Paulo', hm),
    'desde', to_char(v_antes AT TIME ZONE 'America/Sao_Paulo', 'FMDD'),
    'dias', (now() AT TIME ZONE 'America/Sao_Paulo')::date - (v_antes AT TIME ZONE 'America/Sao_Paulo')::date,
    'na_fila', v_fila);
END
$fn$;
COMMENT ON FUNCTION ml.ver_se_fiquei_fora() IS 'Workflow 22: anota a rodada e, se a anterior foi há 15 minutos ou mais, devolve o buraco (de, até, em Brasília) para o aviso fora_do_ar (DEC-172).';

REVOKE ALL ON FUNCTION ml.ver_se_fiquei_fora() FROM PUBLIC;
