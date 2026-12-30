-- Teste: o canal do aviso e o registro (o workflow 30) e as mensagens sem resposta da IA (o 05). Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; k bigint; hx text := encode(sha256(convert_to('aviso1', 'UTF8')), 'hex'); m1 bigint; m2 bigint;
BEGIN
  -- O número nasce fora do ar: o aviso vai por e-mail.
  ASSERT ml.canal_do_aviso() = 'email', 'aviso pelo WhatsApp com o número fora do ar';
  PERFORM ml.marcar_numero(true);
  ASSERT ml.canal_do_aviso() = 'whatsapp', 'aviso por e-mail com o número no ar';
  -- O "parar tudo" não segura o aviso ao Jean.
  PERFORM ml.parar_tudo(true);
  ASSERT ml.canal_do_aviso() = 'whatsapp', 'o parar tudo segurou o aviso';
  PERFORM ml.registrar_aviso('numero_caiu', 'email', NULL);
  ASSERT (SELECT count(*) FROM ml.avisos WHERE evento = 'numero_caiu' AND canal = 'email') = 1, 'aviso não anotado';
  -- Evento fora do formato é recusado pela tabela.
  BEGIN PERFORM ml.registrar_aviso('Texto Livre Com Espaço', 'email', NULL); ASSERT false, 'evento com texto livre entrou';
  EXCEPTION WHEN check_violation THEN NULL; END;
  -- O 04: a falta de resposta só derruba na segunda vez seguida; uma resposta zera a conta.
  ASSERT (ml.conferir_numero('open')->>'no_ar')::boolean, 'open não ficou no ar';
  r := ml.conferir_numero('sem_resposta'); ASSERT (r->>'no_ar')::boolean AND NOT (r->>'mudou')::boolean, 'uma falta derrubou';
  r := ml.conferir_numero('sem_resposta'); ASSERT NOT (r->>'no_ar')::boolean AND (r->>'mudou')::boolean, 'duas faltas não derrubaram';
  r := ml.conferir_numero('open');         ASSERT (r->>'no_ar')::boolean AND (r->>'mudou')::boolean, 'não voltou';
  r := ml.conferir_numero('sem_resposta'); ASSERT (r->>'no_ar')::boolean, 'a conta não zerou';
  r := ml.conferir_numero('fechado');      ASSERT NOT (r->>'no_ar')::boolean AND (r->>'mudou')::boolean, 'fechado não derrubou na hora';
  -- As mensagens sem resposta da IA.
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5,6,7]}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','E','numero','11 3456-0401','numero_hmac',hx,'origem','pesquisa','origem_detalhe','s','base_legal','b')));
  SELECT id INTO k FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (k, hx, 'entrada', 'b', 'sem_resposta_ia', now() - interval '1 minute') RETURNING id INTO m2;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (k, hx, 'entrada', 'a', 'sem_resposta_ia', now() - interval '2 minutes') RETURNING id INTO m1;
  -- Com a missão andando, o 05 pega só a que entrou por último, que responde pelas duas.
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = (r->>'missao_id')::bigint;
  ASSERT (SELECT array_agg(q.mensagem_id) FROM ml.retomar_sem_resposta_ia() q WHERE q.contato_id = k) = ARRAY[m1], 'o 05 não pegou a mais nova';
END
$t$;
ROLLBACK;
