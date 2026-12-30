-- Dados inventados. Teste do sql/295 (DEC-548, trava 147): o "não me chamem" escrito na demonstração, depois do contato, segura o
-- contato como no chat, também com o limite estourado; dito antes do contato, a preferência vale; e as ordens para a casa de
-- exemplo ("pare", "não ligue", "chega de música") nunca seguram.
BEGIN;
DO $t$
DECLARE r jsonb; cv uuid; m bigint; k bigint; f text; i int := 0; tel text; h text; ctx jsonb := '{"comodos": [{"id": "sala"}], "cenas": []}';
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome IN ('avx.chat_site', 'avx.mordomo_demo', 'avx.tudo', 'avx.site', 'avx.ficha');
  FOREACH f IN ARRAY ARRAY['casa', 'pedido', 'limite', 'preferencia', 'antes'] LOOP
    i := i + 1; tel := '554893429500' || i; h := encode(sha256(convert_to('demo295-' || f, 'UTF8')), 'hex');
    UPDATE ml.chat_site_dia SET conversas = 0, gasto_reais = 0;
    r := ml.chat_site_mensagem(NULL, 'mordomo', CASE f WHEN 'antes' THEN 'Só não me liguem antes das 9h' ELSE 'Acende a luz da sala' END, ctx, h);
    cv := (r->>'conversa')::uuid; ASSERT r->>'resultado' = 'ok', r::text;
    PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'mordomo', 'Pronto.', '[]', '{sala}', '{}', 0);
    r := ml.chat_site_mensagem(cv, 'mordomo', 'Falem comigo no ' || tel, ctx, h); m := (r->>'mensagem')::bigint;
    ASSERT r#>>'{contato,telefone}' = tel, 'o contato na demonstração: ' || r::text;
    ASSERT ml.chat_site_contato(cv, tel, NULL, encode(sha256(convert_to('t' || tel, 'UTF8')), 'hex'), h, '2026-12-v13')->>'resultado' = 'ok', 'o contato não entrou';
    ASSERT ml.chat_site_pedido_de_parar(cv, m) IS NULL, 'o convite segurou';
    PERFORM ml.chat_site_resposta(cv, m, 'mordomo', 'Obrigada.', '[]', '{sala}', '{}', 0);
    PERFORM ml.api_trabalhar_eventos();
    SELECT contato_id INTO k FROM ml.chat_site_conversas WHERE id = cv; ASSERT k IS NOT NULL, 'não ligou: ' || f;

    IF f = 'casa' THEN
      -- 1. As ordens para a casa de exemplo: nada segura, nem anota.
      FOREACH f IN ARRAY ARRAY['pare', 'Para!', 'chega', 'parar', 'sair', 'stop', 'cancela', 'não ligue', 'não liga', 'não chame', 'não quero mais', 'pare a música', 'chega de música',
          'para de tocar', 'não toque mais', 'desliga tudo', 'quero sair de casa', 'apaga a luz do meu quarto', 'me acorda com a cortina', 'não ligue o ar', 'liga o ar às 9h', 'me deixa no escuro',
          'me avisa quando a cortina fechar', 'não quero luz', 'pode ligar a TV depois das 20h'] LOOP
        UPDATE ml.chat_site_conversas SET mensagens = 0, chamadas = 0, vez_ate = NULL WHERE id = cv;
        r := ml.chat_site_mensagem(cv, 'mordomo', f, ctx, h);
        ASSERT ml.chat_site_pedido_de_parar(cv, (r->>'mensagem')::bigint) IS NULL, 'a ordem para a casa segurou: ' || f;
        ASSERT (SELECT pedido IS NULL AND parar_em IS NULL FROM ml.chat_site_conversas WHERE id = cv), 'a ordem para a casa ficou anotada: ' || f;
      END LOOP;
      ASSERT (SELECT segurada_em IS NULL FROM ml.contatos WHERE id = k), 'a casa segurou o contato';
    ELSIF f = 'pedido' THEN
      -- 2. O pedido, de vários jeitos: o contato fica segurado, como no chat.
      FOREACH f IN ARRAY ARRAY['Não me chamem', 'não me liguem mais', 'não quero ser contatada', 'apaguem meu número', 'me tirem da lista', 'não quero contato', 'nao me xamem', 'pare de me mandar mensagem', 'não liguem', 'não entrem em contato'] LOOP
        UPDATE ml.chat_site_conversas SET mensagens = 0, chamadas = 0, vez_ate = NULL, parar_em = NULL, pedido = NULL, pedido_frase = NULL WHERE id = cv;
        UPDATE ml.contatos SET segurada_em = NULL WHERE id = k;
        r := ml.chat_site_mensagem(cv, 'mordomo', f, ctx, h);
        ASSERT ml.chat_site_pedido_de_parar(cv, (r->>'mensagem')::bigint) IN ('parar', 'duvida'), 'o pedido na demonstração não segurou: ' || f;
        ASSERT (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k), 'o contato não ficou segurado: ' || f;
      END LOOP;
    ELSIF f = 'limite' THEN
      -- 3. Com a conversa cheia, o pedido vale, e a ordem para a casa não.
      UPDATE ml.chat_site_conversas SET mensagens = 20 WHERE id = cv;
      ASSERT NOT (ml.chat_site_mensagem(cv, 'mordomo', 'pare', ctx, h) ? 'parar'), 'a casa segurou no limite';
      r := ml.chat_site_mensagem(cv, 'mordomo', 'Não me chamem', ctx, h);
      ASSERT r->>'codigo' = 'conversa' AND r->>'parar' = 'parar' AND (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k), 'o pedido no limite: ' || r::text;
    ELSIF f = 'preferencia' THEN
      -- 4. A preferência fica anotada, sem segurar.
      r := ml.chat_site_mensagem(cv, 'mordomo', 'Não me liguem antes das 9h', ctx, h);
      ASSERT ml.chat_site_pedido_de_parar(cv, (r->>'mensagem')::bigint) IS NULL, 'a preferência segurou';
      ASSERT (SELECT pedido = 'preferencia' AND parar_em IS NULL FROM ml.chat_site_conversas WHERE id = cv), 'a preferência se perdeu';
    ELSE
      -- 5. Dita na demonstração antes do contato, a preferência vale ao ligar.
      ASSERT (SELECT pedido = 'preferencia' FROM ml.chat_site_conversas WHERE id = cv), 'a preferência de antes se perdeu';
    END IF;
  END LOOP;
END
$t$;
ROLLBACK;
