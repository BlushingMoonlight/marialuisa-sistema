-- Teste: a regra única da resposta do negócio no 94 e no 96 (sql/362 e sql/363, DEC-629, travas 93 e 113). Dados inventados. O 401 seguido do 202
-- entrega; o 500, o 502, o 504, o 404 sem corpo e o 2xx sem o recebido tentam de novo; o 400 com o erro do contrato termina; a desistência é em 7
-- dias na fila; o código e o HMAC só saem quando termina; o aviso é no primeiro 401 e na 5ª tentativa; o "pare" perdido volta à fila uma vez só,
-- com a hora de verdade; as funções de antes não perdem nada enquanto o 94 e o 96 novos não sobem, e depois saem.
BEGIN;
CREATE FUNCTION pg_temp.h(i integer) RETURNS text LANGUAGE sql AS $$ SELECT encode(sha256(('t362 ' || i)::bytea), 'hex') $$;
CREATE FUNCTION pg_temp.contato(i integer, p_marca text, p_ref text) RETURNS bigint LANGUAGE sql AS $$
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (ml.missao_permanente(p_marca), 'pessoa', 'Pessoa Inventada', '5511934' || '362' || lpad(i::text, 3, '0'), pg_temp.h(i), 'site', 'inventado', 'consentimento (teste)', 'respondeu', true,
          p_ref, p_marca, CASE p_marca WHEN 'rxsync' THEN 2 ELSE 3 END) RETURNING id $$;
-- O mesmo resultado dos dois lados: a saída e o lead usam a mesma regra.
CREATE FUNCTION pg_temp.nova(p_ref text) RETURNS bigint LANGUAGE sql AS $$
  INSERT INTO ml.saidas_negocio (marca, motivo, ref_externa, telefone_hmac) VALUES ('rxsync', 'pare', p_ref, pg_temp.h(99)) RETURNING id $$;
