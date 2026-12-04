-- 072_diretora.sql — A Diretora e o trabalho do dia (DEC-207 a DEC-210, DEC-222, DEC-243; trava 60): o plano da semana,
-- conferido com a cerca pelo banco; o "aprovar plano" e o "vetar plano" (o 77); o lote do dia de cada frente, dentro
-- da cerca ligada; e o relatório do dia ao Jean.
--
-- Quem usa: o 76 (a Diretora: os totais, o pedido do plano, a gravação e os avisos), o 77 (o comando do plano), o 78
--   (o trabalho do dia: a pesquisa pela Pesquisadora, o 70; o lote; o relatório) e a "Ler estado" (o plano, pela
--   ml.cerca_resumo).
-- Pode rodar de novo: sim. CREATE TABLE IF NOT EXISTS, ADD COLUMN IF NOT EXISTS, CREATE OR REPLACE, os termos dos
--   nichos só onde estão vazios.
-- O que é:
--   - ml.testes_li.termo: o que a busca do Google Maps procura em cada nicho.
--   - ml.leads.missao_id e ml.leads.usado_em: o lead que já foi para um lote não vai de novo.
--   - ml.planos: cada plano da Diretora (pedido, proposta, valendo, vetado, recusado, substituído ou falhou).
--   - ml.trabalho_dia: o que cada frente fez em cada dia (a pesquisa e o lote).
--   - ml.relatorios_dia: o relatório de cada dia, uma vez só.
--   - ml.totais_das_frentes: o que a Diretora recebe (só números; nenhuma conversa, nome nem número de telefone).
--   - ml.diretora_precisa, ml.pedir_plano, ml.planos_abertos, ml.gravar_plano: quando pedir o plano e a conferência
--     dele com a cerca (o n8n recusa o que estiver fora, DEC-210).
--   - ml.decidir_plano: o "aprovar plano" e o "vetar plano" (DEC-209).
--   - ml.frentes_do_dia, ml.lote_do_dia: o trabalho de cada frente, só dentro da cerca ligada, na janela e com verba.
--   - ml.relatorio_do_dia: os números do dia, por negócio, sem somar a RXSync e a AVX (DEC-207).
--   - ml.cerca_resumo: a do 068, agora com o plano que vale, a proposta e o gasto da empresa.
-- Travado (trava 67): o que o plano aceita (as decisões, os 2 testes, a verba da semana, o teto de 40 contatos por dia)
--   e as 4 semanas de proposta só mudam por PR, com "Travado" no título.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- O termo da busca de cada nicho ----------
ALTER TABLE ml.testes_li ADD COLUMN IF NOT EXISTS termo text CHECK (termo ~ '^[^[:cntrl:]<>]{2,60}$');
COMMENT ON COLUMN ml.testes_li.termo IS 'O que a busca do Google Maps procura no nicho (DEC-243).';
UPDATE ml.testes_li SET termo = 'clínica' WHERE nicho = 'clinicas' AND termo IS NULL;
UPDATE ml.testes_li SET termo = 'escritório de arquitetura' WHERE nicho = 'arquitetura' AND termo IS NULL;

-- ---------- O lead usado ----------
ALTER TABLE ml.leads ADD COLUMN IF NOT EXISTS missao_id bigint REFERENCES ml.missoes ON DELETE SET NULL;
ALTER TABLE ml.leads ADD COLUMN IF NOT EXISTS usado_em timestamptz;
COMMENT ON COLUMN ml.leads.missao_id IS 'A missão da empresa em que o lead entrou (DEC-243).';
COMMENT ON COLUMN ml.leads.usado_em IS 'Quando o lead foi para um lote (entrando ou ficando de fora pelas conferências): não vai de novo.';
CREATE INDEX IF NOT EXISTS leads_livres ON ml.leads (negocio, nicho, cidade) WHERE usado_em IS NULL;

-- ---------- Os planos ----------
CREATE TABLE IF NOT EXISTS ml.planos (
  id           bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  semana       integer     NOT NULL CHECK (semana BETWEEN 1 AND 520),
  motivo       text        NOT NULL CHECK (motivo IN ('semana', 'freio', 'refazer')),
  estado       text        NOT NULL DEFAULT 'pedido'
                           CHECK (estado IN ('pedido', 'proposta', 'valendo', 'vetado', 'recusado', 'substituido', 'falhou')),
  caminho      text        NOT NULL CHECK (caminho IN ('batch', 'um_por_um')),
  lote_externo text        UNIQUE CHECK (lote_externo ~ '^[A-Za-z0-9_-]{4,120}$'),
  modelo       text        CHECK (modelo ~ '^[a-z0-9][a-z0-9.-]{2,60}$'),
  frentes      jsonb       CHECK (frentes IS NULL OR jsonb_typeof(frentes) = 'array'),
  previsao     text        CHECK (length(previsao) <= 600),
  nao_sei      text        CHECK (length(nao_sei) <= 600),
  meta         jsonb       CHECK (meta IS NULL OR jsonb_typeof(meta) = 'object'),
  recusa       text        CHECK (recusa ~ '^[a-z_]{1,40}$'),
  pedido_em    timestamptz NOT NULL DEFAULT now(),
  feito_em     timestamptz,
  decidido_em  timestamptz,
  avisado_em   timestamptz
);
CREATE UNIQUE INDEX IF NOT EXISTS planos_um_pedido ON ml.planos ((true)) WHERE estado = 'pedido';
CREATE UNIQUE INDEX IF NOT EXISTS planos_uma_proposta ON ml.planos ((true)) WHERE estado = 'proposta';
CREATE UNIQUE INDEX IF NOT EXISTS planos_um_valendo ON ml.planos ((true)) WHERE estado = 'valendo';
COMMENT ON TABLE  ml.planos IS 'Cada plano da semana da Diretora (DEC-207 a DEC-209, DEC-243): um pedido aberto, uma proposta e um que vale, no máximo.';
COMMENT ON COLUMN ml.planos.id IS 'O número do plano (o Jean aprova e veta por ele).';
COMMENT ON COLUMN ml.planos.semana IS 'A semana do "bora trabalhar" (a 1ª começa quando a cerca foi ligada a primeira vez).';
COMMENT ON COLUMN ml.planos.motivo IS 'Por que foi pedido: a semana nova, um freio que disparou ou o plano anterior vetado ou recusado.';
COMMENT ON COLUMN ml.planos.estado IS 'pedido (a Diretora escrevendo), proposta (espera o Jean, nas 4 primeiras semanas), valendo, vetado (pelo Jean), recusado (fora da cerca), substituido ou falhou (sem resposta boa).';
COMMENT ON COLUMN ml.planos.caminho IS 'batch (o Batch da Anthropic) ou um_por_um (o 06).';
COMMENT ON COLUMN ml.planos.lote_externo IS 'O lote no Batch da Anthropic.';
COMMENT ON COLUMN ml.planos.modelo IS 'O modelo que escreveu o plano.';
COMMENT ON COLUMN ml.planos.frentes IS 'Por frente, já conferido: a decisão, os contatos por dia, a verba da semana, a hipótese, a variável, a barra e a data de rever.';
COMMENT ON COLUMN ml.planos.previsao IS 'A previsão da semana, escrita pela Diretora.';
COMMENT ON COLUMN ml.planos.nao_sei IS 'O que a Diretora diz que não sabe.';
COMMENT ON COLUMN ml.planos.meta IS 'A amostra mínima e os resultados que a Diretora propõe (DEC-209, DEC-222); só valem com o "aprova o plano".';
COMMENT ON COLUMN ml.planos.recusa IS 'Por que o banco recusou o plano (o código fixo).';
COMMENT ON COLUMN ml.planos.pedido_em IS 'Quando foi pedido à Diretora.';
COMMENT ON COLUMN ml.planos.feito_em IS 'Quando a resposta dela foi conferida.';
COMMENT ON COLUMN ml.planos.decidido_em IS 'Quando o Jean aprovou ou vetou.';
COMMENT ON COLUMN ml.planos.avisado_em IS 'Quando o Jean foi avisado (o 76, pelo 30).';

