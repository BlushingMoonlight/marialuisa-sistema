-- Dados inventados. Teste: a resposta que a Revisora reteve duas vezes (sql/227, DEC-470, trava 142): a escalada com as
-- duas respostas e as regras; na prospecção, nenhuma espera na hora; o "pode" com o modo (só na retida); o soltar põe a
-- última retida na fila; o responder vai à Maria (nunca literal); a espera depois de 2 horas, na janela, uma vez.
BEGIN;
DO $t$
DECLARE r jsonb; d jsonb; m bigint; mo bigint; k bigint; ko bigint; msg bigint; msgo bigint; esc bigint; n integer;
  kz bigint; msgz bigint; ez bigint; fora jsonb;
  entra CONSTANT text := 'INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES ($1, $2, ''entrada'', $3, ''recebida'') RETURNING id';
BEGIN
  PERFORM ml.marcar_numero(true);
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'avx', 'em_andamento', 'teste', 'teste', 'AVX', true) RETURNING id INTO m;
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('orcamento', 'em_andamento', 'teste', 'teste', 'Jean', true) RETURNING id INTO mo;
  UPDATE ml.missoes SET janela = NULL WHERE id IN (m, mo);
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (m, 'empresa', 'Escritório Inventado', '5511934561' || '001', repeat('d', 64), 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (mo, 'empresa', 'Loja Inventada', '5511934561' || '002', repeat('e', 64), 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO ko;
  -- O contato fora da prospecção, numa conversa de negócio (a marca da RXSync).
  UPDATE ml.contatos SET marca = 'rxsync' WHERE id = ko;
  EXECUTE entra INTO msg USING k, repeat('d', 64), 'vocês fazem projeto junto com o arquiteto?';
  EXECUTE entra INTO msgo USING ko, repeat('e', 64), 'tem desconto?';

  -- 1. Na prospecção: a escalada com as duas respostas e as regras, e nenhuma espera na hora.
  r := ml.registrar_retida(k, msg, 'revisora_reteve', '', 'fazemos sim, garanto o resultado', 'sem_promessa', 'fazemos sim, com certeza total');
  d := (r->>'detalhe')::jsonb;
  esc := (d->>'escalada')::bigint;
  ASSERT r->>'evento' = 'resposta_retida' AND r->>'espera' = '' AND (d->>'espera_em_2h')::boolean
     AND d->>'retido_antes' = 'fazemos sim, com certeza total' AND d->>'retido' = 'fazemos sim, garanto o resultado'
     AND d->>'motivo' = 'sem_promessa', 'a retida na prospecção: ' || r::text;
  ASSERT (SELECT texto_retido_antes IS NOT NULL AND retida_em IS NOT NULL AND espera_em IS NULL FROM ml.escaladas WHERE id = esc), 'a escalada';
  -- Fora da prospecção, a espera continua na hora (DEC-259).
  r := ml.registrar_retida(ko, msgo, 'revisora_reteve', '', 'tem sim, 10% hoje', 'nao_fecha', NULL);
  ASSERT r->>'espera' <> '' AND NOT ((r->>'detalhe')::jsonb->>'espera_em_2h')::boolean, 'fora da prospecção: ' || r::text;
  -- A assinatura antiga continua.
  ASSERT ml.registrar_retida(k, NULL, 'revisora_reteve', '', 'x', 'longa')->>'evento' = 'revisora_reteve', 'a de 6 argumentos';

  -- 2. O "pode" com o modo: só na retida; o responder pede a informação.
  r := ml.pedir_liberar_contato(esc, '', 'soltar');
  ASSERT (r->>'ok')::boolean AND r->>'modo' = 'soltar', 'o pedir soltar: ' || r::text;
  ASSERT ml.pedir_liberar_contato(esc, '  ', 'responder')->>'motivo' = 'sem_informacao', 'responder sem informação';
  ASSERT ml.pedir_liberar_contato(esc, 'x', 'apagar')->>'motivo' = 'modo_invalido', 'modo inválido';
  r := ml.pedir_liberar_contato(esc, 'fazemos em parceria, a reunião explica', 'responder');
  ASSERT (r->>'ok')::boolean AND r->>'orientacao' <> '', 'o pedir responder: ' || r::text;

  -- 3. A espera das 2 horas: antes das 2 horas, nada; depois, uma vez.
  ASSERT ml.esperas_das_retidas() = 0, 'antes das 2 horas';
  UPDATE ml.escaladas SET retida_em = now() - interval '3 hours' WHERE id = esc;
  n := ml.esperas_das_retidas();
  ASSERT n = 1, 'depois das 2 horas: ' || n;
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' AND estado = 'na_fila'
                   AND texto IN ('Vou confirmar essa informação e retorno em seguida.', 'Permita-me confirmar e já retorno.', 'Vou verificar com cuidado e volto a falar com você.')), 'a espera formal da AVX na fila';
  ASSERT ml.esperas_das_retidas() = 0, 'uma vez só';

  -- 4. O soltar: a última retida na fila (a espera sai da fila), e a escalada usada.
  r := ml.soltar_resposta_retida(esc);
  ASSERT (r->>'ok')::boolean AND (r->>'na_fila') IS NOT NULL, 'o soltar: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' AND estado = 'na_fila' AND texto LIKE 'fazemos sim, garanto%'
                   AND NOT palavras_do_jean), 'a última retida na fila, sem as palavras do Jean';
  ASSERT (SELECT estado = 'usada' FROM ml.escaladas WHERE id = esc), 'a escalada usada';
  ASSERT ml.soltar_resposta_retida(esc)->>'motivo' = 'ja_liberada', 'soltar de novo';

  -- 5. O responder: nunca literal; vai à Maria (o 73 chama o 21 com a mensagem da pessoa).
  EXECUTE entra INTO msg USING k, repeat('d', 64), 'e quanto tempo leva?';
  r := ml.registrar_retida(k, msg, 'revisora_reteve', '', 'leva 3 dias, garantido', 'sem_promessa', 'leva 3 dias');
  esc := ((r->>'detalhe')::jsonb->>'escalada')::bigint;
  ASSERT ml.responder_retida(esc, '   ')->>'motivo' = 'sem_informacao', 'responder vazio';
  r := ml.responder_retida(esc, 'o prazo é o do projeto, a equipe diz na reunião');
  ASSERT (r->>'ok')::boolean AND NOT (r->>'palavras_do_jean')::boolean AND (r->>'mensagem_id')::bigint = msg AND (r->>'pela_maria')::boolean, 'o responder: ' || r::text;
  ASSERT (SELECT pela_maria AND orientacao IS NOT NULL FROM ml.escaladas WHERE id = esc), 'a orientação para a Maria';
  ASSERT NOT ml.resposta_do_jean_literal(esc), 'nunca literal';
  -- 6. A espera das 2 horas não sai (0): fora da janela da missão, fora do horário do contato, contato que saiu,
  -- bloqueado, esquecido, espera já saída no dia, espera_em já gravada.
  fora := jsonb_build_object('dias', (SELECT jsonb_agg(x) FROM generate_series(1, 7) x
            WHERE x <> extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo')::int), 'inicio', '00:00', 'fim', '23:59');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (m, 'empresa', 'Estúdio Inventado', '5511934561' || '003', repeat('f', 64), 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO kz;
  EXECUTE entra INTO msgz USING kz, repeat('f', 64), 'vocês atendem em Balneário?';
  r := ml.registrar_retida(kz, msgz, 'revisora_reteve', '', 'atendemos sim, garantido', 'sem_promessa', 'atendemos sim');
  ez := ((r->>'detalhe')::jsonb->>'escalada')::bigint;
  UPDATE ml.escaladas SET retida_em = now() - interval '3 hours' WHERE id = ez;
  UPDATE ml.missoes SET janela = fora WHERE id = m;
  ASSERT ml.esperas_das_retidas() = 0, 'fora da janela da missão';
  UPDATE ml.missoes SET janela = NULL WHERE id = m;
  UPDATE ml.contatos SET horario_atendimento = fora WHERE id = kz;
  ASSERT ml.esperas_das_retidas() = 0, 'fora do horário do contato';
  UPDATE ml.contatos SET horario_atendimento = NULL WHERE id = kz;
  UPDATE ml.contatos SET estado = 'saiu' WHERE id = kz;
  ASSERT ml.esperas_das_retidas() = 0, 'o contato saiu';
  UPDATE ml.contatos SET estado = 'respondeu' WHERE id = kz;
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (repeat('f', 64));
  ASSERT ml.esperas_das_retidas() = 0, 'bloqueado';
  DELETE FROM ml.bloqueios WHERE numero_hmac = repeat('f', 64);
  UPDATE ml.contatos SET esquecido_em = now() WHERE id = kz;
  ASSERT ml.esperas_das_retidas() = 0, 'esquecido';
  UPDATE ml.contatos SET esquecido_em = NULL WHERE id = kz;
  ASSERT (SELECT espera_em IS NULL FROM ml.escaladas WHERE id = ez), 'nenhum caso marcou a espera';
  -- Já saiu uma espera hoje: nada sai, e a escalada fica marcada (não tenta de novo).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em)
  VALUES (kz, repeat('f', 64), 'saida', 'Permita-me confirmar e já retorno.', 'enviada', now());
  ASSERT ml.esperas_das_retidas() = 0, 'a espera já saiu hoje';
  ASSERT (SELECT espera_em IS NOT NULL FROM ml.escaladas WHERE id = ez), 'marcada';
  DELETE FROM ml.mensagens WHERE contato_id = kz AND direcao = 'saida';
  -- espera_em já gravada: não sai de novo.
  ASSERT ml.esperas_das_retidas() = 0, 'espera_em já gravada';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = kz AND direcao = 'saida'), 'nada na fila de quem não podia';

  -- 7. Na retida da prospecção, o "libera" também vai à Maria (nunca literal); fora dela, literal como antes.
  ASSERT NOT ml.resposta_do_jean_literal(ez), 'o libera na retida da prospecção';
  r := ml.liberar_contato(ez, 'atendemos Balneário, a equipe confirma na reunião');
  ASSERT (r->>'ok')::boolean AND NOT (r->>'palavras_do_jean')::boolean AND (r->>'mensagem_id')::bigint = msgz, 'o libera vai à Maria: ' || r::text;

  -- Outra escalada que não é retida não aceita o modo.
  r := ml.perguntar_ao_jean(ko, msgo, 'pergunta', NULL, NULL);
  IF r IS NOT NULL THEN
    ASSERT ml.pedir_liberar_contato(((r->>'detalhe')::jsonb->>'escalada')::bigint, '', 'soltar')->>'motivo' IN ('nao_e_retida', 'sem_texto'), 'a pergunta não é retida';
  END IF;
END
$t$;
ROLLBACK;
