-- Teste: a missão encerrada que fecha a escalada tira a pausa do contato (DEC-432, trava 130), fora a permanente, sem
-- mexer na conversa segurada nem na escalada de outra missão; a que nasceu depois do fim
-- continua esperando. Dados inventados.
BEGIN;
DO $t$
DECLARE
  h1 text := encode(sha256(convert_to('pausa200a', 'UTF8')), 'hex');
  h2 text := encode(sha256(convert_to('pausa200b', 'UTF8')), 'hex');
  h3 text := encode(sha256(convert_to('pausa200c', 'UTF8')), 'hex');
  r jsonb; m bigint; m2 bigint; k1 bigint; k2 bigint; k3 bigint; e1 bigint; e2 bigint; e3 bigint; msg bigint;
BEGIN
  PERFORM ml.marcar_numero(true);
  UPDATE ml.estado_geral SET parado = false, ia_parada = false;
  r := ml.criar_missao(jsonb_build_object('objetivo','o','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        jsonb_build_array(
          jsonb_build_object('tipo','pessoa','nome','Fulana Pausa Exemplo','numero','11 3456-74' || '01','numero_hmac',h1,'origem','indicacao_jean','origem_detalhe','s','base_legal','b'),
          jsonb_build_object('tipo','pessoa','nome','Beltrano Pausa Exemplo','numero','11 3456-74' || '02','numero_hmac',h2,'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
  ASSERT (r->>'ok')::boolean, 'a missão: ' || r::text;
  m := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m;
  SELECT id INTO k1 FROM ml.contatos WHERE numero_hmac = h1;
  SELECT id INTO k2 FROM ml.contatos WHERE numero_hmac = h2;
  UPDATE ml.contatos SET estado = 'contatado', ativo = true WHERE missao_id = m;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k1, h1, 'entrada', 'texto inventado', 'recebida') RETURNING id INTO msg;
  e1 := (ml.escalar_pedido_de_dados(k1, msg)->>'escalada_id')::bigint;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k2, h2, 'entrada', 'texto inventado', 'recebida') RETURNING id INTO msg;
  e2 := (ml.escalar_pedido_de_dados(k2, msg)->>'escalada_id')::bigint;
  ASSERT (SELECT bool_and(pausado_em IS NOT NULL) FROM ml.contatos WHERE id IN (k1, k2)), 'a escalada não pausou';
  -- A conversa do segundo também está segurada pelo Projeto: a marca dela fica.
  UPDATE ml.contatos SET segurada_em = now() WHERE id = k2;

  -- Outra missão, com uma escalada esperando, que não muda.
  r := ml.criar_missao(jsonb_build_object('objetivo','o2','publico','p','em_nome_de','o Jean','aprovar_antes',true,
         'janela', '{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Ciclana Pausa Exemplo','numero','11 3456-74' || '03','numero_hmac',h3,'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
  m2 := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = m2;
  SELECT id INTO k3 FROM ml.contatos WHERE numero_hmac = h3;
  UPDATE ml.contatos SET estado = 'contatado', ativo = true WHERE id = k3;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k3, h3, 'entrada', 'texto inventado', 'recebida') RETURNING id INTO msg;
  e3 := (ml.escalar_pedido_de_dados(k3, msg)->>'escalada_id')::bigint;

  -- 1. Encerrar a missão fecha as escaladas dela e tira a pausa dos contatos (DEC-432); a segurada fica segurada.
  PERFORM ml.encerrar_missao(m, 'encerrar', false, NULL);
  ASSERT (SELECT bool_and(estado = 'fechada' AND fechada_por = 'missao_encerrada') FROM ml.escaladas WHERE id IN (e1, e2)), 'não fechou';
  ASSERT (SELECT bool_and(pausado_em IS NULL) FROM ml.contatos WHERE id IN (k1, k2)), 'a pausa ficou';
  ASSERT (SELECT segurada_em IS NOT NULL FROM ml.contatos WHERE id = k2), 'tirou a conversa segurada pelo Projeto';
  ASSERT (SELECT estado FROM ml.escaladas WHERE id = e3) = 'esperando' AND (SELECT pausado_em IS NOT NULL FROM ml.contatos WHERE id = k3),
         'mexeu na escalada ou na pausa de outra missão';
  -- O "libera a escalada N" diz que ela responde uma vez (o contato não está mais pausado).
  r := ml.pedir_liberar_contato(e1, NULL);
  ASSERT r->>'motivo' = 'fechada' AND NOT (r->>'pausado')::boolean AND NOT (r->>'segurada')::boolean, 'o libera da fechada: ' || r::text;
  -- A conversa segurada pelo Projeto não recebe resposta: o "libera" diz isso, nunca "eu respondo uma vez".
  r := ml.pedir_liberar_contato(e2, NULL);
  ASSERT r->>'motivo' = 'fechada' AND (r->>'segurada')::boolean, 'o libera da fechada com a conversa segurada: ' || r::text;

  -- 2. A permanente encerrada não fecha nem tira a pausa (ela reabre com o lead novo, DEC-365).
  UPDATE ml.missoes SET permanente = true WHERE id = m2;
  UPDATE ml.missoes SET estado = 'encerrada', encerrada_em = now() WHERE id = m2;
  ASSERT (SELECT estado FROM ml.escaladas WHERE id = e3) = 'esperando' AND (SELECT pausado_em IS NOT NULL FROM ml.contatos WHERE id = k3),
         'a permanente fechou ou tirou a pausa';

  -- 3. A escalada que nasceu depois do fim (a pessoa voltou a escrever e pediu os dados, LGPD) fica esperando o Jean, com o contato pausado.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k1, h1, 'entrada', 'texto inventado', 'recebida') RETURNING id INTO msg;
  e1 := (ml.escalar_pedido_de_dados(k1, msg)->>'escalada_id')::bigint;
  UPDATE ml.escaladas SET criada_em = now() + interval '1 minute' WHERE id = e1;   -- na mesma transação, now() não anda
  ASSERT (SELECT e.estado = 'esperando' AND k.pausado_em IS NOT NULL FROM ml.escaladas e JOIN ml.contatos k ON k.id = e.contato_id WHERE e.id = e1), 'a escalada de depois do fim não espera o Jean';
END
$t$;
ROLLBACK;
