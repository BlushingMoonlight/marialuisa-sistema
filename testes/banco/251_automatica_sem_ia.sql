-- Dados inventados. Teste: o sql/251 (DEC-500; travas 129 e 80).
--   1. A pessoa no passado não é texto pronto ("Estava fora do horário de atendimento, desculpe. Atendemos sim.").
--   2. O sinal de pessoa no texto; e o corte antes da IA saiu (a ml.calar_antes_da_ia não existe: trava 129).
--   3. A espera das retidas confere a hora e o sinal de pessoa: o texto pronto sem a hora ganha a espera.
--   4. O "respondeu" do 93 não conta a resposta automática: a marcada nunca, a de texto pronto só depois de 3 minutos, e
--      a pessoa que escreve depois da automática é avisada.
--   5. A fila do 22 retém o campo por preencher de qualquer origem, com o aviso da mensagem retida; a que o Jean soltou sai.
--   6. O lead sem mensagem fica sem frase (nada de "especialidade X").
--   7. Só o texto pronto inteiro conta como automático na espera das retidas (ml.so_texto_pronto): qualquer sobra ("Não
--      estamos atendendo representantes", "Bem-vindo ao consultório, já temos sistema.", o emoji) é de pessoa, também na
--      primeira entrada depois da abertura, sem limite de tempo; a mensagem só de ausência, só de saudação ou só o
--      horário continua automática.
BEGIN;
DO $t$
DECLARE r jsonb; m bigint; k bigint; k2 bigint; k3 bigint; e1 bigint; esc bigint; s1 bigint; v_txt text; n integer;
  h CONSTANT text := repeat('c', 64); h2 CONSTANT text := repeat('d', 64); h3 CONSTANT text := repeat('e', 64);
BEGIN
  -- ---------- 1. A pessoa no passado ----------
  ASSERT ml.resposta_automatica('Estava fora do horário de atendimento, desculpe. Atendemos sim.') IS NULL, 'a pessoa no passado';
  ASSERT ml.resposta_automatica('Fiquei fora do expediente ontem, mas atendemos sim') IS NULL, 'o fiquei';
  -- O texto pronto continua.
  ASSERT ml.resposta_automatica('Estamos fora do horário de atendimento. Em breve retornaremos.') = 'ausencia', 'a ausência de sempre';
  ASSERT ml.resposta_automatica('Desculpe, estamos fora do horário de atendimento.') = 'ausencia', 'a ausência que pede desculpa';

  -- ---------- 2. O sinal de pessoa e a calada antes da IA ----------
  FOREACH v_txt IN ARRAY ARRAY['Estamos fora do horário de atendimento, mas eu vi sua mensagem',
      'Não temos interesse. Estamos fora do horário de atendimento.', 'Número errado. Retornaremos assim que possível.',
      'Por favor, me remova da lista', 'Sim, atendemos', 'É robô?'] LOOP
    ASSERT ml.texto_de_pessoa(v_txt), 'o sinal de pessoa não apareceu: ' || v_txt;
  END LOOP;
  FOREACH v_txt IN ARRAY ARRAY['Estamos fora do horário de atendimento. Em breve retornaremos.',
      'Olá! Seja bem-vindo à Clínica Exemplo. Como podemos ajudar?', 'Horário de atendimento: segunda a sexta, 8h às 18h.',
      'Desculpe, estamos fora do horário de atendimento.', 'Recebemos sua mensagem e logo retornamos.'] LOOP
    ASSERT NOT ml.texto_de_pessoa(v_txt), 'o texto pronto virou pessoa: ' || v_txt;
  END LOOP;

  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'avx', 'em_andamento', 'teste', 'teste', 'AVX', true) RETURNING id INTO m;
  UPDATE ml.missoes SET janela = NULL WHERE id = m;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (m, 'empresa', 'Clínica Inventada', '5500000' || '251001', h, 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, criada_em)
  VALUES (k, h, 'saida', 'Abertura inventada.', 'enviada', now() - interval '2 minutes', now() - interval '3 minutes');
  -- O corte antes da IA saiu (trava 129): a função não existe, e a mensagem automática na hora é só a do texto pronto.
  ASSERT NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                     WHERE n.nspname = 'ml' AND p.proname = 'calar_antes_da_ia'), 'a ml.calar_antes_da_ia voltou';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k, h, 'entrada', 'Estamos fora do horário de atendimento, mas eu vi sua mensagem.', 'recebida', now() - interval '1 minute')
  RETURNING id INTO e1;
  ASSERT ml.mensagem_automatica(e1) IS NULL, 'o texto de pessoa contou como automático';
  UPDATE ml.mensagens SET texto = 'Olá! Seja bem-vindo à Clínica Inventada. Como podemos ajudar?' WHERE id = e1;
  ASSERT ml.mensagem_automatica(e1) = 'saudacao', 'a saudação na hora não contou';
  -- Nada é marcado por essa conferência (só o 21, depois da IA, marca).
  ASSERT (SELECT automatica IS NULL FROM ml.mensagens WHERE id = e1) AND (SELECT so_robo_em IS NULL FROM ml.contatos WHERE id = k), 'marcou';

  -- ---------- 3. A espera das retidas: a hora e o sinal de pessoa ----------
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (m, 'empresa', 'Consultório Inventado', '5500000' || '251002', h2, 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO k2;
  -- O texto pronto de uma pessoa, sem a hora (ela escreveu 1 dia depois da abertura, e não é a primeira entrada).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, criada_em)
  VALUES (k2, h2, 'saida', 'Abertura inventada.', 'enviada', now() - interval '2 days', now() - interval '2 days');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k2, h2, 'entrada', 'Oi, tudo bem.', 'recebida', now() - interval '1 day 2 hours');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k2, h2, 'entrada', 'Recebemos sua mensagem e logo retornamos.', 'recebida', now() - interval '3 hours') RETURNING id INTO e1;
  ASSERT ml.mensagem_automatica(e1) IS NULL, 'o texto pronto sem a hora contou como automático';
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, frase, retida_em)
  VALUES (k2, e1, 'perguntar', 'retida', 'Uma resposta que não passou na conferência.', now() - interval '3 hours') RETURNING id INTO esc;
  ASSERT jsonb_array_length(ml.retidas_para_lembrar()) = 1, 'a espera não saiu para a pessoa sem a hora';
  -- Na hora (a abertura 1 minuto antes) e sem sinal de pessoa: automática, sem espera.
  DELETE FROM ml.mensagens WHERE contato_id = k2 AND direcao = 'saida' AND estado = 'na_fila';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, criada_em)
  VALUES (k2, h2, 'saida', 'Outra inventada.', 'enviada', now() - interval '3 hours 1 minute', now() - interval '3 hours 1 minute');
  ASSERT ml.mensagem_automatica(e1) = 'ausencia', 'o texto pronto na hora não contou';
  UPDATE ml.escaladas SET espera_em = NULL WHERE id = esc;
  ASSERT jsonb_array_length(ml.retidas_para_lembrar()) = 0, 'a espera saiu para a automática na hora';
  -- Na hora, com sinal de pessoa no texto: a espera sai.
  UPDATE ml.mensagens SET texto = 'Recebemos sua mensagem sim.' WHERE id = e1;
  UPDATE ml.escaladas SET espera_em = NULL WHERE id = esc;
  ASSERT ml.mensagem_automatica(e1) IS NULL, 'o sim contou como automático';

  -- ---------- 4. O "respondeu" do 93 ----------
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (m, 'empresa', 'Clínica Teste', '5500000' || '251003', h3, 'pesquisa', 'teste', 'teste', 'contatado') RETURNING id INTO k3;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, criada_em)
  VALUES (k3, h3, 'saida', 'Abertura inventada.', 'enviada', now() - interval '3 hours', now() - interval '3 hours');
  -- O texto pronto ainda não conferido pelo 21 (menos de 3 minutos): sem aviso.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k3, h3, 'entrada', 'Estamos fora do horário de atendimento. Em breve retornaremos.', 'recebida', now() - interval '1 minute')
  RETURNING id INTO e1;
  r := ml.respostas_para_avisar();
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(r) x WHERE (x->>'contato_id')::bigint = k3), 'avisou o texto pronto antes do 21';
  -- O 21 marcou: nunca avisa, nem depois dos 3 minutos.
  UPDATE ml.mensagens SET automatica = 'ausencia', criada_em = now() - interval '5 minutes' WHERE id = e1;
  r := ml.respostas_para_avisar();
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(r) x WHERE (x->>'contato_id')::bigint = k3), 'avisou a automática marcada';
  -- A pessoa escreve logo depois da automática: avisa (a automática não esconde a pessoa).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k3, h3, 'entrada', 'Oi, aqui é a recepção, pode falar.', 'recebida', now());
  r := ml.respostas_para_avisar();
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(r) x WHERE (x->>'contato_id')::bigint = k3), 'a pessoa depois da automática não foi avisada';

  -- ---------- 5. O campo por preencher na fila do 22 ----------
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
  VALUES (k3, h3, 'saida', 'Me manda em [e-mail] que eu te envio', 'texto', 'na_fila') RETURNING id INTO s1;
  SELECT count(*) INTO n FROM ml.desmentidos_na_fila() d WHERE d.mensagem_id = s1 AND d.acao = 'retida' AND d.motivo LIKE '%campo por preencher%';
  ASSERT n = 1, 'o campo na fila não foi retido com o aviso';
  ASSERT (SELECT estado = 'retida' AND motivo = 'marcador' FROM ml.mensagens WHERE id = s1), 'a mensagem não ficou retida';
  -- A que o Jean soltou sai como está.
  UPDATE ml.mensagens SET estado = 'na_fila', motivo = NULL, liberada_pelo_jean = true WHERE id = s1;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.desmentidos_na_fila() d WHERE d.mensagem_id = s1), 'a solta foi retida de novo';
  ASSERT (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = s1), 'a solta saiu da fila';
  -- Sem campo, nada.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
  VALUES (k3, h3, 'saida', 'deixa eu ver isso direitinho e te respondo', 'texto', 'na_fila') RETURNING id INTO s1;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.desmentidos_na_fila() d WHERE d.mensagem_id = s1), 'a espera sem campo foi retida';

  -- ---------- 6. O lead sem mensagem ----------
  ASSERT ml.anotar_lead_do_evento('rxsync', 'mini_teste.concluido',
    jsonb_build_object('evento_id', 'ev-251-1', 'ocorrido_em', now()::text, 'pessoa', jsonb_build_object('nome', 'Ana Teste', 'telefone', '5500000251004'),
                       'dados', jsonb_build_object('especialidade', 'ortopedia')), 'f' || repeat('1', 63), false), 'o lead não foi anotado';
  ASSERT (SELECT frase IS NULL FROM ml.leads_novos WHERE marca = 'rxsync' ORDER BY id DESC LIMIT 1), 'a especialidade virou frase';
  ASSERT ml.anotar_lead_do_evento('rxsync', 'formulario.enviado',
    jsonb_build_object('evento_id', 'ev-251-2', 'ocorrido_em', now()::text, 'pessoa', jsonb_build_object('nome', 'Bia Teste', 'telefone', '5500000251005'),
                       'dados', jsonb_build_object('mensagem', 'Quero ver a demonstração', 'especialidade', 'pediatria')), 'f' || repeat('2', 63), false), 'o lead com mensagem';
  ASSERT (SELECT frase = 'Quero ver a demonstração' FROM ml.leads_novos WHERE marca = 'rxsync' ORDER BY id DESC LIMIT 1), 'a mensagem não ficou como frase';
  -- ---------- 7. Só o texto pronto inteiro é calado antes da IA ----------
  FOREACH v_txt IN ARRAY ARRAY['Não estamos atendendo representantes',
      'Não estamos atendendo representantes, obrigado',
      'Fora do horário de atendimento, retornaremos em breve. Já temos sistema',
      'Estamos fora do horário de atendimento, mas já usamos outro sistema obrigado',
      'Agora estamos fora do horário de atendimento, fala com a recepção amanhã',
      'Fora do horário de atendimento. Fale com a doutora no 47 99999-0000',
      'Nosso horário de atendimento é de seg a sex. Pode vir',
      'Não estamos atendendo no momento, procure outra clínica',
      'Fora do expediente. Já temos fornecedor',
      'Estamos ausentes. Não temos interesse',
      'Horário de atendimento: segunda a sexta, 8h às 18h. Manda o material por e-mail',
      'Esta é uma mensagem automática. A clínica fechou',
      'Recebemos sua mensagem. Pode mandar o orçamento',
      'Olá! Seja bem-vindo à Clínica Exemplo. Já temos automação',
      -- Os da segunda revisão do #317: o nome do lugar para na primeira pontuação, e o emoji e o dia depois do "fora do
      -- horário" são sobra.
      'Bem-vindo à Clínica Sorriso, não precisamos.',
      'Bem-vindo ao consultório, já temos sistema.',
      'Obrigado por entrar em contato com a Clínica, dispensamos.',
      'Olá! Seja bem-vindo à Clínica Exemplo. Já temos.',
      'Fora do horário de atendimento 👎',
      'Fora do horário de atendimento. Segunda às 10h.'] LOOP
    ASSERT NOT ml.so_texto_pronto(v_txt), 'a sobra contou como texto pronto: ' || v_txt;
  END LOOP;
  -- O boas-vindas e o "obrigado por entrar em contato com" com sobra também não são texto pronto (o 21, depois da IA).
  FOREACH v_txt IN ARRAY ARRAY['Bem-vindo à Clínica Sorriso, não precisamos.', 'Bem-vindo ao consultório, já temos sistema.',
      'Obrigado por entrar em contato com a Clínica, dispensamos.', 'Olá! Seja bem-vindo à Clínica Exemplo. Já temos.'] LOOP
    ASSERT ml.resposta_automatica(v_txt) IS NULL, 'o boas-vindas com sobra virou texto pronto: ' || v_txt;
  END LOOP;
  FOREACH v_txt IN ARRAY ARRAY['Estamos fora do horário de atendimento. Em breve retornaremos.',
      'Desculpe, estamos fora do horário de atendimento.',
      'Olá! No momento não estamos disponíveis. Retornaremos o seu contato assim que possível.',
      'Obrigado pela mensagem! Nosso horário de atendimento é de segunda a sexta, das 8h às 18h.',
      'Horário de atendimento: segunda a sexta, 8h às 18h. Sábado, 8h às 12h.',
      'Esta é uma mensagem automática.',
      'Olá! Seja bem-vindo à Clínica Exemplo. Como podemos ajudar?',
      'Olá, bem-vinda ao Consultório Exemplo! Em que podemos te ajudar hoje?',
      'Confira nosso catálogo: https://exemplo.com/catalogo',
      'Agradecemos o seu contato! Em instantes você será atendido.',
      'Recebemos sua mensagem e logo retornamos.',
      'Obrigado por entrar em contato conosco!'] LOOP
    ASSERT ml.so_texto_pronto(v_txt), 'o texto pronto inteiro não contou: ' || v_txt;
  END LOOP;
  -- A primeira entrada depois da abertura (sem limite de tempo): a sobra é de pessoa; só a ausência inteira é automática.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (m, 'empresa', 'Clínica Sete', '5500000' || '251007', 'a' || repeat('7', 63), 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, criada_em)
  VALUES (k, 'a' || repeat('7', 63), 'saida', 'Abertura inventada.', 'enviada', now() - interval '3 days', now() - interval '3 days');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k, 'a' || repeat('7', 63), 'entrada', 'x', 'recebida', now()) RETURNING id INTO e1;
  FOREACH v_txt IN ARRAY ARRAY['Não estamos atendendo representantes', 'Não estamos atendendo representantes, obrigado',
      'Fora do horário de atendimento, retornaremos em breve. Já temos sistema',
      'Estamos fora do horário de atendimento, mas já usamos outro sistema obrigado',
      'Agora estamos fora do horário de atendimento, fala com a recepção amanhã',
      'Fora do horário de atendimento. Fale com a doutora no 47 99999-0000',
      'Nosso horário de atendimento é de seg a sex. Pode vir',
      'Bem-vindo à Clínica Sorriso, não precisamos.', 'Bem-vindo ao consultório, já temos sistema.',
      'Obrigado por entrar em contato com a Clínica, dispensamos.', 'Olá! Seja bem-vindo à Clínica Exemplo. Já temos.',
      'Fora do horário de atendimento 👎', 'Fora do horário de atendimento. Segunda às 10h.'] LOOP
    UPDATE ml.mensagens SET texto = v_txt WHERE id = e1;
    ASSERT ml.mensagem_automatica(e1) IS NULL, 'a espera das retidas viu a pessoa como automática: ' || v_txt;
  END LOOP;
  UPDATE ml.mensagens SET texto = 'Olá! No momento não estamos disponíveis. Retornaremos o seu contato assim que possível.' WHERE id = e1;
  ASSERT ml.mensagem_automatica(e1) = 'ausencia', 'a ausência só não contou na espera';
  UPDATE ml.mensagens SET texto = 'Olá! Seja bem-vindo à Clínica Exemplo. Como podemos ajudar?' WHERE id = e1;
  ASSERT ml.mensagem_automatica(e1) = 'saudacao', 'a saudação só não contou na espera';
END
$t$;
ROLLBACK;
