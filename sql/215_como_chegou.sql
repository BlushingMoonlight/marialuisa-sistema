-- 215_como_chegou.sql — Como a pessoa chegou até a gente, pela boca dela (seção 3.23 do docs/fluxo/negocios.md;
-- DEC-453, DEC-454; trava 135).
-- Quem usa: o 21 (a "Ler o contexto" pergunta se a IA anota ou pergunta nesta resposta; a "Gravar a resposta" grava o
-- que a IA devolveu), o Projeto e a consulta livre (a ml.como_chegou_do_contato, as duas fontes lado a lado) e os
-- resumos (a ml.como_chegou_do_dia e a ml.como_chegou_da_semana), quando o PR de cada um as ligar.
-- Os touch points rxsync.como_chegou e avx.como_chegou nascem desligados e não construídos (trava 87): desligado, a
-- ml.como_chegou_da_conversa devolve NULL, a IA não recebe nada e nenhuma função grava.
-- Apaga dado: só a fonte dita, que sai com o contato (ON DELETE CASCADE), no esquecer e no "pare" (os gatilhos abaixo).
-- Pode rodar de novo: sim (IF NOT EXISTS, CREATE OR REPLACE, ON CONFLICT DO NOTHING, DROP TRIGGER IF EXISTS).
-- O que é:
-- - os touch points rxsync.como_chegou e avx.como_chegou (desligados, não construídos);
-- - ml.fonte_declarada: uma linha por contato (o contato já é a pessoa numa marca), só a chave da lista fechada, o
--   "como" e as horas; nunca a frase da pessoa (LGPD, art. 6º, III);
-- - ml.como_chegou_chaves: a lista fechada (DEC-453);
-- - ml.como_chegou_da_conversa: se esta resposta anota (a pessoa pode dizer sozinha, ou responder à pergunta) e se
--   pergunta (uma vez, nunca antes da 2ª mensagem da pessoa, só nos papéis 2 e 3 que vieram sozinhos);
-- - ml.como_chegou_gravar: confere de novo e grava; a chave que não é da lista não grava (dado de terceiro, trava 23);
-- - ml.como_chegou_do_contato, ml.como_chegou_do_dia e ml.como_chegou_da_semana: as leituras, só chaves e números.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. Os touch points, desligados e não construídos (trava 87) ----------
INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, ordem)
VALUES ('rxsync.como_chegou', 'rxsync', 'perguntar ao lead do site como ele chegou até a gente e gravar só a chave (seção 3.23, DEC-453)', false, false, 95),
       ('avx.como_chegou', 'avx', 'perguntar a quem veio pelo site como chegou até a gente e gravar só a chave (seção 3.23, DEC-453)', false, false, 96)
ON CONFLICT (nome) DO NOTHING;

-- ---------- 2. A lista fechada (DEC-453) ----------
CREATE OR REPLACE FUNCTION ml.como_chegou_chaves()
RETURNS text[]
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ARRAY['google', 'outro_buscador', 'chatgpt', 'claude', 'gemini', 'outra_ia', 'instagram', 'facebook', 'youtube',
               'linkedin', 'tiktok', 'indicacao', 'internet', 'prospeccao', 'outra', 'nao_lembra']::text[];
$fn$;
COMMENT ON FUNCTION ml.como_chegou_chaves() IS 'A lista fechada das fontes ditas (seção 3.23.4, DEC-453). A "prospeccao" só entra sem perguntar.';
REVOKE ALL ON FUNCTION ml.como_chegou_chaves() FROM PUBLIC;

-- ---------- 3. A tabela ----------
CREATE TABLE IF NOT EXISTS ml.fonte_declarada (
  contato_id    bigint      PRIMARY KEY REFERENCES ml.contatos ON DELETE CASCADE,
  marca         text        NOT NULL REFERENCES ml.marcas CHECK (marca IN ('rxsync', 'avx')),
  fonte         text        CHECK (fonte = ANY (ml.como_chegou_chaves())),
  como          text        NOT NULL CHECK (como IN ('perguntou', 'disse_sozinha', 'sem_resposta', 'sem_perguntar')),
  perguntada_em timestamptz,
  respondida_em timestamptz,
  criada_em     timestamptz NOT NULL DEFAULT now(),
  CHECK (como <> 'disse_sozinha' OR fonte IS NOT NULL),
  CHECK (como <> 'sem_resposta' OR fonte IS NULL),
  CHECK (fonte IS DISTINCT FROM 'prospeccao' OR como = 'sem_perguntar')
);
CREATE INDEX IF NOT EXISTS fonte_declarada_quando ON ml.fonte_declarada (marca, criada_em);
COMMENT ON TABLE  ml.fonte_declarada IS 'Como a pessoa disse que chegou (seção 3.23, DEC-453, trava 135): uma linha por contato (a pessoa numa marca), só a chave da lista fechada; nunca a frase. Sai com o contato, no esquecer e no "pare".';
COMMENT ON COLUMN ml.fonte_declarada.contato_id IS 'O contato (a pessoa numa marca).';
COMMENT ON COLUMN ml.fonte_declarada.marca IS 'rxsync ou avx.';
COMMENT ON COLUMN ml.fonte_declarada.fonte IS 'A chave da lista fechada (ml.como_chegou_chaves); vazia enquanto não respondeu ou sem resposta.';
COMMENT ON COLUMN ml.fonte_declarada.como IS 'perguntou (ela perguntou; com a fonte, respondeu), disse_sozinha, sem_resposta (perguntada, não respondeu) ou sem_perguntar (a prospecção e a indicação do Jean).';
COMMENT ON COLUMN ml.fonte_declarada.perguntada_em IS 'Quando a pergunta foi na resposta dela.';
COMMENT ON COLUMN ml.fonte_declarada.respondida_em IS 'Quando a fonte foi gravada.';
COMMENT ON COLUMN ml.fonte_declarada.criada_em IS 'Quando a linha nasceu.';
REVOKE ALL ON ml.fonte_declarada FROM PUBLIC;

