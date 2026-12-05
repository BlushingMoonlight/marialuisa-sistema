-- 094_chat_rxsync.sql. O que é: o chat do site do RXSync, do lado da Maria, construído e desligado (seção 7.3 do plano
-- `docs/planos/maria-funcionaria.md`, seção 3.3 de `docs/fluxo/negocios.md`; DEC-284). Quem usa: o 90 (guarda o
-- `chat.iniciado` inteiro só com o `rxsync.chat` ligado), o 93 (o evento e a vez do chat, de minuto em minuto), o 21 (a
-- resposta, no modo "retomada"), o 22 (a fila) e o 61 (para a vez que deve parar).
-- Pode rodar de novo: sim. `ADD COLUMN IF NOT EXISTS`, `DROP CONSTRAINT IF EXISTS`, `CREATE OR REPLACE` e um `UPDATE`
-- que chega ao mesmo estado.
--   - A pessoa escreve a dúvida no chat do site, com o WhatsApp e a caixa marcada; o RXSync manda o `chat.iniciado`
--     (`dados.duvida`, até 1.000 letras). Com o `rxsync.chat` ligado, o 93 abre a vez do chat já ativa: uma vez só, até
--     1 dia, sem aviso ao Jean (o lead novo já avisa, com a dúvida, DEC-272). A outra vez aberta do site da mesma pessoa
--     para: a pessoa perguntou agora.
--   - A vez do chat sai pela `ml.chats_a_fazer`, que o 93 chama a cada minuto, a qualquer hora: fora da janela da
--     missão e do horário do contato, porque foi a pessoa que chamou (a trava 2 com a exceção do chat). O 21 escreve
--     no modo "retomada", com a dúvida num bloco de texto de terceiro; se não souber, sai a espera curta da lista fixa.
--   - A resposta não é iniciativa: não ganha a `iniciativa`, ganha a `chamada_em` (a hora do pedido), e a
--     `ml.sai_na_hora` diz sim para ela; 24 horas depois da pergunta, a fila só a tira (`chamada_velha`).
--   - A dúvida fica só no `detalhe` da vez e sai dele quando a vez acaba: depois, fica só o que a Maria respondeu.
--   - O `rxsync.chat` passa a construído e continua desligado: liga pelo comando 81, e só depois o RXSync põe o
--     `chat.iniciado` na fila de saída dele. O "parar tudo", o bloqueio, a lista do não e o touch point desligado seguram
--     tudo (travas 1, 13, 28 e 87).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. O chat na tabela da vez e a hora do pedido na mensagem.
-- ---------------------------------------------------------------------------------------------------------------
ALTER TABLE ml.retomadas DROP CONSTRAINT IF EXISTS retomadas_gatilho_check;
ALTER TABLE ml.retomadas ADD CONSTRAINT retomadas_gatilho_check CHECK (gatilho IN (
  'ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido', 'ficha.concluida', 'chat.iniciado',
  'onboarding.parado', 'teste.acabando', 'whatsapp.caiu', 'cliente.golive', 'cliente.cancelamento', 'cliente.parou',
  'cobranca.atrasada'));
COMMENT ON COLUMN ml.retomadas.gatilho IS 'O evento que abriu: a ficha iniciada, o formulário ou o mini teste (a retomada); a ficha concluída (as boas-vindas do RXSync, DEC-276); o chat do site do RXSync (a resposta à dúvida, DEC-284); o onboarding parado, o teste acabando, o WhatsApp que caiu, o go-live (o check-in), o cancelamento, o "parou de usar" ou a cobrança atrasada (os casos das clínicas, DEC-266).';
COMMENT ON COLUMN ml.retomadas.detalhe IS 'Os campos fixos do evento (DEC-266), a cidade da ficha da AVX (DEC-267) ou a dúvida do chat do site (DEC-284, até 1.000 letras, sem e-mail nem número longo), que sai daqui quando a vez acaba.';

ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS chamada_em timestamptz;
COMMENT ON COLUMN ml.mensagens.chamada_em IS 'Na resposta ao chat do site (DEC-284): quando a pessoa pediu a resposta (o ocorrido_em do chat.iniciado). Não é iniciativa: sai na hora, fora da janela; 24 horas depois da pergunta, só sai da fila (chamada_velha). Vazia no resto.';

-- ---------------------------------------------------------------------------------------------------------------
-- 2. As funções da vez, com o chat.
-- ---------------------------------------------------------------------------------------------------------------
-- 094_chat_rxsync.sql. O que é: o chat do site do RXSync, do lado da Maria, construído e desligado (seção 7.3 do plano
-- `docs/planos/maria-funcionaria.md`, seção 3.3 de `docs/fluxo/negocios.md`; DEC-284). Quem usa: o 90 (guarda o
-- `chat.iniciado` inteiro só com o `rxsync.chat` ligado), o 93 (o evento e a vez do chat, de minuto em minuto), o 21 (a
-- resposta, no modo "retomada"), o 22 (a fila) e o 61 (para a vez que deve parar).
-- Pode rodar de novo: sim. `ADD COLUMN IF NOT EXISTS`, `DROP CONSTRAINT IF EXISTS`, `CREATE OR REPLACE` e um `UPDATE`
-- que chega ao mesmo estado.
--   - A pessoa escreve a dúvida no chat do site, com o WhatsApp e a caixa marcada; o RXSync manda o `chat.iniciado`
--     (`dados.duvida`, até 1.000 letras). Com o `rxsync.chat` ligado, o 93 abre a vez do chat já ativa: uma vez só, até
--     1 dia, sem aviso ao Jean (o lead novo já avisa, com a dúvida, DEC-272). A outra vez aberta do site da mesma pessoa
--     para: a pessoa perguntou agora.
--   - A vez do chat sai pela `ml.chats_a_fazer`, que o 93 chama a cada minuto, a qualquer hora: fora da janela da
--     missão e do horário do contato, porque foi a pessoa que chamou (a trava 2 com a exceção do chat). O 21 escreve
--     no modo "retomada", com a dúvida num bloco de texto de terceiro; se não souber, sai a espera curta da lista fixa.
--   - A resposta não é iniciativa: não ganha a `iniciativa`, ganha a `chamada_em` (a hora do pedido), e a
--     `ml.sai_na_hora` diz sim para ela; 24 horas depois da pergunta, a fila só a tira (`chamada_velha`).
--   - A dúvida fica só no `detalhe` da vez e sai dele quando a vez acaba: depois, fica só o que a Maria respondeu.
--   - O `rxsync.chat` passa a construído e continua desligado: liga pelo comando 81, e só depois o RXSync põe o
--     `chat.iniciado` na fila de saída dele. O "parar tudo", o bloqueio, a lista do não e o touch point desligado seguram
--     tudo (travas 1, 13, 28 e 87).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. O chat na tabela da vez e a hora do pedido na mensagem.
-- ---------------------------------------------------------------------------------------------------------------
ALTER TABLE ml.retomadas DROP CONSTRAINT IF EXISTS retomadas_gatilho_check;
ALTER TABLE ml.retomadas ADD CONSTRAINT retomadas_gatilho_check CHECK (gatilho IN (
  'ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido', 'ficha.concluida', 'chat.iniciado',
  'onboarding.parado', 'teste.acabando', 'whatsapp.caiu', 'cliente.golive', 'cliente.cancelamento', 'cliente.parou',
  'cobranca.atrasada'));
