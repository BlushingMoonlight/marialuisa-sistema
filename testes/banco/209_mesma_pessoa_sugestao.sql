-- Dados inventados. Teste: a mesma pessoa com outro número (sql/209, DEC-448, trava 133; seção 11 do docs/fluxo/crm.md).
-- Desligado, nada grava; a sugestão só na mesma marca, nunca de quem saiu nem do Jean; o aviso ao Jean só com os
-- finais; nada da pessoa achada no que vai à conversa; só o Jean junta, recusa ou desfaz; o par recusado não volta; a
-- sugestão vence em 7 dias; a junção passa o contato ao número novo e guarda o que era de cada lado; nenhuma saída ao
-- número antigo; o "não tenho interesse", a lista, o "pare" e o esquecer valem para todos os números; desfazer não
-- reabre a lista; o guardado sai em 30 dias, no "pare" e no esquecer; o número antigo que volta vira sugestão.
BEGIN;
DO $t$
DECLARE
  r jsonb; prx bigint; pavx bigint; ka bigint; kb bigint; kn bigint; kc bigint; kd bigint; kn2 bigint; kv bigint; ko bigint;
  ke bigint; ke2 bigint; pa bigint; pd bigint; s bigint; j bigint; m bigint; pe bigint;
  tel text[] := ARRAY['5548988209001', '5548988209002', '5548988209003', '5548988209004', '5548988209005',
                      '5548988209006', '5548988209007', '5548988209008', '5548988209009', '5548988209010'];
  h text[] := ARRAY(SELECT encode(sha256(convert_to('mesma209-' || i, 'UTF8')), 'hex') FROM generate_series(1, 10) i);
  hj text := encode(sha256(convert_to('jean209', 'UTF8')), 'hex');
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false, dono_hmac = hj WHERE id;
  prx := ml.missao_permanente('rxsync');
  pavx := ml.missao_permanente('avx');

  -- A pessoa que já existe (RXSync), com uma nota; a mesma pessoa na AVX é outro contato (trava 73).
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Paula Inventada Teixeira', tel[1], h[1], 'site', 'teste', 'teste') RETURNING id INTO ka;
  pa := (SELECT pessoa_id FROM ml.contatos WHERE id = ka);
  ASSERT pa IS NOT NULL, 'o contato entrou sem a pessoa';
  INSERT INTO ml.notas_pessoa (pessoa_id, quem, texto) VALUES (pa, 'jean', 'Nota inventada do Jean sobre a Paula.');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (pavx, 'pessoa', 'Rui Inventado Lacerda', tel[9], h[9], 'site', 'teste', 'teste') RETURNING id INTO kv;
  -- O número novo, sem contato antes: pessoa nova.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Paula', tel[2], h[2], 'site', 'teste', 'teste') RETURNING id INTO kn;

  -- 1. Desligado (trava 87): nada grava.
  r := ml.mesma_pessoa_sugerir(kn, '{"nome": "Paula Inventada Teixeira"}');
  ASSERT r->>'motivo' = 'desligado', 'desligado procurou: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mesma_pessoa_sugestoes), 'desligado gravou a sugestão';
  ASSERT (ml.mesma_pessoa_responder(hj, 1, 'e_a_mesma'))->>'motivo' = 'desligado', 'desligado respondeu';
  ASSERT NOT (SELECT ligado OR construido FROM ml.touch_points WHERE nome = 'geral.mesma_pessoa'), 'o touch point não nasceu desligado e não construído';
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome = 'geral.mesma_pessoa';

  -- 2. Outra marca não acha (travas 73 e 82).
  r := ml.mesma_pessoa_sugerir(kn, '{"nome": "Rui Inventado Lacerda"}');
  ASSERT r->>'motivo' = 'nao_achou_uma_so', 'achou em outra marca: ' || r::text;
  -- Só a empresa não basta (DEC-188).
  r := ml.mesma_pessoa_sugerir(kn, '{"empresa": "Clínica Inventada"}');
  ASSERT r->>'motivo' = 'nao_achou_uma_so', 'só a empresa achou: ' || r::text;
  -- Quem diz ser o Jean: nunca o papel dele, nenhuma sugestão.
  r := ml.mesma_pessoa_sugerir(kn, '{"nome": "Jean", "diz_ser_jean": true}');
  ASSERT r->>'motivo' = 'diz_ser_jean' AND NOT (r->>'sugestao')::boolean, 'quem diz ser o Jean virou sugestão: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mesma_pessoa_sugestoes), 'gravou sugestão sem achar uma só';

  -- 3. A sugestão: o aviso só ao Jean, só com os finais; nada da pessoa achada fora dele.
  r := ml.mesma_pessoa_sugerir(kn, '{"nome": "Paula Inventada Teixeira", "assunto": "o teste"}');
  ASSERT (r->>'sugestao')::boolean, 'a sugestão não nasceu: ' || r::text;
  ASSERT (SELECT array_agg(k ORDER BY k) FROM jsonb_object_keys(r) k) = ARRAY['aviso_jean', 'ok', 'sugestao'], 'a resposta leva mais que o aviso ao Jean: ' || r::text;
  ASSERT r->'aviso_jean'->>'final_novo' = '9002' AND r->'aviso_jean'->>'final_antigo' = '9001', 'os finais: ' || r::text;
  ASSERT r->'aviso_jean'->>'primeiro_nome' = 'Paula', 'o aviso não diz quem é: ' || r::text;
  ASSERT position(tel[1] IN r::text) = 0 AND position(tel[2] IN r::text) = 0 AND position(h[1] IN r::text) = 0, 'o aviso levou o número inteiro';
  ASSERT (SELECT bate FROM ml.mesma_pessoa_sugestoes) @> ARRAY['nome', 'assunto'], 'o que bate';
  s := (SELECT id FROM ml.mesma_pessoa_sugestoes);
  -- A pessoa nova ganha só a linha fixa; a achada não muda; o contato novo segue sem nada da antiga.
  ASSERT (SELECT string_agg(texto, '|') FROM ml.atividades WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = kn)) = 'disse ser outro contato', 'a linha do tempo da pessoa nova';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.atividades WHERE pessoa_id = pa), 'a pessoa achada mudou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.notas_pessoa WHERE pessoa_id <> pa) AND (SELECT nome FROM ml.contatos WHERE id = kn) = 'Paula', 'algo da pessoa achada passou ao número novo';
  -- Uma sugestão aberta por par: o aviso sai uma vez.
  ASSERT (ml.mesma_pessoa_sugerir(kn, '{"nome": "Paula Inventada Teixeira"}'))->>'motivo' = 'ja_aberta', 'o aviso saiu duas vezes';

  -- 4. Só o Jean decide.
  ASSERT (ml.mesma_pessoa_responder(h[2], s, 'e_a_mesma'))->>'motivo' = 'so_o_jean', 'o próprio número juntou';
  ASSERT (ml.mesma_pessoa_responder(NULL, s, 'e_a_mesma'))->>'motivo' = 'so_o_jean', 'sem número juntou';
  ASSERT (SELECT estado FROM ml.mesma_pessoa_sugestoes WHERE id = s) = 'aberta', 'a sugestão mudou sem o Jean';
  -- "Não é": fecha, e o par não volta.
  ASSERT (ml.mesma_pessoa_responder(hj, s, 'nao_e'))->>'resposta' = 'nao_e', 'o não é';
  ASSERT (ml.mesma_pessoa_sugerir(kn, '{"nome": "Paula Inventada Teixeira"}'))->>'motivo' = 'par_recusado', 'o par recusado voltou';
  ASSERT (SELECT contato_id IS NULL FROM ml.mesma_pessoa_juncoes LIMIT 1) IS NULL, 'o não é juntou';

  -- 5. Os 7 dias, sem lembrete.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Paulinha', tel[3], h[3], 'site', 'teste', 'teste') RETURNING id INTO kc;
  r := ml.mesma_pessoa_sugerir(kc, '{"nome": "Paula Inventada Teixeira"}');
  s := (SELECT id FROM ml.mesma_pessoa_sugestoes WHERE numero_novo_hmac = h[3]);
  UPDATE ml.mesma_pessoa_sugestoes SET criada_em = now() - interval '7 days 1 minute' WHERE id = s;
  ASSERT (ml.mesma_pessoa_responder(hj, s, 'e_a_mesma'))->>'motivo' = 'sugestao_vencida', 'a vencida juntou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mesma_pessoa_juncoes), 'a vencida juntou';

  -- 6. Quem saiu não é achado: o "pare" apaga a pessoa, e a procura não usa o bloqueio.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Otávio Inventado Prado', tel[8], h[8], 'site', 'teste', 'teste') RETURNING id INTO ko;
  PERFORM ml.registrar_saida(h[8]);
  ASSERT (ml.mesma_pessoa_sugerir(kc, '{"nome": "Otávio Inventado Prado"}'))->>'motivo' = 'nao_achou_uma_so', 'achou quem saiu';

  -- 7. A junção, com o "é a mesma" do Jean.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Débora Inventada Lins', tel[4], h[4], 'site', 'teste', 'teste') RETURNING id INTO kd;
  pd := (SELECT pessoa_id FROM ml.contatos WHERE id = kd);
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (kd, h[4], 'saida', 'Uma mensagem inventada na fila.', 'na_fila', now());
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Débora', tel[5], h[5], 'site', 'teste', 'teste') RETURNING id INTO kn2;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (kn2, h[5], 'entrada', 'Uma mensagem inventada do número novo.', 'recebida', now()) RETURNING id INTO m;
  r := ml.mesma_pessoa_sugerir(kn2, '{"nome": "Débora Inventada Lins"}');
  s := (SELECT id FROM ml.mesma_pessoa_sugestoes WHERE numero_novo_hmac = h[5]);
  r := ml.mesma_pessoa_responder(hj, s, 'e_a_mesma');
  ASSERT (r->>'ok')::boolean, 'a junção: ' || r::text;
  j := (r->>'juncao')::bigint;
  ASSERT (SELECT numero_hmac = h[5] AND numero = tel[5] FROM ml.contatos WHERE id = kd), 'o contato não passou ao número novo';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE id = kn2), 'a pessoa nova ainda existe';
  ASSERT (SELECT contato_id FROM ml.mensagens WHERE id = m) = kd, 'as mensagens do número novo não passaram';
  ASSERT (SELECT numero_hmac FROM ml.pessoas WHERE id = pd) = h[5], 'a pessoa do CRM não seguiu o número novo';
  ASSERT EXISTS (SELECT 1 FROM ml.atividades WHERE pessoa_id = pd AND tipo = 'mesma_pessoa' AND texto LIKE '%terminado em 9005%'), 'a linha do tempo da junção';
  ASSERT (SELECT guardado IS NOT NULL AND guardado_ate > now() + interval '29 days' FROM ml.mesma_pessoa_juncoes WHERE id = j), 'o guardado';
  ASSERT (SELECT estado FROM ml.mesma_pessoa_sugestoes WHERE id = s) = 'juntada', 'a sugestão não fechou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = kd AND direcao = 'saida' AND estado = 'na_fila' AND numero_hmac = h[4]), 'a fila ficou no número antigo';

  -- 8. Nunca escrever ao número antigo.
  BEGIN
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (kd, h[4], 'saida', 'Teste inventado.', 'na_fila');
    RAISE EXCEPTION 'passou';
  EXCEPTION WHEN others THEN
    ASSERT SQLERRM LIKE 'mesma_pessoa:%', 'saiu ao número antigo: ' || SQLERRM;
  END;

  -- 9. O "não tenho interesse" e a lista valem para todos os números.
  INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate) VALUES (h[5], 'rxsync', now() + interval '6 months');
  ASSERT EXISTS (SELECT 1 FROM ml.sem_interesse WHERE numero_hmac = h[4] AND negocio = 'rxsync'), 'o não tenho interesse não levou o número antigo';
  INSERT INTO ml.nao_responder (numero_hmac, final_numero, rotulo) VALUES (h[4], '9004', 'teste');
  ASSERT (SELECT final_numero FROM ml.nao_responder WHERE numero_hmac = h[5]) = '9005', 'a lista não levou o número novo';

  -- 10. Desfazer: só o Jean; cada lado de volta; a lista e o "não tenho interesse" ficam.
  ASSERT (ml.mesma_pessoa_desfazer(h[5], j))->>'motivo' = 'so_o_jean', 'outro número desfez';
  r := ml.mesma_pessoa_desfazer(hj, j);
  ASSERT (r->>'ok')::boolean, 'desfazer: ' || r::text;
  ASSERT (SELECT numero_hmac = h[4] AND numero = tel[4] FROM ml.contatos WHERE id = kd), 'o contato não voltou ao número antigo';
  ASSERT (SELECT numero_hmac FROM ml.contatos WHERE id = kn2) = h[5], 'a pessoa nova não voltou';
  ASSERT (SELECT contato_id FROM ml.mensagens WHERE id = m) = kn2, 'as mensagens não voltaram';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mesma_pessoa_juncoes WHERE id = j), 'o guardado ficou';
  ASSERT EXISTS (SELECT 1 FROM ml.nao_responder WHERE numero_hmac = h[4]) AND EXISTS (SELECT 1 FROM ml.nao_responder WHERE numero_hmac = h[5]), 'desfazer reabriu a lista';
  ASSERT EXISTS (SELECT 1 FROM ml.sem_interesse WHERE numero_hmac = h[4]) AND EXISTS (SELECT 1 FROM ml.sem_interesse WHERE numero_hmac = h[5]), 'desfazer reabriu o não tenho interesse';
  -- Na lista, nenhuma procura nem junção.
  ASSERT (ml.mesma_pessoa_sugerir(kn2, '{"nome": "Débora Inventada Lins"}'))->>'motivo' = 'fora', 'procurou quem está na lista';

  -- 11. O Jean conta sem aviso; o número antigo que volta vira sugestão; o "pare" dele vale para todos.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Elisa Inventada Moura', tel[6], h[6], 'site', 'teste', 'teste') RETURNING id INTO ke;
  pe := (SELECT pessoa_id FROM ml.contatos WHERE id = ke);
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Elisa', tel[7], h[7], 'site', 'teste', 'teste') RETURNING id INTO ke2;
  ASSERT (ml.mesma_pessoa_jean_conta(h[7], 'rxsync', '9007', '{"nome": "Elisa Inventada Moura"}'))->>'motivo' = 'so_o_jean', 'outro número contou';
  r := ml.mesma_pessoa_jean_conta(hj, 'rxsync', '9007', '{"nome": "Elisa Inventada Moura"}');
  ASSERT (r->>'ok')::boolean, 'o Jean conta: ' || r::text;
  j := (r->>'juncao')::bigint;
  -- O número antigo escreve de novo: pessoa nova, e a sugestão ao Jean com a mesma pessoa.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (prx, 'pessoa', 'Número reciclado', tel[6], h[6], 'site', 'teste', 'teste') RETURNING id INTO kb;
  r := ml.mesma_pessoa_sugerir(kb, '{}');
  ASSERT (r->>'sugestao')::boolean AND r->'aviso_jean'->>'origem' = 'numero_antigo', 'o número antigo não virou sugestão: ' || r::text;
  -- O "pare" do número antigo: todos os números, o guardado e a sugestão aberta saem.
  PERFORM ml.registrar_saida(h[6]);
  ASSERT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = h[7]), 'o pare não levou o número novo';
  ASSERT (SELECT estado FROM ml.contatos WHERE id = ke) = 'saiu', 'o contato principal não saiu';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mesma_pessoa_juncoes WHERE id = j AND guardado IS NOT NULL), 'o guardado ficou depois do pare';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mesma_pessoa_sugestoes WHERE estado = 'aberta' AND numero_novo_hmac = h[6]), 'a sugestão aberta ficou depois do pare';
  ASSERT (ml.mesma_pessoa_desfazer(hj, j))->>'motivo' = 'sem_guardado', 'desfez depois do pare';

  -- 12. O esquecer leva todos os números e o guardado; os 30 dias.
  DELETE FROM ml.mesma_pessoa_juncoes;
  INSERT INTO ml.mesma_pessoa_juncoes (marca, numero_antigo_hmac, final_antigo, numero_novo_hmac, final_novo, guardado, guardado_ate)
  VALUES ('rxsync', h[9], '9009', h[10], '9010', '{}', now() + interval '30 days') RETURNING id INTO j;
  INSERT INTO ml.esquecidos (numero_hmac, marca) VALUES (h[10], 'todas');
  ASSERT EXISTS (SELECT 1 FROM ml.esquecidos WHERE numero_hmac = h[9]), 'o esquecer não levou o número antigo';
  ASSERT (SELECT guardado IS NULL FROM ml.mesma_pessoa_juncoes WHERE id = j), 'o guardado ficou depois do esquecer';
  UPDATE ml.mesma_pessoa_juncoes SET guardado = '{}', guardado_ate = now() - interval '1 minute' WHERE id = j;
  PERFORM ml.mesma_pessoa_vencer();
  ASSERT (SELECT guardado IS NULL FROM ml.mesma_pessoa_juncoes WHERE id = j), 'o guardado passou dos 30 dias';
END
$t$;
ROLLBACK;
