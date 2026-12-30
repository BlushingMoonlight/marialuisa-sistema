-- Dados inventados. Teste do sql/340 (DEC-600, travas 59 e 147): no chat do site da AVX, negar o apagar ou só perguntar sobre ele não segura a
-- conversa, mas avisa o Jean, uma vez; o pedido e a dúvida seguram e avisam; só a negação simples e completa passa sem aviso.
BEGIN;
DO $t$
DECLARE f text; w text; r jsonb; av jsonb; cv uuid; k bigint; m text; v text; ini timestamptz;
  tel text := '5548934' || '340' || '001'; h text := encode(sha256('dados340'::bytea), 'hex');
  ctx jsonb := '{"comodos": [{"id": "sala"}], "cenas": []}';
  c_pedido text[] := ARRAY['apaguem meus dados','podem apagar meus dados?','não, apaguem meus dados','quero apagar meu número','como faço para apagar meus dados?','consigo apagar meus dados?','é possível excluir meus dados?',
    'não esqueçam de apagar meus dados','não deixem de apagar meu número','não apaguem só meu número, apaguem tudo sobre mim','não quero apagar só o telefone, quero apagar meu nome também','vocês ainda não apagaram meus dados',
    'por que não apagam meus dados?','por que não posso apagar meus dados?','vocês não podem apagar meus dados?','vocês não vão apagar meus dados?','não dá pra apagar meus dados?','vocês apagam meu número, por favor?',
    'não consigo apagar meus dados','não preciso mais, tirem meu número','não quero nada, apaguem meu número','não apaguem a luz, apaguem meus dados','quando puderem, apaguem meus dados','apaguem meus dados se eu não fechar',
    'não quero que usem meus dados','esqueçam que deixei meu número','risca meu nome da lista','quando der, dá pra apagar meus dados?','como apago meus dados?','apagem meus dados','apagen meu número','esclui meu cadastro'];
  -- Só a negação simples e completa não segura nem avisa.
  c_simples text[] := ARRAY['não quero apagar meus dados','não precisa apagar nada','não apaguem meus dados','não precisa apagar meu número','não quero que apaguem meu cadastro','não vou apagar meu número','não tirem meu nome','não me tirem da lista',
    'não quero remover meu contato','não é pra apagar meus dados','não quero cancelar o contato','nunca apaguem meus dados','não quero que me tirem do cadastro','Oi, não quero apagar meus dados, obrigada.'];
  -- As da revisão: a negação ou a pergunta com mais alguma coisa. O Jean sempre é avisado.
  c_revisao text[] := ARRAY['quero apagar meus dados quanto tempo demora?','quero apagar meus dados depois como faço?','eu não pedi pra apagar meus dados?','já não pedi pra apagar meus dados?','não falei pra tirar meu nome da lista?',
    'não posso apagar meus dados?','não posso excluir meu cadastro?','você não vai apagar meus dados?','a avx não vai apagar meus dados?','queria saber quem apaga meus dados porque quero apagar',
    'não quero apagar meus dados depois, quero agora','não quero apagar meus dados amanhã, apaguem hoje'];
  -- A pergunta e a negação que não são simples: a conversa segue, e o Jean é avisado uma vez.
  c_cita text[] := ARRAY['posso apagar meus dados depois?','vocês apagam meus dados se eu pedir?','dá pra apagar meus dados depois?','quando vocês apagam meus dados?','vocês apagam meus dados depois?','e se eu quiser apagar meus dados depois?',
    'vocês excluem meu cadastro depois de quanto tempo?','quem apaga meus dados?','não estou pedindo para apagar meus dados','posso tirar meu nome da lista depois?','vocês me tiram da lista se eu pedir?',
    'o que acontece se eu apagar meus dados?','eu disse que não quero apagar meus dados','se eu pedir, vocês apagam meus dados?','se eu pedir pra apagar meus dados, vocês apagam?','não preciso apagar meus dados, só queria saber',
    'quero saber quem apaga meus dados','não quero apagar meus dados?','não quero apagar meus dados, mas parem de usar'];
  -- Nada a ver com os dados da pessoa.
  c_nada text[] := ARRAY['posso apagar depois?','vocês apagam se eu pedir?','apaga a luz do meu quarto','tira a cortina da minha lista','não apaguem a luz da sala','vocês usam meus dados para quê?','não quero passar meu e-mail'];
  -- Pode ser o pedido (a frase sem vírgula, o adiado, a pergunta ambígua): segura E avisa.
  c_duvida text[] := ARRAY['não quero mais podem apagar meus dados','não quero mais quero apagar meus dados','não quero mais apagar meus dados','não, por favor, apaguem meus dados','quando vocês vão apagar meus dados?','vocês vão apagar meus dados?',
    'podem apagar meus dados depois do orçamento?','vocês me tiram da lista?','quando der dá pra apagar meus dados?'];
