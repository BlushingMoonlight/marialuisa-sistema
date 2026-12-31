-- Teste: o que o CRM da RXSync manda à Maria, a agenda, a conferência do dia e a carga (sql/325, DEC-581, trava 171). Dados inventados. O
-- crm.mudou guarda só a versão maior e liga o LEAD- a quem veio pelo site; o crm.saiu bloqueia e apaga, também com a chave desligada e com o
-- "parar tudo"; a agenda nunca põe mensagem na fila; a simulação só conta; a carga só com a chave, sem repetir, com as datas verdadeiras.
BEGIN;
CREATE FUNCTION pg_temp.h(p text) RETURNS text LANGUAGE sql AS $$ SELECT encode(sha256(('crm325' || p)::bytea), 'hex') $$;
CREATE FUNCTION pg_temp.contato(p text, p_origem text, p_ref text DEFAULT NULL, p_missao bigint DEFAULT NULL) RETURNS bigint LANGUAGE sql AS $$
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa)
  VALUES (COALESCE(p_missao, ml.missao_permanente('rxsync')), 'pessoa', 'Pessoa ' || p, '5500900' || lpad((abs(hashtext(p)) % 1000000)::text, 6, '0'), pg_temp.h(p), p_origem, 'inventado', 'base (teste)', 'contatado', true, p_ref) RETURNING id $$;
CREATE FUNCTION pg_temp.msg(k bigint, p_dir text, p_dias integer) RETURNS bigint LANGUAGE sql AS $$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em, enviada_em)
  SELECT id, numero_hmac, p_dir, 'segredo da conversa', CASE p_dir WHEN 'saida' THEN 'enviada' ELSE 'recebida' END, now() - make_interval(days => p_dias), CASE p_dir WHEN 'saida' THEN now() - make_interval(days => p_dias) END FROM ml.contatos WHERE id = k RETURNING id $$;
CREATE FUNCTION pg_temp.retrato(p_lead text, p_versao integer, p_mais jsonb DEFAULT '{}') RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('lead', p_lead, 'versao', p_versao, 'relacao', 'lead', 'etapa_codigo', 'conversa', 'motivo_codigo', NULL, 'temperatura', 'morno', 'dono', 'maria', 'acao_id', NULL,
    'acao', NULL, 'acao_em', NULL, 'teste_fim', NULL, 'preco_combinado', NULL, 'cliente_id', NULL) || p_mais $$;
-- O evento chega pela porta de verdade, com a chave, e o 93 o trabalha. Devolve o que o 93 fez.
CREATE FUNCTION pg_temp.evento(p_tipo text, p_lead text, p_dados jsonb) RETURNS text LANGUAGE plpgsql AS $$
DECLARE r jsonb; e uuid := gen_random_uuid(); c jsonb;
BEGIN
  c := jsonb_build_object('versao', 1, 'tipo', p_tipo, 'evento_id', e, 'ocorrido_em', '2026-12-23T09:40:00-03:00', 'ref_externa', p_lead, 'dados', p_dados);
  r := ml.api_receber_evento(encode(sha256('chave-325'), 'hex'), c, 500, NULL);
  IF (r->>'codigo') IS DISTINCT FROM '202' THEN RETURN r::text; END IF;
  PERFORM ml.api_trabalhar_eventos();
  RETURN (SELECT motivo FROM ml.api_eventos WHERE evento_id = e);
