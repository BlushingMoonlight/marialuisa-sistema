-- 022_sim_e_ajuste.sql — O "sim" claro confirma, o ajuste refaz e o "não" recusa a última ordem.
--
-- O que é: o pedido do Jean de 02/12/2026 (DEC-124). Qualquer sim claro ("sim", "manda", "tá vai", "isso", "ok")
--   confirma a última ordem que espera, pela ml.confirmar_ultima_ordem de sempre. "Sim, mas fala bom dia antes" é um
--   ajuste: o 17 lê a ordem que espera (ml.ordem_esperando) sem descartá-la, a IA refaz a mesma ordem com o ajuste, e
--   a nova espera o "pode" no lugar dela; se a IA não conseguir, a de antes continua esperando. "Não", "deixa" e
--   "cancela" recusam (ml.recusar_ultima_ordem).
-- Quem usa: o 17.
-- Pode rodar de novo: sim. CREATE OR REPLACE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- A ordem que espera o "pode" agora (a última, não usada, não descartada e dentro dos 15 minutos), sem mexer nela.
CREATE OR REPLACE FUNCTION ml.ordem_esperando()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN o.id IS NOT NULL AND o.usada_em IS NULL AND NOT o.descartada AND o.expira_em >= now()
              THEN jsonb_build_object('comando', o.comando, 'campos', o.campos) END
  FROM (SELECT NULL::bigint AS x) z
  LEFT JOIN LATERAL (SELECT * FROM ml.ordens_pendentes ORDER BY id DESC LIMIT 1) o ON true;
$fn$;
COMMENT ON FUNCTION ml.ordem_esperando() IS 'Workflow 17: a ordem que espera o "pode" agora, para o ajuste do Jean ("sim, mas..."), sem descartá-la (DEC-124).';

-- O "não" do Jean: descarta a ordem que espera. A que já rodou há menos de 30 minutos, ja_confirmada; sem ordem
-- esperando, nada_esperando.
CREATE OR REPLACE FUNCTION ml.recusar_ultima_ordem()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE o ml.ordens_pendentes;
BEGIN
  SELECT * INTO o FROM ml.ordens_pendentes ORDER BY id DESC LIMIT 1 FOR UPDATE;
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
COMMENT ON FUNCTION ml.recusar_ultima_ordem() IS 'Workflow 17: o "não", "deixa" ou "cancela" do Jean descarta a ordem que espera o "pode"; a que já rodou há pouco diz ja_confirmada (DEC-124).';

REVOKE ALL ON FUNCTION ml.ordem_esperando() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.recusar_ultima_ordem() FROM PUBLIC;
