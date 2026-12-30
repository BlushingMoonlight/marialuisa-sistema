-- Dados inventados. Teste: a regra marca_certa do juiz da Revisora (sql/224, DEC-463, trava 141): existe, é dura, está
-- ativa, vem depois das 11 de antes e entra nas regras, nas duras e no esquema que a ml.regras_do_juiz manda ao 24.
BEGIN;
DO $t$
DECLARE j jsonb; r ml.revisora_regras;
BEGIN
  SELECT * INTO r FROM ml.revisora_regras WHERE regra = 'marca_certa';
  IF r.regra IS NULL THEN RAISE EXCEPTION 'a regra marca_certa não existe'; END IF;
  IF r.tipo <> 'dura' OR NOT r.ativa THEN RAISE EXCEPTION 'a marca_certa precisa ser dura e ativa'; END IF;
  IF r.ordem <> (SELECT max(ordem) FROM ml.revisora_regras) THEN RAISE EXCEPTION 'a marca_certa não é a última da ordem'; END IF;
  IF (SELECT count(*) FROM ml.revisora_regras) < 12 THEN RAISE EXCEPTION 'faltam regras do juiz'; END IF;
  j := ml.regras_do_juiz();
  IF NOT (j->'duras') ? 'marca_certa' THEN RAISE EXCEPTION 'a marca_certa não está nas duras do juiz'; END IF;
  IF NOT (j->'esquema'->'required') ? 'marca_certa' THEN RAISE EXCEPTION 'a marca_certa não está no esquema do juiz'; END IF;
  IF (j->'esquema'->'properties'->'marca_certa'->>'type') IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'a marca_certa não é sim ou não'; END IF;
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(j->'regras') x WHERE x->>'regra' = 'marca_certa' AND x->>'texto' ~ 'nunca cita a outra' AND x->>'texto' ~ 'secretária do Jean') THEN
    RAISE EXCEPTION 'a marca_certa não vai ao juiz com o texto';
  END IF;
END
$t$;
ROLLBACK;
