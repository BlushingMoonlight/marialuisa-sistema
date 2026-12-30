-- Teste: o aviso da "Proteger" sem perda, sem enxurrada e com o limite contado (DEC-417; travas 76 e 116). Dados
-- inventados. Publica o catálogo de verdade (manuais/ordens.json). O now() não anda dentro da transação: a hora que
-- passa é simulada nas colunas.
\set cat `cat manuais/ordens.json`
BEGIN;
SELECT ml.publicar_manual('ordens', :'cat', repeat('a', 40));
DO $t$
DECLARE r jsonb; pr bigint; i integer; a record; b record; l text; v record;
BEGIN
  DELETE FROM ml.ordens_diretas;
  DELETE FROM ml.avisos_da_protecao;
  UPDATE ml.estado_geral SET parado = false;
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'Prospecção inventada do teste 193, a proteger.', 'teste', 'RXSync', false) RETURNING id INTO pr;

  -- (2) A enxurrada: com as ordens diretas desligadas, 7 pedidos do mesmo item viram uma linha com as vezes.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'geral.ordens_diretas';
  FOR i IN 1..7 LOOP
    r := ml.proteger_pelo_projeto('parar_tudo', '{}', 'para tudo, frase do Jean 9999');
    ASSERT r->>'motivo' = 'desligado' AND (r->>'aviso_ao_jean')::boolean, 'a recusa desligada: ' || r::text;
  END LOOP;
  ASSERT (SELECT count(*) FROM ml.avisos_da_protecao) = 1 AND (SELECT vezes FROM ml.avisos_da_protecao) = 7, 'a recusa desligada repetida não se juntou';
  -- Outro item com o mesmo motivo é outra linha (uma por item e motivo).
  PERFORM ml.proteger_pelo_projeto('pausar_missao', jsonb_build_object('missao_id', pr), 'x');
  PERFORM ml.proteger_pelo_projeto('pausar_missao', jsonb_build_object('missao_id', pr), 'x');
  ASSERT (SELECT count(*) FROM ml.avisos_da_protecao) = 2, 'o pausar desligado se juntou ao parar tudo';
  -- A rodada vira um aviso só, com as vezes e sem a missão (são duas partes).
  SELECT * INTO a FROM ml.protecoes_da_rodada();
  ASSERT a.detalhe ~ '^protecao recusado parar_tudo [0-9]{2}:[0-9]{2} \(desligado\) x7 - recusado pausar_missao [0-9]{2}:[0-9]{2} \(desligado\) x2$', 'a rodada: ' || a.detalhe;
  ASSERT a.missao = '' AND a.lote ~ '^[0-9a-f-]{36}$', 'o lote e a missão da rodada';
  ASSERT a.detalhe !~* '\m(jean|frase|9999)\M', 'a rodada levou texto: ' || a.detalhe;
  -- (1) Sem marcar antes do 30: a rodada pega não sai de novo, e o repetido não entra nela.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.protecoes_da_rodada()), 'a rodada pega saiu em dobro';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.avisos_da_protecao WHERE avisado_em IS NOT NULL), 'marcou avisado antes do 30';
  -- O 30 voltou bem: avisada, e nunca mais sai.
  ASSERT ml.protecoes_avisadas(a.lote) = 2, 'a rodada não ficou avisada';
  ASSERT ml.protecoes_avisadas(a.lote) = 0 AND ml.protecoes_devolver(a.lote) = 0, 'a rodada avisada voltou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.protecoes_da_rodada()), 'a avisada saiu de novo';
  -- O repetido depois do aviso espera 1 hora, juntando as vezes.
  FOR i IN 1..3 LOOP PERFORM ml.proteger_pelo_projeto('parar_tudo', '{}', 'x'); END LOOP;
  ASSERT (SELECT vezes FROM ml.avisos_da_protecao WHERE avisado_em IS NULL AND item = 'parar_tudo') = 3, 'o repetido depois do aviso';
  ASSERT (SELECT avisar_de FROM ml.avisos_da_protecao WHERE avisado_em IS NULL AND item = 'parar_tudo') >= now() + interval '59 minutes', 'o repetido não esperou a hora';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.protecoes_da_rodada()), 'o repetido saiu antes da hora';
  UPDATE ml.avisos_da_protecao SET avisar_de = now(), criada_em = now() - interval '50 minutes' WHERE avisado_em IS NULL;  -- passou a hora
  SELECT * INTO a FROM ml.protecoes_da_rodada();
  ASSERT a.detalhe ~ '^protecao recusado parar_tudo [0-9]{2}:[0-9]{2} \(desligado\) x3$', 'o repetido da hora seguinte: ' || a.detalhe;
  PERFORM ml.protecoes_avisadas(a.lote);
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.ordens_diretas';

  -- O "já estava assim" repetido também se junta, e a missão vai quando a rodada é de um aviso só.
  DELETE FROM ml.avisos_da_protecao;
  UPDATE ml.missoes SET estado = 'pausada' WHERE id = pr;
  FOR i IN 1..4 LOOP ASSERT ml.proteger_pelo_projeto('pausar_missao', jsonb_build_object('missao_id', pr), 'x')->>'motivo' = 'ja_esta', 'o já assim'; END LOOP;
  SELECT * INTO a FROM ml.protecoes_da_rodada();
  ASSERT a.detalhe ~ '^protecao ja_esta pausar_missao [0-9]{2}:[0-9]{2} x4$' AND a.missao = pr::text, 'o já assim repetido: ' || a.detalhe || ' ' || a.missao;
  PERFORM ml.protecoes_avisadas(a.lote);
  -- O feito e a outra recusa não se juntam: cada um é um aviso (o feito já tem o limite da trava 119).
  DELETE FROM ml.avisos_da_protecao;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = pr;
  ASSERT (ml.proteger_pelo_projeto('pausar_missao', jsonb_build_object('missao_id', pr), 'x')->>'ok')::boolean, 'o pausar';
  PERFORM ml.proteger_pelo_projeto('aprovar_lote', '{"lote_id": 1}', 'x');
  PERFORM ml.proteger_pelo_projeto('aprovar_lote', '{"lote_id": 1}', 'x');
  ASSERT (SELECT count(*) FROM ml.avisos_da_protecao) = 3, 'a recusa nao_so_protege se juntou';

  -- (1) O 30 falhou no meio: a rodada volta inteira para o minuto seguinte, sem nada avisado, igual.
  SELECT * INTO a FROM ml.protecoes_da_rodada();
  ASSERT a.detalhe ~ '^protecao feito pausar_missao [0-9:]{5} - recusado outro [0-9:]{5} \(nao_so_protege\) - recusado outro [0-9:]{5} \(nao_so_protege\)$', 'a rodada de três: ' || a.detalhe;
  ASSERT ml.protecoes_devolver(a.lote) = 3, 'a rodada não voltou';
  SELECT * INTO b FROM ml.protecoes_da_rodada();
  ASSERT b.detalhe = a.detalhe AND b.lote <> a.lote, 'a rodada devolvida mudou: ' || b.detalhe;
  ASSERT ml.protecoes_avisadas(a.lote) = 0, 'o lote velho marcou avisado';
  -- Até 5 tentativas; na 5ª falha, fica sem aviso, e o 01 diz quantos, uma vez, por e-mail.
  PERFORM ml.protecoes_devolver(b.lote);
  FOR i IN 3..5 LOOP SELECT * INTO b FROM ml.protecoes_da_rodada(); PERFORM ml.protecoes_devolver(b.lote); END LOOP;
  ASSERT (SELECT count(*) FROM ml.avisos_da_protecao WHERE perdido_em IS NOT NULL AND tentativas = 5) = 3, 'a 5ª falha não deixou sem aviso';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.protecoes_da_rodada()), 'o sem aviso saiu de novo';
  SELECT * INTO v FROM ml.vigiar_falhas_e_comandos() x WHERE x.evento = 'protecao_sem_aviso';
  ASSERT v.detalhe = '3', 'o 01 não contou os sem aviso: ' || COALESCE(v.detalhe, '(nada)');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_falhas_e_comandos() x WHERE x.evento = 'protecao_sem_aviso'), 'o 01 contou duas vezes';
  ASSERT ml.aviso_do_sistema('protecao_sem_aviso', '3') AND ml.canal_do_aviso('protecao_sem_aviso', '3') = 'email'
     AND NOT ml.aviso_e_tecnico('protecao_sem_aviso'), 'o sem aviso não é alarme por e-mail';
  ASSERT NOT ml.aviso_do_sistema('protecao', 'protecao feito parar_tudo 09:05'), 'a proteção virou alarme';

  -- (1) O n8n caiu entre a leitura e o fim: a rodada presa 15 minutos fica sem aviso, nunca em dobro, e o 01 conta.
  DELETE FROM ml.avisos_da_protecao;
  PERFORM ml.proteger_pelo_projeto('aprovar_lote', '{"lote_id": 1}', 'x');
  PERFORM ml.proteger_pelo_projeto('pausar_missao', '{"missao_id": 999999999}', 'x');
  SELECT * INTO a FROM ml.protecoes_da_rodada();
  UPDATE ml.avisos_da_protecao SET pego_em = now() - interval '14 minutes';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.protecoes_da_rodada()), 'a rodada em andamento saiu em dobro';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.avisos_da_protecao WHERE perdido_em IS NOT NULL), 'a rodada de 14 minutos ficou sem aviso';
  UPDATE ml.avisos_da_protecao SET pego_em = now() - interval '16 minutes';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.protecoes_da_rodada()), 'a rodada presa saiu de novo';
  ASSERT (SELECT count(*) FROM ml.avisos_da_protecao WHERE perdido_em IS NOT NULL) = 2, 'a rodada presa não ficou sem aviso';
  ASSERT (SELECT detalhe FROM ml.vigiar_falhas_e_comandos() x WHERE x.evento = 'protecao_sem_aviso') = '2', 'o 01 e a rodada presa';
  -- O lote presa que volta bem depois de contado não muda nada.
  ASSERT ml.protecoes_avisadas(a.lote) = 0, 'o contado virou avisado';

  -- (3) O limite: passados 20 avisos de recusa e de já assim da hora, a linha "limite" conta as vezes, uma por hora.
  DELETE FROM ml.avisos_da_protecao;
  FOR i IN 1..20 LOOP
    INSERT INTO ml.avisos_da_protecao (item, resultado, motivo, avisado_em, lote) VALUES ('outro', 'recusado', 'nao_so_protege', now(), gen_random_uuid());
  END LOOP;
  FOR i IN 1..5 LOOP
    r := ml.proteger_pelo_projeto('aprovar_lote', '{"lote_id": 1}', 'x');
    ASSERT r->>'motivo' = 'nao_so_protege' AND (r->>'aviso_ao_jean')::boolean, 'a recusa acima do limite: ' || r::text;
  END LOOP;
  -- O feito sempre avisa, mesmo acima do limite das recusas.
  PERFORM ml.proteger_pelo_projeto('parar_tudo', '{}', 'x');
  ASSERT (SELECT parado FROM ml.estado_geral WHERE id), 'o feito acima do limite das recusas não protegeu';
  ASSERT (SELECT count(*) FROM ml.avisos_da_protecao WHERE resultado = 'feito') = 1, 'o feito não avisou acima do limite';
  -- O já assim, acima do limite, entra na mesma linha do limite.
  PERFORM ml.proteger_pelo_projeto('parar_tudo', '{}', 'x');
  ASSERT (SELECT vezes FROM ml.avisos_da_protecao WHERE resultado = 'limite') = 6 AND (SELECT count(*) FROM ml.avisos_da_protecao WHERE resultado = 'limite') = 1, 'a linha do limite';
  SELECT * INTO a FROM ml.protecoes_da_rodada();
  ASSERT a.detalhe ~ '^protecao limite outro [0-9:]{5} x6 - feito parar_tudo [0-9:]{5}$', 'a rodada do limite: ' || a.detalhe;
  PERFORM ml.protecoes_avisadas(a.lote);
  PERFORM ml.proteger_pelo_projeto('aprovar_lote', '{"lote_id": 1}', 'x');
  ASSERT (SELECT avisar_de >= now() + interval '59 minutes' FROM ml.avisos_da_protecao WHERE resultado = 'limite' AND avisado_em IS NULL), 'o limite avisou duas vezes na hora';
  UPDATE ml.estado_geral SET parado = false;
END
$t$;
ROLLBACK;
