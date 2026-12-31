-- Teste: a Maria usa de verdade o CRM da RXSync (sql/342, DEC-602, trava 171). Dados inventados. O envio de antes não muda enquanto a RXSync não
-- mostrar que conhece o quadro; sem nada marcado, a pessoa é dela; os fatos que faltavam; o campo recusado deixa de ir e o fato vai sem ele; a
-- rodada leve; o que o Jean faz vale na chegada e na hora de mandar; e nada disto solta, antecipa ou remarca mensagem alguma.
BEGIN;
ALTER TABLE ml.touch_points DISABLE TRIGGER crm_pela_chave;
CREATE FUNCTION pg_temp.h(p text) RETURNS text LANGUAGE sql AS $$ SELECT encode(sha256(('crm342' || p)::bytea), 'hex') $$;
CREATE FUNCTION pg_temp.contato(p text) RETURNS bigint LANGUAGE sql AS $$
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (ml.missao_permanente('rxsync'), 'pessoa', CASE p WHEN 'semnome' THEN '' ELSE 'Pessoa ' || p END, '5500900' || lpad((abs(hashtext(p)) % 1000000)::text, 6, '0'), pg_temp.h(p), 'site', 'inventado', 'base (teste)', 'contatado', true) RETURNING id $$;
CREATE FUNCTION pg_temp.ela(k bigint, t text, p_parte bigint DEFAULT NULL) RETURNS bigint LANGUAGE sql AS $$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, parte_de) SELECT id, numero_hmac, 'saida', t, 'enviada', now(), p_parte FROM ml.contatos WHERE id = k RETURNING id $$;
CREATE FUNCTION pg_temp.pessoa(k bigint, t text) RETURNS bigint LANGUAGE sql AS $$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) SELECT id, numero_hmac, 'entrada', t, 'recebida' FROM ml.contatos WHERE id = k RETURNING id $$;
CREATE FUNCTION pg_temp.retrato(p_lead text, p_versao integer, p_mais jsonb DEFAULT '{}') RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('lead', p_lead, 'versao', p_versao, 'relacao', 'lead', 'etapa_codigo', 'conversa', 'motivo_codigo', NULL, 'temperatura', 'morno', 'dono', 'maria', 'acao_id', NULL,
    'acao', NULL, 'acao_em', NULL, 'teste_fim', NULL, 'preco_combinado', NULL, 'cliente_id', NULL) || p_mais $$;
-- Guarda um retrato por cima, na versão seguinte.
CREATE FUNCTION pg_temp.lido(k bigint, p_mais jsonb DEFAULT '{}', p_de_fora boolean DEFAULT true) RETURNS text LANGUAGE sql AS $$
  SELECT ml.crm_guardar_retrato(p.id, pg_temp.retrato(p.lead, (p.versao + 1)::integer, p_mais), p_de_fora) FROM ml.crm_pessoas p JOIN ml.contatos c ON c.numero_hmac = p.numero_hmac WHERE c.id = k $$;
-- Registra a pessoa e esvazia a fila.
CREATE FUNCTION pg_temp.registra(k bigint, p_mais jsonb DEFAULT '{}') RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint := ml.crm_pessoa(k); v_lead text;
BEGIN
  v_lead := 'LEAD-' || lpad(v::text, 6, '0');
  UPDATE ml.crm_pessoas SET estado = 'registrada', lead = v_lead, versao = 0 WHERE id = v;
  PERFORM ml.crm_guardar_retrato(v, pg_temp.retrato(v_lead, 1, p_mais)); DELETE FROM ml.crm_fila; RETURN v;
END $$;
-- O último fato desta pessoa, com o corpo de agora.
CREATE FUNCTION pg_temp.corpo(p bigint) RETURNS jsonb LANGUAGE sql AS $$ SELECT ml.crm_corpo((SELECT max(id) FROM ml.crm_fila WHERE pessoa_id = p))->'dados' $$;
-- Tudo o que decide se, quando e o que ela escreve.
CREATE FUNCTION pg_temp.foto() RETURNS text LANGUAGE sql AS $$
  SELECT md5(concat_ws('|', (SELECT string_agg(m::text, ',' ORDER BY m.id) FROM ml.mensagens m), (SELECT string_agg(l::text, ',' ORDER BY l.id) FROM ml.lotes l),
    (SELECT string_agg(r::text, ',' ORDER BY r.id) FROM ml.relacoes r), (SELECT string_agg(t::text, ',' ORDER BY t.id) FROM ml.retomadas t), (SELECT string_agg(c::text, ',' ORDER BY c.id) FROM ml.contatos c),
    (SELECT string_agg(e::text, ',' ORDER BY e.id) FROM ml.escaladas e), (SELECT string_agg(i::text, ',' ORDER BY i.id) FROM ml.missoes i), (SELECT string_agg(p::text, ',' ORDER BY p.nome) FROM ml.touch_points p),
    (SELECT string_agg(g::text, ',') FROM ml.estado_geral g))) $$;
UPDATE ml.estado_geral SET parado = false, numero_no_ar = true, retornos_pausados = false;
UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.saida', 'rxsync.crm');
CREATE TEMP TABLE g (nome text PRIMARY KEY, v text);

