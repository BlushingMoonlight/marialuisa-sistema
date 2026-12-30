-- 114: o evento atrasado e o de quem já conversa com ela não abrem conversa (DEC-315, trava 97).
-- O que é: o evento do site da marca (ficha.iniciada, formulario.enviado, mini_teste.concluido, ficha.concluida) de
-- quem já conversa com ela na marca (um contato numa missão do Jean aberta, com a marca do contato ou o negócio da
-- missão, ou uma mensagem nos últimos 7 dias) só junta a origem ao contato: nem contato novo, nem retomada, nem boas-
-- vindas (ml.em_conversa_na_marca). O evento com mais de 72 horas (o mais antigo entre o ocorrido_em e o recebimento)
-- só entra no contato e na origem: nenhuma vez abre, nem o chat, e o aviso do lead não sai. Uma vez: a vez aberta de
-- quem está numa missão do Jean e a que ainda espera por um evento com mais de 72 horas param.
-- Quem usa: o 93 (ml.api_evento_da_pessoa, ml.abrir_retomada) e o 90 (ml.anotar_lead_do_evento).
-- Pode rodar de novo: sim (CREATE OR REPLACE; o acerto só pega a vez que ainda está aberta).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- Quem já conversa com ela na marca (DEC-315): um contato numa missão do Jean que não acabou, com a marca do contato, o
-- negócio da missão ou o negócio da indicação; ou uma mensagem dela ou da pessoa nos últimos 7 dias, em qualquer contato do número na marca.
-- A missão permanente não conta por si: lá, só a mensagem.
CREATE OR REPLACE FUNCTION ml.em_conversa_na_marca(p_marca text, p_numero_hmac text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p_numero_hmac IS NOT NULL AND (
    EXISTS (SELECT 1 FROM ml.contatos x JOIN ml.missoes mi ON mi.id = x.missao_id
            WHERE x.numero_hmac = p_numero_hmac AND (x.marca = p_marca OR mi.negocio = p_marca OR x.negocio_interesse = p_marca)
              AND NOT mi.permanente AND mi.estado IN ('aguardando', 'em_andamento', 'pausada', 'parecer_pronto')
              AND x.esquecido_em IS NULL AND x.apagado_em IS NULL)
    OR EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos x ON x.id = m.contato_id JOIN ml.missoes mi ON mi.id = x.missao_id
               WHERE x.numero_hmac = p_numero_hmac AND (x.marca = p_marca OR mi.negocio = p_marca OR x.negocio_interesse = p_marca)
                 AND m.criada_em > now() - interval '7 days'
                 AND (m.direcao = 'entrada' OR m.estado IN ('na_fila', 'enviada'))
                 AND x.esquecido_em IS NULL AND x.apagado_em IS NULL));
$fn$;
COMMENT ON FUNCTION ml.em_conversa_na_marca(text, text) IS 'O 93: a pessoa já conversa com ela na marca (a missão do Jean aberta, pela marca do contato ou pelo negócio da missão, ou uma mensagem nos últimos 7 dias): o evento do site não abre vez nova (DEC-315, trava 97).';
REVOKE ALL ON FUNCTION ml.em_conversa_na_marca(text, text) FROM PUBLIC;

-- O 93: o evento da pessoa (sobre a do sql/111).
CREATE OR REPLACE FUNCTION ml.api_evento_da_pessoa(e ml.api_eventos)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; v_missao bigint; v_papel smallint; v_tel text; v_num text; v_nome text; v_cons boolean; v_versao text;
  v_base text; v_marca_nome text; v_pedido boolean; n integer; v_utm text; v_quando timestamptz; v_retomada bigint;
  v_ja boolean := false; v_achou boolean;
