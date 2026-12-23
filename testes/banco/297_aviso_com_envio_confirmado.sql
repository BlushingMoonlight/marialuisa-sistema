-- Dados inventados. Teste: o aviso da falha só conta como dado com o envio confirmado, e o não confirmado tenta de novo sem repetir
-- (DEC-550, travas 125 e 167); sql/297. As duas rodadas ao mesmo tempo ficam em testes/banco/297_duas_rodadas.sh.
BEGIN;
-- O que o 01 faz numa rodada: pega um aviso.
CREATE FUNCTION pg_temp.pega(p_em interval, OUT ev text, OUT det text) LANGUAGE sql AS $f$ SELECT evento, detalhe FROM ml.avisos_da_rodada(now() + p_em) $f$;
CREATE FUNCTION pg_temp.lote(p_det text) RETURNS ml.falhas_a_avisar LANGUAGE sql AS $f$ SELECT x FROM ml.falhas_a_avisar x WHERE x.lote = ml.lote_do_aviso(p_det) ORDER BY id LIMIT 1 $f$;
CREATE FUNCTION pg_temp.limpa() RETURNS void LANGUAGE sql AS $f$ DELETE FROM ml.falhas; DELETE FROM ml.falhas_a_avisar; DELETE FROM ml.alarmes; DELETE FROM ml.registro_tecnico; DELETE FROM ml.alarmes_guardados; DELETE FROM ml.comandos $f$;
DO $t$
DECLARE
  p record; q record; l ml.falhas_a_avisar; i int; n int; t interval; e text := 'NodeOperationError'; u timestamptz;
  c_dois CONSTANT jsonb := '{"canal": "whatsapp", "nos_dois": true, "so_registro": false}';
  c_email CONSTANT jsonb := '{"canal": "email", "nos_dois": false, "so_registro": false}';
