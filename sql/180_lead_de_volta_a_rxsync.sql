-- 180_lead_de_volta_a_rxsync.sql — O que a Maria fez com o lead vai à Central da RXSync (DEC-396, trava 113).
--
-- Quem usa: os gatilhos de ml.mensagens, ml.contatos e ml.api_eventos (põem na fila) e o workflow 96 ("API - Contar o
--   lead"), que lê a fila (ml.leads_a_enviar) e grava o código HTTP (ml.lead_resultado).
-- Pode rodar de novo: sim. CREATE TABLE IF NOT EXISTS, CREATE OR REPLACE, DROP TRIGGER IF EXISTS e ON CONFLICT.
--
-- O que é: o lado da Maria do contrato do rxsync-sistema#447 (a DEC-341 de lá, o workflow 48 de lá). Quando a Maria
--   age com um lead que veio do site da RXSync, ela conta à RXSync com um evento `lead.atualizado`, só com o estado e a
--   hora, em `POST /webhook/maria/lead`, com a mesma chave do `pessoa.saiu` (o molde do sql/090 e do workflow 94).
--   - Os estados, cada um uma vez por lead, do que já existe no banco dela:
--       conversa_abriu: a primeira mensagem dela que saiu ao lead, antes de ele escrever;
--       respondeu:      a primeira mensagem que o lead mandou a ela;
--       pediu_link:     a mensagem dela que saiu com o link oficial de contratar (rxsync.com.br/contratar), que o manual
--                       da RXSync manda quando a pessoa pede o preço, o link ou topa o teste (manuais/negocio_rxsync.md);
--       virou_teste:    o `ficha.concluida` (o cadastro concluído, a conta de teste) do lead com quem ela já conversou;
--       sem_interesse:  o estado do contato que passa a sem_interesse.
--   - Só o lead da RXSync: o contato da marca rxsync, com o código do negócio (`ref_externa`) e uma vez aberta por uma
--     entrada do site que manda o código (o formulário, o mini teste, a ficha iniciada ou o chat). O cliente (CLI-...),
--     a prospecção e a secretária não geram nada.
--   - Nunca o texto da conversa: a fila guarda só o código do lead e o estado; o texto só é lido aqui, no banco, para
--     achar o link oficial, e não sai.
--   - Nasce desligado (trava 87): o touch point `rxsync.lead` entra construído e desligado; desligado, nada entra na
--     fila. O Jean liga pelo comando 81, com o "pode", depois de a RXSync ligar o lado dela.
--   - O reenvio segue o contrato: 2xx é entregue (o 202, e o 200 do repetido); 400, 401, 403, 404 e 409 são erro
--     definitivo (não repete); 429, 503 e sem resposta reenviam, com espera dobrada (1, 2, 4... até 24 horas), por até 7
--     dias, com o mesmo evento_id e o mesmo corpo; os outros códigos também são erro (o contrato só manda repetir esses).
--     Terminado, o código do lead sai e fica só o id, o contato e o estado (para não mandar o mesmo estado duas vezes),
--     por 90 dias (o mesmo prazo da RXSync).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE TABLE IF NOT EXISTS ml.leads_negocio (
  id            bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  marca         text        NOT NULL REFERENCES ml.marcas,
  contato_id    bigint      NOT NULL REFERENCES ml.contatos ON DELETE CASCADE,
  evento_id     uuid        NOT NULL DEFAULT gen_random_uuid() UNIQUE,
  tipo          text        NOT NULL DEFAULT 'lead.atualizado' CHECK (tipo = 'lead.atualizado'),
  estado_lead   text        NOT NULL CHECK (estado_lead IN ('conversa_abriu', 'respondeu', 'pediu_link', 'virou_teste', 'sem_interesse')),
  ref_externa   text        CHECK (ref_externa ~ '^[A-Za-z0-9_.:-]{1,60}$'),
  ocorrido_em   timestamptz NOT NULL DEFAULT now(),
  estado        text        NOT NULL DEFAULT 'pendente' CHECK (estado IN ('pendente', 'entregue', 'erro', 'desistiu')),
  tentativas    integer     NOT NULL DEFAULT 0 CHECK (tentativas >= 0),
  proxima_em    timestamptz NOT NULL DEFAULT now(),
  ultimo_codigo integer     CHECK (ultimo_codigo BETWEEN 0 AND 999),
  terminada_em  timestamptz,
  UNIQUE (contato_id, estado_lead),
  -- Só a pendente guarda o código do lead (trava 113).
  CHECK ((estado = 'pendente') = (ref_externa IS NOT NULL)),
  CHECK ((estado = 'pendente') = (terminada_em IS NULL))
);
CREATE INDEX IF NOT EXISTS leads_negocio_pendentes ON ml.leads_negocio (marca, proxima_em) WHERE estado = 'pendente';
COMMENT ON TABLE  ml.leads_negocio IS 'A fila do lead.atualizado à RXSync (DEC-396, trava 113, contrato do rxsync-sistema#447): só o código do lead e o estado, nunca a conversa; um estado por lead; o código sai quando termina, e a linha 90 dias depois.';
COMMENT ON COLUMN ml.leads_negocio.marca IS 'O negócio que recebe; só rxsync.';
COMMENT ON COLUMN ml.leads_negocio.contato_id IS 'O contato da Maria: segura o "uma vez por estado" e sai com o contato.';
COMMENT ON COLUMN ml.leads_negocio.evento_id IS 'O id do evento, o mesmo em todo reenvio: a RXSync ignora o repetido (200).';
COMMENT ON COLUMN ml.leads_negocio.tipo IS 'Sempre lead.atualizado.';
COMMENT ON COLUMN ml.leads_negocio.estado_lead IS 'conversa_abriu, respondeu, pediu_link, virou_teste ou sem_interesse (o dados.estado do contrato).';
COMMENT ON COLUMN ml.leads_negocio.ref_externa IS 'O código do lead que a RXSync mandou à Maria; só enquanto pendente.';
COMMENT ON COLUMN ml.leads_negocio.ocorrido_em IS 'Quando aconteceu (o ocorrido_em do contrato).';
COMMENT ON COLUMN ml.leads_negocio.estado IS 'pendente, entregue (2xx), erro (400, 401, 403, 404, 409 ou outro) ou desistiu (7 dias sem entregar).';
COMMENT ON COLUMN ml.leads_negocio.tentativas IS 'Quantas vezes o 96 tentou.';
COMMENT ON COLUMN ml.leads_negocio.proxima_em IS 'Quando pode tentar de novo (espera dobrada, até 24 horas).';
COMMENT ON COLUMN ml.leads_negocio.ultimo_codigo IS 'O código HTTP da última tentativa (0: sem resposta).';
COMMENT ON COLUMN ml.leads_negocio.terminada_em IS 'Quando terminou; a linha sai 90 dias depois.';
REVOKE ALL ON ml.leads_negocio FROM PUBLIC;

-- O touch point: construído (este PR traz o 96) e desligado; o Jean liga pelo comando 81 (trava 87).
INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, ordem)
VALUES ('rxsync.lead', 'rxsync', 'o que a Maria fez com cada lead do site, de volta à Central da RXSync (DEC-396)', false, true, 37)
ON CONFLICT (nome) DO NOTHING;

