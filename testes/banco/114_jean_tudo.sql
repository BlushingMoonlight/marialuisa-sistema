-- Teste: o jean.tudo (sql/109; DEC-308; trava 87). Construído e ligado, nada muda; desligado, tudo do papel 1 fica na
-- fila (jean_parado), menos o recado e o agradecimento do Jean; a prospecção e os outros papéis não mudam; ligado de
-- novo, a fila anda, e a resposta escrita antes volta ao 21 para ser reescrita. Dados inventados.
BEGIN;
DO $t$
DECLARE
  hx text := encode(sha256(convert_to('jeantudo1', 'UTF8')), 'hex');
  r jsonb; m bigint; k bigint; a bigint; rec bigint; ag bigint;
BEGIN
  PERFORM ml.marcar_numero(true);
  UPDATE ml.estado_geral SET parado = false;
  ASSERT (SELECT construido AND ligado FROM ml.touch_points WHERE nome = 'jean.tudo'), 'o jean.tudo não está construído e ligado';
  ASSERT ml.touch_point_ligado('jean.tudo'), 'o jean.tudo ligado não age';

  -- Uma missão da secretária (papel 1), todos os dias, e a primeira mensagem liberada.
  r := ml.criar_missao(jsonb_build_object('objetivo','o','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Fulano Exemplo','numero','11 3456-7814','numero_hmac',hx,'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
  m := (r->>'missao_id')::bigint;
  ASSERT (SELECT COALESCE(marca, 'jean') = 'jean' AND COALESCE(papel_negocio, 1) = 1 FROM ml.missoes WHERE id = m), 'a missão não é do papel 1';
  SELECT id INTO k FROM ml.contatos WHERE missao_id = m;
  PERFORM ml.aprovar_lote((SELECT id FROM ml.lotes WHERE missao_id = m), 'aprovar');
  UPDATE ml.contatos SET estado = 'contatado' WHERE id = k;
  -- A resposta dela a quem escreveu, na fila.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k, hx, 'entrada', 'texto inventado', 'recebida', now() - interval '2 hours');
  a := ml.enfileirar_resposta(k, 'Que bom, quanto fica?', 'texto');
  ASSERT a IS NOT NULL, 'sem a resposta na fila';
  ASSERT ml.liberar_envio(a)->>'motivo' IS DISTINCT FROM 'jean_parado', 'o jean.tudo ligado segurou';

  -- Desligado: a mensagem do papel 1 fica na fila, sem ser descartada.
  r := ml.mudar_touch_point('{"acao": "desligar", "nome": "jean.tudo"}');
  ASSERT (r->>'ok')::boolean AND NOT (r->>'age_agora')::boolean, 'o desligar: ' || r::text;
  r := ml.liberar_envio(a);
  ASSERT NOT (r->>'liberar')::boolean AND r->>'motivo' = 'jean_parado', 'o papel 1 saiu com o jean.tudo desligado: ' || r::text;
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = a) = 'na_fila', 'a mensagem saiu da fila';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.mensagem_id = a AND x.acao = 'enviar'), 'a fila mandou o papel 1';
  ASSERT (SELECT p->>'estado' FROM jsonb_array_elements(ml.painel_touch_points()->'touch_points') p WHERE p->>'nome' = 'jean.tudo') = 'desligado', 'o painel';

  -- A ordem do Jean (o recado) continua saindo, como na pausa.
  r := ml.comando_criar_missao(jsonb_build_object('origem', m, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Oi, o Jean mandou avisar que amanhã ele liga.');
  ASSERT (r->>'ok')::boolean, 'o recado foi recusado: ' || r::text;
  SELECT id INTO rec FROM ml.mensagens WHERE lote_id = (r->>'lote_id')::bigint;
  ASSERT (ml.liberar_envio(rec)->>'liberar')::boolean, 'o recado do Jean ficou preso no jean.tudo';
  -- O agradecimento também; a mensagem de um lote comum (a primeira), não.
  UPDATE ml.lotes SET tipo = 'agradecimento' WHERE id = (r->>'lote_id')::bigint;
  ASSERT (ml.liberar_envio(rec)->>'liberar')::boolean, 'o agradecimento do Jean ficou preso no jean.tudo';
  UPDATE ml.lotes SET tipo = 'primeiro' WHERE id = (r->>'lote_id')::bigint;
  ASSERT ml.liberar_envio(rec)->>'motivo' = 'jean_parado', 'a mensagem de lote do papel 1 saiu com o jean.tudo desligado';

  -- Os outros papéis não passam pelo jean.tudo.
  UPDATE ml.missoes SET marca = 'rxsync', papel_negocio = 2 WHERE id = m;
  ASSERT ml.liberar_envio(a)->>'motivo' IS DISTINCT FROM 'jean_parado', 'o jean.tudo segurou a RXSync';
  -- Nem a prospecção de marca jean (o papel 4).
  UPDATE ml.missoes SET papel_negocio = 4 WHERE id = m;
  ASSERT ml.liberar_envio(a)->>'motivo' IS DISTINCT FROM 'jean_parado', 'o jean.tudo segurou a prospecção';
  UPDATE ml.missoes SET marca = 'jean', papel_negocio = 1 WHERE id = m;

  -- Ligado de novo: a fila anda, e a resposta escrita antes (a conversa pode ter andado) volta ao 21.
  UPDATE ml.mensagens SET criada_em = now() - interval '1 hour', tentou_em = NULL WHERE id = a;  -- a última rodada foi há tempo
  r := ml.mudar_touch_point('{"acao": "ligar", "nome": "jean.tudo"}');
  ASSERT (r->>'ok')::boolean AND (r->>'age_agora')::boolean, 'o ligar: ' || r::text;
  ASSERT (SELECT retomada_em > now() - interval '1 minute' FROM ml.missoes WHERE id = m), 'o religar não anotou a retomada';
  ASSERT ml.liberar_envio(a)->>'motivo' IS DISTINCT FROM 'jean_parado', 'o jean.tudo religado segurou';
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.mensagem_id = a AND x.acao = 'reescrever'),
    'a resposta de antes saiu sem reescrever';
  ASSERT (SELECT count(*) FROM ml.touch_points_registro WHERE nome = 'jean.tudo') = 2, 'o registro do desligar e do ligar';
END
$t$;
ROLLBACK;
