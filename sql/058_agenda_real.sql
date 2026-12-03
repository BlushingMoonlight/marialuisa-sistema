-- O que é: a agenda real do Jean nas reuniões da prospecção (DEC-197, trava 56). Ela não oferece horários: pergunta
--   quando a pessoa pode, e o servidor confere aqui, sem a IA ver a agenda:
--   - os ocupados: só o começo e o fim de cada compromisso que ocupa, dos próximos 30 dias, que o 09 lê a cada 15
--     minutos do endereço secreto iCal (nunca o título, a descrição, o lugar nem os convidados);
--   - a disponibilidade do Jean para reunião (os dias, a faixa de horas, a duração e a antecedência), que nunca vai
--     para a conversa;
--   - as reservas: o horário livre que uma pessoa pediu fica reservado para ela até o Jean confirmar ou recusar, no
--     máximo 2 dias úteis. Ninguém mais recebe esse horário.
--   O Jean confirma ou recusa pelo número do lote (o comando 11), como qualquer lote: a mensagem de confirmação à
--   pessoa só sai com o ok dele, e a recusa manda à pessoa o pedido de outro horário. Sem resposta em 2 dias úteis, a
--   reserva cai, e o Jean é avisado.
-- Quem usa: o 09 (ml.gravar_agenda, ml.agenda_falhou, ml.vencer_reservas); o 21 (ml.conferir_horario antes do texto
--   da resposta, ml.reservar_horario ao gravar); o 30 monta os avisos.
-- Pode rodar de novo: sim (IF NOT EXISTS, CREATE OR REPLACE, ON CONFLICT, DROP ... IF EXISTS).
-- Apaga dado: não.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE TABLE IF NOT EXISTS ml.reuniao_config (
  id               smallint  PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  dias             integer[] NOT NULL DEFAULT '{1,2,3,4,5}' CHECK (dias <@ '{1,2,3,4,5,6,7}' AND cardinality(dias) >= 1),
  inicio           time      NOT NULL DEFAULT '09:00',
  fim              time      NOT NULL DEFAULT '18:00',
  duracao_min      integer   NOT NULL DEFAULT 30 CHECK (duracao_min BETWEEN 15 AND 240),
  antecedencia_min integer   NOT NULL DEFAULT 120 CHECK (antecedencia_min BETWEEN 0 AND 10080),
  ate_dias         integer   NOT NULL DEFAULT 30 CHECK (ate_dias BETWEEN 1 AND 30),
  CHECK (fim > inicio)
);
COMMENT ON TABLE  ml.reuniao_config IS 'A disponibilidade do Jean para reunião na prospecção (DEC-197): uma linha só. Nunca vai para a conversa nem para a IA; muda por PR (um SQL novo).';
COMMENT ON COLUMN ml.reuniao_config.id IS 'Sempre 1.';
COMMENT ON COLUMN ml.reuniao_config.dias IS 'Os dias da semana com reunião, de 1 (segunda) a 7 (domingo).';
COMMENT ON COLUMN ml.reuniao_config.inicio IS 'A primeira hora em que uma reunião pode começar, em Brasília.';
COMMENT ON COLUMN ml.reuniao_config.fim IS 'A hora em que a reunião precisa ter acabado, em Brasília.';
COMMENT ON COLUMN ml.reuniao_config.duracao_min IS 'A duração da reunião, em minutos; a sugestão anda de 30 em 30 minutos.';
COMMENT ON COLUMN ml.reuniao_config.antecedencia_min IS 'Quanto antes, no mínimo, a reunião pode ser marcada, em minutos.';
COMMENT ON COLUMN ml.reuniao_config.ate_dias IS 'Até quantos dias à frente ela reserva (até 30, o que o 09 lê).';
INSERT INTO ml.reuniao_config (id) VALUES (1) ON CONFLICT (id) DO NOTHING;
REVOKE ALL ON ml.reuniao_config FROM PUBLIC;

