-- Teste: a Maria conta à Central da RXSync cada pessoa com quem fala (sql/324, DEC-580, trava 171). Dados inventados. As duas chaves nascem
-- desligadas e, desligadas, nada muda; quem ela procurou só entra com a segunda; a AVX, a secretária, o teste nosso, a lista do não, quem saiu e o
-- grupo nunca entram; o nome e o telefone só no registro; a ordem e o mesmo corpo no reenvio; cada resposta do contrato; o "pare" e o "esquecer"
-- apagam dos dois lados; o Jean de dono segura a iniciativa; a data dele muda o retorno; e nenhuma mensagem nasce daqui.
BEGIN;
-- Aqui só o que é contado ao vivo: a carga que ligar a chave pede (sql/337) tem o teste dela, o 337.
ALTER TABLE ml.touch_points DISABLE TRIGGER crm_pela_chave;
CREATE FUNCTION pg_temp.h(p text) RETURNS text LANGUAGE sql AS $$ SELECT encode(sha256(('crm324' || p)::bytea), 'hex') $$;
CREATE FUNCTION pg_temp.contato(p text, p_origem text, p_ref text DEFAULT NULL, p_missao bigint DEFAULT NULL) RETURNS bigint LANGUAGE sql AS $$
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa)
  VALUES (COALESCE(p_missao, ml.missao_permanente('rxsync')), 'pessoa', 'Pessoa ' || p, '5500900' || lpad((abs(hashtext(p)) % 1000000)::text, 6, '0'), pg_temp.h(p), p_origem, 'inventado', 'base (teste)', 'contatado', true, p_ref) RETURNING id $$;
CREATE FUNCTION pg_temp.ela(k bigint, t text, p_antes interval DEFAULT '0') RETURNS bigint LANGUAGE sql AS $$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em, enviada_em) SELECT id, numero_hmac, 'saida', t, 'enviada', now() - p_antes, now() - p_antes FROM ml.contatos WHERE id = k RETURNING id $$;
CREATE FUNCTION pg_temp.pessoa(k bigint, t text) RETURNS bigint LANGUAGE sql AS $$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) SELECT id, numero_hmac, 'entrada', t, 'recebida' FROM ml.contatos WHERE id = k RETURNING id $$;
CREATE FUNCTION pg_temp.retrato(p_lead text, p_versao integer, p_mais jsonb DEFAULT '{}') RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('lead', p_lead, 'versao', p_versao, 'relacao', 'lead', 'etapa_codigo', 'conversa', 'motivo_codigo', NULL, 'temperatura', 'morno', 'dono', 'maria', 'acao_id', NULL,
    'acao', NULL, 'acao_em', NULL, 'teste_fim', NULL, 'preco_combinado', NULL, 'cliente_id', NULL) || p_mais $$;
CREATE FUNCTION pg_temp.agora() RETURNS void LANGUAGE sql AS $$ UPDATE ml.crm_fila SET proxima_em = now(); UPDATE ml.crm_pessoas SET proxima_em = now(); $$;
-- Uma rodada em que a RXSync aceita tudo: o código sai do número da linha, e a versão sobe.
CREATE FUNCTION pg_temp.rodada() RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb; x jsonb; v_lead text;
BEGIN
  PERFORM pg_temp.agora();
  v := ml.crm_a_enviar(50, '55999' || '99990000')->'envios';
  FOR x IN SELECT e FROM jsonb_array_elements(v) e LOOP
    v_lead := COALESCE(x->'corpo'->>'lead', 'LEAD-' || lpad(substr(x->>'id', 2), 6, '0'));
    PERFORM ml.crm_resultado(x->>'id', 202, jsonb_build_object('recebido', true, 'lead', v_lead, 'retrato', pg_temp.retrato(v_lead,
      COALESCE((SELECT versao FROM ml.crm_pessoas WHERE lead = v_lead), 0)::integer + 1)));
  END LOOP;
  RETURN v;
END $$;
DO $t$
DECLARE
  k bigint; k2 bigint; fria bigint; x bigint; m bigint; mi bigint; mavx bigint; sec bigint; r jsonb; c jsonb; e uuid; v text; n integer; fotos bigint; rel bigint; pid bigint; amanha date := (now() AT TIME ZONE 'America/Sao_Paulo')::date + 1;
