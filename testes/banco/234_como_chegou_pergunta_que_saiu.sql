-- Dados inventados. Teste: a pergunta de como a pessoa chegou só conta com a resposta que a leva na fila (sql/234,
-- DEC-476, trava 135). Como no 21: a ml.gravar_resposta, a ml.sinais_da_resposta e a ml.como_chegou_gravar, nessa
-- ordem. No teto de respostas, na resposta vazia da IA e na resposta trocada pela fixa do "é IA?", a pergunta não conta;
-- a resposta seguinte da pessoa não vira "sem_resposta". A visão consulta.como_chegou usa o mesmo "ligado" do CRM: com o
-- <marca>.tudo desligado ou o "parar tudo", nada aparece.
BEGIN;
DO $t$
DECLARE
  r jsonb; g jsonb; prx bigint; k bigint[] := '{}'; kk bigint; m bigint; i int;
  h text[] := ARRAY(SELECT encode(sha256(convert_to('chegou234-' || n, 'UTF8')), 'hex') FROM generate_series(1, 5) n);
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.como_chegou', 'rxsync.tudo');
  prx := ml.missao_permanente('rxsync');
  FOR i IN 1..5 LOOP
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio)
    VALUES (prx, 'pessoa', 'Pessoa Inventada ' || i, '55489882340' || lpad(i::text, 2, '0'), h[i], 'site', 'teste', 'teste', 'rxsync', 2)
    RETURNING id INTO kk;
    k := k || kk;
    INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, consentimento, base_legal)
    VALUES (kk, 'rxsync', 'formulario.enviado', 'formulario', true, 'teste');
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (kk, h[i], 'entrada', 'Oi', 'recebida');
  END LOOP;
  ASSERT ml.touch_point_ligado('rxsync.como_chegou'), 'o touch point não ligou para o teste';

  -- 0. O caminho normal, como no 21: a resposta com a pergunta vai para a fila, e a pergunta conta.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[1], h[1], 'entrada', 'Quero saber mais', 'recebida') RETURNING id INTO m;
  g := ml.gravar_resposta(m, k[1], 'Claro. Como você chegou até a gente?', '', '', '', 'respondeu');
  ASSERT (g->>'ok')::boolean AND g->>'na_fila' IS NOT NULL, 'a resposta não foi para a fila: ' || g::text;
  PERFORM ml.sinais_da_resposta(g, k[1], 'false', 'false');
  r := ml.como_chegou_gravar(k[1], m, '{"fonte": "", "perguntou": true}');
  ASSERT r->>'gravou' = 'perguntada', 'o caminho normal não contou a pergunta: ' || r::text;

  -- 1a. O teto de respostas: a ml.gravar_resposta devolve ok sem enfileirar; a pergunta não conta.
  FOR i IN 1..20 LOOP
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[2], h[2], 'saida', 'Resposta inventada', 'enviada');
  END LOOP;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[2], h[2], 'entrada', 'Quero saber mais', 'recebida') RETURNING id INTO m;
  ASSERT ml.passou_do_teto(k[2]), 'o teto não valeu no teste';
  g := ml.gravar_resposta(m, k[2], 'Claro. Como você chegou até a gente?', '', '', '', 'respondeu');
  ASSERT (g->>'ok')::boolean AND g->>'na_fila' IS NULL, 'no teto, a resposta foi para a fila: ' || g::text;
  PERFORM ml.sinais_da_resposta(g, k[2], 'false', 'false');
  r := ml.como_chegou_gravar(k[2], m, '{"fonte": "", "perguntou": true}');
  ASSERT r->>'gravou' = 'nada' AND NOT EXISTS (SELECT 1 FROM ml.fonte_declarada WHERE contato_id = k[2]),
    'no teto, a pergunta contou: ' || r::text;
  -- A mensagem seguinte da pessoa não vira "sem_resposta" (não há pergunta esperando).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[2], h[2], 'entrada', 'Alô?', 'recebida') RETURNING id INTO m;
  ASSERT NOT (ml.como_chegou_da_conversa(k[2])->>'esperando')::boolean, 'no teto, esperou a resposta';
  r := ml.como_chegou_gravar(k[2], m, '{"fonte": ""}');
  ASSERT r->>'gravou' = 'nada' AND NOT EXISTS (SELECT 1 FROM ml.fonte_declarada WHERE contato_id = k[2]), 'no teto, virou sem_resposta: ' || r::text;

  -- 1b. A IA devolveu texto vazio: nada na fila; a pergunta não conta.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[3], h[3], 'entrada', 'Quero saber mais', 'recebida') RETURNING id INTO m;
  g := ml.gravar_resposta(m, k[3], '   ', '', '', '', 'respondeu');
  ASSERT (g->>'ok')::boolean AND g->>'na_fila' IS NULL, 'a resposta vazia foi para a fila: ' || g::text;
  PERFORM ml.sinais_da_resposta(g, k[3], 'false', 'false');
  r := ml.como_chegou_gravar(k[3], m, '{"fonte": "", "perguntou": true}');
  ASSERT r->>'gravou' = 'nada' AND NOT EXISTS (SELECT 1 FROM ml.fonte_declarada WHERE contato_id = k[3]),
    'com a resposta vazia, a pergunta contou: ' || r::text;

  -- 2a. A resposta trocada pela fixa do "é IA?": a fixa não leva a pergunta; não conta.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[4], h[4], 'entrada', 'Você é um robô?', 'recebida') RETURNING id INTO m;
  g := ml.gravar_resposta(m, k[4], 'Sou a assistente.' || E'\n\n' || 'Como você chegou até a gente?', '', '', '', 'respondeu');
  ASSERT g->>'na_fila' IS NOT NULL, 'a resposta não foi para a fila: ' || g::text;
  PERFORM ml.sinais_da_resposta(g, k[4], 'false', 'true');
  ASSERT (SELECT tipo = 'fixa' FROM ml.mensagens WHERE id = (g->>'na_fila')::bigint), 'a resposta não foi trocada pela fixa';
  r := ml.como_chegou_gravar(k[4], m, '{"fonte": "", "perguntou": true}');
  ASSERT r->>'gravou' = 'nada' AND NOT EXISTS (SELECT 1 FROM ml.fonte_declarada WHERE contato_id = k[4]),
    'com a fixa do "é IA?", a pergunta contou: ' || r::text;

  -- 2b. A fixa do "é IA?" com a resposta vazia (a fixa sai mesmo assim, DEC-146): também não conta.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[5], h[5], 'entrada', 'É uma IA?', 'recebida') RETURNING id INTO m;
  g := ml.gravar_resposta(m, k[5], '', '', '', '', 'respondeu');
  PERFORM ml.sinais_da_resposta(g, k[5], 'false', 'true');
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k[5] AND tipo = 'fixa' AND estado = 'na_fila'), 'a fixa não foi para a fila';
  r := ml.como_chegou_gravar(k[5], m, '{"fonte": "", "perguntou": true}');
  ASSERT r->>'gravou' = 'nada' AND NOT EXISTS (SELECT 1 FROM ml.fonte_declarada WHERE contato_id = k[5]),
    'com a fixa da resposta vazia, a pergunta contou: ' || r::text;

  -- 2c. A defesa de leitura: a linha "perguntada" que ficou (de antes do sql/234), com só a fixa depois, não espera
  -- a resposta; a mensagem seguinte não vira "sem_resposta".
  INSERT INTO ml.fonte_declarada (contato_id, marca, como, perguntada_em) VALUES (k[4], 'rxsync', 'perguntou', now());
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[4], h[4], 'entrada', 'Entendi', 'recebida') RETURNING id INTO m;
  r := ml.como_chegou_da_conversa(k[4]);
  ASSERT (r->>'nao_saiu')::boolean AND NOT (r->>'esperando')::boolean, 'a fixa contou como a resposta com a pergunta: ' || r::text;
  r := ml.como_chegou_gravar(k[4], m, '{"fonte": ""}');
  ASSERT r->>'gravou' = 'nada' AND NOT EXISTS (SELECT 1 FROM ml.fonte_declarada WHERE contato_id = k[4]), 'virou sem_resposta: ' || r::text;

  -- 3. A visão da consulta livre com o mesmo "ligado" do CRM: o <marca>.tudo desligado e o "parar tudo" escondem.
  INSERT INTO ml.fonte_declarada (contato_id, marca, fonte, como, respondida_em) VALUES (k[3], 'rxsync', 'google', 'disse_sozinha', now());
  ASSERT EXISTS (SELECT 1 FROM consulta.como_chegou WHERE contato = k[3]), 'ligada, a RXSync não apareceu na visão';
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.tudo';
  ASSERT NOT ml.touch_point_ligado('rxsync.como_chegou'), 'o tudo desligado não desligou o touch point';
  ASSERT NOT EXISTS (SELECT 1 FROM consulta.como_chegou WHERE contato = k[3]), 'com o rxsync.tudo desligado, a visão mostrou';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.tudo';
  UPDATE ml.estado_geral SET parado = true WHERE id;
  ASSERT NOT EXISTS (SELECT 1 FROM consulta.como_chegou WHERE contato = k[3]), 'com o parar tudo, a visão mostrou';
  UPDATE ml.estado_geral SET parado = false WHERE id;
  ASSERT EXISTS (SELECT 1 FROM consulta.como_chegou WHERE contato = k[3]), 'religada, a RXSync sumiu da visão';
  ASSERT (SELECT reloptions @> ARRAY['security_barrier=true'] FROM pg_class WHERE oid = 'consulta.como_chegou'::regclass),
    'a visão perdeu a security_barrier';
END;
$t$;
ROLLBACK;