-- O contato é um lead da RXSync? A marca rxsync, o código do negócio, não esquecido, e uma vez aberta por uma entrada
-- do site que manda o código (o contrato: formulário, mini teste, ficha iniciada ou chat).
CREATE OR REPLACE FUNCTION ml.lead_da_rxsync(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT k.marca = 'rxsync' AND k.ref_externa IS NOT NULL AND k.esquecido_em IS NULL
      AND EXISTS (SELECT 1 FROM ml.retomadas r WHERE r.contato_id = k.id
                  AND r.gatilho IN ('formulario.enviado', 'mini_teste.concluido', 'ficha.iniciada', 'chat.iniciado'))
    FROM ml.contatos k WHERE k.id = p_contato), false);
$fn$;
COMMENT ON FUNCTION ml.lead_da_rxsync(bigint) IS 'O contato é um lead do site da RXSync, com o código que ela mandou (DEC-396): só ele gera o lead.atualizado.';
REVOKE ALL ON FUNCTION ml.lead_da_rxsync(bigint) FROM PUBLIC;

-- Põe um estado na fila, uma vez por lead, só com o rxsync.lead ligado. Nunca quebra quem chamou (trava 113): se a fila
-- falhar, a mensagem, o estado ou o evento ficam e o aviso não sai.
CREATE OR REPLACE FUNCTION ml.enfileirar_lead(p_contato bigint, p_estado text, p_quando timestamptz)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer := 0;
BEGIN
  IF NOT ml.touch_point_ligado('rxsync.lead') OR NOT ml.lead_da_rxsync(p_contato) THEN RETURN 0; END IF;
  BEGIN
    INSERT INTO ml.leads_negocio (marca, contato_id, estado_lead, ref_externa, ocorrido_em)
    SELECT 'rxsync', k.id, p_estado, k.ref_externa, LEAST(COALESCE(p_quando, now()), now())
    FROM ml.contatos k WHERE k.id = p_contato
    ON CONFLICT (contato_id, estado_lead) DO NOTHING;
    GET DIAGNOSTICS n = ROW_COUNT;
  EXCEPTION WHEN others THEN
    RAISE WARNING 'a fila do lead.atualizado falhou (%); o resto ficou (DEC-396)', SQLSTATE;
  END;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.enfileirar_lead(bigint, text, timestamptz) IS 'Põe o lead.atualizado na fila, um por lead e estado, só com o rxsync.lead ligado e só do lead da RXSync; nunca quebra quem chamou (DEC-396, trava 113).';
