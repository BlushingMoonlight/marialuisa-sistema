-- Teste: o evento que chega atrasado não abre outra conversa (sql/262, DEC-513, trava 97). Dados inventados.
-- O caso de 21/12/2026: o chat e o mini teste ficaram na fila da RXSync, o Jean abriu a missão à mão, e os eventos
-- chegaram depois: nada sai, com a abertura já enviada ou ainda na fila. O chat de quem ninguém procurou segue. A
-- implantação parada não abre com conversa depois dela, também por outro número da mesma pessoa. O cadastro parado não
-- escreve a quem concluiu por outro número, nas duas ordens de chegada.
BEGIN;
CREATE FUNCTION pg_temp.manda(p_n int, p_tipo text, p_quando interval, p_sufixo text, p_nome text, p_ref text, p_email text)
RETURNS text LANGUAGE plpgsql AS $f$
DECLARE r jsonb; v uuid := ('5c7e1c2a-9d1f-4c55-8c1e-' || lpad(p_n::text, 12, '0'))::uuid;
BEGIN
  r := ml.api_receber_evento(encode(sha256(convert_to('chave-inventada-do-rxsync-262', 'UTF8')), 'hex'),
    jsonb_build_object('versao', 1, 'evento_id', v, 'tipo', p_tipo, 'ref_externa', p_ref,
      'ocorrido_em', to_char((now() - p_quando) AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
      'pessoa', jsonb_build_object('nome', p_nome, 'telefone', '5548988' || '262' || p_sufixo, 'email', p_email),
      'origem', jsonb_build_object('canal', CASE WHEN p_tipo = 'onboarding.parado' THEN 'cliente' ELSE 'chat' END),
      'consentimento', '{"whatsapp": true}'::jsonb || CASE WHEN p_tipo = 'chat.iniciado' THEN '{"base_legal": "pedido_do_titular"}' ELSE '{}' END::jsonb,
      'dados', '{"duvida": "Uma dúvida inventada?", "etapa": "Em implantação", "dias_parado": 3}'::jsonb), 500,
    encode(sha256(convert_to('evento262' || p_sufixo, 'UTF8')), 'hex'));
  ASSERT r->>'codigo' = '202' AND (r->'corpo'->>'recebido')::boolean, 'o evento não entrou: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
  RETURN (SELECT motivo FROM ml.api_eventos WHERE evento_id = v);
END $f$;
CREATE FUNCTION pg_temp.vezes(p_sufixo text) RETURNS bigint LANGUAGE sql AS $f$
  SELECT count(*) FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id
  WHERE k.numero_hmac = encode(sha256(convert_to('evento262' || p_sufixo, 'UTF8')), 'hex') AND r.estado IN ('esperando', 'ativa') $f$;
CREATE FUNCTION pg_temp.missao(p_sufixo text, p_nome text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE r jsonb;
BEGIN
  r := ml.comando_criar_missao(
    jsonb_build_object('papel', 'prospeccao', 'negocio', 'rxsync', 'objetivo', 'teste', 'publico', 'teste', 'em_nome_de', 'a RXSync',
      'aprovar_antes', false, 'janela', '{"dias": [1, 2, 3, 4, 5, 6, 7]}'::jsonb, 'roteiro', '{"nicho": "clínicas inventadas"}'::jsonb),
    jsonb_build_array(jsonb_build_object('tipo', 'pessoa', 'nome', p_nome, 'numero', '5548988' || '262' || p_sufixo,
      'numero_hmac', encode(sha256(convert_to('evento262' || p_sufixo, 'UTF8')), 'hex'), 'origem', 'pedido_demonstracao',
      'origem_detalhe', 'pediu no chat do site', 'base_legal', 'pedido do titular')),
    'Oi, aqui é a Maria, da RXSync. Vi a sua pergunta no chat do site.');
  RETURN (SELECT k.id FROM ml.contatos k WHERE k.missao_id = (r->>'missao_id')::bigint);
END $f$;
DO $t$
DECLARE k bigint; v text;
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo)
  VALUES ('rxsync', encode(sha256(convert_to('chave-inventada-do-rxsync-262', 'UTF8')), 'hex'), '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = true WHERE marca = 'rxsync' AND nome <> 'rxsync.textos_fixos';
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('negocio_rxsync', 'MANUAL INVENTADO', repeat('a', 40)),
    ('vendas', 'MANUAL INVENTADO', repeat('a', 40)), ('clientes_rxsync', 'MANUAL INVENTADO', repeat('a', 40)) ON CONFLICT DO NOTHING;

  -- 1. A abertura do Jean ainda na fila, e os três eventos de 17 horas atrás.
  k := pg_temp.missao('001', 'Pessoa Inventada Um');
  ASSERT k IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila'), 'a missão de teste não nasceu';
  v := pg_temp.manda(1, 'chat.iniciado', '17 hours', '001', 'Pessoa Inventada Um', 'CHAT-2621', NULL);
  ASSERT pg_temp.vezes('001') = 0 AND v = 'ja_em_conversa', 'o chat atrasado abriu a vez: ' || v;
  ASSERT EXISTS (SELECT 1 FROM ml.notas_pessoa n JOIN ml.contatos x ON x.pessoa_id = n.pessoa_id
                 WHERE x.id = k AND n.texto = 'Perguntou no chat do site: “Uma dúvida inventada?”'), 'a dúvida não ficou no contato';
  ASSERT (SELECT count(*) FROM ml.leads_novos WHERE entrada = 'chat' AND frase LIKE 'Uma dúvida%') = 1, 'o aviso do lead ao Jean não ficou na fila';
  -- 2. A abertura já enviada: também não, nem na lista do 93 nem na do 61.
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = k;
  PERFORM pg_temp.manda(2, 'chat.iniciado', '17 hours', '001', 'Pessoa Inventada Um', 'CHAT-2622', NULL);
  ASSERT pg_temp.manda(3, 'mini_teste.concluido', '11 hours', '001', 'Pessoa Inventada Um', 'MT-2623', NULL) = 'ja_em_conversa', 'o mini teste atrasado';
  PERFORM pg_temp.manda(4, 'onboarding.parado', '19 hours', '001', 'Pessoa Inventada Um', 'CLI-2621', NULL);
  ASSERT pg_temp.vezes('001') = 0, 'um evento atrasado abriu a vez de quem já foi procurado';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(5)) AND NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(5)), 'algo sairia a quem já foi procurado';
  ASSERT (SELECT count(*) FROM ml.contatos WHERE numero_hmac = encode(sha256('evento262001'), 'hex')) = 1, 'o evento criou contato novo';
  ASSERT (SELECT count(*) FROM ml.origens_do_contato WHERE contato_id = k AND evento = 'chat.iniciado') = 2, 'a origem não ficou no contato';

  -- 3. O chat atrasado de quem ninguém procurou segue tendo a resposta; a mensagem de antes do evento não segura.
  PERFORM pg_temp.manda(5, 'chat.iniciado', '17 hours', '002', 'Pessoa Inventada Dois', 'CHAT-2625', NULL);
  ASSERT pg_temp.vezes('002') = 1, 'o chat de quem ninguém procurou não abriu';
  -- A conversa que já existia antes: o chat de agora tem a resposta; o de mais de 1 hora, não.
  k := pg_temp.missao('003', 'Pessoa Inventada Três');
  UPDATE ml.missoes SET criada_em = now() - interval '2 days' WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k);
  UPDATE ml.mensagens SET estado = 'enviada', criada_em = now() - interval '2 days', enviada_em = now() - interval '2 days' WHERE contato_id = k;
  PERFORM pg_temp.manda(20, 'chat.iniciado', '17 hours', '003', 'Pessoa Inventada Três', 'CHAT-2620', NULL);
  ASSERT pg_temp.vezes('003') = 0, 'o chat atrasado escreveu a quem está numa missão aberta';
  PERFORM pg_temp.manda(6, 'chat.iniciado', '1 minute', '003', 'Pessoa Inventada Três', 'CHAT-2626', NULL);
  ASSERT pg_temp.vezes('003') = 1, 'o chat de agora ficou sem resposta';

  -- 3b. A missão antiga encerrada, a nova aberta para o mesmo número: nada sai.
  k := pg_temp.missao('021', 'Pessoa Inventada Vinte');
  UPDATE ml.mensagens SET estado = 'descartada' WHERE contato_id = k;
  UPDATE ml.missoes SET estado = 'encerrada', encerrada_em = now() WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k);
  UPDATE ml.contatos SET ativo = false WHERE id = k;
  k := pg_temp.missao('021', 'Pessoa Inventada Vinte');
  ASSERT k IS NOT NULL, 'a segunda missão não nasceu';
  PERFORM pg_temp.manda(21, 'chat.iniciado', '17 hours', '021', 'Pessoa Inventada Vinte', 'CHAT-2631', NULL);
  PERFORM pg_temp.manda(22, 'mini_teste.concluido', '11 hours', '021', 'Pessoa Inventada Vinte', 'MT-2632', NULL);
  ASSERT pg_temp.vezes('021') = 0, 'a missão nova aberta não segurou o evento atrasado';
  -- Só a missão encerrada, com a mensagem já enviada depois do evento: também nada, mesmo sem contato aberto.
  k := pg_temp.missao('022', 'Pessoa Inventada Vinte e Dois');
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = k;
  UPDATE ml.missoes SET estado = 'encerrada', encerrada_em = now() WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k);
  UPDATE ml.contatos SET ativo = false WHERE id = k;
  PERFORM pg_temp.manda(23, 'chat.iniciado', '17 hours', '022', 'Pessoa Inventada Vinte e Dois', 'CHAT-2633', NULL);
  PERFORM pg_temp.manda(24, 'mini_teste.concluido', '11 hours', '022', 'Pessoa Inventada Vinte e Dois', 'MT-2634', NULL);
  ASSERT pg_temp.vezes('022') = 0, 'a missão encerrada com mensagem enviada não segurou o evento atrasado';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.chats_a_fazer(5) c JOIN ml.retomadas r ON r.id = c.retomada_id JOIN ml.contatos x ON x.id = r.contato_id
                     WHERE x.numero_hmac IN (encode(sha256('evento262021'), 'hex'), encode(sha256('evento262022'), 'hex'))), 'uma segunda abertura sairia';

  -- 4. A implantação parada: sem conversa depois, abre; com conversa por outro número da mesma pessoa, não.
  PERFORM pg_temp.manda(7, 'onboarding.parado', '19 hours', '004', 'Pessoa Inventada Quatro', 'CLI-2624', NULL);
  ASSERT pg_temp.vezes('004') = 1, 'a implantação parada de quem ninguém procurou não abriu';
  k := pg_temp.missao('005', 'Pessoa Inventada Cinco');
  PERFORM pg_temp.manda(8, 'onboarding.parado', '19 hours', '006', 'pessoa  inventada cinco', 'CLI-2626', NULL);
  ASSERT pg_temp.vezes('006') = 0, 'a implantação parada escreveu ao outro número de quem já foi procurado';

  -- 5. Quem concluiu por um número não recebe o cadastro parado no outro: a ficha.iniciada que chega depois...
  PERFORM pg_temp.manda(10, 'ficha.concluida', '2 hours', '008', 'Pessoa Inventada Oito', 'CLI-2628', 'oito262@exemplo.com');
  PERFORM pg_temp.manda(11, 'ficha.iniciada', '3 hours', '009', 'Oito', 'CLI-2629', 'oito262@exemplo.com');
  ASSERT pg_temp.vezes('008') = 1 AND pg_temp.vezes('009') = 0, 'o cadastro parado abriu para quem já concluiu';
  -- ... e a que esperava quando a concluída chegou.
  PERFORM pg_temp.manda(12, 'ficha.iniciada', '20 minutes', '010', 'Dez', 'CLI-2630', 'dez262@exemplo.com');
  ASSERT pg_temp.vezes('010') = 1, 'o cadastro parado de verdade não abriu';
  PERFORM pg_temp.manda(13, 'ficha.concluida', '1 minute', '011', 'Dez', 'CLI-2631', 'dez262@exemplo.com');
  ASSERT pg_temp.vezes('010') = 0 AND pg_temp.vezes('011') = 1, 'o cadastro parado continuou depois de a pessoa concluir por outro número';
