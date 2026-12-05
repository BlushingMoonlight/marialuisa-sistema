-- 080_janela_padrao.sql — A janela padrão de trabalho da Maria (DEC-263): de segunda a sexta, das 8h às 19h; no sábado,
-- das 8h às 12h; no domingo, nada. Vale para tudo o que ela faz por iniciativa própria (a prospecção, as retomadas, os
-- retornos, o "bora trabalhar" e os lembretes que esperam a janela) e é o que o "mudar janela" (o 19) põe quando o
-- Jean pede o horário de sempre. A resposta a quem escreveu continua a qualquer hora (DEC-093, DEC-097), e a janela que
-- o Jean deu ou mudou numa missão continua valendo por cima da padrão.
--
-- Quem usa: o 10 e o 17 (ml.criar_missao), o 19 (ml.mudar_janela), o 74 (ml.bora_trabalhar), o 78 (ml.relatorio_do_dia),
--   o 55 (ml.missao_permanente) e todas as conferências da janela (ml.dentro_da_janela, no 22, no 61 e no 78).
-- Pode rodar de novo: sim. CREATE OR REPLACE, DROP TRIGGER IF EXISTS e o UPDATE só onde a janela está vazia ou é a
--   do dia útil antigo da missão permanente.
-- O que é:
--   - ml.janela_padrao: a janela padrão, numa forma nova com mais de uma faixa ({"faixas": [{"dias", "inicio",
--     "fim"}, ...]}), porque o sábado tem outro fim. A forma de uma faixa só ({"dias", "inicio", "fim"}) continua.
--   - ml.janela_valida e ml.dentro_da_janela (as do 002): aceitam as faixas; cabe quem cabe em uma delas.
--   - ml.fim_da_janela: o fim da faixa de hoje (para o relatório da Diretora).
--   - ml.criar_missao (a do 043), ml.missao_permanente (a do 077) e um gatilho em ml.missoes: a missão que nasce sem
--     janela fica com a padrão.
--   - ml.mudar_janela (a do 009): aceita as faixas e o {"padrao": true}, que volta ao horário de sempre.
--   - ml.bora_trabalhar (a do 071) e ml.relatorio_do_dia (a do 072): a cerca sem janela fica com a padrão, e o
--     relatório espera o fim da faixa do dia.
-- Muda dado: as missões sem janela (a secretária e as encerradas) e a missão permanente com a janela antiga ficam com a padrão.
--   Nada é apagado. A janela que o Jean deu numa missão não muda (a mensagem que espera às 9h continua às 9h).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. A janela padrão e a forma com faixas
-- ---------------------------------------------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION ml.janela_padrao()
RETURNS jsonb
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT '{"faixas": [{"dias": [1, 2, 3, 4, 5], "inicio": "08:00", "fim": "19:00"}, {"dias": [6], "inicio": "08:00", "fim": "12:00"}]}'::jsonb;
$fn$;
COMMENT ON FUNCTION ml.janela_padrao() IS 'A janela padrão (DEC-263): de segunda a sexta, das 8h às 19h; no sábado, das 8h às 12h; no domingo, nada.';

-- Uma faixa: um objeto com "inicio" e "fim" (o início antes do fim) e, se vierem, os "dias" de 1 a 7, e nada mais.
CREATE OR REPLACE FUNCTION ml.faixa_valida(p jsonb)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_typeof(p) = 'object'
    AND NOT EXISTS (SELECT 1 FROM jsonb_object_keys(p) k WHERE k NOT IN ('dias', 'inicio', 'fim'))
    AND (p->>'inicio') ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    AND (p->>'fim') ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    AND p->>'inicio' < p->>'fim'
    AND (NOT p ? 'dias' OR (jsonb_typeof(p->'dias') = 'array' AND jsonb_array_length(p->'dias') > 0
         AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(p->'dias') d WHERE d::text !~ '^[1-7]$'))), false);
$fn$;
COMMENT ON FUNCTION ml.faixa_valida(jsonb) IS 'Uma faixa de uma janela com faixas: início e fim em HH:MM, o início antes do fim, e os dias de 1 a 7, se vierem (DEC-263).';