COMMENT ON COLUMN ml.retomadas.gatilho IS 'O evento que abriu: a ficha iniciada, o formulário ou o mini teste (a retomada); a ficha concluída (as boas-vindas do RXSync, DEC-276); o chat do site do RXSync (a resposta à dúvida, DEC-284); o onboarding parado, o teste acabando, o WhatsApp que caiu, o go-live (o check-in), o cancelamento, o "parou de usar" ou a cobrança atrasada (os casos das clínicas, DEC-266).';
COMMENT ON COLUMN ml.retomadas.detalhe IS 'Os campos fixos do evento (DEC-266), a cidade da ficha da AVX (DEC-267) ou a dúvida do chat do site (DEC-284, até 1.000 letras, sem e-mail nem número longo), que sai daqui quando a vez acaba.';

ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS chamada_em timestamptz;
COMMENT ON COLUMN ml.mensagens.chamada_em IS 'Na resposta ao chat do site (DEC-284): quando a pessoa pediu a resposta (o ocorrido_em do chat.iniciado). Não é iniciativa: sai na hora, fora da janela; 24 horas depois da pergunta, só sai da fila (chamada_velha). Vazia no resto.';

-- ---------------------------------------------------------------------------------------------------------------
-- 2. As funções da vez, com o chat.
-- ---------------------------------------------------------------------------------------------------------------

-- A do 088, com o chat.
CREATE OR REPLACE FUNCTION ml.touch_point_da_retomada(p_marca text, p_gatilho text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN ml.caso_de_cliente(p_gatilho) THEN ml.api_touch_point(p_marca, p_gatilho)
              WHEN p_marca = 'avx' AND p_gatilho = 'formulario.enviado' THEN 'avx.ficha'
              -- As entradas do site do RXSync (DEC-276): o touch point de cada uma.
              WHEN p_marca = 'rxsync' AND p_gatilho IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido') THEN ml.api_touch_point(p_marca, p_gatilho)
              -- O chat do site do RXSync (DEC-284): o rxsync.chat.
              WHEN p_marca = 'rxsync' AND p_gatilho = 'chat.iniciado' THEN 'rxsync.chat'
              ELSE p_marca || '.retomada' END;
$fn$;

COMMENT ON FUNCTION ml.touch_point_da_retomada(text, text) IS 'O touch point que liga a vez: o <marca>.retomada na retomada; o avx.ficha na ficha da AVX (DEC-267); o rxsync.ficha, o rxsync.demonstracao e o rxsync.mini_teste nas entradas do RXSync (DEC-276); o rxsync.chat no chat do site (DEC-284); o do evento no caso da clínica (DEC-266, trava 87).';
REVOKE ALL ON FUNCTION ml.touch_point_da_retomada(text, text) FROM PUBLIC;

-- A do 088, com o chat.
CREATE OR REPLACE FUNCTION ml.vezes_do_caso(p_marca text, p_gatilho text)
RETURNS smallint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_marca = 'avx' AND p_gatilho = 'formulario.enviado'
              THEN (CASE WHEN ml.touch_point_ligado('avx.retomada') THEN 3 ELSE 1 END)::smallint
              -- As boas-vindas do RXSync: uma vez só (DEC-276).
              WHEN p_marca = 'rxsync' AND p_gatilho = 'ficha.concluida' THEN 1::smallint
              -- O chat do site: uma vez só, a resposta à dúvida (DEC-284); a conversa segue pelo 21, como as outras.
              WHEN p_marca = 'rxsync' AND p_gatilho = 'chat.iniciado' THEN 1::smallint
              -- As entradas do RXSync, como a ficha da AVX: a 1ª pela entrada; a 2ª e a 3ª com o rxsync.retomada.
              WHEN p_marca = 'rxsync' AND p_gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido')
              THEN (CASE WHEN ml.touch_point_ligado('rxsync.retomada') THEN 3 ELSE 1 END)::smallint
              ELSE ml.vezes_do_caso(p_gatilho) END;
$fn$;

COMMENT ON FUNCTION ml.vezes_do_caso(text, text) IS 'Quantas vezes a vez pode escrever, pela marca: na ficha da AVX, 1 (o concierge) ou 3 com o avx.retomada ligado (DEC-267); nas entradas do RXSync, 1 ou 3 com o rxsync.retomada, e 1 nas boas-vindas (DEC-276) e no chat (DEC-284); o resto, pelo gatilho.';
REVOKE ALL ON FUNCTION ml.vezes_do_caso(text, text) FROM PUBLIC;

-- A do 088, com o chat.
CREATE OR REPLACE FUNCTION ml.prazo_do_caso(p_gatilho text)
RETURNS interval
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_gatilho = 'ficha.concluida' THEN interval '2 days'
              -- O chat do site: 1 dia (DEC-284). Depois disso, a resposta não sai: o Jean já tem a dúvida pelo lead novo.
              WHEN p_gatilho = 'chat.iniciado' THEN interval '1 day'
              WHEN NOT ml.caso_de_cliente(p_gatilho) OR p_gatilho = 'onboarding.parado' THEN interval '5 days'
              WHEN p_gatilho = 'whatsapp.caiu' THEN interval '1 day'
              WHEN p_gatilho = 'cliente.golive' THEN interval '31 days'
              ELSE interval '2 days' END;
$fn$;

COMMENT ON FUNCTION ml.prazo_do_caso(text) IS 'Até quando a retomada ou o caso da clínica vale, contado do evento (DEC-260, DEC-266); as boas-vindas do RXSync, 2 dias (DEC-276); o chat do site, 1 dia (DEC-284).';
REVOKE ALL ON FUNCTION ml.prazo_do_caso(text) FROM PUBLIC;

-- A do 088, com o chat.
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
  -- O chat do site do RXSync (DEC-284): a pessoa perguntou agora. Só no RXSync e dentro do prazo (1 dia); a outra vez
  -- aberta do site (a retomada, as boas-vindas, outro chat) para, como quando a pessoa responde, e a do chat abre já,
  -- ativa, sem aviso ao Jean (o lead novo já avisou, com a dúvida, DEC-272) e sem esperar a janela.
  IF p_gatilho = 'chat.iniciado' THEN
    IF k.marca <> 'rxsync' OR v_em < now() - ml.prazo_do_caso(p_gatilho) THEN RETURN NULL; END IF;
    UPDATE ml.retomadas SET estado = 'parada', motivo = 'respondeu', acabou_em = now()
    WHERE contato_id = k.id AND estado IN ('esperando', 'ativa') AND NOT ml.caso_de_cliente(gatilho);
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado)
    VALUES (k.id, k.marca, p_gatilho, v_em, v_em, v_em, 'ativa')
    ON CONFLICT DO NOTHING
    RETURNING id INTO v_id;
    RETURN v_id;
  END IF;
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

