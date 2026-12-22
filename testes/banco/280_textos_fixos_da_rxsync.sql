-- Teste: os textos aprovados pelo Jean para os leads quentes da RXSync (sql/280; DEC-531; trava 163). O touch point nasce
-- construído e desligado, e desligado nada muda; ligado, cada momento manda o texto palavra por palavra, num balão, sem a
-- IA, uma vez; só a saudação, o nome e a data mudam; sem as boas-vindas e sem o aviso de conta parada em dobro; e tudo o que
-- segura a iniciativa dela segura os textos. Dados inventados.
BEGIN;
-- O teste 1 do horário usa a função de verdade; os outros, a hora comercial fingida.
DO $h$
BEGIN
  ASSERT ml.hora_do_texto_fixo('2026-12-23 09:00-03') AND ml.hora_do_texto_fixo('2026-12-23 17:59-03'), 'dia útil';
  ASSERT NOT ml.hora_do_texto_fixo('2026-12-23 07:59-03') AND NOT ml.hora_do_texto_fixo('2026-12-23 18:00-03'), 'fora das 8h às 18h';
  ASSERT NOT ml.hora_do_texto_fixo('2026-12-24 10:00-03') AND NOT ml.hora_do_texto_fixo('2026-12-25 10:00-03')
     AND NOT ml.hora_do_texto_fixo('2026-12-31 10:00-03') AND NOT ml.hora_do_texto_fixo('2027-01-01 10:00-03'), 'os quatro dias';
  ASSERT NOT ml.hora_do_texto_fixo('2026-12-26 10:00-03') AND NOT ml.hora_do_texto_fixo('2026-12-27 10:00-03'), 'fim de semana';
  ASSERT NOT ml.hora_do_texto_fixo('2027-04-21 10:00-03') AND ml.hora_do_texto_fixo('2026-12-28 10:00-03'), 'feriado e a volta';
END
$h$;
CREATE OR REPLACE FUNCTION ml.hora_do_texto_fixo(p_quando timestamptz) RETURNS boolean LANGUAGE sql STABLE AS 'SELECT true';

