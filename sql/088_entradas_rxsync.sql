-- 088_entradas_rxsync.sql. O que é: as entradas do site do RXSync, prontas e desligadas (seção 8.4 do plano
-- `docs/planos/maria-funcionaria.md`; DEC-276). Quem usa: o 93 (os eventos), o 61 e o 21 (a vez) e o 30 (o aviso ao
-- Jean). Pode rodar de novo: só `CREATE OR REPLACE`, `DROP CONSTRAINT IF EXISTS` e `UPDATE` que chega ao mesmo estado.
-- Tudo nasce desligado: o `rxsync.ficha`, o `rxsync.mini_teste` e o `rxsync.demonstracao` ficam construídos e
-- desligados, e nada sai até o Jean ligar (o PR 12 do `rxsync-sistema` liga a ficha primeiro).
--   - Cada entrada abre a vez pelo touch point dela, como a ficha da AVX (DEC-267): o aviso ao Jean no começo (30 minutos
--     depois da ficha iniciada, se ela não foi concluída; na hora, no pedido de demonstração e no mini teste); o primeiro
--     contato 1 hora depois, na janela; as vezes 2 e 3 (a retomada da seção 7.6) só com o `rxsync.retomada` também ligado.
--   - A ficha concluída para a retomada (como antes) e, com o `rxsync.ficha` ligado, abre as boas-vindas: uma mensagem
--     só, 10 minutos depois, na janela, sem aviso ao Jean (o lead novo já avisou, DEC-272), pelo manual de clientes.
--   - O 21 escreve a vez pelo que a pessoa fez: o cadastro que parou, a demonstração pedida ("Nossa equipe chama você no
--     WhatsApp"), o mini teste feito e as boas-vindas; o manual é o de vendas e o do negócio, sem o de prospecção (a
--     pessoa pediu o contato).
--   - As boas-vindas não contam como retomada no resumo do dia nem no painel de TV.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. Os touch points e as boas-vindas na tabela da retomada.
-- ---------------------------------------------------------------------------------------------------------------
UPDATE ml.touch_points SET construido = true WHERE nome IN ('rxsync.ficha', 'rxsync.mini_teste', 'rxsync.demonstracao') AND NOT construido;

ALTER TABLE ml.retomadas DROP CONSTRAINT IF EXISTS retomadas_gatilho_check;
ALTER TABLE ml.retomadas ADD CONSTRAINT retomadas_gatilho_check CHECK (gatilho IN (
  'ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido', 'ficha.concluida',
  'onboarding.parado', 'teste.acabando', 'whatsapp.caiu', 'cliente.golive', 'cliente.cancelamento', 'cliente.parou',
  'cobranca.atrasada'));
COMMENT ON COLUMN ml.retomadas.gatilho IS 'O evento que abriu: a ficha iniciada, o formulário ou o mini teste (a retomada); a ficha concluída (as boas-vindas do RXSync, DEC-276); o onboarding parado, o teste acabando, o WhatsApp que caiu, o go-live (o check-in), o cancelamento, o "parou de usar" ou a cobrança atrasada (os casos das clínicas, DEC-266).';

