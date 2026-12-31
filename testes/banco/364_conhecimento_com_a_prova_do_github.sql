-- Teste do sql/364 (DEC-630; travas 71 e 174): a marca sai da prova do GitHub; cada recusa volta 401 ou 403 e não grava nada; a chave continua
-- valendo; o corpo passa pelas conferências de sempre. Dados inventados.
BEGIN;
\ir textos_publicados.psql
DO $$
DECLARE r jsonb; x record; v_antes bigint; v_txt text;
  c_chave text := encode(sha256(convert_to('chave-inventada-364', 'UTF8')), 'hex');
  arq text := E'# Conhecimento\n\n## As respostas\n### O que é?\n- id: R-001\n- resposta: Uma coisa inventada.\n';
  corpo jsonb := jsonb_build_object('versao_modelo', 1, 'commit', 'abc3641', 'arquivo', arq, 'precos', '{}'::jsonb) || (SELECT jsonb_build_object('textos', textos, 'fatos', fatos) FROM ml.conhecimento WHERE marca = 'avx' AND atual);
  corpo_rx jsonb := corpo || (SELECT jsonb_build_object('textos', textos, 'precos', precos, 'fatos', fatos) FROM ml.conhecimento WHERE marca = 'rxsync' AND atual);
  avx jsonb := '{"conferida": true, "repository": "BlushingMoonlight/avxautomacao-website", "repository_owner_id": "223376636", "ref": "refs/heads/main", "ref_type": "branch", "event_name": "push",
    "job_workflow_ref": "BlushingMoonlight/avxautomacao-website/.github/workflows/maria.yml@refs/heads/main", "workflow_ref": "BlushingMoonlight/avxautomacao-website/.github/workflows/maria.yml@refs/heads/main"}';
  rx jsonb := replace(avx::text, 'avxautomacao-website', 'rxsync-sistema')::jsonb;