-- A do 002, com a forma nova: {"faixas": [...]}, de 1 a 7 faixas válidas, sem outra chave ao lado.
CREATE OR REPLACE FUNCTION ml.janela_valida(p_janela jsonb)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN jsonb_typeof(p_janela) = 'object' AND p_janela ? 'faixas' THEN COALESCE(
      NOT EXISTS (SELECT 1 FROM jsonb_object_keys(p_janela) k WHERE k <> 'faixas')
      AND jsonb_typeof(p_janela->'faixas') = 'array'
      AND jsonb_array_length(p_janela->'faixas') BETWEEN 1 AND 7
      AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(p_janela->'faixas') f WHERE NOT ml.faixa_valida(f)), false)
    ELSE COALESCE(jsonb_typeof(p_janela) = 'object'
      -- Hora, quando vem, sempre de 00:00 a 23:59.
      AND (NOT p_janela ? 'inicio' OR (p_janela->>'inicio') ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$')
      AND (NOT p_janela ? 'fim' OR (p_janela->>'fim') ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$')
      AND (NOT p_janela ? 'dias' OR (jsonb_typeof(p_janela->'dias') = 'array' AND jsonb_array_length(p_janela->'dias') > 0
           AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(p_janela->'dias') d WHERE d::text !~ '^[1-7]$')))
      AND ((p_janela ? 'inicio' AND p_janela ? 'fim') OR p_janela ? 'dias'), false)
  END;
$fn$;
COMMENT ON FUNCTION ml.janela_valida(jsonb) IS 'Diz se o valor é uma janela de verdade: uma faixa (início e fim, ou dias) ou as faixas ({"faixas": [...]}, DEC-263). null, {} e o resto não valem (trava 2).';

-- A do 002, com as faixas: cabe quem cabe em uma delas.
CREATE OR REPLACE FUNCTION ml.dentro_da_janela(p_janela jsonb, p_quando timestamptz)
RETURNS boolean
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_local timestamp := p_quando AT TIME ZONE 'America/Sao_Paulo';
  v_dia   int := extract(isodow FROM v_local);
  v_hora  time := v_local::time;
BEGIN
  IF p_janela IS NULL THEN RETURN true; END IF;
  IF NOT ml.janela_valida(p_janela) THEN RETURN false; END IF;
  IF p_janela ? 'faixas' THEN
    RETURN EXISTS (SELECT 1 FROM jsonb_array_elements(p_janela->'faixas') f
                   WHERE (NOT f ? 'dias' OR (f->'dias') @> to_jsonb(v_dia))
                     AND v_hora >= (f->>'inicio')::time AND v_hora < (f->>'fim')::time);
  END IF;
  IF p_janela ? 'dias' AND NOT (p_janela->'dias') @> to_jsonb(v_dia) THEN RETURN false; END IF;
  IF p_janela ? 'inicio' AND v_hora < (p_janela->>'inicio')::time THEN RETURN false; END IF;
  IF p_janela ? 'fim' AND v_hora >= (p_janela->>'fim')::time THEN RETURN false; END IF;
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.dentro_da_janela(jsonb, timestamptz) IS 'A hora de Brasília cabe na janela (do Jean ou do contato), numa faixa só ou em uma das faixas (DEC-263)? Sem janela, cabe; janela que não vale, não cabe (trava 2).';

-- O fim da janela no dia de p_quando: o da faixa só, ou o maior fim das faixas daquele dia; sem faixa no dia, nada.
CREATE OR REPLACE FUNCTION ml.fim_da_janela(p_janela jsonb, p_quando timestamptz)
RETURNS time
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_dia int := extract(isodow FROM p_quando AT TIME ZONE 'America/Sao_Paulo');
BEGIN
  IF NOT ml.janela_valida(p_janela) THEN RETURN NULL; END IF;
  IF p_janela ? 'faixas' THEN
    RETURN (SELECT max((f->>'fim')::time) FROM jsonb_array_elements(p_janela->'faixas') f
            WHERE NOT f ? 'dias' OR (f->'dias') @> to_jsonb(v_dia));
  END IF;
  IF p_janela ? 'dias' AND NOT (p_janela->'dias') @> to_jsonb(v_dia) THEN RETURN NULL; END IF;
  RETURN NULLIF(p_janela->>'fim', '')::time;
END
$fn$;
COMMENT ON FUNCTION ml.fim_da_janela(jsonb, timestamptz) IS 'O fim da janela naquele dia (a faixa só, ou o maior fim das faixas do dia); sem faixa no dia, nada (DEC-263).';

-- ---------------------------------------------------------------------------------------------------------------
-- 2. A missão que nasce sem janela fica com a padrão
-- ---------------------------------------------------------------------------------------------------------------

-- A ml.criar_missao do 043, com uma mudança só: sem a janela no briefing, a padrão (e, com ela, nenhum contato é recusado
-- por "sem_horario").
CREATE OR REPLACE FUNCTION ml.criar_missao(p_briefing jsonb, p_contatos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_missao   bigint;
  v_origem   ml.missoes;
  v_lote     bigint;
  -- Sem a janela no briefing, a padrão (DEC-263): o que ela faz por iniciativa própria sempre tem hora.
  v_janela   jsonb := COALESCE(CASE WHEN ml.janela_valida(p_briefing->'janela') THEN p_briefing->'janela' END, ml.janela_padrao());
  v_aprovar  boolean;
  v_recusas  jsonb := '[]';
  c          jsonb;
  v_num      text;
  v_motivo   text;
  i          int := 0;
BEGIN
  IF jsonb_typeof(p_contatos) IS DISTINCT FROM 'array' OR jsonb_array_length(p_contatos) = 0 THEN
    PERFORM ml.anotar_comando('criar_missao', NULL, false, 'sem_contatos');
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_contatos');
  END IF;

  -- Um lote novo na missão de origem: a retomada ou o recado (DEC-031).
  IF p_briefing ? 'origem' THEN
    SELECT * INTO v_origem FROM ml.missoes WHERE id = (p_briefing->>'origem')::bigint FOR UPDATE;
    IF NOT FOUND OR v_origem.estado = 'encerrada' THEN
      PERFORM ml.anotar_comando('criar_missao', v_origem.id, false, 'origem_invalida');
      RETURN jsonb_build_object('ok', false, 'motivo', 'origem_invalida');
    END IF;
    IF COALESCE(p_briefing->>'tipo_lote', '') NOT IN ('retomada', 'recado') THEN
      PERFORM ml.anotar_comando('criar_missao', v_origem.id, false, 'tipo_lote_invalido');
      RETURN jsonb_build_object('ok', false, 'motivo', 'tipo_lote_invalido');
    END IF;
    FOR c IN SELECT * FROM jsonb_array_elements(p_contatos) LOOP
      IF NOT EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = (c->>'contato_id')::bigint AND k.missao_id = v_origem.id
                     AND k.ativo AND k.estado <> 'saiu') THEN
        v_recusas := v_recusas || jsonb_build_object('posicao', i, 'motivo', 'contato_fora_da_missao');
      END IF;
      i := i + 1;
    END LOOP;
    IF jsonb_array_length(v_recusas) > 0 THEN
      PERFORM ml.anotar_comando('criar_missao', v_origem.id, false, 'contato_recusado');
      RETURN jsonb_build_object('ok', false, 'motivo', 'contato_recusado', 'recusas', v_recusas);
    END IF;
    INSERT INTO ml.lotes (missao_id, tipo, liberado)
    VALUES (v_origem.id, p_briefing->>'tipo_lote', NOT v_origem.aprovar_antes) RETURNING id INTO v_lote;
    IF v_origem.estado = 'parecer_pronto' AND p_briefing->>'tipo_lote' = 'retomada' THEN
      UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = v_origem.id;
    END IF;
    PERFORM ml.anotar_comando('criar_missao', v_origem.id, true, NULL);
    RETURN jsonb_build_object('ok', true, 'missao_id', v_origem.id, 'lote_id', v_lote,
                              'aprovar_antes', v_origem.aprovar_antes);
  END IF;

  -- O briefing fechado (trava 7, DEC-004).
  -- Janela mandada e que não vale: recusa, para não sumir o que o Jean pediu.
  IF jsonb_typeof(p_briefing->'janela') IS NOT NULL AND jsonb_typeof(p_briefing->'janela') <> 'null'
     AND NOT ml.janela_valida(p_briefing->'janela') THEN
    PERFORM ml.anotar_comando('criar_missao', NULL, false, 'janela_invalida');
    RETURN jsonb_build_object('ok', false, 'motivo', 'janela_invalida');
  END IF;
  IF COALESCE(trim(p_briefing->>'objetivo'), '') = '' OR COALESCE(trim(p_briefing->>'publico'), '') = ''
     OR COALESCE(trim(p_briefing->>'em_nome_de'), '') = '' OR jsonb_typeof(p_briefing->'aprovar_antes') <> 'boolean' THEN
    PERFORM ml.anotar_comando('criar_missao', NULL, false, 'briefing_incompleto');
    RETURN jsonb_build_object('ok', false, 'motivo', 'briefing_incompleto');
  END IF;
  v_aprovar := (p_briefing->>'aprovar_antes')::boolean;

  FOR c IN SELECT * FROM jsonb_array_elements(p_contatos) LOOP
    v_motivo := NULL;
    v_num := CASE WHEN c->>'tipo' = 'grupo' THEN c->>'numero' ELSE ml.normalizar_numero(c->>'numero') END;
    IF COALESCE(c->>'tipo', '') NOT IN ('empresa', 'pessoa', 'grupo') THEN v_motivo := 'tipo_invalido';
    ELSIF COALESCE(c->>'numero_hmac', '') !~ '^[0-9a-f]{64}$' OR v_num IS NULL THEN v_motivo := 'numero_invalido';
    ELSIF COALESCE(trim(c->>'origem_detalhe'), '') = '' OR COALESCE(trim(c->>'base_legal'), '') = ''
       OR COALESCE(c->>'origem', '') NOT IN ('pesquisa', 'indicacao_jean', 'convite_pesquisa', 'convite_jean') THEN
      v_motivo := 'sem_origem_ou_base_legal';                                                   -- trava 18
    ELSIF c->>'tipo' = 'grupo' AND c->>'origem' NOT IN ('convite_pesquisa', 'convite_jean') THEN
      v_motivo := 'grupo_sem_convite_valido';                                                   -- trava 21
    ELSIF c->>'tipo' <> 'grupo' AND c->>'origem' IN ('convite_pesquisa', 'convite_jean') THEN
      v_motivo := 'origem_invalida';
    ELSIF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = c->>'numero_hmac') THEN
      v_motivo := 'bloqueado';                                                                  -- trava 1
    ELSIF EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = c->>'numero_hmac') THEN
      v_motivo := 'nao_responder';                                                              -- trava 28
    ELSIF EXISTS (SELECT 1 FROM ml.contatos k WHERE k.numero_hmac = c->>'numero_hmac' AND k.ativo) THEN
      v_motivo := 'ja_em_missao_ativa';                                                         -- DEC-031
    ELSIF c->>'origem' <> 'indicacao_jean'
       AND EXISTS (SELECT 1 FROM ml.numeros_citados x WHERE x.numero_hmac = c->>'numero_hmac') THEN
      v_motivo := 'numero_de_conversa';                                                         -- travas 9 e 24
    ELSIF jsonb_typeof(c->'horario_atendimento') IS NOT NULL AND jsonb_typeof(c->'horario_atendimento') <> 'null'
       AND NOT ml.janela_valida(c->'horario_atendimento') THEN
      v_motivo := 'horario_invalido';
    ELSIF v_janela IS NULL AND NOT ml.janela_valida(c->'horario_atendimento') THEN
      v_motivo := 'sem_horario';                                                                -- trava 2
    END IF;
    IF v_motivo IS NOT NULL THEN
      v_recusas := v_recusas || jsonb_build_object('posicao', i, 'motivo', v_motivo);
    END IF;
    i := i + 1;
  END LOOP;
  IF (SELECT count(DISTINCT e->>'numero_hmac') FROM jsonb_array_elements(p_contatos) e) < jsonb_array_length(p_contatos) THEN
    v_recusas := v_recusas || jsonb_build_object('posicao', -1, 'motivo', 'numero_repetido');
  END IF;
  IF jsonb_array_length(v_recusas) > 0 THEN
    PERFORM ml.anotar_comando('criar_missao', NULL, false, 'contato_recusado');
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_recusado', 'recusas', v_recusas);
  END IF;

  INSERT INTO ml.missoes (estado, objetivo, publico, faixa, prazo_decisao, prazo_entrega, tom, em_nome_de, aprovar_antes,
                          janela, ritmo, pode_dizer)
  VALUES (CASE WHEN v_aprovar THEN 'aguardando' ELSE 'em_andamento' END, p_briefing->>'objetivo', p_briefing->>'publico',
          p_briefing->>'faixa', (p_briefing->>'prazo_decisao')::date, p_briefing->>'prazo_entrega', p_briefing->>'tom',
          p_briefing->>'em_nome_de', v_aprovar, v_janela, p_briefing->>'ritmo',
          COALESCE(ARRAY(SELECT jsonb_array_elements_text(p_briefing->'pode_dizer')), '{}'))
  RETURNING id INTO v_missao;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, horario_atendimento)
  SELECT v_missao, e->>'tipo', e->>'nome',
         CASE WHEN e->>'tipo' = 'grupo' THEN e->>'numero' ELSE ml.normalizar_numero(e->>'numero') END,
         e->>'numero_hmac', e->>'origem', e->>'origem_detalhe', e->>'base_legal',
         CASE WHEN ml.janela_valida(e->'horario_atendimento') THEN e->'horario_atendimento' END
  FROM jsonb_array_elements(p_contatos) e;
  INSERT INTO ml.avisos_preferencias (missao_id, preferencia) VALUES (v_missao, NULLIF(trim(p_briefing->>'aviso'), ''));
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (v_missao, 'primeiro', NOT v_aprovar)
  RETURNING id INTO v_lote;
  PERFORM ml.anotar_comando('criar_missao', v_missao, true, NULL);
  RETURN jsonb_build_object('ok', true, 'missao_id', v_missao, 'lote_id', v_lote,
                            'aprovar_antes', v_aprovar);
