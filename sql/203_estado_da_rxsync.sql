-- 203_estado_da_rxsync.sql — A Maria pergunta à RXSync o estado de uma clínica antes de agir (DEC-439, trava 132).
--
-- Quem usa: o gatilho `estado_rxsync_antes` da ml.retomadas (segura o caso enquanto pergunta) e o workflow 97 ("API -
--   Ler estado da RXSync"), que lê o que perguntar (ml.estados_a_consultar) e grava a decisão (ml.estado_rxsync_resultado).
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS, DROP CONSTRAINT IF EXISTS antes do ADD, CREATE OR REPLACE,
--   DROP TRIGGER IF EXISTS e ON CONFLICT DO NOTHING.
--
-- O que é: o lado da Maria do rxsync-sistema#529 (a DEC-410 de lá, o workflow 49 de lá, `POST /webhook/maria/estado`).
--   - Só o papel 2 (a contratada pela RXSync, trava 82): só o caso de clínica cliente da marca rxsync (o contato com o
--     papel 2 e o código da clínica), e só nos dois casos que o plano da RXSync pede: o `teste.acabando` (não oferecer o
--     teste a quem já contratou) e a `cobranca.atrasada` (não cobrar quem já pagou). Nada dos papéis 1, 3 e 4.
--   - A pergunta leva só `{tipo: "clinica", ref: <o código da clínica>}`; a resposta nunca é guardada nem vai à IA, à
--     conversa ou ao Jean: só a decisão, por campos fixos comparados com valores fixos (a etapa "No ar", a cobrança
--     "em_dia"). A resposta é dado, nunca ordem.
--   - O que não é 200 não vira suposição: o 404, o 503 e o erro deixam o caso seguir como hoje, pelo aviso que chegou; o
--     429, o 5xx e a falta de resposta tentam de novo no minuto seguinte; passados 15 minutos sem decisão, o caso segue
--     como hoje. O 400, o 401 e a resposta fora do contrato são "erro": o caso segue, e o 97 para com erro (o 01 avisa).
--   - Nasce desligado e não construído (trava 87): o touch point `rxsync.estado` entra com construido = false até o PR
--     da credencial (a chave de leitura da RXSync, no n8n dela); desligado, nada é segurado nem perguntado.
-- Muda dado: só cria o touch point desligado. Nada é apagado.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O touch point, desligado e não construído ----------
INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, ordem)
VALUES ('rxsync.estado', 'rxsync', 'perguntar à RXSync o estado da clínica antes do teste acabando e da cobrança (DEC-439)', false, false, 38)
ON CONFLICT (nome) DO NOTHING;

-- ---------- 2. A decisão no caso ----------
ALTER TABLE ml.retomadas ADD COLUMN IF NOT EXISTS estado_rxsync text;
ALTER TABLE ml.retomadas DROP CONSTRAINT IF EXISTS retomadas_estado_rxsync_check;
ALTER TABLE ml.retomadas ADD CONSTRAINT retomadas_estado_rxsync_check
  CHECK (estado_rxsync IN ('esperando', 'seguir', 'ja_tem', 'ja_pagou', 'sem_resposta', 'erro'));
COMMENT ON COLUMN ml.retomadas.estado_rxsync IS 'A pergunta à RXSync antes do caso (DEC-439, trava 132): esperando (o caso está segurado), seguir (a resposta não mudou nada), ja_tem (a clínica já está No ar: o teste acabando parou), ja_pagou (a cobrança está em dia: a cobrança parou), sem_resposta (404, 503, desligado ou 15 minutos sem decisão: segue como hoje) ou erro (400, 401 ou fora do contrato: segue como hoje, e o 01 avisa). Nunca a resposta. Vazio: não perguntou.';

-- ---------- 3. Segurar o caso enquanto pergunta ----------
CREATE OR REPLACE FUNCTION ml.estado_rxsync_antes()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.marca = 'rxsync' AND NEW.gatilho IN ('teste.acabando', 'cobranca.atrasada') AND ml.touch_point_ligado('rxsync.estado')
     AND EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = NEW.contato_id AND k.marca = 'rxsync' AND k.papel_negocio = 2
                   AND COALESCE(k.ref_externa, '') ~ '^[A-Za-z0-9._-]{1,80}$') THEN
    NEW.estado_rxsync := 'esperando';
    -- A vez espera a decisão, no máximo 15 minutos (a ml.estados_a_consultar solta depois disso).
    NEW.proximo_em := GREATEST(COALESCE(NEW.proximo_em, now()), now() + interval '15 minutes');
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.estado_rxsync_antes() IS 'Gatilho da ml.retomadas (DEC-439, trava 132): com o rxsync.estado ligado, o teste acabando e a cobrança da clínica cliente da RXSync (o papel 2, com o código) esperam a pergunta à RXSync, no máximo 15 minutos.';
REVOKE ALL ON FUNCTION ml.estado_rxsync_antes() FROM PUBLIC;
DROP TRIGGER IF EXISTS estado_rxsync_antes ON ml.retomadas;
CREATE TRIGGER estado_rxsync_antes BEFORE INSERT ON ml.retomadas
  FOR EACH ROW EXECUTE FUNCTION ml.estado_rxsync_antes();

