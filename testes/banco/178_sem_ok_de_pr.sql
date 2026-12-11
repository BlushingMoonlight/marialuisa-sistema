-- Teste: as funções do ok de PR saíram (sql/178; DEC-394; trava 29). Nenhuma função do esquema ml tem o nome delas nem
-- cita a ml.melhorias_prs ou o comando ok_do_jean; o ml_leitura perdeu o EXECUTE com a função; o "não" do Jean só
-- descarta a ordem que espera, como era antes do sql/100, e o que rodou há pouco diz ja_confirmada; o "pode" depois dos
-- 15 minutos diz que venceu; o resumo do dia leva só as Issues e os registros técnicos. Dados inventados.
BEGIN;
DO $t$
DECLARE o jsonb; r jsonb;
BEGIN
  -- 1. As funções saíram.
  ASSERT NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace s ON s.oid = p.pronamespace
                     WHERE s.nspname = 'ml' AND p.proname IN ('ler_ok_do_jean', 'prs_que_esperam', 'pedir_ok_do_jean', 'dar_ok_do_jean',
                                                             'oks_a_marcar', 'ok_marcado', 'recusas_a_marcar', 'recusa_marcada')),
    'ainda existe uma função do ok de PR';
  -- 2. Nenhuma função que ficou lê a tabela dos PRs nem cria a ordem ok_do_jean.
  ASSERT NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace s ON s.oid = p.pronamespace
                     WHERE s.nspname = 'ml' AND (p.prosrc LIKE '%melhorias_prs%' OR p.prosrc LIKE '%ok_do_jean%')),
    'uma função ainda cita o ok de PR: ' || (SELECT string_agg(p.proname, ', ') FROM pg_proc p JOIN pg_namespace s ON s.oid = p.pronamespace
                                             WHERE s.nspname = 'ml' AND (p.prosrc LIKE '%melhorias_prs%' OR p.prosrc LIKE '%ok_do_jean%'));

  -- 3. O "não" do Jean só descarta a ordem que espera; sem nada esperando, nada_esperando.
  PERFORM ml.criar_ordem_pendente('desligar_parar_tudo', '{}'::jsonb);
  o := ml.recusar_ultima_ordem();
  ASSERT (o->>'ok')::boolean AND o->>'comando' = 'desligar_parar_tudo' AND NOT o ? 'pr', 'o não: ' || o::text;
  ASSERT (SELECT descartada FROM ml.ordens_pendentes ORDER BY id DESC LIMIT 1), 'o não não descartou';
  ASSERT ml.recusar_ultima_ordem()->>'motivo' = 'nada_esperando', 'o não valeu duas vezes';
  -- A ordem que rodou há pouco: o "não" chegou tarde.
  PERFORM ml.criar_ordem_pendente('desligar_parar_tudo', '{}'::jsonb);
  UPDATE ml.ordens_pendentes SET usada_em = now() - interval '5 minutes' WHERE id = (SELECT max(id) FROM ml.ordens_pendentes);
  o := ml.recusar_ultima_ordem();
  ASSERT o->>'motivo' = 'ja_confirmada' AND o->>'comando' = 'desligar_parar_tudo', 'o não tarde: ' || o::text;

  -- 4. O "pode" depois dos 15 minutos: venceu, e nada roda.
  PERFORM ml.criar_ordem_pendente('desligar_parar_tudo', '{}'::jsonb);
  UPDATE ml.ordens_pendentes SET expira_em = now() - interval '1 minute' WHERE id = (SELECT max(id) FROM ml.ordens_pendentes);
  o := ml.confirmar_ultima_ordem();
  ASSERT o->>'motivo' = 'vencida' AND NOT (o->>'ok')::boolean, 'a vencida: ' || o::text;

  -- 5. O resumo do dia: só as Issues e os técnicos, sem os PRs.
  r := ml.melhorias_do_dia((now() AT TIME ZONE 'America/Sao_Paulo')::date);
  ASSERT r ? 'pedi' AND r ? 'tecnicos' AND NOT r ? 'esperam' AND NOT r ? 'liberados' AND NOT r ? 'recusados', 'o resumo: ' || r::text;
END
$t$;
ROLLBACK;
