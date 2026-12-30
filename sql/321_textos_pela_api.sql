-- 321_textos_pela_api.sql — O conhecimento publicado pelo negócio pode trazer os textos aprovados e os fatos dele (DEC-577; ADR 0026
-- do saas-standards; docs/api/maria.v1.json 1.1.0).
-- Quem usa: o 91 (a ml.api_publicar_conhecimento). Ninguém lê os textos nem os fatos ainda.
-- Pode rodar de novo: sim (ADD COLUMN IF NOT EXISTS e CREATE OR REPLACE). Apaga dado: não. Muda dado: não.
-- O que é:
--   1. ml.conhecimento ganha textos e fatos, na mesma versão do arquivo e dos preços (o commit). Vazio: o negócio não mandou.
--   2. A conferência na entrada: o formato fechado, um texto por momento, só os marcadores [nome], [data] e {{preco:...}} com o preço
--      na tabela, nada de valor em reais nem desconto escrito, e nunca o nome do Jean (travas 85 e 101). O que não passa recusa a
--      publicação inteira, e a versão de antes segue valendo.
-- Nada sai, nada entra na fila e nenhuma mensagem muda. Quem publica sem os dois campos continua igual.
-- Função recriada a partir da última versão: a ml.api_publicar_conhecimento (074).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. Onde ficam ----------
ALTER TABLE ml.conhecimento ADD COLUMN IF NOT EXISTS textos jsonb CHECK (jsonb_typeof(textos) = 'array');
ALTER TABLE ml.conhecimento ADD COLUMN IF NOT EXISTS fatos jsonb CHECK (jsonb_typeof(fatos) = 'object');
COMMENT ON COLUMN ml.conhecimento.textos IS 'Os textos aprovados que saem pela marca, um por momento (id, momento, texto e aprovado_em), como o negócio publicou (DEC-577). Vazio: o negócio não mandou.';
COMMENT ON COLUMN ml.conhecimento.fatos IS 'Os fatos curtos do negócio, por chave (DEC-577). Vazio: o negócio não mandou.';

-- ---------- 2. A conferência ----------
-- O que nenhum texto nem fato pode ter: o preço escrito, o marcador que não existe, o Jean, o caractere de controle.
CREATE OR REPLACE FUNCTION ml.erro_no_texto_do_negocio(p_texto text, p_precos jsonb, p_marcas text[])
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN p_texto IS NULL OR p_texto <> btrim(p_texto, E' \t\r\n') OR length(p_texto) NOT BETWEEN 1 AND 1000 OR p_texto ~ '[\u0001-\u0009\u000B-\u001F\u007F]' THEN 'formato'
    WHEN p_texto ~* 'R\$|desconto|condi[cç][aã]o especial|s[oó] pra voc[eê]|s[oó] para voc[eê]' THEN 'preco_ou_desconto_no_texto'
    WHEN EXISTS (SELECT 1 FROM regexp_matches(p_texto, '\{\{preco:([^{}]*)\}\}', 'g') m WHERE jsonb_typeof(p_precos->m[1]) IS DISTINCT FROM 'number') THEN 'marcador_sem_preco'
    WHEN regexp_replace(regexp_replace(p_texto, '\{\{preco:[^{}]*\}\}', '', 'g'), '\[(' || array_to_string(p_marcas, '|') || ')\]', '', 'g') ~ '[][{}]' THEN 'marcador'
    WHEN ml.cita_o_jean(p_texto) THEN 'cita_o_jean' END;