END $t$;
-- 6. A fila já montada às 8h não muda com os três eventos: as mesmas mensagens, no mesmo estado e com o mesmo motivo, e
-- nenhuma é descartada na hora de sair (o so_responder, trava 95). O lead do chat numa missão nova do Jean; a cliente
-- com dois números do mesmo cadastro, a mensagem num deles; e três contatos que não têm nada com os eventos.
CREATE TEMP TABLE antes262 AS SELECT NULL::bigint AS id, NULL::jsonb AS m, NULL::jsonb AS r, NULL::jsonb AS lib WHERE false;
CREATE FUNCTION pg_temp.foto() RETURNS TABLE (id bigint, m jsonb, r jsonb, lib jsonb) LANGUAGE plpgsql AS $f$
DECLARE x record;
BEGIN
  FOR x IN SELECT mm.* FROM ml.mensagens mm WHERE mm.numero_hmac IN (SELECT encode(sha256(convert_to('evento262' || s, 'UTF8')), 'hex')
      FROM unnest(ARRAY['140', '123', '124', '063', '064', '077']) s) ORDER BY mm.id LOOP
    id := x.id; m := to_jsonb(x); lib := NULL;
    SELECT jsonb_build_object('retorno_em', rl.retorno_em, 'retornos_feitos', rl.retornos_feitos, 'base', rl.retorno_base_em) INTO r
    FROM ml.relacoes rl WHERE rl.contato_id = x.contato_id LIMIT 1;
    RETURN NEXT;
  END LOOP;
