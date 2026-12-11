-- Teste: a falha só se resolve quando o mesmo workflow roda bem depois dela, nunca pelo silêncio (DEC-405, trava 125).
-- Os três cenários: o diário que falha todo dia, o que volta e o que nunca mais roda. Dados inventados.
-- Dentro da transação o now() não anda: as horas de cada dia são escritas à mão, contadas para trás a partir de agora.
BEGIN;
DO $t$
DECLARE n integer;
BEGIN
  DELETE FROM ml.falhas;
  DELETE FROM ml.estado_workflows WHERE chave = 'rodou_bem';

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

  -- 2. O que volta: a rodada seguinte chega ao fim e anota que rodou bem; o "voltou" sai uma vez.
  PERFORM ml.marcar_sucesso(2::smallint);
  SELECT count(*) INTO n FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou' AND v.detalhe = '02 - Sistema - Limpeza (Erro:500) no nó Limpar o diário';
  ASSERT n = 1, 'não avisou que voltou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.falhas WHERE workflow_nome LIKE '02 - %' AND resolvida_em IS NULL), 'continuou aberta';
  -- Uma vez só: a rodada seguinte não repete.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.detalhe LIKE '02 - %'), 'avisou que voltou duas vezes';
  -- O sucesso velho não fecha a falha nova: falhou depois do último "rodou bem", fica aberta.
  UPDATE ml.estado_workflows SET atualizado_em = now() - interval '2 hours' WHERE workflow = 2 AND chave = 'rodou_bem';
  ASSERT (ml.registrar_falha('02 - Sistema - Limpeza', 'Limpar o que venceu', 'Erro:500')->>'nova')::boolean, 'não abriu a nova';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou'), 'o sucesso antigo fechou a falha nova';
  -- O sucesso de outro workflow também não fecha.
  PERFORM ml.marcar_sucesso(23::smallint);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.evento = 'falha_voltou'), 'o sucesso de outro workflow fechou';

  -- 3. O que nunca mais roda (o 41, desligado depois da falha): fica aberta, sem lembrete sem fim e sem "voltou".
  PERFORM ml.registrar_falha('41 - Parecer - Vigiar prazos', 'Ler', 'Erro:500');
  UPDATE ml.falhas SET primeira_em = now() - interval '30 days', ultima_em = now() - interval '30 days', avisada_em = NULL WHERE workflow_nome LIKE '41 - %';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() v WHERE v.detalhe LIKE '41 - %'), 'avisou o que nunca mais rodou';
  ASSERT EXISTS (SELECT 1 FROM ml.falhas WHERE workflow_nome LIKE '41 - %' AND resolvida_em IS NULL), 'fechou o que nunca mais rodou';

  -- O sinal guarda só a hora, nada de conversa.
  ASSERT (SELECT valor ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}$' FROM ml.estado_workflows WHERE workflow = 2 AND chave = 'rodou_bem'), 'o sinal guardou outra coisa';
END
$t$;
ROLLBACK;
