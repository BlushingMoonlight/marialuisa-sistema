-- Teste: o pós-venda da RXSync (sql/302; DEC-555; travas 84 e 85). Desligado, só o id e o tipo do evento; o texto da cobrança como está
-- escrito no conhecimento da RXSync, só com "aprovado: sim"; o dia útil seguinte ao do e-mail de atraso, e nunca no 5º; uma por
-- cobrança; a paga, a sem confirmação, a segurada, a de quem pediu para parar e a que tem o Jean na conversa não saem, antes de
-- escrever e na fila; a retenção é uma pergunta, sem oferta, e nunca a quem apagou a conta no teste. Dados inventados.
BEGIN;
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT COALESCE(to_char(p_dia, 'MM-DD') IN ('12-24', '12-25', '12-31', '01-01'), false) $$;
CREATE FUNCTION ml.now() RETURNS timestamptz LANGUAGE sql STABLE AS $$ SELECT current_setting('teste.agora')::timestamptz $$;
ALTER TABLE ml.api_eventos ALTER recebido_em SET DEFAULT ml.now();
ALTER TABLE ml.mensagens ALTER criada_em SET DEFAULT ml.now();
CREATE FUNCTION pg_temp.em(p timestamptz) RETURNS void LANGUAGE sql AS $f$ SELECT set_config('teste.agora', p::text, true) $f$;
CREATE FUNCTION pg_temp.h(n integer) RETURNS text LANGUAGE sql AS $f$ SELECT encode(sha256(convert_to('t302-' || n, 'UTF8')), 'hex') $f$;
-- O evento da clínica n, pela API; devolve o que o banco fez com ele.
CREATE FUNCTION pg_temp.evento(n integer, p_tipo text, p_dados jsonb) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_id uuid := gen_random_uuid(); r jsonb;
BEGIN
  r := ml.api_receber_evento(encode(sha256(convert_to('chave-302', 'UTF8')), 'hex'), jsonb_build_object('versao', 1, 'evento_id', v_id, 'tipo', p_tipo,
    'ocorrido_em', to_char(ml.now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'ref_externa', 'CLI-3020' || n,
    'pessoa', jsonb_build_object('nome', 'Marina Inventada', 'telefone', '551193456' || (7000 + n)), 'empresa', jsonb_build_object('nome', 'Clínica Inventada'),
    'origem', jsonb_build_object('canal', 'cliente'), 'dados', p_dados), 400, pg_temp.h(n));
  ASSERT r->'codigo' = '202', 'a API: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
  RETURN (SELECT COALESCE(motivo, estado) FROM ml.api_eventos WHERE evento_id = v_id);
END
$f$;
CREATE FUNCTION pg_temp.cobranca(p_link text) RETURNS jsonb LANGUAGE sql AS $f$ SELECT jsonb_build_object('dias', 5, 'vencimento', '2027-03-05', 'link_pagamento', p_link) $f$;
CREATE FUNCTION pg_temp.k(n integer) RETURNS bigint LANGUAGE sql AS $f$ SELECT id FROM ml.contatos WHERE numero_hmac = pg_temp.h(n) $f$;
CREATE FUNCTION pg_temp.vez(n integer) RETURNS ml.retomadas LANGUAGE sql AS $f$ SELECT r FROM ml.retomadas r WHERE r.contato_id = pg_temp.k(n) ORDER BY r.id DESC LIMIT 1 $f$;
-- O que a RXSync respondeu agora.
CREATE FUNCTION pg_temp.situacao(n integer, p_sit text, p_em_dia boolean) RETURNS void LANGUAGE sql AS $f$
  INSERT INTO ml.situacoes_rxsync (contato_id, pedida_em, consultada_em, situacao, em_dia) VALUES (pg_temp.k(n), ml.now(), ml.now(), p_sit, p_em_dia)
  ON CONFLICT (contato_id) DO UPDATE SET pedida_em = ml.now(), consultada_em = ml.now(), situacao = p_sit, em_dia = p_em_dia $f$;
-- A rodada do 61: o que saiu para a clínica n, e o "porque" do aviso.
CREATE FUNCTION pg_temp.rodada(n integer) RETURNS text LANGUAGE sql AS $f$
  SELECT COALESCE(string_agg(f.acao || COALESCE(':' || ((f.detalhe::jsonb)->>'porque'), CASE WHEN (f.detalhe::jsonb)->>'cobranca_saiu' = 'true' THEN ':saiu' END, ''), ',' ORDER BY f.acao, f.detalhe), 'nada')
  FROM ml.retomadas_a_fazer(20) f WHERE f.contato_id = pg_temp.k(n) $f$;
CREATE FUNCTION pg_temp.na_fila(n integer) RETURNS bigint LANGUAGE sql AS $f$ SELECT max(id) FROM ml.mensagens WHERE contato_id = pg_temp.k(n) AND direcao = 'saida' AND estado = 'na_fila' $f$;
CREATE FUNCTION pg_temp.recado(n integer, p_em timestamptz) RETURNS void LANGUAGE sql AS $f$
  WITH l AS (INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) SELECT missao_id, 'recado', true, p_em FROM ml.contatos WHERE id = pg_temp.k(n) RETURNING id)
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, enviada_em, criada_em) SELECT pg_temp.k(n), pg_temp.h(n), l.id, 'saida', 'Oi, aqui é da equipe', 'texto', 'enviada', p_em, p_em FROM l $f$;
CREATE FUNCTION pg_temp.escreveu(n integer) RETURNS void LANGUAGE sql AS $f$
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em) VALUES (pg_temp.k(n), pg_temp.h(n), 'entrada', 'vou ver aqui', 'texto', 'recebida', ml.now()) $f$;