END $f$;
DO $t$
DECLARE s text; k bigint; x record; n int; perm bigint := ml.missao_permanente('rxsync');
BEGIN
  UPDATE ml.missoes SET janela = '{"dias": [1, 2, 3, 4, 5, 6, 7]}' WHERE id = perm;
  k := pg_temp.missao('140', 'Lead Inventada do Chat');
  -- A cliente: os dois contatos na missão permanente, do mesmo cadastro, com a retomada do Jean na fila só no 123.
  FOREACH s IN ARRAY ARRAY['123', '124', '063', '064', '077'] LOOP
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio, ref_externa)
    VALUES (perm, 'pessoa', 'Cliente ' || CASE WHEN s IN ('123', '124') THEN 'A' ELSE s END, '5548988' || '262' || s, encode(sha256(convert_to('evento262' || s, 'UTF8')), 'hex'),
            'site', 'teste', 'consentimento', 'respondeu', true, 'rxsync', 2, CASE WHEN s IN ('123', '124') THEN 'CLI-26299' ELSE 'CLI-262' || s END) RETURNING id INTO k;
    CONTINUE WHEN s = '124';
    ASSERT (ml.comando_criar_missao(jsonb_build_object('origem', perm::text, 'tipo_lote', 'retomada'), jsonb_build_array(jsonb_build_object('contato_id', k)),
      'Uma retomada inventada para o contato ' || s)->>'ok')::boolean, 'a retomada do ' || s;
  END LOOP;
  INSERT INTO antes262 SELECT * FROM pg_temp.foto();
  ASSERT (SELECT count(*) FROM antes262 WHERE m->>'estado' = 'na_fila') = 5, 'a fila de teste: ' || (SELECT string_agg(m->>'estado', ',') FROM antes262);
  RAISE NOTICE 'motivos: % % %', pg_temp.manda(30, 'onboarding.parado', '17 hours', '124', 'Cliente A', 'CLI-26299', NULL),
    pg_temp.manda(31, 'chat.iniciado', '15 hours', '140', 'Lead Inventada do Chat', 'CHAT-26231', NULL),
    pg_temp.manda(32, 'mini_teste.concluido', '9 hours', '140', NULL, 'MT-26232', NULL);
  FOR x IN SELECT a.id, a.m AS am, d.m AS dm, a.r AS ar, d.r AS dr FROM antes262 a FULL JOIN pg_temp.foto() d ON d.id = a.id LOOP
    ASSERT x.am IS NOT DISTINCT FROM x.dm, 'a mensagem mudou: ' || COALESCE(x.am::text, 'nova') || ' / ' || COALESCE(x.dm::text, 'sumiu');
    ASSERT x.ar IS NOT DISTINCT FROM x.dr, 'o retorno mudou: ' || COALESCE(x.ar::text, 'nada') || ' / ' || COALESCE(x.dr::text, 'nada');
  END LOOP;
  ASSERT pg_temp.vezes('140') + pg_temp.vezes('123') + pg_temp.vezes('124') = 0, 'um evento abriu vez';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE so_responder AND numero_hmac = encode(sha256('evento262140'), 'hex')), 'o chat marcou o lead como só responder';
  ASSERT (SELECT count(*) FROM ml.contatos WHERE numero_hmac = encode(sha256('evento262140'), 'hex')) = 1, 'o evento criou outro contato do lead';
  -- Na hora de sair, todas são liberadas.
  FOR x IN SELECT a.id FROM antes262 a LOOP
    ASSERT ml.liberar_envio(x.id)->>'motivo' IS DISTINCT FROM 'so_responder', 'a mensagem foi descartada';
    ASSERT (SELECT estado FROM ml.mensagens WHERE id = x.id) = 'na_fila', 'a mensagem saiu da fila: ' || (SELECT motivo FROM ml.mensagens WHERE id = x.id);
  END LOOP;
