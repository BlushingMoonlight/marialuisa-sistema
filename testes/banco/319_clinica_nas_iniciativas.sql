-- Dados inventados. Teste do sql/319 (DEC-574, trava 162): dois números da mesma clínica nunca recebem mensagens contrárias. Um já concluiu
-- o cadastro e usa a RXSync; o outro teria a iniciativa que supõe que falta algo. Nos dois sentidos, em todas as iniciativas, e com a rede
-- e quem tem dois negócios.
BEGIN;
INSERT INTO ml.estado_workflows (workflow, chave, valor) VALUES (97, 'prova_do_estado', jsonb_build_object('estado', 'boa', 'em', now() + interval '1 day')::text)
ON CONFLICT (workflow, chave) DO UPDATE SET valor = EXCLUDED.valor;
-- A RXSync de mentira: a clínica adiantada, a parada e o lead sem conta.
CREATE FUNCTION pg_temp.responder() RETURNS void LANGUAGE plpgsql AS $f$
DECLARE x jsonb; v_ref text;
BEGIN
  FOR x IN SELECT jsonb_array_elements(ml.rxsync_a_consultar()) LOOP
    v_ref := x->'corpo'->>'ref';
    PERFORM ml.rxsync_resposta(x->>'id', v_ref, 200, CASE
      WHEN v_ref LIKE 'CLI-FEITA%' THEN jsonb_build_object('tipo', 'clinica', 'ref', v_ref, 'relacao', 'cliente', 'etapa_codigo', 'em_dia', 'no_ar_desde', '2026-01-01', 'whatsapp_conectado', true, 'cobranca', 'em_dia', 'ultima_mensagem_ha_dias', 1)
      WHEN v_ref LIKE 'CLI-%' THEN jsonb_build_object('tipo', 'clinica', 'ref', v_ref, 'relacao', 'lead', 'etapa_codigo', 'chegou', 'whatsapp_conectado', false)
      ELSE jsonb_build_object('tipo', 'lead', 'ref', v_ref, 'relacao', 'lead', 'etapa_codigo', 'chegou', 'tem_conta', false) END);
  END LOOP;
END $f$;
CREATE FUNCTION pg_temp.contato(p_nome text, p_ref text, p_mail text) RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio, email)
  VALUES (ml.missao_permanente('rxsync'), 'pessoa', 'Inventada ' || p_nome, '55000' || (319000 + (SELECT count(*) FROM ml.contatos)), encode(sha256(('cl319' || p_nome)::bytea), 'hex'), 'site', 'ensaio', 'ensaio',
          'a_contatar', true, p_ref, 'rxsync', 2, p_mail || '@' || 'ensaio.exemplo') RETURNING id $f$;
