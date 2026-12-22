-- Dados inventados. Teste: o alarme por e-mail e WhatsApp, uma vez, e outra quando volta; a falha técnica isolada, só no
-- registro; com o número fora, o WhatsApp na volta (DEC-536, trava 167); sql/285.
BEGIN;
DO $t$
DECLARE
  r jsonb; ev text; det text; n int;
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
  FOREACH ev IN ARRAY ARRAY['fora_do_ar','banco_voltou','numero_trocado','troca_falhou','chat_site_teto','audio_sem_arquivo','mensagem_sem_numero','envio_incerto',
      'falha_no_envio','parecer_nao_saiu','comandos_demais','protecao_sem_aviso'] LOOP
    ASSERT ml.rota_do_aviso(ev, '') = c_dois, ev || ' não foi aos dois';
  END LOOP;

  -- 2. A falha que pode ter perdido um lead: uma vez, sem o lembrete de 6 em 6 horas, e a volta.
  ASSERT ml.rota_do_aviso('falha', '90 - API - Receber eventos (NodeOperationError)') = c_dois, 'a falha de lead';
  ASSERT ml.rota_do_aviso('falha_continua', '90 - API - Receber eventos (NodeOperationError) 4 vezes') = c_reg, 'a falha de lead repetiu';
  ASSERT ml.rota_do_aviso('falha_voltou', '90 - API - Receber eventos (NodeOperationError)') = c_dois, 'a volta da falha de lead';
  -- A técnica isolada: só o registro, na falha e na volta. A que continua 6 horas depois, um alarme, e a volta.
  det := '85 - Empresa - Melhorias (NodeOperationError)';
  ASSERT ml.rota_do_aviso('falha', det) = c_reg, 'a falha técnica isolada';
  ASSERT ml.rota_do_aviso('falha_voltou', det) = c_reg, 'a volta do que o Jean nunca soube';
  ASSERT ml.rota_do_aviso('falha_continua', det || ' 9 vezes, no nó Abrir') = c_dois, 'a que não se resolveu sozinha';
  ASSERT ml.rota_do_aviso('falha_continua', det || ' 15 vezes, no nó Abrir') = c_reg, 'a que continua repetiu';
  ASSERT ml.rota_do_aviso('falha_voltou', det) = c_dois, 'a volta dela';
  -- A técnica que continua e passa a um nó que pode ter deixado alguém para trás (DEC-525): avisa uma vez mais.
  det := '98 - Site - Chat (NodeOperationError)';
  ASSERT ml.rota_do_aviso('falha', det || ' no nó Avisar o teto') = c_reg, 'a técnica do chat';
  ASSERT ml.rota_do_aviso('falha_continua', det || ' 9 vezes, no nó Avisar o teto') = c_dois, 'a do chat que continua';
  ASSERT ml.rota_do_aviso('falha', det || ' no nó Gravar o contato') = c_dois, 'a que passou a perder lead ficou calada';
  ASSERT ml.rota_do_aviso('falha', det || ' no nó Gravar o contato') = c_reg AND ml.rota_do_aviso('falha_continua', det || ' 12 vezes, no nó Gravar o contato') = c_reg, 'a que perde lead repetiu';
  ASSERT ml.rota_do_aviso('falha_voltou', det) = c_dois, 'a volta da do chat';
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

  -- 4. O número caiu: o e-mail na hora, nada guardado dele mesmo; o que toca no meio vai por e-mail e fica para a volta.
  UPDATE ml.estado_geral SET numero_no_ar = false;
  ASSERT ml.rota_do_aviso('numero_caiu', '')->>'canal' = 'email', 'o número caiu';
  PERFORM ml.rota_do_aviso('envio_incerto', ''), ml.rota_do_aviso('envio_incerto', '');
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
  r := jsonb_build_array(jsonb_build_object('nome', 'backup', 'ok', false, 'desde', det), jsonb_build_object('nome', 'vigiar', 'ok', true),
    jsonb_build_object('nome', 'no-ar', 'ok', false, 'desde', to_char(now() AT TIME ZONE 'UTC' - interval '10 minutes', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
    jsonb_build_object('nome', 'outra', 'ok', false, 'desde', det), jsonb_build_object('nome', 'publicar', 'ok', false, 'desde', 'x'));
  SELECT string_agg(evento || ' ' || detalhe, ',') INTO det FROM ml.vigiar_acoes(r);
  ASSERT det = 'acao_falhou backup', 'as rotinas: ' || COALESCE(det, 'nada');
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
