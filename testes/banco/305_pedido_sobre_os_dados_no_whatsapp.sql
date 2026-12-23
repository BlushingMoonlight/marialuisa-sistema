-- Dados inventados. Teste do sql/305 (DEC-558, travas 59 e 69): no WhatsApp, só o pedido claro de não usar ou apagar os dados
-- pausa e vai ao Jean como LGPD; na dúvida, a conversa segue e ele é avisado; a conversa normal nunca pausa.
BEGIN;
-- A missão da empresa fica em andamento sem montar a cerca inteira (o teste dela é o 75 e o 267).
ALTER TABLE ml.missoes DISABLE TRIGGER missoes_da_cerca;
DO $t$
DECLARE f text; r jsonb; v jsonb; e boolean; i int := 0; mi bigint; k bigint; k2 bigint; s bigint; m bigint; n bigint; h text; ini timestamptz;
  c_claro text[] := ARRAY['de onde tiraram meu número? apaguem',
      'recebi mensagem de vocês, apaguem meus dados','recebi uma mensagem de vocês, apaguem meu número','recebi uma ligação de vocês, apaguem meus dados','recebi um contato de vocês e quero que apaguem meus dados','recebi uma mensagem de vocês hoje. Por favor, excluam meu contato','recebi mensagem no meu whatsapp, não usem meu número','vocês colocaram meu número numa lista, apaguem','colocaram meu contato numa lista de vocês, removam','foi um erro me chamarem, apaguem meus dados','me chamaram por erro, apaguem meus dados','não sei como conseguiram meu número, apaguem','não sei como conseguiram meu contato, apaguem por favor','não sei onde pegaram meu telefone. Excluam!','como conseguiram meu número? apaguem meus dados','vocês têm meu número, apaguem','coloquei meu número no site de vocês, apaguem meus dados',
      'se não apagarem meus dados vou processar','se vocês não apagarem meus dados, vou no Procon','apaguem meus dados e mandem a confirmação por e-mail',
      'não usem meu número','não quero que usem meus dados','quero que apaguem tudo sobre mim','apaguem meu nome','apaguem meu número','Boa tarde, por favor apaguem meus dados',
      'apaguem, por favor, meus dados','podem excluir meus dados?','não autorizo o uso dos meus dados','quem passou meu número? apaguem meu contato','solicito a exclusão dos meus dados, com base na LGPD','apaga meu número por favor',
      'não guardem meus dados','parem de usar meu telefone','exijo a remoção do meu telefone','não compartilhem meus dados','não tenho interesse, apaguem meus dados','quero apagar meus dados',
      'quero excluir todos os meus dados','apaguem tudo sobre mim','gostaria que meus dados fossem apagados','excluam qualquer dado meu','apaguem meu telefone do cadastro de vocês','excluam meu número do sistema de vocês',
      'já fechei com outra empresa, apaguem meus dados','removam minhas informações','deletem meus dados pessoais','não usem mais meu número','apaguem todos os meus dados do sistema','não vendam meus dados',
      'apaguem meu nome e meu telefone','sou paciente e quero que apaguem meus dados','quero meus dados apagados','apaga meus dados','vcs podem apagar meus dados?','não quero mais nada, excluam meu contato',
      'parem de usar meus dados','não quero que fiquem com meus dados'];
  c_duvida text[] := ARRAY['não usem meu telefone, me chamem no whatsapp','não usem meu número, chamem no da clínica','não usem meu número, chamem a recepção','não usem meu celular, mandem e-mail','não usem meu número. O da clínica é 0000','não usem meu número, é da minha mãe','passaram meu contato pro instalador, removam',
      'recebi um erro ao apagar meus dados','recebi um código ao apagar meus dados','recebi um aviso quando fui apagar meus dados','recebi mensagem de erro ao excluir meus dados','coloquei meus dados e não apaga','coloquei meu número e não consigo apagar meus dados','deu erro quando fui excluir meus dados','aparece erro ao excluir meus dados','deu um erro, apaga meus dados',
      'não usem meu número, liguem na recepção','não use meu telefone, fale com a secretária','não usem meu telefone, prefiro e-mail','não usem meu whatsapp, mandem no e-mail','não usem meu whatsapp, mandem no email','não usem meu contato. falem com o Dr. Paulo','não usem meu número, falem com a minha secretária','não usem meu número, chamem pela clínica','não consigo apagar meus dados','deu erro ao apagar meus dados','cliquei no botão de apagar meus dados','a tela de excluir meus dados não abre','preenchi tudo, apaga meus dados','estou testando, apaga meus dados','apaguem meu número antigo e o novo também',
      'esqueçam que deixei meu número','esse número não é meu, apaguem','passei o número errado, apaga por favor','quero que meu número suma do sistema de vocês','quero ser esquecido','apaguem tudo o que eu disse',
      'joguem fora meu número','não têm minha permissão pra usar meus dados','me apaguem do sistema de vocês','não passem meu telefone pra ninguém','retiro meu consentimento','apaguem essa conversa e meu número',
      'como faço para apagar meus dados?','podem excluir meu cadastro de vocês?','não quero meu número com vocês','quero que esqueçam de mim','caso não feche, excluam meus dados','tirem meu nome do cadastro de vocês',
      'quero exercer meu direito ao esquecimento','passei meu número errado, apaguem'];
  -- As 12 primeiras são da revisão do #375; as outras, da mesma família.
  c_normal text[] := ARRAY['desconsidere minha mensagem','esquece minha mensagem anterior','apaga minha mensagem anterior, mandei errado','não deixe minha conversa sem resposta','desconsidera meu número anterior, é esse aqui','não passe meu contato pro instalador, eu ligo',
      'tira meu nome da mensagem de boas vindas','não envie meu cadastro ainda','não coloquem meu nome no orçamento, coloquem o da empresa','tira meu nome da lista de espera','não salva meu cadastro','preciso excluir minha conta e criar outra',
      'não usem meu nome no contrato, usem o da empresa','não mande nada no meu número pessoal, mande no da clínica','apaga meu cadastro antigo, fiz um novo','excluam meu número velho, o novo é este','apaguem meu número por enquanto','não usem meu número depois das 18h',
      'não usem meu telefone para ligação, só mensagem','pode apagar meu nome da agenda da clínica','tira meu telefone do rodapé do site','tira meu número do anúncio','não use meu nome na mensagem','remove meu número do grupo',
      'apaga meus dados da planilha que mandei','apaga meus dados de teste','quero apagar meus dados de teste e começar de novo','apaguem meus dados antigos, vou mandar os novos','não guardem meus dados ainda, vou corrigir','não apaguem meus dados',
      'não quero que apaguem meus dados','se eu cancelar, vocês apagam meus dados?','quando eu sair, vocês apagam meus dados?','como faço para apagar meus dados?','onde apago meus dados no painel?','vocês usam meus dados para quê?',
      'não usem meus dados bancários antigos, troquei de banco','não uso meus dados móveis','não quero usar meus dados móveis','a paciente pediu: apaguem meus dados','minha paciente disse apaguem meus dados','ela falou não usem meu número',
      'apaga meu contato, esse é o da recepção','não deixem meu número no material','não divulguem meu número ainda','esquece meu orçamento','esquece o que eu disse','desconsidera meu pedido',
      'remova meu usuário e crie outro','apaguem meu telefone fixo e coloquem o celular','não compartilhem meus dados antes de eu assinar','não passe meus dados pra frente sem me avisar','guarda meu número','salva meu contato',
      'anota meu telefone','não perde meu contato','não esquece meu nome','não excluam meu cadastro','quero mudar meus dados','quero corrigir meus dados',
      'meus dados estão errados','enviei meus dados errados, apaga','mandei meus dados errados, desconsidera','tira meu e-mail da cópia','não mande no meu e-mail, mande no meu whats','exclui meu agendamento',
      'apaga minha conversa de teste','quero apagar o histórico','apaga essa conversa','limpa essa conversa e começa de novo','não usem minha foto','tira minha foto do site',
      'apaga essa foto','apaga o áudio que mandei','apaga isso','apaga','exclui','esquece',
      'deixa pra lá','cancela meu teste','quero cancelar minha conta','quero encerrar minha conta','excluir minha conta','como excluo minha conta?',
      'não quero meu nome aparecendo pro paciente','não quero que a assistente use meu nome','não quero que a assistente mande meu número pros pacientes','tira meu número da assistente','remove meu whatsapp da conexão','desconecta meu número',
      'quero trocar meu número','troca meu número','quero tirar meu número e colocar o da secretária','apaga meu número e coloca o da secretária','meu número mudou, apaga o anterior','apaguem o número antigo',
      'excluam os dados do paciente','apaguem o cadastro da minha funcionária','tirem a doutora do sistema','não usem os dados dela','vocês guardam meus dados?','meus dados ficam onde?',
      'é seguro passar meus dados?','não vou passar meus dados','não quero passar meus dados','não tenho meus dados aqui','já passei meus dados','quem tem acesso aos meus dados?',
      'vocês vendem meus dados?','vocês não usam meus dados, né?','posso apagar meus dados depois?','consigo excluir meus dados pelo painel?','o que acontece com meus dados se eu cancelar?','podem usar meu número',
      'podem usar meus dados','pode guardar meus dados','autorizo o uso dos meus dados','não tem problema usar meu número','não precisa apagar meus dados','não precisa usar meu nome',
      'me chama pelo meu nome','não me chame pelo meu nome completo','esse número não é meu, usa o outro','usa meu outro número','não é meu número','meu número é outro',
      'perdi meu número','bloquearam meu número','meu número foi clonado','apaga a luz','apaga tudo da agenda de amanhã','exclui meu horário de amanhã',
      'remove meu nome da fila','tira meu nome dessa consulta','não coloca meu nome','não publiquem meu nome','não citem meu nome na indicação','não digam meu nome para ela',
      'não falem meu nome','quero saber quais dados vocês têm','manda meus dados de acesso','esqueci meus dados de acesso','apaga meus dados de acesso','quero limpar meus dados de exemplo',
      'tirem meus dados do contrato','retira meu nome da nota','tira meu CPF da nota','apaguem meu endereço, mudei','não mandem meu endereço para o entregador','passa meu contato pro técnico',
      'não passa meu contato pro técnico hoje','se não der, apaga meu cadastro','caso não feche, excluam meus dados','só apaguem meus dados se eu não assinar','primeiro me responde, depois apaga meus dados','amanhã apaguem meus dados',
      'ainda não apaguem meus dados','apaguem meus dados depois do teste','não usem meu número agora, estou em consulta','não liguem no meu número agora','usem meus dados só no contrato','não usem meus dados errados',
      'apaguem meu número errado','não usem meu número, usem o da recepção','não use meu número para o teste','tira meus dados desse orçamento','não coloquem meus dados no anúncio','não quero que meu número apareça na tela',
      'exclui meu contato duplicado','apaga meu número repetido','não compartilhem meu número com a paciente',
      'se não apagarem meus dados, tudo bem','apaguem meu número antigo e o novo é este','apaga meu número antigo e coloca o novo',
      'recebi um erro no painel','recebi o código, coloquei meu número e deu certo','colocaram meu número na agenda da clínica, apaguem','colocaram meu contato no anúncio errado','não sei como conseguiram meu número','recebi mensagem de vocês, quero saber mais'];