END $t$;
-- 7. O aviso do lead ao Jean diz a verdade: a chave ja_em_conversa vai ao 30 só quando nenhuma abertura sai.
CREATE FUNCTION pg_temp.avisos() RETURNS jsonb LANGUAGE sql AS $f$
  SELECT COALESCE(jsonb_object_agg(CASE WHEN d ? 'resumo' THEN 'resumo' ELSE d->>'nome' END, d), '{}')
  FROM (SELECT (x->>'detalhe')::jsonb AS d FROM jsonb_array_elements(ml.leads_para_avisar()) x) y $f$;
CREATE FUNCTION pg_temp.recebe(p_n int, p_tipo text, p_quando interval, p_sufixo text, p_nome text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE r jsonb;
BEGIN
  r := ml.api_receber_evento(encode(sha256(convert_to('chave-inventada-do-rxsync-262', 'UTF8')), 'hex'),
    jsonb_build_object('versao', 1, 'evento_id', '5c7e1c2a-9d1f-4c55-8c1e-' || lpad(p_n::text, 12, '0'), 'tipo', p_tipo,
      'ocorrido_em', to_char((now() - p_quando) AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
      'pessoa', jsonb_build_object('nome', p_nome, 'telefone', '5548988' || '262' || p_sufixo),
      'origem', '{"canal": "chat"}'::jsonb, 'consentimento', '{"whatsapp": true}'::jsonb), 500,
    encode(sha256(convert_to('evento262' || p_sufixo, 'UTF8')), 'hex'));
  ASSERT r->>'codigo' = '202', 'o evento não entrou: ' || r::text;
END $f$;
DO $t$
DECLARE a jsonb; k bigint; k2 bigint; i int;
BEGIN
  DELETE FROM ml.leads_novos; DELETE FROM ml.api_eventos;  -- só os dados inventados deste teste
  k := pg_temp.missao('201', 'Alfa Inventada');
  PERFORM pg_temp.manda(40, 'chat.iniciado', '17 hours', '201', 'Alfa', 'CHAT-26240', NULL);
  k := pg_temp.missao('202', 'Beta Inventada');
  PERFORM pg_temp.manda(41, 'mini_teste.concluido', '11 hours', '202', 'Beta', 'MT-26241', NULL);
  PERFORM pg_temp.manda(42, 'chat.iniciado', '17 hours', '203', 'Gama', 'CHAT-26242', NULL);
  PERFORM pg_temp.manda(43, 'mini_teste.concluido', '1 minute', '204', 'Delta', 'MT-26243', NULL);
  -- O chat atrasado de quem está em conversa e, antes do aviso, o chat de agora, que tem a resposta: a marca sai.
  k := pg_temp.missao('205', 'Épsilon Inventada');
  UPDATE ml.missoes SET criada_em = now() - interval '2 days' WHERE id = (SELECT missao_id FROM ml.contatos WHERE id = k);
  UPDATE ml.mensagens SET estado = 'enviada', criada_em = now() - interval '2 days', enviada_em = now() - interval '2 days' WHERE contato_id = k;
  PERFORM pg_temp.manda(44, 'chat.iniciado', '17 hours', '205', 'Épsilon', 'CHAT-26244', NULL);
  ASSERT (SELECT ja_em_conversa FROM ml.leads_novos WHERE nome = 'Épsilon'), 'o lead em conversa ficou sem a marca';
  PERFORM pg_temp.manda(45, 'chat.iniciado', '1 minute', '205', 'Épsilon', 'CHAT-26245', NULL);
  -- A implantação parada não é lead: sem vez e sem aviso nenhum.
  k := pg_temp.missao('206', 'Zeta Inventada');
  PERFORM pg_temp.manda(46, 'onboarding.parado', '19 hours', '206', 'Zeta', 'CLI-26246', NULL);
  ASSERT pg_temp.vezes('206') = 0 AND NOT EXISTS (SELECT 1 FROM ml.leads_novos WHERE nome = 'Zeta'), 'a implantação parada virou aviso de lead';
  -- O evento que chegou depois da rodada dos eventos: o aviso sai antes de ele ser trabalhado, e já diz a verdade.
  k := pg_temp.missao('207', 'Eta Inventada');
  PERFORM pg_temp.recebe(47, 'chat.iniciado', '17 hours', '207', 'Eta');
  k := pg_temp.missao('208', 'Teta Inventada');
  PERFORM pg_temp.recebe(48, 'chat.iniciado', '1 minute', '208', 'Teta');
  a := pg_temp.avisos();
  ASSERT (SELECT count(*) FROM jsonb_object_keys(a)) = 7, 'os avisos: ' || a::text;
  ASSERT (SELECT bool_and((a->n->>'ela_chama')::boolean) FROM unnest(ARRAY['Alfa', 'Beta', 'Gama', 'Delta', 'Épsilon', 'Eta', 'Teta']) n), 'o ela_chama mudou: ' || a::text;
  ASSERT (SELECT bool_and((a->n->>'ja_em_conversa')::boolean IS TRUE) FROM unnest(ARRAY['Alfa', 'Beta', 'Eta']) n), 'faltou o ja_em_conversa: ' || a::text;
  ASSERT NOT EXISTS (SELECT 1 FROM unnest(ARRAY['Gama', 'Delta', 'Épsilon', 'Teta']) n WHERE a->n ? 'ja_em_conversa'), 'o ja_em_conversa em quem ela chama: ' || a::text;
  ASSERT a->'Delta' ? 'vez', 'a vez saiu do aviso: ' || a::text;

  -- O resumo de muitos leads: quem já está em conversa sai do "chama" e conta à parte.
  DELETE FROM ml.leads_novos; DELETE FROM ml.api_eventos;
  FOR i IN 301..310 LOOP PERFORM pg_temp.recebe(i, 'chat.iniciado', '1 minute', i::text, 'Lead'); END LOOP;
  k := pg_temp.missao('311', 'Iota Inventada');
  PERFORM pg_temp.manda(311, 'chat.iniciado', '17 hours', '311', 'Iota', 'CHAT-26311', NULL);
  PERFORM pg_temp.manda(312, 'chat.iniciado', '1 minute', '312', 'Capa', 'CHAT-26312', NULL);
  a := pg_temp.avisos()->'resumo';
  ASSERT (a->>'n')::int = 2 AND (a->>'chama')::int = 1 AND (a->>'em_conversa')::int = 1, 'o resumo: ' || COALESCE(a::text, 'nada');

  -- 8. Mais de 1 hora de atraso e a conversa (de antes do evento) por outro número do mesmo cadastro: nada abre. O chat de
  -- agora e o de outro cadastro seguem.
  k := pg_temp.missao('401', 'Lambda Inventada'); k2 := pg_temp.missao('404', 'Mi Inventada');
  UPDATE ml.missoes SET criada_em = now() - interval '2 days' WHERE id IN (SELECT missao_id FROM ml.contatos WHERE id IN (k, k2));
  UPDATE ml.mensagens SET estado = 'enviada', criada_em = now() - interval '2 days', enviada_em = now() - interval '2 days' WHERE contato_id IN (k, k2);
  UPDATE ml.contatos SET email = 'lambda262@exemplo.com' WHERE id = k;
  UPDATE ml.contatos SET ref_externa = 'CLI-26404' WHERE id = k2;
  ASSERT pg_temp.manda(401, 'chat.iniciado', '17 hours', '402', 'Outra', 'CHAT-26401', 'Lambda262@exemplo.com') = 'ja_em_conversa', 'o motivo do outro número';
  PERFORM pg_temp.manda(402, 'onboarding.parado', '19 hours', '405', 'Outra Pessoa', 'CLI-26404', NULL);
  ASSERT pg_temp.vezes('402') + pg_temp.vezes('405') = 0, 'o evento atrasado abriu para o outro número do mesmo cadastro';
  ASSERT (SELECT bool_and(ja_em_conversa) FROM ml.leads_novos WHERE nome = 'Outra'), 'o aviso do outro número diria que ela vai falar';
  PERFORM pg_temp.manda(403, 'chat.iniciado', '17 hours', '406', 'Livre', 'CHAT-26403', 'livre262@exemplo.com');
  PERFORM pg_temp.manda(404, 'chat.iniciado', '1 minute', '402', 'Outra', 'CHAT-26405', 'lambda262@exemplo.com');
  ASSERT pg_temp.vezes('406') = 1 AND pg_temp.vezes('402') = 1, 'o chat de outro cadastro ou o de agora ficou sem resposta';
END $t$;
ROLLBACK;
