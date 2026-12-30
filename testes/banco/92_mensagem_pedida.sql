-- Teste: a mensagem que o negócio pede (sql/087, DEC-274, trava 92). Desligado, nada; ligado, só o texto de um modelo do
-- arquivo oficial, só a quem já conversa com ela na marca, nunca o de alto risco nem com marcador, sem repetir o modelo
-- em 7 dias; na fila só na janela e com o contato livre; o "pare" e o touch point desligado param. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; mp bigint; k bigint; k2 bigint; p bigint; f record;
  chave_rx text := encode(sha256(convert_to('chave-inventada-do-rxsync-92', 'UTF8')), 'hex');
  tel text := '5511934' || '560' || '921'; tel2 text := '5511934' || '560' || '922';
  h text := encode(sha256('pedida92a'::bytea), 'hex'); h2 text := encode(sha256('pedida92b'::bytea), 'hex');
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  arq text := E'# Conhecimento da Maria: RXSync\n\n## A marca\n- link oficial: https://rxsync.exemplo.com.br/contratar\n\n'
    || E'## As respostas\n### Quanto custa\n- id: R-001\n- resposta: {{preco:essencial.mensal}} por mês\n\n'
    || E'## Os modelos de mensagem\n### cobranca-atrasada\n- risco: alto\n- link: https://pagamento.exemplo.com.br\n'
    || E'- texto: A mensalidade está em aberto. O link é {{link}}\n'
    || E'### indicacao-mes-ganho\n- risco: baixo\n- texto: Oi! A clínica que você indicou entrou, e o seu próximo mês fica por nossa conta.\n'
    || E'### indicacao-mes-ganho-2\n- texto: Outro texto inventado.\n'
    || E'### com-marcador\n- texto: Oi {{nome}}, tudo bem?\n';
  ev jsonb;
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', chave_rx, '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  UPDATE ml.conhecimento SET atual = false WHERE marca = 'rxsync' AND atual; INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas) VALUES ('rxsync', 'abc1292', arq, '{"essencial.mensal": 197}', 1);
  mp := ml.missao_permanente('rxsync');
  UPDATE ml.missoes SET janela = NULL WHERE id = mp;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mp, 'pessoa', 'Dona Inventada', tel, h, 'cliente', 'inventado', 'execução do contrato (teste)', 'respondeu', true, 'CLI-921', 'rxsync', 2)
  RETURNING id INTO k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mp, 'pessoa', 'Outra Inventada', tel2, h2, 'cliente', 'inventado', 'execução do contrato (teste)', 'a_contatar', true, 'CLI-922', 'rxsync', 2)
  RETURNING id INTO k2;
  -- Só o primeiro já escreveu a ela.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, texto, estado, criada_em)
  VALUES (k, h, 'entrada', 'texto', 'oi', 'recebida', now() - interval '3 days');
  ev := jsonb_build_object('versao', 1, 'evento_id', '4b7e1c2a-9d1f-4c55-8c1e-000000000921', 'tipo', 'mensagem.pedido',
          'ocorrido_em', agora, 'ref_externa', 'CLI-921', 'pessoa', jsonb_build_object('telefone', tel),
          'dados', jsonb_build_object('modelo', 'indicacao-mes-ganho'));

  -- 1. Desligado: o evento fica só com o id; nada é guardado.
  r := ml.api_receber_evento(chave_rx, ev, 400, h);
  ASSERT (r->>'codigo')::int = 202, 'o evento não entrou: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens_pedidas), 'desligado guardou o pedido';

  -- 2. Ligado: o modelo de baixo risco vai para quem já conversa com ela; o texto é o do arquivo.
  -- Sem o rxsync.conhecimento (o arquivo oficial), também desligado.
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.mensagem_pedido');
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "4b7e1c2a-9d1f-4c55-8c1e-000000000930"}', 400, h);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '4b7e1c2a-9d1f-4c55-8c1e-000000000930') = 'desligado', 'saiu sem o conhecimento';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.conhecimento';
  ASSERT (SELECT construido FROM ml.touch_points WHERE nome = 'rxsync.mensagem_pedido'), 'o touch point não ficou construído';
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "4b7e1c2a-9d1f-4c55-8c1e-000000000922"}', 400, h);
  r := ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '4b7e1c2a-9d1f-4c55-8c1e-000000000922') = 'mensagem_guardada',
    'o pedido: ' || (SELECT COALESCE(motivo, '(nada)') FROM ml.api_eventos WHERE evento_id = '4b7e1c2a-9d1f-4c55-8c1e-000000000922');
  ASSERT (r->>'mensagens_pedidas')::int = 1, 'não foi à fila: ' || r::text;
  SELECT id INTO p FROM ml.mensagens_pedidas WHERE contato_id = k;
  ASSERT (SELECT estado = 'na_fila' AND mensagem_id IS NOT NULL FROM ml.mensagens_pedidas WHERE id = p), 'o estado do pedido';
  ASSERT (SELECT texto FROM ml.mensagens WHERE id = (SELECT mensagem_id FROM ml.mensagens_pedidas WHERE id = p))
         = 'Oi! A clínica que você indicou entrou, e o seu próximo mês fica por nossa conta.', 'o texto não é o do arquivo';
  -- O 22 manda, com as conferências de sempre.
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.contato_id = k;
  ASSERT f.acao = 'enviar', 'a fila não mandou: ' || COALESCE(f.acao, '(nada)') || ' ' || COALESCE(f.motivo, '');

  -- 3. O mesmo modelo à mesma pessoa em 7 dias: repetida.
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "4b7e1c2a-9d1f-4c55-8c1e-000000000923"}', 400, h);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '4b7e1c2a-9d1f-4c55-8c1e-000000000923') = 'repetida', 'repetiu o modelo';

  -- 4. Quem nunca escreveu a ela, o de alto risco, o com marcador, o que não existe e o nome inválido: nada.
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '4b7e1c2a-9d1f-4c55-8c1e-000000000924', 'ref_externa', 'CLI-922',
         'pessoa', jsonb_build_object('telefone', tel2)), 400, h2);
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "4b7e1c2a-9d1f-4c55-8c1e-000000000925", "dados": {"modelo": "cobranca-atrasada"}}', 400, h);
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "4b7e1c2a-9d1f-4c55-8c1e-000000000926", "dados": {"modelo": "com-marcador"}}', 400, h);
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "4b7e1c2a-9d1f-4c55-8c1e-000000000927", "dados": {"modelo": "nao-existe"}}', 400, h);
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "4b7e1c2a-9d1f-4c55-8c1e-000000000928", "dados": {"modelo": "Oi, manda isto"}}', 400, h);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT array_agg(motivo ORDER BY evento_id) FROM ml.api_eventos WHERE evento_id::text BETWEEN '4b7e1c2a-9d1f-4c55-8c1e-000000000924'
            AND '4b7e1c2a-9d1f-4c55-8c1e-000000000928')
         = ARRAY['sem_conversa', 'modelo_sem_texto', 'modelo_sem_texto', 'modelo_sem_texto', 'sem_modelo'],
    'os recusados: ' || (SELECT array_agg(motivo ORDER BY evento_id)::text FROM ml.api_eventos WHERE evento_id::text BETWEEN '4b7e1c2a-9d1f-4c55-8c1e-000000000924'
            AND '4b7e1c2a-9d1f-4c55-8c1e-000000000928');
  ASSERT ml.texto_do_modelo('rxsync', 'indicacao-mes-ganho-2') = 'Outro texto inventado.', 'o modelo sem a linha de risco';
  ASSERT ml.texto_do_modelo('rxsync', 'indicacao-mes') IS NULL, 'achou o modelo pelo começo do nome';
  ASSERT ml.texto_do_modelo('avx', 'indicacao-mes-ganho') IS NULL, 'o modelo de outra marca';

  -- 5. Fora da janela, ou com algo dele na fila: espera; o "pare" e o touch point desligado param; o de 2 dias para.
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = k AND estado = 'na_fila';
  INSERT INTO ml.mensagens_pedidas (marca, contato_id, modelo) VALUES ('rxsync', k, 'indicacao-mes-ganho-2') RETURNING id INTO p;
  -- Uma janela válida que não inclui o dia de hoje.
  UPDATE ml.missoes SET janela = jsonb_build_object('faixas', jsonb_build_array(jsonb_build_object('dias',
    jsonb_build_array((extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo')::int % 7) + 1), 'inicio', '08:00', 'fim', '19:00')))
  WHERE id = mp;
  ASSERT NOT ml.dentro_da_janela((SELECT janela FROM ml.missoes WHERE id = mp), now()), 'a janela do teste inclui agora';
  PERFORM ml.mensagens_pedidas_a_enfileirar();
  ASSERT (SELECT estado FROM ml.mensagens_pedidas WHERE id = p) = 'esperando', 'saiu fora da janela';
  UPDATE ml.missoes SET janela = NULL WHERE id = mp;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, texto, estado) VALUES (k, h, 'saida', 'texto', 'outra na fila', 'na_fila');
  PERFORM ml.mensagens_pedidas_a_enfileirar();
  ASSERT (SELECT estado FROM ml.mensagens_pedidas WHERE id = p) = 'esperando', 'saiu com outra na fila';
  UPDATE ml.mensagens SET estado = 'descartada' WHERE contato_id = k AND estado = 'na_fila';
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.mensagem_pedido';
  PERFORM ml.mensagens_pedidas_a_enfileirar();
  ASSERT (SELECT estado = 'parada' AND motivo = 'desligada' FROM ml.mensagens_pedidas WHERE id = p), 'desligado não parou';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.mensagem_pedido';
  INSERT INTO ml.mensagens_pedidas (marca, contato_id, modelo) VALUES ('rxsync', k, 'indicacao-mes-ganho-2') RETURNING id INTO p;
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (h);
  PERFORM ml.mensagens_pedidas_a_enfileirar();
  ASSERT (SELECT estado = 'parada' AND motivo = 'saiu' FROM ml.mensagens_pedidas WHERE id = p), 'o "pare" não parou';
  DELETE FROM ml.bloqueios WHERE numero_hmac = h;
  INSERT INTO ml.mensagens_pedidas (marca, contato_id, modelo, recebida_em) VALUES ('rxsync', k, 'indicacao-mes-ganho-2', now() - interval '3 days') RETURNING id INTO p;
  PERFORM ml.mensagens_pedidas_a_enfileirar();
  ASSERT (SELECT estado = 'parada' AND motivo = 'prazo' FROM ml.mensagens_pedidas WHERE id = p), 'o velho não parou';

  -- O conhecimento desligado depois de guardado: para.
  INSERT INTO ml.mensagens_pedidas (marca, contato_id, modelo) VALUES ('rxsync', k, 'indicacao-mes-ganho-2') RETURNING id INTO p;
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.conhecimento';
  PERFORM ml.mensagens_pedidas_a_enfileirar();
  ASSERT (SELECT estado = 'parada' AND motivo = 'desligada' FROM ml.mensagens_pedidas WHERE id = p), 'o conhecimento desligado não parou';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.conhecimento';
  -- A lista do Jean depois de guardado: para.
  INSERT INTO ml.mensagens_pedidas (marca, contato_id, modelo) VALUES ('rxsync', k, 'indicacao-mes-ganho-2') RETURNING id INTO p;
  INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (h, '0921');
  PERFORM ml.mensagens_pedidas_a_enfileirar();
  ASSERT (SELECT estado = 'parada' AND motivo = 'saiu' FROM ml.mensagens_pedidas WHERE id = p), 'a lista do Jean não parou';
  -- E na chegada: nao_responder.
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "4b7e1c2a-9d1f-4c55-8c1e-000000000931", "dados": {"modelo": "indicacao-mes-ganho-2"}}', 400, h);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '4b7e1c2a-9d1f-4c55-8c1e-000000000931') = 'nao_responder', 'a lista do Jean na chegada';
  DELETE FROM ml.nao_responder WHERE numero_hmac = h;
  -- O evento velho.
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '4b7e1c2a-9d1f-4c55-8c1e-000000000932',
         'ocorrido_em', to_char((now() - interval '3 days') AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'dados', '{"modelo": "indicacao-mes-ganho-2"}'::jsonb), 400, h);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '4b7e1c2a-9d1f-4c55-8c1e-000000000932') IN ('evento_velho'),
    'o evento velho: ' || COALESCE((SELECT motivo FROM ml.api_eventos WHERE evento_id = '4b7e1c2a-9d1f-4c55-8c1e-000000000932'), '(recusado na porta)');
  -- O modelo repetido no arquivo e o de risco "Alto" não saem.
  UPDATE ml.conhecimento SET arquivo = arquivo || E'### indicacao-mes-ganho-2\n- texto: Outro.\n### grafia\n- risco: Alto\n- texto: Cobrança.\n' WHERE marca = 'rxsync' AND atual;
  ASSERT ml.texto_do_modelo('rxsync', 'indicacao-mes-ganho-2') IS NULL, 'o modelo repetido saiu';
  ASSERT ml.texto_do_modelo('rxsync', 'grafia') IS NULL, 'o risco "Alto" saiu';

  -- 6. O "pare" na chegada: nada é guardado.
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (h);
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "4b7e1c2a-9d1f-4c55-8c1e-000000000929", "dados": {"modelo": "indicacao-mes-ganho"}}', 400, h);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '4b7e1c2a-9d1f-4c55-8c1e-000000000929') = 'saiu', 'o "pare" na chegada';
END
$t$;
ROLLBACK;
