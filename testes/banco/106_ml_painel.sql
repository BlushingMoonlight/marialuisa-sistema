-- Teste: o usuário próprio do painel de TV (sql/101; DEC-296; travas 70 e 94). Roda como o ml_painel (o testar_banco.sh
-- cria o papel como no passo 1 do "Como ligar" de docs/fluxo/painel.md, sem o CONNECT, que vem do sql/101). Ele entra no
-- banco, chama a porta e, com o geral.painel desligado, toda ação responde "desligado". Dados inventados: nenhum. Ele
-- executa só a porta e os totais; não lê nem grava tabela nenhuma, não usa sequência nem roda outra função.
BEGIN;
DO $t$
DECLARE r jsonb; n integer; acao text;
BEGIN
  ASSERT current_user = 'ml_painel', 'rodou como ' || current_user;

  -- 1. A porta: desligada, toda ação responde "desligado" e nada grava.
  FOREACH acao IN ARRAY ARRAY['codigo', 'entrar', 'renovar', 'ler', 'outra'] LOOP
    r := ml.painel_pedido(acao, repeat('a', 64));
    ASSERT r = '{"ok": false, "motivo": "desligado"}'::jsonb, acao || ': ' || r::text;
  END LOOP;
  ASSERT ml.painel_pedido('codigo', NULL)->>'motivo' = 'desligado', 'o código sem hash';
  -- Os totais (o 083) continuam dele.
  PERFORM ml.totais_do_painel();

  -- 2. Só a porta e os totais: nenhuma outra função do esquema.
  SELECT count(*) INTO n FROM pg_proc p JOIN pg_namespace s ON s.oid = p.pronamespace
  WHERE s.nspname = 'ml' AND has_function_privilege('ml_painel', p.oid, 'EXECUTE')
    AND p.oid NOT IN ('ml.painel_pedido(text, text)'::regprocedure, 'ml.totais_do_painel()'::regprocedure);
  ASSERT n = 0, n || ' outra(s) função(ões) do esquema ml';

  -- 3. Nenhuma tabela, visão nem sequência, de nenhum jeito.
  SELECT count(*) INTO n FROM pg_class c JOIN pg_namespace s ON s.oid = c.relnamespace
  WHERE s.nspname = 'ml' AND CASE WHEN c.relkind IN ('r', 'p', 'v', 'm', 'f') THEN has_table_privilege('ml_painel', c.oid, 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER') ELSE false END;
  ASSERT n = 0, n || ' tabela(s) com acesso';
  SELECT count(*) INTO n FROM pg_class c JOIN pg_namespace s ON s.oid = c.relnamespace
  WHERE s.nspname = 'ml' AND CASE WHEN c.relkind = 'S' THEN has_sequence_privilege('ml_painel', c.oid, 'USAGE, SELECT, UPDATE') ELSE false END;
  ASSERT n = 0, n || ' sequência(s) com acesso';
  ASSERT NOT has_schema_privilege('ml_painel', 'ml', 'CREATE'), 'cria no esquema ml';
  ASSERT NOT has_schema_privilege('ml_painel', 'public', 'CREATE'), 'cria no esquema public';
  ASSERT NOT has_database_privilege('ml_painel', current_database(), 'TEMP'), 'cria tabela temporária';
  SELECT count(*) INTO n FROM pg_proc p JOIN pg_namespace s ON s.oid = p.pronamespace
  WHERE s.nspname NOT IN ('ml', 'pg_catalog', 'information_schema') AND has_function_privilege('ml_painel', p.oid, 'EXECUTE');
  ASSERT n = 0, n || ' função(ões) fora do esquema ml';

  -- 4. Na prática: ler e gravar dão erro de permissão.
  BEGIN
    PERFORM 1 FROM ml.contatos LIMIT 1;
    ASSERT false, 'leu ml.contatos';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.painel';
    ASSERT false, 'ligou o geral.painel';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    INSERT INTO ml.painel_sessoes (hash) VALUES (repeat('a', 64));
    ASSERT false, 'gravou uma sessão';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM ml.painel_numeros();
    ASSERT false, 'leu sem a porta';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM ml.ler_estado();
    ASSERT false, 'leu o estado';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END
$t$;
ROLLBACK;
