-- 254_carnaval_e_corpus_christi.sql — Carnaval e Corpus Christi fora da cota e do lote da empresa (DEC-505; trava 126).
-- Quem usa: as mesmas do sql/252, pela ml.feriado_nacional: o 22 (a ml.horario_de_abordagem), o 78 (a
--   ml.frente_abre_lote e a ml.abordagens_livres_hoje) e o resto que pergunta se o dia é útil para a empresa.
-- Pode rodar de novo: sim (CREATE OR REPLACE). Apaga dado: não. Muda dado: não.
-- O que é: a resposta do Jean à Q-193 (21/12/2026): a segunda e a terça de Carnaval (48 e 47 dias antes da Páscoa) e
--   o Corpus Christi (60 dias depois da Páscoa) contam como feriado na empresa de agentes, como a Sexta-feira da
--   Paixão. São ponto facultativo, não feriado nacional da lei, mas muitas clínicas e escritórios fecham neles, e a
--   empresa não aborda quem está fechado. O nome da função fica (todos os que a chamam continuam iguais); o CRM
--   (DEC-193) continua contando o dia útil como antes.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- O dia é feriado para a empresa? Os fixos da lei, a Sexta-feira da Paixão, a segunda e a terça de Carnaval e o Corpus
-- Christi, os três pela Páscoa (ml.domingo_de_pascoa, do sql/252).
CREATE OR REPLACE FUNCTION ml.feriado_nacional(p_dia date)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p_dia IS NOT NULL AND (
    to_char(p_dia, 'MM-DD') IN ('01-01', '04-21', '05-01', '09-07', '10-12', '11-02', '11-15', '11-20', '12-25')
    OR (p_dia - ml.domingo_de_pascoa(extract(year FROM p_dia)::int)) IN (-48, -47, -2, 60));
$fn$;
COMMENT ON FUNCTION ml.feriado_nacional(date) IS 'Feriado para a empresa (DEC-501, DEC-505): 1º/1, 21/4, 1º/5, 7/9, 12/10, 2/11, 15/11, 20/11, 25/12, a Sexta-feira da Paixão, a segunda e a terça de Carnaval e o Corpus Christi (os quatro pela Páscoa). Não é dia útil para a cota nem para o lote da empresa.';
REVOKE ALL ON FUNCTION ml.feriado_nacional(date) FROM PUBLIC;
