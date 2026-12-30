-- Dados inventados. Teste: o sql/237 (DEC-481 e DEC-482; travas 129 e 80).
--   1. Os padrões novos da resposta automática (o catálogo, o horário com dois-pontos, o "agradecemos o seu contato", o
--      "recebemos sua mensagem", o "em breve você será atendido", o "olá, bem-vindo", a saudação que fecha com "como
--      podemos ajudar?") e as frases de pessoa, que continuam pessoa: os padrões fracos só contam com o resto vazio.
--   2. Calar a automática logo depois da IA: a entrada marcada, o robô marcado, o "respondeu" volta a "contatado",
--      nenhuma escalada; com o sinal de pessoa da IA, na mensagem velha ou sem mensagem (o lembrete), nada.
--   3. A espera das retidas nunca para a escalada de uma mensagem automática nem ao contato marcado como robô.
--   4. O campo por preencher retém em toda conversa, com o motivo "marcador".
BEGIN;
DO $t$
DECLARE r jsonb; m bigint; k bigint; k2 bigint; e1 bigint; e2 bigint; esc bigint; n integer; v_txt text;
  h CONSTANT text := repeat('a', 64); h2 CONSTANT text := repeat('b', 64);
BEGIN
  -- ---------- 1. Os padrões ----------
  ASSERT ml.resposta_automatica('Olá! Seja bem-vindo à Clínica Exemplo. Como podemos ajudar?') = 'saudacao', 'a saudação que fecha com "como podemos ajudar?"';
  ASSERT ml.resposta_automatica('Olá, bem-vinda ao Consultório Exemplo! Em que podemos te ajudar hoje?') = 'saudacao', 'o "olá, bem-vinda" sem o "seja"';
  ASSERT ml.resposta_automatica('Confira nosso catálogo: https://exemplo.com/catalogo') = 'saudacao', 'o catálogo com o link';
  ASSERT ml.resposta_automatica('Horário de atendimento: segunda a sexta, 8h às 18h. Sábado, 8h às 12h.') = 'ausencia', 'o horário com dois-pontos';
  ASSERT ml.resposta_automatica('Agradecemos o seu contato! Em instantes você será atendido.') = 'ausencia', 'o agradecemos e o será atendido';
  ASSERT ml.resposta_automatica('Recebemos sua mensagem e logo retornamos.') = 'ausencia', 'o recebemos sua mensagem';
  -- A saudação só de padrões fracos que fecha com o fecho pronto (DEC-481): saudação.
  ASSERT ml.resposta_automatica('Bom dia, recebemos sua mensagem. Como podemos ajudar?') = 'saudacao', 'o recebemos com o fecho';
  -- Os boas-vindas e o "obrigado por entrar em contato" puros continuam saudação.
  ASSERT ml.resposta_automatica('Seja bem-vinda à Clínica Sorriso!') = 'saudacao', 'o seja bem-vinda puro';
  ASSERT ml.resposta_automatica('Obrigado por entrar em contato conosco!') = 'saudacao', 'o obrigado por entrar em contato puro';
  -- As pessoas continuam pessoas: a pergunta de verdade, a recepção que responde, a primeira pessoa.
  FOREACH v_txt IN ARRAY ARRAY['Isso é mensagem automática?', 'Como podemos ajudar? Não entendi a proposta',
      'Oi! Atendemos de segunda a sexta, por quê?', 'Obrigado pelo contato! Tenho interesse sim, pode mandar',
      'Agora estou fora do horário, amanhã te respondo', 'Bem-vindo seja quem vier, mas a doutora não está',
      'Vi o catálogo de vocês, quanto custa?', 'Recebi sua mensagem, pode falar',
      -- Os padrões fracos com mais alguma coisa de pessoa (o revisor do PR #303): nunca automáticos.
      'Agradecemos o contato, mas não temos interesse', 'Recebemos sua mensagem, a doutora vai ver amanhã',
      'Recebemos sua mensagem sim, pode mandar o valor', 'Veja o catálogo que te mandei',
      'Boa tarde, bem-vinda a clínica, sou a Ana, quem fala', 'Já será atendido pela Ana', 'Bom dia.',
      -- Sem pontuação, o nome do lugar não engole o resto; e o boas-vindas com o "seja" e o "obrigado por entrar em
      -- contato" (fortes no sql/196) também são fracos: com frase de pessoa depois, pessoa.
      'Bem vinda a clinica sorriso a doutora atende terca e quinta',
      'Obrigada por entrar em contato conosco! Sim, atendemos Unimed.',
      'Seja bem-vinda à Clínica Sorriso! A doutora atende terça e quinta.',
      -- O nome do lugar só conta com a pontuação logo depois; o fim do texto não conta (o custo aceito: o boas-vindas
      -- sem pontuação nenhuma não é calado, e a Maria responde).
      'bem vindo ao consultorio pode vir amanha', 'Seja bem-vinda à Clínica Sorriso'] LOOP
    ASSERT ml.resposta_automatica(v_txt) IS NULL, 'a frase de pessoa contou como automática: ' || v_txt;
  END LOOP;

  -- ---------- 2. Calar a automática ----------
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'avx', 'em_andamento', 'teste', 'teste', 'AVX', true) RETURNING id INTO m;
  UPDATE ml.missoes SET janela = NULL WHERE id = m;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (m, 'empresa', 'Clínica Inventada', '5500000' || '237001', h, 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, criada_em)
  VALUES (k, h, 'saida', 'Abertura inventada.', 'enviada', now() - interval '2 minutes', now() - interval '3 minutes');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k, h, 'entrada', 'Olá! Seja bem-vindo à Clínica Inventada. Como podemos ajudar?', 'recebida', now() - interval '1 minute')
  RETURNING id INTO e1;
  -- Com o sinal de pessoa da IA, nada se cala.
  ASSERT NOT (ml.calar_resposta_automatica(e1, k, true)->>'calar')::boolean, 'o sinal de pessoa calou';
  ASSERT (SELECT automatica IS NULL FROM ml.mensagens WHERE id = e1), 'a entrada ficou marcada com o sinal de pessoa';
  -- Sem a mensagem (o lembrete, o retorno, a retomada), nada.
  ASSERT NOT (ml.calar_resposta_automatica(NULL, k, false)->>'calar')::boolean, 'o lembrete calou';
  -- A automática: calada, marcada, o robô marcado e o "respondeu" de volta a "contatado"; nenhuma escalada.
  r := ml.calar_resposta_automatica(e1, k, false);
  ASSERT (r->>'calar')::boolean AND r->>'tipo' = 'saudacao', 'a automática não foi calada: ' || r::text;
  ASSERT (SELECT automatica = 'saudacao' FROM ml.mensagens WHERE id = e1), 'a entrada não ficou marcada';
  ASSERT (SELECT so_robo_em IS NOT NULL AND estado = 'contatado' FROM ml.contatos WHERE id = k), 'o robô ou o estado';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.escaladas WHERE contato_id = k), 'abriu escalada';
  -- A mensagem que ficou para trás (já chegou outra) não é calada por esta execução.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k, h, 'entrada', 'Oi, aqui é a recepção. Pode falar.', 'recebida', now()) RETURNING id INTO e2;
  ASSERT NOT (ml.calar_resposta_automatica(e1, k, false)->>'calar')::boolean, 'a mensagem velha foi calada';
  ASSERT NOT (ml.calar_resposta_automatica(e2, k, false)->>'calar')::boolean, 'a pessoa foi calada';
  -- O "respondeu" de quem já tinha respondido como pessoa não volta.
  UPDATE ml.contatos SET estado = 'respondeu' WHERE id = k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, criada_em)
  VALUES (k, h, 'saida', 'Resposta inventada.', 'enviada', now(), now());
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k, h, 'entrada', 'Estamos fora do horário de atendimento. Em breve retornaremos.', 'recebida', now()) RETURNING id INTO e2;
  ASSERT (ml.calar_resposta_automatica(e2, k, false)->>'calar')::boolean, 'a ausência na hora não foi calada';
  ASSERT (SELECT estado = 'respondeu' FROM ml.contatos WHERE id = k), 'o respondeu da pessoa voltou';

  -- ---------- 3. A espera das retidas ----------
  -- A escalada retida de uma mensagem automática (de antes do conserto), há 3 horas: nenhuma espera, e fica decidida.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (m, 'empresa', 'Consultório Inventado', '5500000' || '237002', h2, 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO k2;
  -- A abertura dela logo antes: a hora da resposta automática (DEC-500, a ml.mensagem_automatica confere a hora).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, criada_em)
  VALUES (k2, h2, 'saida', 'Abertura inventada.', 'enviada', now() - interval '3 hours 1 minute', now() - interval '3 hours 2 minutes');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k2, h2, 'entrada', 'Olá! No momento não estamos disponíveis. Retornaremos assim que possível.', 'recebida', now() - interval '3 hours')
  RETURNING id INTO e1;
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, frase, retida_em)
  VALUES (k2, e1, 'perguntar', 'retida', 'Uma resposta que não passou na conferência.', now() - interval '3 hours') RETURNING id INTO esc;
  n := jsonb_array_length(ml.retidas_para_lembrar());
  ASSERT n = 0, 'a espera saiu para a mensagem automática';
  ASSERT (SELECT espera_em IS NOT NULL FROM ml.escaladas WHERE id = esc), 'a escalada não ficou decidida';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k2 AND direcao = 'saida' AND estado = 'na_fila'), 'a frase de espera foi à fila';
  -- A mesma escalada com a mensagem de uma pessoa: a espera sai (o de sempre).
  UPDATE ml.mensagens SET texto = 'vocês atendem condomínio?' WHERE id = e1;
  UPDATE ml.escaladas SET espera_em = NULL WHERE id = esc;
  ASSERT jsonb_array_length(ml.retidas_para_lembrar()) = 1, 'a espera da pessoa não saiu';
  -- O contato marcado como robô não ganha a espera.
  UPDATE ml.escaladas SET espera_em = NULL WHERE id = esc;
  DELETE FROM ml.mensagens WHERE contato_id = k2 AND direcao = 'saida';
  UPDATE ml.contatos SET so_robo_em = now() WHERE id = k2;
  ASSERT jsonb_array_length(ml.retidas_para_lembrar()) = 0, 'a espera saiu ao robô';

  -- ---------- 4. O campo por preencher ----------
  ASSERT ml.tem_marcador('Pode mandar para [e-mail] que eu vejo') AND ml.tem_marcador('O telefone é [número]')
     AND ml.tem_marcador('Oi, [nome], tudo bem?') AND ml.tem_marcador('Oi, [ Nome da clínica ]') AND ml.tem_marcador('o preço é {{preco}}'), 'o campo';
  ASSERT NOT ml.tem_marcador('Veja o item [1] da lista') AND NOT ml.tem_marcador('Pode mandar para contato@exemplo.com')
     AND NOT ml.tem_marcador(NULL) AND NOT ml.tem_marcador(''), 'o que não é campo';
  -- Em toda conversa, mesmo com o conhecimento da marca desligado: retida com o "marcador".
  r := ml.conferir_resposta_na_saida(k, 'Perfeito, me manda em [e-mail] que eu te envio', '');
  ASSERT (r->>'ok')::boolean = false AND r->'problemas' ? 'marcador', 'o campo saiu: ' || r::text;
  r := ml.conferir_resposta_na_saida(k, 'Perfeito, me manda no e-mail que eu te envio', '');
  ASSERT (r->>'ok')::boolean, 'a resposta sem campo foi retida: ' || r::text;
  ASSERT (ml.conferir_resposta_na_saida(k, '', '')->>'ok')::boolean, 'a resposta vazia';
  -- O motivo aparece em palavras no aviso.
  ASSERT ml.aviso_da_retida((SELECT max(id) FROM ml.mensagens WHERE contato_id = k), 'marcador') LIKE '%campo por preencher%', 'o motivo do aviso';
END
$t$;
ROLLBACK;
