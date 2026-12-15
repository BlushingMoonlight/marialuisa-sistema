-- Teste: na prospecção, a missão encerrada só responde, para tudo (sql/202, DEC-437, sobre a DEC-434; trava 52).
-- Dados inventados. O retorno da proposta não sai depois do fim; a conversa que acontece segue; depois da janela de
-- silêncio, a relação fecha sem esperar a data do retorno; o aviso diz que a missão acabou; a missão em andamento segue.
BEGIN;
DO $t$
DECLARE
  m bigint; m2 bigint; k bigint; k2 bigint; k3 bigint; k4 bigint; p bigint; p2 bigint; p3 bigint; p4 bigint;
  rel bigint; rel2 bigint; rel3 bigint; rel4 bigint; r jsonb;
  h4 text := encode(sha256('encerrada202d'::bytea), 'hex');
  h text := encode(sha256('encerrada202a'::bytea), 'hex'); h2 text := encode(sha256('encerrada202b'::bytea), 'hex');
  h3 text := encode(sha256('encerrada202c'::bytea), 'hex');
  todo_dia jsonb := '{"dias":[1,2,3,4,5,6,7]}';
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, janela, retornos)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', false, todo_dia, 1) RETURNING id INTO m;
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, janela, retornos)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', false, todo_dia, 1) RETURNING id INTO m2;

  -- Três relações inventadas: a proposta enviada e o "agora não" com data, na missão que vai encerrar; e um interessado
  -- na missão que segue em andamento.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (m, 'empresa', 'Empresa Inventada 202', '5548944202001', h, 'pesquisa', 'Inventada', 'Legítimo interesse (art. 7º, IX, da LGPD)', 'respondeu', false)
  RETURNING id, pessoa_id INTO k, p;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (m, 'empresa', 'Outra Inventada 202', '5548944202002', h2, 'pesquisa', 'Inventada', 'Legítimo interesse (art. 7º, IX, da LGPD)', 'respondeu', false)
  RETURNING id, pessoa_id INTO k2, p2;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (m2, 'empresa', 'Terceira Inventada 202', '5548944202003', h3, 'pesquisa', 'Inventada', 'Legítimo interesse (art. 7º, IX, da LGPD)', 'respondeu', true)
  RETURNING id, pessoa_id INTO k3, p3;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo)
  VALUES (m, 'empresa', 'Quarta Inventada 202', '5548944202004', h4, 'pesquisa', 'Inventada', 'Legítimo interesse (art. 7º, IX, da LGPD)', 'respondeu', false)
  RETURNING id, pessoa_id INTO k4, p4;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k4, h4, 'entrada', 'Uma resposta inventada.', 'recebida', now() - interval '10 minutes'),
         (k, h, 'entrada', 'Uma resposta inventada.', 'recebida', now() - interval '1 day'),
         (k2, h2, 'entrada', 'Uma resposta inventada.', 'recebida', now() - interval '1 day'),
         (k3, h3, 'entrada', 'Uma resposta inventada.', 'recebida', now() - interval '1 day');
  SELECT id INTO rel FROM ml.relacoes WHERE pessoa_id = p AND tipo = 'venda_rxsync';
  IF rel IS NULL THEN
    INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id) VALUES (p, 'venda_rxsync', 'proposta_enviada', k) RETURNING id INTO rel;
  END IF;
  SELECT id INTO rel2 FROM ml.relacoes WHERE pessoa_id = p2 AND tipo = 'venda_rxsync';
  IF rel2 IS NULL THEN
    INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id) VALUES (p2, 'venda_rxsync', 'agora_nao', k2) RETURNING id INTO rel2;
  END IF;
  SELECT id INTO rel3 FROM ml.relacoes WHERE pessoa_id = p3 AND tipo = 'venda_rxsync';
  IF rel3 IS NULL THEN
    INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id) VALUES (p3, 'venda_rxsync', 'interessado', k3) RETURNING id INTO rel3;
  END IF;
  SELECT id INTO rel4 FROM ml.relacoes WHERE pessoa_id = p4 AND tipo = 'venda_rxsync';
  IF rel4 IS NULL THEN
    INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id) VALUES (p4, 'venda_rxsync', 'interessado', k4) RETURNING id INTO rel4;
  END IF;
  -- Um interessado que escreveu há 10 minutos: a conversa está acontecendo.
  UPDATE ml.relacoes SET etapa = 'interessado', contato_id = k4, aberta = true, fim = NULL, retornos_feitos = 0,
    retornos_parados = false, retorno_base_em = now() - interval '10 minutes' WHERE id = rel4;
  PERFORM ml.agendar_retorno(rel4);
  -- A proposta enviada hoje (o retorno da proposta, DEC-186, vence 3 dias úteis depois) e o "agora não" para daqui a
  -- dois meses: as duas datas ainda por vir.
  UPDATE ml.relacoes SET etapa = 'proposta_enviada', contato_id = k, aberta = true, fim = NULL, retornos_feitos = 0,
    retornos_parados = false, retorno_base_em = now() WHERE id = rel;
  UPDATE ml.relacoes SET etapa = 'agora_nao', contato_id = k2, aberta = true, fim = NULL, retornos_feitos = 0,
    retornos_parados = false, volta_em = (now() + interval '60 days')::date, retorno_base_em = now() WHERE id = rel2;
  UPDATE ml.relacoes SET etapa = 'interessado', contato_id = k3, aberta = true, fim = NULL, retornos_feitos = 0,
    retornos_parados = false, retorno_base_em = now() WHERE id = rel3;
  PERFORM ml.agendar_retorno(rel); PERFORM ml.agendar_retorno(rel2); PERFORM ml.agendar_retorno(rel3);
  ASSERT (SELECT retorno_em > now() FROM ml.relacoes WHERE id = rel), 'o retorno da proposta não ficou para depois';
  ASSERT (SELECT retorno_em > now() + interval '30 days' FROM ml.relacoes WHERE id = rel2), 'o agora não sem a data';

  -- 1. Com a missão em andamento, nada muda: a proposta tem o retorno, e nada fecha antes da data.
  ASSERT ml.retornos_maximos(rel) = 1, 'a missão em andamento perdeu o retorno da proposta';
  ASSERT NOT ml.prospeccao_encerrada(rel), 'a missão em andamento contou como encerrada';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id IN (rel, rel2, rel3)), 'algo saiu antes da data';
  ASSERT NOT (ml.fim_dos_retornos(rel)->>'ok')::boolean, 'a missão em andamento fechou a proposta';

  -- 2. A missão encerrada só responde, para tudo (DEC-437): o retorno da proposta também para.
  UPDATE ml.missoes SET estado = 'encerrada' WHERE id = m;
  ASSERT ml.prospeccao_encerrada(rel) AND ml.prospeccao_encerrada(rel2), 'a missão encerrada não contou';
  ASSERT ml.retornos_maximos(rel) = 0 AND ml.retornos_maximos(rel2) = 0, 'a missão encerrada ainda tem retorno';
  UPDATE ml.relacoes SET retorno_em = now() - interval '1 minute' WHERE id = rel;
  ASSERT NOT ml.retorno_vale(rel), 'o retorno da proposta ainda vale com a missão encerrada';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) f WHERE f.acao = 'retorno' AND f.relacao_id IN (rel, rel2)),
         'a missão encerrada mandou um retorno';
  PERFORM ml.agendar_retorno(rel);

  -- 3. A conversa que está acontecendo segue (DEC-184): nada fecha antes da janela de silêncio de sempre.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id IN (rel, rel2, rel4)),
         'fechou antes do silêncio';
  ASSERT NOT (ml.fim_dos_retornos(rel4)->>'ok')::boolean, 'fechou quem escreveu há 10 minutos';
  ASSERT (SELECT aberta FROM ml.relacoes WHERE id = rel4), 'o interessado que conversa perdeu o acompanhamento';

  -- 4. Passado o silêncio (a última mensagem há 10 dias), a relação fecha sem esperar a data do retorno que não vem mais
  -- (o retorno da proposta daqui a 2 dias, o "agora não" daqui a 2 meses; trava 52).
  UPDATE ml.relacoes SET retorno_base_em = now() - interval '10 days', retorno_em = now() + interval '2 days' WHERE id = rel;
  UPDATE ml.relacoes SET retorno_base_em = now() - interval '10 days' WHERE id = rel2;
  ASSERT (SELECT retorno_em > now() + interval '30 days' FROM ml.relacoes WHERE id = rel2), 'o agora não perdeu a data';
  ASSERT (SELECT count(*) FROM ml.retornos_a_fazer(10) f WHERE f.acao = 'fim' AND f.relacao_id IN (rel, rel2)) = 2,
         'a relação da missão encerrada ficou esperando a data';
  -- A proposta enviada (lead em diante): o aviso ao Jean, dizendo que a missão acabou.
  r := ml.fim_dos_retornos(rel);
  ASSERT r->>'aviso' = 'fim_dos_retornos' AND (r->>'missao_encerrada')::boolean AND (r->>'missao_id')::bigint = m, 'o fim da proposta: ' || r::text;
  ASSERT (SELECT NOT aberta AND fim = 'fim_dos_retornos' AND etapa = 'proposta_enviada' FROM ml.relacoes WHERE id = rel), 'a proposta não fechou como fim dos retornos';
  ASSERT EXISTS (SELECT 1 FROM ml.atividades a WHERE a.relacao_id = rel AND a.tipo = 'fim' AND a.texto LIKE '%a missão acabou%'),
         'a linha do tempo não diz que a missão acabou';
  -- O "agora não" (antes do lead): perdido, sem aviso, como no fim de sempre.
  r := ml.fim_dos_retornos(rel2);
  ASSERT (r->>'ok')::boolean AND r->>'aviso' IS NULL, 'o agora não avisou: ' || r::text;
  ASSERT (SELECT NOT aberta AND etapa = 'perdido' FROM ml.relacoes WHERE id = rel2), 'o agora não ficou aberto';
  -- Fechada, não fecha de novo.
  ASSERT NOT (ml.fim_dos_retornos(rel)->>'ok')::boolean, 'fechou duas vezes';

  -- 5. A outra missão, em andamento, segue como antes.
  ASSERT (SELECT aberta FROM ml.relacoes WHERE id = rel3), 'a missão em andamento perdeu a relação';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = rel3), 'a missão em andamento fechou antes da data';

  -- 6. O aviso continua dizendo quem é (DEC-435): o detalhe com o "missao_encerrada" do 61 ainda acha o contato.
  r := ml.contexto_do_aviso('fim_dos_retornos', m::text, jsonb_build_object('contato', k, 'missao_encerrada', true)::text);
  ASSERT r->>'nome' = 'Empresa Inventada 202' AND r->>'final' = '2001', 'o contexto do fim: ' || COALESCE(r::text, 'nulo');
END
$t$;
ROLLBACK;
