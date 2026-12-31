-- 384_a_hora_do_pedido_de_saida.sql — O pessoa.saiu que esperou o código da RXSync leva a hora em que a pessoa pediu (DEC-638; travas 93 e 171).
-- Quem usa: o 63, na resposta da RXSync ao registro de quem já tinha pedido para sair (o estado a_sair), e o 94, que manda a saída.
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: não. Nada sai a contato e nada liga.
-- O que é: a ml.crm_resultado punha a saída na fila sem o ocorrido_em, e valia a hora da resposta. O p.mudou_em é a hora em que a ml.crm_apagar
--   guardou o pedido, e nada o muda enquanto a linha espera. Os 7 dias de tentativa contam da entrada na fila (a coluna nova na_fila_em), para quem
--   esperou o código não ficar com menos tempo de entrega; a saída de sempre não a usa, porque entra na fila na hora do pedido.
-- Função recriada a partir da última versão: crm_resultado (342), saidas_a_enviar (090), saida_resultado (362).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.saidas_negocio ADD COLUMN IF NOT EXISTS na_fila_em timestamptz;
COMMENT ON COLUMN ml.saidas_negocio.na_fila_em IS 'Quando entrou na fila, se foi depois do pedido (esperou o código da RXSync); os 7 dias de tentativa contam daqui. Vazia: contam do ocorrido_em (DEC-638).';