REVOKE ALL ON FUNCTION ml.enfileirar_lead(bigint, text, timestamptz) FROM PUBLIC;

-- As mensagens: a primeira dela que saiu (antes de o lead escrever) abre a conversa; a que saiu com o link oficial de
-- contratar é o "pediu o link"; a primeira do lead é o "respondeu". O texto não sai daqui.
CREATE OR REPLACE FUNCTION ml.lead_pela_mensagem()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.contato_id IS NULL OR NOT ml.touch_point_ligado('rxsync.lead') THEN RETURN NULL; END IF;
  IF NEW.direcao = 'entrada' AND TG_OP = 'INSERT' THEN
    PERFORM ml.enfileirar_lead(NEW.contato_id, 'respondeu', NEW.criada_em);
  ELSIF NEW.direcao = 'saida' AND NEW.estado = 'enviada' AND (TG_OP = 'INSERT' OR OLD.estado IS DISTINCT FROM 'enviada') THEN
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = NEW.contato_id AND x.direcao = 'entrada' AND x.id <> NEW.id) THEN
      PERFORM ml.enfileirar_lead(NEW.contato_id, 'conversa_abriu', COALESCE(NEW.enviada_em, now()));
    END IF;
    IF NEW.texto ~* 'rxsync\.com\.br/contratar' THEN
      PERFORM ml.enfileirar_lead(NEW.contato_id, 'pediu_link', COALESCE(NEW.enviada_em, now()));
    END IF;
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.lead_pela_mensagem() IS 'Gatilho da ml.mensagens: conversa_abriu, pediu_link (o link oficial de contratar que saiu) e respondeu do lead da RXSync (DEC-396).';
REVOKE ALL ON FUNCTION ml.lead_pela_mensagem() FROM PUBLIC;
DROP TRIGGER IF EXISTS lead_pela_mensagem ON ml.mensagens;
CREATE TRIGGER lead_pela_mensagem AFTER INSERT OR UPDATE OF estado ON ml.mensagens
  FOR EACH ROW EXECUTE FUNCTION ml.lead_pela_mensagem();

