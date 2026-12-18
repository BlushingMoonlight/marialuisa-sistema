-- Dados inventados. Teste: como a pessoa chegou construído (sql/233, DEC-475, travas 87, 122 e 135): os touch points
-- ficam construídos e desligados; a pergunta que não saiu (a resposta retida, descartada ou sem a IA) não vale como
-- feita, e a resposta seguinte não vira "sem_resposta"; a retida por "envio incerto" conta como saída; a visão
-- consulta.como_chegou mostra só a marca ligada, sem o esquecido.
BEGIN;
DO $t$
DECLARE
  r jsonb; prx bigint; pavx bigint; ka bigint; kb bigint; kc bigint; m bigint; s bigint;
  h text[] := ARRAY(SELECT encode(sha256(convert_to('chegou233-' || i, 'UTF8')), 'hex') FROM generate_series(1, 3) i);
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  -- 1. Construídos e desligados: o "liga" passa a aceitar, e nada muda até lá.
  ASSERT (SELECT count(*) FROM ml.touch_points WHERE nome IN ('rxsync.como_chegou', 'avx.como_chegou') AND construido AND NOT ligado) = 2,
    'os touch points não ficaram construídos e desligados';
  prx := ml.missao_permanente('rxsync');
  pavx := ml.missao_permanente('avx');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio)
  VALUES (prx, 'pessoa', 'Duda Inventada', '5548988233001', h[1], 'site', 'teste', 'teste', 'rxsync', 2) RETURNING id INTO ka;
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, consentimento, base_legal)
  VALUES (ka, 'rxsync', 'formulario.enviado', 'formulario', true, 'teste');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (ka, h[1], 'entrada', 'Oi', 'recebida');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (ka, h[1], 'entrada', 'Quero saber mais', 'recebida') RETURNING id INTO m;
  ASSERT ml.como_chegou_da_conversa(ka) IS NULL, 'desligado devolveu algo';
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.como_chegou', 'avx.como_chegou');

  -- 2. A pergunta que não saiu: a resposta foi retida pela Revisora.
  -- A resposta com a pergunta vai para a fila antes (o 21 grava no mesmo comando, DEC-476) e depois é retida.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (ka, h[1], 'saida', 'Resposta inventada', 'na_fila') RETURNING id INTO s;
  r := ml.como_chegou_gravar(ka, m, '{"perguntou": true}');
  ASSERT r->>'gravou' = 'perguntada', 'não gravou a pergunta: ' || r::text;
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'revisora' WHERE id = s;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (ka, h[1], 'entrada', 'Alô?', 'recebida') RETURNING id INTO m;
  r := ml.como_chegou_da_conversa(ka);
  ASSERT (r->>'nao_saiu')::boolean AND NOT (r->>'esperando')::boolean AND (r->>'perguntar')::boolean,
    'a pergunta retida valeu como feita: ' || r::text;
  -- A resposta seguinte não vira "sem_resposta": a linha "perguntada" sai, e ela pode perguntar nesta resposta.
  -- Agora a resposta foi para a fila: a próxima mensagem da pessoa é a resposta à pergunta.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (ka, h[1], 'saida', 'Resposta inventada', 'na_fila');
  r := ml.como_chegou_gravar(ka, m, '{"fonte": "", "perguntou": true}');
  ASSERT r->>'gravou' = 'perguntada', 'não voltou a valer a pergunta: ' || r::text;
  ASSERT (SELECT como = 'perguntou' AND fonte IS NULL FROM ml.fonte_declarada WHERE contato_id = ka), 'virou sem_resposta';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (ka, h[1], 'entrada', 'Pelo Google', 'recebida') RETURNING id INTO m;
  ASSERT (ml.como_chegou_da_conversa(ka)->>'esperando')::boolean, 'não esperou a resposta';
  r := ml.como_chegou_gravar(ka, m, '{"fonte": "google"}');
  ASSERT r->>'gravou' = 'respondeu', 'não gravou a resposta: ' || r::text;

  -- 3. A retida por "envio incerto" conta como saída (a pessoa pode ter visto).
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio)
  VALUES (pavx, 'pessoa', 'Edu Inventado', '5548988233002', h[2], 'site', 'teste', 'teste', 'avx', 3) RETURNING id INTO kb;
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, consentimento, base_legal)
  VALUES (kb, 'avx', 'formulario.enviado', 'formulario', true, 'teste');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (kb, h[2], 'entrada', 'Olá', 'recebida');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (kb, h[2], 'entrada', 'Pode ser', 'recebida') RETURNING id INTO m;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (kb, h[2], 'saida', 'Resposta inventada', 'na_fila') RETURNING id INTO s;
  PERFORM ml.como_chegou_gravar(kb, m, '{"perguntou": true}');
  UPDATE ml.mensagens SET estado = 'retida', motivo = 'envio_incerto' WHERE id = s;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (kb, h[2], 'entrada', 'Combinado', 'recebida') RETURNING id INTO m;
  r := ml.como_chegou_gravar(kb, m, '{"fonte": ""}');
  ASSERT r->>'gravou' = 'sem_resposta', 'o envio incerto não contou como saída: ' || r::text;

  -- 4. A visão da consulta livre: só a marca ligada, só a chave, sem o esquecido.
  ASSERT (SELECT count(*) FROM consulta.como_chegou WHERE contato IN (ka, kb)) = 2, 'a visão não mostrou as duas marcas ligadas';
  ASSERT (SELECT fonte = 'google' AND como = 'perguntou' FROM consulta.como_chegou WHERE contato = ka), 'a visão mostrou errado';
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'avx.como_chegou';
  ASSERT NOT EXISTS (SELECT 1 FROM consulta.como_chegou WHERE contato = kb), 'desligada, a AVX apareceu na visão';
  ASSERT EXISTS (SELECT 1 FROM consulta.como_chegou WHERE contato = ka), 'a RXSync ligada sumiu da visão';
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio)
  VALUES (prx, 'pessoa', 'Fabi Inventada', '5548988233003', h[3], 'site', 'teste', 'teste', 'rxsync', 2) RETURNING id INTO kc;
  INSERT INTO ml.fonte_declarada (contato_id, marca, fonte, como, respondida_em) VALUES (kc, 'rxsync', 'instagram', 'disse_sozinha', now());
  ASSERT EXISTS (SELECT 1 FROM consulta.como_chegou WHERE contato = kc), 'a Fabi não apareceu';
  UPDATE ml.contatos SET apagado_em = now() WHERE id = kc;
  ASSERT NOT EXISTS (SELECT 1 FROM consulta.como_chegou WHERE contato = kc), 'o apagado apareceu na visão';
END;
$t$;
ROLLBACK;