DO $t$
DECLARE m bigint; i integer; v text; x record; v_dia timestamptz;
  arq text := E'# Conhecimento da Maria: RXSync\n\n## A marca\n- link oficial: https://rxsync.exemplo.com.br/contratar\n\n## Os modelos de mensagem\n### cobranca-atrasada\n- risco: alto\n'
    || E'- texto: Oi, {{primeiro_nome}}. A mensalidade da RXSync de {{vencimento}} ainda está em aberto. Para a assistente continuar atendendo sem pausa, o pagamento é por este link: {{link_pagamento}}. Se já pagou, é só desconsiderar.\n'
    || E'- aprovado: não (o Jean aprova o texto)\n\n### mini-teste\n- risco: médio\n- aprovado: sim (o Jean)\n';
  d jsonb := pg_temp.cobranca('https://www.asaas.com/i/inventada1');
BEGIN
  PERFORM pg_temp.em('2027-03-10 08:10-03');   -- uma quarta
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', encode(sha256(convert_to('chave-302', 'UTF8')), 'hex'), '{eventos}', 'teste 302');
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.conhecimento SET atual = false WHERE marca = 'rxsync' AND atual; INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas, fatos) VALUES ('rxsync', 'abc3021', arq, '{}', 1, '{"link_pagamento": "https://www.asaas.com/i/"}');
  UPDATE ml.missoes SET janela = ml.janela_padrao() WHERE id = ml.missao_permanente('rxsync');

  -- 1. Nasce desligado: o evento não abre nada, e só o id e o tipo ficam.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.touch_points WHERE nome IN ('rxsync.cobranca', 'rxsync.retencao') AND ligado), 'nasceu ligado';
  FOR x IN SELECT * FROM (VALUES ('cobranca.atrasada', d), ('cliente.cancelamento', '{"em_teste": false}'::jsonb), ('cliente.parou', '{"dias_sem_uso": 14}'::jsonb)) t(tipo, dados) LOOP
    PERFORM pg_temp.evento(1, x.tipo, x.dados);
  END LOOP;
  ASSERT pg_temp.k(1) IS NULL AND NOT EXISTS (SELECT 1 FROM ml.retomadas) AND NOT EXISTS (SELECT 1 FROM ml.mensagens), 'desligado abriu';
  ASSERT (SELECT count(*) = 3 AND bool_and(corpo IS NULL AND ref_externa IS NULL AND telefone_hmac IS NULL AND motivo = 'desligado') FROM ml.api_eventos WHERE tipo IN ('cobranca.atrasada', 'cliente.cancelamento', 'cliente.parou')), 'desligado guardou mais que o id e o tipo';

  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.conhecimento', 'rxsync.cobranca', 'rxsync.retencao', 'rxsync.estado');

  -- 2. O texto: só com o "sim" do Jean, igual ao escrito, com o vencimento e o link da cobrança; o nome, na dúvida, sai.
  ASSERT ml.texto_da_cobranca('rxsync', d, 'Marina Inventada') IS NULL, 'saiu sem o "sim" do Jean';
  UPDATE ml.conhecimento SET arquivo = replace(arquivo, 'aprovado: não (o Jean aprova o texto)', 'aprovado: sim (o Jean)') WHERE marca = 'rxsync' AND atual;
  ASSERT ml.texto_da_cobranca('rxsync', d, 'Marina Inventada') = 'Oi, Marina. A mensalidade da RXSync de 05/03 ainda está em aberto. Para a assistente continuar atendendo sem pausa, o pagamento é por este link: https://www.asaas.com/i/inventada1. Se já pagou, é só desconsiderar.', 'o texto: ' || COALESCE(ml.texto_da_cobranca('rxsync', d, 'Marina Inventada'), 'nada');
  ASSERT ml.texto_da_cobranca('rxsync', d, 'Clínica Inventada') LIKE 'Oi. A mensalidade%', 'o nome da clínica no lugar do nome';
  ASSERT ml.texto_da_cobranca('rxsync', d - 'vencimento', 'Marina') IS NULL AND ml.texto_da_cobranca('rxsync', d - 'link_pagamento', 'Marina') IS NULL, 'sem o vencimento ou o link';
  FOREACH v IN ARRAY ARRAY['https://sandbox.asaas.com/i/x1234', 'https://www.asaas.com.golpe.net/i/x1234', 'http://www.asaas.com/i/x1234', 'https://golpe.net/i/x1234', 'https://www.asaas.com/login'] LOOP
    ASSERT NOT ml.link_de_pagamento_oficial('rxsync', v), 'aceitou o link ' || v;
  END LOOP;

  -- 3. O evento sem o link, com o link de fora ou sem o vencimento não abre nada.
  ASSERT pg_temp.evento(1, 'cobranca.atrasada', d - 'link_pagamento') = 'sem_link' AND pg_temp.evento(1, 'cobranca.atrasada', pg_temp.cobranca('https://golpe.net/i/x1234')) = 'sem_link', 'sem o link';
  ASSERT pg_temp.evento(1, 'cobranca.atrasada', d - 'vencimento') = 'sem_vencimento' AND pg_temp.evento(1, 'cobranca.atrasada', d || '{"vencimento": "2027-02-31"}') = 'sem_vencimento', 'sem o vencimento';

  -- 4. O dia: nunca o do e-mail; o dia útil seguinte, fora o feriado e o recesso.
  ASSERT ml.dia_da_cobranca('2027-03-10 08:10-03') = '2027-03-11 08:00-03' AND ml.dia_da_cobranca('2027-03-12 08:10-03') = '2027-03-15 08:00-03'
     AND ml.dia_da_cobranca('2027-04-20 08:10-03') = '2027-04-22 08:00-03' AND ml.dia_da_cobranca('2026-12-23 08:10-03') = '2026-12-28 08:00-03', 'o dia';

  -- 5. O caminho certo: no dia do e-mail, nada; no seguinte, só depois de a RXSync confirmar; uma vez; e passa na conferência de saída.
  ASSERT pg_temp.evento(1, 'cobranca.atrasada', d) = 'caso_aberto', 'não abriu';
  PERFORM pg_temp.situacao(1, 'no_ar', false); PERFORM pg_temp.em('2027-03-10 17:00-03'); PERFORM pg_temp.situacao(1, 'no_ar', false);
  ASSERT pg_temp.rodada(1) = 'nada' AND pg_temp.na_fila(1) IS NULL, 'saiu no dia do e-mail';
  PERFORM pg_temp.em('2027-03-11 09:00-03');
  ASSERT pg_temp.rodada(1) = 'nada' AND pg_temp.na_fila(1) IS NULL, 'saiu sem a confirmação';
  PERFORM pg_temp.em('2027-03-11 09:30-03'); ASSERT pg_temp.rodada(1) = 'nada', 'a falta de resposta virou confirmação';
  PERFORM pg_temp.situacao(1, 'no_ar', false);
  ASSERT pg_temp.rodada(1) = 'aviso:saiu', 'não saiu com tudo certo';
  m := pg_temp.na_fila(1);
  ASSERT (SELECT texto LIKE 'Oi, Marina. A mensalidade da RXSync de 05/03%inventada1%' AND iniciativa = 'cobranca' FROM ml.mensagens WHERE id = m), 'o texto na fila';
  UPDATE ml.mensagens SET criada_em = ml.now() WHERE id = m;
  ASSERT EXISTS (SELECT 1 FROM ml.fila_para_enviar(20, '{}') f WHERE f.mensagem_id = m AND f.acao = 'enviar'), 'a conferência de saída segurou: ' || (SELECT estado || ' ' || COALESCE(motivo, '') FROM ml.mensagens WHERE id = m);
  ASSERT ml.reservar_envio(m), 'na hora de sair, segurou';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = ml.now() WHERE id = m;
  ASSERT pg_temp.evento(1, 'cobranca.atrasada', d) = 'cobranca_ja_avisada', 'a mesma cobrança de novo';
  ASSERT pg_temp.evento(1, 'cobranca.atrasada', pg_temp.cobranca('https://www.asaas.com/i/inventada2')) = 'caso_aberto', 'a cobrança do mês seguinte não abriu';

  -- 6. Os casos em que ela não sai, no dia seguinte, com a RXSync dizendo que segue em aberto (menos onde o caso é esse).
  PERFORM pg_temp.em('2027-03-10 08:10-03');
  FOR i IN 2..9 LOOP
    ASSERT pg_temp.evento(i, 'cobranca.atrasada', pg_temp.cobranca('https://www.asaas.com/i/caso' || i)) = 'caso_aberto', 'não abriu ' || i;
  END LOOP;
  PERFORM pg_temp.em('2027-03-11 09:00-03');
  FOR i IN 2..9 LOOP PERFORM pg_temp.situacao(i, CASE i WHEN 7 THEN 'suspensa' ELSE 'no_ar' END, i = 2); END LOOP;
  UPDATE ml.contatos SET segurada_em = ml.now() WHERE id = pg_temp.k(3);
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (pg_temp.h(4));
  PERFORM pg_temp.recado(5, '2027-03-10 15:00-03');
  UPDATE ml.contatos SET estado = 'precisa_do_jean' WHERE id = pg_temp.k(6);
  PERFORM pg_temp.escreveu(8);
  PERFORM pg_temp.recado(9, '2027-03-09 08:00-03');
  CREATE TEMP TABLE saida ON COMMIT DROP AS SELECT f.contato_id, f.acao, f.detalhe::jsonb->>'porque' AS porque, f.detalhe::jsonb->>'cobranca_saiu' AS saiu FROM ml.retomadas_a_fazer(20) f;
  ASSERT NOT EXISTS (SELECT 1 FROM saida WHERE contato_id = pg_temp.k(2)) AND (pg_temp.vez(2)).motivo = 'resolvido', 'a paga (ou paga por fora do Asaas)';
  ASSERT (SELECT porque = 'com_o_jean' AND saiu = 'false' FROM saida WHERE contato_id = pg_temp.k(3)) AND (pg_temp.vez(3)).motivo = 'com_o_jean', 'a segurada';
  ASSERT NOT EXISTS (SELECT 1 FROM saida WHERE contato_id = pg_temp.k(4)) AND (pg_temp.vez(4)).motivo = 'saiu', 'quem pediu para parar';
  ASSERT (SELECT porque = 'com_o_jean' FROM saida WHERE contato_id = pg_temp.k(5)), 'o recado do Jean de menos de 24 horas';
  ASSERT (SELECT porque = 'com_o_jean' FROM saida WHERE contato_id = pg_temp.k(6)), 'o "precisa do Jean"';
  ASSERT (SELECT porque = 'nao_cabe' FROM saida WHERE contato_id = pg_temp.k(7)), 'a suspensa';
  ASSERT (SELECT porque = 'respondeu' FROM saida WHERE contato_id = pg_temp.k(8)) AND (pg_temp.vez(8)).motivo = 'respondeu', 'quem escreveu depois';
  FOR i IN 2..8 LOOP ASSERT pg_temp.na_fila(i) IS NULL, 'foi para a fila: ' || i; END LOOP;
  ASSERT (SELECT saiu = 'true' FROM saida WHERE contato_id = pg_temp.k(9)) AND pg_temp.na_fila(9) IS NOT NULL, 'o recado de anteontem segurou';

  -- 7. Já na fila, e a conversa muda antes de sair: não sai, a vez volta, e o Jean sabe na rodada seguinte.
  m := pg_temp.na_fila(9); UPDATE ml.mensagens SET criada_em = ml.now() WHERE id = m;
  PERFORM pg_temp.em('2027-03-11 09:05-03'); PERFORM pg_temp.recado(9, ml.now());
  ASSERT NOT ml.reservar_envio(m), 'saiu com o Jean na conversa';
  ASSERT (SELECT estado = 'descartada' AND motivo = 'pos_venda_com_o_jean' FROM ml.mensagens WHERE id = m) AND (pg_temp.vez(9)).passo = 0, 'a vez se gastou';
  ASSERT pg_temp.rodada(9) = 'aviso:com_o_jean', 'o Jean não soube';
  -- A que pagou com a mensagem na fila, e a do 5º dia, quando a RXSync já pode ter suspendido.
  PERFORM pg_temp.em('2027-03-10 08:10-03'); PERFORM pg_temp.evento(10, 'cobranca.atrasada', pg_temp.cobranca('https://www.asaas.com/i/caso10'));
  PERFORM pg_temp.em('2027-03-11 09:00-03'); PERFORM pg_temp.situacao(10, 'no_ar', false); ASSERT pg_temp.rodada(10) = 'aviso:saiu', 'a 10 não saiu';
  m := pg_temp.na_fila(10); UPDATE ml.mensagens SET criada_em = ml.now() WHERE id = m;
  PERFORM pg_temp.situacao(10, 'no_ar', true); ASSERT NOT ml.reservar_envio(m), 'a paga na fila saiu'; ASSERT pg_temp.rodada(10) = 'nada' AND (pg_temp.vez(10)).motivo = 'resolvido', 'a paga não acabou';
  PERFORM pg_temp.em('2027-03-10 08:10-03'); PERFORM pg_temp.evento(11, 'cobranca.atrasada', pg_temp.cobranca('https://www.asaas.com/i/caso11'));
  PERFORM pg_temp.em('2027-03-15 08:30-03'); PERFORM pg_temp.situacao(11, 'no_ar', false);
  ASSERT pg_temp.rodada(11) = 'aviso:sem_confirmar' AND pg_temp.na_fila(11) IS NULL, 'saiu no 5º dia';
  -- Só em dia útil (também quando a confirmação só chega depois): nem no sábado, nem no feriado de 21/4, com a mensagem na fila ou não.
  PERFORM pg_temp.em('2027-03-11 08:10-03'); PERFORM pg_temp.evento(13, 'cobranca.atrasada', pg_temp.cobranca('https://www.asaas.com/i/caso13'));
  PERFORM pg_temp.em('2027-03-13 09:30-03'); PERFORM pg_temp.situacao(13, 'no_ar', false);
  ASSERT pg_temp.rodada(13) = 'nada' AND pg_temp.na_fila(13) IS NULL AND (pg_temp.vez(13)).estado = 'ativa', 'saiu no sábado';
  PERFORM pg_temp.em('2027-03-15 09:30-03'); PERFORM pg_temp.situacao(13, 'no_ar', false); ASSERT pg_temp.rodada(13) = 'aviso:saiu', 'não saiu na segunda';
  PERFORM pg_temp.em('2027-04-19 08:10-03'); PERFORM pg_temp.evento(14, 'cobranca.atrasada', pg_temp.cobranca('https://www.asaas.com/i/caso14')); PERFORM pg_temp.evento(15, 'cobranca.atrasada', pg_temp.cobranca('https://www.asaas.com/i/caso15'));
  PERFORM pg_temp.em('2027-04-20 17:30-03'); PERFORM pg_temp.situacao(15, 'no_ar', false); ASSERT pg_temp.rodada(15) = 'aviso:saiu', 'a 15 não saiu na terça';
  m := pg_temp.na_fila(15); PERFORM pg_temp.em('2027-04-21 09:30-03'); PERFORM pg_temp.situacao(14, 'no_ar', false); PERFORM pg_temp.situacao(15, 'no_ar', false);
  ASSERT pg_temp.rodada(14) = 'nada' AND pg_temp.na_fila(14) IS NULL, 'saiu no feriado';
  ASSERT NOT ml.reservar_envio(m), 'a que estava na fila saiu no feriado'; ASSERT (pg_temp.vez(15)).passo = 0 AND (pg_temp.vez(15)).estado = 'ativa', 'a vez se gastou no feriado';
  PERFORM pg_temp.em('2027-04-22 09:30-03'); PERFORM pg_temp.situacao(14, 'no_ar', false); PERFORM pg_temp.situacao(15, 'no_ar', false);
  ASSERT (SELECT count(*) = 2 AND bool_and(f.detalhe::jsonb->>'cobranca_saiu' = 'true') FROM ml.retomadas_a_fazer(20) f WHERE f.contato_id IN (pg_temp.k(14), pg_temp.k(15))), 'não saíram na quinta';
  -- A situação de outra clínica do mesmo dono não serve de confirmação.
  PERFORM pg_temp.em('2027-03-10 08:10-03'); PERFORM pg_temp.evento(12, 'cobranca.atrasada', pg_temp.cobranca('https://www.asaas.com/i/caso12'));
  UPDATE ml.contatos SET ref_clinica = 'CLI-999' WHERE id = pg_temp.k(12);
  PERFORM pg_temp.em('2027-03-11 09:00-03'); PERFORM pg_temp.situacao(12, 'no_ar', false); ASSERT pg_temp.rodada(12) = 'nada', 'valeu a situação de outra clínica';

  -- 8. A retenção: na hora; o aviso ao Jean e a pergunta; uma só em 30 dias, do cancelamento ou da parada.
  PERFORM pg_temp.em('2027-03-10 10:00-03');
  ASSERT pg_temp.evento(20, 'cliente.cancelamento', '{"motivo_escolhido": null, "em_teste": true}') = 'em_teste' AND pg_temp.k(20) IS NULL, 'quem apagou a conta no teste';
  FOR i IN 21..26 LOOP
    ASSERT pg_temp.evento(i, 'cliente.cancelamento', '{"motivo_escolhido": null, "em_teste": false}') = 'caso_aberto', 'não abriu ' || i;
  END LOOP;
  PERFORM pg_temp.recado(22, '2027-03-09 12:00-03'); UPDATE ml.contatos SET estado = 'precisa_do_jean' WHERE id = pg_temp.k(23);
  INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (pg_temp.h(24), '7024');
  PERFORM pg_temp.em('2027-03-10 10:01-03');
  FOR i IN 21..26 LOOP PERFORM pg_temp.situacao(i, CASE i WHEN 25 THEN 'no_ar' ELSE 'cancelou' END, true); END LOOP;
  DROP TABLE saida; CREATE TEMP TABLE saida ON COMMIT DROP AS SELECT f.contato_id, f.acao, f.detalhe::jsonb->>'porque' AS porque FROM ml.retomadas_a_fazer(20) f;
  UPDATE ml.retomadas SET detalhe = detalhe - 'escrevendo' WHERE detalhe ? 'escrevendo'; -- A IA escreveu: a marca sai, como na ml.gravar_retomada (sql/393).
  ASSERT (SELECT array_agg(acao ORDER BY acao) = '{aviso,contato}' AND bool_and(porque IS NULL) FROM saida WHERE contato_id = pg_temp.k(21)), 'a pergunta com o aviso';
  ASSERT (SELECT array_agg(acao || ':' || porque) = '{aviso:com_o_jean}' FROM saida WHERE contato_id = pg_temp.k(22)), 'o recado das últimas 24 horas: só o aviso';
  ASSERT (SELECT array_agg(acao || ':' || porque) = '{aviso:com_o_jean}' FROM saida WHERE contato_id = pg_temp.k(23)), 'o "precisa do Jean": só o aviso';
  ASSERT NOT EXISTS (SELECT 1 FROM saida WHERE contato_id = pg_temp.k(24)), 'a lista do Jean';
  ASSERT NOT EXISTS (SELECT 1 FROM saida WHERE contato_id = pg_temp.k(25) AND acao = 'contato'), 'quem desistiu de cancelar';
  ASSERT (pg_temp.vez(21)).estado = 'fim' AND (pg_temp.vez(22)).motivo = 'com_o_jean', 'os casos não acabaram';
  PERFORM pg_temp.em('2027-03-20 10:00-03'); ASSERT pg_temp.evento(21, 'cliente.cancelamento', '{"em_teste": false}') = 'caso_aberto', 'o segundo pedido';
  PERFORM pg_temp.em('2027-03-22 09:00-03'); PERFORM pg_temp.situacao(21, 'cancelou', true);
  ASSERT pg_temp.rodada(21) = 'aviso:ja_perguntou', 'perguntou de novo';

  -- 9. O texto da pergunta: uma pergunta, sem oferta; o que foge disso é escrito de novo uma vez, e nunca sai.
  ASSERT ml.pergunta_da_retencao('Oi, Marina, aqui é a Maria, da RXSync. Vi o pedido de cancelamento. O que pesou na decisão?')
     AND ml.pergunta_da_retencao('Oi, Marina, vi que faz uns dias que a assistente não atende ninguém. Tá tudo certo por aí?'), 'a pergunta certa não passou';
  FOREACH v IN ARRAY ARRAY['O que houve? Posso ajudar?', 'Se eu te der um desconto, você fica?', 'Quer pausar em vez de cancelar?', 'Que tal mais um mês grátis?', 'Sinto muito pela saída.', 'Não quer pensar melhor?'] LOOP
    ASSERT NOT ml.pergunta_da_retencao(v), 'passou: ' || v;
  END LOOP;
  PERFORM pg_temp.em('2027-03-10 10:02-03'); ASSERT (pg_temp.vez(26)).passo = 1, 'a 26 não andou';
  FOR i IN 1..2 LOOP
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, iniciativa, criada_em)
    VALUES (pg_temp.k(26), pg_temp.h(26), 'saida', 'O que houve? Quer um desconto?', 'texto', 'na_fila', 'retomada', ml.now()) RETURNING id INTO m;
    ASSERT NOT ml.reservar_envio(m), 'a oferta saiu';
    ASSERT (SELECT motivo = 'pos_venda_fora_da_regra' FROM ml.mensagens WHERE id = m), 'o motivo';
    ASSERT (pg_temp.vez(26)).passo = i - 1, 'a volta ' || i;
    IF i = 1 THEN ASSERT pg_temp.rodada(26) = 'contato', 'não escreveu de novo'; END IF;
  END LOOP;
  -- A resposta da clínica: o Jean é avisado, e nada mais sai.
  PERFORM pg_temp.em('2027-03-10 10:00-03'); PERFORM pg_temp.evento(27, 'cliente.parou', '{"dias_sem_uso": 14}'); PERFORM pg_temp.escreveu(27);
  ASSERT pg_temp.rodada(27) = 'aviso:respondeu', 'a resposta: ' || pg_temp.rodada(27);
  -- O cancelamento de dias atrás não abre nada.
  PERFORM pg_temp.em('2027-03-13 10:00-03');
  ASSERT (SELECT ml.api_evento_do_cliente(jsonb_populate_record(NULL::ml.api_eventos, jsonb_build_object('marca', 'rxsync', 'tipo', 'cliente.cancelamento', 'ref_externa', 'CLI-30228', 'telefone_hmac', pg_temp.h(28),
     'recebido_em', '2027-03-13T10:00:00-03:00', 'corpo', jsonb_build_object('ocorrido_em', '2027-03-10T09:00:00-03:00', 'pessoa', jsonb_build_object('telefone', '55119' || '34567028'), 'origem', jsonb_build_object('canal', 'cliente'), 'dados', '{}'::jsonb)))) = 'evento_velho'), 'o cancelamento velho';
END
$t$;
ROLLBACK;