COMMENT ON FUNCTION ml.abrir_retomada(bigint, text, timestamptz) IS 'O 93: abre a retomada do contato pelo evento do site (seção 7.6, trava 75, DEC-260); a que já está aberta vale; nunca um caso de clínica (DEC-266); as boas-vindas do RXSync em 10 minutos (DEC-276); o chat do site já, ativo, parando a outra vez aberta do site (DEC-284).';
REVOKE ALL ON FUNCTION ml.abrir_retomada(bigint, text, timestamptz) FROM PUBLIC;

-- A do 088, com o chat.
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
  IF e.tipo IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido', 'chat.iniciado') AND ml.touch_point_ligado(ml.touch_point_da_retomada(e.marca, e.tipo)) THEN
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

COMMENT ON FUNCTION ml.api_evento_da_pessoa(ml.api_eventos) IS 'Workflow 93: a pessoa que deixou o telefone no site entra no contato da marca (o mesmo número é a mesma pessoa, trava 73) ou na missão permanente, com a origem; com o touch point da vez ligado (o avx.ficha no formulário da AVX, DEC-267; o da entrada no RXSync, DEC-276; o rxsync.chat no chat, com a dúvida, DEC-284), abre a vez; a ficha concluída para a retomada (DEC-260) e, com o rxsync.ficha ligado, abre as boas-vindas (DEC-276).';
REVOKE ALL ON FUNCTION ml.api_evento_da_pessoa(ml.api_eventos) FROM PUBLIC;

-- A do 087, com o chat.
CREATE OR REPLACE FUNCTION ml.api_trabalhar_eventos()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.api_eventos; v_motivo text; v_feitos integer := 0; v_jean integer := 0; v_apagados integer;
  v_avisos jsonb := '[]'; v_pedido bigint; v_pedidas integer;
BEGIN
  FOR e IN SELECT * FROM ml.api_eventos WHERE estado = 'a_trabalhar' ORDER BY id LIMIT 50 FOR UPDATE SKIP LOCKED LOOP
    IF e.tipo = 'pessoa.esquecer' THEN
      v_motivo := ml.api_esquecer_pessoa(e.marca, e.ref_externa, e.telefone_hmac);
    ELSIF e.marca = 'teste' THEN
      v_motivo := 'registrado';
    -- O chat do site do RXSync entra pelo mesmo caminho da pessoa (DEC-284).
    ELSIF e.tipo IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido', 'chat.iniciado') THEN
      v_motivo := ml.api_evento_da_pessoa(e);
    ELSIF ml.caso_de_cliente(e.tipo) OR e.tipo = 'whatsapp.voltou' THEN
      v_motivo := ml.api_evento_do_cliente(e);
    ELSIF e.tipo = 'orcamento.pedido' THEN
      v_pedido := ml.api_evento_do_orcamento(e);
      v_motivo := CASE WHEN v_pedido IS NOT NULL THEN 'pedido_guardado'
        WHEN e.marca <> 'avx' OR NOT ml.touch_point_ligado('avx.orcamento_fornecedores') THEN 'desligado' ELSE 'sem_itens' END;
      IF v_pedido IS NOT NULL THEN
        v_avisos := v_avisos || jsonb_build_object('evento', 'orcamento_pedido', 'detalhe', (SELECT jsonb_build_object('marca', m.nome,
          'pedido_id', p.id, 'itens', jsonb_array_length(p.itens)) FROM ml.pedidos_de_orcamento p JOIN ml.marcas m ON m.marca = p.marca WHERE p.id = v_pedido)::text);
      END IF;
    ELSIF e.tipo = 'mensagem.pedido' THEN
      -- A mensagem que o negócio pede (DEC-274): só o nome de um modelo do arquivo oficial, a quem já conversa com ela.
      v_motivo := ml.api_mensagem_pedida(e);
    ELSE
      v_motivo := 'sem_trabalho_construido';
    END IF;
    UPDATE ml.api_eventos SET estado = CASE WHEN v_motivo = 'esquecer_recusado' THEN 'precisa_do_jean' ELSE 'trabalhado' END,
      motivo = v_motivo, trabalhado_em = now(), corpo = NULL,
      -- O esquecer recusado guarda quem é, para o Jean refazer; o resto perde o que identifica a pessoa.
      ref_externa = CASE WHEN v_motivo = 'esquecer_recusado' THEN e.ref_externa END,
      telefone_hmac = CASE WHEN v_motivo = 'esquecer_recusado' THEN e.telefone_hmac END
    WHERE id = e.id;
    IF v_motivo = 'esquecer_recusado' THEN v_jean := v_jean + 1; ELSE v_feitos := v_feitos + 1; END IF;
  END LOOP;
  -- As mensagens pedidas que podem sair agora vão à fila (DEC-274); um erro aqui não desfaz os eventos da rodada.
  BEGIN
    v_pedidas := ml.mensagens_pedidas_a_enfileirar();
  EXCEPTION WHEN others THEN
    RAISE WARNING 'mensagens pedidas não enfileiradas: %', SQLSTATE;
    v_pedidas := NULL;
  END;
  DELETE FROM ml.api_eventos WHERE recebido_em < now() - interval '30 days';
  GET DIAGNOSTICS v_apagados = ROW_COUNT;
  -- Depois da contagem: o apagados conta só os eventos.
  DELETE FROM ml.pedidos_de_orcamento WHERE recebido_em < now() - interval '30 days';
  RETURN jsonb_build_object('trabalhados', v_feitos, 'precisa_do_jean', v_jean, 'apagados', v_apagados, 'avisos', v_avisos,
    'mensagens_pedidas', v_pedidas);
