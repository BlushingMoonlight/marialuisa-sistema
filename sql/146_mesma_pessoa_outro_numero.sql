-- 146_mesma_pessoa_outro_numero.sql — A mesma pessoa com outro número: o 93 procura também pelo e-mail e pelo nome com a
-- empresa, junta o número novo ao contato que já existe, sem contato novo, e a conversa segue com o histórico (DEC-356).
-- Caso de 08/12/2026: uma cliente refez o cadastro do site com outro número e virou uma pessoa nova, sem o histórico.
-- O que é:
-- - a coluna empresa_site da ml.contatos: o nome da empresa que a pessoa escreveu no site, já arrumado para comparar
--   (sai no esquecer e no apagar, com o e-mail, pelo gatilho contato_sem_email);
-- - ml.nome_para_juntar (nova): o nome arrumado para comparar (minúsculas, sem acento, sem pontuação, um espaço);
-- - ml.mesma_pessoa_outro_numero (nova): sem o mesmo número, o contato de uma conversa aberta da marca com o mesmo
--   e-mail e o mesmo nome, ou com o mesmo nome (de duas palavras ou mais) e a mesma empresa (o e-mail sozinho não basta); só quando a resposta é uma só (dois
--   contatos diferentes pelo nome e empresa: não junta); quem saiu, está na lista do Jean ou foi esquecido nunca junta;
-- - ml.api_evento_da_pessoa (sobre a do sql/124): o mesmo texto; sem o contato pelo número e sem conversa dos últimos 7
--   dias, chama a de cima e, achando, troca o número do contato pelo novo (o LID antigo sai), sem contato novo; e grava
--   o e-mail nas duas marcas (antes, só na AVX) e o nome da empresa; a pessoa do CRM passa ao número novo, para o
--   "esquecer" e o "pare" a levarem junto;
-- - ml.contato_sem_email (sobre a do sql/124): a empresa_site sai junto com o e-mail.
-- Quem usa: o 93 (a ml.api_evento_da_pessoa).
-- Apaga dado: não.
-- Pode rodar de novo: sim (IF NOT EXISTS, CREATE OR REPLACE).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS empresa_site text CHECK (length(empresa_site) BETWEEN 1 AND 200);
COMMENT ON COLUMN ml.contatos.empresa_site IS 'O nome da empresa que a pessoa escreveu no site, arrumado para comparar (ml.nome_para_juntar): com o nome, acha a mesma pessoa que voltou com outro número (DEC-356); sai no esquecer e no apagar.';
COMMENT ON COLUMN ml.contatos.email IS 'O e-mail, em minúsculas, dos contatos do site (a AVX desde a DEC-331; o RXSync desde a DEC-356): junta a mesma pessoa, também com outro número, e guarda quem só deixou o e-mail; sai no esquecer e no apagar.';

