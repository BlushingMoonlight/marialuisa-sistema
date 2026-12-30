-- Dados inventados. Teste do sql/254 (DEC-505): a segunda e a terça de Carnaval e o Corpus Christi contam
-- como feriado (pela Páscoa); a quarta de Cinzas e os dias comuns continuam úteis.
BEGIN;
DO $t$
BEGIN
  -- 2026: Páscoa em 5/4; Carnaval em 16 e 17/2; Corpus Christi em 4/6.
  ASSERT ml.feriado_nacional('2026-02-16') AND ml.feriado_nacional('2026-02-17'), 'o Carnaval de 2026';
  ASSERT ml.feriado_nacional('2026-06-04'), 'o Corpus Christi de 2026';
  -- 2027: Páscoa em 28/3; Carnaval em 8 e 9/2; Corpus Christi em 27/5.
  ASSERT ml.feriado_nacional('2027-02-08') AND ml.feriado_nacional('2027-02-09'), 'o Carnaval de 2027';
  ASSERT ml.feriado_nacional('2027-05-27'), 'o Corpus Christi de 2027';
  -- Os de antes continuam.
  ASSERT ml.feriado_nacional('2026-04-03') AND ml.feriado_nacional('2026-12-25'), 'a Sexta-feira da Paixão e o Natal';
  -- A quarta de Cinzas, o sábado de Carnaval, a véspera e o dia seguinte do Corpus Christi e um dia comum não são.
  ASSERT NOT ml.feriado_nacional('2026-02-18') AND NOT ml.feriado_nacional('2026-02-14') AND NOT ml.feriado_nacional('2026-06-03')
     AND NOT ml.feriado_nacional('2026-06-05') AND NOT ml.feriado_nacional('2026-12-22') AND NOT ml.feriado_nacional(NULL),
     'um dia útil virou feriado';
END
$t$;
ROLLBACK;