-- A iniciativa que supõe que falta algo, no contato parado: para antes de escrever, cai na hora de sair, fica retida pela dúvida, ou sai.
CREATE FUNCTION pg_temp.tentar(p_contato bigint, p_caso text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE r bigint; m bigint; v text; i int; rel bigint;
BEGIN
  DELETE FROM ml.situacoes_rxsync; DELETE FROM ml.retomadas WHERE contato_id = p_contato;
  IF p_caso NOT IN ('retorno', 'lembrete') THEN
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, detalhe, evento_em, comeca_em, proximo_em, estado, passo)
    VALUES (p_contato, 'rxsync', split_part(p_caso, ' ', 1), CASE WHEN p_caso LIKE 'onboarding%' THEN '{"etapa": "aguardando_dados"}' ELSE '{}' END::jsonb, now() - interval '1 day', now() - interval '1 hour', now() - interval '1 minute', 'ativa',
            CASE WHEN p_caso LIKE '% 2' THEN 1 ELSE 0 END) RETURNING id INTO r;
    -- O cadastro concluído com o mesmo código ou e-mail nem abre a vez (a ml.vez_do_evento_atrasado).
    IF r IS NULL THEN RETURN 'nem abre'; END IF;
    PERFORM ml.pedir_situacao(p_contato); PERFORM pg_temp.responder(); PERFORM ml.parar_pela_situacao();
    IF (SELECT estado FROM ml.retomadas WHERE id = r) = 'parada' THEN RETURN 'parou'; END IF;
    UPDATE ml.retomadas SET passo = passo + 1, ultima_vez_em = now() - interval '1 minute' WHERE id = r;
  END IF;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, iniciativa, retorno)
  SELECT p_contato, k.numero_hmac, 'saida', CASE WHEN p_caso IN ('retorno', 'lembrete') THEN 'Oi! Vi que seu cadastro ficou no meio do caminho, posso ajudar?' ELSE 'Oi! Posso te ajudar com o próximo passo?' END,
         'na_fila', CASE WHEN r IS NOT NULL THEN 'retomada' END, p_caso = 'retorno' FROM ml.contatos k WHERE k.id = p_contato RETURNING id INTO m;
  IF p_caso = 'lembrete' THEN
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em) SELECT p_contato, k.numero_hmac, 'saida', 'Uma antes, inventada.', 'enviada', now() - interval '3 days' FROM ml.contatos k WHERE k.id = p_contato;
    UPDATE ml.mensagens SET texto = texto WHERE id = m;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) SELECT contato_id, numero_hmac, direcao, texto, 'na_fila' FROM ml.mensagens WHERE id = m RETURNING id INTO m;
  END IF;
  FOR i IN 1..3 LOOP v := ml.conferir_situacao(m); EXIT WHEN v <> 'esperar'; PERFORM pg_temp.responder(); END LOOP;
  IF v = 'ok' AND ml.duvida_da_clinica(m) THEN v := 'duvida'; END IF;
  DELETE FROM ml.mensagens WHERE contato_id = p_contato;
  RETURN v;