END
$fn$;

COMMENT ON FUNCTION ml.api_trabalhar_eventos() IS 'Workflow 93: trabalha os eventos guardados inteiros: o pessoa.esquecer; com o <marca>.retomada ligado, a ficha, o formulário e o mini teste (ml.api_evento_da_pessoa, DEC-260); com o rxsync.chat ligado, o chat do site (DEC-284); e os eventos das clínicas clientes do RXSync (ml.api_evento_do_cliente, DEC-266); o pedido de orçamento da AVX, guardado e avisado ao Jean pelo 93 (DEC-267); a mensagem pedida, guardada e posta na fila na janela (DEC-274); tira o corpo no fim e apaga o evento com mais de 30 dias (DEC-256).';
REVOKE ALL ON FUNCTION ml.api_trabalhar_eventos() FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. A resposta ao chat sai na hora (a trava 2 com a exceção do chat).
-- ---------------------------------------------------------------------------------------------------------------

-- A do 010, com a resposta ao chat do site: a pessoa pediu a resposta no WhatsApp, e a hora do pedido fica gravada
-- (DEC-284). Ela sai como a resposta a quem escreveu; a que passou de 24 horas da pergunta, a ml.fila_para_enviar só
-- tira da fila (chamada_velha), sem esperar a janela para isso.
CREATE OR REPLACE FUNCTION ml.sai_na_hora(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.e_resposta(p_mensagem)
      OR EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id
                 WHERE m.id = p_mensagem AND l.tipo IN ('recado', 'agradecimento'))
      OR EXISTS (SELECT 1 FROM ml.mensagens m
                 WHERE m.id = p_mensagem AND m.direcao = 'saida' AND m.lote_id IS NULL AND m.iniciativa IS NULL
                   AND m.chamada_em IS NOT NULL);
$fn$;
COMMENT ON FUNCTION ml.sai_na_hora(bigint) IS 'A mensagem sai sem esperar a janela: a resposta a quem escreveu e a ordem do Jean, o recado e o agradecimento (DEC-093, DEC-097); a resposta ao chat do site, que a fila tira 24 horas depois da pergunta (DEC-284).';
REVOKE ALL ON FUNCTION ml.sai_na_hora(bigint) FROM PUBLIC;

-- Marca a resposta ao chat e as partes dela com a hora do pedido, logo depois de ir à fila (como a ml.marcar_iniciativa).
CREATE OR REPLACE FUNCTION ml.marcar_chamada(p_mensagem bigint, p_em timestamptz)
RETURNS void
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  UPDATE ml.mensagens SET chamada_em = LEAST(p_em, now())
  WHERE p_mensagem IS NOT NULL AND p_em IS NOT NULL AND (id = p_mensagem OR parte_de = p_mensagem);
$fn$;
COMMENT ON FUNCTION ml.marcar_chamada(bigint, timestamptz) IS 'Marca a resposta ao chat do site e as partes dela com a hora do pedido (DEC-284): não é iniciativa.';
REVOKE ALL ON FUNCTION ml.marcar_chamada(bigint, timestamptz) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. A gravação da vez, com o estado que a IA marcou.
-- ---------------------------------------------------------------------------------------------------------------

-- A do 089, com o estado da IA (o 21 passa a mandar) e o chat do site (DEC-284): a dúvida sai do detalhe, a vez
-- acabou; se ela não sabe ("precisa_do_jean"), vai a espera curta da lista fixa no lugar do texto da IA (uma por dia);
-- a resposta não é iniciativa e leva a hora do pedido. O resto, como antes.
CREATE OR REPLACE FUNCTION ml.gravar_retomada(p_retomada bigint, p_texto text, p_estado text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; v_texto text := NULLIF(btrim(COALESCE(p_texto, '')), ''); v_fila bigint; v_chat boolean;
BEGIN
  SELECT * INTO r FROM ml.retomadas WHERE id = p_retomada FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale'); END IF;
  v_chat := r.gatilho = 'chat.iniciado';
  -- A vez do chat acabou aqui, valendo ou não: a dúvida sai (fica só o que ela respondeu na conversa).
  IF v_chat AND r.detalhe ? 'duvida' THEN UPDATE ml.retomadas SET detalhe = detalhe - 'duvida' WHERE id = r.id; END IF;
  IF NOT ml.retomada_vale(p_retomada) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale'); END IF;
  IF v_chat AND lower(btrim(COALESCE(p_estado, ''))) = 'precisa_do_jean' THEN
    v_texto := NULLIF(ml.espera_curta(r.contato_id), '');
  END IF;
  IF length(v_texto) > 1500 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_longa'); END IF;
  IF v_texto IS NULL THEN RETURN jsonb_build_object('ok', true, 'na_fila', NULL); END IF;
  v_fila := ml.enfileirar_resposta(r.contato_id, v_texto, 'texto');
  IF v_chat THEN
    PERFORM ml.marcar_chamada(v_fila, r.evento_em);
  ELSE
    PERFORM ml.marcar_iniciativa(v_fila, 'retomada');
  END IF;
  RETURN jsonb_build_object('ok', true, 'na_fila', v_fila, 'missao_id', (SELECT k.missao_id FROM ml.contatos k WHERE k.id = r.contato_id));
END
$fn$;
COMMENT ON FUNCTION ml.gravar_retomada(bigint, text, text) IS 'Workflow 21, no modo "retomada": o contato na fila, que sai pelas travas de sempre; vazio conta como feito (DEC-260); a mensagem vai marcada como iniciativa (DEC-277), menos a resposta ao chat do site, que leva a hora do pedido, tira a dúvida do detalhe e, quando ela não sabe, é a espera curta (DEC-284).';
REVOKE ALL ON FUNCTION ml.gravar_retomada(bigint, text, text) FROM PUBLIC;

-- A de antes, sem o estado: chama a nova.
CREATE OR REPLACE FUNCTION ml.gravar_retomada(p_retomada bigint, p_texto text)
RETURNS jsonb
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.gravar_retomada(p_retomada, p_texto, NULL);
$fn$;
COMMENT ON FUNCTION ml.gravar_retomada(bigint, text) IS 'A ml.gravar_retomada sem o estado da IA (DEC-260, DEC-277): chama a de três argumentos (DEC-284).';
REVOKE ALL ON FUNCTION ml.gravar_retomada(bigint, text) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. A vez do chat, de minuto em minuto.
-- ---------------------------------------------------------------------------------------------------------------

-- O 93, a cada minuto (DEC-284): a vez do chat que pode sair agora, a qualquer hora (a pessoa chamou), com o rxsync.chat
-- ligado, o contato ativo, livre e sem pausa, a missão em andamento, nada dele na fila, sem bloqueio, sem a lista do
-- não e sem resposta da pessoa no WhatsApp depois do chat (aí a conversa já segue pelo 21). A vez conta aqui: uma só.
-- Antes, a dúvida sai do detalhe da vez que já não vale (parada, ou acabada há mais de 2 horas).
CREATE OR REPLACE FUNCTION ml.chats_a_fazer(p_limite integer)
RETURNS TABLE (retomada_id bigint, missao_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral;
BEGIN
  UPDATE ml.retomadas r SET detalhe = r.detalhe - 'duvida'
  WHERE r.gatilho = 'chat.iniciado' AND r.detalhe ? 'duvida'
    AND (r.estado = 'parada' OR (r.estado = 'fim' AND (r.motivo IS DISTINCT FROM 'tres_contatos' OR r.acabou_em < now() - interval '2 hours')));
  -- Com o "parar tudo" ou o número fora, nada (travas 12 e 13).
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  RETURN QUERY
  WITH c AS (
    SELECT r.id FROM ml.retomadas r
      JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE r.gatilho = 'chat.iniciado' AND r.estado = 'ativa' AND r.passo = 0 AND r.proximo_em <= now()
      AND now() <= r.evento_em + ml.prazo_do_caso(r.gatilho)
      AND ml.retomada_ligada(r.marca, r.gatilho)
      AND k.ativo AND k.pausado_em IS NULL AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      AND mi.estado = 'em_andamento'
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= r.evento_em)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
    ORDER BY r.proximo_em, r.id LIMIT GREATEST(COALESCE(p_limite, 5), 0) FOR UPDATE OF r SKIP LOCKED
  ), u AS (
    UPDATE ml.retomadas r SET passo = 1, ultima_vez_em = now(), estado = 'fim', motivo = 'tres_contatos', acabou_em = now()
    FROM c WHERE r.id = c.id
    RETURNING r.id, r.contato_id
  )
  SELECT u.id, k.missao_id FROM u JOIN ml.contatos k ON k.id = u.contato_id ORDER BY u.id;
END
$fn$;
COMMENT ON FUNCTION ml.chats_a_fazer(integer) IS 'Workflow 93, a cada minuto: a vez do chat do site do RXSync que sai agora, a qualquer hora, uma por chat (DEC-284); o 21 escreve no modo "retomada". Nada com o "parar tudo", o número fora, o rxsync.chat desligado, o bloqueio, a lista do não, a pausa ou algo na fila; a dúvida da vez que já não vale sai do detalhe.';
REVOKE ALL ON FUNCTION ml.chats_a_fazer(integer) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 6. As que mudam pouco: a fila, o 61, o contexto do 21 e os totais.
-- ---------------------------------------------------------------------------------------------------------------

-- A do 089: o chat do site fica de fora das vezes daqui (ele tem a ml.chats_a_fazer) e não avisa o Jean no começo.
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
                                             'ficha.concluida', 'chat.iniciado')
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
        -- O chat do site tem a vez dele, de minuto em minuto e fora da janela (ml.chats_a_fazer, o 93, DEC-284).
        AND r.gatilho <> 'chat.iniciado'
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
        PERFORM ml.marcar_iniciativa(v_fila, 'cobranca');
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

