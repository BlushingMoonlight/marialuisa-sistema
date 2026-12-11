-- Teste: a tabela dos PRs que esperavam o ok do Jean saiu (sql/179; DEC-395). Nenhuma tabela, visão nem função do
-- esquema ml tem o nome dela nem a cita, e o resumo do dia segue sem ela. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb;
BEGIN
  ASSERT to_regclass('ml.melhorias_prs') IS NULL, 'a ml.melhorias_prs ainda existe';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_views WHERE schemaname = 'ml' AND definition LIKE '%melhorias_prs%'),
    'uma visão ainda cita a ml.melhorias_prs';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace s ON s.oid = p.pronamespace
                     WHERE s.nspname = 'ml' AND p.prosrc LIKE '%melhorias_prs%'),
    'uma função ainda cita a ml.melhorias_prs';
  r := ml.melhorias_do_dia((now() AT TIME ZONE 'America/Sao_Paulo')::date);
  ASSERT r ? 'pedi' AND r ? 'tecnicos', 'o resumo: ' || r::text;
END
$t$;
ROLLBACK;
