-- 311_volta_da_falha_encerra_a_nova.sql — A falha que se resolveu nunca chega antes da falha nova que ainda tenta (DEC-564; travas 125 e 167).
-- Quem usa: o 30 e a ml.registrar_falha (ml.rota_do_aviso) e o 01 (ml.avisos_da_rodada).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: só a chave das falhas que esperam na fila na hora do Merge.
-- O que é: a regra do sql/306 (a notícia nova de um problema encerra a de antes não confirmada), agora também nas falhas, que se juntam em
--   grupo: a encerrada sai do grupo, e as outras seguem. A volta diz desde quando foi e o que a falha pode ter deixado para trás.
-- Funções recriadas a partir da última versão: rota_do_aviso e avisos_da_rodada (306).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

COMMENT ON COLUMN ml.falhas_a_avisar.chave IS 'O problema (a chave da ml.alarmes, ou o evento): a notícia nova encerra a de antes que não foi confirmada.';
COMMENT ON COLUMN ml.falhas_a_avisar.volta IS 'Na volta: o número, quando caiu e o que só foi por e-mail; e, no que o Jean ainda não soube, de quando a quando durou (fora; nas falhas, de e ate).';
UPDATE ml.falhas_a_avisar SET chave = left(ml.chave_da_falha(detalhe), 160)
WHERE chave IS NULL AND dito_em IS NULL AND sem_aviso_em IS NULL AND evento IN ('falha', 'falha_continua', 'falha_voltou');