-- O esquecer que deixa o contato até o agradecimento sair (o sql/191) também leva a fonte dita.
CREATE OR REPLACE FUNCTION ml.como_chegou_esquecer()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  DELETE FROM ml.fonte_declarada WHERE contato_id = NEW.id;
  RETURN NEW;
END;
$fn$;
REVOKE ALL ON FUNCTION ml.como_chegou_esquecer() FROM PUBLIC;
DROP TRIGGER IF EXISTS como_chegou_esquecer ON ml.contatos;
CREATE TRIGGER como_chegou_esquecer AFTER UPDATE OF esquecido_em ON ml.contatos
  FOR EACH ROW WHEN (NEW.esquecido_em IS NOT NULL AND OLD.esquecido_em IS NULL) EXECUTE FUNCTION ml.como_chegou_esquecer();

-- O "pare" (como o crm_pare, trava 49, e o apelido_apagar, trava 65): a fonte dita dos contatos daquele número sai.
CREATE OR REPLACE FUNCTION ml.como_chegou_pare()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  DELETE FROM ml.fonte_declarada f USING ml.contatos k WHERE f.contato_id = k.id AND k.numero_hmac = NEW.numero_hmac;
  RETURN NEW;
END;
$fn$;
REVOKE ALL ON FUNCTION ml.como_chegou_pare() FROM PUBLIC;
DROP TRIGGER IF EXISTS como_chegou_pare ON ml.bloqueios;
CREATE TRIGGER como_chegou_pare AFTER INSERT ON ml.bloqueios FOR EACH ROW EXECUTE FUNCTION ml.como_chegou_pare();

