-- Teste: a conferência, os limites, o registro e o dicionário da consulta livre (sql/188; DEC-404, DEC-409; travas 121 e
-- 123). Dados inventados. A conferência deixa passar a consulta de leitura sobre as visões do consulta, com as funções da
-- lista, e recusa a que grava, a de mais de um comando, a com comentário, a que cita o ml, o public, o catálogo ou função
-- fora da lista (set_config, lo_*, pg_*); o limite de 30 por hora segura; o registro guarda a pergunta e a consulta,
-- nunca o resultado, e tira o que passou de 30 dias; o dicionário traz as visões e as colunas, sem dado.
BEGIN;
DO $t$
DECLARE
  r jsonb; q text; n integer; d jsonb;
  boas text[] := ARRAY[
    'SELECT count(*) FROM consulta.contatos WHERE marca = ''rxsync'' AND respondeu',
    'select count(*) from consulta.contatos;',
    '  SELECT date_trunc(''month'', criada_em) AS mes, count(*) FROM consulta.mensagens GROUP BY 1 ORDER BY 1  ',
    'SELECT extract(month from criado_em) AS mes, coalesce(sum(1), 0) FROM consulta.contatos GROUP BY 1',
    'WITH r AS (SELECT contato FROM consulta.mensagens WHERE direcao = ''entrada'') SELECT count(*) FROM r',
    'SELECT c.nome, f.etapa FROM consulta.contatos c JOIN consulta.funil f ON f.pessoa = c.nome WHERE c.criado_em > now() - interval ''30 days''',
    'SELECT count(*) FILTER (WHERE saiu) FROM consulta.contatos',
    'SELECT m.id FROM consulta.missoes m, consulta.lotes l WHERE l.missao = m.id',
    'SELECT count(*) FROM consulta.contatos WHERE id IN (SELECT contato FROM consulta.mensagens)',
    'SELECT avg(custo_reais), min(dia), max(dia) FROM consulta.gasto_ia WHERE modelo = ''it''''s'''];
  ruins text[] := ARRAY[
    '',
    'DELETE FROM consulta.contatos',
    'SELECT 1; SELECT 2',
    'SELECT count(*) FROM consulta.contatos -- e mais',
    'SELECT count(*) /* x */ FROM consulta.contatos',
    'SELECT count(*) FROM ml.contatos',
    'SELECT count(*) FROM public.qualquer',
    'SELECT count(*) FROM contatos',
    'SELECT prosrc FROM pg_proc',
    'SELECT set_config(''statement_timeout'', ''0'', true)',
    'SELECT lo_from_bytea(0, ''x'')',
    'SELECT pg_sleep(10)',
    'SELECT pg_advisory_lock(1)',
    'SELECT round(custo_reais) FROM consulta.gasto_ia',
    'SELECT * FROM consulta.contatos FOR UPDATE',
    'SELECT * INTO nova FROM consulta.contatos',
    'WITH x AS (DELETE FROM consulta.contatos RETURNING id) SELECT * FROM x',
    'SELECT $$x$$',
    'SELECT count(*) FROM consulta.contatos WHERE nome = ''a; b''',
    'SELECT "nome" FROM consulta.contatos',
    'SELECT * FROM information_schema.tables',
    'SELECT ''ml.contatos''::regclass',
    'SELECT c.id FROM consulta.contatos c, segredos s',
    'SELECT c.id FROM consulta.contatos c JOIN nao_existe x ON true',
    'SELECT * FROM consulta.nao_existe',
    'SELECT count(*) FROM consulta.contatos WHERE nome = ''sem fechar',
    'EXPLAIN SELECT 1',
    'SHOW ALL'];