COMMENT ON FUNCTION ml.retomadas_a_fazer(integer) IS 'Workflow 61 (DEC-267: as vezes pela marca; DEC-276: as entradas do RXSync e as boas-vindas, sem aviso, e quantas vezes no aviso; DEC-277: a cobrança marcada como iniciativa; DEC-284: o chat do site só para aqui, a vez dele é da ml.chats_a_fazer): para a retomada ou o caso que deve parar (sempre); com o touch point ligado, os avisos ao Jean e as vezes que saem agora, na janela: a retomada (até 3 em 5 dias, trava 75, DEC-260) e os casos das clínicas (seção 7.7, DEC-266), com a cobrança na fila pelo texto aprovado (trava 85).';
REVOKE ALL ON FUNCTION ml.retomadas_a_fazer(integer) FROM PUBLIC;

-- A do 088, com o chat.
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
      'cliente', ml.caso_de_cliente(r.gatilho), 'detalhe', r.detalhe - 'duvida',
      'concierge', r.marca = 'avx' AND r.gatilho = 'formulario.enviado',
      -- As entradas do site do RXSync e as boas-vindas (DEC-276).
      'entrada', r.marca = 'rxsync' AND r.gatilho IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido'),
      -- O chat do site do RXSync (DEC-284): a dúvida (texto de terceiro, que o 21 põe no bloco marcado) e o atraso (a
      -- resposta sai mais de 10 minutos depois de a pessoa perguntar: a fila do RXSync tenta até 7 dias).
      'chat', r.gatilho = 'chat.iniciado',
      'duvida', CASE WHEN r.gatilho = 'chat.iniciado' THEN COALESCE(r.detalhe->>'duvida', '') END,
      'atrasado', r.gatilho = 'chat.iniciado' AND r.evento_em < now() - interval '10 minutes',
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

COMMENT ON FUNCTION ml.contexto_da_retomada(bigint) IS 'Workflow 21, no modo "retomada": o manual, o briefing, a conversa (texto de terceiro) e a vez (o número, se é a última, o gatilho e quando); no caso da clínica cliente, o manual de clientes e os campos fixos do evento; na ficha da AVX, o concierge; nas entradas do RXSync e nas boas-vindas, a entrada (DEC-276); no chat do site, a dúvida e o atraso (DEC-284); nada, se a vez já não vale (DEC-260, DEC-266, DEC-267).';
REVOKE ALL ON FUNCTION ml.contexto_da_retomada(bigint) FROM PUBLIC;

-- A do 088: o chat do site não conta como retomada.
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
      AND NOT ml.caso_de_cliente(r.gatilho) AND r.gatilho NOT IN ('ficha.concluida', 'chat.iniciado') GROUP BY 1),  -- as boas-vindas e o chat não são retomada (DEC-276, DEC-284)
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

COMMENT ON FUNCTION ml.resumo_do_dia(date) IS 'O resumo do dia (seção 7.10, DEC-262): por marca, só números (o site e onde, as abordadas, as retomadas, as reuniões, as perguntas que esperam o Jean, as seguradas, as pausadas com mensagem esperando) e as frentes que andaram; nunca texto de conversa. As boas-vindas e o chat não contam como retomada (DEC-276, DEC-284).';
REVOKE ALL ON FUNCTION ml.resumo_do_dia(date) FROM PUBLIC;