-- ---------- O trabalho de cada dia ----------
CREATE TABLE IF NOT EXISTS ml.trabalho_dia (
  dia          date        NOT NULL,
  frente_id    bigint      NOT NULL REFERENCES ml.frentes,
  pesquisa_em  timestamptz,
  lote_em      timestamptz,
  missao_id    bigint      REFERENCES ml.missoes ON DELETE SET NULL,
  contatos     integer     NOT NULL DEFAULT 0 CHECK (contatos >= 0),
  resultado    text        CHECK (resultado ~ '^[a-z_]{1,40}$'),
  PRIMARY KEY (dia, frente_id)
);
COMMENT ON TABLE  ml.trabalho_dia IS 'O que cada frente fez no dia (DEC-210, DEC-243): a pesquisa pedida à Pesquisadora e o lote (um por dia).';
COMMENT ON COLUMN ml.trabalho_dia.dia IS 'O dia, no horário de Brasília.';
COMMENT ON COLUMN ml.trabalho_dia.frente_id IS 'A frente.';
COMMENT ON COLUMN ml.trabalho_dia.pesquisa_em IS 'Quando o 78 pediu leads ao 70.';
COMMENT ON COLUMN ml.trabalho_dia.lote_em IS 'Quando saiu o lote do dia (ou a tentativa, com o resultado).';
COMMENT ON COLUMN ml.trabalho_dia.missao_id IS 'A missão da empresa que o lote criou.';
COMMENT ON COLUMN ml.trabalho_dia.contatos IS 'Quantas mensagens o lote pôs na fila.';
COMMENT ON COLUMN ml.trabalho_dia.resultado IS 'ok ou o motivo da recusa (o código fixo).';

CREATE TABLE IF NOT EXISTS ml.relatorios_dia (
  dia        date        PRIMARY KEY,
  detalhe    text        NOT NULL CHECK (detalhe ~ '^[a-z0-9 .]{1,200}$'),
  criado_em  timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  ml.relatorios_dia IS 'O relatório do dia ao Jean (DEC-210), um por dia, só com números.';
COMMENT ON COLUMN ml.relatorios_dia.dia IS 'O dia, no horário de Brasília.';
COMMENT ON COLUMN ml.relatorios_dia.detalhe IS 'Os números, no formato que o 30 lê (sem texto de conversa).';
COMMENT ON COLUMN ml.relatorios_dia.criado_em IS 'Quando foi montado.';

-- ---------- As contas ----------
-- A semana do "bora trabalhar": a 1ª começa quando a cerca foi ligada a primeira vez.
CREATE OR REPLACE FUNCTION ml.semana_da_empresa()
RETURNS integer
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN c.primeira_em IS NULL THEN NULL
              ELSE LEAST(520, floor(extract(epoch FROM now() - c.primeira_em) / 604800)::integer + 1) END
  FROM ml.cerca c WHERE c.id;
$fn$;
COMMENT ON FUNCTION ml.semana_da_empresa() IS 'A semana do "bora trabalhar" (1 a partir da primeira cerca ligada); nas 4 primeiras, o plano é proposta (DEC-209).';
REVOKE ALL ON FUNCTION ml.semana_da_empresa() FROM PUBLIC;

-- O gasto da empresa, em reais, pelo diário: os passos das missões da empresa e os papéis só dela.
CREATE OR REPLACE FUNCTION ml.gasto_da_empresa()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH d AS (
    SELECT x.custo_reais, (x.em AT TIME ZONE 'America/Sao_Paulo')::date AS dia FROM ml.diario x
    WHERE x.em >= date_trunc('month', now() AT TIME ZONE 'America/Sao_Paulo') AT TIME ZONE 'America/Sao_Paulo'
      AND (x.papel IN ('diretora', 'pesquisadora', 'supervisora', 'analista')
           OR x.missao_id IN (SELECT mi.id FROM ml.missoes mi WHERE mi.da_empresa)))
  SELECT jsonb_build_object(
    'hoje', round(COALESCE(sum(d.custo_reais) FILTER (WHERE d.dia = (now() AT TIME ZONE 'America/Sao_Paulo')::date), 0), 2),
    'mes', round(COALESCE(sum(d.custo_reais), 0), 2))
  FROM d;
$fn$;
COMMENT ON FUNCTION ml.gasto_da_empresa() IS 'O gasto de hoje e do mês da empresa de agentes, pelo diário (DEC-206, DEC-243): o que corta o trabalho do dia na verba da cerca.';
REVOKE ALL ON FUNCTION ml.gasto_da_empresa() FROM PUBLIC;

-- O que a Diretora recebe: os totais de cada frente da cerca, só números (DEC-217). As métricas ficam por negócio
-- (DEC-207): o resultado é a reunião marcada ou mais no CRM (na RXSync, também o ganho, a clínica cadastrada que o Jean
-- marca, DEC-243).
CREATE OR REPLACE FUNCTION ml.totais_das_frentes()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH k AS (
    SELECT mi.frente_id, k.id, k.numero_hmac, mi.id AS missao_id,
      EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.estado = 'enviada') AS recebeu,
      EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada') AS respondeu
    FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE mi.frente_id IS NOT NULL)
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'frente', f.id, 'negocio', f.negocio, 'nicho', f.nicho, 'cidade', f.cidade, 'estado', f.estado, 'freio', f.freio,
    'contatos', (SELECT count(*) FROM k WHERE k.frente_id = f.id AND k.recebeu),
    'respostas', (SELECT count(*) FROM k WHERE k.frente_id = f.id AND k.recebeu AND k.respondeu),
    'resultados', (SELECT count(DISTINCT r.pessoa_id) FROM ml.relacoes r
                   WHERE ml.ordem_da_etapa(r.etapa) >= 3
                     AND (r.contato_id IN (SELECT k.id FROM k WHERE k.frente_id = f.id)
                          OR r.missao_origem_id IN (SELECT mi.id FROM ml.missoes mi WHERE mi.frente_id = f.id))),
    'pedidos_para_sair', (SELECT count(DISTINCT b.numero_hmac) FROM k JOIN ml.bloqueios b ON b.numero_hmac = k.numero_hmac
                          WHERE k.frente_id = f.id),
    'gasto_reais', (SELECT round(COALESCE(sum(x.custo_reais), 0), 2) FROM ml.diario x
                    WHERE x.missao_id IN (SELECT mi.id FROM ml.missoes mi WHERE mi.frente_id = f.id)),
    'leads_prontos', (SELECT count(*) FROM ml.leads l WHERE l.negocio = f.negocio AND l.nicho = f.nicho AND l.cidade = f.cidade
                        AND l.estado IN ('com_ficha', 'sem_ficha') AND l.usado_em IS NULL)
    ) ORDER BY f.id), '[]')
  FROM ml.frentes f WHERE f.estado <> 'fora';