-- O contato que passa a sem_interesse.
CREATE OR REPLACE FUNCTION ml.lead_pelo_estado()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.estado = 'sem_interesse' AND OLD.estado IS DISTINCT FROM 'sem_interesse' THEN
    PERFORM ml.enfileirar_lead(NEW.id, 'sem_interesse', now());
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.lead_pelo_estado() IS 'Gatilho da ml.contatos: o lead da RXSync que passa a sem_interesse (DEC-396).';
REVOKE ALL ON FUNCTION ml.lead_pelo_estado() FROM PUBLIC;
DROP TRIGGER IF EXISTS lead_pelo_estado ON ml.contatos;
CREATE TRIGGER lead_pelo_estado AFTER UPDATE OF estado ON ml.contatos
  FOR EACH ROW EXECUTE FUNCTION ml.lead_pelo_estado();

-- O cadastro concluído (o ficha.concluida, a conta de teste) do lead com quem ela já conversou: pelo código ou pelo
-- HMAC do telefone do evento, que o 90 grava com o rxsync.ficha ligado.
CREATE OR REPLACE FUNCTION ml.lead_pelo_evento()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c bigint;
BEGIN
  IF NEW.marca <> 'rxsync' OR NEW.tipo <> 'ficha.concluida' OR NOT ml.touch_point_ligado('rxsync.lead')
     OR (NEW.ref_externa IS NULL AND NEW.telefone_hmac IS NULL) THEN RETURN NULL; END IF;
  FOR c IN SELECT k.id FROM ml.contatos k
           WHERE k.marca = 'rxsync' AND k.esquecido_em IS NULL
             AND (k.ref_externa = NEW.ref_externa OR k.numero_hmac = NEW.telefone_hmac)
             AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'saida' AND x.estado = 'enviada')
  LOOP
    PERFORM ml.enfileirar_lead(c, 'virou_teste', NEW.recebido_em);
  END LOOP;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.lead_pelo_evento() IS 'Gatilho da ml.api_eventos: o ficha.concluida do lead da RXSync com quem a Maria já conversou vira o virou_teste (DEC-396).';
REVOKE ALL ON FUNCTION ml.lead_pelo_evento() FROM PUBLIC;
DROP TRIGGER IF EXISTS lead_pelo_evento ON ml.api_eventos;
CREATE TRIGGER lead_pelo_evento AFTER INSERT OR UPDATE OF estado ON ml.api_eventos
  FOR EACH ROW EXECUTE FUNCTION ml.lead_pelo_evento();

