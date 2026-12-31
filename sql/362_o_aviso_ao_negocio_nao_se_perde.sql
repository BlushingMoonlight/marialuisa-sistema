-- 362_o_aviso_ao_negocio_nao_se_perde.sql. O que é: uma regra só para o que o 94 (a pessoa saiu) e o 96 (o lead andou) fazem com a resposta da
--   RXSync (DEC-629, ADR 0026, travas 93 e 113, travado). Antes, a chave errada (401) por um minuto apagava o código da pessoa e perdia o "pare".
--   - Entregue: só 2xx com `recebido: true`. Definitivo: 400, 403, 404, 409, 410 e 422, só com o `erro` do contrato no corpo. Todo o resto,
--     401 inclusive, tenta de novo com a espera dobrada, por até 7 dias.
--   - O código sai da fila só na entrega, no erro definitivo ou na desistência (as conferências das tabelas continuam as mesmas).
--   - O 401 e o 403 sem o `erro` avisam na primeira vez; o resto, na 5ª: o estado `avisa` faz o 94 e o 96 pararem com erro, e o 01 anota.
--   - Os 7 dias da saída passam a contar de quando ela entrou na fila (`entrou_em`): o aviso refeito leva a hora de verdade em `ocorrido_em`.
-- Quem usa: o 94 e o 96, com as funções de 3 argumentos. As de 2 ficam só até eles trocarem, já sem perder nada, e saem no sql/363.
-- Recupera, uma vez: o "pare" de quem veio da RXSync e que ela não recebeu, a partir do bloqueio (seção 4).
-- Apaga dado: não. Pode rodar de novo: sim (o aviso refeito tem a hora do bloqueio, e com ele na fila ou entregue nada se repete).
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
ALTER TABLE ml.saidas_negocio ADD COLUMN IF NOT EXISTS entrou_em timestamptz;
UPDATE ml.saidas_negocio SET entrou_em = ocorrido_em WHERE entrou_em IS NULL;
ALTER TABLE ml.saidas_negocio ALTER COLUMN entrou_em SET DEFAULT now();
ALTER TABLE ml.saidas_negocio ALTER COLUMN entrou_em SET NOT NULL;
COMMENT ON COLUMN ml.saidas_negocio.entrou_em IS 'Quando entrou na fila: os 7 dias até desistir contam daqui (DEC-629). Só difere do ocorrido_em no aviso refeito.';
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
  IF v_estado = 'reenvia' AND s.entrou_em < now() - interval '7 days' THEN v_estado := 'desistiu'; END IF;
  IF v_estado = 'reenvia' THEN
    UPDATE ml.saidas_negocio SET ultimo_codigo = v_cod WHERE id = p_id;
    RETURN CASE WHEN ml.avisa_o_reenvio(v_cod, s.ultimo_codigo, s.tentativas) THEN 'avisa' ELSE 'reenvia' END;
  END IF;
  UPDATE ml.saidas_negocio SET estado = v_estado, ultimo_codigo = v_cod, ref_externa = NULL, telefone_hmac = NULL,
    terminada_em = now() WHERE id = p_id;
  RETURN v_estado;
END
$fn$;
COMMENT ON FUNCTION ml.saida_resultado(bigint, integer, jsonb) IS 'Workflow 94: a resposta decide pela ml.resposta_do_negocio. Devolve entregue, erro, desistiu (7 dias na fila), reenvia ou avisa (reenvia, e o 94 para com erro); o código e o HMAC saem só quando termina (DEC-629, trava 93).';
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

-- A do sql/090, com uma mudança: os 7 dias contam do entrou_em.
CREATE OR REPLACE FUNCTION ml.saidas_a_enviar(p_marca text, p_limite integer)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb; v_desistiu integer;
BEGIN
  DELETE FROM ml.saidas_negocio WHERE marca = p_marca AND estado <> 'pendente' AND terminada_em < now() - interval '30 days';
  UPDATE ml.saidas_negocio SET estado = 'desistiu', ref_externa = NULL, telefone_hmac = NULL, terminada_em = now()
  WHERE marca = p_marca AND estado = 'pendente' AND entrou_em < now() - interval '7 days';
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
COMMENT ON FUNCTION ml.saidas_a_enviar(text, integer) IS 'Workflow 94: {avisos, desistiu}: as pendentes da marca na vez, com o envelope, e a próxima tentativa já marcada (1, 2, 4, 8 minutos... até 24 horas), e quantas desistiu agora (as de 7 dias na fila, DEC-629); limpa as terminadas de 30 dias; só da marca (DEC-279).';
REVOKE ALL ON FUNCTION ml.saidas_a_enviar(text, integer) FROM PUBLIC;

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

-- ---------- 4. O "pare" que a RXSync não recebeu ----------
-- A linha que terminou não tem mais o código (a conferência da tabela não deixa), então não há o que devolver à fila: o aviso se refaz do bloqueio.
-- O bloqueio e a saída nascem na mesma transação, com a mesma hora: é assim que se acha a saída de cada "pare", sem o código.
-- Entra quem pediu para sair, tem na RXSync um contato com o código e não tem saída na fila nem entregue daquela hora, quando a falta está provada:
-- a saída terminou sem entregar, ou o "pare" é dos últimos 30 dias e não deixou linha (a terminada fica 30 dias; mais velho, não dá para saber).
-- Fica de fora quem deixou o telefone de novo num site depois do "pare": apagar na RXSync o que ele acabou de deixar não é o pedido dele.
-- O evento_id é novo, e a RXSync aceita a mesma pessoa de novo: a segunda vez só confirma a primeira (rxsync-maria.v1.json, /webhook/maria/saida).
INSERT INTO ml.saidas_negocio (marca, motivo, ref_externa, telefone_hmac, ocorrido_em)
SELECT DISTINCT 'rxsync', 'pare', k.ref_externa, b.numero_hmac, b.quando
FROM ml.bloqueios b
JOIN ml.contatos k ON k.numero_hmac = b.numero_hmac AND k.marca = 'rxsync' AND k.esquecido_em IS NULL AND k.ref_externa ~ '^[A-Za-z0-9_.:-]{1,60}$'
WHERE ml.saida_ligada('rxsync')
  AND NOT EXISTS (SELECT 1 FROM ml.saidas_negocio s WHERE s.marca = 'rxsync' AND s.motivo = 'pare' AND s.ocorrido_em = b.quando AND s.estado IN ('pendente', 'entregue'))
  AND (b.quando > now() - interval '30 days'
       OR EXISTS (SELECT 1 FROM ml.saidas_negocio s WHERE s.marca = 'rxsync' AND s.motivo = 'pare' AND s.ocorrido_em = b.quando AND s.estado IN ('erro', 'desistiu')))
  AND NOT EXISTS (SELECT 1 FROM ml.origens_do_contato o WHERE o.contato_id = k.id AND o.em > b.quando)
ON CONFLICT (marca, ref_externa, motivo) DO NOTHING;
