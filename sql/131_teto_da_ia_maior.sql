-- 131_teto_da_ia_maior.sql — O teto da IA sobe: R$ 40 por dia e R$ 600 por mês (DEC-343; muda a DEC-206 e a DEC-238;
-- trava 62). Decisão do Jean de 10/12/2026, às 18h17, quando o teto do dia (R$ 15) cortou a IA no meio de conversas com
-- clientes, depois da troca da conversa para o Opus 5.5 (DEC-341): ele quer que a Maria responda o que é para responder.
-- Travado (trava 67): cita o teto de verba; muda só por PR, com "Travado" no título.
-- Quem usa: o 06 (ml.verba_livre) e o 05 (ml.verba_livre_agora) leem o teto a cada chamada; com ele maior, a IA volta na
--   próxima chamada, e o 05 manda de novo, na próxima hora, o que ficou esperando.
-- O que é: o teto do mês 600 e o do dia 40, na ml.verba.
-- Apaga dado: não.
-- Pode rodar de novo: sim. Grava os mesmos valores.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

UPDATE ml.verba SET teto_mes_reais = 600, teto_dia_reais = 40, mudou_em = now() WHERE id;
COMMENT ON COLUMN ml.verba.teto_dia_reais IS 'O teto do dia, em reais: R$ 40 desde a DEC-343 (era R$ 15, DEC-238); muda por PR travado.';
COMMENT ON COLUMN ml.verba.teto_mes_reais IS 'O teto do mês do calendário (horário de Brasília), em reais: R$ 600 desde a DEC-343 (era R$ 150, DEC-206).';
