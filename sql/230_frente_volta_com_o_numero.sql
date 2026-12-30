-- 230_frente_volta_com_o_numero.sql — A frente freada só pelo número fora volta sozinha (DEC-472; trava 61).
-- O que é: o freio pelo número fora (DEC-211, DEC-253) parava todas as frentes da cerca até o "retoma a frente N" do
--   Jean; numa queda curta do WhatsApp, elas ficavam paradas sem ninguém notar. Agora, quando o número volta e o 04 o
--   confere no ar por 10 minutos seguidos, as frentes freadas só pelo numero_fora antes dessa volta voltam sozinhas, com
--   as missões que o freio pausou, e o Jean é avisado (o evento frente_voltou do 30, pelo 75). O freio pelos pedidos
--   para sair continua só com o Jean; a frente que já soma 3 pedidos para sair não volta: o freio passa a ser o dos
--   pedidos, e o 75 avisa como sempre. Só a queda curta (de até 30 minutos) volta, e nunca com troca do número ou outro
--   dono entre o freio e a volta: aí o Jean recebe o aviso frente_nao_voltou e retoma. A volta sozinha não conta como a
--   volta do Jean (a retomada_em não muda).
--   1. ml.estado_geral.numero_no_ar_desde, gravada pelo gatilho numero_no_ar_desde (o 04 e as trocas de número gravam o
--      numero_no_ar por caminhos diferentes, e o gatilho pega todos).
--   2. ml.frentes.volta_sozinha_em, dono_na_freada (o gatilho frente_dono_na_freada) e volta_negada_em.
--   3. ml.frentes_voltam_com_o_numero(): o 75 chama a cada minuto, junto da ml.freios_a_avisar.
-- Quem usa: o 75 (a cada minuto); o gatilho, todo UPDATE da ml.estado_geral.
-- Pode rodar de novo: sim (IF NOT EXISTS, CREATE OR REPLACE, DROP TRIGGER IF EXISTS).
-- Apaga dado: não. Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. Desde quando o número está no ar ----------
ALTER TABLE ml.estado_geral ADD COLUMN IF NOT EXISTS numero_no_ar_desde timestamptz;
COMMENT ON COLUMN ml.estado_geral.numero_no_ar_desde IS 'Desde quando o número está no ar sem cair (DEC-472): o gatilho numero_no_ar_desde grava a hora da volta e apaga quando cai. Vazio com o número fora.';
-- O número que já está no ar conta a partir de agora (o lado seguro: espera os 10 minutos inteiros).
UPDATE ml.estado_geral SET numero_no_ar_desde = now() WHERE id AND numero_no_ar AND numero_no_ar_desde IS NULL;

CREATE OR REPLACE FUNCTION ml.numero_no_ar_desde()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NOT NEW.numero_no_ar THEN
    NEW.numero_no_ar_desde := NULL;
  ELSIF NOT OLD.numero_no_ar OR NEW.numero_no_ar_desde IS NULL THEN
    NEW.numero_no_ar_desde := now();
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.numero_no_ar_desde() IS 'Gatilho da ml.estado_geral: grava desde quando o número está no ar sem cair (DEC-472); a queda apaga.';
REVOKE ALL ON FUNCTION ml.numero_no_ar_desde() FROM PUBLIC;
DROP TRIGGER IF EXISTS numero_no_ar_desde ON ml.estado_geral;
CREATE TRIGGER numero_no_ar_desde BEFORE UPDATE ON ml.estado_geral
  FOR EACH ROW EXECUTE FUNCTION ml.numero_no_ar_desde();

-- ---------- 2. A volta sozinha na frente ----------
ALTER TABLE ml.frentes ADD COLUMN IF NOT EXISTS volta_sozinha_em timestamptz;
COMMENT ON COLUMN ml.frentes.volta_sozinha_em IS 'A última vez que a frente voltou sozinha depois do freio pelo número fora (DEC-472); a volta do Jean fica na retomada_em.';
ALTER TABLE ml.frentes ADD COLUMN IF NOT EXISTS dono_na_freada text;
COMMENT ON COLUMN ml.frentes.dono_na_freada IS 'O HMAC do dono do número (ml.estado_geral.dono_hmac) quando a frente foi freada (DEC-472): outro dono na volta, e ela não volta sozinha. Nunca o número.';
ALTER TABLE ml.frentes ADD COLUMN IF NOT EXISTS volta_negada_em timestamptz;
COMMENT ON COLUMN ml.frentes.volta_negada_em IS 'Quando o Jean foi avisado de que a frente freada pelo número fora não volta sozinha (a queda passou de 30 minutos ou o número mudou, DEC-472); um aviso por freio.';

-- O gatilho grava o dono do número na hora do freio (a ml.frear_frente do sql/071 não muda).
CREATE OR REPLACE FUNCTION ml.frente_dono_na_freada()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.estado = 'freada' AND NEW.freada_em IS DISTINCT FROM OLD.freada_em THEN
    NEW.dono_na_freada := (SELECT g.dono_hmac FROM ml.estado_geral g WHERE g.id);
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.frente_dono_na_freada() IS 'Gatilho da ml.frentes: guarda o dono do número na hora do freio (DEC-472).';
REVOKE ALL ON FUNCTION ml.frente_dono_na_freada() FROM PUBLIC;
DROP TRIGGER IF EXISTS frente_dono_na_freada ON ml.frentes;
CREATE TRIGGER frente_dono_na_freada BEFORE UPDATE OF estado, freada_em ON ml.frentes
  FOR EACH ROW EXECUTE FUNCTION ml.frente_dono_na_freada();