CREATE OR REPLACE FUNCTION ml.nome_para_juntar(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT NULLIF(left(btrim(regexp_replace(regexp_replace(
           translate(lower(COALESCE(p_texto, '')), 'áàâãäéèêëíìîïóòôõöúùûüçñ', 'aaaaaeeeeiiiiooooouuuucn'),
           '[^a-z0-9 ]', ' ', 'g'), '\s+', ' ', 'g')), 200), '');
$fn$;
COMMENT ON FUNCTION ml.nome_para_juntar(text) IS 'O nome (da pessoa ou da empresa) arrumado para comparar: minúsculas, sem acento, sem pontuação, com um espaço só (DEC-356).';
REVOKE ALL ON FUNCTION ml.nome_para_juntar(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.mesma_pessoa_outro_numero(p_marca text, p_corpo jsonb, p_tel_hmac text)
RETURNS bigint
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_email text := ml.email_do_evento(p_corpo);
  v_nome  text := ml.nome_para_juntar(p_corpo->'pessoa'->>'nome');
  v_emp   text := ml.nome_para_juntar(CASE WHEN jsonb_typeof(p_corpo->'empresa') = 'object' THEN p_corpo->'empresa'->>'nome' END);
  v_ids   bigint[];
BEGIN
  -- O nome sozinho não basta: precisa de duas palavras ou mais e da empresa.
  IF v_nome IS NOT NULL AND (v_nome !~ ' ' OR v_emp IS NULL) THEN v_nome := NULL; END IF;
  IF v_email IS NULL AND v_nome IS NULL THEN RETURN NULL; END IF;
  IF ml.nome_para_juntar(p_corpo->'pessoa'->>'nome') IS NULL THEN RETURN NULL; END IF;
  -- Os contatos de uma conversa aberta da marca (como a busca pelo número da ml.api_evento_da_pessoa), com outro número.
  SELECT array_agg(x.id ORDER BY (v_email IS NOT NULL AND x.email = v_email) DESC, (mi.estado = 'em_andamento') DESC, x.ativo DESC, x.id DESC)
  INTO v_ids
  FROM ml.contatos x JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE (x.marca = p_marca OR mi.negocio = p_marca OR x.negocio_interesse = p_marca)
    AND x.numero_hmac IS DISTINCT FROM p_tel_hmac AND x.numero IS NOT NULL
    AND x.esquecido_em IS NULL AND x.apagado_em IS NULL AND x.estado <> 'saiu'
    AND (mi.estado = 'em_andamento' OR (NOT mi.permanente AND mi.estado IN ('aguardando', 'pausada', 'parecer_pronto')))
    -- O e-mail sozinho não basta (o e-mail da recepção é de várias pessoas): o e-mail com o mesmo nome, ou o nome com a
    -- mesma empresa.
    AND ((v_email IS NOT NULL AND x.email = v_email AND ml.nome_para_juntar(x.nome) = ml.nome_para_juntar(p_corpo->'pessoa'->>'nome'))
         OR (v_nome IS NOT NULL AND ml.nome_para_juntar(x.nome) = v_nome AND x.empresa_site = v_emp))
    -- O número antigo que pediu para sair, que está na lista do Jean ou que foi esquecido nunca junta (trava 1).
    AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = x.numero_hmac)
    AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n2 WHERE n2.numero_hmac = x.numero_hmac)
    AND NOT EXISTS (SELECT 1 FROM ml.esquecidos q WHERE q.numero_hmac = x.numero_hmac AND q.marca IN ('todas', p_marca));
  IF v_ids IS NULL THEN RETURN NULL; END IF;
  -- Só quando a pessoa achada é uma só (o mesmo número antigo).
  IF (SELECT count(DISTINCT x.numero_hmac) FROM ml.contatos x WHERE x.id = ANY (v_ids)) > 1 THEN RETURN NULL; END IF;
  RETURN v_ids[1];
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_outro_numero(text, jsonb, text) IS 'Workflow 93: a mesma pessoa que voltou ao site com outro número: o contato de uma conversa aberta da marca com o mesmo e-mail e o mesmo nome, ou com o mesmo nome (duas palavras ou mais) e a mesma empresa, só quando é um só; nunca quem saiu, está na lista do Jean ou foi esquecido (DEC-356).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_outro_numero(text, jsonb, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.contato_sem_email()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.esquecido_em IS NOT NULL OR NEW.apagado_em IS NOT NULL THEN NEW.email := NULL; NEW.empresa_site := NULL; END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.contato_sem_email() IS 'O e-mail e a empresa do site saem com o número: o contato esquecido ou apagado fica sem eles (DEC-331, DEC-356).';
REVOKE ALL ON FUNCTION ml.contato_sem_email() FROM PUBLIC;
DROP TRIGGER IF EXISTS contato_sem_email ON ml.contatos;
CREATE TRIGGER contato_sem_email BEFORE UPDATE OF esquecido_em, apagado_em, email, empresa_site ON ml.contatos
  FOR EACH ROW EXECUTE FUNCTION ml.contato_sem_email();

