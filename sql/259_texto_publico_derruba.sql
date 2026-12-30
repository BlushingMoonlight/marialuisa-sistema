-- 259_texto_publico_derruba.sql — Qualquer mensagem do Jean derruba o texto que ia a público (DEC-510; trava 79; seção
-- 3.4 de docs/fluxo/negocios.md).
-- O que é: a ml.mudar_resposta_oficial(p_pergunta) no lugar da ml.mudar_resposta_oficial() do sql/256. A regra não lê o
--   que ele escreveu: o texto que espera o "pode" cai sempre; o já aprovado que o 99 ainda não levou cai também, a não
--   ser que a mensagem seja uma pergunta clara (quem diz é o 17). Devolve o que aconteceu, para a primeira frase dela.
-- Quem usa: o workflow 17, em toda mensagem que não é o "pode" nem o "publica" ou o "tira a resposta oficial N".
-- Pode rodar de novo: sim. DROP IF EXISTS e CREATE OR REPLACE.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

DROP FUNCTION IF EXISTS ml.mudar_resposta_oficial();
CREATE OR REPLACE FUNCTION ml.mudar_resposta_oficial(p_pergunta boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE o ml.ordens_pendentes; v_pendente bigint; v_caiu bigint[]; v_comecou bigint[];
BEGIN
  SELECT * INTO o FROM ml.ordens_pendentes ORDER BY id DESC LIMIT 1 FOR UPDATE;
  IF FOUND AND o.comando = 'publicar_resposta_oficial' AND o.usada_em IS NULL AND NOT o.descartada THEN
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    -- A que venceu (15 minutos) já não valia: cai sem aviso.
    IF o.expira_em >= now() THEN v_pendente := (o.campos->>'resposta_id')::bigint; END IF;
  END IF;
  IF NOT COALESCE(p_pergunta, false) THEN
    WITH c AS (UPDATE ml.respostas_oficiais r SET aprovada_em = NULL
               WHERE r.estado = 'esperando_pr' AND r.tirar IS NULL AND r.aprovada_em IS NOT NULL AND r.tentada_em IS NULL RETURNING r.id)
    SELECT array_agg(c.id) INTO v_caiu FROM c;
    -- As aprovadas na última meia hora que o 99 já começou a levar: não param, e ela diz isso.
    SELECT array_agg(r.id ORDER BY r.id) INTO v_comecou FROM ml.respostas_oficiais r
    WHERE r.tirar IS NULL AND r.aprovada_em > now() - interval '30 minutes' AND (r.estado = 'pr_aberto' OR r.tentada_em IS NOT NULL);
  END IF;
  IF v_pendente IS NOT NULL AND v_pendente <> ALL (COALESCE(v_caiu, '{}')) THEN v_caiu := v_caiu || v_pendente; END IF;
  IF v_caiu IS NULL AND v_comecou IS NULL THEN RETURN NULL; END IF;
  RETURN jsonb_build_object('nao_vao', (SELECT COALESCE(jsonb_agg(x ORDER BY x), '[]') FROM unnest(v_caiu) x), 'ja_comecou', to_jsonb(COALESCE(v_comecou, '{}')));
END
$fn$;
COMMENT ON FUNCTION ml.mudar_resposta_oficial(boolean) IS 'Workflow 17: a mensagem do Jean que não é o "pode" nem o "publica" ou o "tira a resposta oficial N" derruba o texto que espera o "pode" e, se não for uma pergunta clara, toda aprovação que o 99 ainda não levou; devolve os números das que não vão mais (nao_vao) e das que ele já começou (ja_comecou), ou vazio (DEC-507, DEC-510, trava 79).';
REVOKE ALL ON FUNCTION ml.mudar_resposta_oficial(boolean) FROM PUBLIC;
