-- 288_conta_sem_whatsapp_de_quem_conversou.sql — Quem conversou com ela e criou a conta também recebe os textos aprovados da conta
-- sem o WhatsApp, depois de 24 horas de silêncio (DEC-539; travas 97, 163 e 165; seção 3.30 de docs/fluxo/negocios.md).
-- Quem usa: o 93 (o evento e a ml.textos_fixos_a_enfileirar) e o 61.
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: não. Nada sai no Merge.
-- O que é: tudo só com o `rxsync.textos_fixos` ligado (e o `rxsync.retornos_fixos`, no 3º e no 7º dia), os dois desligados.
--   1. O cadastro concluído de quem conversou nos últimos 7 dias abre a vez da conta sem o WhatsApp. Antes, a trava 97 só juntava a
--      origem ao contato, e a pessoa não recebia nada.
--   2. Os três textos da conta esperam 24 horas sem mensagem de nenhum dos lados, dentro do prazo de cada um, e o que estiver
--      pendente com a pessoa: a pergunta ao Jean, a ajuda e a promessa.
--   3. O que a pessoa escreve antes do 1º texto é conversa, e ele espera; depois dele, é resposta, e nada mais sai.
--   Para todo o resto, a trava 97 é a mesma: os 7 dias, a missão do Jean aberta e as 72 horas do evento atrasado.
-- Funções recriadas a partir da última versão: vez_do_evento_atrasado (262) e textos_fixos_a_enfileirar (282).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.em_missao_do_jean(p_marca text, p_numero_hmac text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.contatos x JOIN ml.missoes mi ON mi.id = x.missao_id
                 WHERE x.numero_hmac = p_numero_hmac AND (x.marca = p_marca OR mi.negocio = p_marca OR x.negocio_interesse = p_marca)
                   AND NOT mi.permanente AND mi.estado IN ('aguardando', 'em_andamento', 'pausada', 'parecer_pronto')
                   AND x.esquecido_em IS NULL AND x.apagado_em IS NULL);
