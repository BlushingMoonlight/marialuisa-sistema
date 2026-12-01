-- Teste: a forma única do número (trava 1). Números inventados. Dados inventados.
BEGIN;
DO $t$
BEGIN
  ASSERT ml.normalizar_numero('(11) 98765-4321') = '5511987654321', 'celular com o 9';
  ASSERT ml.normalizar_numero('11 8765-4321') = '5511987654321', 'celular sem o 9 ganha o 9';
  ASSERT ml.normalizar_numero('+55 11 98765-4321') = '5511987654321', 'com o +55';
  ASSERT ml.normalizar_numero('551187654321') = '5511987654321', 'com o 55 e sem o 9';
  ASSERT ml.normalizar_numero('(11) 3456-7890') = '551134567890', 'o fixo fica como está';
  ASSERT ml.normalizar_numero('0 11 3456-7890') = '551134567890', 'zero na frente';
  ASSERT ml.normalizar_numero('123') IS NULL, 'número curto';
  ASSERT ml.normalizar_numero('+1 415 555 0100') = '14155550100', 'número de fora fica como veio';
END
$t$;
ROLLBACK;
