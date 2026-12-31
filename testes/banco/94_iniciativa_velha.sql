-- Teste: a mensagem por iniciativa dela que ficou velha na fila (sql/089, DEC-277). A cobrança e a vez da retomada vão marcadas; a marcada de mais
-- de 24 horas só sai da fila, com as partes, e nunca volta ao 21 para responder de novo à última mensagem da pessoa; a mais nova sai, também depois
-- de uma pausa, mas só na janela; a cobrança velha avisa o Jean; o 21 que responde de novo poupa a cobrança; a resposta comum continua voltando ao
-- 21, sem levar a marcada. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; rt bigint; mp bigint; k bigint; k3 bigint; k4 bigint; p bigint; v bigint; f record;
  tel text := '5511934' || '560' || '941'; tel3 text := '5511934' || '560' || '943'; tel4 text := '5511934' || '560' || '944';
  h text := encode(sha256('velha94a'::bytea), 'hex'); h3 text := encode(sha256('velha94c'::bytea), 'hex');
  h4 text := encode(sha256('velha94d'::bytea), 'hex');
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.tudo';
  mp := ml.missao_permanente('rxsync');
  UPDATE ml.missoes SET janela = NULL WHERE id = mp;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mp, 'pessoa', 'Dona Inventada', tel, h, 'cliente', 'inventado', 'execução do contrato (teste)', 'respondeu', true, 'CLI-941', 'rxsync', 2)
  RETURNING id INTO k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (mp, 'pessoa', 'Terceira Inventada', tel3, h3, 'cliente', 'inventado', 'execução do contrato (teste)', 'respondeu', true, 'rxsync', 2)
  RETURNING id INTO k3;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (mp, 'pessoa', 'Quarta Inventada', tel4, h4, 'cliente', 'inventado', 'execução do contrato (teste)', 'respondeu', true, 'rxsync', 2)
  RETURNING id INTO k4;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, texto, estado, criada_em) VALUES
    (k, h, 'entrada', 'texto', 'oi', 'recebida', now() - interval '3 days'),
    (k3, h3, 'entrada', 'texto', 'oi', 'recebida', now() - interval '3 days'),
    (k4, h4, 'entrada', 'texto', 'oi', 'recebida', now() - interval '3 days');

  -- 1. A iniciativa com mais de 24 horas na fila (como depois de uma pausa longa): só sai da fila; o 21 não é chamado.
  v := ml.enfileirar_resposta(k, 'Uma iniciativa inventada.', 'texto'); PERFORM ml.marcar_iniciativa(v, 'retomada');
  UPDATE ml.mensagens SET criada_em = now() - interval '25 hours', sai_depois_de = NULL WHERE id = v;
  FOR f IN SELECT * FROM ml.fila_para_enviar(10, ARRAY['', '']) LOOP
    ASSERT f.contato_id IS DISTINCT FROM k, 'a iniciativa velha voltou ao 21 ou saiu: ' || f.acao;
  END LOOP;
  ASSERT (SELECT estado = 'descartada' AND motivo = 'iniciativa_velha' FROM ml.mensagens WHERE id = v), 'a iniciativa velha ficou na fila';

  -- 2. Só as duas marcas valem: a mensagem que o negócio pedia saiu (DEC-637).
  BEGIN
    PERFORM ml.marcar_iniciativa(v, 'pedida'); RAISE EXCEPTION 'a pedida ainda marca';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  -- 3. A mais nova sai, também depois de uma pausa (não responde a nada).
  v := ml.enfileirar_resposta(k, 'Outra iniciativa inventada.', 'texto'); PERFORM ml.marcar_iniciativa(v, 'retomada');
  UPDATE ml.mensagens SET criada_em = now() - interval '2 hours', sai_depois_de = NULL WHERE id = v;
  UPDATE ml.missoes SET retomada_em = now() - interval '1 minute' WHERE id = mp;
  SELECT * INTO f FROM ml.fila_para_enviar(10, ARRAY['', '']) x WHERE x.contato_id = k;
  ASSERT f.acao = 'enviar' AND f.mensagem_id = v, 'a iniciativa nova depois da pausa: ' || COALESCE(f.acao, '(nada)');
  UPDATE ml.missoes SET retomada_em = NULL WHERE id = mp;

  -- 4. A resposta comum velha continua voltando ao 21 (DEC-145).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, texto, estado, criada_em)
  VALUES (k3, h3, 'saida', 'texto', 'Resposta inventada.', 'na_fila', now() - interval '25 hours') RETURNING id INTO v;
  SELECT * INTO f FROM ml.fila_para_enviar(10, ARRAY['', '']) x WHERE x.contato_id = k3;
  ASSERT f.acao = 'reescrever', 'a resposta velha não voltou ao 21: ' || COALESCE(f.acao, '(nada)');

  -- 5. A vez da retomada em duas partes, velha: as duas saem da fila, sem reescrever.
  v := ml.enfileirar_resposta(k4, E'Oi, tudo bem?\n\nVi que você começou o cadastro.', 'texto');
  PERFORM ml.marcar_iniciativa(v, 'retomada');
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE (id = v OR parte_de = v) AND iniciativa = 'retomada') = 2, 'as partes não foram marcadas';
  UPDATE ml.mensagens SET criada_em = now() - interval '25 hours', sai_depois_de = NULL WHERE id = v OR parte_de = v;
  FOR f IN SELECT * FROM ml.fila_para_enviar(10, ARRAY['', '']) LOOP
    ASSERT f.contato_id IS DISTINCT FROM k4, 'a retomada velha voltou ao 21 ou saiu: ' || f.acao;
  END LOOP;
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE (id = v OR parte_de = v) AND estado = 'descartada' AND motivo = 'iniciativa_velha') = 2, 'as partes ficaram';

  -- 6. A janela fechada segura a marcada de menos de 24 horas, mesmo a quem já escreveu (DEC-277); a resposta comum sai.
  v := ml.enfileirar_resposta(k3, 'Um aviso inventado na janela.', 'texto');
  PERFORM ml.marcar_iniciativa(v, 'cobranca');
  UPDATE ml.mensagens SET criada_em = now() - interval '2 hours', sai_depois_de = NULL WHERE id = v;
  UPDATE ml.mensagens SET estado = 'descartada' WHERE contato_id = k3 AND estado = 'na_fila' AND id <> v;
  UPDATE ml.missoes SET janela = jsonb_build_object('faixas', jsonb_build_array(jsonb_build_object('dias',
    jsonb_build_array((extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo')::int % 7) + 1), 'inicio', '08:00', 'fim', '19:00')))
  WHERE id = mp;
  ASSERT NOT ml.dentro_da_janela((SELECT janela FROM ml.missoes WHERE id = mp), now()), 'a janela do teste inclui agora';
  ASSERT (ml.liberar_envio(v)->>'motivo') = 'fora_do_horario', 'a marcada saiu fora da janela';
  UPDATE ml.mensagens SET iniciativa = NULL WHERE id = v;
  ASSERT (ml.liberar_envio(v)->>'liberar')::boolean, 'a resposta comum esperou a janela';
  UPDATE ml.mensagens SET iniciativa = 'cobranca' WHERE id = v;
  UPDATE ml.missoes SET janela = NULL WHERE id = mp;

  -- 7. A resposta velha e a marcada do mesmo contato: a velha volta ao 21, e a marcada (menos de 24 horas) fica na fila.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, texto, estado, criada_em)
  VALUES (k3, h3, 'saida', 'texto', 'Outra resposta inventada.', 'na_fila', now() - interval '26 hours');
  SELECT * INTO f FROM ml.fila_para_enviar(10, ARRAY['', '']) x WHERE x.contato_id = k3 LIMIT 1;
  ASSERT f.acao = 'reescrever', 'a resposta velha com a marcada: ' || COALESCE(f.acao, '(nada)');
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = v) IN ('na_fila', 'enviada'), 'o descarte em massa levou a marcada';

  -- 8. O 21 que responde de novo tira da fila a vez da retomada, mas não a cobrança.
  UPDATE ml.mensagens SET estado = 'descartada' WHERE contato_id = k4 AND estado = 'na_fila';
  p := ml.enfileirar_resposta(k4, 'Uma cobrança inventada.', 'texto'); PERFORM ml.marcar_iniciativa(p, 'cobranca');
  rt := ml.enfileirar_resposta(k4, 'Uma retomada inventada.', 'texto'); PERFORM ml.marcar_iniciativa(rt, 'retomada');
  PERFORM ml.tirar_respostas_na_fila(k4);
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = p) = 'na_fila', 'o 21 tirou a cobrança';
  ASSERT (SELECT estado = 'descartada' AND motivo = 'substituida' FROM ml.mensagens WHERE id = rt), 'o 21 não tirou a retomada';

  -- 9. A cobrança velha avisa o Jean (retida).
  UPDATE ml.mensagens SET criada_em = now() - interval '25 hours', sai_depois_de = NULL WHERE id = p;
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(10, ARRAY['', '']) x WHERE x.mensagem_id = p AND x.acao = 'retida' AND x.motivo = 'iniciativa_velha'),
         'a cobrança velha não avisou';

  -- 10. Quem marca: a cobrança no 61 e a vez da retomada no 21.
  ASSERT pg_get_functiondef('ml.retomadas_a_fazer(integer)'::regprocedure) LIKE '%marcar_iniciativa(v_fila, ''cobranca'')%', 'a cobrança não marca';
  ASSERT pg_get_functiondef('ml.gravar_retomada(bigint, text, text)'::regprocedure) LIKE '%marcar_iniciativa(v_fila, ''retomada'')%', 'a retomada não marca';
END
$t$;
ROLLBACK;