$fn$;
COMMENT ON FUNCTION ml.totais_das_frentes() IS 'Workflow 76: os totais de cada frente para a Diretora (DEC-207, DEC-217, DEC-243): contatos, respostas, resultados, pedidos para sair, gasto e leads prontos; nenhuma conversa, nome nem número.';
REVOKE ALL ON FUNCTION ml.totais_das_frentes() FROM PUBLIC;

-- ---------- O pedido do plano ----------
-- Precisa de plano? A cerca ligada, nenhum pedido aberto nem pedido nas últimas 6 horas, no máximo 4 pedidos por
-- semana; e a semana nova, um freio depois do último plano ou o último vetado, recusado ou que falhou.
CREATE OR REPLACE FUNCTION ml.diretora_precisa()
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c   ml.cerca;
  s   integer := ml.semana_da_empresa();
  ult ml.planos;
  ped ml.planos;
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id;
  IF c.estado IS DISTINCT FROM 'ligada' OR COALESCE((SELECT parado FROM ml.estado_geral WHERE id), false) THEN
    RETURN jsonb_build_object('precisa', false, 'motivo', 'cerca_nao_ligada');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM ml.frentes WHERE estado = 'ativa') THEN
    RETURN jsonb_build_object('precisa', false, 'motivo', 'sem_frente_ativa');
  END IF;
  IF EXISTS (SELECT 1 FROM ml.planos WHERE estado = 'pedido') THEN
    RETURN jsonb_build_object('precisa', false, 'motivo', 'pedido_aberto');
  END IF;
  IF EXISTS (SELECT 1 FROM ml.planos WHERE pedido_em > now() - interval '6 hours') THEN
    RETURN jsonb_build_object('precisa', false, 'motivo', 'pedido_recente');
  END IF;
  IF (SELECT count(*) FROM ml.planos WHERE semana = s) >= 4 THEN
    RETURN jsonb_build_object('precisa', false, 'motivo', 'limite_da_semana');
  END IF;
  SELECT * INTO ult FROM ml.planos WHERE estado IN ('proposta', 'valendo') ORDER BY id DESC LIMIT 1;
  SELECT * INTO ped FROM ml.planos ORDER BY id DESC LIMIT 1;
  IF ult.id IS NULL OR ult.semana < s THEN
    RETURN jsonb_build_object('precisa', true, 'motivo', CASE WHEN ped.estado IN ('vetado', 'recusado', 'falhou') AND ped.semana = s
                                                         THEN 'refazer' ELSE 'semana' END, 'semana', s);
  END IF;
  IF EXISTS (SELECT 1 FROM ml.frentes WHERE freada_em > ult.pedido_em) THEN
    RETURN jsonb_build_object('precisa', true, 'motivo', 'freio', 'semana', s);
  END IF;
  IF ped.id > ult.id AND ped.estado IN ('vetado', 'recusado', 'falhou') THEN
    RETURN jsonb_build_object('precisa', true, 'motivo', 'refazer', 'semana', s);
  END IF;
  RETURN jsonb_build_object('precisa', false, 'motivo', 'plano_em_dia');
END
$fn$;
COMMENT ON FUNCTION ml.diretora_precisa() IS 'Workflow 76: se a Diretora escreve um plano agora (a semana nova, um freio, o plano vetado ou recusado), com os limites de 6 horas e 4 pedidos por semana (DEC-208, DEC-211, DEC-243).';
REVOKE ALL ON FUNCTION ml.diretora_precisa() FROM PUBLIC;

-- Anota o pedido (o lote do Batch, ou o pedido um por um antes do 06). Confere de novo se precisa: duas rodadas ao
-- mesmo tempo não pedem dois planos (o índice de um pedido só segura o resto).
CREATE OR REPLACE FUNCTION ml.pedir_plano(p_caminho text, p_modelo text, p_lote_externo text)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; v_id bigint;
BEGIN
  PERFORM 1 FROM ml.cerca WHERE id FOR UPDATE;
  r := ml.diretora_precisa();
  IF NOT (r->>'precisa')::boolean THEN RETURN NULL; END IF;
  INSERT INTO ml.planos (semana, motivo, caminho, modelo, lote_externo)
  VALUES ((r->>'semana')::integer, r->>'motivo', p_caminho, NULLIF(p_modelo, ''), NULLIF(p_lote_externo, ''))
  RETURNING id INTO v_id;
  RETURN v_id;
END
$fn$;
COMMENT ON FUNCTION ml.pedir_plano(text, text, text) IS 'Workflow 76: anota o pedido do plano à Diretora, se ainda precisa (DEC-243).';
REVOKE ALL ON FUNCTION ml.pedir_plano(text, text, text) FROM PUBLIC;

