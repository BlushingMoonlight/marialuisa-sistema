-- Teste: com a cerca pausada pelo Jean, ela para o que é iniciativa dela e continua a responder quem escreve (sql/267;
-- DEC-518; trava 153). A abertura e o retorno não saem; a resposta sai uma vez; o segurado, o freio, o "parar tudo" e a
-- missão pausada à mão continuam sem resposta, e o Jean é avisado; retomar segue a regra de sempre. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; todo jsonb := '{"dias":[1,2,3,4,5,6,7]}'; f bigint; m bigint; l bigint; i integer; x record;
  h text[]; k bigint[] := '{}'; v bigint; ab bigint[] := '{}'; ret bigint; rel bigint; e bigint; resp bigint; n integer;
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false, retornos_pausados = false, ia_parada = false WHERE id;
  INSERT INTO ml.frentes (negocio, nicho, cidade) VALUES ('rxsync', 'clinicas', 'Cidade Exemplo') RETURNING id INTO f;
  UPDATE ml.cerca SET estado = 'ligada', pausada_por = NULL, verba_mes_reais = 100, teto_dia_reais = 10, janela = todo WHERE id;
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, papel, negocio, marca, papel_negocio, janela, retornos, aprovar_antes, da_empresa, frente_id)
  VALUES ('em_andamento', 'Inventado', 'Inventado', 'RXSync', 'prospeccao', 'rxsync', 'rxsync', 4, todo, 1, false, true, f) RETURNING id INTO m;
  ASSERT (SELECT estado = 'em_andamento' AND pausada_pela IS NULL FROM ml.missoes WHERE id = m), 'a missão não andou com a cerca ligada';
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (m, 'primeiro', true, now()) RETURNING id INTO l;
  -- 1: abertura na fila; 2: retorno vencido; 3: retorno já escrito, na fila; 4: escreve; 5: segurada com a abertura na
  -- fila; 6: outra segurada que escreve; 7: abertura na fila e escreve.
  FOR i IN 1..7 LOOP
    h[i] := encode(sha256(convert_to('cerca267' || i, 'UTF8')), 'hex');
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
    VALUES (m, 'pessoa', 'Pessoa Inventada ' || i, '5511934' || '267' || '00' || i, h[i], 'pesquisa', 'Inventado', 'Inventada',
            CASE WHEN i IN (1, 5, 7) THEN 'a_contatar' ELSE 'contatado' END, 'rxsync', 4) RETURNING id INTO v;
    k := k || v;
    IF i IN (1, 5, 7) THEN
      INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
      VALUES (v, h[i], l, 'saida', 'Uma abertura inventada, quer testar?', 'texto', 'na_fila') RETURNING id INTO v;
      ab := ab || v;
    ELSE
      INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, criada_em, enviada_em)
      VALUES (v, h[i], l, 'saida', 'Uma abertura inventada, quer testar?', 'texto', 'enviada', now() - interval '10 days', now() - interval '10 days');
    END IF;
  END LOOP;
  UPDATE ml.contatos SET segurada_em = now() WHERE id IN (k[5], k[6]);
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  SELECT k[g], h[g], 'entrada', 'Uma dúvida inventada.', 'recebida', now() - interval '9 days' FROM unnest(ARRAY[2, 3]) g;
  UPDATE ml.contatos SET estado = 'interessado' WHERE id IN (k[2], k[3]);
  UPDATE ml.relacoes SET contato_id = k[2], etapa = 'interessado', aberta = true, retornos_feitos = 0, retornos_parados = false,
    retorno_base_em = now() - interval '8 days', retorno_em = now() - interval '2 days'
  WHERE pessoa_id = (SELECT pessoa_id FROM ml.contatos WHERE id = k[2]) AND tipo = 'venda_rxsync' RETURNING id INTO rel;
  ASSERT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) q WHERE q.relacao_id = rel) AND ml.retorno_vale(rel), 'o teste não tem um retorno vencido';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, retorno) VALUES (k[3], h[3], 'saida', 'Um retorno inventado.', 'na_fila', true) RETURNING id INTO ret;

  -- ---------- A regra vale para a cerca que já estava pausada (as missões paradas pela regra antiga) ----------
  UPDATE ml.cerca SET estado = 'pausada', pausada_por = 'jean' WHERE id;
  ALTER TABLE ml.missoes DISABLE TRIGGER missoes_da_cerca;
  UPDATE ml.missoes SET estado = 'pausada', pausada_pela = 'cerca' WHERE id = m;
  ALTER TABLE ml.missoes ENABLE TRIGGER missoes_da_cerca;
  PERFORM ml.ajustar_missoes_da_empresa();
  ASSERT (SELECT estado = 'em_andamento' AND pausada_pela = 'cerca' FROM ml.missoes WHERE id = m), 'a cerca já pausada não passou à regra nova';
  ASSERT ml.ajustar_missoes_da_empresa() = 0, 'o ajuste mexe de novo no que já está certo';
  ASSERT NOT ml.frente_trabalha(f) AND NOT ml.frente_abre_lote(f), 'a frente abriria lote com a cerca pausada';
  UPDATE ml.mensagens SET criada_em = now() + interval '1 second' WHERE id = ret;   -- o retorno mais novo que a volta

  -- ---------- A iniciativa não sai ----------
  FOREACH v IN ARRAY ab || ret LOOP
    ASSERT ml.liberar_envio(v)->>'motivo' = 'cerca_pausada', 'a fila soltou a iniciativa: ' || ml.liberar_envio(v)::text;
    ASSERT NOT ml.reservar_envio(v), 'a porta de saída soltou a iniciativa';
  END LOOP;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(20, '{}') q WHERE q.acao = 'enviar'), 'a fila mandou algo com a cerca pausada';
  ASSERT (SELECT bool_and(estado = 'na_fila') FROM ml.mensagens WHERE id = ANY (ab || ret)), 'a pausa tirou algo da fila';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) q WHERE q.relacao_id = rel) AND NOT ml.retorno_vale(rel), 'o retorno vencido seria escrito';
  ASSERT ml.retorno_preso(rel) = 'cerca_pausada', 'o motivo do retorno preso: ' || COALESCE(ml.retorno_preso(rel), 'nada');
  -- A mensagem por iniciativa dela a quem já escreveu um dia também não é resposta.
  v := ml.enfileirar_resposta(k[2], 'Uma cobrança inventada.', 'texto');
  PERFORM ml.marcar_iniciativa(v, 'pedida');
  ASSERT NOT ml.reservar_envio(v) AND ml.liberar_envio(v)->>'motivo' = 'cerca_pausada', 'a iniciativa a quem já escreveu saiu';
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE id = v;

  -- ---------- Quem escreve é respondido, uma vez ----------
  FOREACH i IN ARRAY ARRAY[4, 7] LOOP
    r := ml.receber_e_atender(h[i], h[i], false, 'Oi, como funciona?', 'texto', '{}', NULL, NULL);
    ASSERT r->>'acao' = 'ia', 'a mensagem não foi à IA: ' || r::text;
    e := (r->>'mensagem_id')::bigint;
    ASSERT (ml.quem_responde(e)->>'responder')::boolean, 'ninguém responde';
    r := ml.gravar_resposta(e, k[i], 'Funciona pelo WhatsApp do consultório', NULL, NULL, NULL, 'respondeu');
    SELECT id INTO resp FROM ml.mensagens WHERE contato_id = k[i] AND direcao = 'saida' AND lote_id IS NULL AND estado = 'na_fila';
    ASSERT resp IS NOT NULL, 'a resposta não entrou na fila: ' || r::text;
    UPDATE ml.mensagens SET sai_depois_de = NULL WHERE id = resp;
    n := (SELECT count(*) FROM ml.fila_para_enviar(20, '{}') q WHERE q.acao = 'enviar' AND q.mensagem_id = resp);
    ASSERT n = 1, 'a resposta não saiu da fila: ' || ml.liberar_envio(resp)::text;
    ASSERT ml.reservar_envio(resp) AND NOT ml.reservar_envio(resp), 'a resposta não sai uma vez só';
    UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now(), tentou_em = now() WHERE id = resp;
    ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(20, '{}') q WHERE q.acao = 'enviar'), 'algo mais saiu';
  END LOOP;

  -- ---------- A segurada que escreve: não sai nada, e o Jean é avisado, também na segunda mensagem ----------
  r := ml.receber_e_atender(h[6], h[6], false, 'Vocês atendem hoje?', 'texto', '{}', NULL, NULL);
  UPDATE ml.contatos SET resposta_avisada_em = now(), sem_resposta_avisada_em = now() - interval '2 hours' WHERE id = k[6];   -- o aviso da primeira já saiu
  UPDATE ml.mensagens SET criada_em = now() - interval '2 minutes' WHERE contato_id = k[6] AND direcao = 'entrada';
  r := ml.respostas_para_avisar();
  SELECT q INTO r FROM jsonb_array_elements(r) q WHERE (q->>'contato_id')::bigint = k[6];
  ASSERT (r->>'detalhe')::jsonb->>'parada' = 'conversa_segurada' AND (r->>'detalhe')::jsonb->'sem_resposta' = 'true', 'o Jean não soube da segurada: ' || COALESCE(r::text, 'nada');
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.respostas_para_avisar()) q WHERE (q->>'contato_id')::bigint = k[6]), 'avisou duas vezes';
  -- Mesmo com uma resposta na fila, a segurada não recebe.
  v := ml.enfileirar_resposta(k[6], 'Uma resposta inventada', 'texto');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(20, '{}') q WHERE q.mensagem_id = v), 'a segurada recebeu';
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE id = v;

  -- ---------- O "parar tudo": nada sai, nem a resposta; ao desligar, volta a responder ----------
  resp := ml.enfileirar_resposta(k[4], 'Outra resposta inventada', 'texto');
  ASSERT (ml.liberar_envio(resp)->>'liberar')::boolean, 'a resposta de teste não sairia';
  PERFORM ml.parar_tudo(true);
  ASSERT (SELECT estado = 'pausada' AND pausada_pela = 'cerca' FROM ml.missoes WHERE id = m), 'o parar tudo não pausou a missão';
  ASSERT NOT ml.reservar_envio(resp) AND NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(20, '{}')), 'saiu com o parar tudo';
  ASSERT ml.por_que_nao_responde(k[4])->>'parada' = 'empresa_parada', 'o porquê com o parar tudo';
  PERFORM ml.parar_tudo(false);
  ASSERT (SELECT estado = 'em_andamento' AND pausada_pela = 'cerca' FROM ml.missoes WHERE id = m)
     AND (SELECT pausada_por FROM ml.cerca) = 'jean', 'depois do parar tudo, não voltou a só responder';
  -- A cerca que o próprio "parar tudo" pausou não responde até o Jean retomar, como antes.
  UPDATE ml.cerca SET pausada_por = 'parar_tudo' WHERE id;
  PERFORM ml.ajustar_missoes_da_empresa();
  ASSERT (SELECT estado FROM ml.missoes WHERE id = m) = 'pausada' AND NOT ml.reservar_envio(resp), 'respondeu com a cerca do parar tudo';
  UPDATE ml.cerca SET pausada_por = 'jean' WHERE id;
  PERFORM ml.ajustar_missoes_da_empresa();

  -- ---------- O freio: nada sai, e quem escreve vira aviso na hora ----------
  PERFORM ml.frear_frente(f, 'pedidos_para_sair');
  ASSERT (SELECT estado = 'pausada' AND pausada_pela = 'freio' FROM ml.missoes WHERE id = m) AND NOT ml.reservar_envio(resp), 'respondeu com a frente freada';
  UPDATE ml.contatos SET resposta_avisada_em = now(), sem_resposta_avisada_em = NULL WHERE id = k[4];
  r := ml.receber_e_atender(h[4], h[4], false, 'E quanto custa?', 'texto', '{}', NULL, NULL);
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE id = resp;
  SELECT q INTO r FROM jsonb_array_elements(ml.respostas_para_avisar()) q WHERE (q->>'contato_id')::bigint = k[4];
  ASSERT (r->>'detalhe')::jsonb->>'parada' = 'frente_freada' AND ((r->>'detalhe')::jsonb->>'frente')::bigint = f, 'o Jean não soube de quem escreveu com o freio: ' || COALESCE(r::text, 'nada');
  -- A mensagem automática da empresa não vira esse aviso.
  UPDATE ml.contatos SET resposta_avisada_em = now(), sem_resposta_avisada_em = NULL WHERE id = k[4];
  UPDATE ml.mensagens SET texto = 'Olá! No momento estamos fora do horário de atendimento.', criada_em = now() WHERE contato_id = k[4] AND estado = 'sem_resposta_ia';
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.respostas_para_avisar()) q WHERE (q->>'contato_id')::bigint = k[4]), 'a automática virou aviso';
  -- A frente retomada com a cerca ainda pausada volta só a responder; a que ficou guardada é respondida pelo 05.
  ASSERT (ml.bora_trabalhar(jsonb_build_object('acao', 'retomar_frente', 'frente', f))->>'ok')::boolean, 'retomar a frente';
  ASSERT (SELECT estado = 'em_andamento' AND pausada_pela = 'cerca' FROM ml.missoes WHERE id = m), 'a frente retomada soltou a cerca';
  ASSERT EXISTS (SELECT 1 FROM ml.retomar_sem_resposta_ia() q WHERE q.contato_id = k[4]), 'a guardada não foi respondida na volta';

  -- ---------- A missão pausada à mão: nada sai, e a volta da cerca não a solta ----------
  resp := ml.enfileirar_resposta(k[4], 'Mais uma resposta inventada', 'texto');
  PERFORM ml.encerrar_missao(m, 'pausar', false, NULL);
  ASSERT (SELECT estado = 'pausada' AND pausada_pela IS NULL FROM ml.missoes WHERE id = m), 'a pausa à mão ficou como da cerca';
  ASSERT NOT ml.reservar_envio(resp) AND ml.liberar_envio(resp)->>'liberar' = 'false', 'respondeu com a missão pausada à mão';
  ASSERT (ml.bora_trabalhar('{"acao": "retomar"}')->>'ok')::boolean, 'retomar';
  ASSERT (SELECT estado FROM ml.missoes WHERE id = m) = 'pausada', 'a volta da cerca soltou a missão pausada à mão';
  ASSERT (ml.bora_trabalhar('{"acao": "pausar"}')->>'ok')::boolean, 'pausar';
  PERFORM ml.encerrar_missao(m, 'retomar', false, NULL);
  ASSERT (SELECT estado = 'em_andamento' AND pausada_pela = 'cerca' FROM ml.missoes WHERE id = m), 'retomada à mão com a cerca pausada';
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE id = resp;

  -- ---------- Retomar a cerca: a abertura e o retorno voltam pela regra de sempre; a segurada continua segurada ----------
  UPDATE ml.mensagens SET criada_em = now() - interval '1 minute', tentou_em = NULL WHERE id = ret;
  UPDATE ml.mensagens SET tentou_em = NULL WHERE id = ANY (ab);
  ASSERT (ml.bora_trabalhar('{"acao": "retomar"}')->>'ok')::boolean, 'retomar no fim';
  ASSERT (SELECT estado = 'em_andamento' AND pausada_pela IS NULL AND retomada_em = now() FROM ml.missoes WHERE id = m), 'a missão não voltou inteira';
  ASSERT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) q WHERE q.relacao_id = rel), 'o retorno vencido não voltou';
  ASSERT COALESCE(ml.liberar_envio(ab[1])->>'motivo', '') <> 'cerca_pausada', 'a abertura continua presa na cerca';
  FOR x IN SELECT * FROM ml.fila_para_enviar(20, '{}') LOOP
    ASSERT x.contato_id NOT IN (k[5], k[6]), 'a segurada foi solta pela volta';
    ASSERT x.acao <> 'enviar' OR x.mensagem_id = ab[1], 'saiu o que não devia na volta: ' || row_to_json(x)::text;
  END LOOP;
  ASSERT (SELECT estado = 'descartada' AND motivo = 'retorno_velho' FROM ml.mensagens WHERE id = ret), 'o retorno de antes da pausa não foi refeito: ' || (SELECT estado || COALESCE(motivo, '') FROM ml.mensagens WHERE id = ret);
  ASSERT (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = ab[2]) AND (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k[5]), 'a abertura segurada mudou';
  PERFORM ml.liberar_envio(ab[3]);
  ASSERT (SELECT estado = 'descartada' AND motivo = 'ja_em_conversa' FROM ml.mensagens WHERE id = ab[3]), 'a abertura de quem já conversa sairia depois da resposta';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(20, '{}') q WHERE q.acao = 'enviar' AND q.contato_id = k[4]), 'reenviou a quem já teve resposta';
END
$t$;
ROLLBACK;