BEGIN
  IF e.marca NOT IN ('rxsync', 'avx') THEN RETURN 'sem_trabalho_construido'; END IF;
  v_marca_nome := (SELECT m.nome FROM ml.marcas m WHERE m.marca = e.marca);
  IF e.tipo = 'ficha.concluida' THEN
    SELECT COALESCE(sum(ml.parar_retomada(x.id, 'concluiu')), 0) INTO n FROM ml.contatos x
    WHERE x.marca = e.marca AND ((e.ref_externa IS NOT NULL AND x.ref_externa = e.ref_externa) OR (e.telefone_hmac IS NOT NULL AND x.numero_hmac = e.telefone_hmac));
    -- Sem o rxsync.ficha ligado (e sempre na AVX), a ficha concluída só para a retomada; com ele, segue para as boas-vindas (DEC-276).
    IF e.marca <> 'rxsync' OR NOT ml.touch_point_ligado(ml.touch_point_da_retomada(e.marca, e.tipo)) THEN
      RETURN CASE WHEN n > 0 THEN 'retomada_parada' ELSE 'sem_retomada' END;
    END IF;
  END IF;
  -- Com o <marca>.retomada desligado, nada muda: nem a passagem de papel, nem a origem, nem o contato novo.
  IF NOT ml.touch_point_ligado(ml.touch_point_da_retomada(e.marca, e.tipo)) THEN RETURN 'retomada_desligada'; END IF;
  v_tel := e.corpo->'pessoa'->>'telefone';
  IF e.telefone_hmac IS NULL OR COALESCE(v_tel, '') = '' THEN RETURN 'sem_telefone'; END IF;
  -- O "pare" vale para todas as marcas, para sempre (trava 1), e a lista do Jean também.
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = e.telefone_hmac)
     OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = e.telefone_hmac AND x.estado = 'saiu') THEN RETURN 'saiu'; END IF;
  IF EXISTS (SELECT 1 FROM ml.nao_responder n2 WHERE n2.numero_hmac = e.telefone_hmac) THEN RETURN 'nao_responder'; END IF;
  v_num := ml.normalizar_numero(v_tel);
  IF v_num IS NULL THEN RETURN 'sem_telefone'; END IF;
  v_papel := CASE e.marca WHEN 'rxsync' THEN 2 ELSE 3 END;
  -- Quando o evento aconteceu (DEC-315): o mais antigo entre o ocorrido_em e o recebimento; a data que não existe (um
  -- evento guardado antes da conferência da data) vira a hora do recebimento e nunca trava a fila.
  BEGIN
    v_quando := LEAST((e.corpo->>'ocorrido_em')::timestamptz, e.recebido_em);
  EXCEPTION WHEN others THEN
    v_quando := NULL;
  END;
  v_quando := COALESCE(v_quando, e.recebido_em, now());
  -- O pedido do titular (LGPD, art. 7º, V; DEC-312): o chat do site sem a caixa manda a base legal. Não é
  -- consentimento: a caixa fica falsa, e o contato novo só recebe a resposta ao pedido (trava 95). Sem o campo (os
  -- eventos de antes), tudo segue como era.
  v_pedido := COALESCE(jsonb_typeof(e.corpo->'consentimento') = 'object' AND e.corpo->'consentimento'->>'base_legal' = 'pedido_do_titular', false);
  v_cons := NOT v_pedido AND COALESCE((e.corpo->'consentimento'->>'whatsapp')::boolean, false);
  v_versao := substring(e.corpo->'consentimento'->>'texto_versao' from '^[A-Za-z0-9_.-]{1,30}$');
  v_base := CASE WHEN v_pedido THEN 'pedido do titular (art. 7º, V): procedimentos preliminares a contrato; pediu a resposta pelo '
                                    || CASE WHEN e.tipo = 'chat.iniciado' THEN 'chat' ELSE 'site' END
                                    || ' da ' || v_marca_nome || COALESCE(' (texto ' || v_versao || ')', '')
                 WHEN v_cons THEN 'consentimento: a caixa do WhatsApp no site da ' || v_marca_nome || COALESCE(' (texto ' || v_versao || ')', '')
                 ELSE 'legítimo interesse: deixou o telefone no site da ' || v_marca_nome || ' para ser atendido (DEC-247)' END;
  -- A mesma pessoa na mesma marca (trava 73): o contato que existe numa missão aberta da marca, a em andamento e o
  -- ativo primeiro. A marca do contato, o negócio da missão do Jean ou o negócio da indicação contam (DEC-315): a pessoa
  -- que o Jean pôs numa missão da marca, mesmo pausada, segue nela, sem contato novo. Quem só existe numa missão encerrada ganha um contato
  -- novo na missão permanente (a conversa antiga fica no histórico da marca, e a limpeza dela segue a missão de antes),
  -- menos quem trocou mensagem nos últimos 7 dias: esse fica no contato da conversa, sem contato novo (abaixo).
  SELECT x.* INTO k FROM ml.contatos x JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE (x.marca = e.marca OR mi.negocio = e.marca OR x.negocio_interesse = e.marca) AND x.numero_hmac = e.telefone_hmac AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
    AND (mi.estado = 'em_andamento' OR (NOT mi.permanente AND mi.estado IN ('aguardando', 'pausada', 'parecer_pronto')))
  ORDER BY (mi.estado = 'em_andamento') DESC, (x.marca = e.marca) DESC, x.ativo DESC, x.id DESC LIMIT 1 FOR UPDATE OF x;
  v_achou := FOUND;
  IF v_achou THEN
    -- O lead da prospecção (papel 4) passa ao papel da marca, na mesma conversa.
    IF k.papel_negocio = 4 THEN
      UPDATE ml.contatos SET papel_negocio = v_papel WHERE id = k.id;
      INSERT INTO ml.passagens_de_papel (contato_id, marca, de, para) VALUES (k.id, e.marca, 4, v_papel);
    END IF;
    IF k.ref_externa IS NULL AND e.ref_externa IS NOT NULL THEN UPDATE ml.contatos SET ref_externa = e.ref_externa WHERE id = k.id; END IF;
    -- Quem só pediu a resposta e agora marca a caixa do WhatsApp num formulário do site pediu ele mesmo para ser
    -- procurado: a base legal passa a ser o consentimento, e a iniciativa dela volta, em todos os contatos da marca com
    -- o número (DEC-312).
    IF v_cons AND EXISTS (SELECT 1 FROM ml.contatos x WHERE x.marca = e.marca AND x.numero_hmac = e.telefone_hmac AND x.so_responder) THEN
      UPDATE ml.contatos SET so_responder = false WHERE marca = e.marca AND numero_hmac = e.telefone_hmac AND so_responder;
      UPDATE ml.contatos SET base_legal = left(v_base, 500) WHERE id = k.id RETURNING * INTO k;
    END IF;
  ELSE
    -- Quem conversou com ela nos últimos 7 dias numa missão da marca já encerrada (DEC-315, trava 97): o evento só junta
    -- a origem ao contato dessa conversa, sem contato novo nem missão permanente. O chat é a resposta a um pedido e segue.
    IF e.tipo <> 'chat.iniciado' THEN
      SELECT x.* INTO k FROM ml.mensagens m JOIN ml.contatos x ON x.id = m.contato_id JOIN ml.missoes mi ON mi.id = x.missao_id
      WHERE x.numero_hmac = e.telefone_hmac AND (x.marca = e.marca OR mi.negocio = e.marca OR x.negocio_interesse = e.marca)
        AND m.criada_em > now() - interval '7 days' AND (m.direcao = 'entrada' OR m.estado IN ('na_fila', 'enviada'))
        AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
      ORDER BY m.criada_em DESC, x.id DESC LIMIT 1;
      v_ja := FOUND;
    END IF;
  END IF;
  IF NOT v_achou AND NOT v_ja THEN
    v_missao := ml.missao_permanente(e.marca);
    v_nome := COALESCE(NULLIF(ml.frase_limpa(e.corpo->'pessoa'->>'nome', 200), ''), 'Quem deixou o telefone no site da ' || v_marca_nome);
    -- Um número fica numa conversa ativa só (DEC-031): quem conversa noutra marca ganha o contato desta, que espera.
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio, so_responder)
    VALUES (v_missao, 'pessoa', left(v_nome, 200), v_num, e.telefone_hmac, 'site',
            left('O site da ' || v_marca_nome || ', pelo evento ' || e.tipo || ' de ' || to_char(e.recebido_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY'), 500),
            v_base, 'a_contatar', NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = e.telefone_hmac AND x.ativo),
            e.ref_externa, e.marca, v_papel, v_pedido)
    RETURNING * INTO k;
  END IF;
  v_utm := NULLIF(concat_ws(' ', e.corpo->'origem'->>'utm_source', e.corpo->'origem'->>'utm_medium', e.corpo->'origem'->>'utm_campaign'), '');
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, pagina, utm, consentimento, texto_versao, base_legal)
  VALUES (k.id, e.marca, e.tipo, substring(lower(e.corpo->'origem'->>'canal') from '^[a-z0-9_-]{1,30}$'),
          left(regexp_replace(COALESCE(e.corpo->'origem'->>'pagina', ''), '[^A-Za-z0-9/._-]', '', 'g'), 120),
          left(regexp_replace(v_utm, '[^A-Za-z0-9 ._-]', '', 'g'), 200), v_cons, v_versao, left(v_base, 300));
  IF v_ja THEN RETURN 'ja_em_conversa'; END IF;
  -- Quem só pediu a resposta não ganha a vez de outra entrada (a retomada, as boas-vindas), que é iniciativa dela; a
  -- vez do chat é a resposta ao pedido e abre (trava 95).
  -- O cadastro concluído (a ficha.concluida) é a própria pessoa entrando no contrato: solta, como a caixa, e as boas-
  -- vindas saem.
  IF k.so_responder AND e.tipo = 'ficha.concluida' THEN
    UPDATE ml.contatos SET so_responder = false WHERE marca = e.marca AND numero_hmac = e.telefone_hmac AND so_responder;
    SELECT * INTO k FROM ml.contatos WHERE id = k.id;
  END IF;
  IF k.so_responder AND e.tipo <> 'chat.iniciado' THEN RETURN 'pessoa_registrada'; END IF;
  -- O evento atrasado (DEC-315, trava 97): com mais de 72 horas, só entra no contato e na origem; nada sai por
  -- iniciativa dela, nem o chat, nem a retomada, nem as boas-vindas.
  IF v_quando < now() - interval '72 hours' THEN RETURN 'evento_antigo'; END IF;
  -- Quem já conversa com ela na marca (a missão do Jean aberta, ou uma mensagem nos últimos 7 dias) não ganha vez nova:
  -- o evento só junta a origem ao contato, e o aviso do lead (o 90) conta ao Jean. O chat é a resposta a um pedido e
  -- segue.
  IF e.tipo <> 'chat.iniciado' AND ml.em_conversa_na_marca(e.marca, e.telefone_hmac) THEN RETURN 'ja_em_conversa'; END IF;
  IF e.tipo IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido', 'chat.iniciado') AND ml.touch_point_ligado(ml.touch_point_da_retomada(e.marca, e.tipo)) THEN
    v_retomada := ml.abrir_retomada(k.id, e.tipo, v_quando);
    IF v_retomada IS NOT NULL THEN
      -- A ficha da AVX (concierge, DEC-267): só a cidade, numa frase curta, para ela não perguntar de novo.
      IF e.marca = 'avx' AND e.tipo = 'formulario.enviado' THEN
        UPDATE ml.retomadas SET detalhe = jsonb_strip_nulls(jsonb_build_object('cidade',
          NULLIF(btrim(left(regexp_replace(ml.frase_limpa(e.corpo->'pessoa'->>'cidade', 80), '[^[:alpha:] .()/-]', '', 'g'), 60)), '')))
        WHERE id = v_retomada;
      END IF;
      -- O chat do site (DEC-284): só a dúvida, numa linha, sem e-mail nem número longo, até 1.000 letras. Ela fica só aqui,
      -- e sai do detalhe quando a vez acaba (ml.gravar_retomada e ml.chats_a_fazer).
      IF e.tipo = 'chat.iniciado' THEN
        UPDATE ml.retomadas SET detalhe = jsonb_strip_nulls(jsonb_build_object('duvida',
          ml.frase_limpa(CASE WHEN jsonb_typeof(e.corpo->'dados') = 'object' THEN e.corpo->'dados'->>'duvida' END, 1000)))
        WHERE id = v_retomada;
        RETURN 'chat_aberto';
      END IF;
      RETURN CASE WHEN e.tipo = 'ficha.concluida' THEN 'boas_vindas_abertas' ELSE 'retomada_aberta' END;
    END IF;
  END IF;
  RETURN 'pessoa_registrada';