DO $t$
DECLARE k bigint; k2 bigint; pid bigint; p2 bigint; rel bigint; m bigint; m2 bigint; e bigint; r jsonb; c jsonb; v text; foto text; hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  k := pg_temp.contato('ana'); PERFORM pg_temp.pessoa(k, 'oi'); pid := pg_temp.registra(k);
  SELECT id INTO rel FROM ml.relacoes WHERE contato_id = k AND tipo = 'venda_rxsync';
  IF rel IS NULL THEN INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id) SELECT pessoa_id, 'venda_rxsync', 'conversando', id FROM ml.contatos WHERE id = k RETURNING id INTO rel; END IF;
  UPDATE ml.relacoes SET etapa = 'conversando', aberta = true, fim = NULL, retorno_em = NULL, retornos_parados = true WHERE id = rel;

  -- 1. A RXSync de hoje: nenhum campo e nenhum fato novo vai, nada é recusado.
  ASSERT NOT (SELECT contrato_novo FROM ml.crm_estado) AND NOT ml.crm_aceita('dados.mostrou'), 'nasceu ligado';
  DELETE FROM ml.crm_fila; PERFORM pg_temp.ela(k, 'O plano é R$ 299 e o link é https://rxsync.com.br/contratar.html'); c := pg_temp.corpo(pid);
  ASSERT c->>'assunto' = 'link' AND (SELECT bool_and(q IN ('quem', 'o_que', 'assunto', 'tentativa', 'tentativas_max', 'acao_feita', 'proxima', 'motivo', 'versao_lida', 'carga')) FROM jsonb_object_keys(c) q), 'o envio de hoje mudou: ' || c::text;
  DELETE FROM ml.crm_fila; UPDATE ml.relacoes SET etapa = 'interessado' WHERE id = rel; UPDATE ml.relacoes SET etapa = 'conversando' WHERE id = rel;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.crm_fila), 'o fato novo entrou antes da hora';
  -- Na carga, sem nada marcado: nenhuma ação do Jean é inventada.
  PERFORM ml.crm_anotar(k, 'respondeu', now(), NULL, NULL, NULL, NULL, '0', true); c := pg_temp.corpo(pid);
  ASSERT NOT c ? 'proxima' AND NOT c ? 'precisa_jean', 'inventou o "decidir o próximo passo": ' || c::text;

  -- 2. O primeiro retrato com o quadro liga o contrato novo: a pessoa é dela, sem ação.
  PERFORM pg_temp.lido(k, '{"quadro": "leads", "coluna": "conversa"}');
  ASSERT ml.crm_aceita('dados.precisa_jean') AND (SELECT quadro = 'leads' AND coluna = 'conversa' FROM ml.crm_pessoas WHERE id = pid), 'não reconheceu o quadro';
  c := pg_temp.corpo(pid); ASSERT c->>'precisa_jean' = 'nao' AND NOT c ? 'proxima', 'a carga dela: ' || c::text;
  DELETE FROM ml.crm_fila; PERFORM pg_temp.pessoa(k, 'tudo bem?'); c := pg_temp.corpo(pid);
  ASSERT NOT c ? 'precisa_jean' AND NOT c ? 'proxima', 'falou do que não mudou: ' || c::text;

  -- Quem só o Jean pode chamar: ela não diz que já não precisa dele.
  PERFORM pg_temp.lido(k, '{"precisa_jean": "so_jean"}'); ASSERT NOT pg_temp.corpo(pid) ? 'precisa_jean', 'devolveu quem só o Jean chama'; PERFORM pg_temp.lido(k);

  -- 3. O preço e o link dentro da abertura; no balão que sai depois também.
  DELETE FROM ml.crm_fila; k2 := pg_temp.contato('bia'); p2 := pg_temp.registra(k2);
  m := pg_temp.ela(k2, 'Oi! O plano é R$ 299 por mês. https://rxsync.com.br/contratar.html'); c := pg_temp.corpo(p2);
  ASSERT c->'mostrou' = '["preco", "link"]'::jsonb AND c::text !~ '299|contratar|plano', 'o que ela mostrou: ' || c::text;
  DELETE FROM ml.crm_fila; m := pg_temp.ela(k2, 'Olha só'); UPDATE ml.crm_fila SET corpo = '{}' WHERE mensagem_id = m;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, parte_de) VALUES (k2, pg_temp.h('bia'), 'saida', 'São R$ 299', 'na_fila', m) RETURNING id INTO m2;
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = m2;
  ASSERT (SELECT assunto = 'preco' FROM ml.crm_fila WHERE mensagem_id = m2), 'o preço no segundo balão se perdeu';

  -- 4. A escalada com o motivo, e a volta.
  DELETE FROM ml.crm_fila; INSERT INTO ml.escaladas (contato_id, saida, tipo) VALUES (k, 'escalar', 'desconto_ou_pagamento') RETURNING id INTO e;
  c := pg_temp.corpo(pid); ASSERT c->>'o_que' = 'passou_ao_jean' AND c->>'precisa_jean' = 'desconto_ou_pagamento' AND c->'proxima'->>'dono' = 'jean', 'a escalada: ' || c::text;
  PERFORM pg_temp.lido(k, '{"dono": "jean", "acao_id": 80, "acao": "responder", "precisa_jean": "desconto_ou_pagamento"}', false); UPDATE ml.crm_pessoas SET passada_acao_id = 80 WHERE id = pid;
  DELETE FROM ml.crm_fila; PERFORM pg_temp.pessoa(k, 'e aí?'); c := pg_temp.corpo(pid);
  ASSERT c->>'precisa_jean' = 'desconto_ou_pagamento', 'a marca saiu com ele ainda devendo a resposta: ' || c::text;
  DELETE FROM ml.crm_fila; UPDATE ml.escaladas SET estado = 'usada', usada_em = now() WHERE id = e; c := pg_temp.corpo(pid);
  ASSERT c->>'o_que' = 'resolvido' AND c->>'quem' = 'maria' AND c->>'precisa_jean' = 'nao', 'a volta: ' || c::text;
  -- Outra escalada ainda espera: não voltou.
  INSERT INTO ml.escaladas (contato_id, saida, tipo) VALUES (k, 'escalar', 'preco'); ASSERT NOT EXISTS (SELECT 1 FROM ml.crm_fila WHERE o_que = 'resolvido'), 'disse que voltou sem voltar';
  INSERT INTO ml.crm_fila (pessoa_id, tipo, o_que) VALUES (pid, 'crm.atividade', 'resolvido'); ASSERT ml.crm_corpo((SELECT max(id) FROM ml.crm_fila)) IS NULL, 'disse que voltou sem voltar';
  -- O Jean resolve pela Central: a mesma escalada não volta a marcar, e a pausa daqui não é solta por isso. Uma nova marca.
  UPDATE ml.crm_fila SET criado_em = now() - interval '1 hour'; foto := pg_temp.foto(); PERFORM pg_temp.lido(k, '{"dono": "maria"}');
  ASSERT ml.crm_precisa_jean(pid) IS NULL AND pg_temp.foto() = foto AND EXISTS (SELECT 1 FROM ml.escaladas WHERE contato_id = k AND estado = 'esperando'), 'o "Resolvi" da Central';
  INSERT INTO ml.escaladas (contato_id, saida, tipo) VALUES (k, 'escalar', 'pergunta'); ASSERT ml.crm_precisa_jean(pid) = 'pergunta', 'a escalada nova não marcou';
  -- O que ele pegou para si não é mexido.
  PERFORM pg_temp.lido(k, '{"dono": "jean", "acao_id": 90, "acao": "ligar"}'); UPDATE ml.escaladas SET estado = 'usada' WHERE contato_id = k; UPDATE ml.crm_pessoas SET passada_acao_id = NULL WHERE id = pid;
  DELETE FROM ml.crm_fila; PERFORM pg_temp.pessoa(k, 'oi?'); c := pg_temp.corpo(pid); ASSERT NOT c ? 'precisa_jean' AND NOT c ? 'proxima' AND ml.crm_segura(k), 'mexeu no que é do Jean: ' || c::text;
  PERFORM ml.crm_anotar(k, 'resolvido', now()); DELETE FROM ml.crm_fila WHERE o_que = 'respondeu'; PERFORM ml.crm_anotar(k, 'resolvido', now());
  ASSERT ml.crm_corpo((SELECT max(id) FROM ml.crm_fila)) IS NULL, 'devolveu o que é do Jean';
  -- A conversa pausada e solta.
  PERFORM pg_temp.lido(k); DELETE FROM ml.crm_fila; UPDATE ml.contatos SET pausado_em = now() WHERE id = k; 
  UPDATE ml.contatos SET pausado_em = NULL WHERE id = k; ASSERT EXISTS (SELECT 1 FROM ml.crm_fila WHERE o_que = 'resolvido'), 'a pausa que saiu não foi contada';

  -- 5. O dia do retorno: marcado, mudado e parado. A data que veio de lá não volta como novidade.
  PERFORM pg_temp.lido(k); DELETE FROM ml.crm_fila; UPDATE ml.crm_pessoas SET resolvida_em = NULL WHERE id = pid;
  UPDATE ml.relacoes SET retornos_parados = false, retornos_feitos = 0, retorno_base_em = now(), retorno_em = now() + interval '5 days' WHERE id = rel; c := pg_temp.corpo(pid);
  ASSERT c->>'o_que' = 'retorno_marcado' AND c->'proxima' = jsonb_build_object('acao', 'retorno', 'dono', 'maria', 'em', (SELECT (retorno_em AT TIME ZONE 'America/Sao_Paulo')::date FROM ml.relacoes WHERE id = rel)), 'o retorno: ' || c::text;
  PERFORM pg_temp.lido(k, jsonb_build_object('acao_id', 95, 'acao', 'retorno', 'acao_em', c->'proxima'->>'em'), false);
  ASSERT ml.crm_corpo((SELECT max(id) FROM ml.crm_fila)) IS NULL, 'contou o que a RXSync já sabe';
  DELETE FROM ml.crm_fila; UPDATE ml.relacoes SET retornos_parados = true, retorno_em = NULL WHERE id = rel; c := pg_temp.corpo(pid);
  ASSERT (c->>'acao_feita')::int = 95 AND NOT c ? 'proxima', 'o retorno parado ficou marcado lá: ' || c::text;

  -- 6. O interesse, a reunião e a perda com o motivo.
  PERFORM pg_temp.lido(k); DELETE FROM ml.crm_fila; UPDATE ml.relacoes SET etapa = 'interessado' WHERE id = rel; ASSERT pg_temp.corpo(pid)->>'o_que' = 'interesse' AND pg_temp.corpo(pid)->>'quem' = 'pessoa', 'o interesse';
  UPDATE ml.relacoes SET etapa = 'reuniao_marcada' WHERE id = rel; ASSERT EXISTS (SELECT 1 FROM ml.crm_fila WHERE o_que = 'reuniao'), 'a reunião';
  DELETE FROM ml.crm_fila; UPDATE ml.relacoes SET etapa = 'perdido', motivo_perda = 'ja_tem_outro', aberta = false WHERE id = rel; c := pg_temp.corpo(pid);
  ASSERT c->>'o_que' = 'sem_interesse' AND c->>'motivo' = 'ja_tem_outro', 'a perda: ' || c::text;
  UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id = k; ASSERT (SELECT count(*) = 1 FROM ml.crm_fila WHERE pessoa_id = pid AND o_que = 'sem_interesse'), 'a mesma perda duas vezes';

  -- 7. O nome descoberto depois: o registro vai de novo, com o mesmo código; o nome trocado, não. Quem não está lá não é registrado por um fato novo.
  k2 := pg_temp.contato('semnome'); p2 := pg_temp.registra(k2); UPDATE ml.contatos SET nome = 'Lia Inventada' WHERE id = k2;
  ASSERT (SELECT estado = 'a_registrar' AND lead IS NOT NULL FROM ml.crm_pessoas WHERE id = p2) AND ml.crm_corpo_do_registro(p2)->'pessoa'->>'nome' = 'Lia Inventada', 'o nome não foi';
  UPDATE ml.crm_pessoas SET estado = 'registrada', passada_acao_id = NULL, carga = true WHERE id = p2; UPDATE ml.contatos SET nome = 'Lia I.' WHERE id = k2; ASSERT (SELECT estado = 'registrada' FROM ml.crm_pessoas WHERE id = p2), 'mandou à toa';
  -- O registro de novo não toma a ação "outra" que o Jean marcou.
  PERFORM ml.crm_registrar_de_novo(pg_temp.h('semnome')); v := (SELECT lead FROM ml.crm_pessoas WHERE id = p2);
  PERFORM ml.crm_resultado('p' || p2, 200, jsonb_build_object('recebido', true, 'lead', v, 'novo', false, 'retrato', pg_temp.retrato(v, 50, '{"dono": "jean", "acao_id": 7, "acao": "outra"}'))); ASSERT ml.crm_segura(k2), 'soltou o que o Jean segurou';
  -- O esquecido de nome vazio não volta por causa do texto que fica no lugar do nome.
  UPDATE ml.contatos SET nome = '' WHERE id = k2; UPDATE ml.crm_pessoas SET estado = 'registrada' WHERE id = p2; UPDATE ml.contatos SET nome = 'esquecido a pedido do Jean', esquecido_em = now(), ativo = false WHERE id = k2;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.crm_pessoas WHERE id = p2 AND estado = 'a_registrar'), 'o esquecido voltou';
  k2 := pg_temp.contato('fora'); PERFORM ml.crm_anotar(k2, 'interesse', now()); ASSERT NOT EXISTS (SELECT 1 FROM ml.crm_pessoas WHERE numero_hmac = pg_temp.h('fora')), 'registrou quem nunca conversou';

  -- 8. O campo que a RXSync não aceita deixa de ir, e o fato vai sem ele; o fato todo novo é dispensado; nenhum vira erro nem aviso. Um dia depois, tenta de novo.
  DELETE FROM ml.crm_fila; k2 := pg_temp.contato('caio'); p2 := pg_temp.registra(k2); PERFORM pg_temp.ela(k2, 'São R$ 299'); v := 'f' || (SELECT id FROM ml.crm_fila WHERE pessoa_id = p2);
  ASSERT pg_temp.corpo(p2) ? 'mostrou' AND ml.crm_resultado(v, 400, '{"erro": "campo", "campo": "dados.mostrou"}') = 'sem_o_campo', 'a recusa do campo';
  ASSERT NOT pg_temp.corpo(p2) ? 'mostrou' AND (SELECT estado = 'pendente' FROM ml.crm_fila WHERE pessoa_id = p2) AND ml.crm_aceita('dados.precisa_jean'), 'o fato se perdeu';
  DELETE FROM ml.crm_fila; PERFORM ml.crm_anotar(k2, 'interesse', now()); v := 'f' || (SELECT id FROM ml.crm_fila);
  ASSERT ml.crm_resultado(v, 400, '{"erro": "campo", "campo": "dados.o_que"}') = 'sem_o_campo', 'a recusa do fato'; ASSERT (SELECT estado = 'dispensado' FROM ml.crm_fila) AND NOT ml.crm_aceita('o_que.interesse') AND ml.crm_aceita('o_que.reuniao'), 'a recusa do fato';
  UPDATE ml.crm_estado SET avisado_em = NULL; ASSERT ml.crm_alerta() IS NULL, 'avisou o Jean do campo novo';
  UPDATE ml.crm_estado SET recusado_em = now() - interval '25 hours'; PERFORM ml.crm_a_enviar(1, '55999' || '99990000'); ASSERT ml.crm_aceita('dados.mostrou'), 'não tentou de novo';

  -- 9. A resposta não espera os 5 minutos: sai quando ela responde, ou quando se vê que foi um robô.
  DELETE FROM ml.crm_fila; k2 := pg_temp.contato('davi'); p2 := pg_temp.registra(k2); PERFORM pg_temp.pessoa(k2, 'quanto custa?');
  ASSERT (SELECT proxima_em > now() FROM ml.crm_fila WHERE pessoa_id = p2 AND o_que = 'respondeu'), 'não esperou para ver se era robô'; PERFORM pg_temp.ela(k2, 'Oi, Davi!');
  ASSERT (SELECT count(*) = 2 AND max(proxima_em) <= now() FROM ml.crm_fila WHERE pessoa_id = p2 AND o_que IN ('respondeu', 'escreveu')), 'a resposta continuou esperando';
  DELETE FROM ml.crm_fila; m := pg_temp.pessoa(k2, 'No momento não podemos atender'); UPDATE ml.mensagens SET automatica = 'ausencia' WHERE id = m;
  ASSERT (SELECT proxima_em <= now() AND ml.crm_corpo(id)->'dados'->>'o_que' = 'so_robo' FROM ml.crm_fila WHERE pessoa_id = p2 AND o_que = 'respondeu'), 'o robô';

  -- 10. A rodada leve: sem nada na vez, sai; os fatos da mesma pessoa vão um atrás do outro, sem esperar o minuto; até 60 por minuto.
  DELETE FROM ml.crm_fila; UPDATE ml.crm_estado SET limpeza_em = now(), minuto_em = now(), minuto_n = 0, mostrado_em = now();
  ASSERT NOT ml.crm_tem_na_vez() AND ml.crm_da_rodada('55999' || '99990000') = '{"envios": [], "alerta": null}'::jsonb, 'trabalhou à toa';
  PERFORM pg_temp.pessoa(k2, 'oi'); PERFORM pg_temp.ela(k2, 'Oi!'); UPDATE ml.crm_fila SET proxima_em = now();
  FOREACH v IN ARRAY ARRAY['respondeu', 'escreveu'] LOOP
    r := ml.crm_da_rodada('55999' || '99990000')->'envios'; ASSERT jsonb_array_length(r) = 1 AND r->0->'corpo'->'dados'->>'o_que' = v, 'a ordem: ' || r::text;
    c := ml.crm_resultados(jsonb_build_array(jsonb_build_object('id', r->0->>'id', 'codigo', 202, 'corpo', '{"recebido": true}'::jsonb))); ASSERT (c->>'mais')::boolean = (v = 'respondeu') AND (c->>'bem')::boolean, 'o "mais": ' || c::text;
  END LOOP;
  PERFORM pg_temp.pessoa(k2, 'oi de novo'); UPDATE ml.crm_fila SET proxima_em = now() WHERE estado = 'pendente'; UPDATE ml.crm_estado SET minuto_n = 60;
  ASSERT jsonb_array_length(ml.crm_da_rodada('55999' || '99990000')->'envios') = 0 AND ml.crm_tem_na_vez(), 'passou do limite do minuto';
  UPDATE ml.crm_estado SET minuto_em = now() - interval '2 minutes'; ASSERT jsonb_array_length(ml.crm_da_rodada('55999' || '99990000')->'envios') = 1, 'não voltou no minuto seguinte';

  -- 11. Quem já tinha recebido o preço antes: contado uma vez, com a data de quando foi.
  k2 := pg_temp.contato('edu'); p2 := pg_temp.registra(k2); m := pg_temp.ela(k2, 'São R$ 299'); UPDATE ml.mensagens SET enviada_em = now() - interval '9 days' WHERE id = m; DELETE FROM ml.crm_fila;
  UPDATE ml.crm_estado SET mostrado_em = NULL; PERFORM ml.crm_contar_o_mostrado();
  ASSERT (SELECT count(*) = 1 AND bool_and(carga AND assunto = 'preco' AND ocorrido_em < now() - interval '8 days') FROM ml.crm_fila WHERE pessoa_id = p2) AND ml.crm_contar_o_mostrado() = 0, 'o preço de antes';
  -- A RXSync trocou o link do teste (DEC-633): o novo conta na mensagem, no balão que sai depois e na conta do que já foi; o de antes também.
  UPDATE ml.conhecimento SET atual = false WHERE marca = 'rxsync' AND atual;
  INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas, textos, fatos) SELECT marca, 'abc6330', arquivo, precos, respostas, textos, fatos || '{"link_teste": "https://novo.exemplo.com.br/comecar"}'
    FROM ml.conhecimento WHERE marca = 'rxsync' ORDER BY id DESC LIMIT 1;
  k2 := pg_temp.contato('gil'); p2 := pg_temp.registra(k2);
  FOREACH v IN ARRAY ARRAY['É aqui: https://novo.exemplo.com.br/comecar', 'É aqui: https://rxsync.com.br/contratar.html'] LOOP
    DELETE FROM ml.crm_fila; m := pg_temp.ela(k2, v); c := pg_temp.corpo(p2);
    ASSERT ml.crm_assunto(m) = 'link' AND ml.crm_mostrou(m) = '["link"]' AND c->>'assunto' = 'link' AND c->'mostrou' = '["link"]', 'o link trocado: ' || c::text;
    DELETE FROM ml.crm_fila; m := pg_temp.ela(k2, 'Olha só'); UPDATE ml.crm_fila SET corpo = '{}' WHERE mensagem_id = m;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, parte_de) VALUES (k2, pg_temp.h('gil'), 'saida', v, 'na_fila', m) RETURNING id INTO m2;
    UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = m2;
    ASSERT (SELECT assunto = 'link' FROM ml.crm_fila WHERE mensagem_id = m2), 'o link trocado no segundo balão se perdeu';
  END LOOP;
  DELETE FROM ml.crm_fila; UPDATE ml.crm_estado SET mostrado_em = NULL; PERFORM ml.crm_contar_o_mostrado();
  ASSERT (SELECT count(*) = 1 AND bool_and(carga AND assunto = 'link') FROM ml.crm_fila WHERE pessoa_id = p2), 'o link de antes';
  DELETE FROM ml.crm_fila;
  INSERT INTO g VALUES ('k', pg_temp.contato('fim')::text);
