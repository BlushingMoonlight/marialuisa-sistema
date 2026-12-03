-- 053_crm_jean_conta.sql — O comando "atualizar o CRM": o Jean conta, ela anota.
--
-- Quem usa: o 60 (pelo Projeto e pelo 17), e o 02 (a limpeza, que já apaga as notas com a pessoa).
-- Pode rodar de novo: sim. CREATE TABLE IF NOT EXISTS, ADD COLUMN IF NOT EXISTS e CREATE OR REPLACE.
-- O que é: o comando 60 (DEC-185; docs/fluxo/crm.md, seção 6), o 11º da lista fechada do ADR 0009.
--   - Só anota, nunca manda mensagem a ninguém: a etapa, o próximo passo do Jean, a data da reunião, a nota, parar ou
--     voltar os retornos de uma pessoa, pausar ou voltar todos, e "as duas são a mesma empresa".
--   - Acha a pessoa pelo nome (da pessoa ou da empresa) e, se o Jean disser, pelo final do número ou pelo negócio. Com
--     nenhuma ou mais de uma, não grava: devolve as que achou, para ela perguntar qual. Nunca cria uma pessoa.
--   - As notas (ml.notas_pessoa): até 5 por pessoa, até 120 letras, sem dado sensível (o banco recusa a lista).
--   - A etapa dada pelo Jean fica com etapa_por = 'jean' (o ganho e a perda dele só mudam por frase dele, trava 51).
-- Apaga dado: só o que o Jean mandar (a nota mais antiga, quando chega a sexta; a empresa repetida, ao juntar).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. O que o Jean conta: o próximo passo e a reunião
-- ---------------------------------------------------------------------------------------------------------------

ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS proximo_passo text CHECK (length(proximo_passo) BETWEEN 1 AND 120);
ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS proximo_passo_em date;
ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS reuniao_em timestamptz;
COMMENT ON COLUMN ml.relacoes.proximo_passo IS 'O próximo passo do Jean, nas palavras dele, pelo comando 60 (DEC-185). Até 120 letras.';
COMMENT ON COLUMN ml.relacoes.proximo_passo_em IS 'Quando é o próximo passo, se o Jean disse.';
COMMENT ON COLUMN ml.relacoes.reuniao_em IS 'Quando é a reunião, se o Jean disse (a pergunta "a reunião aconteceu?" do 62 olha esta data).';