END $$;
DO $t$
DECLARE x bigint; y bigint; k bigint; k2 bigint; fria bigint; mi bigint; r jsonb; v text; n integer; pid bigint; c jsonb; antes integer;
BEGIN
  UPDATE ml.estado_geral SET parado = false, numero_no_ar = true, retornos_pausados = false;
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', encode(sha256('chave-325'), 'hex'), '{eventos}', 'teste 325');
  INSERT INTO ml.missoes (papel, negocio, marca, estado, objetivo, publico, em_nome_de, aprovar_antes) VALUES ('prospeccao', 'rxsync', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', true) RETURNING id INTO mi;
  -- As conversas de antes de ligar: quem veio, quem ela procurou (uma respondeu, a outra não) e quem saiu.
  k := pg_temp.contato('veio', 'site', 'CHAT-325'); PERFORM pg_temp.msg(k, 'entrada', 20); PERFORM pg_temp.msg(k, 'entrada', 20); PERFORM pg_temp.msg(k, 'saida', 19); PERFORM pg_temp.msg(k, 'entrada', 18);
  fria := pg_temp.contato('fria', 'pesquisa', NULL, mi); PERFORM pg_temp.msg(fria, 'saida', 12);
  k2 := pg_temp.contato('fria2', 'pesquisa', NULL, mi); PERFORM pg_temp.msg(k2, 'saida', 12); PERFORM pg_temp.msg(k2, 'entrada', 11);
  PERFORM pg_temp.contato('nunca', 'pesquisa', NULL, mi);
  PERFORM pg_temp.msg(pg_temp.contato('saiu', 'site'), 'entrada', 9); PERFORM ml.registrar_saida(pg_temp.h('saiu'));
  antes := (SELECT count(*) FROM ml.mensagens WHERE estado = 'na_fila');

  -- 1. A simulação só conta, com tudo desligado; a carga não começa sem a chave.
  r := ml.crm_carga_simular();
  ASSERT r->'pessoas'->'veio' = '{"pessoas": 1, "ja_registradas": 0, "fatos": 3, "chave_ligada": false}'::jsonb AND (r->'pessoas'->'procurada'->>'pessoas')::int = 2 AND (r->'pessoas'->'procurada'->>'fatos')::int = 3
     AND r->'fora' = '{"pediu_para_sair": 1}'::jsonb, 'a simulação: ' || r::text;
  ASSERT ml.crm_carga_comecar('veio')->>'motivo' = 'chave_desligada' AND ml.crm_carga_comecar('todos')->>'motivo' = 'quem_invalido', 'começou desligada';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.crm_pessoas) AND NOT EXISTS (SELECT 1 FROM ml.crm_fila) AND ml.crm_perguntas() = '[]'::jsonb, 'a simulação gravou';

  -- 2. O crm.mudou com a chave desligada não grava; sem o código, 400.
  ASSERT pg_temp.evento('crm.mudou', 'LEAD-000325', jsonb_build_object('retrato', pg_temp.retrato('LEAD-000325', 1), 'refs', '["CHAT-325"]'::jsonb)) = 'desligado', 'gravou desligado';
  ASSERT pg_temp.evento('crm.mudou', 'CHAT-325', '{}') ~ '"campo": "ref_externa"', 'aceitou outro código';

  -- 3. Só a primeira chave: a carga de quem veio, com carga e as datas verdadeiras, sem repetir.
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.saida', 'rxsync.crm');
  ASSERT ml.crm_carga_comecar('procurada')->>'motivo' = 'chave_desligada', 'a procurada sem a chave dela';
  ASSERT ml.crm_carga_comecar('veio') = '{"ok": true, "quem": "veio", "pessoas": 1, "fatos": 3}'::jsonb, 'a carga';
  ASSERT (ml.crm_carga_comecar('veio')->>'fatos')::int = 0, 'repetiu os fatos';
  r := ml.crm_a_enviar(20, '55999' || '99990000')->'envios'; c := r->0->'corpo';
  ASSERT (c->'dados'->>'carga')::boolean AND left(c->>'ocorrido_em', 10) = to_char((now() - interval '20 days') AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD'), 'o registro da carga: ' || c::text;
  PERFORM ml.crm_resultado(r->0->>'id', 202, jsonb_build_object('recebido', true, 'lead', 'LEAD-000325', 'novo', true, 'retrato', pg_temp.retrato('LEAD-000325', 1, '{"dono": "jean", "acao_id": 3, "acao": "outra", "acao_em": "2026-12-23"}')));
  ASSERT NOT ml.crm_segura(k), 'a ação que nasceu com a carga segurou a conversa';
  FOR n IN 1..3 LOOP
    r := ml.crm_a_enviar(20, '55999' || '99990000')->'envios'; c := r->0->'corpo';
    ASSERT (c->'dados'->>'carga')::boolean AND c->'dados'->>'o_que' = (ARRAY['respondeu', 'escreveu', 'respondeu'])[n] AND c::text !~ 'segredo', 'o fato ' || n || ': ' || c::text;
    ASSERT (c->'dados' ? 'proxima') = (n = 3), 'a próxima ação só no último';
    PERFORM ml.crm_resultado(r->0->>'id', 202, jsonb_build_object('recebido', true, 'retrato', pg_temp.retrato('LEAD-000325', 1 + n, '{"dono": "jean", "acao_id": 3, "acao": "outra", "acao_em": "2026-12-23"}')));
  END LOOP;
  ASSERT c->'dados'->'proxima'->>'em' >= to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD'), 'a ação nasceu vencida';

  -- 4. As procuradas, com a chave delas: a que não tinha entrado, e a recusada volta.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.crm_procurados';
  ASSERT (ml.crm_carga_comecar('procurada')->>'pessoas')::int = 2, 'a carga das procuradas';
  FOR c IN SELECT e FROM jsonb_array_elements(ml.crm_a_enviar(20, '55999' || '99990000')->'envios') e LOOP PERFORM ml.crm_resultado(c->>'id', 403, '{"erro": "procurados_desligado"}'); END LOOP;
  ASSERT (SELECT count(*) FROM ml.crm_pessoas WHERE estado = 'recusada') = 2, 'a recusada';
  ASSERT (ml.crm_carga_comecar('procurada')->>'fatos')::int = 3, 'os fatos de novo';
  ASSERT (ml.crm_andamento()->'pessoas'->>'procurada a_registrar')::int = 2, 'a recusada não voltou: ' || ml.crm_andamento()::text;
  DELETE FROM ml.crm_pessoas WHERE quem = 'procurada';

  -- 5. O crm.mudou: só a versão maior; e liga o código a quem veio pelo site e ainda não tinha.
  pid := (SELECT id FROM ml.crm_pessoas);
  ASSERT pg_temp.evento('crm.mudou', 'LEAD-000325', jsonb_build_object('retrato', pg_temp.retrato('LEAD-000325', 9, '{"dono": "jean", "acao_id": 5, "acao": "ligar", "acao_em": "2026-12-23"}'), 'refs', '[]'::jsonb)) = 'retrato_guardado', 'o crm.mudou';
  ASSERT ml.crm_segura(k), 'o Jean cuida, e ela seguiria';
  ASSERT pg_temp.evento('crm.mudou', 'LEAD-000325', jsonb_build_object('retrato', pg_temp.retrato('LEAD-000325', 8))) = 'retrato_velho', 'o velho entrou';
  DELETE FROM ml.crm_pessoas;
  ASSERT pg_temp.evento('crm.mudou', 'LEAD-000326', jsonb_build_object('retrato', pg_temp.retrato('LEAD-000326', 1), 'refs', '["CHAT-325"]'::jsonb)) = 'retrato_guardado', 'pelo código do site';
  ASSERT (SELECT contato_id = k AND lead = 'LEAD-000326' FROM ml.crm_pessoas), 'ligou a outro';
  ASSERT pg_temp.evento('crm.mudou', 'LEAD-000999', jsonb_build_object('retrato', pg_temp.retrato('LEAD-000999', 1), 'refs', '[]'::jsonb)) = 'desconhecido', 'quem ela não conhece';
  ASSERT pg_temp.evento('crm.mudou', 'LEAD-000326', '{"retrato": {"lead": "LEAD-000111", "versao": 50}}') = 'retrato_invalido', 'o retrato de outro';

  -- 6. A agenda: guarda o retrato, e vencer não escreve nada.
  r := ml.crm_perguntas();
  ASSERT r->0->'corpo' = jsonb_build_object('tipo', 'agenda', 'ate', to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD')), 'a pergunta: ' || r::text;
  c := pg_temp.retrato('LEAD-000326', 2, '{"acao_id": 90, "acao": "retorno", "acao_em": "2026-12-01"}');
  r := ml.crm_respostas(jsonb_build_array(jsonb_build_object('id', 'agenda', 'codigo', 200, 'corpo', jsonb_build_object('tipo', 'agenda', 'acoes', jsonb_build_array(jsonb_build_object('acao_id', 90, 'lead', 'LEAD-000326', 'retrato', c)), 'mais', false))));
  ASSERT (r->>'bem')::boolean AND (SELECT acao_id = 90 FROM ml.crm_pessoas), 'a agenda: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE estado = 'na_fila') = antes, 'a ação vencida escreveu';
  -- Fora do ar: 6 seguidas viram um aviso; a que dá certo zera.
  FOR n IN 1..6 LOOP r := ml.crm_respostas('[{"id": "agenda", "codigo": 503, "corpo": {"erro": "desligado"}}]'); ASSERT (r->>'alerta' IS NOT NULL) = (n = 6), 'o aviso na ' || n; END LOOP;
  PERFORM ml.crm_respostas(jsonb_build_array(jsonb_build_object('id', 'agenda', 'codigo', 200, 'corpo', '{"tipo": "agenda", "acoes": []}'::jsonb)));
  ASSERT (SELECT leitura_falhas = 0 FROM ml.crm_estado), 'não zerou';

  -- 7. A conferência: a versão diferente pede o registro de novo, que traz o retrato; se continuar, avisa no dia seguinte; o código que sumiu lá
  -- volta a ser registrado, menos o de quem não fala com ela há 5 meses.
  UPDATE ml.crm_estado SET avisado_em = NULL; UPDATE ml.crm_pessoas SET mudou_em = now() - interval '2 days';
  r := ml.crm_respostas('[{"id": "conferir", "codigo": 200, "corpo": {"tipo": "conferir", "leads": [{"lead": "LEAD-000326", "versao": 4}], "total": 1, "mais": false}}]');
  ASSERT r->>'alerta' IS NULL AND (SELECT diferente_desde IS NOT NULL AND estado = 'a_registrar' AND lead = 'LEAD-000326' FROM ml.crm_pessoas) AND (SELECT conferida_em IS NOT NULL FROM ml.crm_estado) AND jsonb_array_length(ml.crm_perguntas()) = 1, 'a diferença: ' || r::text;
  -- O registro repetido traz o retrato de agora, também o "Eu cuido" que se perdeu no caminho.
  r := ml.crm_a_enviar(20, '55999' || '99990000')->'envios';
  ASSERT jsonb_array_length(r) = 1 AND r->0->'corpo'->>'tipo' = 'crm.contato', 'não registrou de novo: ' || r::text;
  PERFORM ml.crm_resultado(r->0->>'id', 202, jsonb_build_object('recebido', true, 'lead', 'LEAD-000326', 'novo', false, 'retrato', pg_temp.retrato('LEAD-000326', 4, '{"dono": "jean", "acao_id": 91, "acao": "outra"}')));
  ASSERT (SELECT estado = 'registrada' AND versao = 4 AND diferente_desde IS NULL AND acao_id = 91 FROM ml.crm_pessoas) AND ml.crm_segura(k), 'o retrato de agora não entrou';
  UPDATE ml.crm_pessoas SET diferente_desde = now() - interval '1 day', mudou_em = now() - interval '2 days';
  ASSERT ml.crm_alerta() ~ 'versão diferente', 'não avisou no dia seguinte';
  PERFORM ml.crm_respostas('[{"id": "conferir", "codigo": 200, "corpo": {"tipo": "conferir", "leads": [{"lead": "LEAD-000326", "versao": 4}], "total": 1, "mais": false}}]');
  ASSERT (SELECT diferente_desde IS NULL AND estado = 'registrada' FROM ml.crm_pessoas), 'a igual continuou marcada';
  -- Uma página de cada vez: o que está depois do último da página espera a próxima.
  PERFORM ml.crm_respostas('[{"id": "conferir", "codigo": 200, "corpo": {"tipo": "conferir", "leads": [{"lead": "LEAD-000001", "versao": 1}], "total": 2, "mais": true}}]');
  ASSERT (SELECT estado = 'registrada' FROM ml.crm_pessoas) AND (SELECT conferir_de = 'LEAD-000001' FROM ml.crm_estado), 'a página';
  PERFORM ml.crm_respostas('[{"id": "conferir", "codigo": 200, "corpo": {"tipo": "conferir", "leads": [], "total": 1, "mais": false}}]');
  ASSERT (SELECT estado = 'a_registrar' AND lead IS NULL FROM ml.crm_pessoas) AND (SELECT conferir_de IS NULL FROM ml.crm_estado), 'o código que sumiu';
  -- Quem não fala com ela há mais de 5 meses, a RXSync apagou no prazo: sai daqui, sem o registro se repetir todo dia. A que está na fila não conta.
  x := pg_temp.contato('antiga', 'site'); PERFORM pg_temp.msg(x, 'entrada', 170);
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (x, pg_temp.h('antiga'), 'saida', 'inventado', 'descartada');
  UPDATE ml.crm_pessoas SET estado = 'registrada', lead = 'LEAD-000326', versao = 4, mudou_em = now() - interval '2 days' WHERE contato_id = k;
  DELETE FROM ml.crm_pessoas WHERE numero_hmac = pg_temp.h('antiga');
  INSERT INTO ml.crm_pessoas (numero_hmac, contato_id, quem, estado, lead, mudou_em) VALUES (pg_temp.h('antiga'), x, 'veio', 'registrada', 'LEAD-000170', now() - interval '2 days');
  PERFORM ml.crm_respostas('[{"id": "conferir", "codigo": 200, "corpo": {"tipo": "conferir", "leads": [{"lead": "LEAD-000326", "versao": 4}], "total": 1, "mais": false}}]');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.crm_pessoas WHERE numero_hmac = pg_temp.h('antiga')) AND EXISTS (SELECT 1 FROM ml.crm_pessoas WHERE contato_id = k), 'a antiga voltaria todo dia';
  DELETE FROM ml.crm_fila; DELETE FROM ml.mensagens WHERE contato_id = x; DELETE FROM ml.contatos WHERE id = x;

  -- O pedido de sair que não diz de quem é vai ao Jean, com o código, e não apaga ninguém: o código de quem já tem outro LEAD-, e o de dois números.
  UPDATE ml.crm_estado SET avisado_em = NULL;
  ASSERT pg_temp.evento('crm.saiu', 'LEAD-000555', '{"motivo": "pare", "refs": ["CHAT-325"]}') = 'esquecer_recusado', 'o LEAD- de outra pessoa apagou esta';
  ASSERT pg_temp.evento('crm.mudou', 'LEAD-000555', jsonb_build_object('retrato', pg_temp.retrato('LEAD-000555', 99), 'refs', '["CHAT-325"]'::jsonb)) = 'desconhecido', 'o retrato de outra pessoa entrou nesta';
  x := pg_temp.contato('dois1', 'site', 'CLI-325'); y := pg_temp.contato('dois2', 'site', 'CLI-325');
  ASSERT pg_temp.evento('crm.saiu', 'LEAD-000556', '{"motivo": "pare", "refs": ["CLI-325"]}') = 'esquecer_recusado', 'dois números com o código, e ela disse que não conhece';
  ASSERT (SELECT count(*) FROM ml.contatos WHERE id IN (k, x, y)) = 3 AND NOT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac IN (pg_temp.h('veio'), pg_temp.h('dois1'), pg_temp.h('dois2'))), 'apagou quem não pediu';
  v := ml.crm_alerta();
  ASSERT v ~ '"não chamar" da Central não foi aplicado aqui \(LEAD-000555, LEAD-000556\)' AND ml.crm_alerta() IS NULL, 'o Jean não soube: ' || COALESCE(v, 'nada');
  UPDATE ml.crm_estado SET avisado_em = now() + interval '1 second' WHERE id;
  DELETE FROM ml.contatos WHERE id IN (x, y);

  -- 8. O crm.saiu: com a chave desligada e o "parar tudo", bloqueia, apaga a conversa e o CRM, e não volta à RXSync.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.crm'; UPDATE ml.estado_geral SET parado = true;
  DELETE FROM ml.saidas_negocio;
  ASSERT pg_temp.evento('crm.saiu', 'LEAD-000326', '{"motivo": "pare", "refs": ["CHAT-325"]}') = 'saiu_na_rxsync', 'o crm.saiu';
  ASSERT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = pg_temp.h('veio')), 'não bloqueou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE id = k) AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE numero_hmac = pg_temp.h('veio')) AND NOT EXISTS (SELECT 1 FROM ml.crm_pessoas), 'não apagou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.saidas_negocio WHERE estado = 'pendente'), 'voltou à RXSync o que ela mesma pediu';
  -- O "esquecer" apaga e não bloqueia; quem ela não conhece não para a fila.
  UPDATE ml.contatos SET ref_externa = 'CHAT-777' WHERE id = k2;
  ASSERT pg_temp.evento('crm.saiu', 'LEAD-000777', '{"motivo": "esquecer", "refs": ["CHAT-777"]}') = 'saiu_na_rxsync', 'o esquecer';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE id = k2) AND NOT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = pg_temp.h('fria2')), 'o esquecer bloqueou';
  ASSERT pg_temp.evento('crm.saiu', 'LEAD-000888', '{"motivo": "pare", "refs": []}') = 'desconhecido', 'o desconhecido';
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE estado = 'na_fila') = antes, 'alguma mensagem entrou na fila';
END
$t$;
ROLLBACK;