END
$t$;

-- A escalada que chega com o "respondeu" ainda à espera, a volta antes do envio e a que fecha sem mensagem: a marca fica limpa dos dois lados.
DO $t$
DECLARE k bigint; pid bigint; e bigint; caso text; r jsonb; x jsonb; d jsonb; px jsonb; vistos text[]; v_dono text; v_acao bigint; v_lead text; v_cod integer; i integer;
BEGIN
  FOREACH caso IN ARRAY ARRAY['no ar', 'fora do ar', 'sem mensagem'] LOOP
    k := pg_temp.contato('volta ' || caso); pid := pg_temp.registra(k); v_lead := (SELECT lead FROM ml.crm_pessoas WHERE id = pid); vistos := '{}'; v_dono := 'maria'; v_acao := NULL;
    DELETE FROM ml.crm_fila; UPDATE ml.crm_estado SET limpeza_em = now(), minuto_em = now(), minuto_n = 0, mostrado_em = now();
    UPDATE ml.crm_pessoas SET proxima_em = now() + interval '1 day' WHERE estado <> 'registrada';
    PERFORM pg_temp.pessoa(k, 'tem desconto?'); DELETE FROM ml.crm_fila WHERE o_que <> 'respondeu'; ASSERT NOT ml.crm_tem_na_vez(), 'não esperou para ver se era robô';
    UPDATE ml.contatos SET estado = 'precisa_do_jean' WHERE id = k; INSERT INTO ml.escaladas (contato_id, saida, tipo) VALUES (k, 'escalar', 'desconto_ou_pagamento') RETURNING id INTO e;
    ASSERT ml.crm_tem_na_vez(), 'a escalada ficou presa atrás da resposta: ' || caso;
    IF caso = 'fora do ar' THEN
      -- A RXSync não responde: o que já foi tentado espera, e o resto fica parado atrás dele.
      FOR i IN 1..3 LOOP
        UPDATE ml.crm_fila SET proxima_em = now(); r := ml.crm_da_rodada('55999' || '99990000')->'envios'; ASSERT jsonb_array_length(r) = 1, 'a ordem com a RXSync fora do ar';
        PERFORM ml.crm_resultado(r->0->>'id', 503, NULL);
      END LOOP;
    END IF;
    -- A volta, antes de o "passou ao Jean" sair. No último caso, a escalada fecha sozinha e o estado do contato fica.
    IF caso = 'sem mensagem' THEN PERFORM ml.fechar_escaladas(ARRAY[e], 'so_automatica'); ASSERT (SELECT estado = 'precisa_do_jean' FROM ml.contatos WHERE id = k), 'o caso mudou';
    ELSE UPDATE ml.escaladas SET estado = 'usada', usada_em = now() WHERE id = e; UPDATE ml.contatos SET estado = 'respondeu' WHERE id = k; END IF;
    ASSERT ml.crm_precisa_jean(pid) IS NULL AND EXISTS (SELECT 1 FROM ml.crm_fila WHERE pessoa_id = pid AND o_que = 'resolvido'), 'a volta foi engolida: ' || caso;
    -- A RXSync aceita, com a regra dela: o "passou ao Jean" marca, e só o "nao" tira.
    FOR i IN 1..8 LOOP
      UPDATE ml.crm_fila SET proxima_em = now() WHERE estado = 'pendente' AND corpo IS NOT NULL; r := ml.crm_da_rodada('55999' || '99990000')->'envios';
      FOR x IN SELECT q FROM jsonb_array_elements(r) q LOOP
        d := x->'corpo'->'dados'; px := d->'proxima'; vistos := vistos || (d->>'o_que');
        IF d->>'precisa_jean' = 'nao' THEN v_dono := 'maria'; v_acao := NULL;
        ELSIF d ? 'precisa_jean' OR d->>'o_que' = 'passou_ao_jean' THEN v_dono := 'jean'; v_acao := 700 + i; END IF;
        PERFORM ml.crm_resultado(x->>'id', 202, jsonb_build_object('recebido', true, 'retrato', pg_temp.retrato(v_lead, (SELECT versao + 1 FROM ml.crm_pessoas WHERE id = pid)::integer, jsonb_build_object('quadro', 'leads', 'dono', v_dono,
          'acao_id', v_acao, 'acao', CASE WHEN v_dono = 'jean' THEN 'responder' END, 'precisa_jean', CASE WHEN v_dono = 'jean' THEN 'desconto_ou_pagamento' END))));
      END LOOP;
    END LOOP;
    ASSERT vistos @> ARRAY['respondeu', 'passou_ao_jean', 'resolvido'] AND v_dono = 'maria', 'a marca ficou presa na RXSync (' || caso || '): ' || vistos::text;
    ASSERT (SELECT dono = 'maria' AND precisa_jean IS NULL FROM ml.crm_pessoas WHERE id = pid) AND NOT ml.crm_segura(k) AND NOT EXISTS (SELECT 1 FROM ml.crm_fila WHERE pessoa_id = pid AND estado = 'pendente'), 'a marca ficou presa aqui: ' || caso;
  END LOOP;
  -- Passou de novo depois de fechada: volta a marcar.
  UPDATE ml.escaladas SET fechada_em = now() - interval '1 hour' WHERE id = e; UPDATE ml.contatos SET estado = 'respondeu' WHERE id = k; UPDATE ml.contatos SET estado = 'precisa_do_jean' WHERE id = k;
  ASSERT ml.crm_precisa_jean(pid) IS NOT NULL, 'não marcou o que ela passou de novo';