END
$fn$;
COMMENT ON FUNCTION ml.criar_missao(jsonb, jsonb) IS 'Workflow 10: cria a missão (ou o lote da retomada e do recado) com todas as recusas das travas 1, 2, 7, 9, 18, 21, 24 e 28; o lote nasce sem código (DEC-170); sem a janela no briefing, a padrão (DEC-263).';

-- A ml.missao_permanente do 077, com a janela padrão no lugar do dia útil das 9h às 19h.
CREATE OR REPLACE FUNCTION ml.missao_permanente(p_marca text)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_id bigint; v_nome text;
BEGIN
  IF p_marca NOT IN ('rxsync', 'avx') THEN RETURN NULL; END IF;
  SELECT id INTO v_id FROM ml.missoes WHERE marca = p_marca AND permanente;
  IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  v_nome := (SELECT m.nome FROM ml.marcas m WHERE m.marca = p_marca);
  INSERT INTO ml.missoes (papel, negocio, marca, papel_negocio, permanente, estado, objetivo, publico, em_nome_de, aprovar_antes,
                          apelido, janela, ritmo_prospeccao)
  VALUES ('prospeccao', p_marca, p_marca, CASE p_marca WHEN 'rxsync' THEN 2 ELSE 3 END, true, 'em_andamento',
          'Atender quem deixou o telefone no site da ' || v_nome, 'Quem preencheu a ficha, o formulário ou o mini teste no site da ' || v_nome,
          v_nome, false, 'o atendimento da ' || v_nome, ml.janela_padrao(),
          '{"intervalo_min": 3, "por_dia": 40}'::jsonb)
  ON CONFLICT (marca) WHERE permanente DO NOTHING
  RETURNING id INTO v_id;
  RETURN COALESCE(v_id, (SELECT id FROM ml.missoes WHERE marca = p_marca AND permanente));