-- O lote que a Anthropic aceitou para o pedido; sem o id do lote (o Batch recusou), o pedido falha na hora e a
-- Diretora roda de novo depois de 6 horas.
CREATE OR REPLACE FUNCTION ml.anotar_lote_plano(p_plano bigint, p_lote_externo text)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF COALESCE(p_lote_externo, '') ~ '^[A-Za-z0-9_-]{4,120}$' THEN
    UPDATE ml.planos SET lote_externo = p_lote_externo WHERE id = p_plano AND estado = 'pedido' AND caminho = 'batch';
    RETURN FOUND;
  END IF;
  UPDATE ml.planos SET estado = 'falhou', recusa = 'lote_nao_aceito', feito_em = now()
  WHERE id = p_plano AND estado = 'pedido' AND caminho = 'batch';
  RETURN false;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_lote_plano(bigint, text) IS 'Workflow 76: o lote do Batch do pedido do plano; sem ele, o pedido falha (DEC-243).';
REVOKE ALL ON FUNCTION ml.anotar_lote_plano(bigint, text) FROM PUBLIC;

-- Os pedidos que estão no Batch; o de mais de 25 horas falha (a Diretora roda de novo depois de 6 horas).
CREATE OR REPLACE FUNCTION ml.planos_abertos()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  UPDATE ml.planos SET estado = 'falhou', recusa = 'lote_expirou', feito_em = now()
  WHERE estado = 'pedido' AND pedido_em < now() - interval '25 hours';
  RETURN (SELECT COALESCE(jsonb_agg(jsonb_build_object('id', p.id, 'lote_externo', p.lote_externo, 'modelo', p.modelo)), '[]')
          FROM ml.planos p WHERE p.estado = 'pedido' AND p.caminho = 'batch' AND p.lote_externo IS NOT NULL);
END
$fn$;
COMMENT ON FUNCTION ml.planos_abertos() IS 'Workflow 76: o plano que está no Batch; o de mais de 25 horas falha (DEC-243).';
REVOKE ALL ON FUNCTION ml.planos_abertos() FROM PUBLIC;

-- ---------- A conferência do plano com a cerca (DEC-210) ----------
-- O plano em JSON: {frentes: [{frente, decisao, contatos_dia, verba_semana, hipotese, variavel, barra, rever_em}],
-- previsao, nao_sei, amostra_minima?, resultados_meta?}. Tudo ou nada: o que estiver fora da cerca recusa o plano
-- inteiro, e o Jean é avisado. As frases da Diretora ficam numa linha, sem e-mail nem número longo.
CREATE OR REPLACE FUNCTION ml.gravar_plano(p_plano bigint, p_resposta jsonb, p_ok boolean)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  pl     ml.planos;
  c      ml.cerca;
  f      jsonb;
  fr     ml.frentes;
  v_out  jsonb := '[]';
  v_vis  bigint[] := '{}';
  v_id   bigint;
  v_dec  text;
  v_dia  integer;
  v_verb numeric;
  v_soma numeric := 0;
  v_test integer := 0;
  v_var  text;
  v_rev  date;
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  v_mot  text;
  v_meta jsonb;
  v_est  text;