END
$t$;

-- O 409: o Jean mexeu na Central antes de ela saber. O fato fica, e o "de quem é", recusado, é dito de novo com a versão nova; sem laço.
DO $t$
DECLARE k bigint; pid bigint; e bigint; r jsonb; d jsonb; v_lead text; v_jean jsonb := '{"quadro": "leads", "dono": "jean", "acao_id": 800, "acao": "responder", "precisa_jean": "preco"}'; n integer := 0; i integer;
BEGIN
  k := pg_temp.contato('corrida'); pid := pg_temp.registra(k); v_lead := (SELECT lead FROM ml.crm_pessoas WHERE id = pid);
  UPDATE ml.crm_pessoas SET proxima_em = now() + interval '1 day' WHERE estado <> 'registrada'; DELETE FROM ml.crm_fila; UPDATE ml.crm_estado SET limpeza_em = now(), minuto_em = now(), minuto_n = 0, mostrado_em = now();
  -- Ele arrastou o cartão, e ela escalou antes de saber: a marca chega na segunda.
  INSERT INTO ml.escaladas (contato_id, saida, tipo) VALUES (k, 'escalar', 'preco') RETURNING id INTO e;
  r := ml.crm_da_rodada('55999' || '99990000')->'envios'; ASSERT r->0->'corpo'->'dados'->>'precisa_jean' = 'preco', 'a escalada: ' || r::text;
  ASSERT ml.crm_resultado(r->0->>'id', 409, jsonb_build_object('erro', 'versao_velha', 'retrato', pg_temp.retrato(v_lead, 20, '{"quadro": "leads", "coluna": "proposta"}'))) = 'entregue', 'o 409';
  r := ml.crm_da_rodada('55999' || '99990000')->'envios'; d := r->0->'corpo'->'dados';
  ASSERT jsonb_array_length(r) = 1 AND d->>'o_que' = 'passou_ao_jean' AND d->>'precisa_jean' = 'preco' AND (d->>'versao_lida')::int = 20, 'a marca se perdeu no 409: ' || r::text;
  PERFORM ml.crm_resultado(r->0->>'id', 202, jsonb_build_object('recebido', true, 'retrato', pg_temp.retrato(v_lead, 21, v_jean)));
  ASSERT (SELECT dono = 'jean' AND passada_acao_id = 800 FROM ml.crm_pessoas WHERE id = pid) AND NOT ml.crm_tem_na_vez(), 'a marca não ficou, ou repetiu depois de aceita';
  -- Ele liberou e mexeu no cartão, e ela respondeu no mesmo minuto: a marca sai na segunda.
  UPDATE ml.escaladas SET estado = 'usada', usada_em = now() WHERE id = e; PERFORM pg_temp.ela(k, 'Consegui, sim (inventado)');
  r := ml.crm_da_rodada('55999' || '99990000')->'envios'; ASSERT r->0->'corpo'->'dados'->>'o_que' = 'escreveu' AND r->0->'corpo'->'dados'->>'precisa_jean' = 'nao', 'a resposta: ' || r::text;
  PERFORM ml.crm_resultado(r->0->>'id', 409, jsonb_build_object('erro', 'versao_velha', 'retrato', pg_temp.retrato(v_lead, 22, v_jean)));
  -- E o 409 que se repete para na terceira vez: nada fica na fila, e nada vira erro nem aviso.
  FOR i IN 1..10 LOOP
    r := ml.crm_da_rodada('55999' || '99990000')->'envios'; EXIT WHEN jsonb_array_length(r) = 0; n := n + 1; d := r->0->'corpo'->'dados';
    ASSERT d->>'o_que' = 'resolvido' AND d->>'precisa_jean' = 'nao' AND (d->>'versao_lida')::int = 21 + i, 'a marca ficou presa no 409: ' || r::text;
    PERFORM ml.crm_resultado(r->0->>'id', 409, jsonb_build_object('erro', 'versao_velha', 'retrato', pg_temp.retrato(v_lead, 22 + i, v_jean)));
  END LOOP;
  ASSERT n = 3 AND NOT EXISTS (SELECT 1 FROM ml.crm_fila WHERE pessoa_id = pid AND estado IN ('pendente', 'erro')), 'o 409 virou laço: ' || n;
  -- O fato seguinte começa a conta de novo e tira a marca.
  PERFORM pg_temp.ela(k, 'Qualquer coisa me chama (inventado)'); r := ml.crm_da_rodada('55999' || '99990000')->'envios'; ASSERT r->0->'corpo'->'dados'->>'precisa_jean' = 'nao', 'o fato seguinte não levou a volta';
  -- O que ele pegou para si no meio do caminho fica dele: ela não insiste.
  PERFORM ml.crm_resultado(r->0->>'id', 409, jsonb_build_object('erro', 'versao_velha', 'retrato', pg_temp.retrato(v_lead, 40, '{"quadro": "leads", "dono": "jean", "acao_id": 801, "acao": "ligar", "precisa_jean": "eu_quis"}')));
  ASSERT NOT EXISTS (SELECT 1 FROM ml.crm_fila WHERE pessoa_id = pid AND estado = 'pendente') AND ml.crm_segura(k), 'insistiu no que é do Jean';
