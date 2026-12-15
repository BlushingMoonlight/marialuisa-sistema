-- Dados inventados. Teste: o sql/198 (DEC-429, DEC-430; travas 126 e 131).
--   1. A vez da frente com limite: a frente 2, presa pelo horário de atendimento do contato (fora de todos os horários),
--      perde a vez e a frente 1 usa as 5 do horário; o limite de 5 por horário e 15 por dia continua, também quando a
--      frente presa solta no meio do horário cheio e quando a conta é pedida sem passar pela fila (a conferência depois da
--      trava); no horário seguinte, com as duas podendo, a vez volta a ser repartida.
--   2. A escalada fechada: o "libera a escalada N" numa escalada que a missão encerrada fechou volta com o motivo
--      "fechada", a data, a hora, o porquê gravado e o contato fora da pausa (DEC-432, sql/200), sem ordem pendente; a
--      liberada continua "ja_liberada".
BEGIN;
-- O relógio do teste, que anda: as funções do ml leem a ml.now() antes da pg_catalog.now().
DO $$ BEGIN PERFORM set_config('t198.agora', '2026-12-16 09:00-03', true); END $$;   -- uma quarta-feira, de manhã
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT current_setting('t198.agora')::timestamptz $$;
DO $t$
DECLARE
  r jsonb; f1 bigint; f2 bigint; m1 bigint; m2 bigint; l1 bigint; l2 bigint; v_id bigint; v_k bigint; i int;
  ids1 bigint[] := '{}'; ids2 bigint[] := '{}'; ok1 int := 0; ok2 int := 0; n int;
  mm bigint; kk bigint; msg bigint; e1 bigint; e2 bigint; h text := encode(sha256(convert_to('t198esc', 'UTF8')), 'hex');