END
$fn$;
COMMENT ON FUNCTION ml.missao_permanente(text) IS 'A missão permanente de atendimento da marca ("o atendimento da RXSync"), criada no primeiro evento com o <marca>.retomada ligado, com a janela padrão (DEC-260, DEC-263).';

-- O gatilho: qualquer outro caminho que crie a missão sem janela (a secretária, do 013) fica com a padrão.
CREATE OR REPLACE FUNCTION ml.missao_janela_padrao()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.janela IS NULL OR jsonb_typeof(NEW.janela) = 'null' THEN
    NEW.janela := ml.janela_padrao();
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.missao_janela_padrao() IS 'Gatilho em ml.missoes: a missão que nasce sem janela fica com a padrão (DEC-263).';
DROP TRIGGER IF EXISTS missao_janela_padrao ON ml.missoes;
CREATE TRIGGER missao_janela_padrao BEFORE INSERT ON ml.missoes FOR EACH ROW EXECUTE FUNCTION ml.missao_janela_padrao();

-- As missões sem janela (abertas, como a secretária, e as encerradas, porque os retornos do CRM ainda saem por elas) e
-- a missão permanente que ainda tem a janela antiga do 077 ficam com a padrão. A janela que o Jean deu numa missão fica
-- como está. Na missão encerrada, só o agradecimento e a resposta saem, e os dois não esperam a janela.
UPDATE ml.missoes SET janela = ml.janela_padrao()
WHERE (janela IS NULL OR jsonb_typeof(janela) = 'null'
       OR (permanente AND janela = '{"dias": [1, 2, 3, 4, 5], "inicio": "09:00", "fim": "19:00"}'::jsonb));

