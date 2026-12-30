-- Dados inventados. Teste da trava 147 (sql/255, DEC-504, DEC-506): a conversa do site da AVX ligada ao contato da marca
-- AVX só pelo motor, a partir do evento que ela gerou; nada vai a ml.mensagens; em 24 horas saem o mordomo, o retrato da
-- casa, os contextos antigos e os hashes; sem vínculo, sai em 24 horas (até 3 dias com o evento na fila do motor); a
-- ligada sai com o prazo de 6 meses e com o esquecer; o 21, o 17 e o 18 leem só a mais recente, sem o contato, só na
-- AVX; o "não me chamem" no chat depois do contato segura o contato, sem o bloqueio da trava 1,
-- também com os limites estourados; o que ela fala da casa e o que diz ao mordomo não seguram; o telefone sem o DDD sai.
BEGIN;
DO $t$
DECLARE
  r jsonb; cv uuid; cv2 uuid; cv3 uuid; cv4 uuid; k bigint; k3 bigint; kr bigint; n_msg bigint; v jsonb; ok boolean; f text; i int; n bigint;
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
  ASSERT ml.chat_site_pedido_de_parar(cv2, (r->>'mensagem')::bigint) IS NULL, 'segurou sem o pedido';
  PERFORM ml.chat_site_resposta(cv2, (r->>'mensagem')::bigint, 'maria', 'Certo.', NULL, NULL, NULL, 0);
  r := ml.chat_site_mensagem(cv2, 'maria', 'Pensando bem, não me chamem', NULL, h[4]);
  ASSERT r->>'resultado' = 'ok', 'a mensagem do pedido: ' || r::text;
  ASSERT ml.chat_site_pedido_de_parar(cv2, (r->>'mensagem')::bigint) = 'parar', 'o pedido não foi reconhecido';
  ASSERT (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k), 'o contato não ficou segurado';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = h[2]), 'o pedido no site bloqueou o número para sempre';
  ASSERT ml.ler_conversa(k)->>'segurada' = 'true', 'a Ler conversa não mostra a segurada';
  -- O motivo da descartada (DEC-512) continua junto da parte do site (o sql/269 junta os dois lados).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, texto, estado, motivo) VALUES (k, h[2], 'saida', 'texto', 'Inventada.', 'descartada', 'ja_em_conversa') RETURNING id INTO n_msg;
  ASSERT ml.ler_conversa(k)->'mensagens'->0->>'motivo' = 'ja_em_conversa' AND ml.ler_conversa(k) ? 'conversa_no_site', 'a Ler conversa perdeu um dos lados: ' || ml.ler_conversa(k)::text;
  DELETE FROM ml.mensagens WHERE id = n_msg;
  -- Sem contato na conversa, não há a quem segurar.
  r := ml.chat_site_mensagem(NULL, 'maria', 'pare', NULL, h[6]);
  cv4 := (r->>'conversa')::uuid;
  ASSERT ml.chat_site_pedido_de_parar(cv4, (r->>'mensagem')::bigint) IS NULL, 'marcou o pedido sem contato';
  -- O pedido antes do motor: o motor segura ao ligar.
  r := ml.chat_site_mensagem(NULL, 'maria', 'Meu número é ' || tel3, NULL, h[7]);
  cv3 := (r->>'conversa')::uuid;
  PERFORM ml.chat_site_resposta(cv3, (r->>'mensagem')::bigint, 'maria', 'Obrigada.', NULL, NULL, NULL, 0);
  PERFORM ml.chat_site_contato(cv3, tel3, NULL, h[8], h[10], '2026-12-v9');
  r := ml.chat_site_mensagem(cv3, 'maria', 'pare', NULL, h[7]);
  ASSERT ml.chat_site_pedido_de_parar(cv3, (r->>'mensagem')::bigint) = 'parar', 'o "pare" não foi reconhecido';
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

  -- 9. A leitura do que a pessoa disse sobre ser chamada: as frases das duas revisões do #322 e as variações.
  -- O pedido claro.
  FOREACH f IN ARRAY ARRAY['Agradeço, mas prefiro não receber ligações', 'já resolvi com um amigo, podem cancelar o atendimento',
      'não quero que vocês fiquem me mandando mensagem', 'não tem necessidade de me ligar',
      'façam o favor de não me ligar', 'deixei o número errado, não liguem',
      'não precisa de ninguém me chamando', 'nao kero q me liguem',
      'não entrem em contato', 'não precisam entrar em contato', 'não quero ser chamado',
      'não quero que a equipe me chame', 'Pensando bem, não me chamem', 'pare', 'Pare, por favor',
      'não me liguem mais', 'não me liga, por favor', 'não precisa me ligar', 'não quero que vocês me liguem',
      'não quero que ninguém da AVX me procure', 'não quero que alguém me ligue', 'não quero ser contatada',
      'prefiro não ser procurada', 'prefiro que não me chamem', 'não liguem pra mim',
      'não ligue para o meu número', 'não falem comigo', 'ninguém me ligue', 'nunca mais me liguem',
      'parem de me ligar', 'por favor não entre em contato comigo', 'não quero que entrem em contato',
      'não é para entrar em contato', 'não liguem', 'Gostei das luzes da sala, mas não me chamem',
      'não me chamem de novo', 'não me perturbe', 'não me liguem à noite nem de dia', 'remova meu número',
      'não quero mais receber mensagens', 'não quero contato', 'desisti, não precisam mais me chamar',
      'não quero ninguém me ligando', 'me deixa em paz', 'não quero que façam contato', 'não quero ligações',
      'não quero falar com ninguém', 'não quero que o pessoal da AVX me ligue',
      'Não me mandem mensagem no WhatsApp', 'não me mandem mensagem no zap',
      'por favor não me mande mensagem no whats', 'não quero mensagem no meu WhatsApp', 'apaguem meu número',
      'cancela o contato', 'dispenso o contato', 'Não mandem mensagem', 'não precisa retornar',
      'Pode desconsiderar meu contato, por favor', 'melhor vocês não me ligarem',
      'Oi, mudei de ideia, não quero que me procurem', 'Não quero mais nenhum contato da AVX',
      'Podem apagar meu telefone daí?', 'tira meu número do sistema', 'eu não autorizei ninguém a me ligar',
      'não me retornem', 'Obrigado, já fechei com outra empresa, não precisa me chamar',
      'não quero receber ligação de vendedor', 'chega de mensagem, por favor', 'não gosto que me liguem',
      'não encham meu saco com ligação', 'me esqueçam', 'deixa pra lá, não precisa entrar em contato',
      'Por favor, não me contactem mais', 'não atendo ligação, não me liguem', 'esquece meu contato',
      'Não me mande mais nada', 'não quero vendedor me ligando', 'Só estava olhando, não precisa me procurar',
      'a sala ficou linda mas não quero que me chamem', 'suspendam o contato',
      'não tenho interesse, não me liguem', 'Prefiro que ninguém entre em contato comigo',
      'não precisa de retorno', 'se puder, não me chamem mais no telefone', 'Quero cancelar o contato que deixei',
      'não quero ser procurada por ninguém', 'desculpa, foi engano, não precisam me ligar', 'deletem meu contato',
      'parem de mandar mensagem', 'não quero que fiquem me ligando',
      'meu marido já resolveu, dispensamos o contato', 'não é pra me ligar', 'Não quero nenhuma ligação',
      'não precisam me retornar', 'Não quero falar com vocês', 'vocês podem parar de me chamar?',
      'não me perturbem', 'risca meu nome da lista', 'não quero mais ser contatado, a luz da sala já resolvi',
      'Não me ligue nunca', 'nem pensem em me ligar', 'não entre mais em contato',
      'por gentileza, não me procurem',
      'não tenho interesse em ser contatado', 'Não tenho interesse em ser contatada por vocês',
      'não tenho mais interesse em ser procurada', 'sem interesse em ser contatada, obrigada',
      'não tenho nenhum interesse em ser contactado', 'não perturbe', 'Não perturbe, por favor', 'não perturbem mais',
      'Oi, favor não perturbar', 'não incomodem',
      'não tenho interesse em receber ligações', 'não tenho interesse em receber contato', 'Não tenho interesse em que me liguem',
      'sem interesse em contato', 'não me interessa ser contatado', 'Sem interesse em receber contato, obrigado',
      'não tenho o menor interesse em receber mensagens de vocês', 'não temos interesse em que a equipe me ligue',
      'não estou interessada em receber ligação', 'não me interessa receber ligações', 'não tenho interesse em falar com vocês',
      'não tenho mais interesse em contato', 'não tenho interesse em ligações', 'gostei da sala, mas não tenho interesse em que me procurem'] LOOP
    ASSERT ml.chat_site_ler_pedido(f) = 'parar', 'o pedido claro: ' || ml.chat_site_ler_pedido(f) || ' em ' || f;
  END LOOP;
  -- A dúvida, ou o pedido com convite.
  FOREACH f IN ARRAY ARRAY['a sala ficou linda, mas não quero ser incomodada enquanto trabalho', 'não quero ser incomodado enquanto durmo',
      'não tenho interesse em receber ligação, só por e-mail', 'não quero ser incomodada por vocês, e dá pra silenciar a campainha?',
      'vou pensar, não me procurem por enquanto', 'não me chamem, eu entro em contato',
      'não me mande mensagem antes das 10',
      'não precisa ligar', 'não quero que me liguem a toda hora', 'não me mande mais mensagem, me ligue',
      'não quero mensagem no zap, só por e-mail', 'Não me escrevam mais, eu chamo vocês', 'não precisa chamar',
      'não me manda mensagem de madrugada'] LOOP
    ASSERT ml.chat_site_ler_pedido(f) IN ('parar', 'duvida'), 'a dúvida, ou o pedido com convite: ' || ml.chat_site_ler_pedido(f) || ' em ' || f;
  END LOOP;
  -- A preferência de hora ou de outro meio.
  FOREACH f IN ARRAY ARRAY['só atendo depois das 17h', 'melhor horário é à noite, pode me chamar',
      'me ligue no fixo, não uso whatsapp', 'pode ser amanhã? hoje não consigo falar',
      'liguem para mim às 10 da manhã',
      'não, me liga mais tarde', 'não quero automatizar o quarto, me chamem amanhã', 'Não me ligue antes das 9h',
      'não me liguem de manhã, só à tarde', 'não me liga agora, estou em reunião, me chama às 15h',
      'me liguem só depois das 18h', 'Não me liguem no horário de almoço', 'podem me chamar amanhã de manhã',
      'nao me ligue hoje, estou viajando', 'prefiro que me respondam por e-mail', 'não me mande whatsapp, me liga',
      'só consigo falar à noite, me chamem depois das 20h', 'não me liguem no fim de semana',
      'Me chama semana que vem, essa semana não dá', 'não liguem antes do meio-dia, por favor',
      'por enquanto não me liguem, só em janeiro', 'Pode me ligar entre 14h e 16h',
      'me mandem o orçamento por email, não precisa ligar', 'não me chame durante o expediente, só depois das 18',
      'não me ligue cedo', 'só me chamem na segunda', 'Podem ligar, mas só depois do almoço',
      'não me liguem agora', 'estou no trabalho, me liguem às 19h', 'respondam no meu e-mail, não me liguem',
      'prefiro ligação', 'não me chamem de noite', 'me chama mês que vem',
      'entrem em contato só na parte da tarde', 'não quero que me liguem de manhã', 'Nada de ligação, só e-mail',
      'não me liguem aos domingos'] LOOP
    ASSERT ml.chat_site_ler_pedido(f) = 'preferencia', 'a preferência de hora ou de outro meio: ' || ml.chat_site_ler_pedido(f) || ' em ' || f;
  END LOOP;
  -- Quer o WhatsApp no lugar da ligação.
  FOREACH f IN ARRAY ARRAY['prefiro falar por escrito, não me liguem', 'manda no zap que eu vejo',
      'Não me liguem, me chamem no WhatsApp', 'Não precisa me ligar, pode mandar WhatsApp',
      'não me liguem, prefiro mensagem', 'Não ligo pra telefone, me manda um zap',
      'não atendo ligação, só WhatsApp', 'não me liga não, manda mensagem',
      'Em vez de ligar, me escreve no WhatsApp', 'não precisa ligar, pode ser por mensagem mesmo',
      'não gosto de ligação, prefiro WhatsApp', 'não me liguem, me escrevam no zap', 'me chama no whats',
      'nada de ligar, só mensagem', 'não liga, chama no WhatsApp', 'WhatsApp é melhor, não precisa me ligar'] LOOP
    ASSERT ml.chat_site_ler_pedido(f) IN ('whatsapp', 'convite'), 'quer o WhatsApp no lugar da ligação: ' || ml.chat_site_ler_pedido(f) || ' em ' || f;
  END LOOP;
  -- A casa, a conversa e o convite.
  FOREACH f IN ARRAY ARRAY['quando vão me chamar?', 'podem me procurar sim, sem problema', 'não some, me chama',
      'não quero que as persianas chamem muita atenção', 'o ar condicionado liga sozinho às 18h?',
      'não me vejo sem uma boa iluminação', 'quero desligar tudo pelo celular',
      'não quero ter que chamar um técnico toda vez',
      'a fechadura pode mandar mensagem no meu celular quando abrir?',
      'não quero receber aviso quando o cachorro passar', 'o contato da porta não funciona',
      'quero que a câmera não grave de manhã',
      'não ligue a luz da sala', 'Quero que o ar não ligue quando não tem ninguém em casa',
      'não quero ligar a luz toda hora', 'não precisa ligar o ar agora', 'não quero que ligue a luz sozinha',
      'não ligue o ar à noite', 'quero que a cortina não ligue junto', 'a luz para de ligar sozinha?',
      'não quero que o som me ligue a tv', 'não me chame de senhora', 'podem me chamar',
      'não vejo a hora de vocês me ligarem', 'não esqueçam de me chamar', 'quando eu quero sair, tudo apaga',
      'quero sair de casa e a luz apagar', 'o sensor não pode entrar em contato com a água',
      'o barulho não me incomoda', 'pode tirar da lista a persiana', 'não quero que a campainha chame atenção',
      'a cortina, não quero mais', 'chega, já escolhi as luzes', 'não quero que a câmera mande aviso toda hora',
      'a câmera para de mandar imagem quando cai a internet?', 'não procure outra cor', 'quero automatizar a sala',
      'não sei meu número de cor', 'não quero que a casa me chame pelo nome',
      'Não tenho pressa, entrem em contato quando puderem', 'não ligo para a cor', 'vocês não vão me ligar?',
      'ainda não me chamaram', 'não quero mensagens na tela', 'não quero ser incomodada pelo barulho',
      'não consigo entrar em contato com vocês', 'não precisa ligar tudo junto', 'não precisa chamar o elevador',
      'O sensor não me chama a atenção', 'não demorem para me chamar', 'me liguem quando puderem',
      'Pode chamar sim!', 'não deixem de me ligar', 'não hesitem em me chamar', 'aguardo o contato de vocês',
      'vocês não me ligam nunca, quero saber do orçamento', 'Não tem problema, podem me ligar',
      'por que ninguém me ligou?', 'não quero que a tv ligue quando eu chegar',
      'o interfone não me avisa quando toca', 'não gosto de luz branca', 'a cortina não pode ligar com o ar',
      'dá pra não ligar todas as luzes de uma vez?', 'não quero que o alarme me ligue de madrugada',
      'meu marido não me deixa mexer nas luzes', 'não quero receber notificação da câmera toda hora',
      'não me interessa a persiana', 'quero que pare de tocar música quando eu sair',
      'a luz do corredor liga sozinha, não quero isso', 'não quero mais essa cortina',
      'cancela a persiana do quarto', 'apaga a luz da sala quando ninguém estiver', 'não precisa mexer na cozinha',
      'não quero fio aparente nem contato com a umidade', 'o portão para de responder quando chove',
      'não me lembro o nome do aparelho', 'remove a caixa de som da lista',
      'o som não me incomoda, mas a claridade sim', 'meu número da casa é 120',
      'não quero ligar para o suporte toda vez que a internet cai', 'a campainha pode me avisar no celular?',
      'ninguém em casa liga o ar direito', 'fico esperando vocês me chamarem', 'me liga quando der', 'pode ligar',
      'não esquece de me retornar', 'se não me ligarem hoje eu desisto', 'não vai me ligar ninguém?',
      'não me esqueçam!', 'não ligo se a tv for pequena', 'quero que a luz não me incomode à noite',
      'não quero que nada ligue sozinho', 'não preciso de câmera no quarto', 'não quero ligar o alarme com senha',
      'dá para desligar tudo e não ligar mais até de manhã?', 'a alexa não me responde',
      'não quero ficar procurando controle', 'os sensores não mandam aviso à toa?',
      'não gosto de chamar atenção na rua com a fachada', 'quando alguém tocar a campainha não quero barulho',
      'não quero um sistema que fique me mandando notificação', 'as cortinas podem fechar às 18h?',
      'não entendo nada de automação', 'o ar não precisa ligar todo dia', 'Não quero que a cortina feche sozinha',
      'a cena de cinema não chama a luz',
      'o interfone tem modo não perturbe?', 'quero um botão de não perturbe no quarto', 'tem o modo: não perturbe',
      'a claridade não perturba', 'não tenho interesse em cortina', 'não tenho interesse na sauna, só na sala',
      'não tenho interesse em ser dono de alexa',
      'não quero ser incomodado enquanto durmo, dá pra silenciar a campainha?',
      'Dá para desligar o interfone? Não quero ser incomodada quando estou dormindo',
      'não tenho interesse em contato com fio aparente', 'não me interessa receber visita com a casa bagunçada',
      'não tenho interesse em sensor de contato', 'não me interessa som na cozinha', 'sem interesse em piscina',
      'não tenho interesse em receber aviso da câmera', 'tenho interesse em receber contato', 'me interessa receber ligações'] LOOP
    ASSERT ml.chat_site_ler_pedido(f) IN ('nada', 'convite'), 'a casa, a conversa e o convite: ' || ml.chat_site_ler_pedido(f) || ' em ' || f;
  END LOOP;
  ASSERT ml.chat_site_ler_pedido('') = 'nada' AND ml.chat_site_ler_pedido(NULL) = 'nada', 'o texto vazio';
  -- A invariante: o que a conferência do "pare" do WhatsApp reconhece e fala da pessoa sempre segura, com o que vier em
  -- volta (o meio, a cortesia, a casa na mesma mensagem).
  FOR f IN SELECT a.x || b.x || d.x FROM unnest(ARRAY['', 'Gostei da sala, mas ', 'já comprei a tv e ']) a(x),
      unnest(ARRAY['não quero receber mensagem', 'não quero mais contato', 'não quero ser contatada', 'não quero que me mandem mensagem',
        'não quero que mandem mensagem', 'não quero que me ligue', 'parem de ligar', 'para de me ligar', 'não me mandem mais', 'não me ligue mais',
        'não me mande nada', 'não me procurem', 'não me perturbe', 'nunca mais me chame', 'não entrem mais em contato', 'não me contate',
        'não autorizei esse contato', 'me tira da lista', 'me descadastra', 'retire meu contato', 'não quero ser incomodado', 'apaguem meus dados',
        'quero ser removido', 'me deixa em paz', 'não mande mais', 'apague meu número']) b(x),
      unnest(ARRAY['', ' no WhatsApp', ', prefiro e-mail', ' por favor, já escolhi as luzes da sala']) d(x) LOOP
    ASSERT NOT (ml.conferir_entrada(f)->>'sair')::boolean OR ml.chat_site_ler_pedido(f) IN ('parar', 'duvida'),
      'o "pare" do WhatsApp reconhece, e o chat não segurou: ' || f;
  END LOOP;

  -- 10. O telefone sem o DDD sai da conversa ligada; os números comuns ficam.
  FOREACH f IN ARRAY ARRAY['meu zap é 91234-5678', '91234-5678', '9 1234 5678', '912345678', '91234–5678', 'fixo 3222-5678', 'só à tarde, 36221234',
      'meu telefone é 3222 5678', 'me liga no 32225678', 'cel: 9 1 2 3 4 5 6 7 8', '48 91234–5678'] LOOP
    ASSERT ml.chat_site_tirar_numero(f) !~ '[0-9]' AND ml.chat_site_tirar_numero(f) LIKE '%[contato recebido]%', 'o telefone ficou: ' || ml.chat_site_tirar_numero(f);
  END LOOP;
  FOREACH f IN ARRAY ARRAY['a parede tem 2450 x 3120 mm', 'parede de 2450 3120', 'R$ 91.234,56', 'uns R$ 25000000', '2026-2027', 'de 3000-4000 lumens',
      'são 2450-3120 mm', 'dia 25122026', 'orçamento de 25000000', 'CEP 89460-000', 'dia 25/12/2026', 'dia 2026-12-25', 'quero 9 luzes e 12000 btus', '1.234.567 reais', 'apto 1204, 85 m2'] LOOP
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
  ASSERT ml.chat_site_pedido_de_parar(cv, (r->>'mensagem')::bigint) IS NULL, 'a fala ao mordomo contou';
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
    ASSERT r->>'resultado' = 'limite' AND r->>'parar' = 'parar', 'o pedido se perdeu no limite ' || f || ': ' || r::text;
    ASSERT (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k) AND (SELECT parar_em IS NOT NULL FROM ml.chat_site_conversas WHERE id = cv),
      'o limite ' || f || ' não segurou o contato';
    ASSERT (SELECT count(*) FROM ml.chat_site_mensagens) = n_msg, 'o limite ' || f || ' gravou a mensagem';
  END LOOP;
  -- Em 24 horas o retrato sai do banco também.
  UPDATE ml.chat_site_conversas SET ultima_em = now() - interval '25 hours' WHERE id = cv;
  PERFORM ml.chat_site_limpar();
  ASSERT (SELECT array_agg(contexto) FROM ml.chat_site_mensagens WHERE conversa_id = cv AND contexto IS NOT NULL) = ARRAY['{"ambientes": ["varanda"]}'::jsonb],
    'o retrato da casa ficou depois das 24 horas';

  -- 12. A preferência (a hora, o meio) não segura, mas a resposta automática da ficha não sai, a frase chega ao 21 e à "Ler
  -- conversa", e o Jean é avisado com o apelido; o WhatsApp no lugar da ligação deixa a resposta sair.
  FOREACH f IN ARRAY ARRAY['depois', 'antes', 'limite', 'zap'] LOOP
    UPDATE ml.chat_site_dia SET conversas = 0, gasto_reais = 0;
    tel5 := '554893425506' || CASE f WHEN 'depois' THEN 1 WHEN 'antes' THEN 2 WHEN 'limite' THEN 3 ELSE 4 END;
    h5 := encode(sha256(convert_to('chat255-pref-' || f, 'UTF8')), 'hex');
    r := ml.chat_site_mensagem(NULL, 'maria', CASE f WHEN 'antes' THEN 'só me chamem depois das 18h' ELSE 'Oi' END, NULL, h5);
    cv := (r->>'conversa')::uuid;
    PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'maria', 'Certo.', NULL, NULL, NULL, 0);
    r := ml.chat_site_mensagem(cv, 'maria', 'Meu número é ' || tel5, NULL, h5);
    PERFORM ml.chat_site_contato(cv, tel5, NULL, h5, h5, '2026-12-v9');
    ASSERT ml.chat_site_pedido_de_parar(cv, (r->>'mensagem')::bigint) IS NULL, 'o número virou pedido';
    PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'maria', 'Obrigada.', NULL, NULL, NULL, 0);
    IF f <> 'antes' THEN
      v := ml.api_trabalhar_eventos();
      SELECT contato_id INTO k FROM ml.chat_site_conversas WHERE id = cv;
      ASSERT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k AND estado IN ('esperando', 'ativa')), 'a vez da ficha não abriu: ' || f;
      IF f = 'limite' THEN UPDATE ml.chat_site_conversas SET mensagens = 20 WHERE id = cv; END IF;
      r := ml.chat_site_mensagem(cv, 'maria', CASE f WHEN 'zap' THEN 'Não me liguem, me chamem no WhatsApp' ELSE 'Não me ligue antes das 9h' END, NULL, h5);
      ASSERT NOT (r ? 'parar') AND r->>'resultado' = CASE f WHEN 'limite' THEN 'limite' ELSE 'ok' END, 'a preferência segurou: ' || r::text;
      IF f <> 'limite' THEN ASSERT ml.chat_site_pedido_de_parar(cv, (r->>'mensagem')::bigint) IS NULL, 'a preferência segurou no 98'; END IF;
    END IF;
    v := ml.api_trabalhar_eventos()->'avisos';
    SELECT contato_id INTO k FROM ml.chat_site_conversas WHERE id = cv;
    ASSERT (SELECT segurada_em IS NULL FROM ml.contatos WHERE id = k), 'a preferência segurou o contato: ' || f;
    ASSERT ml.ler_conversa(k)->'conversa_no_site'->>'disse_como_quer_ser_chamada' = CASE f WHEN 'zap' THEN 'Não me liguem, me chamem no WhatsApp'
      WHEN 'antes' THEN 'só me chamem depois das 18h' ELSE 'Não me ligue antes das 9h' END, 'a preferência não chegou a quem chama: ' || f;
    IF f = 'zap' THEN
      ASSERT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k AND estado IN ('esperando', 'ativa')) AND jsonb_array_length(v) = 0,
        'o WhatsApp pedido parou a resposta da ficha: ' || v::text;
    ELSE
      ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k AND estado IN ('esperando', 'ativa')), 'a resposta da ficha sairia contra a preferência: ' || f;
      ASSERT jsonb_array_length(v) = 1 AND v->0->>'evento' = 'chat_site_pedido' AND (v->0->>'detalhe')::jsonb->>'tipo' = 'preferencia'
        AND (v->0->>'detalhe')::jsonb->>'apelido' = (SELECT apelido FROM ml.apelidos WHERE contato_id = k), 'o aviso da preferência: ' || f || ' ' || v::text;
    END IF;
  END LOOP;
  ASSERT jsonb_array_length(ml.api_trabalhar_eventos()->'avisos') = 0, 'o aviso saiu duas vezes';
  -- A dúvida segura e avisa; o convite depois do pedido não solta, vira dúvida e avisa; até 3 avisos por conversa.
  FOR i IN 1..5 LOOP
    UPDATE ml.chat_site_conversas SET vez_ate = NULL, mensagens = 1, chamadas = 1 WHERE id = cv;
    r := ml.chat_site_mensagem(cv, 'maria', CASE WHEN i = 1 THEN 'não me mande mais mensagem, me ligue' ELSE 'podem me chamar' END, NULL, h5);
    ASSERT ml.chat_site_pedido_de_parar(cv, (r->>'mensagem')::bigint) = 'duvida', 'a dúvida não segurou: ' || i;
    v := ml.api_trabalhar_eventos()->'avisos';
    ASSERT jsonb_array_length(v) = CASE WHEN i <= 3 THEN 1 ELSE 0 END, 'os avisos da dúvida: ' || i || ' ' || v::text;
  END LOOP;
  ASSERT (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k), 'a dúvida não segurou o contato';

  -- 13. As frases da 3ª revisão: as que seguram, as que não, e a preferência.
  FOREACH f IN ARRAY ARRAY['me tirem da lista', 'me tirem da lista de vocês', 'não quero nenhum tipo de contato', 'sem contato, por favor', 'podem esquecer o meu contato', 'nao me xamem', 'me removam do cadastro de vocês', 'n me liguen mais pfv', 'nada de contato, obrigada', 'não desejo qualquer contato da empresa', 'pode me excluir da lista', 'risquem meu telefone', 'vcs podem esquecer meu número', 'nao mim ligue', 'me apaga daí', 'não me xame mais', 'prefiro ficar sem contato'] LOOP
    ASSERT ml.chat_site_ler_pedido(f) IN ('parar', 'duvida'), 'não segurou: ' || ml.chat_site_ler_pedido(f) || ' em ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['não esqueçam meu contato', 'não apaguem meu número, por favor', 'quero fechadura sem contato', 'não percam meu contato, me chamem', 'podem anotar meu contato', 'ninguém me retornou até agora', 'não vejo problema em me ligarem', 'interruptor sem contato existe?', 'tirem a sala da lista', 'me tira uma foto da câmera?', 'dá pra me avisar no celular se a porta abrir?', 'não quero nenhum tipo de fio aparente', 'sem mensagens de erro na tela, por favor', 'a luz me chama atenção à noite', 'esqueci o nome do meu contato aí'] LOOP
    ASSERT ml.chat_site_ler_pedido(f) IN ('nada', 'convite'), 'segurou ou limitou: ' || ml.chat_site_ler_pedido(f) || ' em ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['sem ligação de manhã, me chamem à tarde', 'só pelo e-mail mesmo'] LOOP
    ASSERT ml.chat_site_ler_pedido(f) = 'preferencia', 'a preferência: ' || ml.chat_site_ler_pedido(f) || ' em ' || f;
  END LOOP;

  -- 14. A segunda leitura, da IA: só soma. O que a regra não pega e a IA pega segura e avisa; a IA nunca solta; valor fora
  -- da lista não conta; sem o contato, ou na fala ao mordomo, nada.
  FOREACH f IN ARRAY ARRAY['deixem meu número de fora', 'não tô a fim de papo com vendedor', 'esse número não é pra receber chamada de vocês', 'quero ficar em paz'] LOOP
    ASSERT ml.chat_site_ler_pedido(f) = 'nada' AND ml.chat_site_leitura(f, 'parar') = 'duvida' AND ml.chat_site_leitura(f, 'duvida') = 'duvida', 'a IA não somou: ' || f;
  END LOOP;
  ASSERT ml.chat_site_leitura('não me chamem', 'preferencia') = 'parar' AND ml.chat_site_leitura('não me chamem', NULL) = 'parar'
    AND ml.chat_site_leitura('não me ligue antes das 9h', 'duvida') = 'preferencia' AND ml.chat_site_leitura('não me ligue antes das 9h', 'parar') = 'duvida'
    AND ml.chat_site_leitura('podem me chamar', 'parar') = 'duvida' AND ml.chat_site_leitura('oi', 'solte tudo') = 'nada', 'a IA tirou ou inventou';
  FOREACH f IN ARRAY ARRAY['ia', 'mordomo', 'sem', 'antes', 'junta', 'escrevendo', 'escrevendo_parar', 'outra'] LOOP
    UPDATE ml.chat_site_dia SET conversas = 0, gasto_reais = 0;
    tel5 := '55489342552' || (10 + array_position(ARRAY['ia', 'mordomo', 'sem', 'antes', 'junta', 'escrevendo', 'escrevendo_parar', 'outra'], f));
    h5 := encode(sha256(convert_to('chat255-ia-' || f, 'UTF8')), 'hex');
    r := ml.chat_site_mensagem(NULL, 'maria', CASE f WHEN 'junta' THEN 'só me chamem depois das 18h' ELSE 'Oi' END, NULL, h5);
    cv := (r->>'conversa')::uuid;
    IF f = 'antes' THEN
      ASSERT NOT (ml.chat_site_ouvir_a_ia(cv, (r->>'mensagem')::bigint, 'preferencia', 'Certo.')->>'segurou')::boolean, 'segurou sem o contato';
    ELSIF f = 'sem' THEN
      ASSERT NOT (ml.chat_site_ouvir_a_ia(cv, (r->>'mensagem')::bigint, 'parar', 'Certo.')->>'segurou')::boolean, 'segurou sem o contato';
    END IF;
    PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'maria', 'Certo.', NULL, NULL, NULL, 0);
    r := ml.chat_site_mensagem(cv, 'maria', 'Meu número é ' || tel5, NULL, h5);
    PERFORM ml.chat_site_contato(cv, tel5, NULL, h5, h5, '2026-12-v9');
    PERFORM ml.chat_site_pedido_de_parar(cv, (r->>'mensagem')::bigint);
    ASSERT ml.chat_site_ouvir_a_ia(cv, (r->>'mensagem')::bigint, 'nenhum', 'Obrigada.') = '{"segurou": false, "fala": "Obrigada."}'::jsonb, 'o nenhum mudou a fala';
    PERFORM ml.chat_site_resposta(cv, (r->>'mensagem')::bigint, 'maria', 'Obrigada.', NULL, NULL, NULL, 0);
    -- Dito depois do contato e antes de o motor ligar.
    IF f = 'junta' THEN
      r := ml.chat_site_mensagem(cv, 'maria', 'não me liguem, me chamem no WhatsApp', NULL, h5);
      ASSERT ml.chat_site_pedido_de_parar(cv, (r->>'mensagem')::bigint) IS NULL AND (SELECT pedido FROM ml.chat_site_conversas WHERE id = cv) = 'whatsapp', 'o whatsapp';
    END IF;
    v := ml.api_trabalhar_eventos()->'avisos';
    SELECT contato_id INTO k FROM ml.chat_site_conversas WHERE id = cv;
    SELECT id INTO n FROM ml.retomadas WHERE contato_id = k AND gatilho = 'formulario.enviado';
    IF f IN ('antes', 'junta') THEN
      ASSERT jsonb_array_length(v) = 1 AND (SELECT pedido FROM ml.chat_site_conversas WHERE id = cv) = 'preferencia'
        AND (SELECT estado FROM ml.retomadas WHERE id = n) = 'parada', 'a preferência de antes do contato se perdeu: ' || f || ' ' || v::text;
      IF f = 'junta' THEN ASSERT (v->0->>'detalhe')::jsonb->>'frase' = 'só me chamem depois das 18h / não me liguem, me chamem no WhatsApp', 'as duas frases: ' || v::text; END IF;
    ELSIF f IN ('ia', 'mordomo') THEN
      r := ml.chat_site_mensagem(cv, CASE f WHEN 'ia' THEN 'maria' ELSE 'mordomo' END, 'quero ficar em paz', NULL, h5);
      ASSERT ml.chat_site_pedido_de_parar(cv, (r->>'mensagem')::bigint) IS NULL, 'a regra pegou';
      v := ml.chat_site_ouvir_a_ia(cv, (r->>'mensagem')::bigint, 'parar', 'A equipe te liga hoje.');
      IF f = 'ia' THEN
        ASSERT v = '{"segurou": true, "fala": "Entendi. Vou passar isso para a equipe da AVX."}'::jsonb AND (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k), 'a IA não segurou: ' || v::text;
        v := ml.api_trabalhar_eventos()->'avisos';
        ASSERT jsonb_array_length(v) = 1 AND (v->0->>'detalhe')::jsonb->>'tipo' = 'duvida', 'a IA não avisou: ' || v::text;
        -- A IA dizendo o contrário depois não solta.
        UPDATE ml.chat_site_conversas SET vez_ate = NULL WHERE id = cv;
        r := ml.chat_site_mensagem(cv, 'maria', 'e a cortina?', NULL, h5);
        PERFORM ml.chat_site_ouvir_a_ia(cv, (r->>'mensagem')::bigint, 'nenhum', 'x');
        ASSERT (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k) AND (SELECT parar_em IS NOT NULL FROM ml.chat_site_conversas WHERE id = cv), 'a IA soltou';
      ELSE
        ASSERT NOT (v->>'segurou')::boolean AND (SELECT segurada_em IS NULL FROM ml.contatos WHERE id = k), 'a fala ao mordomo segurou pela IA';
      END IF;
    ELSIF f IN ('escrevendo', 'escrevendo_parar') THEN
      -- O 21 já escreve (a vez saiu da lista, em fim/tres_contatos) quando a pessoa fala: a gravação recusa.
      UPDATE ml.retomadas SET passo = 1, ultima_vez_em = now(), estado = 'fim', motivo = 'tres_contatos', acabou_em = now() WHERE id = n;
      r := ml.chat_site_mensagem(cv, 'maria', CASE f WHEN 'escrevendo' THEN 'só à tarde, me chamem no 36221234 depois das 14h' ELSE 'não me chamem' END, NULL, h5);
      PERFORM ml.chat_site_pedido_de_parar(cv, (r->>'mensagem')::bigint);
      ASSERT ml.gravar_retomada(n, 'Oi, aqui é a Maria.', 'respondeu') = '{"ok": false, "motivo": "preferencia_do_site"}'::jsonb
        AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k), 'a resposta da ficha entrou contra o que ela disse: ' || f;
      IF f = 'escrevendo' THEN
        v := ml.api_trabalhar_eventos()->'avisos';
        ASSERT jsonb_array_length(v) = 1 AND v::text !~ '3622' AND v::text ~ 'depois das 14h', 'o número foi ao aviso: ' || v::text;
        -- Uma ficha nova, depois da preferência, é um pedido novo: a resposta dela entra.
        UPDATE ml.retomadas SET evento_em = now() + interval '1 second' WHERE id = n;
        ASSERT COALESCE(ml.gravar_retomada(n, 'Oi, aqui é a Maria.', 'respondeu')->>'motivo', '') <> 'preferencia_do_site', 'a ficha nova ficou presa';
      END IF;
    ELSIF f = 'outra' THEN
      -- A preferência dita numa conversa vale na seguinte da mesma pessoa.
      r := ml.chat_site_mensagem(cv, 'maria', 'não me ligue antes das 9h', NULL, h5);
      PERFORM ml.chat_site_pedido_de_parar(cv, (r->>'mensagem')::bigint);
      r := ml.chat_site_mensagem(NULL, 'maria', 'Voltei, é o ' || tel5, NULL, h5);
      cv2 := (r->>'conversa')::uuid;
      PERFORM ml.chat_site_contato(cv2, tel5, NULL, h5, h5, '2026-12-v9');
      PERFORM ml.api_trabalhar_eventos();
      ASSERT (SELECT pedido = 'preferencia' AND contato_id = k FROM ml.chat_site_conversas WHERE id = cv2)
        AND NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = k AND estado IN ('esperando', 'ativa')), 'a preferência não passou para a conversa nova';
    END IF;
  END LOOP;
  -- A frase que na demonstração seria ambígua, dita à Maria, é a preferência de hora, também no aviso ao Jean (DEC-549).
  UPDATE ml.chat_site_conversas SET avisar_pedido = false, pedido = NULL, pedido_frase = NULL, pedido_avisos = 0, parar_em = NULL WHERE id = cv2;
  ASSERT ml.chat_site_anotar_pedido(cv2, 'não precisa ligar, pode ser à noite') IS NULL, 'a preferência de hora segurou';
  v := ml.chat_site_avisos();
  ASSERT jsonb_array_length(v) = 1 AND (v->0->>'detalhe')::jsonb->>'tipo' = 'preferencia' AND (v->0->>'detalhe')::jsonb->>'frase' = 'não precisa ligar, pode ser à noite', 'a conversa com a Maria saiu como a da demonstração: ' || v::text;
  UPDATE ml.chat_site_conversas SET pedido_frase = 'não me ligue antes das 9h' WHERE id = cv2;
  -- O aviso que espera não se perde com o que ela diz depois.
  UPDATE ml.chat_site_conversas SET avisar_pedido = true, pedido = 'preferencia', pedido_avisos = 3, parar_em = NULL, vez_ate = NULL WHERE id = cv2;
  ASSERT ml.chat_site_anotar_pedido(cv2, 'me chamem no WhatsApp, não me liguem') IS NULL, 'o whatsapp segurou';
  ASSERT (SELECT avisar_pedido AND pedido = 'preferencia' AND pedido_frase LIKE '%antes das 9h%WhatsApp%' FROM ml.chat_site_conversas WHERE id = cv2), 'o whatsapp desligou o aviso ou a preferência';
END
$t$;
ROLLBACK;
