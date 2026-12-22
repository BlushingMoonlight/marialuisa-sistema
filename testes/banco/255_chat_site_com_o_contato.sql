-- Dados inventados. Teste da trava 147 (sql/255, DEC-504, DEC-506): a conversa do site da AVX ligada ao contato da marca
-- AVX só pelo motor, a partir do evento que ela gerou; nada vai a ml.mensagens; em 24 horas saem o mordomo, o retrato da
-- casa, os contextos antigos e os hashes; sem vínculo, sai em 24 horas (até 3 dias com o evento na fila do motor); a
-- ligada sai com o prazo de 6 meses e com o esquecer; o 21, o 17 e o 18 leem só a mais recente, sem o contato, só na
-- AVX; o "não me chamem" no chat depois do contato segura o contato, sem o bloqueio da trava 1,
-- também com os limites estourados; o que ela fala da casa e o que diz ao mordomo não seguram; o telefone sem o DDD sai.
BEGIN;
DO $t$
DECLARE
  r jsonb; cv uuid; cv2 uuid; cv3 uuid; cv4 uuid; k bigint; k3 bigint; kr bigint; n_msg bigint; v jsonb; ok boolean; f text;
  h text[] := ARRAY(SELECT encode(sha256(convert_to('chat255-' || g, 'UTF8')), 'hex') FROM generate_series(1, 12) g);
  tel1 text := '5548934' || '255' || '001';
  tel3 text := '5548934' || '255' || '003';
  tel5 text := '5548934' || '255' || '005';
  h5 text := encode(sha256('chat255-tel5'::bytea), 'hex');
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

  -- 9. As frases (a revisão do #322): o que é o pedido e o que é só a casa.
  FOREACH f IN ARRAY ARRAY['não entrem em contato', 'não precisam entrar em contato', 'não quero ser chamado',
      'não quero que a equipe me chame', 'Pensando bem, não me chamem', 'pare', 'Pare, por favor', 'não me liguem mais',
      'não me liga, por favor', 'não precisa me ligar', 'não quero que vocês me liguem', 'não quero que ninguém da AVX me procure',
      'não quero que alguém me ligue', 'não quero ser contatada', 'prefiro não ser procurada', 'prefiro que não me chamem',
      'não liguem pra mim', 'não ligue para o meu número', 'não falem comigo', 'ninguém me ligue', 'nunca mais me liguem',
      'parem de me ligar', 'por favor não entre em contato comigo', 'não quero que entrem em contato', 'não é para entrar em contato',
      'não liguem', 'não precisa ligar', 'Gostei das luzes da sala, mas não me chamem', 'não me chamem de novo', 'não me perturbe',
      'não me liguem à noite nem de dia', 'remova meu número', 'não quero mais receber mensagens', 'não quero contato',
      'desisti, não precisam mais me chamar', 'não quero ninguém me ligando', 'me deixa em paz', 'não quero que façam contato', 'não quero ligações',
      'não quero falar com ninguém', 'não quero que me liguem a toda hora', 'não quero que o pessoal da AVX me ligue'] LOOP
    ASSERT ml.chat_site_pede_para_nao_chamar(f), 'o pedido passou: ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['não ligue a luz da sala', 'Quero que o ar não ligue quando não tem ninguém em casa',
      'não quero ligar a luz toda hora', 'não precisa ligar o ar agora', 'não quero que ligue a luz sozinha', 'não ligue o ar à noite',
      'quero que a cortina não ligue junto', 'a luz para de ligar sozinha?', 'não quero que o som me ligue a tv',
      'não me chame de senhora', 'não, me liga mais tarde', 'não quero automatizar o quarto, me chamem amanhã', 'podem me chamar',
      'não vejo a hora de vocês me ligarem', 'não esqueçam de me chamar', 'quando eu quero sair, tudo apaga', 'quero sair de casa e a luz apagar',
      'o sensor não pode entrar em contato com a água', 'o barulho não me incomoda', 'pode tirar da lista a persiana',
      'não quero que a campainha chame atenção', 'a cortina, não quero mais', 'chega, já escolhi as luzes', 'não quero que a câmera mande aviso toda hora',
      'a câmera para de mandar imagem quando cai a internet?', 'não procure outra cor', 'quero automatizar a sala', 'não sei meu número de cor',
      'não quero que a casa me chame pelo nome', 'Não tenho pressa, entrem em contato quando puderem', 'não ligo para a cor', '',
      'vocês não vão me ligar?', 'ainda não me chamaram', 'não quero mensagens na tela', 'não quero ser incomodada pelo barulho',
      'não consigo entrar em contato com vocês', 'não precisa ligar tudo junto', 'não precisa chamar o elevador'] LOOP
    ASSERT NOT ml.chat_site_pede_para_nao_chamar(f), 'a conversa sobre a casa virou pedido: ' || f;
  END LOOP;

  -- 10. O telefone sem o DDD sai da conversa ligada; os números comuns ficam.
  FOREACH f IN ARRAY ARRAY['meu zap é 91234-5678', '91234-5678', '9 1234 5678', '912345678', '91234–5678', 'fixo 3222-5678',
      'meu telefone é 3222 5678', 'me liga no 32225678', 'cel: 9 1 2 3 4 5 6 7 8', '48 91234–5678'] LOOP
    ASSERT ml.chat_site_tirar_numero(f) !~ '[0-9]' AND ml.chat_site_tirar_numero(f) LIKE '%[contato recebido]%', 'o telefone ficou: ' || ml.chat_site_tirar_numero(f);
  END LOOP;
  FOREACH f IN ARRAY ARRAY['a parede tem 2450 x 3120 mm', 'parede de 2450 3120', 'R$ 91.234,56', 'uns R$ 25000000', '2026-2027', 'de 3000-4000 lumens',
      'são 2450-3120 mm', 'CEP 89460-000', 'dia 25/12/2026', 'dia 2026-12-25', 'quero 9 luzes e 12000 btus', '1.234.567 reais', 'apto 1204, 85 m2'] LOOP
    ASSERT ml.chat_site_tirar_numero(f) = f, 'comeu número comum: ' || f || ' -> ' || ml.chat_site_tirar_numero(f);
  END LOOP;

  -- 11. Na conversa: a fala ao mordomo nunca conta; o pedido segura com cada limite estourado; o retrato da casa não vira
  -- contexto do simulador nem quando a chamada do mordomo falhou; o telefone sem o DDD sai do que já estava gravado.
  UPDATE ml.chat_site_dia SET conversas = 0, gasto_reais = 0;
  r := ml.chat_site_mensagem(NULL, 'maria', 'Tenho outro, o 91234-5678', '{"ambientes": ["varanda"]}', h[5]);
  cv := (r->>'conversa')::uuid;
  PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'maria', 'Certo.', NULL, NULL, NULL, 0);
  r := ml.chat_site_mensagem(cv, 'maria', 'O principal é ' || tel5, NULL, h[5]);
  PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'maria', 'Obrigada.', NULL, NULL, NULL, 0);
  ASSERT ml.chat_site_contato(cv, tel5, NULL, h5, h[4], '2026-12-v9')->>'resultado' = 'ok', 'o contato da parte 11';
  PERFORM ml.api_trabalhar_eventos();
  SELECT contato_id INTO k FROM ml.chat_site_conversas WHERE id = cv;
  ASSERT k IS NOT NULL, 'a conversa da parte 11 não ligou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chat_site_mensagens WHERE conversa_id = cv AND texto ~ '[0-9]{4}'), 'o telefone sem o DDD ficou ao ligar';
  r := ml.chat_site_mensagem(cv, 'mordomo', 'pare', '{"comodos": [{"id": "sala"}], "cenas": []}', h[5]);
  ASSERT NOT ml.chat_site_pedido_de_parar(cv, (r->>'mensagem')::bigint), 'a fala ao mordomo contou';
  PERFORM ml.chat_site_falhou(cv, (r->>'mensagem')::bigint, 0);
  ASSERT ml.chat_site_da_conversa(k)->'contexto_do_simulador' = '{"ambientes": ["varanda"]}'::jsonb, 'o retrato da casa virou o contexto do simulador';
  r := ml.chat_site_mensagem(cv, 'maria', 'ou no 98765-4321', NULL, h[5]);
  ASSERT (SELECT texto FROM ml.chat_site_mensagens WHERE id = (r->>'mensagem')::bigint) = 'ou no [contato recebido]', 'o telefone sem o DDD entrou na ligada';
  -- A vez ainda é da mensagem de cima: ocupada.
  ASSERT NOT (ml.chat_site_mensagem(cv, 'maria', 'não ligue a luz', NULL, h[5]) ? 'parar'), 'a casa segurou no limite';
  ASSERT NOT (ml.chat_site_mensagem(cv, 'mordomo', 'pare', NULL, h[5]) ? 'parar')
     AND (SELECT segurada_em IS NULL FROM ml.contatos WHERE id = k), 'o mordomo segurou no limite';
  FOREACH f IN ARRAY ARRAY['ocupada', 'mensagens', 'verba', 'velha'] LOOP
    UPDATE ml.contatos SET segurada_em = NULL WHERE id = k;
    UPDATE ml.chat_site_conversas SET parar_em = NULL, vez_ate = CASE WHEN f = 'ocupada' THEN now() + interval '1 minute' END,
      mensagens = CASE WHEN f = 'mensagens' THEN 20 ELSE 3 END, aberta_em = now() - CASE WHEN f = 'velha' THEN interval '7 hours' ELSE interval '1 hour' END WHERE id = cv;
    UPDATE ml.chat_site_dia SET gasto_reais = CASE WHEN f = 'verba' THEN 1000 ELSE 0 END;
    SELECT count(*) INTO n_msg FROM ml.chat_site_mensagens;
    r := ml.chat_site_mensagem(cv, 'maria', 'não me chamem', NULL, h[5]);
    ASSERT r->>'resultado' = 'limite' AND (r->>'parar')::boolean, 'o pedido se perdeu no limite ' || f || ': ' || r::text;
    ASSERT (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k) AND (SELECT parar_em IS NOT NULL FROM ml.chat_site_conversas WHERE id = cv),
      'o limite ' || f || ' não segurou o contato';
    ASSERT (SELECT count(*) FROM ml.chat_site_mensagens) = n_msg, 'o limite ' || f || ' gravou a mensagem';
  END LOOP;
  -- Em 24 horas o retrato sai do banco também.
  UPDATE ml.chat_site_conversas SET ultima_em = now() - interval '25 hours' WHERE id = cv;
  PERFORM ml.chat_site_limpar();
  ASSERT (SELECT array_agg(contexto) FROM ml.chat_site_mensagens WHERE conversa_id = cv AND contexto IS NOT NULL) = ARRAY['{"ambientes": ["varanda"]}'::jsonb],
    'o retrato da casa ficou depois das 24 horas';
END
$t$;
ROLLBACK;