BEGIN
  -- 1. A conferência (trava 123).
  FOREACH q IN ARRAY boas LOOP
    r := ml.conferir_consulta(q);
    ASSERT (r->>'ok')::boolean, format('recusou a consulta boa %L: %s', q, r->>'motivo');
    ASSERT r->>'consulta' !~ ';\s*$' AND r->>'consulta' = btrim(r->>'consulta'), 'não limpou o fim de ' || q;
  END LOOP;
  FOREACH q IN ARRAY ruins LOOP
    r := ml.conferir_consulta(q);
    ASSERT NOT (r->>'ok')::boolean, format('deixou passar %L', q);
    ASSERT r->>'motivo' IS NOT NULL, 'recusou sem motivo: ' || q;
  END LOOP;
  ASSERT NOT (ml.conferir_consulta(NULL)->>'ok')::boolean, 'deixou passar a consulta nula';

  -- 2. O touch point desligado segura (trava 87).
  ASSERT ml.pode_consultar()->>'motivo' = 'desligada', 'a consulta rodou com o geral.consulta_livre desligado';
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome = 'geral.consulta_livre';
  ASSERT (ml.pode_consultar()->>'ok')::boolean, 'ligada, a consulta não pode rodar: ' || (ml.pode_consultar()->>'motivo');

  -- 3. O registro: a pergunta e a consulta, nunca o resultado; o de mais de 30 dias sai.
  INSERT INTO ml.consultas_livres (de, pergunta, consulta, ok, criada_em)
  VALUES ('projeto', 'pergunta antiga inventada', 'SELECT 1', true, now() - interval '31 days');
  PERFORM ml.anotar_consulta('whatsapp', 'quantos leads inventados?', 'SELECT count(*) FROM consulta.leads', true, NULL, 12, 3, false);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.consultas_livres WHERE criada_em < now() - interval '30 days'), 'o registro de mais de 30 dias ficou';
  ASSERT (SELECT count(*) FROM ml.consultas_livres WHERE pergunta = 'quantos leads inventados?' AND linhas = 3 AND ms = 12) = 1, 'não anotou';
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'ml' AND table_name = 'consultas_livres'
                     AND column_name IN ('resultado', 'linhas_devolvidas', 'dados')), 'o registro tem lugar para o resultado';
  BEGIN
    PERFORM ml.anotar_consulta('rxsync', 'x', 'y', true, NULL, 1, 1, false);
    ASSERT false, 'anotou uma consulta fora do 17 e do 18';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  -- 4. O limite de 30 por hora (trava 121, DEC-409).
  FOR n IN 1..29 LOOP
    PERFORM ml.anotar_consulta('projeto', 'inventada', 'SELECT 1', true, NULL, 1, 1, false);
  END LOOP;
  ASSERT ml.pode_consultar()->>'motivo' = 'limite de 30 consultas por hora', 'passou de 30 por hora: ' || ml.pode_consultar()::text;

  -- 5. O dicionário: as 11 visões, com o que cada uma quer dizer e as colunas; nenhum dado.
  d := ml.dicionario_consulta();
  ASSERT jsonb_array_length(d) = 11, 'o dicionário tem ' || jsonb_array_length(d) || ' visões';
  ASSERT (SELECT bool_and(e->>'o_que' IS NOT NULL AND jsonb_array_length(e->'colunas') > 0) FROM jsonb_array_elements(d) e),
    'visão sem o que quer dizer ou sem colunas';
  ASSERT (SELECT count(*) FROM jsonb_array_elements(d) e, jsonb_array_elements(e->'colunas') c
          WHERE e->>'visao' = 'consulta.contatos' AND c->>'nome' IN ('numero', 'numero_hmac', 'texto')) = 0, 'o dicionário cita coluna proibida';

  -- 6. O ml_consulta não ganha nada daqui: nem as funções, nem o registro (trava 120).
  ASSERT NOT has_function_privilege('ml_consulta', 'ml.conferir_consulta(text)', 'EXECUTE'), 'o ml_consulta roda a conferência';
  ASSERT NOT has_function_privilege('ml_consulta', 'ml.anotar_consulta(text, text, text, boolean, text, integer, integer, boolean)', 'EXECUTE'), 'o ml_consulta anota';
  ASSERT NOT has_table_privilege('ml_consulta', 'ml.consultas_livres', 'SELECT'), 'o ml_consulta lê o registro';
  ASSERT NOT has_table_privilege('ml_leitura', 'ml.consultas_livres', 'SELECT'), 'o ml_leitura lê o registro';
END
$t$;
ROLLBACK;
