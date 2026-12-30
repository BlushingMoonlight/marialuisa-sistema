-- Dados inventados. Teste: o alarme por um canal só, uma vez, e outra quando volta; o técnico sem ninguém para trás, só no
-- registro; com o número fora, o e-mail, sem repetir na volta (DEC-536, DEC-626, trava 167); sql/285 e sql/361.
BEGIN;
DO $t$
DECLARE
  r jsonb; ev text; det text; det2 text; n int;
  c_zap CONSTANT jsonb := '{"canal": "whatsapp", "nos_dois": false, "so_registro": false}';
  c_mail CONSTANT jsonb := '{"canal": "email", "nos_dois": false, "so_registro": false}';
  c_reg CONSTANT jsonb := '{"canal": "email", "nos_dois": false, "so_registro": true}';
BEGIN
  DELETE FROM ml.alarmes; DELETE FROM ml.alarmes_guardados; DELETE FROM ml.registro_tecnico;
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';
  UPDATE ml.estado_geral SET numero_no_ar = true;

  -- 1. Uma vez, e outra quando volta: a IA, a reserva, o teto e a agenda.
  FOR ev, det IN SELECT * FROM (VALUES ('ia_parada', 'ia_destravou'), ('ia_reserva', 'ia_voltou')) v LOOP
    ASSERT ml.rota_do_aviso(ev, '') = c_zap, ev || ' não foi pelo WhatsApp';
    ASSERT ml.rota_do_aviso(ev, '') = c_reg, ev || ' repetiu';
    ASSERT ml.rota_do_aviso(det, '') = c_zap, det || ' não avisou a volta';
    ASSERT ml.rota_do_aviso(ev, '') = c_zap, ev || ' de novo, depois da volta, é um alarme novo';
  END LOOP;
  ASSERT ml.rota_do_aviso('teto_do_dia', '') = c_zap AND ml.rota_do_aviso('teto_do_dia', '') = c_reg, 'o teto';
  ASSERT ml.rota_do_aviso('teto_voltou', 'teto_do_dia') = c_zap AND ml.rota_do_aviso('teto_voltou', 'teto_do_dia') = c_reg, 'a volta do teto';
  -- A agenda, os textos, o parecer e a troca de modelo: só o registro (DEC-626), e o alarme abre e fecha do mesmo jeito.
  ASSERT ml.rota_do_aviso('agenda_sem_ler', 'http 404') = c_reg, 'a agenda saiu'; ASSERT EXISTS (SELECT 1 FROM ml.alarmes WHERE chave = 'agenda' AND voltou_em IS NULL), 'a agenda';
  ASSERT ml.rota_do_aviso('agenda_voltou', '') = c_reg, 'a volta da agenda saiu'; ASSERT NOT EXISTS (SELECT 1 FROM ml.alarmes WHERE chave = 'agenda' AND voltou_em IS NULL), 'a volta da agenda';
  FOREACH ev IN ARRAY ARRAY['textos_faltando', 'textos_voltaram', 'parecer_nao_saiu', 'copia_em_dia'] LOOP ASSERT ml.rota_do_aviso(ev, '') = c_reg, ev || ' saiu'; END LOOP;
  FOREACH ev IN ARRAY ARRAY['fora_do_ar', 'banco_voltou', 'numero_trocado', 'troca_falhou', 'copia_com_problema'] LOOP ASSERT ml.rota_do_aviso(ev, '') = c_mail, ev || ' não foi pelo e-mail'; END LOOP;
  FOREACH ev IN ARRAY ARRAY['chat_site_teto','audio_sem_arquivo','mensagem_sem_numero',
      'comandos_demais','protecao_sem_aviso'] LOOP
    ASSERT ml.rota_do_aviso(ev, '') = c_zap, ev || ' não foi pelo WhatsApp';
  END LOOP;

  -- 2. A falha que pode ter perdido um lead: uma vez, sem o lembrete de 6 em 6 horas, e a volta.
  -- Desde a DEC-540, a falha e a volta (e a que continua, desde a DEC-550) entram na fila que junta as da sequência.
  DELETE FROM ml.falhas_a_avisar;
  ASSERT ml.rota_do_aviso('falha', '90 - API - Receber eventos (NodeOperationError)') = c_reg, 'a falha de lead';
  ASSERT ml.rota_do_aviso('falha', 'juntas [{"w":"x"}]') = c_zap, 'o aviso junto';
  ASSERT ml.rota_do_aviso('falha_continua', '90 - API - Receber eventos (NodeOperationError) 4 vezes') = c_reg, 'a falha de lead repetiu';
  ASSERT ml.rota_do_aviso('falha_voltou', '90 - API - Receber eventos (NodeOperationError)') = c_reg, 'a volta da falha de lead';
  -- A técnica isolada: só o registro, na falha e na volta. A que continua 6 horas depois também (DEC-626).
  det := '34 - Avisos - Vigiar as rotinas do GitHub (NodeOperationError)';
  ASSERT ml.rota_do_aviso('falha', det) = c_reg, 'a falha técnica isolada';
  ASSERT ml.rota_do_aviso('falha_voltou', det) = c_reg, 'a volta do que o Jean nunca soube';
  ASSERT ml.rota_do_aviso('falha_continua', det || ' 9 vezes, no nó Abrir') = c_reg, 'a que não se resolveu sozinha';
  ASSERT ml.rota_do_aviso('falha_continua', det || ' 15 vezes, no nó Abrir') = c_reg, 'a que continua repetiu';
  ASSERT ml.rota_do_aviso('falha_voltou', det) = c_reg, 'a volta dela';
  ASSERT (SELECT array_agg(evento ORDER BY id) = '{falha,falha_voltou}' FROM ml.falhas_a_avisar), 'a fila das falhas';
  -- A técnica que continua e passa a um nó que pode ter deixado alguém para trás (DEC-525): avisa uma vez mais.
  det := '98 - Site - Chat (NodeOperationError)';
  ASSERT ml.rota_do_aviso('falha', det || ' no nó Avisar o teto') = c_reg, 'a técnica do chat';
  ASSERT ml.rota_do_aviso('falha_continua', det || ' 9 vezes, no nó Avisar o teto') = c_reg, 'a do chat que continua';
  ASSERT ml.rota_do_aviso('falha', det || ' no nó Gravar o contato') = c_reg, 'a que passou a perder lead';
  ASSERT EXISTS (SELECT 1 FROM ml.falhas_a_avisar x WHERE x.detalhe = det || ' no nó Gravar o contato'), 'a que passou a perder lead ficou calada';
  ASSERT ml.rota_do_aviso('falha_continua', det || ' 12 vezes, no nó Gravar o contato') = c_reg, 'a que perde lead repetiu';
  -- Com o alarme aberto, a falha nova que pode ter perdido um lead avisa sempre: quem não repete é a ml.registrar_falha.
  ASSERT ml.rota_do_aviso('falha', det || ' no nó Gravar o contato') = c_reg, 'a falha nova de lead com o alarme aberto';
  ASSERT (SELECT count(*) = 2 FROM ml.falhas_a_avisar x WHERE x.detalhe = det || ' no nó Gravar o contato'), 'a falha nova de lead se calou com o alarme aberto';
  -- Desde a DEC-540, a que perde lead tem o alarme do nó dela, e a volta de uma não fecha a outra.
  ASSERT ml.rota_do_aviso('falha_voltou', det || ' no nó Gravar o contato') = c_reg, 'a volta da do chat';
  ASSERT EXISTS (SELECT 1 FROM ml.alarmes WHERE chave = ml.chave_da_falha(det || ' no nó Avisar o teto') AND voltou_em IS NULL), 'a volta fechou a técnica';
  ASSERT ml.rota_do_aviso('falha_voltou', det || ' no nó Avisar o teto') = c_reg, 'a volta da técnica do chat, no registro';
  ASSERT (SELECT count(*) = 1 FROM ml.falhas_a_avisar x WHERE x.evento = 'falha_voltou' AND x.detalhe LIKE det || '%'), 'a volta da técnica do chat saiu';
  ASSERT ml.rota_do_aviso('ia_claude_falhou', '') = c_reg, 'o erro isolado do Claude';
  -- Com o geral.avisos_de_negocio desligado, a técnica continua no registro (DEC-626).
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'geral.avisos_de_negocio';
  ASSERT ml.rota_do_aviso('ia_claude_falhou', '') = c_reg AND ml.desviar_tecnico('ia_claude_falhou', ''), 'sem o registro';
  ASSERT EXISTS (SELECT 1 FROM ml.registro_tecnico WHERE chave = 'ia' AND resolvido_em IS NULL), 'a técnica se perdeu';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';

  -- 3. O que não é alarme segue como antes.
  ASSERT ml.rota_do_aviso('lead_novo', '{}') = '{"canal": "whatsapp", "nos_dois": false, "so_registro": false}'::jsonb, 'o lead';
  ASSERT ml.rota_do_aviso('troca_modelo', 'troca 1 maria falhou 3 de 9') = c_reg AND ml.rota_do_aviso('troca_modelo', 'troca 1 maria passou 9 de 9') = c_reg, 'a troca de modelo';

  -- O número que cai de novo com o alarme ainda aberto avisa de novo, e a volta diz a última queda.
  ASSERT ml.rota_do_aviso('numero_caiu', '') = c_mail, 'o número caiu';
  UPDATE ml.alarmes SET aberto_em = now() - interval '3 days' WHERE chave = 'numero' AND voltou_em IS NULL;
  ASSERT ml.rota_do_aviso('numero_caiu', '') = c_mail, 'a segunda queda se calou com o alarme aberto';
  ASSERT (SELECT aberto_em = now() AND vezes = 2 FROM ml.alarmes WHERE chave = 'numero' AND voltou_em IS NULL), 'a hora da última queda';
  ASSERT ml.rota_do_aviso('numero_voltou', '') = c_mail, 'o número voltou';

  -- 3b. As mensagens que pararam em sequência: um aviso só, com a quantidade, 2 minutos depois da última (10, no máximo).
  DELETE FROM ml.envios_a_avisar;
  ASSERT ml.rota_do_aviso('envio_incerto', '', 7) = c_reg AND ml.rota_do_aviso('envio_incerto', '', 7) = c_reg AND ml.rota_do_aviso('falha_no_envio', '', 7) = c_reg, 'o envio não esperou a sequência';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.envios_para_avisar(now() + interval '1 minute')), 'avisou no meio da sequência';
  SELECT string_agg(evento || ' ' || missao_id || ' ' || detalhe, ',') INTO det FROM ml.envios_para_avisar(now() + interval '2 minutes');
  ASSERT det = 'envio_incerto 7 juntos 2 1', 'a sequência: ' || COALESCE(det, 'nada');
  ASSERT ml.rota_do_aviso('envio_incerto', 'juntos 2 1', 7) = c_zap, 'o aviso da sequência';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.envios_para_avisar(now() + interval '1 day')), 'a sequência avisou duas vezes';
  INSERT INTO ml.envios_a_avisar (evento, missao_id, criado_em) VALUES ('falha_no_envio', 7, now() - interval '10 minutes'), ('falha_no_envio', NULL, now());
  SELECT evento || ' ' || COALESCE(missao_id::text, '-') || ' ' || detalhe INTO det FROM ml.envios_para_avisar();
  ASSERT det = 'falha_no_envio - juntos 0 2', 'a sequência longa ou de missões diferentes: ' || COALESCE(det, 'nada');

  -- 4. O número caiu: o e-mail na hora, e o que toca no meio também; a volta não repete o que já foi (DEC-626).
  UPDATE ml.estado_geral SET numero_no_ar = false;
  ASSERT ml.rota_do_aviso('numero_caiu', '')->>'canal' = 'email', 'o número caiu';
  ASSERT ml.rota_do_aviso('envio_incerto', 'juntos 2 0')->>'canal' = 'email', 'a sequência com o número fora';
  ASSERT ml.rota_do_aviso('ia_parada', '') = c_reg, 'a IA já estava avisada';
  ASSERT ml.rota_do_aviso('ia_destravou', '')->>'canal' = 'email', 'a IA voltou com o número fora';
  SELECT count(*) INTO n FROM ml.alarmes_guardados WHERE dito_em IS NULL;
  ASSERT n = 0, 'os guardados: ' || n;
  UPDATE ml.estado_geral SET numero_no_ar = true;
  r := ml.alarmes_da_volta('numero_voltou');
  ASSERT r->>'caiu' LIKE 'hoje às __h__' AND NOT r ? 'guardados', 'a volta: ' || r::text;
  ASSERT (SELECT voltou_em IS NULL FROM ml.alarmes WHERE chave = 'numero' ORDER BY id DESC LIMIT 1), 'o número está fora';
  ASSERT ml.rota_do_aviso('numero_voltou', '') = c_mail, 'o número voltou';
  ASSERT ml.rota_do_aviso('numero_voltou', '') = c_reg AND ml.rota_do_aviso('ia_destravou', '') = c_reg, 'a volta sem a queda avisou';
  ASSERT ml.alarmes_da_volta('lead_novo') IS NULL, 'a volta noutro aviso';

  -- 5. As rotinas do GitHub: só a que falha há 45 minutos ou mais, uma vez, e a volta só da avisada.
  det := to_char(now() AT TIME ZONE 'UTC' - interval '2 hours', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  det2 := det;
  r := jsonb_build_array(jsonb_build_object('nome', 'backup', 'ok', false, 'desde', det), jsonb_build_object('nome', 'vigiar', 'ok', false, 'desde', det, 'seguidas', 1),
    jsonb_build_object('nome', 'no-ar', 'ok', false, 'seguidas', 3, 'desde', to_char(now() AT TIME ZONE 'UTC' - interval '10 minutes', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
    jsonb_build_object('nome', 'outra', 'ok', false, 'desde', det), jsonb_build_object('nome', 'publicar', 'ok', false, 'desde', 'x'));
  SELECT string_agg(evento || ' ' || detalhe, ',') INTO det FROM ml.vigiar_acoes(r);
  ASSERT det = 'acao_falhou backup', 'as rotinas: ' || COALESCE(det, 'nada');
  -- O vigia e a conferência do ar: só com 2 falhas seguidas ou mais.
  SELECT string_agg(evento || ' ' || detalhe, ',') INTO det FROM ml.vigiar_acoes(jsonb_build_array(jsonb_build_object('nome', 'vigiar', 'ok', false, 'desde', det2, 'seguidas', 2), jsonb_build_object('nome', 'no-ar', 'ok', false, 'desde', det2)));
  ASSERT det = 'acao_falhou vigiar', 'as 2 seguidas: ' || COALESCE(det, 'nada');
  ASSERT ml.rota_do_aviso('acao_falhou', 'backup') = c_reg, 'a cópia que falhou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_acoes(r)), 'a cópia avisou de novo';
  SELECT string_agg(evento || ' ' || detalhe, ',') INTO det FROM ml.vigiar_acoes('[{"nome": "backup", "ok": true}]');
  ASSERT det = 'acao_voltou backup' AND ml.rota_do_aviso('acao_voltou', 'backup') = c_reg, 'a cópia que voltou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_acoes('[{"nome": "backup", "ok": true}]')) AND NOT EXISTS (SELECT 1 FROM ml.vigiar_acoes(NULL)), 'a volta repetiu';

  -- 6. A volta do teto e da agenda, só de dia.
  DELETE FROM ml.alarmes;
  INSERT INTO ml.alarmes (chave, evento, aberto_em) VALUES ('teto_do_dia', 'teto_do_dia', now() - interval '1 day'), ('agenda', 'agenda_sem_ler', now() - interval '1 day');
  UPDATE ml.agenda_leitura SET lido_em = now() WHERE id = 1;
  SELECT string_agg(evento, ',' ORDER BY evento) INTO det FROM ml.alarmes_que_voltaram(((now() AT TIME ZONE 'America/Sao_Paulo')::date + time '10:00') AT TIME ZONE 'America/Sao_Paulo');
  ASSERT det = 'agenda_voltou,teto_voltou', 'o que voltou: ' || COALESCE(det, 'nada');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.alarmes_que_voltaram(((now() AT TIME ZONE 'America/Sao_Paulo')::date + time '00:47') AT TIME ZONE 'America/Sao_Paulo')), 'avisou de madrugada';
END
$t$;
ROLLBACK;
