-- Dados inventados. Teste: os outros alarmes, as mensagens que não saíram e as perguntas antigas só contam como avisados com o envio
-- confirmado, sem rajada, com o urgente na frente e a última notícia sempre certa (DEC-559, trava 167); sql/306.
BEGIN;
CREATE FUNCTION pg_temp.pega(p_em interval, OUT ev text, OUT det text, OUT mi bigint) LANGUAGE sql AS $f$ SELECT evento, detalhe, missao_id FROM ml.avisos_da_rodada(now() + p_em) $f$;
CREATE FUNCTION pg_temp.limpa() RETURNS void LANGUAGE sql AS $f$ DELETE FROM ml.falhas; DELETE FROM ml.falhas_a_avisar; DELETE FROM ml.alarmes; DELETE FROM ml.registro_tecnico; DELETE FROM ml.alarmes_guardados; DELETE FROM ml.envios_a_avisar; DELETE FROM ml.comandos; UPDATE ml.estado_geral SET numero_no_ar = true WHERE id $f$;
-- O mesmo SELECT do "Ver o canal" do 30: verdadeiro se o aviso sai agora.
CREATE FUNCTION pg_temp.sai(p_ev text, p_det text, p_mi bigint DEFAULT NULL) RETURNS boolean LANGUAGE sql AS $f$
  SELECT ml.aviso_vai_agora(p_ev, p_mi) AND NOT ml.guardar_para_o_resumo(p_ev, p_mi, p_det) AND NOT (r->>'so_registro')::boolean
    AND (NOT ml.desviar_tecnico(p_ev, p_det) OR r->>'canal' = 'email' OR (r->>'nos_dois')::boolean) FROM (SELECT ml.rota_com_fila(p_ev, p_det, p_mi) AS r OFFSET 0) x $f$;
DO $t$
DECLARE
  p record; q record; ev text; t interval; n int; m int; u timestamptz; r jsonb;
  c_dois CONSTANT jsonb := '{"canal": "whatsapp", "nos_dois": true, "so_registro": false}';
  c_reg CONSTANT jsonb := '{"canal": "email", "nos_dois": false, "so_registro": true}';