$fn$;
COMMENT ON FUNCTION ml.em_missao_do_jean(text, text) IS 'Se o número está numa missão do Jean da marca que não acabou: a primeira metade da ml.em_conversa_na_marca (DEC-315, DEC-539, trava 97).';
REVOKE ALL ON FUNCTION ml.em_missao_do_jean(text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.conversa_em_24_horas(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM ml.contatos k JOIN ml.contatos x ON x.numero_hmac = k.numero_hmac OR x.pessoa_id = k.pessoa_id
      JOIN ml.missoes mi ON mi.id = x.missao_id JOIN ml.mensagens m ON m.contato_id = x.id
    WHERE k.id = p_contato AND (x.marca = k.marca OR mi.negocio = k.marca OR x.negocio_interesse = k.marca)
      AND (m.direcao = 'entrada' OR m.estado IN ('na_fila', 'enviada')) AND GREATEST(m.criada_em, m.enviada_em) > now() - interval '24 hours');
$fn$;
COMMENT ON FUNCTION ml.conversa_em_24_horas(bigint) IS 'Se houve mensagem de algum dos lados nas últimas 24 horas, por qualquer número da pessoa na marca (DEC-539, trava 97).';
REVOKE ALL ON FUNCTION ml.conversa_em_24_horas(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.pendente_com_a_pessoa(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH c AS (SELECT x.id, x.estado FROM ml.contatos k JOIN ml.contatos x ON x.marca = k.marca AND (x.numero_hmac = k.numero_hmac OR x.pessoa_id = k.pessoa_id)
             WHERE k.id = p_contato)
  SELECT EXISTS (SELECT 1 FROM c WHERE c.estado IN ('precisa_do_jean', 'quer_fechar'))
      -- A promessa que ainda não foi cumprida ("vou ver com a equipe").
      OR EXISTS (SELECT 1 FROM ml.promessas p JOIN c ON c.id = p.contato_id WHERE p.fechada_em IS NULL)
      -- A ajuda pedida e ainda sem resposta; quem quer uma pessoa espera a palavra do Jean, e não a da Maria.
      OR EXISTS (SELECT 1 FROM ml.ajudas_avisadas a JOIN c ON c.id = a.contato_id
                 WHERE a.avisada_em > now() - interval '7 days'
                   AND NOT EXISTS (SELECT 1 FROM ml.mensagens s JOIN c o ON o.id = s.contato_id WHERE s.id > a.mensagem_id AND s.direcao = 'saida' AND s.estado = 'enviada'
                                     AND (a.sinal <> 'quer_pessoa' OR s.palavras_do_jean OR s.liberada_pelo_jean)));
$fn$;
COMMENT ON FUNCTION ml.pendente_com_a_pessoa(bigint) IS 'Se há algo aberto com a pessoa: ela espera o Jean, uma promessa ou a ajuda que pediu; os textos da conta sem o WhatsApp esperam (DEC-539).';
REVOKE ALL ON FUNCTION ml.pendente_com_a_pessoa(bigint) FROM PUBLIC;

-- O cadastro concluído de quem já conversava. Só o evento que a trava 97 parou, e só com o touch point ligado: ligar não abre
-- nada para o cadastro de antes.
CREATE OR REPLACE FUNCTION ml.abrir_a_conta_de_quem_conversou()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_em timestamptz;
BEGIN
  IF NOT ml.touch_point_ligado('rxsync.textos_fixos') OR OLD.telefone_hmac IS NULL OR ml.em_missao_do_jean(OLD.marca, OLD.telefone_hmac) THEN RETURN NULL; END IF;
  v_em := LEAST(COALESCE((OLD.corpo->>'ocorrido_em')::timestamptz, OLD.recebido_em), OLD.recebido_em);
  IF v_em < now() - interval '72 hours' THEN RETURN NULL; END IF;
  SELECT x.* INTO k FROM ml.contatos x JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE x.marca = OLD.marca AND x.numero_hmac = OLD.telefone_hmac AND x.numero IS NOT NULL AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
    AND mi.permanente AND mi.estado = 'em_andamento'
  ORDER BY x.ativo DESC, x.id DESC LIMIT 1;
  -- Uma vez por pessoa na marca, como na ml.abrir_retomada.
  IF NOT FOUND OR EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos x ON x.id = r.contato_id
                          WHERE x.marca = k.marca AND x.numero_hmac = k.numero_hmac AND r.gatilho = 'ficha.concluida') THEN RETURN NULL; END IF;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em)
  VALUES (k.id, k.marca, 'ficha.concluida', v_em, v_em, v_em) ON CONFLICT DO NOTHING;
  RETURN NULL;
EXCEPTION WHEN others THEN
  -- Um erro aqui nunca segura os eventos.
  RAISE WARNING 'a conta de quem conversou não abriu: %', SQLSTATE;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.abrir_a_conta_de_quem_conversou() IS 'Gatilho da ml.api_eventos (DEC-539, trava 97): o cadastro concluído de quem conversou nos últimos 7 dias abre o texto da conta sem o WhatsApp, que espera 24 horas de silêncio.';
REVOKE ALL ON FUNCTION ml.abrir_a_conta_de_quem_conversou() FROM PUBLIC;
DROP TRIGGER IF EXISTS zz_conta_de_quem_conversou ON ml.api_eventos;
CREATE TRIGGER zz_conta_de_quem_conversou AFTER UPDATE OF motivo ON ml.api_eventos FOR EACH ROW
  WHEN (NEW.motivo = 'ja_em_conversa' AND OLD.estado = 'a_trabalhar' AND OLD.marca = 'rxsync' AND OLD.tipo = 'ficha.concluida')
  EXECUTE FUNCTION ml.abrir_a_conta_de_quem_conversou();

-- O 61 e o chat do site param a vez quando a pessoa escreve. Antes do 1º texto, isso é conversa: a vez volta a esperar, dentro
-- do prazo dela.
CREATE OR REPLACE FUNCTION ml.conta_volta_a_esperar()
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record;
BEGIN
  IF NOT ml.touch_point_ligado('rxsync.textos_fixos') THEN RETURN; END IF;
  FOR x IN
    SELECT r.id FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id
    WHERE r.texto_fixo = 'conta_sem_whatsapp' AND r.passo = 0 AND r.estado = 'parada' AND r.motivo = 'respondeu'
      AND now() <= ml.prazo_sem_os_dias_parados(r.evento_em, ml.prazo_do_caso(r.gatilho))
      AND ml.para_o_retorno_fixo(k.id, r.texto_fixo) IS NULL
      -- Outra vez da pessoa já aberta (a do chat, ou o aviso mais novo da conta) vale no lugar dela.
      AND NOT EXISTS (SELECT 1 FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id
                      WHERE c.numero_hmac = k.numero_hmac AND c.marca = k.marca AND q.id <> r.id
                        AND (q.estado IN ('esperando', 'ativa') OR (q.texto_fixo = 'conta_sem_whatsapp' AND (q.passo > 0 OR q.id > r.id))))
    ORDER BY r.id FOR UPDATE OF r SKIP LOCKED
  LOOP
    BEGIN
      UPDATE ml.retomadas SET estado = 'ativa', motivo = NULL, acabou_em = NULL WHERE id = x.id;
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.conta_volta_a_esperar() IS 'Chamada pela ml.textos_fixos_a_enfileirar (DEC-539): a vez da conta sem o WhatsApp que parou porque a pessoa escreveu antes do 1º texto volta a esperar o silêncio, dentro do prazo.';
REVOKE ALL ON FUNCTION ml.conta_volta_a_esperar() FROM PUBLIC;

-- ---------- As funções de antes ----------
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
  -- A conta sem o WhatsApp com o texto aprovado (DEC-539): a vez abre e espera a conversa parar, em vez de se perder.
  IF NEW.gatilho = 'onboarding.parado' AND NEW.marca = 'rxsync' AND NEW.detalhe->>'etapa' = 'conectar_whatsapp' AND ml.touch_point_ligado('rxsync.textos_fixos')
     AND NOT ml.em_missao_do_jean(NEW.marca, k.numero_hmac) THEN
    RETURN NEW;
  END IF;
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
        OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
        OR EXISTS (SELECT 1 FROM ml.nao_responder b WHERE b.numero_hmac = k.numero_hmac)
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
COMMENT ON FUNCTION ml.textos_fixos_a_enfileirar() IS 'Workflow 93, de minuto em minuto (DEC-531, trava 163): põe na fila o texto aprovado de cada momento, um por vez aberta, no horário comercial de dia útil e com tudo o que segura a iniciativa dela; devolve quantos.';
REVOKE ALL ON FUNCTION ml.textos_fixos_a_enfileirar() FROM PUBLIC;