-- ---------- 3. As frentes que voltam com o número ----------
-- O 75, a cada minuto. Só com o número no ar há 10 minutos seguidos, conferido pelo 04 (a última conferência pelo
-- menos 10 minutos depois da volta, e de no máximo 15 minutos atrás), e sem o "parar tudo". Só a frente freada pelo
-- numero_fora antes dessa volta, numa queda curta (de até 30 minutos), sem troca do número entre o freio e a volta e com
-- o mesmo dono do número; a que já soma 3 pedidos para sair fica freada, agora pelos pedidos (o 75 avisa pela
-- ml.freios_a_avisar). A queda longa e o número trocado ficam freados, e o Jean é avisado uma vez de que precisa do
-- "retoma". Devolve uma linha por evento: frente_voltou com as que voltaram e frente_nao_voltou por motivo.
DROP FUNCTION IF EXISTS ml.frentes_voltam_com_o_numero();
CREATE OR REPLACE FUNCTION ml.frentes_voltam_com_o_numero()
RETURNS TABLE (frente_id bigint, detalhe text, evento text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE g ml.estado_geral; f record; v_voltaram bigint[] := '{}'; v_longa bigint[] := '{}'; v_troca bigint[] := '{}';
BEGIN
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF NOT FOUND OR NOT g.numero_no_ar OR g.parado OR g.numero_no_ar_desde IS NULL OR g.numero_conferido_em IS NULL
     OR g.numero_conferido_em < g.numero_no_ar_desde + interval '10 minutes'
     OR g.numero_conferido_em < now() - interval '15 minutes' THEN
    RETURN;
  END IF;
  FOR f IN SELECT x.id, x.freada_em, x.dono_na_freada, x.volta_negada_em FROM ml.frentes x
           WHERE x.estado = 'freada' AND x.freio = 'numero_fora' AND x.freada_em < g.numero_no_ar_desde
           ORDER BY x.id FOR UPDATE LOOP
    IF EXISTS (SELECT 1 FROM ml.trocas_de_numero t WHERE t.acabou_em > f.freada_em OR t.estado = 'pedida')
       OR f.dono_na_freada IS DISTINCT FROM g.dono_hmac THEN
      -- O número trocou (ou o dono mudou) entre o freio e a volta: só o Jean retoma.
      IF f.volta_negada_em IS NULL OR f.volta_negada_em < f.freada_em THEN
        UPDATE ml.frentes SET volta_negada_em = now() WHERE id = f.id;
        v_troca := v_troca || f.id;
      END IF;
    ELSIF f.freada_em < g.numero_no_ar_desde - interval '30 minutes' THEN
      -- A queda passou de 30 minutos: só o Jean retoma.
      IF f.volta_negada_em IS NULL OR f.volta_negada_em < f.freada_em THEN
        UPDATE ml.frentes SET volta_negada_em = now() WHERE id = f.id;
        v_longa := v_longa || f.id;
      END IF;
    ELSIF ml.pedidos_para_sair_da_frente(f.id) >= 3 THEN
      -- O dano às pessoas é só do Jean (trava 61): a frente continua parada, pelo freio dos pedidos, e ele é avisado.
      UPDATE ml.frentes SET freio = 'pedidos_para_sair', freada_em = now(), avisada_em = NULL WHERE id = f.id;
    ELSE
      UPDATE ml.frentes SET estado = 'ativa', freio = NULL, volta_sozinha_em = now() WHERE id = f.id;
      v_voltaram := v_voltaram || f.id;
    END IF;
  END LOOP;
  IF cardinality(v_voltaram) > 0 THEN
    -- As missões que o freio pausou voltam pela regra de sempre; a pausada pelo Jean ou pela Supervisora fica.
    PERFORM ml.ajustar_missoes_da_empresa();
    frente_id := v_voltaram[1]; detalhe := 'frentes ' || array_to_string(v_voltaram, ' '); evento := 'frente_voltou';
    RETURN NEXT;
  END IF;
  IF cardinality(v_longa) > 0 THEN
    frente_id := v_longa[1]; detalhe := 'frentes ' || array_to_string(v_longa, ' ') || ' (queda_longa)'; evento := 'frente_nao_voltou';
    RETURN NEXT;
  END IF;
  IF cardinality(v_troca) > 0 THEN
    frente_id := v_troca[1]; detalhe := 'frentes ' || array_to_string(v_troca, ' ') || ' (numero_trocado)'; evento := 'frente_nao_voltou';
    RETURN NEXT;
  END IF;
END
$fn$;
COMMENT ON FUNCTION ml.frentes_voltam_com_o_numero() IS 'Workflow 75: com o número no ar há 10 minutos seguidos, conferido pelo 04, e sem o "parar tudo", as frentes freadas só pelo numero_fora numa queda de até 30 minutos, sem troca do número nem outro dono, voltam sozinhas, com as missões que o freio pausou; a que soma 3 pedidos para sair fica freada pelos pedidos; a queda longa e o número trocado ficam freados, com um aviso ao Jean (DEC-472, trava 61). Uma linha por evento (frente_voltou, frente_nao_voltou).';
REVOKE ALL ON FUNCTION ml.frentes_voltam_com_o_numero() FROM PUBLIC;
