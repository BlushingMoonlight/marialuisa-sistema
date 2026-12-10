-- 140_lead_do_site_na_hora.sql — O lead dos sites entra no CRM como lead quente e a conversa abre na hora, com um aviso
-- só ao Jean; o cadastro parado recebe uma mensagem 2 horas depois; a pergunta "horario_do_lead" sai.
--
-- Quem usa: o 93 (a ml.abrir_retomada pela ml.api_evento_da_pessoa, e a vez pela ml.retomadas_a_fazer), o 62 (a
--   ml.perguntas_do_dia) e o CRM (o gatilho na ml.origens_do_contato).
-- Pode rodar de novo: sim. CREATE OR REPLACE e DROP TRIGGER IF EXISTS.
-- O que é (DEC-350 a DEC-352, trava 109; decisão do Jean de 10/12/2026: a Maria é autônoma):
--   - ml.abrir_retomada (sobre a do sql/114): o pedido de demonstração, o mini teste e a ficha da AVX abrem a vez já
--     ativa, na hora, sem o aviso do começo (o lead novo já avisou: um aviso só); o cadastro que parou no meio (a
--     ficha.iniciada) abre a vez 2 horas depois, também sem aviso do começo.
--   - ml.vezes_do_caso (sobre a do sql/124): o cadastro parado, uma vez só, com ou sem o rxsync.retomada; nada mais sem
--     resposta (DEC-351).
--   - ml.lead_do_site_no_crm e o gatilho dela: a pessoa que chega por uma entrada do site (o chat, o formulário, o
--     cadastro, o mini teste) vira lead no CRM na hora, com a resposta de agora, e fica quente (DEC-350). O número já
--     fica no contato (a ml.api_evento_da_pessoa); o CRM liga a pessoa ao contato.
--   - ml.perguntas_do_dia (sobre a do sql/054): o lead sem reunião marcada não vira pergunta ao Jean (DEC-352).
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A vez das entradas do site: na hora, e o cadastro parado em 2 horas (sobre a do sql/114) ----------
CREATE OR REPLACE FUNCTION ml.abrir_retomada(p_contato bigint, p_gatilho text, p_evento_em timestamptz)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_em timestamptz := LEAST(COALESCE(p_evento_em, now()), now()); v_comeca timestamptz; v_id bigint;
BEGIN
  IF ml.caso_de_cliente(p_gatilho) THEN RETURN NULL; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR k.marca NOT IN ('rxsync', 'avx') OR k.numero IS NULL THEN RETURN NULL; END IF;
  PERFORM pg_advisory_xact_lock(hashtext('retomada:' || k.marca || ':' || COALESCE(k.numero_hmac, k.id::text)));
  -- O evento atrasado (mais de 72 horas) não abre nada (DEC-315, trava 97): nada sai por iniciativa dela.
  IF v_em < now() - interval '72 hours' THEN RETURN NULL; END IF;
  -- Quem já conversa com ela na marca (a missão do Jean aberta, ou uma mensagem nos últimos 7 dias) não ganha vez nova
  -- (DEC-315); o chat, a resposta a um pedido, segue.
  IF p_gatilho <> 'chat.iniciado' AND ml.em_conversa_na_marca(k.marca, k.numero_hmac) THEN RETURN NULL; END IF;
  -- As boas-vindas só do RXSync e uma vez por pessoa na marca, em qualquer estado (DEC-276, DEC-285).
  IF p_gatilho = 'ficha.concluida' AND (k.marca <> 'rxsync'
     OR EXISTS (SELECT 1 FROM ml.retomadas b JOIN ml.contatos x ON x.id = b.contato_id
                WHERE x.marca = k.marca AND x.numero_hmac = k.numero_hmac AND b.gatilho = 'ficha.concluida')) THEN RETURN NULL; END IF;
  -- O chat do site do RXSync (DEC-284): a pessoa perguntou agora. Só no RXSync e dentro do prazo (1 dia); a outra vez
  -- aberta do site da mesma pessoa na marca (a retomada, as boas-vindas, outro chat) para, como quando a pessoa
  -- responde, e a do chat abre já, ativa, sem aviso ao Jean (o lead novo já avisou, com a dúvida, DEC-272) e sem
  -- esperar a janela.
  IF p_gatilho = 'chat.iniciado' THEN
    IF k.marca <> 'rxsync' OR v_em < now() - ml.prazo_do_caso(p_gatilho) THEN RETURN NULL; END IF;
    -- O 'respondeu' aqui quer dizer "o chat parou a outra vez": sem motivo novo (o painel de TV não ganha chave).
    UPDATE ml.retomadas r SET estado = 'parada', motivo = 'respondeu', acabou_em = now()
    FROM ml.contatos x
    WHERE x.id = r.contato_id AND x.marca = k.marca AND x.numero_hmac = k.numero_hmac
      AND r.estado IN ('esperando', 'ativa') AND NOT ml.caso_de_cliente(r.gatilho);
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado)
    VALUES (k.id, k.marca, p_gatilho, v_em, v_em, v_em, 'ativa')
    ON CONFLICT DO NOTHING
    RETURNING id INTO v_id;
    RETURN v_id;
  END IF;
  -- A vez já aberta da mesma pessoa na marca vale, em qualquer contato dela que segue de pé (DEC-285): o contato
  -- esquecido, apagado ou numa missão que não está em andamento não segura a vez do contato novo.
  SELECT r.id INTO v_id FROM ml.retomadas r JOIN ml.contatos x ON x.id = r.contato_id JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE x.marca = k.marca AND x.numero_hmac = k.numero_hmac AND r.estado IN ('esperando', 'ativa') AND NOT ml.caso_de_cliente(r.gatilho)
    AND x.esquecido_em IS NULL AND x.apagado_em IS NULL AND mi.estado = 'em_andamento'
  ORDER BY r.id LIMIT 1;
  IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  -- As entradas do site (DEC-350): o lead novo já avisou o Jean, então a vez abre já ativa, sem o aviso do começo (um
  -- aviso só). O pedido de demonstração, o mini teste e a ficha da AVX: a conversa abre na hora (na janela). O cadastro
  -- que parou no meio (a ficha.iniciada): 2 horas depois, uma vez só (DEC-351). As boas-vindas: 10 minutos depois da
  -- ficha concluída, como antes, com o aviso do começo.
  IF p_gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido') THEN
    v_comeca := v_em + CASE WHEN p_gatilho = 'ficha.iniciada' THEN interval '2 hours' ELSE interval '0' END;
    -- Ativa já: o aviso do começo (a ml.retomadas_a_fazer, só na vez que espera) não sai; a avisada_em fica vazia
    -- para a vez ir no aviso do lead novo, que diz quando ela escreve (a ml.vez_do_lead, DEC-285).
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado)
    VALUES (k.id, k.marca, p_gatilho, v_em, v_comeca, v_comeca, 'ativa')
    ON CONFLICT DO NOTHING
    RETURNING id INTO v_id;
    RETURN v_id;
  END IF;
  v_comeca := v_em;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em)
  VALUES (k.id, k.marca, p_gatilho, v_em, v_comeca,
          v_comeca + CASE WHEN p_gatilho = 'ficha.concluida' THEN interval '10 minutes' ELSE interval '1 hour' END)
  ON CONFLICT DO NOTHING
  RETURNING id INTO v_id;
  RETURN v_id;
