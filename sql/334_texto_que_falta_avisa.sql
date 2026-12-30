-- 334_texto_que_falta_avisa.sql — O texto aprovado que faltar no que a RXSync publicou espera, e o Jean fica sabendo (DEC-579; travas 163 e 167).
-- Quem usa: o 93 (a ml.textos_fixos_a_enfileirar), o 01 (a ml.vigiar_e_por_na_fila, de hora em hora) e o 30 (a ml.alarme_do_aviso).
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: não. Nada sai por causa dele, nada é solto e nada liga.
-- O que é:
--   1. ml.textos_faltando: os momentos em uso cujo texto não está na versão que vale (sem publicação, sem o texto ou sem o preço dele).
--   2. A vez que precisa do texto que falta espera, em vez de acabar calada; o prazo dela continua. Nada vazio nem com marcador sai.
--   3. O alarme "textos_faltando", uma vez, e a volta, "textos_voltaram", pela fila do aviso confirmado.
-- Funções recriadas a partir da última versão: textos_fixos_a_enfileirar (331), vigiar_e_por_na_fila (306) e alarme_do_aviso (285).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O que falta ----------
CREATE OR REPLACE FUNCTION ml.textos_faltando()
RETURNS text[]
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(array_agg(m ORDER BY m), '{}') FROM unnest(ml.momentos_da_marca('rxsync')) m
  WHERE CASE WHEN m LIKE 'oferta\_direta\__'
    -- A abertura só faz falta com a prospecção da RXSync ligada.
    THEN ml.oferta_direta_texto(right(m, 1)) IS NULL
      AND EXISTS (SELECT 1 FROM ml.cerca c WHERE c.estado = 'ligada') AND EXISTS (SELECT 1 FROM ml.frentes f WHERE f.negocio = 'rxsync' AND f.estado = 'ativa')
    ELSE ml.texto_aprovado_do_momento(m) IS NULL AND ml.touch_point_ligado(ml.touch_point_do_texto(m)) END;
$fn$;
COMMENT ON FUNCTION ml.textos_faltando() IS 'Os momentos em uso sem o texto aprovado na versão que a RXSync publicou (DEC-579). Vazio: está tudo lá.';
REVOKE ALL ON FUNCTION ml.textos_faltando() FROM PUBLIC;