$fn$;
COMMENT ON FUNCTION ml.erro_no_texto_do_negocio(text, jsonb, text[]) IS 'O que há de errado num texto ou fato publicado pelo negócio, ou nada (DEC-577): o formato, o preço escrito, o marcador e o nome do Jean.';
REVOKE ALL ON FUNCTION ml.erro_no_texto_do_negocio(text, jsonb, text[]) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.erro_nos_textos(p_textos jsonb, p_precos jsonb)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE t jsonb; v_erro text; v_ids text[] := '{}'; v_momentos text[] := '{}';
BEGIN
  IF p_textos IS NULL THEN RETURN NULL; END IF;
  IF jsonb_typeof(p_textos) <> 'array' OR jsonb_array_length(p_textos) > 100 THEN RETURN '{"erro": "campo", "campo": "textos"}'; END IF;
  FOR t IN SELECT x FROM jsonb_array_elements(p_textos) x LOOP
    -- Os 4 campos, todos texto, nenhum a mais.
    IF jsonb_typeof(t) <> 'object' OR (SELECT count(*) FROM jsonb_each(t) e WHERE e.key IN ('id', 'momento', 'texto', 'aprovado_em') AND jsonb_typeof(e.value) = 'string') <> 4
       OR (SELECT count(*) FROM jsonb_object_keys(t)) <> 4
       OR t->>'id' !~ '^T-[0-9]{3,4}$' OR t->>'momento' !~ '^[a-z][a-z0-9_]{1,40}$' THEN
      RETURN '{"erro": "campo", "campo": "textos"}';
    END IF;
    v_erro := ml.erro_no_texto_do_negocio(t->>'texto', p_precos, ARRAY['nome', 'data']);
    IF v_erro IS NULL AND (t->>'id' = ANY (v_ids) OR t->>'momento' = ANY (v_momentos)) THEN v_erro := 'repetido'; END IF;
    IF v_erro IS NULL THEN
      -- O dia em que o Jean aprovou: existe e já chegou.
      BEGIN
        IF t->>'aprovado_em' !~ '^\d{4}-\d{2}-\d{2}$' OR (t->>'aprovado_em')::date > (now() AT TIME ZONE 'America/Sao_Paulo')::date THEN v_erro := 'aprovado_em'; END IF;
      EXCEPTION WHEN datetime_field_overflow OR invalid_datetime_format THEN v_erro := 'aprovado_em';
      END;
    END IF;
    IF v_erro IS NOT NULL THEN RETURN jsonb_build_object('erro', 'textos', 'motivo', v_erro, 'id', t->>'id'); END IF;
    v_ids := v_ids || (t->>'id'); v_momentos := v_momentos || (t->>'momento');
  END LOOP;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.erro_nos_textos(jsonb, jsonb) IS 'O corpo do 400 quando os textos aprovados do negócio não passam, ou nada (DEC-577): id e momento únicos, a data da aprovação e o que a ml.erro_no_texto_do_negocio vê.';