END
$fn$;

COMMENT ON FUNCTION ml.api_evento_da_pessoa(ml.api_eventos) IS 'Workflow 93: a pessoa que deixou o telefone no site entra no contato da marca (o mesmo número é a mesma pessoa, trava 73) ou na missão permanente, com a origem; com o touch point da vez ligado (o avx.ficha no formulário da AVX, DEC-267; o da entrada no RXSync, DEC-276; o rxsync.chat no chat, com a dúvida, DEC-284), abre a vez; o pedido do titular (o chat sem a caixa) grava a base legal do art. 7º, V, e o contato novo só recebe a resposta (DEC-312, trava 95); a ficha concluída para a retomada (DEC-260) e, com o rxsync.ficha ligado, abre as boas-vindas (DEC-276); o evento com mais de 72 horas e o de quem já conversa com ela na marca (a missão do Jean com o negócio da marca conta) só juntam a origem ao contato (DEC-315, trava 97).';
REVOKE ALL ON FUNCTION ml.api_evento_da_pessoa(ml.api_eventos) FROM PUBLIC;

-- A vez do evento (sobre a do sql/095).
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
  v_comeca := CASE WHEN p_gatilho = 'ficha.iniciada' THEN v_em + interval '30 minutes' ELSE v_em END;
  -- As boas-vindas saem 10 minutos depois da ficha concluída; o resto, 1 hora depois do começo.
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em)
  VALUES (k.id, k.marca, p_gatilho, v_em, v_comeca,
          v_comeca + CASE WHEN p_gatilho = 'ficha.concluida' THEN interval '10 minutes' ELSE interval '1 hour' END)
  ON CONFLICT DO NOTHING
  RETURNING id INTO v_id;
  RETURN v_id;
