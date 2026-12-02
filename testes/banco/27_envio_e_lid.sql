-- Teste: o envio sem duplicata (marcado antes, o id da Evolution, o envio incerto retido) e o contato que só aparece
-- pelo LID (DEC-120). Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; e bigint; x bigint; h text := encode(sha256('env1'::bytea), 'hex');
  lid text := encode(sha256('lid:999'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Fornecedor teste','numero','11 98765-0401','numero_hmac',h,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint; k := (SELECT id FROM ml.contatos WHERE missao_id = m);
  e := (ml.receber_mensagem(h, h, false, 'Bom dia, qual o prazo?', 'texto', '{}')->>'mensagem_id')::bigint;
  x := (ml.gravar_resposta(e, k, 'O prazo é de 10 dias.', NULL, NULL, NULL, 'respondeu')->>'na_fila')::bigint;
  -- Marcada antes de ir à Evolution: a fila não a devolve de novo.
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(10, '{}') f WHERE f.mensagem_id = x AND f.acao = 'enviar'), 'a resposta não saiu da fila';
  ASSERT ml.reservar_envio(x), 'não reservou';
  ASSERT (SELECT estado = 'na_fila' AND tentou_em = 'infinity'::timestamptz FROM ml.mensagens WHERE id = x), 'não ficou reservada';
  ASSERT NOT ml.reservar_envio(x), 'reservou duas vezes';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(10, '{}') f WHERE f.mensagem_id = x), 'a fila pegou a reservada';
  -- A trava de ordem enxerga a reservada: a mensagem seguinte do mesmo contato espera.
  e := (ml.receber_mensagem(h, h, false, 'E o preço?', 'texto', '{}')->>'mensagem_id')::bigint;
  e := (ml.gravar_resposta(e, k, 'O preço eu confirmo já.', NULL, NULL, NULL, 'respondeu')->>'na_fila')::bigint;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(10, '{}') f WHERE f.mensagem_id = e AND f.acao = 'enviar'), 'a seguinte saiu junto com a reservada';
  ASSERT NOT ml.antes_de_mandar(e), 'a seguinte passou na frente da reservada';
  -- A Evolution aceitou: enviada, com o id dela e o LID do contato.
  PERFORM ml.marcar_enviada(x, 'ABC123', lid);
  ASSERT (SELECT estado = 'enviada' AND evolution_id = 'ABC123' FROM ml.mensagens WHERE id = x), 'não ficou enviada com o id';
  ASSERT (SELECT lid_hmac FROM ml.contatos WHERE id = k) = lid, 'não guardou o LID';
  -- A mensagem que chega só com o LID casa com o contato, e a saída dele vale.
  ASSERT ml.numero_pelo_lid(lid) = h, 'o LID não casou com o contato';
  ASSERT ml.numero_pelo_lid(encode(sha256('lid:outro'::bytea), 'hex')) IS NULL, 'casou um LID que não existe';
  r := ml.receber_mensagem(ml.numero_pelo_lid(lid), ml.numero_pelo_lid(lid), false, 'PARE', 'texto', '{}');
  ASSERT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = h), 'o PARE pelo LID se perdeu';
  -- Sem casar, o aviso sai uma vez por dia por LID.
  ASSERT ml.avisar_sem_numero(encode(sha256('lid:outro'::bytea), 'hex')), 'o primeiro aviso não saiu';
  ASSERT NOT ml.avisar_sem_numero(encode(sha256('lid:outro'::bytea), 'hex')), 'avisou duas vezes no mesmo dia';
  ASSERT ml.avisar_sem_numero(encode(sha256('lid:mais um'::bytea), 'hex')), 'o aviso de outro LID não saiu';

  -- Outro contato, para as falhas.
  h := encode(sha256('env2'::bytea), 'hex');
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Outro teste','numero','11 98765-0402','numero_hmac',h,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint; k := (SELECT id FROM ml.contatos WHERE missao_id = m);
  e := (ml.receber_mensagem(h, h, false, 'Oi', 'texto', '{}')->>'mensagem_id')::bigint;
  x := (ml.gravar_resposta(e, k, 'Oi, tudo bem?', NULL, NULL, NULL, 'respondeu')->>'na_fila')::bigint;
  UPDATE ml.mensagens SET tentativas = 1 WHERE id = x;
  -- A Evolution recusou com resposta: volta à fila, e a rodada de daqui a 5 minutos a pega.
  PERFORM ml.reservar_envio(x);
  ASSERT ml.falha_no_envio(x, 'ERR_BAD_REQUEST Request failed with status code 400 400') = '{"retida": false}'::jsonb, 'a recusa não voltou à fila';
  ASSERT (SELECT estado = 'na_fila' AND tentou_em <= now() FROM ml.mensagens WHERE id = x), 'a recusa não ficou na fila para a próxima rodada';
  -- Na terceira, retém.
  UPDATE ml.mensagens SET tentativas = 3 WHERE id = x;
  PERFORM ml.reservar_envio(x);
  ASSERT ml.falha_no_envio(x, 'ERR_BAD_RESPONSE Request failed with status code 500 500')->>'motivo' = 'falha_no_envio', 'a terceira não reteve';
  -- Sem resposta (o tempo acabou): fica retida como envio incerto, sem sair de novo.
  UPDATE ml.mensagens SET estado = 'na_fila', motivo = NULL, tentativas = 1 WHERE id = x;
  PERFORM ml.reservar_envio(x);
  ASSERT ml.falha_no_envio(x, 'ECONNABORTED timeout of 45000ms exceeded')->>'motivo' = 'envio_incerto', 'o tempo esgotado não virou envio incerto';
  ASSERT (SELECT estado = 'retida' AND motivo = 'envio_incerto' FROM ml.mensagens WHERE id = x), 'o envio incerto não ficou retido';
  -- Reservada há mais de 5 minutos (o 22 parou no meio): envio incerto, e o 22 avisa.
  UPDATE ml.mensagens SET estado = 'na_fila', motivo = NULL, tentou_em = 'infinity', enviando_em = now() - interval '6 minutes' WHERE id = x;
  ASSERT (SELECT count(*) FROM ml.envios_presos() p WHERE p.mensagem_id = x AND p.missao_id = m) = 1, 'a presa não virou envio incerto';
  ASSERT (SELECT motivo FROM ml.mensagens WHERE id = x) = 'envio_incerto', 'a presa sem o motivo';
  -- A reservada parada há 3 minutos não volta para a fila pela "mudar janela" (nem pela pode_reavaliar).
  UPDATE ml.mensagens SET estado = 'na_fila', motivo = NULL, tentou_em = 'infinity', enviando_em = now() - interval '3 minutes' WHERE id = x;
  ASSERT NOT ml.pode_reavaliar(x), 'a reservada pode ser reavaliada';
  PERFORM ml.mudar_janela(m, '{"inicio": "08:00", "fim": "20:00"}'::jsonb);
  ASSERT (SELECT tentou_em = 'infinity'::timestamptz FROM ml.mensagens WHERE id = x), 'a mudar janela desfez a reserva';
  -- A reservada conta como na fila para a mensagem repetida.
  UPDATE ml.mensagens SET estado = 'na_fila', motivo = NULL, tentou_em = 'infinity', enviando_em = now() WHERE id = x;
  ASSERT ml.mensagem_repetida(jsonb_build_array(jsonb_build_object('contato_id', k)), 'Oi, tudo bem?') = 'ja_na_fila', 'a reservada não contou como na fila';
  -- O 502 e o 504 (o proxy desistiu de esperar) também são envio incerto.
  UPDATE ml.mensagens SET tentou_em = now() - interval '1 hour', tentativas = 1 WHERE id = x;
  PERFORM ml.reservar_envio(x);
  ASSERT ml.falha_no_envio(x, 'ERR_BAD_RESPONSE Request failed with status code 504 504')->>'motivo' = 'envio_incerto', 'o 504 não virou envio incerto';
END
$t$;
ROLLBACK;
