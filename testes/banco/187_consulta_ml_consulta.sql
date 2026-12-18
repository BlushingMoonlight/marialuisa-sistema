-- Teste: o usuário ml_consulta da consulta livre (sql/187; DEC-409; trava 120). Roda como o ml_consulta (o testar_banco.sh
-- cria o papel como no "Como ligar" de docs/fluxo/conversa.md, sem o CONNECT, que vem do sql/187). Dados inventados:
-- nenhum. Ele lê as visões do consulta; não grava (nem numa transação READ WRITE aberta por ele), não lê tabela do ml,
-- não cria nada e passa do tempo em 5 segundos.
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
  SELECT count(*) INTO n FROM consulta.como_chegou;  -- a visão do sql/233 (DEC-475)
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

  -- 2b. Nem as funções de sessão que o passo à mão tira do PUBLIC (conversa.md, seção 3.7).
  BEGIN
    PERFORM pg_advisory_lock(187187);
    ASSERT false, 'segurou uma trava de sessão';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM pg_try_advisory_lock_shared(187187);
    ASSERT false, 'segurou uma trava de sessão compartilhada';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM lo_from_bytea(0, 'x'::bytea);
    ASSERT false, 'criou objeto grande';
  EXCEPTION WHEN insufficient_privilege OR read_only_sql_transaction THEN NULL;
  END;

  -- 3. Não grava pela visão, na transação só de leitura que ele recebe.
  BEGIN
    UPDATE consulta.touch_points SET ligado = true WHERE nome = 'geral.consulta_livre';
    ASSERT false, 'gravou pela visão';
  EXCEPTION WHEN insufficient_privilege OR read_only_sql_transaction THEN NULL;
  END;
END
$t$;

-- 4. Nem numa transação aberta para gravar (BEGIN READ WRITE, que ele consegue abrir): quem segura é a permissão.
-- Cada tentativa numa transação própria; o código do erro de cada uma é guardado e conferido no fim (42501, sem
-- permissão).
\set ON_ERROR_STOP 0
BEGIN READ WRITE;
SELECT current_setting('transaction_read_only') = 'off' AS gravavel \gset
UPDATE consulta.touch_points SET ligado = true WHERE nome = 'geral.consulta_livre';
\set erro_update :SQLSTATE
ROLLBACK;
BEGIN READ WRITE;
CREATE TEMP TABLE t187 (x int);
\set erro_temp :SQLSTATE
ROLLBACK;
BEGIN READ WRITE;
CREATE VIEW consulta.t187 AS SELECT 1 AS x;
\set erro_visao :SQLSTATE
ROLLBACK;
\set ON_ERROR_STOP 1
SELECT :'erro_update' = '42501' AS recusou_update, :'erro_temp' = '42501' AS recusou_temp,
       :'erro_visao' = '42501' AS recusou_visao \gset
\if :gravavel
\else
  \echo 'o BEGIN READ WRITE não abriu a transação para gravar'
  SELECT 1 / 0;
\endif
\if :recusou_update
\else
  \echo 'gravou pela visão numa transação READ WRITE'
  SELECT 1 / 0;
\endif
\if :recusou_temp
\else
  \echo 'criou tabela temporária'
  SELECT 1 / 0;
\endif
\if :recusou_visao
\else
  \echo 'criou visão no consulta'
  SELECT 1 / 0;
\endif

-- 5. Passa do tempo: a consulta de mais de 5 segundos é cancelada pelo próprio usuário.
\set ON_ERROR_STOP 0
SELECT pg_sleep(6);
\set ON_ERROR_STOP 1
SELECT :'LAST_ERROR_SQLSTATE' = '57014' AS passou_do_tempo \gset
\if :passou_do_tempo
\else
  \echo 'a consulta de 6 segundos não foi cancelada'
  SELECT 1 / 0;
\endif