CREATE FUNCTION pg_temp.evento(p_n integer, p_tipo text, p_hmac text, p_nome text, p_ref text, p_dados jsonb DEFAULT '{}', p_ha interval DEFAULT '0') RETURNS void
LANGUAGE plpgsql AS $f$
DECLARE v jsonb; c jsonb; agora text := to_char((now() - p_ha) AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
BEGIN
  c := jsonb_build_object('versao', 1, 'evento_id', '3b7e1c2a-9d1f-4c55-8c1e-' || lpad(p_n::text, 12, '0'), 'tipo', p_tipo, 'ocorrido_em', agora, 'ref_externa', p_ref,
    'pessoa', jsonb_build_object('nome', p_nome, 'telefone', '5511934' || '572' || lpad((ascii(p_hmac))::text, 3, '0')),
    'origem', jsonb_build_object('canal', CASE WHEN ml.caso_de_cliente(p_tipo) THEN 'cliente' ELSE 'ficha' END, 'pagina', '/teste'),
    'consentimento', jsonb_build_object('whatsapp', true, 'texto_versao', 'v1', 'marcado_em', agora), 'dados', p_dados);
  v := ml.api_receber_evento(encode(sha256(convert_to('chave-inventada-da-rxsync', 'UTF8')), 'hex'), c, 600, repeat(p_hmac, 64));
  ASSERT (v->>'codigo')::int IN (200, 202), 'o evento não entrou: ' || v::text;
  PERFORM ml.api_trabalhar_eventos();
END
$f$;
-- Os textos da pessoa, na ordem.
CREATE FUNCTION pg_temp.textos(p_hmac text) RETURNS text[] LANGUAGE sql AS $f$
  SELECT COALESCE(array_agg(m.texto ORDER BY m.id), '{}') FROM ml.mensagens m WHERE m.numero_hmac = repeat(p_hmac, 64) AND m.direcao = 'saida' AND m.estado IN ('na_fila', 'enviada') $f$;

DO $t$
DECLARE v bigint; k bigint; r record; x record; sau text; dia text; lim text; mis bigint; i int;
BEGIN
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'rxsync.textos_fixos'), 'nasce construído e desligado (trava 87)';
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo)
  VALUES ('rxsync', encode(sha256(convert_to('chave-inventada-da-rxsync', 'UTF8')), 'hex'), '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.ficha', 'rxsync.mini_teste', 'rxsync.demonstracao', 'rxsync.retomada', 'rxsync.onboarding', 'rxsync.teste_acabando', 'rxsync.conhecimento', 'rxsync.checkin', 'rxsync.whatsapp_caiu');
  mis := ml.missao_permanente('rxsync');
  UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5,6,7]}' WHERE id = mis;
  sau := CASE WHEN extract(hour FROM now() AT TIME ZONE 'America/Sao_Paulo') < 12 THEN 'bom dia'
              WHEN extract(hour FROM now() AT TIME ZONE 'America/Sao_Paulo') < 18 THEN 'boa tarde' ELSE 'boa noite' END;

  -- 1. Desligado, nada muda: a vez é a de sempre, as boas-vindas abrem e nenhum texto sai.
  PERFORM pg_temp.evento(1, 'mini_teste.concluido', '1', NULL, 'mt-1');
  PERFORM pg_temp.evento(2, 'ficha.concluida', '2', 'Bia Inventada', 'CLI-2');
  ASSERT ml.textos_fixos_a_enfileirar() = 0, 'desligado, algo foi à fila';
  ASSERT (SELECT count(*) FROM ml.retomadas WHERE texto_fixo IS NULL AND proximo_em < 'infinity') = 2, 'desligado, as vezes mudaram';

  -- 2. Ligar não manda nada a quem já estava parado.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.textos_fixos';
  ASSERT ml.textos_fixos_a_enfileirar() = 0, 'ligar mandou texto a quem já esperava';

  -- 3. O mini teste: na hora, inteiro, num balão, sem passar pela IA e uma vez só.
  PERFORM pg_temp.evento(3, 'mini_teste.concluido', '3', NULL, 'mt-3');
  ASSERT (SELECT texto_fixo = 'mini_teste' AND proximo_em = 'infinity' FROM ml.retomadas ORDER BY id DESC LIMIT 1), 'a vez não foi marcada';
  FOR i IN 1..3 LOOP PERFORM ml.textos_fixos_a_enfileirar(); END LOOP;
  ASSERT pg_temp.textos('3') = ARRAY['Oi, ' || sau || ', aqui é a Maria, da RXSync. Vi que você fez o teste no site, me conta como foi?'], 'o texto do mini teste: ' || pg_temp.textos('3')::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(50) f JOIN ml.retomadas q ON q.id = f.retomada_id WHERE f.acao = 'contato' AND q.texto_fixo IS NOT NULL), 'a vez marcada foi à IA';

  -- 4. O cadastro parado: meia hora depois, e só um texto.
  PERFORM pg_temp.evento(4, 'ficha.iniciada', '4', 'CAIO INVENTADO', 'CLI-4');
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('4') = '{}', 'o cadastro parado saiu antes da meia hora';
  ASSERT (ml.vez_no_lead((SELECT max(id) FROM ml.retomadas))->>'vezes') = '1', 'o aviso do lead promete mais de uma vez';
  UPDATE ml.retomadas SET texto_fixo_em = now() WHERE id = (SELECT max(id) FROM ml.retomadas);
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('4') = ARRAY['Oi Caio, ' || sau || ', aqui é a Maria, da RXSync. Vi que você começou o cadastro no nosso site e não chegou a terminar. Ficou alguma dúvida em que eu possa ajudar?'], 'o do cadastro: ' || pg_temp.textos('4')::text;

  -- 5. Quem termina o cadastro antes do texto não o recebe, e as boas-vindas não abrem mais.
  PERFORM pg_temp.evento(5, 'ficha.iniciada', '5', 'Davi Inventado', 'CLI-5');
  PERFORM pg_temp.evento(6, 'ficha.concluida', '5', 'Davi Inventado', 'CLI-5');
  UPDATE ml.retomadas SET texto_fixo_em = now() WHERE texto_fixo = 'cadastro_parado';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('5') = '{}', 'escreveu a quem concluiu';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id WHERE c.numero_hmac = repeat('5', 64) AND q.gatilho = 'ficha.concluida'), 'as boas-vindas abriram';

  -- 6. A conta sem o WhatsApp, 1 hora depois (o evento da RXSync); o do 3º dia não repete; o nome de clínica some limpo.
  PERFORM pg_temp.evento(7, 'onboarding.parado', '5', 'Clínica Sorriso Inventado', 'CLI-5', '{"etapa": "conectar_whatsapp", "dias_parado": 0}');
  UPDATE ml.contatos SET nome = 'Clínica Sorriso Inventado' WHERE numero_hmac = repeat('5', 64);
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('5') = ARRAY['Oi, ' || sau || ', aqui é a Maria, da RXSync. Sua conta tá pronta e falta conectar o WhatsApp da clínica. Quer que eu te passe o passo a passo por aqui?'], 'o da conta: ' || pg_temp.textos('5')::text;
  PERFORM pg_temp.evento(8, 'onboarding.parado', '5', 'Davi Inventado', 'CLI-5', '{"etapa": "Em teste", "dias_parado": 3}');
  ASSERT (SELECT count(*) FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id WHERE c.numero_hmac = repeat('5', 64) AND q.gatilho = 'onboarding.parado') = 1, 'o aviso da conta parada abriu em dobro';
  -- Quem parou antes de conectar, sem o texto, segue como antes.
  PERFORM pg_temp.evento(9, 'onboarding.parado', '6', 'Eva Inventada', 'CLI-6', '{"etapa": "Aguardando dados", "dias_parado": 15}');
  ASSERT (SELECT texto_fixo IS NULL FROM ml.retomadas ORDER BY id DESC LIMIT 1), 'o contrato parado mudou';
  -- A clínica que entrou no ar antes do texto não o recebe.
  PERFORM pg_temp.evento(10, 'onboarding.parado', '7', 'Fabio Inventado', 'CLI-7', '{"etapa": "conectar_whatsapp", "dias_parado": 0}');
  PERFORM pg_temp.evento(11, 'cliente.golive', '7', 'Fabio Inventado', 'CLI-7', jsonb_build_object('golive_em', to_char(now(), 'YYYY-MM-DD')));
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('7') = '{}', 'pediu para conectar a quem já conectou';

  -- 7. O teste acabando, com a data; depois do dia, não sai.
  dia := to_char((now() AT TIME ZONE 'America/Sao_Paulo')::date + 2, 'YYYY-MM-DD'); lim := to_char((now() AT TIME ZONE 'America/Sao_Paulo')::date + 2, 'DD/MM');
  PERFORM pg_temp.evento(12, 'teste.acabando', '8', 'Gil Inventado', 'CLI-8', jsonb_build_object('termina_em', dia));
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('8') = ARRAY['Oi Gil, ' || sau || ', aqui é a Maria, da RXSync. Seu teste vai até ' || lim || ' e nada é cobrado sozinho. Como foi a assistente com os pacientes até aqui?'], 'o do fim do teste: ' || pg_temp.textos('8')::text;
  PERFORM pg_temp.evento(13, 'teste.acabando', '9', 'Hugo Inventado', 'CLI-9', jsonb_build_object('termina_em', to_char((now() AT TIME ZONE 'America/Sao_Paulo')::date - 1, 'YYYY-MM-DD')));
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('9') = '{}' AND (SELECT motivo FROM ml.retomadas ORDER BY id DESC LIMIT 1) = 'prazo', 'saiu depois do fim do teste';
  -- Com o rxsync.estado: espera a resposta, para com o WhatsApp fora do ar e nunca volta à IA.
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome = 'rxsync.estado';
  PERFORM pg_temp.evento(14, 'teste.acabando', 'a', 'Iara Inventada', 'CLI-A', jsonb_build_object('termina_em', dia));
  v := (SELECT max(id) FROM ml.retomadas);
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('a') = '{}', 'saiu sem esperar a RXSync';
  ASSERT ml.estado_rxsync_resultado(v, 200, '{"tipo":"clinica","ref":"CLI-A","etapa":"Em teste","whatsapp_conectado":false}') = 'fora_do_ar', 'o WhatsApp fora do ar';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('a') = '{}', 'saiu com o WhatsApp fora do ar';
  PERFORM pg_temp.evento(15, 'teste.acabando', 'b', 'Joel Inventado', 'CLI-B', jsonb_build_object('termina_em', dia));
  v := (SELECT max(id) FROM ml.retomadas);
  ASSERT ml.estado_rxsync_resultado(v, 200, '{"tipo":"clinica","ref":"CLI-B","etapa":"Em teste","whatsapp_conectado":true}') = 'seguir', 'seguir';
  ASSERT (SELECT proximo_em = 'infinity' FROM ml.retomadas WHERE id = v), 'a resposta da RXSync devolveu a vez à IA';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT cardinality(pg_temp.textos('b')) = 1, 'não saiu depois da resposta da RXSync';
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.estado';

  -- 8. O que segura: a resposta para; a conversa segurada, os retornos parados, a escalada aberta e a conversa de agora
  --    esperam; o "pare", o "não responde" e quem só pediu a resposta param.
  PERFORM pg_temp.evento(20, 'onboarding.parado', 'c', 'Lia Inventada', 'CLI-C', '{"etapa": "conectar_whatsapp"}');
  k := (SELECT id FROM ml.contatos WHERE numero_hmac = repeat('c', 64));
  UPDATE ml.contatos SET segurada_em = now() WHERE id = k;
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('c') = '{}', 'saiu com a conversa segurada';
  UPDATE ml.contatos SET segurada_em = NULL WHERE id = k;
  INSERT INTO ml.escaladas (contato_id, saida, tipo) VALUES (k, 'perguntar', 'pergunta');
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('c') = '{}', 'saiu com uma pergunta esperando o Jean';
  DELETE FROM ml.escaladas WHERE contato_id = k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em) VALUES (k, repeat('c', 64), 'entrada', 'já volto', 'recebida', now() - interval '20 minutes');
  UPDATE ml.retomadas SET evento_em = now() - interval '10 minutes' WHERE contato_id = k;
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('c') = '{}', 'saiu no meio da conversa';
  UPDATE ml.mensagens SET criada_em = now() - interval '2 hours' WHERE contato_id = k;
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT cardinality(pg_temp.textos('c')) = 1, 'não saiu depois do silêncio';
  PERFORM pg_temp.evento(21, 'mini_teste.concluido', 'd', NULL, 'mt-d', '{}', '10 minutes');
  k := (SELECT id FROM ml.contatos WHERE numero_hmac = repeat('d', 64));
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, repeat('d', 64), 'entrada', 'oi', 'recebida');
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('d') = '{}' AND (SELECT motivo FROM ml.retomadas WHERE contato_id = k) = 'respondeu', 'escreveu a quem já respondeu';
  PERFORM pg_temp.evento(22, 'mini_teste.concluido', 'e', NULL, 'mt-e');
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (repeat('e', 64));
  PERFORM pg_temp.evento(23, 'mini_teste.concluido', 'f', NULL, 'mt-f');
  UPDATE ml.contatos SET so_responder = true WHERE numero_hmac = repeat('f', 64);
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('e') = '{}' AND pg_temp.textos('f') = '{}', 'escreveu a quem saiu ou só pediu a resposta';

  -- 9. O 22 manda igual ao aprovado: a limpeza, o tom, a conferência de venda e a de saída não mudam nem seguram.
  FOR x IN SELECT * FROM ml.fila_para_enviar(50, '{}') LOOP
    ASSERT x.acao = 'enviar', 'o texto aprovado não saiu: ' || x.acao || ' ' || COALESCE(x.motivo, '');
  END LOOP;
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE direcao = 'saida' AND estado = 'na_fila' AND iniciativa = 'retomada' AND parte_de IS NULL) = 6
     AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE parte_de IS NOT NULL), 'os seis textos, cada um num balão';
  FOR x IN SELECT DISTINCT t FROM unnest(ARRAY['mini_teste', 'cadastro_parado', 'conta_sem_whatsapp', 'teste_acabando']) m,
             LATERAL (SELECT ml.montar_texto_fixo(m, 'Ana Inventada', NULL, '2026-12-30', now()) AS t) y LOOP
    ASSERT ml.limpar_tom(ml.limpar_sinais(x.t)) = x.t, 'a limpeza muda o texto aprovado: ' || x.t;
  END LOOP;
  -- A saudação com o nome troca pela hora do envio, e o nome fica.
  ASSERT ml.saudacao_da_hora('Oi Ana, bom dia, aqui é a Maria', '2026-12-23 15:00-03') = 'Oi Ana, boa tarde, aqui é a Maria', 'a saudação com o nome';
  ASSERT ml.saudacao_da_hora('Oi, tudo certo. Bom dia pra você', '2026-12-23 15:00-03') = 'Oi, tudo certo. Bom dia pra você', 'o meio do texto não muda';

  -- 10. Fora do horário, o que estava na fila volta a esperar; desligado, sai da fila e acaba.
  CREATE OR REPLACE FUNCTION ml.hora_do_texto_fixo(p_quando timestamptz) RETURNS boolean LANGUAGE sql STABLE AS 'SELECT false';
  UPDATE ml.mensagens SET tentou_em = NULL, enviando_em = NULL WHERE estado = 'na_fila';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('3') = '{}' AND (SELECT q.estado = 'ativa' AND q.passo = 0 FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id WHERE c.numero_hmac = repeat('3', 64)), 'não voltou a esperar o dia útil';
  CREATE OR REPLACE FUNCTION ml.hora_do_texto_fixo(p_quando timestamptz) RETURNS boolean LANGUAGE sql STABLE AS 'SELECT true';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT cardinality(pg_temp.textos('3')) = 1, 'não saiu no dia útil';
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.textos_fixos';
  PERFORM ml.textos_fixos_a_enfileirar();
  ASSERT pg_temp.textos('3') = '{}' AND (SELECT motivo FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id WHERE c.numero_hmac = repeat('3', 64)) = 'desligada', 'desligado, o texto ficou na fila';
END
$t$;
ROLLBACK;