-- ---------- 4. O momento (seção 3.23.2 e 3.23.3) ----------
-- Devolve NULL (nada a fazer) ou {"marca", "anotar", "perguntar", "esperando"}: anotar = a IA devolve a chave se a
-- pessoa disse como chegou; perguntar = a IA pode fazer a pergunta no fim desta resposta; esperando = a pergunta já foi
-- e esta é a resposta da pessoa. Só os papéis 2 e 3 da RXSync e da AVX que vieram sozinhos (o site, o pedido de
-- demonstração ou quem escreveu ao número dela); nunca o cliente, a prospecção, a indicação do Jean nem o contato
-- importado. Perguntar só da 2ª mensagem da pessoa em diante (nunca na primeira resposta dela).
CREATE OR REPLACE FUNCTION ml.como_chegou_da_conversa(p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; f ml.fonte_declarada; v_entradas integer;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR k.esquecido_em IS NOT NULL OR NOT k.ativo OR k.marca IS NULL OR k.marca NOT IN ('rxsync', 'avx') THEN RETURN NULL; END IF;
  IF NOT ml.touch_point_ligado(k.marca || '.como_chegou') THEN RETURN NULL; END IF;
  IF k.papel_negocio IS DISTINCT FROM 2 AND k.papel_negocio IS DISTINCT FROM 3 THEN RETURN NULL; END IF;
  IF k.origem NOT IN ('site', 'pedido_demonstracao', 'procurou_o_jean') THEN RETURN NULL; END IF;
  -- O contato antigo da AVX importado não conversa (DEC-331): o site precisa de uma origem que não seja a importação.
  IF k.origem = 'site' AND NOT EXISTS (SELECT 1 FROM ml.origens_do_contato o WHERE o.contato_id = k.id
                                       AND o.evento IS DISTINCT FROM 'contato.importacao') THEN RETURN NULL; END IF;
  SELECT * INTO f FROM ml.fonte_declarada WHERE contato_id = k.id;
  IF FOUND THEN
    IF f.como = 'perguntou' AND f.fonte IS NULL THEN
      RETURN jsonb_build_object('marca', k.marca, 'anotar', true, 'perguntar', false, 'esperando', true);
    END IF;
    RETURN NULL;  -- uma vez por pessoa e marca, para sempre
  END IF;
  SELECT count(*) INTO v_entradas FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada';
  RETURN jsonb_build_object('marca', k.marca, 'anotar', true, 'perguntar', v_entradas >= 2, 'esperando', false);
END;
$fn$;
COMMENT ON FUNCTION ml.como_chegou_da_conversa(bigint) IS 'Workflow 21 ("Ler o contexto"): com o <marca>.como_chegou ligado, se a IA anota a fonte dita e se pode perguntar nesta resposta (seção 3.23, DEC-453, trava 135). NULL = nada.';
REVOKE ALL ON FUNCTION ml.como_chegou_da_conversa(bigint) FROM PUBLIC;

-- ---------- 5. A gravação ----------
-- p_campos: {"fonte": "<chave>", "perguntou": true|false}, o que a IA devolveu: dado, nunca ordem (trava 23). Só na
-- resposta a uma mensagem da pessoa (p_mensagem não vazio). A chave fora da lista (ou a "prospeccao") não grava.
CREATE OR REPLACE FUNCTION ml.como_chegou_gravar(p_contato bigint, p_mensagem bigint, p_campos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  e jsonb; v_fonte text; v_perguntou boolean;
BEGIN
  IF p_mensagem IS NULL OR p_campos IS NULL OR jsonb_typeof(p_campos) <> 'object' THEN RETURN NULL; END IF;
  IF NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.id = p_mensagem AND m.contato_id = p_contato AND m.direcao = 'entrada') THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'nao_e_resposta');
  END IF;
  e := ml.como_chegou_da_conversa(p_contato);
  IF e IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale'); END IF;
  v_fonte := lower(btrim(COALESCE(p_campos->>'fonte', '')));
  IF v_fonte = '' OR v_fonte = 'prospeccao' OR NOT (v_fonte = ANY (ml.como_chegou_chaves())) THEN v_fonte := NULL; END IF;
  v_perguntou := (p_campos->>'perguntou') = 'true';
  IF (e->>'esperando')::boolean THEN
    -- A resposta à pergunta: a chave, ou "sem resposta" (não insiste).
    IF v_fonte IS NOT NULL THEN
      UPDATE ml.fonte_declarada SET fonte = v_fonte, respondida_em = now() WHERE contato_id = p_contato AND fonte IS NULL;
      RETURN jsonb_build_object('ok', true, 'gravou', 'respondeu');
    END IF;
    UPDATE ml.fonte_declarada SET como = 'sem_resposta' WHERE contato_id = p_contato AND fonte IS NULL AND como = 'perguntou';
    RETURN jsonb_build_object('ok', true, 'gravou', 'sem_resposta');
  END IF;
  IF v_fonte IS NOT NULL THEN
    INSERT INTO ml.fonte_declarada (contato_id, marca, fonte, como, respondida_em)
    VALUES (p_contato, e->>'marca', v_fonte, 'disse_sozinha', now()) ON CONFLICT (contato_id) DO NOTHING;
    RETURN jsonb_build_object('ok', true, 'gravou', 'disse_sozinha');
  END IF;
  IF v_perguntou AND (e->>'perguntar')::boolean THEN
    INSERT INTO ml.fonte_declarada (contato_id, marca, como, perguntada_em)
    VALUES (p_contato, e->>'marca', 'perguntou', now()) ON CONFLICT (contato_id) DO NOTHING;
    RETURN jsonb_build_object('ok', true, 'gravou', 'perguntada');
  END IF;
  RETURN jsonb_build_object('ok', true, 'gravou', 'nada');
END;
$fn$;
COMMENT ON FUNCTION ml.como_chegou_gravar(bigint, bigint, jsonb) IS 'Workflow 21 ("Gravar a resposta"): confere de novo pela ml.como_chegou_da_conversa e grava só a chave da lista fechada; a fora da lista não grava (seção 3.23, DEC-453, trava 135).';
REVOKE ALL ON FUNCTION ml.como_chegou_gravar(bigint, bigint, jsonb) FROM PUBLIC;