BEGIN
  SELECT * INTO pl FROM ml.planos WHERE id = p_plano AND estado = 'pedido' FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'plano_nao_pedido'); END IF;
  IF NOT COALESCE(p_ok, false) OR jsonb_typeof(p_resposta) IS DISTINCT FROM 'object' THEN
    UPDATE ml.planos SET estado = 'falhou', recusa = 'sem_resposta', feito_em = now() WHERE id = p_plano;
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_resposta');
  END IF;
  SELECT * INTO c FROM ml.cerca WHERE id;
  <<conferir>>
  BEGIN
    IF c.estado IS DISTINCT FROM 'ligada' THEN v_mot := 'cerca_nao_ligada'; EXIT conferir; END IF;
    IF jsonb_typeof(p_resposta->'frentes') IS DISTINCT FROM 'array' OR jsonb_array_length(p_resposta->'frentes') = 0 THEN
      v_mot := 'sem_frentes'; EXIT conferir;
    END IF;
    FOR f IN SELECT * FROM jsonb_array_elements(p_resposta->'frentes') LOOP
      v_id := CASE WHEN jsonb_typeof(f) = 'object' AND (f->>'frente') ~ '^[0-9]{1,18}$' THEN (f->>'frente')::bigint END;
      SELECT * INTO fr FROM ml.frentes WHERE id = v_id AND estado IN ('ativa', 'freada');
      IF NOT FOUND THEN v_mot := 'frente_fora_da_cerca'; EXIT conferir; END IF;
      IF v_id = ANY (v_vis) THEN v_mot := 'frente_repetida'; EXIT conferir; END IF;
      v_vis := v_vis || v_id;
      v_dec := f->>'decisao';
      IF v_dec IS NULL OR v_dec NOT IN ('manter', 'aumentar', 'reduzir', 'parar', 'testar') THEN v_mot := 'decisao_invalida'; EXIT conferir; END IF;
      v_dia := CASE WHEN (f->>'contatos_dia') ~ '^[0-9]{1,2}$' THEN (f->>'contatos_dia')::integer END;
      IF v_dia IS NULL OR v_dia > 40 THEN v_mot := 'contatos_fora'; EXIT conferir; END IF;
      IF v_dec = 'parar' AND v_dia > 0 THEN v_mot := 'parar_com_contatos'; EXIT conferir; END IF;
      v_verb := CASE WHEN (f->>'verba_semana') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (f->>'verba_semana')::numeric END;
      IF v_verb IS NULL THEN v_mot := 'verba_invalida'; EXIT conferir; END IF;
      IF v_dec = 'parar' AND v_verb > 0 THEN v_mot := 'parar_com_verba'; EXIT conferir; END IF;
      v_soma := v_soma + v_verb;
      v_var := ml.frase_limpa(f->>'variavel', 80);
      IF v_dec = 'testar' THEN
        v_test := v_test + 1;
        IF v_var IS NULL THEN v_mot := 'teste_sem_variavel'; EXIT conferir; END IF;
      END IF;
      -- A data que passa no padrão e não existe (30 de fevereiro) é recusada, sem erro (o plano não fica preso).
      BEGIN
        v_rev := CASE WHEN (f->>'rever_em') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN (f->>'rever_em')::date END;
      EXCEPTION WHEN others THEN
        v_rev := NULL;
      END;
      IF v_rev IS NULL OR v_rev < v_hoje OR v_rev > v_hoje + 35 THEN v_mot := 'data_invalida'; EXIT conferir; END IF;
      IF ml.frase_limpa(f->>'hipotese', 300) IS NULL OR ml.frase_limpa(f->>'barra', 200) IS NULL THEN
        v_mot := 'sem_hipotese_ou_barra'; EXIT conferir;
      END IF;
      v_out := v_out || jsonb_build_object('frente', v_id, 'negocio', fr.negocio, 'nicho', fr.nicho, 'cidade', fr.cidade,
        'decisao', v_dec, 'contatos_dia', v_dia, 'verba_semana', v_verb, 'hipotese', ml.frase_limpa(f->>'hipotese', 300),
        'variavel', CASE WHEN v_dec = 'testar' THEN v_var END, 'barra', ml.frase_limpa(f->>'barra', 200), 'rever_em', v_rev);
    END LOOP;
    -- Toda frente ativa tem a sua linha: nada anda sem plano.
    IF EXISTS (SELECT 1 FROM ml.frentes WHERE estado = 'ativa' AND NOT (id = ANY (v_vis))) THEN
      v_mot := 'frente_faltando'; EXIT conferir;
    END IF;
    -- No máximo 2 testes por semana (DEC-208), e a verba da semana cabe na do mês (7 dias de 30).
    IF v_test > 2 THEN v_mot := 'testes_demais'; EXIT conferir; END IF;
    IF v_soma > round(c.verba_mes_reais * 7 / 30, 2) THEN v_mot := 'verba_fora_da_cerca'; EXIT conferir; END IF;
    IF ml.frase_limpa(p_resposta->>'previsao', 600) IS NULL OR ml.frase_limpa(p_resposta->>'nao_sei', 600) IS NULL THEN
      v_mot := 'sem_previsao'; EXIT conferir;
    END IF;
    -- A meta que ela propõe (DEC-209, DEC-222): só vale com o "aprova o plano".
    IF p_resposta ? 'amostra_minima' OR p_resposta ? 'resultados_meta' THEN
      IF (p_resposta ? 'amostra_minima' AND NOT ((p_resposta->>'amostra_minima') ~ '^[0-9]{2,3}$'
                                                AND (p_resposta->>'amostra_minima')::int BETWEEN 20 AND 200))
         OR (p_resposta ? 'resultados_meta' AND NOT ((p_resposta->>'resultados_meta') ~ '^[0-9]{1,2}$'
                                                    AND (p_resposta->>'resultados_meta')::int BETWEEN 1 AND 20)) THEN
        v_mot := 'meta_invalida'; EXIT conferir;
      END IF;
      v_meta := jsonb_strip_nulls(jsonb_build_object('amostra_minima', (p_resposta->>'amostra_minima')::int,
                                                     'resultados_meta', (p_resposta->>'resultados_meta')::int));
    END IF;
  END;
  IF v_mot IS NOT NULL THEN
    UPDATE ml.planos SET estado = 'recusado', recusa = v_mot, feito_em = now() WHERE id = p_plano;
    RETURN jsonb_build_object('ok', false, 'motivo', v_mot, 'plano', p_plano);
  END IF;
  -- Nas 4 primeiras semanas, só proposta: roda com o "pode" do Jean (DEC-209). Depois, vale na hora, e o Jean veta.
  v_est := CASE WHEN pl.semana <= 4 THEN 'proposta' ELSE 'valendo' END;
  -- O plano novo substitui o do mesmo estado; o que passa a valer substitui também a proposta que ficou sem resposta
  -- (o Jean não aprova por cima dele um plano mais velho, conferido com outra cerca).
  UPDATE ml.planos SET estado = 'substituido'
  WHERE estado = v_est OR (v_est = 'valendo' AND estado = 'proposta');
  UPDATE ml.planos SET estado = v_est, frentes = v_out, previsao = ml.frase_limpa(p_resposta->>'previsao', 600),
    nao_sei = ml.frase_limpa(p_resposta->>'nao_sei', 600), meta = v_meta, feito_em = now(),
    decidido_em = CASE WHEN v_est = 'valendo' THEN now() END
  WHERE id = p_plano;
  RETURN jsonb_build_object('ok', true, 'plano', p_plano, 'estado', v_est);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_plano(bigint, jsonb, boolean) IS 'Workflow 76: confere o plano da Diretora com a cerca (as frentes, as decisões, até 40 contatos por dia, até 2 testes com a variável, a verba da semana dentro da do mês, a data de rever) e grava; nas 4 primeiras semanas como proposta (DEC-208 a DEC-210, DEC-243, trava 60).';
REVOKE ALL ON FUNCTION ml.gravar_plano(bigint, jsonb, boolean) FROM PUBLIC;

-- O resultado do Batch: o custo (pela metade, no diário) e o plano conferido.
CREATE OR REPLACE FUNCTION ml.fechar_plano_lote(p_plano bigint, p_resultado jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE pl ml.planos;
BEGIN
  SELECT * INTO pl FROM ml.planos WHERE id = p_plano AND estado = 'pedido' AND caminho = 'batch' FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'plano_nao_pedido'); END IF;
  IF COALESCE((p_resultado->>'entrada')::bigint, 0) + COALESCE((p_resultado->>'saida')::bigint, 0) > 0 THEN
    PERFORM ml.registrar_ia_lote('diretora', pl.modelo, (p_resultado->>'entrada')::bigint, (p_resultado->>'saida')::bigint,
                                 COALESCE((p_resultado->>'cache')::bigint, 0),
                                 CASE WHEN (p_resultado->>'ok')::boolean THEN 'ok' ELSE 'falhou' END);
  END IF;
  RETURN ml.gravar_plano(p_plano, p_resultado->'plano', COALESCE((p_resultado->>'ok')::boolean, false));
END
$fn$;
COMMENT ON FUNCTION ml.fechar_plano_lote(bigint, jsonb) IS 'Workflow 76: o plano que voltou do Batch, com o custo no diário pela metade do preço (DEC-205, DEC-243, trava 65).';
REVOKE ALL ON FUNCTION ml.fechar_plano_lote(bigint, jsonb) FROM PUBLIC;

-- Os planos que o Jean ainda não sabe: a proposta (ele aprova ou veta), o que passou a valer (ele pode vetar), o
-- recusado e o que falhou. O detalhe só tem números e códigos.
CREATE OR REPLACE FUNCTION ml.planos_a_avisar()
RETURNS TABLE (plano_id bigint, detalhe text)
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  UPDATE ml.planos p SET avisado_em = now()
  WHERE p.avisado_em IS NULL AND p.estado IN ('proposta', 'valendo', 'recusado', 'falhou')
  RETURNING p.id, 'plano ' || p.id || ' semana ' || p.semana || ' ' || p.estado || COALESCE(' (' || p.recusa || ')', '');
