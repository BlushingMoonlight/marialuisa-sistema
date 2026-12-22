-- Dados inventados. Teste: o que vai na hora ao WhatsApp do Jean e o que espera o resumo do dia (DEC-522, trava 155); a
-- escalada que nasceu só de resposta automática; nada some; sql/271.
BEGIN;
DO $t$
DECLARE
  h text[] := ARRAY(SELECT encode(sha256(convert_to('i271' || g, 'UTF8')), 'hex') FROM generate_series(1, 5) g);
  r jsonb; d jsonb; v jsonb; m bigint; k bigint[]; e_auto bigint; e_gente bigint; e_preco bigint; msg bigint; n int; ev text; res jsonb;
  hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  as10 timestamptz := ((now() AT TIME ZONE 'America/Sao_Paulo')::date + time '10:00') AT TIME ZONE 'America/Sao_Paulo';
  segunda timestamptz := timestamp '2026-12-07 18:00' AT TIME ZONE 'America/Sao_Paulo';
  terca timestamptz := timestamp '2026-12-08 18:00' AT TIME ZONE 'America/Sao_Paulo';
BEGIN
  PERFORM ml.marcar_numero(true);
  UPDATE ml.estado_geral SET parado = false, ia_parada = false;
  UPDATE ml.escaladas SET estado = 'usada' WHERE estado = 'esperando';
  DELETE FROM ml.avisos_do_resumo; DELETE FROM ml.resumos;
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'geral.melhorias';
  r := ml.criar_missao(jsonb_build_object('objetivo','Missão inventada 271','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        (SELECT jsonb_agg(jsonb_build_object('tipo','pessoa','nome', (ARRAY['Ana','Bia','Caio','Davi','Eva'])[g] || ' Sobrenome Exemplo','numero','11 3456-72' || '0' || g,
           'numero_hmac',h[g],'origem','indicacao_jean','origem_detalhe','s','base_legal','b')) FROM generate_series(1, 5) g));
  ASSERT (r->>'ok')::boolean, 'a missão: ' || r::text;
  m := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  k := ARRAY(SELECT c.id FROM ml.contatos c WHERE c.missao_id = m ORDER BY c.nome);
  UPDATE ml.contatos SET estado = 'contatado', ativo = true, marca = 'rxsync' WHERE missao_id = m;

  -- 1. Desligado o resumo do dia, tudo vai na hora: nada é guardado.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'geral.resumo_dia';
  ASSERT NOT ml.guardar_para_o_resumo('missao_parada', m, '6'), 'guardou com o resumo desligado';
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('geral.resumo_dia', 'geral.lead_novo');

  -- 2. Na hora, sempre.
  FOREACH ev IN ARRAY ARRAY['lead_novo','lead','quer_fechar','precisa_do_jean','reuniao','ficha_de_passagem','ficha_secretaria','indicacao','correcao',
      'conferir_resposta','correcao_vencida','reuniao_vencida','mensagem_retida','revisora_reteve','saida_retida','lote_para_aprovar','depois_da_missao',
      'voltou_a_escrever','mensagem_de_fora','mensagem_depois_do_parecer','orcamento_pedido','recado','recado_urgente','lembrete','teto_de_respostas',
      'freio','frente_nao_voltou','protecao','mesma_pessoa','numero_caiu','numero_voltou','fora_do_ar','falha','falha_continua','falha_voltou',
      'troca_modelo','teto_do_dia','relatorio_empresa','resumo_dia','evento_que_nao_existe'] LOOP
    ASSERT NOT ml.aviso_para_o_resumo(ev, m, '{}'), ev || ' não foi na hora';
  END LOOP;
  ASSERT NOT ml.aviso_para_o_resumo('plano', NULL, 'plano 3 semana 5 proposta'), 'o plano que espera o pode';
  ASSERT ml.aviso_para_o_resumo('plano', NULL, 'plano 3 semana 5 valendo'), 'o plano que vale';
  ASSERT NOT ml.aviso_para_o_resumo('analise', NULL, 'analise 1 frente 2 rxsync clinicas falhou (sem_resposta)'), 'a análise que falhou é do e-mail';
  ASSERT ml.aviso_para_o_resumo('analise', NULL, 'analise 1 frente 2 rxsync clinicas sem_mudanca'), 'a análise';
  -- O cliente com problema, na hora; a segunda novidade do lead, no resumo, só com o lead novo ligado.
  FOREACH ev IN ARRAY ARRAY['cliente.cancelamento','cliente.parou','cobranca.atrasada','whatsapp.caiu','onboarding.parado','teste.acabando'] LOOP
    ASSERT NOT ml.aviso_para_o_resumo('retomada', m, jsonb_build_object('gatilho', ev)::text), ev || ' não foi na hora';
  END LOOP;
  ASSERT ml.aviso_para_o_resumo('retomada', m, '{"gatilho":"ficha.iniciada"}'), 'a vez do lead já avisado';
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'geral.lead_novo';
  ASSERT NOT ml.aviso_para_o_resumo('retomada', m, '{"gatilho":"ficha.iniciada"}'), 'sem o aviso do lead, a vez é o único aviso';
  -- O contato que respondeu: no resumo com ela seguindo; na hora quando ficou sem resposta ou o detalhe não se lê.
  ASSERT ml.aviso_para_o_resumo('contato_respondeu', m, jsonb_build_object('contato', k[1])::text), 'o contato respondeu';
  ASSERT NOT ml.aviso_para_o_resumo('contato_respondeu', m, jsonb_build_object('contato', k[1], 'parada', 'contato_pausado')::text), 'respondeu e ela não segue';
  ASSERT NOT ml.aviso_para_o_resumo('contato_respondeu', m, jsonb_build_object('contato', k[1], 'sem_resposta', true, 'parada', 'erro_da_ia')::text), 'sem resposta';
  ASSERT NOT ml.aviso_para_o_resumo('contato_respondeu', m, '{"contato": 1'), 'o detalhe cortado';
  -- A retida: a que espera, na hora; a que já teve outra no lugar, no resumo.
  ASSERT ml.aviso_para_o_resumo('resposta_retida', m, jsonb_build_object('contato', k[1], 'resposta_pronta', 'x')::text), 'o texto pronto saiu';

  -- 3. A escalada: a de resposta automática no resumo, a de gente na hora.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, criada_em)
  VALUES (k[2], h[2], 'saida', 'Oi, tudo bem?', 'enviada', now() - interval '2 days', now() - interval '2 days');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k[2], h[2], 'entrada', 'Olá! Seja bem-vindo(a). Ficamos felizes com seu contato. Para que possamos te atender da melhor forma, poderia por gentileza nos informar seu nome.',
          'recebida', now() - interval '2 days' + interval '3 seconds') RETURNING id INTO msg;
  r := ml.escalar_contato(k[2], msg, 'escalar', 'excecao', 'Só resposta automática, sem ninguém na conversa.');
  e_auto := (r->>'escalada_id')::bigint;
  ASSERT ml.escalada_so_automatica(e_auto), 'a escalada de resposta automática';
  ASSERT ml.guardar_para_o_resumo(r->>'evento', m, r->>'detalhe'), 'a escalada automática foi na hora: ' || r::text;
  -- O mesmo contato, com uma pessoa escrevendo depois: volta a ser de gente.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[2], h[2], 'entrada', 'Quanto custa?', 'recebida') RETURNING id INTO msg;
  ASSERT NOT ml.escalada_so_automatica(e_auto), 'uma pessoa escreveu, e ainda conta como automática';
  DELETE FROM ml.mensagens WHERE id = msg;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, tipo) VALUES (k[2], h[2], 'entrada', NULL, 'recebida', 'audio') RETURNING id INTO msg;
  ASSERT NOT ml.escalada_so_automatica(e_auto), 'o áudio é de pessoa';
  DELETE FROM ml.mensagens WHERE id = msg;
  -- A de gente: na hora, mesmo com a palavra "automática" na frase da Supervisora negada.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[3], h[3], 'entrada', 'Vocês atendem convênio de empresa', 'recebida') RETURNING id INTO msg;
  r := ml.escalar_contato(k[3], msg, 'escalar', 'excecao', 'Não é resposta automática, é uma pessoa.');
  e_gente := (r->>'escalada_id')::bigint;
  ASSERT NOT ml.guardar_para_o_resumo(r->>'evento', m, r->>'detalhe'), 'a escalada de gente foi para o resumo';
  ASSERT NOT ml.aviso_para_o_resumo('resposta_retida', m, jsonb_build_object('escalada', e_gente)::text), 'a retida de gente';
  ASSERT NOT ml.aviso_para_o_resumo('pergunta_ao_jean', m, jsonb_build_object('escalada', e_gente)::text), 'a pergunta de gente';
  -- A frase da Supervisora nunca basta: o texto é de uma pessoa, e a palavra "automática" na frase dela não muda isso.
  UPDATE ml.mensagens SET texto = 'Pode ser amanhã às 14h com a doutora', criada_em = now() - interval '1 hour' WHERE id = msg;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, criada_em)
  VALUES (k[3], h[3], 'saida', 'Oi, tudo bem?', 'enviada', now() - interval '1 hour 10 seconds', now() - interval '1 hour 10 seconds');
  UPDATE ml.escaladas SET frase = 'A pessoa quer reunião amanhã; a resposta automática veio antes.' WHERE id = e_gente;
  ASSERT NOT ml.escalada_so_automatica(e_gente), 'a frase da Supervisora bastou';
  UPDATE ml.escaladas SET frase = 'Resposta automática.' WHERE id = e_gente;
  ASSERT NOT ml.escalada_so_automatica(e_gente), 'a frase da Supervisora bastou de novo';
  -- O texto pronto com um pedido no meio, dito devagar: pessoa.
  UPDATE ml.mensagens SET texto = 'Estamos fora do horário de atendimento, pode ser amanhã às 14h com a doutora', criada_em = now() - interval '58 minutes' WHERE id = msg;
  ASSERT NOT ml.escalada_so_automatica(e_gente), 'o pedido no meio do texto pronto';
  -- O preço vai sempre na hora, mesmo com texto automático.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, automatica) VALUES (k[4], h[4], 'entrada', 'Olá, recebemos sua mensagem', 'recebida', 'ausencia') RETURNING id INTO msg;
  r := ml.escalar_contato(k[4], msg, 'escalar', 'preco', 'Frase inventada.');
  e_preco := (r->>'escalada_id')::bigint;
  ASSERT NOT ml.guardar_para_o_resumo(r->>'evento', m, r->>'detalhe'), 'o preço foi para o resumo';
  -- O lembrete do dia: as de gente num aviso, as automáticas noutro, que o 30 guarda.
  UPDATE ml.escaladas SET criada_em = as10 - interval '2 days' WHERE id IN (e_auto, e_gente, e_preco);
  v := ml.escaladas_para_lembrar(as10);
  ASSERT jsonb_array_length(v) = 2, 'os dois lembretes: ' || v::text;
  d := (v->0->>'detalhe')::jsonb;
  ASSERT (d->>'total')::int = 2 AND NOT d::text LIKE '%"esc": ' || e_auto || ',%', 'o lembrete de gente: ' || d::text;
  ASSERT NOT ml.guardar_para_o_resumo('escaladas_esperando', NULL, v->0->>'detalhe'), 'o lembrete de gente foi para o resumo';
  ASSERT ml.guardar_para_o_resumo('escaladas_esperando', NULL, v->1->>'detalhe'), 'o lembrete das automáticas foi na hora';

  -- 4. A preferência da missão manda.
  PERFORM ml.mudar_avisos(m, 'só no resumo');
  ASSERT ml.aviso_para_o_resumo('quer_fechar', m, '{}'), 'só no resumo';
  PERFORM ml.mudar_avisos(m, 'não me avise');
  ASSERT NOT ml.aviso_para_o_resumo('quer_fechar', m, '{}') AND NOT ml.aviso_vai_agora('quer_fechar', m), 'não me avise';
  PERFORM ml.mudar_avisos(m, 'me avise na hora');
  ASSERT NOT ml.aviso_para_o_resumo('missao_parada', m, '6'), 'me avise na hora';
  PERFORM ml.mudar_avisos(m, 'não precisa ser na hora');
  ASSERT ml.aviso_para_o_resumo('missao_parada', m, '6'), 'o na hora negado';
  PERFORM ml.mudar_avisos(m, '');

  -- 5. O resumo leva tudo, agrupado, com o total e sem repetir; os nomes não ficam na ml.resumos.
  ASSERT ml.guardar_para_o_resumo('contato_respondeu', m, jsonb_build_object('contato', k[1], 'frase', 'segredo inventado')::text), 'guardar a resposta';
  ASSERT ml.guardar_para_o_resumo('contato_respondeu', m, jsonb_build_object('contato', k[1])::text), 'a segunda do mesmo';
  ASSERT ml.guardar_para_o_resumo('contato_respondeu', m, jsonb_build_object('contato', k[5])::text), 'a de outro';
  ASSERT ml.guardar_para_o_resumo('fim_dos_retornos', m, jsonb_build_object('contato', k[4], 'preso', 'cerca_pausada')::text), 'o retorno preso';
  ASSERT ml.guardar_para_o_resumo('missao_parada', m, '6'), 'a missão parada';
  ASSERT ml.guardar_para_o_resumo('abertura_adiada', m, '4'), 'a abertura adiada';
  ASSERT NOT ml.guardar_para_o_resumo('pergunta_crm', m, 'uma pergunta sem relação'), 'a pergunta sem a relação vai na hora';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.avisos_do_resumo a WHERE a::text LIKE '%segredo%' OR a::text LIKE '%Ana%'), 'guardou texto ou nome';
  SELECT detalhe::jsonb INTO d FROM ml.resumos_a_mandar(segunda) WHERE tipo = 'resumo_dia';
  res := d->'novidades';
  ASSERT (res->>'total')::int = 9, 'o total (2 responderam, 1 preso, 1 automática, 1 parada, 4 adiadas): ' || res::text;
  ASSERT jsonb_path_exists(res, '$.grupos[*] ? (@.grupo == "respondeu" && @.n == 2 && @.itens[0].nome == "Ana" && @.itens[0].marca == "RXSync")'), 'quem respondeu: ' || res::text;
  ASSERT jsonb_path_exists(res, '$.grupos[*] ? (@.grupo == "automatica" && @.n == 1 && @.itens[0].esc == $e)', jsonb_build_object('e', e_auto)), 'a automática: ' || res::text;
  ASSERT jsonb_path_exists(res, '$.grupos[*] ? (@.grupo == "missao_parada" && @.itens[0].detalhe == "6")'), 'a parada: ' || res::text;
  ASSERT res::text NOT LIKE '%Sobrenome%' AND res::text NOT LIKE '%3456%', 'levou sobrenome ou número';
  ASSERT NOT (SELECT x.dados ? 'novidades' FROM ml.resumos x WHERE x.tipo = 'resumo_dia'), 'os nomes ficaram na ml.resumos';

  -- 6. Nada some: o resumo que não saiu volta no próximo; o que saiu, não; o que chegou no meio espera.
  SELECT detalhe::jsonb INTO d FROM ml.resumos_a_mandar(terca) WHERE tipo = 'resumo_dia';
  ASSERT (d->'novidades'->>'total')::int = 9, 'o resumo que não saiu perdeu as novidades: ' || d::text;
  ASSERT ml.guardar_para_o_resumo('parecer_pronto', m, ''), 'o que chegou no meio';
  PERFORM ml.registrar_aviso('resumo_dia', 'whatsapp', NULL);
  res := ml.novidades_do_resumo();
  ASSERT (res->>'total')::int = 1 AND res->'grupos'->0->>'grupo' = 'parecer_pronto', 'depois do resumo: ' || res::text;

  -- 7. O resumo diz como a conversa está quando ele sai, e a mesma conversa não aparece na hora e no resumo.
  DELETE FROM ml.avisos_do_resumo; DELETE FROM ml.avisos_na_hora;
  UPDATE ml.escaladas SET estado = 'usada' WHERE contato_id = ANY (k); UPDATE ml.contatos SET pausado_em = NULL, pausa = NULL, segurada_em = NULL WHERE id = ANY (k);
  -- A automática em que uma pessoa escreveu depois não diz mais que ninguém escreveu, nem que outra saiu no lugar.
  UPDATE ml.escaladas SET estado = 'esperando' WHERE id = e_auto;
  ASSERT ml.guardar_para_o_resumo('resposta_retida', m, jsonb_build_object('escalada', e_auto)::text), 'a retida automática';
  ASSERT ml.novidades_do_resumo()->'grupos'->0->>'grupo' = 'automatica', 'sem ninguém: ' || ml.novidades_do_resumo()::text;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[2], h[2], 'entrada', 'Quanto custa?', 'recebida');
  res := ml.novidades_do_resumo();
  ASSERT res->'grupos'->0->>'grupo' = 'conversa_parada' AND (res->>'total')::int = 1, 'uma pessoa escreveu depois: ' || res::text;
  -- O segurado e o que espera o Jean não saem como "eu sigo as conversas".
  ASSERT ml.guardar_para_o_resumo('contato_respondeu', m, jsonb_build_object('contato', k[1])::text), 'a resposta da Ana';
  ASSERT jsonb_path_exists(ml.novidades_do_resumo(), '$.grupos[*] ? (@.grupo == "respondeu" && @.n == 1)'), 'a Ana, seguindo';
  UPDATE ml.contatos SET segurada_em = now() WHERE id = k[1];
  res := ml.novidades_do_resumo();
  ASSERT NOT jsonb_path_exists(res, '$.grupos[*] ? (@.grupo == "respondeu")') AND jsonb_path_exists(res, '$.grupos[*] ? (@.grupo == "conversa_parada" && @.n == 2)'), 'a segurada: ' || res::text;
  -- A que teve outra resposta no lugar, enquanto essa não saiu, e depois.
  ASSERT ml.guardar_para_o_resumo('resposta_retida', m, jsonb_build_object('contato', k[5], 'resposta_pronta', 'x')::text), 'a da Eva';
  ASSERT jsonb_path_exists(ml.novidades_do_resumo(), '$.grupos[*] ? (@.grupo == "retida" && @.itens[0].nome == "Eva")'), 'nada saiu no lugar: ' || ml.novidades_do_resumo()::text;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[5], h[5], 'saida', 'O texto pronto', 'na_fila');
  ASSERT jsonb_path_exists(ml.novidades_do_resumo(), '$.grupos[*] ? (@.grupo == "resolvida")'), 'a pronta saiu';
  -- Avisado na hora, sai do resumo, antes ou depois; o fim dos retornos é outra notícia e fica.
  ASSERT NOT ml.guardar_para_o_resumo('contato_respondeu', m, jsonb_build_object('contato', k[1], 'parada', 'conversa_segurada')::text), 'a parada vai na hora';
  ASSERT NOT ml.guardar_para_o_resumo('quer_fechar', m, '{"marca": "RXSync", "nome": "Eva", "final": "7205"}'), 'o quer fechar vai na hora';
  ASSERT ml.guardar_para_o_resumo('contato_respondeu', m, jsonb_build_object('contato', k[5])::text), 'a resposta da Eva depois';
  ASSERT ml.guardar_para_o_resumo('fim_dos_retornos', m, jsonb_build_object('contato', k[5])::text), 'o fim dos retornos da Eva';
  res := ml.novidades_do_resumo();
  ASSERT (res->>'total')::int = 2 AND jsonb_path_exists(res, '$.grupos[*] ? (@.grupo == "fim" && @.n == 1)') AND res::text NOT LIKE '%Ana%', 'na hora e no resumo: ' || res::text;
  DELETE FROM ml.avisos_do_resumo;
  ASSERT ml.guardar_para_o_resumo('parecer_pronto', m, ''), 'para a parte seguinte';
  ASSERT ml.guardar_para_o_resumo('contato_respondeu', m, jsonb_build_object('contato', k[5])::text), 'a linha da Eva';
  ASSERT ml.guardar_para_o_resumo('abertura_adiada', m, '2'), 'uma que já foi dita';
  UPDATE ml.avisos_do_resumo SET dito_em = now() WHERE evento = 'abertura_adiada';

  -- 8. O esquecido leva a linha dele; o dito sai em 30 dias, o que espera, nunca.
  SELECT count(*) INTO n FROM ml.avisos_do_resumo WHERE contato_id = k[5];
  ASSERT n = 1, 'a linha do contato';
  DELETE FROM ml.mensagens WHERE contato_id = k[5];
  DELETE FROM ml.contatos WHERE id = k[5];
  ASSERT NOT EXISTS (SELECT 1 FROM ml.avisos_do_resumo WHERE contato_id = k[5]), 'o esquecido ficou';
  UPDATE ml.avisos_do_resumo SET criado_em = now() - interval '60 days', dito_em = dito_em - interval '31 days';
  PERFORM ml.guardar_para_o_resumo('missao_parada', m, '7');
  SELECT count(*) INTO n FROM ml.avisos_do_resumo;
  ASSERT n = 2, 'a guarda: ' || n;
END
$t$;
ROLLBACK;
