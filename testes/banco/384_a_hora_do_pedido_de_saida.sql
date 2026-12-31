-- Teste do sql/384 (DEC-638; travas 93 e 171): a saída que esperou o código da RXSync leva a hora em que a pessoa pediu, e não a da resposta. Dados inventados.
BEGIN;
DO $t$
DECLARE h text := encode(sha256('t384'::bytea), 'hex'); pid bigint; pediu timestamptz := now() - interval '6 days 20 hours'; m text; s ml.saidas_negocio;
BEGIN
  FOREACH m IN ARRAY ARRAY['pare', 'esquecer'] LOOP
    INSERT INTO ml.crm_pessoas (numero_hmac, quem, estado, corpo) VALUES (h, 'veio', 'a_registrar', '{"pessoa": {"nome": "Pessoa Inventada"}}') RETURNING id INTO pid;
    PERFORM ml.crm_apagar(h, m);
    ASSERT (SELECT estado = 'a_sair' AND mudou_em = now() FROM ml.crm_pessoas WHERE id = pid), 'o pedido não guardou a hora';
    -- O pedido foi há quase 7 dias. A RXSync fora do ar não muda a hora; a resposta vem agora.
    UPDATE ml.crm_pessoas SET mudou_em = pediu WHERE id = pid;
    ASSERT ml.crm_resultado('p' || pid, 0, NULL) = 'reenvia' AND ml.crm_resultado('p' || pid, 503, '{}') = 'reenvia' AND (SELECT mudou_em = pediu FROM ml.crm_pessoas WHERE id = pid), 'a espera mudou a hora';
    ASSERT ml.crm_resultado('p' || pid, 200, jsonb_build_object('recebido', true, 'lead', 'LEAD-000384')) = 'saiu', 'o código que chegou';
    SELECT * INTO s FROM ml.saidas_negocio WHERE marca = 'rxsync' AND ref_externa = 'LEAD-000384' AND motivo = m;
    ASSERT s.ocorrido_em = pediu AND s.estado = 'pendente' AND s.telefone_hmac = h, 'a hora da saída: ' || COALESCE(s.ocorrido_em::text, 'nada');
    ASSERT (ml.envelope_da_saida(s)->>'ocorrido_em')::timestamptz = date_trunc('second', pediu), 'o envelope: ' || ml.envelope_da_saida(s)::text;
    ASSERT NOT EXISTS (SELECT 1 FROM ml.crm_pessoas WHERE id = pid), 'a linha ficou';
    -- Os 7 dias contam da entrada na fila: 6 dias depois dela ainda tenta, e a hora que vai continua a do pedido; depois dos 7, desiste.
    UPDATE ml.saidas_negocio SET ocorrido_em = pediu - interval '6 days', na_fila_em = now() - interval '6 days' WHERE id = s.id;
    PERFORM ml.saidas_a_enviar('rxsync', 1);
    ASSERT ml.saida_resultado(s.id, 503, '{}') IN ('reenvia', 'avisa') AND (SELECT estado = 'pendente' FROM ml.saidas_negocio WHERE id = s.id), 'desistiu antes da hora';
    UPDATE ml.saidas_negocio SET na_fila_em = now() - interval '7 days 1 minute' WHERE id = s.id;
    PERFORM ml.saidas_a_enviar('rxsync', 1);
    ASSERT (SELECT estado = 'desistiu' AND ref_externa IS NULL FROM ml.saidas_negocio WHERE id = s.id), 'não desistiu nos 7 dias';
  END LOOP;
END
$t$;
ROLLBACK;
