-- 001_sistema.sql — O sistema: os SQL aplicados, o estado, as falhas, a cópia dos manuais e o gasto da IA.
--
-- O que é: as tabelas e as funções que os workflows 00 a 05 e os que chamam a IA usam (docs/fase2/plano.md, passo 4).
--   A regra fica aqui, no banco; os workflows só chamam as funções (DEC-037, DEC-040).
-- Quem usa: o 00 (ml.aplicar_sql), o 01 (ml.registrar_falha), o 02 (ml.limpeza_diaria), o 03 (ml.publicar_manual), o
--   04 (ml.marcar_numero), o 05 (ml.marcar_reserva, ml.marcar_ia_parada) e os que chamam a IA (ml.somar_uso,
--   ml.ler_manual).
-- Pode rodar de novo: sim. Tudo é IF NOT EXISTS, CREATE OR REPLACE ou ON CONFLICT DO NOTHING. É o primeiro arquivo:
--   antes dele, o workflow 00 cria só a ml.sql_aplicados e a ml.aplicar_sql com o mesmo texto daqui (sql/LEIA-ME.md).
-- Banco: ml, no Postgres do projeto ml do Dokploy (DEC-064). Esquema: ml. Dono: ml_n8n. Nenhum dado de pessoa aqui.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. Os SQL aplicados (o workflow 00 anota cada arquivo de sql/ que rodou)
-- ---------------------------------------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS ml.sql_aplicados (
  arquivo     text        PRIMARY KEY CHECK (arquivo ~ '^[0-9]{3}_[a-z0-9_]+\.sql$'),
  resumo      text        NOT NULL CHECK (resumo ~ '^[0-9a-f]{64}$'),
  aplicado_em timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  ml.sql_aplicados IS 'Cada arquivo de sql/ que o workflow 00 já aplicou. Arquivo aplicado não roda de novo (DEC-037).';
COMMENT ON COLUMN ml.sql_aplicados.arquivo IS 'O nome do arquivo (NNN_assunto.sql).';
COMMENT ON COLUMN ml.sql_aplicados.resumo IS 'O SHA-256 do texto do arquivo, como a Action mandou: mostra se o arquivo mudou depois de aplicado.';
COMMENT ON COLUMN ml.sql_aplicados.aplicado_em IS 'Quando foi aplicado.';

-- 00: aplica um arquivo de sql/ numa transação só e anota. Devolve aplicado, ja_aplicado ou ja_aplicado_diferente.
CREATE OR REPLACE FUNCTION ml.aplicar_sql(p_arquivo text, p_sql text, p_resumo text)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_resumo text;
BEGIN
  IF p_arquivo IS NULL OR p_arquivo !~ '^[0-9]{3}_[a-z0-9_]+\.sql$' THEN
    RAISE EXCEPTION 'nome de arquivo inválido';
  END IF;
  IF p_resumo IS NULL OR p_resumo !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'resumo inválido';
  END IF;
  -- Um pedido de cada vez: duas publicações juntas esperam uma pela outra.
  PERFORM pg_advisory_xact_lock(hashtext('ml.aplicar_sql'));
  SELECT s.resumo INTO v_resumo FROM ml.sql_aplicados s WHERE s.arquivo = p_arquivo;
  IF FOUND THEN
    RETURN CASE WHEN v_resumo = p_resumo THEN 'ja_aplicado' ELSE 'ja_aplicado_diferente' END;
  END IF;
  EXECUTE p_sql;
  INSERT INTO ml.sql_aplicados (arquivo, resumo) VALUES (p_arquivo, p_resumo);
  RETURN 'aplicado';
END
$fn$;
COMMENT ON FUNCTION ml.aplicar_sql(text, text, text) IS 'Workflow 00: aplica um arquivo de sql/ uma vez só, inteiro ou nada, e anota em sql_aplicados.';

-- ---------------------------------------------------------------------------------------------------------------
-- 2. O estado dos workflows (o que cada workflow lembra entre rodadas)
-- ---------------------------------------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS ml.estado_workflows (
  workflow      smallint    NOT NULL CHECK (workflow BETWEEN 0 AND 99),
  chave         text        NOT NULL CHECK (length(chave) BETWEEN 1 AND 100),
  valor         text        CHECK (length(valor) <= 200),
  atualizado_em timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (workflow, chave)
);
COMMENT ON TABLE  ml.estado_workflows IS 'O que cada workflow lembra entre rodadas (ex.: ultima_rodada). Nunca texto de conversa nem número.';
COMMENT ON COLUMN ml.estado_workflows.workflow IS 'O número do workflow (0 a 99).';
COMMENT ON COLUMN ml.estado_workflows.chave IS 'O nome do que é lembrado.';
COMMENT ON COLUMN ml.estado_workflows.valor IS 'O valor lembrado, em texto curto.';
COMMENT ON COLUMN ml.estado_workflows.atualizado_em IS 'Quando o valor mudou pela última vez.';

CREATE OR REPLACE FUNCTION ml.marcar_rodada(p_workflow smallint)
RETURNS void
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  INSERT INTO ml.estado_workflows (workflow, chave, valor, atualizado_em)
  VALUES (p_workflow, 'ultima_rodada', to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD HH24:MI'), now())
  ON CONFLICT (workflow, chave) DO UPDATE SET valor = EXCLUDED.valor, atualizado_em = EXCLUDED.atualizado_em;
$fn$;
COMMENT ON FUNCTION ml.marcar_rodada(smallint) IS 'Anota a última rodada de uma rotina (chave ultima_rodada).';

-- ---------------------------------------------------------------------------------------------------------------
-- 3. As falhas: só o workflow, o nó e o tipo, nunca a mensagem (DEC-039)
-- ---------------------------------------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS ml.falhas (
  id            bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workflow_nome text        NOT NULL CHECK (length(workflow_nome) <= 120),
  no            text        NOT NULL DEFAULT '' CHECK (length(no) <= 120),
  tipo          text        NOT NULL CHECK (length(tipo) BETWEEN 1 AND 200),
  primeira_em   timestamptz NOT NULL DEFAULT now(),
  ultima_em     timestamptz NOT NULL DEFAULT now(),
  vezes         integer     NOT NULL DEFAULT 1 CHECK (vezes >= 1),
  resolvida_em  timestamptz
);
-- Uma falha aberta por workflow e tipo (DEC-038): a repetição soma em "vezes" e não avisa de novo.
CREATE UNIQUE INDEX IF NOT EXISTS falhas_aberta_unica ON ml.falhas (workflow_nome, tipo) WHERE resolvida_em IS NULL;
COMMENT ON TABLE  ml.falhas IS 'Cada falha de workflow, gravada pelo 01. Nunca a mensagem do erro (pode ter texto de terceiro): só onde e o tipo (DEC-039).';
COMMENT ON COLUMN ml.falhas.id IS 'O número da falha.';
COMMENT ON COLUMN ml.falhas.workflow_nome IS 'O nome do workflow que falhou (NN - Área - Nome).';
COMMENT ON COLUMN ml.falhas.no IS 'O nome do nó onde parou (o da primeira vez).';
COMMENT ON COLUMN ml.falhas.tipo IS 'O tipo do erro, sem a mensagem: a classe e o código (ex.: NodeApiError:500).';
COMMENT ON COLUMN ml.falhas.primeira_em IS 'A primeira vez desta falha aberta.';
COMMENT ON COLUMN ml.falhas.ultima_em IS 'A última vez que ela se repetiu.';
COMMENT ON COLUMN ml.falhas.vezes IS 'Quantas vezes aconteceu enquanto estava aberta.';
COMMENT ON COLUMN ml.falhas.resolvida_em IS 'Quando foi dada como resolvida (vazio = aberta).';

-- 01: grava a falha. Devolve { id, nova }: "nova" só na primeira vez, para o 30 avisar uma vez só (DEC-038).
CREATE OR REPLACE FUNCTION ml.registrar_falha(p_workflow_nome text, p_no text, p_tipo text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_nome text := left(COALESCE(NULLIF(trim(p_workflow_nome), ''), '(sem nome)'), 120);
  v_no   text := left(COALESCE(trim(p_no), ''), 120);
  v_tipo text := left(COALESCE(NULLIF(trim(p_tipo), ''), 'Erro'), 200);
  v_id   bigint;
  v_nova boolean;
BEGIN
  INSERT INTO ml.falhas (workflow_nome, no, tipo)
  VALUES (v_nome, v_no, v_tipo)
  ON CONFLICT (workflow_nome, tipo) WHERE resolvida_em IS NULL
  DO UPDATE SET vezes = ml.falhas.vezes + 1, ultima_em = now()
  RETURNING id, (xmax = 0) INTO v_id, v_nova;
  RETURN jsonb_build_object('id', v_id, 'nova', v_nova);
END
$fn$;
COMMENT ON FUNCTION ml.registrar_falha(text, text, text) IS 'Workflow 01: grava a falha só com onde e o tipo; diz se ela abriu agora (nova).';

-- ---------------------------------------------------------------------------------------------------------------
-- 4. O estado geral: uma linha só (travas 12 e 13; DEC-069)
-- ---------------------------------------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS ml.estado_geral (
  id                  boolean     PRIMARY KEY DEFAULT true CHECK (id),
  parado              boolean     NOT NULL DEFAULT false,
  parado_desde        timestamptz,
  numero_no_ar        boolean     NOT NULL DEFAULT false,
  numero_conferido_em timestamptz,
  ia_reserva          boolean     NOT NULL DEFAULT false,
  reserva_desde       timestamptz,
  ia_parada           boolean     NOT NULL DEFAULT false,
  parada_desde        timestamptz
);
INSERT INTO ml.estado_geral (id) VALUES (true) ON CONFLICT (id) DO NOTHING;
COMMENT ON TABLE  ml.estado_geral IS 'O estado da Maria Luísa inteira, numa linha só.';
COMMENT ON COLUMN ml.estado_geral.id IS 'Sempre true: garante a linha única.';
COMMENT ON COLUMN ml.estado_geral.parado IS 'O "parar tudo" ligado: nada sai, nem a confirmação do opt-out (trava 13).';
COMMENT ON COLUMN ml.estado_geral.parado_desde IS 'Desde quando está parado.';
COMMENT ON COLUMN ml.estado_geral.numero_no_ar IS 'O número dela conectado na Evolution, pela última conferência do 04 (trava 12). Nasce falso: o número só é conectado no fim (DEC-073).';
COMMENT ON COLUMN ml.estado_geral.numero_conferido_em IS 'Quando o 04 conferiu o número pela última vez.';
COMMENT ON COLUMN ml.estado_geral.ia_reserva IS 'Os créditos do Claude acabaram: a IA é a da OpenAI até eles voltarem (DEC-069).';
COMMENT ON COLUMN ml.estado_geral.reserva_desde IS 'Desde quando a reserva está ligada.';
COMMENT ON COLUMN ml.estado_geral.ia_parada IS 'O Claude e a OpenAI fora: as mensagens que chegam ficam "sem resposta da IA" (DEC-069).';
COMMENT ON COLUMN ml.estado_geral.parada_desde IS 'Desde quando a IA está parada.';

-- 04: o número no ar ou não. Devolve true quando mudou (para avisar uma vez só).
CREATE OR REPLACE FUNCTION ml.marcar_numero(p_no_ar boolean)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_antes boolean;
BEGIN
  SELECT numero_no_ar INTO v_antes FROM ml.estado_geral WHERE id FOR UPDATE;
  UPDATE ml.estado_geral SET numero_no_ar = p_no_ar, numero_conferido_em = now() WHERE id;
  RETURN v_antes IS DISTINCT FROM p_no_ar;
END
$fn$;
COMMENT ON FUNCTION ml.marcar_numero(boolean) IS 'Workflow 04: grava se o número está no ar; devolve true quando mudou.';

-- 05 e os que chamam a IA: liga ou desliga a reserva da OpenAI. Devolve true quando mudou (DEC-069).
CREATE OR REPLACE FUNCTION ml.marcar_reserva(p_ligada boolean)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_antes boolean;
BEGIN
  SELECT ia_reserva INTO v_antes FROM ml.estado_geral WHERE id FOR UPDATE;
  IF v_antes = p_ligada THEN RETURN false; END IF;
  UPDATE ml.estado_geral SET ia_reserva = p_ligada, reserva_desde = CASE WHEN p_ligada THEN now() END WHERE id;
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.marcar_reserva(boolean) IS 'Liga ou desliga a reserva da OpenAI; devolve true só quando muda (o aviso sai uma vez, DEC-069).';

CREATE OR REPLACE FUNCTION ml.marcar_ia_parada(p_parada boolean)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_antes boolean;
BEGIN
  SELECT ia_parada INTO v_antes FROM ml.estado_geral WHERE id FOR UPDATE;
  IF v_antes = p_parada THEN RETURN false; END IF;
  UPDATE ml.estado_geral SET ia_parada = p_parada, parada_desde = CASE WHEN p_parada THEN now() END WHERE id;
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.marcar_ia_parada(boolean) IS 'Marca o Claude e a OpenAI fora (ou de volta); devolve true só quando muda (DEC-069).';

-- ---------------------------------------------------------------------------------------------------------------
-- 5. Os manuais: a cópia do git, gravada só pelo workflow 03 (trava 11)
-- ---------------------------------------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS ml.manuais (
  papel         text        PRIMARY KEY CHECK (papel ~ '^[a-z_]{1,40}$'),
  texto         text        NOT NULL CHECK (length(texto) BETWEEN 1 AND 200000),
  commit_origem text        NOT NULL CHECK (commit_origem ~ '^[0-9a-f]{40}$'),
  publicado_em  timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  ml.manuais IS 'A cópia publicada de cada arquivo de manuais/. O git é a fonte; só o workflow 03 grava, no Merge (DEC-006, DEC-037).';
COMMENT ON COLUMN ml.manuais.papel IS 'O nome do arquivo sem o .md (orcamento, projeto).';
COMMENT ON COLUMN ml.manuais.texto IS 'O texto do manual, igual ao do commit.';
COMMENT ON COLUMN ml.manuais.commit_origem IS 'O commit da main de onde veio.';
COMMENT ON COLUMN ml.manuais.publicado_em IS 'Quando foi publicado.';

CREATE OR REPLACE FUNCTION ml.publicar_manual(p_papel text, p_texto text, p_commit text)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF p_papel IS NULL OR p_papel !~ '^[a-z_]{1,40}$' THEN RAISE EXCEPTION 'papel inválido'; END IF;
  IF p_commit IS NULL OR p_commit !~ '^[0-9a-f]{40}$' THEN RAISE EXCEPTION 'commit inválido'; END IF;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES (p_papel, p_texto, p_commit)
  ON CONFLICT (papel) DO UPDATE SET texto = EXCLUDED.texto, commit_origem = EXCLUDED.commit_origem, publicado_em = now();
  RETURN 'publicado';
END
$fn$;
COMMENT ON FUNCTION ml.publicar_manual(text, text, text) IS 'Workflow 03: grava a cópia de um manual. Nenhum outro workflow a chama (o conferir_n8n.mjs confere, trava 11).';

CREATE OR REPLACE FUNCTION ml.ler_manual(p_papel text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT m.texto FROM ml.manuais m WHERE m.papel = p_papel;
$fn$;
COMMENT ON FUNCTION ml.ler_manual(text) IS 'Lê a cópia de um manual (os workflows da IA). Ninguém lê a tabela manuais direto.';

-- ---------------------------------------------------------------------------------------------------------------
-- 6. O gasto da IA: só números, nunca texto (DEC-069)
-- ---------------------------------------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS ml.ia_config (
  id             boolean  PRIMARY KEY DEFAULT true CHECK (id),
  creditos_usd   numeric  NOT NULL CHECK (creditos_usd > 0),
  dia_renovacao  smallint NOT NULL CHECK (dia_renovacao BETWEEN 1 AND 28),
  precos         jsonb    NOT NULL
);
-- Valores de partida (DEC-055, DEC-056, DEC-069). O valor dos créditos e o dia da renovação são conferidos no Console na
-- construção (passo 1.6 do plano) e corrigidos por um SQL novo. Preços por milhão de tokens, em dólares; a leitura do
-- cache sem preço conhecido fica igual à entrada (conta a mais, nunca a menos).
INSERT INTO ml.ia_config (id, creditos_usd, dia_renovacao, precos) VALUES (true, 100, 1, '{
  "claude-sonnet-5-5": {"provedor": "claude", "entrada": 2,   "saida": 10,  "cache_leitura": 0.1},
  "claude-haiku-5-5":  {"provedor": "claude", "entrada": 0.1, "saida": 0.5, "cache_leitura": 0.1},
  "gpt-6.2-sol":       {"provedor": "openai", "entrada": 2,   "saida": 10,  "cache_leitura": 2},
  "gpt-6-luna":        {"provedor": "openai", "entrada": 0.1, "saida": 0.5, "cache_leitura": 0.1}
}'::jsonb) ON CONFLICT (id) DO NOTHING;
COMMENT ON TABLE  ml.ia_config IS 'O valor dos créditos do Claude por ciclo, o dia em que eles renovam e o preço de cada modelo (DEC-069). Muda por SQL novo.';
COMMENT ON COLUMN ml.ia_config.id IS 'Sempre true: linha única.';
COMMENT ON COLUMN ml.ia_config.creditos_usd IS 'Os créditos de API do mês, em dólares (o plano Max, DEC-055).';
COMMENT ON COLUMN ml.ia_config.dia_renovacao IS 'O dia do mês em que os créditos renovam (horário de Brasília).';
COMMENT ON COLUMN ml.ia_config.precos IS 'Por modelo: provedor, e o preço por milhão de tokens de entrada, de saída e de leitura do cache.';

CREATE TABLE IF NOT EXISTS ml.uso_ia (
  ciclo          date    NOT NULL,
  modelo         text    NOT NULL CHECK (length(modelo) BETWEEN 1 AND 60),
  tokens_entrada bigint  NOT NULL DEFAULT 0,
  tokens_saida   bigint  NOT NULL DEFAULT 0,
  tokens_cache   bigint  NOT NULL DEFAULT 0,
  custo_usd      numeric NOT NULL DEFAULT 0,
  PRIMARY KEY (ciclo, modelo)
);
COMMENT ON TABLE  ml.uso_ia IS 'O gasto da IA por ciclo dos créditos e por modelo, do Claude e da OpenAI. Só números (DEC-069).';
COMMENT ON COLUMN ml.uso_ia.ciclo IS 'O dia em que o ciclo dos créditos começou.';
COMMENT ON COLUMN ml.uso_ia.modelo IS 'O identificador do modelo.';
COMMENT ON COLUMN ml.uso_ia.tokens_entrada IS 'Tokens de entrada sem cache.';
COMMENT ON COLUMN ml.uso_ia.tokens_saida IS 'Tokens de saída.';
COMMENT ON COLUMN ml.uso_ia.tokens_cache IS 'Tokens lidos do cache.';
COMMENT ON COLUMN ml.uso_ia.custo_usd IS 'O custo estimado, pelos preços da ml.ia_config.';

CREATE TABLE IF NOT EXISTS ml.ciclo_ia (
  ciclo    date    PRIMARY KEY,
  aviso_80 boolean NOT NULL DEFAULT false
);
COMMENT ON TABLE  ml.ciclo_ia IS 'Uma linha por ciclo dos créditos: se o aviso dos 80% já saiu (uma vez por ciclo, DEC-069).';
COMMENT ON COLUMN ml.ciclo_ia.ciclo IS 'O dia em que o ciclo começou.';
COMMENT ON COLUMN ml.ciclo_ia.aviso_80 IS 'O aviso dos 80% já foi dado neste ciclo.';

-- O começo do ciclo dos créditos que vale numa data (horário de Brasília).
CREATE OR REPLACE FUNCTION ml.ciclo_de(p_quando timestamptz)
RETURNS date
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH d AS (SELECT (p_quando AT TIME ZONE 'America/Sao_Paulo')::date AS dia,
                    (SELECT c.dia_renovacao FROM ml.ia_config c WHERE c.id) AS r)
  SELECT CASE WHEN extract(day FROM dia) >= r
              THEN (date_trunc('month', dia) + make_interval(days => r - 1))::date
              ELSE (date_trunc('month', dia) - interval '1 month' + make_interval(days => r - 1))::date END
  FROM d;
$fn$;
COMMENT ON FUNCTION ml.ciclo_de(timestamptz) IS 'O dia em que começou o ciclo dos créditos que vale na data dada.';

-- Os que chamam a IA: soma o gasto de uma resposta. Devolve { custo_ciclo, avisar_80 }: avisar_80 só uma vez por ciclo,
-- quando o gasto do Claude passa de 80% dos créditos (DEC-069).
CREATE OR REPLACE FUNCTION ml.somar_uso(p_modelo text, p_entrada bigint, p_saida bigint, p_cache bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_cfg    ml.ia_config;
  v_preco  jsonb;
  v_ciclo  date := ml.ciclo_de(now());
  v_custo  numeric;
  v_total  numeric;
  v_avisar boolean := false;
BEGIN
  SELECT * INTO v_cfg FROM ml.ia_config WHERE id;
  v_preco := v_cfg.precos -> p_modelo;
  IF v_preco IS NULL THEN RAISE EXCEPTION 'modelo sem preço na ml.ia_config'; END IF;
  IF p_entrada < 0 OR p_saida < 0 OR p_cache < 0 THEN RAISE EXCEPTION 'tokens negativos'; END IF;
  v_custo := (COALESCE(p_entrada, 0) * (v_preco->>'entrada')::numeric
            + COALESCE(p_saida, 0) * (v_preco->>'saida')::numeric
            + COALESCE(p_cache, 0) * (v_preco->>'cache_leitura')::numeric) / 1000000;
  INSERT INTO ml.uso_ia (ciclo, modelo, tokens_entrada, tokens_saida, tokens_cache, custo_usd)
  VALUES (v_ciclo, p_modelo, COALESCE(p_entrada, 0), COALESCE(p_saida, 0), COALESCE(p_cache, 0), v_custo)
  ON CONFLICT (ciclo, modelo) DO UPDATE SET
    tokens_entrada = ml.uso_ia.tokens_entrada + EXCLUDED.tokens_entrada,
    tokens_saida   = ml.uso_ia.tokens_saida + EXCLUDED.tokens_saida,
    tokens_cache   = ml.uso_ia.tokens_cache + EXCLUDED.tokens_cache,
    custo_usd      = ml.uso_ia.custo_usd + EXCLUDED.custo_usd;
  SELECT COALESCE(sum(u.custo_usd), 0) INTO v_total FROM ml.uso_ia u
  WHERE u.ciclo = v_ciclo AND v_cfg.precos -> u.modelo ->> 'provedor' = 'claude';
  IF v_preco->>'provedor' = 'claude' AND v_total >= 0.8 * v_cfg.creditos_usd THEN
    INSERT INTO ml.ciclo_ia (ciclo) VALUES (v_ciclo) ON CONFLICT (ciclo) DO NOTHING;
    UPDATE ml.ciclo_ia SET aviso_80 = true WHERE ciclo = v_ciclo AND NOT aviso_80;
    v_avisar := FOUND;
  END IF;
  RETURN jsonb_build_object('custo_ciclo', round(v_total, 4), 'avisar_80', v_avisar);
END
$fn$;
COMMENT ON FUNCTION ml.somar_uso(text, bigint, bigint, bigint) IS 'Soma o gasto de uma resposta da IA; diz quando avisar os 80% dos créditos do Claude (uma vez por ciclo, DEC-069).';

-- ---------------------------------------------------------------------------------------------------------------
-- 7. A limpeza de todo dia (o 02). O 002_orcamento troca esta função pela que apaga o que passou dos 6 meses.
-- ---------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION ml.limpeza_diaria()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  PERFORM ml.marcar_rodada(2::smallint);
  RETURN jsonb_build_object('apagados', '{}'::jsonb);
END
$fn$;
COMMENT ON FUNCTION ml.limpeza_diaria() IS 'Workflow 02: a limpeza diária. As regras entram com as tabelas da missão (002); devolve só contagens.';

-- ---------------------------------------------------------------------------------------------------------------
-- 8. Ninguém de fora: só o ml_n8n usa estas funções (DEC-064)
-- ---------------------------------------------------------------------------------------------------------------
REVOKE ALL ON ALL TABLES IN SCHEMA ml FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA ml FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
