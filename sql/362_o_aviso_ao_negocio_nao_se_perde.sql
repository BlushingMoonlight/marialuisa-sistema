-- 362_o_aviso_ao_negocio_nao_se_perde.sql. O que é: uma regra só para o que o 94 (a pessoa saiu) e o 96 (o lead andou) fazem com a resposta da
--   RXSync (DEC-629, ADR 0026, travas 93 e 113, travado). Antes, a chave errada (401) por um minuto apagava o código da pessoa e perdia o "pare".
--   - Entregue: só 2xx com `recebido: true`. Definitivo: 400, 403, 404, 409, 410 e 422, só com o `erro` do contrato no corpo. Todo o resto,
--     401 inclusive, tenta de novo com a espera dobrada, por até 7 dias.
--   - O código sai da fila só na entrega, no erro definitivo ou na desistência (as conferências das tabelas continuam as mesmas).
--   - O 401 e o 403 sem o `erro` avisam na primeira vez; o resto, na 5ª: o estado `avisa` faz o 94 e o 96 pararem com erro, e o 01 anota.
-- Quem usa: o 94 e o 96, com as funções de 3 argumentos. As de 2 ficam só até eles trocarem, já sem perder nada, e saem no sql/363.
-- Apaga dado: não. Pode rodar de novo: sim.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A regra, uma só ----------
CREATE OR REPLACE FUNCTION ml.resposta_do_negocio(p_codigo integer, p_corpo jsonb)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN p_codigo BETWEEN 200 AND 299 AND p_corpo->'recebido' = 'true'::jsonb THEN 'entregue'
    WHEN p_codigo IN (400, 403, 404, 409, 410, 422) AND jsonb_typeof(p_corpo->'erro') = 'string' AND btrim(p_corpo->>'erro') <> '' THEN 'erro'
    ELSE 'reenvia' END;
$fn$;
COMMENT ON FUNCTION ml.resposta_do_negocio(integer, jsonb) IS 'A regra única da resposta do negócio (DEC-629, ADR 0026): entregue só com 2xx e recebido = true; erro só com 400, 403, 404, 409, 410 ou 422 e o erro do contrato no corpo; todo o resto reenvia, 401 inclusive.';
REVOKE ALL ON FUNCTION ml.resposta_do_negocio(integer, jsonb) FROM PUBLIC;

-- Avisa agora? A chave recusada (401 ou 403), na primeira vez seguida; o resto, na 5ª tentativa.
CREATE OR REPLACE FUNCTION ml.avisa_o_reenvio(p_codigo integer, p_antes integer, p_tentativas integer)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_codigo IN (401, 403) THEN COALESCE(p_antes, 0) NOT IN (401, 403) ELSE p_tentativas = 5 END;
$fn$;
COMMENT ON FUNCTION ml.avisa_o_reenvio(integer, integer, integer) IS 'O envio que vai tentar de novo avisa agora? O 401 e o 403, na primeira vez; o resto, na 5ª tentativa (DEC-629).';
REVOKE ALL ON FUNCTION ml.avisa_o_reenvio(integer, integer, integer) FROM PUBLIC;

-- ---------- 2. A saída (o 94) ----------
COMMENT ON COLUMN ml.saidas_negocio.estado IS 'pendente, entregue (2xx com recebido = true), erro (400, 403, 404, 409, 410 ou 422 com o erro do contrato) ou desistiu (7 dias sem entregar), DEC-629.';
COMMENT ON COLUMN ml.leads_negocio.estado IS 'pendente, entregue (2xx com recebido = true), erro (400, 403, 404, 409, 410 ou 422 com o erro do contrato) ou desistiu (7 dias sem entregar), DEC-629.';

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
  IF v_estado = 'reenvia' AND s.ocorrido_em < now() - interval '7 days' THEN v_estado := 'desistiu'; END IF;
  IF v_estado = 'reenvia' THEN
    UPDATE ml.saidas_negocio SET ultimo_codigo = v_cod WHERE id = p_id;
    RETURN CASE WHEN ml.avisa_o_reenvio(v_cod, s.ultimo_codigo, s.tentativas) THEN 'avisa' ELSE 'reenvia' END;
  END IF;
  UPDATE ml.saidas_negocio SET estado = v_estado, ultimo_codigo = v_cod, ref_externa = NULL, telefone_hmac = NULL,
    terminada_em = now() WHERE id = p_id;
  RETURN v_estado;