-- ---------------------------------------------------------------------------------------------------------------
-- 3. O "mudar janela" (o 19)
-- ---------------------------------------------------------------------------------------------------------------

-- A do 009, com duas formas a mais: {"padrao": true} volta ao horário de sempre (DEC-263), e {"faixas": [...]} dá um
-- horário por dia. A faixa só continua: início e fim em HH:MM (o início antes do fim) e, se vierem, os dias.
CREATE OR REPLACE FUNCTION ml.mudar_janela(p_missao bigint, p_janela jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_m ml.missoes;
  v_j jsonb;
  n   integer;
BEGIN
  SELECT * INTO v_m FROM ml.missoes WHERE id = p_missao FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM ml.anotar_comando('mudar_janela', NULL, false, 'missao_invalida');
    RETURN jsonb_build_object('ok', false, 'motivo', 'missao_invalida');
  END IF;
  IF v_m.estado = 'encerrada' THEN
    PERFORM ml.anotar_comando('mudar_janela', p_missao, false, 'missao_encerrada');
    RETURN jsonb_build_object('ok', false, 'motivo', 'missao_encerrada');
  END IF;
  IF jsonb_typeof(p_janela) = 'object' AND p_janela->'padrao' = 'true'::jsonb THEN
    v_j := ml.janela_padrao();
  ELSIF jsonb_typeof(p_janela) = 'object' AND p_janela ? 'faixas' THEN
    IF NOT ml.janela_valida(p_janela) THEN
      PERFORM ml.anotar_comando('mudar_janela', p_missao, false, 'janela_invalida');
      RETURN jsonb_build_object('ok', false, 'motivo', 'janela_invalida');
    END IF;
    v_j := jsonb_build_object('faixas', (SELECT jsonb_agg(jsonb_strip_nulls(jsonb_build_object('inicio', f->'inicio', 'fim', f->'fim', 'dias', f->'dias')))
                                         FROM jsonb_array_elements(p_janela->'faixas') f));
  ELSE
    -- Em dois passos: a hora só é lida como hora depois de conferida a forma.
    IF NOT ml.janela_valida(p_janela) OR NOT (p_janela ? 'inicio' AND p_janela ? 'fim') THEN
      PERFORM ml.anotar_comando('mudar_janela', p_missao, false, 'janela_invalida');
      RETURN jsonb_build_object('ok', false, 'motivo', 'janela_invalida');
    END IF;
    IF (p_janela->>'inicio')::time >= (p_janela->>'fim')::time THEN
      PERFORM ml.anotar_comando('mudar_janela', p_missao, false, 'janela_invalida');
      RETURN jsonb_build_object('ok', false, 'motivo', 'janela_invalida');
    END IF;
    v_j := jsonb_strip_nulls(jsonb_build_object('inicio', p_janela->'inicio', 'fim', p_janela->'fim', 'dias', p_janela->'dias'));
  END IF;
  UPDATE ml.missoes SET janela = v_j WHERE id = p_missao;
  UPDATE ml.mensagens m SET tentou_em = NULL
  FROM ml.contatos k WHERE m.contato_id = k.id AND k.missao_id = p_missao AND ml.pode_reavaliar(m.id);
  GET DIAGNOSTICS n = ROW_COUNT;
  PERFORM ml.anotar_comando('mudar_janela', p_missao, true, NULL);
  RETURN jsonb_build_object('ok', true, 'missao_id', p_missao, 'na_fila', n);
END
$fn$;
COMMENT ON FUNCTION ml.mudar_janela(bigint, jsonb) IS 'Workflow 19: a janela nova de uma missão (uma faixa, com o início antes do fim e os dias opcionais; as faixas; ou {"padrao": true}, a padrão); a fila dela é reavaliada na hora (DEC-094, DEC-263).';

-- ---------------------------------------------------------------------------------------------------------------
-- 4. A cerca da empresa de agentes (o 74 e o 78)
-- ---------------------------------------------------------------------------------------------------------------

-- A ml.bora_trabalhar do 071, com uma mudança só: a cerca sem janela fica com a padrão, e a janela pode vir em faixas.
CREATE OR REPLACE FUNCTION ml.bora_trabalhar(p jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_acao text := COALESCE(p->>'acao', '');
  v_cmd  text := CASE WHEN p->>'acao' = 'mudar_verba_meta' THEN 'mudar_verba_meta' ELSE 'bora_trabalhar' END;
  c      ml.cerca;
  v      ml.verba;
  ce     jsonb := p->'cerca';
  f      jsonb;
  v_neg  text;
  v_nic  text;
  v_cid  text;
  v_mot  text;
  v_ab   jsonb := '{}';
  v_negs text[] := '{}';
  v_ids  bigint[] := '{}';
  v_id   bigint;
  v_mes  numeric;
  v_dia  numeric;
  v_jan  jsonb;
  a      jsonb;
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id FOR UPDATE;
  SELECT * INTO v FROM ml.verba WHERE id;

  IF v_acao = 'ligar' THEN
    IF jsonb_typeof(ce) IS DISTINCT FROM 'object' OR jsonb_typeof(ce->'frentes') IS DISTINCT FROM 'array'
       OR jsonb_array_length(ce->'frentes') NOT BETWEEN 1 AND 10 THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_incompleta');
    END IF;
    IF (SELECT parado FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'parar_tudo_ligado'); END IF;
    IF NOT (SELECT numero_no_ar FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'numero_fora'); END IF;
    -- As frentes: o nicho com o teste de legítimo interesse do mesmo negócio (DEC-218) e a cidade.
    FOR f IN SELECT * FROM jsonb_array_elements(ce->'frentes') LOOP
      v_nic := lower(btrim(COALESCE(f->>'nicho', '')));
      v_cid := btrim(COALESCE(f->>'cidade', ''));
      SELECT t.negocio INTO v_neg FROM ml.testes_li t WHERE t.nicho = v_nic;
      IF v_neg IS NULL THEN RETURN ml.recusar_comando(v_cmd, NULL, 'nicho_sem_teste'); END IF;
      IF v_neg IS DISTINCT FROM lower(btrim(COALESCE(f->>'negocio', v_neg))) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'negocio_do_nicho'); END IF;
      IF v_cid !~ '^[[:alpha:]][[:alpha:] .''-]{1,79}$' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cidade_invalida'); END IF;
      IF NOT v_neg = ANY (v_negs) THEN v_negs := v_negs || v_neg; END IF;
    END LOOP;
    -- A verba e o teto do dia, dentro dos tetos da ml.verba (DEC-206, DEC-238).
    v_mes := CASE WHEN (ce->>'verba_mes') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (ce->>'verba_mes')::numeric END;
    v_dia := CASE WHEN (ce->>'teto_dia') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (ce->>'teto_dia')::numeric END;
    IF v_mes IS NULL OR v_mes <= 0 OR v_mes > v.teto_mes_reais THEN RETURN ml.recusar_comando(v_cmd, NULL, 'verba_fora_do_teto'); END IF;
    IF v_dia IS NULL OR v_dia <= 0 OR v_dia > COALESCE(v.teto_dia_reais, v_mes) OR v_dia > v_mes THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'teto_dia_fora');
    END IF;
    -- A janela da cerca: a que o Jean aprovou ou, sem ela, a padrão (DEC-263); uma faixa (início e fim) ou as faixas.
    v_jan := CASE WHEN jsonb_typeof(ce->'janela') IS NULL OR jsonb_typeof(ce->'janela') = 'null'
                  THEN ml.janela_padrao() ELSE ce->'janela' END;
    IF NOT ml.janela_valida(v_jan) OR NOT ((v_jan ? 'inicio' AND v_jan ? 'fim') OR v_jan ? 'faixas') THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'janela_invalida');
    END IF;
    -- As aberturas: de 1 a 3 por negócio da cerca, cada uma pela ml.abertura_vale; o manual do negócio publicado.
    FOREACH v_neg IN ARRAY v_negs LOOP
      a := ce->'aberturas'->v_neg;
      IF jsonb_typeof(a) IS DISTINCT FROM 'array' OR jsonb_array_length(a) NOT BETWEEN 1 AND 3 THEN
        RETURN ml.recusar_comando(v_cmd, NULL, 'sem_abertura');
      END IF;
      FOR f IN SELECT * FROM jsonb_array_elements(a) LOOP
        IF jsonb_typeof(f) IS DISTINCT FROM 'string' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'abertura_tamanho'); END IF;
        v_mot := ml.abertura_vale(f #>> '{}');
        IF v_mot IS NOT NULL THEN RETURN ml.recusar_comando(v_cmd, NULL, v_mot); END IF;
      END LOOP;
      IF ml.ler_manual('negocio_' || v_neg) IS NULL THEN RETURN ml.recusar_comando(v_cmd, NULL, 'sem_manual'); END IF;
      v_ab := v_ab || jsonb_build_object(v_neg, (SELECT jsonb_agg(btrim(x #>> '{}')) FROM jsonb_array_elements(a) x));
    END LOOP;
    -- Grava: as frentes da cerca nova (a freada continua freada: só o "retoma a frente" a solta), as de fora saem. A
    -- freada que sai guarda o freio e volta freada: duas cercas seguidas não soltam freio nenhum (trava 61).
    FOR f IN SELECT * FROM jsonb_array_elements(ce->'frentes') LOOP
      v_nic := lower(btrim(f->>'nicho'));
      v_cid := btrim(f->>'cidade');
      -- A mesma cidade escrita com outra maiúscula é a mesma frente.
      v_cid := COALESCE((SELECT x.cidade FROM ml.frentes x WHERE x.nicho = v_nic AND lower(x.cidade) = lower(v_cid) LIMIT 1), v_cid);
      INSERT INTO ml.frentes (negocio, nicho, cidade)
      VALUES ((SELECT t.negocio FROM ml.testes_li t WHERE t.nicho = v_nic), v_nic, v_cid)
      ON CONFLICT (nicho, cidade) DO UPDATE SET estado = CASE WHEN ml.frentes.estado <> 'fora' THEN ml.frentes.estado
                                                              WHEN ml.frentes.freio IS NULL THEN 'ativa' ELSE 'freada' END
      RETURNING id INTO v_id;
      v_ids := v_ids || v_id;
    END LOOP;
    UPDATE ml.frentes SET estado = 'fora' WHERE NOT (id = ANY (v_ids)) AND estado <> 'fora';
    UPDATE ml.cerca SET estado = 'ligada', pausada_por = NULL, versao = versao + 1, verba_mes_reais = v_mes,
      teto_dia_reais = v_dia, janela = v_jan, aberturas = v_ab, primeira_em = COALESCE(primeira_em, now()),
      aprovada_em = now(), mudou_em = now()
    WHERE id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'versao', c.versao + 1, 'frentes', to_jsonb(v_ids));
  END IF;

  IF v_acao = 'pausar' THEN
    IF c.estado <> 'ligada' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_nao_ligada'); END IF;
    UPDATE ml.cerca SET estado = 'pausada', pausada_por = 'jean', mudou_em = now() WHERE id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao);
  END IF;

  IF v_acao = 'retomar' THEN
    IF c.estado <> 'pausada' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_nao_pausada'); END IF;
    IF (SELECT parado FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'parar_tudo_ligado'); END IF;
    UPDATE ml.cerca SET estado = 'ligada', pausada_por = NULL, mudou_em = now() WHERE id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao,
      'frentes_freadas', (SELECT count(*) FROM ml.frentes WHERE estado = 'freada'));
  END IF;

  IF v_acao = 'retomar_frente' THEN
    v_id := CASE WHEN (p->>'frente') ~ '^[0-9]{1,18}$' THEN (p->>'frente')::bigint END;
    IF NOT EXISTS (SELECT 1 FROM ml.frentes WHERE id = v_id AND estado = 'freada') THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'frente_nao_freada');
    END IF;
    IF NOT (SELECT numero_no_ar FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'numero_fora'); END IF;
    UPDATE ml.frentes SET estado = 'ativa', freio = NULL, retomada_em = now() WHERE id = v_id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'frente', v_id, 'cerca', (SELECT estado FROM ml.cerca WHERE id));
  END IF;

  IF v_acao = 'mudar_verba_meta' THEN
    IF c.estado = 'sem_cerca' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'sem_cerca'); END IF;
    v_mes := COALESCE(CASE WHEN (p->>'verba_mes') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (p->>'verba_mes')::numeric END, c.verba_mes_reais);
    v_dia := COALESCE(CASE WHEN (p->>'teto_dia') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (p->>'teto_dia')::numeric END, c.teto_dia_reais);
    IF (p ? 'verba_mes' AND COALESCE(p->>'verba_mes', '') !~ '^[0-9]{1,4}([.][0-9]{1,2})?$')
       OR v_mes <= 0 OR v_mes > v.teto_mes_reais THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'verba_fora_do_teto');
    END IF;
    IF (p ? 'teto_dia' AND COALESCE(p->>'teto_dia', '') !~ '^[0-9]{1,4}([.][0-9]{1,2})?$')
       OR v_dia <= 0 OR v_dia > COALESCE(v.teto_dia_reais, v_mes) OR v_dia > v_mes THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'teto_dia_fora');
    END IF;
    IF (p ? 'amostra_minima' AND NOT (COALESCE(p->>'amostra_minima', '') ~ '^[0-9]{2,3}$' AND (p->>'amostra_minima')::int BETWEEN 20 AND 200))
       OR (p ? 'resultados_meta' AND NOT (COALESCE(p->>'resultados_meta', '') ~ '^[0-9]{1,2}$' AND (p->>'resultados_meta')::int BETWEEN 1 AND 20)) THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'meta_invalida');
    END IF;
    IF NOT (p ? 'verba_mes' OR p ? 'teto_dia' OR p ? 'amostra_minima' OR p ? 'resultados_meta') THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'nada_para_mudar');
    END IF;
    UPDATE ml.cerca SET verba_mes_reais = v_mes, teto_dia_reais = v_dia,
      amostra_minima = COALESCE((p->>'amostra_minima')::int, amostra_minima),
      resultados_meta = COALESCE((p->>'resultados_meta')::int, resultados_meta), mudou_em = now()
    WHERE id;
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'verba_mes', v_mes, 'teto_dia', v_dia);
  END IF;

  RETURN ml.recusar_comando(v_cmd, NULL, 'acao_invalida');
