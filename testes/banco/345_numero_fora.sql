-- Teste: o número da Maria fora do ar (sql/345; DEC-606; travas 1, 12, 52, 91, 104, 150 e 167). O lembrete, um por dia, também no fim de semana e no feriado, e a primeira linha
-- do resumo; o prazo do lead que não conta o tempo fora, e o lead que vence avisado; a mensagem que chega atrasada; a negação do pedido de saída, dos dois lados;
-- e a prospecção pausada, que nada aqui solta. Dados inventados.
BEGIN;
CREATE OR REPLACE FUNCTION ml.janela_padrao() RETURNS jsonb LANGUAGE sql IMMUTABLE AS $j$ SELECT '{"dias":[1,2,3,4,5,6,7]}'::jsonb $j$;
CREATE FUNCTION pg_temp.h(p text) RETURNS text LANGUAGE sql IMMUTABLE AS $f$ SELECT encode(sha256(convert_to('fora345-' || p, 'UTF8')), 'hex') $f$;
CREATE FUNCTION pg_temp.contato(p text, p_missao bigint) RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
  VALUES (p_missao, 'pessoa', 'Pessoa ' || p, '5500934' || lpad((abs(hashtext(p)) % 1000000)::text, 6, '0'), pg_temp.h(p), 'site', 'inventado', 'base (teste)', 'contatado', 'rxsync', 2) RETURNING id $f$;
-- O que chega agora, escrito há tantas horas, como o 20 manda.
CREATE FUNCTION pg_temp.chega(p text, p_texto text, p_horas numeric) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT ml.receber_com_hora(pg_temp.h(p), pg_temp.h(p), false, p_texto, 'texto', '{}', NULL, NULL, extract(epoch FROM now() - make_interval(secs => p_horas * 3600))::bigint) $f$;
CREATE FUNCTION pg_temp.vez(k bigint, p_gatilho text, p_ha interval) RETURNS bigint LANGUAGE sql AS $f$
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, avisada_em, criada_em)
  VALUES (k, 'rxsync', p_gatilho, now() - p_ha, now() - p_ha, now() - p_ha, 'ativa', now() - p_ha, now() - p_ha) RETURNING id $f$;
CREATE FUNCTION pg_temp.fila(p_evento text) RETURNS bigint LANGUAGE sql AS $f$ SELECT count(*) FROM ml.falhas_a_avisar WHERE evento = p_evento $f$;

UPDATE ml.estado_geral SET numero_no_ar = true, parado = false, ia_parada = false, numero_conferido_em = now() WHERE id;
DELETE FROM ml.numero_fora; DELETE FROM ml.falhas_a_avisar; DELETE FROM ml.perguntas_ao_jean; DELETE FROM ml.alarmes;
UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.formulario', 'rxsync.chat', 'rxsync.ficha', 'rxsync.retomada', 'rxsync.mini_teste') AND construido;
UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5,6,7]}', estado = 'em_andamento' WHERE id = ml.missao_permanente('rxsync');

-- A prospecção pausada: a missão, o lote e a abertura na fila. No fim, tudo tem de estar igual.
CREATE TEMP TABLE frio (m bigint, k bigint, msg bigint);
DO $t$
DECLARE m bigint; l bigint; k bigint; g bigint;
BEGIN
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, papel, negocio, marca, papel_negocio, janela, retornos, aprovar_antes)
  VALUES ('em_andamento', 'Inventado', 'Inventado', 'RXSync', 'prospeccao', 'rxsync', 'rxsync', 4, '{"dias":[1,2,3,4,5,6,7]}', 1, false) RETURNING id INTO m;
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (m, 'primeiro', true, now()) RETURNING id INTO l;
  k := pg_temp.contato('fria', m); UPDATE ml.contatos SET estado = 'a_contatar' WHERE id = k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado) VALUES (k, pg_temp.h('fria'), l, 'saida', 'Uma abertura inventada, quer testar?', 'texto', 'na_fila') RETURNING id INTO g;
  UPDATE ml.missoes SET estado = 'pausada' WHERE id = m;
  INSERT INTO frio VALUES (m, k, g);
END $t$;
CREATE TEMP TABLE antes AS SELECT (SELECT jsonb_agg(to_jsonb(l) ORDER BY l.id) FROM ml.lotes l) AS lotes, (SELECT to_jsonb(mi) FROM ml.missoes mi, frio WHERE mi.id = frio.m) AS missao;