END
$fn$;
COMMENT ON FUNCTION ml.abrir_retomada(bigint, text, timestamptz) IS 'O 93: abre a retomada do contato pelo evento do site (seção 7.6, trava 75, DEC-260); a que já está aberta para a mesma pessoa na marca vale (DEC-285); nunca um caso de clínica (DEC-266); as boas-vindas do RXSync em 10 minutos, uma vez por pessoa (DEC-276); o chat do site já, ativo, parando a outra vez aberta do site da pessoa (DEC-284); nada para o evento com mais de 72 horas nem para quem já conversa com ela na marca (DEC-315, trava 97).';
REVOKE ALL ON FUNCTION ml.abrir_retomada(bigint, text, timestamptz) FROM PUBLIC;

-- O aviso do lead (o 90): o evento com mais de 72 horas não vai à fila do aviso ao Jean (DEC-315); o resto, como na DEC-272.
CREATE OR REPLACE FUNCTION ml.anotar_lead_do_evento(p_marca text, p_tipo text, p_corpo jsonb, p_telefone_hmac text, p_ela_chama boolean)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_o jsonb := CASE WHEN jsonb_typeof(p_corpo->'origem') = 'object' THEN p_corpo->'origem' ELSE '{}' END;
        v_d jsonb := CASE WHEN jsonb_typeof(p_corpo->'dados') = 'object' THEN p_corpo->'dados' ELSE '{}' END;
        v_quando timestamptz;
