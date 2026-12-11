-- Teste: a falha que continua avisa a cada 6 horas (DEC-162), a que voltou a funcionar só por 3 "rodou bem" seguidos
-- depois da última falha (DEC-405; os cenários completos no 185_falha_resolve_com_sucesso.sql), a do 30 nunca avisa, e mais de 20
-- comandos numa hora avisam uma vez por hora (DEC-163). O aviso diz o último nó que falhou (DEC-234). Dados inventados.
BEGIN;
DO $t$
DECLARE n integer;
BEGIN
  -- Uma falha que acabou de abrir: nada a avisar ainda.
  PERFORM ml.registrar_falha('12 - Comandos - Pausar missão', 'Ler', 'Erro:500');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos()), 'avisou a falha que acabou de abrir';
  -- Aberta há 7 horas e repetida agora: continua, com as vezes.
  UPDATE ml.falhas SET primeira_em = now() - interval '7 hours' WHERE workflow_nome LIKE '12 - %';
  -- A repetição guarda o último nó que falhou, e o aviso o diz (DEC-234).
  PERFORM ml.registrar_falha('12 - Comandos - Pausar missão', 'Gravar', 'Erro:500');
  ASSERT (SELECT no FROM ml.falhas WHERE workflow_nome LIKE '12 - %' AND resolvida_em IS NULL) = 'Gravar', 'não guardou o último nó';
  ASSERT (SELECT count(*) FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_continua' AND v.detalhe = '12 - Comandos - Pausar missão (Erro:500) 2 vezes, no nó Gravar') = 1, 'não avisou a que continua, com o nó';
  -- A repetição sem o nó não apaga o nó que já estava.
  PERFORM ml.registrar_falha('12 - Comandos - Pausar missão', '', 'Erro:500');
  ASSERT (SELECT no FROM ml.falhas WHERE workflow_nome LIKE '12 - %' AND resolvida_em IS NULL) = 'Gravar', 'a repetição sem nó apagou o nó';
  -- A rodada seguinte que começa um pouco antes das 6 horas cheias não pula o aviso (a folga).
  UPDATE ml.falhas SET avisada_em = now() - interval '5 hours 59 minutes 59 seconds' WHERE workflow_nome LIKE '12 - %';
  PERFORM ml.registrar_falha('12 - Comandos - Pausar missão', 'Ler', 'Erro:500');
  ASSERT (SELECT count(*) FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_continua') = 1, 'pulou o aviso perto das 6 horas';
  -- Logo depois, não avisa de novo (o último aviso foi agora).
  PERFORM ml.registrar_falha('12 - Comandos - Pausar missão', 'Ler', 'Erro:500');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos()), 'avisou de novo antes das 6 horas';
  -- Sem se repetir há 6 horas, mas sem rodar bem: continua aberta e calada (DEC-405).
  UPDATE ml.falhas SET ultima_em = now() - interval '6 hours 1 minute', avisada_em = now() - interval '6 hours' WHERE workflow_nome LIKE '12 - %';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos()), 'avisou a falha calada sem sucesso';
  ASSERT EXISTS (SELECT 1 FROM ml.falhas WHERE workflow_nome LIKE '12 - %' AND resolvida_em IS NULL), 'fechou pelo silêncio';
  -- Rodou bem 3 vezes seguidas depois da falha: voltou a funcionar, com o nó, e sai das abertas.
  PERFORM ml.marcar_sucesso(12::smallint, 'exec-a', '["Ler"]'); PERFORM ml.marcar_sucesso(12::smallint, 'exec-b', '["Ler"]'); PERFORM ml.marcar_sucesso(12::smallint, 'exec-c', '["Ler"]');
  ASSERT (SELECT count(*) FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou' AND v.detalhe = '12 - Comandos - Pausar missão (Erro:500) no nó Ler') = 1, 'não avisou que voltou, com o nó';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.falhas WHERE workflow_nome LIKE '12 - %' AND resolvida_em IS NULL), 'continuou aberta';
  -- A mesma falha de novo abre uma nova (o 01 avisa como falha nova).
  ASSERT (ml.registrar_falha('12 - Comandos - Pausar missão', 'Ler', 'Erro:500')->>'nova')::boolean, 'não abriu de novo';
  -- A falha do 30 fecha, mas sem aviso (DEC-038).
  PERFORM ml.registrar_falha('30 - Avisos - Avisar o Jean', 'Mandar', 'Erro:500');
  UPDATE ml.falhas SET ultima_em = now() - interval '7 hours' WHERE workflow_nome LIKE '30 - %';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.detalhe LIKE '30 - %'), 'a falha do 30 avisou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.falhas WHERE workflow_nome LIKE '30 - %' AND resolvida_em IS NULL), 'a do 30 continuou aberta';

  -- Os comandos: 20 numa hora não avisam; 21 avisam uma vez; na hora seguinte, avisam de novo.
  DELETE FROM ml.comandos;
  INSERT INTO ml.comandos (comando, feito) SELECT 'pausar_missao', true FROM generate_series(1, 20);
  INSERT INTO ml.comandos (comando, feito, quando) VALUES ('pausar_missao', true, now() - interval '2 hours');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'comandos_demais'), 'avisou com 20';
  INSERT INTO ml.comandos (comando, feito) VALUES ('pausar_missao', true);
  SELECT count(*) INTO n FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'comandos_demais' AND v.detalhe = '21';
  ASSERT n = 1, 'não avisou com 21';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'comandos_demais'), 'avisou duas vezes na hora';
  UPDATE ml.estado_workflows SET atualizado_em = now() - interval '59 minutes 59 seconds' WHERE workflow = 1 AND chave = 'aviso_comandos';
  ASSERT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'comandos_demais'), 'não avisou na hora seguinte';
END
$t$;
ROLLBACK;
