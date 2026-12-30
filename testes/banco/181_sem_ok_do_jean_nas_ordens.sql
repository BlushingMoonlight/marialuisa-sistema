-- Teste: o valor ok_do_jean saiu da lista de comandos das ordens (sql/181; DEC-398; trava 29). A CHECK recusa o valor e
-- aceita os outros; rodado de novo sobre uma tabela com uma ordem ok_do_jean velha e ordens de outros comandos, o
-- sql/181 apaga só a ok_do_jean, e as outras ficam como estavam. Dados inventados; tudo volta no ROLLBACK.
BEGIN;
DO $t$
DECLARE def text;
BEGIN
  -- 1. A CHECK não tem mais o valor, e tem os que ficam.
  SELECT pg_get_constraintdef(oid) INTO def FROM pg_constraint
   WHERE conrelid = 'ml.ordens_pendentes'::regclass AND conname = 'ordens_pendentes_comando_check';
  ASSERT def IS NOT NULL, 'a CHECK dos comandos sumiu';
  ASSERT def NOT LIKE '%ok_do_jean%', 'a CHECK ainda tem o ok_do_jean: ' || def;
  ASSERT def LIKE '%soltar_mensagem%' AND def LIKE '%mudar_touch_point%' AND def LIKE '%desligar_parar_tudo%',
    'a CHECK perdeu um comando que fica: ' || def;
  -- 2. A ordem nova com o comando que saiu é recusada.
  BEGIN
    INSERT INTO ml.ordens_pendentes (comando, campos, expira_em) VALUES ('ok_do_jean', '{"pr": 1}', now() + interval '15 minutes');
    RAISE EXCEPTION 'a CHECK aceitou o ok_do_jean';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
END
$t$;

-- 3. O estado de antes do sql/181: a CHECK velha, uma ordem ok_do_jean e duas de outros comandos.
ALTER TABLE ml.ordens_pendentes DROP CONSTRAINT ordens_pendentes_comando_check;
CREATE TEMP TABLE teste_181 AS SELECT 0::bigint AS id;
WITH n AS (
  INSERT INTO ml.ordens_pendentes (comando, campos, expira_em, criada_em) VALUES
    ('ok_do_jean', '{"pr": 1}', now() - interval '2 days', now() - interval '2 days'),
    ('desligar_parar_tudo', '{}', now() + interval '15 minutes', now()),
    ('soltar_mensagem', '{"mensagem": 1}', now() + interval '15 minutes', now())
  RETURNING id, comando)
INSERT INTO teste_181 SELECT id FROM n WHERE comando <> 'ok_do_jean';
DELETE FROM teste_181 WHERE id = 0;

\i sql/181_sem_ok_do_jean_nas_ordens.sql

DO $t$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM ml.ordens_pendentes WHERE comando = 'ok_do_jean'), 'a ordem ok_do_jean ficou';
  ASSERT (SELECT count(*) FROM ml.ordens_pendentes o JOIN teste_181 t USING (id)) = 2, 'uma ordem de outro comando sumiu';
  ASSERT (SELECT pg_get_constraintdef(oid) FROM pg_constraint
           WHERE conrelid = 'ml.ordens_pendentes'::regclass AND conname = 'ordens_pendentes_comando_check') NOT LIKE '%ok_do_jean%',
    'o sql/181 não refez a CHECK';
END
$t$;
ROLLBACK;