BEGIN
  -- ---------- 1. A vez da frente com limite ----------
  PERFORM ml.marcar_numero(true);
  UPDATE ml.estado_geral SET parado = false;
  INSERT INTO ml.testes_li (nicho, negocio, termo) VALUES ('nicho_teste', 'rxsync', 'nicho de teste') ON CONFLICT (nicho) DO NOTHING;
  INSERT INTO ml.frentes (negocio, nicho, cidade) VALUES ('rxsync', 'nicho_teste', 'Cidade Exemplo') RETURNING id INTO f1;
  INSERT INTO ml.frentes (negocio, nicho, cidade) VALUES ('rxsync', 'nicho_teste', 'Vila Inventada') RETURNING id INTO f2;
  UPDATE ml.cerca SET estado = 'ligada' WHERE id;
  ASSERT ml.frente_trabalha(f1) AND ml.frente_trabalha(f2), 'as frentes do teste não trabalham';
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio, da_empresa, frente_id)
  VALUES ('em_andamento', 'Teste', 'nicho', 'RXSync', false, 'rxsync', 4, true, f1) RETURNING id INTO m1;
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel_negocio, da_empresa, frente_id)
  VALUES ('em_andamento', 'Teste', 'nicho', 'RXSync', false, 'rxsync', 4, true, f2) RETURNING id INTO m2;
  INSERT INTO ml.lotes (missao_id, codigo, tipo, liberado) VALUES (m1, 'TST198A', 'primeiro', true) RETURNING id INTO l1;
  INSERT INTO ml.lotes (missao_id, codigo, tipo, liberado) VALUES (m2, 'TST198B', 'primeiro', true) RETURNING id INTO l2;
  -- A frente 1 tem 20 primeiras mensagens na fila; a frente 2, 6, cada uma a um contato que só atende das 20h às 21h
  -- (fora de todos os horários de abordagem).
  FOR i IN 1..20 LOOP
    INSERT INTO ml.mensagens (lote_id, numero_hmac, direcao, texto, estado)
    VALUES (l1, encode(sha256(('t198a' || i)::bytea), 'hex'), 'saida', NULL, 'na_fila') RETURNING id INTO v_id;
    ids1 := ids1 || v_id;
  END LOOP;
  FOR i IN 1..6 LOOP
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, horario_atendimento)
    VALUES (m2, 'empresa', 'Clínica Exemplo ' || i, '5500000' || '19800' || i, encode(sha256(('t198b' || i)::bytea), 'hex'),
            'pesquisa', 'teste', 'teste', 'a_contatar', true, '{"dias":[1,2,3,4,5],"inicio":"20:00","fim":"21:00"}')
    RETURNING id INTO v_k;
    INSERT INTO ml.mensagens (lote_id, contato_id, numero_hmac, direcao, texto, estado)
    VALUES (l2, v_k, encode(sha256(('t198b' || i)::bytea), 'hex'), 'saida', 'Abertura inventada.', 'na_fila') RETURNING id INTO v_id;
    ids2 := ids2 || v_id;
  END LOOP;
  ASSERT ml.horario_de_abordagem(ml.now()) = 'manha', 'o relógio do teste não está na manhã';

  -- A manhã: o 22 tenta a frente 2, que fica presa pelo horário do contato (e marca a tentativa, como na fila).
  FOREACH v_id IN ARRAY ids2 LOOP
    r := ml.liberar_envio(v_id);
    ASSERT NOT (r->>'liberar')::boolean AND r->>'motivo' = 'fora_do_horario', 'a frente 2 não ficou presa pelo horário: ' || r::text;
    UPDATE ml.mensagens SET tentou_em = ml.now() WHERE id = v_id;
  END LOOP;
  -- A frente 1, a da vez seguinte, não espera a frente presa: usa as 5 do horário (antes, levava 1 e o horário sobrava).
  FOREACH v_id IN ARRAY ids1 LOOP
    IF NOT ml.cota_do_horario_cheia(v_id) AND ml.contar_abordagem(v_id) THEN ok1 := ok1 + 1;
    ELSE UPDATE ml.mensagens SET tentou_em = ml.now() WHERE id = v_id; END IF;
  END LOOP;
  ASSERT ok1 = 5, 'a frente presa segurou a vez: a frente 1 levou ' || ok1 || ' no horário';
  -- A conta pedida sem passar pela fila (a outra rodada do 22 que chegou junto) não passa das 5: a conferência é depois da trava.
  ASSERT NOT ml.contar_abordagem(ids1[20]), 'a conta passou de 5 no horário';
  -- A frente 2 solta no meio da manhã (o contato passa a atender o dia todo): o horário cheio continua cheio.
  UPDATE ml.contatos SET horario_atendimento = '{"dias":[1,2,3,4,5,6,7],"inicio":"00:00","fim":"23:59"}' WHERE missao_id = m2;
  FOREACH v_id IN ARRAY ids2 LOOP
    r := ml.liberar_envio(v_id);
    ASSERT r->>'motivo' = 'cota_do_horario', 'a frente 2 não parou na cota cheia: ' || r::text;
    UPDATE ml.mensagens SET tentou_em = ml.now() WHERE id = v_id;
    ASSERT NOT ml.contar_abordagem(v_id), 'passou de 5 no horário';
  END LOOP;
  SELECT count(*) INTO n FROM ml.abordagens WHERE dia = date '2026-12-16' AND horario = 'manha';
  ASSERT n = 5, 'a manhã não ficou em 5: ' || n;

  -- A tarde: as duas podem; a vez volta a ser repartida (a fila da mais velha para a mais nova, duas voltas).
  PERFORM set_config('t198.agora', '2026-12-16 13:00-03', true);
  ok1 := 0; ok2 := 0;
  FOR i IN 1..2 LOOP
    FOREACH v_id IN ARRAY ids1 || ids2 LOOP
      CONTINUE WHEN EXISTS (SELECT 1 FROM ml.abordagens WHERE mensagem_id = v_id);
      IF NOT ml.cota_do_horario_cheia(v_id) AND ml.contar_abordagem(v_id) THEN
        IF v_id = ANY (ids1) THEN ok1 := ok1 + 1; ELSE ok2 := ok2 + 1; END IF;
      ELSE UPDATE ml.mensagens SET tentou_em = ml.now() WHERE id = v_id; END IF;
    END LOOP;
  END LOOP;
  ASSERT ok1 + ok2 = 5, 'a tarde passou de 5 ou sobrou: ' || ok1 || ' + ' || ok2;
  ASSERT ok1 BETWEEN 2 AND 3 AND ok2 BETWEEN 2 AND 3, 'a vez não voltou a ser repartida: frente 1 ' || ok1 || ', frente 2 ' || ok2;

  -- O fim da tarde: mais 5, e o dia fecha em 15; outra rodada no mesmo horário não passa.
  PERFORM set_config('t198.agora', '2026-12-16 17:00-03', true);
  FOR i IN 1..2 LOOP
    FOREACH v_id IN ARRAY ids1 || ids2 LOOP
      CONTINUE WHEN EXISTS (SELECT 1 FROM ml.abordagens WHERE mensagem_id = v_id);
      IF NOT (NOT ml.cota_do_horario_cheia(v_id) AND ml.contar_abordagem(v_id)) THEN
        UPDATE ml.mensagens SET tentou_em = ml.now() WHERE id = v_id;
      END IF;
    END LOOP;
  END LOOP;
  PERFORM set_config('t198.agora', '2026-12-16 18:30-03', true);
  FOREACH v_id IN ARRAY ids1 || ids2 LOOP
    ASSERT EXISTS (SELECT 1 FROM ml.abordagens WHERE mensagem_id = v_id) OR NOT ml.contar_abordagem(v_id), 'o fim da tarde passou de 5';
  END LOOP;
  SELECT count(*) INTO n FROM ml.abordagens WHERE dia = date '2026-12-16';
  ASSERT n = 15, 'o dia não ficou em 15: ' || n;
  ASSERT ml.abordagens_livres_hoje() = 0, 'o dia cheio ainda tem abordagens livres';
  -- À noite, nada.
  PERFORM set_config('t198.agora', '2026-12-16 20:00-03', true);
  ASSERT NOT ml.contar_abordagem(ids1[20]), 'saiu abordagem à noite';

  -- ---------- 2. A escalada fechada ----------
  PERFORM set_config('t198.agora', '2026-12-16 14:30-03', true);
  r := ml.criar_missao(jsonb_build_object('objetivo','o','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Fulana Fechada Exemplo','numero','11 3456-73' || '98','numero_hmac',h,
                                             'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
  ASSERT (r->>'ok')::boolean, 'a missão: ' || r::text;
  mm := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = mm;
  SELECT id INTO kk FROM ml.contatos WHERE numero_hmac = h;
  UPDATE ml.contatos SET estado = 'contatado', ativo = true WHERE id = kk;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado)
  VALUES (kk, h, 'entrada', 'texto inventado', 'recebida') RETURNING id INTO msg;
  e1 := (ml.escalar_contato(kk, msg, 'escalar', 'hostil', 'Frase inventada.')->>'escalada_id')::bigint;
  ASSERT e1 IS NOT NULL, 'não escalou';
  PERFORM ml.encerrar_missao(mm, 'encerrar', false, NULL);
  ASSERT (SELECT estado = 'fechada' FROM ml.escaladas WHERE id = e1), 'a escalada não fechou com a missão';
  SELECT count(*) INTO n FROM ml.ordens_pendentes;
  r := ml.pedir_liberar_contato(e1, 'Diga que eu ligo amanhã.');
  ASSERT r->>'motivo' = 'fechada', 'a fechada não voltou como fechada: ' || r::text;
  ASSERT r->>'fechada_por' = 'missao_encerrada' AND r->>'quando' = 'hoje' AND r->>'hora' = '14h30'
         AND (r->>'escalada_id')::bigint = e1, 'a fechada sem quando ou por quê: ' || r::text;
  -- Desde a DEC-432 (sql/200), a missão encerrada tira a pausa ao fechar: o 17 diz que ela responde uma vez.
  ASSERT NOT (r->>'pausado')::boolean, 'a fechada disse que o contato continua pausado: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.ordens_pendentes) = n, 'a fechada criou uma ordem pendente';
  -- No dia seguinte, a data.
  PERFORM set_config('t198.agora', '2026-12-17 10:00-03', true);
  ASSERT ml.pedir_liberar_contato(e1, '')->>'quando' = 'em 16/12', 'a data do dia seguinte';
  -- A escalada usada (já liberada) continua "ja_liberada".
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, frase, estado, liberada_em, usada_em)
  VALUES (kk, msg, 'escalar', 'hostil', 'Frase inventada.', 'usada', ml.now(), ml.now()) RETURNING id INTO e2;
  ASSERT ml.pedir_liberar_contato(e2, '')->>'motivo' = 'ja_liberada', 'a usada mudou de motivo';
END
$t$;
ROLLBACK;
