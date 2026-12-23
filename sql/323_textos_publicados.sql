-- 323_textos_publicados.sql — Os textos aprovados da RXSync saem da versão que ela publicou, e não mais de uma cópia aqui (DEC-579;
-- travas 151, 163, 164 e 165; ADR 0026 do saas-standards).
-- Quem usa: o 93 (a ml.montar_texto_fixo), o 78, o 74, o 76 e o 83 (a ml.abertura_vale) e o 91.
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: não. Nada sai, nada entra na fila, nada é solto e nada liga.
-- Só entra com os 12 textos já publicados pela RXSync: se um faltar ou tiver um byte diferente do de hoje, este arquivo falha inteiro e
-- tudo segue como está.
-- O que é:
--   1. ml.texto_publicado: o texto do momento, na versão que vale, com o preço da tabela no lugar do marcador; vazio, se não houver.
--   2. A conferência byte a byte com os de hoje, antes de trocar.
--   3. A ml.texto_aprovado_do_momento e a ml.oferta_direta_texto leem dela. Sem o texto, nada sai: a vez acaba com "sem_texto", e a
--      abertura do nicho não vale.
--   4. O 91 recusa a versão da RXSync sem um dos 12 momentos.
-- Função recriada a partir da última versão: api_publicar_conhecimento (321).
-- Sai de propósito: texto_aprovado_do_momento — os textos vêm da publicação.
-- Sai de propósito: oferta_direta_texto — os textos vêm da publicação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O texto da versão que vale ----------
CREATE OR REPLACE FUNCTION ml.texto_publicado(p_marca text, p_momento text)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.conhecimento; v text; p record;
BEGIN
  SELECT * INTO c FROM ml.conhecimento x WHERE x.marca = p_marca AND x.atual;
  IF NOT FOUND THEN RETURN NULL; END IF;
  SELECT x->>'texto' INTO v FROM jsonb_array_elements(COALESCE(c.textos, '[]')) x WHERE x->>'momento' = p_momento;
  FOR p IN SELECT e.key, e.value FROM jsonb_each(c.precos) e WHERE jsonb_typeof(e.value) = 'number' LOOP
    v := replace(v, '{{preco:' || p.key || '}}', ml.preco_em_reais((p.value #>> '{}')::numeric));
  END LOOP;
  -- Sobrou marcador de preço: não é um texto que se manda.
  RETURN CASE WHEN v ~ '[{}]' THEN NULL ELSE v END;
END
$fn$;
COMMENT ON FUNCTION ml.texto_publicado(text, text) IS 'O texto aprovado de um momento, como o negócio publicou na versão que vale, com o preço da tabela (DEC-579). Vazio: não há, e nada sai.';
REVOKE ALL ON FUNCTION ml.texto_publicado(text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.momentos_da_marca(p_marca text)
RETURNS text[]
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE p_marca WHEN 'rxsync' THEN ARRAY['mini_teste', 'cadastro_parado', 'conta_sem_whatsapp', 'conta_3_dia', 'conta_7_dia', 'link_1_dia', 'link_3_dia',
    'link_7_dia', 'abertura', 'teste_acabando', 'oferta_direta_a', 'oferta_direta_b'] ELSE '{}' END;
$fn$;
COMMENT ON FUNCTION ml.momentos_da_marca(text) IS 'Os momentos cujo texto ela lê do que o negócio publicou (DEC-579).';
REVOKE ALL ON FUNCTION ml.momentos_da_marca(text) FROM PUBLIC;

-- ---------- 2. Byte a byte com os de hoje, antes de trocar ----------
DO $do$
DECLARE m text; v_hoje text; v_novo text; v_ruins text[] := '{}';
BEGIN
  -- O banco de teste nasce sem publicação e sem ninguém. O de verdade, com contatos e sem a publicação, para aqui: a troca deixaria tudo vazio.
  IF NOT EXISTS (SELECT 1 FROM ml.conhecimento WHERE marca = 'rxsync' AND atual) AND NOT EXISTS (SELECT 1 FROM ml.contatos) THEN
    RAISE NOTICE 'sem o conhecimento da RXSync: nada a comparar'; RETURN;
  END IF;
  FOREACH m IN ARRAY ml.momentos_da_marca('rxsync') LOOP
    v_hoje := CASE WHEN m LIKE 'oferta\_direta\__' THEN ml.oferta_direta_texto(right(m, 1)) ELSE ml.texto_aprovado_do_momento(m) END;
    v_novo := ml.texto_publicado('rxsync', m);
    IF v_novo IS NULL OR v_hoje IS NULL OR convert_to(v_novo, 'UTF8') <> convert_to(v_hoje, 'UTF8') THEN v_ruins := v_ruins || m; END IF;
  END LOOP;
  IF cardinality(v_ruins) > 0 THEN
    RAISE EXCEPTION 'os textos publicados pela RXSync não são os de hoje, byte a byte: %. Nada mudou.', array_to_string(v_ruins, ', ');
  END IF;
END
$do$;

-- ---------- 3. A troca da origem ----------
CREATE OR REPLACE FUNCTION ml.texto_aprovado_do_momento(p_momento text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.texto_publicado('rxsync', p_momento);
$fn$;
COMMENT ON FUNCTION ml.texto_aprovado_do_momento(text) IS 'O texto que o Jean aprovou para cada momento, com o [nome] e a [data], como a RXSync publicou (DEC-531, DEC-579, trava 163). Muda só por PR no repositório dela.';
REVOKE ALL ON FUNCTION ml.texto_aprovado_do_momento(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.oferta_direta_texto(p_versao text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_versao IN ('a', 'b') THEN ml.texto_publicado('rxsync', 'oferta_direta_' || p_versao) END;
$fn$;
COMMENT ON FUNCTION ml.oferta_direta_texto(text) IS 'A abertura por oferta direta da RXSync, a A ou a B, como o Jean aprovou e ela publicou (DEC-516, DEC-579, trava 151). Um balão só.';
REVOKE ALL ON FUNCTION ml.oferta_direta_texto(text) FROM PUBLIC;
-- O corpo destas duas não muda; elas passam a depender do que está publicado.
ALTER FUNCTION ml.oferta_direta(text) STABLE;
ALTER FUNCTION ml.abertura_vale(text) STABLE;

-- ---------- 4. A versão sem um dos textos não entra ----------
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
  -- Os momentos que ela já lê daqui (DEC-579): a versão sem um deles não entra, para nenhum texto sumir.
  SELECT m INTO v_marc FROM unnest(ml.momentos_da_marca(v_marca)) m
  WHERE NOT EXISTS (SELECT 1 FROM jsonb_array_elements(COALESCE(p_corpo->'textos', '[]')) x WHERE x->>'momento' = m) ORDER BY m LIMIT 1;
  IF v_marc IS NOT NULL THEN RETURN ml.api_resposta(400, jsonb_build_object('erro', 'textos', 'motivo', 'faltando', 'momento', v_marc)); END IF;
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
COMMENT ON FUNCTION ml.api_publicar_conhecimento(text, jsonb, integer) IS 'A porta do conhecimento (o 91; DEC-256): confere o arquivo, os preços, os textos aprovados e os fatos (DEC-577), recusa a versão sem um texto que ela usa (DEC-579) e troca a versão da marca inteira de uma vez.';
REVOKE ALL ON FUNCTION ml.api_publicar_conhecimento(text, jsonb, integer) FROM PUBLIC;
