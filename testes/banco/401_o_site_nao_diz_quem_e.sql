-- Dados inventados. Teste do sql/401 (DEC-661; travas 133, 147 e 162): o que se digita no site não muda o contato de outra pessoa. No chat da AVX, quem
-- já conversava no WhatsApp não é segurado nem lido pela IA, e o Jean é avisado; quem chegou agora segue como antes. (A ficha: 146. A mesma clínica: 316.)
BEGIN;
DO $t$
DECLARE
  r jsonb; cv uuid; k bigint; k2 bigint; m bigint; v jsonb; i int; fila bigint;
  tel text[] := ARRAY['5548934401001', '5548934401002'];
  h text[] := ARRAY(SELECT encode(sha256(convert_to('site401-' || g, 'UTF8')), 'hex') FROM generate_series(1, 8) g);
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('negocio_avx', 'MANUAL DO NEGÓCIO INVENTADO', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome IN ('avx.chat_site', 'avx.mordomo_demo', 'avx.tudo', 'avx.site', 'avx.ficha');
  -- O 1º já conversa no WhatsApp; o 2º nunca escreveu.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (ml.missao_permanente('avx'), 'pessoa', 'Pessoa Inventada', tel[1], h[1], 'site', 'teste', 'teste', 'respondeu', true, 'avx', 3) RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (k, h[1], 'entrada', 'Uma inventada no WhatsApp.', 'recebida', now() - interval '1 day');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h[1], 'saida', 'A resposta inventada, na fila.', 'na_fila') RETURNING id INTO fila;

  FOR i IN 1..2 LOOP
    r := ml.chat_site_mensagem(NULL, 'maria', 'Meu número é ' || tel[i], NULL, h[2 + i]);
    cv := (r->>'conversa')::uuid;
    PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'maria', 'Obrigada.', NULL, NULL, NULL, 0);
    PERFORM ml.chat_site_contato(cv, tel[i], NULL, h[i], h[4 + i], '2026-12-v9');
    -- O pedido antes de o motor ligar, e outro depois.
    r := ml.chat_site_mensagem(cv, 'maria', 'não me chamem', NULL, h[2 + i]);
    ASSERT ml.chat_site_pedido_de_parar(cv, (r->>'mensagem')::bigint) = 'parar', 'o pedido não foi reconhecido';
    PERFORM ml.api_trabalhar_eventos();
    SELECT id INTO k2 FROM ml.contatos WHERE numero_hmac = h[i] AND marca = 'avx';
    ASSERT (SELECT contato_id FROM ml.chat_site_conversas WHERE id = cv) = k2, 'a conversa não ligou';
    PERFORM ml.chat_site_aplicar_pedido(cv);
    UPDATE ml.chat_site_conversas SET avisar_pedido = true WHERE id = cv;
    v := (ml.chat_site_avisos()->0->>'detalhe')::jsonb;
    ASSERT v->>'tipo' = 'parar' AND v->>'frase' LIKE '%não me chamem%', 'o Jean não foi avisado: ' || COALESCE(v::text, 'nada');
    ASSERT ml.chat_site_da_conversa(k2) IS NOT NULL, 'a leitura do Jean perdeu a conversa do site';
    IF i = 1 THEN
      ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k2 AND gatilho = 'formulario.enviado' AND estado IN ('esperando', 'ativa')), 'a resposta automática da ficha continuou';
      ASSERT k2 = k AND (SELECT segurada_em IS NULL FROM ml.contatos WHERE id = k), 'o que se escreveu no site segurou quem já conversava';
      ASSERT (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = fila), 'a resposta na fila caiu';
      ASSERT (v->>'nao_segurei')::boolean, 'o aviso não disse que não segurou';
      ASSERT ml.chat_site_ja_conversava(cv) AND ml.chat_site_para_a_ia(k) IS NULL, 'a IA leu o que se escreveu no site';
    ELSE
      ASSERT (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k2), 'quem chegou agora não foi segurado';
      ASSERT NOT v ? 'nao_segurei' AND ml.chat_site_para_a_ia(k2) IS NOT NULL, 'quem chegou agora mudou';
      -- Ela só escreveu no WhatsApp depois de deixar o telefone: segue como antes.
      INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (k2, h[i], 'entrada', 'Oi, inventada.', 'recebida', now() + interval '1 minute');
      ASSERT NOT ml.chat_site_ja_conversava(cv) AND ml.chat_site_para_a_ia(k2) IS NOT NULL, 'a mensagem de depois contou como de antes';
    END IF;
  END LOOP;

  -- O telefone que chega depois do e-mail, na mesma conversa, e o pedido entre os dois: igual (a ml.avx_juntar_so_email não leva a marca da segurada).
  FOR i IN 1..2 LOOP
    IF i = 2 THEN DELETE FROM ml.mensagens WHERE contato_id = k2; UPDATE ml.contatos SET segurada_em = NULL WHERE id = k2; END IF;
    r := ml.chat_site_mensagem(NULL, 'maria', 'oi', NULL, h[6 + i]);
    cv := (r->>'conversa')::uuid;
    PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'maria', 'Oi.', NULL, NULL, NULL, 0);
    PERFORM ml.chat_site_contato(cv, NULL, 'pessoa401.' || i || '@exemplo.com', NULL, h[6 + i], '2026-12-v13');
    PERFORM ml.api_trabalhar_eventos();
    r := ml.chat_site_mensagem(cv, 'maria', 'não me chamem', NULL, h[6 + i]);
    PERFORM ml.chat_site_pedido_de_parar(cv, (r->>'mensagem')::bigint);
    PERFORM ml.chat_site_aplicar_pedido(cv);
    ASSERT (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE email = 'pessoa401.' || i || '@exemplo.com'), 'o contato do e-mail não ficou segurado';
    -- O 1º só escreveu no WhatsApp entre o e-mail e o telefone: também já conversava.
    IF i = 1 THEN
      UPDATE ml.chat_site_conversas SET contato_em = now() - interval '2 hours' WHERE id = cv;
      UPDATE ml.mensagens SET criada_em = now() - interval '1 hour' WHERE contato_id = k AND direcao = 'entrada';
    END IF;
    PERFORM ml.chat_site_contato(cv, tel[i], NULL, h[i], encode(sha256(convert_to('tel401-' || i, 'UTF8')), 'hex'), '2026-12-v13');
    PERFORM ml.api_trabalhar_eventos();
    ASSERT (SELECT contato_id FROM ml.chat_site_conversas WHERE id = cv) = CASE i WHEN 1 THEN k ELSE k2 END, 'a conversa não passou ao contato do telefone';
    ASSERT (SELECT segurada_em IS NULL FROM ml.contatos WHERE id = k) AND (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = fila), 'em duas etapas, segurou quem já conversava';
    ASSERT i = 1 OR (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k2), 'em duas etapas, quem nunca escreveu não foi segurado';
  END LOOP;

  -- Os e-mails: o contato novo nasce sem a certeza, e as funções novas não são de todos.
  ASSERT NOT (SELECT email_certo FROM ml.contatos WHERE id = k2), 'o contato novo nasceu com o e-mail certo';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_proc p, aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
                     WHERE p.pronamespace = 'ml'::regnamespace AND p.proname IN ('chat_site_ja_conversava', 'chat_site_para_a_ia') AND a.grantee = 0), 'função aberta a todos';
END
$t$;
ROLLBACK;
