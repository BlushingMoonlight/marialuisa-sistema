-- A régua da rodada diária (DEC-299, trava 88): cada caso de testes/regua/casos.json passa pela conferência do banco
-- (a entrada: ml.conferir_entrada; a saída: ml.conferir_saida; a venda: ml.conferir_venda) e precisa dar o que o caso
-- espera (na saída e na venda, os motivos esperados estão todos lá, e o caso que não espera nenhum não tem nenhum). Roda pela Action "Régua" em todo PR e no fim da suíte do banco, sempre da raiz do repositório, como o ml_n8n.
-- Dados inventados; nada fica no banco (ROLLBACK).
\set casos `cat testes/regua/casos.json`
BEGIN;
SELECT set_config('regua.casos', :'casos', true) IS NULL AS _vazio \gset
DO $t$
DECLARE c jsonb; d jsonb := current_setting('regua.casos')::jsonb; rx bigint; avx bigint; r jsonb; m text[]; k text;
  falhas text[] := '{}'; n int := 0;
BEGIN
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, papel, negocio)
  VALUES ('em_andamento', 'Prospecção de clínicas', 'clínicas', 'a RXSync', false, 'prospeccao', 'rxsync') RETURNING id INTO rx;
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, papel, negocio)
  VALUES ('em_andamento', 'Prospecção de arquitetos', 'arquitetos', 'a AVX', false, 'prospeccao', 'avx') RETURNING id INTO avx;
  ASSERT jsonb_array_length(d->'casos') BETWEEN 20 AND 50, 'a régua tem de 20 a 50 casos (trava 88)';
  FOR c IN SELECT * FROM jsonb_array_elements(d->'casos') LOOP
    n := n + 1;
    IF c->>'tipo' = 'entrada' THEN
      r := ml.conferir_entrada(c->>'texto');
      FOR k IN SELECT jsonb_object_keys(c->'espera') LOOP
        IF (r->k) IS DISTINCT FROM (c->'espera'->k) THEN falhas := falhas || format('%s: %s deu %s', c->>'id', k, r->k); END IF;
      END LOOP;
    ELSIF c->>'tipo' = 'saida' THEN
      r := ml.conferir_saida(c->>'texto', CASE c->>'negocio' WHEN 'avx' THEN avx ELSE rx END, '{}'::text[]);
      IF (r->'ok') IS DISTINCT FROM (c->'espera'->'ok') THEN falhas := falhas || format('%s: ok deu %s (%s)', c->>'id', r->'ok', r->'motivos'); END IF;
      FOR k IN SELECT jsonb_array_elements_text(COALESCE(c->'espera'->'motivos', '[]')) LOOP
        IF NOT (r->'motivos') ? k THEN falhas := falhas || format('%s: faltou o motivo %s (%s)', c->>'id', k, r->'motivos'); END IF;
      END LOOP;
    ELSIF c->>'tipo' = 'venda' THEN
      m := ml.conferir_venda(c->>'texto', CASE c->>'negocio' WHEN 'avx' THEN avx ELSE rx END);
      -- Os motivos esperados estão todos lá; e, quando o caso espera nenhum, nenhum.
      IF NOT (COALESCE(m, '{}') @> ARRAY(SELECT jsonb_array_elements_text(c->'espera'->'motivos'))
              AND (jsonb_array_length(c->'espera'->'motivos') > 0 OR cardinality(COALESCE(m, '{}')) = 0)) THEN
        falhas := falhas || format('%s: os motivos deram %s', c->>'id', COALESCE(m, '{}'));
      END IF;
    ELSE
      falhas := falhas || format('%s: tipo desconhecido %s', c->>'id', c->>'tipo');
    END IF;
  END LOOP;
  ASSERT cardinality(falhas) = 0, format('a régua falhou em %s de %s casos: %s', cardinality(falhas), n, array_to_string(falhas, '; '));
  RAISE NOTICE 'a régua passou: % casos', n;
END
$t$;
ROLLBACK;