-- A ml.api_evento_da_pessoa do sql/124, com a mesma pessoa de outro número.
CREATE OR REPLACE FUNCTION ml.api_evento_da_pessoa(e ml.api_eventos)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; v_missao bigint; v_papel smallint; v_tel text; v_num text; v_nome text; v_cons boolean; v_versao text;
  v_base text; v_marca_nome text; v_pedido boolean; n integer; v_utm text; v_quando timestamptz; v_retomada bigint;
  v_ja boolean := false; v_achou boolean; v_outro bigint; v_antigo text; v_pessoa bigint;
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
  -- A mesma pessoa com outro número (DEC-356): sem o número, procura pelo e-mail e pelo nome com a empresa,
  -- numa conversa aberta da marca; achou uma só, o número novo entra no contato que já existe, sem contato novo, e a
  -- conversa segue com o histórico de antes.
  IF NOT v_achou AND NOT v_ja THEN
    v_outro := ml.mesma_pessoa_outro_numero(e.marca, e.corpo, e.telefone_hmac);
    IF v_outro IS NOT NULL THEN
      SELECT x.numero_hmac, x.pessoa_id INTO v_antigo, v_pessoa FROM ml.contatos x WHERE x.id = v_outro;
      UPDATE ml.contatos SET numero = v_num, numero_hmac = e.telefone_hmac, lid_hmac = NULL,
        ativo = ativo AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = e.telefone_hmac AND x.ativo AND x.id <> v_outro)
      WHERE id = v_outro RETURNING * INTO k;
      -- A pessoa do CRM segue o número novo (o padrão da importação do sql/124): o "esquecer" e o "pare", que acham a
      -- pessoa pelo número do contato, levam a ficha dela junto.
      IF EXISTS (SELECT 1 FROM ml.pessoas p WHERE p.numero_hmac = e.telefone_hmac) THEN
        UPDATE ml.contatos SET pessoa_id = (SELECT p.id FROM ml.pessoas p WHERE p.numero_hmac = e.telefone_hmac) WHERE id = k.id;
        DELETE FROM ml.pessoas p WHERE p.numero_hmac = v_antigo AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.pessoa_id = p.id);
      ELSIF v_pessoa IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.pessoa_id = v_pessoa AND x.id <> k.id) THEN
        UPDATE ml.pessoas SET numero_hmac = e.telefone_hmac, lid_hmac = NULL WHERE id = v_pessoa;
      ELSIF v_pessoa IS NOT NULL THEN
        -- O número antigo segue noutro contato (outra marca): a pessoa antiga fica com ele, e este ganha uma do número novo.
        INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal)
        SELECT e.telefone_hmac, p.nome, p.tipo, p.origem, p.origem_detalhe, p.base_legal FROM ml.pessoas p WHERE p.id = v_pessoa
        RETURNING id INTO v_pessoa;
        UPDATE ml.contatos SET pessoa_id = v_pessoa WHERE id = k.id;
      END IF;
      SELECT * INTO k FROM ml.contatos WHERE id = k.id;
      v_achou := true;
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
  -- O e-mail da ficha da AVX fica no contato (DEC-331): é por ele, e pelo telefone, que a importação dos contatos
  -- antigos junta a mesma pessoa.
  -- Desde a DEC-356, nas duas marcas, com o nome da empresa que a pessoa escreveu: é por eles que a mesma pessoa com
  -- outro número é achada.
  UPDATE ml.contatos SET email = COALESCE(email, ml.email_do_evento(e.corpo)),
    empresa_site = COALESCE(NULLIF(ml.nome_para_juntar(e.corpo->'empresa'->>'nome'), ''), empresa_site)
  WHERE id = k.id;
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
  -- A ficha do site da AVX (DEC-331, trava 108) é um pedido da própria pessoa: a vez dela é a resposta, como a do chat.
  IF k.so_responder AND e.tipo <> 'chat.iniciado' AND NOT (e.marca = 'avx' AND e.tipo = 'formulario.enviado' AND v_pedido) THEN
    RETURN 'pessoa_registrada';
  END IF;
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
        -- O pedido pela ficha do site (DEC-331): a vez é a resposta a ele, uma vez só (a ml.gravar_retomada).
        UPDATE ml.retomadas SET detalhe = jsonb_strip_nulls(jsonb_build_object('cidade',
          NULLIF(btrim(left(regexp_replace(ml.frase_limpa(e.corpo->'pessoa'->>'cidade', 80), '[^[:alpha:] .()/-]', '', 'g'), 60)), ''),
          'pedido', CASE WHEN v_pedido THEN true END))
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
COMMENT ON FUNCTION ml.api_evento_da_pessoa(ml.api_eventos) IS 'Workflow 93: a pessoa que deixou o telefone no site entra no contato da marca (o mesmo número é a mesma pessoa, trava 73; com outro número, o mesmo e-mail ou o mesmo nome com a mesma empresa numa conversa aberta da marca também, e o número novo entra no contato, DEC-356) ou na missão permanente, com a origem; com o touch point da vez ligado (o avx.ficha no formulário da AVX, DEC-267; o da entrada no RXSync, DEC-276; o rxsync.chat no chat, com a dúvida, DEC-284), abre a vez; o pedido do titular (o chat sem a caixa) grava a base legal do art. 7º, V, e o contato novo só recebe a resposta (DEC-312, trava 95); a ficha concluída para a retomada (DEC-260) e, com o rxsync.ficha ligado, abre as boas-vindas (DEC-276); o evento com mais de 72 horas e o de quem já conversa com ela na marca (a missão do Jean com o negócio da marca conta) só juntam a origem ao contato (DEC-315, trava 97); a ficha do site da AVX, um pedido da própria pessoa, abre a vez dela, que é a resposta, uma vez só (DEC-331, trava 108).';
REVOKE ALL ON FUNCTION ml.api_evento_da_pessoa(ml.api_eventos) FROM PUBLIC;