-- A do 088: o chat do site não conta como retomada.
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
      AND x.gatilho NOT IN ('ficha.concluida', 'chat.iniciado') GROUP BY 1, 2),  -- as boas-vindas e o chat não são retomada (DEC-276, DEC-284)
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

-- A do 089: a resposta ao chat do site que ficou mais de 24 horas sem sair só sai da fila (DEC-284).
CREATE OR REPLACE FUNCTION ml.fila_para_enviar(p_limite integer, p_dados_jean text[])
RETURNS TABLE (mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint,
               entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  v_velha  timestamptz;
  v_retomada timestamptz;
  m   ml.mensagens;
  k   ml.contatos;
  g   ml.estado_geral;
  r   jsonb;
  cs  jsonb;
  n   integer := 0;
  v_texto text;
  v_venda text[];
  v_frio bigint[] := '{}';
  v_parte text;
  v_sem  integer;
  h   ml.mensagens;
  v_entrada bigint;
BEGIN
  PERFORM ml.fechar_encerradas();
  -- Com o "parar tudo" ou o número fora, nada sai (travas 12 e 13): nem olha a fila.
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- Os balões de um envio acabaram de sair (DEC-271): se a pessoa escreveu no meio, a resposta a ela é escrita agora,
  -- uma vez, com a conversa inteira (o 22 chama o 21, como na resposta velha). Enquanto os balões saíam, o 21 não
  -- respondia (ml.quem_responde, "baloes_saindo").
  FOR h IN SELECT x.* FROM ml.mensagens x
           WHERE x.direcao = 'saida' AND x.lote_id IS NOT NULL AND x.parte_de IS NULL AND NOT x.retorno
             AND x.baloes_conferidos_em IS NULL AND x.estado = 'enviada' AND x.enviada_em > now() - interval '1 day'
             AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id)
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id AND p.estado = 'na_fila')
           ORDER BY x.id
           FOR UPDATE OF x SKIP LOCKED LOOP
    UPDATE ml.mensagens SET baloes_conferidos_em = now() WHERE id = h.id;
    -- A mais nova que a fixa não respondeu, também a que chegou pouco antes do primeiro balão (o 21 esperava o silêncio
    -- e parou quando os balões começaram); só se nenhuma resposta da IA veio depois dela.
    v_entrada := (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = h.contato_id AND e.direcao = 'entrada'
                    AND e.criada_em >= h.enviada_em - interval '10 minutes' AND NOT ml.tratada_pela_fixa(e.id));
    IF v_entrada IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = h.contato_id AND s.direcao = 'saida'
                         AND s.lote_id IS NULL AND s.tipo <> 'fixa' AND s.id > v_entrada AND s.estado IN ('na_fila', 'enviada')) THEN
      RETURN QUERY SELECT h.id, 'reescrever'::text, NULL::text, NULL::text, 'depois_dos_baloes'::text,
        (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = h.contato_id), h.contato_id, v_entrada;
    END IF;
  END LOOP;
  -- Fica de fora o que já se sabe que espera (o lote sem aprovação, a missão parada), para não ocupar a vez de quem
  -- pode sair. O que espera pelo horário volta para o fim da fila (tentou_em), e a vez passa (DEC-083).
  FOR m IN SELECT x.* FROM ml.mensagens x
             JOIN ml.contatos kk ON kk.id = x.contato_id
             JOIN ml.missoes mm ON mm.id = kk.missao_id
             LEFT JOIN ml.lotes ll ON ll.id = x.lote_id
           WHERE x.estado = 'na_fila' AND x.direcao = 'saida'
             AND (x.tentou_em IS NULL OR x.tentou_em < now() - interval '5 minutes')
             -- A resposta dela espera o tempo de uma pessoa (DEC-173).
             AND (x.sai_depois_de IS NULL OR x.sai_depois_de <= now())
             AND (mm.estado IN ('em_andamento', 'encerrada') OR kk.estado = 'saiu' OR NOT kk.ativo
                  OR (ll.tipo IN ('recado', 'agradecimento') AND mm.estado IN ('pausada', 'parecer_pronto')))
             AND (ll.id IS NULL OR ll.liberado OR ll.recusado)
             -- Nada do mesmo contato enquanto outra mensagem dele está sendo enviada (o "digitando..." e o envio levam
             -- até uns 25 segundos) ou espera a nova tentativa depois de uma falha (5 minutos): assim a ordem não troca
             -- (DEC-093).
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = x.contato_id AND y.id <> x.id
                               AND y.estado = 'na_fila' AND y.enviando_em > now() - interval '5 minutes')
           -- Da mais velha para a mais nova (o 22 manda uma de cada vez, nesta ordem, DEC-097); a que nunca foi olhada vem
           -- antes da que já esperou o horário, para a ordem do Jean não ficar atrás das que esperam.
           -- A parte 2 ou 3 cuja primeira já saiu vem na frente (DEC-195): ela continua uma conversa e não pode ficar
           -- atrás das aberturas que esperam o ritmo.
           -- A resposta a quem escreveu e a ordem do Jean (o que sai na hora) vêm antes da iniciativa dela (DEC-229): a
           -- abertura que espera o intervalo não ganha mais o tentou_em e, com 50 ou mais na fila, ocuparia toda a
           -- leitura da rodada.
           ORDER BY (x.parte_de IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = x.parte_de AND p.estado = 'enviada')) DESC, ml.sai_na_hora(x.id) DESC, (x.tentou_em IS NULL) DESC, x.criada_em, x.id LIMIT GREATEST(p_limite, 1) * 10
           FOR UPDATE OF x SKIP LOCKED LOOP
    EXIT WHEN n >= p_limite;
    -- Uma mensagem a frio por prospecção em cada rodada: o intervalo do ritmo vale entre elas (trava 30).
    -- A parte que continua uma mensagem não é uma a frio nova: não ocupa a vez da missão nem espera por ela.
    CONTINUE WHEN m.contato_id IS NOT NULL AND m.parte_de IS NULL AND NOT ml.sai_na_hora(m.id)
      AND (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id) = ANY (v_frio);
    r := ml.liberar_envio(m.id);
    IF NOT (r->>'liberar')::boolean THEN
      -- O intervalo do ritmo é conferido de novo a cada minuto (DEC-229): marcar a tentativa daria mais 5 minutos de
      -- espera, e as aberturas sairiam de 12 em 12 minutos no lugar de 10 em 10.
      IF r->>'motivo' IS DISTINCT FROM 'intervalo' THEN
        UPDATE ml.mensagens SET tentou_em = now() WHERE id = m.id AND estado = 'na_fila';
      END IF;
      -- A janela de hoje acabou com aberturas na fila, antes do limite do dia: o Jean é avisado, uma vez por dia (DEC-229).
      IF r->>'motivo' = 'fora_do_horario' THEN
        v_sem := ml.avisar_abertura_adiada(m.id);
        IF v_sem > 0 THEN
          RETURN QUERY SELECT m.id, 'abertura_adiada'::text, NULL::text, NULL::text, v_sem::text,
            (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id), m.contato_id, NULL::bigint;
        END IF;
      END IF;
      -- A missão acabou (encerrada, ou parada pelo ritmo) com alguém sem a primeira mensagem: o Jean é avisado, uma vez
      -- por missão (DEC-195).
      IF r->>'motivo' IN ('missao_encerrada', 'ritmo_parou') THEN
        v_sem := ml.avisar_sem_receber(m.id);
        IF v_sem > 0 THEN
          RETURN QUERY SELECT m.id, 'sem_receber'::text, NULL::text, NULL::text, v_sem::text,
            (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id), m.contato_id, NULL::bigint;
        END IF;
      END IF;
      CONTINUE;
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    n := n + 1;
    IF m.parte_de IS NULL AND NOT ml.sai_na_hora(m.id) AND (SELECT papel FROM ml.missoes WHERE id = k.missao_id) = 'prospeccao' THEN
      v_frio := v_frio || k.missao_id;
    END IF;
    -- A mensagem por iniciativa dela (a pedida, a cobrança, a vez da retomada) não é resposta (DEC-277): a de mais de 24
    -- horas só sai da fila, com as partes dela, e o 21 não é chamado. A mais nova sai como antes, também depois de uma
    -- pausa, porque não responde a nada.
    -- A resposta ao chat do site (DEC-284) também: passadas 24 horas da pergunta, ela só sai da fila (chamada_velha).
    IF (m.iniciativa IS NOT NULL AND m.criada_em < now() - interval '24 hours')
       OR (m.chamada_em IS NOT NULL AND m.chamada_em < now() - interval '24 hours') THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = CASE WHEN m.iniciativa IS NOT NULL THEN 'iniciativa_velha' ELSE 'chamada_velha' END
      WHERE (id = m.id OR parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de) AND estado = 'na_fila';
      UPDATE ml.mensagens_pedidas SET estado = 'parada', motivo = 'prazo', acabou_em = now()
      WHERE mensagem_id = COALESCE(m.parte_de, m.id) AND estado = 'na_fila';
      -- O Jean é avisado quando é a cobrança (o caso já fechou) ou a parte cuja primeira já saiu (meia mensagem).
      IF m.iniciativa = 'cobranca'
         OR (m.parte_de IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada')) THEN
        RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text,
          (CASE WHEN m.iniciativa IS NOT NULL THEN 'iniciativa_velha' ELSE 'chamada_velha' END)::text, k.missao_id, k.id, NULL::bigint;
      END IF;
      CONTINUE;
    END IF;
    -- O retorno (DEC-182) não envelhece como a resposta: o de mais de 20 horas, ou escrito antes de a missão ser retomada,
    -- só sai da fila, e o 61 escreve outro na vez seguinte.
    IF m.retorno THEN
      IF m.criada_em < GREATEST(now() - interval '20 hours', (SELECT mi.retomada_em FROM ml.missoes mi WHERE mi.id = k.missao_id)) THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'retorno_velho' WHERE (id = m.id OR parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de) AND estado = 'na_fila';
        CONTINUE;
      END IF;
    ELSE
      -- O lembrete (sem mensagem do contato antes) espera a janela, mas não depois de o contato escrever nem depois de 7 dias
      -- (DEC-145).
      IF m.lote_id IS NULL AND m.tipo = 'texto'
         AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
         AND (EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id > m.id)
              OR m.criada_em < now() - interval '7 days') THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'lembrete_velho' WHERE id = m.id;
        CONTINUE;
      END IF;
      -- Só a resposta a quem escreveu envelhece; o lembrete dela espera a janela (DEC-145). Velha é a de mais de 24
      -- horas, ou a escrita antes de a missão ser retomada de uma pausa: a conversa pode ter andado (DEC-176).
      v_retomada := (SELECT mi.retomada_em FROM ml.missoes mi WHERE mi.id = k.missao_id);
      v_velha := GREATEST(now() - interval '24 hours', v_retomada);
      -- A parte de uma resposta cuja primeira já saiu, velha só pela retomada (menos de 24 horas), sai inteira, como na
      -- DEC-173: o contato não fica com meia resposta.
      IF m.lote_id IS NULL AND m.tipo = 'texto' AND m.iniciativa IS NULL AND m.criada_em < v_velha
         AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
         AND NOT (m.parte_de IS NOT NULL AND m.criada_em >= now() - interval '24 hours'
                  AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada')) THEN
        -- Escrita antes da retomada, com uma resposta nova escrita depois dela (a retomada do 05 respondeu antes): a velha
        -- só sai da fila (DEC-176).
        IF v_retomada IS NOT NULL AND m.criada_em < v_retomada
           AND EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = m.contato_id AND y.estado = 'na_fila' AND y.direcao = 'saida'
                         AND y.lote_id IS NULL AND y.tipo = 'texto' AND y.criada_em >= v_retomada) THEN
          UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida'
          WHERE contato_id = m.contato_id AND estado = 'na_fila' AND direcao = 'saida' AND lote_id IS NULL AND tipo = 'texto'
            AND criada_em < v_retomada AND COALESCE(iniciativa, '') NOT IN ('pedida', 'cobranca')
            AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de AND p.estado = 'enviada');
          CONTINUE;
        END IF;
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha' WHERE id = m.id;
        -- As outras respostas velhas do mesmo contato saem junto: uma só volta ao 21 (DEC-145).
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
        WHERE contato_id = m.contato_id AND estado = 'na_fila' AND lote_id IS NULL AND tipo = 'texto' AND id <> m.id
          AND criada_em < v_velha AND NOT retorno AND iniciativa IS NULL
          -- menos a parte de uma resposta cuja primeira já saiu, com menos de 24 horas: essa sai inteira (DEC-176).
          AND NOT (parte_de IS NOT NULL AND criada_em >= now() - interval '24 hours'
                   AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de AND p.estado = 'enviada'));
        -- A parte 2 ou 3 de uma resposta separada (DEC-127) só sai junto: a primeira é que volta ao 21, uma vez.
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
        WHERE contato_id = m.contato_id AND estado = 'na_fila' AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
        -- A parte velha cuja primeira já saiu: não sai sozinha, e o Jean é avisado (o contato ficou com metade da resposta).
        IF m.parte_de IS NOT NULL THEN
          IF EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada') THEN
            RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, 'resposta_velha'::text, k.missao_id, k.id, NULL::bigint;
          END IF;
          CONTINUE;
        END IF;
        RETURN QUERY SELECT m.id, 'reescrever'::text, NULL::text, NULL::text, NULL::text, k.missao_id, k.id,
          (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada');
        CONTINUE;
      END IF;
    END IF;
    -- Duas mensagens seguidas só com um intervalo de pessoa entre elas (DEC-195): a parte 2 ou 3 espera a anterior sair
    -- e o tempo de escrever (sem ocupar a vez); a segunda da abertura, se a pessoa já respondeu à primeira, não sai.
    v_parte := ml.parte_pode_sair(m.id);
    IF v_parte = 'esperar' THEN n := n - 1; CONTINUE; END IF;
    IF v_parte IS NOT NULL THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = v_parte WHERE id = m.id AND estado = 'na_fila';
      CONTINUE;
    END IF;
    -- Sem dois-pontos, travessão, meia-risca, aspas angulares nem reticências (DEC-098): o texto que sai é o limpo, e
    -- é ele que fica gravado.
    v_texto := ml.limpar_sinais(m.texto);
    -- O guia de tom (DEC-127), só na resposta da IA (fora de lote, do tipo texto): o texto do Jean sai como ele aprovou.
    IF m.lote_id IS NULL AND m.tipo = 'texto' THEN v_texto := ml.limpar_tom(v_texto); END IF;
    IF COALESCE(btrim(v_texto), '') = '' THEN                                   -- só sinais: não sai mensagem vazia
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'vazia' WHERE id = m.id;
      CONTINUE;
    END IF;
    IF v_texto IS DISTINCT FROM m.texto THEN
      UPDATE ml.mensagens SET texto = v_texto WHERE id = m.id;
      m.texto := v_texto;
    END IF;
    -- O envio em balões (DEC-271): a primeira mensagem, o recado e a rodada nova com mais de uma linha saem um balão por
    -- linha; este leva a primeira, e as outras ficam na fila, como partes, cada uma depois de um intervalo de pessoa.
    IF ml.separar_abertura(m.id) THEN
      SELECT x.texto INTO m.texto FROM ml.mensagens x WHERE x.id = m.id;
    END IF;
    cs := ml.conferir_saida(m.texto, k.missao_id, p_dados_jean);
    -- A resposta separada (DEC-127) também é conferida inteira: o que a conferência pegaria na frase toda não escapa por
    -- estar partido entre duas mensagens.
    -- Só as partes que saem ou já saíram contam; a resposta fixa ("é IA?") não passa por aqui.
    IF (cs->>'ok')::boolean AND m.tipo = 'texto' AND (m.parte_de IS NOT NULL OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id)) THEN
      cs := ml.conferir_saida((SELECT string_agg(ml.limpar_sinais(p.texto), ' ' ORDER BY p.id) FROM ml.mensagens p
                                WHERE (p.id = COALESCE(m.parte_de, m.id) OR p.parte_de = COALESCE(m.parte_de, m.id))
                                  AND p.estado IN ('na_fila', 'enviada')),
                              k.missao_id, p_dados_jean);
    END IF;
    -- A conferência de venda (DEC-131, DEC-133, trava 42): na prospecção, o preço fora da tabela da RXSync, o desconto,
    -- o valor da AVX, a comissão por escrito e os claims proibidos também retêm.
    -- Os balões e as partes também aqui, juntos (DEC-271): o que a conferência pega no quarto balão retém o primeiro.
    v_venda := ml.conferir_venda(CASE WHEN m.tipo = 'texto' AND (m.parte_de IS NOT NULL OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id))
                                      THEN (SELECT string_agg(p.texto, E'\n' ORDER BY p.id) FROM ml.mensagens p
                                            WHERE (p.id = COALESCE(m.parte_de, m.id) OR p.parte_de = COALESCE(m.parte_de, m.id))
                                              AND p.estado IN ('na_fila', 'enviada'))
                                      ELSE m.texto END, k.missao_id, k.id);
    IF cardinality(v_venda) > 0 THEN
      cs := jsonb_build_object('ok', false, 'motivos', COALESCE(cs->'motivos', '[]'::jsonb) || to_jsonb(v_venda));
    END IF;
    IF NOT (cs->>'ok')::boolean THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = cs->'motivos'->>0 WHERE id = m.id;
      -- As outras partes da mesma resposta (DEC-127) não saem sem ela: ficam retidas também.
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'parte_retida'
      WHERE contato_id = m.contato_id AND estado = 'na_fila' AND id <> m.id
        AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
      RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, (cs->'motivos'->>0), k.missao_id, k.id, NULL::bigint;
      CONTINUE;
    END IF;
    UPDATE ml.mensagens SET tentativas = tentativas + 1, tentou_em = now(), enviando_em = now() WHERE id = m.id;
    RETURN QUERY SELECT m.id, 'enviar'::text, k.numero, m.texto, NULL::text, k.missao_id, k.id, NULL::bigint;
  END LOOP;
