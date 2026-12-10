-- Teste: na volta da pausa, a resposta que esperava na fila é escrita de novo (DEC-176). A resposta escrita antes da
-- retomada volta ao 21 (reescrever), uma vez por contato; se já há uma resposta nova, a velha só sai da fila; a resposta
-- de uma missão que nunca pausou sai normal; a resposta nova responde as mensagens da pausa (o 05 não responde de novo);
-- a parte cuja primeira já saiu sai inteira; a volta do parecer também conta. Dados inventados.
BEGIN;
CREATE TEMP TABLE h AS SELECT n, encode(sha256(convert_to('pausa' || n, 'UTF8')), 'hex') AS x FROM generate_series(1, 2) n;
DO $t$
DECLARE r jsonb; m bigint; k1 bigint; k2 bigint; e bigint; s1 bigint; s2 bigint; s3 bigint; f record;
BEGIN
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao('{"objetivo":"Orçamento de teste","publico":"p","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5,6,7]}}',
        jsonb_build_array(
          jsonb_build_object('tipo','empresa','nome','Empresa A','numero','11 3456-' || '0811','numero_hmac',(SELECT x FROM h WHERE n=1),'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
          jsonb_build_object('tipo','empresa','nome','Empresa B','numero','11 3456-' || '0812','numero_hmac',(SELECT x FROM h WHERE n=2),'origem','pesquisa','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  ASSERT (SELECT retomada_em FROM ml.missoes WHERE id = m) IS NULL, 'retomada sem pausa';
  SELECT id INTO k1 FROM ml.contatos WHERE missao_id = m AND numero_hmac = (SELECT x FROM h WHERE n=1);
  SELECT id INTO k2 FROM ml.contatos WHERE missao_id = m AND numero_hmac = (SELECT x FROM h WHERE n=2);
  UPDATE ml.mensagens SET estado = 'enviada' WHERE contato_id IN (k1, k2) AND estado = 'na_fila';
  UPDATE ml.contatos SET estado = 'contatado' WHERE missao_id = m;

  -- As duas respostas ficam na fila, e o Jean pausa.
  e := (ml.receber_mensagem((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, 'fica 1500', 'texto', '{}')->>'mensagem_id')::bigint;
  s1 := (ml.gravar_resposta(e, k1, 'Certo, e o prazo?', '', NULL, NULL, 'respondeu')->>'na_fila')::bigint;
  e := (ml.receber_mensagem((SELECT x FROM h WHERE n=2), (SELECT x FROM h WHERE n=2), false, 'fica 900', 'texto', '{}')->>'mensagem_id')::bigint;
  s2 := (ml.gravar_resposta(e, k2, 'Certo, e o frete?', '', NULL, NULL, 'respondeu')->>'na_fila')::bigint;
  UPDATE ml.mensagens SET criada_em = now() - interval '2 hours', sai_depois_de = NULL WHERE id IN (s1, s2);
  UPDATE ml.missoes SET estado = 'pausada' WHERE id = m;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(10, ARRAY['', '']) fx WHERE fx.mensagem_id IN (s1, s2)), 'saiu com a missão pausada';
  -- Na pausa, o primeiro contato corrige a proposta; o Jean retoma.
  -- Como o 20 faz: a mensagem da pausa fica guardada, sem a resposta da IA, para a volta (DEC-145).
  PERFORM ml.receber_e_atender((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, 'errei', 'texto', '{}', '11 3456-' || '0811', NULL);
  PERFORM ml.receber_e_atender((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, 'fica 700', 'audio', '{}', '11 3456-' || '0811', NULL);
  e := (SELECT max(id) FROM ml.mensagens WHERE contato_id = k1 AND direcao = 'entrada');
  ASSERT (SELECT texto FROM ml.mensagens WHERE id = e) = 'fica 700', 'a mensagem da pausa não ficou guardada';
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE contato_id = k1 AND estado = 'sem_resposta_ia') = 2, 'a pausa não guardou as duas';
  UPDATE ml.mensagens SET tentou_em = NULL WHERE id IN (s1, s2);
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  ASSERT (SELECT retomada_em IS NOT NULL FROM ml.missoes WHERE id = m), 'a retomada não foi anotada';
  -- O segundo contato já ganhou uma resposta nova (a retomada do 05): a velha só sai da fila, e a nova sai.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k2, (SELECT x FROM h WHERE n=2), 'saida', 'E o frete, inclui?', 'texto', 'na_fila') RETURNING id INTO s3;
  FOR f IN SELECT * FROM ml.fila_para_enviar(10, ARRAY['', '']) LOOP
    IF f.mensagem_id = s1 THEN ASSERT f.acao = 'reescrever' AND f.entrada_id = e, 'a velha do primeiro não voltou ao 21: ' || f.acao; END IF;
    ASSERT f.mensagem_id <> s2, 'a velha do segundo saiu: ' || f.acao;
  END LOOP;
  ASSERT (SELECT estado = 'descartada' AND motivo = 'resposta_velha' FROM ml.mensagens WHERE id = s1), 'a velha do primeiro ficou na fila';
  -- O 21 (reescrever) responde à mais nova, lendo a conversa inteira: as duas da pausa saem da espera, e o 05 não
  -- responde de novo.
  PERFORM ml.gravar_resposta(e, k1, 'Certo, 700 então. E o prazo?', '700', NULL, NULL, 'proposta_recebida');
  PERFORM ml.retomar_sem_resposta_ia();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k1 AND estado = 'sem_resposta_ia'), 'o 05 ainda responderia';
  ASSERT (SELECT estado = 'descartada' AND motivo = 'substituida' FROM ml.mensagens WHERE id = s2), 'a velha do segundo ficou na fila';
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = s3) = 'na_fila', 'a nova saiu da fila sem sair';
  UPDATE ml.mensagens SET tentou_em = NULL WHERE id = s3;
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(10, ARRAY['', '']) fx WHERE fx.mensagem_id = s3 AND fx.acao = 'enviar'), 'a nova não saiu';

  -- A resposta escrita depois da retomada sai normal, sem voltar ao 21.
  UPDATE ml.mensagens SET estado = 'enviada' WHERE id = s3;
  e := (ml.receber_mensagem((SELECT x FROM h WHERE n=2), (SELECT x FROM h WHERE n=2), false, 'inclui sim', 'texto', '{}')->>'mensagem_id')::bigint;
  s3 := (ml.gravar_resposta(e, k2, 'Certo', '', NULL, NULL, 'respondeu')->>'na_fila')::bigint;
  UPDATE ml.mensagens SET sai_depois_de = NULL WHERE id = s3;
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(10, ARRAY['', '']) fx WHERE fx.mensagem_id = s3 AND fx.acao = 'enviar'), 'a resposta nova não saiu';

  -- A parte 2 de uma resposta cuja parte 1 saiu antes da pausa sai inteira na volta (DEC-173).
  UPDATE ml.mensagens SET estado = 'enviada' WHERE contato_id IN (k1, k2) AND estado = 'na_fila';
  UPDATE ml.missoes SET estado = 'pausada' WHERE id = m;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em) VALUES (k2, (SELECT x FROM h WHERE n=2), 'saida', 'Anotado', 'texto', 'enviada', now() - interval '1 hour') RETURNING id INTO s1;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, parte_de, criada_em) VALUES (k2, (SELECT x FROM h WHERE n=2), 'saida', 'E o prazo?', 'texto', 'na_fila', s1, now() - interval '1 hour') RETURNING id INTO s2;
  -- O contato não escreveu depois da parte 1 (se escrevesse, a parte 2 sairia da fila, DEC-346).
  UPDATE ml.mensagens SET criada_em = now() - interval '2 hours' WHERE contato_id = k2 AND direcao = 'entrada';
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(10, ARRAY['', '']) fx WHERE fx.mensagem_id = s2 AND fx.acao = 'enviar'), 'a parte 2 não saiu';

  -- A volta do parecer (a rodada nova) também conta como volta.
  UPDATE ml.missoes SET estado = 'parecer_pronto', retomada_em = NULL WHERE id = m;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  ASSERT (SELECT retomada_em IS NOT NULL FROM ml.missoes WHERE id = m), 'a volta do parecer não foi anotada';
  -- Um UPDATE que não muda o estado não mexe na hora.
  UPDATE ml.missoes SET retomada_em = now() - interval '1 day' WHERE id = m;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  ASSERT (SELECT retomada_em < now() - interval '23 hours' FROM ml.missoes WHERE id = m), 'mexeu na hora sem a volta';
END
$t$;
ROLLBACK;
