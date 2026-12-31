-- 386_garantia_e_resposta_do_crm.sql — Os anos da garantia pelo fato da AVX (sql/386) e a resposta do CRM pela regra única (sql/387), DEC-640.
BEGIN;
DO $t$
DECLARE av bigint; mi bigint; k bigint; pid bigint; fid bigint; v text; h text := encode(sha256('garantia386'), 'hex');
BEGIN
  INSERT INTO ml.missoes (papel, negocio, marca, estado, objetivo, publico, em_nome_de, aprovar_antes) VALUES ('prospeccao', 'avx', 'avx', 'em_andamento', 'teste 386', 'teste', 'a AVX', true) RETURNING id INTO av;
  FOREACH v IN ARRAY ARRAY['São 5 anos de garantia, com check-ups', 'A garantia de 5 anos cobre a mão de obra', 'A equipe te conta da garantia'] LOOP
    ASSERT ml.conferir_venda(v, av, NULL) = '{}', 'barrou a publicada: ' || v;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['São 6 anos de garantia', 'garantia de dez anos', '15 anos de garantia', 'garantia vitalícia', 'São 5 anos de garantia, e depois 10 anos de garantia'] LOOP
    ASSERT ml.conferir_venda(v, av, NULL) = '{claim_proibido}', 'passou a que não é dela: ' || v;
  END LOOP;
  UPDATE ml.conhecimento SET fatos = fatos || '{"garantia": "6 anos de garantia"}' WHERE marca = 'avx' AND atual;
  ASSERT ml.conferir_venda('São 6 anos de garantia', av, NULL) = '{}' AND ml.conferir_venda('São 5 anos de garantia', av, NULL) = '{claim_proibido}', 'a garantia que mudou';
  UPDATE ml.conhecimento SET fatos = fatos - 'garantia' WHERE marca = 'avx' AND atual;
  ASSERT ml.conferir_venda('São 5 anos de garantia', av, NULL) = '{claim_proibido}', 'sem o fato';

  -- O CRM: sem o "recebido" ou o "erro" do contrato, o fato e o registro esperam; com eles, terminam.
  INSERT INTO ml.missoes (papel, negocio, marca, estado, objetivo, publico, em_nome_de, aprovar_antes) VALUES ('prospeccao', 'rxsync', 'rxsync', 'em_andamento', 'teste 386', 'teste', 'a RXSync', true) RETURNING id INTO mi;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
    VALUES (mi, 'pessoa', 'Pessoa 386', '55999' || '99990386', h, 'site', 'teste 386', 'pediu contato', 'respondeu', 'rxsync', 4) RETURNING id INTO k;
  INSERT INTO ml.crm_pessoas (numero_hmac, contato_id, quem, estado, lead) VALUES (h, k, 'veio', 'registrada', 'LEAD-000386')
    ON CONFLICT (numero_hmac) DO UPDATE SET estado = 'registrada', lead = 'LEAD-000386' RETURNING id INTO pid;
  DELETE FROM ml.crm_fila WHERE pessoa_id = pid;
  INSERT INTO ml.crm_fila (pessoa_id, tipo, o_que) VALUES (pid, 'crm.atividade', 'escreveu') RETURNING id INTO fid;
  ASSERT ml.crm_resultado('f' || fid, 200, NULL) = 'reenvia' AND ml.crm_resultado('f' || fid, 200, '{}') = 'reenvia' AND ml.crm_resultado('f' || fid, 404, NULL) = 'reenvia'
     AND ml.crm_resultado('f' || fid, 404, '{"message": "not registered"}') = 'reenvia' AND ml.crm_resultado('f' || fid, 403, NULL) = 'reenvia' AND ml.crm_resultado('f' || fid, 400, '{}') = 'reenvia', 'terminou sem o corpo do contrato';
  ASSERT (SELECT estado = 'pendente' FROM ml.crm_fila WHERE id = fid) AND (SELECT lead IS NOT NULL FROM ml.crm_pessoas WHERE id = pid), 'mexeu no fato que espera';
  ASSERT ml.crm_resultado('f' || fid, 202, '{"recebido": true}') = 'entregue', 'o entregue';
  UPDATE ml.crm_pessoas SET estado = 'a_registrar', lead = NULL WHERE id = pid;
  ASSERT ml.crm_resultado('p' || pid, 404, NULL) = 'reenvia' AND ml.crm_resultado('p' || pid, 400, '{"erro": "campo"}') = 'erro', 'o registro';
END
$t$;
ROLLBACK;
