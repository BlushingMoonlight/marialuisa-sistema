-- 188_consulta_livre_conferir.sql — A consulta livre, passo 1 (continuação): a conferência, os limites, o registro e o
-- dicionário das visões (DEC-404, DEC-409; travas 120, 121, 123 e 124; docs/fluxo/conversa.md, seções 3.1 a 3.4).
-- O que é: o que o n8n chama antes e depois de rodar uma consulta do Jean como o ml_consulta (a regra fica no banco):
--   a ml.conferir_consulta (trava 123), a ml.pode_consultar (o geral.consulta_livre ligado e até 30 por hora, contadas
--   com pg_advisory_xact_lock; já abre a linha do registro), a ml.anotar_consulta (o registro, nunca o resultado; os
--   números de 8 dígitos ou mais mascarados) e a ml.dicionario_consulta (as visões e as colunas, nunca os dados). O
--   registro guarda até 30 dias (a ml.limpar_diario do 02, de novo aqui) e sai antes a pedido (a ml.esquecer_contato,
--   de novo aqui, tira as linhas que citam o nome do contato). Repete as permissões do ml_consulta do sql/187.
-- Quem usa: a ferramenta "Consultar os dados" do 18 e do 17 (trava 124), no PR seguinte; o geral.consulta_livre continua
--   desligado e não construído (trava 87). A ml.limpar_diario segue no 02 e a ml.esquecer_contato no 54 e no 93.
-- Pode rodar de novo: sim. CREATE TABLE IF NOT EXISTS, CREATE OR REPLACE FUNCTION e GRANT.
-- Apaga dado: só o registro da própria consulta livre, com mais de 30 dias ou que cita o contato esquecido
--   (docs/fluxo/conversa.md, seção 3.1, item 9).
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
COMMENT ON TABLE ml.consultas_livres IS 'O registro da consulta livre do Jean (DEC-404; trava 121): a pergunta, a consulta, o tempo e as linhas, nunca o resultado; os números de 8 dígitos ou mais mascarados. Guarda até 30 dias (a limpeza de todo dia) e sai antes a pedido (o esquecer de um contato tira as linhas que citam o nome dele).';
COMMENT ON COLUMN ml.consultas_livres.id IS 'O número do registro.';
COMMENT ON COLUMN ml.consultas_livres.de IS 'De onde veio a pergunta: projeto (o 18) ou whatsapp (o 17). A consulta livre só existe nos dois (trava 124).';
COMMENT ON COLUMN ml.consultas_livres.pergunta IS 'A pergunta do Jean, como ele escreveu (só o texto dele; nunca texto de terceiro), com os números de 8 dígitos ou mais trocados por ########.';
COMMENT ON COLUMN ml.consultas_livres.consulta IS 'A consulta que a IA escreveu, como chegou à conferência, com os números de 8 dígitos ou mais trocados por ########; vazia enquanto roda.';
COMMENT ON COLUMN ml.consultas_livres.ok IS 'Se rodou e voltou resultado; falso quando a conferência recusou, o limite segurou ou o banco deu erro.';
COMMENT ON COLUMN ml.consultas_livres.motivo IS 'Por que não rodou (o motivo da conferência ou o tipo do erro); rodando enquanto a ml.anotar_consulta não completa a linha; vazio quando rodou.';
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
  t text[];
  n integer;
  k integer;
  j integer;
  p integer;
  rec boolean := false;
  cte_nomes text[] := '{}';
  cte_fim integer[] := '{}';
  m text[];
  nome text;
  tok text;
  estado text[];
  funcoes constant text[] := ARRAY['count', 'sum', 'avg', 'min', 'max', 'date_trunc', 'extract', 'now', 'coalesce'];
  -- As palavras do SQL que vêm antes de um parêntese sem ser função.
  palavras constant text[] := ARRAY['select', 'from', 'join', 'in', 'exists', 'as', 'and', 'or', 'not', 'on',
                                    'filter', 'where', 'having', 'by', 'then', 'else', 'when', 'all', 'distinct',
                                    'union', 'intersect', 'except', 'recursive', 'with', 'is', 'case', 'any', 'using'];
  proibidas constant text[] := ARRAY['insert', 'update', 'delete', 'merge', 'truncate', 'drop', 'alter', 'create',
                                     'grant', 'revoke', 'copy', 'call', 'do', 'execute', 'set', 'reset', 'lock',
                                     'listen', 'notify', 'vacuum', 'analyze', 'refresh', 'into', 'prepare',
                                     'deallocate', 'discard', 'comment', 'security', 'lateral', 'tablesample',
                                     'table'];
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
  IF s ~ '\mreg[a-z]*\M' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'tipo do catálogo (reg...) na consulta'); END IF;
  IF position('&' IN s) > 0 OR s ~ '\m[eu]''''' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'texto com escape (E''...'' ou U&''...'') na consulta');
  END IF;
  IF s ~ '\m(ml|public)\s*\.' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'a consulta cita tabela fora do esquema consulta'); END IF;

  -- Só as funções da lista (contar, somar, média, mínimo, máximo, cortar a data, extrair parte da data, agora,
  -- coalescer), sempre sem esquema na frente: nome.nome( não passa.
  s := regexp_replace(s, '\s*\.\s*', '.', 'g');
  FOR m IN SELECT regexp_matches(s, '([a-z_][a-z0-9_.]*)\s*\(', 'g') LOOP
    IF position('.' IN m[1]) > 0 THEN
      RETURN jsonb_build_object('ok', false, 'motivo', format('a função %s tem esquema na frente', m[1]));
    END IF;
    IF NOT (m[1] = ANY (funcoes) OR m[1] = ANY (palavras)) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', format('a função %s não está na lista da consulta livre', m[1]));
    END IF;
  END LOOP;

  -- Só as visões do consulta (ou o nome de um WITH do começo da consulta) como tabela: depois do FROM, do JOIN e de cada
  -- vírgula da lista do FROM, também a que vem depois de um JOIN ... ON. Percorre as palavras guardando o estado de cada
  -- nível de parênteses; o FROM de dentro do extract e o do IS DISTINCT FROM não são tabela.
  s := regexp_replace(s, '\mextract\s*\(\s*[a-z_]+\s+from\M', 'extract(', 'g');
  s := regexp_replace(s, '\mdistinct\s+from\M', 'distinct', 'g');
  t := ARRAY(SELECT x[1] FROM regexp_matches(s, '[a-z_][a-z0-9_.]*|[(),]', 'g') AS x);
  n := cardinality(t);
  -- O WITH só no começo da consulta: nome AS (consulta), separados por vírgula, e depois o SELECT. O nome vale depois do
  -- fim da própria definição (no RECURSIVE, desde o começo dela), e só para esta consulta: WITH no meio é recusado.
  IF t[1] = 'with' THEN
    k := 2;
    IF t[k] = 'recursive' THEN rec := true; k := 3; END IF;
    LOOP
      IF t[k] IS NULL OR t[k] !~ '^[a-z_][a-z0-9_]*$' OR t[k + 1] IS DISTINCT FROM 'as' OR t[k + 2] IS DISTINCT FROM '(' THEN
        RETURN jsonb_build_object('ok', false, 'motivo', 'o WITH só aceita nome AS (consulta)');
      END IF;
      j := k + 2; p := 0;
      LOOP
        EXIT WHEN j > n;
        p := p + CASE t[j] WHEN '(' THEN 1 WHEN ')' THEN -1 ELSE 0 END;
        EXIT WHEN p = 0;
        j := j + 1;
      END LOOP;
      IF j > n THEN RETURN jsonb_build_object('ok', false, 'motivo', 'parêntese sem fechar no WITH'); END IF;
      cte_nomes := cte_nomes || t[k];
      cte_fim := cte_fim || CASE WHEN rec THEN 0 ELSE j END;
      k := j + 1;
      EXIT WHEN t[k] IS DISTINCT FROM ',';
      k := k + 1;
    END LOOP;
    IF t[k] IS DISTINCT FROM 'select' THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'depois do WITH vem o SELECT');
    END IF;
  END IF;

  estado := ARRAY['nada'];
  FOR k IN 1 .. n LOOP
    tok := t[k];
    IF tok = 'with' AND k > 1 THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'o WITH só no começo da consulta');
    ELSIF tok = '(' THEN
      IF estado[cardinality(estado)] = 'tabela' THEN
        IF t[k + 1] IS DISTINCT FROM 'select' THEN
          RETURN jsonb_build_object('ok', false, 'motivo', 'parêntese no FROM ou no JOIN só com SELECT (sem JOIN entre parênteses)');
        END IF;
        estado[cardinality(estado)] := 'lista';
      END IF;
      estado := estado || 'nada'::text;
    ELSIF tok = ')' THEN
      IF cardinality(estado) > 1 THEN estado := estado[1:cardinality(estado) - 1]; END IF;
    ELSIF estado[cardinality(estado)] = 'tabela' THEN
      IF NOT ml.e_visao_da_consulta(tok)
         AND NOT EXISTS (SELECT 1 FROM unnest(cte_nomes, cte_fim) AS c(nome, fim) WHERE c.nome = tok AND c.fim < k) THEN
        RETURN jsonb_build_object('ok', false, 'motivo', format('%s não é uma das visões do consulta', tok));
      END IF;
      estado[cardinality(estado)] := 'lista';
    ELSIF tok IN ('from', 'join') THEN
      estado[cardinality(estado)] := 'tabela';
    ELSIF tok = ',' AND estado[cardinality(estado)] = 'lista' THEN
      estado[cardinality(estado)] := 'tabela';
    ELSIF tok IN ('where', 'group', 'order', 'having', 'limit', 'offset', 'union', 'intersect', 'except', 'window',
                  'select', 'fetch') THEN
      estado[cardinality(estado)] := 'nada';
    END IF;
  END LOOP;
  IF estado[cardinality(estado)] = 'tabela' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'falta a visão depois do FROM ou do JOIN');
  END IF;

  RETURN jsonb_build_object('ok', true, 'consulta', q);
END
$fn$;
COMMENT ON FUNCTION ml.conferir_consulta(text) IS 'A conferência da consulta livre antes de rodar (trava 123): um comando, SELECT ou WITH (o WITH só no começo), só as visões do consulta, sem JOIN entre parênteses, só as funções da lista, sem comentário nem ponto e vírgula a mais; recusa set_config, lo_* e pg_*. A permissão do ml_consulta (trava 120) segura mesmo assim. Devolve {ok, consulta} ou {ok: false, motivo}.';

-- Os números longos (8 dígitos ou mais: telefone, CPF, CNPJ, conta), também com espaço, hífen, ponto ou parênteses no
-- meio, viram "########" antes de gravar a pergunta, a consulta e o motivo no registro, para o dado de terceiro não
-- ficar guardado ali (trava 121).
CREATE OR REPLACE FUNCTION ml.mascarar_digitos(p text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT regexp_replace(p, '[0-9](?:[ .()-]{0,3}[0-9]){7,}', '########', 'g');
$fn$;
COMMENT ON FUNCTION ml.mascarar_digitos(text) IS 'Troca cada sequência de 8 dígitos ou mais, também com espaço, hífen, ponto ou parênteses no meio, por ######## (o registro da consulta livre não guarda número de telefone, CPF, CNPJ nem conta; trava 121).';

-- Antes de rodar: o geral.consulta_livre ligado (trava 87) e no máximo 30 consultas na última hora (trava 121). A conta
-- e a anotação da consulta que vai rodar acontecem com a trava pg_advisory_xact_lock, uma de cada vez: duas perguntas ao
-- mesmo tempo com 29 na hora não passam de 30. A linha fica no registro desde já ("rodando"), e a ml.anotar_consulta
-- completa a mesma linha depois.
CREATE OR REPLACE FUNCTION ml.pode_consultar(p_de text, p_pergunta text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v bigint;
BEGIN
  IF NOT ml.touch_point_ligado('geral.consulta_livre') THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'desligada');
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('ml.consultas_livres'));
  IF (SELECT count(*) FROM ml.consultas_livres WHERE criada_em > now() - interval '1 hour') >= 30 THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'limite de 30 consultas por hora');
  END IF;
  INSERT INTO ml.consultas_livres (de, pergunta, ok, motivo)
  VALUES (p_de, left(ml.mascarar_digitos(p_pergunta), 2000), false, 'rodando')
  RETURNING id INTO v;
  RETURN jsonb_build_object('ok', true, 'id', v);
END
$fn$;
COMMENT ON FUNCTION ml.pode_consultar(text, text) IS 'Se a consulta livre pode rodar agora: o geral.consulta_livre ligado (trava 87) e menos de 30 consultas na última hora (trava 121, DEC-409), contadas com pg_advisory_xact_lock, uma de cada vez. Quando pode, já anota a linha do registro ("rodando") e devolve {ok, id}.';

-- O registro de cada consulta, rodada ou recusada; nunca o resultado. Completa a linha que a ml.pode_consultar abriu,
-- com os números longos mascarados. O que passa de 30 dias sai na limpeza de todo dia (a ml.limpar_diario, do 02).
CREATE OR REPLACE FUNCTION ml.anotar_consulta(p_id bigint, p_consulta text, p_ok boolean, p_motivo text, p_ms integer,
                                              p_linhas integer, p_cortou boolean)
RETURNS bigint
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  UPDATE ml.consultas_livres
  SET consulta = left(ml.mascarar_digitos(p_consulta), 8000), ok = COALESCE(p_ok, false),
      motivo = left(ml.mascarar_digitos(p_motivo), 300),
      ms = p_ms, linhas = p_linhas, cortou = COALESCE(p_cortou, false)
  WHERE id = p_id
  RETURNING id;
$fn$;
COMMENT ON FUNCTION ml.anotar_consulta(bigint, text, boolean, text, integer, integer, boolean) IS 'Completa a linha do registro da consulta livre que a ml.pode_consultar abriu: a consulta (números longos mascarados), se rodou, o motivo, o tempo, as linhas e se cortou; nunca o resultado (DEC-404; trava 121).';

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

-- A limpeza do 02, todo dia (a ml.limpar_diario do sql/076, com o mesmo texto): agora tira também o registro da
-- consulta livre com mais de 30 dias, mesmo sem consulta nova (trava 121).
CREATE OR REPLACE FUNCTION ml.limpar_diario()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n_linhas integer; n_dias integer; n_textos integer; n_recusadas integer; n_consultas integer;
BEGIN
  DELETE FROM ml.diario WHERE em < now() - interval '6 months';
  GET DIAGNOSTICS n_linhas = ROW_COUNT;
  DELETE FROM ml.diario_dias WHERE dia < ((now() - interval '6 months') AT TIME ZONE 'America/Sao_Paulo')::date;
  GET DIAGNOSTICS n_dias = ROW_COUNT;
  UPDATE ml.escaladas SET frase_pessoa = NULL, texto_retido = NULL
  WHERE criada_em < now() - interval '6 months' AND (frase_pessoa IS NOT NULL OR texto_retido IS NOT NULL);
  GET DIAGNOSTICS n_textos = ROW_COUNT;
  UPDATE ml.respostas_oficiais SET pergunta = NULL WHERE criada_em < now() - interval '6 months' AND pergunta IS NOT NULL;
  DELETE FROM ml.respostas_oficiais WHERE estado = 'recusada' AND criada_em < now() - interval '90 days';
  GET DIAGNOSTICS n_recusadas = ROW_COUNT;
  DELETE FROM ml.consultas_livres WHERE criada_em < now() - interval '30 days';
  GET DIAGNOSTICS n_consultas = ROW_COUNT;
  RETURN jsonb_build_object('linhas', n_linhas, 'dias', n_dias, 'textos_das_escaladas', n_textos, 'recusadas', n_recusadas,
                            'consultas_livres', n_consultas);
END
$fn$;
COMMENT ON FUNCTION ml.limpar_diario() IS 'Workflow 02, todo dia: o diário e os totais por dia guardam 6 meses; os totais por mês ficam (DEC-217); a frase da pessoa, o texto retido e a pergunta "pra todos" saem em 6 meses, e a resposta recusada em 90 dias (DEC-259); o registro da consulta livre sai em 30 dias (trava 121).';
REVOKE ALL ON FUNCTION ml.limpar_diario() FROM PUBLIC;

-- O "esquecer" (a ml.esquecer_contato do sql/172, com o mesmo texto) tira também o registro da consulta livre que cita o
-- nome do contato esquecido, na pergunta ou na consulta (trava 121): o registro guarda até 30 dias e sai antes a pedido.
CREATE OR REPLACE FUNCTION ml.esquecer_contato(p_contato bigint, p_nao_responder boolean, p_agradecer boolean, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; v jsonb; v_ids bigint[]; v_missoes bigint[]; v_lids text[]; v_lote bigint; v_final text; v_lista boolean := false;
BEGIN
  v := ml.ver_esquecer(p_contato);
  IF NOT (v->>'ok')::boolean THEN RETURN ml.recusar_comando('esquecer', NULL, v->>'motivo'); END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  v_ids := ARRAY(SELECT x.id FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.esquecido_em IS NULL ORDER BY x.id);
  -- Fica só o número embaralhado (e o resumo do e-mail), para a importação dos contatos antigos da AVX nunca trazer a
  -- pessoa de volta (DEC-331): de todas as marcas no "esquecer" do Jean; só da marca que pediu quando vem do
  -- pessoa.esquecer de um negócio (a ml.api_esquecer_pessoa marca isso na transação).
  INSERT INTO ml.esquecidos (numero_hmac, marca)
  SELECT DISTINCT h, COALESCE(NULLIF(current_setting('ml.esquecer_marca', true), ''), 'todas') FROM unnest(ARRAY[k.numero_hmac]
    || ARRAY(SELECT ml.marca_do_email(x.email) FROM ml.contatos x WHERE x.id = ANY (v_ids) AND x.email IS NOT NULL)) h
  ON CONFLICT DO NOTHING;
  v_missoes := ARRAY(SELECT DISTINCT x.missao_id FROM ml.contatos x WHERE x.id = ANY (v_ids));
  v_lids := ARRAY(SELECT x.lid_hmac FROM ml.contatos x WHERE x.id = ANY (v_ids) AND x.lid_hmac IS NOT NULL);
  v_final := NULLIF(right(regexp_replace(COALESCE(k.numero, ''), '\D', '', 'g'), 4), '');
  -- O parecer que cita a pessoa sai inteiro (o texto pode ter o nome e o que ela disse); o Jean pode pedir outro.
  UPDATE ml.pareceres p SET citacoes = '[]', texto = 'Parecer apagado porque o Jean pediu para esquecer um contato desta missão (DEC-142).'
  WHERE EXISTS (SELECT 1 FROM jsonb_array_elements(p.citacoes) e
                WHERE (e->>'contato_id') ~ '^[0-9]{1,18}$' AND (e->>'contato_id')::bigint = ANY (v_ids));
  -- O registro da consulta livre que cita o nome da pessoa (na pergunta do Jean ou na consulta) sai junto (trava 121).
  DELETE FROM ml.consultas_livres c
  WHERE EXISTS (SELECT 1 FROM (SELECT x.nome FROM ml.contatos x WHERE x.id = ANY (v_ids)
                              UNION SELECT p.nome FROM ml.pessoas p WHERE p.numero_hmac = k.numero_hmac OR p.lid_hmac = ANY (v_lids)) n
                WHERE NULLIF(btrim(n.nome), '') IS NOT NULL
                  AND (position(lower(btrim(n.nome)) IN lower(COALESCE(c.pergunta, ''))) > 0
                       OR position(lower(btrim(n.nome)) IN lower(COALESCE(c.consulta, ''))) > 0));
  -- As conversas, o combinado, os recados, as fichas e o teto, de todas as missões com o mesmo número; as mensagens de
  -- fora do mesmo número (que já não têm texto) e o que ele escreveu num grupo.
  DELETE FROM ml.mensagens WHERE contato_id = ANY (v_ids) OR (contato_id IS NULL AND numero_hmac = k.numero_hmac)
    OR (direcao = 'entrada' AND numero_hmac = k.numero_hmac);
  DELETE FROM ml.campos_extraidos WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.recados WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.fichas_passagem WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.tetos_avisados WHERE contato_id = ANY (v_ids);
  DELETE FROM ml.sem_numero_avisados WHERE lid_hmac = ANY (v_lids);
  -- O CRM da pessoa (a pessoa, as relações, a linha do tempo) sai junto (DEC-142, DEC-181).
  DELETE FROM ml.pessoas WHERE numero_hmac = k.numero_hmac OR lid_hmac = ANY (v_lids);
  -- A ordem de esquecer usada não guarda mais nada da pessoa (o agradecimento, o final do número): só "feito".
  UPDATE ml.ordens_pendentes SET campos = '{"feito": true}'
  WHERE comando = 'esquecer' AND (campos->>'contato_id') ~ '^[0-9]{1,18}$' AND (campos->>'contato_id')::bigint = ANY (v_ids);
  IF p_agradecer THEN
    -- Fica só o contato (o número, sem o resto), fora das conversas, até o agradecimento sair; a limpeza o apaga.
    DELETE FROM ml.contatos WHERE id = ANY (v_ids) AND id <> k.id;
    UPDATE ml.contatos SET ativo = false, apagado_em = now(), esquecido_em = now(), nome = 'esquecido a pedido do Jean',
      horario_atendimento = NULL, negocio_interesse = NULL WHERE id = k.id;
    INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em)
    VALUES (k.missao_id, 'agradecimento', true, now()) RETURNING id INTO v_lote;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
    VALUES (k.id, k.numero_hmac, v_lote, 'saida', p_mensagem, 'texto', 'na_fila');
  ELSE
    DELETE FROM ml.contatos WHERE id = ANY (v_ids);
  END IF;
  -- A missão que ficou sem ninguém termina, fora a secretária e a permanente da marca (DEC-387), que nunca encerram.
  UPDATE ml.missoes mi SET estado = 'encerrada', encerrada_em = now()
  WHERE mi.id = ANY (v_missoes) AND mi.papel <> 'secretaria' AND NOT mi.permanente AND mi.estado <> 'encerrada'
    AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.missao_id = mi.id AND x.esquecido_em IS NULL);
  IF p_nao_responder AND v_final IS NOT NULL THEN
    INSERT INTO ml.nao_responder (numero_hmac, final_numero, rotulo) VALUES (k.numero_hmac, v_final, 'esquecido a pedido')
    ON CONFLICT (numero_hmac) DO NOTHING;
    v_lista := true;
  END IF;
  PERFORM ml.anotar_comando('esquecer', NULL, true, NULL);
  RETURN jsonb_build_object('ok', true, 'apagados', v - 'ok' - 'nome' - 'contato_id' - 'tipo', 'nao_responder', v_lista, 'agradecer', p_agradecer);
END
$fn$;
COMMENT ON FUNCTION ml.esquecer_contato(bigint, boolean, boolean, text) IS 'O "esquecer" (DEC-142): apaga as conversas e os dados da pessoa em todas as missões com o mesmo número, e o CRM dela, menos as travas (o bloqueio, a lista do não, os números vistos); só pela ml.esquecer (DEC-170, DEC-181); fica só o número embaralhado em ml.esquecidos, para a importação da AVX recusar (DEC-331). A permanente da marca não encerra quando fica vazia (DEC-387). O registro da consulta livre que cita o nome da pessoa sai junto (trava 121).';
REVOKE ALL ON FUNCTION ml.esquecer_contato(bigint, boolean, boolean, text) FROM PUBLIC;

-- As permissões do ml_consulta, as mesmas do sql/187: entram em produção quando o usuário já existe (o Jean o cria à mão,
-- docs/fluxo/conversa.md, "Como ligar"). Ele não ganha nenhuma das funções daqui nem a tabela do registro: quem as chama
-- é o ml_n8n (trava 120).
DO $g$
DECLARE v text;
BEGIN
  REVOKE ALL ON ml.consultas_livres FROM PUBLIC;
  REVOKE EXECUTE ON FUNCTION ml.e_visao_da_consulta(text), ml.conferir_consulta(text), ml.pode_consultar(text, text),
    ml.anotar_consulta(bigint, text, boolean, text, integer, integer, boolean), ml.dicionario_consulta(),
    ml.mascarar_digitos(text) FROM PUBLIC;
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
