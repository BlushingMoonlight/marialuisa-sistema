-- Dados inventados. Teste da trava 147 (sql/255, DEC-504, DEC-506): a conversa do site da AVX ligada ao contato da marca
-- AVX só pelo motor, a partir do evento que ela gerou; nada vai a ml.mensagens; em 24 horas saem o mordomo, o retrato da
-- casa, os contextos antigos e os hashes; sem vínculo, sai em 24 horas (até 3 dias com o evento na fila do motor); a
-- ligada sai com o prazo de 6 meses e com o esquecer; o 21, o 17 e o 18 leem só a mais recente, sem o contato, só na
-- AVX; o "não me chamem" no chat depois do contato segura o contato, sem o bloqueio da trava 1.
BEGIN;
DO $t$
DECLARE
  r jsonb; cv uuid; cv2 uuid; cv3 uuid; cv4 uuid; k bigint; k3 bigint; kr bigint; n_msg bigint; v jsonb; ok boolean;
  h text[] := ARRAY(SELECT encode(sha256(convert_to('chat255-' || g, 'UTF8')), 'hex') FROM generate_series(1, 12) g);
  tel1 text := '5548934' || '255' || '001';
  tel3 text := '5548934' || '255' || '003';
  tel4 text := '5548934' || '255' || '004';
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('negocio_avx', 'MANUAL DO NEGÓCIO INVENTADO', repeat('a', 40))
  ON CONFLICT (papel) DO NOTHING;
  -- Ligados à mão só para o teste; no banco de verdade o avx.chat_site continua desligado.
  UPDATE ml.touch_points SET ligado = true, construido = true
  WHERE nome IN ('avx.chat_site', 'avx.mordomo_demo', 'avx.tudo', 'avx.site', 'avx.ficha');

  -- 1. A conversa com contato: a pessoa, a Maria, o mordomo (com o retrato da casa) e o simulador.
  r := ml.chat_site_mensagem(NULL, 'maria', 'Quero automatizar a sala', '{"ambientes": ["sala"]}', h[1]);
  cv := (r->>'conversa')::uuid;
  PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'maria', 'Que bom. Qual o seu contato?', NULL, NULL, NULL, 0);
  r := ml.chat_site_mensagem(cv, 'mordomo', 'acende a luz', '{"comodos": [{"id": "sala"}], "cenas": []}', h[1]);
  PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'mordomo', 'Pronto.', '[{"tipo":"luz","comodo":"sala","valor":80}]', '{sala}', '{}', 0);
  r := ml.chat_site_mensagem(cv, 'maria', 'Meu número é ' || tel1, '{"ambientes": ["sala", "quarto"]}', h[1]);
  PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'maria', 'Obrigada. A equipe da AVX vai falar com você.', NULL, NULL, NULL, 0);
  r := ml.chat_site_contato(cv, tel1, NULL, h[2], h[3], '2026-12-v9');
  ASSERT r->>'resultado' = 'ok', 'o contato não virou evento: ' || r::text;
  ASSERT (SELECT estado FROM ml.api_eventos WHERE evento_id = (r->>'evento_id')::uuid) = 'a_trabalhar', 'o evento não está na fila do motor';

  -- 2. Só o motor liga (trava 147): gravar o vínculo por fora é recusado.
  kr := ml.missao_permanente('avx');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (kr, 'pessoa', 'Pessoa Inventada', '5548934255009', h[9], 'site', 'teste', 'teste', 'a_contatar', false, 'avx', 3) RETURNING id INTO kr;
  BEGIN
    UPDATE ml.chat_site_conversas SET contato_id = kr, ligada_em = now() WHERE id = cv;
    ok := false;
  EXCEPTION WHEN others THEN ok := true;
  END;
  ASSERT ok, 'o vínculo foi gravado fora do motor';

  -- 3. Antes do motor: a limpeza de 24 horas espera o evento na fila (até 3 dias), já sem os hashes.
  UPDATE ml.chat_site_conversas SET ultima_em = now() - interval '25 hours' WHERE id = cv;
  PERFORM ml.chat_site_limpar();
  ASSERT EXISTS (SELECT 1 FROM ml.chat_site_conversas WHERE id = cv AND endereco_hash IS NULL AND contato_hash IS NULL AND enxuta_em IS NOT NULL),
    'a conversa com o evento na fila saiu ou ficou com os hashes';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chat_site_mensagens WHERE conversa_id = cv AND quem = 'mordomo'), 'o mordomo ficou';
  ASSERT (SELECT count(*) FROM ml.chat_site_mensagens WHERE conversa_id = cv AND contexto IS NOT NULL) = 1
     AND (SELECT contexto FROM ml.chat_site_mensagens WHERE conversa_id = cv AND contexto IS NOT NULL) = '{"ambientes": ["sala", "quarto"]}'::jsonb,
    'ficou outro contexto além do último do simulador';
  UPDATE ml.chat_site_conversas SET ultima_em = now() - interval '4 days' WHERE id = cv;
  SELECT count(*) INTO n_msg FROM ml.mensagens;

  -- 4. O motor liga a conversa ao contato da AVX, na mesma rodada do evento, e nada entra em ml.mensagens.
  PERFORM ml.api_trabalhar_eventos();
  SELECT id INTO k FROM ml.contatos WHERE numero_hmac = h[2] AND marca = 'avx';
  ASSERT k IS NOT NULL, 'o evento não virou contato';
  ASSERT (SELECT contato_id FROM ml.chat_site_conversas WHERE id = cv) = k, 'o motor não ligou a conversa';
  ASSERT (SELECT count(*) FROM ml.mensagens) = n_msg, 'a conversa do site entrou em ml.mensagens';
  ASSERT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k AND gatilho = 'formulario.enviado'), 'a resposta uma vez da ficha mudou';
  -- Ligada, a de 4 dias não sai na limpeza de 24 horas.
  PERFORM ml.chat_site_limpar();
  ASSERT EXISTS (SELECT 1 FROM ml.chat_site_conversas WHERE id = cv), 'a ligada saiu nas 24 horas';

  -- 5. Quem lê: só a mais recente, sem o contato, com o último contexto do simulador, só na AVX.
  v := ml.chat_site_da_conversa(k);
  ASSERT jsonb_array_length(v->'turnos') = 5, 'os turnos (o texto da pessoa ao mordomo fica, a fala dele sai): ' || v::text;
  ASSERT v::text !~ '934255' AND v::text LIKE '%[contato recebido]%', 'o contato foi à leitura: ' || v::text;
  ASSERT v::text NOT LIKE '%Pronto.%', 'o mordomo foi à leitura';
  ASSERT v->'contexto_do_simulador' = '{"ambientes": ["sala", "quarto"]}'::jsonb, 'o contexto: ' || v::text;
  ASSERT ml.ler_conversa(k) ? 'conversa_no_site' AND jsonb_array_length(ml.ler_conversa(k)->'mensagens') = 0, 'a Ler conversa sem a parte do site, à parte';
  -- Outra marca não lê (trava 82), mesmo com o número igual.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (ml.missao_permanente('rxsync'), 'pessoa', 'Pessoa Inventada', tel1, h[2], 'site', 'teste', 'teste', 'a_contatar', false, 'rxsync', 2)
  RETURNING id INTO kr;
  ASSERT ml.chat_site_da_conversa(kr) IS NULL AND NOT (ml.ler_conversa(kr) ? 'conversa_no_site'), 'a conversa do site foi a outra marca';
  -- Só a mais recente: uma conversa ligada mais nova toma o lugar.
  r := ml.chat_site_mensagem(NULL, 'maria', 'Voltei, meu número é ' || tel1, NULL, h[4]);
  cv2 := (r->>'conversa')::uuid;
  PERFORM ml.chat_site_resposta(cv2, (r->>'mensagem')::bigint, 'maria', 'Que bom ter você de volta.', NULL, NULL, NULL, 0);
  PERFORM ml.chat_site_contato(cv2, tel1, NULL, h[2], h[5], '2026-12-v9');
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT contato_id FROM ml.chat_site_conversas WHERE id = cv2) = k, 'a segunda conversa não ligou ao mesmo contato';
  ASSERT ml.chat_site_da_conversa(k)->'turnos'->0->>'texto' LIKE 'Voltei%' AND jsonb_array_length(ml.chat_site_da_conversa(k)->'turnos') = 2, 'não leu a mais recente';

  -- 6. O "não me chamem" depois do contato: segura o contato ligado, sem o bloqueio; o resto não segura.
  r := ml.chat_site_mensagem(cv2, 'maria', 'Quero 3 luzes na sala', NULL, h[4]);
  ASSERT r->>'resultado' = 'ok', 'a mensagem comum: ' || r::text;
  ASSERT NOT ml.chat_site_pedido_de_parar(cv2, (r->>'mensagem')::bigint), 'segurou sem o pedido';
  PERFORM ml.chat_site_resposta(cv2, (r->>'mensagem')::bigint, 'maria', 'Certo.', NULL, NULL, NULL, 0);
  r := ml.chat_site_mensagem(cv2, 'maria', 'Pensando bem, não me chamem', NULL, h[4]);
  ASSERT r->>'resultado' = 'ok', 'a mensagem do pedido: ' || r::text;
  ASSERT ml.chat_site_pedido_de_parar(cv2, (r->>'mensagem')::bigint), 'o pedido não foi reconhecido';
  ASSERT (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k), 'o contato não ficou segurado';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = h[2]), 'o pedido no site bloqueou o número para sempre';
  ASSERT ml.ler_conversa(k)->>'segurada' = 'true', 'a Ler conversa não mostra a segurada';
  -- Sem contato na conversa, não há a quem segurar.
  r := ml.chat_site_mensagem(NULL, 'maria', 'pare', NULL, h[6]);
  cv4 := (r->>'conversa')::uuid;
  ASSERT NOT ml.chat_site_pedido_de_parar(cv4, (r->>'mensagem')::bigint), 'marcou o pedido sem contato';
  -- O pedido antes do motor: o motor segura ao ligar.
  r := ml.chat_site_mensagem(NULL, 'maria', 'Meu número é ' || tel3, NULL, h[7]);
  cv3 := (r->>'conversa')::uuid;
  PERFORM ml.chat_site_resposta(cv3, (r->>'mensagem')::bigint, 'maria', 'Obrigada.', NULL, NULL, NULL, 0);
  PERFORM ml.chat_site_contato(cv3, tel3, NULL, h[8], h[10], '2026-12-v9');
  r := ml.chat_site_mensagem(cv3, 'maria', 'pare', NULL, h[7]);
  ASSERT ml.chat_site_pedido_de_parar(cv3, (r->>'mensagem')::bigint), 'o "pare" não foi reconhecido';
  PERFORM ml.api_trabalhar_eventos();
  SELECT id INTO k3 FROM ml.contatos WHERE numero_hmac = h[8] AND marca = 'avx';
  ASSERT (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k3), 'o motor não segurou ao ligar';
  ASSERT (SELECT contato_id FROM ml.chat_site_conversas WHERE id = cv3) = k3, 'a conversa com o pedido não ligou';

  -- 7. O evento recusado (o número saiu): sem vínculo, a conversa sai em 24 horas.
  PERFORM ml.registrar_saida(h[11]);
  r := ml.chat_site_mensagem(NULL, 'maria', 'Meu número é ' || tel4, NULL, h[12]);
  cv4 := (r->>'conversa')::uuid;
  PERFORM ml.chat_site_contato(cv4, tel4, NULL, h[11], h[12], '2026-12-v9');
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT contato_id FROM ml.chat_site_conversas WHERE id = cv4) IS NULL, 'o evento recusado ligou';
  UPDATE ml.chat_site_conversas SET ultima_em = now() - interval '25 hours' WHERE contato_id IS NULL;
  PERFORM ml.chat_site_limpar();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chat_site_conversas WHERE contato_id IS NULL), 'a conversa sem vínculo ficou';

  -- 8. O esquecer leva a conversa; os 6 meses também.
  UPDATE ml.contatos SET esquecido_em = now() WHERE id = k3;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chat_site_conversas WHERE id = cv3), 'o esquecer não levou a conversa';
  UPDATE ml.chat_site_conversas SET ultima_em = now() - interval '7 months' WHERE contato_id = k;
  UPDATE ml.origens_do_contato SET em = now() - interval '7 months' WHERE contato_id = k;
  UPDATE ml.mensagens SET criada_em = now() - interval '7 months' WHERE contato_id = k;
  r := ml.chat_site_limpar();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chat_site_conversas WHERE contato_id = k), 'a ligada passou dos 6 meses: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chat_site_mensagens), 'sobrou mensagem do chat';
END
$t$;
ROLLBACK;