BEGIN
  ASSERT cardinality(c_pedido) >= 20 AND cardinality(c_simples || c_cita) >= 20, 'poucas frases';
  -- 1. A leitura, nos dois modos.
  FOREACH f IN ARRAY c_pedido LOOP ASSERT ml.chat_site_segura_pelos_dados(f), 'escapou: ' || f; END LOOP;
  FOREACH f IN ARRAY c_simples || c_cita || c_nada LOOP
    ASSERT ml.chat_site_ler_pedido(f) = 'nada' AND ml.chat_site_ler_na_demonstracao(f) = 'nada' AND NOT ml.chat_site_segura_pelos_dados(f), 'segurou sem ser: ' || f;
    ASSERT ml.chat_site_negacao_simples(f) = (f = ANY (c_simples)) AND ml.chat_site_cita_os_dados(f) = (f = ANY (c_cita)), 'o aviso: ' || f;
  END LOOP;
  FOREACH f IN ARRAY c_duvida LOOP ASSERT ml.chat_site_ler_pedido(f) = 'duvida' AND ml.chat_site_ler_na_demonstracao(f) = 'duvida', 'não ficou em dúvida: ' || f; END LOOP;
  -- O que não é do apagar continua como antes.
  ASSERT ml.chat_site_ler_pedido('não me chamem') = 'parar' AND ml.chat_site_ler_pedido('me tirem da lista') = 'parar' AND ml.chat_site_ler_pedido('podem me tirar da lista?') = 'parar'
    AND ml.chat_site_ler_pedido('não me liguem, posso apagar meus dados depois?') = 'parar' AND ml.chat_site_ler_pedido('dispenso o contato') = 'parar' AND ml.chat_site_ler_pedido('pare') = 'parar', 'o "não me chamem" mudou';
  ASSERT ml.chat_site_sem_o_que_nao_pede('') = '' AND ml.chat_site_ler_pedido('') = 'nada' AND NOT ml.chat_site_pede_sobre_os_dados(NULL), 'o vazio';
  -- No WhatsApp, nada que era dúvida cai, e a digitação errada e o "como apago" entram.
  FOREACH f IN ARRAY c_revisao[1:10] || ARRAY['o que acontece se eu apagar meus dados?','não estou pedindo para apagar meus dados','consigo apagar meus dados?','como apago meus dados?','esclui meu cadastro','não me apagem da lista, só não me liguem hoje'] LOOP
    ASSERT ml.leitura_sobre_os_dados_no_whatsapp(f) <> 'nada' AND ml.leitura_sobre_os_dados_no_whatsapp(f, true) <> 'nada' OR f = 'não posso excluir meu cadastro?' OR f = 'esclui meu cadastro', 'o WhatsApp calou: ' || f;
  END LOOP;
  ASSERT ml.leitura_sobre_os_dados_no_whatsapp('não posso excluir meu cadastro?') = 'duvida' AND ml.leitura_sobre_os_dados_no_whatsapp('esclui meu cadastro') = 'duvida', 'o cadastro, no WhatsApp';
  ASSERT ml.leitura_sobre_os_dados_no_whatsapp('apagem meus dados') = 'claro' AND ml.leitura_sobre_os_dados_no_whatsapp('não quero apagar meus dados') = 'nada', 'o WhatsApp';
  -- A mensagem cheia de vírgulas continua rápida.
  ini := clock_timestamp(); PERFORM ml.chat_site_ler_pedido(left(repeat('não quero apagar meus dados, ', 20), 500));
  ASSERT clock_timestamp() - ini < interval '2 seconds', 'lenta: ' || (clock_timestamp() - ini)::text;

  -- 2. Na conversa com o contato: o pedido e a dúvida seguram e avisam; a negação e a pergunta, nem um nem outro.
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome IN ('avx.chat_site', 'avx.mordomo_demo', 'avx.tudo', 'avx.site', 'avx.ficha');
  UPDATE ml.chat_site_dia SET conversas = 0, gasto_reais = 0;
  r := ml.chat_site_mensagem(NULL, 'mordomo', 'Falem comigo no ' || tel, ctx, h); cv := (r->>'conversa')::uuid;
  ASSERT ml.chat_site_contato(cv, tel, NULL, encode(sha256('t340a'::bytea), 'hex'), h, '2026-12-v13')->>'resultado' = 'ok', 'o contato';
  PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'mordomo', 'Obrigada.', '[]', '{sala}', '{}', 0);
  PERFORM ml.api_trabalhar_eventos();
  SELECT contato_id INTO k FROM ml.chat_site_conversas WHERE id = cv; ASSERT k IS NOT NULL, 'não ligou';
  FOREACH m IN ARRAY ARRAY['maria', 'mordomo'] LOOP
    FOREACH f IN ARRAY c_pedido || c_duvida || c_revisao || c_cita || c_simples || c_nada || ARRAY['não me chamem'] LOOP
      UPDATE ml.contatos SET segurada_em = NULL WHERE id = k;
      UPDATE ml.chat_site_conversas SET pedido = NULL, pedido_frase = NULL, parar_em = NULL, pedido_dados = false, avisar_pedido = false, pedido_avisos = 0,
        citou_dados_em = NULL, citou_dados_frase = NULL, avisar_citou = false WHERE id = cv;
      v := CASE m WHEN 'maria' THEN ml.chat_site_anotar_pedido(cv, f) ELSE ml.chat_site_anotar_na_demonstracao(cv, f) END;
      av := ml.chat_site_avisos(); w := (av->0->>'detalhe')::jsonb->>'tipo';
      IF f = ANY (c_simples || c_nada) THEN
        ASSERT v IS NULL AND (SELECT segurada_em IS NULL FROM ml.contatos WHERE id = k) AND jsonb_array_length(av) = 0, m || ', segurou ou avisou sem ser: ' || f;
      ELSIF f = ANY (c_cita) THEN
        ASSERT v IS NULL AND (SELECT segurada_em IS NULL FROM ml.contatos WHERE id = k) AND jsonb_array_length(av) = 1 AND w = 'dados_citou', m || ', segurou ou não avisou: ' || f || ' ' || av::text;
      ELSIF f = ANY (c_revisao) THEN
        ASSERT jsonb_array_length(av) = 1 AND w IN ('dados', 'dados_citou', 'duvida'), m || ', a da revisão não avisou: ' || f;
      ELSE
        ASSERT v IN ('parar', 'duvida') AND (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k) AND jsonb_array_length(av) >= 1, m || ', não segurou ou não avisou: ' || f;
      END IF;
    END LOOP;
    -- Uma vez por conversa: a segunda citação não avisa; o pedido claro, depois dela, segura e avisa.
    UPDATE ml.contatos SET segurada_em = NULL WHERE id = k;
    UPDATE ml.chat_site_conversas SET pedido = NULL, pedido_frase = NULL, parar_em = NULL, pedido_dados = false, avisar_pedido = false, pedido_avisos = 0, citou_dados_em = NULL, avisar_citou = false WHERE id = cv;
    FOREACH f IN ARRAY ARRAY['vocês apagam meus dados depois?', 'quem apaga meus dados?', 'apaguem meus dados'] LOOP
      PERFORM CASE m WHEN 'maria' THEN ml.chat_site_anotar_pedido(cv, f) ELSE ml.chat_site_anotar_na_demonstracao(cv, f) END;
      av := ml.chat_site_avisos();
      ASSERT jsonb_array_length(av) = CASE f WHEN 'quem apaga meus dados?' THEN 0 ELSE 1 END, m || ', os avisos da mesma conversa: ' || f || ' ' || av::text;
    END LOOP;
    ASSERT (av->0->>'detalhe')::jsonb->>'tipo' = 'dados' AND (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k), m || ', o pedido claro depois da pergunta';
  END LOOP;

  -- 3. Citado antes do contato, na mesma conversa: o motor avisa ao ligar, sem segurar.
  r := ml.chat_site_mensagem(NULL, 'maria', 'vocês apagam meus dados depois?', NULL, h); cv := (r->>'conversa')::uuid;
  PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'maria', 'Uma fala.', '[]', NULL, '{}', 0);
  UPDATE ml.chat_site_mensagens SET em = em - interval '1 minute' WHERE conversa_id = cv;
  PERFORM ml.chat_site_contato(cv, '5548934' || '340' || '002', NULL, encode(sha256('t340b'::bytea), 'hex'), h, '2026-12-v13');
  r := ml.api_trabalhar_eventos();
  ASSERT (SELECT count(*) = 1 FROM jsonb_array_elements(r->'avisos') a WHERE a->>'evento' = 'chat_site_pedido' AND (a->>'detalhe')::jsonb->>'tipo' = 'dados_citou')
    AND (SELECT x.segurada_em IS NULL FROM ml.contatos x JOIN ml.chat_site_conversas c ON c.contato_id = x.id WHERE c.id = cv), 'o citado antes do contato: ' || r::text;
END
$t$;
ROLLBACK;