-- ---------------------------------------------------------------------------------------------------------------
-- 2. As funções da vez, com as entradas do RXSync.
-- ---------------------------------------------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION ml.touch_point_da_retomada(p_marca text, p_gatilho text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN ml.caso_de_cliente(p_gatilho) THEN ml.api_touch_point(p_marca, p_gatilho)
              WHEN p_marca = 'avx' AND p_gatilho = 'formulario.enviado' THEN 'avx.ficha'
              -- As entradas do site do RXSync (DEC-276): o touch point de cada uma.
              WHEN p_marca = 'rxsync' AND p_gatilho IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido') THEN ml.api_touch_point(p_marca, p_gatilho)
              ELSE p_marca || '.retomada' END;
$fn$;
COMMENT ON FUNCTION ml.touch_point_da_retomada(text, text) IS 'O touch point que liga a vez: o <marca>.retomada na retomada; o avx.ficha na ficha da AVX (DEC-267); o rxsync.ficha, o rxsync.demonstracao e o rxsync.mini_teste nas entradas do RXSync (DEC-276); o do evento no caso da clínica (DEC-266, trava 87).';
REVOKE ALL ON FUNCTION ml.touch_point_da_retomada(text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.vezes_do_caso(p_marca text, p_gatilho text)
RETURNS smallint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_marca = 'avx' AND p_gatilho = 'formulario.enviado'
              THEN (CASE WHEN ml.touch_point_ligado('avx.retomada') THEN 3 ELSE 1 END)::smallint
              -- As boas-vindas do RXSync: uma vez só (DEC-276).
              WHEN p_marca = 'rxsync' AND p_gatilho = 'ficha.concluida' THEN 1::smallint
              -- As entradas do RXSync, como a ficha da AVX: a 1ª pela entrada; a 2ª e a 3ª com o rxsync.retomada.
              WHEN p_marca = 'rxsync' AND p_gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido')
              THEN (CASE WHEN ml.touch_point_ligado('rxsync.retomada') THEN 3 ELSE 1 END)::smallint
              ELSE ml.vezes_do_caso(p_gatilho) END;
$fn$;
COMMENT ON FUNCTION ml.vezes_do_caso(text, text) IS 'Quantas vezes a vez pode escrever, pela marca: na ficha da AVX, 1 (o concierge) ou 3 com o avx.retomada ligado (DEC-267); nas entradas do RXSync, 1 ou 3 com o rxsync.retomada, e 1 nas boas-vindas (DEC-276); o resto, pelo gatilho.';
REVOKE ALL ON FUNCTION ml.vezes_do_caso(text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.prazo_do_caso(p_gatilho text)
RETURNS interval
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_gatilho = 'ficha.concluida' THEN interval '2 days'
              WHEN NOT ml.caso_de_cliente(p_gatilho) OR p_gatilho = 'onboarding.parado' THEN interval '5 days'
              WHEN p_gatilho = 'whatsapp.caiu' THEN interval '1 day'
              WHEN p_gatilho = 'cliente.golive' THEN interval '31 days'
              ELSE interval '2 days' END;
$fn$;
COMMENT ON FUNCTION ml.prazo_do_caso(text) IS 'Até quando a retomada ou o caso da clínica vale, contado do evento (DEC-260, DEC-266); as boas-vindas do RXSync, 2 dias (DEC-276).';
REVOKE ALL ON FUNCTION ml.prazo_do_caso(text) FROM PUBLIC;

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
  -- O evento velho (mais de 5 dias) não abre nada: o prazo já passou.
  IF v_em < now() - interval '5 days' THEN RETURN NULL; END IF;
  -- As boas-vindas só do RXSync e uma vez por contato, em qualquer estado (DEC-276).
  IF p_gatilho = 'ficha.concluida' AND (k.marca <> 'rxsync'
     OR EXISTS (SELECT 1 FROM ml.retomadas b WHERE b.contato_id = k.id AND b.gatilho = 'ficha.concluida')) THEN RETURN NULL; END IF;
  SELECT id INTO v_id FROM ml.retomadas WHERE contato_id = k.id AND estado IN ('esperando', 'ativa') AND NOT ml.caso_de_cliente(gatilho);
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
COMMENT ON FUNCTION ml.abrir_retomada(bigint, text, timestamptz) IS 'O 93: abre a retomada do contato pelo evento do site (seção 7.6, trava 75, DEC-260); a que já está aberta vale; nunca um caso de clínica (DEC-266); as boas-vindas do RXSync em 10 minutos (DEC-276).';
REVOKE ALL ON FUNCTION ml.abrir_retomada(bigint, text, timestamptz) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.api_evento_da_pessoa(e ml.api_eventos)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; v_missao bigint; v_papel smallint; v_tel text; v_num text; v_nome text; v_cons boolean; v_versao text;
  v_base text; v_marca_nome text; n integer; v_utm text; v_quando timestamptz; v_retomada bigint;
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
  v_cons := COALESCE((e.corpo->'consentimento'->>'whatsapp')::boolean, false);
  v_versao := substring(e.corpo->'consentimento'->>'texto_versao' from '^[A-Za-z0-9_.-]{1,30}$');
  v_base := CASE WHEN v_cons THEN 'consentimento: a caixa do WhatsApp no site da ' || v_marca_nome || COALESCE(' (texto ' || v_versao || ')', '')
                 ELSE 'legítimo interesse: deixou o telefone no site da ' || v_marca_nome || ' para ser atendido (DEC-247)' END;
  -- A mesma pessoa na mesma marca (trava 73): o contato que existe numa missão em andamento, o ativo primeiro. Quem só
  -- existe numa missão encerrada ou pausada ganha um contato novo na missão permanente (a conversa antiga fica no
  -- histórico da marca, e a limpeza dela segue a missão de antes).
  SELECT x.* INTO k FROM ml.contatos x JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE x.marca = e.marca AND x.numero_hmac = e.telefone_hmac AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
    AND mi.estado = 'em_andamento'
  ORDER BY x.ativo DESC, x.id DESC LIMIT 1 FOR UPDATE;
  IF FOUND THEN
    -- O lead da prospecção (papel 4) passa ao papel da marca, na mesma conversa.
    IF k.papel_negocio = 4 THEN
      UPDATE ml.contatos SET papel_negocio = v_papel WHERE id = k.id;
      INSERT INTO ml.passagens_de_papel (contato_id, marca, de, para) VALUES (k.id, e.marca, 4, v_papel);
    END IF;
    IF k.ref_externa IS NULL AND e.ref_externa IS NOT NULL THEN UPDATE ml.contatos SET ref_externa = e.ref_externa WHERE id = k.id; END IF;
  ELSE
    v_missao := ml.missao_permanente(e.marca);
    v_nome := COALESCE(NULLIF(ml.frase_limpa(e.corpo->'pessoa'->>'nome', 200), ''), 'Quem deixou o telefone no site da ' || v_marca_nome);
    -- Um número fica numa conversa ativa só (DEC-031): quem conversa noutra marca ganha o contato desta, que espera.
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
    VALUES (v_missao, 'pessoa', left(v_nome, 200), v_num, e.telefone_hmac, 'site',
            left('O site da ' || v_marca_nome || ', pelo evento ' || e.tipo || ' de ' || to_char(e.recebido_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY'), 500),
            v_base, 'a_contatar', NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = e.telefone_hmac AND x.ativo),
            e.ref_externa, e.marca, v_papel)
    RETURNING * INTO k;
  END IF;
  v_utm := NULLIF(concat_ws(' ', e.corpo->'origem'->>'utm_source', e.corpo->'origem'->>'utm_medium', e.corpo->'origem'->>'utm_campaign'), '');
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, pagina, utm, consentimento, texto_versao, base_legal)
  VALUES (k.id, e.marca, e.tipo, substring(lower(e.corpo->'origem'->>'canal') from '^[a-z0-9_-]{1,30}$'),
          left(regexp_replace(COALESCE(e.corpo->'origem'->>'pagina', ''), '[^A-Za-z0-9/._-]', '', 'g'), 120),
          left(regexp_replace(v_utm, '[^A-Za-z0-9 ._-]', '', 'g'), 200), v_cons, v_versao, left(v_base, 300));
  IF e.tipo IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido') AND ml.touch_point_ligado(ml.touch_point_da_retomada(e.marca, e.tipo)) THEN
    -- Um evento guardado antes da conferência da data nunca trava a fila: a data que não existe vira a hora do recebimento.
    BEGIN
      v_quando := (e.corpo->>'ocorrido_em')::timestamptz;
    EXCEPTION WHEN others THEN
      v_quando := e.recebido_em;
    END;
    v_retomada := ml.abrir_retomada(k.id, e.tipo, COALESCE(v_quando, e.recebido_em));
    IF v_retomada IS NOT NULL THEN
      -- A ficha da AVX (concierge, DEC-267): só a cidade, numa frase curta, para ela não perguntar de novo.
      IF e.marca = 'avx' AND e.tipo = 'formulario.enviado' THEN
        UPDATE ml.retomadas SET detalhe = jsonb_strip_nulls(jsonb_build_object('cidade',
          NULLIF(btrim(left(regexp_replace(ml.frase_limpa(e.corpo->'pessoa'->>'cidade', 80), '[^[:alpha:] .()/-]', '', 'g'), 60)), '')))
        WHERE id = v_retomada;
      END IF;
      RETURN CASE WHEN e.tipo = 'ficha.concluida' THEN 'boas_vindas_abertas' ELSE 'retomada_aberta' END;
    END IF;
  END IF;
  RETURN 'pessoa_registrada';
END
$fn$;
COMMENT ON FUNCTION ml.api_evento_da_pessoa(ml.api_eventos) IS 'Workflow 93: a pessoa que deixou o telefone no site entra no contato da marca (o mesmo número é a mesma pessoa, trava 73) ou na missão permanente, com a origem; com o touch point da vez ligado (o avx.ficha no formulário da AVX, DEC-267; o da entrada no RXSync, DEC-276), abre a vez; a ficha concluída para a retomada (DEC-260) e, com o rxsync.ficha ligado, abre as boas-vindas (DEC-276).';
REVOKE ALL ON FUNCTION ml.api_evento_da_pessoa(ml.api_eventos) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.api_evento_da_retomada(p_marca text, p_tipo text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p_marca IN ('rxsync', 'avx') AND p_tipo IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido')
         AND (ml.touch_point_ligado(ml.touch_point_da_retomada(p_marca, p_tipo))
              -- A ficha concluída chega também só com o <marca>.retomada ligado, para parar a retomada (DEC-276).
              OR (p_tipo = 'ficha.concluida' AND ml.touch_point_ligado(p_marca || '.retomada')));
$fn$;
COMMENT ON FUNCTION ml.api_evento_da_retomada(text, text) IS 'Os eventos da ficha, do formulário e do mini teste, com o touch point deles ligado: o <marca>.retomada, o avx.ficha no formulário da AVX ou o da entrada no RXSync (DEC-260, DEC-267, DEC-276).';
REVOKE ALL ON FUNCTION ml.api_evento_da_retomada(text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.retomadas_a_fazer(p_limite integer)
RETURNS TABLE (retomada_id bigint, acao text, contato_id bigint, missao_id bigint, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; x record; v_txt text; v_fila bigint;
BEGIN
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
          WHEN now() > r2.evento_em + ml.prazo_do_caso(r2.gatilho) THEN 'prazo'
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
  -- O começo: o aviso ao Jean, na hora (fora da janela também; o contato espera a janela), nos casos que avisam.
  FOR x IN
    WITH c AS (
      SELECT r.id FROM ml.retomadas r
      WHERE r.estado = 'esperando' AND r.comeca_em <= now() AND ml.retomada_ligada(r.marca, r.gatilho)
      ORDER BY r.id FOR UPDATE SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET estado = 'ativa',
        avisada_em = CASE WHEN r.gatilho IN ('onboarding.parado', 'teste.acabando', 'whatsapp.caiu', 'cliente.golive', 'cobranca.atrasada',
                                             'ficha.concluida')
                          THEN NULL ELSE now() END
      FROM c WHERE r.id = c.id
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.avisada_em
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero, k.ativo AS k_ativo
    FROM u JOIN ml.contatos k ON k.id = u.contato_id WHERE u.avisada_em IS NOT NULL ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    -- Quantas vezes ela vai escrever (1 só com a entrada; 3 com a retomada), para o aviso dizer o certo (DEC-276).
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, NOT x.k_ativo, NULL)
                || jsonb_build_object('vezes', ml.vezes_do_caso(x.marca, x.gatilho)))::text;
    RETURN NEXT;
  END LOOP;
  -- As vezes: na janela da missão e do contato, com o contato ativo (o número que conversa noutra marca espera), sem nada
  -- dele na fila nem pausa; a vez conta no momento em que sai daqui. A cobrança vai à fila aqui, sem a IA.
  FOR x IN
    WITH c AS (
      SELECT r.id FROM ml.retomadas r
        JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
      WHERE r.estado = 'ativa' AND r.passo < ml.vezes_do_caso(r.marca, r.gatilho) AND r.proximo_em <= now()
        AND ml.retomada_ligada(r.marca, r.gatilho)
        AND k.ativo AND k.pausado_em IS NULL AND mi.estado = 'em_andamento'
        AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
        AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
        -- Uma vez por contato na rodada: a outra fica para a próxima (a primeira põe algo na fila).
        AND NOT EXISTS (SELECT 1 FROM ml.retomadas r3 WHERE r3.contato_id = r.contato_id AND r3.id <> r.id AND r3.estado = 'ativa'
                          AND r3.proximo_em <= now() AND (r3.proximo_em, r3.id) < (r.proximo_em, r.id)
                          AND r3.passo < ml.vezes_do_caso(r3.marca, r3.gatilho) AND ml.retomada_ligada(r3.marca, r3.gatilho))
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
      END IF;
      acao := 'aviso';
      detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, v_txt IS NOT NULL)::text;
      RETURN NEXT;
      CONTINUE;
    END IF;
    acao := 'contato'; detalhe := NULL;
    RETURN NEXT;
    -- O WhatsApp que não voltou depois da 2ª vez: o aviso ao Jean, junto.
    IF x.gatilho = 'whatsapp.caiu' AND x.passo >= 2 THEN
      acao := 'aviso';
      detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, NULL)::text;
      RETURN NEXT;
    END IF;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.retomadas_a_fazer(integer) IS 'Workflow 61 (DEC-267: as vezes pela marca; DEC-276: as entradas do RXSync e as boas-vindas, sem aviso, e quantas vezes no aviso): para a retomada ou o caso que deve parar (sempre); com o touch point ligado, os avisos ao Jean e as vezes que saem agora, na janela: a retomada (até 3 em 5 dias, trava 75, DEC-260) e os casos das clínicas (seção 7.7, DEC-266), com a cobrança na fila pelo texto aprovado (trava 85).';
REVOKE ALL ON FUNCTION ml.retomadas_a_fazer(integer) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.contexto_da_retomada(p_retomada bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; k ml.contatos; mi ml.missoes; g ml.estado_geral; v_manual text;
BEGIN
  IF NOT ml.retomada_vale(p_retomada) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale'); END IF;
  SELECT * INTO r FROM ml.retomadas WHERE id = p_retomada;
  SELECT * INTO k FROM ml.contatos WHERE id = r.contato_id;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  -- O caso da clínica cliente: o manual de clientes e o do negócio, sem o de prospecção nem o de vendas (DEC-266).
  IF ml.caso_de_cliente(r.gatilho) THEN
    v_manual := COALESCE(ml.ler_manual('clientes_' || r.marca), '');
    IF btrim(v_manual) = '' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
    v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || r.marca), '');
  -- A ficha da AVX (concierge, DEC-267): o de vendas e o do negócio, sem o de prospecção (a pessoa pediu o contato).
  -- As boas-vindas do RXSync (DEC-276): o manual de clientes e o do negócio (a pessoa acabou de virar cliente).
  ELSIF r.marca = 'rxsync' AND r.gatilho = 'ficha.concluida' THEN
    v_manual := COALESCE(ml.ler_manual('clientes_' || r.marca), '');
    IF btrim(v_manual) = '' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
    v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || r.marca), '');
  -- As entradas do RXSync, como a ficha da AVX: a pessoa pediu o contato, sem o manual de prospecção (DEC-276).
  ELSIF (r.marca = 'avx' AND r.gatilho = 'formulario.enviado') OR r.marca = 'rxsync' THEN
    v_manual := COALESCE(ml.ler_manual('vendas'), '') || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || r.marca), '');
  ELSE
    v_manual := COALESCE(ml.ler_manual('prospeccao'), '') || COALESCE(E'\n\n' || ml.ler_manual('vendas'), '')
             || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || r.marca), '');
  END IF;
  IF btrim(v_manual) = '' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
  RETURN jsonb_build_object('ok', true, 'retomada_id', r.id, 'contato_id', k.id, 'missao_id', mi.id,
    'reserva', g.ia_reserva, 'parada', g.ia_parada, 'papel', 'prospeccao', 'negocio', r.marca,
    'depois_da_missao', false, 'ja_respondeu_depois', false, 'missao_encerrada', false,
    'retomada', jsonb_build_object('numero', r.passo, 'ultimo', r.passo >= ml.vezes_do_caso(r.marca, r.gatilho), 'gatilho', r.gatilho,
      'marca', (SELECT m.nome FROM ml.marcas m WHERE m.marca = r.marca), 'quando', ml.horario_falado(r.evento_em),
      'cliente', ml.caso_de_cliente(r.gatilho), 'detalhe', r.detalhe,
      'concierge', r.marca = 'avx' AND r.gatilho = 'formulario.enviado',
      -- As entradas do site do RXSync e as boas-vindas (DEC-276).
      'entrada', r.marca = 'rxsync' AND r.gatilho IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido'),
      -- A indicação no check-in do 30º dia só com o programa no ar (o rxsync.indicacao, seção 7.14).
      'indicacao', ml.touch_point_ligado(r.marca || '.indicacao')),
    'manual', v_manual,
    'briefing', jsonb_build_object('objetivo', mi.objetivo, 'publico', mi.publico, 'tom', mi.tom, 'em_nome_de', mi.em_nome_de,
      'pode_dizer', to_jsonb(mi.pode_dizer)),
    'contato', jsonb_strip_nulls(jsonb_build_object('tipo', k.tipo, 'nome', k.nome, 'estado', k.estado, 'versao', k.versao)),
    'conversa', COALESCE((SELECT jsonb_agg(jsonb_build_object('de', CASE x.direcao WHEN 'entrada' THEN 'contato' ELSE 'voce' END,
        'quando', to_char(x.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM HH24:MI'), 'tipo', x.tipo, 'texto', x.texto,
        'em', CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END, 'saiu', true)
        ORDER BY COALESCE(CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END, x.criada_em), x.id)
      FROM (SELECT * FROM ml.mensagens WHERE contato_id = k.id AND texto IS NOT NULL
              AND (direcao = 'entrada' OR estado = 'enviada')
            ORDER BY criada_em DESC, id DESC LIMIT 60) x), '[]'::jsonb));
END
$fn$;
COMMENT ON FUNCTION ml.contexto_da_retomada(bigint) IS 'Workflow 21, no modo "retomada": o manual, o briefing, a conversa (texto de terceiro) e a vez (o número, se é a última, o gatilho e quando); no caso da clínica cliente, o manual de clientes e os campos fixos do evento; na ficha da AVX, o concierge; nas entradas do RXSync e nas boas-vindas, a entrada (DEC-276); nada, se a vez já não vale (DEC-260, DEC-266, DEC-267).';
REVOKE ALL ON FUNCTION ml.contexto_da_retomada(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.resumo_do_dia(p_dia date)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH dia AS (
    SELECT (p_dia::timestamp AT TIME ZONE 'America/Sao_Paulo') AS de,
           ((p_dia + 1)::timestamp AT TIME ZONE 'America/Sao_Paulo') AS ate),
  site AS (
    SELECT o.marca, o.evento, count(DISTINCT o.contato_id) AS n
    FROM ml.origens_do_contato o, dia d WHERE o.em >= d.de AND o.em < d.ate GROUP BY o.marca, o.evento),
  -- Cada pessoa conta uma vez no total, mesmo que tenha passado pela ficha e pelo formulário no mesmo dia.
  site_total AS (
    SELECT o.marca, count(DISTINCT o.contato_id) AS n
    FROM ml.origens_do_contato o, dia d WHERE o.em >= d.de AND o.em < d.ate GROUP BY o.marca),
  -- A empresa abordada pela primeira vez hoje: a primeira mensagem dela a esse contato saiu hoje.
  abordados AS (
    SELECT ml.marca_do_contato(m.contato_id) AS marca, count(DISTINCT m.contato_id) AS n
    FROM ml.mensagens m, dia d
    WHERE m.direcao = 'saida' AND m.estado = 'enviada' AND m.enviada_em >= d.de AND m.enviada_em < d.ate AND m.lote_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens a WHERE a.contato_id = m.contato_id AND a.direcao = 'saida'
                      AND a.estado = 'enviada' AND a.enviada_em < d.de)
    GROUP BY 1),
  retomadas AS (
    SELECT r.marca, count(*) AS n FROM ml.retomadas r, dia d WHERE r.criada_em >= d.de AND r.criada_em < d.ate
      AND NOT ml.caso_de_cliente(r.gatilho) AND r.gatilho <> 'ficha.concluida' GROUP BY 1),  -- as boas-vindas não são retomada (DEC-276)
  reunioes AS (
    SELECT ml.marca_do_contato(r.contato_id) AS marca, count(*) AS n
    FROM ml.reservas r, dia d WHERE r.criada_em >= d.de AND r.criada_em < d.ate AND r.estado IN ('esperando', 'confirmada')
    GROUP BY 1),
  -- As perguntas que esperam o Jean agora, de qualquer dia.
  perguntas AS (
    SELECT ml.marca_do_contato(e.contato_id) AS marca, count(*) AS n
    FROM ml.escaladas e WHERE e.tipo = 'pergunta' AND e.estado = 'esperando' GROUP BY 1),
  seguradas AS (
    SELECT ml.marca_do_contato(m.contato_id) AS marca, count(*) AS n
    FROM ml.mensagens m, dia d
    -- Só o que a conferência segurou: sem as partes que seguiram a primeira e sem a falha de envio.
    WHERE m.direcao = 'saida' AND m.estado = 'retida' AND m.contato_id IS NOT NULL AND m.criada_em >= d.de AND m.criada_em < d.ate
      AND COALESCE(m.motivo, '') NOT IN ('parte_retida', 'falha_no_envio', 'envio_incerto')
    GROUP BY 1),
  pausadas AS (
    SELECT COALESCE(mi.marca, f.negocio, 'jean') AS marca, count(*) AS n
    FROM ml.missoes mi LEFT JOIN ml.frentes f ON f.id = mi.frente_id
    WHERE mi.estado = 'pausada'
      AND EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
                  WHERE k.missao_id = mi.id AND m.estado = 'na_fila')
    GROUP BY 1)
  SELECT jsonb_build_object(
    'dia', to_char(p_dia, 'YYYY-MM-DD'),
    'marcas', COALESCE((
      SELECT jsonb_agg(x.o ORDER BY x.ordem, x.o->>'marca') FROM (
        SELECT CASE mc.marca WHEN 'rxsync' THEN 1 WHEN 'avx' THEN 2 ELSE 3 END AS ordem,
          jsonb_build_object(
            'marca', mc.marca,
            'site', COALESCE((SELECT jsonb_object_agg(s.evento, s.n) FROM site s WHERE s.marca = mc.marca), '{}'::jsonb),
            'site_total', COALESCE((SELECT n FROM site_total WHERE marca = mc.marca), 0),
            'abordados', COALESCE((SELECT n FROM abordados WHERE marca = mc.marca), 0),
            'retomadas', COALESCE((SELECT n FROM retomadas WHERE marca = mc.marca), 0),
            'reunioes', COALESCE((SELECT n FROM reunioes WHERE marca = mc.marca), 0),
            'perguntas', COALESCE((SELECT n FROM perguntas WHERE marca = mc.marca), 0),
            'seguradas', COALESCE((SELECT n FROM seguradas WHERE marca = mc.marca), 0),
            'pausadas', COALESCE((SELECT n FROM pausadas WHERE marca = mc.marca), 0)) AS o
        FROM ml.marcas mc) x), '[]'::jsonb),
    -- As frentes da empresa que andaram hoje: alguma mensagem saiu numa missão dela (o relatório do 78 continua).
    'frentes', (SELECT count(DISTINCT mi.frente_id) FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
                JOIN ml.missoes mi ON mi.id = k.missao_id, dia d
                WHERE mi.frente_id IS NOT NULL AND m.direcao = 'saida' AND m.estado = 'enviada'
                  AND m.enviada_em >= d.de AND m.enviada_em < d.ate));
