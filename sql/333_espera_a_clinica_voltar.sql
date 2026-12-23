-- 333_espera_a_clinica_voltar.sql — O retorno e o check-in esperam a clínica voltar do recesso (DEC-589; travas 52, 162 e 169).
-- Quem usa: o 97 (a ml.guardar_situacao), o 61 (a ml.parar_pela_situacao e a ml.prazo_do_checkin) e o 22 (a ml.conferir_situacao).
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado de produção: não. Nenhuma mensagem sai por causa deste arquivo: ele só faz esperar.
-- Vale quando a RXSync mandar o agenda_volta_em (o sql/278 de lá, o contrato 1.1.0); sem o campo, tudo segue como hoje.
-- O que é:
--   1. ml.situacoes_rxsync.agenda_volta_em: o dia em que a clínica fechada volta a atender, como a RXSync respondeu.
--   2. O retorno do CRM e o check-in que vencem com a clínica fechada passam para o dia da volta, às 10h ou no primeiro horário em que
--      ela escreve. Não gastam a vez. O prazo do check-in do 30º dia conta da volta, no máximo até o 40º dia.
--   3. O que já estava na fila é conferido na hora de sair e também espera.
--   4. A data que o Jean marcou e a que a própria pessoa pediu valem mais que o recesso.
-- Funções recriadas a partir da última versão: guardar_situacao e parar_pela_situacao (322), conferir_situacao (319) e prazo_do_checkin (293).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O dia da volta ----------
ALTER TABLE ml.situacoes_rxsync ADD COLUMN IF NOT EXISTS agenda_volta_em date;
COMMENT ON COLUMN ml.situacoes_rxsync.agenda_volta_em IS 'O primeiro dia de atendimento, quando a RXSync diz que a clínica está fechada por recesso, férias ou feriado (DEC-589); vazio: aberta, sem agenda ou sem resposta.';

