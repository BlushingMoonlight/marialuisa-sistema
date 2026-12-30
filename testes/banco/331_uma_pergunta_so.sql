-- Dados inventados. Teste: o antes e o depois da ml.pediu_silencio nos mesmos casos (DEC-588; travas 1 e 28); sql/331.
BEGIN;
CREATE FUNCTION pg_temp.antes(h text) RETURNS boolean LANGUAGE sql AS $f$
  SELECT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = h) OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = h) $f$;
CREATE FUNCTION pg_temp.antes_nao(h text) RETURNS boolean LANGUAGE sql AS $f$
  SELECT NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = h) AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = h) $f$;
DO $t$
DECLARE h text[] := ARRAY(SELECT encode(sha256(convert_to('silencio331-' || i, 'UTF8')), 'hex') FROM generate_series(1, 4) i); x text; f text;
BEGIN
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (h[1]), (h[3]);
  INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (h[2], '0002'), (h[3], '0003');
  -- Só o "pare", só a lista, os dois, nenhum, o vazio e o que não é número.
  FOREACH x IN ARRAY h || ARRAY[NULL, '', 'abc'] LOOP
    ASSERT ml.pediu_silencio(x) IS NOT DISTINCT FROM pg_temp.antes(x) AND (NOT ml.pediu_silencio(x)) IS NOT DISTINCT FROM pg_temp.antes_nao(x), 'mudou em ' || COALESCE(x, 'vazio');
  END LOOP;
  ASSERT ml.pediu_silencio(h[1]) AND ml.pediu_silencio(h[2]) AND ml.pediu_silencio(h[3]) AND NOT ml.pediu_silencio(h[4]) AND NOT ml.pediu_silencio(NULL), 'a resposta';
  -- A última porta não depende dela: a reserva do envio e o motivo do descarte têm as duas buscas próprias.
  FOREACH f IN ARRAY ARRAY['reservar_envio', 'motivo_de_descarte'] LOOP
    ASSERT (SELECT bool_and(p.prosrc ~ 'ml\.bloqueios' AND p.prosrc ~ 'ml\.nao_responder' AND p.prosrc !~ 'pediu_silencio') FROM pg_proc p
            WHERE p.pronamespace = 'ml'::regnamespace AND p.proname = f), f || ' perdeu a conferência própria';
  END LOOP;
END
$t$;
ROLLBACK;
