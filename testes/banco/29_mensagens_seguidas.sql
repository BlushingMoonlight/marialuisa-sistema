-- Teste: as mensagens seguidas do Jean viram uma ordem só (DEC-122). Três pedaços: os dois primeiros param (chegou um
-- depois deles), o último junta os três na ordem, e ninguém junta de novo. Dados inventados.
BEGIN;
DO $t$
DECLARE a bigint; b bigint; c bigint; r jsonb;
BEGIN
  a := ml.guardar_pedaco('manda pro fornecedor das camisetas');
  b := ml.guardar_pedaco('aquele de Itajaí');
  c := ml.guardar_pedaco('pergunta o prazo');
  ASSERT (ml.juntar_pedacos(a)->>'mais_nova')::boolean, 'o primeiro pedaço não parou';
  ASSERT (ml.juntar_pedacos(b)->>'mais_nova')::boolean, 'o segundo pedaço não parou';
  r := ml.juntar_pedacos(c);
  ASSERT NOT (r->>'mais_nova')::boolean, 'o último pedaço parou';
  ASSERT r->>'texto' = E'manda pro fornecedor das camisetas\naquele de Itajaí\npergunta o prazo', 'os pedaços não vieram juntos e na ordem: ' || COALESCE(r->>'texto', '(nada)');
  ASSERT (r->>'pedacos')::int = 3, 'não juntou os três';
  -- Rodar de novo não junta nada (os pedaços já viraram ordem).
  ASSERT ml.juntar_pedacos(c)->>'texto' IS NULL, 'juntou de novo o que já era ordem';
  -- Um pedaço sozinho, depois, é uma ordem sozinha; um pedaço velho (mais de 10 minutos) não entra.
  a := ml.guardar_pedaco('esquece');
  UPDATE ml.pedacos_do_jean SET recebido_em = now() - interval '11 minutes' WHERE id = a;
  b := ml.guardar_pedaco('pode');
  r := ml.juntar_pedacos(b);
  ASSERT r->>'texto' = 'pode', 'o pedaço velho entrou na ordem: ' || COALESCE(r->>'texto', '(nada)');
  -- O pedaço de mais de um dia sai.
  UPDATE ml.pedacos_do_jean SET recebido_em = now() - interval '2 days' WHERE id = a;
  PERFORM ml.juntar_pedacos(b);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.pedacos_do_jean WHERE id = a), 'o pedaço de mais de um dia ficou';
END
$t$;
ROLLBACK;