END $f$;
DO $t$
DECLARE lig text; ordem int; caso text; a bigint; b bigint; v text; esperado text; e bigint; n int := 0; x record; m bigint; r jsonb; todo jsonb := '{"dias":[1,2,3,4,5,6,7]}';
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false, retornos_pausados = false WHERE id;
  UPDATE ml.touch_points SET construido = true, ligado = true WHERE marca = 'rxsync';
  PERFORM ml.missao_permanente('rxsync'); UPDATE ml.missoes SET janela = todo WHERE id = ml.missao_permanente('rxsync');
  -- 1. Cada ligação, com o número parado criado antes ou depois do outro, e cada iniciativa.
  FOREACH lig IN ARRAY ARRAY['nenhuma', 'codigo', 'email', 'email_novo', 'jean', 'busca', 'dois_codigos'] LOOP
    FOR ordem IN 1..2 LOOP
      n := n + 1;
      IF ordem = 1 THEN a := pg_temp.contato('parada' || n, CASE lig WHEN 'codigo' THEN 'CLI-FEITA-' || n WHEN 'dois_codigos' THEN 'CLI-PARADA-' || n ELSE 'teste-ensaio-' || n END, CASE WHEN lig IN ('email', 'email_novo', 'dois_codigos') THEN 'dona' || n END); END IF;
      b := pg_temp.contato('feita' || n, 'CLI-FEITA-' || n, CASE WHEN lig IN ('email', 'email_novo', 'dois_codigos') THEN 'dona' || n END);
      IF ordem = 2 THEN a := pg_temp.contato('parada' || n, CASE lig WHEN 'codigo' THEN 'CLI-FEITA-' || n WHEN 'dois_codigos' THEN 'CLI-PARADA-' || n ELSE 'teste-ensaio-' || n END, CASE WHEN lig IN ('email', 'email_novo', 'dois_codigos') THEN 'dona' || n END); END IF;
      -- O e-mail que já valia antes da DEC-661 dá certeza; o novo, só dúvida.
      IF lig = 'email' THEN UPDATE ml.contatos SET email_certo = true WHERE id IN (a, b); END IF;
      INSERT INTO ml.origens_do_contato (contato_id, marca, evento, consentimento, base_legal, em) VALUES (b, 'rxsync', 'ficha.concluida', false, 'ensaio', now() - interval '2 hours');
      IF lig IN ('jean', 'busca') THEN
        -- A busca juntou as duas; com a palavra do Jean, vira certeza.
        INSERT INTO ml.empresas (nome, site_dominio) VALUES ('Inventada ' || n, 'c' || n || '.ensaio.exemplo') RETURNING id INTO e;
        UPDATE ml.pessoas SET empresa_id = e, empresa_negocio = 'rxsync' WHERE id IN (SELECT pessoa_id FROM ml.contatos WHERE id IN (a, b));
        IF lig = 'jean' THEN
          ASSERT ml.mesma_clinica(a, b) = 'duvida', 'só a busca já dava certeza';
          PERFORM ml.comando_atualizar_crm(jsonb_build_object('acao', 'mesma_empresa', 'negocio', 'rxsync', 'pessoa_id', (SELECT pessoa_id FROM ml.contatos WHERE id = a), 'outra_id', (SELECT pessoa_id FROM ml.contatos WHERE id = b)));
          ASSERT ml.mesma_clinica(a, b) = 'sim', 'a palavra do Jean não tirou a dúvida';
          -- Uma delas já dita com uma terceira, noutra hora: o comando grava o par, e não só a linha que faltava.
          UPDATE ml.atividades SET quando = now() - interval '2 days' WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = a) AND tipo = 'jean_contou';
          ASSERT ml.mesma_clinica(a, b) = 'duvida', 'duas palavras de horas diferentes valeram pelo par';
          PERFORM ml.comando_atualizar_crm(jsonb_build_object('acao', 'mesma_empresa', 'negocio', 'rxsync', 'pessoa_id', (SELECT pessoa_id FROM ml.contatos WHERE id = b), 'outra_id', (SELECT pessoa_id FROM ml.contatos WHERE id = a)));
          ASSERT ml.mesma_clinica(a, b) = 'sim', 'o comando repetido não gravou o par';
        END IF;
      END IF;
      FOREACH caso IN ARRAY ARRAY['ficha.iniciada', 'ficha.iniciada 2', 'onboarding.parado', 'mini_teste.concluido 2', 'formulario.enviado 2', 'retorno', 'lembrete'] LOOP
        v := pg_temp.tentar(a, caso);
        esperado := CASE WHEN lig = 'nenhuma' THEN 'ok' WHEN lig IN ('busca', 'dois_codigos', 'email_novo') THEN 'duvida' ELSE 'nao sai' END;
        -- Com o código próprio "Aguardando dados", a 2ª vez do mini teste e a do formulário também ficam na dúvida. O mesmo e-mail nem abre o cadastro parado.
        ASSERT CASE esperado WHEN 'nao sai' THEN v IN ('nem abre', 'parou', 'desmente', 'texto') ELSE v = esperado OR (lig IN ('dois_codigos', 'email_novo') AND caso LIKE 'ficha.iniciada%' AND v = 'nem abre') END, format('%s, ordem %s, %s: %s, esperado %s', lig, ordem, caso, v, esperado);
      END LOOP;
      -- No outro sentido: o que se diz à clínica adiantada é verdade dela, e sai.
      FOREACH caso IN ARRAY ARRAY['cliente.golive', 'whatsapp.caiu', 'cobranca.atrasada', 'teste.acabando'] LOOP
        v := pg_temp.tentar(b, caso);
        ASSERT v = CASE caso WHEN 'cliente.golive' THEN 'ok' ELSE 'parou' END, format('a adiantada, %s, %s: %s', lig, caso, v);
      END LOOP;
    END LOOP;
  END LOOP;

  -- 2. A rede e quem tem dois negócios: o que é da própria clínica, confirmado pelo código dela, sai; e a unidade nova com a conta parada, com
  -- o código dela e só a empresa em comum, também.
  a := pg_temp.contato('redeA', 'CLI-PARADA-R', NULL); b := pg_temp.contato('redeB', 'CLI-FEITA-R', NULL);
  INSERT INTO ml.empresas (nome, site_dominio) VALUES ('Rede Inventada', 'rede.ensaio.exemplo') RETURNING id INTO e;
  UPDATE ml.pessoas SET empresa_id = e, empresa_negocio = 'rxsync' WHERE id IN (SELECT pessoa_id FROM ml.contatos WHERE id IN (a, b));
  ASSERT pg_temp.tentar(a, 'onboarding.parado') = 'ok' AND pg_temp.tentar(b, 'cliente.golive') = 'ok', 'a unidade da rede ficou presa pela outra';
  a := pg_temp.contato('doisA', 'CLI-FEITA-X', 'dois'); b := pg_temp.contato('doisB', 'CLI-FEITA-Y', 'dois');
  ASSERT pg_temp.tentar(a, 'cliente.golive') = 'ok' AND pg_temp.tentar(b, 'cliente.golive') = 'ok', 'o check-in de quem tem dois negócios ficou preso';

  -- 3. O evento novo num número envelhece a resposta guardada do outro.
  a := pg_temp.contato('evA', NULL, 'evento'); b := pg_temp.contato('evB', 'CLI-FEITA-E', 'evento');
  UPDATE ml.contatos SET email_certo = true WHERE id IN (a, b);
  PERFORM ml.pedir_situacao(a); PERFORM pg_temp.responder();
  ASSERT (SELECT situacao = 'no_ar' FROM ml.situacoes_rxsync WHERE contato_id = a) AND ml.situacao_pronta(a), 'a situação não veio pela clínica';
  UPDATE ml.situacoes_rxsync SET consultada_em = now() - interval '10 minutes' WHERE contato_id = a;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado) VALUES (b, 'rxsync', 'cliente.cancelamento', now() - interval '5 minutes', now(), now() + interval '1 day', 'esperando');
  ASSERT NOT ml.situacao_vale(a, now() - interval '10 minutes'), 'a resposta de antes do evento da clínica ainda vale';

  -- 4. Pela fila: a dúvida fica retida, com o motivo em palavras e o "pode"; solta pelo Jean, não volta a prender.
  DELETE FROM ml.retomadas; DELETE FROM ml.situacoes_rxsync;
  a := pg_temp.contato('filaA', 'teste-ensaio-fila', NULL); b := pg_temp.contato('filaB', 'CLI-FEITA-F', NULL);
  INSERT INTO ml.empresas (nome, site_dominio) VALUES ('Fila Inventada', 'fila.ensaio.exemplo') RETURNING id INTO e;
  UPDATE ml.pessoas SET empresa_id = e, empresa_negocio = 'rxsync' WHERE id IN (SELECT pessoa_id FROM ml.contatos WHERE id IN (a, b));
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, passo, ultima_vez_em)
  VALUES (a, 'rxsync', 'ficha.iniciada', now() - interval '1 day', now() - interval '1 hour', now() + interval '1 day', 'ativa', 1, now() - interval '1 minute');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, iniciativa) SELECT a, numero_hmac, 'saida', 'Oi! Posso te ajudar com o próximo passo?', 'na_fila', 'retomada' FROM ml.contatos WHERE id = a RETURNING id INTO m;
  UPDATE ml.contatos SET horario_atendimento = NULL WHERE id = a;   -- o teste roda a qualquer hora
  FOR ordem IN 1..3 LOOP
    UPDATE ml.mensagens SET tentou_em = NULL WHERE id = m;
    SELECT * INTO x FROM ml.fila_para_enviar(5, '{}') f WHERE f.mensagem_id = m;
    EXIT WHEN x.acao IS NOT NULL; PERFORM pg_temp.responder();
  END LOOP;
  ASSERT x.acao = 'retida' AND x.motivo LIKE '%outro número, que pode ser da mesma clínica%' AND x.motivo LIKE '%me responda pode', 'a fila: ' || COALESCE(to_jsonb(x)::text, 'nada');
  ASSERT (SELECT estado = 'retida' AND motivo = 'duvida_da_clinica' FROM ml.mensagens WHERE id = m), 'não ficou retida';
  -- Enquanto ela está retida, o 61 não escreve outra: nem o retorno, nem a vez seguinte da retomada, em nenhuma rodada.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) SELECT a, numero_hmac, 'entrada', 'Queria testar, inventada', 'recebida', now() - interval '6 days' FROM ml.contatos WHERE id = a;
  UPDATE ml.contatos SET estado = 'lead' WHERE id = a;
  INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id, aberta, retorno_base_em) SELECT pessoa_id, 'venda_rxsync', 'lead', a, true, now() - interval '5 days' FROM ml.contatos WHERE id = a
  ON CONFLICT (pessoa_id, tipo) DO UPDATE SET etapa = 'lead', contato_id = a, aberta = true, retorno_base_em = now() - interval '5 days';
  SELECT id INTO e FROM ml.relacoes WHERE contato_id = a;
  UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute', retornos_feitos = 0, retornos_parados = false WHERE id = e;
  UPDATE ml.retomadas SET proximo_em = now() - interval '1 minute', texto_fixo = NULL WHERE contato_id = a;   -- pelo caminho da IA
  FOR ordem IN 1..3 LOOP
    PERFORM ml.pedir_situacoes(); PERFORM pg_temp.responder();
    ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = e AND f.acao = 'retorno'), 'o 61 escreveu outro retorno com um retido na dúvida';
    ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(10) f WHERE f.contato_id = a AND f.acao = 'contato'), 'o 61 escreveu outra vez com uma retida na dúvida';
  END LOOP;
  ASSERT ml.espera_a_duvida(a) AND NOT ml.espera_a_duvida(b), 'quem espera a dúvida';
  -- A pessoa escreveu: a retida não segura mais nada.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) SELECT a, numero_hmac, 'entrada', 'Oi, inventada', 'recebida', now() + interval '1 second' FROM ml.contatos WHERE id = a RETURNING id INTO n;
  ASSERT NOT ml.espera_a_duvida(a), 'a resposta da pessoa não soltou';
  DELETE FROM ml.mensagens WHERE id = n;
  -- Sem a retida (o controle), o retorno e a vez saem: é ela que segura.
  UPDATE ml.mensagens SET motivo = 'data_velha' WHERE id = m;
  UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute', retornos_parados = false, aberta = true WHERE id = e;
  UPDATE ml.contatos SET estado = 'lead' WHERE id = a;
  PERFORM ml.pedir_situacoes(); PERFORM pg_temp.responder();
  ASSERT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = e AND f.acao = 'retorno'), 'o controle: o retorno não sairia de todo jeito';
  ASSERT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(10) f WHERE f.contato_id = a AND f.acao = 'contato'), 'o controle: a vez não sairia de todo jeito';
  UPDATE ml.mensagens SET liberada_pelo_jean = true, estado = 'na_fila', motivo = NULL WHERE id = m;
  ASSERT NOT ml.duvida_da_clinica(m) AND ml.conferir_situacao(m) = 'ok', 'a solta pelo Jean voltou a prender';

  -- 5. Com o rxsync.estado desligado, nada muda.
  UPDATE ml.mensagens SET liberada_pelo_jean = false WHERE id = m;
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.estado';
  ASSERT NOT ml.duvida_da_clinica(m) AND ml.conferir_situacao(m) = 'ok' AND NOT ml.caso_desmentido('ficha.iniciada', '{}', 0, a), 'desligado, mudou';
END
$t$;
ROLLBACK;