-- ---------- 2. A vez espera o texto ----------
CREATE OR REPLACE FUNCTION ml.textos_fixos_a_enfileirar()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE g ml.estado_geral; x record; k ml.contatos; mi ml.missoes; v_txt text; v_msg bigint; v_motivo text; n integer := 0; v_hora boolean; v_data date;
BEGIN
  PERFORM ml.abrir_retornos_fixos();
  PERFORM ml.conta_volta_a_esperar();
  v_hora := ml.hora_do_texto_fixo(now());
  -- O que foi à fila e não saiu: desligado, sai da fila e acaba; fora do horário, sai da fila e espera o próximo dia útil.
  FOR x IN
    SELECT r.id, r.texto_fixo_mensagem AS msg, NOT ml.touch_point_ligado(ml.touch_point_do_texto(r.texto_fixo)) AS desligado
    FROM ml.retomadas r JOIN ml.mensagens m ON m.id = r.texto_fixo_mensagem
    WHERE m.estado = 'na_fila' AND m.tentou_em IS DISTINCT FROM 'infinity'::timestamptz
      AND (NOT v_hora OR NOT ml.touch_point_ligado(ml.touch_point_do_texto(r.texto_fixo)))
    ORDER BY r.id FOR UPDATE OF r, m SKIP LOCKED
  LOOP
    UPDATE ml.mensagens SET estado = 'descartada', motivo = CASE WHEN x.desligado THEN 'texto_desligado' ELSE 'espera_dia_util' END WHERE id = x.msg;
    IF x.desligado THEN
      UPDATE ml.retomadas SET estado = 'parada', motivo = 'desligada', acabou_em = now() WHERE id = x.id;
    ELSE
      BEGIN
        UPDATE ml.retomadas SET estado = 'ativa', motivo = NULL, acabou_em = NULL, passo = 0, texto_fixo_mensagem = NULL, estado_rxsync = NULL, texto_fixo_perguntado_em = NULL WHERE id = x.id;
      EXCEPTION WHEN unique_violation THEN NULL;  -- Outra vez da mesma pessoa abriu enquanto isso: a de agora vale.
      END;
    END IF;
  END LOOP;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar OR NOT v_hora THEN RETURN 0; END IF;
  FOR x IN SELECT r.* FROM ml.retomadas r
           WHERE r.texto_fixo IS NOT NULL AND r.estado IN ('esperando', 'ativa') AND r.passo = 0 AND r.texto_fixo_em <= now()
           ORDER BY r.texto_fixo_em, r.id LIMIT 200 FOR UPDATE SKIP LOCKED
  LOOP
    EXIT WHEN n >= 5;
    SELECT * INTO k FROM ml.contatos WHERE id = x.contato_id;
    SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
    v_data := CASE WHEN x.detalhe->>'termina_em' ~ '^\d{4}-\d{2}-\d{2}' THEN left(x.detalhe->>'termina_em', 10)::date END;
    v_motivo := CASE
      WHEN k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
        OR ml.pediu_silencio(k.numero_hmac)
        -- Quem só pediu a resposta no chat do site (trava 95).
        OR ml.so_responder_na_marca(k.id) THEN 'saiu'
      -- O número passou a ser o da assistente da clínica.
      WHEN EXISTS (SELECT 1 FROM ml.contatos c WHERE c.marca = x.marca AND c.numero_hmac = k.numero_hmac AND c.numero_da_assistente_em IS NOT NULL) THEN 'resolvido'
      WHEN NOT ml.touch_point_ligado(ml.touch_point_do_texto(x.texto_fixo)) OR NOT ml.retomada_ligada(x.marca, x.gatilho) THEN 'desligada'
      -- A conta sem o WhatsApp (DEC-539): o que a pessoa escreve antes do texto é conversa, e ele espera; o não e a data
      -- combinada acabam com ele.
      WHEN x.texto_fixo = 'conta_sem_whatsapp' THEN ml.para_o_retorno_fixo(k.id, x.texto_fixo)
      -- A resposta em qualquer conversa dela na marca.
      WHEN x.gatilho = 'texto.retorno' THEN CASE WHEN ml.respondeu_ao_texto(k.id, x.texto_fixo, x.evento_em) THEN 'respondeu' ELSE ml.para_o_retorno_fixo(k.id, x.texto_fixo) END
      WHEN EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos c ON c.id = m.contato_id
                   WHERE c.numero_hmac = k.numero_hmac AND c.marca = x.marca AND m.direcao = 'entrada' AND m.automatica IS NULL
                     AND m.criada_em >= x.evento_em) THEN 'respondeu'
      -- O texto diz até quando vai o teste: depois do dia, ele não é mais verdade.
      WHEN x.texto_fixo = 'teste_acabando' AND (v_data IS NULL OR v_data < (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN 'prazo'
    END;
    IF v_motivo IS NOT NULL THEN
      UPDATE ml.retomadas SET estado = 'parada', motivo = v_motivo, acabou_em = now() WHERE id = x.id;
      CONTINUE;
    END IF;
    -- O que espera, sem perder a vez (o prazo de sempre acaba com ela).
    CONTINUE WHEN x.estado_rxsync IS NOT DISTINCT FROM 'esperando'
      OR NOT k.ativo OR k.pausado_em IS NOT NULL OR k.segurada_em IS NOT NULL OR mi.estado <> 'em_andamento' OR mi.pausada_pela IS NOT NULL
      OR NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now())
      OR ml.numero_tem_fila(k.id)
      -- O retorno também espera quem está com o Jean e a pausa de todos os retornos (DEC-533).
      OR (x.gatilho = 'texto.retorno' AND (g.retornos_pausados OR k.estado IN ('precisa_do_jean', 'quer_fechar')))
      -- Os três textos da conta sem o WhatsApp (DEC-539, trava 97): 24 horas sem mensagem de nenhum lado e nada pendente com ela.
      OR (x.texto_fixo IN ('conta_sem_whatsapp', 'conta_3_dia', 'conta_7_dia') AND (ml.conversa_em_24_horas(k.id) OR ml.pendente_com_a_pessoa(k.id)))
      -- A conversa da empresa com a frente parada: a mensagem ficaria presa na fila; aqui, o prazo da vez acaba com ela.
      OR (mi.da_empresa AND NOT ml.frente_trabalha(mi.frente_id))
      -- O Jean parou os retornos desta pessoa, ou ela espera uma resposta dele.
      OR EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo WHERE r.pessoa_id = k.pessoa_id AND t.negocio = x.marca
                   AND r.retornos_parados AND (r.parados_pela_assistente_em IS NULL OR r.parados_pelo_jean_em IS NOT NULL
                        OR r.parados_pelo_nao_em IS NOT NULL OR r.parados_por_robo_em IS NOT NULL))
      OR EXISTS (SELECT 1 FROM ml.escaladas s JOIN ml.contatos c ON c.id = s.contato_id WHERE c.numero_hmac = k.numero_hmac AND s.estado = 'esperando')
      -- A clínica com o WhatsApp fora do ar recebe o aviso da queda, não a pergunta do fim do teste.
      OR (x.texto_fixo IN ('teste_acabando', 'abertura') AND EXISTS (SELECT 1 FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id
            WHERE c.numero_hmac = k.numero_hmac AND q.gatilho = 'whatsapp.caiu' AND q.estado IN ('esperando', 'ativa')))
      -- No meio de uma conversa, o texto espera 1 hora de silêncio; o teste de abertura, que é para já, 15 minutos.
      OR EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos c ON c.id = m.contato_id
                 WHERE c.numero_hmac = k.numero_hmac AND c.marca = x.marca AND m.estado <> 'descartada'
                   AND GREATEST(m.criada_em, m.enviada_em) > now() - CASE WHEN x.texto_fixo = 'abertura' THEN interval '15 minutes' ELSE interval '1 hour' END);
    -- A conta, a abertura e o fim do teste afirmam como a clínica está: só saem com a RXSync confirmando agora (a resposta vale 45
    -- minutos). Sem o rxsync.estado, ou sem resposta, o texto espera, e o prazo acaba com ele.
    IF x.texto_fixo IN ('conta_sem_whatsapp', 'conta_3_dia', 'conta_7_dia', 'teste_acabando', 'abertura')
       AND NOT (x.estado_rxsync IS NOT DISTINCT FROM 'seguir' AND x.texto_fixo_perguntado_em > now() - interval '45 minutes') THEN
      IF ml.touch_point_ligado('rxsync.estado') AND (x.texto_fixo_perguntado_em IS NULL OR x.texto_fixo_perguntado_em <= now() - interval '45 minutes') THEN
        UPDATE ml.retomadas SET estado_rxsync = 'esperando', texto_fixo_perguntado_em = now() WHERE id = x.id;
      END IF;
      CONTINUE;
    END IF;
    v_txt := ml.montar_texto_fixo(x.texto_fixo, k.nome, k.empresa_site, v_data, now());
    -- O texto não está no que a RXSync publicou: a vez espera por ele, sem mandar nada, e o prazo dela continua (DEC-579).
    CONTINUE WHEN ml.texto_aprovado_do_momento(x.texto_fixo) IS NULL;
    IF v_txt IS NULL THEN
      UPDATE ml.retomadas SET estado = 'parada', motivo = 'sem_texto', acabou_em = now() WHERE id = x.id;
      CONTINUE;
    END IF;
    v_msg := ml.enfileirar_resposta(k.id, v_txt, 'texto');
    PERFORM ml.marcar_iniciativa(v_msg, 'retomada');
    UPDATE ml.retomadas SET passo = 1, ultima_vez_em = now(), estado = 'fim', motivo = 'tres_contatos', acabou_em = now(), texto_fixo_mensagem = v_msg
    WHERE id = x.id;
    n := n + 1;
  END LOOP;
  RETURN n;
