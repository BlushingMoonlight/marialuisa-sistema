-- Teste: ela espera a pessoa terminar e responde no tempo de uma pessoa (DEC-173, DEC-344). O silêncio de 8 a 12 segundos,
-- de 15 a 20 com áudio; a resposta que não saiu dá lugar à nova (menos a que está saindo e a parte de uma que já saiu); a
-- resposta nova espera um tempo variado, as partes juntas; a fila só a manda depois desse tempo. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; m bigint; k bigint; e bigint; s1 bigint; s2 bigint; s3 bigint; v integer; h text := encode(sha256('tempo1'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao('{"objetivo":"Orçamento de teste","publico":"p","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5,6,7]}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Empresa de teste','numero','11 3456-' || '0721','numero_hmac',h,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m);
  e := (ml.receber_mensagem(h, h, false, 'Bom dia', 'texto', '{}')->>'mensagem_id')::bigint;
  -- O silêncio: só texto, de 8 a 12; com áudio no último minuto, de 15 a 20 (DEC-344).
  FOR i IN 1..30 LOOP v := ml.silencio_segundos(e); ASSERT v BETWEEN 8 AND 12, 'o silêncio do texto (DEC-344): ' || v; END LOOP;
  e := (ml.receber_mensagem(h, h, false, 'Fica 330 o total', 'audio', '{}')->>'mensagem_id')::bigint;
  FOR i IN 1..30 LOOP v := ml.silencio_segundos(e); ASSERT v BETWEEN 15 AND 20, 'o silêncio do áudio (DEC-344): ' || v; END LOOP;

  -- A resposta dela entra na fila e ganha o tempo de pessoa, as partes juntas.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k, h, 'saida', 'Obrigada', 'texto', 'na_fila') RETURNING id INTO s1;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, parte_de) VALUES (k, h, 'saida', 'E o prazo?', 'texto', 'na_fila', s1) RETURNING id INTO s2;
  ASSERT ml.dar_um_tempo(k) = 2, 'o tempo não foi para as duas partes';
  ASSERT (SELECT count(DISTINCT sai_depois_de) FROM ml.mensagens WHERE id IN (s1, s2)) = 1, 'as partes não saem juntas';
  ASSERT (SELECT sai_depois_de BETWEEN now() AND now() + interval '241 seconds' FROM ml.mensagens WHERE id = s1), 'o tempo fora de 0 a 4 minutos';
  ASSERT ml.dar_um_tempo(k) = 0, 'o tempo foi dado duas vezes';
  -- A fila não a manda antes do tempo; depois, manda.
  UPDATE ml.mensagens SET sai_depois_de = now() + interval '1 minute' WHERE id IN (s1, s2);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) f WHERE f.mensagem_id IN (s1, s2)), 'saiu antes do tempo';
  UPDATE ml.mensagens SET sai_depois_de = now() - interval '1 second', tentou_em = NULL, enviando_em = NULL, tentativas = 0 WHERE id IN (s1, s2);
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) f WHERE f.mensagem_id = s1 AND f.acao = 'enviar'), 'não saiu depois do tempo';

  -- A resposta que não saiu dá lugar à nova; a que está saindo e a parte de uma que já saiu ficam.
  UPDATE ml.mensagens SET estado = 'enviada', enviando_em = NULL WHERE id = s1;
  UPDATE ml.mensagens SET enviando_em = NULL WHERE id = s2;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k, h, 'saida', 'Qual o prazo?', 'texto', 'na_fila') RETURNING id INTO s3;
  v := ml.tirar_respostas_na_fila(k);
  ASSERT v = 1 AND (SELECT estado = 'descartada' AND motivo = 'substituida' FROM ml.mensagens WHERE id = s3), 'não tirou a que não saiu: ' || v;
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = s2) = 'na_fila', 'tirou a parte de uma que já saiu';
  -- A parte cuja primeira está saindo agora (o "digitando...") também fica.
  UPDATE ml.mensagens SET estado = 'na_fila', enviando_em = now() WHERE id = s1;
  PERFORM ml.tirar_respostas_na_fila(k);
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = s2) = 'na_fila', 'tirou a parte de uma que está saindo';
  UPDATE ml.mensagens SET estado = 'enviada', enviando_em = NULL WHERE id = s1;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviando_em) VALUES (k, h, 'saida', 'Saindo', 'texto', 'na_fila', now()) RETURNING id INTO s3;
  PERFORM ml.tirar_respostas_na_fila(k);
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = s3) = 'na_fila', 'tirou a que está saindo';
END
$t$;
ROLLBACK;