-- ---------- 4. O que perguntar ----------
CREATE OR REPLACE FUNCTION ml.estados_a_consultar()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb;
BEGIN
  -- Solta o que não pergunta mais: o caso que acabou, o touch point desligado e os 15 minutos sem decisão. Segue como
  -- hoje, pelo aviso que chegou (nada vira suposição).
  UPDATE ml.retomadas r SET estado_rxsync = 'sem_resposta', proximo_em = LEAST(r.proximo_em, now())
  WHERE r.estado_rxsync = 'esperando'
    AND (r.estado NOT IN ('esperando', 'ativa') OR NOT ml.touch_point_ligado('rxsync.estado') OR r.criada_em <= now() - interval '15 minutes');
  -- Só o papel 2 da RXSync, só o código da clínica; até 10 por minuto (o limite da RXSync é 60).
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', x.id::text, 'corpo', jsonb_build_object('tipo', 'clinica', 'ref', x.ref)) ORDER BY x.id), '[]'::jsonb)
  INTO v
  FROM (SELECT r.id, k.ref_externa AS ref FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id
        WHERE r.estado_rxsync = 'esperando' AND r.estado IN ('esperando', 'ativa') AND r.marca = 'rxsync'
          AND k.marca = 'rxsync' AND k.papel_negocio = 2 AND COALESCE(k.ref_externa, '') ~ '^[A-Za-z0-9._-]{1,80}$'
        ORDER BY r.id LIMIT 10) x;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.estados_a_consultar() IS 'Workflow 97, a cada minuto (DEC-439, trava 132): solta o caso que não pergunta mais (acabou, desligado, 15 minutos) e devolve até 10 perguntas, cada uma com o id do caso e o corpo {tipo: clinica, ref}; só o papel 2 da RXSync.';
REVOKE ALL ON FUNCTION ml.estados_a_consultar() FROM PUBLIC;

-- ---------- 5. A decisão pela resposta ----------
CREATE OR REPLACE FUNCTION ml.estado_rxsync_resultado(p_retomada bigint, p_codigo integer, p_corpo jsonb)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; k ml.contatos; v text;
BEGIN
  SELECT * INTO r FROM ml.retomadas WHERE id = p_retomada FOR UPDATE;
  IF NOT FOUND OR r.estado_rxsync IS DISTINCT FROM 'esperando' THEN RETURN 'ignorado'; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = r.contato_id;
  v := CASE
    -- Só o papel 2 da RXSync (trava 82): outro contato nunca decide por aqui.
    WHEN k.id IS NULL OR k.marca IS DISTINCT FROM 'rxsync' OR k.papel_negocio IS DISTINCT FROM 2 THEN 'sem_resposta'
    -- A resposta certa: a clínica perguntada, por campos fixos e valores fixos. Nada do texto vira ordem.
    WHEN p_codigo = 200 AND jsonb_typeof(p_corpo) = 'object' AND p_corpo->>'tipo' = 'clinica' AND p_corpo->>'ref' = k.ref_externa THEN
      CASE WHEN r.gatilho = 'teste.acabando' AND p_corpo->>'etapa' = 'No ar' THEN 'ja_tem'
           WHEN r.gatilho = 'cobranca.atrasada' AND p_corpo->>'cobranca' = 'em_dia' THEN 'ja_pagou'
           ELSE 'seguir' END
    -- O 429, o 5xx (menos o 503) e a falta de resposta: de novo no minuto seguinte, até os 15 minutos.
    WHEN COALESCE(p_codigo, 0) = 0 OR p_codigo = 429 OR (p_codigo >= 500 AND p_codigo <> 503) THEN 'esperando'
    -- O 404 (a RXSync não conhece ou não é da Maria) e o 503 (desligada): segue como hoje, sem supor nada.
    WHEN p_codigo IN (404, 503) THEN 'sem_resposta'
    -- O 400, o 401 e a resposta fora do contrato: segue como hoje, e o 97 para com erro.
    ELSE 'erro' END;
  IF v = 'esperando' THEN RETURN 'tentar_de_novo'; END IF;
  IF v IN ('ja_tem', 'ja_pagou') THEN
    UPDATE ml.retomadas SET estado_rxsync = v, estado = 'parada', motivo = 'resolvido', acabou_em = now() WHERE id = r.id;
  ELSE
    UPDATE ml.retomadas SET estado_rxsync = v, proximo_em = LEAST(proximo_em, now()) WHERE id = r.id;
  END IF;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.estado_rxsync_resultado(bigint, integer, jsonb) IS 'Workflow 97 (DEC-439, trava 132): a decisão pela resposta da RXSync, sem guardar a resposta. 200 da clínica perguntada: o teste acabando para se ela está No ar (ja_tem), a cobrança para se está em_dia (ja_pagou), o resto segue; 404 e 503 seguem como hoje (sem_resposta); 429, 5xx e sem resposta tentam de novo; 400, 401 e o fora do contrato seguem como hoje e devolvem erro.';
REVOKE ALL ON FUNCTION ml.estado_rxsync_resultado(bigint, integer, jsonb) FROM PUBLIC;