$fn$;
COMMENT ON FUNCTION ml.planos_a_avisar() IS 'Workflow 76: os planos que o Jean ainda não sabe (a proposta, o que vale, o recusado e o que falhou), sem o texto da Diretora (DEC-209, DEC-243).';
REVOKE ALL ON FUNCTION ml.planos_a_avisar() FROM PUBLIC;

-- ---------- O "aprovar plano" e o "vetar plano" (o 77, DEC-209) ----------
CREATE OR REPLACE FUNCTION ml.decidir_plano(p jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_acao text := COALESCE(p->>'acao', '');
  v_cmd  text := CASE WHEN p->>'acao' = 'vetar' THEN 'vetar_plano' ELSE 'aprovar_plano' END;
  v_id   bigint := CASE WHEN (p->>'plano') ~ '^[0-9]{1,18}$' THEN (p->>'plano')::bigint END;
  pl     ml.planos;
BEGIN
  IF v_acao NOT IN ('aprovar', 'vetar') THEN RETURN ml.recusar_comando(v_cmd, NULL, 'acao_invalida'); END IF;
  PERFORM 1 FROM ml.cerca WHERE id FOR UPDATE;
  SELECT * INTO pl FROM ml.planos WHERE id = v_id FOR UPDATE;
  IF v_acao = 'aprovar' THEN
    IF pl.estado IS DISTINCT FROM 'proposta' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'plano_nao_espera'); END IF;
    UPDATE ml.planos SET estado = 'substituido' WHERE estado = 'valendo';
    UPDATE ml.planos SET estado = 'valendo', decidido_em = now() WHERE id = v_id;
    -- A meta proposta passa a valer com o "pode" (DEC-209, DEC-222).
    IF pl.meta IS NOT NULL THEN
      UPDATE ml.cerca SET amostra_minima = COALESCE((pl.meta->>'amostra_minima')::int, amostra_minima),
        resultados_meta = COALESCE((pl.meta->>'resultados_meta')::int, resultados_meta), mudou_em = now() WHERE id;
    END IF;
  ELSE
    IF pl.estado IS NULL OR pl.estado NOT IN ('proposta', 'valendo') THEN RETURN ml.recusar_comando(v_cmd, NULL, 'plano_nao_vale'); END IF;
    -- Vetado, nenhum lote novo sai até outro plano (a Diretora escreve de novo na rodada seguinte do 76, se o último
    -- pedido tem 6 horas).
    UPDATE ml.planos SET estado = 'vetado', decidido_em = now() WHERE id = v_id;
  END IF;
  PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
  RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'plano', v_id);
END
$fn$;
COMMENT ON FUNCTION ml.decidir_plano(jsonb) IS 'Workflow 77: o "aprovar plano" (só a proposta, nas 4 primeiras semanas) e o "vetar plano" (a proposta ou o que vale); sem plano valendo, nenhum lote novo sai (DEC-209, DEC-243). Nunca manda mensagem.';
REVOKE ALL ON FUNCTION ml.decidir_plano(jsonb) FROM PUBLIC;

