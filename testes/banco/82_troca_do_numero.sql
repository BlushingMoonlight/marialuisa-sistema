-- Teste: a troca do número na instância de sempre (sql/078 e sql/108; DEC-261, DEC-307; travas 12, 17 e 78). Construída
-- e desligada, o "trocar o número" recusa e nada muda; ligada, abre a troca, e o 04 confere pelo dono da instância (o
-- HMAC): outro dono conectou, o número fica no ar e as conversas em andamento recebem o aviso do número novo na fila
-- (nunca quem saiu nem o grupo); o mesmo dono de volta (o antigo, mesmo depois de cair), nada muda; sem o dono, só
-- depois de desconectar duas vezes seguidas; sem trocar em 30 minutos, falha e nada muda. Sem instância reserva.
-- Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; a text := repeat('a', 64); b text := repeat('b', 64); c text := repeat('c', 64); m bigint; m2 bigint; k1 bigint; k2 bigint; k3 bigint; k4 bigint; n integer;
BEGIN
  -- 1. Depois do sql/108: a instância de sempre, a troca construída e desligada.
  ASSERT ml.instancia_ativa() = 'principal', 'a instância não é a de sempre';
  r := ml.situacao_do_numero();
  ASSERT (r->>'troca_construida')::boolean AND NOT (r->>'troca_ligada')::boolean AND NOT (r ? 'ativa'), 'a situação: ' || r::text;
  -- Sem troca, o 04 só anota o dono (o HMAC); o dono que não é HMAC não é anotado.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.trocas_de_numero t WHERE t.estado = 'pedida') AND ml.conferir_troca('open', a)->>'acao' = 'nada', 'sem troca, o 04 fez algo';
  ASSERT ml.conferir_troca('open', '5511934560' || '999')->>'acao' = 'nada' AND (SELECT dono_hmac FROM ml.estado_geral WHERE id) = a, 'o dono anotado';
  -- 2. Construída e desligada: recusa.
  ASSERT ml.pedir_troca_de_numero()->>'motivo' = 'desligado', 'desligada abriu';
  -- 3. Ligada, mas com o "parar tudo": recusa também.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.trocar_numero';
  UPDATE ml.estado_geral SET parado = true WHERE id;
  ASSERT ml.pedir_troca_de_numero()->>'motivo' = 'desligado', 'o parar tudo não segurou';
  UPDATE ml.estado_geral SET parado = false, numero_no_ar = true WHERE id;
  -- 4. Ligada: abre a troca na instância de sempre, com 30 minutos; pedir de novo devolve a mesma.
  r := ml.pedir_troca_de_numero();
  ASSERT (r->>'ok')::boolean AND (r->>'espera_min')::int = 30 AND NOT (r->>'ja_pedida')::boolean AND NOT (r ? 'conectar')
         AND (r->>'antigo_conectado')::boolean, 'abrir: ' || r::text;
  ASSERT (ml.pedir_troca_de_numero()->>'troca_id') = r->>'troca_id', 'abriu outra';
  ASSERT EXISTS (SELECT 1 FROM ml.trocas_de_numero t WHERE t.estado = 'pedida'), 'a pendente';
  ASSERT (SELECT de = 'principal' AND para = 'principal' FROM ml.trocas_de_numero WHERE estado = 'pedida'), 'a troca fora da instância de sempre';
  ASSERT (SELECT count(*) FROM ml.comandos WHERE comando = 'trocar_numero') = 4, 'os comandos anotados';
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
  ASSERT (SELECT dono_antigo FROM ml.trocas_de_numero WHERE estado = 'pedida') = a, 'a troca sem o dono antigo';
  -- 5. Ainda conectado o número antigo, ou sem resposta da Evolution: nada muda.
  ASSERT ml.conferir_troca('open', a)->>'acao' = 'nada', 'contou o número antigo como o novo';
  ASSERT ml.conferir_troca('sem_resposta', '-')->>'acao' = 'nada', 'a falta de resposta mudou algo';
  -- 5b. Uma desconexão só (o connecting de um reinício) não conta; duas seguidas, sim.
  ASSERT ml.conferir_troca('fechado', '-')->>'acao' = 'nada', 'uma desconexão contou';
  ASSERT ml.conferir_troca('open', a)->>'acao' = 'nada', 'o antigo de volta';
  ASSERT ml.conferir_troca('fechado', '-')->>'acao' = 'nada', 'a conta não recomeçou';
  ASSERT ml.conferir_troca('fechado', '-')->>'acao' = 'desconectou', 'não viu o antigo sair';
  ASSERT ml.conferir_troca('fechado', '-')->>'acao' = 'nada' AND EXISTS (SELECT 1 FROM ml.trocas_de_numero t WHERE t.estado = 'pedida'), 'fechou a troca sem o novo';
  -- 5c. O mesmo dono de volta depois de cair é o número antigo: nada muda.
  ASSERT ml.conferir_troca('open', a)->>'acao' = 'nada', 'o antigo de volta virou o novo';
  -- A prospecção que a cerca pausada pelo Jean segura (DEC-518): segue em andamento só para responder, e quem escreveu lá
  -- não recebe o aviso, que seria iniciativa dela (DEC-516).
  UPDATE ml.cerca SET estado = 'pausada', pausada_por = 'jean' WHERE id;
  INSERT INTO ml.testes_li (nicho, negocio, termo) VALUES ('clinicas_inventadas', 'rxsync', 'clínicas inventadas');
  INSERT INTO ml.frentes (negocio, nicho, cidade) VALUES ('rxsync', 'clinicas_inventadas', 'Cidade Exemplo');
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, da_empresa, frente_id)
  SELECT 'prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'RXSync', false, true, f.id FROM ml.frentes f WHERE f.nicho = 'clinicas_inventadas'
  RETURNING id INTO m2;
  ASSERT (SELECT estado = 'em_andamento' AND pausada_pela = 'cerca' FROM ml.missoes WHERE id = m2), 'a missão não ficou só para responder';
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m2, 'empresa', 'Clínica Inventada', '5511934560' || '980', repeat('a', 64), 'pesquisa', 'teste', 'teste', true) RETURNING id INTO k4;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k4, repeat('a', 64), 'entrada', 'texto inventado', 'recebida', now() - interval '1 day');
  -- 6. O novo conectou (outro dono): o número no ar, e só a conversa em andamento recebe o aviso, na fila.
  r := ml.conferir_troca('open', b);
  ASSERT r->>'acao' = 'feita' AND (r->>'avisos')::int = 1, 'a troca: ' || r::text;
  ASSERT ml.instancia_ativa() = 'principal' AND (SELECT numero_no_ar FROM ml.estado_geral WHERE id), 'o número não ficou no ar';
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE direcao = 'saida' AND estado = 'na_fila' AND tipo = 'fixa' AND texto = ml.texto_do_numero_novo()) = 1, 'os avisos';
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k1 AND direcao = 'saida' AND tipo = 'fixa'), 'a conversa em andamento ficou sem o aviso';
  ASSERT ml.texto_do_numero_novo() !~ '[\U0001F300-\U0001FAFF]' AND ml.texto_do_numero_novo() NOT LIKE '%Jean%', 'o aviso com emoji ou com o Jean';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.trocas_de_numero t WHERE t.estado = 'pedida') AND (ml.situacao_do_numero()->'ultima_troca'->>'estado') = 'feita', 'a troca não fechou';
  ASSERT (SELECT dono_hmac FROM ml.estado_geral WHERE id) = b, 'o dono novo';
  -- 7. O número que caiu de passagem: o Jean pede a troca, e o antigo volta sozinho; nada muda. O novo conecta: feita.
  UPDATE ml.estado_geral SET numero_no_ar = false WHERE id;
  r := ml.pedir_troca_de_numero();
  ASSERT (r->>'ok')::boolean AND NOT (r->>'antigo_conectado')::boolean, 'o número caído: ' || r::text;
  ASSERT ml.conferir_troca('open', b)->>'acao' = 'nada', 'o antigo que voltou sozinho virou o novo';
  r := ml.conferir_troca('open', c);
  ASSERT r->>'acao' = 'feita' AND (r->>'avisos')::int = 1 AND (SELECT numero_no_ar FROM ml.estado_geral WHERE id), 'a troca do caído: ' || r::text;
  -- 7-sem-dono. Sem o dono conhecido (a Evolution não diz), só depois de desconectar duas vezes seguidas.
  UPDATE ml.estado_geral SET dono_hmac = NULL WHERE id;
  r := ml.pedir_troca_de_numero();
  ASSERT ml.conferir_troca('open', '-')->>'acao' = 'nada', 'sem o dono, conectado sem desconectar';
  ASSERT ml.conferir_troca('fechado', '-')->>'acao' = 'nada' AND ml.conferir_troca('fechado', '-')->>'acao' = 'desconectou', 'sem o dono, a saída';
  ASSERT ml.conferir_troca('open', '-')->>'acao' = 'feita', 'sem o dono, a troca';
  -- 7a. Outra troca que não termina em 30 minutos: falha, e nada muda.
  r := ml.pedir_troca_de_numero();
  ASSERT (r->>'ok')::boolean AND NOT (r->>'ja_pedida')::boolean, 'a segunda: ' || r::text;
  UPDATE ml.trocas_de_numero SET pedida_em = now() - interval '31 minutes', desconectou_em = now() - interval '30 minutes' WHERE estado = 'pedida';
  ASSERT ml.conferir_troca('open', c)->>'acao' = 'falhou', 'conectou depois do prazo';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.trocas_de_numero t WHERE t.estado = 'pedida') AND (SELECT count(*) FROM ml.mensagens WHERE tipo = 'fixa' AND texto = ml.texto_do_numero_novo()) = 3, 'a falha mudou algo';
  -- 7b. O "parar tudo" no meio da troca: ela falha, e nada muda.
  UPDATE ml.trocas_de_numero SET estado = 'falhou' WHERE estado = 'pedida';
  r := ml.pedir_troca_de_numero();
  UPDATE ml.estado_geral SET parado = true WHERE id;
  r := ml.conferir_troca('open', a);
  ASSERT r->>'acao' = 'falhou' AND r->>'motivo' = 'desligado' AND NOT EXISTS (SELECT 1 FROM ml.trocas_de_numero t WHERE t.estado = 'pedida'), 'o parar tudo no meio: ' || r::text;
  UPDATE ml.estado_geral SET parado = false WHERE id;
  -- 8. A troca pedida que passou do prazo não segura uma nova.
  INSERT INTO ml.trocas_de_numero (de, para, pedida_em) VALUES ('principal', 'principal', now() - interval '40 minutes');
  r := ml.pedir_troca_de_numero();
  ASSERT (r->>'ok')::boolean AND NOT (r->>'ja_pedida')::boolean, 'a vencida segurou: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.trocas_de_numero WHERE estado = 'pedida') = 1, 'duas pedidas';
END
$t$;
ROLLBACK;
