-- Teste: quem escreve e fica sem resposta vira um aviso ao Jean com o porquê (DEC-419), o aviso da resposta diz a
-- verdade com a conversa parada (DEC-420) e a resposta do Jean à pergunta sai com as palavras dele (DEC-421); trava 127,
-- sql/195. Dados inventados.
BEGIN;
DO $t$
DECLARE
  h1 text := encode(sha256(convert_to('semresp195a', 'UTF8')), 'hex');
  h2 text := encode(sha256(convert_to('semresp195b', 'UTF8')), 'hex');
  h3 text := encode(sha256(convert_to('semresp195c', 'UTF8')), 'hex');
  h4 text := encode(sha256(convert_to('semresp195d', 'UTF8')), 'hex');
  r jsonb; v jsonb; d jsonb; m bigint; k1 bigint; k2 bigint; k3 bigint; k4 bigint; e bigint; msg bigint; n integer;
BEGIN
  PERFORM ml.marcar_numero(true);
  UPDATE ml.estado_geral SET parado = false, ia_parada = false;
  r := ml.criar_missao(jsonb_build_object('objetivo','o','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        jsonb_build_array(
          jsonb_build_object('tipo','pessoa','nome','Fulana Pausada Exemplo','numero','11 3456-72' || '41','numero_hmac',h1,'origem','indicacao_jean','origem_detalhe','s','base_legal','b'),
          jsonb_build_object('tipo','pessoa','nome','Beltrano Erro Exemplo','numero','11 3456-72' || '42','numero_hmac',h2,'origem','indicacao_jean','origem_detalhe','s','base_legal','b'),
          jsonb_build_object('tipo','pessoa','nome','Ciclana Pergunta Exemplo','numero','11 3456-72' || '43','numero_hmac',h3,'origem','indicacao_jean','origem_detalhe','s','base_legal','b'),
          jsonb_build_object('tipo','pessoa','nome','Dona Voltou Exemplo','numero','11 3456-72' || '44','numero_hmac',h4,'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
  ASSERT (r->>'ok')::boolean, 'a missão: ' || r::text;
  m := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  SELECT id INTO k1 FROM ml.contatos WHERE numero_hmac = h1;
  SELECT id INTO k2 FROM ml.contatos WHERE numero_hmac = h2;
  SELECT id INTO k3 FROM ml.contatos WHERE numero_hmac = h3;
  SELECT id INTO k4 FROM ml.contatos WHERE numero_hmac = h4;
  UPDATE ml.contatos SET estado = 'contatado', ativo = true WHERE missao_id = m;

  -- 1. O contato pausado por uma escalada escreve e ninguém responde: depois de 1 minuto, o Jean sabe por quê, com o
  -- número da escalada, uma vez por hora (DEC-419).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k1, h1, 'entrada', 'texto inventado', 'recebida', now() - interval '3 minutes') RETURNING id INTO msg;
  r := ml.escalar_contato(k1, msg, 'escalar', 'hostil', 'Frase inventada.');
  e := (r->>'escalada_id')::bigint;
  -- A mensagem que abriu a escalada não vira um segundo aviso: o da escalada já saiu.
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.respostas_para_avisar()) x WHERE (x->>'contato_id')::bigint = k1),
         'a mensagem da escalada avisou em dobro';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k1, h1, 'entrada', 'texto inventado de novo', 'recebida', now() - interval '2 minutes');
  v := ml.respostas_para_avisar();
  SELECT x INTO r FROM jsonb_array_elements(v) x WHERE (x->>'contato_id')::bigint = k1;
  ASSERT r IS NOT NULL, 'o contato pausado ficou sem aviso: ' || v::text;
  d := (r->>'detalhe')::jsonb;
  ASSERT r->>'evento' = 'contato_respondeu' AND d->>'parada' = 'contato_pausado' AND (d->>'esc')::bigint = e
         AND (d->>'sem_resposta')::boolean AND (d->>'contato')::bigint = k1 AND d->>'como' = 'orientacao', 'o detalhe: ' || d::text;
  ASSERT v::text NOT LIKE '%inventado%' AND v::text NOT LIKE '%3456%', 'o aviso levou o texto ou o número inteiro';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k1, h1, 'entrada', 'mais um texto', 'recebida', now() - interval '90 seconds');
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.respostas_para_avisar()) x WHERE (x->>'contato_id')::bigint = k1),
         'avisou de novo dentro da hora';

  -- 2. A IA falhou (a mensagem "sem resposta da IA"): o Jean sabe na hora; com a IA parada, não (já há o aviso dela).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k2, h2, 'entrada', 'texto inventado', 'sem_resposta_ia', now() - interval '20 seconds');
  UPDATE ml.estado_geral SET ia_parada = true;
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.respostas_para_avisar()) x WHERE (x->>'contato_id')::bigint = k2),
         'avisou cada contato com a IA parada';
  UPDATE ml.estado_geral SET ia_parada = false;
  SELECT x INTO r FROM jsonb_array_elements(ml.respostas_para_avisar()) x WHERE (x->>'contato_id')::bigint = k2;
  ASSERT (r->>'detalhe')::jsonb->>'parada' = 'erro_da_ia', 'a IA que falhou: ' || COALESCE(r::text, 'nada');
  -- Na empresa de agentes (DEC-518, sql/267), o aviso sai quando a missão está parada; sem a cerca, ela nem responde.
  UPDATE ml.contatos SET sem_resposta_avisada_em = NULL WHERE id = k2;
  UPDATE ml.missoes SET da_empresa = true WHERE id = m;
  SELECT x INTO r FROM jsonb_array_elements(ml.respostas_para_avisar()) x WHERE (x->>'contato_id')::bigint = k2;
  ASSERT (r->>'detalhe')::jsonb->>'parada' = 'empresa_parada', 'a empresa parada em silêncio: ' || COALESCE(r::text, 'nada');
  UPDATE ml.missoes SET da_empresa = false WHERE id = m;
  -- Já respondida (uma resposta na fila depois), não avisa.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k4, h4, 'entrada', 'texto inventado', 'sem_resposta_ia', now() - interval '40 seconds'),
         (k4, h4, 'saida', 'resposta inventada', 'na_fila', now());
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.respostas_para_avisar()) x WHERE (x->>'contato_id')::bigint = k4),
         'avisou quem já tem resposta';

  -- 3. A missão pausada: a mensagem guardada vira o aviso com o porquê, e a resposta depois de 1 hora também diz a
  -- verdade (DEC-420), sem um segundo aviso da mesma mensagem.
  DELETE FROM ml.mensagens WHERE contato_id = k4;
  UPDATE ml.missoes SET estado = 'pausada' WHERE id = m;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k4, h4, 'saida', 'Oi', 'enviada', now() - interval '3 hours'),
         (k4, h4, 'entrada', 'texto inventado', 'sem_resposta_ia', now() - interval '10 seconds');
  v := ml.respostas_para_avisar();
  SELECT count(*) INTO n FROM jsonb_array_elements(v) x WHERE (x->>'contato_id')::bigint = k4;
  ASSERT n = 1, 'a missão pausada não avisou uma vez: ' || v::text;
  SELECT x INTO r FROM jsonb_array_elements(v) x WHERE (x->>'contato_id')::bigint = k4;
  ASSERT (r->>'detalhe')::jsonb->>'parada' = 'missao_pausada', 'o porquê da missão pausada: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.respostas_para_avisar()) x WHERE (x->>'contato_id')::bigint = k4),
         'a mesma mensagem avisou duas vezes';
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;

  -- O contato pausado com uma pergunta que espera: o Jean destrava com a resposta, que sai como ele escrever.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k3, h3, 'entrada', 'pergunta inventada', 'recebida', now() - interval '20 minutes') RETURNING id INTO msg;
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, frase) VALUES (k3, msg, 'perguntar', 'pergunta', 'Uma pergunta.')
  RETURNING id INTO e;
  UPDATE ml.contatos SET pausado_em = now() WHERE id = k3;
  d := ml.por_que_nao_responde(k3);
  ASSERT d->>'parada' = 'contato_pausado' AND (d->>'esc')::bigint = e AND d->>'como' = 'resposta', 'a pergunta pede a resposta: ' || d::text;
  UPDATE ml.missoes SET da_empresa = true WHERE id = m;
  ASSERT ml.por_que_nao_responde(k3)->>'como' = 'orientacao', 'na empresa, a pergunta vai à IA';
  UPDATE ml.missoes SET da_empresa = false WHERE id = m;
  UPDATE ml.escaladas SET estado = 'usada' WHERE id = e;
  UPDATE ml.contatos SET pausado_em = NULL WHERE id = k3;

  -- 4. A resposta do Jean à pergunta sai como ele escreveu, sem a IA (DEC-421): na fila, marcada, a escalada gasta, e o
  -- 73 não chama o 21 (sem mensagem para responder). A conferência das respostas na fila não a segura.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k3, h3, 'entrada', 'pergunta inventada', 'recebida', now() - interval '10 minutes') RETURNING id INTO msg;
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, frase) VALUES (k3, msg, 'perguntar', 'pergunta', 'Uma pergunta.')
  RETURNING id INTO e;
  r := ml.liberar_contato(e, 'Sim, a equipe confirma o horário de amanhã');
  ASSERT (r->>'ok')::boolean AND (r->>'palavras_do_jean')::boolean AND r->>'mensagem_id' IS NULL, 'o liberar: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k3 AND direcao = 'saida' AND estado = 'na_fila' AND palavras_do_jean
                   AND texto = 'Sim, a equipe confirma o horário de amanhã'), 'a resposta do Jean não foi à fila como ele escreveu';
  ASSERT (SELECT estado FROM ml.escaladas WHERE id = e) = 'usada', 'a escalada não foi gasta';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.desmentidos_na_fila() x WHERE x.contato_id = k3), 'a conferência segurou a resposta do Jean';
  -- Sem a resposta escrita, o caminho de antes: ela responde à mensagem da pessoa.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k3, h3, 'entrada', 'outra pergunta inventada', 'recebida', now()) RETURNING id INTO msg;
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, frase) VALUES (k3, msg, 'perguntar', 'pergunta', 'Uma pergunta.')
  RETURNING id INTO e;
  r := ml.liberar_contato(e, NULL);
  ASSERT (r->>'ok')::boolean AND NOT (r->>'palavras_do_jean')::boolean AND (r->>'mensagem_id')::bigint = msg, 'sem resposta escrita: ' || r::text;
  -- Na missão da empresa, nada muda: a orientação vai à Maria.
  UPDATE ml.missoes SET da_empresa = true WHERE id = m;
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, frase) VALUES (k3, msg, 'perguntar', 'pergunta', 'Uma pergunta.')
  RETURNING id INTO e;
  r := ml.liberar_contato(e, 'Resposta inventada');
  ASSERT (r->>'ok')::boolean AND NOT (r->>'palavras_do_jean')::boolean, 'na empresa, a resposta não passou pela Maria: ' || r::text;
  RAISE NOTICE 'sql/195: quem escreve tem resposta ou aviso, e a resposta do Jean com as palavras dele: ok';
END
$t$;
ROLLBACK;