$fn$;
COMMENT ON FUNCTION ml.resumo_do_dia(date) IS 'O resumo do dia (seção 7.10, DEC-262): por marca, só números (o site e onde, as abordadas, as retomadas, as reuniões, as perguntas que esperam o Jean, as seguradas, as pausadas com mensagem esperando) e as frentes que andaram; nunca texto de conversa.';
REVOKE ALL ON FUNCTION ml.resumo_do_dia(date) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.totais_do_painel()
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH hoje AS (SELECT (now() AT TIME ZONE 'America/Sao_Paulo')::date AS d),
  r AS (SELECT ml.resumo_do_dia((SELECT d FROM hoje)) AS j),
  leads AS (
    SELECT o.marca, o.evento, count(DISTINCT o.contato_id) AS n FROM ml.origens_do_contato o
    WHERE o.em >= now() - interval '30 days' GROUP BY o.marca, o.evento),
  -- Como a retomada está: o motivo de quem terminou, ou o estado de quem segue aberta (esperando, ativa).
  retomadas AS (
    SELECT x.marca, COALESCE(x.motivo, x.estado) AS como, count(*) AS n FROM ml.retomadas x
    WHERE x.criada_em >= now() - interval '30 days' AND NOT ml.caso_de_cliente(x.gatilho)
      AND x.gatilho <> 'ficha.concluida' GROUP BY 1, 2),  -- as boas-vindas não são retomada (DEC-276)
  clientes AS (
    SELECT x.marca, x.gatilho, count(*) AS n FROM ml.retomadas x
    WHERE x.estado IN ('esperando', 'ativa') AND ml.caso_de_cliente(x.gatilho) GROUP BY 1, 2),
  reunioes AS (
    SELECT ml.marca_do_contato(v.contato_id) AS marca,
           count(*) FILTER (WHERE v.criada_em >= now() - interval '30 days' AND v.estado IN ('esperando', 'confirmada')) AS marcadas,
           count(*) FILTER (WHERE v.estado = 'confirmada' AND v.inicio >= now() AND v.inicio < now() + interval '7 days') AS proximas
    FROM ml.reservas v GROUP BY 1),
  escaladas AS (
    SELECT ml.marca_do_contato(e.contato_id) AS marca, count(*) AS n FROM ml.escaladas e WHERE e.estado = 'esperando' GROUP BY 1)
  SELECT jsonb_build_object(
    'em', to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI'),
    'marcas', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'marca', mc.marca,
        -- Só as chaves de número do resumo, uma a uma: o que entrar no resumo depois não chega à TV sozinho (trava 70).
        'hoje', COALESCE((SELECT jsonb_build_object('site', h->'site', 'site_total', h->'site_total', 'abordados', h->'abordados',
            'retomadas', h->'retomadas', 'reunioes', h->'reunioes', 'perguntas', h->'perguntas', 'seguradas', h->'seguradas',
            'pausadas', h->'pausadas') FROM jsonb_array_elements((SELECT j FROM r)->'marcas') h WHERE h->>'marca' = mc.marca), '{}'::jsonb),
        'leads_30_dias', COALESCE((SELECT jsonb_object_agg(l.evento, l.n) FROM leads l WHERE l.marca = mc.marca), '{}'::jsonb),
        'retomadas_30_dias', COALESCE((SELECT jsonb_object_agg(t.como, t.n) FROM retomadas t WHERE t.marca = mc.marca), '{}'::jsonb),
        'clinicas', COALESCE((SELECT jsonb_object_agg(c.gatilho, c.n) FROM clientes c WHERE c.marca = mc.marca), '{}'::jsonb),
        'reunioes_30_dias', COALESCE((SELECT v.marcadas FROM reunioes v WHERE v.marca = mc.marca), 0),
        'reunioes_proximos_7_dias', COALESCE((SELECT v.proximas FROM reunioes v WHERE v.marca = mc.marca), 0),
        'esperam_o_jean', COALESCE((SELECT e.n FROM escaladas e WHERE e.marca = mc.marca), 0),
        'pedidos_de_orcamento_30_dias', (SELECT count(*) FROM ml.pedidos_de_orcamento p WHERE p.marca = mc.marca))
      ORDER BY CASE mc.marca WHEN 'rxsync' THEN 1 WHEN 'avx' THEN 2 ELSE 3 END, mc.marca)
      FROM ml.marcas mc WHERE mc.marca NOT IN ('teste', 'jean')), '[]'::jsonb),
    -- Por função: os passos de hoje e os contatos diferentes (pelo apelido), contados no diário, sem somar grupos.
    'funcoes', COALESCE((SELECT jsonb_object_agg(f.papel, jsonb_build_object('passos', f.passos, 'contatos', f.contatos))
      FROM (SELECT g.papel, count(*) AS passos, count(DISTINCT g.apelido) AS contatos FROM ml.diario g
            WHERE g.em >= (SELECT d FROM hoje)::timestamp AT TIME ZONE 'America/Sao_Paulo'
              AND g.em < ((SELECT d FROM hoje) + 1)::timestamp AT TIME ZONE 'America/Sao_Paulo'
            GROUP BY g.papel) f), '{}'::jsonb));
$fn$;
COMMENT ON FUNCTION ml.totais_do_painel() IS 'O painel de TV (seção 7.12, DEC-268, trava 70): só os totais por empresa e por função; nunca texto, nome nem número de telefone. Lida pelo ml_painel, quando ele existir.';
REVOKE ALL ON FUNCTION ml.totais_do_painel() FROM PUBLIC;