END
$fn$;
COMMENT ON FUNCTION ml.abrir_retomada(bigint, text, timestamptz) IS 'O 93: abre a vez do contato pelo evento do site (seção 7.6, trava 75, DEC-260); a que já está aberta para a mesma pessoa na marca vale (DEC-285); nunca um caso de clínica (DEC-266); as boas-vindas do RXSync em 10 minutos, uma vez por pessoa (DEC-276); o chat do site já, ativo (DEC-284); o pedido de demonstração, o mini teste e a ficha da AVX já, ativos, sem o aviso do começo, porque o lead novo avisou (DEC-350); o cadastro parado 2 horas depois, uma vez só (DEC-351); nada para o evento com mais de 72 horas nem para quem já conversa com ela na marca (DEC-315, trava 97).';
REVOKE ALL ON FUNCTION ml.abrir_retomada(bigint, text, timestamptz) FROM PUBLIC;

-- ---------- 2. O cadastro parado: uma vez só (sobre a do sql/124) ----------
CREATE OR REPLACE FUNCTION ml.vezes_do_caso(p_marca text, p_gatilho text)
RETURNS smallint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A ficha do site da AVX: uma vez só, a resposta a quem pediu (DEC-331, trava 108); a retomada da AVX saiu.
  SELECT CASE WHEN p_marca = 'avx' AND p_gatilho = 'formulario.enviado' THEN 1::smallint
              -- As boas-vindas do RXSync: uma vez só (DEC-276).
              WHEN p_marca = 'rxsync' AND p_gatilho = 'ficha.concluida' THEN 1::smallint
              -- O chat do site: uma vez só, a resposta à dúvida (DEC-284); a conversa segue pelo 21, como as outras.
              WHEN p_marca = 'rxsync' AND p_gatilho = 'chat.iniciado' THEN 1::smallint
              -- O cadastro que parou no meio: uma vez só, 2 horas depois, e nada mais sem resposta (DEC-351).
              WHEN p_marca = 'rxsync' AND p_gatilho = 'ficha.iniciada' THEN 1::smallint
              -- O pedido de demonstração e o mini teste: a 1ª pela entrada; a 2ª e a 3ª com o rxsync.retomada.
              WHEN p_marca = 'rxsync' AND p_gatilho IN ('formulario.enviado', 'mini_teste.concluido')
              THEN (CASE WHEN ml.touch_point_ligado('rxsync.retomada') THEN 3 ELSE 1 END)::smallint
              ELSE ml.vezes_do_caso(p_gatilho) END;
