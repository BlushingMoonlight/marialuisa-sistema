-- 038_falhas_e_comandos.sql — O aviso da falha que continua e da que voltou, e o alerta dos comandos demais.
--
-- O que é: as respostas do Jean às Q-067 e Q-064 (DEC-162 e DEC-163).
--   - DEC-162: a falha aberta que continua se repetindo ganha um aviso novo a cada 6 horas; a que não se repete há 6
--     horas é dada como resolvida, com o aviso "voltou a funcionar". A falha do próprio 30 nunca chama o 30 (DEC-038).
--   - DEC-163: passou de 20 comandos numa hora (ml.comandos), o Jean é avisado, no máximo uma vez por hora.
-- Quem usa: o 01, de hora em hora (ml.vigiar_falhas_e_comandos), que chama o 30 com cada aviso.
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS, CREATE OR REPLACE e o UPDATE das antigas.
-- Apaga dado: não. As falhas abertas paradas há mais de 6 horas são fechadas em silêncio (resolvida_em) na publicação,
--   para a primeira rodada não mandar vários "voltou a funcionar" de uma vez.
-- Os limites têm 5 minutos de folga (55 minutos, 5 h 55 min): o 01 roda de hora em hora, e a rodada que começa uns
--   milissegundos antes da hora cheia não pula o aviso.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.falhas ADD COLUMN IF NOT EXISTS avisada_em timestamptz;
UPDATE ml.falhas SET resolvida_em = now() WHERE resolvida_em IS NULL AND ultima_em <= now() - interval '6 hours';

COMMENT ON COLUMN ml.falhas.avisada_em IS 'O último aviso de que a falha continua (vazio = só o da primeira vez, em primeira_em; DEC-162).';

-- O 01, de hora em hora: os avisos a mandar, um por linha (o evento e o detalhe, sem texto de conversa).
CREATE OR REPLACE FUNCTION ml.vigiar_falhas_e_comandos()
RETURNS TABLE (evento text, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  f       record;
  v_qtos  integer;
BEGIN
  -- A que não se repete há 6 horas voltou a funcionar (DEC-162).
  FOR f IN UPDATE ml.falhas SET resolvida_em = now()
           WHERE resolvida_em IS NULL AND ultima_em <= now() - interval '5 hours 55 minutes'
           RETURNING workflow_nome, tipo LOOP
    IF f.workflow_nome NOT LIKE '30 - %' THEN
      evento := 'falha_voltou'; detalhe := left(f.workflow_nome || ' (' || f.tipo || ')', 200); RETURN NEXT;
    END IF;
  END LOOP;
  -- A que se repetiu depois do último aviso, que foi há 6 horas ou mais, continua (DEC-162).
  FOR f IN UPDATE ml.falhas SET avisada_em = now()
           WHERE resolvida_em IS NULL AND ultima_em > COALESCE(avisada_em, primeira_em)
             AND COALESCE(avisada_em, primeira_em) <= now() - interval '5 hours 55 minutes'
           RETURNING workflow_nome, tipo, vezes LOOP
    IF f.workflow_nome NOT LIKE '30 - %' THEN
      evento := 'falha_continua'; detalhe := left(f.workflow_nome || ' (' || f.tipo || ') ' || f.vezes || ' vezes', 200); RETURN NEXT;
    END IF;
  END LOOP;
  -- Os comandos da última hora: passou de 20, avisa no máximo uma vez por hora (DEC-163).
  SELECT count(*) INTO v_qtos FROM ml.comandos c WHERE c.quando > now() - interval '1 hour';
  IF v_qtos > 20 THEN
    INSERT INTO ml.estado_workflows (workflow, chave, valor, atualizado_em)
    VALUES (1, 'aviso_comandos', v_qtos::text, now())
    ON CONFLICT (workflow, chave) DO UPDATE SET valor = EXCLUDED.valor, atualizado_em = EXCLUDED.atualizado_em
      WHERE ml.estado_workflows.atualizado_em <= now() - interval '55 minutes';
    IF FOUND THEN evento := 'comandos_demais'; detalhe := v_qtos::text; RETURN NEXT; END IF;
  END IF;
END
$fn$;
COMMENT ON FUNCTION ml.vigiar_falhas_e_comandos() IS 'Workflow 01, de hora em hora: a falha que continua (a cada 6 horas), a que voltou a funcionar (DEC-162) e os comandos demais numa hora (DEC-163).';

REVOKE ALL ON FUNCTION ml.vigiar_falhas_e_comandos() FROM PUBLIC;