BEGIN
  -- As duas marcas, nos três eventos; a outra marca não muda.
  r := ml.api_publicar_conhecimento_github(avx, corpo, 400); ASSERT r->>'codigo' = '200' AND r->'corpo'->>'publicado' = 'true', 'a avx: ' || r;
  ASSERT (SELECT commit_git = 'abc3641' FROM ml.conhecimento WHERE marca = 'avx' AND atual), 'a avx não gravou';
  ASSERT (SELECT commit_git <> 'abc3641' FROM ml.conhecimento WHERE marca = 'rxsync' AND atual), 'a prova da avx mexeu na rxsync';
  r := ml.api_publicar_conhecimento_github(rx || '{"event_name": "schedule"}', corpo_rx || '{"commit": "abc3642"}', 400); ASSERT r->>'codigo' = '200', 'a rxsync: ' || r;
  ASSERT (SELECT commit_git = 'abc3642' FROM ml.conhecimento WHERE marca = 'rxsync' AND atual) AND (SELECT commit_git = 'abc3641' FROM ml.conhecimento WHERE marca = 'avx' AND atual), 'a marca trocada';
  -- O repositório recriado (outro repository_id) vale igual.
  r := ml.api_publicar_conhecimento_github(rx || '{"event_name": "workflow_dispatch", "repository_id": "1"}', corpo_rx, 400); ASSERT r->>'codigo' = '200', 'o repositório novo: ' || r;

  -- As recusas: nada gravado.
  SELECT count(*), md5(string_agg(c::text, '' ORDER BY id)) INTO v_antes, v_txt FROM ml.conhecimento c;
  FOR x IN SELECT * FROM (VALUES
    ('sem conferir', avx - 'conferida', 401, 'formato'), ('o texto true', avx || '{"conferida": "true"}', 401, 'formato'),
    ('vencida', '{"conferida": false, "motivo": "vencida"}'::jsonb, 401, 'vencida'), ('nula', NULL::jsonb, 401, 'formato'),
    ('outro repositório', replace(avx::text, 'avxautomacao-website', 'marialuisa-sistema')::jsonb, 403, 'repositorio'),
    ('outro dono, o mesmo nome', avx || '{"repository_owner_id": "1"}', 403, 'repositorio'), ('sem o dono', avx - 'repository_owner_id', 403, 'repositorio'),
    ('a conta de outro', replace(avx::text, 'BlushingMoonlight', 'outra-conta')::jsonb, 403, 'repositorio'),
    ('outro ramo', avx || '{"ref": "refs/heads/teste"}', 403, 'ramo'), ('uma tag', avx || '{"ref_type": "tag"}', 403, 'ramo'), ('sem o ramo', avx - 'ref', 403, 'ramo'),
    ('outro workflow', replace(avx::text, 'maria.yml', 'conferir.yml')::jsonb, 403, 'workflow'),
    ('o workflow de um ramo', avx || '{"job_workflow_ref": "BlushingMoonlight/avxautomacao-website/.github/workflows/maria.yml@refs/heads/teste"}', 403, 'workflow'),
    ('o workflow da outra marca', avx || jsonb_build_object('job_workflow_ref', rx->>'job_workflow_ref'), 403, 'workflow'),
    ('chamado por outro', avx || '{"workflow_ref": "BlushingMoonlight/avxautomacao-website/.github/workflows/outro.yml@refs/heads/main"}', 403, 'workflow'),
    ('sem o workflow', avx - 'job_workflow_ref' - 'workflow_ref', 403, 'workflow'),
    ('o PR', avx || '{"event_name": "pull_request"}', 403, 'evento'), ('o PR na main', avx || '{"event_name": "pull_request_target"}', 403, 'evento'), ('sem o evento', avx - 'event_name', 403, 'evento')
  ) v(nome, prova, codigo, motivo) LOOP
    r := ml.api_publicar_conhecimento_github(x.prova, corpo, 400);
    ASSERT (r->>'codigo')::int = x.codigo AND r->'corpo' = jsonb_build_object('erro', 'prova', 'motivo', x.motivo), x.nome || ': ' || r;
  END LOOP;
  -- O corpo não escolhe a marca, e as conferências de sempre valem.
  r := ml.api_publicar_conhecimento_github(avx, corpo || '{"marca": "rxsync"}', 400); ASSERT r->>'codigo' = '400' AND r->'corpo'->>'campo' = 'marca', 'a marca no corpo: ' || r;
  r := ml.api_publicar_conhecimento_github(avx, corpo, 600000); ASSERT r->'corpo'->>'campo' = 'tamanho', 'o tamanho: ' || r;
  ASSERT (SELECT count(*) = v_antes AND md5(string_agg(c::text, '' ORDER BY id)) = v_txt FROM ml.conhecimento c), 'uma recusa gravou';

  -- A chave de antes continua, e a passagem da prova só serve para o conhecimento da marca dela.
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('avx', c_chave, '{conhecimento}', 'teste 364');
  r := ml.api_publicar_conhecimento(c_chave, corpo, 400); ASSERT r->>'codigo' = '200', 'a chave parou: ' || r;
  ASSERT (SELECT count(*) = 2 AND count(DISTINCT marca) = 2 AND bool_and(pode = '{conhecimento}') FROM ml.marcas_chaves WHERE rotulo = 'prova do github'), 'as passagens';
  -- Desligar a entrada pela prova de uma marca não mexe na outra.
  UPDATE ml.marcas_chaves SET vale_ate = now() - interval '1 minute' WHERE marca = 'avx' AND rotulo = 'prova do github';
  r := ml.api_publicar_conhecimento_github(avx, corpo, 400); ASSERT r->>'codigo' = '403' AND r->'corpo'->>'motivo' = 'desligada', 'desligada: ' || r;
  ASSERT ml.api_publicar_conhecimento_github(rx, corpo_rx, 400)->>'codigo' = '200', 'a outra marca parou';
END $$;
ROLLBACK;