DO $t$
DECLARE d timestamptz; n integer; v jsonb; x record; k bigint; r bigint; r2 bigint; g bigint; fr record;
BEGIN
  -- 1. O lembrete. A queda abre uma linha; no dia dela, nada; depois, um por dia, às 7h, no Natal, no sábado e no domingo.
  ASSERT (ml.conferir_numero('fechado')->>'mudou')::boolean, 'a queda não mudou'; ASSERT (SELECT count(*) = 1 FROM ml.numero_fora WHERE voltou_em IS NULL), 'a queda não foi anotada';
  PERFORM ml.conferir_numero('fechado'); ASSERT (SELECT count(*) = 1 FROM ml.numero_fora), 'a mesma queda entrou duas vezes';
  DELETE FROM ml.falhas_a_avisar;
  UPDATE ml.numero_fora SET caiu_em = '2026-12-24 14:45-03', lembrado_em = NULL;
  ASSERT NOT ml.lembrar_numero_fora('2026-12-24 20:00-03'), 'lembrou no dia da queda';
  FOR d IN SELECT generate_series(timestamptz '2026-12-25 00:00-03', timestamptz '2026-12-27 23:55-03', interval '5 minutes') LOOP PERFORM ml.lembrar_numero_fora(d); END LOOP;
  ASSERT pg_temp.fila('numero_fora') = 3, 'os lembretes de 3 dias: ' || pg_temp.fila('numero_fora');
  ASSERT NOT ml.lembrar_numero_fora('2026-12-28 06:55-03') AND ml.lembrar_numero_fora('2026-12-28 07:00-03') AND NOT ml.lembrar_numero_fora('2026-12-28 07:05-03'), 'a hora do lembrete';
  ASSERT (SELECT bool_and(detalhe = 'em 24/12 às 14h45' AND chave = 'numero') FROM ml.falhas_a_avisar WHERE evento = 'numero_fora'), 'o texto do lembrete';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.alarmes_guardados WHERE evento = 'numero_fora' AND dito_em IS NULL), 'o lembrete entrou no que tocou durante a queda';
  -- Vai só por e-mail.
  SELECT * INTO x FROM ml.avisos_da_rodada(); ASSERT x.evento = 'numero_fora', 'o 01 não pegou o lembrete: ' || COALESCE(x.evento, 'nada');
  v := ml.rota_com_fila(x.evento, x.detalhe); ASSERT v->>'canal' = 'email' AND NOT (v->>'so_registro')::boolean, 'o canal do lembrete: ' || v;
  -- Voltou: para, e o lembrete que não saiu não sai mais.
  DELETE FROM ml.falhas_a_avisar; UPDATE ml.numero_fora SET lembrado_em = NULL; PERFORM ml.lembrar_numero_fora('2026-12-29 07:00-03'); ASSERT pg_temp.fila('numero_fora') = 1, 'sem o lembrete do dia 29';
  UPDATE ml.numero_fora SET caiu_em = now() - interval '2 days';
  PERFORM ml.conferir_numero('open'); PERFORM ml.rota_com_fila('numero_voltou', '');
  ASSERT (SELECT bool_and(sem_aviso_em IS NOT NULL) FROM ml.falhas_a_avisar WHERE evento = 'numero_fora'), 'o lembrete sairia depois da volta';
  ASSERT ml.fora_desde() IS NULL AND NOT ml.lembrar_numero_fora('2026-12-30 07:00-03'), 'lembrou com o número no ar';

  -- 3. O prazo: a conta certa, com uma queda, com duas e sem nenhuma.
  DELETE FROM ml.numero_fora;
  ASSERT ml.prazo_com_o_numero(now() - interval '10 days', interval '1 day', false) = now() - interval '9 days', 'o prazo mudou sem queda';
  INSERT INTO ml.numero_fora (caiu_em, voltou_em) VALUES (now() - interval '71 hours', now() - interval '47 hours'), (now() - interval '30 hours', now() - interval '20 hours');
  -- Escrito há 72 horas, 24 de prazo: 1 no ar, 24 fora, 17 no ar, 10 fora, e as 6 que faltam: acaba há 14 horas.
  ASSERT ml.prazo_com_o_numero(now() - interval '72 hours', interval '24 hours', false) = now() - interval '14 hours', 'as duas quedas: ' || ml.prazo_com_o_numero(now() - interval '72 hours', interval '24 hours', false);
  ASSERT ml.fim_do_prazo('cobranca.atrasada', now() - interval '72 hours') = ml.prazo_sem_os_dias_parados(now() - interval '72 hours', ml.prazo_do_caso('cobranca.atrasada')), 'o prazo de um caso de cliente mudou';
  DELETE FROM ml.numero_fora;

  -- 4. O chat de há 2 dias e o formulário de há 7, com o número fora desde então: nada vence enquanto ele está fora, e os dois saem na volta.
  UPDATE ml.estado_geral SET numero_no_ar = false WHERE id; UPDATE ml.numero_fora SET caiu_em = now() - interval '8 days';
  r := pg_temp.vez(pg_temp.contato('chat', ml.missao_permanente('rxsync')), 'chat.iniciado', interval '2 days'); UPDATE ml.retomadas SET detalhe = '{"duvida": "Tem agenda?"}' WHERE id = r;
  r2 := pg_temp.vez(pg_temp.contato('formulario', ml.missao_permanente('rxsync')), 'formulario.enviado', interval '7 days');
  DELETE FROM ml.falhas_a_avisar;
  PERFORM ml.retomadas_a_fazer(20); PERFORM ml.chats_a_fazer(20);
  ASSERT (SELECT count(*) = 2 FROM ml.retomadas WHERE id IN (r, r2) AND estado = 'ativa' AND passo = 0), 'venceu com o número fora';
  ASSERT pg_temp.fila('lead_venceu') = 0, 'avisou sem ninguém vencer';
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  ASSERT EXISTS (SELECT 1 FROM ml.chats_a_fazer(20) c WHERE c.retomada_id = r), 'o chat não saiu na volta';
  PERFORM ml.retomadas_a_fazer(20); ASSERT (SELECT estado = 'ativa' OR motivo = 'tres_contatos' FROM ml.retomadas WHERE id = r2), 'o formulário venceu na volta';
  -- A resposta ao chat que esperou só o número voltar não é velha para a fila.
  SELECT contato_id INTO k FROM ml.retomadas WHERE id = r;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, chamada_em) SELECT k, pg_temp.h('chat'), 'saida', 'Oi, tem agenda, sim', 'texto', 'na_fila', evento_em FROM ml.retomadas WHERE id = r RETURNING id INTO g;
  PERFORM ml.fila_para_enviar(20, '{}'); ASSERT (SELECT motivo IS DISTINCT FROM 'chamada_velha' FROM ml.mensagens WHERE id = g), 'a resposta ao chat caiu como velha';

  -- 5. A abertura que já estava na fila quando o número caiu: sai da fila, e a vez volta, sem aviso.
  k := pg_temp.contato('fila', ml.missao_permanente('rxsync')); r := pg_temp.vez(k, 'formulario.enviado', interval '3 days');
  UPDATE ml.retomadas SET passo = 1, estado = 'fim', motivo = 'tres_contatos', acabou_em = now() - interval '3 days', ultima_vez_em = now() - interval '3 days' WHERE id = r;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, iniciativa, criada_em) VALUES (k, pg_temp.h('fila'), 'saida', 'Oi, vi o seu pedido', 'texto', 'na_fila', 'retomada', now() - interval '3 days') RETURNING id INTO g;
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'iniciativa_velha' WHERE id = g;
  ASSERT (SELECT estado = 'ativa' AND passo = 0 AND proximo_em <= now() FROM ml.retomadas WHERE id = r), 'a vez da abertura que envelheceu não voltou';
  ASSERT pg_temp.fila('lead_venceu') = 0, 'avisou o lead que ainda vai receber';

  -- 6. Venceu mesmo (sem queda nenhuma): um aviso só, com os dois, o nome e o contato, sem o telefone; uma vez.
  DELETE FROM ml.numero_fora;
  r := pg_temp.vez(pg_temp.contato('venceu1', ml.missao_permanente('rxsync')), 'formulario.enviado', interval '90 days'); UPDATE ml.contatos SET ativo = false WHERE numero_hmac = pg_temp.h('venceu1');
  r2 := pg_temp.vez(pg_temp.contato('venceu2', ml.missao_permanente('rxsync')), 'chat.iniciado', interval '3 days');
  UPDATE ml.contatos SET nome = 'Pessoa Inventada 5500934000111' WHERE numero_hmac = pg_temp.h('venceu2');
  PERFORM ml.retomadas_a_fazer(20); PERFORM ml.retomadas_a_fazer(20);
  ASSERT (SELECT count(*) = 2 FROM ml.retomadas WHERE id IN (r, r2) AND motivo = 'prazo'), 'não venceram';
  ASSERT pg_temp.fila('lead_venceu') = 1, 'os avisos dos que venceram: ' || pg_temp.fila('lead_venceu');
  SELECT detalhe::jsonb INTO v FROM ml.falhas_a_avisar WHERE evento = 'lead_venceu';
  ASSERT (v->>'n')::int >= 2 AND v::text LIKE '%Pessoa venceu1%' AND v::text LIKE '%Pessoa Inventada%', 'o aviso: ' || v;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos c WHERE c.numero_hmac IN (pg_temp.h('venceu1'), pg_temp.h('venceu2')) AND v::text LIKE '%' || right(c.numero, 8) || '%') AND v::text !~ '5500934', 'o aviso levou o telefone';
  -- Quem saiu vence calado: não é para escrever a ele.
  k := pg_temp.contato('saiu', ml.missao_permanente('rxsync')); r := pg_temp.vez(k, 'formulario.enviado', interval '90 days'); PERFORM ml.registrar_saida(pg_temp.h('saiu'));
  PERFORM ml.retomadas_a_fazer(20); ASSERT ml.avisar_leads_vencidos(ARRAY[r]) = 0, 'avisou de quem saiu';

  -- 7. O aviso do lead novo com o número fora leva a marca; no ar, não.
  INSERT INTO ml.leads_novos (marca, chave, entrada, nome, final, ela_chama) VALUES ('rxsync', pg_temp.h('novo'), 'chat', 'Pessoa', '0001', true);
  UPDATE ml.estado_geral SET numero_no_ar = false WHERE id; v := ml.leads_para_avisar();
  ASSERT ((v->0->>'detalhe')::jsonb->>'numero_fora')::boolean, 'o lead novo não diz que o número está fora: ' || v;
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id; UPDATE ml.leads_novos SET reservado_em = NULL WHERE avisado_em IS NULL; v := ml.leads_para_avisar();
  ASSERT NOT (v->0->>'detalhe')::jsonb ? 'numero_fora', 'o lead novo diz fora com o número no ar';