CREATE OR REPLACE FUNCTION ml.clinica_volta_em(p_contato bigint)
RETURNS timestamptz
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Só a resposta que ainda vale, e só um dia que não chegou.
  SELECT COALESCE(ml.horario_util_do_checkin(p_contato, (s.agenda_volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo'),
                  (s.agenda_volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo')
  FROM ml.situacoes_rxsync s
  WHERE s.contato_id = p_contato AND ml.touch_point_ligado('rxsync.estado') AND ml.situacao_vale(s.contato_id, s.consultada_em)
    AND s.agenda_volta_em > (now() AT TIME ZONE 'America/Sao_Paulo')::date;
$fn$;
COMMENT ON FUNCTION ml.clinica_volta_em(bigint) IS 'Quando ela pode procurar a clínica que está fechada: o dia da volta, às 10h ou no primeiro horário em que ela escreve; vazio, se a clínica não está fechada ou não se sabe (DEC-589).';
REVOKE ALL ON FUNCTION ml.clinica_volta_em(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.data_do_retorno_escolhida(p_relacao bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- O pedido da pessoa (também com o retorno dele já na fila: escrito, ele deixa de contar como aberto), o dia que ela deu para voltar a falar
  -- ou a data do Jean (a coluna do sql/315; lida assim, a ordem dos dois SQL não
  -- importa).
  SELECT COALESCE((SELECT ml.retorno_pedido_aberto(r.contato_id) IS NOT NULL
                          OR EXISTS (SELECT 1 FROM ml.retornos_pedidos p JOIN ml.mensagens f ON f.id = p.mensagem_id
                                     WHERE p.contato_id = r.contato_id AND p.cancelado_em IS NULL AND f.estado = 'na_fila')
                          OR (r.volta_em IS NOT NULL AND r.retornos_feitos = 0)
                          OR to_jsonb(r)->>'retorno_marcado_em' IS NOT NULL FROM ml.relacoes r WHERE r.id = p_relacao), false);
$fn$;
COMMENT ON FUNCTION ml.data_do_retorno_escolhida(bigint) IS 'Se a data do próximo retorno foi escolhida pela própria pessoa ou pelo Jean: essa vale mais que o recesso (DEC-589).';
REVOKE ALL ON FUNCTION ml.data_do_retorno_escolhida(bigint) FROM PUBLIC;

-- ---------- 2. A espera ----------
CREATE OR REPLACE FUNCTION ml.esperar_a_clinica_voltar()
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record;
BEGIN
  -- O retorno do CRM; o fim dos retornos, que não manda nada, não espera.
  FOR x IN
    SELECT r.id, r.pessoa_id, k.missao_id, ml.clinica_volta_em(r.contato_id) AS volta
    FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos AND t.negocio = 'rxsync' JOIN ml.contatos k ON k.id = r.contato_id
    WHERE r.aberta AND NOT r.retornos_parados AND r.retorno_em <= now() AND r.retornos_feitos < ml.retornos_maximos(r.id)
      AND NOT ml.data_do_retorno_escolhida(r.id)
    FOR UPDATE OF r
  LOOP
    CONTINUE WHEN x.volta IS NULL;
    UPDATE ml.relacoes SET retorno_em = x.volta WHERE id = x.id;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
    VALUES (x.pessoa_id, x.id, x.missao_id, 'ela', 'retorno', 'A clínica está fechada: o retorno espera até ' || to_char(x.volta AT TIME ZONE 'America/Sao_Paulo', 'DD/MM'));
  END LOOP;
  -- O check-in: o mesmo, sem gastar a vez.
  FOR x IN
    SELECT r.id, ml.clinica_volta_em(r.contato_id) AS volta FROM ml.retomadas r
    WHERE r.marca = 'rxsync' AND r.gatilho = 'cliente.golive' AND r.estado IN ('esperando', 'ativa') AND r.proximo_em <= now()
    FOR UPDATE OF r
  LOOP
    CONTINUE WHEN x.volta IS NULL;
    UPDATE ml.retomadas SET proximo_em = x.volta, detalhe = detalhe || jsonb_build_object('volta_do_recesso', x.volta) WHERE id = x.id;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.esperar_a_clinica_voltar() IS 'O retorno do CRM e o check-in que vencem com a clínica fechada passam para o dia da volta dela (DEC-589, travas 52 e 169). Quem chama: a ml.parar_pela_situacao, no 61.';
REVOKE ALL ON FUNCTION ml.esperar_a_clinica_voltar() FROM PUBLIC;

-- ---------- 3. As funções que mudam ----------
CREATE OR REPLACE FUNCTION ml.guardar_situacao(p_contato bigint, p_ref text, p_codigo integer, p_corpo jsonb)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE s ml.situacoes_rxsync; v_sit text; v_ok boolean; v_clinica boolean := p_ref LIKE 'CLI-%';
BEGIN
  SELECT * INTO s FROM ml.situacoes_rxsync WHERE contato_id = p_contato FOR UPDATE;
  -- A resposta nova sempre grava por cima da guardada.
  IF NOT FOUND THEN RETURN 'ignorado'; END IF;
  -- O código mudou no meio (chegou um cadastro novo): a resposta é de outro, e a pergunta sai de novo.
  IF ml.codigo_na_rxsync(p_contato) IS DISTINCT FROM p_ref THEN RETURN 'ignorado'; END IF;
  -- O 429, o 5xx (menos o 503) e a falta de resposta: de novo no minuto seguinte, até os 15 minutos.
  IF COALESCE(p_codigo, 0) = 0 OR p_codigo = 429 OR (p_codigo >= 500 AND p_codigo <> 503) THEN RETURN 'tentar_de_novo'; END IF;
  v_ok := COALESCE(p_codigo = 200 AND jsonb_typeof(p_corpo) = 'object' AND p_corpo->>'ref' = p_ref
                   AND p_corpo->>'tipo' = CASE WHEN v_clinica THEN 'clinica' ELSE 'lead' END, false);
  IF v_ok AND v_clinica THEN
    v_sit := ml.situacao_da_clinica(p_corpo);
  ELSIF v_ok THEN
    v_sit := ml.situacao_do_lead(p_corpo);
  END IF;
  UPDATE ml.situacoes_rxsync SET consultada_em = now(), situacao = v_sit,
    whatsapp = CASE WHEN v_ok AND v_clinica AND jsonb_typeof(p_corpo->'whatsapp_conectado') = 'boolean' THEN (p_corpo->>'whatsapp_conectado')::boolean END,
    em_dia = CASE WHEN v_ok AND v_clinica AND p_corpo->>'cobranca' IN ('em_dia', 'atrasada') THEN p_corpo->>'cobranca' = 'em_dia' END,
    em_uso = CASE WHEN v_ok AND v_clinica AND p_corpo->>'ultima_mensagem_ha_dias' ~ '^\d{1,5}$' THEN (p_corpo->>'ultima_mensagem_ha_dias')::integer < 14 END,
    -- O dia da volta da clínica fechada (DEC-589), também a do lead com conta: até 60 dias, pelo contrato; fora disso, não se sabe.
    agenda_volta_em = CASE WHEN v_ok AND length(p_corpo->>'agenda_volta_em') = 10 AND ml.data_do_jean(p_corpo->>'agenda_volta_em') BETWEEN now() AND now() + interval '62 days'
      THEN (p_corpo->>'agenda_volta_em')::date END
  WHERE contato_id = p_contato;
  RETURN CASE WHEN v_sit IS NOT NULL THEN 'guardada' WHEN p_codigo IN (404, 503) THEN 'sem_resposta' ELSE 'erro' END;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.parar_pela_situacao()
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NOT ml.touch_point_ligado('rxsync.estado') THEN RETURN; END IF;
  UPDATE ml.retomadas r SET estado = 'parada', motivo = 'resolvido', acabou_em = now(),
    estado_rxsync = CASE WHEN s.situacao IN ('encerrada', 'cancelou') THEN 'ja_saiu' WHEN r.gatilho = 'cobranca.atrasada' THEN 'ja_pagou'
                         WHEN r.gatilho = 'whatsapp.caiu' THEN 'ja_voltou' ELSE 'ja_tem' END
  -- Sem a pergunta à RXSync (o contato sem código), ainda vale o cadastro concluído noutro número da clínica (DEC-574).
  FROM ml.retomadas q LEFT JOIN ml.situacoes_rxsync s ON s.contato_id = q.contato_id
  WHERE q.id = r.id AND r.marca = 'rxsync' AND r.estado IN ('esperando', 'ativa') AND r.proximo_em <= now()
    AND ml.caso_desmentido(r.gatilho, r.detalhe, r.passo, r.contato_id);
  -- O retorno do CRM é a conversa da venda: quem já contratou ou já cancelou não recebe; o que a pessoa pediu, sim.
  WITH u AS (
    UPDATE ml.relacoes r SET retornos_parados = true, retorno_em = NULL
    FROM ml.situacoes_rxsync s, ml.tipos_crm t
    WHERE s.contato_id = r.contato_id AND t.chave = r.tipo AND t.retornos AND t.negocio = 'rxsync'
      AND r.aberta AND NOT r.retornos_parados AND r.retorno_em <= now()
      AND ml.situacao_vale(s.contato_id, s.consultada_em) AND s.situacao IN ('em_implantacao', 'no_ar', 'contratou', 'suspensa', 'encerrada', 'cancelou')
      AND ml.retorno_pedido_aberto(r.contato_id) IS NULL
    RETURNING r.id, r.pessoa_id, r.contato_id, s.situacao)
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  SELECT u.pessoa_id, u.id, k.missao_id, 'ela', 'retorno',
         CASE WHEN u.situacao IN ('encerrada', 'cancelou') THEN 'Os retornos pararam: a RXSync diz que a conta foi encerrada' ELSE 'Os retornos pararam: a RXSync diz que já é cliente ou que está fechando' END
  FROM u JOIN ml.contatos k ON k.id = u.contato_id;
  -- E o que segue valendo espera a clínica voltar do recesso (DEC-589).
  PERFORM ml.esperar_a_clinica_voltar();
END
$fn$;

CREATE OR REPLACE FUNCTION ml.conferir_situacao(p_mensagem bigint)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; r ml.retomadas; v_texto text;
BEGIN
  IF NOT ml.touch_point_ligado('rxsync.estado') OR NOT ml.iniciativa_na_rxsync(p_mensagem) THEN RETURN 'ok'; END IF;
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  -- O texto aprovado (DEC-531) que já saiu com a RXSync confirmando há até 45 minutos: vale a confirmação dele, que é pelo
  -- código da clínica da vez, e só uma situação mais nova o desmente.
  SELECT * INTO r FROM ml.retomadas x WHERE x.texto_fixo_mensagem = COALESCE(m.parte_de, m.id);
  IF FOUND AND r.texto_fixo IN ('conta_sem_whatsapp', 'conta_3_dia', 'conta_7_dia', 'teste_acabando') AND r.estado_rxsync = 'seguir' AND r.texto_fixo_perguntado_em > now() - interval '45 minutes' THEN
    RETURN CASE WHEN ml.caso_desmentido(CASE r.texto_fixo WHEN 'conta_sem_whatsapp' THEN 'onboarding.parado' WHEN 'teste_acabando' THEN 'teste.acabando' ELSE 'texto.retorno' END, '{}', 0, m.contato_id)
                THEN 'desmente' ELSE 'ok' END;
  END IF;
  PERFORM ml.pedir_situacao(m.contato_id);
  IF NOT ml.situacao_pronta(m.contato_id) THEN RETURN 'esperar'; END IF;
  -- A outra que pode ser a mesma clínica também é perguntada, quando esta mensagem poderia dizer o contrário (DEC-574).
  IF NOT ml.outra_clinica_pronta(m.id) THEN RETURN 'esperar'; END IF;
  IF m.iniciativa IN ('retomada', 'cobranca') THEN
    SELECT * INTO r FROM ml.retomadas x WHERE x.contato_id = m.contato_id AND x.passo > 0 AND x.ultima_vez_em <= m.criada_em
    ORDER BY x.ultima_vez_em DESC, x.id DESC LIMIT 1;
    IF FOUND AND ml.caso_desmentido(r.gatilho, r.detalhe, r.passo - 1, m.contato_id) THEN RETURN 'desmente'; END IF;
  END IF;
  -- O retorno e o check-in que já estavam na fila também esperam a clínica voltar (DEC-589): saem dela sem gastar a vez, e o dia novo é o
  -- da volta. O que o Jean soltou não passa por aqui.
  IF ml.clinica_volta_em(m.contato_id) IS NOT NULL
     AND ((m.iniciativa = 'retomada' AND r.gatilho = 'cliente.golive')
          OR (m.retorno AND NOT EXISTS (SELECT 1 FROM ml.relacoes x WHERE x.contato_id = m.contato_id AND x.aberta AND ml.data_do_retorno_escolhida(x.id)))) THEN
    RETURN 'texto';
  END IF;
  -- As partes são conferidas juntas, como a pessoa lê.
  SELECT string_agg(x.texto, ' ' ORDER BY x.id) INTO v_texto FROM ml.mensagens x
  WHERE x.id = COALESCE(m.parte_de, m.id) OR x.parte_de = COALESCE(m.parte_de, m.id);
  RETURN CASE WHEN ml.texto_desdiz_a_situacao(v_texto, m.contato_id) THEN 'texto' ELSE 'ok' END;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.prazo_do_checkin(p_retomada bigint)
RETURNS timestamptz
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; v timestamptz; v_dia timestamptz; v_fora timestamptz;
BEGIN
  SELECT * INTO r FROM ml.retomadas WHERE id = p_retomada AND gatilho = 'cliente.golive';
  IF NOT FOUND THEN RETURN NULL; END IF;
  v_dia := ml.depois_do_dia_sem_iniciativa(r.evento_em + interval '30 days');
  -- Com a clínica fora do ar ou fechada (DEC-589), conta de quando ela voltou.
  v_fora := GREATEST((r.detalhe->>'fora_do_ar_ate')::timestamptz, (r.detalhe->>'volta_do_recesso')::timestamptz);
  v := ml.horario_util_do_checkin(r.contato_id, GREATEST(v_dia, v_fora));
  -- E mais um dia útil inteiro, para o que o 61 não conseguiu no primeiro (a fila, a pergunta à RXSync, o texto que caiu).
  v := ml.horario_util_do_checkin(r.contato_id, ((v AT TIME ZONE 'America/Sao_Paulo')::date + 1)::timestamp AT TIME ZONE 'America/Sao_Paulo');
  v := ((v AT TIME ZONE 'America/Sao_Paulo')::date + 1)::timestamp AT TIME ZONE 'America/Sao_Paulo';
  -- O teto da espera pela volta: o 40º dia. Quem já passou dele não recebe mais a pergunta do primeiro mês.
  RETURN CASE WHEN v_fora > v_dia THEN LEAST(v, r.evento_em + interval '40 days') ELSE v END;
END
$fn$;
COMMENT ON FUNCTION ml.prazo_do_checkin(bigint) IS 'Até quando o check-in do 30º dia pode sair: o fim do segundo dia útil a partir do dia dele, da volta do WhatsApp ou da volta do recesso da clínica, no máximo até o 40º dia na espera (DEC-545, DEC-589, trava 169).';
