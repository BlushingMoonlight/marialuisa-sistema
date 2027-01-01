-- 393_vez_que_a_ia_nao_escreveu.sql — A vez de quem chegou pelo site (e as outras retomadas) não se perde com a IA fora do ar nem com a conversa segurada (DEC-654).
-- Quem usa: o 61 (de meia em meia hora), pela ml.retomadas_a_fazer, e o 21, pela ml.gravar_retomada.
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: não. Nada sai a contato ao rodar e nada liga.
-- O que é: a vez conta quando o 61 a escolhe. Se a IA falhasse, ou a execução caísse, a vez ficava gasta sem nada escrito. Na ficha do site da AVX, que tem uma
-- vez só, quem pediu o contato não recebia nada, e o aviso de "o lead venceu" também não saía. Agora a vez fica "escrevendo" até a ml.gravar_retomada; a que
-- passar de 1 hora assim volta: na hora na 1ª, e depois com 1, 2, 3 horas e assim por diante, até 6, sempre dentro do prazo do caso. No fim do prazo, vale o
-- caminho que já existia (o aviso do lead que venceu).
-- A pessoa nunca recebe duas por causa disso: a vez não volta se a pessoa já tem outra mais nova ou se uma mensagem já saiu depois, e cada escolha grava uma vez só.
-- Funções recriadas a partir da última versão: retomadas_a_fazer (354), gravar_retomada (354). Nova: devolver_vezes_sem_texto.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.devolver_vezes_sem_texto()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v record; n integer := 0;
BEGIN
  FOR v IN
    SELECT r.id, r.marca, k.id AS contato, k.numero_hmac, COALESCE((r.detalhe->>'voltas')::integer, 0) AS voltas
    FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id
    WHERE r.detalhe ? 'escrevendo' AND r.passo > 0 AND (r.estado = 'ativa' OR (r.estado = 'fim' AND r.motivo = 'tres_contatos'))
      -- 1 hora: o 61 escreve até 5 seguidas, e a última da rodada espera as outras.
      AND r.ultima_vez_em < now() - interval '1 hour'
    ORDER BY r.id
  LOOP
    -- A mesma trava da ml.abrir_retomada; ocupada, fica para a próxima rodada.
    CONTINUE WHEN NOT pg_try_advisory_xact_lock(hashtext('retomada:' || v.marca || ':' || COALESCE(v.numero_hmac, v.contato::text)));
    BEGIN
      UPDATE ml.retomadas r SET passo = r.passo - 1, estado = 'ativa', motivo = NULL, acabou_em = NULL,
        proximo_em = now() + make_interval(hours => LEAST(v.voltas, 6)),
        detalhe = (r.detalhe - 'escrevendo') || jsonb_build_object('voltas', v.voltas + 1)
      WHERE r.id = v.id AND r.detalhe ? 'escrevendo'
        -- A pessoa não recebe duas: a vez não volta com outra mais nova do mesmo número na marca (a ficha mandada de novo) nem, na do site, com uma
        -- mensagem que já saiu (ou vai sair) depois dela. Nos casos de cliente, só a outra do mesmo caso.
        AND NOT EXISTS (SELECT 1 FROM ml.retomadas o JOIN ml.contatos ko ON ko.id = o.contato_id
                        WHERE o.id > r.id AND o.marca = v.marca AND (ko.id = v.contato OR ko.numero_hmac = v.numero_hmac)
                          AND (o.gatilho = r.gatilho OR NOT ml.caso_de_cliente(o.gatilho) AND NOT ml.caso_de_cliente(r.gatilho)))
        AND (ml.caso_de_cliente(r.gatilho)
             OR NOT EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos km ON km.id = m.contato_id
                            WHERE km.marca = v.marca AND (km.id = v.contato OR km.numero_hmac = v.numero_hmac)
                              AND m.direcao = 'saida' AND m.estado IN ('na_fila', 'enviada', 'retida') AND m.criada_em > r.ultima_vez_em));
      IF FOUND THEN n := n + 1; CONTINUE; END IF;
    -- Outra vez do contato já abriu: fica com ela.
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    UPDATE ml.retomadas SET detalhe = detalhe - 'escrevendo' WHERE id = v.id AND detalhe ? 'escrevendo';
  END LOOP;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.devolver_vezes_sem_texto() IS 'A vez da retomada que o 21 não terminou (a IA fora do ar, a execução caiu) volta, dentro do prazo do caso (DEC-654).';
