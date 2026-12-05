-- Teste: a troca do número (sql/078; DEC-261; travas 12, 17 e 78). A construir, o "trocar o número" recusa e nada
-- muda; construída e desligada, também; ligada, abre a troca para a reserva, e o 04 confere: conectada, a reserva vira
-- a ativa e as conversas em andamento recebem o aviso do número novo na fila (nunca quem saiu nem o grupo); sem
-- conectar em 10 minutos, falha e nada muda. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; m bigint; m2 bigint; k1 bigint; k2 bigint; k3 bigint; k4 bigint; n integer;
BEGIN
  -- 1. Como nasce: a principal ativa, a troca a construir.
  ASSERT ml.instancia_ativa() = 'principal', 'nasceu na reserva';
  r := ml.pedir_troca_de_numero();
  ASSERT r->>'motivo' = 'ainda_nao_construido' AND NOT EXISTS (SELECT 1 FROM ml.trocas_de_numero), 'a construir abriu a troca: ' || r::text;
  r := ml.situacao_do_numero();
  ASSERT r->>'ativa' = 'principal' AND (r->>'troca_construida')::boolean = false AND r->'ultima_troca' = 'null'::jsonb, 'a situação: ' || r::text;
  ASSERT ml.troca_pendente() = '' AND ml.conferir_troca('open')->>'acao' = 'nada', 'sem troca, o 04 fez algo';
  -- 2. Construída e desligada: recusa.
  UPDATE ml.touch_points SET construido = true WHERE nome = 'geral.trocar_numero';
  ASSERT ml.pedir_troca_de_numero()->>'motivo' = 'desligado', 'desligada abriu';
  -- 3. Ligada, mas com o "parar tudo": recusa também.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.trocar_numero';
  UPDATE ml.estado_geral SET parado = true WHERE id;
  ASSERT ml.pedir_troca_de_numero()->>'motivo' = 'desligado', 'o parar tudo não segurou';
  UPDATE ml.estado_geral SET parado = false, numero_no_ar = false WHERE id;
  -- 4. Ligada: abre para a reserva; pedir de novo devolve a mesma.
  r := ml.pedir_troca_de_numero();
  ASSERT (r->>'ok')::boolean AND r->>'conectar' = 'reserva' AND NOT (r->>'ja_pedida')::boolean, 'abrir: ' || r::text;
  ASSERT (ml.pedir_troca_de_numero()->>'troca_id') = r->>'troca_id', 'abriu outra';
  ASSERT ml.troca_pendente() = 'reserva', 'a pendente';
  ASSERT (SELECT count(*) FROM ml.comandos WHERE comando = 'trocar_numero') = 5, 'os comandos anotados';
  -- As conversas: em andamento (k1), quem saiu (k2), o grupo (k3), sem mensagem há 7 dias (k4), e a missão encerrada.
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('orcamento', 'em_andamento', 'teste', 'teste', 'Jean', false) RETURNING id INTO m;
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('orcamento', 'encerrada', 'teste', 'teste', 'Jean', false) RETURNING id INTO m2;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m, 'empresa', 'Fornecedor Inventado', '5511934560' || '991', repeat('1', 64), 'pesquisa', 'teste', 'teste', true) RETURNING id INTO k1;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (m, 'empresa', 'Outro Inventado', '5511934560' || '992', repeat('2', 64), 'pesquisa', 'teste', 'teste', true, 'saiu') RETURNING id INTO k2;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m, 'grupo', 'Grupo Inventado', '120363000000000000@g.us', repeat('3', 64), 'convite_jean', 'teste', 'teste', true) RETURNING id INTO k3;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m, 'empresa', 'Calado Inventado', '5511934560' || '994', repeat('4', 64), 'pesquisa', 'teste', 'teste', true) RETURNING id INTO k4;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES
    (k1, repeat('1', 64), 'entrada', 'texto inventado', 'recebida', now() - interval '1 day'),
    (k2, repeat('2', 64), 'entrada', 'texto inventado', 'recebida', now() - interval '1 day'),
    (k3, repeat('3', 64), 'entrada', 'texto inventado', 'recebida', now() - interval '1 day'),
    (k4, repeat('4', 64), 'entrada', 'texto inventado', 'recebida', now() - interval '8 days');
  -- Mais quem não recebe: o bloqueado (k5), o da lista do Jean (k6), o esquecido (k7), o pausado (k8) e quem só
  -- recebeu mensagem dela, sem escrever (k9).
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  SELECT m, 'empresa', 'Inventado ' || i, '5511934560' || (990 + i)::text, repeat(i::text, 64), 'pesquisa', 'teste', 'teste', true
  FROM generate_series(5, 9) i;
  UPDATE ml.contatos SET esquecido_em = now() WHERE numero_hmac = repeat('7', 64);
  UPDATE ml.contatos SET pausado_em = now(), pausa = 'supervisora' WHERE numero_hmac = repeat('8', 64);
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (repeat('5', 64));
  INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (repeat('6', 64), '0996');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  SELECT k.id, k.numero_hmac, CASE WHEN k.numero_hmac = repeat('9', 64) THEN 'saida' ELSE 'entrada' END, 'texto inventado',
         CASE WHEN k.numero_hmac = repeat('9', 64) THEN 'enviada' ELSE 'recebida' END, now() - interval '1 day'
  FROM ml.contatos k WHERE k.numero_hmac IN (repeat('5', 64), repeat('6', 64), repeat('7', 64), repeat('8', 64), repeat('9', 64));
  -- 5. Ainda não conectou: nada muda.
  ASSERT ml.conferir_troca('fechado')->>'acao' = 'nada' AND ml.instancia_ativa() = 'principal', 'mudou sem conectar';
  -- 6. Conectou: a reserva é a ativa, o número no ar, e só a conversa em andamento recebe o aviso, na fila.
  r := ml.conferir_troca('open');
  ASSERT r->>'acao' = 'feita' AND (r->>'avisos')::int = 1, 'a troca: ' || r::text;
  ASSERT ml.instancia_ativa() = 'reserva' AND (SELECT numero_no_ar FROM ml.estado_geral WHERE id), 'a reserva não ficou ativa';
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE direcao = 'saida' AND estado = 'na_fila' AND tipo = 'fixa' AND texto = ml.texto_do_numero_novo()) = 1, 'os avisos';
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k1 AND direcao = 'saida' AND tipo = 'fixa'), 'a conversa em andamento ficou sem o aviso';
  ASSERT ml.texto_do_numero_novo() !~ '[\U0001F300-\U0001FAFF]' AND ml.texto_do_numero_novo() NOT LIKE '%Jean%', 'o aviso com emoji ou com o Jean';
  ASSERT ml.troca_pendente() = '' AND (ml.situacao_do_numero()->'ultima_troca'->>'estado') = 'feita', 'a troca não fechou';
  -- 7. A volta para a principal, que não conecta em 10 minutos: falha, e nada muda.
  r := ml.pedir_troca_de_numero();
  ASSERT r->>'conectar' = 'principal', 'a volta: ' || r::text;
  UPDATE ml.trocas_de_numero SET pedida_em = now() - interval '11 minutes' WHERE estado = 'pedida';
  ASSERT ml.conferir_troca('open')->>'acao' = 'falhou', 'conectou depois do prazo';
  ASSERT ml.instancia_ativa() = 'reserva' AND ml.troca_pendente() = '', 'a falha mudou algo';
  -- 7b. O "parar tudo" no meio da troca: ela falha, e nada muda.
  UPDATE ml.trocas_de_numero SET estado = 'falhou' WHERE estado = 'pedida';
  r := ml.pedir_troca_de_numero();
  UPDATE ml.estado_geral SET parado = true WHERE id;
  r := ml.conferir_troca('open');
  ASSERT r->>'acao' = 'falhou' AND r->>'motivo' = 'desligado' AND ml.instancia_ativa() = 'reserva', 'o parar tudo no meio: ' || r::text;
  UPDATE ml.estado_geral SET parado = false WHERE id;
  -- 8. A troca pedida que passou do prazo não segura uma nova.
  INSERT INTO ml.trocas_de_numero (de, para, pedida_em) VALUES ('reserva', 'principal', now() - interval '20 minutes');
  r := ml.pedir_troca_de_numero();
  ASSERT (r->>'ok')::boolean AND NOT (r->>'ja_pedida')::boolean, 'a vencida segurou: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.trocas_de_numero WHERE estado = 'pedida') = 1, 'duas pedidas';
END
$t$;
ROLLBACK;
