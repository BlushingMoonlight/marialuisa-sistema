-- 364_conhecimento_com_a_prova_do_github.sql
-- O que é: a porta do conhecimento (o 91) aceita a prova do GitHub (OIDC) no lugar da chave (DEC-630; travas 71 e 174).
--   1. ml.marca_da_prova: de que marca é uma prova já conferida (a assinatura, o emissor, a audiência e o prazo são do 91). A lista é fixa, aqui.
--   2. ml.api_publicar_conhecimento_github: com a prova certa, publica pela mesma ml.api_publicar_conhecimento, que não muda.
--   3. Uma linha por marca na ml.marcas_chaves, "prova do github", que é a passagem de uma para a outra: o resumo é sorteado aqui e não é de chave
--      nenhuma, então ninguém entra por ela com o x-ml-chave. Com o "vale_ate" no passado, a entrada pela prova fica desligada.
-- Quem usa: o 91. Pode rodar de novo: sim. Apaga dado: não. As chaves de antes continuam valendo.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.marca_da_prova(p_prova jsonb)
RETURNS jsonb
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_repo text := p_prova->>'repository'; v_marca text;
BEGIN
  v_marca := CASE lower(v_repo) WHEN 'blushingmoonlight/rxsync-sistema' THEN 'rxsync' WHEN 'blushingmoonlight/avxautomacao-website' THEN 'avx' END;
  -- O nome e o número do dono, e não o número do repositório: o repositório recriado com o mesmo nome continua valendo (DEC-630).
  IF v_marca IS NULL OR p_prova->>'repository_owner_id' IS DISTINCT FROM '223376636' THEN RETURN '{"motivo": "repositorio"}'; END IF;
  IF p_prova->>'ref' IS DISTINCT FROM 'refs/heads/main' OR p_prova->>'ref_type' IS DISTINCT FROM 'branch' THEN RETURN '{"motivo": "ramo"}'; END IF;
  -- O arquivo que roda e o que começou a rodada: o mesmo, na main.
  IF p_prova->>'job_workflow_ref' IS DISTINCT FROM v_repo || '/.github/workflows/maria.yml@refs/heads/main'
     OR p_prova->>'workflow_ref' IS DISTINCT FROM p_prova->>'job_workflow_ref' THEN RETURN '{"motivo": "workflow"}'; END IF;
  -- Nunca um PR: nem o pull_request nem o pull_request_target, que roda na main.
  IF COALESCE(p_prova->>'event_name', '') NOT IN ('push', 'schedule', 'workflow_dispatch') THEN RETURN '{"motivo": "evento"}'; END IF;
  RETURN jsonb_build_object('marca', v_marca);
END
$fn$;
COMMENT ON FUNCTION ml.marca_da_prova(jsonb) IS 'A marca de uma prova do GitHub já conferida pelo 91, ou o motivo da recusa: repositorio, ramo, workflow ou evento (DEC-630, trava 174).';
REVOKE ALL ON FUNCTION ml.marca_da_prova(jsonb) FROM PUBLIC;

-- O resumo é o de dois sorteios que não ficam em lugar nenhum.
INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo)
SELECT m, encode(sha256(convert_to(gen_random_uuid()::text || gen_random_uuid()::text, 'UTF8')), 'hex'), '{conhecimento}', 'prova do github'
FROM unnest(ARRAY['rxsync', 'avx']) m
WHERE NOT EXISTS (SELECT 1 FROM ml.marcas_chaves c WHERE c.marca = m AND c.rotulo = 'prova do github');

CREATE OR REPLACE FUNCTION ml.api_publicar_conhecimento_github(p_prova jsonb, p_corpo jsonb, p_tamanho integer)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb; v_passagem text;
BEGIN
  -- O 91 só diz "conferida": true depois da assinatura, do emissor, da audiência e do prazo.
  IF p_prova->'conferida' IS DISTINCT FROM 'true'::jsonb THEN
    RETURN ml.api_resposta(401, jsonb_build_object('erro', 'prova', 'motivo', left(COALESCE(p_prova->>'motivo', 'formato'), 40)));
  END IF;
  v := ml.marca_da_prova(p_prova);
  IF v->>'marca' IS NULL THEN RETURN ml.api_resposta(403, jsonb_build_object('erro', 'prova', 'motivo', v->>'motivo')); END IF;
  SELECT c.chave_hash INTO v_passagem FROM ml.marcas_chaves c
  WHERE c.marca = v->>'marca' AND c.rotulo = 'prova do github' AND (c.vale_ate IS NULL OR c.vale_ate > now()) LIMIT 1;
  IF v_passagem IS NULL THEN RETURN ml.api_resposta(403, '{"erro": "prova", "motivo": "desligada"}'); END IF;
  RETURN ml.api_publicar_conhecimento(v_passagem, p_corpo, p_tamanho);
END
$fn$;
COMMENT ON FUNCTION ml.api_publicar_conhecimento_github(jsonb, jsonb, integer) IS 'Workflow 91, com a prova do GitHub no lugar da chave (DEC-630, trava 174): a marca sai da prova, e o resto é a ml.api_publicar_conhecimento.';
REVOKE ALL ON FUNCTION ml.api_publicar_conhecimento_github(jsonb, jsonb, integer) FROM PUBLIC;