-- O envelope do contrato (rxsync-sistema#447): exatamente estes campos, nenhum a mais.
CREATE OR REPLACE FUNCTION ml.envelope_do_lead(s ml.leads_negocio)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object(
    'versao', 1,
    'evento_id', s.evento_id,
    'tipo', s.tipo,
    'ocorrido_em', to_char(s.ocorrido_em AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI:SS"-03:00"'),
    'ref_externa', s.ref_externa,
    'dados', jsonb_build_object('estado', s.estado_lead));
$fn$;
COMMENT ON FUNCTION ml.envelope_do_lead(ml.leads_negocio) IS 'O corpo do lead.atualizado (DEC-396, trava 113): versao, evento_id, tipo, ocorrido_em, ref_externa e dados.estado; nada mais.';
REVOKE ALL ON FUNCTION ml.envelope_do_lead(ml.leads_negocio) FROM PUBLIC;

-- O 96, de minuto em minuto: limpa o que terminou há 90 dias, tira o pendente de quem foi esquecido, desiste do que
-- passou de 7 dias e devolve os pendentes da vez, com a próxima tentativa já marcada, e quantos desistiu agora (para o
-- 96 parar com erro e o 01 avisar). Desligado, nada sai: os pendentes esperam e desistem em 7 dias.
CREATE OR REPLACE FUNCTION ml.leads_a_enviar(p_marca text, p_limite integer)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb; v_desistiu integer;
BEGIN
  DELETE FROM ml.leads_negocio WHERE marca = p_marca AND estado <> 'pendente' AND terminada_em < now() - interval '90 days';
  DELETE FROM ml.leads_negocio s USING ml.contatos k
  WHERE s.marca = p_marca AND s.estado = 'pendente' AND k.id = s.contato_id AND k.esquecido_em IS NOT NULL;
  UPDATE ml.leads_negocio SET estado = 'desistiu', ref_externa = NULL, terminada_em = now()
  WHERE marca = p_marca AND estado = 'pendente' AND ocorrido_em < now() - interval '7 days';
  GET DIAGNOSTICS v_desistiu = ROW_COUNT;
  IF NOT ml.touch_point_ligado(p_marca || '.lead') THEN RETURN jsonb_build_object('avisos', '[]'::jsonb, 'desistiu', v_desistiu); END IF;
  WITH vez AS (
    SELECT s.id FROM ml.leads_negocio s
    WHERE s.marca = p_marca AND s.estado = 'pendente' AND s.proxima_em <= now()
    ORDER BY s.ocorrido_em, s.id LIMIT GREATEST(1, LEAST(COALESCE(p_limite, 20), 50)) FOR UPDATE SKIP LOCKED
  ), marcadas AS (
    UPDATE ml.leads_negocio s SET tentativas = s.tentativas + 1,
      proxima_em = now() + LEAST(interval '1 minute' * power(2, LEAST(s.tentativas, 11)), interval '24 hours')
    FROM vez WHERE s.id = vez.id
    RETURNING s.id
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', x.id, 'corpo', ml.envelope_do_lead(x)) ORDER BY x.ocorrido_em, x.id), '[]') INTO v
  FROM ml.leads_negocio x JOIN marcadas m ON m.id = x.id;
  RETURN jsonb_build_object('avisos', v, 'desistiu', v_desistiu);
END
$fn$;
COMMENT ON FUNCTION ml.leads_a_enviar(text, integer) IS 'Workflow 96: {avisos, desistiu}: os lead.atualizado pendentes da vez, com o envelope e a próxima tentativa já marcada, e quantos desistiu agora (7 dias); limpa os terminados de 90 dias e o pendente de quem foi esquecido (DEC-396).';
REVOKE ALL ON FUNCTION ml.leads_a_enviar(text, integer) FROM PUBLIC;

-- O 96, depois de cada envio, pelo contrato: 2xx entregue; 429, 503 e sem resposta reenviam até 7 dias; o resto
-- (400, 401, 403, 404, 409 e outro) é erro e não repete.
CREATE OR REPLACE FUNCTION ml.lead_resultado(p_id bigint, p_codigo integer)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE s ml.leads_negocio; v_cod integer := CASE WHEN p_codigo BETWEEN 100 AND 999 THEN p_codigo ELSE 0 END; v_estado text;
BEGIN
  SELECT * INTO s FROM ml.leads_negocio WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR s.estado <> 'pendente' THEN RETURN 'nada'; END IF;
  v_estado := CASE WHEN v_cod BETWEEN 200 AND 299 THEN 'entregue'
                   WHEN v_cod NOT IN (0, 429, 503) THEN 'erro'
                   WHEN s.ocorrido_em < now() - interval '7 days' THEN 'desistiu'
                   ELSE 'reenvia' END;
  IF v_estado = 'reenvia' THEN
    UPDATE ml.leads_negocio SET ultimo_codigo = v_cod WHERE id = p_id;
  ELSE
    UPDATE ml.leads_negocio SET estado = v_estado, ultimo_codigo = v_cod, ref_externa = NULL, terminada_em = now() WHERE id = p_id;
  END IF;
  RETURN v_estado;
END
$fn$;
COMMENT ON FUNCTION ml.lead_resultado(bigint, integer) IS 'Workflow 96: 2xx entregue; 429, 503 e sem resposta reenviam até 7 dias; o resto é erro e não repete; o código do lead sai quando termina (DEC-396, trava 113).';
REVOKE ALL ON FUNCTION ml.lead_resultado(bigint, integer) FROM PUBLIC;