END $t$;

-- 8. A mensagem que chega atrasada.
DO $t$
DECLARE v jsonb; k bigint; e ml.mensagens; n integer; t text; m bigint := ml.missao_permanente('rxsync'); x record;
BEGIN
  DELETE FROM ml.perguntas_ao_jean;
  INSERT INTO ml.manuais (papel, texto, commit_origem) SELECT mi.papel, 'manual', repeat('a', 40) FROM ml.missoes mi WHERE mi.id = m ON CONFLICT (papel) DO NOTHING;
  FOREACH t IN ARRAY ARRAY['agora', 'cinco', 'velha1', 'velha2', 'robo', 'fechar', 'pausada', 'saida', 'duas', 'trocada', 'repetida', 'responde'] LOOP PERFORM pg_temp.contato(t, m); END LOOP;
  -- Até 1 hora, e sem a hora: a mensagem de agora.
  v := pg_temp.chega('agora', 'Oi, tudo bem?', 0.5); SELECT * INTO e FROM ml.mensagens WHERE id = (v->>'mensagem_id')::bigint; ASSERT v->>'acao' = 'ia' AND e.criada_em = now() AND e.chegou_em IS NULL, 'a de agora: ' || v;
  v := ml.receber_com_hora(pg_temp.h('agora'), pg_temp.h('agora'), false, 'E sem a hora?', 'texto', '{}', NULL, NULL, NULL); ASSERT v->>'acao' = 'ia', 'sem a hora: ' || v;
  -- De 1 a 24 horas: a IA responde, e lê a hora verdadeira.
  v := pg_temp.chega('cinco', 'Vocês têm agenda?', 5); SELECT * INTO e FROM ml.mensagens WHERE id = (v->>'mensagem_id')::bigint;
  ASSERT v->>'acao' = 'ia' AND abs(extract(epoch FROM now() - interval '5 hours' - e.criada_em)) < 2 AND e.chegou_em = now(), 'a de 5 horas: ' || v;
  ASSERT (SELECT c->>'ok' = 'true' AND (c->'conversa'->-1->>'em')::timestamptz = e.criada_em FROM ml.contexto_da_resposta(e.id, NULL) c), 'a IA não vê a hora verdadeira';
  ASSERT (ml.quem_responde(e.id)->>'responder')::boolean, 'a de 5 horas não responde';
  -- Mais de 24: nem a IA nem a resposta fixa; a hora verdadeira fica.
  v := pg_temp.chega('velha1', 'Quanto custa?', 30); ASSERT v->>'acao' = 'nada', 'a de 30 horas foi à IA: ' || v;
  ASSERT (SELECT criada_em < now() - interval '29 hours' FROM ml.mensagens WHERE id = (v->>'mensagem_id')::bigint), 'a de 30 horas entrou como de agora';
  PERFORM pg_temp.chega('velha2', 'Bom dia, ainda dá tempo?', 50); PERFORM pg_temp.chega('velha2', 'Alguém aí para falar comigo?', 49);
  v := pg_temp.chega('robo', 'você é um robô?', 40); ASSERT v->>'acao' = 'nada', 'a resposta fixa: ' || v;
  v := pg_temp.chega('fechar', 'pode fechar', 40); ASSERT v->>'acao' = 'nada' AND NOT v ? 'aviso', 'o fechar velho avisou à parte: ' || v;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens q JOIN ml.contatos c ON c.id = q.contato_id WHERE c.numero_hmac IN (pg_temp.h('robo'), pg_temp.h('fechar'), pg_temp.h('velha1'), pg_temp.h('velha2'))
                       AND q.direcao = 'saida' AND q.estado = 'na_fila'), 'algo sairia sozinho a uma mensagem velha';
  -- O pedido de saída, com qualquer idade.
  v := pg_temp.chega('saida', 'não me chame mais', 90); ASSERT v->>'acao' = 'confirmar_saida' AND EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = pg_temp.h('saida')), 'a saída velha não valeu: ' || v;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.perguntas_ao_jean p JOIN ml.contatos c ON c.id = p.contato_id WHERE c.numero_hmac = pg_temp.h('saida')), 'a saída virou pergunta';
  -- A de 30 e, depois, uma de 3 horas: a IA responde à nova, e a velha sai do aviso.
  PERFORM pg_temp.chega('duas', 'Tem plano para dois médicos?', 30); v := pg_temp.chega('duas', 'E para três?', 3); ASSERT v->>'acao' = 'ia', 'a nova depois da velha: ' || v;
  -- As mesmas, entregues fora de ordem: a de 3 horas continua com a vez.
  v := pg_temp.chega('trocada', 'E para três?', 3); PERFORM pg_temp.chega('trocada', 'Tem plano para dois médicos?', 30);
  ASSERT (ml.quem_responde((v->>'mensagem_id')::bigint)->>'responder')::boolean AND ml.contexto_da_resposta((v->>'mensagem_id')::bigint, NULL)->>'ok' = 'true', 'fora de ordem, ninguém responde';
  -- Com a missão pausada: a velha vai ao aviso; a de 5 horas fica guardada para a volta.
  UPDATE ml.missoes SET estado = 'pausada' WHERE id = m; v := pg_temp.chega('pausada', 'Posso falar com vocês?', 26); UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  ASSERT v->>'acao' = 'nada' AND EXISTS (SELECT 1 FROM ml.perguntas_ao_jean p JOIN ml.contatos c ON c.id = p.contato_id WHERE c.numero_hmac = pg_temp.h('pausada')), 'a velha da missão pausada sumiu: ' || v;
  UPDATE ml.missoes SET estado = 'pausada' WHERE id = m; PERFORM pg_temp.chega('responde', 'Vocês atendem hoje?', 5); UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  ASSERT (SELECT q.estado = 'sem_resposta_ia' FROM ml.mensagens q JOIN ml.contatos c ON c.id = q.contato_id WHERE c.numero_hmac = pg_temp.h('responde')), 'a de 5 horas da missão pausada se perdeu';
  -- A mesma mensagem entregue de novo.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) SELECT id, numero_hmac, 'entrada', 'Já falei isso', 'recebida', now() - interval '60 hours' FROM ml.contatos WHERE numero_hmac = pg_temp.h('repetida');
  v := pg_temp.chega('repetida', 'Já falei isso', 60); ASSERT v = '{"acao": "nada"}'::jsonb AND (SELECT count(*) = 1 FROM ml.mensagens q JOIN ml.contatos c ON c.id = q.contato_id WHERE c.numero_hmac = pg_temp.h('repetida')), 'a repetida entrou de novo';
  -- Um aviso só, com uma linha por pessoa: velha1, velha2, robo, fechar e pausada.
  UPDATE ml.perguntas_ao_jean SET guardada_em = guardada_em - interval '3 minutes';
  UPDATE ml.mensagens SET chegou_em = chegou_em - interval '3 minutes' WHERE chegou_em IS NOT NULL;
  SELECT count(*), max(p.motivo) INTO n, t FROM ml.perguntas_para_avisar() p WHERE p.motivo LIKE 'perguntas_ao_jean %';
  ASSERT n = 1 AND t LIKE 'perguntas_ao_jean 5. %', 'o aviso das velhas: ' || COALESCE(t, 'nenhum');
  ASSERT t LIKE '%Pessoa velha1 (1 dia)%' AND t LIKE '%Pessoa velha2 (2 dias)%' AND t NOT LIKE '%duas%' AND t NOT LIKE '%trocada%', 'quem está no aviso: ' || t;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.perguntas_para_avisar() p WHERE p.motivo LIKE 'perguntas_ao_jean %'), 'o aviso saiu duas vezes';
