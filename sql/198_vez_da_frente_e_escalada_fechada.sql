-- 198_vez_da_frente_e_escalada_fechada.sql — A frente da vez que não consegue mandar perde a vez no horário (DEC-429,
-- trava 131) e o "libera a escalada N" numa escalada fechada diz a verdade (DEC-430).
-- Quem usa: o 22 (a ml.liberar_envio pela ml.cota_do_horario_cheia(mensagem), na ml.fila_para_enviar, e a
--   ml.contar_abordagem, na ml.reservar_envio); o 17 (a ml.pedir_liberar_contato, no "libera a escalada N").
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS e CREATE OR REPLACE.
-- Apaga dado: não.
--
-- O que é: em 2 partes.
--   1. A vez da frente com limite (DEC-429): as 5 abordagens de cada horário vão por vez entre as frentes que têm
--      primeira mensagem esperando (DEC-423). Até aqui, a frente da vez que estava presa por outro motivo (o horário de
--      atendimento do contato fora de todos os horários, a janela da missão) continuava "esperando", a outra frente
--      aguardava a vez dela e o horário sobrava, todo dia. Agora a frente só segura a vez com uma mensagem que pode
--      sair: a que a fila ainda não tentou neste horário, ou cuja última tentativa só parou na cota (a marca nova
--      mensagens.cota_esperou_em, gravada quando a cota ou a vez seguram a mensagem). A mensagem que a fila tentou neste
--      horário e que parou por outro motivo não segura a vez de ninguém: a outra frente usa o horário. O limite de 5 por
--      horário e 15 por dia continua na ml.contar_abordagem, com a trava (pg_advisory_xact_lock) antes da conta.
--   2. A escalada fechada (DEC-430): o "libera a escalada N" numa escalada que a missão encerrada fechou (DEC-427)
--      respondia "Essa escalada já foi liberada.". Agora o 17 recebe o motivo "fechada", a data e a hora, o porquê
--      gravado (fechada_por) e se o contato continua pausado, e diz isso ao Jean.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A vez da frente com limite ----------
ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS cota_esperou_em timestamptz;
COMMENT ON COLUMN ml.mensagens.cota_esperou_em IS 'A última vez que a cota de abordagens ou a vez da frente seguraram esta primeira mensagem da empresa (DEC-423, DEC-429): com ela igual ou depois da tentou_em, a mensagem só espera a vez e segura a vez da frente dela no horário; tentada depois por outro motivo, não segura.';

