-- 188_consulta_livre_conferir.sql — A consulta livre, passo 1 (continuação): a conferência, os limites, o registro e o
-- dicionário das visões (DEC-404, DEC-409, DEC-410; travas 120, 121, 123 e 124; docs/fluxo/conversa.md, seções 3.1 a 3.4).
-- O que é: o que o n8n chama antes e depois de rodar uma consulta do Jean como o ml_consulta, para a regra ficar no
--   banco e não no workflow: a ml.conferir_consulta (trava 123: um comando, SELECT ou WITH, só as visões do consulta, só
--   as funções da lista, sem comentário nem ponto e vírgula a mais; recusa set_config, lo_* e pg_*), a ml.pode_consultar
--   (o geral.consulta_livre ligado e o limite de 30 por hora, trava 121), a ml.anotar_consulta (o registro: a pergunta, a
--   consulta, o tempo, as linhas e se passou do limite, nunca o resultado; sai em 30 dias) e a ml.dicionario_consulta (o
--   que a IA recebe: as visões, o que cada uma quer dizer e as colunas, lidos do próprio banco; nunca os dados). Repete
--   as permissões do ml_consulta do sql/187, para elas entrarem em produção quando o usuário já existir.
-- Quem usa: ainda ninguém. Depois, só a ferramenta "Consultar os dados" do 18 e do 17 (trava 124), que vem no PR seguinte,
--   com a credencial do n8n pelo ml_consulta. O geral.consulta_livre continua desligado e não construído (trava 87).
-- Pode rodar de novo: sim. CREATE TABLE IF NOT EXISTS, CREATE OR REPLACE FUNCTION e GRANT.
-- Apaga dado: só o registro da própria consulta livre com mais de 30 dias (docs/fluxo/conversa.md, seção 3.1, item 9).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- O registro de cada consulta livre: nunca o resultado (docs/fluxo/conversa.md, seção 3.1, item 9).
CREATE TABLE IF NOT EXISTS ml.consultas_livres (
  id bigserial PRIMARY KEY,
  de text NOT NULL CHECK (de IN ('projeto', 'whatsapp')),
  pergunta text,
  consulta text,
  ok boolean NOT NULL,
  motivo text,
  ms integer,
  linhas integer,
  cortou boolean NOT NULL DEFAULT false,
  criada_em timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE ml.consultas_livres IS 'O registro da consulta livre do Jean (DEC-404; trava 121): a pergunta, a consulta, o tempo e as linhas, nunca o resultado. Sai em 30 dias.';
COMMENT ON COLUMN ml.consultas_livres.id IS 'O número do registro.';
COMMENT ON COLUMN ml.consultas_livres.de IS 'De onde veio a pergunta: projeto (o 18) ou whatsapp (o 17). A consulta livre só existe nos dois (trava 124).';
COMMENT ON COLUMN ml.consultas_livres.pergunta IS 'A pergunta do Jean, como ele escreveu (só o texto dele; nunca texto de terceiro).';
COMMENT ON COLUMN ml.consultas_livres.consulta IS 'A consulta que a IA escreveu, como chegou à conferência.';
COMMENT ON COLUMN ml.consultas_livres.ok IS 'Se rodou e voltou resultado; falso quando a conferência recusou, o limite segurou ou o banco deu erro.';
COMMENT ON COLUMN ml.consultas_livres.motivo IS 'Por que não rodou (o motivo da conferência, o limite ou o tipo do erro); vazio quando rodou.';
COMMENT ON COLUMN ml.consultas_livres.ms IS 'Quanto tempo a consulta levou, em milissegundos.';
COMMENT ON COLUMN ml.consultas_livres.linhas IS 'Quantas linhas voltaram, antes do corte de 200.';
COMMENT ON COLUMN ml.consultas_livres.cortou IS 'Se passou do limite de 200 linhas ou de 64 KB e foi cortada (trava 121).';
COMMENT ON COLUMN ml.consultas_livres.criada_em IS 'Quando a consulta foi pedida; conta para o limite de 30 por hora.';
CREATE INDEX IF NOT EXISTS consultas_livres_criada_em ON ml.consultas_livres (criada_em);

-- Se o nome (esquema.visão) é uma das visões do esquema consulta.
CREATE OR REPLACE FUNCTION ml.e_visao_da_consulta(p_nome text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p_nome ~ '^consulta\.[a-z_][a-z0-9_]*$' AND EXISTS (
    SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'consulta' AND c.relkind = 'v' AND c.relname = split_part(p_nome, '.', 2));
$fn$;
COMMENT ON FUNCTION ml.e_visao_da_consulta(text) IS 'Se o nome é consulta.<visão> de uma visão que existe (a conferência da trava 123).';

-- A conferência da trava 123, antes de rodar. É a segunda linha de defesa: a trava de verdade é a permissão do
-- ml_consulta (trava 120), que segura mesmo que a conferência deixe passar. Devolve a consulta limpa (sem os espaços
-- das pontas e sem o ponto e vírgula do fim), para o n8n rodar exatamente o que passou.
CREATE OR REPLACE FUNCTION ml.conferir_consulta(p_consulta text)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  q text := btrim(COALESCE(p_consulta, ''), E' \t\r\n');
  s text;          -- a consulta sem o conteúdo dos textos entre aspas simples, em minúsculas
  ctes text[];
  m text[];
  nome text;
  parte text;
  funcoes constant text[] := ARRAY['count', 'sum', 'avg', 'min', 'max', 'date_trunc', 'extract', 'now', 'coalesce'];
  -- As palavras do SQL que vêm antes de um parêntese sem ser função.
  palavras constant text[] := ARRAY['select', 'from', 'join', 'in', 'exists', 'as', 'and', 'or', 'not', 'on',
                                    'filter', 'where', 'having', 'by', 'then', 'else', 'when', 'all', 'distinct',
                                    'union', 'intersect', 'except', 'recursive', 'with', 'is', 'case', 'any'];
  proibidas constant text[] := ARRAY['insert', 'update', 'delete', 'merge', 'truncate', 'drop', 'alter', 'create',
                                     'grant', 'revoke', 'copy', 'call', 'do', 'execute', 'set', 'reset', 'lock',
                                     'listen', 'notify', 'vacuum', 'analyze', 'refresh', 'into', 'prepare',
                                     'deallocate', 'discard', 'comment', 'security', 'lateral', 'tablesample'];
BEGIN
  IF q = '' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'a consulta veio vazia'); END IF;
  q := regexp_replace(q, '\s*;\s*$', '');
  IF length(q) > 8000 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'a consulta passou de 8000 caracteres'); END IF;
  IF position(';' IN q) > 0 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'mais de um comando (ponto e vírgula no meio)'); END IF;
  IF q ~ '--' OR q ~ '/\*' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'comentário na consulta'); END IF;
  IF q ~ '[$\\"]' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'cifrão, barra invertida ou aspas duplas na consulta'); END IF;

  -- Os textos entre aspas simples (datas, marcas, estados) viram vazios antes de olhar os nomes.
  s := lower(regexp_replace(q, '''([^'']|'''')*''', '''''', 'g'));
  IF position('''' IN replace(s, '''''', '')) > 0 THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'aspas simples sem fechar');
  END IF;
  IF s !~ '^(select|with)\M' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'a consulta não começa com SELECT ou WITH'); END IF;

  FOREACH nome IN ARRAY proibidas LOOP
    IF s ~ ('\m' || nome || '\M') THEN
      RETURN jsonb_build_object('ok', false, 'motivo', format('a palavra %s não cabe numa consulta só de leitura', upper(nome)));
    END IF;
  END LOOP;
  IF s ~ '\mfor\s+(update|share|no\s+key|key)\M' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'a consulta pede trava de linha (FOR UPDATE ou FOR SHARE)');
  END IF;
  IF s ~ '\mpg_' OR s ~ '\mlo_' OR s ~ '\minformation_schema\M' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'a consulta cita o catálogo do banco ou função de sistema (pg_, lo_, information_schema)');
  END IF;
  IF s ~ '::\s*reg' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'conversão para tipo do catálogo (reg...)'); END IF;
  IF s ~ '\m(ml|public)\s*\.' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'a consulta cita tabela fora do esquema consulta'); END IF;

  -- Só as funções da lista (contar, somar, média, mínimo, máximo, cortar a data, extrair parte da data, agora, coalescer).
  FOR m IN SELECT regexp_matches(s, '([a-z_][a-z0-9_]*)\s*\(', 'g') LOOP
    IF NOT (m[1] = ANY (funcoes) OR m[1] = ANY (palavras)) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', format('a função %s não está na lista da consulta livre', m[1]));
    END IF;
  END LOOP;

  -- Só as visões do consulta (ou o nome de um WITH da própria consulta) depois de JOIN e em cada pedaço da lista do
  -- FROM, separado por vírgula; o FROM de dentro do extract não é tabela.
  ctes := ARRAY(SELECT x[1] FROM regexp_matches(s, '([a-z_][a-z0-9_]*)\s+as\s*\(', 'g') AS x);
  s := regexp_replace(s, '\mextract\s*\(\s*[a-z_]+\s+from\M', 'extract(', 'g');
  FOR m IN SELECT regexp_matches(s, '\mjoin\s+([a-z_][a-z0-9_]*(\s*\.\s*[a-z_][a-z0-9_]*)?|\()', 'g') LOOP
    nome := regexp_replace(m[1], '\s', '', 'g');
    IF nome <> '(' AND NOT nome = ANY (ctes) AND NOT ml.e_visao_da_consulta(nome) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', format('%s não é uma das visões do consulta', nome));
    END IF;
  END LOOP;
  FOR m IN SELECT regexp_matches(regexp_replace(s, '[()]|\m(where|group|order|having|limit|offset|join|left|right|inner|full|cross|on|union|intersect|except|window|select)\M', '§', 'g'),
                                 '\mfrom\s+([^§]*)', 'g') LOOP
    FOREACH parte IN ARRAY string_to_array(m[1], ',') LOOP
      nome := (regexp_split_to_array(regexp_replace(btrim(parte, E' \t\r\n'), '\s*\.\s*', '.', 'g'), '\s+'))[1];
      CONTINUE WHEN nome = '';
      IF NOT nome = ANY (ctes) AND NOT ml.e_visao_da_consulta(nome) THEN
        RETURN jsonb_build_object('ok', false, 'motivo', format('%s não é uma das visões do consulta', nome));
      END IF;
    END LOOP;
  END LOOP;

  RETURN jsonb_build_object('ok', true, 'consulta', q);
END
$fn$;
COMMENT ON FUNCTION ml.conferir_consulta(text) IS 'A conferência da consulta livre antes de rodar (trava 123): um comando, SELECT ou WITH, só as visões do consulta, só as funções da lista, sem comentário nem ponto e vírgula a mais; recusa set_config, lo_* e pg_*. A permissão do ml_consulta (trava 120) segura mesmo assim. Devolve {ok, consulta} ou {ok: false, motivo}.';

-- Antes de rodar: o geral.consulta_livre ligado (trava 87) e no máximo 30 consultas na última hora (trava 121).
CREATE OR REPLACE FUNCTION ml.pode_consultar()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN NOT ml.touch_point_ligado('geral.consulta_livre')
      THEN jsonb_build_object('ok', false, 'motivo', 'desligada')
    WHEN (SELECT count(*) FROM ml.consultas_livres WHERE criada_em > now() - interval '1 hour') >= 30
      THEN jsonb_build_object('ok', false, 'motivo', 'limite de 30 consultas por hora')
    ELSE jsonb_build_object('ok', true)
  END;
$fn$;
COMMENT ON FUNCTION ml.pode_consultar() IS 'Se a consulta livre pode rodar agora: o geral.consulta_livre ligado (trava 87) e menos de 30 consultas na última hora (trava 121, DEC-409).';

-- O registro de cada consulta, rodada ou recusada; nunca o resultado. Tira, no mesmo passo, o que passou de 30 dias.
CREATE OR REPLACE FUNCTION ml.anotar_consulta(p_de text, p_pergunta text, p_consulta text, p_ok boolean,
                                              p_motivo text, p_ms integer, p_linhas integer, p_cortou boolean)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v bigint;
BEGIN
  DELETE FROM ml.consultas_livres WHERE criada_em < now() - interval '30 days';
  INSERT INTO ml.consultas_livres (de, pergunta, consulta, ok, motivo, ms, linhas, cortou)
  VALUES (p_de, left(p_pergunta, 2000), left(p_consulta, 8000), COALESCE(p_ok, false), left(p_motivo, 300),
          p_ms, p_linhas, COALESCE(p_cortou, false))
  RETURNING id INTO v;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_consulta(text, text, text, boolean, text, integer, integer, boolean) IS 'Anota uma consulta livre (a pergunta, a consulta, o tempo, as linhas e se cortou; nunca o resultado) e tira o registro com mais de 30 dias (DEC-404; trava 121).';

-- O dicionário que a IA recebe: as visões do consulta, o que cada uma quer dizer (o comentário da visão, do sql/187) e
-- as colunas com o tipo, lidos do próprio banco; nunca os dados (docs/fluxo/conversa.md, seção 3.1, item 2).
CREATE OR REPLACE FUNCTION ml.dicionario_consulta()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'visao', 'consulta.' || c.relname,
           'o_que', obj_description(c.oid, 'pg_class'),
           'colunas', (SELECT jsonb_agg(jsonb_build_object('nome', a.attname, 'tipo', format_type(a.atttypid, a.atttypmod))
                                        ORDER BY a.attnum)
                       FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped))
         ORDER BY c.relname), '[]'::jsonb)
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'consulta' AND c.relkind = 'v';
$fn$;
COMMENT ON FUNCTION ml.dicionario_consulta() IS 'O dicionário das visões da consulta livre para a IA: o nome, o que cada uma quer dizer e as colunas com o tipo, lidos do banco; nunca os dados (DEC-404).';

-- As permissões do ml_consulta, as mesmas do sql/187: entram em produção quando o usuário já existe (o Jean o cria à mão,
-- docs/fluxo/conversa.md, "Como ligar"). Ele não ganha nenhuma das funções daqui nem a tabela do registro: quem as chama
-- é o ml_n8n (trava 120).
DO $g$
DECLARE v text;
BEGIN
  REVOKE ALL ON ml.consultas_livres FROM PUBLIC;
  REVOKE EXECUTE ON FUNCTION ml.e_visao_da_consulta(text), ml.conferir_consulta(text), ml.pode_consultar(),
    ml.anotar_consulta(text, text, text, boolean, text, integer, integer, boolean), ml.dicionario_consulta() FROM PUBLIC;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ml_consulta') THEN
    EXECUTE format('GRANT CONNECT ON DATABASE %I TO ml_consulta', current_database());
    EXECUTE 'REVOKE ALL ON SCHEMA ml FROM ml_consulta';
    EXECUTE 'REVOKE ALL ON SCHEMA public FROM ml_consulta';
    EXECUTE 'GRANT USAGE ON SCHEMA consulta TO ml_consulta';
    FOR v IN SELECT c.relname FROM pg_class c JOIN pg_namespace s ON s.oid = c.relnamespace
             WHERE s.nspname = 'consulta' AND c.relkind = 'v' LOOP
      EXECUTE format('REVOKE ALL ON consulta.%I FROM PUBLIC', v);
      EXECUTE format('GRANT SELECT ON consulta.%I TO ml_consulta', v);
    END LOOP;
  END IF;
END
$g$;
