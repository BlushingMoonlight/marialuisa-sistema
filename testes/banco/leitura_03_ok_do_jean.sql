-- Teste: o ml_leitura (o 18, a "Ler o ok do Jean") lê o ok do Jean pela ml.ler_ok_do_jean e não lê a tabela nem roda as
-- funções que gravam o ok (DEC-299, travas 9 e 29). Roda como o ml_leitura. Dados inventados.
DO $t$
BEGIN
  ASSERT (ml.ler_ok_do_jean('9999')->>'ok')::boolean, 'o ml_leitura não leu o ok do Jean';
  BEGIN PERFORM 1 FROM ml.melhorias_prs LIMIT 1; ASSERT false, 'o ml_leitura leu ml.melhorias_prs';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM ml.dar_ok_do_jean('{"pr": 1}'); ASSERT false, 'o ml_leitura deu o ok do Jean';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM ml.pedir_ok_do_jean(1, 'x'); ASSERT false, 'o ml_leitura pediu o ok do Jean';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END
$t$;
