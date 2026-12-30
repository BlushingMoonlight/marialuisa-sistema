-- Teste: as saídas da AVX e do RXSync construídas e desligadas (sql/103, DEC-298, travas 87 e 93). Desligada, a saída não vale para nenhuma das
-- duas marcas. Ligar é só pelo comando do Jean (aqui, o UPDATE do teste faz as vezes). A saída da AVX saiu com o n8n da AVX (sql/124, DEC-331):
-- fica desligada e fora do ar; o teste a reconstrói para conferir que uma marca não liga a outra.
BEGIN;
DO $t$
BEGIN
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'rxsync.saida'), 'a saída do RXSync não está construída e desligada';
  ASSERT (SELECT NOT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'avx.saida'), 'a saída da AVX ficou no ar';
  ASSERT NOT ml.saida_ligada('avx') AND NOT ml.saida_ligada('rxsync'), 'a saída vale desligada';
  -- Ligado pelo comando, vale; a outra marca continua desligada.
  UPDATE ml.touch_points SET construido = true, ligado = true WHERE nome = 'avx.saida';
  ASSERT ml.saida_ligada('avx') AND NOT ml.saida_ligada('rxsync'), 'ligar uma marca ligou a outra';
END
$t$;
ROLLBACK;
