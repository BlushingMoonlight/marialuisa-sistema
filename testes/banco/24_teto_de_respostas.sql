-- Teste: o teto de respostas por contato (DEC-115): 40 mensagens automáticas seguidas não recebem 40 respostas; acima
-- de 20 numa hora (ou 60 num dia), ela para, avisa o Jean uma vez e a saída continua valendo. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; i int; respostas int := 0; avisos int := 0; h text := encode(sha256('teto1'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Robô de teste','numero','11 98765-0201','numero_hmac',h,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m);
  -- 40 mensagens seguidas, cada uma respondida pela IA quando o servidor deixa.
  FOR i IN 1..40 LOOP
    r := ml.receber_mensagem(h, h, false, 'Mensagem de teste ' || i, 'texto', '{}');
    IF r->>'aviso' = 'teto_de_respostas' THEN avisos := avisos + 1; END IF;
    IF r->>'acao' = 'ia' THEN
      r := ml.gravar_resposta((r->>'mensagem_id')::bigint, k, 'Resposta ' || i, NULL, NULL, NULL, 'respondeu');
      IF (r->>'na_fila') IS NOT NULL THEN respostas := respostas + 1; END IF;
    END IF;
  END LOOP;
  ASSERT respostas = 20, 'as respostas passaram do teto: ' || respostas;
  ASSERT avisos = 1, 'o aviso do teto não saiu uma vez só: ' || avisos;
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE contato_id = k AND direcao = 'entrada') = 40, 'as mensagens acima do teto não ficaram guardadas';
  -- A resposta fixa também para.
  r := ml.receber_mensagem(h, h, false, 'Você é um robô?', 'texto', '{}');
  ASSERT r->>'acao' = 'nada', 'a resposta fixa passou do teto: ' || r::text;
  -- A resposta que a IA escreveu enquanto o contato passava do teto não entra na fila.
  r := ml.gravar_resposta((SELECT max(id) FROM ml.mensagens WHERE contato_id = k AND direcao = 'entrada'), k, 'Mais uma', NULL, NULL, NULL, 'respondeu');
  ASSERT (r->>'ok')::boolean AND (r->>'na_fila') IS NULL, 'a resposta da IA passou do teto: ' || r::text;
  -- O aviso do teto não apaga o "quer fechar" da mesma resposta: com o dia do aviso ainda livre, vem o "quer fechar", e
  -- o aviso do teto sai na chamada seguinte.
  DELETE FROM ml.tetos_avisados WHERE contato_id = k;
  r := ml.gravar_resposta((SELECT max(id) FROM ml.mensagens WHERE contato_id = k AND direcao = 'entrada'), k, 'Vou confirmar', NULL, NULL, NULL, 'quer_fechar');
  ASSERT r->>'aviso' = 'quer_fechar', 'o teto apagou o quer fechar: ' || r::text;
  r := ml.gravar_resposta((SELECT max(id) FROM ml.mensagens WHERE contato_id = k AND direcao = 'entrada'), k, 'Mais uma vez', NULL, NULL, NULL, 'quer_fechar');
  ASSERT r->>'aviso' = 'teto_de_respostas', 'o aviso do teto não saiu na chamada seguinte: ' || r::text;
  -- Os números citados numa mensagem acima do teto continuam anotados (travas 9 e 24).
  PERFORM ml.receber_mensagem(h, h, false, 'Liga para este número', 'texto', ARRAY[encode(sha256('citado'::bytea), 'hex')]);
  ASSERT EXISTS (SELECT 1 FROM ml.numeros_citados WHERE numero_hmac = encode(sha256('citado'::bytea), 'hex')), 'o número citado acima do teto não foi anotado';
  -- A saída continua valendo acima do teto.
  r := ml.receber_mensagem(h, h, false, 'Não quero mais mensagens', 'texto', '{}');
  ASSERT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = h), 'a saída não valeu acima do teto';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND estado = 'na_fila'), 'a saída não descartou as respostas na fila';
  -- Uma hora depois, abaixo de 20 na hora e de 60 no dia, o teto libera (para outro contato, que não saiu).
  ASSERT NOT ml.passou_do_teto(-1), 'o teto de um contato sem mensagens';
  UPDATE ml.mensagens SET criada_em = now() - interval '2 hours' WHERE contato_id = k;
  ASSERT NOT ml.passou_do_teto(k), 'o teto não liberou depois de uma hora';
  -- 59 no dia não seguram; 60 seguram, mesmo espalhadas (as 20 de antes foram descartadas pela saída).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em)
  SELECT k, h, 'saida', 'x', 'texto', 'enviada', now() - interval '3 hours' FROM generate_series(1, 59);
  ASSERT NOT ml.passou_do_teto(k), '59 no dia seguraram';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em) VALUES (k, h, 'saida', 'x', 'texto', 'enviada', now() - interval '3 hours');
  ASSERT ml.passou_do_teto(k), 'o teto do dia não segurou';
  -- As mensagens de lote (a primeira mensagem, o recado do Jean) não contam.
  UPDATE ml.mensagens SET lote_id = (SELECT min(id) FROM ml.lotes WHERE missao_id = m) WHERE contato_id = k AND direcao = 'saida';
  ASSERT NOT ml.passou_do_teto(k), 'as mensagens de lote contaram no teto';
END
$t$;
ROLLBACK;