DO $t$
DECLARE s bigint; k bigint; x record; r jsonb; n integer;
BEGIN
  UPDATE ml.touch_points SET construido = true, ligado = true WHERE nome IN ('rxsync.saida', 'rxsync.lead', 'avx.saida');
  -- 1. A regra.
  FOR x IN SELECT * FROM (VALUES
    (202, '{"recebido": true}', 'entregue'), (200, '{"recebido": true, "duplicado": true}', 'entregue'), (200, NULL, 'reenvia'), (200, '{"recebido": false}', 'reenvia'),
    (200, '{"recebido": "true"}', 'reenvia'), (204, '{}', 'reenvia'), (400, '{"erro": "campo"}', 'erro'), (403, '{"erro": "tipo_nao_permitido"}', 'erro'), (404, '{"erro": "lead_desconhecido"}', 'erro'),
    (409, '{"erro": "evento_id_repetido"}', 'erro'), (410, '{"erro": "saiu"}', 'erro'), (422, '{"erro": "contato"}', 'erro'), (400, NULL, 'reenvia'), (403, '{}', 'reenvia'), (404, '{"erro": null}', 'reenvia'),
    (404, '{"erro": ""}', 'reenvia'), (401, '{"erro": "chave"}', 'reenvia'), (408, NULL, 'reenvia'), (429, '{"erro": "limite"}', 'reenvia'), (500, '{"erro": "indisponivel"}', 'reenvia'), (502, NULL, 'reenvia'),
    (503, '{"erro": "desligado"}', 'reenvia'), (504, NULL, 'reenvia'), (302, NULL, 'reenvia'), (0, NULL, 'reenvia')) v(c, b, e) LOOP
    ASSERT ml.resposta_do_negocio(x.c, x.b::jsonb) = x.e, format('%s %s: %s', x.c, x.b, ml.resposta_do_negocio(x.c, x.b::jsonb));
  END LOOP;

  -- 2. A saída: o 401 avisa na primeira vez, cala na segunda, guarda o código, e o 202 entrega.
  s := pg_temp.nova('CLI-3621');
  r := ml.saidas_a_enviar('rxsync', 20);
  ASSERT ml.saida_resultado(s, 401, '{"erro": "chave"}') = 'avisa', 'o primeiro 401 não avisou';
  ASSERT ml.saida_resultado(s, 401, '{"erro": "chave"}') = 'reenvia', 'o 401 avisou de novo';
  ASSERT (SELECT estado = 'pendente' AND ref_externa = 'CLI-3621' AND telefone_hmac IS NOT NULL AND terminada_em IS NULL AND ultimo_codigo = 401 FROM ml.saidas_negocio WHERE id = s), 'o 401 tirou o código';
  ASSERT ml.saida_resultado(s, 202, '{"recebido": true}') = 'entregue', 'o 202 depois do 401';
  ASSERT (SELECT ref_externa IS NULL AND telefone_hmac IS NULL AND terminada_em IS NOT NULL FROM ml.saidas_negocio WHERE id = s), 'a entregue guardou o código';
  -- O 500 e o corpo que falta: calado até a 4ª, avisa na 5ª e só nela.
  s := pg_temp.nova('CLI-3622');
  FOR n IN 1..6 LOOP
    UPDATE ml.saidas_negocio SET proxima_em = now() WHERE id = s; PERFORM ml.saidas_a_enviar('rxsync', 20);
    ASSERT ml.saida_resultado(s, CASE WHEN n % 2 = 0 THEN 500 ELSE 200 END, NULL) = CASE WHEN n = 5 THEN 'avisa' ELSE 'reenvia' END, 'a tentativa ' || n;
  END LOOP;
  ASSERT (SELECT ref_externa = 'CLI-3622' FROM ml.saidas_negocio WHERE id = s), 'o 500 tirou o código';
  -- O 400 com o erro termina e tira o código.
  ASSERT ml.saida_resultado(s, 400, '{"erro": "campo", "campo": "dados"}') = 'erro', 'o 400 do contrato';
  ASSERT (SELECT ref_externa IS NULL AND telefone_hmac IS NULL AND ultimo_codigo = 400 FROM ml.saidas_negocio WHERE id = s), 'o erro guardou o código';
  -- A desistência: 7 dias na fila, e não desde o "pare".
  s := pg_temp.nova('CLI-3623');
  UPDATE ml.saidas_negocio SET ocorrido_em = now() - interval '20 days', entrou_em = now() - interval '6 days 23 hours' WHERE id = s;
  ASSERT ml.saidas_a_enviar('rxsync', 20)->>'desistiu' = '0' AND ml.saida_resultado(s, 502, NULL) = 'reenvia', 'desistiu antes dos 7 dias na fila';
  UPDATE ml.saidas_negocio SET entrou_em = now() - interval '7 days 1 minute' WHERE id = s;
  ASSERT ml.saida_resultado(s, 401, '{"erro": "chave"}') = 'desistiu', 'não desistiu em 7 dias';
  ASSERT (SELECT ref_externa IS NULL AND telefone_hmac IS NULL FROM ml.saidas_negocio WHERE id = s), 'a desistência guardou o código';

  -- 3. O lead, pela mesma regra.
  k := pg_temp.contato(1, 'rxsync', 'CHAT-3621');
  INSERT INTO ml.leads_negocio (marca, contato_id, estado_lead, ref_externa) VALUES ('rxsync', k, 'respondeu', 'CHAT-3621') RETURNING id INTO s;
  FOREACH n IN ARRAY ARRAY[500, 502, 504, 404] LOOP ASSERT ml.lead_resultado(s, n, NULL) = 'reenvia', 'o lead com ' || n; END LOOP;
  ASSERT ml.lead_resultado(s, 401, '{"erro": "chave"}') = 'avisa' AND ml.lead_resultado(s, 401, NULL) = 'reenvia', 'o 401 do lead';
  ASSERT (SELECT ref_externa = 'CHAT-3621' FROM ml.leads_negocio WHERE id = s), 'o lead perdeu o código';
  ASSERT ml.lead_resultado(s, 202, '{"recebido": true}') = 'entregue', 'o lead não entregou';
  ASSERT (SELECT ref_externa IS NULL FROM ml.leads_negocio WHERE id = s), 'o lead entregue guardou o código';
  UPDATE ml.leads_negocio SET estado = 'pendente', ref_externa = 'CHAT-3621', terminada_em = NULL, ocorrido_em = now() - interval '8 days' WHERE id = s;
  ASSERT ml.lead_resultado(s, 503, NULL) = 'desistiu', 'o lead não desistiu';
  ASSERT (SELECT ref_externa IS NULL FROM ml.leads_negocio WHERE id = s), 'a desistência do lead guardou o código';

  -- 4. As funções de antes já saíram (sql/363).
  ASSERT to_regprocedure('ml.saida_resultado(bigint, integer)') IS NULL AND to_regprocedure('ml.lead_resultado(bigint, integer)') IS NULL, 'ficou a função de antes';

  -- 5. O que se perdeu antes. 1: a saída terminou no 401. 2: entregou. 3: o "pare" recente sem linha. 4: o velho sem linha. 5: o velho que terminou no erro.
  -- 6: na AVX. 7: sem código. 8: deixou o telefone de novo depois. 9: ainda na fila. 10: a saída do "pare" falhou e a do CRM (o LEAD-) entregou.
  DELETE FROM ml.leads_negocio; DELETE FROM ml.saidas_negocio; DELETE FROM ml.contatos WHERE id = k;
  UPDATE ml.touch_points SET ligado = false WHERE nome IN ('rxsync.saida', 'avx.saida');
  FOR n IN 1..10 LOOP
    k := pg_temp.contato(n, CASE n WHEN 6 THEN 'avx' ELSE 'rxsync' END, CASE n WHEN 7 THEN NULL ELSE 'CLI-3620' || n END);
    INSERT INTO ml.bloqueios (numero_hmac, quando) VALUES (pg_temp.h(n), now() - CASE WHEN n IN (4, 5) THEN interval '40 days' ELSE interval '9 days' END - n * interval '1 minute');
    IF n = 8 THEN INSERT INTO ml.origens_do_contato (contato_id, marca, evento, consentimento, base_legal) VALUES (k, 'rxsync', 'site.teste', true, 'inventado'); END IF;
  END LOOP;
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.saida', 'avx.saida');
  INSERT INTO ml.saidas_negocio (marca, motivo, estado, ultimo_codigo, ocorrido_em, terminada_em, ref_externa)
  SELECT 'rxsync', 'pare', v.e, v.c, b.quando, CASE WHEN v.e <> 'pendente' THEN now() END, CASE WHEN v.e = 'pendente' THEN 'CLI-36209' END
  FROM (VALUES (1, 'erro', 401), (2, 'entregue', 202), (5, 'erro', 401), (8, 'erro', 401), (9, 'pendente', NULL), (10, 'erro', 401), (10, 'entregue', 202)) v(i, e, c) JOIN ml.bloqueios b ON b.numero_hmac = pg_temp.h(v.i);
