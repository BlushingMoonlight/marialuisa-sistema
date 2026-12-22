-- 297_aviso_com_envio_confirmado.sql — O aviso da falha só conta como dado depois de o 30 confirmar o envio, e o não confirmado tenta
-- de novo, sem repetir (DEC-550; travas 125 e 167).
-- Quem usa: o 01 (ml.vigiar_e_por_na_fila, ml.falhas_da_rodada, ml.falhas_avisadas e ml.falhas_devolver) e o 30 (ml.rota_do_aviso,
--   ml.falhas_avisadas e ml.falhas_whatsapp_recusado).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: não. O que já estava marcado (dito_em) continua marcado e não volta a avisar.
-- O que é: a ml.falhas_para_avisar marcava a fila como dita ao pegar, antes de o 30 mandar; com o 30 falhando, o aviso se perdia. Agora
--   o 01 pega um lote por vez, e a marca só vem com a confirmação. Sem ela:
--   - o 30 falhou antes de mandar, ou o WhatsApp recusou: o lote volta, pelos mesmos canais;
--   - o WhatsApp pode ter saído (o tempo acabou, ou a execução caiu no meio): o lote volta só por e-mail, com a mesma chave no Resend;
--   - espera 1, 2, 5, 10 e 20 minutos, e depois 30, até 48 tentativas (umas 22 horas); aí fica no registro técnico, sem aviso.
--   A que continua e a que voltou, que o 01 só entregava ao 30, entram na fila na mesma gravação que as marca.
-- Função recriada a partir da última versão: rota_do_aviso (289). Sai a ml.falhas_para_avisar (289).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.falhas_a_avisar ADD COLUMN IF NOT EXISTS lote uuid;
ALTER TABLE ml.falhas_a_avisar ADD COLUMN IF NOT EXISTS pego_em timestamptz;
ALTER TABLE ml.falhas_a_avisar ADD COLUMN IF NOT EXISTS tentativas smallint NOT NULL DEFAULT 0;
ALTER TABLE ml.falhas_a_avisar ADD COLUMN IF NOT EXISTS tentar_de timestamptz;
ALTER TABLE ml.falhas_a_avisar ADD COLUMN IF NOT EXISTS mandando_em timestamptz;
ALTER TABLE ml.falhas_a_avisar ADD COLUMN IF NOT EXISTS so_email boolean NOT NULL DEFAULT false;
ALTER TABLE ml.falhas_a_avisar ADD COLUMN IF NOT EXISTS guardada boolean NOT NULL DEFAULT false;
ALTER TABLE ml.falhas_a_avisar ADD COLUMN IF NOT EXISTS sem_aviso_em timestamptz;
ALTER TABLE ml.falhas_a_avisar DROP CONSTRAINT IF EXISTS falhas_a_avisar_evento_check;
ALTER TABLE ml.falhas_a_avisar ADD CONSTRAINT falhas_a_avisar_evento_check CHECK (evento IN ('falha', 'falha_continua', 'falha_voltou'));
COMMENT ON COLUMN ml.falhas_a_avisar.evento IS 'falha (a nova), falha_continua (a que não se resolveu sozinha) ou falha_voltou (a que se resolveu).';
COMMENT ON COLUMN ml.falhas_a_avisar.dito_em IS 'Quando o 30 confirmou o envio (DEC-550); vazio, espera. Nas de antes do sql/297, quando entrou num aviso.';
COMMENT ON COLUMN ml.falhas_a_avisar.lote IS 'O aviso que leva esta falha; fica o mesmo nas novas tentativas (DEC-550).';
COMMENT ON COLUMN ml.falhas_a_avisar.pego_em IS 'Quando o 01 entregou o lote ao 30 e ainda não ouviu a resposta; vazio, ninguém está mandando.';
COMMENT ON COLUMN ml.falhas_a_avisar.tentativas IS 'Quantas vezes o lote foi entregue ao 30, no máximo 48.';
COMMENT ON COLUMN ml.falhas_a_avisar.tentar_de IS 'A próxima tentativa só a partir daqui.';
COMMENT ON COLUMN ml.falhas_a_avisar.mandando_em IS 'Quando o 30 ia mandar pelo WhatsApp; volta a vazio se o WhatsApp recusou. Cheio e sem confirmação, pode ter saído.';
COMMENT ON COLUMN ml.falhas_a_avisar.so_email IS 'O WhatsApp pode ter saído: as novas tentativas vão só por e-mail.';
COMMENT ON COLUMN ml.falhas_a_avisar.guardada IS 'Já entrou na ml.alarmes_guardados, com o número dela fora do ar.';
COMMENT ON COLUMN ml.falhas_a_avisar.sem_aviso_em IS 'Quando acabaram as tentativas sem confirmação; o registro técnico conta.';