$fn$;
COMMENT ON FUNCTION ml.vezes_do_caso(text, text) IS 'Quantas vezes a vez pode escrever, pela marca: na ficha da AVX, 1 (DEC-267, DEC-331); no cadastro parado do RXSync, 1 (DEC-351); no pedido de demonstração e no mini teste, 1 ou 3 com o rxsync.retomada (DEC-276); 1 nas boas-vindas (DEC-276) e no chat (DEC-284); o resto, pelo gatilho.';
REVOKE ALL ON FUNCTION ml.vezes_do_caso(text, text) FROM PUBLIC;

-- ---------- 3. O lead do site no CRM, quente, na hora (DEC-350) ----------
-- A origem do contato é gravada a cada evento do site que chega com o número (a ml.api_evento_da_pessoa): a das
-- entradas de lead põe a relação na etapa "lead", com a resposta de agora (a pessoa acabou de pedir pelo site), e a
-- temperatura fica quente (ml.temperatura). O que o Jean decidiu e o ganho não mudam (a ml.mover_etapa_pela_conversa).
-- Nunca derruba a entrada do evento: se der erro, só avisa no log do banco.
CREATE OR REPLACE FUNCTION ml.lead_do_site_no_crm()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_rel bigint;
BEGIN
  IF NEW.evento IN ('chat.iniciado', 'formulario.enviado', 'ficha.iniciada', 'ficha.concluida', 'mini_teste.concluido') THEN
    BEGIN
      v_rel := ml.mover_etapa_pela_conversa(NEW.contato_id, 'lead');
      IF v_rel IS NOT NULL THEN
        UPDATE ml.relacoes SET ultima_resposta_em = GREATEST(COALESCE(ultima_resposta_em, now()), now()) WHERE id = v_rel;
      END IF;
    EXCEPTION WHEN others THEN
      RAISE WARNING 'lead do site fora do CRM: %', SQLSTATE;
    END;
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.lead_do_site_no_crm() IS 'Gatilho da ml.origens_do_contato: a pessoa que chega por uma entrada do site (chat, formulário, cadastro, mini teste) vira lead quente no CRM na hora (DEC-350, trava 109); nunca derruba a entrada do evento.';
REVOKE ALL ON FUNCTION ml.lead_do_site_no_crm() FROM PUBLIC;
DROP TRIGGER IF EXISTS lead_do_site_no_crm ON ml.origens_do_contato;
CREATE TRIGGER lead_do_site_no_crm AFTER INSERT ON ml.origens_do_contato
  FOR EACH ROW EXECUTE FUNCTION ml.lead_do_site_no_crm();

