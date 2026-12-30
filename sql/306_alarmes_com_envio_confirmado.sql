-- 306_alarmes_com_envio_confirmado.sql — Os outros alarmes, as mensagens que não saíram e as perguntas antigas também só contam como
-- avisados depois de o envio ser confirmado, pela mesma fila das falhas (DEC-559; trava 167).
-- Quem usa: o 30 (ml.rota_com_fila), o 01 (ml.avisos_da_rodada e ml.vigiar_e_por_na_fila) e o 22 (ml.envios_na_fila).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: não. O alarme já aberto e o que já foi avisado não entram na fila.
-- O que é: a ml.falhas_a_avisar (sql/289 e sql/297) recebe também os alarmes da ml.alarme_do_aviso e o aviso das perguntas antigas
--   (perguntas_ao_jean, DEC-557). O 30 põe na fila em vez de mandar, e o 01 os entrega em até 20 segundos, com a confirmação, as
--   novas tentativas e o e-mail sem repetição do sql/297. O número e a IA parada passam na frente; os comuns saem um por minuto.
--   A notícia nova de um problema encerra a de antes que ainda não foi confirmada, para a última que chega ser sempre a certa.
-- Funções recriadas a partir da última versão: rota_do_aviso, falhas_devolver e vigiar_e_por_na_fila (297). Sai a ml.falhas_da_rodada (297), que vira a ml.avisos_da_rodada.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.falhas_a_avisar ADD COLUMN IF NOT EXISTS missao_id bigint;
ALTER TABLE ml.falhas_a_avisar ADD COLUMN IF NOT EXISTS chave text;
ALTER TABLE ml.falhas_a_avisar ADD COLUMN IF NOT EXISTS volta jsonb;
ALTER TABLE ml.falhas_a_avisar DROP CONSTRAINT IF EXISTS falhas_a_avisar_evento_check;
ALTER TABLE ml.falhas_a_avisar ADD CONSTRAINT falhas_a_avisar_evento_check CHECK (evento ~ '^[a-z_0-9]{1,40}$');
ALTER TABLE ml.falhas_a_avisar DROP CONSTRAINT IF EXISTS falhas_a_avisar_detalhe_check;
ALTER TABLE ml.falhas_a_avisar ADD CONSTRAINT falhas_a_avisar_detalhe_check CHECK (length(detalhe) <= 8000);
COMMENT ON TABLE  ml.falhas_a_avisar IS 'A fila dos avisos do sistema ao Jean: as falhas, que se juntam em sequência (DEC-540), e os outros alarmes, um por um (DEC-559). Só conta como dito com o envio confirmado (DEC-550, trava 167). Só as perguntas antigas levam nome, até o aviso sair.';
COMMENT ON COLUMN ml.falhas_a_avisar.evento IS 'O evento do 30: falha, falha_continua e falha_voltou, um dos alarmes da ml.alarme_do_aviso, ou conferir_resposta (as perguntas antigas).';
COMMENT ON COLUMN ml.falhas_a_avisar.detalhe IS 'O detalhe do aviso, como o 30 o recebe; nas perguntas antigas, só a quantidade depois de dito.';
COMMENT ON COLUMN ml.falhas_a_avisar.missao_id IS 'A missão do aviso, quando tem.';
ALTER TABLE ml.falhas_a_avisar ADD COLUMN IF NOT EXISTS substituida_em timestamptz;
COMMENT ON COLUMN ml.falhas_a_avisar.substituida_em IS 'Quando a notícia seguinte do mesmo problema a encerrou antes de ser confirmada (a volta encerra a queda, e a queda nova, a volta); não sai mais.';
COMMENT ON COLUMN ml.falhas_a_avisar.chave IS 'O problema do alarme (o da ml.alarmes, ou o evento). Vazio nas falhas.';
COMMENT ON COLUMN ml.falhas_a_avisar.volta IS 'No "o número voltou", quando caiu e o que só foi por e-mail, lido na hora em que ele voltou; na volta do que o Jean ainda não soube, de quando a quando durou (fora).';

