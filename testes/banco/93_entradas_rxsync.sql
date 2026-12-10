-- Teste: as entradas do site do RXSync (sql/088; DEC-276; travas 75 e 87). Os três touch points ficam construídos e
-- desligados; desligados, nada abre; cada um ligado abre a vez dele, avisa o Jean (dizendo quantas vezes) e faz um
-- contato só, com o manual de vendas e o do negócio e sem o de prospecção; com o rxsync.retomada também, até 3; a
-- ficha iniciada abre ativa e espera 30 minutos (DEC-346); a ficha concluída para a retomada e abre as boas-vindas (uma vez, em 10 minutos,
-- sem aviso, pelo manual de clientes, nunca duas vezes); desligar no meio para; a vez que já escreveu o que pode
-- acaba. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; x record; k bigint; ret bigint; bv bigint;
  chave_rx text := encode(sha256(convert_to('chave-inventada-da-rxsync', 'UTF8')), 'hex');
  tel1 text := '5511934' || '571' || '001';
  tel2 text := '5511934' || '571' || '002';
  tel3 text := '5511934' || '571' || '003';
  h1 text := repeat('1', 64); h2 text := repeat('2', 64); h3 text := repeat('3', 64);
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  ev jsonb;
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', chave_rx, '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('negocio_rxsync', 'MANUAL DO NEGÓCIO INVENTADO', repeat('a', 40)),
    ('vendas', 'MANUAL DE VENDAS INVENTADO', repeat('a', 40)), ('prospeccao', 'MANUAL DE PROSPECÇÃO INVENTADO', repeat('a', 40))
  ON CONFLICT (papel) DO NOTHING;
  ev := jsonb_build_object('versao', 1, 'evento_id', '3b7e1c2a-9d1f-4c55-8c1e-000000000101', 'tipo', 'formulario.enviado',
          'ocorrido_em', agora, 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada', 'telefone', tel1),
          'origem', jsonb_build_object('canal', 'demonstracao', 'pagina', '/demonstracao/'),
          'consentimento', jsonb_build_object('whatsapp', true, 'texto_versao', 'v1', 'marcado_em', agora));

  -- 1. Construídos; desde o sql/093 (DEC-283) eles nascem ligados, e o teste começa com os quatro desligados.
  UPDATE ml.touch_points SET ligado = false WHERE nome IN ('rxsync.ficha', 'rxsync.mini_teste', 'rxsync.demonstracao', 'rxsync.retomada');
  ASSERT (SELECT bool_and(construido AND NOT ligado) FROM ml.touch_points WHERE nome IN ('rxsync.ficha', 'rxsync.mini_teste', 'rxsync.demonstracao')), 'construídos e desligados';
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'rxsync.chat'), 'o chat construído e desligado (DEC-284)';
  ASSERT ml.touch_point_da_retomada('rxsync', 'ficha.iniciada') = 'rxsync.ficha' AND ml.touch_point_da_retomada('rxsync', 'ficha.concluida') = 'rxsync.ficha'
         AND ml.touch_point_da_retomada('rxsync', 'formulario.enviado') = 'rxsync.demonstracao'
         AND ml.touch_point_da_retomada('rxsync', 'mini_teste.concluido') = 'rxsync.mini_teste'
         AND ml.touch_point_da_retomada('avx', 'formulario.enviado') = 'avx.ficha', 'os touch points';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.tudo';
  r := ml.api_receber_evento(chave_rx, ev, 400, h1);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas) AND NOT EXISTS (SELECT 1 FROM ml.contatos WHERE origem = 'site'), 'desligado abriu';

  -- 2. O pedido de demonstração ligado (sem a retomada): a vez abre, um contato só.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.demonstracao';
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "3b7e1c2a-9d1f-4c55-8c1e-000000000102"}', 400, h1);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '3b7e1c2a-9d1f-4c55-8c1e-000000000102') = 'retomada_aberta', 'a demonstração abriu';
  SELECT id, contato_id INTO ret, k FROM ml.retomadas WHERE gatilho = 'formulario.enviado';
  ASSERT ml.vezes_do_caso('rxsync', 'formulario.enviado') = 1, 'sem a retomada, 1 vez';
  UPDATE ml.missoes SET janela = NULL WHERE permanente AND marca = 'rxsync';
  UPDATE ml.contatos SET horario_atendimento = NULL WHERE id = k;
  -- A vez abre ativa e sai na hora pelo 93 (DEC-346); o aviso ao Jean é um só, o do lead novo, com a vez junto (DEC-285).
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(5) f WHERE f.acao IN ('aviso', 'contato')), 'o 61 ainda faz a vez do site';
  ASSERT (SELECT count(*) FROM ml.chats_a_fazer(5) c WHERE c.retomada_id = ret) = 1, 'o contato da demonstração na hora';
  ASSERT (SELECT estado = 'fim' AND passo = 1 FROM ml.retomadas WHERE id = ret), 'sem a retomada, um contato só';
  SELECT (e->>'detalhe')::jsonb AS d INTO x FROM jsonb_array_elements(ml.leads_para_avisar()) e WHERE e->>'evento' = 'lead_novo';
  ASSERT x.d->'vez'->>'gatilho' = 'formulario.enviado' AND x.d->>'marca' = 'RXSync' AND (x.d->'vez'->>'vezes')::int = 1 AND x.d->>'final' = '1001'
         AND NOT (x.d::text LIKE '%' || tel1 || '%'), 'o aviso: ' || COALESCE(x.d::text, 'nada');
  -- O contexto: a entrada, o manual de vendas e o do negócio, sem o de prospecção; é o último.
  UPDATE ml.retomadas SET estado = 'ativa', motivo = NULL, acabou_em = NULL WHERE id = ret;
  r := ml.contexto_da_retomada(ret);
  ASSERT (r->>'ok')::boolean AND (r->'retomada'->>'entrada')::boolean AND NOT (r->'retomada'->>'concierge')::boolean
         AND (r->'retomada'->>'ultimo')::boolean AND r->'retomada'->>'gatilho' = 'formulario.enviado', 'o contexto: ' || r::text;
  ASSERT strpos(r->>'manual', 'MANUAL DE VENDAS') > 0 AND strpos(r->>'manual', 'MANUAL DO NEGÓCIO') > 0
         AND strpos(r->>'manual', 'MANUAL DE PROSPECÇÃO') = 0, 'os manuais da entrada';
  -- Com o rxsync.retomada também: até 3 vezes, e a 1ª não é a última.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.retomada';
  ASSERT ml.vezes_do_caso('rxsync', 'formulario.enviado') = 3 AND ml.vezes_do_caso('rxsync', 'mini_teste.concluido') = 3
         AND ml.vezes_do_caso('rxsync', 'ficha.iniciada') = 3 AND ml.vezes_do_caso('rxsync', 'ficha.concluida') = 1, 'as vezes com a retomada';
  ASSERT NOT (ml.contexto_da_retomada(ret)->'retomada'->>'ultimo')::boolean, 'a 1ª não é a última com a retomada';
  -- Desligar a entrada no meio para, mesmo com a retomada ligada.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.demonstracao';
  PERFORM ml.retomadas_a_fazer(5);
  ASSERT (SELECT estado = 'parada' AND motivo = 'desligada' FROM ml.retomadas WHERE id = ret), 'desligar a entrada para';
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.retomada';

  -- 3. O mini teste: desligado, nada; ligado, abre na hora.
  ev := ev || jsonb_build_object('tipo', 'mini_teste.concluido', 'pessoa', jsonb_build_object('nome', 'Outra Pessoa Inventada', 'telefone', tel2));
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "3b7e1c2a-9d1f-4c55-8c1e-000000000201"}', 400, h2);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE gatilho = 'mini_teste.concluido'), 'o mini teste desligado abriu';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.mini_teste';
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "3b7e1c2a-9d1f-4c55-8c1e-000000000202"}', 400, h2);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '3b7e1c2a-9d1f-4c55-8c1e-000000000202') = 'retomada_aberta', 'o mini teste abriu';
  ASSERT (SELECT comeca_em <= now() FROM ml.retomadas WHERE gatilho = 'mini_teste.concluido'), 'o mini teste começa na hora';

  -- 4. A ficha: a iniciada abre ativa e espera 30 minutos (DEC-346); a concluída para e abre as boas-vindas.
  ev := ev || jsonb_build_object('tipo', 'ficha.iniciada', 'ref_externa', 'CLI-931', 'pessoa', jsonb_build_object('nome', 'Terceira Pessoa Inventada', 'telefone', tel3));
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.ficha';
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "3b7e1c2a-9d1f-4c55-8c1e-000000000301"}', 400, h3);
  PERFORM ml.api_trabalhar_eventos();
  SELECT id, contato_id INTO ret, k FROM ml.retomadas WHERE gatilho = 'ficha.iniciada';
  ASSERT (SELECT estado = 'ativa' AND proximo_em > now() + interval '29 minutes' FROM ml.retomadas WHERE id = ret), 'a ficha não espera 30 minutos';
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "3b7e1c2a-9d1f-4c55-8c1e-000000000302", "tipo": "ficha.concluida"}', 400, h3);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '3b7e1c2a-9d1f-4c55-8c1e-000000000302') = 'boas_vindas_abertas', 'as boas-vindas abriram';
  ASSERT (SELECT estado = 'parada' AND motivo = 'concluiu' FROM ml.retomadas WHERE id = ret), 'a ficha concluída para a retomada';
  SELECT id INTO bv FROM ml.retomadas WHERE gatilho = 'ficha.concluida';
  ASSERT (SELECT contato_id = k AND proximo_em BETWEEN now() + interval '9 minutes' AND now() + interval '11 minutes' FROM ml.retomadas WHERE id = bv), 'as boas-vindas em 10 minutos';
  ASSERT ml.prazo_do_caso('ficha.concluida') = interval '2 days', 'o prazo das boas-vindas';
  -- Sem aviso ao Jean no começo (o lead novo já avisou).
  UPDATE ml.contatos SET horario_atendimento = NULL WHERE id = k;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(5) f WHERE f.retomada_id = bv), 'as boas-vindas avisaram';
  ASSERT (SELECT estado = 'ativa' AND avisada_em IS NULL FROM ml.retomadas WHERE id = bv), 'as boas-vindas começaram sem aviso';
  UPDATE ml.retomadas SET proximo_em = now() - interval '1 minute' WHERE id = bv;
  ASSERT (SELECT count(*) FROM ml.retomadas_a_fazer(5) f WHERE f.retomada_id = bv AND f.acao = 'contato') = 1, 'o contato das boas-vindas';
  ASSERT (SELECT estado = 'fim' AND passo = 1 FROM ml.retomadas WHERE id = bv), 'as boas-vindas, uma vez só';
  -- O contexto: sem o manual de clientes, nada sai; com ele, o de clientes e o do negócio.
  UPDATE ml.retomadas SET estado = 'ativa', motivo = NULL, acabou_em = NULL WHERE id = bv;
  DELETE FROM ml.manuais WHERE papel = 'clientes_rxsync';
  ASSERT ml.contexto_da_retomada(bv)->>'motivo' = 'sem_manual', 'as boas-vindas sem o manual de clientes';
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('clientes_rxsync', 'MANUAL DE CLIENTES INVENTADO', repeat('a', 40));
  r := ml.contexto_da_retomada(bv);
  ASSERT (r->>'ok')::boolean AND (r->'retomada'->>'entrada')::boolean AND r->'retomada'->>'gatilho' = 'ficha.concluida'
         AND strpos(r->>'manual', 'MANUAL DE CLIENTES') > 0 AND strpos(r->>'manual', 'MANUAL DE VENDAS') = 0, 'o contexto das boas-vindas: ' || r::text;
  -- As boas-vindas não contam como retomada no resumo do dia nem no painel (todas as linhas são de agora).
  ASSERT (SELECT (h->>'retomadas')::int FROM jsonb_array_elements(ml.resumo_do_dia((now() AT TIME ZONE 'America/Sao_Paulo')::date)->'marcas') h
          WHERE h->>'marca' = 'rxsync') = (SELECT count(*) FROM ml.retomadas WHERE marca = 'rxsync' AND gatilho <> 'ficha.concluida'), 'o resumo';
  ASSERT (SELECT sum(v::int) FROM jsonb_array_elements(ml.totais_do_painel()->'marcas') m, jsonb_each_text(m->'retomadas_30_dias') AS t(c, v)
          WHERE m->>'marca' = 'rxsync') = (SELECT count(*) FROM ml.retomadas WHERE marca = 'rxsync' AND gatilho <> 'ficha.concluida'), 'o painel';
  -- A resposta da pessoa para as boas-vindas.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h3, 'entrada', 'oi', 'recebida');
  PERFORM ml.retomadas_a_fazer(5);
  ASSERT (SELECT estado = 'parada' AND motivo = 'respondeu' FROM ml.retomadas WHERE id = bv), 'a resposta para as boas-vindas';
  -- Uma ficha concluída nova (outro evento) não abre outras boas-vindas: uma vez por contato (e a pessoa acabou de
  -- responder, então já conversa com ela: o evento só junta a origem, DEC-315).
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "3b7e1c2a-9d1f-4c55-8c1e-000000000303", "tipo": "ficha.concluida"}', 400, h3);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '3b7e1c2a-9d1f-4c55-8c1e-000000000303') = 'ja_em_conversa', 'as boas-vindas de novo';
  ASSERT (SELECT count(*) FROM ml.retomadas WHERE gatilho = 'ficha.concluida') = 1, 'duas boas-vindas';
  -- Só o RXSync tem boas-vindas: a AVX conta uma vez e não abre (o evento nem chega, a marca recusa).
  ASSERT ml.vezes_do_caso('avx', 'ficha.concluida') = ml.vezes_do_caso('ficha.concluida'), 'as vezes da AVX';

  -- 5. A vez que já escreveu o que pode acaba: o mini teste com 3 vezes, a 1ª feita, e o rxsync.retomada desligado.
  SELECT id INTO ret FROM ml.retomadas WHERE gatilho = 'mini_teste.concluido';
  UPDATE ml.retomadas SET estado = 'ativa', passo = 1, proximo_em = now() + interval '1 day' WHERE id = ret;
  PERFORM ml.retomadas_a_fazer(5);
  ASSERT (SELECT estado = 'fim' AND motivo = 'tres_contatos' AND acabou_em IS NOT NULL FROM ml.retomadas WHERE id = ret), 'a vez feita ficou aberta';
  -- Com o rxsync.retomada ligado, a mesma vez continua (a 2ª ainda vem).
  UPDATE ml.retomadas SET estado = 'ativa', motivo = NULL, acabou_em = NULL WHERE id = ret;
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.retomada';
  PERFORM ml.retomadas_a_fazer(5);
  ASSERT (SELECT estado = 'ativa' FROM ml.retomadas WHERE id = ret), 'a 2ª vez parou';
END
$t$;
ROLLBACK;