REVOKE ALL ON FUNCTION ml.devolver_vezes_sem_texto() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.retomadas_a_fazer(p_limite integer)
RETURNS TABLE(retomada_id bigint, acao text, contato_id bigint, missao_id bigint, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; x record; v_txt text; v_fila bigint; v_porque text;
BEGIN
  -- A vez que o 21 não terminou (a IA fora, a execução caiu) volta, antes de tudo (DEC-654).
  PERFORM ml.devolver_vezes_sem_texto();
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
            OR ml.pediu_silencio(k.numero_hmac) THEN 'saiu'
          WHEN r2.gatilho <> 'cliente.golive'
            AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= r2.evento_em) THEN 'respondeu'
          WHEN NOT ml.caso_de_cliente(r2.gatilho)
            AND EXISTS (SELECT 1 FROM ml.reservas v WHERE v.contato_id = k.id AND (v.estado = 'confirmada' OR (v.estado = 'esperando' AND v.vence_em > now()))) THEN 'reuniao'
          -- O check-in do 30º dia espera o primeiro horário útil (DEC-545); os outros, o prazo de sempre.
          WHEN now() > ml.fim_do_prazo(r2.gatilho, r2.evento_em)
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
    WHERE (u.motivo = 'respondeu' AND u.gatilho IN ('cliente.cancelamento', 'cliente.parou') AND NOT u.detalhe ? 'em_teste')
       -- A cobrança que não saiu, porque a clínica escreveu antes ou a RXSync não confirmou o atraso (DEC-555).
       OR (u.motivo IN ('respondeu', 'prazo') AND u.gatilho = 'cobranca.atrasada') ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, NULL, CASE WHEN x.gatilho = 'cobranca.atrasada' THEN false END)
                || CASE WHEN x.motivo = 'respondeu' THEN '{"respondeu": true, "porque": "respondeu"}' ELSE '{"porque": "sem_confirmar"}' END::jsonb)::text;
    RETURN NEXT;
  END LOOP;
  -- O lead do site que venceu agora, sem nada dela ter chegado à pessoa: o Jean sabe (DEC-606).
  PERFORM ml.avisar_leads_vencidos(ARRAY(SELECT r.id FROM ml.retomadas r WHERE r.estado = 'fim' AND r.motivo = 'prazo' AND r.acabou_em = now()));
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
    -- O cancelamento e a parada a quem ela não vai escrever (DEC-555): o aviso diz por quê, e o caso acaba logo abaixo.
    v_porque := ml.pos_venda_decide(x.id);
    IF v_porque IN ('com_o_jean', 'ja_perguntou') THEN detalhe := (detalhe::jsonb || jsonb_build_object('porque', v_porque))::text; END IF;
    RETURN NEXT;
  END LOOP;
  -- O pós-venda que não deve sair (DEC-555, trava 85): a conversa está com o Jean, já houve a pergunta, a clínica pagou ou a
  -- situação mudou. O caso acaba; na cobrança, o Jean sabe que ela não saiu.
  FOR x IN
    WITH d AS MATERIALIZED (
      SELECT r.id, ml.pos_venda_decide(r.id) AS v FROM ml.retomadas r
      WHERE r.estado = 'ativa' AND r.passo = 0 AND r.proximo_em <= now() AND r.gatilho IN ('cliente.cancelamento', 'cliente.parou', 'cobranca.atrasada')
      ORDER BY r.id FOR UPDATE OF r SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET estado = 'parada', acabou_em = now(),
        motivo = CASE WHEN d.v IN ('respondeu', 'saiu', 'com_o_jean') THEN d.v ELSE 'resolvido' END
      FROM d WHERE r.id = d.id AND d.v NOT IN ('vai', 'espera')
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, d.v
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id
    WHERE u.gatilho = 'cobranca.atrasada' AND u.v IN ('com_o_jean', 'respondeu', 'nao_cabe') ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, false) || jsonb_build_object('porque', x.v))::text;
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
        -- A conversa segurada espera: o 21 pararia antes da IA, e a vez se perderia (DEC-654).
        AND k.ativo AND k.pausado_em IS NULL AND k.segurada_em IS NULL AND mi.estado = 'em_andamento'
        AND (r.marca <> 'rxsync' OR ml.situacao_pronta(k.id))
        -- O pós-venda (DEC-555): só com tudo conferido; a cobrança espera o dia útil e a RXSync confirmar o atraso.
        AND ml.pos_venda_decide(r.id) = 'vai'
        -- A que supõe que falta algo não escreve outra vez enquanto a anterior está retida na dúvida da clínica (DEC-574).
        AND NOT (r.gatilho IN ('ficha.iniciada', 'onboarding.parado', 'mini_teste.concluido', 'formulario.enviado') AND ml.espera_a_duvida(k.id))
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
                          AND NOT (r3.gatilho = 'cliente.golive' AND (ml.feriado_nacional((now() AT TIME ZONE 'America/Sao_Paulo')::date) OR ml.whatsapp_da_clinica_fora(k3.id)))
                          -- Nem a cobrança que espera a confirmação (DEC-555).
                          AND ml.pos_venda_decide(r3.id) = 'vai'
                          -- Nem a que espera a dúvida da clínica (DEC-574).
                          AND NOT (r3.gatilho IN ('ficha.iniciada', 'onboarding.parado', 'mini_teste.concluido', 'formulario.enviado') AND ml.espera_a_duvida(k3.id)))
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
      v_txt := ml.texto_da_cobranca(x.marca, x.detalhe, x.k_nome);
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
    IF x.gatilho = 'cliente.cancelamento' AND x.detalhe ? 'em_teste' THEN
      -- A pergunta a quem apagou a conta no teste (DEC-610): o texto publicado, sem a IA; o Jean já foi avisado quando a conta saiu.
      v_fila := ml.enfileirar_resposta(x.contato_id, ml.texto_da_conta_apagada(x.k_nome, NULL, now()), 'texto');
      PERFORM ml.marcar_iniciativa(v_fila, 'retomada');
      CONTINUE;
    END IF;
    -- O texto fica devendo até a ml.gravar_retomada (DEC-654).
    UPDATE ml.retomadas SET detalhe = COALESCE(ml.retomadas.detalhe, '{}') || '{"escrevendo": true}' WHERE id = x.id;
    acao := 'contato'; detalhe := NULL;
    RETURN NEXT;
    -- O WhatsApp que não voltou depois da 2ª vez: o aviso ao Jean, junto.
    IF x.gatilho = 'whatsapp.caiu' AND x.passo >= 2 AND NOT x.detalhe ? 'avisado_no_dia_parado'
       -- A vez que voltou já avisou (DEC-654).
       AND NOT x.detalhe ? 'avisou_na_2a' THEN
      UPDATE ml.retomadas SET detalhe = ml.retomadas.detalhe || '{"avisou_na_2a": true}' WHERE id = x.id;
      acao := 'aviso';
      detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, NULL)::text;
      RETURN NEXT;
    END IF;
  END LOOP;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.gravar_retomada(p_retomada bigint, p_texto text, p_estado text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; v_texto text := NULLIF(btrim(COALESCE(p_texto, '')), ''); v_fila bigint; v_chat boolean; v_jean boolean;
        v_pedido boolean; v_suporte boolean; v_p jsonb; v_contato bigint;
BEGIN
  -- Uma coisa por vez com o que a pessoa diz no chat do site da AVX (a ml.chat_site_aplicar_pedido), por contato: o contato
  -- primeiro, na mesma ordem do motor, e depois a trava do chat.
  SELECT k.id INTO v_contato FROM ml.contatos k WHERE k.marca = 'avx'
    AND k.id = (SELECT r2.contato_id FROM ml.retomadas r2 WHERE r2.id = p_retomada AND r2.gatilho = 'formulario.enviado') FOR NO KEY UPDATE;
  IF FOUND THEN PERFORM pg_advisory_xact_lock(hashtextextended('chat_site_ficha:' || v_contato, 0)); END IF;
  SELECT * INTO r FROM ml.retomadas WHERE id = p_retomada FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale'); END IF;
  -- A vez que já voltou alguma vez grava uma só por escolha: sem a marca, o outro 21 (o atrasado ou o novo) já gravou, ou a vez espera a próxima (DEC-654).
  IF r.detalhe ? 'voltas' AND NOT r.detalhe ? 'escrevendo' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_saiu'); END IF;
  -- O 21 chegou ao fim: a vez não volta (DEC-654). Vale também quando a IA achou melhor não escrever. A longa demais, abaixo, continua devendo.
  IF r.detalhe ? 'escrevendo' AND length(COALESCE(v_texto, '')) <= 1500 THEN
    UPDATE ml.retomadas SET detalhe = detalhe - 'escrevendo' WHERE id = r.id RETURNING * INTO r;
  END IF;
  v_chat := r.gatilho = 'chat.iniciado';
  v_suporte := v_chat AND ml.chat_de_suporte(r.contato_id);
  -- A resposta à ficha do site da AVX (DEC-331, trava 108): a pessoa pediu; sai uma vez, como a resposta do chat.
  v_pedido := v_chat OR (r.marca = 'avx' AND r.gatilho = 'formulario.enviado' AND COALESCE(r.detalhe->>'pedido', '') = 'true');
  -- A resposta deste chat já entrou (um 21 atrasado e a volta, ao mesmo tempo): nada entra de novo (DEC-287).
  IF v_pedido AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = r.contato_id AND m.direcao = 'saida' AND m.chamada_em = r.evento_em) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'ja_saiu');
  END IF;
  -- A resposta da ficha contra o que a pessoa disse no chat do site enquanto ela era escrita (DEC-506, trava 147): a vez já
  -- tinha saído da lista, e só aqui dá para parar. O pedido segura sempre; a preferência, na ficha que veio antes dela.
  IF v_contato IS NOT NULL AND EXISTS (SELECT 1 FROM ml.chat_site_conversas c WHERE c.contato_id = v_contato
       AND (c.parar_em IS NOT NULL AND (SELECT k.segurada_em IS NOT NULL FROM ml.contatos k WHERE k.id = v_contato)
            OR c.pedido = 'preferencia' AND c.pedido_em >= r.evento_em)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'preferencia_do_site');
  END IF;
  -- A vez do chat do suporte que o Jean respondeu vale de novo, uma vez (DEC-400).
  IF NOT ml.retomada_vale(p_retomada) AND NOT (v_suporte AND ml.vez_do_suporte_respondida(p_retomada)) THEN
    -- A vez já não vale: a dúvida sai.
    IF v_chat AND r.detalhe ? 'duvida' THEN UPDATE ml.retomadas SET detalhe = detalhe - 'duvida' WHERE id = r.id; END IF;
    RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale');
  END IF;
  -- Ela responde sozinha, pelo conhecimento (DEC-346). Quando ela marca que depende da equipe, a dúvida fica até 7 dias,
  -- para a conversa seguir (DEC-287).
  v_jean := v_chat AND lower(btrim(COALESCE(p_estado, ''))) = 'precisa_do_jean';
  -- O chat do suporte (DEC-400): o que ela não sabe vai ao Jean na hora, e nada sai à clínica (nem o texto que a IA
  -- tenha escrito). A resposta do Jean que não bastou sai (usada), e a pergunta nova vale. A vez não volta sozinha
  -- (a chat_tentativas no máximo): quem a chama de novo é o "liberar contato", com a resposta do Jean. A dúvida fica, para essa vez.
  IF v_suporte AND v_jean THEN
    UPDATE ml.escaladas SET estado = 'usada', usada_em = now()
    WHERE contato_id = r.contato_id AND estado = 'liberada' AND tipo IN ('pergunta', 'retida');
    UPDATE ml.retomadas SET chat_tentativas = 2 WHERE id = r.id;
    v_p := ml.perguntar_do_suporte(r.id);
    RETURN jsonb_build_object('ok', true, 'na_fila', NULL, 'pergunta', v_p IS NOT NULL, 'aviso', v_p->>'evento',
                              'missao_id', v_p->'missao_id', 'detalhe', v_p->>'detalhe');
  END IF;
  -- Longa demais: nada entra e a dúvida fica, para a vez voltar (DEC-287).
  IF length(v_texto) > 1500 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_longa'); END IF;
  -- Ela respondeu (ou não valia escrever): a dúvida sai, e fica só o que ela respondeu na conversa. Quando ela não
  -- sabe, a dúvida fica até 7 dias (DEC-287).
  IF v_chat AND NOT v_jean AND r.detalhe ? 'duvida' THEN UPDATE ml.retomadas SET detalhe = detalhe - 'duvida' WHERE id = r.id; END IF;
  IF v_texto IS NULL THEN RETURN jsonb_build_object('ok', true, 'na_fila', NULL); END IF;
  v_fila := ml.enfileirar_resposta(r.contato_id, v_texto, 'texto');
  IF v_pedido THEN
    PERFORM ml.marcar_chamada(v_fila, r.evento_em);
  ELSE
    PERFORM ml.marcar_iniciativa(v_fila, 'retomada');
  END IF;
  RETURN jsonb_build_object('ok', true, 'na_fila', v_fila, 'missao_id', (SELECT k.missao_id FROM ml.contatos k WHERE k.id = r.contato_id));
END
$fn$;