CREATE OR REPLACE FUNCTION ml.alarme_urgente(p_evento text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT p_evento IN ('numero_caiu', 'numero_voltou', 'ia_parada', 'ia_destravou') $fn$;
COMMENT ON FUNCTION ml.alarme_urgente(text) IS 'O alarme que não espera atrás de outro aviso (DEC-559): o número fora do ar, a IA parada e a volta dos dois.';
REVOKE ALL ON FUNCTION ml.alarme_urgente(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.rota_do_aviso(p_evento text, p_detalhe text, p_missao bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE a jsonb := ml.alarme_do_aviso(p_evento, p_detalhe); v_canal text := ml.canal_do_aviso(); v_det text; n integer; v_juntos integer := 1;
  v_lote uuid; v_so_email boolean; v_guardada boolean; v_dois boolean := true;
  c_registro CONSTANT jsonb := '{"canal": "email", "nos_dois": false, "so_registro": true}';
BEGIN
  -- O aviso já junto (ml.avisos_da_rodada) e o da falha com o banco fora, que o 01 manda direto: saem agora, sem esperar outra.
  -- Desde a DEC-559, também o de qualquer evento que já veio da fila, com o lote.
  IF ml.lote_do_aviso(p_detalhe) IS NOT NULL OR (p_evento IN ('falha', 'falha_continua', 'falha_voltou') AND p_detalhe LIKE 'juntas [%') OR (p_evento = 'falha' AND p_detalhe LIKE '% e o banco não respondeu)%') THEN
    v_lote := ml.lote_do_aviso(p_detalhe);
    SELECT bool_or(x.so_email), bool_or(x.guardada) INTO v_so_email, v_guardada FROM ml.falhas_a_avisar x WHERE x.lote = v_lote;
    -- A notícia seguinte do mesmo problema já a encerrou: não sai (DEC-559).
    UPDATE ml.falhas_a_avisar SET pego_em = NULL WHERE lote = v_lote AND substituida_em IS NOT NULL;
    IF FOUND THEN RETURN c_registro; END IF;
    -- O WhatsApp de uma tentativa anterior pode ter saído: agora, só o e-mail, que não repete (DEC-550).
    IF v_so_email THEN RETURN '{"canal": "email", "nos_dois": false, "so_registro": false}'; END IF;
    -- As perguntas antigas não são alarme: vão pelo WhatsApp, com o e-mail só de reserva, como sempre.
    IF p_evento = 'conferir_resposta' THEN v_canal := ml.canal_do_aviso(p_evento, p_detalhe); v_dois := ml.aviso_nos_dois(p_evento, p_detalhe); END IF;
    IF v_canal = 'whatsapp' THEN
      -- A partir daqui o WhatsApp pode sair: se nada mais for dito, vale como envio incerto.
      UPDATE ml.falhas_a_avisar SET mandando_em = now() WHERE lote = v_lote;
    ELSIF v_guardada IS NOT TRUE AND p_evento NOT IN ('numero_caiu', 'conferir_resposta') THEN
      INSERT INTO ml.alarmes_guardados (evento) VALUES (p_evento);
      UPDATE ml.falhas_a_avisar SET guardada = true WHERE lote = v_lote;
    END IF;
    RETURN jsonb_build_object('canal', v_canal, 'nos_dois', v_dois, 'so_registro', false);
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
  -- A falha, a que continua e a volta esperam na fila e saem pelo 01 (ml.avisos_da_rodada, DEC-540 e DEC-550).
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

CREATE OR REPLACE FUNCTION ml.periodo_fora(p_de timestamptz, p_ate timestamptz)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Sempre com o dia: o aviso pode chegar depois da meia-noite.
  SELECT 'das ' || to_char(d, 'HH24"h"MI') || CASE WHEN d::date <> a::date THEN to_char(d, '" de "DD/MM') ELSE '' END || ' às ' || to_char(a, 'HH24"h"MI" de "DD/MM')
  FROM (SELECT p_de AT TIME ZONE 'America/Sao_Paulo' AS d, p_ate AT TIME ZONE 'America/Sao_Paulo' AS a) x;
$fn$;
COMMENT ON FUNCTION ml.periodo_fora(timestamptz, timestamptz) IS 'De quando a quando o problema durou, para a volta que se explica sozinha (DEC-559): "das 14h02 às 14h31 de 22/12".';
REVOKE ALL ON FUNCTION ml.periodo_fora(timestamptz, timestamptz) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.rota_com_fila(p_evento text, p_detalhe text, p_missao bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_volta jsonb := ml.alarmes_da_volta(p_evento); a jsonb := ml.alarme_do_aviso(p_evento, left(p_detalhe, 300));
  v_velhas boolean := p_evento = 'conferir_resposta' AND COALESCE(p_detalhe, '') LIKE 'perguntas_ao_jean %';
  v_aberto timestamptz := (SELECT x.aberto_em FROM ml.alarmes x WHERE x.chave = a->>'chave' AND x.voltou_em IS NULL);
  r jsonb := ml.rota_do_aviso(p_evento, left(p_detalhe, 300), p_missao);
BEGIN
  -- O que já veio da fila, o que não vai ao Jean, o que não é alarme e a falha (que a ml.rota_do_aviso já põe na fila) seguem a rota.
  IF p_detalhe LIKE 'juntas [%' OR (r->>'so_registro')::boolean OR p_evento IN ('falha', 'falha_continua', 'falha_voltou') OR (a IS NULL AND NOT v_velhas)
     OR ml.aviso_para_o_resumo(p_evento, p_missao, p_detalhe) OR NOT ml.aviso_vai_agora(p_evento, p_missao) THEN RETURN r; END IF;
  IF a->>'fase' IN ('abre', 'fecha') THEN
    -- A volta do que o Jean ainda não soube (a queda sem confirmação, também a que acabou as tentativas) diz de quando a quando foi.
    IF a->>'fase' = 'fecha' AND EXISTS (SELECT 1 FROM ml.falhas_a_avisar x WHERE x.chave = a->>'chave' AND x.criado_em >= v_aberto AND x.dito_em IS NULL) THEN
      v_volta := COALESCE(v_volta, '{}') || jsonb_build_object('fora', ml.periodo_fora(v_aberto, now()));
    END IF;
    -- A notícia nova encerra a de antes que não foi confirmada: a volta, a queda; e a queda nova, a volta. O que a volta encerrada ia
    -- contar (o que só foi por e-mail) fica para a próxima.
    UPDATE ml.alarmes_guardados g SET dito_em = NULL FROM ml.falhas_a_avisar x
    WHERE x.chave = a->>'chave' AND x.evento = 'numero_voltou' AND x.dito_em IS NULL AND x.sem_aviso_em IS NULL AND g.dito_em = x.criado_em;
    UPDATE ml.falhas_a_avisar x SET substituida_em = now(), sem_aviso_em = now() WHERE x.chave = a->>'chave' AND x.dito_em IS NULL AND x.sem_aviso_em IS NULL;
  END IF;
  -- O resto sai pelo 01, em até 20 segundos, e só conta como dito com o envio confirmado (DEC-559).
  INSERT INTO ml.falhas_a_avisar (evento, detalhe, missao_id, chave, volta, guardada)
  VALUES (p_evento, left(COALESCE(p_detalhe, ''), 8000), p_missao, COALESCE(a->>'chave', p_evento), v_volta, r->>'canal' <> 'whatsapp');
  RETURN '{"canal": "email", "nos_dois": false, "so_registro": true}';
END
$fn$;
COMMENT ON FUNCTION ml.rota_com_fila(text, text, bigint) IS 'Workflow 30: a ml.rota_do_aviso, com os alarmes e as perguntas antigas na fila do aviso, em vez de mandados na hora sem confirmação (DEC-559, trava 167).';
REVOKE ALL ON FUNCTION ml.rota_com_fila(text, text, bigint) FROM PUBLIC;

-- No lugar da ml.falhas_da_rodada (297), com a missão no resultado.
DROP FUNCTION IF EXISTS ml.falhas_da_rodada(timestamptz);
CREATE OR REPLACE FUNCTION ml.avisos_da_rodada(p_agora timestamptz DEFAULT now())
RETURNS TABLE (evento text, detalhe text, missao_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE v_lote uuid; v_evento text; v uuid; v_id bigint; v_folga boolean;
  c_falhas CONSTANT text[] := ARRAY['falha', 'falha_continua', 'falha_voltou'];
BEGIN
  -- Uma rodada do 01 por vez: a outra sai sem nada, e olha de novo em 20 segundos.
  IF NOT pg_try_advisory_xact_lock(hashtext('ml.avisos_da_rodada')) THEN RETURN; END IF;
  -- O lote sem resposta há 10 minutos: a execução caiu no meio, e não se sabe onde. Volta só por e-mail.
  FOR v IN SELECT DISTINCT x.lote FROM ml.falhas_a_avisar x
           WHERE x.dito_em IS NULL AND x.sem_aviso_em IS NULL AND x.pego_em <= p_agora - interval '10 minutes' LOOP
    PERFORM ml.falhas_soltar_lote(v, true, p_agora);
    UPDATE ml.falhas_a_avisar x SET tentar_de = p_agora WHERE x.lote = v AND x.sem_aviso_em IS NULL;
  END LOOP;
  -- As perguntas antigas levam o nome de quem escreveu: dito o aviso, ou no fim das tentativas, fica só a quantidade.
  UPDATE ml.falhas_a_avisar x SET detalhe = split_part(x.detalhe, '.', 1)
  WHERE x.evento = 'conferir_resposta' AND COALESCE(x.dito_em, x.sem_aviso_em) IS NOT NULL AND x.detalhe LIKE '%.%';
  -- Os alarmes, cada um no seu aviso, sem esperar sequência (DEC-559). O urgente (o número e a IA parada) passa na frente de tudo. Os comuns,
  -- um por minuto, para a volta dos canais não virar uma rajada. Só um
  -- aviso por problema espera na fila (a ml.rota_com_fila encerra o de antes); se o de antes está sendo mandado agora, espera ele acabar,
  -- 2 minutos no máximo, para não chegar trocado.
  v_folga := NOT EXISTS (SELECT 1 FROM ml.falhas_a_avisar y WHERE y.evento <> ALL (c_falhas) AND NOT ml.alarme_urgente(y.evento)
                           AND GREATEST(y.pego_em, y.dito_em) > p_agora - interval '1 minute');
  SELECT x.id, x.lote, x.evento INTO v_id, v_lote, v_evento FROM ml.falhas_a_avisar x
  WHERE x.evento <> ALL (c_falhas) AND x.dito_em IS NULL AND x.sem_aviso_em IS NULL AND x.pego_em IS NULL AND (x.lote IS NULL OR x.tentar_de <= p_agora)
    AND (ml.alarme_urgente(x.evento) OR v_folga)
    AND NOT EXISTS (SELECT 1 FROM ml.falhas_a_avisar y WHERE y.chave = x.chave AND y.id < x.id AND y.pego_em > p_agora - interval '2 minutes')
  ORDER BY ml.alarme_urgente(x.evento) DESC, COALESCE(x.tentar_de, x.criado_em), x.id LIMIT 1;
  IF v_id IS NOT NULL THEN
    v_lote := COALESCE(v_lote, gen_random_uuid());
    UPDATE ml.falhas_a_avisar x SET lote = v_lote, pego_em = p_agora, tentativas = x.tentativas + 1, mandando_em = NULL WHERE x.id = v_id;
    RETURN QUERY SELECT x.evento, 'juntas ' || jsonb_build_array(v_lote || ':' || (x.tentativas - 1) / 4, jsonb_strip_nulls(jsonb_build_object('d', x.detalhe, 'v', x.volta)))::text, x.missao_id
    FROM ml.falhas_a_avisar x WHERE x.id = v_id;
    RETURN;
  END IF;
  -- As falhas: primeiro, a nova tentativa que chegou na hora.
  SELECT x.lote, x.evento INTO v_lote, v_evento FROM ml.falhas_a_avisar x
  WHERE x.evento = ANY (c_falhas) AND x.lote IS NOT NULL AND x.dito_em IS NULL AND x.sem_aviso_em IS NULL AND x.pego_em IS NULL AND x.tentar_de <= p_agora
  ORDER BY x.tentar_de, x.id LIMIT 1;
  IF v_lote IS NULL THEN
    -- Senão, um aviso novo: a sequência acabou (2 minutos sem outra) ou já dura 10. São 100 segundos, e não 120, porque o 01 olha de 20 em
    -- 20. Enquanto um lote do mesmo evento espera confirmação, as novas esperam juntas, para a volta dos canais não virar uma rajada; o que
    -- só falta por e-mail não segura ninguém.
    SELECT x.evento INTO v_evento FROM ml.falhas_a_avisar x
    WHERE x.evento = ANY (c_falhas) AND x.lote IS NULL AND x.dito_em IS NULL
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
           'd', CASE WHEN (SELECT count(*) FROM uma) = 1 THEN p.um END)) ORDER BY p.id))::text, NULL::bigint
  FROM por p;
END
$fn$;
COMMENT ON FUNCTION ml.avisos_da_rodada(timestamptz) IS 'Workflow 01, de 20 em 20 segundos (DEC-540, DEC-550, DEC-559, trava 167): um aviso por vez, primeiro o número e a IA parada, depois os outros alarmes (um por minuto) e as falhas em sequência; não marca como dito (ml.falhas_avisadas). O sem resposta há 10 minutos volta só por e-mail.';
REVOKE ALL ON FUNCTION ml.avisos_da_rodada(timestamptz) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.falhas_devolver(p_detalhe text, p_agora timestamptz DEFAULT now())
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_lote uuid := ml.lote_do_aviso(p_detalhe); v_saiu boolean; n integer;
BEGIN
  -- O encerrado pela notícia seguinte não volta (DEC-559); só solta a vez.
  UPDATE ml.falhas_a_avisar SET pego_em = NULL WHERE lote = v_lote AND substituida_em IS NOT NULL;
  SELECT count(*), bool_or(x.mandando_em IS NOT NULL) INTO n, v_saiu FROM ml.falhas_a_avisar x WHERE x.lote = v_lote AND x.pego_em IS NOT NULL AND x.dito_em IS NULL;
  IF n > 0 THEN PERFORM ml.falhas_soltar_lote(v_lote, v_saiu, p_agora); END IF;
  RETURN n;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.vigiar_e_por_na_fila()
RETURNS TABLE (evento text, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record;
BEGIN
  -- Tudo o que ela marca como avisado entra na fila na mesma gravação: se o 30 falhar, não se perde.
  FOR x IN SELECT v.evento AS ev, v.detalhe AS det FROM ml.vigiar_falhas_e_comandos() v LOOP
    IF (ml.rota_com_fila(x.ev, x.det)->>'so_registro')::boolean THEN PERFORM ml.desviar_tecnico(x.ev, x.det); CONTINUE; END IF;
    evento := x.ev; detalhe := x.det; RETURN NEXT;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.vigiar_e_por_na_fila() IS 'Workflow 01, de hora em hora: a ml.vigiar_falhas_e_comandos, com o que ela marca já na fila do aviso (DEC-550, DEC-559, trava 167); só o que não for alarme volta para o 30.';
REVOKE ALL ON FUNCTION ml.vigiar_e_por_na_fila() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.envios_na_fila(p_agora timestamptz DEFAULT now())
RETURNS TABLE (evento text, missao_id bigint, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE x record;
BEGIN
  -- O envio preso entra na conta na mesma gravação que o marca. Com um aviso desses esperando a confirmação, os novos se juntam no
  -- seguinte, em vez de virarem outro.
  FOR x IN SELECT 'envio_incerto'::text AS ev, p.missao_id AS mi, ''::text AS det FROM ml.envios_presos() p LOOP
    IF (ml.rota_com_fila(x.ev, x.det, x.mi)->>'so_registro')::boolean THEN PERFORM ml.desviar_tecnico(x.ev, x.det); CONTINUE; END IF;
    RETURN QUERY SELECT x.ev, x.mi, x.det;
  END LOOP;
  IF EXISTS (SELECT 1 FROM ml.falhas_a_avisar f WHERE f.evento IN ('envio_incerto', 'falha_no_envio') AND f.dito_em IS NULL AND f.sem_aviso_em IS NULL AND NOT f.so_email) THEN RETURN; END IF;
  FOR x IN SELECT a.evento AS ev, a.missao_id AS mi, a.detalhe AS det FROM ml.envios_para_avisar(p_agora) a LOOP
    IF (ml.rota_com_fila(x.ev, x.det, x.mi)->>'so_registro')::boolean THEN PERFORM ml.desviar_tecnico(x.ev, x.det); CONTINUE; END IF;
    RETURN QUERY SELECT x.ev, x.mi, x.det;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.envios_na_fila(timestamptz) IS 'Workflow 22, a cada rodada (DEC-536, DEC-559, trava 167): os envios presos e o aviso das mensagens que não saíram, já na fila do aviso; só o que não for alarme volta para o 30.';
REVOKE ALL ON FUNCTION ml.envios_na_fila(timestamptz) FROM PUBLIC;