-- ---------- 4. O lead sem horário não vira pergunta ao Jean (sobre a do sql/054, DEC-352) ----------
CREATE OR REPLACE FUNCTION ml.perguntas_do_dia(p_agora timestamptz DEFAULT now())
RETURNS TABLE (relacao_id bigint, missao_id bigint, pergunta text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c record; v_feitas integer; v_hoje date := (p_agora AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  IF extract(isodow FROM p_agora AT TIME ZONE 'America/Sao_Paulo') >= 6 THEN RETURN; END IF;
  v_feitas := (SELECT count(*) FROM ml.perguntas_crm q WHERE (q.perguntada_em AT TIME ZONE 'America/Sao_Paulo')::date = v_hoje);
  FOR c IN
    SELECT x.* FROM (
      SELECT r.id, r.pessoa_id, r.missao_origem_id, 1 AS ordem, 'reuniao_aconteceu' AS tipo,
             to_char(COALESCE(r.reuniao_em, r.atualizada_em) AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD HH24:MI') AS referencia,
             'a reunião com ' || ml.nome_no_crm(r.pessoa_id) || ' aconteceu' AS pergunta, r.atualizada_em
      FROM ml.relacoes r
      WHERE r.etapa = 'reuniao_marcada'
        AND ml.somar_dias_uteis(COALESCE(r.reuniao_em, r.atualizada_em + interval '7 days'), 1) <= p_agora
        AND COALESCE(r.reuniao_em, r.atualizada_em) >= p_agora - interval '30 days'
      UNION ALL
      SELECT r.id, r.pessoa_id, r.missao_origem_id, 2, 'proximo_passo',
             to_char(r.atualizada_em AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD HH24:MI'),
             'depois da reunião com ' || ml.nome_no_crm(r.pessoa_id) || ', qual é o próximo passo', r.atualizada_em
      FROM ml.relacoes r
      WHERE r.etapa = 'reuniao_feita' AND r.proximo_passo IS NULL AND ml.somar_dias_uteis(r.atualizada_em, 3) <= p_agora
        AND r.atualizada_em >= p_agora - interval '30 days'
      -- O lead sem reunião marcada não vira pergunta (DEC-352): o padrão vale, e os retornos dela (o 61) seguem sem o Jean.
    ) x
    JOIN ml.tipos_crm t ON t.chave = (SELECT r2.tipo FROM ml.relacoes r2 WHERE r2.id = x.id) AND t.funil
    WHERE NOT EXISTS (SELECT 1 FROM ml.perguntas_crm q WHERE q.relacao_id = x.id AND q.tipo = x.tipo AND q.referencia = x.referencia)
      -- A pessoa que pediu para sair não entra (o pare apaga o resto; aqui, por garantia).
      AND NOT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.bloqueios b ON b.numero_hmac = k.numero_hmac WHERE k.pessoa_id = x.pessoa_id)
      -- O que o Jean acabou de contar daquela relação já responde.
      AND NOT EXISTS (SELECT 1 FROM ml.atividades a WHERE a.relacao_id = x.id AND a.tipo = 'jean_contou'
                      AND a.quando >= (x.referencia::timestamp AT TIME ZONE 'America/Sao_Paulo'))
    ORDER BY x.ordem, x.atualizada_em
    LIMIT GREATEST(3 - v_feitas, 0)
  LOOP
    INSERT INTO ml.perguntas_crm (relacao_id, tipo, referencia, perguntada_em) VALUES (c.id, c.tipo, c.referencia, p_agora)
      ON CONFLICT DO NOTHING;
    IF NOT FOUND THEN CONTINUE; END IF;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, quando, quem, tipo, texto)
    VALUES (c.pessoa_id, c.id, p_agora, 'ela', 'pergunta', left('Perguntei ao Jean: ' || c.pergunta, 200));
    relacao_id := c.id; missao_id := c.missao_origem_id; pergunta := c.pergunta;
    RETURN NEXT;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.perguntas_do_dia(timestamptz) IS 'Workflow 62: as perguntas do dia ao Jean sobre o CRM (a reunião que passou e o próximo passo; o lead sem horário saiu, DEC-352), só em dia útil, até 3 por dia; p_agora só muda no teste, cada uma uma vez (DEC-185, DEC-187, trava 54).';
REVOKE ALL ON FUNCTION ml.perguntas_do_dia(timestamptz) FROM PUBLIC;