EXCEPTION WHEN others THEN
  -- Um erro aqui nunca segura os eventos nem o aviso do lead novo, que rodam no mesmo minuto.
  RAISE WARNING 'textos aprovados não enfileirados: %', SQLSTATE;
  RETURN NULL;
END
$fn$;

REVOKE ALL ON FUNCTION ml.textos_fixos_a_enfileirar() FROM PUBLIC;

-- ---------- 3. O aviso ao Jean ----------
CREATE OR REPLACE FUNCTION ml.alarme_do_aviso(p_evento text, p_detalhe text)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN p_evento = 'numero_caiu'   THEN '{"chave": "numero", "fase": "abre"}'::jsonb
    WHEN p_evento = 'numero_voltou' THEN '{"chave": "numero", "fase": "fecha"}'
    WHEN p_evento = 'ia_parada'     THEN '{"chave": "ia_parada", "fase": "abre"}'
    WHEN p_evento = 'ia_destravou'  THEN '{"chave": "ia_parada", "fase": "fecha"}'
    WHEN p_evento = 'ia_reserva'    THEN '{"chave": "ia_reserva", "fase": "abre"}'
    WHEN p_evento = 'ia_voltou'     THEN '{"chave": "ia_reserva", "fase": "fecha"}'
    WHEN p_evento IN ('teto_do_dia', 'teto_do_mes') THEN jsonb_build_object('chave', p_evento, 'fase', 'abre')
    WHEN p_evento = 'teto_voltou' AND p_detalhe IN ('teto_do_dia', 'teto_do_mes') THEN jsonb_build_object('chave', p_detalhe, 'fase', 'fecha')
    WHEN p_evento = 'agenda_sem_ler' THEN '{"chave": "agenda", "fase": "abre"}'
    WHEN p_evento = 'agenda_voltou'  THEN '{"chave": "agenda", "fase": "fecha"}'
    WHEN p_evento = 'textos_faltando' THEN '{"chave": "textos", "fase": "abre"}'
    WHEN p_evento = 'textos_voltaram' THEN '{"chave": "textos", "fase": "fecha"}'
    WHEN p_evento IN ('acao_falhou', 'acao_voltou') AND split_part(COALESCE(p_detalhe, ''), ' ', 1) IN ('backup', 'publicar', 'vigiar', 'no-ar')
      THEN jsonb_build_object('chave', 'acao:' || split_part(p_detalhe, ' ', 1), 'fase', CASE p_evento WHEN 'acao_falhou' THEN 'abre' ELSE 'fecha' END)
    -- A falha que pode ter deixado alguém para trás (a ml.aviso_nos_dois diz qual), e a técnica que não se resolveu sozinha:
    -- a que continua, 6 horas ou mais depois.
    WHEN (p_evento = 'falha' AND ml.aviso_nos_dois(p_evento, p_detalhe)) OR p_evento = 'falha_continua'
      THEN jsonb_build_object('chave', left(ml.chave_da_falha(p_detalhe), 160), 'fase', 'abre')
    WHEN p_evento = 'falha_voltou' THEN jsonb_build_object('chave', left(ml.chave_da_falha(p_detalhe), 160), 'fase', 'fecha')
    -- Os de uma vez só: não têm volta para avisar, ou já são o aviso da volta (o fora_do_ar e o banco_voltou).
    WHEN p_evento IN ('fora_do_ar', 'banco_voltou', 'numero_trocado', 'troca_falhou', 'chat_site_teto', 'audio_sem_arquivo', 'mensagem_sem_numero',
                      'envio_incerto', 'falha_no_envio', 'parecer_nao_saiu', 'comandos_demais', 'protecao_sem_aviso')
      OR (p_evento = 'freio' AND COALESCE(p_detalhe, '') ~ '\(numero_fora\)$')
      THEN '{"fase": "uma_vez"}' END;