END
$t$;

-- 12. O que o Jean faz na Central vale na chegada, sem esperar o 93, e na hora de mandar.
DO $t$
DECLARE k bigint := (SELECT v::bigint FROM g WHERE nome = 'k'); pid bigint; v_lead text; ret bigint; resp bigint; rec bigint; l bigint; r jsonb; i integer := 0; caso jsonb; v_id uuid;
BEGIN
  PERFORM pg_temp.pessoa(k, 'oi'); pid := pg_temp.registra(k); v_lead := (SELECT lead FROM ml.crm_pessoas WHERE id = pid);
  FOREACH caso IN ARRAY ARRAY['{"etapa_codigo": "perdido", "motivo_codigo": "nao_quis"}', '{"dono": "jean", "acao_id": 501, "acao": "ligar"}', '{"etapa_codigo": "teste", "teste_fim": "2027-01-20"}',
      '{"relacao": "cliente", "etapa_codigo": "em_dia"}', jsonb_build_object('acao_id', 502, 'acao', 'retorno', 'acao_em', ((now() AT TIME ZONE 'America/Sao_Paulo')::date + 20)::text)]::jsonb[] LOOP
    i := i + 1; PERFORM pg_temp.lido(k); UPDATE ml.crm_pessoas SET virou_em = NULL, passada_acao_id = NULL WHERE id = pid;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, retorno, criada_em) VALUES (k, pg_temp.h('fim'), 'saida', 'Voltei a falar (inventado)', 'na_fila', true, now() - interval '1 minute') RETURNING id INTO ret;
    ASSERT ml.iniciativa_na_rxsync(ret) AND ml.crm_deixa_sair(ret), 'segurou sem motivo';
    v_id := gen_random_uuid();
    r := ml.api_receber_evento_da_marca('rxsync', jsonb_build_object('versao', 1, 'evento_id', v_id, 'tipo', 'crm.mudou', 'ocorrido_em', '2026-12-23T17:00:00-03:00', 'ref_externa', v_lead,
      'dados', jsonb_build_object('retrato', pg_temp.retrato(v_lead, (SELECT versao + 1 FROM ml.crm_pessoas WHERE id = pid)::integer, caso), 'refs', '[]'::jsonb)), 500, NULL);
    ASSERT (r->>'codigo')::int = 202 AND (SELECT estado = 'trabalhado' AND motivo = 'retrato_guardado' AND corpo IS NULL FROM ml.api_eventos WHERE evento_id = v_id), 'não valeu na chegada: ' || r::text;
    ASSERT NOT ml.crm_deixa_sair(ret), 'a iniciativa sairia por cima: ' || caso::text;
    ASSERT NOT ml.reservar_envio(ret) AND (SELECT (estado = 'na_fila' OR (estado = 'descartada' AND caso->>'acao' = 'retorno')) AND enviando_em IS NULL FROM ml.mensagens WHERE id = ret), 'saiu, ou ocupou a vez da resposta: ' || caso::text;
    -- Quem escreve é atendido, e o recado do Jean sai.
    PERFORM pg_temp.pessoa(k, 'me responde?');
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, pg_temp.h('fim'), 'saida', 'Claro (inventado)', 'na_fila') RETURNING id INTO resp;
    INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES ((SELECT missao_id FROM ml.contatos WHERE id = k), 'recado', true) RETURNING id INTO l;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, lote_id) VALUES (k, pg_temp.h('fim'), 'saida', 'Recado (inventado)', 'na_fila', l) RETURNING id INTO rec;
    ASSERT ml.crm_deixa_sair(resp) AND ml.crm_deixa_sair(rec), 'segurou a resposta ou o recado: ' || caso::text;
    DELETE FROM ml.mensagens WHERE id IN (ret, resp, rec); DELETE FROM ml.lotes WHERE id = l;
  END LOOP;
  ASSERT i = 5, 'faltou caso';
