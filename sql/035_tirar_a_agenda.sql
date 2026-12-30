-- 035_tirar_a_agenda.sql — A revisão ampla de 02/12/2026, 7: as funções vazias da agenda saem.
--
-- O que é: a DEC-150. A ml.pedir_marcacao, a ml.marcacoes_vencidas e a ml.agenda_regras ficaram vazias no 015 só para
--   a troca da DEC-114 não falhar no minuto entre o SQL e a publicação; nenhum workflow as chama desde então. Não há
--   dado: só as funções saem.
-- Quem usa: ninguém.
-- Pode rodar de novo: sim. DROP FUNCTION IF EXISTS.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

DROP FUNCTION IF EXISTS ml.pedir_marcacao(bigint, text, text, jsonb);
DROP FUNCTION IF EXISTS ml.marcacoes_vencidas();
DROP FUNCTION IF EXISTS ml.agenda_regras();
