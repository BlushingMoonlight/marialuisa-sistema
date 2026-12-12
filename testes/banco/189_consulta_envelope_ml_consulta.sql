-- Teste: o envelope exato do "Rodar a consulta" do 56 (RODAR_CONSULTA de scripts/regras_n8n.mjs, com :consulta no lugar
-- do $1:raw; o testes/n8n/consulta_livre.mjs confere que é o mesmo texto), rodado como o ml_consulta numa transação, como
-- o n8n roda (sql/189; DEC-404, DEC-409; travas 120 e 123). Dados inventados: nenhum. Dentro do envelope, a transação é
-- só de leitura, com os 5 segundos e 1 segundo de espera; o LIMIT 201 segura; e o caso do revisor (o ")" a mais que
-- fechava o envelope antes do LIMIT, também com o GROUP BY ... HAVING de fora) é recusado pela conferência, que o 56
-- chama antes, como o ml_n8n; a consulta conferida com parênteses equilibrados roda.

-- 1. A transação do envelope: só de leitura, 5 segundos, 1 segundo de espera.
\set consulta 'select current_setting(''transaction_read_only'') as ro, current_setting(''statement_timeout'') as st, current_setting(''lock_timeout'') as lt, current_user as quem'
BEGIN;
SET TRANSACTION READ ONLY;
SET LOCAL statement_timeout = '5s';
SET LOCAL lock_timeout = '1s';
SELECT COALESCE(json_agg(r), '[]'::json) AS linhas FROM (SELECT * FROM (:consulta) AS q LIMIT 201) AS r
\gset
COMMIT;
SELECT (:'linhas'::json->0->>'ro') = 'on' AS so_leitura, (:'linhas'::json->0->>'st') = '5s' AS cinco_segundos,
       (:'linhas'::json->0->>'lt') = '1s' AS um_segundo, (:'linhas'::json->0->>'quem') = 'ml_consulta' AS como_consulta \gset
\if :so_leitura
\else
  \echo 'a transação do envelope não é só de leitura'
  SELECT 1 / 0;
\endif
\if :cinco_segundos
\else
  \echo 'o envelope não pôs os 5 segundos'
  SELECT 1 / 0;
\endif
\if :um_segundo
\else
  \echo 'o envelope não pôs 1 segundo de espera'
  SELECT 1 / 0;
\endif
\if :como_consulta
\else
  \echo 'o envelope não rodou como o ml_consulta'
  SELECT 1 / 0;
\endif

-- 2. O LIMIT 201: mil linhas viram 201.
\set consulta 'select g from generate_series(1, 1000) g'
BEGIN;
SET TRANSACTION READ ONLY;
SET LOCAL statement_timeout = '5s';
SET LOCAL lock_timeout = '1s';
SELECT COALESCE(json_agg(r), '[]'::json) AS linhas FROM (SELECT * FROM (:consulta) AS q LIMIT 201) AS r
\gset
COMMIT;
SELECT json_array_length(:'linhas'::json) = 201 AS limite \gset
\if :limite
\else
  \echo 'o LIMIT 201 do envelope não segurou'
  SELECT 1 / 0;
\endif

-- 3. Gravar dentro do envelope não passa (a transação é só de leitura, e a permissão segura antes).
\set consulta 'select set_config(''transaction_read_only'', ''off'', true) as x'
\set ON_ERROR_STOP 0
BEGIN;
SET TRANSACTION READ ONLY;
SET LOCAL statement_timeout = '5s';
SET LOCAL lock_timeout = '1s';
SELECT COALESCE(json_agg(r), '[]'::json) AS linhas FROM (SELECT * FROM (:consulta) AS q LIMIT 201) AS r
\gset
\set erro_gravar :LAST_ERROR_SQLSTATE
ROLLBACK;
\set ON_ERROR_STOP 1
SELECT :'erro_gravar' = '25001' AS recusou_gravar \gset
\if :recusou_gravar
\else
  \echo 'a transação do envelope virou de gravar'
  SELECT 1 / 0;
\endif

-- 4. O caso do revisor: a conferência (o 56 a chama antes, como o ml_n8n) recusa o ")" a mais e o HAVING de fora.
\set b1 'select 1 as a from consulta.touch_points t1, consulta.touch_points t2) as q0) as r0, (select * from (select * from consulta.touch_points'
\set having 'select count(*) as n from consulta.touch_points) as q group by q.n having count(*) > 1000000 or (select 1 from (select 1 as x'
\set boa 'select count(*) as n from consulta.touch_points where (ligado or not ligado) and nome <> '')'''
\c - ml_n8n
SELECT (ml.conferir_consulta(:'b1')->>'ok')::boolean AS b1_passou,
       (ml.conferir_consulta(:'having')->>'ok')::boolean AS having_passou,
       (ml.conferir_consulta(:'boa')->>'ok')::boolean AS boa_passou,
       ml.conferir_consulta(:'boa')->>'consulta' AS consulta \gset
\if :b1_passou
  \echo 'a conferência deixou passar o parêntese a mais do revisor'
  SELECT 1 / 0;
\endif
\if :having_passou
  \echo 'a conferência deixou passar o HAVING de fora do envelope'
  SELECT 1 / 0;
\endif
\if :boa_passou
\else
  \echo 'a conferência recusou a consulta com os parênteses equilibrados'
  SELECT 1 / 0;
\endif

-- 5. A consulta que passou roda no envelope, de volta como o ml_consulta, e devolve uma linha.
\c - ml_consulta
BEGIN;
SET TRANSACTION READ ONLY;
SET LOCAL statement_timeout = '5s';
SET LOCAL lock_timeout = '1s';
SELECT COALESCE(json_agg(r), '[]'::json) AS linhas FROM (SELECT * FROM (:consulta) AS q LIMIT 201) AS r
\gset
COMMIT;
SELECT json_array_length(:'linhas'::json) = 1 AND current_user = 'ml_consulta' AS rodou_a_boa \gset
\if :rodou_a_boa
\else
  \echo 'a consulta conferida não rodou no envelope como o ml_consulta'
  SELECT 1 / 0;
\endif
