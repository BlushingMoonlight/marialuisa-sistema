-- 178_sem_ok_de_pr.sql — Saem as funções do ok do Jean a um PR, que ficaram sem quem as chame desde que a rodada diária
-- de PR saiu (DEC-382; a limpeza é a DEC-394, trava 29).
--
-- O que é: o 85 não lê, não marca e não pergunta ok de PR desde o sql/165, e a "Ler o ok do Jean" do 18 e a ordem
--   ok_do_jean do 17 saíram no mesmo PR deste arquivo. Saem as funções do sql/099, do sql/100 e do sql/104 que só
--   serviam a isso: ml.pedir_ok_do_jean, ml.dar_ok_do_jean, ml.oks_a_marcar, ml.ok_marcado, ml.prs_que_esperam,
--   ml.recusas_a_marcar, ml.recusa_marcada e ml.ler_ok_do_jean (com o EXECUTE do ml_leitura, que sai junto). A
--   ml.recusar_ultima_ordem volta a ser a do sql/043, sem o "não" ao ok de um PR, e a ml.melhorias_do_dia (o resumo do
--   dia, pela ml.resumos_a_mandar do sql/099) fica só com as Issues e os registros técnicos, sem os PRs.
--   Fica, sem quem grave nela: a tabela ml.melhorias_prs (apagar é apagar dado, e isso espera o ok do Jean) e o valor
--   ok_do_jean na lista de comandos de ml.ordens_pendentes (as ordens antigas guardam esse comando; nada cria outra).
-- Quem usa: as que saem, ninguém (o 17 e o 18 já não chamam). A ml.recusar_ultima_ordem: o 17, como sempre. A
--   ml.melhorias_do_dia: a ml.resumos_a_mandar (o 31), com o geral.melhorias ligado.
-- Pode rodar de novo: sim. DROP FUNCTION IF EXISTS e CREATE OR REPLACE.
-- Apaga dado: não (só funções; a tabela e as ordens ficam).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- Sem CASCADE: se algo ainda depender de uma delas, o arquivo falha e nada sai.
DROP FUNCTION IF EXISTS ml.ler_ok_do_jean(text);
DROP FUNCTION IF EXISTS ml.prs_que_esperam(jsonb, timestamptz);
DROP FUNCTION IF EXISTS ml.pedir_ok_do_jean(integer, text, timestamptz);
DROP FUNCTION IF EXISTS ml.dar_ok_do_jean(jsonb);
DROP FUNCTION IF EXISTS ml.oks_a_marcar();
DROP FUNCTION IF EXISTS ml.ok_marcado(integer);
DROP FUNCTION IF EXISTS ml.recusas_a_marcar();
DROP FUNCTION IF EXISTS ml.recusa_marcada(integer);

-- A do sql/043 de novo: o "não", "deixa" ou "cancela" do Jean só descarta a ordem que espera o "pode".
CREATE OR REPLACE FUNCTION ml.recusar_ultima_ordem()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE o ml.ordens_pendentes;
BEGIN
  SELECT * INTO o FROM ml.ordens_pendentes ORDER BY id DESC LIMIT 1 FOR UPDATE;
  -- A última já rodou há pouco: o "não" chegou tarde, e ela diz como parar (pausar a missão ou o "parar tudo").
  IF FOUND AND o.usada_em IS NOT NULL AND o.usada_em > now() - interval '30 minutes' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'ja_confirmada', 'comando', o.comando);
  END IF;
  IF NOT FOUND OR o.usada_em IS NOT NULL OR o.descartada OR o.expira_em < now() THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'nada_esperando');
  END IF;
  UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
  RETURN jsonb_build_object('ok', true, 'comando', o.comando);
END
$fn$;
COMMENT ON FUNCTION ml.recusar_ultima_ordem() IS 'Workflow 17: o "não", "deixa" ou "cancela" do Jean descarta a ordem que espera o "pode"; a que já rodou há pouco diz ja_confirmada (DEC-124, DEC-170, DEC-394).';
REVOKE ALL ON FUNCTION ml.recusar_ultima_ordem() FROM PUBLIC;

-- O resumo do dia sem os PRs (DEC-382): os pedidos que viraram Issue hoje e os registros técnicos, só números.
CREATE OR REPLACE FUNCTION ml.melhorias_do_dia(p_dia date)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH dia AS (
    SELECT (p_dia::timestamp AT TIME ZONE 'America/Sao_Paulo') AS de, ((p_dia + 1)::timestamp AT TIME ZONE 'America/Sao_Paulo') AS ate)
  SELECT jsonb_build_object(
    'pedi', COALESCE((SELECT jsonb_agg(m.issue ORDER BY m.issue) FROM ml.melhorias m, dia d
                      WHERE m.issue_em >= d.de AND m.issue_em < d.ate AND m.sinal <> 'tecnico'), '[]'::jsonb),
    'tecnicos', (SELECT count(*) FROM ml.melhorias m, dia d WHERE m.issue_em >= d.de AND m.issue_em < d.ate AND m.sinal = 'tecnico'));
$fn$;
COMMENT ON FUNCTION ml.melhorias_do_dia(date) IS 'O resumo do dia (DEC-291, DEC-394): os pedidos que viraram Issue hoje e os registros técnicos; só números.';
REVOKE ALL ON FUNCTION ml.melhorias_do_dia(date) FROM PUBLIC;

COMMENT ON TABLE ml.melhorias_prs IS 'Sem uso desde a DEC-382 (a rodada diária de PR saiu) e a DEC-394 (as funções do ok de PR saíram): ninguém lê nem grava; fica até o Jean decidir apagar.';
