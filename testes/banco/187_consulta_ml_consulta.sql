-- Teste: o usuário ml_consulta da consulta livre (sql/187; DEC-409; trava 120). Roda como o ml_consulta (o testar_banco.sh
-- cria o papel como no "Como ligar" de docs/fluxo/conversa.md, sem o CONNECT, que vem do sql/187). Dados inventados:
-- nenhum. Ele lê as visões do consulta; não grava, não lê tabela do ml, não cria nada e passa do tempo em 5 segundos.
DO $t$
DECLARE n bigint;
BEGIN
  ASSERT current_user = 'ml_consulta', 'rodou como ' || current_user;
  ASSERT current_setting('transaction_read_only') = 'on', 'a transação não é só de leitura';
  ASSERT current_setting('statement_timeout') = '5s', 'o tempo: ' || current_setting('statement_timeout');
  ASSERT current_setting('lock_timeout') = '1s', 'a espera: ' || current_setting('lock_timeout');
  ASSERT (SELECT rolconnlimit FROM pg_roles WHERE rolname = current_user) = 1, 'mais de 1 conexão';

  -- 1. Lê as visões.
  SELECT count(*) INTO n FROM consulta.contatos;
  SELECT count(*) INTO n FROM consulta.mensagens WHERE direcao = 'entrada';
  SELECT count(*) INTO n FROM consulta.touch_points WHERE nome = 'geral.consulta_livre';
  ASSERT n = 1, 'não viu o geral.consulta_livre';

  -- 2. Não lê tabela do ml.
  BEGIN
    PERFORM 1 FROM ml.contatos LIMIT 1;
    ASSERT false, 'leu ml.contatos';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM ml.ler_estado();
    ASSERT false, 'rodou uma função do ml';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  -- 3. Não grava: nem pela visão, nem desligando a transação só de leitura (a permissão segura).
  BEGIN
    UPDATE consulta.touch_points SET ligado = true WHERE nome = 'geral.consulta_livre';
    ASSERT false, 'gravou pela visão';
  EXCEPTION WHEN insufficient_privilege OR read_only_sql_transaction THEN NULL;
  END;
  BEGIN
    SET LOCAL transaction_read_only = off;
    UPDATE consulta.touch_points SET ligado = true WHERE nome = 'geral.consulta_livre';
    ASSERT false, 'gravou sem a transação só de leitura';
  EXCEPTION WHEN insufficient_privilege OR read_only_sql_transaction OR active_sql_transaction THEN NULL;
  END;
  BEGIN
    SET LOCAL transaction_read_only = off;
    CREATE TEMP TABLE t187 (x int);
    ASSERT false, 'criou tabela temporária';
  EXCEPTION WHEN insufficient_privilege OR read_only_sql_transaction OR active_sql_transaction THEN NULL;
  END;
  BEGIN
    SET LOCAL transaction_read_only = off;
    CREATE VIEW consulta.t187 AS SELECT 1 AS x;
    ASSERT false, 'criou visão no consulta';
  EXCEPTION WHEN insufficient_privilege OR read_only_sql_transaction OR active_sql_transaction THEN NULL;
  END;
END
$t$;

-- 4. Passa do tempo: a consulta de mais de 5 segundos é cancelada pelo próprio usuário.
\set ON_ERROR_STOP 0
SELECT pg_sleep(6);
\set ON_ERROR_STOP 1
SELECT :'LAST_ERROR_SQLSTATE' = '57014' AS passou_do_tempo \gset
\if :passou_do_tempo
\else
  \echo 'a consulta de 6 segundos não foi cancelada'
  SELECT 1 / 0;
\endif
