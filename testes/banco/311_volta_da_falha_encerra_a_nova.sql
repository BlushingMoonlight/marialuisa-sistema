-- Dados inventados. Teste: "uma falha se resolveu" nunca chega antes da "falha nova" que ainda tenta (DEC-564, travas 125 e 167); sql/311.
BEGIN;
CREATE FUNCTION pg_temp.pega(p_em interval, OUT ev text, OUT det text) LANGUAGE sql AS $f$ SELECT evento, detalhe FROM ml.avisos_da_rodada(now() + p_em) $f$;
CREATE FUNCTION pg_temp.limpa() RETURNS void LANGUAGE sql AS $f$ DELETE FROM ml.falhas; DELETE FROM ml.falhas_a_avisar; DELETE FROM ml.alarmes; DELETE FROM ml.registro_tecnico; DELETE FROM ml.comandos $f$;
CREATE FUNCTION pg_temp.volta(p_w text) RETURNS void LANGUAGE sql AS $f$
  -- 25 horas: a que já voltou no último dia só fecha depois de 24 sem se repetir (DEC-538).
  UPDATE ml.falhas SET ultima_em = now() - interval '25 hours', sucessos_seguidos = 3 WHERE workflow_nome LIKE p_w || '%' AND resolvida_em IS NULL; SELECT count(*) FROM ml.vigiar_e_por_na_fila() $f$;