END
$fn$;
COMMENT ON FUNCTION ml.saida_resultado(bigint, integer, jsonb) IS 'Workflow 94: a resposta decide pela ml.resposta_do_negocio. Devolve entregue, erro, desistiu (7 dias), reenvia ou avisa (reenvia, e o 94 para com erro); o código e o HMAC saem só quando termina (DEC-629, trava 93).';
REVOKE ALL ON FUNCTION ml.saida_resultado(bigint, integer, jsonb) FROM PUBLIC;

-- A de antes, só até o 94 novo subir (minutos): ela não vê o corpo, então só o 2xx termina. O "avisa" vira "erro", que é o que o 94 de antes conhece.
CREATE OR REPLACE FUNCTION ml.saida_resultado(p_id bigint, p_codigo integer)
RETURNS text
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE r WHEN 'avisa' THEN 'erro' ELSE r END
  FROM ml.saida_resultado(p_id, p_codigo, CASE WHEN p_codigo BETWEEN 200 AND 299 THEN '{"recebido": true}'::jsonb END) r;
$fn$;
COMMENT ON FUNCTION ml.saida_resultado(bigint, integer) IS 'Só até o 94 com o corpo da resposta subir; sai no sql/363 (DEC-629).';
REVOKE ALL ON FUNCTION ml.saida_resultado(bigint, integer) FROM PUBLIC;

-- ---------- 3. O lead (o 96) ----------
CREATE OR REPLACE FUNCTION ml.lead_resultado(p_id bigint, p_codigo integer, p_corpo jsonb)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE s ml.leads_negocio; v_cod integer := CASE WHEN p_codigo BETWEEN 100 AND 999 THEN p_codigo ELSE 0 END; v_estado text;
BEGIN
  SELECT * INTO s FROM ml.leads_negocio WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR s.estado <> 'pendente' THEN RETURN 'nada'; END IF;
  v_estado := ml.resposta_do_negocio(v_cod, p_corpo);
  IF v_estado = 'reenvia' AND s.ocorrido_em < now() - interval '7 days' THEN v_estado := 'desistiu'; END IF;
  IF v_estado = 'reenvia' THEN
    UPDATE ml.leads_negocio SET ultimo_codigo = v_cod WHERE id = p_id;
    RETURN CASE WHEN ml.avisa_o_reenvio(v_cod, s.ultimo_codigo, s.tentativas) THEN 'avisa' ELSE 'reenvia' END;
  END IF;
  UPDATE ml.leads_negocio SET estado = v_estado, ultimo_codigo = v_cod, ref_externa = NULL, terminada_em = now() WHERE id = p_id;
  RETURN v_estado;
END
$fn$;
COMMENT ON FUNCTION ml.lead_resultado(bigint, integer, jsonb) IS 'Workflow 96: a resposta decide pela ml.resposta_do_negocio. Devolve entregue, erro, desistiu (7 dias), reenvia ou avisa (reenvia, e o 96 para com erro); o código do lead sai só quando termina (DEC-629, trava 113).';
REVOKE ALL ON FUNCTION ml.lead_resultado(bigint, integer, jsonb) FROM PUBLIC;

-- A de antes, só até o 96 novo subir (minutos), como a da saída.
CREATE OR REPLACE FUNCTION ml.lead_resultado(p_id bigint, p_codigo integer)
RETURNS text
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE r WHEN 'avisa' THEN 'erro' ELSE r END
  FROM ml.lead_resultado(p_id, p_codigo, CASE WHEN p_codigo BETWEEN 200 AND 299 THEN '{"recebido": true}'::jsonb END) r;
$fn$;
COMMENT ON FUNCTION ml.lead_resultado(bigint, integer) IS 'Só até o 96 com o corpo da resposta subir; sai no sql/363 (DEC-629).';
REVOKE ALL ON FUNCTION ml.lead_resultado(bigint, integer) FROM PUBLIC;
