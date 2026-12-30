-- Dados inventados. Teste do sql/301 (DEC-554, travas 59 e 147): no chat do site da AVX, com a Maria e com o mordomo, o pedido de não
-- usar ou apagar os dados pessoais segura e avisa o Jean de que é sobre os dados; a pergunta e a ordem para a casa, não.
BEGIN;
DO $t$
DECLARE f text; r jsonb; av jsonb; cv uuid; cv2 uuid; k bigint; k2 bigint; m text; v text; n int := 0;
  tel text := '5548934' || '301' || '001'; tel2 text := '5548934' || '301' || '002'; h text := encode(sha256('dados301'::bytea), 'hex');
  ctx jsonb := '{"comodos": [{"id": "sala"}], "cenas": []}';
  c_sim text[] := ARRAY[
      'não usem meu número','não quero que usem meus dados','quero que apaguem tudo sobre mim','apaguem meu nome','esqueçam que deixei meu número','apaguem meus dados','apaga meus dados','apaguem, por favor, meus dados',
      'Podem apagar meus dados?','como faço para apagar meus dados?','quero excluir meu cadastro','gostaria que excluíssem meus dados','não quero mais que vocês tenham meus dados','não passem meu número pra ninguém','não compartilhem meus dados com terceiros','não autorizo o uso dos meus dados',
      'retiro minha autorização','revogo o consentimento','meus dados não podem ser usados','quero meus dados apagados','quero que meus dados sejam excluídos','solicito a exclusão dos meus dados pessoais','parem de usar meu telefone','apaga o número que deixei',
      'apaguem o número que eu passei','esqueçam meu número','me apaguem do sistema','esqueçam de mim','apaga essa conversa','não guardem minhas informações','não salvem meu contato','não quero meu número com vocês',
      'não quero meus dados guardados','não quero vocês usando meu e-mail','vocês ainda não apagaram meus dados','n usem meu numero','nao kero q usem meus dados','vcs podem deletar meu cadastro?','não use meu telefone','não usem meus dados pra propaganda, mas podem me ligar',
      'apaga a luz e apaguem meus dados','desliga a tv, não usem meu número','não façam nada com meus dados','não quero ninguém com meu número','não fiquem com meu telefone','apaguem tudo que vocês têm de mim','exijo a eliminação dos meus dados, pela LGPD','quero exercer meu direito ao esquecimento',
      'removam minhas informações','meu nome, não usem','me excluam do banco de dados','não deem meu número pra vendedor','não vendam meus dados','tirem meu nome daí','esquece que eu te passei meu contato','não dou permissão para usarem meus dados',
      'não autorizei usarem meu número','não é pra usar meu número','apaguem meus dados da demonstração','deletem tudo o que eu escrevi aqui','quero que sumam com meus dados','pode apagar o meu telefone, por favor','não quero ter meus dados no sistema de vocês','apaguem os dados que coloquei',
      'apaguem os meus dados todos','quero apagar tudo meu','não utilizem meu contato pra nada','ninguém pode usar meus dados','não quero que usem meus dados pessoais para nada','apaguem tudo que eu passei pra vocês','apaguem as minhas informações do sistema de vocês','não quero que fiquem com meu contato',
      'não quero que meu número fique com vocês','não quero que meus dados sejam usados','não quero que guardem nada sobre mim','não guardem nada meu','não quero que vocês guardem nada de mim','quero que esqueçam de mim','apaga aí meu telefone','quero que tirem meu telefone do cadastro',
      'queria que apagassem meu número','gostaria de pedir para apagar meus dados','me tirem do banco de dados','não autorizo que usem meu número','não autorizo vocês a usarem meus dados','não permito o uso do meu nome','quero remover meus dados','desconsiderem meus dados',
      'eliminem todos os meus dados','quero cancelar meu cadastro','cancelem meu cadastro','apaguem meu número de telefone','apaguem meu nome e meu telefone','apague todos os dados que eu informei','não quero deixar meus dados com vocês','quero meus dados fora do sistema',
      'quero que meu número seja apagado','dá pra apagar meu número?','tem como tirar meu nome do sistema?','vocês poderiam excluir meus dados?','quero que deletem minha conversa','não usem o número que deixei','não usem o meu whats','não use os meus dados',
      'não usa meu número','não usem nada do que eu escrevi aqui','não é para guardar meus dados','esqueçam tudo sobre mim','esqueçam meus dados','não me cadastrem','favor apagar meus dados','favor excluir meu contato',
      'mudei de ideia, apaguem meu telefone','desisti, podem apagar o meu contato','Apaguem meus dados!!!','APAGUEM MEUS DADOS','apaguem meu e-mail do cadastro de vocês','nao quero q fiquem com meu zap','Por favor não usem os meus dados.','Oi, quero que vocês apaguem todos os meus dados',
      'quero pedir a remoção do meu número','vou pedir pra vocês apagarem meu número','prefiro que apaguem meu número','acho melhor apagarem meu telefone','pode tirar meu nome da lista e apagar meu telefone?','não quero mais nada, apaguem meu contato','não gostei, tirem meus dados daí','não quero que passem meu telefone para vendedores',
      'não armazenem meus dados','não quero que meu número seja guardado','não dou autorização para usar meus dados','não concordo com o uso dos meus dados','não aceito que usem meu número','não quero meu nome aí','não quero que registrem meu telefone','esquece meu número',
      'Esqueçam que eu falei com vocês','apaga tudo o que você sabe sobre mim','apaguem as informações sobre mim','sumam com meu número','dá um fim nos meus dados','deletem meu número, por gentileza','me tira do sistema de vocês','apaguem o meu celular',
      'apaguem meu celular, meu nome e tudo','limpem meus dados','não me cadastrem em nada','não usem nem guardem meus dados','não quero que vocês tenham meu telefone','quero que apaguem meu número agora','podem descartar meus dados','por favor, retirem meu e-mail daí',
      'apaguem o que eu deixei aí','quero meu nome fora dessa lista','não quero que ninguém veja meus dados','apaguem meu telefone, foi engano','quero apagar meu número','vocês podem esquecer meu telefone?','não quero mais meu contato aí','excluir meus dados',
      'apagar meu número','quero retirar meus dados','não deixem meu número salvo','não fiquem guardando meu número','não quero ser cadastrada','apaguem todos os registros sobre mim','tira meus dado do sistema','apague tudo que tiver meu',
      'não usem as minhas informações pra marketing','não coloquem meu nome em nenhum cadastro','apaga as minhas mensagens'];
  c_nao text[] := ARRAY[
      'vocês usam meus dados para quê?','o que fazem com meu número?','o que vocês fazem com meus dados?','pra que vocês querem meu número?','apaga os dados da câmera','apaga tudo','apaguem tudo','apaga tudo pra mim',
      'vocês vendem meus dados?','meus dados ficam salvos?','quanto tempo vocês guardam meus dados?','vocês não vão usar meus dados pra spam, né?','meus dados estão seguros?','quem vê meus dados?','podem usar meu número','pode usar meu contato para me chamar',
      'não quero passar meu e-mail','não quero dar meu telefone agora','não quero deixar meu número','não esqueçam meu contato','não apaguem meus dados','não percam meu número','não quero usar meu celular pra ligar a luz','não quero que a TV mostre meus dados',
      'não grave dados da casa','apaga tudo que deixei ligado','apaga a luz que deixei acesa','apaga a luz do meu quarto','apaga minha cena','não use a música','não use essa cena','limpa a tela',
      'esquece, liga a luz','esquece o que eu falei, liga a tv','esqueci meu número','vocês apagam meus dados depois?','posso apagar meus dados depois?','quando vocês apagam meus dados?','vocês seguem a LGPD?','a câmera guarda meus dados na nuvem?',
      'a câmera grava dados na nuvem?','as imagens da câmera ficam comigo?','meu número é esse mesmo','já deixei meu número','não tenho e-mail','troquei meu número, usem este','não usem cortina na sala','não quero gravar nada',
      'não guardem lugar, eu ligo','vocês compartilham meus dados com alguém?','como vocês usam meus dados?','quero saber como tratam meus dados','apaga meu quarto','tira meu nome da tela','não salve essa cena','não mande nada para a TV',
      'não liguem a luz da sala','quero que apaguem a luz da sala','apaguem todas as luzes','apaga os dados do alarme','apague os dados da casa','me apaga a luz','me apaga tudo','não me ligue antes das 9h',
      'prefiro que usem meu e-mail','não precisa apagar meus dados','exclui a cena cinema','remove a câmera do projeto','tira a cortina do meu projeto','tirem a cortina da minha lista','não gosto de usar meu celular','meu celular não usa esse app',
      'meus dados não mudaram','não sei se vocês usam meus dados','posso usar meu celular como controle?','não uso meu e-mail','e se eu quiser apagar meus dados depois?','tenho medo de usarem meus dados','não me importo que usem meus dados','não tem problema usar meu número',
      'apaga a luz da sala e da minha suíte','vocês têm meus dados?','não quero que a câmera grave minhas conversas','não quero câmera gravando minha conversa','a alexa guarda minhas conversas?','não quero que a casa guarde nada','apaga tudo na sala','apaga todas as luzes da minha casa',
      'apaga tudo que tem na sala','apaga tudo aqui','apague tudo aí','desliga tudo e apaga as luzes','esquece essa cena','esquece isso','esquece a cortina','não usa a cortina, usa a luz',
      'não usem fio aparente','não quero usar aplicativo','quem tem acesso aos meus dados?','meus dados vão para outra empresa?','os dados ficam na casa ou na nuvem?','a Política fala dos meus dados?','onde ficam guardados meus dados?','vocês guardam essa conversa?',
      'essa conversa fica gravada?','vocês usam meu número só para o orçamento?','podem guardar meu número','guarda meu número','anota meu número','já passei meus dados','meu número está certo?','não recebi nada no meu e-mail',
      'não quero dar meus dados antes de saber o preço','prefiro não passar meu telefone','preciso dar meu cpf?','não quero informar meu endereço agora','coloquem meu nome na lista','tira a luz do meu quarto','apaga minha luz','não gravem na sala',
      'não quero que salve esse volume','remove meu pedido da cortina','tira minha cama do projeto','exclui a varanda do meu projeto','quero apagar a luz pelo meu celular','não quero que apaguem a luz quando meu celular descarregar','não mexam no meu quarto','não coloquem câmera no meu quarto',
      'não quero que liguem a TV no meu nome','para de usar a cena cinema','não quero que usem minha parede','não fiquem com medo de me ligar','vocês passam meu número para o instalador?','meus dados são apagados depois?','vocês excluem meus dados se eu pedir?','é seguro deixar meus dados aqui?',
      'não vou apagar meu número','não quero apagar meus dados','não usem LED na minha sala','apaga a TV e a luz da minha varanda','apaga o abajur do lado da minha cama','não quero que usem canaleta, meu telefone é outro','quando eu sair, apaga tudo','quero que a casa apague tudo quando eu sair',
      'quero apagar tudo pelo celular','consigo apagar a luz pelo meu telefone?','dá pra apagar tudo com meu celular?','quero que a luz apague quando eu fechar meu celular','não quero depender do meu celular','não mande mensagem no meu celular quando a porta abrir','passa meu contato para o arquiteto','podem passar meu número pro engenheiro',
      'não tenho meu número aqui','manda no meu e-mail','não mandem orçamento por e-mail, usem meu telefone','limpa meu projeto','apaga meu projeto','cancela meu pedido de cortina','esquece meu pedido','não quero que gravem a minha rua',
      'a câmera não pode gravar minha vizinha','não quero que o sistema de som use a nuvem','os dados pessoais ficam onde?','meus dados pessoais são tratados como?','não entendi o uso dos meus dados','qual o uso dos meus dados?','li a política e aceito o uso dos meus dados','autorizo o uso dos meus dados',
      'autorizo usarem meu número','concordo com o uso dos dados','apaga a luz e fecha a cortina do meu quarto','não apaga a luz ainda','não apaguem a luz da minha sala','quero que meu nome apareça na tela','vocês têm meu número?','usem meu número novo',
      'esse é meu número, não o outro','meu telefone não é whatsapp','não tenho meu e-mail aqui','não quero compartilhar a câmera com vizinhos','não quero passar a noite no escuro','salva essa cena com meu nome','não salva essa cena com meu nome','apaga essa cena com meu nome',
      'quero uma casa que não use meus dados','a casa não manda meus dados pra internet?','o sistema guarda meus dados na nuvem?','para de tocar no meu celular','tira o som do meu celular','apaga o som da minha tv','remove o tapete do meu projeto','não quero que a empresa entre na minha casa sem mim',
      'quais dados vocês têm sobre mim?','vocês repassam meu contato?'];
