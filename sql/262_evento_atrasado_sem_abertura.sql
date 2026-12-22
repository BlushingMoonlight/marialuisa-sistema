-- 262_evento_atrasado_sem_abertura.sql — O evento que chega atrasado não abre outra conversa com quem a Maria já
-- procurou depois dele, e quem já concluiu o cadastro não recebe o aviso do cadastro parado por outro número (DEC-513,
-- trava 97).
--
-- O que é: dois gatilhos (na ml.retomadas e na ml.api_eventos), a conferência deles e a ml.lead_do_site_no_crm.
-- Quem usa: o 93 (a ml.api_trabalhar_eventos, pela ml.abrir_retomada e pela ml.api_evento_do_cliente), sem mudar
--   nenhuma das duas: a conferência é um gatilho da ml.retomadas, na hora em que a vez nasceria.
-- Pode rodar de novo: sim (CREATE OR REPLACE e DROP TRIGGER IF EXISTS).
-- Apaga dado: não. Muda dado de produção: não; vale para a vez que nascer depois dele.
--
-- O porquê: a RXSync guarda o evento e reenvia por até 7 dias. Com o workflow 90 parado, o chat de um lead ficou na fila
-- enquanto o Jean abria a conversa com ele à mão; o chat pulava a conferência da conversa (é a resposta a um pedido) e
-- mandaria uma segunda abertura quando o 90 voltasse. O onboarding.parado também não olhava a conversa.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- A marca já falou com a pessoa do contato (ou ela já escreveu) da hora do evento em diante: uma mensagem na fila,
-- enviada ou recebida, ou uma missão do Jean criada depois do evento, mesmo que já encerrada. A mensagem
-- descartada não conta. A pessoa é a do
-- mesmo número, do mesmo código ou do mesmo e-mail; com o p_pelo_nome (só na implantação parada, em que o silêncio não
-- perde lead), também a de mesmo nome inteiro, com sobrenome.
CREATE OR REPLACE FUNCTION ml.falou_depois_do_evento(p_contato bigint, p_marca text, p_desde timestamptz, p_pelo_nome boolean)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM ml.contatos k JOIN ml.contatos x ON x.id = k.id OR x.numero_hmac = k.numero_hmac
        OR x.ref_externa = k.ref_externa OR x.email = k.email
        OR (p_pelo_nome AND btrim(k.nome) ~ '\S\s+\S' AND ml.simplificar(regexp_replace(btrim(x.nome), '\s+', ' ', 'g')) = ml.simplificar(regexp_replace(btrim(k.nome), '\s+', ' ', 'g')))
      JOIN ml.missoes mi ON mi.id = x.missao_id
    WHERE k.id = p_contato AND (x.marca = p_marca OR mi.negocio = p_marca OR x.negocio_interesse = p_marca)
      AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
      AND ((NOT mi.permanente AND mi.criada_em >= p_desde)
        OR EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = x.id AND m.criada_em >= p_desde
                     AND (m.direcao = 'entrada' OR m.estado IN ('na_fila', 'enviada')))));
$fn$;
COMMENT ON FUNCTION ml.falou_depois_do_evento(bigint, text, timestamptz, boolean) IS 'A marca já falou com a pessoa (ou ela já escreveu) da hora do evento em diante, ou o Jean abriu uma missão com ela depois dele (DEC-513, trava 97).';
REVOKE ALL ON FUNCTION ml.falou_depois_do_evento(bigint, text, timestamptz, boolean) FROM PUBLIC;

-- Antes de a vez nascer. RETURN NULL: nada é gravado, e quem chamou recebe o mesmo que na vez que já existia (a
-- ml.abrir_retomada devolve vazio; a ml.api_evento_do_cliente, "caso_ja_aberto").
CREATE OR REPLACE FUNCTION ml.vez_do_evento_atrasado()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = NEW.contato_id;
  IF NOT FOUND THEN RETURN NEW; END IF;
  -- O chat e a implantação parada: já houve conversa depois do evento; ou o evento chegou com mais de 1 hora de atraso, e
  -- a pessoa já conversa com ela na marca (as outras entradas do site já olham isso, com atraso ou não, DEC-315).
  IF NEW.gatilho IN ('chat.iniciado', 'onboarding.parado')
     AND NEW.evento_em < now() - interval '1 hour' AND ml.em_conversa_na_marca(NEW.marca, k.numero_hmac) THEN
    RETURN NULL;
  END IF;
  IF NEW.gatilho IN ('chat.iniciado', 'onboarding.parado') AND ml.falou_depois_do_evento(k.id, NEW.marca, NEW.evento_em, NEW.gatilho = 'onboarding.parado') THEN
    RETURN NULL;
  END IF;
  -- O cadastro parado de quem já concluiu, com o mesmo código ou o mesmo e-mail, também por outro número.
  IF NEW.gatilho = 'ficha.iniciada' AND EXISTS (
      SELECT 1 FROM ml.origens_do_contato o JOIN ml.contatos x ON x.id = o.contato_id
      WHERE o.marca = NEW.marca AND o.evento = 'ficha.concluida' AND x.id <> k.id
        AND ((x.ref_externa IS NOT NULL AND x.ref_externa = k.ref_externa) OR (x.email IS NOT NULL AND lower(x.email) = lower(k.email)))) THEN
    RETURN NULL;
  END IF;
  -- A ordem contrária: quem conclui por um número para o cadastro parado que esperava no outro.
  IF NEW.gatilho = 'ficha.concluida' THEN
    UPDATE ml.retomadas r SET estado = 'parada', motivo = 'concluiu', acabou_em = now()
    FROM ml.contatos x
    WHERE x.id = r.contato_id AND x.id <> k.id AND r.marca = NEW.marca AND r.gatilho = 'ficha.iniciada'
      AND r.estado IN ('esperando', 'ativa')
      AND ((x.ref_externa IS NOT NULL AND x.ref_externa = k.ref_externa) OR (x.email IS NOT NULL AND lower(x.email) = lower(k.email)));
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.vez_do_evento_atrasado() IS 'Gatilho da ml.retomadas: o chat e a implantação parada não abrem vez se já houve conversa depois do evento, e o cadastro parado não escreve a quem concluiu por outro número (DEC-513, trava 97).';
REVOKE ALL ON FUNCTION ml.vez_do_evento_atrasado() FROM PUBLIC;
DROP TRIGGER IF EXISTS vez_do_evento_atrasado ON ml.retomadas;
CREATE TRIGGER vez_do_evento_atrasado BEFORE INSERT ON ml.retomadas
  FOR EACH ROW EXECUTE FUNCTION ml.vez_do_evento_atrasado();

