-- Teste: na volta da pausa, a resposta que esperava na fila é escrita de novo (DEC-176). A resposta escrita antes da
-- retomada volta ao 21 (reescrever), uma vez por contato; se já há uma resposta nova, a velha só sai da fila; a resposta
-- de uma missão que nunca pausou sai normal. Dados inventados.
BEGIN;
CREATE TEMP TABLE h AS SELECT n, encode(sha256(convert_to('pausa' || n, 'UTF8')), 'hex') AS x FROM generate_series(1, 2) n;
DO $t$
DECLARE r jsonb; m bigint; k1 bigint; k2 bigint; e bigint; s1 bigint; s2 bigint; s3 bigint; f record;
BEGIN
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao('{"objetivo":"Orçamento de teste","publico":"p","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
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
  PERFORM ml.receber_mensagem((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, 'errei, fica 700', 'texto', '{}');
  e := (SELECT max(id) FROM ml.mensagens WHERE contato_id = k1 AND direcao = 'entrada');
  ASSERT (SELECT texto FROM ml.mensagens WHERE id = e) = 'errei, fica 700', 'a mensagem da pausa não ficou guardada';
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
END
$t$;
ROLLBACK;