CREATE TABLE IF NOT EXISTS ml.agenda_ocupados (
  inicio timestamptz NOT NULL,
  fim    timestamptz NOT NULL,
  CHECK (fim > inicio AND fim - inicio <= interval '7 days')
);
COMMENT ON TABLE  ml.agenda_ocupados IS 'Os ocupados da agenda do Jean (DEC-197, trava 56): só o começo e o fim, a cada leitura do 09 trocados inteiros. Nunca o título, a descrição, o lugar nem os convidados.';
COMMENT ON COLUMN ml.agenda_ocupados.inicio IS 'O começo do compromisso.';
COMMENT ON COLUMN ml.agenda_ocupados.fim IS 'O fim do compromisso.';
CREATE INDEX IF NOT EXISTS agenda_ocupados_inicio ON ml.agenda_ocupados (inicio);
REVOKE ALL ON ml.agenda_ocupados FROM PUBLIC;

CREATE TABLE IF NOT EXISTS ml.agenda_leitura (
  id         smallint    PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  lido_em    timestamptz,
  falhou_em  timestamptz,
  avisado_em timestamptz
);
COMMENT ON TABLE  ml.agenda_leitura IS 'Quando o 09 leu a agenda pela última vez, quando falhou e quando o Jean foi avisado da falha (DEC-197).';
COMMENT ON COLUMN ml.agenda_leitura.id IS 'Sempre 1.';
COMMENT ON COLUMN ml.agenda_leitura.lido_em IS 'A última leitura que deu certo.';
COMMENT ON COLUMN ml.agenda_leitura.falhou_em IS 'A última leitura que falhou.';
COMMENT ON COLUMN ml.agenda_leitura.avisado_em IS 'O último aviso "agenda_sem_ler" (no máximo um por dia).';
INSERT INTO ml.agenda_leitura (id) VALUES (1) ON CONFLICT (id) DO NOTHING;
REVOKE ALL ON ml.agenda_leitura FROM PUBLIC;

CREATE TABLE IF NOT EXISTS ml.reservas (
  id          bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  contato_id  bigint      NOT NULL REFERENCES ml.contatos ON DELETE CASCADE,
  missao_id   bigint      NOT NULL REFERENCES ml.missoes ON DELETE CASCADE,
  inicio      timestamptz NOT NULL,
  fim         timestamptz NOT NULL CHECK (fim > inicio),
  conferida   boolean     NOT NULL,
  estado      text        NOT NULL DEFAULT 'esperando' CHECK (estado IN ('esperando', 'confirmada', 'recusada', 'vencida', 'trocada')),
  lote_id     bigint      REFERENCES ml.lotes ON DELETE SET NULL,
  criada_em   timestamptz NOT NULL DEFAULT now(),
  vence_em    timestamptz NOT NULL,
  decidida_em timestamptz
);
COMMENT ON TABLE  ml.reservas IS 'O horário que uma pessoa pediu na prospecção, reservado até o Jean confirmar ou recusar, no máximo 2 dias úteis (DEC-197, trava 56). Nunca vira compromisso sem o Jean (trava 32).';
COMMENT ON COLUMN ml.reservas.id IS 'O número da reserva.';
COMMENT ON COLUMN ml.reservas.contato_id IS 'Quem pediu.';
COMMENT ON COLUMN ml.reservas.missao_id IS 'A prospecção.';
COMMENT ON COLUMN ml.reservas.inicio IS 'O começo da reunião.';
COMMENT ON COLUMN ml.reservas.fim IS 'O fim, pela duração da ml.reuniao_config.';
COMMENT ON COLUMN ml.reservas.conferida IS 'Conferida na agenda lida há menos de 1 hora; senão, o aviso ao Jean diz que não deu para conferir.';
COMMENT ON COLUMN ml.reservas.estado IS 'esperando (o ok do Jean), confirmada, recusada, vencida (2 dias úteis sem resposta) ou trocada (a pessoa pediu outro horário antes).';
COMMENT ON COLUMN ml.reservas.lote_id IS 'O lote da mensagem de confirmação, que espera o ok do Jean.';
COMMENT ON COLUMN ml.reservas.criada_em IS 'Quando foi reservada.';
COMMENT ON COLUMN ml.reservas.vence_em IS 'Até quando espera o Jean: 2 dias úteis (de segunda a sexta, ml.somar_dias_uteis do sql/052) depois de reservada.';
COMMENT ON COLUMN ml.reservas.decidida_em IS 'Quando foi confirmada, recusada, vencida ou trocada.';
CREATE INDEX IF NOT EXISTS reservas_ativas ON ml.reservas (inicio) WHERE estado IN ('esperando', 'confirmada');
REVOKE ALL ON ml.reservas FROM PUBLIC;