CREATE OR REPLACE FUNCTION ml.lote_do_aviso(p_detalhe text)
RETURNS uuid
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT substring(p_detalhe FROM '^juntas \["([0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}):[0-9]{1,2}"')::uuid;
$fn$;
COMMENT ON FUNCTION ml.lote_do_aviso(text) IS 'O lote escrito no começo do detalhe do aviso das falhas (DEC-550); vazio nos outros avisos.';
REVOKE ALL ON FUNCTION ml.lote_do_aviso(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.rota_do_aviso(p_evento text, p_detalhe text, p_missao bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE a jsonb := ml.alarme_do_aviso(p_evento, p_detalhe); v_canal text := ml.canal_do_aviso(); v_det text; n integer; v_juntos integer := 1;
  v_lote uuid; v_so_email boolean; v_guardada boolean;
  c_registro CONSTANT jsonb := '{"canal": "email", "nos_dois": false, "so_registro": true}';
BEGIN
  -- O aviso já junto (ml.falhas_da_rodada) e o da falha com o banco fora, que o 01 manda direto: saem agora, sem esperar outra.
  IF (p_evento IN ('falha', 'falha_continua', 'falha_voltou') AND p_detalhe LIKE 'juntas [%') OR (p_evento = 'falha' AND p_detalhe LIKE '% e o banco não respondeu)%') THEN
    v_lote := ml.lote_do_aviso(p_detalhe);
    SELECT bool_or(x.so_email), bool_or(x.guardada) INTO v_so_email, v_guardada FROM ml.falhas_a_avisar x WHERE x.lote = v_lote;
    -- O WhatsApp de uma tentativa anterior pode ter saído: agora, só o e-mail, que não repete (DEC-550).
    IF v_so_email THEN RETURN '{"canal": "email", "nos_dois": false, "so_registro": false}'; END IF;
    IF v_canal = 'whatsapp' THEN
      -- A partir daqui o WhatsApp pode sair: se nada mais for dito, vale como envio incerto.
      UPDATE ml.falhas_a_avisar SET mandando_em = now() WHERE lote = v_lote;
    ELSIF v_guardada IS NOT TRUE THEN
      INSERT INTO ml.alarmes_guardados (evento) VALUES (p_evento);
      UPDATE ml.falhas_a_avisar SET guardada = true WHERE lote = v_lote;
    END IF;
    RETURN jsonb_build_object('canal', v_canal, 'nos_dois', true, 'so_registro', false);
  END IF;
  IF a IS NULL THEN
    -- A coisa técnica que não é alarme: só o registro técnico; com ele desligado, o e-mail, como antes, para nada se perder.
    IF p_evento <> 'troca_modelo' AND (ml.aviso_e_tecnico(p_evento) OR ml.aviso_do_sistema(p_evento, p_detalhe)) THEN
      IF NOT ml.touch_point_ligado('geral.avisos_de_negocio') THEN RETURN '{"canal": "email", "nos_dois": false, "so_registro": false}'; END IF;
      -- As da lista técnica a ml.desviar_tecnico já grava; as outras (o plano e a análise que falharam) entram aqui.
      IF NOT ml.aviso_e_tecnico(p_evento) THEN
        v_det := left(btrim(regexp_replace(COALESCE(p_detalhe, ''), '[[:cntrl:]]+', ' ', 'g')), 300);
        INSERT INTO ml.registro_tecnico (chave, evento, detalhe) VALUES (left(p_evento || ':' || v_det, 160), p_evento, v_det)
        ON CONFLICT (chave) WHERE resolvido_em IS NULL DO UPDATE SET vezes = ml.registro_tecnico.vezes + 1, ultima_em = now();
      END IF;
      RETURN c_registro;
    END IF;
    RETURN jsonb_build_object('canal', ml.canal_do_aviso(p_evento, p_detalhe), 'nos_dois', ml.aviso_nos_dois(p_evento, p_detalhe), 'so_registro', false);
  END IF;
  -- As mensagens que não saíram, ou podem não ter saído, em sequência: esperam 2 minutos sem outra (no máximo 10) e viram um
  -- aviso só, com a quantidade (ml.envios_para_avisar, pelo 22).
  IF p_evento IN ('envio_incerto', 'falha_no_envio') THEN
    IF COALESCE(p_detalhe, '') !~ '^juntos [0-9]{1,6} [0-9]{1,6}$' THEN
      INSERT INTO ml.envios_a_avisar (evento, missao_id) VALUES (p_evento, p_missao);
      RETURN c_registro;
    END IF;
    v_juntos := split_part(p_detalhe, ' ', 2)::integer + split_part(p_detalhe, ' ', 3)::integer;
  END IF;
  DELETE FROM ml.envios_a_avisar WHERE dito_em < now() - interval '30 days';
  DELETE FROM ml.alarmes WHERE voltou_em < now() - interval '90 days';
  DELETE FROM ml.alarmes_guardados WHERE dito_em < now() - interval '30 days';
  IF a->>'fase' = 'abre' THEN
    INSERT INTO ml.alarmes (chave, evento) VALUES (a->>'chave', p_evento)
    ON CONFLICT (chave) WHERE voltou_em IS NULL DO UPDATE SET vezes = ml.alarmes.vezes + 1, evento = EXCLUDED.evento,
      aberto_em = CASE WHEN EXCLUDED.evento = 'numero_caiu' THEN EXCLUDED.aberto_em ELSE ml.alarmes.aberto_em END RETURNING vezes INTO n;
    -- Já avisado, e ainda não voltou: não repete. Menos a falha nova que pode ter deixado alguém para trás (a
    -- ml.registrar_falha só a dá como nova uma vez, DEC-525) e o número que caiu (o 04 só avisa quando muda): sempre avisam.
    IF n > 1 AND p_evento NOT IN ('falha', 'numero_caiu') THEN RETURN c_registro; END IF;
  ELSIF a->>'fase' = 'fecha' THEN
    UPDATE ml.alarmes SET voltou_em = now() WHERE chave = a->>'chave' AND voltou_em IS NULL;
    GET DIAGNOSTICS n = ROW_COUNT;
    IF p_evento = 'agenda_voltou' THEN UPDATE ml.registro_tecnico SET resolvido_em = now() WHERE chave = 'agenda_sem_ler' AND resolvido_em IS NULL; END IF;
    -- A volta do que o Jean nunca soube não vira aviso; o número e a IA avisam sempre (só mudam de verdade).
    IF n = 0 AND p_evento NOT IN ('numero_voltou', 'ia_destravou', 'ia_voltou') THEN RETURN c_registro; END IF;
  END IF;
  -- A falha, a que continua e a volta esperam na fila e saem pelo 01 (ml.falhas_da_rodada, DEC-540 e DEC-550).
  IF p_evento IN ('falha', 'falha_continua', 'falha_voltou') THEN
    INSERT INTO ml.falhas_a_avisar (evento, detalhe, fechou) VALUES (p_evento, left(COALESCE(p_detalhe, ''), 300), ml.como_fechou(p_evento, p_detalhe));
    DELETE FROM ml.falhas_a_avisar WHERE COALESCE(dito_em, sem_aviso_em) < now() - interval '30 days';
    RETURN c_registro;
  END IF;
  IF v_canal = 'whatsapp' THEN
    IF p_evento = 'numero_voltou' THEN UPDATE ml.alarmes_guardados SET dito_em = now() WHERE dito_em IS NULL; END IF;
  ELSIF p_evento <> 'numero_caiu' THEN
    -- O número dela fora do ar: o e-mail agora, e o WhatsApp junto do "o número voltou".
    INSERT INTO ml.alarmes_guardados (evento) SELECT p_evento FROM generate_series(1, LEAST(GREATEST(v_juntos, 1), 500));
  END IF;
  RETURN jsonb_build_object('canal', v_canal, 'nos_dois', true, 'so_registro', false);
END
$fn$;
COMMENT ON FUNCTION ml.rota_do_aviso(text, text, bigint) IS 'Workflow 30, ml.registrar_falha e ml.vigiar_e_por_na_fila: por onde o aviso vai (DEC-536, trava 167): o alarme, por e-mail e WhatsApp, uma vez, e outra quando volta; a falha técnica isolada, só no registro; a que pode ter deixado alguém para trás, a que continua e a volta esperam na fila (DEC-540), e a nova tentativa vai só por e-mail quando o WhatsApp pode ter saído (DEC-550); o resto, como antes. Com o número fora, o e-mail na hora e o WhatsApp na volta.';
REVOKE ALL ON FUNCTION ml.rota_do_aviso(text, text, bigint) FROM PUBLIC;

-- O lote sem confirmação: marca a próxima tentativa ou, no fim delas, deixa no registro técnico.
CREATE OR REPLACE FUNCTION ml.falhas_soltar_lote(p_lote uuid, p_so_email boolean, p_agora timestamptz)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  UPDATE ml.falhas_a_avisar x SET pego_em = NULL, so_email = x.so_email OR p_so_email,
    sem_aviso_em = CASE WHEN x.tentativas >= 48 THEN p_agora END,
    tentar_de = p_agora + make_interval(mins => COALESCE((ARRAY[1, 2, 5, 10, 20])[x.tentativas], 30))
  WHERE x.lote = p_lote AND x.pego_em IS NOT NULL AND x.dito_em IS NULL AND x.sem_aviso_em IS NULL;
  SELECT count(*) INTO n FROM ml.falhas_a_avisar x WHERE x.lote = p_lote AND x.sem_aviso_em = p_agora;
  IF n > 0 THEN
    INSERT INTO ml.registro_tecnico (chave, evento, detalhe) VALUES ('falha_sem_aviso', 'falha_sem_aviso', n || ' sem confirmação de envio depois de 48 tentativas')
    ON CONFLICT (chave) WHERE resolvido_em IS NULL DO UPDATE SET detalhe = EXCLUDED.detalhe, vezes = ml.registro_tecnico.vezes + 1, ultima_em = now();
  END IF;
END
$fn$;
COMMENT ON FUNCTION ml.falhas_soltar_lote(uuid, boolean, timestamptz) IS 'O lote de falhas sem confirmação espera 1, 2, 5, 10, 20 e depois 30 minutos, até 48 tentativas; no fim, fica no registro técnico (DEC-550, trava 167).';
REVOKE ALL ON FUNCTION ml.falhas_soltar_lote(uuid, boolean, timestamptz) FROM PUBLIC;

DROP FUNCTION IF EXISTS ml.falhas_para_avisar(timestamptz);
CREATE OR REPLACE FUNCTION ml.falhas_da_rodada(p_agora timestamptz DEFAULT now())
RETURNS TABLE (evento text, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE v_lote uuid; v_evento text; v uuid;
BEGIN
  -- Uma rodada do 01 por vez: a outra sai sem nada, e olha de novo em 20 segundos.
  IF NOT pg_try_advisory_xact_lock(hashtext('ml.falhas_da_rodada')) THEN RETURN; END IF;
  -- O lote sem resposta há 10 minutos: a execução caiu no meio, e não se sabe onde. Volta só por e-mail.
  FOR v IN SELECT DISTINCT x.lote FROM ml.falhas_a_avisar x
           WHERE x.dito_em IS NULL AND x.sem_aviso_em IS NULL AND x.pego_em <= p_agora - interval '10 minutes' LOOP
    PERFORM ml.falhas_soltar_lote(v, true, p_agora);
    UPDATE ml.falhas_a_avisar x SET tentar_de = p_agora WHERE x.lote = v AND x.sem_aviso_em IS NULL;
  END LOOP;
  -- Primeiro, a nova tentativa que chegou na hora.
  SELECT x.lote, x.evento INTO v_lote, v_evento FROM ml.falhas_a_avisar x
  WHERE x.lote IS NOT NULL AND x.dito_em IS NULL AND x.sem_aviso_em IS NULL AND x.pego_em IS NULL AND x.tentar_de <= p_agora
  ORDER BY x.tentar_de, x.id LIMIT 1;
  IF v_lote IS NULL THEN
    -- Senão, um aviso novo: a sequência acabou (2 minutos sem outra) ou já dura 10. São 100 segundos, e não 120, porque o 01 olha de 20 em
    -- 20. Enquanto um lote do mesmo evento espera confirmação, as novas esperam juntas, para a volta dos canais não virar uma rajada; o que
    -- só falta por e-mail não segura ninguém.
    SELECT x.evento INTO v_evento FROM ml.falhas_a_avisar x
    WHERE x.lote IS NULL AND x.dito_em IS NULL
      AND NOT EXISTS (SELECT 1 FROM ml.falhas_a_avisar y WHERE y.evento = x.evento AND y.lote IS NOT NULL AND y.dito_em IS NULL AND y.sem_aviso_em IS NULL AND NOT y.so_email)
    GROUP BY x.evento
    HAVING max(x.criado_em) <= p_agora - interval '100 seconds' OR min(x.criado_em) <= p_agora - interval '10 minutes'
    ORDER BY x.evento LIMIT 1;
    IF v_evento IS NULL THEN RETURN; END IF;
    v_lote := gen_random_uuid();
    -- A que continua vai sozinha, com o texto dela; as novas e as que voltaram, juntas.
    UPDATE ml.falhas_a_avisar x SET lote = v_lote
    WHERE x.id IN (SELECT y.id FROM ml.falhas_a_avisar y WHERE y.evento = v_evento AND y.lote IS NULL AND y.dito_em IS NULL
                   ORDER BY y.id LIMIT CASE WHEN v_evento = 'falha_continua' THEN 1 END);
  END IF;
  UPDATE ml.falhas_a_avisar x SET pego_em = p_agora, tentativas = x.tentativas + 1, mandando_em = NULL WHERE x.lote = v_lote;
  -- O aviso leva tudo no detalhe, para o 30 não precisar do banco para escrever: o workflow, quantas falhas, o que pode ter ficado para
  -- trás e por qual regra fecharam. O lote vem primeiro, porque o 30 corta o que passa à rota. O número depois do lote muda a cada 4 tentativas: é a chave do e-mail no Resend.
  RETURN QUERY
  WITH uma AS (SELECT d.detalhe, min(d.id) AS id, max(d.fechou) AS fechou, max(d.tentativas) AS vez FROM ml.falhas_a_avisar d WHERE d.lote = v_lote GROUP BY d.detalhe),
  por AS (SELECT w.nome, min(u.id) AS id, count(*) AS n, min(u.detalhe) AS um, max(u.vez) AS vez,
                 array_agg(DISTINCT ml.efeito_da_falha(u.detalhe)) FILTER (WHERE ml.efeito_da_falha(u.detalhe) IS NOT NULL) AS efeitos,
                 array_agg(DISTINCT COALESCE(u.fechou, '')) AS regras
          FROM uma u CROSS JOIN LATERAL (SELECT COALESCE(substring(u.detalhe FROM '^([0-9]{2} - [^()]+?(?: \([^()]+\))?) \([^()]+\)(?: [0-9]+ vezes)?(?:,? no nó .*)?$'), left(u.detalhe, 60)) AS nome) w
          GROUP BY w.nome)
  SELECT v_evento, 'juntas ' || (jsonb_build_array(v_lote || ':' || (max(p.vez) - 1) / 4) || jsonb_agg(jsonb_strip_nulls(jsonb_build_object('w', p.nome, 'n', p.n, 'e', p.efeitos, 'f', p.regras,
           'd', CASE WHEN (SELECT count(*) FROM uma) = 1 THEN p.um END)) ORDER BY p.id))::text
  FROM por p;
END
$fn$;
COMMENT ON FUNCTION ml.falhas_da_rodada(timestamptz) IS 'Workflow 01, de 20 em 20 segundos (DEC-540, DEC-550, trava 167): um aviso por vez, com as falhas em sequência, as que continuam ou as que voltaram; não marca como dito (ml.falhas_avisadas). O sem resposta há 10 minutos volta só por e-mail.';
REVOKE ALL ON FUNCTION ml.falhas_da_rodada(timestamptz) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.falhas_avisadas(p_detalhe text)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  UPDATE ml.falhas_a_avisar SET dito_em = now(), pego_em = NULL, sem_aviso_em = NULL WHERE lote = ml.lote_do_aviso(p_detalhe) AND dito_em IS NULL;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.falhas_avisadas(text) IS 'Workflow 30, assim que um canal aceitou o aviso, e workflow 01, quando o 30 voltou bem: só agora as falhas do lote contam como avisadas (DEC-550, trava 167). Nos outros avisos, não faz nada.';
REVOKE ALL ON FUNCTION ml.falhas_avisadas(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.falhas_whatsapp_recusado(p_detalhe text, p_erro text)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  -- A mesma lista da ml.falha_no_envio (DEC-525): sem resposta, tempo esgotado, 502 e 504 podem ter saído.
  IF COALESCE(p_erro, '') ~* '(^$|envio_sem_resposta|timeout|timed out|etimedout|esockettimedout|econnaborted|econnreset|socket hang up|aborted|(^|[^0-9])50[24]([^0-9]|$))' THEN RETURN false; END IF;
  UPDATE ml.falhas_a_avisar SET mandando_em = NULL WHERE lote = ml.lote_do_aviso(p_detalhe) AND dito_em IS NULL;
  RETURN FOUND;
END
$fn$;
COMMENT ON FUNCTION ml.falhas_whatsapp_recusado(text, text) IS 'Workflow 30: o WhatsApp recusou o aviso das falhas, e a nova tentativa pode ir por ele de novo; na dúvida, não muda nada, e ela vai só por e-mail (DEC-550).';
REVOKE ALL ON FUNCTION ml.falhas_whatsapp_recusado(text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.falhas_devolver(p_detalhe text, p_agora timestamptz DEFAULT now())
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_lote uuid := ml.lote_do_aviso(p_detalhe); v_saiu boolean; n integer;
BEGIN
  SELECT count(*), bool_or(x.mandando_em IS NOT NULL) INTO n, v_saiu FROM ml.falhas_a_avisar x WHERE x.lote = v_lote AND x.pego_em IS NOT NULL AND x.dito_em IS NULL;
  IF n > 0 THEN PERFORM ml.falhas_soltar_lote(v_lote, v_saiu, p_agora); END IF;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.falhas_devolver(text, timestamptz) IS 'Workflow 01, quando o 30 falhou: o lote volta à fila, com o intervalo; só por e-mail se o WhatsApp pode ter saído (DEC-550, trava 167). O já confirmado não volta.';
REVOKE ALL ON FUNCTION ml.falhas_devolver(text, timestamptz) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.vigiar_e_por_na_fila()
RETURNS TABLE (evento text, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record;
BEGIN
  -- A que continua e a que voltou entram na fila na mesma gravação que as marca: se o 30 falhar, não se perdem.
  FOR x IN SELECT v.evento AS ev, v.detalhe AS det FROM ml.vigiar_falhas_e_comandos() v LOOP
    IF x.ev IN ('falha_continua', 'falha_voltou') THEN
      IF (ml.rota_do_aviso(x.ev, x.det)->>'so_registro')::boolean THEN PERFORM ml.desviar_tecnico(x.ev, x.det); CONTINUE; END IF;
    END IF;
    evento := x.ev; detalhe := x.det; RETURN NEXT;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.vigiar_e_por_na_fila() IS 'Workflow 01, de hora em hora: a ml.vigiar_falhas_e_comandos, com a falha que continua e a que voltou já na fila do aviso (DEC-550, trava 167); o resto volta para o 30.';
REVOKE ALL ON FUNCTION ml.vigiar_e_por_na_fila() FROM PUBLIC;
