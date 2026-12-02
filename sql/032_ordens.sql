-- 032_ordens.sql — A revisão ampla de 02/12/2026, 4: as ordens do Jean.
--
-- O que é: a DEC-147. O "não" do WhatsApp recusa a ordem que espera ali, e não a de esquecer pedida pelo Projeto (que
--   fica à parte, DEC-142). O resto das correções das ordens está no 17.
-- Quem usa: o 17 (ml.recusar_ultima_ordem).
-- Pode rodar de novo: sim. CREATE OR REPLACE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- A ml.recusar_ultima_ordem do 022, sem a ordem do Projeto.
CREATE OR REPLACE FUNCTION ml.recusar_ultima_ordem()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE o ml.ordens_pendentes;
BEGIN
  -- A ordem de esquecer pedida pelo Projeto fica de fora (DEC-142): o "não" do WhatsApp recusa a que espera ali.
  SELECT * INTO o FROM ml.ordens_pendentes WHERE COALESCE(campos->>'origem', '') <> 'projeto' ORDER BY id DESC LIMIT 1 FOR UPDATE;
  -- A última já rodou há pouco: o "não" chegou tarde, e ela diz como parar (pausar a missão ou o "parar tudo").
  IF FOUND AND o.usada_em IS NOT NULL AND o.usada_em > now() - interval '30 minutes' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'ja_confirmada', 'comando', o.comando);
  END IF;
  IF NOT FOUND OR o.usada_em IS NOT NULL OR o.descartada OR o.expira_em < now() THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'nada_esperando');
  END IF;
  UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
  RETURN jsonb_build_object('ok', true, 'comando', o.comando);
END
$fn$;
COMMENT ON FUNCTION ml.recusar_ultima_ordem() IS 'Workflow 17: o "não", "deixa" ou "cancela" do Jean descarta a ordem que espera o "pode"; a que já rodou há pouco diz ja_confirmada (DEC-124); a de esquecer pedida pelo Projeto fica de fora (DEC-147).';

REVOKE ALL ON FUNCTION ml.recusar_ultima_ordem() FROM PUBLIC;