CREATE OR REPLACE FUNCTION ml.rota_do_aviso(p_evento text, p_detalhe text, p_missao bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE a jsonb := ml.alarme_do_aviso(p_evento, p_detalhe); v_canal text := ml.canal_do_aviso(); v_det text; n integer; v_juntos integer := 1;
  v_lote uuid; v_so_email boolean; v_guardada boolean; v_dois boolean := true; v_volta jsonb;
  v_aberto timestamptz := (SELECT x.aberto_em FROM ml.alarmes x WHERE x.chave = a->>'chave' AND x.voltou_em IS NULL);
  c_registro CONSTANT jsonb := '{"canal": "email", "nos_dois": false, "so_registro": true}';
BEGIN
  -- O aviso já junto (ml.avisos_da_rodada) e o da falha com o banco fora, que o 01 manda direto: saem agora, sem esperar outra.
  -- Desde a DEC-559, também o de qualquer evento que já veio da fila, com o lote.
  IF ml.lote_do_aviso(p_detalhe) IS NOT NULL OR (p_evento IN ('falha', 'falha_continua', 'falha_voltou') AND p_detalhe LIKE 'juntas [%') OR (p_evento = 'falha' AND p_detalhe LIKE '% e o banco não respondeu)%') THEN
    v_lote := ml.lote_do_aviso(p_detalhe);
    SELECT bool_or(x.so_email), bool_or(x.guardada) INTO v_so_email, v_guardada FROM ml.falhas_a_avisar x WHERE x.lote = v_lote;
    -- A notícia seguinte do mesmo problema já a encerrou: não sai (DEC-559).
    -- O que junta várias falhas só deixa de sair se todas foram encerradas (DEC-564).
    IF EXISTS (SELECT 1 FROM ml.falhas_a_avisar x WHERE x.lote = v_lote HAVING bool_and(x.substituida_em IS NOT NULL)) THEN
      UPDATE ml.falhas_a_avisar SET pego_em = NULL WHERE lote = v_lote;
      RETURN c_registro;
    END IF;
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
    -- A última notícia é sempre a certa (DEC-564): a volta encerra a falha que ainda não foi confirmada, e leva desde quando e o que ela pode
    -- ter deixado para trás; a falha nova encerra a volta que não saiu.
    IF p_evento = 'falha_voltou' THEN
      -- Desde a primeira vez da falha, e não de quando o aviso entrou na fila, ou desde o começo que ela herdou de uma volta encerrada.
      SELECT jsonb_build_object('de', LEAST(min(x.criado_em), min((x.volta->>'de')::timestamptz), (SELECT f.primeira_em FROM ml.falhas f
          WHERE f.resolvida_em > now() - interval '1 hour'
            AND left(ml.chave_da_falha(f.workflow_nome || ' (' || f.tipo || ')' || CASE WHEN f.no <> '' THEN ' no nó ' || f.no ELSE '' END), 160) = a->>'chave'
          ORDER BY f.resolvida_em DESC, f.id DESC LIMIT 1)), 'ate', now()) INTO v_volta FROM ml.falhas_a_avisar x
      WHERE x.chave = a->>'chave' AND x.evento IN ('falha', 'falha_continua') AND x.criado_em >= v_aberto AND (x.dito_em IS NULL OR x.volta ? 'de') HAVING count(*) > 0;
    ELSE
      -- A volta que não chegou contava uma falha que ele não soube: o começo dela passa adiante, para a volta seguinte contar.
      SELECT jsonb_build_object('de', min((x.volta->>'de')::timestamptz)) INTO v_volta FROM ml.falhas_a_avisar x
      WHERE x.chave = a->>'chave' AND x.evento = 'falha_voltou' AND x.dito_em IS NULL AND x.substituida_em IS NULL AND x.volta ? 'de' HAVING count(*) > 0;
    END IF;
    UPDATE ml.falhas_a_avisar x SET substituida_em = now(), sem_aviso_em = COALESCE(x.sem_aviso_em, now())
    WHERE x.chave = a->>'chave' AND x.dito_em IS NULL AND x.substituida_em IS NULL AND (x.evento = 'falha_voltou') <> (p_evento = 'falha_voltou');
    INSERT INTO ml.falhas_a_avisar (evento, detalhe, fechou, chave, volta)
    VALUES (p_evento, left(COALESCE(p_detalhe, ''), 300), ml.como_fechou(p_evento, p_detalhe), a->>'chave', v_volta);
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
    WHERE x.evento = ANY (c_falhas) AND x.lote IS NULL AND x.dito_em IS NULL AND x.sem_aviso_em IS NULL
      -- A notícia do mesmo problema que está sendo mandada agora acaba primeiro, 2 minutos no máximo (DEC-564).
      AND NOT EXISTS (SELECT 1 FROM ml.falhas_a_avisar z WHERE z.chave = x.chave AND z.id < x.id AND z.pego_em > p_agora - interval '2 minutes')
      AND NOT EXISTS (SELECT 1 FROM ml.falhas_a_avisar y WHERE y.evento = x.evento AND y.lote IS NOT NULL AND y.dito_em IS NULL AND y.sem_aviso_em IS NULL AND NOT y.so_email)
    GROUP BY x.evento
    HAVING max(x.criado_em) <= p_agora - interval '100 seconds' OR min(x.criado_em) <= p_agora - interval '10 minutes'
    ORDER BY x.evento LIMIT 1;
    IF v_evento IS NULL THEN RETURN; END IF;
    v_lote := gen_random_uuid();
    -- A que continua vai sozinha, com o texto dela; as novas e as que voltaram, juntas.
    UPDATE ml.falhas_a_avisar x SET lote = v_lote
    WHERE x.id IN (SELECT y.id FROM ml.falhas_a_avisar y WHERE y.evento = v_evento AND y.lote IS NULL AND y.dito_em IS NULL AND y.sem_aviso_em IS NULL
                     AND NOT EXISTS (SELECT 1 FROM ml.falhas_a_avisar z WHERE z.chave = y.chave AND z.id < y.id AND z.pego_em > p_agora - interval '2 minutes')
                   ORDER BY y.id LIMIT CASE WHEN v_evento = 'falha_continua' THEN 1 END);
  ELSIF EXISTS (SELECT 1 FROM ml.falhas_a_avisar x WHERE x.lote = v_lote AND x.substituida_em IS NOT NULL) THEN
    -- Uma das falhas do aviso já se resolveu e saiu dele: o texto muda, e a chave do e-mail também.
    v := gen_random_uuid();
    UPDATE ml.falhas_a_avisar x SET lote = v WHERE x.lote = v_lote AND x.substituida_em IS NULL;
    v_lote := v;
  END IF;
  UPDATE ml.falhas_a_avisar x SET pego_em = p_agora, tentativas = x.tentativas + 1, mandando_em = NULL WHERE x.lote = v_lote;
  -- O aviso leva tudo no detalhe, para o 30 não precisar do banco para escrever: o workflow, quantas falhas, o que pode ter ficado para
  -- trás e por qual regra fecharam. O lote vem primeiro, porque o 30 corta o que passa à rota. O número depois do lote muda a cada 4 tentativas: é a chave do e-mail no Resend.
  RETURN QUERY
  WITH uma AS (SELECT d.detalhe, min(d.id) AS id, max(d.fechou) AS fechou, max(d.tentativas) AS vez,
                      min((d.volta->>'de')::timestamptz) AS de, max((d.volta->>'ate')::timestamptz) AS ate FROM ml.falhas_a_avisar d WHERE d.lote = v_lote GROUP BY d.detalhe),
  por AS (SELECT w.nome, min(u.id) AS id, count(*) AS n, min(u.detalhe) AS um, max(u.vez) AS vez,
                 array_agg(DISTINCT ml.efeito_da_falha(u.detalhe)) FILTER (WHERE ml.efeito_da_falha(u.detalhe) IS NOT NULL) AS efeitos,
                 array_agg(DISTINCT COALESCE(u.fechou, '')) AS regras, min(u.de) AS de, max(u.ate) AS ate,
                 array_agg(DISTINCT ml.efeito_da_falha(u.detalhe)) FILTER (WHERE u.ate IS NOT NULL AND ml.efeito_da_falha(u.detalhe) IS NOT NULL) AS ficou
          FROM uma u CROSS JOIN LATERAL (SELECT COALESCE(substring(u.detalhe FROM '^([0-9]{2} - [^()]+?(?: \([^()]+\))?) \([^()]+\)(?: [0-9]+ vezes)?(?:,? no nó .*)?$'), left(u.detalhe, 60)) AS nome) w
          GROUP BY w.nome)
  SELECT v_evento, 'juntas ' || (jsonb_build_array(v_lote || ':' || (max(p.vez) - 1) / 4) || jsonb_agg(jsonb_strip_nulls(jsonb_build_object('w', p.nome, 'n', p.n, 'e', p.efeitos, 'f', p.regras,
           'v', CASE WHEN p.ate IS NOT NULL THEN jsonb_build_object('fora', ml.periodo_fora(p.de, p.ate), 'ficou', p.ficou) END,
           'd', CASE WHEN (SELECT count(*) FROM uma) = 1 THEN p.um END)) ORDER BY p.id))::text, NULL::bigint
  FROM por p;
END
$fn$;
