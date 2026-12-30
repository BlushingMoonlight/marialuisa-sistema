-- 293_checkin_no_horario_util.sql — O check-in do 30º dia não se perde porque caiu no sábado à tarde, no domingo, num feriado ou no
-- recesso: sai no primeiro horário útil seguinte, uma vez só (DEC-545; trava 169; seção 3.7 de docs/fluxo/negocios.md).
-- Quem usa: o 61 (a ml.retomadas_a_fazer).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: não. O check-in que já venceu continua fechado: nada o reabre.
-- O que é:
--   1. O prazo do check-in do 30º dia, que era o 31º dia corrido, passa a ir até o fim do segundo dia útil a partir do dia dele.
--   2. Nem o do 3º nem o do 30º dia sai em feriado nacional; o do 3º já esperava sem se perder.
--   3. Com o WhatsApp da clínica fora do ar, o check-in espera, e o prazo conta de quando ele volta, no máximo até o 40º dia.
--   4. Chegou o 30º dia sem o do 3º ter saído: o do 3º é pulado, para não saírem os dois juntos.
-- Função recriada a partir da última versão: retomadas_a_fazer (279).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.horario_util_do_checkin(p_contato bigint, p_desde timestamptz)
RETURNS timestamptz
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_janela jsonb; v_horario jsonb; v timestamptz := p_desde; v_dia date; v_fechado date;
BEGIN
  SELECT mi.janela, k.horario_atendimento INTO v_janela, v_horario FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id WHERE k.id = p_contato;
  IF NOT FOUND OR p_desde IS NULL THEN RETURN NULL; END IF;
  -- De meia em meia hora, como o 61, até 20 dias; o dia fechado se confere uma vez só.
  WHILE v < p_desde + interval '20 days' LOOP
    v_dia := (v AT TIME ZONE 'America/Sao_Paulo')::date;
    IF v_dia IS DISTINCT FROM v_fechado THEN
      IF ml.feriado_nacional(v_dia) OR ml.dia_sem_iniciativa(v_dia) THEN v_fechado := v_dia;
      ELSIF ml.dentro_da_janela(v_janela, v) AND ml.dentro_da_janela(v_horario, v) THEN RETURN v; END IF;
    END IF;
    v := v + interval '30 minutes';
  END LOOP;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.horario_util_do_checkin(bigint, timestamptz) IS 'A primeira hora, a partir de uma data, em que o check-in pode sair: a janela da missão e a da clínica, fora do feriado nacional e dos dias sem iniciativa; vazio se não houver em 20 dias (DEC-545, trava 169).';
REVOKE ALL ON FUNCTION ml.horario_util_do_checkin(bigint, timestamptz) FROM PUBLIC;

-- ---------- A queda do WhatsApp da clínica ----------
ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS whatsapp_caiu_em timestamptz;
ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS whatsapp_voltou_em timestamptz;
COMMENT ON COLUMN ml.contatos.whatsapp_caiu_em IS 'A última queda do WhatsApp da clínica que a RXSync avisou (whatsapp.caiu); vazio: nenhuma (DEC-545).';
COMMENT ON COLUMN ml.contatos.whatsapp_voltou_em IS 'A última volta do WhatsApp da clínica que a RXSync avisou (whatsapp.voltou); vazio: nenhuma (DEC-545).';

CREATE OR REPLACE FUNCTION ml.anotar_a_queda()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_em timestamptz := OLD.recebido_em;
BEGIN
  BEGIN v_em := LEAST(COALESCE((OLD.corpo->>'ocorrido_em')::timestamptz, OLD.recebido_em), OLD.recebido_em); EXCEPTION WHEN OTHERS THEN NULL; END;
  UPDATE ml.contatos SET whatsapp_caiu_em = CASE WHEN OLD.tipo = 'whatsapp.caiu' THEN GREATEST(whatsapp_caiu_em, v_em) ELSE whatsapp_caiu_em END,
    whatsapp_voltou_em = CASE WHEN OLD.tipo = 'whatsapp.voltou' THEN GREATEST(whatsapp_voltou_em, v_em) ELSE whatsapp_voltou_em END
  WHERE marca = 'rxsync' AND (numero_hmac = OLD.telefone_hmac OR OLD.ref_externa IN (ref_clinica, ref_externa));
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN
  -- Um erro aqui nunca segura os eventos. Só o tipo do erro.
  RAISE WARNING 'ml.anotar_a_queda: %', SQLSTATE;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_a_queda() IS 'Gatilho da ml.api_eventos (DEC-545, trava 169): guarda no contato quando o WhatsApp da clínica caiu e quando voltou.';
