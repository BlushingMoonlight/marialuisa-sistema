-- Dados inventados. Teste do sql/259 (DEC-510, trava 79): a mensagem que não é o "pode", o "publica" nem o "tira" derruba o
-- texto que espera e toda aprovação que o 99 ainda não levou; a pergunta clara, só o que espera; o que o 99 já começou não
-- cai, e volta como tal; a versão sem o parâmetro saiu.
BEGIN;
DO $t$
DECLARE a bigint; b bigint; c bigint; d bigint; j jsonb;
BEGIN
  ASSERT ml.mudar_resposta_oficial() IS NULL, 'sem texto público, disse algo';
  INSERT INTO ml.respostas_oficiais (marca, texto) VALUES ('rxsync', 'Espera o pode, inventada.') RETURNING id INTO a;
  INSERT INTO ml.respostas_oficiais (marca, texto, aprovada_em) VALUES ('rxsync', 'Aprovada na fila, inventada.', now() - interval '5 hours') RETURNING id INTO b;
  INSERT INTO ml.respostas_oficiais (marca, texto, aprovada_em, tentada_em, tentativas) VALUES ('avx', 'O 99 já começou, inventada.', now() - interval '10 minutes', now(), 1) RETURNING id INTO c;
  INSERT INTO ml.respostas_oficiais (marca, texto, aprovada_em, estado, pr_numero) VALUES ('avx', 'No PR há tempo, inventada.', now() - interval '2 hours', 'pr_aberto', 9) RETURNING id INTO d;
  -- A pergunta clara: só o que espera cai.
  PERFORM ml.pedir_publicar_resposta_oficial(a, NULL); PERFORM ml.anotar_ao_jean(true, 'x');
  j := ml.mudar_resposta_oficial(true);
  ASSERT j = jsonb_build_object('nao_vao', jsonb_build_array(a), 'ja_comecou', '[]'::jsonb), 'a pergunta: ' || COALESCE(j::text, 'nulo');
  ASSERT ml.confirmar_ultima_ordem(true)->>'motivo' = 'nada_esperando', 'o pode depois da pergunta valeu';
  ASSERT (SELECT aprovada_em IS NOT NULL FROM ml.respostas_oficiais WHERE id = b), 'a pergunta tirou a aprovação';
  -- Outra mensagem: cai o que espera e o aprovado na fila, mesmo de horas atrás; o começado não, e o PR antigo não se conta.
  PERFORM ml.pedir_publicar_resposta_oficial(a, NULL);
  j := ml.mudar_resposta_oficial(false);
  ASSERT j = jsonb_build_object('nao_vao', jsonb_build_array(a, b), 'ja_comecou', jsonb_build_array(c)), 'a mensagem: ' || COALESCE(j::text, 'nulo');
  ASSERT (SELECT aprovada_em IS NULL FROM ml.respostas_oficiais WHERE id = b), 'a aprovação da fila ficou';
  ASSERT (SELECT aprovada_em IS NOT NULL FROM ml.respostas_oficiais WHERE id = c), 'a começada perdeu a aprovação';
  -- A ordem de outra coisa que espera o "pode" não cai aqui; a vencida cai sem aviso.
  UPDATE ml.respostas_oficiais SET aprovada_em = NULL WHERE id = c;
  PERFORM ml.criar_ordem_pendente('parar_tudo', '{}');
  ASSERT ml.mudar_resposta_oficial() IS NULL AND ml.ordem_esperando()->>'comando' = 'parar_tudo', 'derrubou outra ordem';
  PERFORM ml.pedir_publicar_resposta_oficial(a, NULL);
  UPDATE ml.ordens_pendentes SET expira_em = now() - interval '1 minute' WHERE usada_em IS NULL AND NOT descartada;
  ASSERT ml.mudar_resposta_oficial() IS NULL, 'contou a vencida';
  ASSERT to_regprocedure('ml.mudar_resposta_oficial()') IS NULL AND NOT has_function_privilege('public', 'ml.mudar_resposta_oficial(boolean)', 'EXECUTE'), 'a versão antiga ficou, ou a porta abriu';
END
$t$;
ROLLBACK;
