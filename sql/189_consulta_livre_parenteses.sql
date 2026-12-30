-- 189_consulta_livre_parenteses.sql — A consulta livre, passo 1 (fim): os parênteses na conferência e o tipo próprio
-- da consulta na memória da conversa com o Jean (DEC-404, DEC-409; travas 100 e 123; docs/fluxo/conversa.md, seção 3.6).
-- O que é: a ml.conferir_consulta do sql/188 passa a recusar os parênteses desequilibrados, fora dos textos entre aspas
--   (a profundidade nunca abaixo de 0 e terminando em 0). Sem isso, uma consulta com ")" a mais fechava o envelope do
--   "Rodar a consulta" do 56 antes do LIMIT 201 e devolvia todas as linhas. E a memória da conversa com o Jean
--   (ml.conversa_jean, sql/117) ganha o tipo "consulta", para a resposta da consulta livre no 17 não ficar como "pesquisa";
--   como os outros tipos de fora da IA dos comandos, ela não leva o texto à IA que pode virar comando (trava 23). E o
--   touch point geral.consulta_livre passa a construído (a ferramenta saiu: o 56, o 18 e o 17), ainda desligado: só o
--   Jean o liga, depois do passo à mão da seção 3.7 (trava 87).
-- Quem usa: o "Pode consultar e conferir" do 56 (a conferência) e o "Anotar a mensagem ao Jean" do 17 (o tipo).
-- Pode rodar de novo: sim. CREATE OR REPLACE FUNCTION, DROP CONSTRAINT IF EXISTS e ADD CONSTRAINT, UPDATE só do que falta.
-- Apaga dado: não.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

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
  -- Os parênteses, fora dos textos entre aspas, fecham na ordem: a profundidade nunca fica abaixo de 0 e termina em 0.
  -- Sem isso, um ")" a mais fechava o envelope do "Rodar a consulta" do 56 antes do LIMIT 201 (sql/189).
  p := 0;
  FOR k IN 1 .. length(s) LOOP
    tok := substr(s, k, 1);
    IF tok = '(' THEN p := p + 1;
    ELSIF tok = ')' THEN p := p - 1;
      IF p < 0 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'parênteses desequilibrados (um fecha sem ter aberto)'); END IF;
    END IF;
  END LOOP;
  IF p <> 0 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'parênteses desequilibrados (algum ficou aberto)'); END IF;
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
COMMENT ON FUNCTION ml.conferir_consulta(text) IS 'A conferência da consulta livre antes de rodar (trava 123): um comando, SELECT ou WITH (o WITH só no começo), só as visões do consulta, sem JOIN entre parênteses, só as funções da lista, sem comentário nem ponto e vírgula a mais, com os parênteses equilibrados; recusa set_config, lo_* e pg_*. A permissão do ml_consulta (trava 120) segura mesmo assim. Devolve {ok, consulta} ou {ok: false, motivo}.';

REVOKE EXECUTE ON FUNCTION ml.conferir_consulta(text) FROM PUBLIC;

-- O tipo "consulta" na memória da conversa com o Jean (sql/117). Só a ordem e a resposta da IA dos comandos levam o
-- texto à IA que pode virar comando; a consulta, como a pesquisa e a leitura, leva só o tipo (trava 23).
ALTER TABLE ml.conversa_jean DROP CONSTRAINT IF EXISTS conversa_jean_tipo_check;
ALTER TABLE ml.conversa_jean ADD CONSTRAINT conversa_jean_tipo_check
  CHECK (tipo IN ('ordem', 'resposta', 'pode', 'leitura', 'crm', 'pesquisa', 'consulta', 'resultado', 'outra'));
COMMENT ON COLUMN ml.conversa_jean.tipo IS 'ordem (a do Jean); resposta (o que a IA dos comandos respondeu); pode, leitura, crm, pesquisa, consulta (a consulta livre), resultado ou outra (o que pode ter texto de terceiro).';

-- A ferramenta está construída (o 56, a "Consultar os dados" do 18 e o comando consultar do 17): o touch point passa a
-- construído e continua desligado; ligar é só do Jean (trava 87; docs/fluxo/conversa.md, seção 3.7).
UPDATE ml.touch_points SET construido = true WHERE nome = 'geral.consulta_livre' AND NOT construido;