DO $t$
DECLARE p record; q record; v jsonb; m int; e text := 'NodeOperationError';
BEGIN
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio'; UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;

  -- 1. A falha nova sem confirmação (ninguém pegou, espera 30 minutos, só por e-mail, acabou as tentativas): sai um aviso só, da volta, com as
  -- horas e o lead que pode não ter chegado.
  FOR m IN 1..4 LOOP
    PERFORM pg_temp.limpa(); PERFORM ml.registrar_falha('90 - API - Receber eventos', 'Gravar o evento', e);
    IF m > 1 THEN p := pg_temp.pega('2 minutes'); IF m = 3 THEN PERFORM ml.rota_com_fila(p.ev, p.det); END IF;
      UPDATE ml.falhas_a_avisar SET tentativas = CASE m WHEN 4 THEN 48 ELSE 20 END; PERFORM ml.falhas_devolver(p.det, now() + interval '2 minutes'); END IF;
    UPDATE ml.alarmes SET aberto_em = now() - interval '2 hours'; UPDATE ml.falhas_a_avisar SET criado_em = now() - interval '2 hours';
    PERFORM pg_temp.volta('90'); q := pg_temp.pega('4 minutes'); ASSERT q.ev = 'falha_voltou', m || ', a volta: ' || COALESCE(q.ev, 'nada'); v := substring(q.det FROM 8)::jsonb->1->'v';
    ASSERT v = jsonb_build_object('fora', ml.periodo_fora(now() - interval '2 hours', now()), 'ficou', '["lead"]'::jsonb), m || ', a volta não se explicou: ' || q.det;
    PERFORM ml.falhas_avisadas(q.det); ASSERT (pg_temp.pega('3 days')).ev IS NULL, m || ', a falha nova chegou depois da volta';
  END LOOP;

  -- 2. A confirmada: a volta de sempre.
  PERFORM pg_temp.limpa(); PERFORM ml.registrar_falha('90 - API - Receber eventos', 'Gravar o evento', e); p := pg_temp.pega('2 minutes'); PERFORM ml.falhas_avisadas(p.det); PERFORM pg_temp.volta('90');
  q := pg_temp.pega('4 minutes'); ASSERT q.ev = 'falha_voltou' AND q.det NOT LIKE '%"fora"%', 'a volta da que ele já sabia: ' || COALESCE(q.det, 'nada');
  -- A falha nova encerra a volta que não saiu.
  PERFORM ml.falhas_devolver(q.det, now() + interval '4 minutes'); PERFORM ml.registrar_falha('90 - API - Receber eventos', 'Gravar o evento', e);
  q := pg_temp.pega('6 minutes'); ASSERT q.ev = 'falha', 'a falha nova: ' || COALESCE(q.ev, 'nada'); PERFORM ml.falhas_avisadas(q.det); ASSERT (pg_temp.pega('3 days')).ev IS NULL, 'a volta velha chegou com a falha aberta';

  -- Na cadeia (falha 1, volta 1, falha 2), o começo antigo passa adiante, com a falha 2 confirmada ou não, e com a volta 1 na fila ou esgotada.
  FOR m IN 0..3 LOOP
    PERFORM pg_temp.limpa(); PERFORM ml.registrar_falha('90 - API - Receber eventos', 'Gravar o evento', e);
    UPDATE ml.falhas SET primeira_em = now() - interval '5 hours'; UPDATE ml.alarmes SET aberto_em = now() - interval '5 hours'; UPDATE ml.falhas_a_avisar SET criado_em = now() - interval '5 hours';
    PERFORM pg_temp.volta('90'); UPDATE ml.falhas SET resolvida_em = now() - interval '3 hours'; UPDATE ml.alarmes SET voltou_em = now() - interval '3 hours'; UPDATE ml.falhas_a_avisar SET criado_em = now() - interval '3 hours', sem_aviso_em = CASE WHEN m > 1 THEN now() ELSE sem_aviso_em END WHERE evento = 'falha_voltou';
    PERFORM ml.registrar_falha('90 - API - Receber eventos', 'Gravar o evento', e); IF m % 2 = 1 THEN q := pg_temp.pega('2 minutes'); ASSERT q.ev = 'falha' AND q.det NOT LIKE '%"v"%', 'a falha 2: ' || COALESCE(q.det, 'nada'); PERFORM ml.falhas_avisadas(q.det); END IF;
    PERFORM pg_temp.volta('90'); q := pg_temp.pega('4 minutes');
    ASSERT q.ev = 'falha_voltou' AND substring(q.det FROM 8)::jsonb->1->'v' = jsonb_build_object('fora', ml.periodo_fora(now() - interval '5 hours', now()), 'ficou', '["lead"]'::jsonb), m || ', o começo antigo se perdeu: ' || COALESCE(q.det, 'nada');
    PERFORM ml.falhas_avisadas(q.det); ASSERT (pg_temp.pega('3 days')).ev IS NULL, m || ', sobrou aviso da cadeia';
    -- Contada, ela não volta na falha seguinte.
    UPDATE ml.falhas SET resolvida_em = now() - interval '2 hours'; UPDATE ml.alarmes SET voltou_em = now() - interval '2 hours', aberto_em = now() - interval '5 hours'; UPDATE ml.falhas_a_avisar SET criado_em = now() - interval '2 hours';
    PERFORM ml.registrar_falha('90 - API - Receber eventos', 'Gravar o evento', e); q := pg_temp.pega('2 minutes'); PERFORM ml.falhas_avisadas(q.det); PERFORM pg_temp.volta('90'); q := pg_temp.pega('4 minutes'); ASSERT q.ev = 'falha_voltou' AND q.det NOT LIKE '%"fora"%', m || ', o começo já contado voltou';
  END LOOP;

  -- 3. No grupo, só a que se resolveu sai: a outra segue, com outra chave de e-mail e as mesmas tentativas.
  PERFORM pg_temp.limpa(); PERFORM ml.registrar_falha('90 - API - Receber eventos', 'Gravar o evento', e); PERFORM ml.registrar_falha('21 - Conversas - Responder', 'Decidir', e);
  p := pg_temp.pega('2 minutes'); ASSERT p.det LIKE '%90 - %' AND p.det LIKE '%21 - %'; PERFORM ml.falhas_devolver(p.det, now() + interval '2 minutes'); PERFORM pg_temp.volta('90');
  q := pg_temp.pega('3 minutes'); ASSERT q.ev = 'falha' AND q.det LIKE '%21 - %' AND q.det NOT LIKE '%90 - %' AND ml.lote_do_aviso(q.det) <> ml.lote_do_aviso(p.det), 'o grupo: ' || COALESCE(q.det, 'nada');
  ASSERT (SELECT x.tentativas = 2 FROM ml.falhas_a_avisar x WHERE x.lote = ml.lote_do_aviso(q.det)), 'as tentativas recomeçaram'; PERFORM ml.falhas_avisadas(q.det);
  q := pg_temp.pega('4 minutes'); ASSERT q.ev = 'falha_voltou' AND q.det LIKE '%90 - %' AND q.det LIKE '%"fora"%', 'a volta do grupo'; PERFORM ml.falhas_avisadas(q.det); ASSERT (pg_temp.pega('3 days')).ev IS NULL, 'sobrou aviso';

  -- 4. O grupo sendo mandado agora: a volta espera ele acabar, 2 minutos no máximo; a parte que ainda vale sai; e o todo encerrado, não.
  PERFORM pg_temp.limpa(); PERFORM ml.registrar_falha('90 - API - Receber eventos', 'Gravar o evento', e); PERFORM ml.registrar_falha('21 - Conversas - Responder', 'Decidir', e);
  p := pg_temp.pega('4 minutes'); PERFORM pg_temp.volta('90'); ASSERT (pg_temp.pega('5 minutes 50 seconds')).ev IS NULL, 'a volta cruzou com a falha';
  ASSERT (ml.rota_com_fila(p.ev, p.det)->>'nos_dois')::boolean, 'a outra falha do grupo se calou'; PERFORM ml.falhas_avisadas(p.det); ASSERT (pg_temp.pega('5 minutes 50 seconds')).ev = 'falha_voltou', 'a volta ficou presa';
  PERFORM pg_temp.limpa(); PERFORM ml.registrar_falha('90 - API - Receber eventos', 'Gravar o evento', e); p := pg_temp.pega('4 minutes'); PERFORM pg_temp.volta('90');
  ASSERT (ml.rota_com_fila(p.ev, p.det)->>'so_registro')::boolean AND (pg_temp.pega('4 minutes')).ev = 'falha_voltou', 'a falha encerrada saiu';

  -- 5. A técnica que continua sem confirmação, e se resolve: também um aviso só. A volta de uma não mexe na outra do mesmo workflow.
  PERFORM pg_temp.limpa(); PERFORM ml.registrar_falha('85 - Empresa - Melhorias', 'Abrir', e); PERFORM ml.registrar_falha('85 - Empresa - Melhorias', 'Abrir', e); PERFORM ml.registrar_falha('98 - API - Chat do site da AVX', 'Parar com alerta (contato)', e);
  UPDATE ml.falhas SET primeira_em = now() - interval '7 hours' WHERE workflow_nome LIKE '85%'; PERFORM ml.vigiar_e_por_na_fila(); ASSERT EXISTS (SELECT 1 FROM ml.falhas_a_avisar WHERE evento = 'falha_continua'), 'a que continua';
  PERFORM pg_temp.volta('85'); ASSERT (SELECT (x.volta->>'de')::timestamptz = now() - interval '7 hours' FROM ml.falhas_a_avisar x WHERE x.evento = 'falha_voltou'), 'o período conta de quando o aviso entrou na fila';
  ASSERT (SELECT array_agg(x.evento ORDER BY x.evento) = '{falha,falha_voltou}' FROM ml.falhas_a_avisar x WHERE x.sem_aviso_em IS NULL), 'a que continua sobrou, ou a do 98 saiu';
END
$t$;
ROLLBACK;