BEGIN
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';

  -- 1. Cada alarme: o 30 não manda na hora, o 01 pega na rodada seguinte, sai pelos dois, e só o confirmado acaba. Repetido, não entra.
  FOREACH ev IN ARRAY ARRAY['numero_caiu','ia_parada','ia_reserva','teto_do_dia','teto_do_mes','agenda_sem_ler','fora_do_ar','banco_voltou','numero_trocado','troca_falhou','chat_site_teto',
      'audio_sem_arquivo','mensagem_sem_numero','parecer_nao_saiu','comandos_demais','protecao_sem_aviso'] LOOP
    PERFORM pg_temp.limpa();
    ASSERT NOT pg_temp.sai(ev, 'x'), ev || ' saiu sem passar pela fila';
    p := pg_temp.pega('20 seconds'); ASSERT p.ev = ev AND p.det LIKE '%"d": "x"%', ev || ' não saiu na rodada seguinte: ' || COALESCE(p.det, 'nada');
    ASSERT pg_temp.sai(p.ev, p.det), ev || ' não saiu ao vir da fila'; ASSERT ml.rota_com_fila(p.ev, left(p.det, 300)) = c_dois, ev || ' perdeu um canal';
    -- O 30 falhou: volta. O WhatsApp pode ter saído: só por e-mail.
    PERFORM ml.falhas_devolver(p.det, now() + interval '20 seconds'); q := pg_temp.pega('80 seconds');
    ASSERT q.det = p.det AND ml.rota_com_fila(q.ev, q.det) = '{"canal": "email", "nos_dois": false, "so_registro": false}'::jsonb, ev || ' não tentou de novo por e-mail';
    ASSERT ml.falhas_avisadas(q.det) = 1; ASSERT (pg_temp.pega('3 days')).ev IS NULL, ev || ' repetiu depois de confirmado';
  END LOOP;
  -- A execução que caiu no meio: volta em 10 minutos.
  PERFORM pg_temp.limpa(); PERFORM pg_temp.sai('teto_do_dia', ''); p := pg_temp.pega('20 seconds'); ASSERT (pg_temp.pega('10 minutes')).ev IS NULL, 'voltou cedo';
  ASSERT (pg_temp.pega('11 minutes')).det = p.det, 'a queda no meio perdeu o alarme';
  -- O alarme aberto não entra de novo.
  ASSERT NOT pg_temp.sai('teto_do_dia', ''); ASSERT (SELECT count(*) = 1 FROM ml.falhas_a_avisar), 'o alarme aberto entrou de novo';

  -- 2. O urgente passa na frente: das falhas, dos comuns que esperam e do que está sendo mandado agora.
  PERFORM pg_temp.limpa(); PERFORM ml.registrar_falha('90 - API - Receber eventos', 'Gravar o evento', 'E'); PERFORM pg_temp.sai('teto_do_dia', ''); PERFORM pg_temp.sai('agenda_sem_ler', 'http 404');
  ASSERT (pg_temp.pega('2 minutes')).ev = 'teto_do_dia', 'o primeiro comum'; PERFORM pg_temp.sai('ia_parada', ''); UPDATE ml.estado_geral SET numero_no_ar = false WHERE id; PERFORM pg_temp.sai('numero_caiu', '');
  ASSERT (pg_temp.pega('2 minutes')).ev = 'ia_parada' AND true, 'a IA parada esperou'; q := pg_temp.pega('2 minutes'); ASSERT q.ev = 'numero_caiu', 'o número esperou: ' || COALESCE(q.ev, 'nada');
  ASSERT ml.rota_com_fila(q.ev, q.det)->>'canal' = 'email' AND NOT EXISTS (SELECT 1 FROM ml.alarmes_guardados WHERE evento = 'numero_caiu'), 'o número caiu pelo e-mail';
  -- O comum seguinte espera 1 minuto; a falha não espera por ele.
  ASSERT (pg_temp.pega('2 minutes 20 seconds')).ev = 'falha', 'a falha ficou atrás dos comuns'; ASSERT (pg_temp.pega('2 minutes 40 seconds')).ev IS NULL, 'dois comuns no mesmo minuto';
  ASSERT (pg_temp.pega('3 minutes 1 second')).ev = 'agenda_sem_ler', 'o comum seguinte não saiu';

  -- 3. A última notícia é sempre a certa. A volta encerra a queda não confirmada e sai logo, um aviso só, com as horas: a queda que virou só
  -- e-mail (os dois casos do revisor, o número e a IA), a que espera 30 minutos, a que ninguém pegou e a que acabou as tentativas.
  FOREACH ev IN ARRAY ARRAY['numero', 'ia'] LOOP FOR m IN 1..4 LOOP
    PERFORM pg_temp.limpa(); PERFORM pg_temp.sai(CASE ev WHEN 'numero' THEN 'numero_caiu' ELSE 'ia_parada' END, '');
    IF m > 1 THEN p := pg_temp.pega('20 seconds'); PERFORM ml.rota_com_fila(p.ev, p.det); IF m = 3 THEN UPDATE ml.falhas_a_avisar SET tentativas = 20; ELSIF m = 4 THEN UPDATE ml.falhas_a_avisar SET tentativas = 48; END IF;
      PERFORM ml.falhas_devolver(p.det, now() - interval '10 minutes'); END IF;
    ASSERT m <> 2 OR (SELECT x.so_email FROM ml.falhas_a_avisar x), 'o caso do revisor não é o só e-mail';
    ASSERT m <> 4 OR (SELECT x.sem_aviso_em IS NOT NULL FROM ml.falhas_a_avisar x), 'o teto';
    UPDATE ml.alarmes SET aberto_em = now() - interval '29 minutes'; UPDATE ml.falhas_a_avisar SET criado_em = now() - interval '29 minutes';
    PERFORM pg_temp.sai(CASE ev WHEN 'numero' THEN 'numero_voltou' ELSE 'ia_destravou' END, ''); q := pg_temp.pega('20 seconds');
    ASSERT q.ev IN ('numero_voltou', 'ia_destravou') AND substring(q.det FROM 8)::jsonb->1->'v'->>'fora' = ml.periodo_fora(now() - interval '29 minutes', now()), ev || ' ' || m || ', a volta esperou ou não se explicou: ' || COALESCE(q.det, 'nada');
    ASSERT ml.rota_com_fila(q.ev, q.det) = c_dois; PERFORM ml.falhas_avisadas(q.det); ASSERT (pg_temp.pega('3 days')).ev IS NULL, ev || ' ' || m || ', a queda chegou depois da volta';
  END LOOP; END LOOP;
  -- A queda confirmada: a volta sai na hora, como sempre, sem as horas dela.
  PERFORM pg_temp.limpa(); PERFORM pg_temp.sai('ia_parada', ''); p := pg_temp.pega('20 seconds'); PERFORM ml.falhas_avisadas(p.det); PERFORM pg_temp.sai('ia_destravou', '');
  q := pg_temp.pega('40 seconds'); ASSERT q.ev = 'ia_destravou' AND q.det NOT LIKE '%"fora"%', 'a volta da que ele já sabia: ' || COALESCE(q.det, 'nada');
  -- A queda nova encerra a volta que não saiu: a última notícia é a queda. E a volta seguinte conta a última queda.
  PERFORM ml.falhas_devolver(q.det, now() + interval '40 seconds'); PERFORM pg_temp.sai('ia_parada', ''); q := pg_temp.pega('60 seconds'); ASSERT q.ev = 'ia_parada', 'a queda nova: ' || COALESCE(q.ev, 'nada');
  PERFORM ml.falhas_avisadas(q.det); ASSERT (pg_temp.pega('3 days')).ev IS NULL, 'a volta velha chegou com a IA parada';
  -- A queda sendo mandada agora: a volta espera ela acabar, no máximo 2 minutos, e a execução da queda que ainda não mandou não manda mais.
  PERFORM pg_temp.limpa(); PERFORM pg_temp.sai('ia_parada', ''); p := pg_temp.pega('20 seconds'); PERFORM pg_temp.sai('ia_destravou', '');
  ASSERT (pg_temp.pega('2 minutes')).ev IS NULL, 'a volta cruzou com a queda'; ASSERT (pg_temp.pega('2 minutes 20 seconds')).ev = 'ia_destravou', 'a volta ficou presa na queda que caiu no meio';
  PERFORM pg_temp.limpa(); PERFORM pg_temp.sai('ia_parada', ''); p := pg_temp.pega('20 seconds'); PERFORM pg_temp.sai('ia_destravou', '');
  ASSERT NOT pg_temp.sai(p.ev, p.det), 'a queda encerrada saiu'; ASSERT (pg_temp.pega('20 seconds')).ev = 'ia_destravou', 'a volta esperou à toa';
  PERFORM pg_temp.limpa(); PERFORM pg_temp.sai('ia_parada', ''); p := pg_temp.pega('20 seconds'); PERFORM ml.rota_com_fila(p.ev, p.det); PERFORM pg_temp.sai('ia_destravou', ''); PERFORM ml.falhas_devolver(p.det, now() + interval '1 minute');
  ASSERT (pg_temp.pega('1 minute')).ev = 'ia_destravou', 'a queda que falhou segurou a volta'; ASSERT NOT EXISTS (SELECT 1 FROM ml.registro_tecnico WHERE evento = 'falha_sem_aviso'), 'a encerrada contou como perdida';
  -- O que só foi por e-mail com o número fora vai na volta; se uma queda nova a encerra, fica para a seguinte.
  PERFORM pg_temp.limpa(); UPDATE ml.estado_geral SET numero_no_ar = false WHERE id; PERFORM pg_temp.sai('numero_caiu', ''); PERFORM pg_temp.sai('ia_reserva', ''); UPDATE ml.estado_geral SET numero_no_ar = true WHERE id; PERFORM pg_temp.sai('numero_voltou', '');
  UPDATE ml.estado_geral SET numero_no_ar = false WHERE id; PERFORM pg_temp.sai('numero_caiu', ''); UPDATE ml.estado_geral SET numero_no_ar = true WHERE id; PERFORM pg_temp.sai('numero_voltou', '');
  q := pg_temp.pega('20 seconds'); r := substring(q.det FROM 8)::jsonb->1->'v'; ASSERT q.ev = 'numero_voltou' AND r->'guardados' = '[{"evento": "ia_reserva", "n": 1}]'::jsonb AND r ? 'fora', 'a volta: ' || q.det;
  ASSERT ml.periodo_fora('2026-12-21 23:10-03', '2026-12-22 07:05-03') = 'das 23h10 de 21/12 às 07h05 de 22/12' AND ml.periodo_fora('2026-12-22 14:02-03', '2026-12-22 14:31-03') = 'das 14h02 às 14h31 de 22/12', 'as horas';

  -- 4. Horas sem canal nenhum: nada se perde, e na volta os comuns saem um por minuto.
  PERFORM pg_temp.limpa();
  FOREACH ev IN ARRAY ARRAY['teto_do_dia','agenda_sem_ler','ia_reserva','chat_site_teto','troca_falhou'] LOOP PERFORM pg_temp.sai(ev, ''); END LOOP;
  t := '20 seconds'; WHILE t < interval '4 hours' LOOP SELECT * INTO q FROM pg_temp.pega(t); IF q.ev IS NOT NULL THEN PERFORM ml.falhas_devolver(q.det, now() + t); END IF; t := t + interval '20 seconds'; END LOOP;
  ASSERT (SELECT max(x.tentativas) < 20 FROM ml.falhas_a_avisar x), 'tentou em rajada';
  n := 0; u := NULL; m := 0; WHILE t < interval '6 hours' LOOP SELECT * INTO q FROM pg_temp.pega(t); IF q.ev IS NOT NULL THEN
      ASSERT u IS NULL OR now() + t - u >= interval '1 minute', 'rajada na volta'; u := now() + t; n := n + 1; PERFORM ml.falhas_avisadas(q.det); UPDATE ml.falhas_a_avisar SET dito_em = now() + t WHERE lote = ml.lote_do_aviso(q.det); END IF; t := t + interval '20 seconds'; END LOOP;
  ASSERT n = 5, 'na volta saíram ' || n;

  -- 5. As mensagens que não saíram: juntas, com a missão, e as novas esperam o aviso que ainda não foi confirmado.
  PERFORM pg_temp.limpa(); PERFORM pg_temp.sai('envio_incerto', '', NULL); PERFORM pg_temp.sai('falha_no_envio', '', NULL);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.envios_na_fila(now() + interval '1 minute')) AND (pg_temp.pega('1 minute')).ev IS NULL, 'não esperou a sequência';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.envios_na_fila(now() + interval '2 minutes')), 'passou pelo 30'; p := pg_temp.pega('2 minutes');
  ASSERT p.ev = 'envio_incerto' AND p.det LIKE '%"d": "juntos 1 1"%' AND pg_temp.sai(p.ev, p.det), 'o aviso dos envios: ' || COALESCE(p.det, 'nada');
  PERFORM pg_temp.sai('envio_incerto', ''); PERFORM pg_temp.sai('envio_incerto', ''); PERFORM ml.envios_na_fila(now() + interval '20 minutes');
  ASSERT (SELECT count(*) = 1 FROM ml.falhas_a_avisar), 'os novos viraram outro aviso'; PERFORM ml.falhas_avisadas(p.det); PERFORM ml.envios_na_fila(now() + interval '20 minutes');
  ASSERT (SELECT count(*) = 2 AND bool_or(x.detalhe = 'juntos 2 0') FROM ml.falhas_a_avisar x), 'os novos se perderam';

  -- 6. As perguntas antigas (DEC-557): inteiras, só pelo WhatsApp, com o e-mail de reserva; o nome sai da fila depois do aviso.
  PERFORM pg_temp.limpa(); ev := 'perguntas_ao_jean 40. Pergunta de mais de 24 horas, ' || (SELECT string_agg('Empresa Inventada ' || g || ' (3 dias)', ', ') FROM generate_series(1, 40) g);
  ASSERT NOT pg_temp.sai('conferir_resposta', ev), 'as perguntas saíram sem confirmação'; p := pg_temp.pega('20 seconds');
  ASSERT p.ev = 'conferir_resposta' AND substring(p.det FROM 8)::jsonb->1->>'d' = ev AND pg_temp.sai(p.ev, p.det), 'as perguntas foram cortadas';
  ASSERT ml.rota_com_fila(p.ev, p.det) = '{"canal": "whatsapp", "nos_dois": false, "so_registro": false}'::jsonb, 'as perguntas em dois canais';
  PERFORM ml.falhas_avisadas(p.det); PERFORM pg_temp.pega('1 minute'); ASSERT (SELECT x.detalhe = 'perguntas_ao_jean 40' FROM ml.falhas_a_avisar x), 'o nome ficou na fila';
  -- O outro uso do mesmo evento, e o que não é alarme, seguem direto.
  ASSERT pg_temp.sai('conferir_resposta', 'A resposta espera (o lote 4)') AND pg_temp.sai('lead_novo', '{}') AND pg_temp.sai('troca_modelo', 'troca 1 maria passou 9 de 9') AND (SELECT count(*) = 1 FROM ml.falhas_a_avisar), 'o que não é alarme entrou na fila';

  -- 7. O dia do Merge: o alarme já aberto e já avisado não entra na fila; a volta dele, sim.
  PERFORM pg_temp.limpa(); INSERT INTO ml.alarmes (chave, evento, aberto_em) VALUES ('teto_do_dia', 'teto_do_dia', now() - interval '5 hours'), ('ia_parada', 'ia_parada', now() - interval '5 hours');
  ASSERT NOT pg_temp.sai('teto_do_dia', '') AND NOT pg_temp.sai('ia_parada', ''); ASSERT (pg_temp.pega('1 day')).ev IS NULL, 'o alarme antigo avisou de novo';
  PERFORM pg_temp.sai('ia_destravou', ''); ASSERT (pg_temp.pega('20 seconds')).ev = 'ia_destravou', 'a volta do antigo';
END
$t$;
ROLLBACK;