-- ---------------------------------------------------------------------------------------------------------------
-- 2. As notas sobre a pessoa (crm.md, seção 7)
-- ---------------------------------------------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS ml.notas_pessoa (
  id         bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  pessoa_id  bigint      NOT NULL REFERENCES ml.pessoas ON DELETE CASCADE,
  quem       text        NOT NULL CHECK (quem IN ('ela', 'jean')),
  texto      text        NOT NULL CHECK (length(texto) BETWEEN 1 AND 120),
  criada_em  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS notas_pessoa_pessoa ON ml.notas_pessoa (pessoa_id, criada_em);
COMMENT ON TABLE  ml.notas_pessoa IS 'Até 5 notas curtas por pessoa, sobre como falar com ela ("quem decide é o sócio"). Nunca dado sensível (ml.nota_sensivel). Saem com a pessoa (o pare, o esquecer, os 6 meses). A nota da IA é texto de terceiro e nunca vira instrução (trava 23).';
COMMENT ON COLUMN ml.notas_pessoa.id IS 'O número da nota.';
COMMENT ON COLUMN ml.notas_pessoa.pessoa_id IS 'A pessoa.';
COMMENT ON COLUMN ml.notas_pessoa.quem IS 'Quem escreveu: ela (a IA) ou o Jean.';
COMMENT ON COLUMN ml.notas_pessoa.texto IS 'A nota, até 120 letras.';
COMMENT ON COLUMN ml.notas_pessoa.criada_em IS 'Quando entrou.';

-- O texto sem acento e em minúsculas, para achar o nome e conferir as palavras.
CREATE OR REPLACE FUNCTION ml.texto_simples(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT btrim(regexp_replace(translate(lower(COALESCE(p_texto, '')), 'áàâãäéèêëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc'), '\s+', ' ', 'g'));
$fn$;
COMMENT ON FUNCTION ml.texto_simples(text) IS 'O texto sem acento, em minúsculas e com um espaço só entre as palavras.';
REVOKE ALL ON FUNCTION ml.texto_simples(text) FROM PUBLIC;

-- A lista fechada das palavras de dado sensível (LGPD, art. 5º, II, e a vida pessoal): a nota que tiver uma delas é
-- recusada. Começo de palavra ("doen" pega "doença" e "doente") ou a palavra inteira ("trans" não pega "transporte").
CREATE OR REPLACE FUNCTION ml.nota_sensivel(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.texto_simples(p_texto) ~ ('(^|[^a-z0-9])(doen|cancer|cirurgi|hospital|internac|covid|alzheimer|parkinson|autis|cadeirant|alcoolat|dependencia quimica|diabet|depress|ansiedad|remedio|gravid|gestant|deficien|'
           || 'psiquiatr|terapi|internad|falec|religi|igreja|evangelic|catolic|espirita|umbanda|candomble|judaic|'
           || 'muculman|politic|partido|eleic|eleitor|sexualid|homossex|heterossex|divorci|traic|biometr)')
      OR ml.texto_simples(p_texto) ~ ('(^|[^a-z0-9])(hiv|aids|morte|morreu|luto|ateu|ateia|judeu|judia|sexo|sexual|gay|lesbica|'
           || 'bissexual|trans|transgenero|namorado|namorada|namora|casamento|casado|casada|separado|separada|amante|'
           || 'filho|filha|filhos|filhas|esposa|marido|raca|racial|etnia|negro|negra|genetica|genetico|crime|preso|presa|'
           || 'lula|bolsonaro|petista|pt|psol|drogas|saude dele|saude dela|esta doente)([^a-z0-9]|$)');
$fn$;
COMMENT ON FUNCTION ml.nota_sensivel(text) IS 'Se a nota tem uma palavra da lista de dado sensível ou de vida pessoal (crm.md, seção 7; trava 53): saúde, religião, política, vida sexual, família, origem, biometria, processo. Começo de palavra ("doen") ou a palavra inteira ("trans", que não pega "transporte"). Na dúvida, recusa.';
REVOKE ALL ON FUNCTION ml.nota_sensivel(text) FROM PUBLIC;

-- A nota entra pela função, que confere o tamanho e as palavras e guarda só as 5 mais novas da pessoa.
CREATE OR REPLACE FUNCTION ml.anotar_nota(p_pessoa bigint, p_quem text, p_texto text)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v text := btrim(regexp_replace(COALESCE(p_texto, ''), '\s+', ' ', 'g'));
BEGIN
  IF v = '' THEN RETURN 'sem_nota'; END IF;
  IF length(v) > 120 THEN RETURN 'nota_longa'; END IF;
  IF ml.nota_sensivel(v) THEN RETURN 'nota_sensivel'; END IF;
  IF EXISTS (SELECT 1 FROM ml.notas_pessoa WHERE pessoa_id = p_pessoa AND ml.texto_simples(texto) = ml.texto_simples(v)) THEN
    RETURN 'ja_era';
  END IF;
  INSERT INTO ml.notas_pessoa (pessoa_id, quem, texto) VALUES (p_pessoa, p_quem, v);
  DELETE FROM ml.notas_pessoa WHERE pessoa_id = p_pessoa AND id NOT IN (
    SELECT id FROM ml.notas_pessoa WHERE pessoa_id = p_pessoa ORDER BY criada_em DESC, id DESC LIMIT 5);
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_nota(bigint, text, text) IS 'Grava a nota (até 120 letras, sem dado sensível, sem repetir) e deixa só as 5 mais novas da pessoa. Devolve o motivo da recusa, ja_era quando a nota já estava, ou nada.';
REVOKE ALL ON FUNCTION ml.anotar_nota(bigint, text, text) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. Achar a pessoa
-- ---------------------------------------------------------------------------------------------------------------

-- As pessoas com esse nome (no nome dela ou da empresa), e, se vierem, com esse final de número (de um contato dela)
-- e com uma relação nesse tipo. Até 6, as de conversa mais recente primeiro. O nome casa por palavras inteiras ("Aurora"
-- acha a "Clínica Aurora"; "Ana" não acha a "Mariana"): certo. Só sem nenhuma assim, vale o começo de palavra ("Auro"),
-- e aí nunca é certo: o comando pergunta qual, mesmo com uma só. Pelo final do número, é certo.
CREATE OR REPLACE FUNCTION ml.palavras(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ' ' || btrim(regexp_replace(ml.texto_simples(p_texto), '[^a-z0-9]+', ' ', 'g')) || ' ';
$fn$;
COMMENT ON FUNCTION ml.palavras(text) IS 'O texto só com letras e números, sem acento, entre espaços: para casar palavras inteiras.';
REVOKE ALL ON FUNCTION ml.palavras(text) FROM PUBLIC;

DROP FUNCTION IF EXISTS ml.achar_pessoas(text, text, text);
CREATE OR REPLACE FUNCTION ml.achar_pessoas(p_nome text, p_final text, p_tipo text)
RETURNS TABLE (id bigint, certo boolean)
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH q AS (SELECT ml.palavras(p_nome) AS n, COALESCE(p_final, '') ~ '^[0-9]{4}$' AS com_final),
  todas AS (
    SELECT p.id, p.ultima_conversa_em,
           CASE WHEN length(btrim(q.n)) < 3 THEN 2
                WHEN strpos(ml.palavras(p.nome), q.n) > 0 OR strpos(ml.palavras(e.nome), q.n) > 0 THEN 2
                WHEN strpos(ml.palavras(p.nome), ' ' || btrim(q.n)) > 0 OR strpos(ml.palavras(e.nome), ' ' || btrim(q.n)) > 0 THEN 1
                ELSE 0 END AS casa,
           q.com_final
    FROM q, ml.pessoas p LEFT JOIN ml.empresas e ON e.id = p.empresa_id
    WHERE (length(btrim(q.n)) >= 3 OR q.com_final)
      AND (NOT q.com_final OR EXISTS (SELECT 1 FROM ml.contatos k WHERE k.pessoa_id = p.id AND right(k.numero, 4) = p_final))
      AND (p_tipo IS NULL OR EXISTS (SELECT 1 FROM ml.relacoes r WHERE r.pessoa_id = p.id AND r.tipo = p_tipo))),
  melhor AS (SELECT max(casa) AS m FROM todas)
  SELECT t.id, (t.casa = 2 OR t.com_final) AS certo
  FROM todas t, melhor
  WHERE t.casa > 0 AND t.casa = melhor.m
  ORDER BY t.ultima_conversa_em DESC NULLS LAST, t.id DESC
  LIMIT 6;
$fn$;
COMMENT ON FUNCTION ml.achar_pessoas(text, text, text) IS 'Comando 60: as pessoas pelo nome (dela ou da empresa, sem acento, por palavras inteiras; o começo de palavra só sem nenhuma inteira, e nunca certo), pelo final do número e pelo tipo. Até 6.';
REVOKE ALL ON FUNCTION ml.achar_pessoas(text, text, text) FROM PUBLIC;

-- Quem achou, para ela perguntar qual: o nome, a empresa, o final de um número e as relações com a etapa. O nome e a
-- empresa podem ter vindo da pessoa ou da busca: texto de terceiro, só para o Jean ler (trava 23).
CREATE OR REPLACE FUNCTION ml.candidatos_crm(p_ids bigint[])
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'pessoa_id', p.id, 'nome', left(p.nome, 80), 'empresa', left(e.nome, 80),
           'final', (SELECT right(k.numero, 4) FROM ml.contatos k WHERE k.pessoa_id = p.id AND k.numero ~ '^[0-9]+$' ORDER BY k.id DESC LIMIT 1),
           'relacoes', (SELECT COALESCE(jsonb_agg(jsonb_build_object('tipo', t.nome, 'etapa', r.etapa) ORDER BY r.id), '[]')
                        FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo WHERE r.pessoa_id = p.id))
         ORDER BY array_position(p_ids, p.id)), '[]')
  FROM ml.pessoas p LEFT JOIN ml.empresas e ON e.id = p.empresa_id
  WHERE p.id = ANY (p_ids);
$fn$;
COMMENT ON FUNCTION ml.candidatos_crm(bigint[]) IS 'Comando 60: as pessoas achadas, para ela perguntar qual (nome, empresa, final, relações). Texto de terceiro.';
REVOKE ALL ON FUNCTION ml.candidatos_crm(bigint[]) FROM PUBLIC;

-- O tipo pelo que o Jean disse: o negócio (avx, rxsync), a chave do tipo ou "fornecedor".
CREATE OR REPLACE FUNCTION ml.tipo_pelo_nome(p_negocio text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT t.chave FROM ml.tipos_crm t
  WHERE NULLIF(ml.texto_simples(p_negocio), '') IN (t.chave, t.negocio, ml.texto_simples(t.nome))
  LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.tipo_pelo_nome(text) IS 'Comando 60: o tipo do CRM pelo negócio, pela chave ou pelo nome.';
REVOKE ALL ON FUNCTION ml.tipo_pelo_nome(text) FROM PUBLIC;

-- A data que o Jean deu: AAAA-MM-DD, ou AAAA-MM-DD HH:MM (no horário de Brasília). Fora do formato, nada.
CREATE OR REPLACE FUNCTION ml.data_do_jean(p_texto text)
RETURNS timestamptz
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v text := btrim(COALESCE(p_texto, ''));
BEGIN
  IF v ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
    RETURN (v::date + time '10:00') AT TIME ZONE 'America/Sao_Paulo';
  ELSIF v ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}[ T][0-9]{2}:[0-9]{2}$' THEN
    RETURN replace(v, 'T', ' ')::timestamp AT TIME ZONE 'America/Sao_Paulo';
  END IF;
  RETURN NULL;
EXCEPTION WHEN others THEN
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.data_do_jean(text) IS 'Comando 60: a data (AAAA-MM-DD, às 10h) ou a data e a hora (AAAA-MM-DD HH:MM) no horário de Brasília.';
REVOKE ALL ON FUNCTION ml.data_do_jean(text) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. O comando 60
-- ---------------------------------------------------------------------------------------------------------------

-- p_pedido: {acao, pessoa (o nome), final (opcional, 4 dígitos), negocio (opcional), pessoa_id (opcional, quando o
--   Jean escolheu entre as que ela achou), etapa, motivo, data, passo, nota, outra (o nome da outra pessoa, em
--   mesma_empresa), outra_id, outra_final}.
-- Ações: etapa, proximo_passo, nota, parar_retornos, voltar_retornos, pausar_todos, voltar_todos, mesma_empresa.
-- Devolve {ok, motivo, acao, candidatos (quando não sabe qual), pessoa (o nome achado), tipo, etapa}.
CREATE OR REPLACE FUNCTION ml.comando_atualizar_crm(p_pedido jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_acao   text := lower(btrim(COALESCE(p_pedido->>'acao', '')));
  v_tipo   text;
  v_ids    bigint[];
  v_pes    ml.pessoas;
  v_outra  ml.pessoas;
  r        ml.relacoes;
  v_etapa  text;
  v_motivo text;
  v_data   timestamptz;
  v_txt    text;
  v_rec    text;
  v_emp    bigint;
  v_vel    bigint;
  v_lista  text[];
  v_falta  text;
  v_n      integer;
  v_certo  boolean;
  v_dtxt   text;
  -- Acha uma pessoa pelo id que o Jean escolheu ou pelo nome e o final; devolve os ids achados.
BEGIN
  IF v_acao NOT IN ('etapa', 'proximo_passo', 'nota', 'parar_retornos', 'voltar_retornos', 'pausar_todos', 'voltar_todos',
                    'mesma_empresa') THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'acao_invalida');
  END IF;

  -- Todos os retornos param ou voltam (DEC-185): sem pessoa.
  IF v_acao IN ('pausar_todos', 'voltar_todos') THEN
    UPDATE ml.estado_geral SET retornos_pausados = (v_acao = 'pausar_todos');
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao);
  END IF;

  -- O tipo, se o Jean disse o negócio.
  IF NULLIF(btrim(COALESCE(p_pedido->>'negocio', '')), '') IS NOT NULL THEN
    v_tipo := ml.tipo_pelo_nome(p_pedido->>'negocio');
    IF v_tipo IS NULL THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'negocio_invalido'); END IF;
  END IF;

  -- A pessoa: pelo id escolhido, ou pelo nome (e o final do número).
  IF COALESCE(p_pedido->>'pessoa_id', '') ~ '^[0-9]{1,18}$' THEN
    v_ids := ARRAY(SELECT id FROM ml.pessoas WHERE id = (p_pedido->>'pessoa_id')::bigint);
    v_certo := true;
  ELSE
    SELECT array_agg(a.id), bool_and(a.certo) INTO v_ids, v_certo
    FROM ml.achar_pessoas(p_pedido->>'pessoa', NULLIF(regexp_replace(COALESCE(p_pedido->>'final', ''), '\D', '', 'g'), ''), v_tipo) a;
    v_ids := COALESCE(v_ids, '{}');
  END IF;
  IF cardinality(v_ids) = 0 THEN
    PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'pessoa_nao_achada');
    RETURN jsonb_build_object('ok', false, 'motivo', 'pessoa_nao_achada', 'acao', v_acao, 'candidatos', '[]'::jsonb);
  ELSIF cardinality(v_ids) > 1 OR NOT v_certo THEN
    -- Mais de uma, ou uma só por um pedaço do nome: não grava e pergunta qual.
    PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'qual_pessoa');
    RETURN jsonb_build_object('ok', false, 'motivo', 'qual_pessoa', 'acao', v_acao, 'candidatos', ml.candidatos_crm(v_ids[1:5]));
  END IF;
  SELECT * INTO v_pes FROM ml.pessoas WHERE id = v_ids[1] FOR UPDATE;

  -- A nota é da pessoa, não da relação.
  IF v_acao = 'nota' THEN
    v_rec := ml.anotar_nota(v_pes.id, 'jean', p_pedido->>'nota');
    IF v_rec = 'ja_era' THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
      RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'ja_era', true);
    END IF;
    IF v_rec IS NOT NULL THEN RETURN ml.recusar_comando('atualizar_crm', NULL, v_rec); END IF;
    INSERT INTO ml.atividades (pessoa_id, quem, tipo, texto) VALUES (v_pes.id, 'jean', 'jean_contou', 'O Jean anotou uma nota');
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  -- "A A e a B são a mesma empresa" (DEC-188: o Jean dá a certeza).
  IF v_acao = 'mesma_empresa' THEN
    IF COALESCE(p_pedido->>'outra_id', '') ~ '^[0-9]{1,18}$' THEN
      v_ids := ARRAY(SELECT id FROM ml.pessoas WHERE id = (p_pedido->>'outra_id')::bigint);
      v_certo := true;
    ELSE
      SELECT array_agg(a.id), bool_and(a.certo) INTO v_ids, v_certo
      FROM ml.achar_pessoas(p_pedido->>'outra', NULLIF(regexp_replace(COALESCE(p_pedido->>'outra_final', ''), '\D', '', 'g'), ''), NULL) a
      WHERE a.id <> v_pes.id;
      v_ids := COALESCE(v_ids, '{}');
    END IF;
    v_ids := array_remove(v_ids, v_pes.id);
    IF cardinality(v_ids) = 0 THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'outra_nao_achada');
      RETURN jsonb_build_object('ok', false, 'motivo', 'outra_nao_achada', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'candidatos', '[]'::jsonb);
    ELSIF cardinality(v_ids) > 1 OR NOT v_certo THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'qual_outra');
      RETURN jsonb_build_object('ok', false, 'motivo', 'qual_outra', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'candidatos', ml.candidatos_crm(v_ids[1:5]));
    END IF;
    SELECT * INTO v_outra FROM ml.pessoas WHERE id = v_ids[1] FOR UPDATE;
    IF v_pes.empresa_id IS NOT NULL AND v_pes.empresa_id = v_outra.empresa_id THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
      RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'outra', left(v_outra.nome, 80), 'ja_era', true);
    END IF;
    v_emp := COALESCE(v_pes.empresa_id, v_outra.empresa_id);
    IF v_emp IS NULL THEN
      INSERT INTO ml.empresas (nome) VALUES (left(COALESCE(NULLIF(btrim(p_pedido->>'empresa'), ''), v_pes.nome), 200)) RETURNING id INTO v_emp;
    END IF;
    -- As duas empresas viram uma: quem estava na outra vem para esta, e a outra sai, deixando o CNPJ, o site e o lugar
    -- que esta não tinha.
    v_vel := CASE WHEN v_outra.empresa_id IS DISTINCT FROM v_emp THEN v_outra.empresa_id
                  WHEN v_pes.empresa_id IS DISTINCT FROM v_emp THEN v_pes.empresa_id END;
    IF v_vel IS NOT NULL THEN
      UPDATE ml.pessoas SET empresa_id = v_emp WHERE empresa_id = v_vel;
      WITH velha AS (DELETE FROM ml.empresas WHERE id = v_vel RETURNING cnpj, site_dominio, place_id)
      UPDATE ml.empresas e SET cnpj = COALESCE(e.cnpj, velha.cnpj), site_dominio = COALESCE(e.site_dominio, velha.site_dominio),
        place_id = COALESCE(e.place_id, velha.place_id)
      FROM velha WHERE e.id = v_emp;
    END IF;
    UPDATE ml.pessoas SET empresa_id = v_emp WHERE id IN (v_pes.id, v_outra.id);
    INSERT INTO ml.atividades (pessoa_id, quem, tipo, texto) VALUES
      (v_pes.id, 'jean', 'jean_contou', 'O Jean contou: é a mesma empresa de outra pessoa do CRM'),
      (v_outra.id, 'jean', 'jean_contou', 'O Jean contou: é a mesma empresa de outra pessoa do CRM');
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'outra', left(v_outra.nome, 80));
  END IF;

  -- A relação: a do tipo que o Jean disse; senão, a única de venda (ou a única que houver).
  IF v_tipo IS NULL THEN
    v_lista := ARRAY(SELECT r2.tipo FROM ml.relacoes r2 JOIN ml.tipos_crm t ON t.chave = r2.tipo
                     WHERE r2.pessoa_id = v_pes.id AND (t.funil OR v_acao IN ('parar_retornos', 'voltar_retornos', 'proximo_passo')) ORDER BY r2.id);
    IF cardinality(v_lista) > 1 AND v_acao IN ('parar_retornos', 'voltar_retornos') THEN
      v_lista := ARRAY(SELECT r2.tipo FROM ml.relacoes r2 JOIN ml.tipos_crm t ON t.chave = r2.tipo
                       WHERE r2.pessoa_id = v_pes.id AND t.retornos ORDER BY r2.id);
    END IF;
    IF cardinality(v_lista) = 0 THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'sem_relacao');
      RETURN jsonb_build_object('ok', false, 'motivo', 'sem_relacao', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
    ELSIF cardinality(v_lista) > 1 AND v_acao NOT IN ('parar_retornos', 'voltar_retornos') THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'qual_negocio');
      RETURN jsonb_build_object('ok', false, 'motivo', 'qual_negocio', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80),
        'candidatos', ml.candidatos_crm(ARRAY[v_pes.id]));
    END IF;
  ELSE
    v_lista := ARRAY[v_tipo];
  END IF;

  -- Parar ou voltar os retornos de uma pessoa: em todas as relações dela com retornos (ou na do negócio dito). Não
  -- bloqueia o número: se ela escrever, ela responde.
  IF v_acao IN ('parar_retornos', 'voltar_retornos') THEN
    UPDATE ml.relacoes SET retornos_parados = (v_acao = 'parar_retornos') WHERE pessoa_id = v_pes.id AND tipo = ANY (v_lista);
    GET DIAGNOSTICS v_n = ROW_COUNT;
    IF v_n = 0 THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'sem_relacao');
      RETURN jsonb_build_object('ok', false, 'motivo', 'sem_relacao', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
    END IF;
    FOR r IN SELECT * FROM ml.relacoes WHERE pessoa_id = v_pes.id AND tipo = ANY (v_lista) LOOP
      PERFORM ml.ajustar_acompanhamento(r.id);
      INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto)
      VALUES (v_pes.id, r.id, 'jean', 'jean_contou', CASE WHEN v_acao = 'parar_retornos' THEN 'O Jean pediu: os retornos param' ELSE 'O Jean pediu: os retornos voltam' END);
    END LOOP;
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  SELECT * INTO r FROM ml.relacoes WHERE pessoa_id = v_pes.id AND tipo = v_lista[1] FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'sem_relacao');
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_relacao', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  -- O próximo passo do Jean (até 120 letras) e, se ele disse, a data.
  IF v_acao = 'proximo_passo' THEN
    v_txt := btrim(regexp_replace(COALESCE(p_pedido->>'passo', ''), '\s+', ' ', 'g'));
    IF v_txt = '' THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'sem_passo'); END IF;
    IF length(v_txt) > 120 THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'passo_longo'); END IF;
    IF ml.nota_sensivel(v_txt) THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'nota_sensivel'); END IF;
    v_dtxt := NULLIF(btrim(COALESCE(p_pedido->>'data', '')), '');
    v_data := ml.data_do_jean(v_dtxt);
    -- A data que veio e não vale (ou já passou) não some calada: ela pergunta de novo.
    IF v_dtxt IS NOT NULL AND (v_data IS NULL OR (v_data AT TIME ZONE 'America/Sao_Paulo')::date < (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
      RETURN ml.recusar_comando('atualizar_crm', NULL, 'data_invalida');
    END IF;
    UPDATE ml.relacoes SET proximo_passo = v_txt, proximo_passo_em = (v_data AT TIME ZONE 'America/Sao_Paulo')::date WHERE id = r.id;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto) VALUES (v_pes.id, r.id, 'jean', 'jean_contou', left('Próximo passo do Jean: ' || v_txt, 200));
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'tipo', r.tipo,
      'data', to_char(v_data AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD'));
  END IF;

  -- A etapa (DEC-185): só nos tipos com funil.
  IF NOT (SELECT funil FROM ml.tipos_crm WHERE chave = r.tipo) THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'sem_funil');
  END IF;
  v_etapa := lower(btrim(COALESCE(p_pedido->>'etapa', '')));
  IF v_etapa NOT IN ('interessado', 'lead', 'reuniao_marcada', 'reuniao_feita', 'proposta_enviada', 'negociacao', 'ganho', 'perdido', 'agora_nao') THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'etapa_invalida');
  END IF;
  IF v_etapa = 'perdido' THEN
    v_motivo := lower(btrim(COALESCE(p_pedido->>'motivo', '')));
    IF v_motivo NOT IN ('sem_interesse', 'sem_resposta', 'sem_decisao', 'preco', 'ja_tem_outro', 'sem_orcamento', 'nao_decide',
                        'nao_atende', 'pediu_para_sair', 'outro') THEN
      v_motivo := 'outro';
    END IF;
  END IF;
  v_dtxt := NULLIF(btrim(COALESCE(p_pedido->>'data', '')), '');
  v_data := ml.data_do_jean(v_dtxt);
  IF v_dtxt IS NOT NULL AND v_etapa IN ('reuniao_marcada', 'agora_nao')
     AND (v_data IS NULL OR (v_data AT TIME ZONE 'America/Sao_Paulo')::date < (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
    -- A data que veio e não vale, ou a reunião no passado: não grava calado (o Jean diz de novo).
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'data_invalida');
  END IF;
  IF v_data IS NOT NULL AND v_etapa = 'agora_nao'
     AND ((v_data AT TIME ZONE 'America/Sao_Paulo')::date <= (now() AT TIME ZONE 'America/Sao_Paulo')::date
          OR (v_data AT TIME ZONE 'America/Sao_Paulo')::date > (now() AT TIME ZONE 'America/Sao_Paulo')::date + 150) THEN
    -- Até 5 meses, como a da conversa (DEC-181, DEC-189).
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'data_invalida');
  END IF;

  UPDATE ml.relacoes SET etapa = v_etapa, motivo_perda = v_motivo, etapa_por = 'jean', atualizada_em = now(),
    -- O fim que veio do fim dos retornos sai: a etapa nova é do Jean.
    fim = NULL,
    reuniao_em = CASE WHEN v_etapa = 'reuniao_marcada' THEN COALESCE(v_data, reuniao_em) ELSE reuniao_em END,
    volta_em = CASE WHEN v_etapa = 'agora_nao' THEN (v_data AT TIME ZONE 'America/Sao_Paulo')::date END,
    -- A etapa dada pelo Jean recomeça a contagem dos retornos a partir de agora (DEC-186: a proposta enviada; o "agora
    -- não" com data, até a volta): reabrir uma relação parada nunca faz um retorno ou o fim sair na hora (trava 53).
    retorno_base_em = now(), retornos_feitos = 0, ultimo_retorno_em = NULL
  WHERE id = r.id;
  PERFORM ml.ajustar_acompanhamento(r.id);
  INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto)
  VALUES (v_pes.id, r.id, 'jean', 'jean_contou', 'O Jean contou: ' || CASE v_etapa
      WHEN 'interessado' THEN 'interessado' WHEN 'lead' THEN 'lead' WHEN 'reuniao_marcada' THEN 'reunião marcada'
      WHEN 'reuniao_feita' THEN 'reunião feita' WHEN 'proposta_enviada' THEN 'proposta enviada' WHEN 'negociacao' THEN 'negociação'
      WHEN 'ganho' THEN 'fechou' WHEN 'perdido' THEN 'perdido (' || replace(v_motivo, '_', ' ') || ')' ELSE 'agora não' END
      || CASE WHEN v_data IS NOT NULL AND v_etapa IN ('reuniao_marcada', 'agora_nao') THEN ', ' || to_char(v_data AT TIME ZONE 'America/Sao_Paulo', 'DD/MM') ELSE '' END);
  PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
  RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'tipo', r.tipo, 'etapa', v_etapa,
    'data', CASE WHEN v_etapa IN ('reuniao_marcada', 'agora_nao') THEN to_char(v_data AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD') END);
END
$fn$;
COMMENT ON FUNCTION ml.comando_atualizar_crm(jsonb) IS 'Workflow 60 (DEC-185): o Jean conta e ela anota a etapa, o próximo passo, a reunião, a nota, os retornos parados ou voltando e a mesma empresa. Nunca manda mensagem e nunca cria pessoa; com nenhuma ou várias pessoas, devolve as achadas para ela perguntar qual (trava 53).';
REVOKE ALL ON FUNCTION ml.comando_atualizar_crm(jsonb) FROM PUBLIC;