CREATE OR REPLACE FUNCTION ml.crm_resultado(p_id text, p_codigo integer, p_corpo jsonb)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_id bigint; v_cod integer := CASE WHEN p_codigo BETWEEN 100 AND 999 THEN p_codigo ELSE 0 END; p ml.crm_pessoas; f ml.crm_fila; v_lead text; v_erro text := COALESCE(p_corpo->>'erro', ''); v_espera boolean;
BEGIN
  IF COALESCE(p_id, '') !~ '^[pf][0-9]{1,18}$' THEN RETURN 'nada'; END IF;
  v_id := substr(p_id, 2)::bigint;
  -- Fora do ar, desligado, no limite ou com a chave errada: nada se perde, tenta de novo.
  v_espera := v_cod IN (0, 401, 408, 429) OR v_cod >= 500;
  IF left(p_id, 1) = 'p' THEN
    SELECT * INTO p FROM ml.crm_pessoas WHERE id = v_id AND estado IN ('a_registrar', 'a_sair') FOR UPDATE;
    IF NOT FOUND THEN RETURN 'nada'; END IF;
    IF v_espera THEN UPDATE ml.crm_pessoas SET ultimo_codigo = CASE WHEN ultimo_codigo = 0 THEN 0 ELSE v_cod END WHERE id = p.id; RETURN 'reenvia'; END IF;
    v_lead := CASE WHEN v_cod BETWEEN 200 AND 299 AND p_corpo->>'lead' ~ '^LEAD-[0-9]{6,18}$' THEN p_corpo->>'lead' END;
    IF p.estado = 'a_sair' THEN
      IF v_lead IS NOT NULL THEN
        -- A hora é a do pedido da pessoa, e não a da resposta da RXSync, que pode vir dias depois (DEC-638).
        INSERT INTO ml.saidas_negocio (marca, motivo, ref_externa, telefone_hmac, ocorrido_em, na_fila_em) VALUES ('rxsync', p.motivo_saida, v_lead, p.numero_hmac, p.mudou_em, now()) ON CONFLICT (marca, ref_externa, motivo) DO NOTHING;
      END IF;
      DELETE FROM ml.crm_pessoas WHERE id = p.id;
      RETURN 'saiu';
    END IF;
    IF v_cod = 410 THEN
      DELETE FROM ml.crm_fila WHERE pessoa_id = p.id;
      UPDATE ml.crm_pessoas SET estado = 'saiu', corpo = NULL, ultimo_codigo = v_cod, mudou_em = now() WHERE id = p.id;
      RETURN 'saiu';
    END IF;
    IF v_lead IS NULL OR EXISTS (SELECT 1 FROM ml.crm_pessoas q WHERE q.lead = v_lead AND q.id <> p.id) THEN
      UPDATE ml.crm_pessoas SET estado = CASE WHEN v_erro = 'procurados_desligado' THEN 'recusada' ELSE 'erro' END, corpo = NULL, ultimo_codigo = v_cod, mudou_em = now() WHERE id = p.id;
      -- O que esperava por ela volta pela carga.
      DELETE FROM ml.crm_fila WHERE pessoa_id = p.id AND estado = 'pendente';
      RETURN CASE WHEN v_erro = 'procurados_desligado' THEN 'recusada' ELSE 'erro' END;
    END IF;
    UPDATE ml.crm_pessoas SET estado = 'registrada', lead = v_lead, versao = NULL, corpo = NULL, ultimo_codigo = v_cod, mudou_em = now() WHERE id = p.id;
    -- Só no primeiro registro (DEC-602): no de novo, a "outra" pode ser do Jean.
    -- A ação que nasceu com o registro (a "decidir o próximo passo" da carga) não é escolha do Jean: ela pode trocar pela que já tem marcada.
    PERFORM ml.crm_guardar_retrato(p.id, p_corpo->'retrato', true, COALESCE((p_corpo->>'novo') = 'true', p.carga AND p.lead IS NULL AND p_corpo->'retrato'->>'acao' = 'outra'));
    RETURN 'entregue';
  END IF;

  SELECT * INTO f FROM ml.crm_fila WHERE id = v_id AND estado = 'pendente' FOR UPDATE;
  IF NOT FOUND THEN RETURN 'nada'; END IF;
  SELECT * INTO p FROM ml.crm_pessoas WHERE id = f.pessoa_id FOR UPDATE;
  IF v_espera THEN UPDATE ml.crm_fila SET ultimo_codigo = v_cod WHERE id = f.id; RETURN 'reenvia'; END IF;
  IF v_cod BETWEEN 200 AND 299 OR (v_cod = 409 AND v_erro = 'versao_velha') THEN
    UPDATE ml.crm_fila SET estado = 'entregue', corpo = NULL, ultimo_codigo = v_cod, terminada_em = now() WHERE id = f.id;
    -- O que ela mesma passou ao Jean não é um "Eu cuido" dele, também quando o fato foi sem a próxima ação (não era o último) e foi a RXSync que
    -- criou a "responder". Se ele já era o dono, a ação é dele.
    PERFORM ml.crm_guardar_retrato(p.id, p_corpo->'retrato', v_cod = 409, v_cod <> 409 AND (COALESCE(f.corpo->'dados'->'proxima'->>'dono' = 'jean', false)
      OR (f.corpo->'dados'->>'o_que' = 'passou_ao_jean' AND p.dono IS DISTINCT FROM 'jean' AND p_corpo->'retrato'->>'acao' = 'responder')));
    -- No 409, o fato ficou, mas o "de quem é" foi recusado: o Jean tinha mexido antes de ela saber. Com o retrato novo, ela diz de novo, se ainda for
    -- verdade, no máximo 3 vezes seguidas; o que ele pegou para si fica dele.
    IF v_cod = 409 AND f.repetida < 3 THEN
      SELECT * INTO p FROM ml.crm_pessoas WHERE id = f.pessoa_id;
      IF p.dono = 'maria' AND ml.crm_precisa_jean(p.id) IS NOT NULL THEN v_id := ml.crm_anotar(p.contato_id, 'passou_ao_jean', now());
      ELSIF p.dono = 'jean' AND p.acao_id = p.passada_acao_id AND COALESCE(p.precisa_jean, '') NOT IN ('so_jean', 'eu_quis') AND ml.crm_precisa_jean(p.id) IS NULL THEN v_id := ml.crm_anotar(p.contato_id, 'resolvido', now());
      ELSE v_id := NULL; END IF;
      UPDATE ml.crm_fila SET repetida = f.repetida + 1 WHERE id = v_id;
    END IF;
    RETURN 'entregue';
  ELSIF v_cod = 410 THEN
    DELETE FROM ml.crm_fila WHERE pessoa_id = p.id;
    UPDATE ml.crm_pessoas SET estado = 'saiu', lead = NULL, versao = NULL, relacao = NULL, etapa_codigo = NULL, motivo_codigo = NULL, temperatura = NULL, dono = NULL, acao_id = NULL, acao = NULL,
      acao_em = NULL, teste_fim = NULL, preco_combinado = NULL, cliente_id = NULL, passada_acao_id = NULL, desconhecido = false, diferente_desde = NULL, mudou_em = now() WHERE id = p.id;
    RETURN 'saiu';
  ELSIF v_cod = 404 AND f.sem_lead = 0 THEN
    -- A RXSync não conhece o código: registra de novo e repete este fato uma vez, com outro id, porque o corpo muda.
    UPDATE ml.crm_fila SET sem_lead = 1, corpo = NULL, evento_id = gen_random_uuid(), tentativas = 0, proxima_em = now(), ultimo_codigo = v_cod WHERE id = f.id;
    UPDATE ml.crm_pessoas SET estado = 'a_registrar', lead = NULL, versao = NULL, evento_id = gen_random_uuid(), corpo = NULL, tentativas = 0, proxima_em = now(), ultimo_codigo = NULL, mudou_em = now() WHERE id = p.id;
    RETURN 'registrar';
  ELSIF v_cod = 400 AND v_erro = 'campo' AND (p_corpo->>'campo' IN ('dados.precisa_jean', 'dados.mostrou') OR (p_corpo->>'campo' = 'dados.o_que' AND f.o_que IN ('resolvido', 'retorno_marcado', 'interesse', 'reuniao'))) THEN
    -- A RXSync ainda não conhece este campo novo (DEC-602): ele deixa de ir por um dia, e o fato vai sem ele. O fato que é todo novo é dispensado.
    UPDATE ml.crm_estado SET recusado_em = now(), recusados = recusados || CASE p_corpo->>'campo' WHEN 'dados.o_que' THEN 'o_que.' || COALESCE(f.corpo->'dados'->>'o_que', f.o_que) ELSE p_corpo->>'campo' END WHERE id
      AND NOT CASE p_corpo->>'campo' WHEN 'dados.o_que' THEN 'o_que.' || COALESCE(f.corpo->'dados'->>'o_que', f.o_que) ELSE p_corpo->>'campo' END = ANY (recusados);
    IF p_corpo->>'campo' = 'dados.o_que' THEN UPDATE ml.crm_fila SET estado = 'dispensado', corpo = NULL, ultimo_codigo = v_cod, terminada_em = now() WHERE id = f.id;
    ELSE UPDATE ml.crm_fila SET corpo = NULL, evento_id = gen_random_uuid(), tentativas = 0, proxima_em = now(), ultimo_codigo = v_cod WHERE id = f.id; END IF;
    RETURN 'sem_o_campo';
  END IF;
  UPDATE ml.crm_fila SET estado = 'erro', corpo = NULL, ultimo_codigo = v_cod, terminada_em = now() WHERE id = f.id;
  RETURN 'erro';