BEGIN
  BEGIN
    v_quando := (p_corpo->>'ocorrido_em')::timestamptz;
  EXCEPTION WHEN others THEN
    v_quando := NULL;
  END;
  IF v_quando < now() - interval '72 hours' THEN RETURN false; END IF;
  RETURN ml.anotar_lead_novo(p_marca, ml.entrada_do_lead(p_marca, p_tipo),
    COALESCE(NULLIF(p_telefone_hmac, ''), NULLIF(p_corpo->>'ref_externa', ''), p_corpo->>'evento_id'),
    p_corpo->'pessoa'->>'nome', p_corpo->'pessoa'->>'telefone', p_corpo->'empresa'->>'nome',
    NULLIF(concat_ws(', ', ml.texto_curto(regexp_replace(COALESCE(v_o->>'canal', ''), '[^[:alnum:] _./-]', '', 'g'), 30),
                     'campanha ' || ml.texto_curto(regexp_replace(COALESCE(v_o->>'utm_source', ''), '[^[:alnum:] _./-]', '', 'g'), 30)), ''),
    COALESCE(ml.texto_curto(v_d->>'mensagem', 200), ml.texto_curto(v_d->>'duvida', 200), ml.texto_curto(v_d->>'assunto', 200),
             'especialidade ' || ml.texto_curto(v_d->>'especialidade', 60)),
    p_ela_chama);