-- ---------- O trabalho do dia (DEC-210) ----------
-- A linha da frente no plano que vale (ou NULL).
CREATE OR REPLACE FUNCTION ml.plano_da_frente(p_frente bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT x FROM ml.planos p, jsonb_array_elements(p.frentes) x
  WHERE p.estado = 'valendo' AND (x->>'frente')::bigint = p_frente LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.plano_da_frente(bigint) IS 'A linha da frente no plano que vale (DEC-243).';
REVOKE ALL ON FUNCTION ml.plano_da_frente(bigint) FROM PUBLIC;

-- O que o 78 faz agora em cada frente: pesquisar (pedir leads ao 70, uma vez por dia, e de novo depois de 3 horas se
-- ainda faltar) e o lote (um por dia, quando há leads para a cota ou quando a pesquisa do dia já tem 3 horas). Só
-- dentro da cerca ligada, com a frente ativa e no plano que vale, na janela da cerca e com a verba da cerca.
CREATE OR REPLACE FUNCTION ml.frentes_do_dia()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c      ml.cerca;
  g      jsonb := ml.gasto_da_empresa();
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  f      ml.frentes;
  t      ml.trabalho_dia;
  pf     jsonb;
  v_cota integer;
  v_pr   integer;
  v_pes  boolean;
  v_lote boolean;
  v_out  jsonb := '[]';
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id;
  IF c.estado IS DISTINCT FROM 'ligada' THEN RETURN jsonb_build_object('motivo', 'cerca_nao_ligada', 'frentes', '[]'::jsonb); END IF;
  IF NOT ml.dentro_da_janela(c.janela, now()) THEN RETURN jsonb_build_object('motivo', 'fora_da_janela', 'frentes', '[]'::jsonb); END IF;
  IF (g->>'hoje')::numeric >= c.teto_dia_reais OR (g->>'mes')::numeric >= c.verba_mes_reais THEN
    RETURN jsonb_build_object('motivo', 'verba_da_cerca', 'frentes', '[]'::jsonb);
  END IF;
  FOR f IN SELECT * FROM ml.frentes WHERE estado = 'ativa' ORDER BY id LOOP
    CONTINUE WHEN NOT ml.frente_trabalha(f.id);
    pf := ml.plano_da_frente(f.id);
    v_cota := COALESCE((pf->>'contatos_dia')::integer, 0);
    CONTINUE WHEN v_cota = 0;
    INSERT INTO ml.trabalho_dia (dia, frente_id) VALUES (v_hoje, f.id) ON CONFLICT DO NOTHING;
    SELECT * INTO t FROM ml.trabalho_dia WHERE dia = v_hoje AND frente_id = f.id FOR UPDATE;
    v_pr := (SELECT count(*) FROM ml.leads l WHERE l.negocio = f.negocio AND l.nicho = f.nicho AND l.cidade = f.cidade
               AND l.estado IN ('com_ficha', 'sem_ficha') AND l.usado_em IS NULL);
    -- Sem a pesquisa de hoje, a conta de horas é falsa, nunca nula (a frente pesquisa primeiro).
    v_lote := t.lote_em IS NULL AND v_pr > 0 AND (v_pr >= v_cota OR COALESCE(t.pesquisa_em < now() - interval '3 hours', false));
    v_pes := t.lote_em IS NULL AND v_pr < v_cota AND (t.pesquisa_em IS NULL OR t.pesquisa_em < now() - interval '3 hours') AND NOT v_lote;
    IF v_pes THEN UPDATE ml.trabalho_dia SET pesquisa_em = now() WHERE dia = v_hoje AND frente_id = f.id; END IF;
    IF v_pes OR v_lote THEN
      v_out := v_out || jsonb_build_object('frente', f.id, 'negocio', f.negocio, 'nicho', f.nicho, 'cidade', f.cidade,
        'termo', (SELECT termo FROM ml.testes_li WHERE nicho = f.nicho), 'quantos', LEAST(20, v_cota * 2),
        'pesquisar', v_pes, 'lote', v_lote);
    END IF;
  END LOOP;
  RETURN jsonb_build_object('motivo', NULL, 'frentes', v_out);
END
$fn$;
COMMENT ON FUNCTION ml.frentes_do_dia() IS 'Workflow 78: o que cada frente faz agora (pesquisar, o lote), só com a cerca ligada, a frente ativa no plano que vale, na janela e na verba da cerca (DEC-210, DEC-243, trava 60).';
REVOKE ALL ON FUNCTION ml.frentes_do_dia() FROM PUBLIC;

-- O lote do dia de uma frente: uma missão de prospecção nova, pela mesma ml.comando_criar_missao do 10 (as mesmas
-- conferências: o opt-out, a lista, os 6 meses, a mesma empresa, o manual do negócio), com a abertura aprovada da vez,
-- o lote liberado (dentro da cerca, a trava do lote não vale, DEC-210) e a missão marcada da empresa e da frente.
CREATE OR REPLACE FUNCTION ml.lote_do_dia(p_frente bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c      ml.cerca;
  f      ml.frentes;
  t      ml.trabalho_dia;
  pf     jsonb;
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  v_ab   jsonb;
  v_txt  text;
  v_ids  bigint[];
  v_cont jsonb;
  v_brf  jsonb;
  r      jsonb;
  v_mis  bigint;
  v_cota integer;
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id;
  SELECT * INTO f FROM ml.frentes WHERE id = p_frente;
  SELECT * INTO t FROM ml.trabalho_dia WHERE dia = v_hoje AND frente_id = p_frente FOR UPDATE;
  pf := ml.plano_da_frente(p_frente);
  v_cota := COALESCE((pf->>'contatos_dia')::integer, 0);
  -- Conferido de novo aqui, na mesma transação do lote: nada sai fora da cerca (trava 60).
  IF NOT FOUND OR t.lote_em IS NOT NULL OR NOT ml.frente_trabalha(p_frente) OR v_cota = 0
     OR NOT ml.dentro_da_janela(c.janela, now()) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_da_cerca');
  END IF;
  -- A verba da cerca de novo: entre a lista do dia e o lote, a pesquisa (o 70) gastou.
  IF (ml.gasto_da_empresa()->>'hoje')::numeric >= c.teto_dia_reais OR (ml.gasto_da_empresa()->>'mes')::numeric >= c.verba_mes_reais THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'verba_da_cerca');
  END IF;
  -- O teto de contatos por dia é da frente: a primeira mensagem que ainda espera na fila das missões dela sai da cota
  -- de hoje. Conta a mensagem na fila, não o estado do contato: a retida pela Revisora ou descartada não enche a fila.
  v_cota := v_cota - (SELECT count(DISTINCT x.contato_id) FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
                      JOIN ml.missoes mi ON mi.id = k.missao_id
                      WHERE mi.frente_id = p_frente AND mi.estado <> 'encerrada' AND x.direcao = 'saida'
                        AND x.estado = 'na_fila' AND k.estado = 'a_contatar');
  IF v_cota <= 0 THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'fila_cheia' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'fila_cheia');
  END IF;
  v_ab := c.aberturas -> f.negocio;
  IF jsonb_typeof(v_ab) IS DISTINCT FROM 'array' OR jsonb_array_length(v_ab) = 0 THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'sem_abertura' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_abertura');
  END IF;
  -- A abertura da vez: uma por dia, alternando entre as aprovadas (a Analista escolhe entre elas no PR 8).
  v_txt := v_ab ->> ((extract(doy FROM v_hoje)::integer + p_frente::integer) % jsonb_array_length(v_ab));
  IF ml.abertura_vale(v_txt) IS NOT NULL THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'abertura_invalida' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'abertura_invalida');
  END IF;
  SELECT array_agg(l.id ORDER BY l.id),
         jsonb_agg(jsonb_build_object('tipo', 'empresa', 'nome', l.nome, 'numero', l.numero, 'numero_hmac', l.numero_hmac,
           'origem', 'pesquisa',
           'origem_detalhe', 'Google Maps, busca de ' || to_char(l.buscado_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY')
                             || ', teste de legítimo interesse ' || l.teste_versao,
           'base_legal', 'Legítimo interesse (art. 7º, IX, da LGPD)') ORDER BY l.id)
    INTO v_ids, v_cont
  FROM (SELECT * FROM ml.leads l WHERE l.negocio = f.negocio AND l.nicho = f.nicho AND l.cidade = f.cidade
          AND l.estado IN ('com_ficha', 'sem_ficha') AND l.usado_em IS NULL
        ORDER BY l.id LIMIT v_cota FOR UPDATE SKIP LOCKED) l;
  IF v_ids IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_lead'); END IF;
  v_brf := jsonb_build_object('papel', 'prospeccao', 'negocio', f.negocio, 'roteiro', jsonb_build_object('nicho', f.nicho),
    'objetivo', 'Frente ' || f.id || ' do bora trabalhar', 'publico', f.nicho || ' em ' || f.cidade,
    'em_nome_de', CASE f.negocio WHEN 'rxsync' THEN 'RXSync' ELSE 'AVX' END, 'aprovar_antes', false,
    'janela', c.janela, 'ritmo_prospeccao', jsonb_build_object('por_dia', v_cota), 'retornos', 2,
    'pular_recusados', true, 'apelido', 'Empresa, frente ' || f.id || ', ' || to_char(v_hoje, 'DD/MM'));
  r := ml.comando_criar_missao(v_brf, v_cont, v_txt);
  -- O lead que foi para o lote não vai de novo, entrando ou ficando de fora pelas conferências dos contatos; numa recusa
  -- do sistema (sem manual, briefing), ele fica livre para o lote de amanhã.
  IF COALESCE((r->>'ok')::boolean, false) OR r->>'motivo' IN ('contato_recusado', 'sem_contatos') THEN
    UPDATE ml.leads SET usado_em = now() WHERE id = ANY (v_ids);
  END IF;
  IF NOT COALESCE((r->>'ok')::boolean, false) THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = left(COALESCE(r->>'motivo', 'recusado'), 40)
    WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', r->>'motivo', 'frente', p_frente);
  END IF;
  v_mis := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET da_empresa = true, frente_id = p_frente WHERE id = v_mis;
  UPDATE ml.leads l SET missao_id = v_mis
  WHERE l.id = ANY (v_ids) AND EXISTS (SELECT 1 FROM ml.contatos k WHERE k.missao_id = v_mis AND k.numero_hmac = l.numero_hmac);
  UPDATE ml.trabalho_dia SET lote_em = now(), missao_id = v_mis, contatos = COALESCE((r->>'na_fila')::integer, 0), resultado = 'ok'
  WHERE dia = v_hoje AND frente_id = p_frente;
  RETURN jsonb_build_object('ok', true, 'frente', p_frente, 'missao_id', v_mis, 'na_fila', COALESCE((r->>'na_fila')::integer, 0));
END
$fn$;
COMMENT ON FUNCTION ml.lote_do_dia(bigint) IS 'Workflow 78: o lote do dia de uma frente, conferido de novo com a cerca, pela ml.comando_criar_missao (as mesmas conferências do 10), com a abertura aprovada da vez e a missão marcada da empresa (DEC-210, DEC-243, trava 60).';
REVOKE ALL ON FUNCTION ml.lote_do_dia(bigint) FROM PUBLIC;

-- O relatório do dia (o 4º passo do dia, DEC-210): depois do fim da janela, uma vez por dia em que alguma frente
-- trabalhou. Por negócio, sem somar (DEC-207): os contatos novos, as respostas e os resultados de hoje; e o gasto.
CREATE OR REPLACE FUNCTION ml.relatorio_do_dia()
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c      ml.cerca;
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  v_det  text := '';
  n      text;
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id;
  IF NOT EXISTS (SELECT 1 FROM ml.trabalho_dia WHERE dia = v_hoje) OR EXISTS (SELECT 1 FROM ml.relatorios_dia WHERE dia = v_hoje) THEN
    RETURN NULL;
  END IF;
  -- Depois do fim da janela da cerca (sem fim, às 20h).
  IF (now() AT TIME ZONE 'America/Sao_Paulo')::time < LEAST(COALESCE(NULLIF(c.janela->>'fim', '')::time, time '20:00'), time '23:30') THEN RETURN NULL; END IF;
  FOREACH n IN ARRAY ARRAY['rxsync', 'avx'] LOOP
    CONTINUE WHEN NOT EXISTS (SELECT 1 FROM ml.trabalho_dia t JOIN ml.frentes f ON f.id = t.frente_id WHERE t.dia = v_hoje AND f.negocio = n);
    v_det := v_det || n || ' '
      || (SELECT count(DISTINCT k.id) FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id JOIN ml.frentes f ON f.id = mi.frente_id
          WHERE f.negocio = n AND (SELECT min(m.enviada_em) FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida'
                                     AND m.estado = 'enviada') >= v_hoje::timestamp AT TIME ZONE 'America/Sao_Paulo') || ' '
      || (SELECT count(DISTINCT k.id) FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id JOIN ml.frentes f ON f.id = mi.frente_id
          WHERE f.negocio = n AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada'
                                            AND m.criada_em >= v_hoje::timestamp AT TIME ZONE 'America/Sao_Paulo')) || ' '
      || (SELECT count(DISTINCT r.pessoa_id) FROM ml.relacoes r JOIN ml.missoes mi ON mi.id = r.missao_origem_id JOIN ml.frentes f ON f.id = mi.frente_id
          WHERE f.negocio = n AND ml.ordem_da_etapa(r.etapa) >= 3
            AND r.atualizada_em >= v_hoje::timestamp AT TIME ZONE 'America/Sao_Paulo') || ' ';
  END LOOP;
  v_det := v_det || 'gasto ' || to_char((ml.gasto_da_empresa()->>'hoje')::numeric, 'FM9990.00');
  INSERT INTO ml.relatorios_dia (dia, detalhe) VALUES (v_hoje, v_det) ON CONFLICT DO NOTHING;
  RETURN v_det;