END
$t$;

-- O fim dos retornos da venda da RXSync é dela (pedido do Jean, 23/12/2026): fecha sem aviso, volta à etapa de antes se a pessoa escrever, e não
-- fecha a reunião, o preço combinado, quem espera o Jean nem quem tem um texto aprovado por sair. Quem já estava nesse fim reabre para ela decidir.
CREATE FUNCTION pg_temp.no_fim(p text, p_etapa text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE k bigint := pg_temp.contato(p); rel bigint;
BEGIN
  PERFORM pg_temp.pessoa(k, 'oi'); PERFORM pg_temp.registra(k); SELECT id INTO rel FROM ml.relacoes WHERE contato_id = k AND tipo = 'venda_rxsync';
  IF rel IS NULL THEN INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id) SELECT pessoa_id, 'venda_rxsync', p_etapa, id FROM ml.contatos WHERE id = k RETURNING id INTO rel; END IF;
  UPDATE ml.relacoes SET etapa = p_etapa, aberta = true, fim = NULL, retornos_parados = false, retornos_feitos = 3, retorno_em = now() - interval '1 minute' WHERE id = rel; DELETE FROM ml.crm_fila; RETURN rel;
END $$;
DO $t$
DECLARE rel bigint; k bigint; pid bigint; n bigint := (SELECT count(*) FROM ml.mensagens WHERE direcao = 'saida'); caso text; v_etapa text; c jsonb;
BEGIN
  rel := pg_temp.no_fim('fim lead', 'lead'); SELECT r.contato_id INTO k FROM ml.relacoes r WHERE r.id = rel; pid := ml.crm_pessoa(k);
  ASSERT ml.fim_dos_retornos(rel) = '{"ok": true, "aviso": null}'::jsonb, 'ela não fechou, ou avisou'; ASSERT (SELECT etapa = 'perdido' AND motivo_perda = 'sem_resposta' AND fim = 'sem_resposta' AND NOT aberta AND antes_do_fim->>'etapa' = 'lead' FROM ml.relacoes WHERE id = rel), 'ela não fechou';
  ASSERT EXISTS (SELECT 1 FROM ml.crm_fila WHERE pessoa_id = pid AND o_que = 'fim_das_tentativas') AND NOT EXISTS (SELECT 1 FROM ml.crm_fila WHERE pessoa_id = pid AND o_que = 'passou_ao_jean') AND ml.crm_precisa_jean(pid) IS NULL, 'foi ao Jean';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.atividades WHERE relacao_id = rel AND texto LIKE '%do Jean%'), 'a linha do tempo diz que é do Jean';
  PERFORM pg_temp.pessoa(k, 'oi, voltei'); ASSERT (SELECT etapa = 'lead' AND aberta AND fim IS NULL AND motivo_perda IS NULL AND antes_do_fim IS NULL FROM ml.relacoes WHERE id = rel), 'não voltou à etapa de antes';
  -- O que o Jean contar depois do fim vale como ele disse.
  UPDATE ml.relacoes SET retornos_feitos = 3, retorno_em = now() - interval '1 minute' WHERE id = rel; PERFORM ml.fim_dos_retornos(rel);
  UPDATE ml.relacoes SET etapa = 'interessado', etapa_por = 'jean', motivo_perda = NULL, fim = NULL WHERE id = rel; ASSERT (SELECT etapa = 'interessado' AND antes_do_fim IS NULL FROM ml.relacoes WHERE id = rel), 'passou por cima do Jean';
  -- Quem não fecha assim.
  FOREACH caso IN ARRAY ARRAY['reuniao', 'preco', 'espera_o_jean', 'texto_por_vir'] LOOP
    rel := pg_temp.no_fim('fim ' || caso, CASE caso WHEN 'reuniao' THEN 'reuniao_marcada' ELSE 'proposta_enviada' END); SELECT r.contato_id INTO k FROM ml.relacoes r WHERE r.id = rel;
    IF caso = 'preco' THEN INSERT INTO ml.precos_aprovados (contato_id, valores, combinado, plano) VALUES (k, ARRAY[249.00], 'R$ 249 por mês (inventado)', 'essencial'); END IF;
    IF caso = 'espera_o_jean' THEN INSERT INTO ml.escaladas (contato_id, saida, tipo) VALUES (k, 'escalar', 'desconto_ou_pagamento'); END IF;
    IF caso = 'texto_por_vir' THEN INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k, 'rxsync', 'texto.retorno', now(), now(), now() + interval '3 days'); END IF;
    ASSERT ml.fim_que_nao_fecha(rel) = caso, 'o motivo: ' || caso || ' ' || COALESCE(ml.fim_que_nao_fecha(rel), 'nenhum'); c := ml.fim_dos_retornos(rel);
    ASSERT (SELECT etapa <> 'perdido' AND CASE caso WHEN 'texto_por_vir' THEN aberta AND NOT (c->>'ok')::boolean ELSE NOT aberta AND fim = 'fim_dos_retornos' AND c->>'aviso' IS NULL END FROM ml.relacoes WHERE id = rel), 'fechou, ou avisou: ' || caso;
  END LOOP;
  -- Em qualquer etapa: quem começou o teste (pelo retrato ou pela situação), quem é cliente e quem o Jean pegou para si nunca viram perdido.
  FOREACH caso IN ARRAY ARRAY['teste', 'cliente', 'situacao', 'eu cuido'] LOOP
    FOREACH v_etapa IN ARRAY ARRAY['conversando', 'interessado', 'lead'] LOOP
      rel := pg_temp.no_fim('fim ' || caso || v_etapa, v_etapa); SELECT r.contato_id INTO k FROM ml.relacoes r WHERE r.id = rel; pid := (SELECT p.id FROM ml.crm_pessoas p JOIN ml.contatos x ON x.numero_hmac = p.numero_hmac WHERE x.id = k);
      ASSERT ml.fim_que_nao_fecha(rel) IS NULL, 'o controle: ' || caso;
      CASE caso WHEN 'teste' THEN PERFORM pg_temp.lido(k, '{"etapa_codigo": "teste", "teste_fim": "2027-01-20"}'); WHEN 'cliente' THEN PERFORM pg_temp.lido(k, '{"relacao": "cliente", "etapa_codigo": "em_dia"}');
        WHEN 'situacao' THEN INSERT INTO ml.situacoes_rxsync (contato_id, pedida_em, consultada_em, situacao) VALUES (k, now(), now(), 'em_teste') ON CONFLICT (contato_id) DO UPDATE SET situacao = 'em_teste';
        ELSE PERFORM pg_temp.lido(k, '{"dono": "jean", "acao_id": 77, "acao": "ligar", "precisa_jean": "eu_quis"}'); END CASE;
      DELETE FROM ml.crm_fila; ASSERT ml.fim_que_nao_fecha(rel) = CASE caso WHEN 'eu cuido' THEN 'do_jean' ELSE 'cliente' END, 'o motivo: ' || caso; c := ml.fim_dos_retornos(rel);
      ASSERT (c->>'ok')::boolean AND c->>'aviso' IS NULL AND (SELECT etapa = v_etapa AND NOT aberta AND motivo_perda IS NULL FROM ml.relacoes WHERE id = rel), 'virou perdido: ' || caso || ' em ' || v_etapa;
      ASSERT NOT EXISTS (SELECT 1 FROM ml.crm_fila WHERE pessoa_id = pid AND o_que IN ('fim_das_tentativas', 'sem_interesse', 'passou_ao_jean')) AND (caso <> 'eu cuido' OR ml.crm_segura(k)), 'a Central ouviu que acabou: ' || caso;
      ASSERT EXISTS (SELECT 1 FROM ml.atividades WHERE relacao_id = rel AND texto LIKE CASE caso WHEN 'eu cuido' THEN '%a conversa está com o Jean' ELSE '%o teste começou ou já é cliente' END), 'a linha do tempo: ' || caso;
    END LOOP;
  END LOOP;
  -- A marca antiga do fim dos retornos, sem o motivo, não conta como escolha dele.
  rel := pg_temp.no_fim('fim marca antiga', 'lead'); SELECT r.contato_id INTO k FROM ml.relacoes r WHERE r.id = rel; PERFORM pg_temp.lido(k, '{"dono": "jean", "acao_id": 78, "acao": "voltar_a_falar"}'); ASSERT ml.fim_que_nao_fecha(rel) IS NULL, 'a marca antiga prendeu o fim';
  -- O que já estava no fim antigo, para o arquivo rever.
  rel := pg_temp.no_fim('fim antigo', 'lead'); UPDATE ml.relacoes SET aberta = false, fim = 'fim_dos_retornos', retorno_em = NULL, retornos_feitos = 1 WHERE id = rel; INSERT INTO g VALUES ('antigo', rel::text);
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE direcao = 'saida') = n, 'nasceu mensagem';
END
$t$;
\ir ../../sql/342_a_maria_usa_o_crm.sql
DO $t$
DECLARE rel bigint := (SELECT v::bigint FROM g WHERE nome = 'antigo');
BEGIN
  ASSERT (SELECT aberta AND fim IS NULL AND etapa = 'lead' AND retornos_feitos = 1 AND retorno_em >= timestamptz '2027-01-05 00:00-03' AND antes_do_fim->>'fim' = 'fim_dos_retornos' FROM ml.relacoes WHERE id = rel), 'o fim antigo não foi revisto';
  ASSERT (SELECT count(*) = 2 FROM ml.relacoes r JOIN ml.contatos k ON k.id = r.contato_id WHERE k.numero_hmac IN (pg_temp.h('fim reuniao'), pg_temp.h('fim preco')) AND NOT r.aberta AND r.fim = 'fim_dos_retornos'), 'reabriu a reunião ou o preço';
