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
  ASSERT (r->>'na_fila') IS NULL, 'a resposta da IA passou do teto';
  -- A saída continua valendo acima do teto.
  r := ml.receber_mensagem(h, h, false, 'Não quero mais mensagens', 'texto', '{}');
  ASSERT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = h), 'a saída não valeu acima do teto';
  -- Uma hora depois, abaixo de 20 na hora e de 60 no dia, o teto libera (para outro contato, que não saiu).
  ASSERT NOT ml.passou_do_teto(-1), 'o teto de um contato sem mensagens';
  UPDATE ml.mensagens SET criada_em = now() - interval '2 hours' WHERE contato_id = k;
  ASSERT NOT ml.passou_do_teto(k), 'o teto não liberou depois de uma hora';
  -- 60 no dia seguram, mesmo espalhadas (as 20 de antes foram descartadas pela saída).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, criada_em)
  SELECT k, h, 'saida', 'x', 'texto', 'enviada', now() - interval '3 hours' FROM generate_series(1, 60);
  ASSERT ml.passou_do_teto(k), 'o teto do dia não segurou';
END
$t$;
ROLLBACK;
