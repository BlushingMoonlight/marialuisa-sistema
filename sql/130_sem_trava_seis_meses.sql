-- 130_sem_trava_seis_meses.sql — A trava dos 6 meses sai (DEC-342; substitui a DEC-181; a trava 51 fica só com a mesma
-- empresa no mesmo lote, DEC-188). Decisão do Jean de 10/12/2026: a prospecção nova, a indicação e a pesquisa não
-- deixam mais de fora quem já conversou com a Maria no mesmo negócio nos últimos 6 meses. Continuam de fora
-- quem está bloqueado, quem está na lista "não responder", quem disse não há pouco (sem_interesse_recente), quem pediu
-- para sair e quem já está numa missão ativa.
-- Quem usa: a ml.no_crm_recente é lida pelo criar missão (sql/051, sql/052, sql/086), pela indicação (sql/056) e pela
--   pesquisadora (sql/069); com ela sempre falsa, nenhum deles recusa mais pelo motivo no_crm_recente.
-- O que é: a ml.no_crm_recente(numero_hmac, negocio) passa a devolver sempre falso. A função fica (com o mesmo nome e
--   os mesmos argumentos) para nenhum chamador quebrar.
-- Apaga dado: não.
-- Pode rodar de novo: sim. CREATE OR REPLACE e REVOKE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.no_crm_recente(p_hmac text, p_negocio text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT false
$fn$;
COMMENT ON FUNCTION ml.no_crm_recente(text, text) IS 'Desde a DEC-342 (sql/130), sempre falso: a trava dos 6 meses saiu, e ninguém fica de fora de uma prospecção nova por já ter conversado com a Maria no negócio. Fica para os chamadores não quebrarem.';
REVOKE ALL ON FUNCTION ml.no_crm_recente(text, text) FROM PUBLIC;
