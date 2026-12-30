-- Teste: o evento atrasado e o de quem já conversa com ela não abrem conversa (sql/114, DEC-315, trava 97). Dados inventados.
-- A pessoa numa missão do Jean da marca (em andamento ou pausada, pela marca do contato, pelo negócio da missão ou pelo
-- negócio da indicação) e a que trocou mensagem nos últimos 7 dias: o evento do site só junta a origem ao contato, sem
-- contato novo, sem missão permanente nova e sem vez. O evento com mais de 72 horas (pelo ocorrido_em ou pelo
-- recebimento) só entra no contato e na origem, sem vez e sem o aviso do lead. A pessoa nova, com o evento de agora,
-- segue como antes (a vez abre).
BEGIN;
DO $t$
DECLARE
  r jsonb; mpr bigint; msec bigint; k bigint; kn bigint; v bigint; n_perm bigint; menc bigint; kenc bigint;
  chave_rx text := encode(sha256(convert_to('chave-inventada-do-rxsync-117', 'UTF8')), 'hex');
  tel1 text := '5548988' || '117' || '001'; tel2 text := '5548988' || '117' || '002'; tel3 text := '5548988' || '117' || '003';
  tel4 text := '5548988' || '117' || '004'; tel5 text := '5548988' || '117' || '005'; tel6 text := '5548988' || '117' || '006';
  h1 text := encode(sha256('eventos117a'::bytea), 'hex'); h2 text := encode(sha256('eventos117b'::bytea), 'hex');
  h3 text := encode(sha256('eventos117c'::bytea), 'hex'); h4 text := encode(sha256('eventos117d'::bytea), 'hex');
  h5 text := encode(sha256('eventos117e'::bytea), 'hex'); h6 text := encode(sha256('eventos117f'::bytea), 'hex');
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  ha_73h text := to_char((now() - interval '73 hours') AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  todo_dia jsonb := '{"dias":[1,2,3,4,5,6,7]}';
  n integer;
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', chave_rx, '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = true WHERE marca = 'rxsync' AND nome <> 'rxsync.textos_fixos';
  -- A missão do Jean na marca (a prospecção do RXSync) com uma pessoa que já conversa com ela.
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, janela)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', true, todo_dia) RETURNING id INTO mpr;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (mpr, 'pessoa', 'Pessoa Inventada 117A', tel1, h1, 'indicacao_jean', 'Indicação inventada', 'Legítimo interesse (art. 7º, IX, da LGPD)', 'precisa_do_jean', true)
  RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, criada_em)
  VALUES (k, h1, 'saida', 'Uma abertura inventada.', 'enviada', now() - interval '2 days', now() - interval '2 days'),
         (k, h1, 'entrada', 'Uma resposta inventada.', 'recebida', NULL, now() - interval '2 days');

  -- 1. A ficha iniciada de quem está na missão do Jean: só a origem, no mesmo contato.
  r := ml.api_receber_evento(chave_rx, jsonb_build_object('versao', 1, 'evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000117001', 'tipo', 'ficha.iniciada',
         'ocorrido_em', agora, 'ref_externa', 'FICHA-117A', 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada 117A', 'telefone', tel1),
         'origem', jsonb_build_object('canal', 'ficha', 'pagina', '/cadastro')), 400, h1);
  ASSERT (r->>'codigo')::int = 202, 'o evento não entrou: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000117001') = 'ja_em_conversa',
    'a ficha de quem conversa: ' || (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000117001');
  ASSERT (SELECT count(*) FROM ml.contatos WHERE numero_hmac = h1) = 1, 'a ficha de quem conversa criou contato novo';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas r2 JOIN ml.contatos x ON x.id = r2.contato_id WHERE x.numero_hmac = h1), 'a ficha de quem conversa abriu vez';
  ASSERT EXISTS (SELECT 1 FROM ml.origens_do_contato WHERE contato_id = k AND evento = 'ficha.iniciada'), 'a origem não ficou no contato da missão';
  -- A vez também não abre direto (a trava fica na ml.abrir_retomada).
  ASSERT ml.abrir_retomada(k, 'formulario.enviado', now()) IS NULL, 'a abrir_retomada abriu a vez de quem conversa';

  -- 2. A missão pausada pelo Jean (o caso de 07/12): nem contato novo, nem missão permanente, nem vez.
  UPDATE ml.missoes SET estado = 'pausada' WHERE id = mpr;
  SELECT count(*) INTO n_perm FROM ml.missoes WHERE permanente;
  r := ml.api_receber_evento(chave_rx, jsonb_build_object('versao', 1, 'evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000117002', 'tipo', 'mini_teste.concluido',
         'ocorrido_em', agora, 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada 117A', 'telefone', tel1),
         'origem', jsonb_build_object('canal', 'mini_teste', 'pagina', '/teste')), 400, h1);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000117002') = 'ja_em_conversa',
    'o evento da missão pausada: ' || (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000117002');
  ASSERT (SELECT count(*) FROM ml.contatos WHERE numero_hmac = h1) = 1, 'a missão pausada ganhou contato novo';
  ASSERT (SELECT count(*) FROM ml.missoes WHERE permanente) = n_perm, 'a missão pausada abriu a missão permanente';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas r2 JOIN ml.contatos x ON x.id = r2.contato_id WHERE x.numero_hmac = h1), 'a missão pausada abriu vez';
  -- Sem mensagem nenhuma (a lista nova da prospecção), a missão do Jean basta.
  DELETE FROM ml.mensagens WHERE contato_id = k;
  ASSERT ml.em_conversa_na_marca('rxsync', h1), 'a missão do Jean sem mensagem não conta';
  ASSERT NOT ml.em_conversa_na_marca('avx', h1), 'a missão do RXSync contou na AVX';

  -- 3. A pessoa que o Jean indicou na secretária (a missão é do Jean, o negócio da indicação é o RXSync).
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, em_nome_de, aprovar_antes, janela)
  VALUES ('secretaria', 'em_andamento', 'teste', 'teste', 'o Jean', true, todo_dia) RETURNING id INTO msec;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, negocio_interesse)
  VALUES (msec, 'pessoa', 'Pessoa Inventada 117B', tel2, h2, 'indicacao_jean', 'Indicação inventada', 'Legítimo interesse (art. 7º, IX, da LGPD)', 'a_contatar', true, 'rxsync');
  r := ml.api_receber_evento(chave_rx, jsonb_build_object('versao', 1, 'evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000117003', 'tipo', 'formulario.enviado',
         'ocorrido_em', agora, 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada 117B', 'telefone', tel2),
         'origem', jsonb_build_object('canal', 'formulario', 'pagina', '/contato')), 400, h2);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000117003') = 'ja_em_conversa', 'a indicação do Jean abriu conversa';
  ASSERT (SELECT count(*) FROM ml.contatos WHERE numero_hmac = h2) = 1 AND NOT EXISTS (SELECT 1 FROM ml.retomadas r2 JOIN ml.contatos x ON x.id = r2.contato_id WHERE x.numero_hmac = h2),
    'a indicação do Jean ganhou contato novo ou vez';

  -- 4. O evento com mais de 72 horas pelo ocorrido_em: o contato e a origem entram; a vez e o aviso do lead, não.
  SELECT count(*) INTO n FROM ml.leads_novos;
  r := ml.api_receber_evento(chave_rx, jsonb_build_object('versao', 1, 'evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000117004', 'tipo', 'ficha.iniciada',
         'ocorrido_em', ha_73h, 'ref_externa', 'FICHA-117C', 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada 117C', 'telefone', tel3),
         'origem', jsonb_build_object('canal', 'ficha', 'pagina', '/cadastro')), 400, h3);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000117004') = 'evento_antigo',
    'o evento de 73 horas: ' || (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000117004');
  SELECT id INTO kn FROM ml.contatos WHERE numero_hmac = h3;
  ASSERT kn IS NOT NULL AND EXISTS (SELECT 1 FROM ml.origens_do_contato WHERE contato_id = kn), 'o evento antigo não entrou no contato e na origem';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = kn), 'o evento de 73 horas abriu a vez';
  ASSERT (SELECT count(*) FROM ml.leads_novos) = n, 'o evento de 73 horas foi ao aviso do lead';
  ASSERT ml.abrir_retomada(kn, 'ficha.iniciada', now() - interval '73 hours') IS NULL, 'a abrir_retomada abriu o evento de 73 horas';
  -- O chat antigo também não abre.
  r := ml.api_receber_evento(chave_rx, jsonb_build_object('versao', 1, 'evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000117005', 'tipo', 'chat.iniciado',
         'ocorrido_em', ha_73h, 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada 117D', 'telefone', tel4),
         'origem', jsonb_build_object('canal', 'chat', 'pagina', '/'), 'dados', jsonb_build_object('duvida', 'Uma dúvida inventada.')), 400, h4);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000117005') = 'evento_antigo', 'o chat antigo';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas r2 JOIN ml.contatos x ON x.id = r2.contato_id WHERE x.numero_hmac = h4), 'o chat antigo abriu a vez';

  -- 5. O evento de agora que ficou na fila mais de 72 horas (o recebimento antigo): também só a origem.
  r := ml.api_receber_evento(chave_rx, jsonb_build_object('versao', 1, 'evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000117006', 'tipo', 'formulario.enviado',
         'ocorrido_em', agora, 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada 117E', 'telefone', tel5),
         'origem', jsonb_build_object('canal', 'formulario', 'pagina', '/contato')), 400, h5);
  UPDATE ml.api_eventos SET recebido_em = now() - interval '4 days' WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000117006';
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000117006') = 'evento_antigo',
    'o evento recebido há 4 dias: ' || (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000117006');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas r2 JOIN ml.contatos x ON x.id = r2.contato_id WHERE x.numero_hmac = h5), 'o evento recebido há 4 dias abriu a vez';

  -- 6. A pessoa nova, com o evento de agora, segue como antes: a vez abre. E a mensagem dos últimos 7 dias, depois,
  -- segura a próxima entrada.
  r := ml.api_receber_evento(chave_rx, jsonb_build_object('versao', 1, 'evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000117007', 'tipo', 'formulario.enviado',
         'ocorrido_em', agora, 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada 117F', 'telefone', tel6),
         'origem', jsonb_build_object('canal', 'formulario', 'pagina', '/contato')), 400, h6);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000117007') = 'retomada_aberta',
    'a pessoa nova: ' || (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000117007');
  SELECT id INTO kn FROM ml.contatos WHERE numero_hmac = h6;
  UPDATE ml.retomadas SET estado = 'fim', motivo = 'respondeu', acabou_em = now() WHERE contato_id = kn;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (kn, h6, 'entrada', 'Uma resposta inventada.', 'recebida');
  r := ml.api_receber_evento(chave_rx, jsonb_build_object('versao', 1, 'evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000117008', 'tipo', 'ficha.iniciada',
         'ocorrido_em', agora, 'pessoa', jsonb_build_object('nome', 'Pessoa Inventada 117F', 'telefone', tel6),
         'origem', jsonb_build_object('canal', 'ficha', 'pagina', '/cadastro')), 400, h6);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000117008') = 'ja_em_conversa', 'a conversa dos últimos 7 dias abriu vez nova';
  ASSERT (SELECT count(*) FROM ml.retomadas WHERE contato_id = kn) = 1, 'duas vezes para quem conversa';
  -- Passados os 7 dias sem mensagem, a entrada nova volta a abrir a vez.
  UPDATE ml.mensagens SET criada_em = now() - interval '8 days' WHERE contato_id = kn;
  ASSERT NOT ml.em_conversa_na_marca('rxsync', h6), 'a conversa de 8 dias ainda conta';

  -- 7. Quem conversou ontem numa prospecção da marca já encerrada: o evento só junta a origem ao contato dessa conversa,
  -- sem contato novo e sem missão permanente nova.
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, janela)
  VALUES ('prospeccao', 'rxsync', 'encerrada', 'teste encerrada', 'teste', 'a RXSync', true, todo_dia) RETURNING id INTO menc;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (menc, 'empresa', 'Empresa Inventada 117G', '5548988' || '117' || '007', encode(sha256('eventos117g'::bytea), 'hex'), 'pesquisa', 'Busca inventada', 'Legítimo interesse (art. 7º, IX, da LGPD)', 'respondeu', false)
  RETURNING id INTO kenc;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (kenc, encode(sha256('eventos117g'::bytea), 'hex'), 'entrada', 'Uma resposta inventada de ontem.', 'recebida', now() - interval '1 day');
  SELECT count(*) INTO n_perm FROM ml.missoes WHERE permanente;
  SELECT count(*) INTO n FROM ml.contatos;
  r := ml.api_receber_evento(chave_rx, jsonb_build_object('versao', 1, 'evento_id', '5c7e1c2a-9d1f-4c55-8c1e-000000117009', 'tipo', 'ficha.iniciada',
         'ocorrido_em', agora, 'pessoa', jsonb_build_object('nome', 'Empresa Inventada 117G', 'telefone', '5548988' || '117' || '007'),
         'origem', jsonb_build_object('canal', 'ficha', 'pagina', '/cadastro')), 400, encode(sha256('eventos117g'::bytea), 'hex'));
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000117009') = 'ja_em_conversa',
    'a conversa de ontem na missão encerrada: ' || (SELECT motivo FROM ml.api_eventos WHERE evento_id = '5c7e1c2a-9d1f-4c55-8c1e-000000117009');
  ASSERT (SELECT count(*) FROM ml.contatos) = n, 'a conversa de ontem na missão encerrada ganhou contato novo';
  ASSERT (SELECT count(*) FROM ml.missoes WHERE permanente) = n_perm, 'a conversa de ontem na missão encerrada abriu a missão permanente';
  ASSERT EXISTS (SELECT 1 FROM ml.origens_do_contato WHERE contato_id = kenc AND evento = 'ficha.iniciada'), 'a origem não ficou no contato da conversa';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas WHERE contato_id = kenc), 'a conversa de ontem abriu a vez';
END
$t$;
ROLLBACK;