END $t$;

-- 8b. O "não" atrasado, o retorno que espera e o "só robô" (a revisão do PR).
CREATE FUNCTION pg_temp.venda(p text, p_robo boolean DEFAULT false) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE k bigint := pg_temp.contato(p, (SELECT m FROM venda)); r bigint;
BEGIN
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em, enviada_em) VALUES (k, pg_temp.h(p), 'saida', 'Uma abertura inventada.', 'enviada', now() - interval '6 days', now() - interval '6 days');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (k, pg_temp.h(p), 'entrada', 'Uma resposta inventada.', 'recebida', now() - interval '5 days');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em, enviada_em) VALUES (k, pg_temp.h(p), 'saida', 'Uma conversa inventada.', 'enviada', now() - interval '4 days', now() - interval '4 days');
  UPDATE ml.contatos SET estado = 'respondeu' WHERE id = k;
  SELECT id INTO r FROM ml.relacoes WHERE contato_id = k AND tipo = 'venda_rxsync';
  IF p_robo THEN PERFORM ml.marcar_so_robo(k); END IF;
  RETURN r;
END $f$;
CREATE TEMP TABLE venda (m bigint);
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT false';
CREATE OR REPLACE FUNCTION ml.hoje_tem_retorno() RETURNS boolean LANGUAGE sql STABLE AS 'SELECT true';
DO $t$
DECLARE m bigint; r bigint; k bigint; q bigint; v jsonb; t text; l bigint; f bigint;
BEGIN
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, papel, negocio, marca, papel_negocio, janela, retornos, aprovar_antes)
  VALUES ('em_andamento', 'Inventado', 'Inventado', 'RXSync', 'prospeccao', 'rxsync', 'rxsync', 4, '{"dias":[1,2,3,4,5,6,7]}', 2, false) RETURNING id INTO m;
  INSERT INTO venda VALUES (m); INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (m, 'recado', true, now()) RETURNING id INTO l;
  -- O teste vê o defeito: sem nada atrasado, o retorno vencido vale e o da fila sai.
  r := pg_temp.venda('base'); UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = r; ASSERT ml.retorno_vale(r), 'o teste não tem um retorno que valha';
  -- O "não" de 50 horas: o estado, os 6 meses, os retornos parados e o que estava na fila; nem com a data vencida o retorno vale.
  FOREACH t IN ARRAY ARRAY['Obrigada, não tenho interesse', 'Estamos satisfeitos com o que usamos'] LOOP
    r := pg_temp.venda('nao' || length(t)); SELECT contato_id INTO k FROM ml.relacoes WHERE id = r;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, retorno) VALUES (k, pg_temp.h('nao' || length(t)), 'saida', 'Um retorno inventado', 'texto', 'na_fila', true) RETURNING id INTO q;
    v := pg_temp.chega('nao' || length(t), t, 50);
    ASSERT v->>'acao' = 'nada' AND (SELECT estado = 'sem_interesse' FROM ml.contatos WHERE id = k), 'o não atrasado não virou sem interesse: ' || t;
    ASSERT EXISTS (SELECT 1 FROM ml.sem_interesse s WHERE s.numero_hmac = pg_temp.h('nao' || length(t)) AND s.negocio = 'rxsync'), 'sem os 6 meses';
    ASSERT (SELECT retornos_parados AND retorno_em IS NULL AND parados_pelo_nao_em IS NOT NULL FROM ml.relacoes WHERE id = r), 'o retorno de quem disse não ficou marcado';
    ASSERT (SELECT estado = 'descartada' FROM ml.mensagens WHERE id = q), 'o retorno da fila ficou';
    UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = r; ASSERT NOT ml.retorno_vale(r), 'o retorno valeria depois do não';
  END LOOP;
  -- O "não" que a pessoa desfez depois, e a pergunta com "não": não são sem interesse.
  r := pg_temp.venda('mudou'); PERFORM pg_temp.chega('mudou', 'Mudei de ideia, quero testar', 30); PERFORM pg_temp.chega('mudou', 'Não tenho interesse', 50);
  ASSERT (SELECT k2.estado <> 'sem_interesse' FROM ml.contatos k2 WHERE numero_hmac = pg_temp.h('mudou')), 'o não mais antigo venceu a mudança de ideia';
  -- A pergunta de 30 horas: o retorno sai do relógio, o da fila espera, nenhum caminho o marca de novo, e o recado do Jean o devolve.
  r := pg_temp.venda('espera'); SELECT contato_id INTO k FROM ml.relacoes WHERE id = r; ASSERT (SELECT retorno_em IS NOT NULL FROM ml.relacoes WHERE id = r), 'sem o retorno marcado';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, retorno) VALUES (k, pg_temp.h('espera'), 'saida', 'Um retorno inventado', 'texto', 'na_fila', true) RETURNING id INTO q;
  ASSERT (ml.liberar_envio(q)->>'liberar')::boolean, 'o retorno da fila não sairia nem antes: ' || ml.liberar_envio(q);
  PERFORM pg_temp.chega('espera', 'Quanto custa para dois médicos?', 30);
  ASSERT ml.liberar_envio(q)->>'motivo' = 'espera_o_jean', 'o retorno da fila sairia por cima da pergunta: ' || ml.liberar_envio(q);
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'retorno_velho' WHERE id = q;
  ASSERT (SELECT retorno_em IS NULL AND NOT retornos_parados FROM ml.relacoes WHERE id = r) AND ml.agendar_retorno(r) IS NULL, 'o retorno continuou marcado';
  UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = r; ASSERT NOT ml.retorno_vale(r), 'o retorno valeria com a pergunta esperando o Jean';
  UPDATE ml.mensagens SET enviada_em = enviada_em - interval '200 days' WHERE contato_id = k AND direcao = 'saida';
  UPDATE ml.perguntas_ao_jean SET dito_em = now() - interval '100 days', guardada_em = now() - interval '100 days' WHERE contato_id = k; PERFORM ml.perguntas_para_avisar();
  ASSERT NOT ml.retorno_vale(r), 'a limpeza dos 90 dias soltou o retorno';
  UPDATE ml.perguntas_ao_jean SET dito_em = now(), guardada_em = now() WHERE contato_id = k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, enviada_em) VALUES (k, pg_temp.h('espera'), l, 'saida', 'Um recado inventado', 'texto', 'enviada', now());
  ASSERT (SELECT retorno_em > now() FROM ml.relacoes WHERE id = r), 'o recado do Jean não devolveu o retorno';
  -- A data que o Jean marca depois do aviso vale.
  r := pg_temp.venda('data'); PERFORM pg_temp.chega('data', 'Quanto custa?', 30); UPDATE ml.relacoes SET retorno_marcado_em = now() + interval '3 days', retorno_marcado_no = now() WHERE id = r;
  ASSERT ml.agendar_retorno(r) = now() + interval '3 days', 'a data do Jean não valeu';
  -- Quem só um robô tinha atendido e escreveu de verdade, há 30 horas; e o que recebeu outra automática.
  r := pg_temp.venda('gente', true); SELECT contato_id INTO k FROM ml.relacoes WHERE id = r; ASSERT ml.so_robo_na_pessoa(k), 'o teste não tem o só robô';
  PERFORM pg_temp.chega('gente', 'Oi, aqui é a Ana, me explica como funciona?', 30);
  ASSERT NOT ml.so_robo_na_pessoa(k) AND (SELECT NOT retornos_parados AND parados_por_robo_em IS NULL AND retorno_em IS NULL FROM ml.relacoes WHERE id = r), 'continuou só robô, ou o retorno sairia antes do Jean';
  ASSERT EXISTS (SELECT 1 FROM ml.perguntas_ao_jean WHERE contato_id = k), 'o Jean não sabe de quem escreveu depois do robô';
  r := pg_temp.venda('robonao', true); SELECT contato_id INTO k FROM ml.relacoes WHERE id = r; PERFORM pg_temp.chega('robonao', 'Não temos interesse, obrigado', 30);
  ASSERT (SELECT estado = 'sem_interesse' FROM ml.contatos WHERE id = k) AND NOT ml.so_robo_na_pessoa(k) AND (SELECT retornos_parados AND parados_pelo_nao_em IS NOT NULL FROM ml.relacoes WHERE id = r), 'o não depois do robô';
  r := pg_temp.venda('robo2', true); SELECT contato_id INTO k FROM ml.relacoes WHERE id = r;
  UPDATE ml.mensagens SET enviada_em = now() - interval '30 hours 1 minute' WHERE contato_id = k AND direcao = 'saida';
  PERFORM pg_temp.chega('robo2', 'Olá! No momento não estamos disponíveis. Responderemos assim que possível.', 30);
  ASSERT ml.so_robo_na_pessoa(k) AND NOT EXISTS (SELECT 1 FROM ml.perguntas_ao_jean WHERE contato_id = k), 'a automática de novo contou como pessoa';
