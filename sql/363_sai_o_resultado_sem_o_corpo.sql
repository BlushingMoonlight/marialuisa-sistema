-- 363_sai_o_resultado_sem_o_corpo.sql. O que é: saem as duas funções que decidiam só pelo código HTTP (DEC-629, travas 93 e 113, travado).
-- Roda: depois dos workflows (o passo 7 da publicação, DEC-615): o 94 e o 96 já subiram com as de 3 argumentos, do sql/362.
-- Quem usa: ninguém. Apaga dado: não. Pode rodar de novo: sim.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

DROP FUNCTION IF EXISTS ml.saida_resultado(bigint, integer);
DROP FUNCTION IF EXISTS ml.lead_resultado(bigint, integer);