-- A frente presa não segura a vez (DEC-429): a mensagem da outra frente conta como esperando só se a fila ainda não a
-- tentou neste horário de hoje, ou se a última tentativa dela parou só na cota (cota_esperou_em >= tentou_em). O resto
-- igual ao sql/196.
CREATE OR REPLACE FUNCTION ml.vez_da_frente(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH agora AS (SELECT (now() AT TIME ZONE 'America/Sao_Paulo')::date AS dia, ml.horario_de_abordagem(now()) AS hor),
  usadas AS (SELECT mi.frente_id, count(*) AS n
             FROM ml.abordagens a JOIN agora ON a.dia = agora.dia AND a.horario = agora.hor
             JOIN ml.mensagens m ON m.id = a.mensagem_id JOIN ml.lotes l ON l.id = m.lote_id
             JOIN ml.missoes mi ON mi.id = l.missao_id
             WHERE mi.frente_id IS NOT NULL GROUP BY mi.frente_id),
  minha AS (SELECT ml.frente_da_mensagem(p_mensagem) AS f)
  SELECT minha.f IS NULL OR NOT EXISTS (
    SELECT 1 FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id AND l.tipo = 'primeiro' AND l.liberado
    JOIN ml.missoes mi ON mi.id = l.missao_id AND mi.da_empresa AND mi.estado = 'em_andamento'
    CROSS JOIN agora
    WHERE m.estado = 'na_fila' AND m.direcao = 'saida' AND m.parte_de IS NULL
      AND mi.frente_id IS NOT NULL AND mi.frente_id <> minha.f AND ml.frente_trabalha(mi.frente_id)
      AND NOT EXISTS (SELECT 1 FROM ml.abordagens a WHERE a.mensagem_id = m.id)
      -- Presa por outro motivo neste horário (DEC-429): tentada neste horário de hoje e parada fora da cota.
      AND NOT (m.tentou_em IS NOT NULL
               AND (m.tentou_em AT TIME ZONE 'America/Sao_Paulo')::date = agora.dia
               AND ml.horario_de_abordagem(m.tentou_em) IS NOT DISTINCT FROM agora.hor
               AND (m.cota_esperou_em IS NULL OR m.cota_esperou_em < m.tentou_em)
               -- A que a fila já mandou sair (o enviando_em gravado com a tentou_em) não está presa: está saindo.
               AND m.enviando_em IS DISTINCT FROM m.tentou_em)
      AND COALESCE((SELECT u.n FROM usadas u WHERE u.frente_id = mi.frente_id), 0)
          < COALESCE((SELECT u.n FROM usadas u WHERE u.frente_id = minha.f), 0))
  FROM minha;
$fn$;
COMMENT ON FUNCTION ml.vez_da_frente(bigint) IS 'A cota repartida (DEC-423, DEC-429, trava 126 e 131): a frente da mensagem pega mais uma abordagem no horário só quando nenhuma outra frente que trabalha e espera tem menos do que ela; a frente presa por outro motivo neste horário (tentada e parada fora da cota) não espera e perde a vez; sem frente, sempre.';
REVOKE ALL ON FUNCTION ml.vez_da_frente(bigint) FROM PUBLIC;

-- A pergunta da ml.liberar_envio, a do sql/196, que agora marca a mensagem da empresa que a cota ou a vez seguraram (a
-- marca diz à vez da frente que ela só espera a vez, DEC-429).
CREATE OR REPLACE FUNCTION ml.cota_do_horario_cheia(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_cheia boolean := ml.cota_do_horario_cheia() OR NOT ml.vez_da_frente(p_mensagem);
BEGIN
  IF v_cheia AND ml.frente_da_mensagem(p_mensagem) IS NOT NULL THEN
    UPDATE ml.mensagens SET cota_esperou_em = now() WHERE id = p_mensagem;
  END IF;
  RETURN v_cheia;
END
$fn$;
COMMENT ON FUNCTION ml.cota_do_horario_cheia(bigint) IS 'Sem cota de abordagem agora para esta mensagem (DEC-418, DEC-423, trava 126): fora dos horários, as 5 do horário contadas ou fora da vez da frente dela; a mensagem da empresa segura assim ganha a marca cota_esperou_em (DEC-429, trava 131).';
REVOKE ALL ON FUNCTION ml.cota_do_horario_cheia(bigint) FROM PUBLIC;

-- A conta, a do sql/196, com a mesma marca quando a cota ou a vez seguram depois da trava.
CREATE OR REPLACE FUNCTION ml.contar_abordagem(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_hor text := ml.horario_de_abordagem(now()); v_dia date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  -- Fora dos horários (noite, sábado, domingo), nenhuma abordagem sai, nem a que já foi contada e voltou à fila.
  IF v_hor IS NULL THEN RETURN false; END IF;
  PERFORM pg_advisory_xact_lock(hashtext('ml.abordagens'));
  -- Conferido depois da trava: duas rodadas do 22 com a mesma mensagem não contam duas vezes nem dão erro.
  IF EXISTS (SELECT 1 FROM ml.abordagens WHERE mensagem_id = p_mensagem) THEN RETURN true; END IF;
  -- As 5 do horário (DEC-418) e a vez da frente (DEC-423, DEC-429), depois da trava: dois envios ao mesmo tempo não
  -- passam de 5 nem passam a vez.
  IF (SELECT count(*) FROM ml.abordagens WHERE dia = v_dia AND horario = v_hor) >= 5 OR NOT ml.vez_da_frente(p_mensagem) THEN
    UPDATE ml.mensagens SET cota_esperou_em = now() WHERE id = p_mensagem AND ml.frente_da_mensagem(p_mensagem) IS NOT NULL;
    RETURN false;
  END IF;
  INSERT INTO ml.abordagens (mensagem_id, dia, horario) VALUES (p_mensagem, v_dia, v_hor) ON CONFLICT (mensagem_id) DO NOTHING;
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.contar_abordagem(bigint) IS 'A cota de abordagens novas (DEC-418, trava 126): a primeira mensagem da empresa sai só se o horário de agora (manhã, tarde ou fim da tarde, nos dias úteis) tem menos de 5 e é a vez da frente dela (DEC-423, DEC-429); conta a mensagem uma vez. O que sobra num horário não passa ao seguinte.';
REVOKE ALL ON FUNCTION ml.contar_abordagem(bigint) FROM PUBLIC;

-- ---------- 2. A escalada fechada ----------
-- A do sql/070, com a escalada fechada (DEC-427) separada da liberada: o motivo "fechada", quando e por quê.
CREATE OR REPLACE FUNCTION ml.pedir_liberar_contato(p_escalada bigint, p_orientacao text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.escaladas; r jsonb;
BEGIN
  SELECT * INTO e FROM ml.escaladas WHERE id = p_escalada;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei'); END IF;
  -- A fechada (DEC-430): nunca "já foi liberada"; o 17 diz quando, por quê e o que o Jean pode fazer.
  IF e.estado = 'fechada' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fechada', 'escalada_id', e.id, 'fechada_por', e.fechada_por,
                              'quando', ml.quando_foi(e.fechada_em, now()),
                              -- A escalada fechada não tira a pausa do contato (só a liberação tira, DEC-241): o 17
                              -- não promete resposta a quem continua pausado.
                              'pausado', EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = e.contato_id AND k.pausado_em IS NOT NULL),
                              'hora', to_char(e.fechada_em AT TIME ZONE 'America/Sao_Paulo', 'HH24"h"MI'));
  END IF;
  IF e.estado <> 'esperando' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_liberada', 'escalada_id', e.id); END IF;
  r := ml.criar_ordem_pendente('liberar_contato', jsonb_build_object('escalada_id', e.id, 'orientacao', COALESCE(ml.frase_limpa(p_orientacao, 500), '')));
  RETURN r || jsonb_build_object('escalada_id', e.id, 'tipo', e.tipo, 'apelido', ml.apelido_do_contato(e.contato_id),
                                 'orientacao', COALESCE(ml.frase_limpa(p_orientacao, 500), ''));
END
$fn$;
COMMENT ON FUNCTION ml.pedir_liberar_contato(bigint, text) IS 'Workflow 17: a resposta do Jean a uma escalada espera o "pode" (DEC-227, trava 29); a escalada fechada volta com o motivo "fechada", a data, a hora, o porquê gravado e se o contato continua pausado (DEC-430), nunca como liberada.';
REVOKE ALL ON FUNCTION ml.pedir_liberar_contato(bigint, text) FROM PUBLIC;