-- O dia e a hora como uma pessoa diz, em Brasília: "quinta, 4/12, às 10h" (ou "às 10h30").
CREATE OR REPLACE FUNCTION ml.horario_falado(p timestamptz)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT (ARRAY['segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado', 'domingo'])[extract(isodow FROM l)::int]
         || ', ' || extract(day FROM l)::int || '/' || extract(month FROM l)::int
         || ', às ' || extract(hour FROM l)::int || 'h'
         || CASE WHEN extract(minute FROM l)::int > 0 THEN lpad(extract(minute FROM l)::int::text, 2, '0') ELSE '' END
  FROM (SELECT p AT TIME ZONE 'America/Sao_Paulo' AS l) x;
$fn$;
COMMENT ON FUNCTION ml.horario_falado(timestamptz) IS 'O dia e a hora como uma pessoa diz, em Brasília (DEC-197).';
REVOKE ALL ON FUNCTION ml.horario_falado(timestamptz) FROM PUBLIC;

-- O dia e a hora que a IA leu da conversa ("AAAA-MM-DDTHH:MM", em Brasília); fora desse formato, nada.
CREATE OR REPLACE FUNCTION ml.ler_horario(p text)
RETURNS timestamptz
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF COALESCE(p, '') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}$' THEN RETURN NULL; END IF;
  RETURN (p::timestamp) AT TIME ZONE 'America/Sao_Paulo';
EXCEPTION WHEN OTHERS THEN
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.ler_horario(text) IS 'O horário que a IA leu da conversa, em Brasília; o formato errado vira nada (DEC-197).';
REVOKE ALL ON FUNCTION ml.ler_horario(text) FROM PUBLIC;

-- O horário cabe? livre, passado (antes da antecedência), fora (da disponibilidade), reservado (para outra pessoa) ou
-- ocupado (na agenda). A reserva da própria pessoa não conta: um pedido novo troca a anterior.
CREATE OR REPLACE FUNCTION ml.horario_livre(p_contato bigint, p_inicio timestamptz)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  cfg ml.reuniao_config;
  f   timestamptz;
  l   timestamp;
  lf  timestamp;
BEGIN
  SELECT * INTO cfg FROM ml.reuniao_config WHERE id = 1;
  f := p_inicio + make_interval(mins => cfg.duracao_min);
  l := p_inicio AT TIME ZONE 'America/Sao_Paulo';
  lf := f AT TIME ZONE 'America/Sao_Paulo';
  IF p_inicio < now() + make_interval(mins => cfg.antecedencia_min) THEN RETURN 'passado'; END IF;
  IF p_inicio > now() + make_interval(days => cfg.ate_dias)
     OR NOT (extract(isodow FROM l)::int = ANY (cfg.dias))
     OR l::time < cfg.inicio OR lf::date <> l::date OR lf::time > cfg.fim THEN
    RETURN 'fora';
  END IF;
  IF EXISTS (SELECT 1 FROM ml.reservas r
             WHERE r.contato_id <> p_contato AND r.inicio < f AND r.fim > p_inicio
               AND (r.estado = 'confirmada' OR (r.estado = 'esperando' AND r.vence_em > now()))) THEN
    RETURN 'reservado';
  END IF;
  IF EXISTS (SELECT 1 FROM ml.agenda_ocupados o WHERE o.inicio < f AND o.fim > p_inicio) THEN RETURN 'ocupado'; END IF;
  RETURN 'livre';
