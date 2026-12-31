-- Teste do sql/378 (DEC-635; travas 64 e 152): o juiz recebe o conhecimento e o manual da marca inteiros, até a última letra; as regras dele não
-- mudam; o texto que passa do limite é cortado com aviso no registro técnico, uma linha por marca, que se resolve quando ele volta a caber; e a
-- anotação que falha não segura a mensagem. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; x record; mi bigint; k bigint; v_msgs bigint; v_regras text; h text;
  c_lim_c CONSTANT integer := ml.limite_do_juiz('conhecimento'); c_lim_m CONSTANT integer := ml.limite_do_juiz('manual');
BEGIN
  SELECT count(*) INTO v_msgs FROM ml.mensagens;
  SELECT string_agg(regra || tipo || texto, '|' ORDER BY ordem) INTO v_regras FROM ml.revisora_regras;
  ASSERT c_lim_c = 120000 AND c_lim_m = 40000 AND ml.limite_do_juiz('outro') IS NULL, 'os limites';
  UPDATE ml.touch_points SET construido = true, ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.conhecimento', 'avx.tudo', 'avx.conhecimento');
  DELETE FROM ml.registro_tecnico;

  FOR x IN SELECT * FROM (VALUES ('rxsync', 2, '5511934563' || '781'), ('avx', 3, '5511934563' || '782')) v(marca, papel, numero) LOOP
    h := encode(sha256(convert_to('t378' || x.marca, 'UTF8')), 'hex');
    INSERT INTO ml.missoes (papel, negocio, marca, estado, objetivo, publico, em_nome_de, aprovar_antes) VALUES ('prospeccao', x.marca, x.marca, 'em_andamento', 'teste 378', 'teste', x.marca, true) RETURNING id INTO mi;
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
    VALUES (mi, 'empresa', 'Empresa Inventada 378', x.numero, h, 'site', 'teste', 'teste', 'respondeu', x.marca, x.papel) RETURNING id INTO k;

    -- 1. Do tamanho de hoje (45.000 e 20.000 letras): chega até a última letra, e nada é anotado.
    UPDATE ml.conhecimento SET arquivo = E'# C\n' || repeat('Uma resposta inventada. ', 1875) || 'FIM-DO-CONHECIMENTO' WHERE marca = x.marca AND atual;
    PERFORM ml.publicar_manual('negocio_' || x.marca, repeat('Uma regra inventada. ', 950) || 'FIM-DO-MANUAL', repeat('a', 40));
    r := ml.permitido_para_o_juiz(k);
    ASSERT r->>'conhecimento' = ml.conhecimento_da_conversa(k)->>'texto' AND r->>'conhecimento' LIKE '%FIM-DO-CONHECIMENTO', x.marca || ': o conhecimento chegou cortado';
    ASSERT r->>'manual' = ml.ler_manual('negocio_' || x.marca) AND r->>'manual' LIKE '%FIM-DO-MANUAL', x.marca || ': o manual chegou cortado';
    ASSERT r->>'objetivo' = 'teste 378' AND r->'pode_dizer' = '[]' AND jsonb_array_length(r->'fatos') >= 4 AND r->>'origem' <> '', x.marca || ': o resto mudou: ' || (r - 'conhecimento' - 'manual')::text;
    ASSERT NOT EXISTS (SELECT 1 FROM ml.registro_tecnico), x.marca || ': anotou sem corte';

    -- 2. Passou do limite: cortado nele, com uma linha só no registro, que diz o tamanho e nada do texto.
    UPDATE ml.conhecimento SET arquivo = '# C' || repeat('x', c_lim_c) WHERE marca = x.marca AND atual;
    PERFORM ml.publicar_manual('negocio_' || x.marca, repeat('y', c_lim_m + 7), repeat('b', 40));
    PERFORM ml.permitido_para_o_juiz(k); r := ml.permitido_para_o_juiz(k);
    ASSERT length(r->>'conhecimento') = c_lim_c AND length(r->>'manual') = c_lim_m, x.marca || ': o limite não valeu';
    ASSERT (SELECT count(*) = 1 AND bool_and(vezes = 2 AND evento = 'juiz_sem_espaco' AND detalhe = x.marca || ': o conhecimento tem 120003 letras, e o juiz lê 120000; o manual tem 40007 letras, e o juiz lê 40000')
            FROM ml.registro_tecnico WHERE resolvido_em IS NULL), x.marca || ': o aviso: ' || COALESCE((SELECT string_agg(detalhe || ' ' || vezes, '|') FROM ml.registro_tecnico), 'nenhum');

    -- 3. Sem o conhecimento ligado, o aviso não se resolve; com os dois cabendo, sim. No limite exato, cabe.
    UPDATE ml.touch_points SET ligado = false WHERE nome = x.marca || '.conhecimento';
    PERFORM ml.publicar_manual('negocio_' || x.marca, repeat('y', c_lim_m), repeat('c', 40));
    r := ml.permitido_para_o_juiz(k);
    ASSERT r->>'conhecimento' = '' AND length(r->>'manual') = c_lim_m AND EXISTS (SELECT 1 FROM ml.registro_tecnico WHERE resolvido_em IS NULL), x.marca || ': resolveu sem ver o conhecimento';
    UPDATE ml.touch_points SET ligado = true WHERE nome = x.marca || '.conhecimento';
    UPDATE ml.conhecimento SET arquivo = repeat('x', c_lim_c) WHERE marca = x.marca AND atual;
    PERFORM ml.permitido_para_o_juiz(k);
    ASSERT NOT EXISTS (SELECT 1 FROM ml.registro_tecnico WHERE resolvido_em IS NULL), x.marca || ': o aviso não se resolveu';
    DELETE FROM ml.registro_tecnico;
  END LOOP;

  -- 4. A anotação que falha não segura a mensagem de ninguém.
  UPDATE ml.conhecimento SET arquivo = repeat('x', c_lim_c + 1) WHERE marca = 'avx' AND atual;
  ALTER TABLE ml.registro_tecnico ADD CONSTRAINT teste_378 CHECK (evento <> 'juiz_sem_espaco');
  SET LOCAL client_min_messages = error;
  ASSERT length(ml.permitido_para_o_juiz(k)->>'conhecimento') = c_lim_c, 'a anotação que falhou segurou a mensagem';
  ASSERT ml.permitido_para_o_juiz(NULL) IS NULL AND ml.permitido_para_o_juiz(-1) IS NULL, 'sem contato';

  ASSERT v_regras = (SELECT string_agg(regra || tipo || texto, '|' ORDER BY ordem) FROM ml.revisora_regras), 'as regras do juiz mudaram';
  ASSERT v_msgs = (SELECT count(*) FROM ml.mensagens), 'nasceu mensagem';
END
$t$;
ROLLBACK;
