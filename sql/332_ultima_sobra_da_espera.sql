-- 332_ultima_sobra_da_espera.sql — A função da espera do lead quente que o 21 deixou de chamar (DEC-587; trava 105).
-- Quem usa: ninguém. O 21 parou de a chamar no PR do sql/330.
-- Pode rodar de novo: sim.
-- Apaga dado: não.
-- O que é: a ml.esperar_o_lead_quente devolvia sempre 0 desde a DEC-346. Só entra depois de o 21 sem ela estar no ar, porque o SQL sobe antes dos
--   workflows.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

DROP FUNCTION IF EXISTS ml.esperar_o_lead_quente(bigint, text);
