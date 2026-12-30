-- Teste: a falha só se resolve com 3 sucessos seguidos do mesmo workflow depois dela, sem falha no meio, nunca pelo
-- silêncio (DEC-405, trava 125; desde a DEC-412, a conta é da falha e o sinal leva os nós que rodaram, o caminho no
-- teste 186). Os cenários: o diário que falha todo dia, o que volta, o intermitente (abre e fecha) e o que nunca mais
-- roda. Dados inventados.
-- Dentro da transação o now() não anda: as horas de cada dia são escritas à mão, contadas para trás a partir de agora.
BEGIN;
DO $t$
DECLARE n integer;
BEGIN
  DELETE FROM ml.falhas;
  
  -- 1. O diário que falha todo dia (o 02, às 3h30): nunca dá "voltou a funcionar".
  -- Dia 1: a falha abre (o 01 avisa a falha nova na hora, pelo registrar_falha).
  ASSERT (ml.registrar_falha('02 - Sistema - Limpeza', 'Limpar o diário', 'Erro:500')->>'nova')::boolean, 'não abriu';
  UPDATE ml.falhas SET primeira_em = now() - interval '48 hours', ultima_em = now() - interval '48 hours' WHERE workflow_nome LIKE '02 - %';
  -- As rodadas de hora em hora do dia 1, depois de 6 horas sem repetir: nada (antes, aqui saía o "voltou").
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.detalhe LIKE '02 - %'), 'dia 1: avisou sem sucesso';
  ASSERT EXISTS (SELECT 1 FROM ml.falhas WHERE workflow_nome LIKE '02 - %' AND resolvida_em IS NULL), 'dia 1: fechou pelo silêncio';
  -- Dia 2: falha de novo na mesma falha aberta; não é "nova" (nada de alarme a cada madrugada).
  ASSERT NOT (ml.registrar_falha('02 - Sistema - Limpeza', 'Limpar o diário', 'Erro:500')->>'nova')::boolean, 'dia 2: abriu outra';
  UPDATE ml.falhas SET ultima_em = now() - interval '24 hours' WHERE workflow_nome LIKE '02 - %';
  -- Na rodada seguinte, o lembrete de que continua (repetiu-se depois do último aviso, que foi há mais de 6 horas).
  SELECT count(*) INTO n FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_continua' AND v.detalhe LIKE '02 - Sistema - Limpeza (Erro:500) 2 vezes%';
  ASSERT n = 1, 'dia 2: não lembrou que continua';
  -- No resto do dia 2, sem repetir: nem lembrete, nem "voltou".
  UPDATE ml.falhas SET avisada_em = now() - interval '23 hours' WHERE workflow_nome LIKE '02 - %';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.detalhe LIKE '02 - %'), 'dia 2: avisou sem repetir';

  -- 2. O que volta: 3 rodadas seguidas chegam ao fim; o "voltou" sai uma vez, só na terceira.
  -- (Só 3 ids ficam guardados: a conta é por execução, e o valor nunca cresce.)
  -- Menos de 24 horas depois da última vez: ainda não vale o atalho da que parou de se repetir (DEC-538, teste 287).
  UPDATE ml.falhas SET ultima_em = now() - interval '20 hours', avisada_em = now() - interval '19 hours' WHERE workflow_nome LIKE '02 - %';
  PERFORM ml.marcar_sucesso(2::smallint, 'exec-1', '["Todo dia de madrugada","Limpar o que venceu","Limpar o diário"]');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou'), 'fechou com 1 sucesso';
  -- A mesma execução passando pelo sinal por dois caminhos conta uma vez.
  PERFORM ml.marcar_sucesso(2::smallint, 'exec-1', '["Todo dia de madrugada","Limpar o que venceu","Limpar o diário"]');
  PERFORM ml.marcar_sucesso(2::smallint, 'exec-2', '["Todo dia de madrugada","Limpar o que venceu","Limpar o diário"]');
  ASSERT (SELECT sucessos_seguidos || '|' || sucessos_execucoes FROM ml.falhas WHERE workflow_nome LIKE '02 - %' AND resolvida_em IS NULL) = '2|exec-2,exec-1', 'contou a mesma execução duas vezes';
  -- A, B, A: a primeira de novo, com outra no meio, também não conta (as 3 últimas ficam guardadas).
  PERFORM ml.marcar_sucesso(2::smallint, 'exec-1', '["Todo dia de madrugada","Limpar o que venceu","Limpar o diário"]');
  ASSERT (SELECT sucessos_seguidos || '|' || sucessos_execucoes FROM ml.falhas WHERE workflow_nome LIKE '02 - %' AND resolvida_em IS NULL) = '2|exec-2,exec-1', 'A, B, A contou o A duas vezes';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou'), 'fechou com 2 sucessos';
  PERFORM ml.marcar_sucesso(2::smallint, 'exec-3', '["Todo dia de madrugada","Limpar o que venceu","Limpar o diário"]');
  SELECT count(*) INTO n FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou' AND v.detalhe = '02 - Sistema - Limpeza (Erro:500) no nó Limpar o diário';
  ASSERT n = 1, 'não avisou que voltou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.falhas WHERE workflow_nome LIKE '02 - %' AND resolvida_em IS NULL), 'continuou aberta';
  -- Uma vez só: a rodada seguinte não repete.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.detalhe LIKE '02 - %'), 'avisou que voltou duas vezes';
  -- O sucesso de outro workflow não fecha.
  ASSERT (ml.registrar_falha('02 - Sistema - Limpeza', 'Limpar o que venceu', 'Erro:500')->>'nova')::boolean, 'não abriu a nova';
  UPDATE ml.falhas SET ultima_em = now() - interval '1 hour' WHERE workflow_nome LIKE '02 - %' AND resolvida_em IS NULL;
  PERFORM ml.marcar_sucesso(23::smallint, 'exec-a', '["Quem lembrar"]'); PERFORM ml.marcar_sucesso(23::smallint, 'exec-b', '["Quem lembrar"]'); PERFORM ml.marcar_sucesso(23::smallint, 'exec-c', '["Quem lembrar"]');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou'), 'o sucesso de outro workflow fechou';
  -- A falha nova começa com a conta em zero.
  ASSERT (SELECT sucessos_seguidos FROM ml.falhas WHERE workflow_nome LIKE '02 - %' AND resolvida_em IS NULL) = 0, 'a falha nova não começou do zero';

  -- 3. O intermitente (abre e fecha): sucesso, sucesso, falha, sucesso, sucesso não fecha; o terceiro seguido fecha.
  DELETE FROM ml.falhas WHERE workflow_nome LIKE '21 - %';
  PERFORM ml.registrar_falha('21 - Conversas - Responder', 'Perguntar à IA (06)', 'NodeOperationError');
  UPDATE ml.falhas SET ultima_em = now() - interval '3 hours', primeira_em = now() - interval '3 hours', avisada_em = now() - interval '3 hours' WHERE workflow_nome LIKE '21 - %';
  PERFORM ml.marcar_sucesso(21::smallint, 'm-1', '["Receber","Perguntar à IA (06)"]'); PERFORM ml.marcar_sucesso(21::smallint, 'm-2', '["Receber","Perguntar à IA (06)"]');
  PERFORM ml.registrar_falha('21 - Conversas - Responder', 'Perguntar à IA (06)', 'NodeOperationError');
  UPDATE ml.falhas SET ultima_em = now() - interval '2 hours' WHERE workflow_nome LIKE '21 - %';
  PERFORM ml.marcar_sucesso(21::smallint, 'm-3', '["Receber","Perguntar à IA (06)"]'); PERFORM ml.marcar_sucesso(21::smallint, 'm-4', '["Receber","Perguntar à IA (06)"]');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.detalhe LIKE '21 - %' AND v.evento = 'falha_voltou'), 'o intermitente fechou com 2 depois da falha';
  ASSERT EXISTS (SELECT 1 FROM ml.falhas WHERE workflow_nome LIKE '21 - %' AND resolvida_em IS NULL), 'o intermitente fechou';
  PERFORM ml.marcar_sucesso(21::smallint, 'm-5', '["Receber","Perguntar à IA (06)"]');
  ASSERT (SELECT count(*) FROM ml.vigiar_falhas_e_comandos() v WHERE v.detalhe LIKE '21 - %' AND v.evento = 'falha_voltou') = 1, 'o intermitente não fechou com 3 seguidos';

  -- 4. O que nunca mais roda (o 41, desligado depois da falha): fica aberta, sem lembrete sem fim e sem "voltou".
  PERFORM ml.registrar_falha('41 - Parecer - Vigiar prazos', 'Ler', 'Erro:500');
  UPDATE ml.falhas SET primeira_em = now() - interval '30 days', ultima_em = now() - interval '30 days', avisada_em = NULL WHERE workflow_nome LIKE '41 - %';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.detalhe LIKE '41 - %'), 'avisou o que nunca mais rodou';
  ASSERT EXISTS (SELECT 1 FROM ml.falhas WHERE workflow_nome LIKE '41 - %' AND resolvida_em IS NULL), 'fechou o que nunca mais rodou';

  -- O sinal guarda só a conta e o id da execução, nada de conversa.
  ASSERT (SELECT bool_and(sucessos_execucoes ~ '^[A-Za-z0-9,-]{0,124}$') FROM ml.falhas), 'o sinal guardou outra coisa';
END
$t$;
ROLLBACK;