REVOKE ALL ON FUNCTION ml.erro_nos_textos(jsonb, jsonb) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.erro_nos_fatos(p_fatos jsonb, p_precos jsonb)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE f record; v_erro text;
BEGIN
  IF p_fatos IS NULL THEN RETURN NULL; END IF;
  IF jsonb_typeof(p_fatos) <> 'object' THEN RETURN '{"erro": "campo", "campo": "fatos"}'; END IF;
  IF (SELECT count(*) FROM jsonb_object_keys(p_fatos)) > 60 THEN RETURN '{"erro": "campo", "campo": "fatos"}'; END IF;
  FOR f IN SELECT e.key, e.value FROM jsonb_each(p_fatos) e ORDER BY e.key LOOP
    IF f.key !~ '^[a-z][a-z0-9_]{1,40}$' OR jsonb_typeof(f.value) <> 'string' THEN RETURN '{"erro": "campo", "campo": "fatos"}'; END IF;
    -- O fato não fala com a pessoa: nem o nome nem a data dela.
    v_erro := ml.erro_no_texto_do_negocio(f.value #>> '{}', p_precos, ARRAY['-']);
    IF v_erro IS NOT NULL THEN RETURN jsonb_build_object('erro', 'fatos', 'motivo', v_erro, 'chave', f.key); END IF;
  END LOOP;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.erro_nos_fatos(jsonb, jsonb) IS 'O corpo do 400 quando os fatos do negócio não passam, ou nada (DEC-577).';
REVOKE ALL ON FUNCTION ml.erro_nos_fatos(jsonb, jsonb) FROM PUBLIC;

-- ---------- 3. A publicação ----------
CREATE OR REPLACE FUNCTION ml.api_publicar_conhecimento(p_chave_hash text, p_corpo jsonb, p_tamanho integer)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_marca text; v_arq text; v_respostas text; v_assuntos text[]; v_ids text[]; v_marc text; v_campo text; v_erro jsonb;
BEGIN
  v_marca := ml.api_chave(p_chave_hash, 'conhecimento');
  IF v_marca IS NULL THEN RETURN ml.api_resposta(401, '{"erro": "chave"}'); END IF;
  IF COALESCE(p_tamanho, 0) > 524288 THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "tamanho"}'); END IF;
  IF jsonb_typeof(p_corpo) IS DISTINCT FROM 'object' THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "corpo"}'); END IF;
  SELECT k INTO v_campo FROM jsonb_object_keys(p_corpo) k WHERE k NOT IN ('versao_modelo', 'commit', 'arquivo', 'precos', 'textos', 'fatos')
  ORDER BY k = 'marca' DESC, k LIMIT 1;
  IF v_campo IS NOT NULL THEN RETURN ml.api_resposta(400, jsonb_build_object('erro', 'campo', 'campo', left(v_campo, 40))); END IF;
  IF p_corpo->'versao_modelo' IS DISTINCT FROM '1'::jsonb THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "versao_modelo"}'); END IF;
  IF COALESCE(p_corpo->>'commit', '') !~ '^[0-9a-f]{7,40}$' THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "commit"}'); END IF;
  v_arq := p_corpo->>'arquivo';
  IF jsonb_typeof(p_corpo->'arquivo') IS DISTINCT FROM 'string' OR btrim(v_arq) = '' OR length(v_arq) > 524288 THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "arquivo"}');
  END IF;
  IF jsonb_typeof(p_corpo->'precos') IS DISTINCT FROM 'object'
     OR EXISTS (SELECT 1 FROM jsonb_each(p_corpo->'precos') x WHERE x.key !~ '^[a-z_]{1,30}(\.[a-z_]{1,30})?$' OR jsonb_typeof(x.value) <> 'number') THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "precos"}');
  END IF;
  -- Cada título de seção ("## ") uma vez só: um título repetido esconderia o texto depois dele das conferências.
  IF EXISTS (SELECT 1 FROM regexp_matches(E'\n' || v_arq, '\n(## [^\n]+)', 'g') m GROUP BY btrim(lower(m[1])) HAVING count(*) > 1) THEN
    RETURN ml.api_resposta(400, '{"erro": "arquivo", "motivo": "secao_repetida"}');
  END IF;
  -- Preço só por marcador (seção 9 do plano): nenhum R$, nenhum desconto nem "condição especial" no texto, fora a
  -- seção "O que ela nunca diz", que lista justamente o que ela não diz.
  IF (split_part(E'\n' || v_arq, E'\n## O que ela nunca diz', 1)
      || COALESCE(substr(split_part(E'\n' || v_arq, E'\n## O que ela nunca diz', 2),
                         NULLIF(strpos(split_part(E'\n' || v_arq, E'\n## O que ela nunca diz', 2), E'\n## '), 0)), ''))
     ~* 'R\$|desconto|condi[cç][aã]o especial|s[oó] pra voc[eê]|s[oó] para voc[eê]' THEN
    RETURN ml.api_resposta(400, '{"erro": "arquivo", "motivo": "preco_ou_desconto_no_texto"}');
  END IF;
  SELECT m[1] INTO v_marc FROM regexp_matches(v_arq, '\{\{preco:([^}]*)\}\}', 'g') m
  WHERE NOT (p_corpo->'precos') ? m[1] LIMIT 1;
  IF v_marc IS NOT NULL THEN
    RETURN ml.api_resposta(400, jsonb_build_object('erro', 'arquivo', 'motivo', 'marcador_sem_preco', 'marcador', left(v_marc, 40)));
  END IF;
  -- Um assunto por resposta e um id por resposta, na seção "As respostas".
  -- A seção vai do "## As respostas" até o próximo "## " (sem expressão gulosa, que pegaria as seções seguintes).
  IF strpos(E'\n' || v_arq, E'\n## As respostas') = 0 THEN v_respostas := NULL;
  ELSE v_respostas := split_part(split_part(E'\n' || v_arq, E'\n## As respostas', 2), E'\n## ', 1);
  END IF;
  IF v_respostas IS NULL THEN RETURN ml.api_resposta(400, '{"erro": "arquivo", "motivo": "sem_respostas"}'); END IF;
  v_assuntos := ARRAY(SELECT lower(btrim(m[1])) FROM regexp_matches(v_respostas, '(?:^|\n)### ([^\n]+)', 'g') m);
  v_ids := ARRAY(SELECT m[1] FROM regexp_matches(v_respostas, '(?:^|\n)- id: (R-[0-9]{3,4})\s*(?=\n|$)', 'g') m);
  IF cardinality(v_assuntos) <> (SELECT count(DISTINCT x) FROM unnest(v_assuntos) x) THEN
    RETURN ml.api_resposta(400, '{"erro": "arquivo", "motivo": "assunto_repetido"}');
  END IF;
  IF cardinality(v_ids) <> cardinality(v_assuntos) OR cardinality(v_ids) <> (SELECT count(DISTINCT x) FROM unnest(v_ids) x) THEN
    RETURN ml.api_resposta(400, '{"erro": "arquivo", "motivo": "id_faltando_ou_repetido"}');
  END IF;
  -- Os textos aprovados e os fatos do negócio (DEC-577): o que não passa recusa a publicação inteira, e a versão de antes segue valendo.
  v_erro := ml.erro_nos_textos(p_corpo->'textos', p_corpo->'precos');
  IF v_erro IS NOT NULL THEN RETURN ml.api_resposta(400, v_erro); END IF;
  v_erro := ml.erro_nos_fatos(p_corpo->'fatos', p_corpo->'precos');
  IF v_erro IS NOT NULL THEN RETURN ml.api_resposta(400, v_erro); END IF;
  -- A marca inteira de uma vez; a anterior fica (sem valer) para o "desfaz".
  UPDATE ml.conhecimento SET atual = false WHERE marca = v_marca AND atual;
  INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas, textos, fatos)
  VALUES (v_marca, p_corpo->>'commit', v_arq, p_corpo->'precos', cardinality(v_assuntos), p_corpo->'textos', p_corpo->'fatos');
  -- Ficam as 5 últimas versões de cada marca.
  DELETE FROM ml.conhecimento c WHERE c.marca = v_marca AND c.id NOT IN (
    SELECT x.id FROM ml.conhecimento x WHERE x.marca = v_marca ORDER BY x.id DESC LIMIT 5);
  RETURN ml.api_resposta(200, jsonb_build_object('publicado', true, 'respostas', cardinality(v_assuntos))
    || CASE WHEN p_corpo ? 'textos' THEN jsonb_build_object('textos', jsonb_array_length(p_corpo->'textos')) ELSE '{}' END
    || CASE WHEN p_corpo ? 'fatos' THEN jsonb_build_object('fatos', (SELECT count(*) FROM jsonb_object_keys(p_corpo->'fatos'))) ELSE '{}' END);
END
$fn$;
COMMENT ON FUNCTION ml.api_publicar_conhecimento(text, jsonb, integer) IS 'A porta do conhecimento (o 91; DEC-256): confere o arquivo, os preços e, se vierem, os textos aprovados e os fatos (DEC-577), e troca a versão da marca inteira de uma vez.';
REVOKE ALL ON FUNCTION ml.api_publicar_conhecimento(text, jsonb, integer) FROM PUBLIC;