BEGIN
  -- 1. A leitura, frase a frase, dos dois lados.
  ASSERT cardinality(c_sim) >= 30 AND cardinality(c_nao) >= 30, 'poucas frases';
  FOREACH f IN ARRAY c_sim LOOP ASSERT ml.chat_site_pede_sobre_os_dados(f), 'escapou: ' || f; END LOOP;
  FOREACH f IN ARRAY c_nao LOOP ASSERT NOT ml.chat_site_pede_sobre_os_dados(f), 'contou sem ser: ' || f; END LOOP;
  ASSERT NOT ml.chat_site_pede_sobre_os_dados(NULL) AND NOT ml.chat_site_pede_sobre_os_dados(''), 'o vazio';

  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome IN ('avx.chat_site', 'avx.mordomo_demo', 'avx.tudo', 'avx.site', 'avx.ficha');
  UPDATE ml.chat_site_dia SET conversas = 0, gasto_reais = 0;
  r := ml.chat_site_mensagem(NULL, 'mordomo', 'Falem comigo no ' || tel, ctx, h); cv := (r->>'conversa')::uuid;
  ASSERT ml.chat_site_contato(cv, tel, NULL, encode(sha256('t301a'::bytea), 'hex'), h, '2026-12-v13')->>'resultado' = 'ok', 'o contato';
  PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'mordomo', 'Obrigada.', '[]', '{sala}', '{}', 0);
  PERFORM ml.api_trabalhar_eventos();
  SELECT contato_id INTO k FROM ml.chat_site_conversas WHERE id = cv; ASSERT k IS NOT NULL, 'não ligou';

  -- 2. Na conversa com o contato, nos dois modos: cada pedido segura e avisa como pedido sobre os dados.
  FOREACH m IN ARRAY ARRAY['maria', 'mordomo'] LOOP
    FOREACH f IN ARRAY c_sim LOOP
      UPDATE ml.contatos SET segurada_em = NULL WHERE id = k;
      UPDATE ml.chat_site_conversas SET pedido = NULL, pedido_frase = NULL, parar_em = NULL, pedido_dados = false, avisar_pedido = false, pedido_avisos = 3 WHERE id = cv;
      v := CASE m WHEN 'maria' THEN ml.chat_site_anotar_pedido(cv, f) ELSE ml.chat_site_anotar_na_demonstracao(cv, f) END;
      ASSERT v IN ('parar', 'duvida') AND (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k), m || ', não segurou: ' || f;
      -- O teto de avisos já gasto (3) não esconde o primeiro pedido sobre os dados.
      av := ml.chat_site_avisos();
      ASSERT jsonb_array_length(av) = 1 AND (av->0->>'detalhe')::jsonb->>'tipo' = 'dados', m || ', não avisou: ' || f || ' ' || av::text;
      n := n + 1;
    END LOOP;
    -- O que não é pedido segue exatamente a leitura de antes, sem a marca.
    FOREACH f IN ARRAY c_nao LOOP
      UPDATE ml.contatos SET segurada_em = NULL WHERE id = k;
      UPDATE ml.chat_site_conversas SET pedido = NULL, pedido_frase = NULL, parar_em = NULL, pedido_dados = false, avisar_pedido = false, pedido_avisos = 0 WHERE id = cv;
      v := CASE m WHEN 'maria' THEN ml.chat_site_anotar_pedido(cv, f) ELSE ml.chat_site_anotar_na_demonstracao(cv, f) END;
      ASSERT NOT (SELECT pedido_dados FROM ml.chat_site_conversas WHERE id = cv), m || ', marcou: ' || f;
      ASSERT (v IS NOT NULL) = (CASE m WHEN 'maria' THEN ml.chat_site_ler_pedido(f) ELSE ml.chat_site_ler_na_demonstracao(f) END IN ('parar', 'duvida')), m || ', mudou a leitura: ' || f;
    END LOOP;
  END LOOP;
  RAISE NOTICE 'pedidos conferidos: %', n;

  -- 3. Pelo caminho do 98, nos dois modos, também no limite; a pergunta não segura.
  UPDATE ml.contatos SET segurada_em = NULL WHERE id = k;
  UPDATE ml.chat_site_conversas SET pedido = NULL, pedido_frase = NULL, parar_em = NULL, pedido_dados = false, avisar_pedido = false, pedido_avisos = 0, vez_ate = NULL WHERE id = cv;
  r := ml.chat_site_mensagem(cv, 'maria', 'vocês usam meus dados para quê?', NULL, h);
  ASSERT NOT (r ? 'parar') AND ml.chat_site_pedido_de_parar(cv, (r->>'mensagem')::bigint) IS NULL, 'a pergunta segurou';
  PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'maria', 'Uma fala.', '[]', NULL, '{}', 0);
  UPDATE ml.chat_site_conversas SET mensagens = 20, vez_ate = NULL WHERE id = cv;
  ASSERT NOT (ml.chat_site_mensagem(cv, 'mordomo', 'apaga os dados da câmera', ctx, h) ? 'parar'), 'a casa segurou no limite';
  ASSERT ml.chat_site_mensagem(cv, 'mordomo', 'não usem meu número', ctx, h)->>'parar' = 'duvida', 'o pedido escapou no limite';
  ASSERT (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k), 'o pedido não segurou no limite';
  -- O pedido claro para não ser chamada, logo depois, não tira do aviso a frase sobre os dados.
  PERFORM ml.chat_site_anotar_pedido(cv, 'não me chamem');
  av := ml.chat_site_avisos();
  ASSERT (av->0->>'detalhe')::jsonb->>'tipo' = 'dados' AND (av->0->>'detalhe')::jsonb->>'frase' LIKE '%não usem meu número%', 'o aviso perdeu a frase: ' || av::text;
  ASSERT jsonb_array_length(ml.chat_site_avisos()) = 0, 'avisou duas vezes';

  -- 4. O pedido dito antes do contato, na mesma conversa, vale quando o contato entra: segura, e o motor avisa.
  r := ml.chat_site_mensagem(NULL, 'maria', 'Quero que apaguem tudo sobre mim', NULL, h); cv2 := (r->>'conversa')::uuid;
  ASSERT ml.chat_site_pedido_de_parar(cv2, (r->>'mensagem')::bigint) IS NULL, 'sem o contato, não há a quem segurar';
  PERFORM ml.chat_site_resposta(cv2, (r->>'mensagem')::bigint, 'maria', 'Uma fala.', '[]', NULL, '{}', 0);
  UPDATE ml.chat_site_mensagens SET em = em - interval '1 minute' WHERE conversa_id = cv2;
  PERFORM ml.chat_site_contato(cv2, tel2, NULL, encode(sha256('t301b'::bytea), 'hex'), h, '2026-12-v13');
  r := ml.api_trabalhar_eventos();
  SELECT contato_id INTO k2 FROM ml.chat_site_conversas WHERE id = cv2 AND pedido_dados AND parar_em IS NOT NULL;
  ASSERT k2 IS NOT NULL AND (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k2), 'o pedido de antes do contato sumiu';
  ASSERT (SELECT count(*) = 1 FROM jsonb_array_elements(r->'avisos') a WHERE a->>'evento' = 'chat_site_pedido' AND (a->>'detalhe')::jsonb->>'tipo' = 'dados'), 'o aviso do pedido de antes: ' || r::text;
END
$t$;
ROLLBACK;
