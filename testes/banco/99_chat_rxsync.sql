-- Teste: o chat do site do RXSync, do lado da Maria (sql/094, DEC-284; travas 1, 2, 13 e 87). O rxsync.chat fica
-- construído e desligado; desligado, nada abre (só o lead novo vai ao Jean); ligado, a vez do chat abre já, sem aviso
-- ao Jean, e para a outra vez aberta da pessoa; sai uma vez só, pela ml.chats_a_fazer, fora da janela (a
-- ml.liberar_envio libera a resposta, que não é iniciativa e leva a hora do pedido); a dúvida vai ao 21 e sai do
-- detalhe no fim; o atraso; a apresentação com a espera curta (ou a fixa) quando ela não sabe; a de 2 argumentos; a
-- resposta velha só sai da fila; o chat velho e o de outra marca não abrem; a mensagem comum espera a janela; o
-- bloqueio, o "parar tudo", o touch point desligado, a lista do não, as pausas, a entrada e a fila seguram. A janela da missão é uma que nunca é agora (os dias da
-- semana menos o de hoje), sem depender da hora do dia. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; x record; f record; mp bigint; k1 bigint; k2 bigint; k3 bigint; k5 bigint; k6 bigint; k7 bigint; ch6 bigint; ch7 bigint; dem bigint; ch1 bigint; ch3 bigint; ch5 bigint;
  v bigint; v2 bigint; v3 bigint; v4 bigint; nunca jsonb; chave_avx text := encode(sha256(convert_to('chave-inventada-da-avx-99', 'UTF8')), 'hex');
  chave_rx text := encode(sha256(convert_to('chave-inventada-do-rxsync-99', 'UTF8')), 'hex');
  tel1 text := '5511934' || '584' || '991'; tel2 text := '5511934' || '584' || '992'; tel3 text := '5511934' || '584' || '993';
  tel4 text := '5511934' || '584' || '994'; tel5 text := '5511934' || '584' || '995';
  h1 text := encode(sha256('chat99a'::bytea), 'hex'); h2 text := encode(sha256('chat99b'::bytea), 'hex');
  h3 text := encode(sha256('chat99c'::bytea), 'hex'); h4 text := encode(sha256('chat99d'::bytea), 'hex');
  h5 text := encode(sha256('chat99e'::bytea), 'hex'); h6 text := encode(sha256('chat99f'::bytea), 'hex');
  h7 text := encode(sha256('chat99g'::bytea), 'hex'); h8 text := encode(sha256('chat99h'::bytea), 'hex');
  tel6 text := '5511934' || '584' || '996'; tel7 text := '5511934' || '584' || '997'; tel8 text := '5511934' || '584' || '998';
  apres text := 'Oi, aqui é a Maria, da RXSync, sobre a sua dúvida no chat do site. ';
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  ha_30_min text := to_char((now() - interval '30 minutes') AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  ha_2_dias text := to_char((now() - interval '2 days') AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  ev jsonb;
  esperas text[] := ARRAY['vou confirmar isso e já te falo', 'deixa eu ver isso direitinho e te respondo', 'vou conferir aqui e volto a falar contigo'];
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', chave_rx, '{eventos}', 'rxsync eventos'),
    ('avx', chave_avx, '{eventos}', 'avx eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('negocio_rxsync', 'MANUAL DO NEGÓCIO INVENTADO', repeat('a', 40)),
    ('vendas', 'MANUAL DE VENDAS INVENTADO', repeat('a', 40)), ('prospeccao', 'MANUAL DE PROSPECÇÃO INVENTADO', repeat('a', 40))
  ON CONFLICT (papel) DO NOTHING;
  -- A janela da missão permanente que nunca é agora: os outros seis dias da semana.
  nunca := jsonb_build_object('dias', (SELECT jsonb_agg(d) FROM generate_series(1, 7) d
                                        WHERE d <> extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo')::int));
  mp := ml.missao_permanente('rxsync');
  UPDATE ml.missoes SET janela = nunca WHERE id = mp;
  ASSERT NOT ml.dentro_da_janela(nunca, now()), 'a janela de teste é agora';
  UPDATE ml.touch_points SET ligado = false WHERE marca = 'rxsync';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.tudo';
  ev := jsonb_build_object('versao', 1, 'evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000000991', 'tipo', 'chat.iniciado',
          'ocorrido_em', agora, 'ref_externa', 'CHAT-991', 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada do Chat', 'telefone', tel1),
          'origem', jsonb_build_object('canal', 'chat', 'pagina', '/'),
          'consentimento', jsonb_build_object('whatsapp', true, 'texto_versao', 'v1', 'marcado_em', agora),
          'dados', jsonb_build_object('duvida', 'A assistente manda lembrete no dia anterior? Meu e-mail é alguem@exemplo.com ' || repeat('a', 1200)));

  -- 1. Construído e desligado: o evento fica só com o id, nada abre, e o lead novo vai ao Jean (DEC-272), sem ela chamar.
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'rxsync.chat'), 'o chat não está construído e desligado';
  ASSERT ml.touch_point_da_retomada('rxsync', 'chat.iniciado') = 'rxsync.chat' AND ml.vezes_do_caso('rxsync', 'chat.iniciado') = 1
         AND ml.prazo_do_caso('chat.iniciado') = interval '1 day', 'o touch point, as vezes e o prazo do chat';
  r := ml.api_receber_evento(chave_rx, ev, 400, h1);
  ASSERT r->>'codigo' = '202', 'o evento: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT estado = 'guardado' AND corpo IS NULL FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000000991'), 'desligado guardou o corpo';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE gatilho = 'chat.iniciado'), 'desligado abriu';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE numero_hmac = h1), 'desligado criou o contato';
  ASSERT (SELECT count(*) = 1 AND bool_and(entrada = 'chat' AND NOT ela_chama AND frase LIKE 'A assistente manda lembrete%') FROM ml.leads_novos WHERE marca = 'rxsync'),
         'o lead novo do chat desligado';

  -- 2. Ligado. A pessoa já tinha pedido uma demonstração (a vez aberta); o chat para essa vez e abre a dele, já ativa.
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.chat', 'rxsync.demonstracao');
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000000992', 'tipo', 'formulario.enviado',
         'ref_externa', NULL, 'dados', jsonb_build_object('mensagem', 'quero ver')), 400, h1);
  PERFORM ml.api_trabalhar_eventos();
  SELECT id, contato_id INTO dem, k1 FROM ml.retomadas WHERE gatilho = 'formulario.enviado' AND marca = 'rxsync';
  ASSERT dem IS NOT NULL, 'a demonstração não abriu';
  UPDATE ml.contatos SET horario_atendimento = nunca WHERE id = k1;
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "5c7e1c2a-9d1f-4c55-8c1e-000000000993"}', 400, h1);
  ASSERT (SELECT estado = 'a_trabalhar' FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000000993'), 'ligado, não guardou inteiro';
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000000993') = 'chat_aberto', 'o chat não abriu';
  ASSERT (SELECT estado = 'parada' AND motivo = 'respondeu' FROM ml.retomadas WHERE id = dem), 'a outra vez da pessoa não parou';
  SELECT id INTO ch1 FROM ml.retomadas WHERE gatilho = 'chat.iniciado' AND contato_id = k1;
  ASSERT (SELECT estado = 'ativa' AND passo = 0 AND avisada_em IS NULL AND proximo_em <= now() FROM ml.retomadas WHERE id = ch1), 'o chat não abriu já';
  -- A dúvida, limpa: sem o e-mail, numa linha, até 1.000 letras.
  ASSERT (SELECT length(detalhe->>'duvida') <= 1000 AND detalhe->>'duvida' LIKE 'A assistente manda lembrete%' AND detalhe->>'duvida' LIKE '%[e-mail]%'
            AND detalhe->>'duvida' NOT LIKE '%@%' FROM ml.retomadas WHERE id = ch1), 'a dúvida: ' || (SELECT detalhe::text FROM ml.retomadas WHERE id = ch1);
  -- O lead novo não repete em 24 horas (a vez do chat não manda outro aviso).
  ASSERT (SELECT count(*) FROM ml.leads_novos WHERE marca = 'rxsync') = 1, 'o lead novo repetiu';

  -- 3. O 61 não avisa o Jean nem escreve a vez do chat (ela é da ml.chats_a_fazer); o chat não conta como retomada.
  FOR x IN SELECT * FROM ml.retomadas_a_fazer(5) LOOP
    ASSERT x.retomada_id IS DISTINCT FROM ch1, 'o 61 pegou o chat: ' || x.acao;
  END LOOP;
  ASSERT (SELECT estado = 'ativa' AND passo = 0 FROM ml.retomadas WHERE id = ch1), 'o 61 mexeu no chat';
  ASSERT (SELECT sum(t.n::int) FROM jsonb_array_elements(ml.totais_do_painel()->'marcas') m, jsonb_each_text(m->'retomadas_30_dias') AS t(c, n)
          WHERE m->>'marca' = 'rxsync') = (SELECT count(*) FROM ml.retomadas WHERE marca = 'rxsync' AND gatilho NOT IN ('ficha.concluida', 'chat.iniciado')), 'o painel contou o chat';

  -- 4. A vez do chat sai agora, fora da janela da missão e do horário do contato, uma vez só.
  SELECT * INTO x FROM ml.chats_a_fazer(5) c WHERE c.retomada_id = ch1;
  ASSERT x.retomada_id = ch1 AND x.missao_id = mp, 'o chat não saiu fora da janela';
  ASSERT (SELECT estado = 'fim' AND passo = 1 AND motivo = 'tres_contatos' FROM ml.retomadas WHERE id = ch1), 'a vez do chat não contou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(5) c WHERE c.retomada_id = ch1), 'o chat saiu duas vezes';
  -- O contexto do 21: o chat, a dúvida, sem atraso; o manual de vendas e o do negócio; o detalhe sem a dúvida.
  r := ml.contexto_da_retomada(ch1);
  ASSERT (r->>'ok')::boolean AND (r->'retomada'->>'chat')::boolean AND NOT (r->'retomada'->>'entrada')::boolean
         AND NOT (r->'retomada'->>'atrasado')::boolean AND (r->'retomada'->>'ultimo')::boolean
         AND r->'retomada'->>'duvida' LIKE 'A assistente manda lembrete%' AND NOT (r->'retomada'->'detalhe') ? 'duvida', 'o contexto: ' || left(r::text, 400);
  ASSERT strpos(r->>'manual', 'MANUAL DE VENDAS') > 0 AND strpos(r->>'manual', 'MANUAL DO NEGÓCIO') > 0
         AND strpos(r->>'manual', 'MANUAL DE PROSPECÇÃO') = 0, 'os manuais do chat';
  -- A gravação: a resposta na fila, sem a marca de iniciativa, com a hora do pedido; a dúvida sai do detalhe.
  r := ml.gravar_retomada(ch1, 'Oi, aqui é da RXSync. Sobre a sua dúvida do lembrete, ele sai no dia anterior.', 'respondeu');
  v := (r->>'na_fila')::bigint;
  ASSERT (r->>'ok')::boolean AND v IS NOT NULL, 'a gravação: ' || r::text;
  ASSERT (SELECT iniciativa IS NULL AND chamada_em IS NOT NULL AND chamada_em <= now() FROM ml.mensagens WHERE id = v), 'a resposta ao chat ficou como iniciativa';
  ASSERT NOT (SELECT detalhe ? 'duvida' FROM ml.retomadas WHERE id = ch1), 'a dúvida ficou no detalhe';
  ASSERT ml.sai_na_hora(v), 'a resposta ao chat não sai na hora';
  ASSERT (ml.liberar_envio(v)->>'liberar')::boolean, 'a resposta ao chat esperou a janela';
  -- A iniciativa dela, na mesma janela, espera (a janela vale para o resto).
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (mp, 'pessoa', 'Segunda Inventada', tel2, h2, 'site', 'inventado', 'legítimo interesse (teste)', 'a_contatar', true, 'rxsync', 2)
  RETURNING id INTO k2;
  v2 := ml.enfileirar_resposta(k2, 'Oi, uma retomada inventada.', 'texto');
  PERFORM ml.marcar_iniciativa(v2, 'retomada');
  ASSERT ml.liberar_envio(v2)->>'motivo' = 'fora_do_horario', 'a iniciativa saiu fora da janela';
  -- A mensagem comum sem a hora do pedido (como o lembrete), a quem não escreveu, também espera a janela.
  v4 := ml.enfileirar_resposta(k2, 'Oi, um lembrete inventado.', 'texto');
  ASSERT (SELECT iniciativa IS NULL AND chamada_em IS NULL FROM ml.mensagens WHERE id = v4) AND NOT ml.sai_na_hora(v4), 'a mensagem comum saiu na hora';
  ASSERT ml.liberar_envio(v4)->>'motivo' = 'fora_do_horario', 'a mensagem comum saiu fora da janela';
  DELETE FROM ml.mensagens WHERE contato_id = k2;
  -- A fila manda a resposta ao chat.
  UPDATE ml.mensagens SET sai_depois_de = NULL WHERE id = v;
  SELECT * INTO f FROM ml.fila_para_enviar(10, ARRAY['', '']) q WHERE q.mensagem_id = v;
  ASSERT f.acao = 'enviar', 'a fila não mandou a resposta ao chat: ' || COALESCE(f.acao, '(nada)');

  -- 5. O atraso: o chat que chega 30 minutos depois da pergunta; e, quando ela não sabe, a apresentação com a espera curta.
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000000994', 'ocorrido_em', ha_30_min,
         'ref_externa', 'CHAT-994', 'pessoa', jsonb_build_object('nome', 'Terceira Inventada', 'telefone', tel3),
         'dados', jsonb_build_object('duvida', 'Funciona com o meu sistema de agenda?')), 400, h3);
  PERFORM ml.api_trabalhar_eventos();
  SELECT id, contato_id INTO ch3, k3 FROM ml.retomadas WHERE gatilho = 'chat.iniciado' AND contato_id = (SELECT id FROM ml.contatos WHERE numero_hmac = h3);
  ASSERT ch3 IS NOT NULL, 'o chat atrasado não abriu';
  ASSERT EXISTS (SELECT 1 FROM ml.chats_a_fazer(5) c WHERE c.retomada_id = ch3), 'o chat atrasado não saiu';
  ASSERT (ml.contexto_da_retomada(ch3)->'retomada'->>'atrasado')::boolean, 'o atraso não veio';
  r := ml.gravar_retomada(ch3, 'Vou ver com a equipe.', 'precisa_do_jean');
  v3 := (r->>'na_fila')::bigint;
  ASSERT (SELECT texto LIKE apres || '%' AND lower(rtrim(substr(texto, length(apres) + 1), '.')) = ANY (esperas) AND chamada_em IS NOT NULL
          FROM ml.mensagens WHERE id = v3), 'sem a apresentação com a espera curta: ' || COALESCE((SELECT texto FROM ml.mensagens WHERE id = v3), '(nada)');
  -- Passadas 24 horas da pergunta, a resposta que não saiu só sai da fila (sem voltar ao 21).
  UPDATE ml.mensagens SET chamada_em = now() - interval '25 hours', sai_depois_de = NULL WHERE id = v3;
  FOR f IN SELECT * FROM ml.fila_para_enviar(10, ARRAY['', '']) LOOP
    ASSERT f.contato_id IS DISTINCT FROM k3, 'a resposta velha ao chat voltou ao 21 ou saiu: ' || f.acao;
  END LOOP;
  ASSERT (SELECT estado = 'descartada' AND motivo = 'chamada_velha' FROM ml.mensagens WHERE id = v3), 'a resposta velha ao chat ficou na fila';

  -- 6. O chat de mais de 1 dia não abre (o Jean já tem a dúvida pelo lead novo).
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000000995', 'ocorrido_em', ha_2_dias,
         'ref_externa', 'CHAT-995', 'pessoa', jsonb_build_object('nome', 'Quarta Inventada', 'telefone', tel4)), 400, h4);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000000995') = 'pessoa_registrada', 'o chat velho abriu';

  -- 6b. Já saiu uma espera hoje: a apresentação vai com a espera fixa, nunca nada. E a gravação de 2 argumentos.
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000000998',
         'ref_externa', 'CHAT-998', 'pessoa', jsonb_build_object('nome', 'Sexta Inventada', 'telefone', tel6)), 400, h6);
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000000999',
         'ref_externa', 'CHAT-999', 'pessoa', jsonb_build_object('nome', 'Sétima Inventada', 'telefone', tel7)), 400, h7);
  PERFORM ml.api_trabalhar_eventos();
  SELECT id, contato_id INTO ch6, k6 FROM ml.retomadas WHERE gatilho = 'chat.iniciado' AND contato_id = (SELECT id FROM ml.contatos WHERE numero_hmac = h6);
  SELECT id, contato_id INTO ch7, k7 FROM ml.retomadas WHERE gatilho = 'chat.iniciado' AND contato_id = (SELECT id FROM ml.contatos WHERE numero_hmac = h7);
  ASSERT ch6 IS NOT NULL AND ch7 IS NOT NULL, 'o sexto e o sétimo chat não abriram';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) SELECT k6, h6, 'saida', e, 'enviada' FROM unnest(esperas) e;
  ASSERT ml.espera_curta(k6) = '', 'a espera do dia não contou';
  PERFORM ml.chats_a_fazer(5);
  ASSERT (SELECT estado = 'fim' FROM ml.retomadas WHERE id = ch6) AND (SELECT estado = 'fim' FROM ml.retomadas WHERE id = ch7), 'o sexto e o sétimo não saíram';
  r := ml.gravar_retomada(ch6, 'Não sei.', 'precisa_do_jean');
  ASSERT (SELECT texto = apres || 'Vou confirmar isso e já te falo.' AND chamada_em IS NOT NULL FROM ml.mensagens WHERE id = (r->>'na_fila')::bigint),
         'sem a apresentação com a espera fixa: ' || r::text;
  r := ml.gravar_retomada(ch7, 'Sim, o lembrete sai no dia anterior.');
  ASSERT (SELECT texto = 'Sim, o lembrete sai no dia anterior.' AND chamada_em IS NOT NULL AND iniciativa IS NULL FROM ml.mensagens
          WHERE id = (r->>'na_fila')::bigint), 'a gravação de 2 argumentos no chat: ' || r::text;
  ASSERT NOT (SELECT detalhe ? 'duvida' FROM ml.retomadas WHERE id = ch7), 'a dúvida ficou com 2 argumentos';

  -- 6c. O chat.iniciado de outra marca não abre nada.
  UPDATE ml.touch_points SET ligado = true WHERE marca = 'avx';
  r := ml.api_receber_evento(chave_avx, ev || jsonb_build_object('evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000000990',
         'ref_externa', 'CHAT-990', 'pessoa', jsonb_build_object('nome', 'Oitava Inventada', 'telefone', tel8)), 400, h8);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE marca = 'avx' AND gatilho = 'chat.iniciado'), 'o chat da AVX abriu';
  UPDATE ml.touch_points SET ligado = false WHERE marca = 'avx';

  -- 7. O que segura: o "parar tudo", o touch point desligado e o bloqueio; a dúvida da vez parada sai do detalhe.
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000000996',
         'ref_externa', 'CHAT-996', 'pessoa', jsonb_build_object('nome', 'Quinta Inventada', 'telefone', tel5)), 400, h5);
  PERFORM ml.api_trabalhar_eventos();
  SELECT id, contato_id INTO ch5, k5 FROM ml.retomadas WHERE gatilho = 'chat.iniciado' AND contato_id = (SELECT id FROM ml.contatos WHERE numero_hmac = h5);
  ASSERT ch5 IS NOT NULL, 'o quinto chat não abriu';
  UPDATE ml.estado_geral SET parado = true WHERE id;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(5)), 'o parar tudo não segurou';
  UPDATE ml.estado_geral SET parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.chat';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(5)), 'o touch point desligado não segurou';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.chat';
  -- A lista do não, a missão pausada, o contato pausado, a entrada depois do chat e algo na fila seguram.
  INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (h5, '0995');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(5) c WHERE c.retomada_id = ch5), 'a lista do não não segurou';
  DELETE FROM ml.nao_responder WHERE numero_hmac = h5;
  UPDATE ml.missoes SET estado = 'pausada' WHERE id = mp;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(5) c WHERE c.retomada_id = ch5), 'a missão pausada não segurou';
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = mp;
  UPDATE ml.contatos SET pausado_em = now() WHERE id = k5;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(5) c WHERE c.retomada_id = ch5), 'o contato pausado não segurou';
  UPDATE ml.contatos SET pausado_em = NULL WHERE id = k5;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k5, h5, 'entrada', 'oi, vi no site', 'recebida');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(5) c WHERE c.retomada_id = ch5), 'a entrada depois do chat não segurou';
  DELETE FROM ml.mensagens WHERE contato_id = k5 AND direcao = 'entrada';
  v4 := ml.enfileirar_resposta(k5, 'Oi, algo inventado na fila.', 'texto');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(5) c WHERE c.retomada_id = ch5), 'algo na fila não segurou';
  DELETE FROM ml.mensagens WHERE contato_id = k5;
  ASSERT (SELECT estado = 'ativa' AND passo = 0 FROM ml.retomadas WHERE id = ch5), 'o que segura gastou a vez';
  INSERT INTO ml.bloqueios VALUES (h5);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(5) c WHERE c.retomada_id = ch5), 'o bloqueio não segurou';
  PERFORM ml.retomadas_a_fazer(5);
  ASSERT (SELECT estado = 'parada' AND motivo = 'saiu' FROM ml.retomadas WHERE id = ch5), 'o 61 não parou o chat bloqueado';
  PERFORM ml.chats_a_fazer(5);
  ASSERT NOT (SELECT detalhe ? 'duvida' FROM ml.retomadas WHERE id = ch5), 'a dúvida da vez parada ficou';
  -- Bloqueado depois do chat: o evento novo da mesma pessoa nem entra.
  r := ml.api_receber_evento(chave_rx, ev || jsonb_build_object('evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000000997',
         'ref_externa', 'CHAT-997', 'pessoa', jsonb_build_object('nome', 'Quinta Inventada', 'telefone', tel5)), 400, h5);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000000997') = 'saiu', 'o bloqueado abriu outro chat';
END
$t$;
ROLLBACK;