END
$fn$;

CREATE OR REPLACE FUNCTION ml.saidas_a_enviar(p_marca text, p_limite integer)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb; v_desistiu integer;
BEGIN
  DELETE FROM ml.saidas_negocio WHERE marca = p_marca AND estado <> 'pendente' AND terminada_em < now() - interval '30 days';
  UPDATE ml.saidas_negocio SET estado = 'desistiu', ref_externa = NULL, telefone_hmac = NULL, terminada_em = now()
  WHERE marca = p_marca AND estado = 'pendente' AND COALESCE(na_fila_em, ocorrido_em) < now() - interval '7 days';
  GET DIAGNOSTICS v_desistiu = ROW_COUNT;
  IF NOT ml.saida_ligada(p_marca) THEN RETURN jsonb_build_object('avisos', '[]'::jsonb, 'desistiu', v_desistiu); END IF;
  WITH vez AS (
    SELECT s.id FROM ml.saidas_negocio s
    WHERE s.marca = p_marca AND s.estado = 'pendente' AND s.proxima_em <= now()
    ORDER BY s.id LIMIT GREATEST(1, LEAST(COALESCE(p_limite, 20), 50)) FOR UPDATE SKIP LOCKED
  ), marcadas AS (
    UPDATE ml.saidas_negocio s SET tentativas = s.tentativas + 1,
      proxima_em = now() + LEAST(interval '1 minute' * power(2, LEAST(s.tentativas, 11)), interval '24 hours')
    FROM vez WHERE s.id = vez.id
    RETURNING s.id
  )
  -- O envelope não usa as colunas que a marcação mudou: a linha de antes serve.
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', x.id, 'corpo', ml.envelope_da_saida(x)) ORDER BY x.id), '[]') INTO v
  FROM ml.saidas_negocio x JOIN marcadas m ON m.id = x.id;
  RETURN jsonb_build_object('avisos', v, 'desistiu', v_desistiu);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.saida_resultado(p_id bigint, p_codigo integer, p_corpo jsonb)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE s ml.saidas_negocio; v_cod integer := CASE WHEN p_codigo BETWEEN 100 AND 999 THEN p_codigo ELSE 0 END; v_estado text;
BEGIN
  SELECT * INTO s FROM ml.saidas_negocio WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR s.estado <> 'pendente' THEN RETURN 'nada'; END IF;
  v_estado := ml.resposta_do_negocio(v_cod, p_corpo);
  IF v_estado = 'reenvia' AND COALESCE(s.na_fila_em, s.ocorrido_em) < now() - interval '7 days' THEN v_estado := 'desistiu'; END IF;
  IF v_estado = 'reenvia' THEN
    UPDATE ml.saidas_negocio SET ultimo_codigo = v_cod WHERE id = p_id;
    RETURN CASE WHEN ml.avisa_o_reenvio(v_cod, s.ultimo_codigo, s.tentativas) THEN 'avisa' ELSE 'reenvia' END;
  END IF;
  UPDATE ml.saidas_negocio SET estado = v_estado, ultimo_codigo = v_cod, ref_externa = NULL, telefone_hmac = NULL,
    terminada_em = now() WHERE id = p_id;
  RETURN v_estado;
END
$fn$;
