-- Dados inventados. Teste: o sql/264 (DEC-515; travas 129, 149 e 150).
--   1. A resposta automática no meio da abertura não descarta a pergunta, e a IA é chamada uma vez, depois dela; a pessoa
--      que escreve no meio tira o resto, como na DEC-346; na dúvida, é pessoa.
--   2. O "número errado" vale como o opt-out; o "não tenho interesse" sai sem pergunta e para o retorno também do lead.
--   3. A saudação do começo segue a hora do envio.
--   4. O recesso com data vira "agora não" até a data, sem IA; sem data, o caminho de sempre.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; b jsonb; f record; i integer; k bigint; a bigint; p bigint; e bigint; rel bigint; v text; d date;
  hs text[]; ks bigint[]; c jsonb := '[]';
BEGIN
  -- ---------- As regras de texto ----------
  ASSERT ml.rapido_demais(repeat('a', 90), 4) AND ml.rapido_demais(repeat('a', 117), 24), 'a saudação em segundos';
  ASSERT NOT ml.rapido_demais('Oi, bom dia', 4) AND NOT ml.rapido_demais(repeat('a', 60), 20) AND NOT ml.rapido_demais(repeat('a', 400), 31)
         AND NOT ml.rapido_demais(repeat('a', 90), -1), 'o que uma pessoa consegue escrever contou como rápido demais';
  FOREACH v IN ARRAY ARRAY['Número errado', 'numero errado.', 'Oi, é engano', 'Foi engano', 'Acho que é engano, desculpe', 'Voces erraram o numero',
      'Boa tarde, você está com o número errado, aqui não é clínica', 'Esse número está errado',
      'você errou o número', 'esse número não é da clínica', 'É engano.', 'Não, é engano', 'Oi! Não é daqui, erraram o número', E'Número errado\nobrigada',
      'Vc mandou mensagem pro número errado', 'Desculpe, esse número não é mais do consultório, é particular', 'NÚMERO ERRADO!!'] LOOP
    ASSERT ml.numero_errado(v), 'o número errado não foi visto: ' || v;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['Não é engano', 'Número errado?', 'Houve um engano no valor do frete', 'Número errado, o certo é 48 3000-' || '0000',
      'Desculpa, mandei no número errado', 'Se não me engano atendemos sim', 'Número errado, chama a recepção', 'Você colocou o número errado da nota',
      'Não é comigo', 'Não tenho interesse', 'Ok', '',
      -- Quem nega o número errado, ou fala de outra coisa: nunca o bloqueio para sempre.
      'Não errou o número, pode falar', 'número errado não, é aqui mesmo', 'não erraram o contato, é da clínica mesmo', 'não está com o número errado',
      'número errado nada, sou eu mesma', 'pensei que era número errado', 'errou o número de profissionais, somos 3', 'vocês erraram o número do CNPJ',
      'o número está errado no site', 'te dei o número errado', 'não é engano', 'número errado na conta', 'engano meu, pode falar',
      'Número errado não', 'Não é número errado não', 'Não, número errado não', 'Acho que não é engano', 'Nao foi engano nao, obrigada', 'Achei que fosse engano',
      'Número errado, brincadeira, pode falar', 'O número errado era o antigo', 'Engano seu, a clínica é aqui sim', 'esse número não é da clínica, é meu, mas pode falar',
      'Se for engano me avisa', 'Vocês erraram o número da sala'] LOOP
    ASSERT NOT ml.numero_errado(v), 'contou como número errado: ' || v;
  END LOOP;
  -- A pessoa que colou ou ditou um texto em segundos (com e sem acento, em maiúsculas) nunca é a automática.
  FOREACH v IN ARRAY ARRAY['Favor não enviar propaganda para este número', 'Solicito a remoção do meu contato da lista de vocês',
      'Isso é spam, vou bloquear e denunciar no Procon', 'Exclua meu número da base', 'Não autorizo o uso do meu número', 'cancela o envio de mensagens',
      'Não perturbe, este é um telefone pessoal', 'Quem é você e como conseguiu meu número', 'Já possuímos sistema',
      'Por favor retirem o nosso telefone do cadastro de vocês', 'Parem de mandar mensagens, isso aqui é um número particular',
      'Vou acionar o Procon se continuarem me procurando', 'Não desejo receber ofertas nesse aparelho, obrigada',
      'De onde vocês tiraram esse número, nunca dei meu contato', 'Quem passou meu telefone pra você não tinha minha permissão',
      'Obrigada, mas a clínica está bem servida com o que tem hoje', 'Apague os meus dados dessa lista imediatamente',
      'Nós já contratamos uma empresa que cuida disso para a gente', 'Não gosto desse tipo de abordagem, por gentileza não insista',
      'Chega de mensagem de vendedor todo santo dia no meu celular', 'Isso parece golpe, não vou responder mais nada por aqui',
      'Quem responde à noite sou eu mesma, depois que fecho o consultório', 'A nossa recepcionista já dá conta de responder todo mundo',
      'Utilizamos outro programa para isso e estamos satisfeitos', 'Vou passar para a minha sócia dar uma olhada e te falo',
      'Nunca pedi esse contato, favor descadastrar o consultório', 'Denunciei o número de vocês por mensagem indesejada',
      'Não faça mais contato comigo, estou de férias com a família', 'Deixem de enviar essas coisas no horário de atendimento',
      'Prefiro que não escrevam mais neste horário', 'Obrigada pelo contato mas a clínica encerrou as atividades', 'Agradecemos o contato, porém não será necessário',
      'Não escrevam mais aqui no horário de atendimento, por favor', 'Deixe de mandar mensagem no expediente',
      'Esse assunto não é comigo, tem que ver com o administrador', 'Quanto custa por mês, me explica direitinho como funciona'] LOOP
    ASSERT ml.pessoa_leu_a_abertura(v) AND ml.pessoa_leu_a_abertura(upper(v)) AND ml.pessoa_leu_a_abertura(ml.texto_plano(v)), 'a pessoa contou como automática: ' || v;
  END LOOP;
  -- A saudação pronta de clínica continua sem contar como pessoa, também com as palavras parecidas.
  FOREACH v IN ARRAY ARRAY['Olá! Seja bem-vindo à Clínica Inventada. Para agendar, remarcar ou cancelar consultas, digite 1. Para falar com a recepção, digite 2.',
      'Oi, aqui é a psicóloga inventada. Este é meu WhatsApp profissional, deixe sua mensagem e assim que possível te respondo.',
      'Agradecemos seu contato. Por favor, informe seu nome completo e o motivo do contato para darmos sequência ao atendimento.',
      'Olá, no momento estamos em atendimento. Não aceitamos ligações, envie sua mensagem por escrito e aguarde.',
      'Bem-vindo! Não aceitamos convênios. Este WhatsApp é exclusivo para contato por mensagem e com hora marcada.',
      'Não envie mais de uma mensagem, pois isso atrasa o atendimento. Responderemos por ordem de chegada.',
      'Olá! Se você já possui cadastro, informe seu CPF. Se é a primeira consulta, informe nome e telefone.',
      'Para tirar dúvidas deixe seu contato que a nossa equipe retorna ainda hoje. Obrigada pela preferência!',
      'Nós utilizamos seus dados conforme a LGPD. Como podemos ajudar?', 'Retirada de exames das 8h às 12h. Solicitações de receita, somente por e-mail.',
      'Pedimos desculpas pelo incômodo, estamos com muitas mensagens e logo você será atendido.',
      'Olá! Sou a assistente virtual da Clínica Inventada. Escolha uma opção: 1 Agendar, 2 Cancelar consulta, 3 Resultado de exames.',
      'Olá, não atendemos aos sábados. Para cancelar o atendimento, avise com 24h de antecedência.',
      'Oi! Obrigada por entrar em contato com a Clínica Inventada. Deixe seu nome, telefone e o assunto que já retornamos.',
      'Agradecemos o seu contato, mas no momento estamos fora do horário de atendimento.', 'Obrigada pelo contato, porém estamos em recesso e retornamos em janeiro.',
      'Não deixe de enviar seu nome completo, em breve retornaremos o seu contato.',
      'Cuidado com golpes! Nunca enviamos boletos por aqui. Em que podemos ajudar?',
      'Olá, eu sou a psicóloga inventada, especialista em exemplos, e meu tempo de resposta é de até 30 minutos. Como posso te ajudar?'] LOOP
    ASSERT NOT ml.pessoa_leu_a_abertura(v) AND (ml.cara_de_saudacao(v) OR ml.resposta_automatica(v) IS NOT NULL), 'a saudação pronta contou como pessoa: ' || v;
  END LOOP;
  ASSERT ml.sem_pergunta_no_nao(E'Tudo bem, obrigada por responder\nse mudar alguma coisa, me chama por aqui. E só por curiosidade, o que vocês usam hoje?')
         = E'Tudo bem, obrigada por responder\nse mudar alguma coisa, me chama por aqui.', 'a pergunta ficou: ' || ml.sem_pergunta_no_nao(E'Tudo bem, obrigada por responder\nse mudar alguma coisa, me chama por aqui. E só por curiosidade, o que vocês usam hoje?');
  ASSERT ml.sem_pergunta_no_nao('Tudo bem, e o que vocês usam?') !~ '\?' AND length(ml.sem_pergunta_no_nao('Tudo bem, e o que vocês usam?')) > 10, 'só a pergunta';
  ASSERT ml.sem_pergunta_no_nao('Tudo bem, obrigada') = 'Tudo bem, obrigada' AND ml.sem_pergunta_no_nao(NULL) IS NULL, 'sem pergunta, igual';
  -- As reticências antes do "?", a pergunta sem o "?", o balão vazio e o que fica.
  ASSERT ml.sem_pergunta_no_nao(E'Tudo bem, obrigada por responder. Se mudar alguma coisa, me chama por aqui\n\nSó por curiosidade, hoje vocês acabaram ficando com o que pra responder os pacientes no WhatsApp?')
         = 'Tudo bem, obrigada por responder. Se mudar alguma coisa, me chama por aqui', 'o caso de 22/12/2026';
  FOREACH v IN ARRAY ARRAY['Vocês acabaram ficando com o que...?', 'Vocês acabaram ficando com o que…?', 'Hoje vocês ficaram com o que... pra responder os pacientes?', 'Hoje vocês ficaram com o que… pra responder?!',
      'Só por curiosidade, qual sistema ficou', 'Me conta o que vocês usam hoje', 'Me diz uma coisa, já têm sistema', 'E o que vocês usam hoje', 'O que vocês acabaram usando', 'com o que ficaram',
      'Vocês acabaram ficando com o que pra responder os pacientes'] LOOP
    ASSERT ml.sem_pergunta_no_nao('Tudo bem, obrigada. ' || v) = 'Tudo bem, obrigada.', 'a pergunta ficou: ' || ml.sem_pergunta_no_nao('Tudo bem, obrigada. ' || v);
    ASSERT ml.sem_pergunta_no_nao(E'Tudo bem, obrigada\n\n' || v || E'\n\nBom trabalho') = E'Tudo bem, obrigada\n\nBom trabalho', 'o balão vazio: ' || ml.sem_pergunta_no_nao(E'Tudo bem, obrigada\n\n' || v || E'\n\nBom trabalho');
    ASSERT ml.sem_pergunta_no_nao(v || E'\n\n' || v) = 'Tudo bem, obrigada por responder. Se mudar alguma coisa, me chama por aqui', 'tudo vazio: ' || v;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['Tudo bem... obrigada por responder', 'Se mudar alguma coisa, me conta por aqui', 'Qualquer coisa me diz por aqui', 'Ele funciona junto com o que vocês usam hoje', 'O que vocês usam continua funcionando', 'O que vocês usam hoje continua funcionando',
      'O link é https://www.exemplo.invalid/teste?origem=maria e é grátis', E'Entendi\ntudo bem\n\nbom trabalho'] LOOP
    ASSERT ml.sem_pergunta_no_nao(v) = v, 'mudou o que não é pergunta: ' || ml.sem_pergunta_no_nao(v);
  END LOOP;
  FOREACH v IN ARRAY ARRAY['Não tenho interesse', 'NAO TENHO INTERESSE, obrigada', 'Não temos interesse no momento', 'Não estou interessada', 'Sem interesse', 'Isso não me interessa', 'Não tenho mais interesse',
      'Obrigada não tenho interesse', 'Bom dia, não temos interesse no momento, obrigada', 'não tenho interesse, já temos sistema', 'No momento não, sem interesse', E'Não, não tenho interesse\nobrigada pelo contato'] LOOP
    ASSERT ml.disse_sem_interesse(v), 'o não claro não foi visto: ' || v;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['Tenho interesse', 'Não é que não tenho interesse', 'Não disse que não tenho interesse', 'Não tenho interesse em site, mas no sistema sim', 'Não tenho interesse no básico, só no completo',
      'Quem disse que não tenho interesse?', 'Não tenho tempo hoje', '', 'Não tenho interesse por enquanto', 'Não tenho interesse. Quero testar', 'Não tenho interesse pelo preço', 'A clínica não tem interesse em ligação',
      'Não tenho interesse no plano anual, prefiro o mensal',
      'Não tenho interesse em trocar de número, como funciona o teste',
      'Não tenho interesse em trocar de número. Quero testar',
      'Não tenho interesse no anual. Quanto é o mensal?',
      'sem interesse no anual, me manda o link do mensal',
      'não me interessa o preço, quero saber se funciona',
      'não estou interessada em robô, e sim na agenda',
      'minha sócia não tem interesse, eu tenho',
      'não tenho interesse por enquanto, me chama em março',
      'Os pacientes não têm interesse em ligar, preferem WhatsApp'] LOOP
    ASSERT NOT ml.disse_sem_interesse(v), 'contou como o não claro: ' || v;
  END LOOP;
  -- A saudação: 8h16, 12h, 18h (Brasília).
  ASSERT ml.saudacao_da_hora('Oi, boa tarde. Maria aqui', '2026-12-21 08:16-03') = 'Oi, bom dia. Maria aqui', 'a tarde às 8h16';
  ASSERT ml.saudacao_da_hora('Bom dia! Sou a Maria', '2026-12-21 12:00-03') = 'Boa tarde! Sou a Maria', 'o bom dia ao meio-dia';
  ASSERT ml.saudacao_da_hora(E'Boa tarde\ntudo bem?', '2026-12-21 18:30-03') = E'Boa noite\ntudo bem?', 'a boa tarde à noite';
  ASSERT ml.saudacao_da_hora('Bom dia! Sou a Maria', '2026-12-21 09:00-03') = 'Bom dia! Sou a Maria', 'a certa mudou';
  ASSERT ml.saudacao_da_hora('Tenha um bom dia', '2026-12-21 15:00-03') = 'Tenha um bom dia', 'mexeu fora do começo';
  -- O recesso.
  d := '2026-12-22';
  ASSERT ml.volta_do_recesso('Estou em recesso, a partir do dia 18/12/2026, com retorno às atividades no dia 04/01/2027.', d) = '2027-01-04', 'a volta, e não o começo';
  ASSERT ml.volta_do_recesso('Estamos em período de recesso, retornamos dia 11/01/27', d) = '2027-01-11', 'o ano com dois números';
  ASSERT ml.volta_do_recesso('Férias coletivas! Voltaremos em 6 de janeiro.', d) = '2027-01-06', 'o mês por extenso, sem o ano';
  ASSERT ml.volta_do_recesso('Estaremos em recesso de 20/12 até 05/01.', d) = '2027-01-06', 'o fim do recesso é a véspera da volta';
  ASSERT ml.volta_do_recesso('Estamos em recesso, voltamos em breve.', d) IS NULL AND ml.volta_do_recesso('Retornamos dia 11/01/27', d) IS NULL
     AND ml.volta_do_recesso('Estamos em recesso, voltamos dia 45/19', d) IS NULL, 'sem data, sem recesso ou data que não existe';
  -- O prazo ("em 1-2 dias úteis") não é data; a data de verdade depois dele continua valendo.
  FOREACH v IN ARRAY ARRAY['Estamos em recesso, retornaremos em 1-2 dias úteis.', 'Estamos em recesso, retornaremos em 1 - 2 dias', 'Férias! Retornamos em 2/3 dias úteis',
      'Estamos em recesso, voltamos a responder em 6/12 horas', 'Estaremos em recesso, respondendo até 3-5 dias úteis', 'Em recesso, retornamos em 1-2 semanas'] LOOP
    ASSERT ml.volta_do_recesso(v, d) IS NULL, 'o prazo virou data: ' || v || ' / ' || ml.volta_do_recesso(v, d);
  END LOOP;
  ASSERT ml.volta_do_recesso('Estamos em recesso. Retornaremos em 1-2 dias úteis após o recesso. Voltamos dia 11/01.', d) = '2027-01-11', 'a data depois do prazo';
  ASSERT ml.volta_do_recesso('Estamos em recesso, voltamos dia 11/01/2028', d) = '2028-01-11', 'o ano escrito';

  -- ---------- A prospecção ----------
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  hs := ARRAY(SELECT encode(sha256(('t264-' || g)::bytea), 'hex') FROM generate_series(1, 8) g ORDER BY g);
  FOR i IN 1 .. 8 LOOP
    c := c || jsonb_build_object('tipo', 'empresa', 'nome', 'Clínica Inventada ' || i, 'numero', '11 3456-' || (2630 + i)::text, 'numero_hmac', hs[i],
                                 'origem', 'pesquisa', 'origem_detalhe', 'teste', 'base_legal', 'teste');
  END LOOP;
  b := jsonb_build_object('papel','prospeccao','negocio','rxsync','objetivo','Prospecção de teste','publico','clínicas','em_nome_de','a RXSync',
         'aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,'roteiro','{"nicho": "clínicas"}'::jsonb,
         'ritmo_prospeccao','{"por_dia": 10, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b, c, E'Bom dia! Sou a Maria, da Empresa Exemplo\nQuem responde o WhatsApp da clínica à noite?');
  ASSERT (r->>'ok')::boolean, 'a prospecção não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  ks := ARRAY(SELECT x.id FROM unnest(hs) WITH ORDINALITY u(h, o) JOIN ml.contatos x ON x.numero_hmac = u.h AND x.missao_id = m ORDER BY u.o);
  -- Um primeiro balão de cada vez, com o ritmo passado.
  FOR i IN 1 .. 8 LOOP
    UPDATE ml.mensagens SET tentou_em = NULL WHERE estado = 'na_fila' AND parte_de IS NULL;
    UPDATE ml.mensagens SET enviada_em = now() - interval '1 hour' WHERE estado = 'enviada';
    SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.acao = 'enviar' AND x.contato_id = ANY (ks);
    ASSERT f.mensagem_id IS NOT NULL, 'o primeiro balão ' || i || ' não saiu';
    ASSERT f.texto = ml.saudacao_da_hora('Bom dia! Sou a Maria, da Empresa Exemplo', now()), 'a saudação do primeiro balão: ' || f.texto;
    PERFORM ml.marcar_enviada(f.mensagem_id, NULL, NULL);
    UPDATE ml.mensagens SET tentou_em = now() WHERE parte_de = f.mensagem_id;   -- a pergunta espera o teste
  END LOOP;
  UPDATE ml.mensagens SET tentou_em = NULL WHERE parte_de IS NOT NULL;
  UPDATE ml.mensagens SET enviada_em = now() WHERE estado = 'enviada';
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE contato_id = ANY (ks) AND estado = 'na_fila' AND parte_de IS NOT NULL) = 8, 'a pergunta de cada um não ficou na fila';

  -- ---------- 1. A automática no meio (o contato 1): a pergunta sai, e a IA é chamada uma vez, depois dela ----------
  k := ks[1];
  SELECT id INTO a FROM ml.mensagens WHERE contato_id = k AND estado = 'enviada';
  SELECT id INTO p FROM ml.mensagens WHERE parte_de = a;
  UPDATE ml.mensagens SET enviada_em = now() - interval '50 seconds' WHERE id = a;
  e := (ml.receber_mensagem(hs[1], hs[1], false, 'Olá, eu sou a psicóloga inventada, especialista em exemplos, e meu tempo de resposta é de até 30 minutos. Como posso te ajudar?', 'texto', '{}')->>'mensagem_id')::bigint;
  UPDATE ml.mensagens SET criada_em = now() - interval '45 seconds' WHERE id = e;
  ASSERT ml.resposta_automatica((SELECT texto FROM ml.mensagens WHERE id = e)) IS NULL AND ml.automatica_da_abertura(e), 'a saudação sem o texto pronto não foi vista';
  ASSERT ml.quem_responde(e)->>'motivo' = 'baloes_saindo', 'a IA não esperou a pergunta: ' || ml.quem_responde(e)::text;
  ASSERT ml.respostas_para_avisar() = '[]', 'a automática avisou "respondeu"';
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.contato_id = k;
  ASSERT f.acao = 'enviar' AND f.mensagem_id = p, 'a pergunta da abertura se perdeu: ' || COALESCE((SELECT estado || '/' || COALESCE(motivo, '-') FROM ml.mensagens WHERE id = p), '?');
  PERFORM ml.marcar_enviada(p, NULL, NULL);
  ASSERT ml.quem_responde(e)->>'motivo' = 'baloes_saindo', 'a IA respondeu antes da vez da fila';
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.contato_id = k;
  ASSERT f.acao = 'reescrever' AND f.entrada_id = e, 'a fila não chamou a IA depois da pergunta';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.contato_id = k), 'a fila chamou a IA duas vezes';
  -- Com o sinal de pessoa da IA, responde (trava 129); sem ele, fica calada.
  ASSERT NOT (ml.calar_resposta_automatica(e, k, true)->>'calar')::boolean, 'calou com o sinal de pessoa da IA';
  ASSERT (ml.calar_resposta_automatica(e, k, false)->>'calar')::boolean, 'a automática não foi calada';
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k) = 'contatado', 'a automática contou como resposta';

  -- A pessoa (o contato 2) que escreve no meio: a pergunta sai da fila, e a IA responde na hora.
  k := ks[2];
  UPDATE ml.mensagens SET enviada_em = now() - interval '50 seconds' WHERE contato_id = k AND estado = 'enviada';
  e := (ml.receber_mensagem(hs[2], hs[2], false, 'Oi, tudo bem', 'texto', '{}')->>'mensagem_id')::bigint;
  UPDATE ml.mensagens SET criada_em = now() - interval '45 seconds' WHERE id = e;
  ASSERT (ml.quem_responde(e)->>'responder')::boolean, 'a pessoa esperou: ' || ml.quem_responde(e)::text;
  ASSERT ml.pergunta_da_abertura_que_ficou(k) = 'Quem responde o WhatsApp da clínica à noite?', 'a pergunta que ficou não foi à IA';
  PERFORM ml.fila_para_enviar(5, ARRAY['', '']);
  ASSERT (SELECT motivo FROM ml.mensagens WHERE contato_id = k AND parte_de IS NOT NULL) = 'respondeu_a_primeira', 'o balão saiu por cima da pessoa';
  -- Também a longa e rápida (ditada) que responde à abertura: pessoa.
  UPDATE ml.mensagens SET texto = 'Olá Maria, a gente já usa um sistema aqui na clínica que responde de noite e está tudo certo com ele' WHERE id = e;
  ASSERT NOT ml.automatica_da_abertura(e), 'a pessoa que ditou contou como automática';
  -- A resposta com as palavras do Jean (trava 127) sai com a saudação que ele escreveu; a dela, com a da hora.
  v := CASE WHEN ml.saudacao_da_hora('Bom dia', now()) = 'Bom dia' THEN 'Boa noite' ELSE 'Bom dia' END;
  FOR i IN 0 .. 1 LOOP
    UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '1 minute' WHERE contato_id = k AND estado = 'na_fila';
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, palavras_do_jean)
    VALUES (k, hs[2], 'saida', v || ', pode ser na terça', 'texto', 'na_fila', i = 0) RETURNING id INTO p;
    SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.mensagem_id = p;
    ASSERT f.acao = 'enviar' AND f.texto = CASE WHEN i = 0 THEN v ELSE ml.saudacao_da_hora(v, now()) END || ', pode ser na terça',
      'a saudação da resposta (palavras do Jean: ' || (i = 0)::text || '): ' || COALESCE(f.acao || ' ' || f.texto, 'não saiu');
  END LOOP;
  UPDATE ml.mensagens SET estado = 'enviada', enviando_em = NULL, enviada_em = now() - interval '1 minute' WHERE id = p;
  -- A mensagem inteira, 4 segundos depois do primeiro balão: a colada de uma pessoa não é a automática, também a que nenhuma
  -- lista conhece (sem nada de saudação); a saudação da clínica é.
  UPDATE ml.mensagens SET criada_em = (SELECT x.enviada_em + interval '4 seconds' FROM ml.mensagens x JOIN ml.lotes l ON l.id = x.lote_id
    WHERE x.contato_id = k AND x.parte_de IS NULL AND x.estado = 'enviada' ORDER BY x.id LIMIT 1) WHERE id = e;
  FOREACH v IN ARRAY ARRAY['Favor não enviar propaganda para este número, obrigada', 'Quem é você e como conseguiu meu número de telefone',
      'Meu marido cuida dessa parte e hoje ele viajou para a praia com as crianças'] LOOP
    UPDATE ml.mensagens SET texto = v WHERE id = e;
    ASSERT ml.rapido_demais(v, 4) AND NOT ml.automatica_da_abertura(e), 'a pessoa que colou o texto contou como automática: ' || v;
  END LOOP;
  UPDATE ml.mensagens SET texto = 'Olá! Bem-vindo à Clínica Inventada. Para agendar ou cancelar consultas, digite 1.' WHERE id = e;
  ASSERT ml.automatica_da_abertura(e), 'a saudação da clínica deixou de contar como automática';
  -- A automática e, logo depois, uma pessoa (o contato 3): vale a pessoa.
  k := ks[3];
  UPDATE ml.mensagens SET enviada_em = now() - interval '50 seconds' WHERE contato_id = k AND estado = 'enviada';
  e := (ml.receber_mensagem(hs[3], hs[3], false, 'Agradecemos o seu contato! Em instantes você será atendido.', 'texto', '{}')->>'mensagem_id')::bigint;
  UPDATE ml.mensagens SET criada_em = now() - interval '46 seconds' WHERE id = e;
  ASSERT ml.baloes_saindo(k), 'a automática não segurou a resposta';
  e := (ml.receber_mensagem(hs[3], hs[3], false, 'Oi, sou a Ana', 'texto', '{}')->>'mensagem_id')::bigint;
  UPDATE ml.mensagens SET criada_em = now() - interval '20 seconds' WHERE id = e;
  ASSERT NOT ml.baloes_saindo(k) AND (ml.quem_responde(e)->>'responder')::boolean, 'a pessoa depois da automática esperou';

  -- ---------- 2. O número errado (o contato 4) ----------
  r := ml.receber_mensagem(hs[4], hs[4], false, 'Número errado', 'texto', '{}');
  ASSERT r->>'acao' = 'confirmar_saida' AND r->>'texto' = ml.texto_fixo('saida', NULL), 'sem a confirmação fixa: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = hs[4]) AND (SELECT estado = 'saiu' AND NOT ativo FROM ml.contatos WHERE id = ks[4]), 'a conversa não fechou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = ks[4] AND estado = 'na_fila'), 'ficou mensagem na fila';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.relacoes WHERE contato_id = ks[4] AND aberta), 'ficou retorno marcado';
  ASSERT ml.receber_mensagem(hs[4], hs[4], false, 'Número errado', 'texto', '{}')->>'acao' = 'nada', 'confirmou duas vezes';
  r := ml.comando_criar_missao(b || jsonb_build_object('objetivo', 'Outra'), jsonb_build_array(c->3), E'Oi, aqui é a Maria\ntudo bem?');
  ASSERT NOT COALESCE((r->>'ok')::boolean, false) OR NOT EXISTS (SELECT 1 FROM ml.contatos WHERE numero_hmac = hs[4] AND ativo), 'abriu outra conversa com o número errado: ' || r::text;
  -- Quem escreveu ao número dela por engano não é bloqueado.
  PERFORM ml.receber_mensagem(repeat('9', 64), repeat('9', 64), false, 'Foi engano', 'texto', '{}');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = repeat('9', 64)), 'bloqueou quem ela nunca procurou';

  -- O "não tenho interesse" de quem já era lead no CRM (o contato 5).
  k := ks[5];
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '10 minutes' WHERE contato_id = k;
  e := (ml.receber_mensagem(hs[5], hs[5], false, 'Vamos ver', 'texto', '{}')->>'mensagem_id')::bigint;
  SELECT id INTO rel FROM ml.relacoes WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = k);
  UPDATE ml.relacoes SET etapa = 'lead' WHERE id = rel;
  PERFORM ml.ajustar_acompanhamento(rel);
  ASSERT (SELECT retorno_em IS NOT NULL FROM ml.relacoes WHERE id = rel), 'o teste não montou o retorno';
  e := (ml.receber_mensagem(hs[5], hs[5], false, 'Não tenho interesse, obrigada', 'texto', '{}')->>'mensagem_id')::bigint;
  r := ml.gravar_resposta(e, k, 'Tudo bem, obrigada por responder. E o que vocês usam hoje?', '', '', '', 'sem_interesse');
  ASSERT (r->>'ok')::boolean, 'não gravou: ' || r::text;
  ASSERT (SELECT string_agg(texto, ' ') FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila') = 'Tudo bem, obrigada por responder.', 'a resposta ao não: ' || COALESCE((SELECT string_agg(texto, ' ') FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila'), '(nada)');
  ASSERT (SELECT etapa = 'perdido' AND NOT aberta AND retornos_parados AND parados_pelo_nao_em IS NOT NULL FROM ml.relacoes WHERE id = rel), 'o cartão do lead que disse não continuou aberto (DEC-607)';
  -- Mudou de ideia: os retornos voltam, menos os que o Jean parou.
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k;
  ASSERT (SELECT etapa = 'lead' AND NOT retornos_parados AND retorno_em IS NOT NULL FROM ml.relacoes WHERE id = rel), 'o interesse de novo não devolveu o retorno';
  UPDATE ml.relacoes SET parados_pelo_jean_em = now(), retornos_parados = true WHERE id = rel;
  PERFORM ml.parar_pelo_nao(k, 'sem_interesse'); PERFORM ml.parar_pelo_nao(k, 'lead');
  ASSERT (SELECT retornos_parados FROM ml.relacoes WHERE id = rel), 'soltou o que o Jean parou';

  -- O "não" que a IA marca como "respondeu" (o contato 3), o contato que já disse não e o recado do Jean.
  k := ks[3];
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '10 minutes' WHERE contato_id = k AND direcao = 'saida';
  e := (ml.receber_mensagem(hs[3], hs[3], false, 'Não tenho interesse', 'texto', '{}')->>'mensagem_id')::bigint;
  e := (ml.receber_mensagem(hs[3], hs[3], false, 'Obrigada', 'texto', '{}')->>'mensagem_id')::bigint;
  r := ml.gravar_resposta(e, k, E'Tudo bem, obrigada\n\nSó por curiosidade, vocês ficaram com o que...?', '', '', '', 'respondeu');
  ASSERT (r->>'ok')::boolean AND (SELECT string_agg(texto, '|') FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila') = 'Tudo bem, obrigada', 'o não claro com a IA no respondeu: ' || r::text;
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k) = 'sem_interesse' AND EXISTS (SELECT 1 FROM ml.sem_interesse WHERE numero_hmac = hs[3] AND negocio = 'rxsync')
     AND (SELECT bool_and(retornos_parados AND retorno_em IS NULL AND parados_pelo_nao_em IS NOT NULL) FROM ml.relacoes WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = k)),
     'o não claro não gravou o sem interesse';
  FOR f IN SELECT * FROM (VALUES (1, 'sem_interesse', 'Tudo bem, obrigada', 'sem_interesse', 'Tudo bem, obrigada'),
      (2, 'respondeu', E'É uma assistente que responde os pacientes.\n\nE o que vocês usam hoje?', 'sem_interesse', 'É uma assistente que responde os pacientes.'),
      (3, '', 'Certo. Me conta o que usam', 'sem_interesse', 'Certo.'),
      -- O recado do Jean depois do "não": a resposta segue como sempre.
      (4, 'respondeu', 'Que bom. Quer ver como funciona?', 'respondeu', 'Que bom. Quer ver como funciona?'),
      (5, 'sem_interesse', 'Tudo bem, obrigada', 'sem_interesse', 'Tudo bem, obrigada'),
      (6, 'interessado', 'Que bom. Quantos atendem aí?', 'interessado', 'Que bom. Quantos atendem aí?')) t(n, est, resp, fica, sai) LOOP
    UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '1 minute' WHERE contato_id = k AND estado = 'na_fila';
    IF f.n = 4 THEN
      b := ml.comando_criar_missao(jsonb_build_object('origem', m, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Um recado inventado, posso te mostrar uma coisa?');
      ASSERT (b->>'ok')::boolean, 'o recado: ' || b::text;
      UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = k AND estado = 'na_fila';
    ELSIF f.n = 5 THEN
      -- O teste roda numa transação só (o now() não anda): o recado fica antes do "não" novo.
      UPDATE ml.mensagens x SET enviada_em = now() - interval '1 hour' FROM ml.lotes l WHERE l.id = x.lote_id AND l.tipo = 'recado' AND x.contato_id = k;
    END IF;
    e := (ml.receber_mensagem(hs[3], hs[3], false, 'Mensagem inventada ' || f.n, 'texto', '{}')->>'mensagem_id')::bigint;
    r := ml.gravar_resposta(e, k, f.resp, '', '', '', f.est);
    ASSERT (r->>'ok')::boolean AND (SELECT estado FROM ml.contatos WHERE id = k) = f.fica, 'o estado no passo ' || f.n || ': ' || (SELECT estado FROM ml.contatos WHERE id = k) || ' ' || r::text;
    ASSERT (SELECT string_agg(texto, '|' ORDER BY id) FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila') = f.sai, 'a resposta no passo ' || f.n || ': ' || (SELECT string_agg(texto, '|') FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila');
  END LOOP;

  -- O "não" claro e o que a IA marcou: só o "respondeu" (ou nada) vira "sem interesse"; com ressalva, vale a IA.
  FOR f IN SELECT * FROM (VALUES (1, 'Não tenho interesse', 'respondeu', 'sem_interesse'), (2, 'Não tenho interesse', '', 'sem_interesse'),
      (3, 'Não tenho interesse em site, mas no sistema sim', 'respondeu', 'respondeu'), (4, 'Não tenho interesse', 'interessado', 'interessado'),
      (5, 'Não tenho interesse', 'agora_nao', 'agora_nao'), (6, 'Não tenho interesse', 'lead', 'lead'), (7, 'Não tenho interesse', 'precisa_do_jean', 'precisa_do_jean')) t(n, texto, est, fica) LOOP
    UPDATE ml.contatos SET estado = 'respondeu' WHERE id = k;
    DELETE FROM ml.sem_interesse WHERE numero_hmac = hs[3];
    UPDATE ml.relacoes SET etapa = 'conversando', aberta = true, fim = NULL, motivo_perda = NULL, retornos_parados = false, parados_pelo_nao_em = NULL
    WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = k);
    UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '1 minute', criada_em = now() - interval '1 minute' WHERE contato_id = k AND estado = 'na_fila';
    UPDATE ml.mensagens SET criada_em = now() - interval '2 minutes' WHERE contato_id = k AND direcao = 'entrada';
    e := (ml.receber_mensagem(hs[3], hs[3], false, f.texto, 'texto', '{}')->>'mensagem_id')::bigint;
    r := ml.gravar_resposta(e, k, 'Tudo bem, obrigada', '', '', '', f.est);
    ASSERT (r->>'ok')::boolean AND (SELECT estado FROM ml.contatos WHERE id = k) = f.fica, 'o não claro, passo ' || f.n || ': ' || (SELECT estado FROM ml.contatos WHERE id = k) || ' ' || r::text;
    ASSERT (SELECT bool_or(parados_pelo_nao_em IS NOT NULL) FROM ml.relacoes WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = k)) = (f.fica = 'sem_interesse'), 'os retornos, passo ' || f.n;
  END LOOP;

  -- O "não" a uma parte só: vale o que a IA marcou, a pergunta da resposta fica e os retornos do lead não param.
  FOREACH v IN ARRAY ARRAY['Não tenho interesse no plano anual, prefiro o mensal',
      'Não tenho interesse em trocar de número, como funciona o teste',
      'Não tenho interesse em trocar de número. Quero testar',
      'Não tenho interesse no anual. Quanto é o mensal?',
      'sem interesse no anual, me manda o link do mensal',
      'não me interessa o preço, quero saber se funciona',
      'não estou interessada em robô, e sim na agenda',
      'minha sócia não tem interesse, eu tenho',
      'não tenho interesse por enquanto, me chama em março',
      'Os pacientes não têm interesse em ligar, preferem WhatsApp'] LOOP
    UPDATE ml.contatos SET estado = 'respondeu' WHERE id = k;
    UPDATE ml.relacoes SET etapa = 'lead', aberta = true, fim = NULL, motivo_perda = NULL, retornos_parados = false, parados_pelo_nao_em = NULL
    WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = k);
    UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '1 minute', criada_em = now() - interval '1 minute' WHERE contato_id = k AND estado = 'na_fila';
    UPDATE ml.mensagens SET criada_em = now() - interval '2 minutes' WHERE contato_id = k AND direcao = 'entrada';
    -- O teto de respostas não é o assunto aqui.
    UPDATE ml.mensagens SET criada_em = now() - interval '3 days', enviada_em = now() - interval '3 days' WHERE contato_id = k AND direcao = 'saida' AND estado = 'enviada' AND texto LIKE 'Entendi.%';
    e := (ml.receber_mensagem(hs[3], hs[3], false, v, 'texto', '{}')->>'mensagem_id')::bigint;
    r := ml.gravar_resposta(e, k, 'Entendi. Quantas pessoas atendem aí?', '', '', '', 'respondeu');
    ASSERT (r->>'ok')::boolean AND (SELECT estado FROM ml.contatos WHERE id = k) = 'respondeu', 'encerrou quem não recusou: ' || v;
    ASSERT (SELECT string_agg(texto, '|') FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila') = 'Entendi. Quantas pessoas atendem aí?', 'cortou a pergunta: ' || v;
    ASSERT NOT (SELECT bool_or(retornos_parados OR parados_pelo_nao_em IS NOT NULL) FROM ml.relacoes WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = k)), 'parou os retornos do lead: ' || v;
  END LOOP;

  -- ---------- 4. O recesso com data (o contato 6), sem data (o 7) e a pessoa (o 8) ----------
  d := (now() AT TIME ZONE 'America/Sao_Paulo')::date + 20;
  k := ks[6];
  UPDATE ml.mensagens SET enviada_em = now() - interval '3 seconds' WHERE contato_id = k AND estado = 'enviada';
  r := ml.receber_mensagem(hs[6], hs[6], false, 'Agradecemos a sua mensagem. Estamos em período de recesso, retornamos dia ' || to_char(d, 'DD/MM/YY') || '. Deixe seu nome e recado, responderemos na volta.', 'texto', '{}');
  ASSERT r->>'acao' = 'nada' AND r->>'aviso' IS NULL, 'o recesso foi à IA: ' || r::text;
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k) = 'agora_nao', 'não marcou o agora não';
  ASSERT (SELECT etapa = 'agora_nao' AND volta_em = d AND aberta AND (retorno_em AT TIME ZONE 'America/Sao_Paulo')::date = d
          FROM ml.relacoes WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = k)), 'a volta não ficou na data';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.escaladas WHERE contato_id = k), 'o recesso abriu escalada';
  -- A pergunta da abertura ainda sai, e a fila não chama a IA por ele.
  UPDATE ml.mensagens SET criada_em = now() - interval '45 seconds' WHERE contato_id = k AND direcao = 'entrada';
  UPDATE ml.mensagens SET enviada_em = now() - interval '50 seconds' WHERE contato_id = k AND estado = 'enviada';
  SELECT * INTO f FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.contato_id = k;
  ASSERT f.acao = 'enviar', 'a pergunta não saiu com o recesso';
  PERFORM ml.marcar_enviada(f.mensagem_id, NULL, NULL);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(5, ARRAY['', '']) x WHERE x.contato_id = k), 'a fila chamou a IA pelo recesso';
  ASSERT (SELECT (retorno_em AT TIME ZONE 'America/Sao_Paulo')::date FROM ml.relacoes WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = k)) = d, 'a pergunta mudou a volta';
  UPDATE ml.mensagens SET enviada_em = now() - interval '3 seconds' WHERE contato_id IN (ks[7], ks[8]) AND estado = 'enviada';
  ASSERT ml.receber_mensagem(hs[7], hs[7], false, 'Agradecemos a sua mensagem. Estamos em período de recesso de fim de ano, retornamos em breve. Deixe seu nome e recado.', 'texto', '{}')->>'acao' = 'ia', 'sem data, mudou o caminho';
  ASSERT ml.receber_mensagem(hs[8], hs[8], false, 'Estamos de férias, voltamos dia ' || to_char(d, 'DD/MM') || ', me chama lá', 'texto', '{}')->>'acao' = 'ia', 'a pessoa que avisa as férias não foi à IA';
END
$t$;
ROLLBACK;