END
$t$;

-- 13. A prova: este PR não solta, não antecipa e não remarca nenhuma mensagem. Com gente na fila, retorno e retomada marcados e a prospecção como
-- estiver, a foto de tudo o que decide o envio é a mesma depois de aplicar o arquivo de novo e depois de todas as rodadas do CRM.
UPDATE ml.missoes SET estado = 'pausada' WHERE id = ml.missao_permanente('rxsync');
DO $t$
DECLARE k bigint; i integer;
BEGIN
  FOR i IN 1..6 LOOP
    k := pg_temp.contato('foto' || i); PERFORM pg_temp.pessoa(k, 'oi'); PERFORM pg_temp.ela(k, 'São R$ 299');
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, retorno, sai_depois_de) VALUES (k, pg_temp.h('foto' || i), 'saida', 'Retorno (inventado)', 'na_fila', true, now() + interval '3 days');
    UPDATE ml.relacoes SET retornos_parados = false, retorno_em = now() + i * interval '1 day' WHERE contato_id = k;
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em) VALUES (k, 'rxsync', 'formulario.enviado', now(), now(), now() + interval '19 days') ON CONFLICT DO NOTHING;
  END LOOP;
  INSERT INTO ml.escaladas (contato_id, saida, tipo) VALUES (k, 'escalar', 'preco');
  INSERT INTO g VALUES ('foto', pg_temp.foto());
