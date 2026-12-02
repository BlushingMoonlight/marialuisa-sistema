-- Teste: a noção de tempo (DEC-139). A conversa que vai à IA traz o momento exato de cada mensagem: a do contato,
-- quando chegou; a dela, quando saiu. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; k bigint; m bigint; s bigint; h text := encode(sha256('tempo1'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Gráfica de teste','numero','11 98765-' || '0401','numero_hmac',h,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  k := (SELECT id FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint);
  s := ml.enfileirar_resposta(k, 'Oi, queria um orçamento', 'texto');
  UPDATE ml.mensagens SET estado = 'enviada', criada_em = now() - interval '5 days', enviada_em = now() - interval '4 days' WHERE id = s;
  m := (ml.receber_mensagem(h, h, false, 'Oi, desculpa a demora', 'texto', '{}')->>'mensagem_id')::bigint;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('orcamento', 'manual', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  r := ml.contexto_da_resposta(m, NULL);
  ASSERT (r->'conversa'->0->>'em')::timestamptz BETWEEN now() - interval '4 days 1 minute' AND now() - interval '3 days 23 hours', 'a dela sem o momento em que saiu: ' || COALESCE(r->'conversa'->0->>'em', '(nada)');
  ASSERT (r->'conversa'->1->>'em')::timestamptz > now() - interval '1 minute', 'a do contato sem o momento em que chegou';
  ASSERT r->'conversa'->0->>'quando' ~ '^[0-9]{2}/[0-9]{2} [0-9]{2}:[0-9]{2}$', 'o quando de antes sumiu';
  -- A resposta dela que ainda está na fila vai sem hora de envio, marcada como não saída.
  PERFORM ml.enfileirar_resposta(k, 'Claro, mando já', 'texto');
  r := ml.contexto_da_resposta(m, NULL);
  ASSERT (SELECT bool_or(x->>'em' IS NULL AND (x->>'saiu')::boolean = false) FROM jsonb_array_elements(r->'conversa') x), 'a da fila veio como se tivesse saído';
END
$t$;
ROLLBACK;
