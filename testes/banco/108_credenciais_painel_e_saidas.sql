-- Teste: o painel de TV e as saídas da AVX e do RXSync construídos e desligados (sql/103, DEC-298, travas 70, 87, 93 e
-- 94). Os três touch points estão construídos e nenhum ligou; desligados, a porta do painel responde "desligado" e a
-- saída não vale para nenhuma das duas marcas. Ligar é só pelo comando do Jean (aqui, o UPDATE do teste faz as vezes).
BEGIN;
DO $t$
BEGIN
  ASSERT (SELECT count(*) FROM ml.touch_points WHERE nome IN ('geral.painel', 'avx.saida', 'rxsync.saida') AND construido AND NOT ligado) = 3,
    'os três não estão construídos e desligados: ' || (SELECT jsonb_agg(jsonb_build_array(nome, construido, ligado)) FROM ml.touch_points
                                                        WHERE nome IN ('geral.painel', 'avx.saida', 'rxsync.saida'))::text;
  ASSERT ml.painel_pedido('codigo', NULL)->>'motivo' = 'desligado', 'o painel desligado respondeu';
  ASSERT NOT ml.saida_ligada('avx') AND NOT ml.saida_ligada('rxsync'), 'a saída vale desligada';
  -- Ligado pelo comando, vale; a outra marca continua desligada.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'avx.saida';
  ASSERT ml.saida_ligada('avx') AND NOT ml.saida_ligada('rxsync'), 'ligar uma marca ligou a outra';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.painel';
  ASSERT ml.painel_pedido('ler', repeat('a', 64))->>'motivo' = 'nao_confere', 'o painel ligado não conferiu a sessão';
END
$t$;
ROLLBACK;