-- ---------- 6. As leituras (só chaves e números) ----------
-- A chave do link, pela utm gravada no site (para pôr ao lado da dita); NULL quando o link não diz.
CREATE OR REPLACE FUNCTION ml.como_chegou_do_link(p_contato bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN u ~ 'chatgpt|openai' THEN 'chatgpt' WHEN u ~ 'claude' THEN 'claude' WHEN u ~ 'gemini' THEN 'gemini'
    WHEN u ~ 'perplexity|copilot' THEN 'outra_ia' WHEN u ~ 'google' THEN 'google' WHEN u ~ 'bing|duckduckgo' THEN 'outro_buscador'
    WHEN u ~ 'instagram' THEN 'instagram' WHEN u ~ 'facebook|fb\.' THEN 'facebook' WHEN u ~ 'youtube' THEN 'youtube'
    WHEN u ~ 'linkedin' THEN 'linkedin' WHEN u ~ 'tiktok' THEN 'tiktok' END
  FROM (SELECT lower(o.utm) AS u FROM ml.origens_do_contato o
        WHERE o.contato_id = p_contato AND o.utm IS NOT NULL ORDER BY o.em LIMIT 1) x;
$fn$;
COMMENT ON FUNCTION ml.como_chegou_do_link(bigint) IS 'A fonte pelo link (a primeira utm gravada do contato), na mesma lista da fonte dita, para comparar (seção 3.23.5).';
REVOKE ALL ON FUNCTION ml.como_chegou_do_link(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.como_chegou_do_contato(p_contato bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('link', ml.como_chegou_do_link(p_contato), 'disse', f.fonte, 'como', f.como)
  FROM ml.contatos k LEFT JOIN ml.fonte_declarada f ON f.contato_id = k.id
  WHERE k.id = p_contato AND (f.contato_id IS NOT NULL OR ml.como_chegou_do_link(p_contato) IS NOT NULL);
$fn$;
COMMENT ON FUNCTION ml.como_chegou_do_contato(bigint) IS 'O CRM: as duas fontes lado a lado (o link e o que a pessoa disse), só chaves (seção 3.23.5).';
REVOKE ALL ON FUNCTION ml.como_chegou_do_contato(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.como_chegou_do_dia(p_dia date)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH dia AS (SELECT (p_dia::timestamp AT TIME ZONE 'America/Sao_Paulo') AS de,
                      ((p_dia + 1)::timestamp AT TIME ZONE 'America/Sao_Paulo') AS ate),
  c AS (SELECT f.marca, f.fonte, count(*) AS n FROM ml.fonte_declarada f, dia d
        WHERE f.fonte IS NOT NULL AND f.como <> 'sem_perguntar' AND f.respondida_em >= d.de AND f.respondida_em < d.ate
        GROUP BY 1, 2)
  SELECT COALESCE(jsonb_object_agg(m.marca, m.o), '{}'::jsonb)
  FROM (SELECT c.marca, jsonb_object_agg(c.fonte, c.n) AS o FROM c GROUP BY c.marca) m;
$fn$;
COMMENT ON FUNCTION ml.como_chegou_do_dia(date) IS 'O resumo do dia: por marca, quantos disseram cada fonte hoje (seção 3.23.5). Só números.';
REVOKE ALL ON FUNCTION ml.como_chegou_do_dia(date) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.como_chegou_da_semana(p_dia date)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH sem AS (SELECT ((p_dia - 6)::timestamp AT TIME ZONE 'America/Sao_Paulo') AS de,
                      ((p_dia + 1)::timestamp AT TIME ZONE 'America/Sao_Paulo') AS ate),
  f AS (SELECT f.marca, f.fonte, ml.como_chegou_do_link(f.contato_id) AS link FROM ml.fonte_declarada f, sem s
        WHERE f.fonte IS NOT NULL AND f.como <> 'sem_perguntar' AND f.respondida_em >= s.de AND f.respondida_em < s.ate)
  SELECT COALESCE(jsonb_object_agg(x.marca, x.o), '{}'::jsonb) FROM (
    SELECT f.marca, jsonb_build_object(
      'fontes', (SELECT jsonb_object_agg(g.fonte, g.n) FROM (SELECT f2.fonte, count(*) AS n FROM f f2 WHERE f2.marca = f.marca GROUP BY 1) g),
      'total', count(*),
      'bate', count(*) FILTER (WHERE f.link IS NOT NULL AND f.link = f.fonte),
      'nao_bate', count(*) FILTER (WHERE f.link IS NOT NULL AND f.link <> f.fonte),
      'outra_por_cento', round(100.0 * count(*) FILTER (WHERE f.fonte = 'outra') / count(*)),
      'rever_lista', count(*) FILTER (WHERE f.fonte = 'outra') * 10 > count(*)) AS o
    FROM f GROUP BY f.marca) x;
$fn$;
COMMENT ON FUNCTION ml.como_chegou_da_semana(date) IS 'O resumo da semana: por marca, a contagem por fonte dita, quantas batem com o link e quantas não batem, e a fatia de "outra" (acima de 10%, rever a lista) (seção 3.23.5). Só números.';
REVOKE ALL ON FUNCTION ml.como_chegou_da_semana(date) FROM PUBLIC;