$fn$;
REVOKE ALL ON FUNCTION ml.alarme_do_aviso(text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.vigiar_textos_publicados()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer := cardinality(ml.textos_faltando()); v_aberto boolean := EXISTS (SELECT 1 FROM ml.alarmes x WHERE x.chave = 'textos' AND x.voltou_em IS NULL);
BEGIN
  IF n > 0 AND NOT v_aberto THEN PERFORM ml.por_na_fila('textos_faltando', n::text); END IF;
  -- A volta só com os textos lá de verdade: o touch point desligado ou o "parar tudo" não é volta.
  IF v_aberto AND NOT EXISTS (SELECT 1 FROM unnest(ml.momentos_da_marca('rxsync')) m WHERE ml.texto_publicado('rxsync', m) IS NULL) THEN
    PERFORM ml.por_na_fila('textos_voltaram', '');
  END IF;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.vigiar_textos_publicados() IS 'Workflow 01, de hora em hora, pela ml.vigiar_e_por_na_fila: avisa o Jean, uma vez, que falta texto aprovado da RXSync em uso, e outra quando todos voltam (DEC-579, trava 167).';
REVOKE ALL ON FUNCTION ml.vigiar_textos_publicados() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.vigiar_e_por_na_fila()
RETURNS TABLE (evento text, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record;
BEGIN
  PERFORM ml.vigiar_textos_publicados();
  -- Tudo o que ela marca como avisado entra na fila na mesma gravação: se o 30 falhar, não se perde.
  FOR x IN SELECT v.evento AS ev, v.detalhe AS det FROM ml.vigiar_falhas_e_comandos() v LOOP
    IF (ml.rota_com_fila(x.ev, x.det)->>'so_registro')::boolean THEN PERFORM ml.desviar_tecnico(x.ev, x.det); CONTINUE; END IF;
    evento := x.ev; detalhe := x.det; RETURN NEXT;
  END LOOP;
END
$fn$;
REVOKE ALL ON FUNCTION ml.vigiar_e_por_na_fila() FROM PUBLIC;