BEGIN
  UPDATE ml.estado_geral SET parado = false, numero_no_ar = true, retornos_pausados = false;
  ASSERT (SELECT count(*) FROM ml.touch_points WHERE nome IN ('rxsync.crm', 'rxsync.crm_procurados') AND construido AND NOT ligado) = 2, 'as duas não nasceram desligadas';
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.saida', 'rxsync.lead');
  INSERT INTO ml.missoes (papel, negocio, marca, estado, objetivo, publico, em_nome_de, aprovar_antes) VALUES ('prospeccao', 'rxsync', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', true) RETURNING id INTO mi;

  -- 1. Desligadas: nada entra, e a iniciativa não é segurada.
  k := pg_temp.contato('site', 'site', 'CHAT-324'); fria := pg_temp.contato('fria', 'pesquisa', NULL, mi);
  PERFORM pg_temp.ela(k, 'Oi!'); PERFORM pg_temp.pessoa(k, 'oi, quero saber do teste'); PERFORM pg_temp.ela(fria, 'Oi, tudo bem?');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.crm_pessoas) AND NOT EXISTS (SELECT 1 FROM ml.crm_fila), 'desligado, entrou';
  ASSERT ml.crm_a_enviar(20, '55999' || '99990000') = '{"envios": [], "alerta": null}'::jsonb AND NOT ml.crm_segura(k), 'desligado, agiu';
  -- A segunda sozinha não liga nada; sem o rxsync.saida, a primeira também não: o "pare" não chegaria lá.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.crm_procurados';
  ASSERT NOT ml.crm_ligado('procurada') AND NOT ml.crm_ligado('veio'), 'a segunda ligou sozinha';
  UPDATE ml.touch_points SET ligado = (nome = 'rxsync.crm') WHERE nome IN ('rxsync.crm', 'rxsync.crm_procurados', 'rxsync.saida');
  ASSERT NOT ml.crm_ligado('veio'), 'ligou sem a saída';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.saida';

  -- 2. Quem veio entra; quem ela procurou, não, sem a segunda chave. O lead.atualizado para.
  DELETE FROM ml.leads_negocio;
  PERFORM pg_temp.pessoa(k, 'e o preço?'); PERFORM pg_temp.pessoa(k, 'tem plano anual?');
  PERFORM pg_temp.ela(fria, 'Oi de novo');
  ASSERT (SELECT count(*) FROM ml.crm_pessoas) = 1 AND (SELECT quem FROM ml.crm_pessoas) = 'veio', 'quem veio';
  ASSERT (SELECT count(*) = 1 AND min(proxima_em) = now() + interval '5 minutes' FROM ml.crm_fila), 'as mensagens seguidas são um fato só, que espera o 21 ver se era robô';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.leads_negocio), 'o lead.atualizado continuou';

  -- 3. Quem fica de fora, sempre.
  sec := (SELECT id FROM ml.missoes WHERE papel = 'secretaria' LIMIT 1);
  IF sec IS NULL THEN INSERT INTO ml.missoes (papel, marca, papel_negocio, estado, objetivo, publico, em_nome_de, aprovar_antes) VALUES ('secretaria', 'jean', 1, 'em_andamento', 'teste', 'teste', 'o Jean', false) RETURNING id INTO sec; END IF;
  mavx := ml.missao_permanente('avx');
  FOREACH v IN ARRAY ARRAY['avx', 'secretaria', 'teste', 'lista', 'assistente'] LOOP
    x := pg_temp.contato('fora' || v, 'site', NULL, CASE v WHEN 'avx' THEN mavx WHEN 'secretaria' THEN sec END);
    IF v = 'teste' THEN UPDATE ml.contatos SET nao_conta_em = now() WHERE id = x; END IF;
    IF v = 'assistente' THEN UPDATE ml.contatos SET numero_da_assistente_em = now() WHERE id = x; END IF;
    IF v = 'lista' THEN INSERT INTO ml.nao_responder (numero_hmac, final_numero) SELECT numero_hmac, '0001' FROM ml.contatos WHERE id = x; END IF;
    PERFORM pg_temp.pessoa(x, 'oi'); PERFORM pg_temp.ela(x, 'oi');
    ASSERT ml.crm_quem(x) IS NULL AND NOT EXISTS (SELECT 1 FROM ml.crm_pessoas WHERE numero_hmac = pg_temp.h('fora' || v)), 'entrou: ' || v;
  END LOOP;

  -- 4. O registro: só ele leva o nome e o telefone; o reenvio leva o mesmo id e o mesmo corpo.
  r := ml.crm_a_enviar(20, '55999' || '99990000');
  ASSERT jsonb_array_length(r->'envios') = 1, 'só o registro: ' || r::text;
  c := r->'envios'->0->'corpo'; v := r->'envios'->0->>'id'; e := (c->>'evento_id')::uuid;
  ASSERT (SELECT array_agg(q ORDER BY q) FROM jsonb_object_keys(c) q) = ARRAY['dados', 'evento_id', 'ocorrido_em', 'pessoa', 'tipo', 'versao'], 'os campos: ' || c::text;
  ASSERT (SELECT array_agg(q ORDER BY q) FROM jsonb_object_keys(c->'pessoa') q) = ARRAY['clinica', 'nome', 'telefone'], 'pessoa';
  ASSERT (SELECT array_agg(q ORDER BY q) FROM jsonb_object_keys(c->'dados') q) = ARRAY['base_legal', 'carga', 'junto_de', 'origem', 'origem_detalhe', 'ref_externa'], 'dados';
  ASSERT c->'dados'->>'origem' = 'site' AND c->'dados'->>'base_legal' = 'pedido_do_titular' AND c->'dados'->>'ref_externa' = 'CHAT-324' AND c->'pessoa'->>'nome' = 'Pessoa site', 'o registro: ' || c::text;
  ASSERT jsonb_array_length(ml.crm_a_enviar(20, '55999' || '99990000')->'envios') = 0, 'não esperou a vez';
  ASSERT ml.crm_resultado(v, 503, '{"erro": "desligado"}') = 'reenvia' AND ml.crm_resultado(v, 401, '{"erro": "chave"}') = 'reenvia' AND ml.crm_resultado(v, 0, NULL) = 'reenvia', 'a espera';
  UPDATE ml.contatos SET nome = 'Outro Nome' WHERE id = k;
  PERFORM pg_temp.agora();
  ASSERT ml.crm_a_enviar(20, '55999' || '99990000')->'envios'->0->'corpo' = c, 'o reenvio mudou o corpo';
  ASSERT ml.crm_resultado(v, 202, jsonb_build_object('recebido', true, 'lead', 'LEAD-000123', 'retrato', pg_temp.retrato('LEAD-000123', 1))) = 'entregue', 'o 202';
  ASSERT (SELECT estado = 'registrada' AND lead = 'LEAD-000123' AND versao = 1 AND corpo IS NULL FROM ml.crm_pessoas), 'o nome e o telefone ficaram';

  -- 5. O fato: espera os 5 minutos do robô, vai em ordem, só com códigos.
  PERFORM pg_temp.ela(k, 'O link é https://rxsync.com.br/contratar.html');
  PERFORM pg_temp.agora();
  r := ml.crm_a_enviar(20, '55999' || '99990000')->'envios';
  ASSERT jsonb_array_length(r) = 1 AND r->0->'corpo'->'dados'->>'o_que' = 'respondeu' AND r->0->'corpo'->'dados'->>'quem' = 'pessoa' AND r->0->'corpo'->>'lead' = 'LEAD-000123', 'a ordem: ' || r::text;
  ASSERT NOT r->0->'corpo'->'dados' ? 'proxima', 'a próxima ação foi num fato que não é o último';
  ASSERT ml.crm_resultado(r->0->>'id', 200, jsonb_build_object('recebido', true, 'duplicado', true, 'retrato', pg_temp.retrato('LEAD-000123', 2))) = 'entregue', 'o 200 do repetido';
  PERFORM pg_temp.agora();
  r := ml.crm_a_enviar(20, '55999' || '99990000')->'envios'; c := r->0->'corpo';
  ASSERT c->'dados'->>'o_que' = 'escreveu' AND c->'dados'->>'assunto' = 'link' AND (c->'dados'->>'versao_lida')::int = 2, 'o link: ' || c::text;
  ASSERT r::text !~ 'contratar|Pessoa|Outro|55009|preço', 'o texto, o nome ou o telefone foi no fato';
  ASSERT (SELECT bool_and(q IN ('quem', 'o_que', 'assunto', 'tentativa', 'tentativas_max', 'acao_feita', 'proxima', 'motivo', 'versao_lida', 'carga')) FROM jsonb_object_keys(c->'dados') q), 'campo fora do contrato';
  -- O 409 versao_velha: o fato ficou gravado, não repete, e vale o retrato que veio.
  ASSERT ml.crm_resultado(r->0->>'id', 409, jsonb_build_object('erro', 'versao_velha', 'retrato', pg_temp.retrato('LEAD-000123', 9, '{"dono": "jean", "acao_id": 41, "acao": "ligar"}'))) = 'entregue', 'o 409';
  ASSERT (SELECT versao = 9 AND dono = 'jean' FROM ml.crm_pessoas) AND ml.crm_segura(k) AND NOT ml.situacao_pronta(k), 'o Jean cuida, e a iniciativa seguiu';
  -- O texto aprovado, que entra na fila por outro caminho, também não vai; a resposta a quem escreveu vai.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, pg_temp.h('site'), 'saida', 'Oi! (inventado)', 'na_fila') RETURNING id INTO m;
  ASSERT (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = m), 'segurou a resposta';
  UPDATE ml.mensagens SET iniciativa = 'retomada' WHERE id = m;
  ASSERT (SELECT estado = 'descartada' AND motivo = 'crm_segura' FROM ml.mensagens WHERE id = m), 'o texto aprovado passou';
  DELETE FROM ml.mensagens WHERE id = m;
  -- Só uma versão maior entra.
  pid := (SELECT id FROM ml.crm_pessoas);
  ASSERT ml.crm_guardar_retrato(pid, pg_temp.retrato('LEAD-000123', 9)) = 'velho' AND ml.crm_guardar_retrato(pid, pg_temp.retrato('LEAD-000999', 99)) = 'invalido', 'aceitou o velho';
  -- Com o Jean de dono, ela conta o que aconteceu e não toma a ação dele.
  PERFORM pg_temp.pessoa(k, 'obrigada'); PERFORM pg_temp.agora();
  r := ml.crm_a_enviar(20, '55999' || '99990000')->'envios';
  ASSERT NOT r->0->'corpo'->'dados' ? 'proxima', 'tomou a ação do Jean';
  -- O 400 é erro, não repete, e a fila anda; a falha vira um aviso só.
  ASSERT ml.crm_resultado(r->0->>'id', 400, '{"erro": "campo"}') = 'erro' AND (ml.crm_resultados('[]')->>'alerta') ~ '^O CRM da RXSync não está em dia: 1 recusado' AND ml.crm_alerta() IS NULL, 'o aviso';
  UPDATE ml.crm_estado SET avisado_em = NULL; DELETE FROM ml.crm_fila WHERE estado = 'erro';
  -- O código que ela não conhece segura a iniciativa, e avisa.
  PERFORM ml.crm_guardar_retrato(pid, pg_temp.retrato('LEAD-000123', 10, '{"etapa_codigo": "novidade"}'));
  ASSERT ml.crm_segura(k) AND ml.crm_alerta() ~ 'não conhece', 'o código desconhecido';
  UPDATE ml.crm_estado SET avisado_em = NULL;
  PERFORM ml.crm_guardar_retrato(pid, pg_temp.retrato('LEAD-000123', 11));
  ASSERT NOT ml.crm_segura(k), 'continuou segurando';

  -- 6. O 404: registra de novo e repete uma vez; na segunda, erro.
  PERFORM pg_temp.ela(k, 'Posso ajudar?'); PERFORM pg_temp.agora();
  r := ml.crm_a_enviar(20, '55999' || '99990000')->'envios'; v := r->0->>'id';
  ASSERT ml.crm_resultado(v, 404, '{"erro": "lead_desconhecido"}') = 'registrar', 'o 404';
  ASSERT (SELECT estado = 'a_registrar' AND lead IS NULL FROM ml.crm_pessoas WHERE id = pid), 'o 404';
  PERFORM pg_temp.rodada(); PERFORM pg_temp.agora();
  c := ml.crm_a_enviar(20, '55999' || '99990000')->'envios'->0;
  ASSERT c->>'id' = v AND c->'corpo'->>'evento_id' <> r->0->'corpo'->>'evento_id', 'não repetiu com outro id';
  ASSERT ml.crm_resultado(v, 404, '{"erro": "lead_desconhecido"}') = 'erro', 'repetiu sem fim';
  DELETE FROM ml.crm_fila; UPDATE ml.crm_estado SET avisado_em = NULL;

  -- 7. Só um robô respondeu: o fato é outro.
  x := pg_temp.pessoa(k, 'No momento não podemos atender'); UPDATE ml.mensagens SET automatica = 'ausencia' WHERE id = x;
  PERFORM pg_temp.agora();
  ASSERT (ml.crm_a_enviar(20, '55999' || '99990000')->'envios'->0->'corpo'->'dados'->>'o_que') = 'so_robo', 'o robô contou como resposta';
  UPDATE ml.crm_fila SET corpo = NULL; PERFORM pg_temp.pessoa(k, 'oi, sou a dona');
  ASSERT NOT ml.crm_so_robo(x), 'a pessoa depois do robô';
  DELETE FROM ml.crm_fila;

  -- 8. O preço que o Jean combinou: ela é a fonte; retirado, vai o nulo.
  INSERT INTO ml.precos_aprovados (contato_id, valores, combinado, plano) VALUES (k, ARRAY[249.00], 'R$ 249 por mês, combinado pelo Jean (inventado)', 'essencial') RETURNING id INTO x;
  PERFORM pg_temp.agora(); c := ml.crm_a_enviar(20, '55999' || '99990000')->'envios'->0;
  ASSERT c->'corpo'->>'tipo' = 'crm.preco' AND (c->'corpo'->'dados'->>'valor')::numeric = 249 AND c->'corpo'->'dados'->>'plano' = 'essencial', 'o preço: ' || c::text;
  PERFORM ml.crm_resultado(c->>'id', 202, '{"recebido": true}');
  UPDATE ml.precos_aprovados SET retirado_em = now() WHERE id = x; PERFORM pg_temp.agora();
  ASSERT ml.crm_a_enviar(20, '55999' || '99990000')->'envios'->0->'corpo'->'dados' = '{"valor": null}'::jsonb, 'o preço retirado';
  DELETE FROM ml.crm_fila;

  -- 9. A segunda chave: quem ela procurou, com a base legal certa; desligada do lado de lá, espera a carga sem bater na porta.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.crm_procurados';
  PERFORM pg_temp.ela(fria, 'Mais uma'); PERFORM pg_temp.agora();
  r := ml.crm_a_enviar(20, '55999' || '99990000')->'envios'; c := r->0->'corpo';
  ASSERT c->'dados'->>'origem' = 'procurada' AND c->'dados'->>'base_legal' = 'legitimo_interesse' AND c->'dados'->>'origem_detalhe' = 'google', 'a procurada: ' || c::text;
  ASSERT ml.crm_resultado(r->0->>'id', 403, '{"erro": "procurados_desligado"}') = 'recusada', 'o 403';
  PERFORM pg_temp.ela(fria, 'E mais outra');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.crm_fila) AND (SELECT corpo IS NULL FROM ml.crm_pessoas WHERE numero_hmac = pg_temp.h('fria')), 'a recusada continuou';
  -- Desligada a segunda, a primeira segue; a procurada que chega sozinha passa a ser quem veio.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.crm_procurados'; DELETE FROM ml.crm_pessoas WHERE numero_hmac = pg_temp.h('fria');
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, consentimento, base_legal) VALUES (fria, 'rxsync', 'formulario.enviado', true, 'consentimento (teste)');
  PERFORM pg_temp.pessoa(fria, 'vi o site');
  c := ml.crm_a_enviar(20, '55999' || '99990000')->'envios'->0->'corpo';
  ASSERT c->'dados'->>'origem' = 'demonstracao' AND c->'dados'->>'base_legal' = 'consentimento', 'quem veio depois: ' || c::text;

  -- 10. A mesma clínica (DEC-570): a segunda pessoa vai junto da primeira, e o código da clínica não une as duas.
  DELETE FROM ml.crm_pessoas;
  x := pg_temp.contato('cli1', 'site', 'CLI-324'); k2 := pg_temp.contato('cli2', 'site', 'CLI-324');
  PERFORM pg_temp.pessoa(x, 'oi'); PERFORM pg_temp.pessoa(k2, 'oi'); 
  r := pg_temp.rodada();
  ASSERT jsonb_array_length(r) = 1, 'a segunda não esperou a primeira';
  r := (SELECT jsonb_agg(q) FROM jsonb_array_elements(pg_temp.rodada()) q WHERE q->>'id' LIKE 'p%');
  ASSERT r->0->'corpo'->'dados'->>'junto_de' = (SELECT lead FROM ml.crm_pessoas WHERE contato_id = x) AND r->0->'corpo'->'dados'->'ref_externa' = 'null'::jsonb, 'a mesma clínica: ' || r::text;

  -- 11. A próxima ação é a que ela já tem marcada; a data do Jean muda o retorno; vencer não escreve nada.
  DELETE FROM ml.crm_pessoas;
  PERFORM pg_temp.pessoa(k, 'me chama depois');
  SELECT id INTO rel FROM ml.relacoes WHERE contato_id = k AND tipo = 'venda_rxsync';
  IF rel IS NULL THEN
    INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id) SELECT pessoa_id, 'venda_rxsync', 'conversando', id FROM ml.contatos WHERE id = k RETURNING id INTO rel;
  END IF;
  UPDATE ml.relacoes SET etapa = 'conversando', aberta = true, retornos_parados = false, retornos_feitos = 0, retorno_base_em = now(), fim = NULL WHERE id = rel;
  PERFORM ml.agendar_retorno(rel);
  fotos := (SELECT count(*) FROM ml.mensagens);
  PERFORM pg_temp.rodada(); PERFORM pg_temp.agora(); r := ml.crm_a_enviar(20, '55999' || '99990000')->'envios'; c := r->0->'corpo'->'dados'->'proxima';
  ASSERT c->>'dono' = 'maria' AND c->>'acao' IN ('retorno', 'voltar_a_falar') AND c->>'em' = to_char((SELECT retorno_em FROM ml.relacoes WHERE id = rel) AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD'), 'a próxima: ' || r::text;
  PERFORM ml.crm_resultado(r->0->>'id', 202, jsonb_build_object('recebido', true, 'retrato', pg_temp.retrato(r->0->'corpo'->>'lead', 5, c - 'em' || jsonb_build_object('acao_id', 70, 'acao_em', c->>'em'))));
  pid := (SELECT id FROM ml.crm_pessoas); v := (SELECT lead FROM ml.crm_pessoas);
  PERFORM ml.crm_guardar_retrato(pid, pg_temp.retrato(v, 6, jsonb_build_object('acao_id', 71, 'acao', 'retorno', 'acao_em', amanha + 30)));
  ASSERT (SELECT (retorno_em AT TIME ZONE 'America/Sao_Paulo')::date BETWEEN amanha + 30 AND amanha + 40 FROM ml.relacoes WHERE id = rel), 'a data do Jean não valeu';
  -- Vencida com a missão pausada: conta o motivo, uma vez, e nada é escrito.
  PERFORM ml.crm_guardar_retrato(pid, pg_temp.retrato(v, 7, jsonb_build_object('acao_id', 72, 'acao', 'ligar', 'acao_em', amanha - 1)));
  UPDATE ml.missoes SET estado = 'pausada' WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k);
  r := ml.crm_a_enviar(20, '55999' || '99990000')->'envios';
  ASSERT r->0->'corpo'->>'tipo' = 'crm.adiada' AND r->0->'corpo'->'dados' = '{"acao_id": 72, "motivo": "prospeccao_pausada"}'::jsonb, 'a adiada: ' || r::text;
  PERFORM ml.crm_resultado(r->0->>'id', 202, '{"recebido": true}'); PERFORM pg_temp.agora();
  ASSERT jsonb_array_length(ml.crm_a_enviar(20, '55999' || '99990000')->'envios') = 0, 'adiou duas vezes';
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k);
  ASSERT (SELECT count(*) FROM ml.mensagens) = fotos, 'nasceu mensagem';
  -- A mensagem que fez a ação leva o número dela, uma vez só.
  PERFORM pg_temp.ela(k, 'Voltei!'); PERFORM pg_temp.agora(); r := ml.crm_a_enviar(20, '55999' || '99990000')->'envios';
  ASSERT (r->0->'corpo'->'dados'->>'acao_feita')::int = 72, 'a ação feita: ' || r::text;
  PERFORM ml.crm_resultado(r->0->>'id', 202, '{"recebido": true}'); PERFORM pg_temp.ela(k, 'E mais isto'); PERFORM pg_temp.agora();
  ASSERT NOT ml.crm_a_enviar(20, '55999' || '99990000')->'envios'->0->'corpo'->'dados' ? 'acao_feita', 'a mesma ação duas vezes';

  -- 12. O que ela passa ao Jean volta a ser dela quando a conversa anda; o que ele pega, não.
  DELETE FROM ml.crm_fila; INSERT INTO ml.escaladas (contato_id, saida, tipo) VALUES (k, 'escalar', 'preco');
  PERFORM pg_temp.agora(); r := ml.crm_a_enviar(20, '55999' || '99990000')->'envios';
  ASSERT r->0->'corpo'->'dados'->>'o_que' = 'passou_ao_jean' AND r->0->'corpo'->'dados'->'proxima'->>'dono' = 'jean' AND NOT r->0->'corpo'->'dados' ? 'tentativa', 'passou ao Jean: ' || r::text;
  PERFORM ml.crm_resultado(r->0->>'id', 202, jsonb_build_object('recebido', true, 'retrato', pg_temp.retrato(v, 20, '{"dono": "jean", "acao_id": 80, "acao": "responder"}')));
  ASSERT NOT ml.crm_segura(k), 'o que ela passou segurou a conversa';
  PERFORM ml.crm_guardar_retrato(pid, pg_temp.retrato(v, 21, '{"dono": "jean", "acao_id": 80, "acao": "responder", "etapa_codigo": "teste"}'));
  ASSERT NOT ml.crm_segura(k), 'o que mudou por fora sem ele mexer na ação segurou';
  PERFORM ml.crm_guardar_retrato(pid, pg_temp.retrato(v, 22, '{"dono": "jean", "acao_id": 81, "acao": "responder"}'));
  ASSERT ml.crm_segura(k), 'o Jean pegou, e ela seguiu';
  -- O que ela passa num fato que não é o último vai sem a próxima ação, e é a RXSync que cria a "responder": continua sendo o que ela passou.
  PERFORM ml.crm_guardar_retrato(pid, pg_temp.retrato(v, 23)); DELETE FROM ml.crm_fila;
  INSERT INTO ml.escaladas (contato_id, saida, tipo) VALUES (k, 'escalar', 'preco'); PERFORM pg_temp.pessoa(k, 'e aí?'); PERFORM pg_temp.agora();
  r := ml.crm_a_enviar(20, '55999' || '99990000')->'envios';
  ASSERT r->0->'corpo'->'dados'->>'o_que' = 'passou_ao_jean' AND NOT r->0->'corpo'->'dados' ? 'proxima', 'foi com a próxima ação: ' || r::text;
  PERFORM ml.crm_resultado(r->0->>'id', 202, jsonb_build_object('recebido', true, 'retrato', pg_temp.retrato(v, 24, '{"dono": "jean", "acao_id": 82, "acao": "responder"}')));
  ASSERT (SELECT dono = 'jean' AND passada_acao_id = 82 FROM ml.crm_pessoas WHERE id = pid) AND NOT ml.crm_segura(k), 'o que ela passou sem a próxima ação virou "Eu cuido"';
  -- Quando a ação já era do Jean, passar de novo não a toma dele, nem com o fato que ficou gravado (409).
  FOREACH n IN ARRAY ARRAY[202, 409] LOOP
    PERFORM ml.crm_guardar_retrato(pid, pg_temp.retrato(v, n, '{"dono": "jean", "acao_id": 83, "acao": "ligar"}')); DELETE FROM ml.crm_fila;
    INSERT INTO ml.escaladas (contato_id, saida, tipo) VALUES (k, 'escalar', 'preco'); PERFORM pg_temp.pessoa(k, 'oi?'); PERFORM pg_temp.agora();
    r := ml.crm_a_enviar(20, '55999' || '99990000')->'envios';
    PERFORM ml.crm_resultado(r->0->>'id', n, jsonb_build_object('recebido', n = 202, 'erro', 'versao_velha', 'retrato', pg_temp.retrato(v, n + 1, '{"dono": "jean", "acao_id": 84, "acao": "responder"}')));
    ASSERT (SELECT acao_id = 84 FROM ml.crm_pessoas WHERE id = pid) AND ml.crm_segura(k), 'tomou do Jean o que era dele, no ' || n;
  END LOOP;
  -- E o "Eu cuido" que ela ainda não tinha lido (a ação não é a "responder" que a RXSync cria) continua dele.
  PERFORM ml.crm_guardar_retrato(pid, pg_temp.retrato(v, 500)); DELETE FROM ml.crm_fila;
  INSERT INTO ml.escaladas (contato_id, saida, tipo) VALUES (k, 'escalar', 'preco'); PERFORM pg_temp.pessoa(k, 'oi!'); PERFORM pg_temp.agora();
  r := ml.crm_a_enviar(20, '55999' || '99990000')->'envios';
  PERFORM ml.crm_resultado(r->0->>'id', 202, jsonb_build_object('recebido', true, 'retrato', pg_temp.retrato(v, 501, '{"dono": "jean", "acao_id": 85, "acao": "ligar"}')));
  ASSERT ml.crm_segura(k), 'tomou do Jean o que ele tinha acabado de pegar';
  DELETE FROM ml.crm_fila;
  PERFORM ml.crm_guardar_retrato(pid, pg_temp.retrato(v, 502)); PERFORM ml.crm_guardar_retrato(pid, pg_temp.retrato(v, 503, '{"dono": "jean"}'));
  ASSERT ml.crm_segura(k), 'o "Eu cuido" sem ação não segurou';
  PERFORM ml.crm_guardar_retrato(pid, pg_temp.retrato(v, 504, '{"etapa_codigo": "perdido", "motivo_codigo": "nao_quis"}'));
  ASSERT ml.crm_segura(k), 'escreveria a quem o Jean deu por perdido';

  -- 13. O "pare": o LEAD- vai à saída, e o retrato e a fila saem daqui.
  DELETE FROM ml.saidas_negocio; UPDATE ml.contatos SET ref_externa = NULL WHERE id = k;
  PERFORM ml.registrar_saida(pg_temp.h('site'));
  ASSERT EXISTS (SELECT 1 FROM ml.saidas_negocio WHERE ref_externa = v AND motivo = 'pare') AND NOT EXISTS (SELECT 1 FROM ml.crm_pessoas WHERE id = pid) AND NOT EXISTS (SELECT 1 FROM ml.crm_fila), 'o pare';
  PERFORM pg_temp.pessoa(k, 'oi');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.crm_pessoas WHERE numero_hmac = pg_temp.h('site')), 'quem saiu voltou';

  -- 14. O registro sem resposta e o "esquecer": espera o código, com a chave desligada também, só para apagar lá.
  x := pg_temp.contato('voa', 'site'); PERFORM pg_temp.pessoa(x, 'oi');
  r := (SELECT jsonb_agg(q) FROM jsonb_array_elements(ml.crm_a_enviar(50, '55999' || '99990000')->'envios') q WHERE q->'corpo'->'pessoa'->>'nome' = 'Pessoa voa'); PERFORM ml.crm_resultado(r->0->>'id', 0, NULL);
  ASSERT (ml.esquecer_contato(x, false, false, NULL)->>'ok')::boolean, 'o esquecer';
  ASSERT (SELECT estado = 'a_sair' AND motivo_saida = 'esquecer' FROM ml.crm_pessoas WHERE numero_hmac = pg_temp.h('voa')), 'perdeu quem podia ter chegado lá';
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.crm'; PERFORM pg_temp.agora();
  c := ml.crm_a_enviar(50, '55999' || '99990000')->'envios';
  ASSERT jsonb_array_length(c) = 1 AND c->0->'corpo' = r->0->'corpo', 'não foi buscar o código: ' || c::text;
  ASSERT ml.crm_resultado(c->0->>'id', 200, '{"recebido": true, "lead": "LEAD-000777", "duplicado": true}') = 'saiu', 'o código que chegou';
  ASSERT EXISTS (SELECT 1 FROM ml.saidas_negocio WHERE ref_externa = 'LEAD-000777' AND motivo = 'esquecer')
     AND NOT EXISTS (SELECT 1 FROM ml.crm_pessoas WHERE numero_hmac = pg_temp.h('voa')), 'não apagou lá';
  -- O que a RXSync disse que não gravou (503) sai na hora.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.crm';
  x := pg_temp.contato('naofoi', 'site'); PERFORM pg_temp.pessoa(x, 'oi');
  PERFORM ml.crm_a_enviar(50, '55999' || '99990000'); UPDATE ml.crm_pessoas SET ultimo_codigo = 503 WHERE contato_id = x; PERFORM ml.registrar_saida(pg_temp.h('naofoi'));
  ASSERT NOT EXISTS (SELECT 1 FROM ml.crm_pessoas WHERE numero_hmac = pg_temp.h('naofoi')), 'guardou o telefone sem precisar';

  -- A tentativa que pode ter chegado não some com a resposta seguinte: sem resposta, com um 504 ou com a rodada que caiu no meio, e depois 503.
  FOREACH n IN ARRAY ARRAY[0, 504, NULL] LOOP
    v := COALESCE(n::text, 'caiu'); x := pg_temp.contato('talvez' || v, 'site'); PERFORM pg_temp.pessoa(x, 'oi');
    FOR i IN 1..3 LOOP
      PERFORM pg_temp.agora();
      r := (SELECT jsonb_agg(q) FROM jsonb_array_elements(ml.crm_a_enviar(50, '55999' || '99990000')->'envios') q WHERE q->'corpo'->'pessoa'->>'nome' = 'Pessoa talvez' || v);
      IF i > 1 OR n IS NOT NULL THEN PERFORM ml.crm_resultado(r->0->>'id', CASE i WHEN 1 THEN n ELSE 503 END, NULL); END IF;
    END LOOP;
    PERFORM ml.registrar_saida(pg_temp.h('talvez' || v));
    ASSERT (SELECT estado = 'a_sair' FROM ml.crm_pessoas WHERE numero_hmac = pg_temp.h('talvez' || v)), 'o "pare" se perdeu depois de: ' || v;
  END LOOP;
  -- E a que está no ar depois de um 503 também pode chegar.
  x := pg_temp.contato('noar', 'site'); PERFORM pg_temp.pessoa(x, 'oi'); PERFORM ml.crm_a_enviar(50, '55999' || '99990000');
  PERFORM ml.crm_resultado('p' || (SELECT id FROM ml.crm_pessoas WHERE contato_id = x), 503, NULL); PERFORM pg_temp.agora(); PERFORM ml.crm_a_enviar(50, '55999' || '99990000');
  PERFORM ml.registrar_saida(pg_temp.h('noar'));
  ASSERT (SELECT estado = 'a_sair' FROM ml.crm_pessoas WHERE numero_hmac = pg_temp.h('noar')), 'o "pare" com a tentativa no ar se perdeu';
  DELETE FROM ml.crm_pessoas WHERE estado = 'a_sair';

  -- 15. O 410: apaga e nunca mais manda, sem bloquear quem está conversando.
  x := pg_temp.contato('gone', 'site'); PERFORM pg_temp.pessoa(x, 'oi'); r := (SELECT jsonb_agg(q) FROM jsonb_array_elements(ml.crm_a_enviar(50, '55999' || '99990000')->'envios') q WHERE q->'corpo'->'pessoa'->>'nome' = 'Pessoa gone');
  ASSERT ml.crm_resultado(r->0->>'id', 410, '{"erro": "saiu"}') = 'saiu', 'o 410'; PERFORM pg_temp.pessoa(x, 'oi de novo');
  ASSERT (SELECT estado = 'saiu' AND corpo IS NULL FROM ml.crm_pessoas WHERE contato_id = x) AND NOT EXISTS (SELECT 1 FROM ml.crm_fila f JOIN ml.crm_pessoas p ON p.id = f.pessoa_id WHERE p.contato_id = x)
     AND ml.crm_segura(x) AND NOT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = pg_temp.h('gone')), 'depois do 410';

  -- O número do Jean, com ou sem o 9, nunca vai; sem saber qual é, nenhum registro novo sai.
  x := pg_temp.contato('jean', 'site'); UPDATE ml.contatos SET numero = '551199990000' WHERE id = x; PERFORM pg_temp.pessoa(x, 'testando');
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(ml.crm_a_enviar(50, NULL)->'envios') q WHERE q->>'id' LIKE 'p%'), 'saiu sem saber o número do Jean';
  ASSERT EXISTS (SELECT 1 FROM ml.crm_pessoas WHERE contato_id = x), 'perdeu quem esperava';
  ASSERT ml.crm_a_enviar(50, '+55 11 9 9999-0000')::text !~ 'Pessoa jean', 'o Jean foi à Central';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.crm_pessoas WHERE contato_id = x), 'o Jean ficou na fila';

  -- 16. A queda longa vira um aviso só; a fila quebrada não derruba a mensagem.
  UPDATE ml.crm_estado SET avisado_em = NULL; x := pg_temp.contato('longa', 'site'); PERFORM pg_temp.pessoa(x, 'oi');
  UPDATE ml.crm_pessoas SET tentativas = 5 WHERE contato_id = x; ASSERT COALESCE(ml.crm_alerta(), '') !~ 'meia hora', 'avisou cedo';
  UPDATE ml.crm_pessoas SET tentativas = 6 WHERE contato_id = x; UPDATE ml.crm_estado SET avisado_em = NULL; ASSERT ml.crm_alerta() ~ 'meia hora' AND ml.crm_alerta() IS NULL, 'a queda longa';
  ALTER TABLE ml.crm_fila ADD CONSTRAINT quebra_teste CHECK (false) NOT VALID;
  m := pg_temp.pessoa(x, 'de novo'); PERFORM pg_temp.ela(x, 'oi');
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE id = m), 'a mensagem caiu com a fila';
  ALTER TABLE ml.crm_fila DROP CONSTRAINT quebra_teste;
END
$t$;
ROLLBACK;
