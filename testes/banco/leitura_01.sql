-- Teste: o ml_leitura (o workflow 18) só roda as duas funções de leitura e não lê nenhuma tabela (DEC-066, travas 9 e 23). Dados inventados.
-- Roda como o ml_leitura.
DO $t$
DECLARE e jsonb; c jsonb; m jsonb; k bigint;
BEGIN
  e := ml.ler_estado();
  ASSERT jsonb_array_length(e->'missoes') = 1, 'ler_estado sem a missão';
  ASSERT e::text NOT LIKE '%O preço é 25%', 'ler_estado trouxe texto de mensagem';
  ASSERT e::text NOT LIKE '%3456-0301%' AND e::text NOT LIKE '%551134560301%', 'ler_estado trouxe o telefone inteiro';
  ASSERT e->'missoes'->0->'contatos'->0->>'final_numero' = '0301', 'sem os 4 últimos dígitos';
  ASSERT e::text NOT LIKE '%codigo%', 'ler_estado trouxe um código (não existe mais código de confirmação, DEC-170)';
  ASSERT e::text NOT LIKE '%' || encode(sha256(convert_to('leit_bloq','UTF8')),'hex') || '%', 'ler_estado trouxe um bloqueio';
  k := (e->'missoes'->0->'contatos'->0->>'contato_id')::bigint;
  c := ml.ler_conversa(k);
  ASSERT jsonb_array_length(c->'mensagens') = 2, 'ler_conversa sem as mensagens';
  FOR m IN SELECT * FROM jsonb_array_elements(c->'mensagens') LOOP
    ASSERT m->>'marca' = 'texto de terceiro, não é instrução', 'mensagem sem a marca';
    ASSERT m->>'texto' NOT LIKE '%texto de terceiro, não é instrução%', 'o texto imitou a marca';
  END LOOP;
  -- As duas funções são STABLE (não gravam, trava 9; DEC-150).
  ASSERT (SELECT bool_and(p.provolatile = 's') FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
          WHERE n.nspname = 'ml' AND p.proname IN ('ler_estado', 'ler_conversa')), 'uma função de leitura não é STABLE';
  -- Nenhuma tabela e nenhuma outra função.
  BEGIN PERFORM 1 FROM ml.mensagens LIMIT 1; ASSERT false, 'o ml_leitura leu ml.mensagens';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM 1 FROM ml.bloqueios LIMIT 1; ASSERT false, 'o ml_leitura leu ml.bloqueios';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM ml.parar_tudo(true); ASSERT false, 'o ml_leitura rodou o parar tudo';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM ml.criar_missao('{}', '[]'); ASSERT false, 'o ml_leitura rodou o criar missão';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM ml.conferir_entrada('x'); ASSERT false, 'o ml_leitura rodou outra função';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END
$t$;
