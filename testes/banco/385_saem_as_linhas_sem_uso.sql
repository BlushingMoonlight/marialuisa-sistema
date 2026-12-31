-- Teste do sql/385 (DEC-639; travas 71, 87 e 174): as seis linhas e o registro saem, e só elas; a lista do Jean fica igual; as chaves sem uso saem, e as
-- dos eventos e a passagem da prova do GitHub ficam iguais; com um dos seis ligado ou sem a prova de uma marca, ele para inteiro. Dados inventados.
BEGIN;
-- O banco como a DEC-637 o deixou: as seis linhas, com o registro, e as chaves velhas.
ALTER TABLE ml.touch_points ADD COLUMN aposentado boolean NOT NULL DEFAULT false;
ALTER TABLE ml.marcas_chaves DROP CONSTRAINT marcas_chaves_pode_check;
INSERT INTO ml.touch_points (nome, marca, o_que, ordem, ligado, construido, aposentado)
SELECT n, split_part(n, '.', 1), 'uma função que saiu', 999, false, false, true FROM unnest(ARRAY['rxsync.mensagem_pedido', 'avx.mensagem_pedido', 'rxsync.aviso_ia', 'avx.aviso_ia', 'avx.retomada', 'avx.saida']) n;
INSERT INTO ml.touch_points_registro (nome, de, para) SELECT nome, true, false FROM ml.touch_points WHERE aposentado UNION ALL SELECT 'rxsync.lead', false, true;
INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', repeat('a', 64), '{consulta}', '385 consulta'), ('avx', repeat('b', 64), '{conhecimento}', '385 conhecimento'),
  ('teste', repeat('c', 64), '{eventos,consulta}', '385 dos dois'), ('avx', repeat('d', 64), '{eventos}', '385 eventos');
CREATE TEMP TABLE t385 AS SELECT (SELECT jsonb_agg(to_jsonb(t) - 'aposentado' ORDER BY nome) FROM ml.touch_points t WHERE NOT aposentado) AS pontos,
  (SELECT jsonb_agg(to_jsonb(r) ORDER BY r.id) FROM ml.touch_points_registro r JOIN ml.touch_points t USING (nome) WHERE NOT t.aposentado) AS registro,
  (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.chave_hash) FROM ml.marcas_chaves c WHERE c.rotulo NOT LIKE '385%' OR c.rotulo = '385 eventos') AS chaves;

-- 1. Em uso: para inteiro, e nada muda.
\set corpo `cat sql/385_saem_as_linhas_sem_uso.sql`
SELECT set_config('teste385.corpo', :'corpo', true) \g /dev/null
DO $t$
DECLARE v_erro text;
BEGIN
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'avx.saida';
  BEGIN EXECUTE current_setting('teste385.corpo'); EXCEPTION WHEN raise_exception THEN v_erro := SQLERRM; END;
  ASSERT v_erro LIKE 'nada mudou: há uso%ligado(s))', 'com um ligado: ' || COALESCE(v_erro, 'apagou');
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'avx.saida';
  UPDATE ml.marcas_chaves SET vale_ate = now() - interval '1 minute' WHERE marca = 'avx' AND rotulo = 'prova do github';
  v_erro := NULL;
  BEGIN EXECUTE current_setting('teste385.corpo'); EXCEPTION WHEN raise_exception THEN v_erro := SQLERRM; END;
  ASSERT v_erro LIKE 'nada mudou: falta a passagem da prova%', 'sem a prova: ' || COALESCE(v_erro, 'apagou');
  UPDATE ml.marcas_chaves SET vale_ate = NULL WHERE marca = 'avx' AND rotulo = 'prova do github';
  ASSERT (SELECT count(*) FROM ml.touch_points WHERE aposentado) = 6 AND (SELECT count(*) FROM ml.marcas_chaves WHERE rotulo LIKE '385%') = 4, 'a parada mudou alguma coisa';
END
$t$;

-- 2. Sem uso: sai só o que tem de sair, também na segunda vez.
\ir ../../sql/385_saem_as_linhas_sem_uso.sql
\ir ../../sql/385_saem_as_linhas_sem_uso.sql
DO $t$
DECLARE a t385;
BEGIN
  SELECT * INTO a FROM t385;
  ASSERT (SELECT jsonb_agg(to_jsonb(t) ORDER BY nome) FROM ml.touch_points t) = a.pontos, 'os outros touch points mudaram, ou uma das seis linhas ficou';
  ASSERT (SELECT jsonb_agg(to_jsonb(r) ORDER BY r.id) FROM ml.touch_points_registro r) = a.registro, 'o registro dos outros';
  ASSERT jsonb_array_length(ml.painel_touch_points()->'touch_points') = jsonb_array_length(a.pontos), 'a lista do Jean';
  ASSERT (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.chave_hash) FROM ml.marcas_chaves c WHERE c.rotulo <> '385 dos dois') = a.chaves, 'as chaves que ficam';
  ASSERT (SELECT pode = '{eventos}' FROM ml.marcas_chaves WHERE rotulo = '385 dos dois'), 'a chave dos dois usos';
  BEGIN
    INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', repeat('e', 64), '{consulta}', 'x'); RAISE EXCEPTION 'aceitou o uso consulta';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
END
$t$;
ROLLBACK;
