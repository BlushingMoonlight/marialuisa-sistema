-- Teste: a leitura do ok do Jean para a rodada diária (DEC-299, travas 29 e 88). Vale só com o "pode" gravado depois
-- da pergunta, sem o "não" e na lista; o PR fora da lista não vale; o número inválido não lê nada. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb;
BEGIN
  INSERT INTO ml.melhorias_prs (pr, titulo, perguntado_em) VALUES (9001, 'Um PR de exemplo', now() - interval '1 hour');
  INSERT INTO ml.melhorias_prs (pr, titulo, perguntado_em, ok_em) VALUES (9002, 'Outro PR de exemplo', now() - interval '1 hour', now() - interval '50 minutes');
  INSERT INTO ml.melhorias_prs (pr, titulo, perguntado_em, ok_em, recusado_em) VALUES (9003, 'Mais um', now() - interval '1 hour', now() - interval '50 minutes', now() - interval '40 minutes');
  INSERT INTO ml.melhorias_prs (pr, titulo, perguntado_em, ok_em) VALUES (9004, 'Ok antes da pergunta', now(), now() - interval '1 day');
  INSERT INTO ml.melhorias_prs (pr, titulo, perguntado_em, ok_em, saiu_em) VALUES (9005, 'Saiu da lista', now() - interval '1 hour', now() - interval '50 minutes', now());
  ASSERT NOT (ml.ler_ok_do_jean('9005')->>'vale')::boolean, 'o pode do PR que saiu da lista valeu';
  r := ml.ler_ok_do_jean('9001');
  ASSERT (r->>'ok')::boolean AND (r->>'na_lista')::boolean AND NOT (r->>'vale')::boolean, 'sem o pode valeu: ' || r::text;
  r := ml.ler_ok_do_jean('9002');
  ASSERT (r->>'vale')::boolean AND r->>'titulo' = 'Outro PR de exemplo', 'o pode não valeu: ' || r::text;
  ASSERT NOT (ml.ler_ok_do_jean('9003')->>'vale')::boolean, 'o pode com o não valeu';
  ASSERT NOT (ml.ler_ok_do_jean('9004')->>'vale')::boolean, 'o pode de antes da pergunta valeu';
  r := ml.ler_ok_do_jean(' 9999 ');
  ASSERT (r->>'ok')::boolean AND NOT (r->>'na_lista')::boolean AND NOT (r->>'vale')::boolean, 'o PR fora da lista: ' || r::text;
  ASSERT ml.ler_ok_do_jean('1; DROP') ->> 'motivo' = 'pr_invalido', 'o número inválido leu';
  ASSERT ml.ler_ok_do_jean(NULL) ->> 'motivo' = 'pr_invalido', 'o vazio leu';
END
$t$;
ROLLBACK;