-- A dúvida do chat que não abriu a vez fica no contato, como nota do CRM (até 120 letras, sem dado sensível, a
-- ml.anotar_nota confere), e o evento diz por quê. O aviso do lead novo já leva a dúvida ao Jean (DEC-272). Um erro na
-- nota nunca segura a fila dos eventos.
CREATE OR REPLACE FUNCTION ml.duvida_do_chat_sem_vez()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_contato bigint; v_pessoa bigint; v_quando timestamptz;
BEGIN
  SELECT k.id, k.pessoa_id INTO v_contato, v_pessoa FROM ml.contatos k JOIN ml.origens_do_contato o ON o.contato_id = k.id
  WHERE k.numero_hmac = OLD.telefone_hmac AND o.marca = OLD.marca AND o.evento = 'chat.iniciado' ORDER BY o.id DESC LIMIT 1;
  v_quando := LEAST((OLD.corpo->>'ocorrido_em')::timestamptz, OLD.recebido_em);
  IF v_contato IS NULL OR NOT (ml.falou_depois_do_evento(v_contato, OLD.marca, v_quando, false)
                               OR ml.em_conversa_na_marca(OLD.marca, OLD.telefone_hmac)) THEN RETURN NEW; END IF;
  NEW.motivo := 'ja_em_conversa';
  IF v_pessoa IS NOT NULL AND jsonb_typeof(OLD.corpo->'dados') = 'object' THEN
    PERFORM ml.anotar_nota(v_pessoa, 'ela', 'No chat do site: ' || ml.texto_curto(ml.frase_limpa(OLD.corpo->'dados'->>'duvida', 1000), 100));
  END IF;
  RETURN NEW;
EXCEPTION WHEN others THEN
  RAISE WARNING 'dúvida do chat sem nota: %', SQLSTATE;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.duvida_do_chat_sem_vez() IS 'Gatilho da ml.api_eventos: a dúvida do chat de quem já está em conversa vira nota do CRM, e o motivo do evento, ja_em_conversa (DEC-513, trava 97).';
REVOKE ALL ON FUNCTION ml.duvida_do_chat_sem_vez() FROM PUBLIC;
DROP TRIGGER IF EXISTS duvida_do_chat_sem_vez ON ml.api_eventos;
CREATE TRIGGER duvida_do_chat_sem_vez BEFORE UPDATE OF estado ON ml.api_eventos
  FOR EACH ROW WHEN (OLD.tipo = 'chat.iniciado' AND NEW.estado = 'trabalhado' AND NEW.motivo = 'pessoa_registrada')
  EXECUTE FUNCTION ml.duvida_do_chat_sem_vez();

-- O lead do site no CRM (sobre a do sql/140): o evento só histórico não mexe na etapa nem no retorno.
CREATE OR REPLACE FUNCTION ml.lead_do_site_no_crm()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_rel bigint;
BEGIN
  -- O evento com mais de 1 hora de atraso de quem já está em conversa é só histórico (DEC-513): a origem fica, e a etapa
  -- e o retorno do CRM não mudam. O evento é o que o 93 está trabalhando agora.
  IF EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.api_eventos e ON e.telefone_hmac = k.numero_hmac
             WHERE k.id = NEW.contato_id AND e.marca = NEW.marca AND e.tipo = NEW.evento AND e.estado = 'a_trabalhar'
               AND LEAST((e.corpo->>'ocorrido_em')::timestamptz, e.recebido_em) < now() - interval '1 hour'
               AND ml.em_conversa_na_marca(NEW.marca, k.numero_hmac)) THEN
    RETURN NEW;
  END IF;
  IF NEW.evento IN ('chat.iniciado', 'formulario.enviado', 'ficha.iniciada', 'mini_teste.concluido') THEN
    BEGIN
      v_rel := ml.mover_etapa_pela_conversa(NEW.contato_id, 'lead');
      IF v_rel IS NOT NULL THEN
        UPDATE ml.relacoes SET ultima_resposta_em = GREATEST(COALESCE(ultima_resposta_em, now()), now()) WHERE id = v_rel;
        -- Sem resposta dela ainda, nenhum retorno do CRM (a ml.agendar_retorno abaixo): a vez da entrada é a mensagem.
        PERFORM ml.agendar_retorno(v_rel);
      END IF;
    EXCEPTION WHEN others THEN
      RAISE WARNING 'lead do site fora do CRM: %', SQLSTATE;
    END;
  END IF;
  RETURN NEW;
END
$fn$;