END $t$;

-- 9. A negação e o pedido, dos dois lados.
DO $t$
DECLARE x record;
BEGIN
  FOR x IN SELECT * FROM (VALUES
    (false, 'Não precisa apagar meu número'), (false, 'não precisa apagar meu número, pode me chamar depois'), (false, 'Oi! Não precisa tirar meu número da lista'),
    (false, 'Não, não precisa apagar meu número'), (false, 'nao precisa excluir meu contato, obrigado'), (false, 'não é pra apagar meu número'),
    (false, 'Por favor, não apague meu número'), (false, 'só não apague meu número'), (false, 'Não apaguem meus dados, quero saber mais do sistema'),
    (false, 'Não quero sair da lista, gostei da proposta'), (false, 'Não precisa me tirar da lista, me chama semana que vem'), (false, 'mas não tire meu número da lista'),
    (false, 'Não precisa mais apagar meu número, sem problemas'), (false, 'não há necessidade de remover meu contato'), (false, 'Não quero que apague meu número, quero conhecer'),
    (true, 'Não, apague meu número'), (true, 'não. tira meu número da lista'), (true, 'nao apague meu numero'), (true, 'nao quero sair'), (true, 'apague meu número.'),
    (true, 'não precisa apagar meu número, só não me chame mais'), (true, 'Não precisa apagar meu número, é só parar de mandar mensagem'), (true, 'nao, pode apagar meu numero'),
    (true, 'não precisa, apaga meu número'), (true, 'não precisa ligar, remove meu número'), (true, 'Não esquece de apagar meu número'), (true, 'não pode apagar meu número?'),
    (true, 'não precisa apagar meu número, me deixa em paz'), (true, 'não tenho interesse, tire meu número da lista'), (true, 'não deixe de tirar meu número da lista'),
    (true, 'não precisa apagar meu número. quero sair da lista'), (true, 'não quero, tire meu número'), (true, 'não precisa apagar meu número, apague meu cadastro'),
    (true, 'sair'), (true, 'pare'), (true, 'não me chame mais'), (true, 'não quero receber mensagens'), (true, 'me tira da lista'), (true, 'nunca mais me mande mensagem')) v(sai, frase)
  LOOP ASSERT (ml.conferir_entrada(x.frase)->>'sair')::boolean = x.sai, 'a frase "' || x.frase || '" deveria ' || CASE WHEN x.sai THEN 'valer' ELSE 'não valer' END || ' como pedido de saída'; END LOOP;
  PERFORM pg_temp.contato('nega', ml.missao_permanente('rxsync')); PERFORM pg_temp.chega('nega', 'Não precisa apagar meu número', 0);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = pg_temp.h('nega')), 'a negação bloqueou a pessoa';
END $t$;

-- 10. A prospecção: com a missão pausada, depois de tudo isto, nada mudou nela e nada dela sai.
DO $t$
DECLARE a record; f record;
BEGIN
  SELECT * INTO a FROM antes; SELECT * INTO f FROM frio;
  ASSERT a.lotes = (SELECT jsonb_agg(to_jsonb(l) ORDER BY l.id) FROM ml.lotes l WHERE l.missao_id NOT IN (SELECT m FROM venda)), 'um lote mudou';
  ASSERT a.missao = (SELECT to_jsonb(mi) FROM ml.missoes mi WHERE mi.id = f.m), 'a missão da prospecção mudou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.fila_para_enviar(50, '{}') q WHERE q.contato_id = f.k), 'a abertura da prospecção saiu';
  ASSERT (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = f.msg), 'a abertura da prospecção mudou';
END $t$;
ROLLBACK;
