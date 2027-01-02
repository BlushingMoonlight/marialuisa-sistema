-- 425_reserva_no_claude.sql — A reserva da IA do texto passa a ser outro modelo do Claude (DEC-687, travas 27 e 63).
--
-- O que é: o Jean decidiu em 01/01/2027 que a OpenAI fica só com o áudio. Cada papel segue com o modelo dele, e a reserva da linha, que era
--   um modelo da OpenAI, vira outro modelo do Claude: o Sonnet 5.6 ou, quando o papel já usa o Sonnet 5.6, o Sonnet 5.5.
--   1. A conferência da ml.modelos: só modelos do Claude com preço, e a reserva diferente do modelo.
--   2. O "trocar modelo" segue a mesma regra.
--   3. As reservas de hoje trocam, e a reserva antiga (ia_reserva) fica desligada: ninguém mais a liga.
-- Quem usa: o 06 (lê a linha do papel) e o 72. A transcrição do áudio, no 20, não muda.
-- Pode rodar de novo: sim. Apaga dado: não. Os preços da OpenAI ficam na ml.ia_config, para o histórico do gasto.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A conferência da tabela ----------
CREATE OR REPLACE FUNCTION ml.reserva_de(p_modelo text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_modelo = 'claude-sonnet-5-6' THEN 'claude-sonnet-5-5' ELSE 'claude-sonnet-5-6' END;
$fn$;
COMMENT ON FUNCTION ml.reserva_de(text) IS 'A reserva de um modelo quando ninguém diz outra: o Sonnet 5.6 ou, para ele mesmo, o Sonnet 5.5 (DEC-687).';
REVOKE ALL ON FUNCTION ml.reserva_de(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.modelos_conferir()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_precos jsonb := (SELECT precos FROM ml.ia_config WHERE id);
BEGIN
  IF v_precos -> NEW.modelo IS NULL THEN RAISE EXCEPTION 'modelo sem preço na ml.ia_config: %', NEW.modelo; END IF;
  IF NEW.empresa <> 'anthropic' OR v_precos -> NEW.modelo ->> 'provedor' IS DISTINCT FROM 'claude' THEN
    RAISE EXCEPTION 'só o Claude escreve (DEC-687): % não é um modelo dele', NEW.modelo;
  END IF;
  IF NEW.reserva = NEW.modelo OR v_precos -> NEW.reserva ->> 'provedor' IS DISTINCT FROM 'claude' THEN
    RAISE EXCEPTION 'a reserva % não é outro modelo do Claude com preço', NEW.reserva;
  END IF;
  NEW.mudou_em := now();
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.modelos_conferir() IS 'Gatilho da ml.modelos: o modelo e a reserva são do Claude, têm preço e são diferentes (DEC-205, DEC-687).';
REVOKE ALL ON FUNCTION ml.modelos_conferir() FROM PUBLIC;

-- ---------- 2. O "trocar modelo" ----------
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
  IF v_papel NOT IN ('maria', 'revisora') THEN
    RETURN ml.recusar_comando('trocar_modelo', NULL, 'papel_invalido');
  END IF;
  IF COALESCE(p->>'acao', 'trocar') NOT IN ('trocar', 'so_testar') THEN
    RETURN ml.recusar_comando('trocar_modelo', NULL, 'acao_invalida');
  END IF;
  -- O "só testar" (DEC-303): o modelo que o papel já usa, como está na tabela; a empresa, o modelo, a reserva e o
  -- esforço do pedido não contam, e a tabela de modelos nunca muda.
  IF p->>'acao' = 'so_testar' THEN
    SELECT * INTO a FROM ml.modelos WHERE papel = v_papel;
    IF NOT FOUND THEN RETURN ml.recusar_comando('trocar_modelo', NULL, 'papel_sem_modelo'); END IF;
    IF NOT EXISTS (SELECT 1 FROM ml.manuais m WHERE m.papel = 'testes_' || v_papel) THEN
      RETURN ml.recusar_comando('trocar_modelo', NULL, 'sem_conjunto_de_testes');
    END IF;
    IF EXISTS (SELECT 1 FROM ml.trocas_modelo WHERE estado IN ('pedida', 'testando')) THEN
      RETURN ml.recusar_comando('trocar_modelo', NULL, 'troca_em_andamento');
    END IF;
    INSERT INTO ml.trocas_modelo (papel, empresa, modelo, reserva, esforco, so_testar)
    VALUES (v_papel, a.empresa, a.modelo, a.reserva, a.esforco, true) RETURNING id INTO v_id;
    PERFORM ml.anotar_comando('trocar_modelo', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'troca', v_id, 'papel', v_papel, 'modelo', a.modelo, 'so_testar', true);
  END IF;
  -- Só o Claude escreve (DEC-687): a OpenAI ficou só com o áudio.
  IF v_emp <> 'anthropic' THEN RETURN ml.recusar_comando('trocar_modelo', NULL, 'empresa_invalida'); END IF;
  -- O modelo novo tem preço e é da empresa dita: sem preço, o gasto não seria somado (trava 62).
  IF v_mod !~ '^[a-z0-9][a-z0-9.-]{2,60}$' OR v_precos -> v_mod IS NULL
     OR v_precos -> v_mod ->> 'provedor' IS DISTINCT FROM 'claude' THEN
    RETURN ml.recusar_comando('trocar_modelo', NULL, 'modelo_sem_preco');
  END IF;
  SELECT * INTO a FROM ml.modelos WHERE papel = v_papel;
  -- A reserva é outro modelo do Claude: a dita, a de hoje ou, se ela é o próprio modelo novo, a de sempre.
  v_res := COALESCE(v_res, NULLIF(a.reserva, v_mod), ml.reserva_de(v_mod));
  IF v_res = v_mod OR v_res !~ '^[a-z0-9][a-z0-9.-]{2,60}$' OR v_precos -> v_res ->> 'provedor' IS DISTINCT FROM 'claude' THEN
    RETURN ml.recusar_comando('trocar_modelo', NULL, 'reserva_sem_preco');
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
REVOKE ALL ON FUNCTION ml.trocar_modelo(jsonb) FROM PUBLIC;

-- ---------- 3. As reservas de hoje ----------
UPDATE ml.modelos SET reserva = ml.reserva_de(modelo), mudou_por = 'pr' WHERE reserva !~ '^claude-';
UPDATE ml.trocas_modelo SET reserva = ml.reserva_de(modelo) WHERE estado IN ('pedida', 'testando') AND empresa = 'anthropic' AND reserva !~ '^claude-';
UPDATE ml.trocas_modelo SET estado = 'falhou', motivo = 'empresa_invalida' WHERE estado IN ('pedida', 'testando') AND empresa = 'openai';
DO $do$ BEGIN PERFORM ml.marcar_reserva(false); END $do$;

COMMENT ON COLUMN ml.modelos.empresa IS 'Quem responde: só anthropic desde a DEC-687.';
COMMENT ON COLUMN ml.modelos.reserva IS 'O outro modelo do Claude, que responde a mensagem que o de sempre não conseguiu (DEC-160, DEC-687). Era um modelo da OpenAI até a DEC-687.';
COMMENT ON COLUMN ml.trocas_modelo.reserva IS 'A reserva do modelo novo: outro modelo do Claude (DEC-687). Nas trocas antigas, um modelo da OpenAI.';
COMMENT ON COLUMN ml.estado_geral.ia_reserva IS 'Sem uso desde a DEC-687, sempre falso: era a passagem para a OpenAI quando os créditos do Claude acabavam (DEC-069).';
COMMENT ON FUNCTION ml.marcar_reserva(boolean) IS 'Sem uso desde a DEC-687: ligava e desligava a reserva da OpenAI (DEC-069).';
COMMENT ON FUNCTION ml.avisar_claude_falhou() IS 'Workflow 06: o aviso de que outro modelo do Claude respondeu no lugar do de sempre, no máximo uma vez por dia (DEC-160, DEC-687).';