END
$fn$;
COMMENT ON FUNCTION ml.horario_livre(bigint, timestamptz) IS 'Se o horário cabe na disponibilidade do Jean, na agenda e nas reservas de outras pessoas (DEC-197).';
REVOKE ALL ON FUNCTION ml.horario_livre(bigint, timestamptz) FROM PUBLIC;

-- O contato da prospecção que pode pedir reunião; nunca na missão pausada, nem quem saiu ou foi apagado. Depois do fim
-- da missão, no acompanhamento (DEC-184), a conferência responde, mas a reserva não acontece (a confirmação não entra
-- na fila de um contato fora da missão aberta): o Jean é avisado de que não deu para reservar e fala com a pessoa.
CREATE OR REPLACE FUNCTION ml.contato_da_reuniao(p_contato bigint)
RETURNS ml.contatos
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT k.* FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE k.id = p_contato AND k.estado <> 'saiu' AND k.apagado_em IS NULL AND mi.papel = 'prospeccao' AND mi.estado <> 'pausada';
$fn$;
COMMENT ON FUNCTION ml.contato_da_reuniao(bigint) IS 'O contato da prospecção que pode pedir reunião; depois da missão, só a conferência, e o Jean é avisado de que não deu para reservar (DEC-197, DEC-184).';
REVOKE ALL ON FUNCTION ml.contato_da_reuniao(bigint) FROM PUBLIC;

-- O 21, antes de escolher o texto: o horário que a pessoa pediu cabe? Se não, o livre mais perto do pedido (de 30 em
-- 30 minutos, dentro da disponibilidade). Só lê; a reserva é na hora de gravar a resposta (ml.reservar_horario).
-- A IA recebe só o resultado e, quando há, o horário sugerido; nunca a agenda nem a disponibilidade.
CREATE OR REPLACE FUNCTION ml.conferir_horario(p_contato bigint, p_quando text)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k   ml.contatos;
  cfg ml.reuniao_config;
  ini timestamptz := ml.ler_horario(p_quando);
  res text;
  sug timestamptz;
  de  timestamptz;