EXCEPTION WHEN others THEN
  RAISE WARNING 'lead novo do evento não anotado: %', SQLSTATE;
  RETURN false;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_lead_do_evento(text, text, jsonb, text, boolean) IS 'Workflow 90: o evento de lead (o cadastro, o pedido de demonstração, o mini teste, o chat, o formulário da AVX) vai à fila do aviso ao Jean, mesmo com o touch point da entrada desligado (DEC-272, trava 91); o evento com mais de 72 horas, não (DEC-315, trava 97).';
REVOKE ALL ON FUNCTION ml.anotar_lead_do_evento(text, text, jsonb, text, boolean) FROM PUBLIC;

-- Uma vez (DEC-315): a vez aberta de quem está numa missão do Jean da marca para (o 'respondeu', como quando o chat para
-- a outra vez: a pessoa já conversa), e a que ainda espera por um evento com mais de 72 horas para pelo prazo. Os casos
-- de clínica ficam como estão.
DO $do$
DECLARE n_conversa integer; n_antiga integer;
BEGIN
  WITH x AS (UPDATE ml.retomadas r SET estado = 'parada', motivo = 'respondeu', acabou_em = now()
             FROM ml.contatos c
             WHERE c.id = r.contato_id AND r.estado IN ('esperando', 'ativa') AND NOT ml.caso_de_cliente(r.gatilho)
               AND r.gatilho <> 'chat.iniciado'
               AND EXISTS (SELECT 1 FROM ml.contatos y JOIN ml.missoes mi ON mi.id = y.missao_id
                           WHERE y.numero_hmac = c.numero_hmac AND (y.marca = r.marca OR mi.negocio = r.marca OR y.negocio_interesse = r.marca)
                             AND NOT mi.permanente AND mi.estado IN ('aguardando', 'em_andamento', 'pausada', 'parecer_pronto')
                             AND y.esquecido_em IS NULL AND y.apagado_em IS NULL)
             RETURNING r.id)
  SELECT count(*) INTO n_conversa FROM x;
  WITH x AS (UPDATE ml.retomadas r SET estado = 'parada', motivo = 'prazo', acabou_em = now()
             WHERE r.estado = 'esperando' AND NOT ml.caso_de_cliente(r.gatilho) AND r.evento_em < now() - interval '72 hours'
             RETURNING r.id)
  SELECT count(*) INTO n_antiga FROM x;
  RAISE NOTICE 'retomadas paradas: % de quem está numa missão do Jean, % de evento com mais de 72 horas', n_conversa, n_antiga;
END
$do$;