BEGIN
  -- 0. O leitor do chat do site, com os jeitos de pedir achados na revisão da DEC-554.
  FOREACH f IN ARRAY ARRAY['gostaria que meus dados fossem apagados','esse número não é meu, apaguem','passei o número errado, apaga por favor','não têm minha permissão pra usar meus dados','excluam qualquer dado meu','quero que meu número suma do sistema de vocês','quero ser esquecido','quero excluir minha conta','apaguem tudo o que eu disse','joguem fora meu número','quero sair, apaga tudo que eu te passei','quero sair, apaga a demonstração e meu nome','passei meu número errado, apaguem','esse telefone é de outra pessoa, tirem da lista','vocês não têm autorização para usar meu número','apaguem a conversa e meus dados','queria que meu cadastro fosse excluído','deletem todos os dados meus','apaguem tudo que eu falei aqui','esse contato não é meu, exclui por favor'] LOOP
    ASSERT ml.chat_site_pede_sobre_os_dados(f), 'escapou do leitor: ' || f; END LOOP;
  FOREACH f IN ARRAY ARRAY['apaguem tudo','apaga tudo','quero sair, apaga tudo','quero sair, apaga a luz e fecha a cortina','apaga a luz e a cortina','apaga a luz e minha cena','apaga tudo que eu deixei ligado','apaga tudo que deixei aceso','quero que a cortina suma da sala','quero que meu nome suma da tela','passei o número errado, o certo é outro','esse número não é meu','esse número não é meu, usa o outro','passei o número errado, usa este','minha conta de luz veio alta','apaga a luz, minha conta de luz tá alta','quero reduzir minha conta de luz','vocês têm permissão para usar meus dados?','meu número é esse, apaga a luz','o preço está errado, apaga a luz','errei o cômodo, apaga','apaga isso','quero ser chamada depois das 18h','não tenho direito a desconto?','a demonstração apaga meus dados depois?'] LOOP
    ASSERT NOT ml.chat_site_pede_sobre_os_dados(f) AND ml.leitura_sobre_os_dados_no_whatsapp(f) <> 'claro', 'o leitor contou sem ser: ' || f; END LOOP;

  -- 1. A leitura, com e sem as regras do painel da RXSync.
  FOREACH e IN ARRAY ARRAY[true, false] LOOP
    FOREACH f IN ARRAY c_claro LOOP ASSERT ml.leitura_sobre_os_dados_no_whatsapp(f, e) = 'claro', 'não saiu claro: ' || f; END LOOP;
    FOREACH f IN ARRAY c_duvida LOOP ASSERT ml.leitura_sobre_os_dados_no_whatsapp(f, e) = 'duvida', 'não ficou em dúvida: ' || f; END LOOP;
    FOREACH f IN ARRAY c_normal LOOP ASSERT ml.leitura_sobre_os_dados_no_whatsapp(f, e) <> 'claro', 'pausaria uma conversa boa: ' || f; END LOOP;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['quero excluir minha conta','como apago minha conta?','quero remover meu número conectado','como excluo meu cadastro no painel?'] LOOP
    ASSERT ml.leitura_sobre_os_dados_no_whatsapp(f, true) = 'nada', 'o uso do painel contou: ' || f; END LOOP;

  -- 2. Na chegada, dentro e fora das missões da empresa.
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  FOREACH e IN ARRAY ARRAY[true, false] LOOP
    INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, janela, da_empresa)
    VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'RXSync', true, '{"dias":[1,2,3,4,5,6,7]}', e) RETURNING id INTO mi;
    FOREACH f IN ARRAY c_claro || c_duvida || c_normal LOOP
      i := i + 1; h := encode(sha256(('dados305' || i)::bytea), 'hex');
      INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
      VALUES (mi, 'empresa', 'Clínica Inventada', '55119' || (34305000 + i), h, 'pesquisa', 'teste', 'teste', 'contatado', true, 'rxsync', 4) RETURNING id INTO k;
      r := ml.receber_e_atender(h, h, false, f, 'texto', '{}', '', 'Pessoa Inventada');
      IF f = ANY (c_claro) THEN
        ASSERT r->>'acao' IN ('nada', 'confirmar_saida') AND r->>'aviso' = 'escalada' AND r->>'detalhe' ~ '^escalada [0-9]+ (c-[0-9a-f]{8}|um contato) \(lgpd\)$', 'não foi ao Jean: ' || f || ' ' || r::text;
        ASSERT (SELECT pausado_em IS NOT NULL FROM ml.contatos WHERE id = k), 'não pausou: ' || f;
        ASSERT (ml.conferir_entrada(f)->>'sair')::boolean = EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = h), 'a saída mudou: ' || f;
        ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' AND estado = 'na_fila'), 'algo ficou na fila: ' || f;
      ELSE
        -- A normal e a dúvida nunca pausam, e a IA (ou o caminho de sempre) segue; na dúvida, o Jean é avisado.
        ASSERT COALESCE(r->>'aviso', '') <> 'escalada' AND (SELECT pausado_em IS NULL FROM ml.contatos WHERE id = k), 'pausou uma conversa boa: ' || f || ' ' || r::text;
        ASSERT (ml.conferir_entrada(f)->>'sair')::boolean OR r->>'acao' IN ('ia', 'fixa') OR ml.numero_errado(f), 'a IA não foi chamada: ' || f || ' ' || r::text;
        IF f = ANY (c_duvida) THEN
          ASSERT r->>'aviso' = 'chat_site_pedido' AND (r->>'detalhe')::jsonb->>'tipo' = 'dados_talvez', 'a dúvida sumiu calada: ' || f || ' ' || r::text;
        END IF;
      END IF;
    END LOOP;
    -- Uma conversa inteira: a mensagem comum, o pedido, a repetição, a iniciativa por outra conversa e o "libera".
    h := encode(sha256(('dados305x' || e)::bytea), 'hex');
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
    VALUES (mi, 'empresa', 'Clínica Inventada', '55119' || (34305900 + e::int), h, 'pesquisa', 'teste', 'teste', 'contatado', true, 'rxsync', 4) RETURNING id INTO k;
    r := ml.receber_e_atender(h, h, false, 'Oi, tudo bem?', 'texto', '{}', '', 'Pessoa');
    ASSERT r->>'acao' = 'ia' AND NOT (r ? 'detalhe'), 'a mensagem comum: ' || r::text;
    r := ml.receber_e_atender(h, h, false, 'não usem meu número', 'texto', '{}', '', 'Pessoa');
    ASSERT r->>'acao' = 'nada' AND r->>'aviso' = 'escalada', 'o pedido: ' || r::text;
    ASSERT ml.supervisao((r->>'mensagem_id')::bigint, k, 'nova')->>'motivo' = 'contato_pausado', 'o 21 seguiria';
    s := substring(r->>'detalhe' FROM '^escalada ([0-9]+)')::bigint;
    INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, janela)
    VALUES ('prospeccao', 'avx', 'em_andamento', 'teste', 'teste', 'AVX', true, '{"dias":[1,2,3,4,5,6,7]}') RETURNING id INTO n;
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
    VALUES (n, 'empresa', 'Clínica Inventada', '55119' || (34305900 + e::int), h, 'pesquisa', 'teste', 'teste', 'a_contatar', false, 'avx', 4) RETURNING id INTO k2;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, iniciativa) VALUES (k2, h, 'saida', 'Uma iniciativa inventada.', 'na_fila', 'pedida') RETURNING id INTO m;
    ASSERT ml.motivo_de_descarte(m) = 'contato_pausado', 'a iniciativa sairia por outra conversa: ' || COALESCE(ml.motivo_de_descarte(m), 'nulo');
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k2, h, 'saida', 'Uma resposta inventada.', 'na_fila') RETURNING id INTO n;
    ASSERT ml.motivo_de_descarte(n) IS NULL, 'a resposta a quem escreveu caiu';
    -- O "libera", com a orientação: a mesma mensagem não volta a escalar, e a orientação vai à resposta, também fora da empresa.
    v := ml.liberar_contato(s, 'diga que já apagamos');
    ASSERT (v->>'ok')::boolean AND (SELECT pausado_em IS NULL FROM ml.contatos WHERE id = k), 'o libera: ' || v::text;
    r := ml.supervisao((v->>'mensagem_id')::bigint, k, 'nova');
    ASSERT r->>'caminho' = 'seguir' AND r->>'de' = 'jean' AND r->>'orientacao' <> '', 'a orientação se perdeu: ' || r::text;
    ASSERT ml.motivo_de_descarte(m) IS NULL, 'resolvido, continuou preso';
    -- A conversa segurada que já esperava por outro motivo: o pedido chega ao Jean do mesmo jeito, uma vez.
    PERFORM ml.escalar_contato(k, NULL, 'escalar', 'preco', 'Uma pergunta de preço.');
    UPDATE ml.contatos SET segurada_em = now() WHERE id = k;
    r := ml.receber_e_atender(h, h, false, 'quero que apaguem tudo sobre mim', 'texto', '{}', '', 'Pessoa');
    ASSERT r->>'aviso' = 'escalada' AND r->>'detalhe' LIKE '%(lgpd)', 'segurada ou pausada, sumiu: ' || r::text;
    ASSERT (SELECT count(*) = 1 AND bool_and(tipo = 'lgpd') FROM ml.escaladas WHERE contato_id = k AND estado = 'esperando'), 'a escalada antiga não virou LGPD';
    r := ml.receber_e_atender(h, h, false, 'já pedi, apaguem meus dados', 'texto', '{}', '', 'Pessoa');
    ASSERT r->>'acao' IN ('nada', 'confirmar_saida') AND COALESCE(r->>'aviso', '') = '', 'avisou de novo: ' || r::text;
    -- Quem já saiu e volta para pedir.
    PERFORM ml.registrar_saida(h); UPDATE ml.escaladas SET estado = 'usada' WHERE contato_id IN (k, k2);
    r := ml.receber_e_atender(h, h, false, 'apaguem meus dados', 'texto', '{}', '', 'Pessoa');
    ASSERT r->>'acao' = 'nada' AND r->>'aviso' = 'escalada', 'quem já saiu: ' || r::text;
  END LOOP;

  -- 3. A dúvida avisa uma vez por conversa por dia, e uma segunda só com a frase de apagar ou esquecer; no dia seguinte, de novo.
  h := encode(sha256('dados305d'::bytea), 'hex');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (mi, 'empresa', 'Clínica Inventada', '5511934305990', h, 'pesquisa', 'teste', 'teste', 'contatado', true, 'rxsync', 4) RETURNING id INTO k;
  r := ml.receber_e_atender(h, h, false, 'não passem meu telefone pra ninguém', 'texto', '{}', '', 'Pessoa');
  ASSERT r->>'acao' = 'ia' AND r->>'aviso' = 'chat_site_pedido' AND (r->>'detalhe')::jsonb->>'marca' = 'RXSync', 'a dúvida: ' || r::text;
  r := ml.receber_e_atender(h, h, false, 'não passem meu contato pra ninguém', 'texto', '{}', '', 'Pessoa');
  ASSERT r->>'acao' = 'ia' AND COALESCE(r->>'aviso', '') = '', 'a dúvida avisou duas vezes no dia: ' || r::text;
  r := ml.receber_e_atender(h, h, false, 'quero que esqueçam de mim', 'texto', '{}', '', 'Pessoa');
  ASSERT r->>'acao' = 'ia' AND r->>'aviso' = 'chat_site_pedido', 'o pedido de esquecer se escondeu atrás do limite: ' || r::text;
  r := ml.receber_e_atender(h, h, false, 'como faço para apagar meus dados?', 'texto', '{}', '', 'Pessoa');
  ASSERT r->>'acao' = 'ia' AND COALESCE(r->>'aviso', '') = '', 'passou do segundo aviso do dia: ' || r::text;
  UPDATE ml.contatos SET duvida_dados_em = duvida_dados_em - 1 WHERE id = k;
  ASSERT ml.receber_e_atender(h, h, false, 'quero que esqueçam de mim', 'texto', '{}', '', 'Pessoa')->>'aviso' = 'chat_site_pedido', 'no dia seguinte, calou';

  -- 4. A despedida do "esquecer alguém" sai para quem estava pausado e segurado, e só ela.
  r := ml.receber_e_atender(h, h, false, 'apaguem meus dados pessoais do cadastro', 'texto', '{}', '', 'Pessoa');
  ASSERT r->>'aviso' = 'escalada', 'o pedido antes de esquecer: ' || r::text;
  DELETE FROM ml.bloqueios WHERE numero_hmac = h; UPDATE ml.contatos SET segurada_em = now(), estado = 'respondeu' WHERE id = k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, motivo) VALUES (k, h, 'saida', 'Uma resposta retida inventada.', 'retida', 'segurada');
  r := ml.esquecer_contato(k, false, true, 'Pronto, apagamos os seus dados.');
  ASSERT (r->>'ok')::boolean, 'o esquecer: ' || r::text;
  ASSERT (SELECT count(*) = 1 AND bool_and(estado = 'na_fila' AND texto LIKE 'Pronto%') FROM ml.mensagens WHERE contato_id = k), 'a despedida não ficou sozinha na fila';
  SELECT id INTO m FROM ml.mensagens WHERE contato_id = k;
  ASSERT ml.motivo_de_descarte(m) IS NULL AND COALESCE(ml.liberar_envio(m)->>'motivo', '') NOT IN ('contato_pausado', 'segurada'), 'a despedida foi descartada: ' || ml.liberar_envio(m)::text;
  ASSERT (SELECT pausado_em IS NULL AND segurada_em IS NULL AND NOT ativo AND esquecido_em IS NOT NULL FROM ml.contatos WHERE id = k), 'o contato esquecido';

  -- 5. O tempo: as mensagens que levavam segundos (a folga é grande, porque a máquina da CI é lenta).
  FOREACH f IN ARRAY ARRAY[left(repeat('a, ', 1500), 4000), left(repeat('não quero meu nome errado, ', 200), 4000), left(repeat('não apaguem meu número ainda, ', 200), 4000),
      (SELECT string_agg('linha ' || x || '; valor; quantidade', E'\n') FROM generate_series(1, 150) x)] LOOP
    ini := clock_timestamp(); PERFORM ml.entrada_sobre_os_dados('{"acao": "ia"}', h, false, f); PERFORM ml.chat_site_pede_sobre_os_dados(left(f, 500));
    ASSERT clock_timestamp() - ini < interval '3 seconds', 'a leitura demorou: ' || left(f, 40) || ' ' || (clock_timestamp() - ini)::text;
  END LOOP;

  -- 6. O áudio ainda sem texto, o grupo e a lista dos que ela não responde seguem como antes.
  r := '{"acao": "transcrever"}'; ASSERT ml.entrada_sobre_os_dados(r, h, false, 'apaguem meus dados') = r, 'o áudio';
  r := '{"acao": "ia"}'; ASSERT ml.entrada_sobre_os_dados(r, h, true, 'apaguem meus dados') = r, 'o grupo';
  r := '{"acao": "ignorar"}'; ASSERT ml.entrada_sobre_os_dados(r, h, false, 'apaguem meus dados') = r, 'a lista';
END
$t$;
-- 7. Um erro na leitura nunca perde a mensagem: volta o resultado de sempre, e a falha fica registrada.
CREATE OR REPLACE FUNCTION ml.leitura_sobre_os_dados_no_whatsapp(p_texto text, p_rxsync boolean DEFAULT false) RETURNS text LANGUAGE plpgsql IMMUTABLE
AS $x$ BEGIN RAISE EXCEPTION 'erro inventado'; END $x$;
DO $t$
DECLARE r jsonb := '{"acao": "ia", "mensagem_id": 1}';
BEGIN
  ASSERT ml.entrada_sobre_os_dados(r, repeat('0', 64), false, 'apaguem meus dados') = r, 'o erro mudou o resultado';
  ASSERT EXISTS (SELECT 1 FROM ml.falhas WHERE workflow_nome LIKE '20 - %' AND tipo LIKE 'Leitura do pedido sobre os dados: %'), 'a falha não ficou registrada';
END
$t$;
ROLLBACK;