BEGIN
  k := ml.contato_da_reuniao(p_contato);
  IF k.id IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO cfg FROM ml.reuniao_config WHERE id = 1;
  res := CASE WHEN ini IS NULL THEN 'invalido' ELSE ml.horario_livre(k.id, ini) END;
  IF res = 'livre' THEN
    RETURN jsonb_build_object('resultado', 'livre', 'horario', p_quando, 'falado', ml.horario_falado(ini));
  END IF;
  IF ini IS NOT NULL THEN
    de := date_trunc('hour', now() + make_interval(mins => cfg.antecedencia_min)) + interval '1 hour';
    SELECT c INTO sug
    FROM generate_series(de, now() + make_interval(days => cfg.ate_dias), interval '30 minutes') c
    WHERE ml.horario_livre(k.id, c) = 'livre'
    ORDER BY abs(extract(epoch FROM c - ini)), c
    LIMIT 1;
  END IF;
  RETURN jsonb_build_object('resultado', res,
    'sugestao', CASE WHEN sug IS NOT NULL THEN to_char(sug AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI') END,
    'sugestao_falada', CASE WHEN sug IS NOT NULL THEN ml.horario_falado(sug) END);
END
$fn$;
COMMENT ON FUNCTION ml.conferir_horario(bigint, text) IS 'Workflow 21: o horário que a pessoa pediu cabe? Se não, o livre mais perto; só lê (DEC-197, trava 56).';
REVOKE ALL ON FUNCTION ml.conferir_horario(bigint, text) FROM PUBLIC;

-- O 21, ao gravar a resposta que disse "confirmo com o Jean": reserva o horário (conferido de novo, um de cada vez),
-- troca a reserva anterior da mesma pessoa, põe a mensagem de confirmação num lote que espera o ok do Jean e devolve o
-- aviso "reuniao". Se o horário acabou de ficar ocupado, avisa o Jean sem reservar.
CREATE OR REPLACE FUNCTION ml.reservar_horario(p_contato bigint, p_quando text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k     ml.contatos;
  cfg   ml.reuniao_config;
  ini   timestamptz := ml.ler_horario(p_quando);
  res   text;
  conf  boolean;
  ant   ml.reservas;
  v_lote bigint;
  v_txt text;
  v_nome text;
BEGIN
  k := ml.contato_da_reuniao(p_contato);
  IF k.id IS NULL OR ini IS NULL THEN RETURN NULL; END IF;
  -- Uma reserva de cada vez: dois leads nunca ficam com o mesmo horário.
  PERFORM pg_advisory_xact_lock(hashtext('ml.reservas'));
  SELECT * INTO cfg FROM ml.reuniao_config WHERE id = 1;
  v_nome := ml.texto_do_aviso(k.nome, 80);
  res := ml.horario_livre(k.id, ini);
  IF res <> 'livre' THEN
    RETURN jsonb_build_object('aviso', 'reuniao', 'missao_id', k.missao_id, 'detalhe',
      v_nome || ' pediu uma reunião ' || ml.horario_falado(ini) || ', mas esse horário acabou de ficar ocupado. Eu disse que confirmava com você');
  END IF;
  -- A mesma pessoa pediu de novo, ou pediu o mesmo horário outra vez.
  SELECT * INTO ant FROM ml.reservas WHERE contato_id = k.id AND estado = 'esperando' ORDER BY id DESC LIMIT 1;
  IF ant.id IS NOT NULL AND ant.inicio = ini AND ant.vence_em > now() THEN RETURN NULL; END IF;
  UPDATE ml.reservas SET estado = 'trocada', decidida_em = now() WHERE contato_id = k.id AND estado = 'esperando'
  RETURNING * INTO ant;
  IF ant.lote_id IS NOT NULL THEN
    UPDATE ml.lotes SET recusado = true, decidido_em = now() WHERE id = ant.lote_id AND NOT liberado AND NOT recusado;
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'reserva_trocada' WHERE lote_id = ant.lote_id AND estado = 'na_fila';
  END IF;
  conf := COALESCE((SELECT lido_em > now() - interval '1 hour' FROM ml.agenda_leitura WHERE id = 1), false);
  v_txt := 'Tudo certo, o Jean confirmou ' || ml.horario_falado(ini) || '. Até lá';
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (k.missao_id, 'recado', false) RETURNING id INTO v_lote;
  -- A confirmação só entra na fila para o contato ativo; senão, nada é reservado, e o Jean fica sabendo.
  IF ml.enfileirar_lote(v_lote, v_txt, ARRAY[k.id]) = 0 THEN
    DELETE FROM ml.lotes WHERE id = v_lote;
    RETURN jsonb_build_object('aviso', 'reuniao', 'missao_id', k.missao_id, 'detalhe',
      v_nome || ' pediu uma reunião ' || ml.horario_falado(ini) || ', mas não consegui reservar, porque a conversa não está numa missão aberta. Eu disse que confirmava com você');
  END IF;
  INSERT INTO ml.reservas (contato_id, missao_id, inicio, fim, conferida, lote_id, vence_em)
  VALUES (k.id, k.missao_id, ini, ini + make_interval(mins => cfg.duracao_min), conf, v_lote, ml.somar_dias_uteis(now(), 2));
  RETURN jsonb_build_object('aviso', 'reuniao', 'missao_id', k.missao_id, 'lote_id', v_lote, 'detalhe',
    v_nome || ' pediu uma reunião ' || ml.horario_falado(ini) || '. Reservei esse horário'
    || CASE WHEN conf THEN '' ELSE ', mas não consegui conferir na sua agenda, porque não a li na última hora' END
    || '. A mensagem de confirmação, que só sai com o seu ok, é esta, ' || v_txt || ' (o lote ' || v_lote || ')');
END
$fn$;
COMMENT ON FUNCTION ml.reservar_horario(bigint, text) IS 'Workflow 21: reserva o horário livre que a pessoa pediu, com a confirmação num lote que espera o ok do Jean, e devolve o aviso "reuniao" (DEC-197, trava 56).';
REVOKE ALL ON FUNCTION ml.reservar_horario(bigint, text) FROM PUBLIC;

-- 2 dias úteis sem resposta do Jean: a reserva cai, a confirmação não sai, e o Jean é avisado.
CREATE OR REPLACE FUNCTION ml.vencer_reservas()
RETURNS TABLE (aviso text, missao_id bigint, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  r ml.reservas;
BEGIN
  -- O lote que o Jean está decidindo agora fica para a próxima rodada (SKIP LOCKED): o ok e o vencimento nunca se
  -- travam um ao outro.
  FOR r IN SELECT rs.* FROM ml.reservas rs JOIN ml.lotes l ON l.id = rs.lote_id
           WHERE rs.estado = 'esperando' AND rs.vence_em <= now() AND NOT l.liberado AND NOT l.recusado
           FOR UPDATE OF rs, l SKIP LOCKED LOOP
    UPDATE ml.reservas SET estado = 'vencida', decidida_em = now() WHERE id = r.id;
    IF r.lote_id IS NOT NULL THEN
      UPDATE ml.lotes SET recusado = true, decidido_em = now() WHERE id = r.lote_id AND NOT liberado AND NOT recusado;
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'reserva_vencida' WHERE lote_id = r.lote_id AND estado = 'na_fila';
    END IF;
    aviso := 'reuniao_vencida';
    missao_id := r.missao_id;
    detalhe := COALESCE((SELECT ml.texto_do_aviso(k.nome, 80) FROM ml.contatos k WHERE k.id = r.contato_id), 'Um contato')
      || ' pediu uma reunião ' || ml.horario_falado(r.inicio);
    RETURN NEXT;
  END LOOP;
  -- As reservas decididas há mais de 6 meses saem, como as conversas (trava 14).
  DELETE FROM ml.reservas WHERE estado <> 'esperando' AND criada_em < now() - interval '6 months';
END
$fn$;
COMMENT ON FUNCTION ml.vencer_reservas() IS 'Workflow 09: a reserva sem resposta do Jean em 2 dias úteis cai, sem mandar a confirmação, e devolve o aviso "reuniao_vencida" (DEC-197).';
REVOKE ALL ON FUNCTION ml.vencer_reservas() FROM PUBLIC;

-- O 09 leu a agenda: troca os ocupados inteiros (só o começo e o fim), anota a leitura e vence as reservas.
CREATE OR REPLACE FUNCTION ml.gravar_agenda(p jsonb)
RETURNS TABLE (aviso text, missao_id bigint, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF jsonb_typeof(p) IS DISTINCT FROM 'array' OR jsonb_array_length(p) > 2000 THEN
    RAISE EXCEPTION 'agenda_invalida';
  END IF;
  -- Só o começo e o fim: qualquer outra chave recusa a leitura inteira (trava 56).
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p) e
             WHERE jsonb_typeof(e) <> 'object' OR EXISTS (SELECT 1 FROM jsonb_object_keys(e) c WHERE c NOT IN ('inicio', 'fim'))) THEN
    RAISE EXCEPTION 'agenda_invalida';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('ml.reservas'));
  DELETE FROM ml.agenda_ocupados;
  INSERT INTO ml.agenda_ocupados (inicio, fim)
  SELECT (e->>'inicio')::timestamptz, (e->>'fim')::timestamptz FROM jsonb_array_elements(p) e;
  UPDATE ml.agenda_leitura SET lido_em = now(), avisado_em = NULL WHERE id = 1;
  RETURN QUERY SELECT * FROM ml.vencer_reservas();
END
$fn$;
COMMENT ON FUNCTION ml.gravar_agenda(jsonb) IS 'Workflow 09: guarda só o começo e o fim dos ocupados lidos da agenda, troca os anteriores e vence as reservas (DEC-197, trava 56).';
REVOKE ALL ON FUNCTION ml.gravar_agenda(jsonb) FROM PUBLIC;

-- O 09 não conseguiu ler: fica com a leitura anterior; se faz mais de 6 horas sem leitura boa, avisa o Jean, no
-- máximo uma vez por dia, só com o tipo da falha (nunca o endereço). As reservas vencem do mesmo jeito.
CREATE OR REPLACE FUNCTION ml.agenda_falhou(p_tipo text)
RETURNS TABLE (aviso text, missao_id bigint, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  l ml.agenda_leitura;
BEGIN
  UPDATE ml.agenda_leitura SET falhou_em = now() WHERE id = 1 RETURNING * INTO l;
  IF (l.lido_em IS NULL OR l.lido_em < now() - interval '6 hours')
     AND (l.avisado_em IS NULL OR l.avisado_em < now() - interval '24 hours') THEN
    UPDATE ml.agenda_leitura SET avisado_em = now() WHERE id = 1;
    aviso := 'agenda_sem_ler';
    missao_id := NULL;
    detalhe := left(regexp_replace(lower(COALESCE(p_tipo, '')), '[^a-z0-9_ ]', '', 'g'), 60);
    RETURN NEXT;
  END IF;
  RETURN QUERY SELECT * FROM ml.vencer_reservas();
END
$fn$;
COMMENT ON FUNCTION ml.agenda_falhou(text) IS 'Workflow 09: a leitura da agenda falhou; avisa o Jean depois de 6 horas sem leitura boa, uma vez por dia, só com o tipo (DEC-197).';
REVOKE ALL ON FUNCTION ml.agenda_falhou(text) FROM PUBLIC;

-- A ml.marcar_reuniao_pela_ficha do 052: na prospecção, a reunião só fica marcada no CRM com a reserva confirmada pelo
-- Jean (o gatilho abaixo chama esta função no ok dele). A ficha de um horário que ainda espera o ok, que não deu ou que
-- foi recusado não muda a etapa nem fecha o acompanhamento (DEC-184, DEC-197, trava 32). Na secretária, como antes.
CREATE OR REPLACE FUNCTION ml.marcar_reuniao_pela_ficha(p_contato bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; r ml.relacoes; v_confirmada boolean;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF k.pessoa_id IS NULL THEN RETURN; END IF;
  v_confirmada := EXISTS (SELECT 1 FROM ml.reservas WHERE contato_id = k.id AND estado = 'confirmada');
  IF (SELECT papel FROM ml.missoes WHERE id = k.missao_id) = 'prospeccao' AND NOT v_confirmada THEN RETURN; END IF;
  SELECT * INTO r FROM ml.relacoes WHERE pessoa_id = k.pessoa_id AND tipo = ml.tipo_do_contato(k.id) FOR UPDATE;
  IF NOT FOUND OR r.etapa = 'ganho' OR ml.ordem_da_etapa(r.etapa) >= ml.ordem_da_etapa('reuniao_marcada')
     OR (r.etapa_por = 'jean' AND r.etapa IN ('perdido', 'agora_nao')) THEN
    RETURN;
  END IF;
  UPDATE ml.relacoes SET etapa = 'reuniao_marcada', motivo_perda = NULL, etapa_por = 'ela', contato_id = k.id,
    atualizada_em = now(), fim = NULL
  WHERE id = r.id;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  VALUES (k.pessoa_id, r.id, k.missao_id, 'ela', 'etapa',
          CASE WHEN v_confirmada THEN 'Etapa: reunião marcada, confirmada pelo Jean' ELSE 'Etapa: reunião marcada, pela ficha de passagem' END);
  PERFORM ml.ajustar_acompanhamento(r.id);
END
$fn$;
COMMENT ON FUNCTION ml.marcar_reuniao_pela_ficha(bigint) IS 'A reunião marcada no CRM, o fim do acompanhamento dela (DEC-184): na prospecção, só com a reserva confirmada pelo Jean (DEC-197); na secretária, pela ficha.';
REVOKE ALL ON FUNCTION ml.marcar_reuniao_pela_ficha(bigint) FROM PUBLIC;

-- O Jean decidiu o lote da confirmação: aprovou (a reserva fica confirmada, a mensagem sai e o CRM marca a reunião) ou
-- recusou (a reserva sai, e ela pede outro horário à pessoa, na hora). As duas mensagens levam a marca de depois da
-- missão (DEC-178): saem também se a prospecção acabou enquanto a reserva esperava o ok. A troca e o vencimento mudam a
-- reserva antes, e aqui nada sai.
CREATE OR REPLACE FUNCTION ml.reserva_decidida()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  r      ml.reservas;
  v_lote bigint;
  v_txt  text := 'O Jean não vai conseguir nesse horário, que outro dia e horário ficam bons pra você?';
BEGIN
  IF NEW.liberado AND NOT OLD.liberado THEN
    UPDATE ml.reservas SET estado = 'confirmada', decidida_em = now() WHERE lote_id = NEW.id AND estado = 'esperando'
    RETURNING * INTO r;
    IF r.id IS NOT NULL THEN
      UPDATE ml.mensagens SET depois_da_missao = true WHERE lote_id = NEW.id AND estado = 'na_fila';
      -- Só agora, com o ok do Jean, a reunião está marcada no CRM, e o acompanhamento dela acaba (DEC-184).
      PERFORM ml.marcar_reuniao_pela_ficha(r.contato_id);
    END IF;
  END IF;
  IF NEW.recusado AND NOT OLD.recusado THEN
    UPDATE ml.reservas SET estado = 'recusada', decidida_em = now() WHERE lote_id = NEW.id AND estado = 'esperando'
    RETURNING * INTO r;
    IF r.id IS NOT NULL THEN
      INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (r.missao_id, 'recado', true, now()) RETURNING id INTO v_lote;
      -- O contato que ficou fora da missão aberta (ela acabou) recebe do mesmo jeito, menos quem saiu ou foi apagado.
      IF ml.enfileirar_lote(v_lote, v_txt, ARRAY[r.contato_id]) = 0 THEN
        INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
        SELECT k.id, k.numero_hmac, v_lote, 'saida', v_txt, 'texto', 'na_fila' FROM ml.contatos k
        WHERE k.id = r.contato_id AND k.estado <> 'saiu' AND k.apagado_em IS NULL AND k.esquecido_em IS NULL;
      END IF;
      UPDATE ml.mensagens SET depois_da_missao = true WHERE lote_id = v_lote AND estado = 'na_fila';
    END IF;
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.reserva_decidida() IS 'Gatilho da ml.lotes: o Jean aprovou ou recusou o lote da confirmação de uma reunião (DEC-197).';
REVOKE ALL ON FUNCTION ml.reserva_decidida() FROM PUBLIC;
DROP TRIGGER IF EXISTS reserva_decidida ON ml.lotes;
CREATE TRIGGER reserva_decidida AFTER UPDATE OF liberado, recusado ON ml.lotes FOR EACH ROW EXECUTE FUNCTION ml.reserva_decidida();