BEGIN
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;

  -- 1. Tudo certo: pegar não marca; o canal que aceitou marca; o e-mail que falha depois não traz o aviso de volta.
  PERFORM pg_temp.limpa(); PERFORM ml.registrar_falha('90 - API - Receber eventos', 'Gravar o evento', e);
  p := pg_temp.pega('2 minutes'); l := pg_temp.lote(p.det);
  ASSERT p.ev = 'falha' AND l.dito_em IS NULL AND l.pego_em IS NOT NULL, 'pegar marcou como avisada';
  ASSERT (pg_temp.pega('2 minutes')).ev IS NULL, 'a outra rodada pegou o mesmo';
  -- O 30 corta o detalhe em 300 antes de perguntar a rota: o lote vem no começo.
  ASSERT ml.rota_do_aviso(p.ev, left(p.det, 300)) = c_dois AND NOT ml.desviar_tecnico(p.ev, p.det), 'a rota';
  ASSERT ml.falhas_avisadas(p.det) = 1 AND ml.falhas_devolver(p.det, now()) = 0, 'a confirmação';
  ASSERT (pg_temp.pega('3 days')).ev IS NULL, 'avisou de novo depois de confirmado';

  -- 2. O 30 falhou antes de mandar (o item 235): volta em 1 minuto, pelos dois canais, com a mesma chave de e-mail.
  PERFORM pg_temp.limpa(); PERFORM ml.registrar_falha('90 - API - Receber eventos', 'Gravar o evento', e);
  p := pg_temp.pega('2 minutes'); ASSERT ml.falhas_devolver(p.det, now() + interval '2 minutes') = 1, 'não voltou';
  ASSERT (pg_temp.pega('2 minutes 59 seconds')).ev IS NULL, 'sem intervalo';
  q := pg_temp.pega('3 minutes'); ASSERT q.det = p.det, 'o aviso mudou: ' || COALESCE(q.det, 'nada');
  ASSERT ml.rota_do_aviso(q.ev, q.det) = c_dois, 'a nova tentativa perdeu um canal';
  -- O WhatsApp recusou e o e-mail falhou: volta pelos dois, 2 minutos depois.
  ASSERT ml.falhas_whatsapp_recusado(q.det, 'ERR_BAD_REQUEST Request failed with status code 400 400'), 'a recusa';
  PERFORM ml.falhas_devolver(q.det, now() + interval '3 minutes');
  ASSERT (pg_temp.pega('4 minutes 59 seconds')).ev IS NULL; q := pg_temp.pega('5 minutes');
  ASSERT ml.rota_do_aviso(q.ev, q.det) = c_dois, 'a recusa certa perdeu o WhatsApp';
  -- O tempo do WhatsApp acabou, e o e-mail falhou: pode ter saído, e daí em diante só o e-mail.
  FOREACH e IN ARRAY ARRAY['', 'ETIMEDOUT', 'timeout of 45000ms exceeded', 'envio_sem_resposta', 'Bad gateway 502'] LOOP ASSERT NOT ml.falhas_whatsapp_recusado(q.det, e), 'incerto virou recusa: ' || e; END LOOP;
  PERFORM ml.falhas_devolver(q.det, now() + interval '5 minutes'); q := pg_temp.pega('10 minutes');
  ASSERT ml.rota_do_aviso(q.ev, q.det) = c_email, 'o WhatsApp incerto saiu de novo';
  ASSERT ml.falhas_avisadas(q.det) = 1 AND (pg_temp.pega('3 days')).ev IS NULL, 'a confirmação pelo e-mail';

  -- 3. A queda no meio: ninguém responde. Em 10 minutos, volta só por e-mail, também sem saber se chegou a mandar.
  e := 'NodeOperationError';
  FOR i IN 0..1 LOOP
    PERFORM pg_temp.limpa(); PERFORM ml.registrar_falha('90 - API - Receber eventos', 'Gravar o evento', e);
    p := pg_temp.pega('2 minutes'); IF i = 1 THEN PERFORM ml.rota_do_aviso(p.ev, p.det); END IF;
    ASSERT (pg_temp.pega('11 minutes 59 seconds')).ev IS NULL, 'voltou cedo'; q := pg_temp.pega('12 minutes');
    ASSERT q.det = p.det AND ml.rota_do_aviso(q.ev, q.det) = c_email, 'a queda no meio';
    -- O 30 que só estava lento confirma depois: não manda mais nada.
    PERFORM ml.falhas_avisadas(p.det); ASSERT (pg_temp.pega('3 days')).ev IS NULL, 'repetiu depois da confirmação atrasada';
  END LOOP;

  -- 4. O teto: 48 tentativas com intervalo, em menos de 24 horas, e acaba no registro técnico; as outras seguem.
  PERFORM pg_temp.limpa(); PERFORM ml.registrar_falha('90 - API - Receber eventos', 'Gravar o evento', e);
  n := 0; t := '2 minutes'; u := NULL;
  WHILE t < interval '3 days' LOOP
    SELECT * INTO q FROM pg_temp.pega(t);
    IF q.ev IS NOT NULL THEN
      ASSERT u IS NULL OR now() + t - u >= interval '1 minute', 'rajada'; u := now() + t; n := n + 1; PERFORM ml.falhas_devolver(q.det, now() + t);
    END IF; t := t + interval '1 minute';
  END LOOP;
  l := (SELECT x FROM ml.falhas_a_avisar x);
  ASSERT n = 48 AND l.dito_em IS NULL AND l.sem_aviso_em < now() + interval '24 hours', 'o teto: ' || n || ' ' || COALESCE(l.sem_aviso_em::text, 'sem fim');
  ASSERT (SELECT count(*) = 1 FROM ml.registro_tecnico WHERE evento = 'falha_sem_aviso' AND resolvido_em IS NULL), 'calou sem dizer';
  PERFORM ml.registrar_falha('22 - Conversas - Enviar', 'Pegar a fila', e); ASSERT (pg_temp.pega('4 days')).ev = 'falha', 'o que acabou segurou as outras';

  -- 5. Com um aviso esperando, as novas se juntam num só: a volta dos canais dá dois avisos, e não um por falha.
  PERFORM pg_temp.limpa(); PERFORM ml.registrar_falha('90 - API - Receber eventos', 'Gravar o evento', e);
  p := pg_temp.pega('2 minutes'); PERFORM ml.falhas_devolver(p.det, now() + interval '2 minutes');
  PERFORM ml.registrar_falha('22 - Conversas - Enviar', 'Pegar a fila', e); PERFORM ml.registrar_falha('21 - Conversas - Responder', 'Decidir', e);
  q := pg_temp.pega('4 minutes'); ASSERT q.det = p.det, 'a nova passou na frente'; ASSERT (pg_temp.pega('5 minutes')).ev IS NULL, 'a nova não esperou';
  PERFORM ml.falhas_avisadas(q.det); q := pg_temp.pega('5 minutes');
  ASSERT q.det LIKE '%22 - Conv%' AND q.det LIKE '%21 - Conv%' AND ml.lote_do_aviso(q.det) <> ml.lote_do_aviso(p.det), 'as novas não se juntaram';
  -- A que só falta por e-mail não segura as novas.
  PERFORM ml.rota_do_aviso(q.ev, q.det); PERFORM ml.falhas_devolver(q.det, now() + interval '5 minutes');
  PERFORM ml.registrar_falha('93 - API - Trabalhar eventos', '', e); ASSERT (pg_temp.pega('5 minutes 30 seconds')).det LIKE '%93 - %', 'o e-mail parado segurou as novas';

  -- 6. A que continua e a que voltou entram na fila na mesma gravação, uma vez, e não passam pelo 30 na hora.
  PERFORM pg_temp.limpa(); PERFORM ml.registrar_falha('85 - Empresa - Melhorias', 'Abrir', e); PERFORM ml.registrar_falha('85 - Empresa - Melhorias', 'Abrir', e);
  PERFORM ml.registrar_falha('86 - Empresa - Sondar o mercado', 'Abrir', e); PERFORM ml.registrar_falha('86 - Empresa - Sondar o mercado', 'Abrir', e);
  UPDATE ml.falhas SET primeira_em = now() - interval '7 hours';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_e_por_na_fila() v WHERE v.evento LIKE 'falha%'), 'a que continua ainda depende do 30';
  ASSERT (SELECT array_agg(x.evento) = '{falha_continua,falha_continua}' FROM ml.falhas_a_avisar x), 'a que continua fora da fila';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_e_por_na_fila() v WHERE v.evento LIKE 'falha%'), 'passou pelo 30';
  ASSERT (SELECT count(*) = 2 FROM ml.falhas_a_avisar), 'repetiu';
  -- Cada uma sai sozinha, com o texto dela.
  p := pg_temp.pega('2 minutes'); ASSERT p.ev = 'falha_continua' AND p.det LIKE '%2 vezes, no nó Abrir%' AND ml.rota_do_aviso(p.ev, p.det) = c_dois, 'a que continua: ' || p.det;
  PERFORM ml.falhas_avisadas(p.det); q := pg_temp.pega('2 minutes'); ASSERT q.ev = 'falha_continua' AND ml.lote_do_aviso(q.det) <> ml.lote_do_aviso(p.det), 'a segunda'; PERFORM ml.falhas_avisadas(q.det);
  UPDATE ml.falhas SET sucessos_seguidos = 3;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_e_por_na_fila() v WHERE v.evento LIKE 'falha%'), 'passou pelo 30';
  ASSERT (SELECT count(*) = 2 AND bool_and(x.fechou = 'caminho') FROM ml.falhas_a_avisar x WHERE x.evento = 'falha_voltou'), 'a volta';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.registro_tecnico WHERE resolvido_em IS NULL), 'a volta não fechou o registro';
  -- O resto também entra na fila, desde a DEC-559.
  INSERT INTO ml.comandos (comando, feito) SELECT 'teste', true FROM generate_series(1, 21);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_e_por_na_fila()), 'os comandos demais pelo 30';
  ASSERT (SELECT count(*) = 1 FROM ml.falhas_a_avisar WHERE evento = 'comandos_demais'), 'os comandos demais';

  -- 7. O número dela fora: o e-mail, e uma vez só na lista da volta, também com novas tentativas.
  PERFORM pg_temp.limpa(); UPDATE ml.estado_geral SET numero_no_ar = false WHERE id; PERFORM ml.registrar_falha('90 - API - Receber eventos', 'Gravar o evento', e);
  p := pg_temp.pega('2 minutes'); ASSERT ml.rota_do_aviso(p.ev, p.det)->>'canal' = 'email', 'o número fora'; PERFORM ml.falhas_devolver(p.det, now() + interval '2 minutes');
  q := pg_temp.pega('3 minutes'); PERFORM ml.rota_do_aviso(q.ev, q.det); ASSERT (SELECT count(*) = 1 FROM ml.alarmes_guardados), 'contou duas vezes na volta';
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id; PERFORM ml.falhas_devolver(q.det, now() + interval '3 minutes');
  q := pg_temp.pega('5 minutes'); ASSERT ml.rota_do_aviso(q.ev, q.det) = c_dois, 'o número voltou, e o WhatsApp não';

  -- 8. O dia do deploy: a linha de antes, já marcada, não volta; a que esperava sai uma vez.
  PERFORM pg_temp.limpa();
  INSERT INTO ml.falhas_a_avisar (evento, detalhe, criado_em, dito_em) SELECT 'falha', '90 - API - Receber eventos (E' || g || ')', now() - interval '3 hours', now() - interval '2 hours' FROM generate_series(1, 5) g;
  ASSERT (pg_temp.pega('3 days')).ev IS NULL, 'a antiga voltou a avisar';
  -- O detalhe de outro aviso nunca marca nada.
  ASSERT ml.falhas_avisadas('juntas [{"w":"x"}]') = 0 AND ml.falhas_avisadas('') = 0 AND ml.falhas_avisadas(NULL) = 0 AND ml.falhas_devolver('x') = 0, 'marcou por outro aviso';
END
$t$;
ROLLBACK;