REVOKE ALL ON FUNCTION ml.anotar_a_queda() FROM PUBLIC;
DROP TRIGGER IF EXISTS zz_anotar_a_queda ON ml.api_eventos;
CREATE TRIGGER zz_anotar_a_queda AFTER UPDATE OF estado ON ml.api_eventos FOR EACH ROW
  WHEN (OLD.estado = 'a_trabalhar' AND NEW.estado = 'trabalhado' AND OLD.marca = 'rxsync' AND OLD.tipo IN ('whatsapp.caiu', 'whatsapp.voltou'))
  EXECUTE FUNCTION ml.anotar_a_queda();

CREATE OR REPLACE FUNCTION ml.whatsapp_da_clinica_fora(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH c AS (SELECT x.* FROM ml.contatos k JOIN ml.contatos x ON x.id = k.id OR (x.marca = k.marca AND (x.numero_hmac = k.numero_hmac OR x.ref_clinica = k.ref_clinica)) WHERE k.id = p_contato)
  SELECT COALESCE(
    -- A situação de agora manda.
    (SELECT NOT s.whatsapp FROM ml.situacoes_rxsync s WHERE s.contato_id = p_contato AND s.whatsapp IS NOT NULL AND ml.situacao_vale(s.contato_id, s.consultada_em)),
    -- Sem ela, a última queda avisada que não tem a volta: o aviso dela, o caso resolvido ou a situação conectada, depois da queda.
    GREATEST((SELECT max(c.whatsapp_caiu_em) FROM c),
             (SELECT max(r.evento_em) FROM ml.retomadas r JOIN c ON c.id = r.contato_id WHERE r.gatilho = 'whatsapp.caiu' AND r.motivo IS DISTINCT FROM 'resolvido'))
    > COALESCE(GREATEST((SELECT max(c.whatsapp_voltou_em) FROM c),
             (SELECT max(r.acabou_em) FROM ml.retomadas r JOIN c ON c.id = r.contato_id WHERE r.gatilho = 'whatsapp.caiu' AND r.motivo = 'resolvido'),
             (SELECT max(s.consultada_em) FROM ml.situacoes_rxsync s JOIN c ON c.id = s.contato_id WHERE s.whatsapp)), '-infinity'), false);
$fn$;
COMMENT ON FUNCTION ml.whatsapp_da_clinica_fora(bigint) IS 'Se o WhatsApp da clínica está fora do ar: pela situação de agora ou, sem ela, pela queda avisada que ainda não tem a volta (DEC-545, trava 169).';
REVOKE ALL ON FUNCTION ml.whatsapp_da_clinica_fora(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.preparar_os_checkins()
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  -- O 30º dia já chegou e o do 3º não saiu: fica só o do 30º.
  UPDATE ml.retomadas SET passo = 1, proximo_em = evento_em + interval '30 days'
  WHERE gatilho = 'cliente.golive' AND estado IN ('esperando', 'ativa') AND passo = 0
    AND (now() AT TIME ZONE 'America/Sao_Paulo')::date >= ((evento_em + interval '30 days') AT TIME ZONE 'America/Sao_Paulo')::date;
  -- A última vez que a clínica foi vista fora do ar com o check-in do 30º dia na vez: o prazo conta dali.
  UPDATE ml.retomadas SET detalhe = detalhe || jsonb_build_object('fora_do_ar_ate', now())
  WHERE gatilho = 'cliente.golive' AND estado IN ('esperando', 'ativa') AND passo = 1 AND evento_em + interval '30 days' <= now() AND ml.whatsapp_da_clinica_fora(contato_id);
END
$fn$;
COMMENT ON FUNCTION ml.preparar_os_checkins() IS 'O começo da rodada do 61 (DEC-545, trava 169): pula o check-in do 3º dia que o 30º alcançou e anota até quando a clínica ficou fora do ar.';
REVOKE ALL ON FUNCTION ml.preparar_os_checkins() FROM PUBLIC;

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
  v_fora := (r.detalhe->>'fora_do_ar_ate')::timestamptz;
  -- Com a clínica fora do ar, conta de quando ela voltou.
  v := ml.horario_util_do_checkin(r.contato_id, GREATEST(v_dia, v_fora));
  -- E mais um dia útil inteiro, para o que o 61 não conseguiu no primeiro (a fila, a pergunta à RXSync, o texto que caiu).
  v := ml.horario_util_do_checkin(r.contato_id, ((v AT TIME ZONE 'America/Sao_Paulo')::date + 1)::timestamp AT TIME ZONE 'America/Sao_Paulo');
  v := ((v AT TIME ZONE 'America/Sao_Paulo')::date + 1)::timestamp AT TIME ZONE 'America/Sao_Paulo';
  -- O teto da espera pela volta: o 40º dia. Quem já passou dele não recebe mais a pergunta do primeiro mês.
  RETURN CASE WHEN v_fora > v_dia THEN LEAST(v, r.evento_em + interval '40 days') ELSE v END;
END
$fn$;
COMMENT ON FUNCTION ml.prazo_do_checkin(bigint) IS 'Até quando o check-in do 30º dia pode sair: o fim do segundo dia útil a partir do dia dele ou da volta do WhatsApp da clínica, no máximo até o 40º dia na espera pela volta (DEC-545, trava 169).';
REVOKE ALL ON FUNCTION ml.prazo_do_checkin(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.retomadas_a_fazer(p_limite integer)
RETURNS TABLE(retomada_id bigint, acao text, contato_id bigint, missao_id bigint, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; x record; v_txt text; v_fila bigint;
BEGIN
  -- A situação da clínica antes de cada vez (DEC-530, trava 162): pergunta, e para o caso que ela desmente.
  PERFORM ml.pedir_situacoes();
  PERFORM ml.parar_pela_situacao();
  PERFORM ml.preparar_os_checkins();
  -- O que para: quem saiu (o "pare" vale para todas as marcas, trava 1), foi esquecido, respondeu depois do evento (menos
  -- o check-in, que continua até o 30º dia), tem reunião (a retomada), passou do prazo, ou o touch point desligou.
  -- A clínica que quer cancelar ou parou de usar e respondeu: o Jean é avisado (a conversa fica na "Ler conversa").
  FOR x IN
    WITH u AS (
  UPDATE ml.retomadas r SET estado = CASE WHEN s.motivo IN ('prazo', 'tres_contatos') THEN 'fim' ELSE 'parada' END, motivo = s.motivo, acabou_em = now()
  FROM (SELECT r2.id, CASE
          WHEN k.id IS NULL OR k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
            OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
            OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN 'saiu'
          WHEN r2.gatilho <> 'cliente.golive'
            AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= r2.evento_em) THEN 'respondeu'
          WHEN NOT ml.caso_de_cliente(r2.gatilho)
            AND EXISTS (SELECT 1 FROM ml.reservas v WHERE v.contato_id = k.id AND (v.estado = 'confirmada' OR (v.estado = 'esperando' AND v.vence_em > now()))) THEN 'reuniao'
          -- O check-in do 30º dia espera o primeiro horário útil (DEC-545); os outros, o prazo de sempre.
          WHEN now() > ml.prazo_sem_os_dias_parados(r2.evento_em, ml.prazo_do_caso(r2.gatilho))
            AND NOT (r2.gatilho = 'cliente.golive' AND r2.passo = 1 AND now() <= COALESCE(ml.prazo_do_checkin(r2.id), '-infinity')) THEN 'prazo'
          -- A vez que já escreveu o que pode (o <marca>.retomada desligado depois da 1ª) acaba aqui (DEC-276).
          WHEN r2.passo >= ml.vezes_do_caso(r2.marca, r2.gatilho) THEN 'tres_contatos'
          WHEN NOT ml.retomada_ligada(r2.marca, r2.gatilho) THEN 'desligada'
        END AS motivo
        FROM ml.retomadas r2 LEFT JOIN ml.contatos k ON k.id = r2.contato_id
        WHERE r2.estado IN ('esperando', 'ativa')) s
  WHERE r.id = s.id AND s.motivo IS NOT NULL
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.motivo
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id
    WHERE u.motivo = 'respondeu' AND u.gatilho IN ('cliente.cancelamento', 'cliente.parou') ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, NULL, NULL) || '{"respondeu": true}')::text;
    RETURN NEXT;
  END LOOP;
  DELETE FROM ml.retomadas WHERE acabou_em < now() - interval '6 months';
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- O contato da missão permanente que esperava a outra conversa do número acabar volta a ficar ativo quando o número
  -- fica livre (DEC-031): a outra conversa da permanente fica inativa depois de 7 dias sem mensagem (ml.limpar_permanente).
  UPDATE ml.contatos k SET ativo = true
  FROM ml.retomadas r, ml.missoes mi
  WHERE r.contato_id = k.id AND r.estado IN ('esperando', 'ativa') AND mi.id = k.missao_id AND mi.permanente AND NOT k.ativo
    AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id);
  -- O começo: o aviso ao Jean, na hora (fora da janela também; o contato espera a janela), nos casos que avisam. A vez
  -- que já foi no aviso do lead novo da mesma pessoa e marca (ou vai, com o lead ainda na fila) não avisa de novo: o
  -- Jean recebe um aviso por pessoa (DEC-285). A avisada_em fica marcada nos dois casos.
  FOR x IN
    WITH c AS (
      SELECT r.id FROM ml.retomadas r
      WHERE r.estado = 'esperando' AND r.comeca_em <= now() AND ml.retomada_ligada(r.marca, r.gatilho)
      ORDER BY r.id FOR UPDATE SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET estado = 'ativa',
        avisada_em = CASE WHEN r.gatilho IN ('onboarding.parado', 'teste.acabando', 'whatsapp.caiu', 'cliente.golive', 'cobranca.atrasada',
                                             'ficha.concluida', 'chat.iniciado')
                          THEN NULL ELSE now() END
      FROM c WHERE r.id = c.id
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.avisada_em
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero, k.ativo AS k_ativo
    FROM u JOIN ml.contatos k ON k.id = u.contato_id WHERE u.avisada_em IS NOT NULL AND NOT ml.vez_no_aviso_do_lead(u.id) ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    -- Quantas vezes ela vai escrever (1 só com a entrada; 3 com a retomada), para o aviso dizer o certo (DEC-276).
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, NOT x.k_ativo, NULL)
                || jsonb_build_object('vezes', ml.vezes_do_caso(x.marca, x.gatilho)))::text;
    RETURN NEXT;
  END LOOP;
  -- Nos dias sem iniciativa (DEC-521), só a mensagem à clínica espera: o Jean sabe no dia, uma vez por caso, do WhatsApp
  -- que caiu e não voltou em 1 hora e da mensalidade em aberto. O 97 já tem de ter dito que o caso continua (DEC-439).
  IF ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
    FOR x IN
      WITH u AS (
        UPDATE ml.retomadas r SET detalhe = r.detalhe || '{"avisado_no_dia_parado": true}'
        FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
        WHERE k.id = r.contato_id AND r.estado = 'ativa' AND r.passo < ml.vezes_do_caso(r.marca, r.gatilho)
          AND (r.gatilho = 'cobranca.atrasada' OR (r.gatilho = 'whatsapp.caiu' AND r.evento_em <= now() - interval '1 hour'))
          AND NOT r.detalhe ? 'avisado_no_dia_parado' AND r.estado_rxsync IS DISTINCT FROM 'esperando'
          AND ml.retomada_ligada(r.marca, r.gatilho) AND mi.estado = 'em_andamento'
          AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
        RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe
      )
      SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id ORDER BY u.id
    LOOP
      retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
      detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, NULL) || '{"dia_parado": true}')::text;
      RETURN NEXT;
    END LOOP;
  END IF;
  -- As vezes: na janela da missão e do contato, com o contato ativo (o número que conversa noutra marca espera), sem nada
  -- da pessoa na fila nem pausa; a vez conta no momento em que sai daqui. A cobrança vai à fila aqui, sem a IA.
  FOR x IN
    WITH c AS (
      SELECT r.id FROM ml.retomadas r
        JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
      WHERE r.estado = 'ativa' AND r.passo < ml.vezes_do_caso(r.marca, r.gatilho) AND r.proximo_em <= now()
        AND ml.retomada_ligada(r.marca, r.gatilho)
        -- O chat do site tem a vez dele, de minuto em minuto e fora da janela (ml.chats_a_fazer, o 93, DEC-284).
        AND r.gatilho <> 'chat.iniciado'
        -- Os dias sem iniciativa (DEC-521, trava 154): só a primeira vez de quem pediu o contato pelo formulário.
        AND (NOT ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date) OR (r.gatilho = 'formulario.enviado' AND r.passo = 0))
        -- O check-in não sai em feriado nacional nem com o WhatsApp da clínica fora do ar (DEC-545); os outros casos, como antes.
        AND NOT (r.gatilho = 'cliente.golive' AND (ml.feriado_nacional((now() AT TIME ZONE 'America/Sao_Paulo')::date) OR ml.whatsapp_da_clinica_fora(k.id)))
        AND k.ativo AND k.pausado_em IS NULL AND mi.estado = 'em_andamento' AND mi.pausada_pela IS NULL
        AND (r.marca <> 'rxsync' OR ml.situacao_pronta(k.id))
        AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
        -- Nada da pessoa na fila, em qualquer contato dela na marca (DEC-285).
        AND NOT ml.numero_tem_fila(k.id)
        -- Uma vez por pessoa na rodada (o número dentro da marca, DEC-285): a outra fica para a próxima (a primeira põe
        -- algo na fila). A vez do chat não conta aqui (DEC-285, correção): ela não sai por esta lista, e antes podia
        -- segurar a vez de outra entrada da pessoa até acabar.
        AND NOT EXISTS (SELECT 1 FROM ml.retomadas r3 JOIN ml.contatos k3 ON k3.id = r3.contato_id
                        WHERE k3.numero_hmac = k.numero_hmac AND k3.marca IS NOT DISTINCT FROM k.marca
                          AND r3.id <> r.id AND r3.estado = 'ativa'
                          AND r3.proximo_em <= now() AND (r3.proximo_em, r3.id) < (r.proximo_em, r.id)
                          AND r3.passo < ml.vezes_do_caso(r3.marca, r3.gatilho) AND ml.retomada_ligada(r3.marca, r3.gatilho)
                          AND r3.gatilho <> 'chat.iniciado'
                          -- O check-in que espera o feriado passar ou o WhatsApp voltar não segura a vez de outro caso (DEC-545).
                          AND NOT (r3.gatilho = 'cliente.golive' AND (ml.feriado_nacional((now() AT TIME ZONE 'America/Sao_Paulo')::date) OR ml.whatsapp_da_clinica_fora(k3.id))))
      ORDER BY r.proximo_em, r.id LIMIT GREATEST(COALESCE(p_limite, 5), 0) FOR UPDATE OF r SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET passo = r.passo + 1, ultima_vez_em = now(),
        estado = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN 'fim' ELSE r.estado END,
        motivo = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN 'tres_contatos' END,
        acabou_em = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN now() END,
        -- A retomada e o onboarding: o 2º no dia útil seguinte; o 3º, o último, no 4º dia depois do evento. O WhatsApp:
        -- o 2º 1 hora depois. O check-in: o 2º no 30º dia do go-live.
        proximo_em = CASE WHEN r.gatilho = 'whatsapp.caiu' THEN now() + interval '1 hour'
                          WHEN r.gatilho = 'cliente.golive' THEN r.evento_em + interval '30 days'
                          ELSE CASE r.passo + 1 WHEN 1 THEN ml.somar_dias_uteis(now(), 1)
                                                WHEN 2 THEN GREATEST(ml.somar_dias_uteis(now(), 1), r.evento_em + interval '3 days') END END
      FROM c WHERE r.id = c.id
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.passo
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id ORDER BY u.id
  LOOP
    retomada_id := x.id; contato_id := x.contato_id; missao_id := x.k_missao;
    IF x.gatilho = 'cobranca.atrasada' THEN
      -- A cobrança: só o texto aprovado, sem a IA (trava 85); sem ele, nada sai e o Jean é avisado.
      v_txt := ml.texto_da_cobranca(x.marca, x.detalhe);
      IF v_txt IS NULL THEN
        UPDATE ml.retomadas SET estado = 'parada', motivo = 'sem_texto', acabou_em = now() WHERE id = x.id;
      ELSE
        v_fila := ml.enfileirar_resposta(x.contato_id, v_txt, 'texto');
        PERFORM ml.marcar_iniciativa(v_fila, 'cobranca');
      END IF;
      -- O Jean já soube no dia parado: de novo, só se a cobrança não saiu (DEC-521).
      CONTINUE WHEN v_txt IS NOT NULL AND x.detalhe ? 'avisado_no_dia_parado';
      acao := 'aviso';
      detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, v_txt IS NOT NULL)::text;
      RETURN NEXT;
      CONTINUE;
    END IF;
    acao := 'contato'; detalhe := NULL;
    RETURN NEXT;
    -- O WhatsApp que não voltou depois da 2ª vez: o aviso ao Jean, junto.
    IF x.gatilho = 'whatsapp.caiu' AND x.passo >= 2 AND NOT x.detalhe ? 'avisado_no_dia_parado' THEN
      acao := 'aviso';
      detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, NULL)::text;
      RETURN NEXT;
    END IF;
  END LOOP;
END
$fn$;