END
$t$;
\i sql/362_o_aviso_ao_negocio_nao_se_perde.sql
DO $t$
DECLARE r jsonb; s bigint; antes integer;
BEGIN
  ASSERT (SELECT array_agg(ref_externa ORDER BY ref_externa) FROM ml.saidas_negocio WHERE estado = 'pendente') = ARRAY['CLI-36201', 'CLI-36203', 'CLI-36205', 'CLI-36209'],
    'voltou à fila: ' || (SELECT string_agg(ref_externa, ', ' ORDER BY ref_externa) FROM ml.saidas_negocio WHERE estado = 'pendente');
  ASSERT (SELECT telefone_hmac = pg_temp.h(5) AND ocorrido_em < now() - interval '39 days' AND entrou_em > now() - interval '1 minute' FROM ml.saidas_negocio WHERE ref_externa = 'CLI-36205'), 'a hora do refeito';
  -- O velho não desiste na primeira leitura, e a RXSync recebe a hora de verdade.
  r := ml.saidas_a_enviar('rxsync', 20);
  ASSERT r->>'desistiu' = '0' AND jsonb_array_length(r->'avisos') >= 3, 'a vez dos refeitos: ' || r::text;
  -- Entregues, a segunda aplicação não repete ninguém.
  FOR s IN SELECT id FROM ml.saidas_negocio WHERE estado = 'pendente' LOOP PERFORM ml.saida_resultado(s, 202, '{"recebido": true}'); END LOOP;
  -- As funções de antes, entre o SQL e o workflow: o 401 não perde o código e o 94 de antes para com erro; o 2xx entrega.
  s := pg_temp.nova('CLI-3629');
  ASSERT ml.saida_resultado(s, 401) = 'erro' AND ml.saida_resultado(s, 409) = 'reenvia', 'a de antes: ' || s;
  ASSERT (SELECT estado = 'pendente' AND ref_externa = 'CLI-3629' FROM ml.saidas_negocio WHERE id = s), 'a de antes tirou o código';
  ASSERT ml.saida_resultado(s, 202) = 'entregue', 'a de antes não entregou';
END
$t$;
\i sql/362_o_aviso_ao_negocio_nao_se_perde.sql
\i sql/363_sai_o_resultado_sem_o_corpo.sql
DO $t$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM ml.saidas_negocio WHERE estado = 'pendente'), 'a segunda aplicação repetiu o aviso';
  ASSERT to_regprocedure('ml.saida_resultado(bigint, integer)') IS NULL AND to_regprocedure('ml.lead_resultado(bigint, integer)') IS NULL, 'o 363 não tirou';
END
$t$;
ROLLBACK;