END
$fn$;
COMMENT ON FUNCTION ml.bora_trabalhar(jsonb) IS 'Workflow 74: o "bora trabalhar" (ligar a cerca aprovada, pausar, retomar, retomar uma frente freada) e o "mudar verba e meta" (DEC-210, DEC-211, DEC-222; travas 60 e 61); a cerca sem janela fica com a padrão (DEC-263). Nunca manda mensagem.';

-- A ml.relatorio_do_dia do 072, com o fim da faixa do dia (o sábado acaba ao meio-dia).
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
  -- Depois do fim da janela da cerca de hoje (a faixa do dia, DEC-263; sem fim, às 20h).
  IF (now() AT TIME ZONE 'America/Sao_Paulo')::time < LEAST(COALESCE(ml.fim_da_janela(c.janela, now()), time '20:00'), time '23:30') THEN RETURN NULL; END IF;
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
COMMENT ON FUNCTION ml.relatorio_do_dia() IS 'Workflow 78: o relatório do dia, uma vez, depois do fim da janela do dia: por negócio, os contatos novos, as respostas e os resultados de hoje, e o gasto da empresa; só números (DEC-207, DEC-210, DEC-243, DEC-263).';

REVOKE ALL ON FUNCTION ml.janela_padrao() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.faixa_valida(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.janela_valida(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.dentro_da_janela(jsonb, timestamptz) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.fim_da_janela(jsonb, timestamptz) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.criar_missao(jsonb, jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.missao_permanente(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.missao_janela_padrao() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.mudar_janela(bigint, jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.bora_trabalhar(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.relatorio_do_dia() FROM PUBLIC;