END
$t$;
\ir ../../sql/342_a_maria_usa_o_crm.sql
DO $t$
DECLARE r jsonb; x jsonb; v_lead text; n integer := 0; i integer; f ml.crm_fila; v_acao jsonb;
BEGIN
  ASSERT pg_temp.foto() = (SELECT v FROM g WHERE nome = 'foto'), 'aplicar o arquivo mexeu no que ela vai mandar';
  FOR i IN 1..12 LOOP
    UPDATE ml.crm_fila SET proxima_em = now() WHERE estado = 'pendente'; UPDATE ml.crm_pessoas SET proxima_em = now(); UPDATE ml.crm_estado SET limpeza_em = NULL, minuto_n = 0, mostrado_em = NULL;
    r := ml.crm_da_rodada('55999' || '99990000')->'envios';
    FOR x IN SELECT e FROM jsonb_array_elements(r) e LOOP
      n := n + 1; v_lead := COALESCE(x->'corpo'->>'lead', (SELECT lead FROM ml.crm_pessoas WHERE 'p' || id = x->>'id'), 'LEAD-9' || lpad(substr(x->>'id', 2), 6, '0'));
      v_acao := x->'corpo'->'dados'->'proxima';
      PERFORM ml.crm_resultado(x->>'id', 202, jsonb_build_object('recebido', true, 'lead', v_lead, 'retrato', pg_temp.retrato(v_lead, COALESCE((SELECT versao FROM ml.crm_pessoas WHERE lead = v_lead), 0)::integer + 1,
        jsonb_build_object('quadro', 'leads', 'coluna', 'conversa') || CASE WHEN jsonb_typeof(v_acao) = 'object' THEN jsonb_build_object('dono', v_acao->>'dono', 'acao', v_acao->>'acao', 'acao_em', v_acao->>'em', 'acao_id', 9000 + n) ELSE '{}' END)));
    END LOOP;
  END LOOP;
  ASSERT n >= 18 AND NOT EXISTS (SELECT 1 FROM ml.crm_fila WHERE estado IN ('pendente', 'erro')), 'a prova não rodou: ' || n;
  ASSERT pg_temp.foto() = (SELECT v FROM g WHERE nome = 'foto'), 'uma rodada do CRM mexeu no que ela vai mandar';
  -- E nenhuma função do CRM escreve na fila de mensagens, num lote ou numa retomada.
  ASSERT NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'ml'::regnamespace AND p.proname IN ('crm_anotar', 'crm_soltar_a_resposta', 'crm_pela_mensagem', 'crm_pelo_estado', 'crm_pela_escalada', 'crm_pelo_fim',
    'crm_pela_retomada', 'crm_registrar_de_novo', 'crm_pelo_nome', 'crm_proxima', 'crm_precisa_jean', 'crm_corpo', 'crm_guardar_retrato', 'crm_resultado', 'crm_resultados', 'crm_montar', 'crm_a_enviar', 'crm_da_rodada',
    'crm_contar_o_mostrado', 'crm_deixa_sair') AND p.prosrc ~* '(INSERT INTO|UPDATE|DELETE FROM) ml\.(mensagens|lotes|retomadas|relacoes|contatos|missoes|touch_points)\M'), 'uma função do CRM mexe na fila';
END
$t$;
ROLLBACK;
