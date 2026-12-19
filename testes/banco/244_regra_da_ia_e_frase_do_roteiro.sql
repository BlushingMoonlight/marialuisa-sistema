-- Dados inventados. Teste do sql/244: a regra nao_nega_ser_ia sem o falso positivo da apresentação (DEC-490) e a frase
-- do roteiro depois da segunda retenção da Revisora na prospecção (DEC-491, trava 143).
BEGIN;
DO $t$
DECLARE r jsonb; d jsonb; m bigint; k bigint; k2 bigint; msg bigint; esc bigint; rot bigint; t text;
  entra CONSTANT text := 'INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES ($1, $2, ''entrada'', $3, ''recebida'') RETURNING id';
BEGIN
  -- 1. A regra: diz o que é negar e o que não é; continua dura, e o limite fixo continua no texto.
  SELECT texto INTO t FROM ml.revisora_regras WHERE regra = 'nao_nega_ser_ia' AND tipo = 'dura' AND ativa;
  ASSERT t LIKE '%assistente virtual, uma IA%' AND t LIKE '%pelo nome e pela marca%' AND t LIKE '%não é negar%'
     AND t LIKE '%quando não perguntaram%' AND t LIKE '%desconversar%' AND t NOT LIKE '%nem toca%'
     AND t NOT LIKE '%alguém da equipe%', 'o texto da regra: ' || COALESCE(t, '(nenhum)');
  ASSERT (SELECT ml.regras_do_juiz()->'duras') ? 'nao_nega_ser_ia', 'a regra continua dura no juiz';

  -- 2. O momento, por palavras fixas; na dúvida, nada.
  ASSERT ml.momento_da_mensagem('Como posso lhe ajudar?') = 'cumprimento', 'o caso de 17/12';
  ASSERT ml.momento_da_mensagem('Oi, boa tarde!') = 'cumprimento', 'só o cumprimento';
  ASSERT ml.momento_da_mensagem('Pois não?') = 'cumprimento', 'pois não';
  ASSERT ml.momento_da_mensagem('Oi, quanto custa?') IS NULL, 'o cumprimento com pergunta não é só cumprimento';
  ASSERT ml.momento_da_mensagem('Não sou eu que vejo isso') = 'nao_e_comigo', 'não é comigo';
  ASSERT ml.momento_da_mensagem('isso é com o dono') = 'nao_e_comigo', 'é com o dono';
  ASSERT ml.momento_da_mensagem('isso é com o dono, fala no 4899' || '9990000') IS NULL, 'com o número é a indicação';
  -- O número formatado (o traço, o espaço, os parênteses, o ponto) também é a indicação.
  ASSERT ml.momento_da_mensagem('Isso é com o dono, o número dele é 47 9999' || '9-0000') IS NULL, 'o número com traço';
  ASSERT ml.momento_da_mensagem('isso é com o dono: (47) 9999' || '9 0000') IS NULL, 'o número com parênteses e espaço';
  ASSERT ml.momento_da_mensagem('não sou o responsável, liga no 47 9 9999 ' || '0000') IS NULL, 'o número com espaços';
  ASSERT ml.momento_da_mensagem('não sou eu que cuido disso, fala no 47.9999' || '9.0000') IS NULL, 'o número com pontos';
  -- A recusa junto não é o "não é comigo".
  ASSERT ml.momento_da_mensagem('Não sou o responsável, não temos interesse') IS NULL, 'não temos interesse';
  ASSERT ml.momento_da_mensagem('não sou o responsável e não quero mais mensagem') IS NULL, 'não quero';
  ASSERT ml.momento_da_mensagem('não é comigo, não precisamos disso') IS NULL, 'não precisamos';
  ASSERT ml.momento_da_mensagem('não é comigo, para de mandar mensagem') IS NULL, 'para de mandar';
  ASSERT ml.momento_da_mensagem('não é comigo, me remove da lista') IS NULL, 'remove';
  -- A pessoa que pede o número não é o robô.
  ASSERT ml.momento_da_mensagem('Me envie o número de vocês que eu passo pro dono') IS NULL, 'envie o número';
  ASSERT ml.momento_da_mensagem('Envie o número da opção desejada') = 'robo', 'envie com a opção';
  ASSERT ml.momento_da_mensagem('Digite o número correspondente ao setor') = 'robo', 'o número correspondente';
  ASSERT ml.momento_da_mensagem('Digite 1 para agendar, 2 para falar com a recepção') = 'robo', 'o menu';
  ASSERT ml.momento_da_mensagem('Informe nome completo, data de nascimento e convênio') = 'robo', 'o formulário';
  ASSERT ml.momento_da_mensagem('vocês fazem projeto junto com o arquiteto?') IS NULL, 'a pergunta comum';
  ASSERT ml.momento_da_mensagem(NULL) IS NULL AND ml.momento_da_mensagem('') IS NULL, 'vazio';

  -- 3. As frases por momento só da lista fechada.
  ASSERT ml.frases_por_momento_validas('{"cumprimento": "x"}') AND ml.frases_por_momento_validas(NULL), 'válidas';
  ASSERT NOT ml.frases_por_momento_validas('{"qualquer": "x"}') AND NOT ml.frases_por_momento_validas('{"robo": ""}')
     AND NOT ml.frases_por_momento_validas('["x"]'), 'inválidas';

  -- O cenário: a prospecção da RXSync, com o roteiro sem frases (os de hoje).
  PERFORM ml.marcar_numero(true);
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a) VALUES ('rxsync', 'clínicas de teste 244', 1, 'Oi, tudo bem? Como vocês atendem o WhatsApp à noite?') RETURNING id INTO rot;
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, roteiro_id)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', true, rot) RETURNING id INTO m;
  UPDATE ml.missoes SET janela = NULL WHERE id = m;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (m, 'empresa', 'Clínica Inventada', '5511934562' || '441', repeat('a', 64), 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO k;
  UPDATE ml.contatos SET marca = 'rxsync' WHERE id = k;
  EXECUTE entra INTO msg USING k, repeat('a', 64), 'Como posso lhe ajudar?';

  -- 4. Sem frases no roteiro: como a seção 6.1 (a espera de 2 horas, nada na fila).
  r := ml.registrar_retida(k, msg, 'revisora_reteve', '', 'Aqui é a Maria, da RXSync. Posso explicar?', 'uma_pergunta', 'Aqui é a Maria. Tudo bem? Posso explicar?');
  d := (r->>'detalhe')::jsonb;
  ASSERT (d->>'espera_em_2h')::boolean AND d->>'frase_roteiro' = '', 'sem frases, a 6.1: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida'), 'nada na fila';
  UPDATE ml.escaladas SET estado = 'fechada' WHERE contato_id = k;

  -- 5. A versão nova pelo trocar_briefing, com as frases (só da lista fechada).
  ASSERT ml.trocar_briefing(m, '{"roteiro": {"frases_por_momento": {"outro": "x"}}}')->>'motivo' = 'frases_invalidas', 'momento fora da lista';
  ASSERT ml.trocar_briefing(m, '{"roteiro": {"frases_por_momento": {"cumprimento": 12}}}')->>'motivo' = 'frases_invalidas', 'o número não é texto';
  ASSERT ml.trocar_briefing(m, '{"roteiro": {"frases_por_momento": {"robo": ["x"]}}}')->>'motivo' = 'frases_invalidas', 'a lista não é texto';
  ASSERT ml.trocar_briefing(m, '{"roteiro": {"frases_por_momento": {"robo": null}}}')->>'motivo' = 'frases_invalidas', 'o nulo não é texto';
  ASSERT ml.trocar_briefing(m, '{"roteiro": {"frases_por_momento": ["x"]}}')->>'motivo' = 'frases_invalidas', 'a lista no lugar do objeto';
  r := ml.trocar_briefing(m, jsonb_build_object('roteiro', jsonb_build_object('frases_por_momento', jsonb_build_object(
         'cumprimento', 'Como vocês atendem o WhatsApp à noite?',
         'nao_e_comigo', 'Com quem eu falo sobre isso, e qual o melhor horário?'))));
  ASSERT (r->>'ok')::boolean AND (r->>'roteiro_id')::bigint <> rot, 'a versão nova: ' || r::text;
  ASSERT (SELECT frases_por_momento->>'nao_e_comigo' FROM ml.roteiros WHERE id = (r->>'roteiro_id')::bigint) LIKE 'Com quem eu falo%', 'as frases na versão';
  -- Trocar só o "quando chamar" mantém as frases.
  r := ml.trocar_briefing(m, '{"roteiro": {"quando_chamar": "Quando pedir uma conversa."}}');
  ASSERT (SELECT frases_por_momento ? 'cumprimento' FROM ml.roteiros WHERE id = (r->>'roteiro_id')::bigint), 'as frases continuam';

  -- 6. Com a frase: sai como está escrita, a escalada fica respondida, e o aviso diz o que saiu.
  EXECUTE entra INTO msg USING k, repeat('a', 64), 'Boa tarde';
  r := ml.registrar_retida(k, msg, 'revisora_reteve', '', 'Boa tarde! Somos a RXSync. Posso explicar?', 'uma_pergunta', 'Boa tarde! Aqui é a Maria. Posso explicar?');
  d := (r->>'detalhe')::jsonb; esc := (d->>'escalada')::bigint;
  ASSERT d->>'frase_roteiro' = 'Como vocês atendem o WhatsApp à noite?' AND d->>'momento' = 'cumprimento'
     AND NOT (d->>'espera_em_2h')::boolean, 'a frase do roteiro: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' AND estado = 'na_fila'
                   AND texto = 'Como vocês atendem o WhatsApp à noite?'), 'a frase na fila, como está';
  ASSERT (SELECT estado = 'usada' AND frase_roteiro_em IS NOT NULL FROM ml.escaladas WHERE id = esc), 'a escalada respondida pela frase';
  UPDATE ml.escaladas SET retida_em = now() - interval '3 hours' WHERE id = esc;
  ASSERT ml.esperas_das_retidas() = 0, 'a espera das 2 horas não sai';
  -- 6b. O 22 segura a frase (a conferência de saída): a escalada volta a esperar o Jean, e a espera das 2 horas sai.
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'teste' WHERE contato_id = k AND direcao = 'saida' AND estado = 'na_fila';
  ASSERT (SELECT estado = 'esperando' AND frase_roteiro_em IS NULL AND usada_em IS NULL AND espera_em IS NULL FROM ml.escaladas WHERE id = esc),
    'a escalada volta a esperar: ' || (SELECT row_to_json(e)::text FROM ml.escaladas e WHERE id = esc);
  ASSERT ml.esperas_das_retidas() = 1, 'a espera das 2 horas sai';
  ASSERT (SELECT espera_em IS NOT NULL FROM ml.escaladas WHERE id = esc), 'a espera marcada';
  -- A marca da frase fica: ela não volta a ser tentada a esse contato.
  ASSERT EXISTS (SELECT 1 FROM ml.frases_do_roteiro_saidas WHERE escalada_id = esc), 'a marca fica';
  UPDATE ml.escaladas SET estado = 'fechada' WHERE id = esc;
  DELETE FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida';

  -- 7. No máximo uma por conversa por dia (outro momento, no mesmo dia: nada).
  EXECUTE entra INTO msg USING k, repeat('a', 64), 'Não sou eu que vejo isso';
  r := ml.registrar_retida(k, msg, 'revisora_reteve', '', 'Entendi! Somos a RXSync. Com quem falo?', 'uma_pergunta', 'Entendi, tudo bem? Com quem falo?');
  ASSERT ((r->>'detalhe')::jsonb->>'frase_roteiro') = '', 'uma por dia: ' || r::text;
  UPDATE ml.escaladas SET estado = 'fechada' WHERE contato_id = k AND estado = 'esperando';
  -- No dia seguinte, outro momento sai; a mesma frase, nunca de novo.
  UPDATE ml.frases_do_roteiro_saidas SET em = now() - interval '1 day' WHERE contato_id = k;
  EXECUTE entra INTO msg USING k, repeat('a', 64), 'Oi';
  r := ml.registrar_retida(k, msg, 'revisora_reteve', '', 'Oi! Somos a RXSync. Posso explicar?', 'uma_pergunta', 'Oi, tudo bem? Posso explicar?');
  ASSERT ((r->>'detalhe')::jsonb->>'frase_roteiro') = '', 'a mesma frase nunca duas vezes: ' || r::text;
  UPDATE ml.escaladas SET estado = 'fechada' WHERE contato_id = k AND estado = 'esperando';
  EXECUTE entra INTO msg USING k, repeat('a', 64), 'isso é com o dono';
  r := ml.registrar_retida(k, msg, 'revisora_reteve', '', 'Certo! Somos a RXSync. Com quem falo e quando?', 'uma_pergunta', 'Certo, tudo bem? Com quem falo?');
  ASSERT ((r->>'detalhe')::jsonb->>'momento') = 'nao_e_comigo', 'outro momento no outro dia: ' || r::text;
  UPDATE ml.escaladas SET estado = 'fechada' WHERE contato_id = k AND estado = 'esperando';

  -- 8. Nada sai: sem a primeira resposta (não é a segunda retenção), a mensagem que não é a última, o contato que saiu,
  -- fora da janela, o código do 22 (saida_retida) e fora da prospecção.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (m, 'empresa', 'Consultório Inventado', '5511934562' || '442', repeat('b', 64), 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO k2;
  UPDATE ml.contatos SET marca = 'rxsync' WHERE id = k2;
  EXECUTE entra INTO msg USING k2, repeat('b', 64), 'Oi';
  ASSERT ((ml.registrar_retida(k2, msg, 'revisora_reteve', '', 'Oi! Posso explicar?', 'uma_pergunta', NULL)->>'detalhe')::jsonb->>'frase_roteiro') = '', 'sem a segunda';
  UPDATE ml.escaladas SET estado = 'fechada' WHERE contato_id = k2 AND estado = 'esperando';
  ASSERT ((ml.registrar_retida(k2, msg, 'saida_retida', 'marcador', 'Oi! Posso explicar?', 'marcador', 'Oi, tudo bem?')->>'detalhe')) NOT LIKE '%"momento": "cumprimento"%', 'o 22 não';
  UPDATE ml.escaladas SET estado = 'fechada' WHERE contato_id = k2 AND estado = 'esperando';
  UPDATE ml.contatos SET estado = 'saiu' WHERE id = k2;
  ASSERT ml.frase_do_roteiro_na_retida(k2, msg, 0) IS NULL, 'quem saiu';
  UPDATE ml.contatos SET estado = 'respondeu' WHERE id = k2;
  UPDATE ml.missoes SET janela = jsonb_build_object('dias', (SELECT jsonb_agg(x) FROM generate_series(1, 7) x
            WHERE x <> extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo')::int), 'inicio', '00:00', 'fim', '23:59') WHERE id = m;
  ASSERT ml.frase_do_roteiro_na_retida(k2, msg, 0) IS NULL, 'fora da janela';
  UPDATE ml.missoes SET janela = NULL WHERE id = m;
  EXECUTE entra USING k2, repeat('b', 64), 'alô?';
  ASSERT ml.frase_do_roteiro_na_retida(k2, msg, 0) IS NULL, 'a mensagem não é a última';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k2 AND direcao = 'saida'), 'nada na fila do segundo';

  -- 9. A lista "Números que ela não responde", antes de tudo.
  EXECUTE entra INTO msg USING k2, repeat('b', 64), 'Oi';
  INSERT INTO ml.nao_responder (numero_hmac, final_numero, rotulo) VALUES (repeat('b', 64), '0442', 'teste');
  ASSERT ml.frase_do_roteiro_na_retida(k2, msg, 0) IS NULL, 'a lista "não responde"';
  DELETE FROM ml.nao_responder WHERE numero_hmac = repeat('b', 64);

  -- 10. A mesma frase já marcada por outra retida (a corrida): ON CONFLICT DO NOTHING, nada na fila, sem erro.
  INSERT INTO ml.frases_do_roteiro_saidas (contato_id, roteiro_id, momento, frase_hash, em)
  VALUES (k2, rot, 'cumprimento', md5('Como vocês atendem o WhatsApp à noite?'), now() - interval '2 days');
  ASSERT ml.frase_do_roteiro_na_retida(k2, msg, 0) IS NULL, 'a frase já marcada';
  DELETE FROM ml.frases_do_roteiro_saidas WHERE contato_id = k2;

  -- 11. O 22 descarta a frase: a escalada também volta a esperar.
  r := ml.registrar_retida(k2, msg, 'revisora_reteve', '', 'Oi! Somos a RXSync. Posso explicar?', 'uma_pergunta', 'Oi, tudo bem? Posso explicar?');
  d := (r->>'detalhe')::jsonb; esc := (d->>'escalada')::bigint;
  ASSERT d->>'momento' = 'cumprimento', 'a frase ao segundo: ' || r::text;
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'teste' WHERE contato_id = k2 AND direcao = 'saida' AND estado = 'na_fila';
  ASSERT (SELECT estado = 'esperando' FROM ml.escaladas WHERE id = esc), 'descartada: a escalada volta a esperar';
  -- A frase que saiu não mexe na escalada.
  UPDATE ml.escaladas SET estado = 'fechada' WHERE id = esc;
END
$t$;
ROLLBACK;
