-- Dados inventados. Teste do sql/296 (DEC-549, trava 147): na demonstração do site da AVX, o que segura o contato, o que é ordem para
-- a casa de exemplo e o que serve às duas coisas; o ambíguo fica anotado e avisa o Jean, sem segurar, também no limite.
BEGIN;
DO $t$
DECLARE n int; x text; r jsonb; cv uuid; cv2 uuid; k bigint; f text; v text; av jsonb; tel text := '5548934' || '296' || '001'; h text := encode(sha256('demo296'::bytea), 'hex');
  ctx jsonb := '{"comodos": [{"id": "sala"}], "cenas": []}';
BEGIN
  -- 1. A leitura, frase a frase.
  FOREACH f IN ARRAY ARRAY['parem de ligar','parem','Parem!','não mandem nada','não enviem nada','não mandem mais nada','descadastrar','me descadastrem','descadastrem','descadastra','descadastrem meu número','parem de mandar mensagem','parem de chamar','não insistam, não quero contato','não liguem','não chamem','não me chamem','não me liguem mais','me tira da lista','me tirem da lista','quero sair da lista','apaguem meu número','apaga meu contato','não me ligue','não ligue para o meu celular','não me ligue no celular','me deixem em paz','não me liguem pra falar da casa','apaga a luz e não me chamem mais','não quero contato','nao me xamem','pare de me mandar mensagem','não entrem em contato','não quero ser contatada','apaga a luz, não me liguem','não liga pra mim','não liguem pra mim','para de me ligar',
      'não quero que falem comigo sobre a casa','não quero mais conversar com vocês sobre a casa','apaguem meus dados da demonstração','não quero ser contatada sobre a casa','não me xamem sobre a casa','não quero falar com ninguém sobre a casa','tirem meus dados da demonstração','não quero vocês me ligando sobre a casa','não mandem mais nada','não me mande nada','para de insistir, não quero contato',
      'apaguem meu telefone da demonstração','tirem meu celular da demonstração','removam meu telefone desta demonstração','apaguem meu telefone que deixei na demonstração','tirem meu nome da demonstração',
      'não quero mais falar com ninguém sobre a minha casa','não quero conversar com ninguém sobre a nossa casa','não quero falar com ninguém por causa da demonstração','não quero falar com ninguém sobre o projeto da casa','parem de falar comigo sobre a minha casa','parem de falar comigo por causa da casa',
      'não me perturbe mais com essa demonstração','não me incomode com a casa','me deixem em paz com essa demonstração','não me perturbe da demonstração','me deixa em paz da demonstração','não me mandem propaganda da casa','não me mandem mais nada da demonstração',
      'me tira da sala e não me chamem mais','me tira dessa cena e apaga meu número',
      'quero sair agora do cadastro','quero sair hoje dos cadastros de vocês','quero sair dos contatos de vocês','não me chamem vou sair de casa'] LOOP
    v := ml.chat_site_ler_na_demonstracao(f); ASSERT v IN ('parar', 'duvida'), 'escapou: ' || f || ' -> ' || v;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['quero sair, fecha tudo pra mim','quero sair fecha tudo pra mim','me tira dessa cena','não liga pra mim o ar','me deixa em paz com essa música','não me avise da cortina','para de me responder assim','não ligue o celular','não me responda assim','vou sair, desliga tudo','me tira do modo cinema','não me liga a luz','não me liga o ar','parem a música','parem o som','não mandem música na sala','não liguem a luz','não liguem o ar','pare','Para!','chega','parar','sair','stop','cancela','não ligue','não liga','não chame','não quero mais','pare a música','chega de música','para de tocar','não toque mais','desliga tudo','quero sair de casa','apaga a luz do meu quarto','me acorda com a cortina','não ligue o ar','liga o ar às 9h','me deixa no escuro','me avisa quando a cortina fechar','não quero luz','pode ligar a TV depois das 20h','cinema','boa noite','não precisa ligar o ar','pare de ligar a luz',
      -- Com as palavras da equipe dentro de uma ordem para a casa.
      'não quero que vocês liguem a luz da sala','vocês podem apagar a luz da sala','quero que vocês desliguem tudo na casa','vcs podem parar a música','vocês não precisam ligar a luz da sala','vocês me deixam em paz com essa música','não me avisem vocês da cortina','me tira da sala com vocês','não quero que vocês me acordem com a luz','apaga os dados da câmera','não quero que a TV mostre meus dados','não grave dados da casa','não fale comigo na sala','para de falar comigo no quarto','para de tocar música comigo em casa','me tira dessa cena comigo','não quero que falem na sala','não falem alto na sala','a câmera não me chama','não quero ser chamada pela campainha',
      'não ligue mais a luz','não ligue mais nada','não mande nada para a TV','para de mandar música','pare de chamar o modo cinema','não precisa chamar a cena cinema'] LOOP
    v := ml.chat_site_ler_na_demonstracao(f); ASSERT v = 'nada', 'a casa contou: ' || f || ' -> ' || v;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['pare de ligar','para de ligar','Pare de ligar!','não precisa ligar','não precisa mais ligar','não precisa ligar, obrigada','apaga a luz, não precisa ligar',
      'não mande nada','não mande mais nada','não envie nada','pare de chamar','para de mandar','pare de insistir','não precisa chamar','não ligue mais','Não ligue mais, por favor',
      -- A rede: o que saiu como da casa, mas lido inteiro seria um pedido.
      'não me responda mais','me tirem da demonstração','quero sair, me ajuda','me deixem em paz com essa música','não me perturbe com essa música','não me mande nada na TV','quero sair, me ajuda, liga o ar','quero sair agora, não ligue o celular','quero sair, me avisa quando a cortina fechar',
      'quero sair, apaga tudo sobre mim','quero sair, apaga tudo que tem sobre mim','quero sair, apaga tudo o que tem sobre mim','quero sair, apaga tudo de mim'] LOOP
    v := ml.chat_site_ler_na_demonstracao(f); ASSERT v = 'ambiguo', 'não ficou ambíguo: ' || f || ' -> ' || v;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['quero sair, apaga o número que deixei','quero sair agora, vocês podem me remover?','não ligue para mim as cortinas já comprei','quero sair, apaga a luz e não fala mais comigo','quero sair, desliga tudo e não fala mais comigo'] LOOP
    v := ml.chat_site_ler_na_demonstracao(f); ASSERT v NOT IN ('nada', 'convite', 'whatsapp'), 'sumiu calado: ' || f || ' -> ' || v;
  END LOOP;

  -- A lei da rede: o que o sql/295 seguraria (fala de contato e a leitura inteira dá parar ou duvida) nunca vira "nada" nem "convite",
  -- fora a lista fechada das ordens para a casa. As frases são geradas: cada pedido, com cada jeito de citar a casa.
  n := 0;
  FOR f IN SELECT b || t FROM unnest(ARRAY['não me chamem','não me liguem mais','não quero contato','apaguem meu telefone','tira meu celular','removam meu número','esqueçam meu contato','não quero falar com ninguém','não quero mais conversar com vocês',
      'parem de falar comigo','não fale comigo','não me perturbe','não me incomode mais','me deixem em paz','me deixa em paz','não me mandem propaganda','não me mande mais nada','não me escrevam','não me responda mais','me tirem','me tira','quero sair, me esqueçam','não precisa me ligar',
      'não quero ser contatada','não quero ser incomodada','ninguém me procure','cancelem o contato','não quero que me liguem','chega de mensagem','não entrem em contato comigo','me tirem da lista','não quero receber ligação','não me procurem','nunca mais me chamem',
      'não me avise mais','para de me mandar coisa','não me interessa ser chamada','apaga meus dados','me tira dessa cena','para de me responder assim']) b,
    unnest(ARRAY['',' sobre a minha casa',' da demonstração',' com essa demonstração',' por causa da casa',' sobre o projeto da nossa casa',' da sala',' com a luz',' na TV',' quando a cortina fechar',', apaga a luz']) t LOOP
    CONTINUE WHEN NOT (ml.chat_site_fala_de_contato(f) AND ml.chat_site_ler_pedido(f) IN ('parar', 'duvida'));
    -- Sem o pedaço que é ordem da lista, ainda é um pedido?
    x := regexp_replace(f, 'me tira (dessa cena|da sala)|para de me responder assim|me deixa em paz com a luz|não fale comigo na TV', '');
    CONTINUE WHEN x <> f AND NOT (ml.chat_site_fala_de_contato(x) AND ml.chat_site_ler_pedido(x) IN ('parar', 'duvida'));
    n := n + 1; v := ml.chat_site_ler_na_demonstracao(f);
    ASSERT v NOT IN ('nada', 'convite'), 'a lei da rede: sumiu calado: ' || f || ' -> ' || v;
  END LOOP;
  -- A família do "quero sair": só a ordem inequívoca para a casa, sem a equipe nem os dados na mensagem, dispensa a rede.
  FOR f IN SELECT a || q || t FROM unnest(ARRAY['quero sair','eu quero sair','queria sair','vou sair']) a, unnest(ARRAY['',' agora',' hoje',' logo',' já']) q,
    unnest(ARRAY[' do cadastro',' da lista',' dos contatos de vocês',' desse grupo',', apaga o número que deixei',', apaga meu telefone',', vocês podem me remover?',', me remove',', me ajuda',', me ajuda, liga o ar',', apaga tudo de mim no cadastro',
      ', apaga a luz e me descadastra',', fecha a cortina e não usem meus dados',', desliga tudo, equipe',' de casa, me tirem da lista',' e não quero contato',' me esqueçam',', abre a cortina pra mim',
      ', apaga a luz pra mim',', fecha tudo pra mim',' de casa, me acorda cedo']) t LOOP
    CONTINUE WHEN NOT (ml.chat_site_fala_de_contato(f) AND ml.chat_site_ler_pedido(f) IN ('parar', 'duvida'));
    CONTINUE WHEN f ~ '(, apaga a luz pra mim|, fecha tudo pra mim| de casa, me acorda cedo)$';
    n := n + 1; v := ml.chat_site_ler_na_demonstracao(f);
    ASSERT v NOT IN ('nada', 'convite'), 'a lei da rede, quero sair: sumiu calado: ' || f || ' -> ' || v;
  END LOOP;
  RAISE NOTICE 'a lei da rede: % frases', n;
  ASSERT n >= 300, 'a lei conferiu poucas frases: ' || n;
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
  -- O contato deixado de novo depois do ambíguo vale: ele não passa para a conversa nova.
  r := ml.chat_site_mensagem(NULL, 'mordomo', 'Falem comigo no ' || tel, ctx, h); cv2 := (r->>'conversa')::uuid;
  PERFORM ml.chat_site_contato(cv2, tel, NULL, encode(sha256('t296'::bytea), 'hex'), h, '2026-12-v13');
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT contato_id = k AND pedido IS NULL AND NOT avisar_pedido FROM ml.chat_site_conversas WHERE id = cv2), 'o ambíguo passou para a conversa nova';
  -- A mesma frase não avisa de novo; outra, sim, até 2. A preferência clara depois manda no aviso, e não volta a ser ambígua.
  PERFORM ml.chat_site_anotar_na_demonstracao(cv, 'Pare de ligar!');
  ASSERT (SELECT NOT avisar_pedido AND pedido = 'preferencia' AND pedido_ambiguo FROM ml.chat_site_conversas WHERE id = cv), 'a mesma frase avisou de novo';
  PERFORM ml.chat_site_anotar_na_demonstracao(cv, 'não mande nada'); PERFORM ml.chat_site_anotar_na_demonstracao(cv, 'pare de ligar');
  av := ml.chat_site_avisos();
  ASSERT jsonb_array_length(av) = 1 AND (av->0->>'detalhe')::jsonb->>'tipo' = 'ambiguo', 'a frase nova não avisou, ou a repetida tirou o aviso que esperava: ' || av::text;
  PERFORM ml.chat_site_anotar_na_demonstracao(cv, 'Não me liguem antes das 9h'); PERFORM ml.chat_site_anotar_na_demonstracao(cv, 'não precisa chamar');
  av := ml.chat_site_avisos();
  ASSERT jsonb_array_length(av) = 1 AND (av->0->>'detalhe')::jsonb->>'tipo' = 'preferencia', 'a preferência clara saiu como ambígua: ' || av::text;
  ASSERT (SELECT segurada_em IS NULL FROM ml.contatos WHERE id = k), 'as ambíguas seguraram';
  -- O teto do ambíguo é à parte: a terceira não avisa, e o aviso dos pedidos claros não foi gasto.
  PERFORM ml.chat_site_anotar_na_demonstracao(cv, 'me tirem da demonstração');
  ASSERT jsonb_array_length(ml.chat_site_avisos()) = 0, 'o ambíguo passou do teto';
  ASSERT (SELECT ambiguo_avisos = 2 AND pedido_avisos = 1 FROM ml.chat_site_conversas WHERE id = cv), 'o ambíguo gastou o aviso do pedido claro';
  -- No limite: a ordem para a casa não segura, e o pedido segura.
  UPDATE ml.chat_site_conversas SET mensagens = 20, vez_ate = NULL WHERE id = cv;
  ASSERT NOT (ml.chat_site_mensagem(cv, 'mordomo', 'me tira dessa cena', ctx, h) ? 'parar'), 'a casa segurou no limite';
  ASSERT ml.chat_site_mensagem(cv, 'mordomo', 'parem de ligar', ctx, h) ? 'parar', 'o pedido escapou no limite';
  ASSERT (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k), 'o pedido não segurou';
  av := ml.chat_site_avisos();  -- O "não me chamem" também avisa (DEC-600).
  ASSERT jsonb_array_length(av) = 1 AND (av->0->>'detalhe')::jsonb->>'tipo' = 'parar', 'o pedido segurou calado: ' || av::text;
  -- Já segurada: o ambíguo não muda nada, e a dúvida clara ainda avisa.
  ASSERT ml.chat_site_anotar_na_demonstracao(cv, 'pare de insistir') IS NULL AND (SELECT pedido = 'parar' AND NOT avisar_pedido FROM ml.chat_site_conversas WHERE id = cv), 'o ambíguo mexeu na conversa segurada';
  ASSERT ml.chat_site_anotar_na_demonstracao(cv, 'não me mande mais mensagem, me ligue') = 'duvida', 'a dúvida';
  av := ml.chat_site_avisos();
  ASSERT jsonb_array_length(av) = 1 AND (av->0->>'detalhe')::jsonb->>'tipo' = 'duvida', 'a rede escondeu o pedido claro: ' || av::text;
END
$t$;
ROLLBACK;
