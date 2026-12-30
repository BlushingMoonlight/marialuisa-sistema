-- Teste: a conferência, os limites, o registro e o dicionário da consulta livre (sql/188; DEC-404, DEC-409; travas 121 e
-- 123). Dados inventados. A conferência deixa passar a consulta de leitura sobre as visões do consulta, com as funções da
-- lista, e recusa a que grava, a de mais de um comando, a com comentário, a que cita o ml, o public, o catálogo, uma
-- tabela depois da vírgula de um JOIN ... ON, o TABLE, função fora da lista ou com esquema na frente (set_config, lo_*,
-- pg_*, outro.now()), o JOIN entre parênteses, o WITH fora do começo ou com nome de fora do lugar, o tipo reg... e o
-- texto E'...' ou U&'...'; aceita o JOIN ... USING e o IS DISTINCT FROM; o limite de 30 por hora segura, com a trava
-- pg_advisory_xact_lock; o registro guarda a pergunta, a consulta e o motivo com os números longos mascarados (também
-- com separadores), nunca o resultado;
-- a limpeza de todo dia tira o que passou de 30 dias, sem anotação nova; o esquecer tira as linhas que citam o nome do
-- contato; o dicionário traz as visões e as colunas, sem dado.
BEGIN;
DO $t$
DECLARE
  r jsonb; q text; n integer; d jsonb; v bigint; pr bigint; ke bigint;
  h1 text := encode(sha256('consulta188-1'::bytea), 'hex');
  oito text := '1234' || '5678';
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
    'SELECT avg(custo_reais), min(dia), max(dia) FROM consulta.gasto_ia WHERE modelo = ''it''''s''',
    'SELECT c.id, m.id FROM consulta.contatos c JOIN consulta.mensagens m ON m.contato = c.id, consulta.missoes x WHERE x.id = 1',
    'SELECT t.n FROM (SELECT count(*) AS n FROM consulta.contatos) t, consulta.lotes l',
    'SELECT coalesce(max(c.id), 0), count(*) FROM consulta.contatos c WHERE c.marca IN (''rxsync'', ''avx'') GROUP BY c.marca, c.nome',
    'SELECT count(*) FROM consulta.contatos c JOIN consulta.mensagens m USING (id)',
    'SELECT count(*) FROM consulta.contatos c WHERE c.marca IS DISTINCT FROM ''avx'' AND c.nome IS NOT DISTINCT FROM c.nome',
    'WITH a AS (SELECT id FROM consulta.contatos), b AS (SELECT id FROM a) SELECT count(*) FROM b, consulta.lotes l',
    'WITH RECURSIVE r AS (SELECT 1 AS n UNION ALL SELECT n FROM r WHERE n < 1) SELECT count(*) FROM r'];
  ruins text[] := ARRAY[
    '',
    'DELETE FROM consulta.contatos',
    'SELECT 1; SELECT 2',
    'SELECT count(*) FROM consulta.contatos -- e mais',
    'SELECT count(*) /* x */ FROM consulta.contatos',
    'SELECT count(*) FROM consulta.contatos /* ; */',
    'SELECT count(*) FROM consulta.contatos -- ;',
    'SELECT count(*) FROM ml.contatos',
    'SELECT count(*) FROM public.qualquer',
    'SELECT count(*) FROM contatos',
    'SELECT prosrc FROM pg_proc',
    'SELECT * FROM PG_CATALOG.pg_class',
    'SELECT set_config(''statement_timeout'', ''0'', true)',
    'SELECT SET_CONFIG(''statement_timeout'', ''0'', true)',
    'SELECT lo_from_bytea(0, ''x'')',
    'SELECT pg_sleep(10)',
    'SELECT pg_advisory_lock(1)',
    'SELECT pg_read_file(''x'')',
    'SELECT dblink(''x'', ''y'')',
    'SELECT query_to_xml(''SELECT 1'', true, true, '''')',
    'COPY consulta.contatos TO STDOUT',
    'SELECT round(custo_reais) FROM consulta.gasto_ia',
    'SELECT * FROM consulta.contatos FOR UPDATE',
    'SELECT * INTO nova FROM consulta.contatos',
    'WITH x AS (DELETE FROM consulta.contatos RETURNING id) SELECT * FROM x',
    'WITH x AS (INSERT INTO consulta.contatos (id) VALUES (1) RETURNING id) SELECT * FROM x',
    'WITH x AS (UPDATE consulta.contatos SET nome = ''y'' RETURNING id) SELECT * FROM x',
    'SELECT $$x$$',
    'SELECT count(*) FROM consulta.contatos WHERE nome = ''a; b''',
    'SELECT "nome" FROM consulta.contatos',
    'SELECT * FROM information_schema.tables',
    'SELECT ''ml.contatos''::regclass',
    'SELECT regclass ''ml.contatos''',
    'SELECT regprocedure ''ml.esquecer(bigint)''',
    'SELECT E''abc''',
    'SELECT U&''abc''',
    'SELECT c.id FROM consulta.contatos c, segredos s',
    'SELECT c.id FROM consulta.contatos c JOIN consulta.funil f ON f.pessoa = c.nome, segredos s',
    'SELECT c.id FROM consulta.contatos c LEFT JOIN consulta.funil f ON (f.pessoa = c.nome), outro.tabela s',
    'SELECT c.id FROM consulta.contatos c WHERE c.id IN (TABLE outro.tabela)',
    'WITH x AS (TABLE outro.tabela) SELECT * FROM x',
    'SELECT * FROM (outro.tabela s CROSS JOIN consulta.contatos c)',
    'SELECT * FROM consulta.contatos c JOIN (outro.tabela s JOIN consulta.funil f ON true) ON true',
    'SELECT * FROM ((outro.tabela s NATURAL JOIN consulta.funil f))',
    'SELECT * FROM (segredos s CROSS JOIN consulta.contatos c)',
    'SELECT * FROM segredos, (WITH segredos AS (SELECT 1) SELECT 1) z',
    'WITH segredos AS (SELECT * FROM segredos) SELECT * FROM segredos',
    'WITH b AS (SELECT * FROM a), a AS (SELECT 1) SELECT * FROM b',
    'SELECT outro.now()',
    'SELECT consulta.count(1)',
    'SELECT c.id FROM consulta.contatos c JOIN nao_existe x ON true',
    'SELECT * FROM consulta.nao_existe',
    'SELECT * FROM consulta.contatos c JOIN',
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

  -- 2. O touch point desligado segura (trava 87): nada é anotado.
  ASSERT ml.pode_consultar('projeto', 'inventada')->>'motivo' = 'desligada', 'a consulta rodou com o geral.consulta_livre desligado';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.consultas_livres), 'desligada, anotou';
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome = 'geral.consulta_livre';

  -- 3. O registro: a pergunta e a consulta (os números longos mascarados), nunca o resultado.
  r := ml.pode_consultar('whatsapp', 'quantos contatos do ' || oito || ' inventados?');
  ASSERT (r->>'ok')::boolean AND r->>'id' IS NOT NULL, 'ligada, a consulta não pode rodar: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM pg_locks WHERE locktype = 'advisory' AND pid = pg_backend_pid()), 'a conta do teto não usou a trava';
  v := (r->>'id')::bigint;
  ASSERT (SELECT motivo = 'rodando' AND NOT ok FROM ml.consultas_livres WHERE id = v), 'a linha não ficou anotada como rodando';
  ASSERT ml.anotar_consulta(v, 'SELECT count(*) FROM consulta.contatos WHERE x = ''' || oito || '9''', true, NULL, 12, 3, false) = v, 'não anotou';
  ASSERT (SELECT ok AND linhas = 3 AND ms = 12 AND motivo IS NULL FROM ml.consultas_livres WHERE id = v), 'não completou a linha';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.consultas_livres WHERE pergunta ~ '[0-9]{8}' OR consulta ~ '[0-9]{8}'), 'gravou número longo';
  ASSERT (SELECT pergunta = 'quantos contatos do ######## inventados?' FROM ml.consultas_livres WHERE id = v), 'não mascarou a pergunta';
  ASSERT (SELECT consulta LIKE '%''########''' FROM ml.consultas_livres WHERE id = v), 'não mascarou a consulta';
  ASSERT ml.mascarar_digitos('ate ' || '1234567' || ' fica') = 'ate 1234567 fica', 'mascarou número curto';
  ASSERT ml.mascarar_digitos('tel (48) 9' || '8765-4321 fim') = 'tel (######## fim', 'não mascarou o telefone com separadores: '
    || ml.mascarar_digitos('tel (48) 9' || '8765-4321 fim');
  ASSERT ml.mascarar_digitos('cpf 123.' || '456.789-00 fim') = 'cpf ######## fim', 'não mascarou o CPF com pontos e hífen';
  ASSERT ml.mascarar_digitos('48 9' || '8765 4321') = '########', 'não mascarou o número com espaços';
  ASSERT ml.mascarar_digitos('dia 12-12 às 10') = 'dia 12-12 às 10', 'mascarou o que tem menos de 8 dígitos';
  r := ml.pode_consultar('projeto', 'inventada');
  PERFORM ml.anotar_consulta((r->>'id')::bigint, 'SELECT 1', false, 'erro perto de 48 9' || '8765-4321', 1, 0, false);
  ASSERT (SELECT motivo = 'erro perto de ########' FROM ml.consultas_livres WHERE id = (r->>'id')::bigint), 'não mascarou o motivo';
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'ml' AND table_name = 'consultas_livres'
                     AND column_name IN ('resultado', 'linhas_devolvidas', 'dados')), 'o registro tem lugar para o resultado';
  BEGIN
    PERFORM ml.pode_consultar('rxsync', 'x');
    ASSERT false, 'anotou uma consulta fora do 17 e do 18';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  -- 4. Os 30 dias saem na limpeza de todo dia, sem anotação nova (trava 121).
  INSERT INTO ml.consultas_livres (de, pergunta, consulta, ok, criada_em)
  VALUES ('projeto', 'pergunta antiga inventada', 'SELECT 1', true, now() - interval '31 days');
  n := (SELECT count(*) FROM ml.consultas_livres);
  r := ml.limpar_diario();
  ASSERT (r->>'consultas_livres')::int = 1, 'a limpeza não contou o registro velho: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.consultas_livres WHERE criada_em < now() - interval '30 days'), 'o registro de mais de 30 dias ficou';
  ASSERT (SELECT count(*) FROM ml.consultas_livres) = n - 1, 'a limpeza tirou registro de menos de 30 dias';

  -- 5. O esquecer tira as linhas que citam o nome do contato, na pergunta ou na consulta; as outras ficam.
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'Prospecção inventada do teste 188.', 'teste', 'RXSync', false) RETURNING id INTO pr;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (pr, 'empresa', 'Clínica Inventada 188', '5548977' || '188001', h1, 'pesquisa', 'teste', 'teste', true, 'contatado')
  RETURNING id INTO ke;
  INSERT INTO ml.consultas_livres (de, pergunta, consulta, ok) VALUES
    ('projeto', 'o que a clínica inventada 188 respondeu?', 'SELECT 1', true),
    ('projeto', 'quantas respostas?', 'SELECT count(*) FROM consulta.contatos WHERE nome = ''Clínica Inventada 188''', true),
    ('projeto', 'quantos contatos inventados?', 'SELECT count(*) FROM consulta.contatos', true);
  n := (SELECT count(*) FROM ml.consultas_livres);
  PERFORM ml.esquecer_contato(ke, false, false, NULL);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.consultas_livres WHERE lower(pergunta || COALESCE(consulta, '')) LIKE '%clínica inventada 188%'),
    'o esquecer deixou o registro que cita o nome';
  ASSERT (SELECT count(*) FROM ml.consultas_livres) = n - 2, 'o esquecer tirou registro que não cita o nome';

  -- 6. O limite de 30 por hora (trava 121, DEC-409): a reserva conta na hora.
  DELETE FROM ml.consultas_livres;
  FOR n IN 1..29 LOOP
    INSERT INTO ml.consultas_livres (de, pergunta, consulta, ok) VALUES ('projeto', 'inventada', 'SELECT 1', true);
  END LOOP;
  ASSERT (ml.pode_consultar('projeto', 'a trigésima')->>'ok')::boolean, 'a 30ª não passou';
  ASSERT ml.pode_consultar('projeto', 'a trigésima primeira')->>'motivo' = 'limite de 30 consultas por hora', 'passou de 30 por hora';
  ASSERT (SELECT count(*) FROM ml.consultas_livres) = 30, 'o limite anotou a recusada';

  -- 7. O dicionário: as 10 visões (a consulta.como_chegou do sql/233), com o que cada uma quer dizer e as colunas; nenhum dado.
  d := ml.dicionario_consulta();
  ASSERT jsonb_array_length(d) = 10, 'o dicionário tem ' || jsonb_array_length(d) || ' visões';
  ASSERT (SELECT bool_and(e->>'o_que' IS NOT NULL AND jsonb_array_length(e->'colunas') > 0) FROM jsonb_array_elements(d) e),
    'visão sem o que quer dizer ou sem colunas';
  ASSERT (SELECT count(*) FROM jsonb_array_elements(d) e, jsonb_array_elements(e->'colunas') c
          WHERE e->>'visao' = 'consulta.contatos' AND c->>'nome' IN ('numero', 'numero_hmac', 'texto')) = 0, 'o dicionário cita coluna proibida';

  -- 8. O ml_consulta não ganha nada daqui: nem as funções, nem o registro (trava 120).
  ASSERT NOT has_function_privilege('ml_consulta', 'ml.conferir_consulta(text)', 'EXECUTE'), 'o ml_consulta roda a conferência';
  ASSERT NOT has_function_privilege('ml_consulta', 'ml.pode_consultar(text, text)', 'EXECUTE'), 'o ml_consulta abre consulta';
  ASSERT NOT has_function_privilege('ml_consulta', 'ml.anotar_consulta(bigint, text, boolean, text, integer, integer, boolean)', 'EXECUTE'), 'o ml_consulta anota';
  ASSERT NOT has_table_privilege('ml_consulta', 'ml.consultas_livres', 'SELECT'), 'o ml_consulta lê o registro';
  ASSERT NOT has_table_privilege('ml_leitura', 'ml.consultas_livres', 'SELECT'), 'o ml_leitura lê o registro';
END
$t$;
ROLLBACK;
