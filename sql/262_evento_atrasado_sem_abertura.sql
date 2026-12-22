-- 262_evento_atrasado_sem_abertura.sql — O evento que chega atrasado não abre outra conversa com quem a Maria já
-- procurou depois dele, e quem já concluiu o cadastro não recebe o aviso do cadastro parado por outro número (DEC-513,
-- trava 97).
--
-- O que é: três gatilhos (um na ml.retomadas e dois na ml.api_eventos), a conferência deles, a ml.lead_do_site_no_crm,
--   a coluna ja_em_conversa da ml.leads_novos e a ml.leads_para_avisar, que a leva ao 30.
-- Quem usa: o 93 (a ml.api_trabalhar_eventos, pela ml.abrir_retomada e pela ml.api_evento_do_cliente), sem mudar
--   nenhuma das duas: a conferência é um gatilho da ml.retomadas, na hora em que a vez nasceria.
-- Pode rodar de novo: sim (CREATE OR REPLACE, ADD COLUMN IF NOT EXISTS e DROP TRIGGER IF EXISTS).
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

-- A pessoa do contato já conversa com ela na marca (a ml.em_conversa_na_marca), por este número ou por outro número do
-- mesmo cadastro na marca (o mesmo código ou o mesmo e-mail).
CREATE OR REPLACE FUNCTION ml.em_conversa_no_cadastro(p_contato bigint, p_marca text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM ml.contatos k JOIN ml.contatos x ON x.id = k.id OR x.ref_externa = k.ref_externa OR lower(x.email) = lower(k.email)
      JOIN ml.missoes mi ON mi.id = x.missao_id
    WHERE k.id = p_contato
      AND (x.id = k.id OR ((x.marca = p_marca OR mi.negocio = p_marca OR x.negocio_interesse = p_marca)
                           AND x.esquecido_em IS NULL AND x.apagado_em IS NULL))
      AND ml.em_conversa_na_marca(p_marca, x.numero_hmac));
$fn$;
COMMENT ON FUNCTION ml.em_conversa_no_cadastro(bigint, text) IS 'A pessoa já conversa com ela na marca, por este número ou por outro do mesmo cadastro, com o mesmo código ou o mesmo e-mail (DEC-513, trava 97).';
REVOKE ALL ON FUNCTION ml.em_conversa_no_cadastro(bigint, text) FROM PUBLIC;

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
  -- a pessoa já conversa com ela na marca, também por outro número do mesmo cadastro (as outras entradas do site já olham isso, com atraso ou não, DEC-315).
  IF NEW.gatilho IN ('chat.iniciado', 'onboarding.parado')
     AND NEW.evento_em < now() - interval '1 hour' AND ml.em_conversa_no_cadastro(k.id, NEW.marca) THEN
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
                               OR ml.em_conversa_no_cadastro(v_contato, OLD.marca)) THEN RETURN NEW; END IF;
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
               AND ml.em_conversa_no_cadastro(k.id, NEW.marca)) THEN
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

-- O aviso do lead novo diz a verdade (DEC-513): o ela_chama vem do recebimento, antes de o 93 ver que a pessoa já está em
-- conversa. Quando o evento é trabalhado e nenhuma vez nasce por isso, o lead leva a marca, e o 30 diz que ela não manda
-- outra abertura. O evento seguinte da mesma pessoa, que abre a vez, tira a marca. A implantação parada não é lead.
ALTER TABLE ml.leads_novos ADD COLUMN IF NOT EXISTS ja_em_conversa boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ml.leads_novos.ja_em_conversa IS 'A pessoa já está em conversa com ela, e o evento não abriu outra (DEC-513): o aviso ao Jean diz isso.';

CREATE OR REPLACE FUNCTION ml.lead_ja_em_conversa()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_contato bigint; v_ja boolean := false;
BEGIN
  IF ml.entrada_do_lead(OLD.marca, OLD.tipo) IS NULL OR OLD.telefone_hmac IS NULL THEN RETURN NULL; END IF;
  IF NEW.motivo IN ('pessoa_registrada', 'ja_em_conversa') AND NOT EXISTS (
      SELECT 1 FROM ml.retomadas r JOIN ml.contatos x ON x.id = r.contato_id
      WHERE x.numero_hmac = OLD.telefone_hmac AND r.marca = OLD.marca AND r.estado IN ('esperando', 'ativa') AND NOT ml.caso_de_cliente(r.gatilho)) THEN
    SELECT k.id INTO v_contato FROM ml.contatos k JOIN ml.origens_do_contato o ON o.contato_id = k.id
    WHERE k.numero_hmac = OLD.telefone_hmac AND o.marca = OLD.marca AND o.evento = OLD.tipo ORDER BY o.id DESC LIMIT 1;
    v_ja := COALESCE(ml.em_conversa_no_cadastro(v_contato, OLD.marca)
      OR ml.falou_depois_do_evento(v_contato, OLD.marca, LEAST((OLD.corpo->>'ocorrido_em')::timestamptz, OLD.recebido_em), false), false);
  END IF;
  UPDATE ml.leads_novos SET ja_em_conversa = v_ja
  WHERE chave = ml.chave_do_lead(OLD.marca, OLD.telefone_hmac) AND avisado_em IS NULL AND ja_em_conversa <> v_ja;
  RETURN NULL;
