-- Dados inventados. Teste: as mensagens que ficaram sem resposta porque o "Gravar a resposta" do 21 falhava (sql/220,
-- DEC-466) voltam ao 05: só a mais nova de cada contato, sem nada dela depois, de contato ativo e missão em andamento,
-- dentro das datas; a respondida, a de antes, a de fora das datas e a de quem saiu ficam como estavam.
BEGIN;
DO $t$
DECLARE
  prx bigint; ka bigint; kb bigint; kc bigint; a1 bigint; a2 bigint; b1 bigint; c1 bigint; n integer;
  h text[] := ARRAY(SELECT encode(sha256(convert_to('falhou224-' || i, 'UTF8')), 'hex') FROM generate_series(1, 3) i);
BEGIN
  prx := ml.missao_permanente('rxsync');
  ASSERT (SELECT estado FROM ml.missoes WHERE id = prx) = 'em_andamento', 'a missão do teste não está em andamento';
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio)
  VALUES (prx, 'pessoa', 'Ana Inventada', '5548988224001', h[1], 'site', 'teste', 'teste', 'rxsync', 2) RETURNING id INTO ka;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio)
  VALUES (prx, 'pessoa', 'Beto Inventado', '5548988224002', h[2], 'site', 'teste', 'teste', 'rxsync', 2) RETURNING id INTO kb;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio)
  VALUES (prx, 'pessoa', 'Caio Inventado', '5548988224003', h[3], 'site', 'teste', 'teste', 'rxsync', 2) RETURNING id INTO kc;
  -- A: duas sem resposta; só a mais nova volta.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (ka, h[1], 'entrada', 'Oi', 'recebida') RETURNING id INTO a1;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (ka, h[1], 'entrada', 'Tem preço?', 'recebida') RETURNING id INTO a2;
  -- B: respondida (uma mensagem dela depois): fica.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (kb, h[2], 'entrada', 'Oi', 'recebida') RETURNING id INTO b1;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (kb, h[2], 'saida', 'Oi, tudo bem?', 'enviada');
  -- C: saiu: fica.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (kc, h[3], 'entrada', 'Oi', 'recebida') RETURNING id INTO c1;
  UPDATE ml.contatos SET estado = 'saiu' WHERE id = kc;

  -- Fora das datas: nada.
  n := ml.retomar_respostas_que_falharam(now() - interval '2 days', now() - interval '1 day');
  ASSERT n = 0 AND (SELECT estado FROM ml.mensagens WHERE id = a2) = 'recebida', 'marcou fora das datas';
  ASSERT ml.retomar_respostas_que_falharam(NULL, now()) = 0, 'marcou sem data';
  n := ml.retomar_respostas_que_falharam(now() - interval '1 hour', now() + interval '1 minute');
  ASSERT n = 1, 'marcou ' || n || ', esperava 1';
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = a2) = 'sem_resposta_ia', 'a mais nova não voltou';
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = a1) = 'recebida', 'a de antes voltou';
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = b1) = 'recebida', 'a respondida voltou';
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = c1) = 'recebida', 'a de quem saiu voltou';
  -- O 05 pega a que voltou.
  ASSERT EXISTS (SELECT 1 FROM ml.retomar_sem_resposta_ia() r WHERE r.mensagem_id = a2), 'o 05 não pegou a mensagem';
  -- De novo: nada muda.
  ASSERT ml.retomar_respostas_que_falharam(now() - interval '1 hour', now() + interval '1 minute') = 0, 'marcou de novo';
END
$t$;
ROLLBACK;
