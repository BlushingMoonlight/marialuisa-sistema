-- Dados inventados. Teste do sql/296 (DEC-549, trava 147): na demonstração do site da AVX, o que segura o contato, o que é ordem para
-- a casa de exemplo e o que serve às duas coisas; o ambíguo fica anotado e avisa o Jean, sem segurar, também no limite.
BEGIN;
DO $t$
DECLARE r jsonb; cv uuid; k bigint; f text; v text; av jsonb; tel text := '5548934' || '296' || '001'; h text := encode(sha256('demo296'::bytea), 'hex');
  ctx jsonb := '{"comodos": [{"id": "sala"}], "cenas": []}';
BEGIN
  -- 1. A leitura, frase a frase.
  FOREACH f IN ARRAY ARRAY['parem de ligar','parem','Parem!','não mandem nada','não enviem nada','não mandem mais nada','descadastrar','me descadastrem','descadastrem','descadastra','descadastrem meu número','parem de mandar mensagem','parem de chamar','não insistam, não quero contato','não liguem','não chamem','não me chamem','não me liguem mais','me tira da lista','me tirem da lista','quero sair da lista','apaguem meu número','apaga meu contato','não me ligue','não ligue para o meu celular','não me ligue no celular','me deixem em paz','não me liguem pra falar da casa','apaga a luz e não me chamem mais','não quero contato','nao me xamem','pare de me mandar mensagem','não entrem em contato','não quero ser contatada','apaga a luz, não me liguem','não liga pra mim','não liguem pra mim','para de me ligar'] LOOP
    v := ml.chat_site_ler_na_demonstracao(f); ASSERT v IN ('parar', 'duvida'), 'escapou: ' || f || ' -> ' || v;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['quero sair, fecha tudo pra mim','quero sair fecha tudo pra mim','me tira dessa cena','não liga pra mim o ar','me deixa em paz com essa música','não me avise da cortina','para de me responder assim','não ligue o celular','não me responda assim','vou sair, desliga tudo','me tira do modo cinema','não me liga a luz','não me liga o ar','parem a música','parem o som','não mandem música na sala','não liguem a luz','não liguem o ar','pare','Para!','chega','parar','sair','stop','cancela','não ligue','não liga','não chame','não quero mais','pare a música','chega de música','para de tocar','não toque mais','desliga tudo','quero sair de casa','apaga a luz do meu quarto','me acorda com a cortina','não ligue o ar','liga o ar às 9h','me deixa no escuro','me avisa quando a cortina fechar','não quero luz','pode ligar a TV depois das 20h','cinema','boa noite','não precisa ligar o ar','pare de ligar a luz'] LOOP
    v := ml.chat_site_ler_na_demonstracao(f); ASSERT v = 'nada', 'a casa contou: ' || f || ' -> ' || v;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['pare de ligar','para de ligar','Pare de ligar!','não precisa ligar','não precisa mais ligar','não precisa ligar, obrigada','apaga a luz, não precisa ligar'] LOOP
    v := ml.chat_site_ler_na_demonstracao(f); ASSERT v = 'ambiguo', 'não ficou ambíguo: ' || f || ' -> ' || v;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['não me liguem antes das 9h','Só não me liguem antes das 9h'] LOOP
    v := ml.chat_site_ler_na_demonstracao(f); ASSERT v = 'preferencia', 'a preferência: ' || f || ' -> ' || v;
  END LOOP;

  -- 2. Na conversa com o contato: o ambíguo avisa o Jean, sem segurar.
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome IN ('avx.chat_site', 'avx.mordomo_demo', 'avx.tudo', 'avx.site', 'avx.ficha');
  UPDATE ml.chat_site_dia SET conversas = 0, gasto_reais = 0;
  r := ml.chat_site_mensagem(NULL, 'mordomo', 'Falem comigo no ' || tel, ctx, h); cv := (r->>'conversa')::uuid;
  ASSERT ml.chat_site_contato(cv, tel, NULL, encode(sha256('t296'::bytea), 'hex'), h, '2026-12-v13')->>'resultado' = 'ok', 'o contato';
  PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'mordomo', 'Obrigada.', '[]', '{sala}', '{}', 0);
  PERFORM ml.api_trabalhar_eventos();
  SELECT contato_id INTO k FROM ml.chat_site_conversas WHERE id = cv; ASSERT k IS NOT NULL, 'não ligou';
  r := ml.chat_site_mensagem(cv, 'mordomo', 'pare de ligar', ctx, h);
  ASSERT ml.chat_site_pedido_de_parar(cv, (r->>'mensagem')::bigint) IS NULL, 'o ambíguo respondeu como pedido';
  ASSERT (SELECT parar_em IS NULL AND avisar_pedido AND pedido_frase = 'pare de ligar' FROM ml.chat_site_conversas WHERE id = cv), 'o ambíguo não ficou anotado';
  ASSERT (SELECT segurada_em IS NULL FROM ml.contatos WHERE id = k), 'o ambíguo segurou';
  av := ml.chat_site_avisos();
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(av) a WHERE (a->>'detalhe')::jsonb->>'tipo' = 'ambiguo' AND (a->>'detalhe')::jsonb->>'frase' = 'pare de ligar'), 'o aviso: ' || av::text;
  -- No limite: a ordem para a casa não segura, e o pedido segura.
  UPDATE ml.chat_site_conversas SET mensagens = 20, vez_ate = NULL WHERE id = cv;
  ASSERT NOT (ml.chat_site_mensagem(cv, 'mordomo', 'me tira dessa cena', ctx, h) ? 'parar'), 'a casa segurou no limite';
  ASSERT ml.chat_site_mensagem(cv, 'mordomo', 'parem de ligar', ctx, h) ? 'parar', 'o pedido escapou no limite';
  ASSERT (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k), 'o pedido não segurou';
END
$t$;
ROLLBACK;