EXCEPTION WHEN others THEN
  RAISE WARNING 'lead em conversa sem marca: %', SQLSTATE;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.lead_ja_em_conversa() IS 'Gatilho da ml.api_eventos: o lead cujo evento não abriu vez, porque a pessoa já está em conversa, leva a marca para o aviso ao Jean (DEC-513, travas 91 e 97).';
REVOKE ALL ON FUNCTION ml.lead_ja_em_conversa() FROM PUBLIC;
DROP TRIGGER IF EXISTS lead_ja_em_conversa ON ml.api_eventos;
CREATE TRIGGER lead_ja_em_conversa AFTER UPDATE OF estado ON ml.api_eventos
  FOR EACH ROW WHEN (OLD.estado = 'a_trabalhar' AND NEW.estado = 'trabalhado') EXECUTE FUNCTION ml.lead_ja_em_conversa();

-- A do sql/095, com o ja_em_conversa em cada lead e à parte no resumo.
CREATE OR REPLACE FUNCTION ml.leads_para_avisar()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE l ml.leads_novos; g record; v jsonb := '[]'; v_vez jsonb;
BEGIN
  -- Uma rodada por vez: duas rodadas do 93 juntas mandariam o mesmo resumo duas vezes.
  PERFORM pg_advisory_xact_lock(hashtext('leads_para_avisar'));
  DELETE FROM ml.leads_novos WHERE recebido_em < now() - interval '30 days';
  -- O evento que chegou depois de o 93 trabalhar os eventos desta rodada: a mesma conferência, pelo número (DEC-513). O chat
  -- de agora segue com a resposta. Um erro aqui nunca segura o aviso.
  BEGIN
    UPDATE ml.leads_novos n SET ja_em_conversa = true
    FROM ml.api_eventos e
    WHERE n.avisado_em IS NULL AND n.ela_chama AND NOT n.ja_em_conversa AND e.estado = 'a_trabalhar' AND e.marca = n.marca
      AND e.telefone_hmac IS NOT NULL AND ml.entrada_do_lead(e.marca, e.tipo) IS NOT NULL
      AND ml.chave_do_lead(e.marca, e.telefone_hmac) = n.chave AND ml.em_conversa_na_marca(e.marca, e.telefone_hmac)
      AND (e.tipo <> 'chat.iniciado' OR LEAST((e.corpo->>'ocorrido_em')::timestamptz, e.recebido_em) < now() - interval '1 hour');
  EXCEPTION WHEN others THEN
    RAISE WARNING 'lead em conversa sem conferir: %', SQLSTATE;
  END;
  FOR l IN SELECT * FROM ml.leads_novos WHERE avisado_em IS NULL AND (reservado_em IS NULL OR reservado_em < now() - interval '10 minutes')
           ORDER BY id LIMIT 500 FOR UPDATE SKIP LOCKED LOOP
    -- O lead do resumo vai com o grupo (parte 3).
    CONTINUE WHEN l.resumo_de IS NOT NULL;
    IF l.tentativas >= 5 THEN
      UPDATE ml.leads_novos SET avisado_em = now(), nome = NULL, final = NULL, empresa = NULL, origem = NULL, frase = NULL WHERE id = l.id;
      CONTINUE;
    END IF;
    -- Passou do teto: vai no resumo (parte 2).
    CONTINUE WHEN ml.lead_passou_do_teto(l.id);
    -- A vez da entrada aberta da mesma pessoa e marca fica presa ao lead que avisa sozinho: o aviso do começo dela não
    -- sai de novo (DEC-285). O lead do resumo não leva vez (o resumo não diz quem é), e o começo dela avisa como antes.
    IF l.retomada_id IS NULL THEN
      l.retomada_id := ml.vez_do_lead(l.marca, l.chave);
      IF l.retomada_id IS NOT NULL THEN UPDATE ml.leads_novos SET retomada_id = l.retomada_id WHERE id = l.id; END IF;
    END IF;
    UPDATE ml.leads_novos SET reservado_em = now(), tentativas = tentativas + 1 WHERE id = l.id;
    v_vez := CASE WHEN l.retomada_id IS NOT NULL THEN ml.vez_no_lead(l.retomada_id) END;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'lead_novo', 'lead_id', l.id, 'detalhe', jsonb_strip_nulls(jsonb_build_object(
      'marca', CASE l.marca WHEN 'rxsync' THEN 'RXSync' ELSE 'AVX' END, 'entrada', l.entrada, 'nome', l.nome, 'final', l.final,
      'empresa', l.empresa, 'origem', l.origem, 'frase', l.frase, 'ela_chama', l.ela_chama OR v_vez IS NOT NULL, 'vez', v_vez,
      -- Ela não manda outra abertura a quem já está em conversa (DEC-513): o 30 diz isso, no lugar do "já vou falar".
      'ja_em_conversa', CASE WHEN l.ela_chama AND l.ja_em_conversa AND v_vez IS NULL THEN true END))::text));
  END LOOP;
  -- O resumo novo: os que passaram do teto e ainda não estão num resumo, um grupo por marca, se a marca não teve resumo
  -- na última hora. O primeiro lead do grupo é o número do resumo.
  FOR g IN
    SELECT x.marca, array_agg(x.id ORDER BY x.id) AS ids FROM ml.leads_novos x
    WHERE x.avisado_em IS NULL AND x.resumo_de IS NULL AND x.tentativas < 5 AND ml.lead_passou_do_teto(x.id)
      AND NOT EXISTS (SELECT 1 FROM ml.leads_novos y WHERE y.marca = x.marca AND y.resumido_em > now() - interval '1 hour')
    GROUP BY x.marca
  LOOP
    UPDATE ml.leads_novos SET resumo_de = g.ids[1], resumido_em = now() WHERE id = ANY (g.ids);
  END LOOP;
  -- Os resumos a mandar: o grupo sem reserva (ou com a reserva vencida, o 30 falhou), até 5 tentativas.
  FOR g IN
    SELECT x.resumo_de AS id, min(x.marca) AS marca, count(*)::int AS n, count(*) FILTER (WHERE x.ela_chama AND NOT x.ja_em_conversa)::int AS chama,
           count(*) FILTER (WHERE x.ela_chama AND x.ja_em_conversa)::int AS em_conversa,
           max(x.tentativas) AS tentativas
    FROM ml.leads_novos x
    WHERE x.avisado_em IS NULL AND x.resumo_de IS NOT NULL
    GROUP BY x.resumo_de
    HAVING bool_and(x.reservado_em IS NULL OR x.reservado_em < now() - interval '10 minutes')
    ORDER BY x.resumo_de
  LOOP
    IF g.tentativas >= 5 THEN
      UPDATE ml.leads_novos SET avisado_em = now(), nome = NULL, final = NULL, empresa = NULL, origem = NULL, frase = NULL WHERE resumo_de = g.id;
      CONTINUE;
    END IF;
    UPDATE ml.leads_novos SET reservado_em = now(), tentativas = tentativas + 1 WHERE resumo_de = g.id AND avisado_em IS NULL;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'lead_novo', 'lead_id', g.id, 'detalhe', jsonb_build_object(
      'resumo', true, 'marca', CASE g.marca WHEN 'rxsync' THEN 'RXSync' ELSE 'AVX' END, 'n', g.n, 'chama', g.chama, 'em_conversa', g.em_conversa,
      'entradas', (SELECT jsonb_object_agg(e.entrada, e.n) FROM (SELECT x.entrada, count(*)::int AS n FROM ml.leads_novos x
                   WHERE x.resumo_de = g.id AND x.avisado_em IS NULL GROUP BY x.entrada) e))::text));
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.leads_para_avisar() IS 'Workflow 93: os leads novos para o aviso ao Jean pelo 30, na hora (DEC-272, trava 91), reservados por 10 minutos; até 10 por marca na hora um por um, com a vez da entrada aberta da mesma pessoa (DEC-285); o resto num resumo por marca, um por hora (DEC-285); os dados da pessoa só saem na confirmação (ml.leads_avisados); quem já está em conversa vai com o ja_em_conversa, e no resumo conta à parte (DEC-513).';
REVOKE ALL ON FUNCTION ml.leads_para_avisar() FROM PUBLIC;
