-- Teste: a mensagem por iniciativa dela que ficou velha na fila (sql/089, DEC-277). A mensagem pedida, a cobrança e a
-- vez da retomada vão marcadas; a marcada de mais de 24 horas só sai da fila, com as partes, e nunca volta ao 21 para
-- responder de novo à última mensagem da pessoa; a mensagem pedida fica parada pelo prazo; a mais nova sai, também
-- depois de uma pausa; a resposta comum continua voltando ao 21. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; mp bigint; k bigint; k3 bigint; k4 bigint; p bigint; v bigint; f record;
  chave_rx text := encode(sha256(convert_to('chave-inventada-do-rxsync-94', 'UTF8')), 'hex');
  tel text := '5511934' || '560' || '941'; tel3 text := '5511934' || '560' || '943'; tel4 text := '5511934' || '560' || '944';
  h text := encode(sha256('velha94a'::bytea), 'hex'); h3 text := encode(sha256('velha94c'::bytea), 'hex');
  h4 text := encode(sha256('velha94d'::bytea), 'hex');
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  arq text := E'# Conhecimento da Maria: RXSync\n\n## A marca\n- link oficial: https://rxsync.exemplo.com.br/contratar\n\n'
    || E'## Os modelos de mensagem\n'
    || E'### indicacao-mes-ganho\n- risco: baixo\n- texto: Oi! A clínica que você indicou entrou, e o seu próximo mês fica por nossa conta.\n'
    || E'### aviso-inventado\n- texto: Oi! Um aviso inventado da RXSync.\n';
  ev jsonb;
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', chave_rx, '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas) VALUES ('rxsync', 'abc1294', arq, '{}', 0);
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.mensagem_pedido', 'rxsync.conhecimento');
  mp := ml.missao_permanente('rxsync');
  UPDATE ml.missoes SET janela = NULL WHERE id = mp;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mp, 'pessoa', 'Dona Inventada', tel, h, 'cliente', 'inventado', 'execução do contrato (teste)', 'respondeu', true, 'CLI-941', 'rxsync', 2)
  RETURNING id INTO k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (mp, 'pessoa', 'Terceira Inventada', tel3, h3, 'cliente', 'inventado', 'execução do contrato (teste)', 'respondeu', true, 'rxsync', 2)
  RETURNING id INTO k3;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (mp, 'pessoa', 'Quarta Inventada', tel4, h4, 'cliente', 'inventado', 'execução do contrato (teste)', 'respondeu', true, 'rxsync', 2)
  RETURNING id INTO k4;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, texto, estado, criada_em) VALUES
    (k, h, 'entrada', 'texto', 'oi', 'recebida', now() - interval '3 days'),
    (k3, h3, 'entrada', 'texto', 'oi', 'recebida', now() - interval '3 days'),
    (k4, h4, 'entrada', 'texto', 'oi', 'recebida', now() - interval '3 days');

  -- 1. A mensagem pedida vai à fila marcada.
  ev := jsonb_build_object('versao', 1, 'evento_id', '4b7e1c2a-9d1f-4c55-8c1e-000000000941', 'tipo', 'mensagem.pedido',
          'ocorrido_em', agora, 'ref_externa', 'CLI-941', 'pessoa', jsonb_build_object('telefone', tel),
          'dados', jsonb_build_object('modelo', 'indicacao-mes-ganho'));
  r := ml.api_receber_evento(chave_rx, ev, 400, h);
  PERFORM ml.api_trabalhar_eventos();
  SELECT id, mensagem_id INTO p, v FROM ml.mensagens_pedidas WHERE contato_id = k;
  ASSERT v IS NOT NULL AND (SELECT iniciativa FROM ml.mensagens WHERE id = v) = 'pedida', 'a pedida não foi marcada';

  -- 2. Mais de 24 horas na fila (a missão pausada): só sai da fila; o 21 não é chamado; o pedido para pelo prazo.
  UPDATE ml.mensagens SET criada_em = now() - interval '25 hours', sai_depois_de = NULL WHERE id = v;
  FOR f IN SELECT * FROM ml.fila_para_enviar(10, ARRAY['', '']) LOOP
    ASSERT f.contato_id IS DISTINCT FROM k, 'a pedida velha voltou ao 21 ou saiu: ' || f.acao;
  END LOOP;
  ASSERT (SELECT estado = 'descartada' AND motivo = 'iniciativa_velha' FROM ml.mensagens WHERE id = v), 'a pedida velha ficou na fila';
  ASSERT (SELECT estado = 'parada' AND motivo = 'prazo' FROM ml.mensagens_pedidas WHERE id = p), 'o pedido não parou pelo prazo';

  -- 3. A mais nova sai, também depois de uma pausa (não responde a nada).
  r := ml.api_receber_evento(chave_rx, ev || '{"evento_id": "4b7e1c2a-9d1f-4c55-8c1e-000000000942", "dados": {"modelo": "aviso-inventado"}}', 400, h);
  PERFORM ml.api_trabalhar_eventos();
  SELECT mensagem_id INTO v FROM ml.mensagens_pedidas WHERE contato_id = k AND modelo = 'aviso-inventado';
  UPDATE ml.mensagens SET criada_em = now() - interval '2 hours', sai_depois_de = NULL WHERE id = v;
  UPDATE ml.missoes SET retomada_em = now() - interval '1 minute' WHERE id = mp;
  SELECT * INTO f FROM ml.fila_para_enviar(10, ARRAY['', '']) x WHERE x.contato_id = k;
  ASSERT f.acao = 'enviar' AND f.mensagem_id = v, 'a pedida nova depois da pausa: ' || COALESCE(f.acao, '(nada)');
  UPDATE ml.missoes SET retomada_em = NULL WHERE id = mp;

  -- 4. A resposta comum velha continua voltando ao 21 (DEC-145).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, tipo, texto, estado, criada_em)
  VALUES (k3, h3, 'saida', 'texto', 'Resposta inventada.', 'na_fila', now() - interval '25 hours') RETURNING id INTO v;
  SELECT * INTO f FROM ml.fila_para_enviar(10, ARRAY['', '']) x WHERE x.contato_id = k3;
  ASSERT f.acao = 'reescrever', 'a resposta velha não voltou ao 21: ' || COALESCE(f.acao, '(nada)');

  -- 5. A vez da retomada em duas partes, velha: as duas saem da fila, sem reescrever.
  v := ml.enfileirar_resposta(k4, E'Oi, tudo bem?\n\nVi que você começou o cadastro.', 'texto');
  PERFORM ml.marcar_iniciativa(v, 'retomada');
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE (id = v OR parte_de = v) AND iniciativa = 'retomada') = 2, 'as partes não foram marcadas';
  UPDATE ml.mensagens SET criada_em = now() - interval '25 hours', sai_depois_de = NULL WHERE id = v OR parte_de = v;
  FOR f IN SELECT * FROM ml.fila_para_enviar(10, ARRAY['', '']) LOOP
    ASSERT f.contato_id IS DISTINCT FROM k4, 'a retomada velha voltou ao 21 ou saiu: ' || f.acao;
  END LOOP;
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE (id = v OR parte_de = v) AND estado = 'descartada' AND motivo = 'iniciativa_velha') = 2, 'as partes ficaram';

  -- 6. Quem marca: a cobrança no 61 e a vez da retomada no 21.
  ASSERT pg_get_functiondef('ml.retomadas_a_fazer(integer)'::regprocedure) LIKE '%marcar_iniciativa(v_fila, ''cobranca'')%', 'a cobrança não marca';
  ASSERT pg_get_functiondef('ml.gravar_retomada(bigint, text)'::regprocedure) LIKE '%marcar_iniciativa(v_fila, ''retomada'')%', 'a retomada não marca';
END
$t$;
ROLLBACK;
