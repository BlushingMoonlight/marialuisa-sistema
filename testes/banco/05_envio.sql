-- Teste: a liberação de cada envio (travas 1, 2, 7, 12, 13 e 28) e o encerramento com o agradecimento. Dados inventados.
BEGIN;
DO $t$
DECLARE
  hx text := encode(sha256(convert_to('envio1', 'UTF8')), 'hex');
  r jsonb; m bigint; k bigint; l bigint; msg bigint; msg2 bigint;
BEGIN
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":true,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','E','numero','11 3456-7896','numero_hmac',hx,'origem','pesquisa','origem_detalhe','s','base_legal','b')));
  m := (r->>'missao_id')::bigint; l := (r->>'lote_id')::bigint;
  SELECT id INTO k FROM ml.contatos WHERE missao_id = m;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado) VALUES (k, hx, l, 'saida', 'Oi', 'na_fila') RETURNING id INTO msg;
  -- O número nasce fora do ar (DEC-073): nada sai.
  ASSERT ml.liberar_envio(msg)->>'motivo' = 'numero_fora', 'saiu com o número fora';
  PERFORM ml.marcar_numero(true);
  -- Lote não liberado (aprovar antes).
  ASSERT ml.liberar_envio(msg)->>'motivo' = 'lote_nao_liberado', 'saiu sem o lote aprovado';
  PERFORM ml.aprovar_lote((SELECT codigo FROM ml.lotes WHERE id = l), 'aprovar');
  ASSERT (ml.liberar_envio(msg)->>'liberar')::boolean, 'não saiu com tudo certo';
  -- Parar tudo.
  PERFORM ml.parar_tudo(true);
  ASSERT ml.liberar_envio(msg)->>'motivo' = 'parar_tudo', 'saiu com o parar tudo';
  ASSERT NOT ml.pode_confirmar_saida(), 'confirmação do opt-out com o parar tudo';
  PERFORM ml.parar_tudo(false);
  -- Fora do horário do contato.
  UPDATE ml.contatos SET horario_atendimento = jsonb_build_object('dias', jsonb_build_array(((extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo')::int) % 7) + 1)) WHERE id = k;
  ASSERT ml.liberar_envio(msg)->>'motivo' = 'fora_do_horario', 'saiu fora do horário do contato';
  UPDATE ml.contatos SET horario_atendimento = NULL WHERE id = k;
  -- Pausa: fica na fila.
  PERFORM ml.encerrar_missao(m, 'pausar', false, NULL);
  ASSERT ml.liberar_envio(msg)->>'motivo' = 'missao_pausada', 'saiu com a missão pausada';
  PERFORM ml.encerrar_missao(m, 'retomar', false, NULL);
  -- Na lista dos que ela não responde: descarta.
  INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (hx, '7896');
  ASSERT ml.liberar_envio(msg)->>'motivo' = 'nao_responder', 'saiu para número da lista';
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = msg) = 'descartada', 'não descartou';
  DELETE FROM ml.nao_responder;
  -- Encerrar com agradecimento: o resto da fila é descartado, o agradecimento sai, os contatos ficam inativos depois.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado) VALUES (k, hx, l, 'saida', 'outra', 'na_fila') RETURNING id INTO msg;
  UPDATE ml.contatos SET estado = 'respondeu' WHERE id = k;
  r := ml.encerrar_missao(m, 'encerrar', true, NULL);
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = msg) = 'descartada', 'fila não descartada ao encerrar';
  ASSERT r->'agradecer_a' @> to_jsonb(k), 'contato que respondeu fora do agradecimento';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado) VALUES (k, hx, (r->>'lote_agradecimento')::bigint, 'saida', 'Obrigada', 'na_fila') RETURNING id INTO msg2;
  ASSERT (SELECT ativo FROM ml.contatos WHERE id = k), 'contato inativo antes do agradecimento sair';
  ASSERT (ml.liberar_envio(msg2)->>'liberar')::boolean, 'o agradecimento não saiu';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = msg2;
  PERFORM ml.fechar_encerradas();
  ASSERT NOT (SELECT ativo FROM ml.contatos WHERE id = k), 'contato continuou ativo depois do agradecimento';
END
$t$;
ROLLBACK;
