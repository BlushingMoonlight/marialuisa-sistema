-- Teste: a saída do RXSync construída e desligada (sql/103, DEC-298, travas 87 e 93). Desligada, não vale. Ligar é só pelo comando do Jean (aqui, o
-- INSERT do teste faz as vezes). A da AVX saiu (DEC-331, DEC-637): o teste a inventa para conferir que uma marca não liga a outra.
BEGIN;
DO $t$
BEGIN
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'rxsync.saida'), 'a saída do RXSync não está construída e desligada';
  ASSERT NOT ml.saida_ligada('avx') AND NOT ml.saida_ligada('rxsync'), 'a saída vale desligada';
  INSERT INTO ml.touch_points (nome, marca, o_que, ordem, ligado, construido) VALUES ('avx.saida', 'avx', 'uma saída inventada, para o teste ter duas marcas', 999, true, true)
  ON CONFLICT (nome) DO UPDATE SET ligado = true, construido = true;
  ASSERT ml.saida_ligada('avx') AND NOT ml.saida_ligada('rxsync'), 'ligar uma marca ligou a outra';
END
$t$;
ROLLBACK;
