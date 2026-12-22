-- Dados inventados. Teste: o alarme por e-mail e WhatsApp, uma vez, e outra quando volta; a falha técnica isolada, só no
-- registro; com o número fora, o WhatsApp na volta (DEC-536, trava 167); sql/285.
BEGIN;
DO $t$
DECLARE
  r jsonb; ev text; det text; det2 text; n int;
  c_dois CONSTANT jsonb := '{"canal": "whatsapp", "nos_dois": true, "so_registro": false}';
  c_reg CONSTANT jsonb := '{"canal": "email", "nos_dois": false, "so_registro": true}';
BEGIN
  DELETE FROM ml.alarmes; DELETE FROM ml.alarmes_guardados; DELETE FROM ml.registro_tecnico;
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';
  UPDATE ml.estado_geral SET numero_no_ar = true;

  -- 1. Uma vez, e outra quando volta: a IA, a reserva, o teto e a agenda.
  FOR ev, det IN SELECT * FROM (VALUES ('ia_parada', 'ia_destravou'), ('ia_reserva', 'ia_voltou')) v LOOP
    ASSERT ml.rota_do_aviso(ev, '') = c_dois, ev || ' não foi aos dois';
    ASSERT ml.rota_do_aviso(ev, '') = c_reg, ev || ' repetiu';
    ASSERT ml.rota_do_aviso(det, '') = c_dois, det || ' não avisou a volta';
    ASSERT ml.rota_do_aviso(ev, '') = c_dois, ev || ' de novo, depois da volta, é um alarme novo';
  END LOOP;
  ASSERT ml.rota_do_aviso('teto_do_dia', '') = c_dois AND ml.rota_do_aviso('teto_do_dia', '') = c_reg, 'o teto';
  ASSERT ml.rota_do_aviso('teto_voltou', 'teto_do_dia') = c_dois AND ml.rota_do_aviso('teto_voltou', 'teto_do_dia') = c_reg, 'a volta do teto';
  ASSERT ml.rota_do_aviso('agenda_sem_ler', 'http 404') = c_dois AND ml.rota_do_aviso('agenda_voltou', '') = c_dois, 'a agenda';
  FOREACH ev IN ARRAY ARRAY['fora_do_ar','banco_voltou','numero_trocado','troca_falhou','chat_site_teto','audio_sem_arquivo','mensagem_sem_numero',
      'parecer_nao_saiu','comandos_demais','protecao_sem_aviso'] LOOP
    ASSERT ml.rota_do_aviso(ev, '') = c_dois, ev || ' não foi aos dois';
  END LOOP;

  -- 2. A falha que pode ter perdido um lead: uma vez, sem o lembrete de 6 em 6 horas, e a volta.
  -- Desde a DEC-540, a falha e a volta (e a que continua, desde a DEC-550) entram na fila que junta as da sequência; o aviso junto sai pelos dois.
  DELETE FROM ml.falhas_a_avisar;
  ASSERT ml.rota_do_aviso('falha', '90 - API - Receber eventos (NodeOperationError)') = c_reg, 'a falha de lead';
  ASSERT ml.rota_do_aviso('falha', 'juntas [{"w":"x"}]') = c_dois, 'o aviso junto';
  ASSERT ml.rota_do_aviso('falha_continua', '90 - API - Receber eventos (NodeOperationError) 4 vezes') = c_reg, 'a falha de lead repetiu';
  ASSERT ml.rota_do_aviso('falha_voltou', '90 - API - Receber eventos (NodeOperationError)') = c_reg, 'a volta da falha de lead';
  -- A técnica isolada: só o registro, na falha e na volta. A que continua 6 horas depois, um alarme, e a volta.
  det := '85 - Empresa - Melhorias (NodeOperationError)';
  ASSERT ml.rota_do_aviso('falha', det) = c_reg, 'a falha técnica isolada';
  ASSERT ml.rota_do_aviso('falha_voltou', det) = c_reg, 'a volta do que o Jean nunca soube';
  ASSERT ml.rota_do_aviso('falha_continua', det || ' 9 vezes, no nó Abrir') = c_reg, 'a que não se resolveu sozinha';
  ASSERT ml.rota_do_aviso('falha_continua', det || ' 15 vezes, no nó Abrir') = c_reg, 'a que continua repetiu';
  ASSERT ml.rota_do_aviso('falha_voltou', det) = c_reg, 'a volta dela';
  ASSERT (SELECT array_agg(evento ORDER BY id) = '{falha,falha_voltou,falha_continua,falha_voltou}' FROM ml.falhas_a_avisar), 'a fila das falhas';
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
  ASSERT (SELECT count(*) = 2 FROM ml.falhas_a_avisar x WHERE x.evento = 'falha_voltou' AND x.detalhe LIKE det || '%'), 'a volta da técnica do chat';
  ASSERT ml.rota_do_aviso('ia_claude_falhou', '') = c_reg, 'o erro isolado do Claude';
  -- O plano e a análise que falharam: só o registro, e gravados.
  ASSERT ml.rota_do_aviso('plano', 'plano 3 semana 5 falhou (sem_resposta)') = c_reg, 'o plano que falhou';
  ASSERT ml.rota_do_aviso('analise', 'analise 1 frente 2 rxsync clinicas falhou (sem_resposta)') = c_reg, 'a análise que falhou';
  SELECT count(*) INTO n FROM ml.registro_tecnico WHERE evento IN ('plano', 'analise') AND resolvido_em IS NULL;
  ASSERT n = 2, 'o registro do plano e da análise: ' || n;
  -- Com o registro técnico desligado, a técnica volta ao e-mail: nada se perde.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'geral.avisos_de_negocio';
  ASSERT ml.rota_do_aviso('ia_claude_falhou', '') = '{"canal": "email", "nos_dois": false, "so_registro": false}'::jsonb, 'sem o registro';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';

  -- 3. O que não é alarme segue como antes.
  ASSERT ml.rota_do_aviso('lead_novo', '{}') = '{"canal": "whatsapp", "nos_dois": false, "so_registro": false}'::jsonb, 'o lead';
  ASSERT ml.rota_do_aviso('plano', 'plano 3 semana 5 proposta')->>'canal' = 'whatsapp', 'o plano proposto';
  ASSERT ml.rota_do_aviso('troca_modelo', 'troca 1 maria falhou 3 de 9') = c_dois, 'a troca de modelo';
  ASSERT ml.rota_do_aviso('freio', 'frente 1 rxsync clinicas (pedidos_para_sair)') = '{"canal": "whatsapp", "nos_dois": false, "so_registro": false}'::jsonb, 'o freio por pedidos';

  -- O número que cai de novo com o alarme ainda aberto avisa de novo, e a volta diz a última queda.
  ASSERT ml.rota_do_aviso('numero_caiu', '') = c_dois, 'o número caiu';
  UPDATE ml.alarmes SET aberto_em = now() - interval '3 days' WHERE chave = 'numero' AND voltou_em IS NULL;
  ASSERT ml.rota_do_aviso('numero_caiu', '') = c_dois, 'a segunda queda se calou com o alarme aberto';
  ASSERT (SELECT aberto_em = now() AND vezes = 2 FROM ml.alarmes WHERE chave = 'numero' AND voltou_em IS NULL), 'a hora da última queda';
  ASSERT ml.rota_do_aviso('numero_voltou', '') = c_dois, 'o número voltou';

  -- 3b. As mensagens que pararam em sequência: um aviso só, com a quantidade, 2 minutos depois da última (10, no máximo).
  DELETE FROM ml.envios_a_avisar;
  ASSERT ml.rota_do_aviso('envio_incerto', '', 7) = c_reg AND ml.rota_do_aviso('envio_incerto', '', 7) = c_reg AND ml.rota_do_aviso('falha_no_envio', '', 7) = c_reg, 'o envio não esperou a sequência';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.envios_para_avisar(now() + interval '1 minute')), 'avisou no meio da sequência';
  SELECT string_agg(evento || ' ' || missao_id || ' ' || detalhe, ',') INTO det FROM ml.envios_para_avisar(now() + interval '2 minutes');
  ASSERT det = 'envio_incerto 7 juntos 2 1', 'a sequência: ' || COALESCE(det, 'nada');
  ASSERT ml.rota_do_aviso('envio_incerto', 'juntos 2 1', 7) = c_dois, 'o aviso da sequência não foi aos dois';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.envios_para_avisar(now() + interval '1 day')), 'a sequência avisou duas vezes';
  INSERT INTO ml.envios_a_avisar (evento, missao_id, criado_em) VALUES ('falha_no_envio', 7, now() - interval '10 minutes'), ('falha_no_envio', NULL, now());
  SELECT evento || ' ' || COALESCE(missao_id::text, '-') || ' ' || detalhe INTO det FROM ml.envios_para_avisar();
  ASSERT det = 'falha_no_envio - juntos 0 2', 'a sequência longa ou de missões diferentes: ' || COALESCE(det, 'nada');

  -- 4. O número caiu: o e-mail na hora, nada guardado dele mesmo; o que toca no meio vai por e-mail e fica para a volta.
  UPDATE ml.estado_geral SET numero_no_ar = false;
  ASSERT ml.rota_do_aviso('numero_caiu', '')->>'canal' = 'email', 'o número caiu';
  ASSERT ml.rota_do_aviso('envio_incerto', 'juntos 2 0')->>'canal' = 'email', 'a sequência com o número fora';
  ASSERT ml.rota_do_aviso('ia_parada', '') = c_reg, 'a IA já estava avisada';
  ASSERT ml.rota_do_aviso('ia_destravou', '')->>'canal' = 'email', 'a IA voltou com o número fora';
  SELECT count(*) INTO n FROM ml.alarmes_guardados WHERE dito_em IS NULL;
  ASSERT n = 3, 'os guardados: ' || n;
  UPDATE ml.estado_geral SET numero_no_ar = true;
  r := ml.alarmes_da_volta('numero_voltou');
  ASSERT r->>'caiu' LIKE 'hoje às __h__' AND r->'guardados' = '[{"evento": "envio_incerto", "n": 2}, {"evento": "ia_destravou", "n": 1}]'::jsonb, 'a volta: ' || r::text;
  ASSERT ml.rota_do_aviso('numero_voltou', '') = c_dois, 'o número voltou';
  ASSERT ml.alarmes_da_volta('numero_voltou') = '{}'::jsonb, 'os guardados foram ditos duas vezes';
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
  ASSERT ml.rota_do_aviso('acao_falhou', 'backup') = c_dois, 'a cópia que falhou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_acoes(r)), 'a cópia avisou de novo';
  SELECT string_agg(evento || ' ' || detalhe, ',') INTO det FROM ml.vigiar_acoes('[{"nome": "backup", "ok": true}]');
  ASSERT det = 'acao_voltou backup' AND ml.rota_do_aviso('acao_voltou', 'backup') = c_dois, 'a cópia que voltou';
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