END
$fn$;

COMMENT ON FUNCTION ml.fila_para_enviar(integer, text[]) IS 'Workflow 22: o que sai agora, com as conferências; a parte 2 em diante só depois da anterior e de um intervalo de pessoa, e a mensagem de lote em balões, um por linha, com a resposta a quem escreveu no meio depois do último (DEC-271); o intervalo do ritmo conferido a cada minuto e a janela que acaba com aberturas na fila avisam o Jean (abertura_adiada, DEC-229); a missão que acabou com alguém sem a primeira mensagem avisa o Jean (sem_receber); a resposta velha volta ao 21 uma vez por contato, e o lembrete espera a janela até 7 dias (DEC-145, DEC-176, DEC-195); a resposta da IA espera o tempo de pessoa (DEC-173). O retorno velho só sai da fila (DEC-182). A mensagem por iniciativa dela, velha, só sai da fila, sem reescrever (DEC-277); a resposta ao chat do site também, 24 horas depois da pergunta (DEC-284).';
REVOKE ALL ON FUNCTION ml.fila_para_enviar(integer, text[]) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 7. O touch point: construído e desligado (trava 87). Liga pelo comando 81; depois, o RXSync manda o chat.iniciado.
-- ---------------------------------------------------------------------------------------------------------------
UPDATE ml.touch_points SET construido = true WHERE nome = 'rxsync.chat' AND NOT construido;
