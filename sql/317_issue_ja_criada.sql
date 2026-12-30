-- 317_issue_ja_criada.sql — O pedido de melhoria cuja Issue já existe não vira outra Issue (DEC-571; trava 86).
-- Quem usa: o 85, às 7h (ml.melhorias_a_criar).
-- Pode rodar de novo: sim; só muda o pedido que ainda está "a criar".
-- Apaga dado: não. Muda dado de produção: uma linha de ml.melhorias, que passa a ter o número da Issue #331.
-- O que é: em 22/12/2026, às 7h, o 85 criou a #331, e o "Guardar a Issue" falhou (o defeito da DEC-511, consertado às 9h19 do mesmo dia). O
--   pedido ficou "a criar", e o 85 criaria a mesma Issue de novo.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

UPDATE ml.melhorias SET estado = 'criada', issue = 331, issue_em = '2026-12-22 10:00:28+00', comentar = false
WHERE estado = 'a_criar' AND issue IS NULL AND sinal = 'escalada' AND marca = 'rxsync' AND assunto = 'excecao' AND criada_em < '2026-12-22 10:01:00+00';