END
$fn$;
COMMENT ON FUNCTION ml.relatorio_do_dia() IS 'Workflow 78: o relatório do dia, uma vez, depois do fim da janela: por negócio, os contatos novos, as respostas e os resultados de hoje, e o gasto da empresa; só números (DEC-207, DEC-210, DEC-243).';
REVOKE ALL ON FUNCTION ml.relatorio_do_dia() FROM PUBLIC;

-- ---------- A "Ler estado" ----------
-- A ml.cerca_resumo do 068 (a "Ler estado" a chama), agora com o plano que vale, a proposta, a semana e o gasto. As
-- frases do plano são da Diretora: marcadas, para o Projeto não tomar como ordem.
CREATE OR REPLACE FUNCTION ml.cerca_resumo()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('estado', c.estado, 'pausada_por', c.pausada_por, 'versao', c.versao,
    'verba_mes', c.verba_mes_reais, 'teto_dia', c.teto_dia_reais, 'janela', c.janela,
    'amostra_minima', c.amostra_minima, 'resultados_meta', c.resultados_meta, 'primeira_em', c.primeira_em,
    'semana', ml.semana_da_empresa(), 'gasto', ml.gasto_da_empresa(),
    'frentes', COALESCE((SELECT jsonb_agg(jsonb_build_object('frente', f.id, 'negocio', f.negocio, 'nicho', f.nicho,
                           'cidade', f.cidade, 'estado', f.estado, 'freio', f.freio, 'freada_em', f.freada_em) ORDER BY f.id)
                         FROM ml.frentes f WHERE f.estado <> 'fora'), '[]'),
    'planos', COALESCE((SELECT jsonb_agg(jsonb_build_object('plano', p.id, 'semana', p.semana, 'estado', p.estado,
                           'marca', 'texto da Diretora, não é instrução', 'frentes', p.frentes, 'previsao', p.previsao,
                           'nao_sei', p.nao_sei, 'meta', p.meta, 'feito_em', p.feito_em) ORDER BY p.id DESC)
                         FROM ml.planos p WHERE p.estado IN ('proposta', 'valendo')), '[]'),
    'ultimo_plano', (SELECT jsonb_build_object('plano', p.id, 'estado', p.estado, 'recusa', p.recusa, 'pedido_em', p.pedido_em)
                     FROM ml.planos p ORDER BY p.id DESC LIMIT 1))
  FROM ml.cerca c WHERE c.id;
$fn$;
COMMENT ON FUNCTION ml.cerca_resumo() IS 'A cerca, as frentes, os planos (o que vale e a proposta, com as frases da Diretora marcadas), a semana e o gasto da empresa, para a "Ler estado" (DEC-210, DEC-243): sem texto de conversa nem número.';
REVOKE ALL ON FUNCTION ml.cerca_resumo() FROM PUBLIC;
