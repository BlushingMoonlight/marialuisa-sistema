-- 068_teto_do_dia_e_audio.sql — As respostas do Jean às Q-111 e Q-112: o teto de R$ 15 por dia desde já (DEC-238) e a
-- transcrição do áudio dentro do teto (DEC-239, trava 62).
--
-- Quem usa: o 06 e o 05 (o teto do dia passa a cortar pela ml.verba_conta, como o do mês) e o 20 (cada áudio
--   transcrito grava uma linha no diário com os segundos e o custo, ml.registrar_transcricao).
-- Pode rodar de novo: sim. O teto do dia só entra quando ainda está vazio; o preço do áudio, só quando falta; a coluna
--   com ADD COLUMN IF NOT EXISTS; a troca da conferência da coluna operacao só quando ela ainda não aceita "transcrever";
--   CREATE OR REPLACE.
-- O que é:
--   - o teto do dia na ml.verba (R$ 15) e o preço por minuto da transcrição na ml.ia_config;
--   - a coluna audio_segundos e a operação "transcrever" no diário;
--   - ml.registrar_transcricao: a linha de cada áudio transcrito, com o custo em reais.
-- Travado (trava 67): cita a ml.verba; o PR diz "Travado" no título.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- O teto do dia (DEC-238) ----------
-- R$ 15 por dia (10% do mês), até a cerca do "bora trabalhar" trazer o dela, por PR.
UPDATE ml.verba SET teto_dia_reais = 15, mudou_em = now() WHERE id AND teto_dia_reais IS NULL;
COMMENT ON COLUMN ml.verba.teto_dia_reais IS 'O teto do dia, em reais: R$ 15 desde a DEC-238 (10% do mês); muda por PR travado quando a cerca vier (DEC-210).';

-- ---------- O áudio no teto (DEC-239) ----------
-- O preço da transcrição, por minuto de áudio (US$ 0,0045, DEC-056), ao lado dos preços por token. O provedor é
-- "openai_audio", e não "openai": a conferência da ml.modelos (sql/062) só aceita como modelo ou reserva de um papel o
-- preço com o provedor da empresa, e a transcrição não é um modelo de conversa (não tem preço por token).
UPDATE ml.ia_config SET precos = precos || '{"gpt-transcribe": {"provedor": "openai_audio", "minuto": 0.0045}}'::jsonb
WHERE id AND NOT precos ? 'gpt-transcribe';
COMMENT ON COLUMN ml.ia_config.precos IS 'Os preços em dólar por modelo: por milhão de tokens (entrada, saida, cache_leitura) nos modelos de conversa; por minuto de áudio (minuto) na transcrição, com o provedor openai_audio (DEC-239).';

ALTER TABLE ml.diario ADD COLUMN IF NOT EXISTS audio_segundos integer CHECK (audio_segundos BETWEEN 0 AND 36000);
COMMENT ON COLUMN ml.diario.audio_segundos IS 'Na transcrição: os segundos do áudio (o custo é o preço por minuto da ml.ia_config vezes os minutos, DEC-239).';

DO $do$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'ml.diario'::regclass AND conname = 'diario_operacao_check'
                   AND pg_get_constraintdef(oid) LIKE '%transcrever%') THEN
    ALTER TABLE ml.diario DROP CONSTRAINT IF EXISTS diario_operacao_check;
    ALTER TABLE ml.diario ADD CONSTRAINT diario_operacao_check
      CHECK (operacao IN ('chat', 'batch', 'busca', 'receber', 'enviar', 'descartar', 'reter', 'teto', 'revisar', 'transcrever'));
  END IF;
END
$do$;
COMMENT ON COLUMN ml.diario.operacao IS 'O que foi feito (gen_ai.operation.name): chat, batch, busca, receber, enviar, descartar, reter, teto, revisar (o veredito da Revisora, DEC-233) ou transcrever (o áudio, DEC-239).';

-- O 20, depois de cada transcrição: uma linha no diário com os segundos e o custo em reais, que entra no teto como o
-- resto. A transcrição que falhou entra sem custo. Na mesma transação: se a gravação falhar, o passo para (trava 65).
CREATE OR REPLACE FUNCTION ml.registrar_transcricao(p_segundos integer, p_contato bigint, p_resultado text DEFAULT 'ok')
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_seg integer := LEAST(GREATEST(COALESCE(p_segundos, 0), 0), 36000); v_minuto numeric; v_custo numeric; v_cambio numeric;
        v_res text := CASE WHEN p_resultado ~ '^[a-z_]{1,40}$' THEN p_resultado ELSE 'ok' END;
BEGIN
  v_minuto := (SELECT (precos -> 'gpt-transcribe' ->> 'minuto')::numeric FROM ml.ia_config WHERE id);
  v_custo := CASE WHEN v_res = 'ok' THEN v_seg / 60.0 * COALESCE(v_minuto, 0) ELSE 0 END;
  v_cambio := (SELECT cambio FROM ml.verba WHERE id);
  INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, missao_id, apelido, resultado, empresa, modelo,
                         custo_usd, custo_reais, audio_segundos)
  VALUES ('maria', 'transcrever', 'contato', 'openai', (SELECT missao_id FROM ml.contatos WHERE id = p_contato),
          ml.apelido_do_contato(p_contato), v_res, 'openai', 'gpt-transcribe', v_custo, v_custo * v_cambio, v_seg);
  RETURN jsonb_build_object('segundos', v_seg, 'custo_reais', round(v_custo * v_cambio, 4));
END
$fn$;
COMMENT ON FUNCTION ml.registrar_transcricao(integer, bigint, text) IS 'Workflow 20: grava no diário a transcrição de um áudio, com os segundos e o custo pelo preço por minuto; o custo entra no teto (DEC-239, trava 62).';
REVOKE ALL ON FUNCTION ml.registrar_transcricao(integer, bigint, text) FROM PUBLIC;
