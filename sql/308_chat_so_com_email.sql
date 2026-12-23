-- 308_chat_so_com_email.sql — Quem deixa só o e-mail no site da AVX não se perde: o Jean recebe o aviso com o endereço, o contato fica
-- guardado e o que a pessoa pede vale (DEC-561, travas 91, 136 e 147).
-- Quem usa: o 98 (a ml.chat_site_contato), a porta dos eventos (a ml.anotar_lead_do_evento, também da ficha do 95), o motor (a
-- ml.api_evento_da_pessoa e a ml.chat_site_ligar) e o 93 (a ml.leads_para_avisar e a ml.chat_site_avisos).
-- Pode rodar de novo: sim.
-- Apaga dado: não ao ser aplicado. No uso, o e-mail sai da fila do aviso quando o 30 avisa, e o contato só com o e-mail sai quando a
-- mesma conversa traz o telefone (o que era dele passa ao do telefone).
-- O que é:
--   1. ml.leads_novos.email: o endereço no aviso do lead novo, só até o aviso sair.
--   2. ml.avx_contato_so_email: o contato da AVX sem número, como o da importação (sql/124). Nada sai para ele por WhatsApp.
--   3. ml.chat_site_conversas.so_email e criou_contato: o telefone deixado depois, na mesma conversa, entra, e junta só o contato que
--      nasceu nela.
--   4. A conversa se liga ao contato do e-mail: o pedido para não ser chamada e o pedido sobre os dados seguram e avisam, e ela segue o
--      prazo de sempre (6 meses), e não 24 horas.
-- Funções recriadas a partir da última versão: api_evento_da_pessoa (146), anotar_lead_do_evento e leads_para_avisar (as do banco),
-- chat_site_contato (218), chat_site_ligar e chat_site_avisos (301).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O e-mail na fila do aviso, só até o aviso sair ----------
ALTER TABLE ml.leads_novos ADD COLUMN IF NOT EXISTS email text CHECK (length(email) <= 160);
COMMENT ON COLUMN ml.leads_novos.email IS 'O e-mail de quem não deixou telefone no site da AVX, para o aviso ao Jean (DEC-561, trava 91); sai quando o lead conta como avisado.';
CREATE OR REPLACE FUNCTION ml.lead_avisado_sem_email()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.avisado_em IS NOT NULL THEN NEW.email := NULL; END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.lead_avisado_sem_email() IS 'O e-mail sai da fila do aviso junto com os outros dados da pessoa, por qualquer caminho que marque o lead como avisado (DEC-561, trava 91).';
REVOKE ALL ON FUNCTION ml.lead_avisado_sem_email() FROM PUBLIC;
DROP TRIGGER IF EXISTS lead_avisado_sem_email ON ml.leads_novos;
CREATE TRIGGER lead_avisado_sem_email BEFORE INSERT OR UPDATE ON ml.leads_novos FOR EACH ROW EXECUTE FUNCTION ml.lead_avisado_sem_email();

ALTER TABLE ml.chat_site_conversas ADD COLUMN IF NOT EXISTS so_email boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ml.chat_site_conversas.so_email IS 'O contato desta conversa é só o e-mail: o telefone deixado depois ainda entra, uma vez (DEC-561, trava 136).';

ALTER TABLE ml.chat_site_conversas ADD COLUMN IF NOT EXISTS criou_contato boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ml.chat_site_conversas.criou_contato IS 'Foi o contato deixado nesta conversa que criou o contato ligado a ela: só esse pode passar ao do telefone deixado depois (DEC-561, trava 147).';

-- ---------- 2. O contato só com o e-mail ----------
CREATE OR REPLACE FUNCTION ml.avx_contato_so_email(e ml.api_eventos)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_email text := ml.email_do_evento(e.corpo); v_h text; v_pedido boolean; v_versao text; v_base text; v_utm text; v_nome text;
BEGIN
  v_h := ml.marca_do_email(v_email);
  IF v_h IS NULL THEN RETURN 'sem_telefone'; END IF;
  -- As mesmas portas do telefone: quem saiu e a lista do Jean.
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = v_h)
     OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = v_h AND x.estado = 'saiu') THEN RETURN 'saiu'; END IF;
  IF EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = v_h) THEN RETURN 'nao_responder'; END IF;
  v_pedido := COALESCE(jsonb_typeof(e.corpo->'consentimento') = 'object' AND e.corpo->'consentimento'->>'base_legal' = 'pedido_do_titular', false);
  v_versao := substring(e.corpo->'consentimento'->>'texto_versao' from '^[A-Za-z0-9_.-]{1,30}$');
  v_base := CASE WHEN v_pedido THEN 'pedido do titular (art. 7º, V): procedimentos preliminares a contrato; pediu a resposta pelo site da AVX'
                 ELSE 'legítimo interesse: deixou o e-mail no site da AVX para ser atendido (DEC-561)' END || COALESCE(' (texto ' || v_versao || ')', '');
  -- O mesmo e-mail volta ao mesmo contato. O contato com telefone e o mesmo e-mail não junta: qualquer um digita o e-mail de outra pessoa.
  PERFORM pg_advisory_xact_lock(hashtextextended('avx_so_email:' || v_h, 0));
  SELECT x.* INTO k FROM ml.contatos x JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE x.numero_hmac = v_h AND x.marca = 'avx' AND x.esquecido_em IS NULL AND x.apagado_em IS NULL AND mi.estado = 'em_andamento'
  ORDER BY x.id DESC LIMIT 1 FOR UPDATE OF x;
  IF NOT FOUND THEN
    v_nome := COALESCE(ml.frase_limpa(e.corpo->'pessoa'->>'nome', 200), '');
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, email, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio, so_responder)
    VALUES (ml.missao_permanente('avx'), 'pessoa', left(v_nome, 200), NULL, v_h, v_email, 'site',
            'O site da AVX, pelo evento formulario.enviado de ' || to_char(e.recebido_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY') || ', só com o e-mail',
            v_base, 'a_contatar', false, 'avx', 3, true)
    RETURNING * INTO k;
  END IF;
  v_utm := NULLIF(concat_ws(' ', e.corpo->'origem'->>'utm_source', e.corpo->'origem'->>'utm_medium', e.corpo->'origem'->>'utm_campaign'), '');
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, pagina, utm, consentimento, texto_versao, base_legal)
  VALUES (k.id, 'avx', e.tipo, substring(lower(e.corpo->'origem'->>'canal') from '^[a-z0-9_-]{1,30}$'),
          left(regexp_replace(COALESCE(e.corpo->'origem'->>'pagina', ''), '[^A-Za-z0-9/._-]', '', 'g'), 120),
          left(regexp_replace(v_utm, '[^A-Za-z0-9 ._-]', '', 'g'), 200), false, v_versao, left(v_base, 300));
  -- Sem número, nenhuma vez abre: nada sai por WhatsApp.
  RETURN 'so_email';
END
$fn$;
COMMENT ON FUNCTION ml.avx_contato_so_email(ml.api_eventos) IS 'O motor (DEC-561, trava 136): o formulario.enviado da AVX só com o e-mail vira o contato sem número, parado e só para responder, com a origem; o mesmo e-mail volta ao mesmo contato, e nunca junta sozinho com um contato que tem telefone.';
REVOKE ALL ON FUNCTION ml.avx_contato_so_email(ml.api_eventos) FROM PUBLIC;

-- O p_criou vem da conversa, lido antes de ela trocar de contato: o contato do e-mail nasceu nela.
CREATE OR REPLACE FUNCTION ml.avx_juntar_so_email(p_email bigint, p_telefone bigint, p_criou boolean)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE a ml.contatos; v_pessoa bigint;
BEGIN
  SELECT * INTO a FROM ml.contatos WHERE id = p_email AND marca = 'avx' AND numero IS NULL AND numero_hmac = ml.marca_do_email(email) FOR UPDATE;
  -- Só o contato que nasceu nesta conversa e nunca teve outra entrada. Quem já era contato pela ficha, pela importação ou por outra
  -- conversa fica como está, e também o que tem mensagem ou uma ficha do CRM mais antiga que ele: quem digitou o e-mail pode ser outra pessoa.
  IF NOT FOUND OR NOT COALESCE(p_criou, false) OR (SELECT count(*) FROM ml.origens_do_contato o WHERE o.contato_id = a.id) <> 1
     OR EXISTS (SELECT 1 FROM ml.pessoas p WHERE p.id = a.pessoa_id AND p.criada_em < (SELECT min(o.em) FROM ml.origens_do_contato o WHERE o.contato_id = a.id))
     OR a.esquecido_em IS NOT NULL OR a.apagado_em IS NOT NULL
     OR EXISTS (SELECT 1 FROM ml.chat_site_conversas c WHERE c.contato_id = a.id)
     OR EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = a.id) OR EXISTS (SELECT 1 FROM ml.recados r WHERE r.contato_id = a.id)
     OR EXISTS (SELECT 1 FROM ml.campos_extraidos x WHERE x.contato_id = a.id) THEN RETURN false; END IF;
  SELECT pessoa_id INTO v_pessoa FROM ml.contatos WHERE id = p_telefone;
  UPDATE ml.contatos SET email = COALESCE(email, a.email), segurada_em = COALESCE(segurada_em, a.segurada_em) WHERE id = p_telefone;
  UPDATE ml.origens_do_contato SET contato_id = p_telefone WHERE contato_id = a.id;
  UPDATE ml.relacoes SET contato_id = p_telefone WHERE contato_id = a.id;
  -- A ficha do CRM do e-mail junta na do telefone (o gatilho ml.crm_juntar_fichas).
  IF a.pessoa_id IS NOT NULL AND v_pessoa IS NOT NULL AND a.pessoa_id <> v_pessoa THEN
    UPDATE ml.contatos SET pessoa_id = v_pessoa WHERE id = a.id;
    DELETE FROM ml.pessoas p WHERE p.id = a.pessoa_id AND p.numero_hmac = a.numero_hmac AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.pessoa_id = p.id);
  END IF;
  DELETE FROM ml.contatos WHERE id = a.id;
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.avx_juntar_so_email(bigint, bigint, boolean) IS 'O motor (DEC-561, trava 147): na mesma conversa do site, o contato que só tinha o e-mail passa ao do telefone (a origem, a ficha do CRM, a conversa segurada) e sai, só se nasceu nela e não teve outra entrada; senão, fica como está.';
REVOKE ALL ON FUNCTION ml.avx_juntar_so_email(bigint, bigint, boolean) FROM PUBLIC;

-- ---------- 3. O motor ----------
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
  IF e.telefone_hmac IS NULL OR COALESCE(v_tel, '') = '' THEN
    -- Só com o e-mail, no site da AVX (o chat e a ficha): o contato fica guardado pelo e-mail (DEC-561).
    IF e.marca = 'avx' AND e.tipo = 'formulario.enviado' THEN RETURN ml.avx_contato_so_email(e); END IF;
    RETURN 'sem_telefone';
  END IF;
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
  -- A mesma pessoa com outro número (DEC-356): sem o número, procura pelo e-mail com o nome,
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
COMMENT ON FUNCTION ml.api_evento_da_pessoa(ml.api_eventos) IS 'Workflow 93: a pessoa que deixou o telefone no site entra no contato da marca (o mesmo número é a mesma pessoa, trava 73; com outro número, o mesmo e-mail com o mesmo nome numa conversa aberta da marca também, e o número novo entra no contato, DEC-356) ou na missão permanente, com a origem; com o touch point da vez ligado (o avx.ficha no formulário da AVX, DEC-267; o da entrada no RXSync, DEC-276; o rxsync.chat no chat, com a dúvida, DEC-284), abre a vez; o pedido do titular (o chat sem a caixa) grava a base legal do art. 7º, V, e o contato novo só recebe a resposta (DEC-312, trava 95); a ficha concluída para a retomada (DEC-260) e, com o rxsync.ficha ligado, abre as boas-vindas (DEC-276); o evento com mais de 72 horas e o de quem já conversa com ela na marca (a missão do Jean com o negócio da marca conta) só juntam a origem ao contato (DEC-315, trava 97); a ficha do site da AVX, um pedido da própria pessoa, abre a vez dela, que é a resposta, uma vez só (DEC-331, trava 108). Só com o e-mail, no site da AVX: DEC-561.';
REVOKE ALL ON FUNCTION ml.api_evento_da_pessoa(ml.api_eventos) FROM PUBLIC;

-- ---------- 4. O aviso do lead novo ----------
CREATE OR REPLACE FUNCTION ml.anotar_lead_do_evento(p_marca text, p_tipo text, p_corpo jsonb, p_telefone_hmac text, p_ela_chama boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_o jsonb := CASE WHEN jsonb_typeof(p_corpo->'origem') = 'object' THEN p_corpo->'origem' ELSE '{}' END;
        v_d jsonb := CASE WHEN jsonb_typeof(p_corpo->'dados') = 'object' THEN p_corpo->'dados' ELSE '{}' END;
        v_quando timestamptz; v_entrada text; v_email text; v_novo boolean;
BEGIN
  BEGIN
    v_quando := (p_corpo->>'ocorrido_em')::timestamptz;
  EXCEPTION WHEN others THEN
    v_quando := NULL;
  END;
  IF v_quando < now() - interval '72 hours' THEN RETURN false; END IF;
  v_entrada := CASE WHEN p_marca = 'rxsync' AND p_tipo = 'chat.iniciado' AND v_o->>'canal' = 'suporte' THEN 'suporte'
                    ELSE ml.entrada_do_lead(p_marca, p_tipo) END;
  -- Só com o e-mail, no site da AVX (DEC-561): o Jean recebe o endereço, a chave é o resumo do e-mail (o mesmo contato avisa uma vez em
  -- 24 horas, como pelo telefone), e ela não chama, porque não tem para onde escrever.
  v_email := CASE WHEN p_marca = 'avx' AND p_tipo = 'formulario.enviado' AND NULLIF(p_telefone_hmac, '') IS NULL THEN ml.email_do_evento(p_corpo) END;
  v_novo := ml.anotar_lead_novo(p_marca, v_entrada,
    COALESCE(NULLIF(p_telefone_hmac, ''), ml.marca_do_email(v_email), NULLIF(p_corpo->>'ref_externa', ''), p_corpo->>'evento_id'),
    p_corpo->'pessoa'->>'nome', p_corpo->'pessoa'->>'telefone', p_corpo->'empresa'->>'nome',
    NULLIF(concat_ws(', ', ml.texto_curto(regexp_replace(COALESCE(v_o->>'canal', ''), '[^[:alnum:] _./-]', '', 'g'), 30),
                     'campanha ' || ml.texto_curto(regexp_replace(COALESCE(v_o->>'utm_source', ''), '[^[:alnum:] _./-]', '', 'g'), 30)), ''),
    -- Só o que a pessoa escreveu (DEC-500): sem mensagem, a frase fica vazia; a especialidade não vira frase.
    COALESCE(ml.texto_curto(v_d->>'mensagem', 200), ml.texto_curto(v_d->>'duvida', 200), ml.texto_curto(v_d->>'assunto', 200)),
    p_ela_chama AND v_email IS NULL);
  IF v_novo AND v_email IS NOT NULL THEN
    UPDATE ml.leads_novos SET email = v_email WHERE marca = p_marca AND chave = ml.chave_do_lead(p_marca, ml.marca_do_email(v_email)) AND avisado_em IS NULL;
  END IF;
  RETURN v_novo;
EXCEPTION WHEN others THEN
  RAISE WARNING 'lead novo do evento não anotado: %', SQLSTATE;
  RETURN false;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_lead_do_evento(text, text, jsonb, text, boolean) IS 'Workflow 90: o evento de lead (o cadastro, o pedido de demonstração, o mini teste, o chat, o formulário da AVX) vai à fila do aviso ao Jean, mesmo com o touch point da entrada desligado (DEC-272, trava 91); o chat do suporte entra como "suporte" (DEC-400); o evento com mais de 72 horas, não (DEC-315, trava 97); a frase é só o que a pessoa escreveu, vazia sem mensagem (DEC-500). Só com o e-mail, no site da AVX: DEC-561.';
REVOKE ALL ON FUNCTION ml.anotar_lead_do_evento(text, text, jsonb, text, boolean) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.leads_para_avisar()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE l ml.leads_novos; g record; v jsonb := '[]'; v_vez jsonb;
BEGIN
  -- Uma rodada por vez: duas rodadas do 93 juntas mandariam o mesmo resumo duas vezes.
  PERFORM pg_advisory_xact_lock(hashtext('leads_para_avisar'));
  DELETE FROM ml.leads_novos WHERE recebido_em < now() - interval '30 days';
  -- O evento que chegou depois de o 93 trabalhar os eventos desta rodada: a mesma conferência, pelo número (DEC-513). O chat
  -- de agora segue com a resposta. Um erro aqui nunca segura o aviso.
  BEGIN
    UPDATE ml.leads_novos n SET ja_em_conversa = true
    FROM ml.api_eventos e
    WHERE n.avisado_em IS NULL AND n.ela_chama AND NOT n.ja_em_conversa AND e.estado = 'a_trabalhar' AND e.marca = n.marca
      AND e.telefone_hmac IS NOT NULL AND ml.entrada_do_lead(e.marca, e.tipo) IS NOT NULL
      AND ml.chave_do_lead(e.marca, e.telefone_hmac) = n.chave AND ml.em_conversa_na_marca(e.marca, e.telefone_hmac)
      AND (e.tipo <> 'chat.iniciado' OR LEAST((e.corpo->>'ocorrido_em')::timestamptz, e.recebido_em) < now() - interval '1 hour');
  EXCEPTION WHEN others THEN
    RAISE WARNING 'lead em conversa sem conferir: %', SQLSTATE;
  END;
  FOR l IN SELECT * FROM ml.leads_novos WHERE avisado_em IS NULL AND (reservado_em IS NULL OR reservado_em < now() - interval '10 minutes')
           ORDER BY id LIMIT 500 FOR UPDATE SKIP LOCKED LOOP
    -- O lead do resumo vai com o grupo (parte 3).
    CONTINUE WHEN l.resumo_de IS NOT NULL;
    IF l.tentativas >= 5 THEN
      UPDATE ml.leads_novos SET avisado_em = now(), nome = NULL, final = NULL, empresa = NULL, origem = NULL, frase = NULL WHERE id = l.id;
      CONTINUE;
    END IF;
    -- Passou do teto: vai no resumo (parte 2).
    CONTINUE WHEN ml.lead_passou_do_teto(l.id);
    -- A vez da entrada aberta da mesma pessoa e marca fica presa ao lead que avisa sozinho: o aviso do começo dela não
    -- sai de novo (DEC-285). O lead do resumo não leva vez (o resumo não diz quem é), e o começo dela avisa como antes.
    IF l.retomada_id IS NULL THEN
      l.retomada_id := ml.vez_do_lead(l.marca, l.chave);
      IF l.retomada_id IS NOT NULL THEN UPDATE ml.leads_novos SET retomada_id = l.retomada_id WHERE id = l.id; END IF;
    END IF;
    UPDATE ml.leads_novos SET reservado_em = now(), tentativas = tentativas + 1 WHERE id = l.id;
    v_vez := CASE WHEN l.retomada_id IS NOT NULL THEN ml.vez_no_lead(l.retomada_id) END;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'lead_novo', 'lead_id', l.id, 'detalhe', jsonb_strip_nulls(jsonb_build_object(
      'marca', CASE l.marca WHEN 'rxsync' THEN 'RXSync' ELSE 'AVX' END, 'entrada', l.entrada, 'nome', l.nome, 'final', l.final, 'email', l.email,
      'empresa', l.empresa, 'origem', l.origem, 'frase', l.frase, 'ela_chama', l.ela_chama OR v_vez IS NOT NULL, 'vez', v_vez,
      -- Ela não manda outra abertura a quem já está em conversa (DEC-513): o 30 diz isso, no lugar do "já vou falar".
      'ja_em_conversa', CASE WHEN l.ela_chama AND l.ja_em_conversa AND v_vez IS NULL THEN true END))::text));
  END LOOP;
  -- O resumo novo: os que passaram do teto e ainda não estão num resumo, um grupo por marca, se a marca não teve resumo
  -- na última hora. O primeiro lead do grupo é o número do resumo.
  FOR g IN
    SELECT x.marca, array_agg(x.id ORDER BY x.id) AS ids FROM ml.leads_novos x
    WHERE x.avisado_em IS NULL AND x.resumo_de IS NULL AND x.tentativas < 5 AND ml.lead_passou_do_teto(x.id)
      AND NOT EXISTS (SELECT 1 FROM ml.leads_novos y WHERE y.marca = x.marca AND y.resumido_em > now() - interval '1 hour')
    GROUP BY x.marca
  LOOP
    UPDATE ml.leads_novos SET resumo_de = g.ids[1], resumido_em = now() WHERE id = ANY (g.ids);
  END LOOP;
  -- Os resumos a mandar: o grupo sem reserva (ou com a reserva vencida, o 30 falhou), até 5 tentativas.
  FOR g IN
    SELECT x.resumo_de AS id, min(x.marca) AS marca, count(*)::int AS n, count(*) FILTER (WHERE x.ela_chama AND NOT x.ja_em_conversa)::int AS chama,
           count(*) FILTER (WHERE x.ela_chama AND x.ja_em_conversa)::int AS em_conversa,
           max(x.tentativas) AS tentativas
    FROM ml.leads_novos x
    WHERE x.avisado_em IS NULL AND x.resumo_de IS NOT NULL
    GROUP BY x.resumo_de
    HAVING bool_and(x.reservado_em IS NULL OR x.reservado_em < now() - interval '10 minutes')
    ORDER BY x.resumo_de
  LOOP
    IF g.tentativas >= 5 THEN
      UPDATE ml.leads_novos SET avisado_em = now(), nome = NULL, final = NULL, empresa = NULL, origem = NULL, frase = NULL WHERE resumo_de = g.id;
      CONTINUE;
    END IF;
    UPDATE ml.leads_novos SET reservado_em = now(), tentativas = tentativas + 1 WHERE resumo_de = g.id AND avisado_em IS NULL;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'lead_novo', 'lead_id', g.id, 'detalhe', jsonb_build_object(
      'resumo', true, 'marca', CASE g.marca WHEN 'rxsync' THEN 'RXSync' ELSE 'AVX' END, 'n', g.n, 'chama', g.chama, 'em_conversa', g.em_conversa,
      'entradas', (SELECT jsonb_object_agg(e.entrada, e.n) FROM (SELECT x.entrada, count(*)::int AS n FROM ml.leads_novos x
                   WHERE x.resumo_de = g.id AND x.avisado_em IS NULL GROUP BY x.entrada) e))::text));
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.leads_para_avisar() IS 'Workflow 93: os leads novos para o aviso ao Jean pelo 30, na hora (DEC-272, trava 91), reservados por 10 minutos; até 10 por marca na hora um por um, com a vez da entrada aberta da mesma pessoa (DEC-285); o resto num resumo por marca, um por hora (DEC-285); os dados da pessoa só saem na confirmação (ml.leads_avisados); quem já está em conversa vai com o ja_em_conversa, e no resumo conta à parte (DEC-513). Só com o e-mail, no site da AVX: DEC-561.';
REVOKE ALL ON FUNCTION ml.leads_para_avisar() FROM PUBLIC;

-- ---------- 5. O chat do site ----------
CREATE OR REPLACE FUNCTION ml.chat_site_contato(p_conversa uuid, p_telefone text, p_email text, p_telefone_hmac text, p_contato_hash text, p_politica_versao text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c ml.chat_site_conversas; v_tel text; v_email text; v_frase text; v_corpo jsonb; v_id uuid := gen_random_uuid(); r jsonb; v_troca boolean := false;
BEGIN
  IF NOT ml.chat_site_ligado('maria') THEN RETURN jsonb_build_object('resultado', 'desligado'); END IF;
  SELECT * INTO c FROM ml.chat_site_conversas WHERE id = p_conversa FOR UPDATE;
  IF NOT FOUND OR c.aberta_em < now() - make_interval(hours => (ml.chat_site_limites()->>'horas')::int) THEN
    RETURN ml.chat_site_limite('conversa');
  END IF;
  -- Quem só tinha deixado o e-mail e agora deixa o telefone (DEC-561): o telefone entra, uma vez. Qualquer outro segundo contato, não.
  v_troca := c.contato_em IS NOT NULL AND c.so_email AND COALESCE(p_telefone, '') <> '';
  IF c.contato_em IS NOT NULL AND NOT v_troca THEN RETURN jsonb_build_object('resultado', 'ja_recebido', 'evento_id', c.evento_id); END IF;
  -- O contato, de novo pela regra fixa: o telefone na forma única, o e-mail no formato; ao menos um.
  v_tel := CASE WHEN COALESCE(p_telefone, '') <> '' THEN ml.normalizar_numero(regexp_replace(p_telefone, '[^0-9]', '', 'g')) END;
  IF COALESCE(p_telefone, '') <> '' AND (v_tel IS NULL OR v_tel <> p_telefone) THEN RETURN jsonb_build_object('resultado', 'erro', 'campo', 'telefone'); END IF;
  v_email := NULLIF(lower(btrim(COALESCE(p_email, ''))), '');
  IF v_email IS NOT NULL AND (length(v_email) > 160 OR v_email !~ '^[a-z0-9._%+-]+@[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}$') THEN
    RETURN jsonb_build_object('resultado', 'erro', 'campo', 'email');
  END IF;
  IF v_tel IS NULL AND v_email IS NULL THEN RETURN jsonb_build_object('resultado', 'erro', 'campo', 'contato'); END IF;
  IF COALESCE(p_contato_hash, '') !~ '^[0-9a-f]{64}$' THEN RETURN jsonb_build_object('resultado', 'erro', 'campo', 'contato_hash'); END IF;
  IF COALESCE(p_politica_versao, '') !~ '^\d{4}-\d{2}-v\d{1,3}$' THEN RETURN jsonb_build_object('resultado', 'erro', 'campo', 'politica'); END IF;
  -- 3 conversas por contato em 24 horas, com a trava pelo hash do contato (duas conversas ao mesmo tempo não passam).
  PERFORM pg_advisory_xact_lock(hashtextextended('chat_site_contato:' || p_contato_hash, 0));
  IF (SELECT count(*) FROM ml.chat_site_conversas
      WHERE contato_hash = p_contato_hash AND contato_em > now() - interval '24 hours') >= (ml.chat_site_limites()->>'por_contato')::int THEN
    RETURN ml.chat_site_limite('pessoa');
  END IF;
  IF v_troca THEN
    -- O e-mail de antes vai junto: do contato já guardado, ou do evento que o motor ainda não trabalhou. Esse evento sai da fila, porque
    -- o novo leva tudo (se o motor está com ele agora, o SKIP LOCKED passa, e a ml.chat_site_ligar junta depois).
    v_email := COALESCE(v_email, (SELECT k.email FROM ml.contatos k WHERE k.id = c.contato_id),
      (SELECT ml.email_do_evento(ev.corpo) FROM ml.api_eventos ev WHERE ev.marca = 'avx' AND ev.evento_id = c.evento_id));
    UPDATE ml.api_eventos SET estado = 'trabalhado', motivo = 'trocado_pelo_telefone', trabalhado_em = now(), corpo = NULL
    WHERE id = (SELECT ev.id FROM ml.api_eventos ev WHERE ev.marca = 'avx' AND ev.evento_id = c.evento_id AND ev.estado = 'a_trabalhar' FOR UPDATE SKIP LOCKED);
  END IF;
  SELECT m.texto INTO v_frase FROM ml.chat_site_mensagens m WHERE m.conversa_id = c.id AND m.quem = 'pessoa' ORDER BY m.id DESC LIMIT 1;
  v_corpo := jsonb_build_object(
    'versao', 1, 'evento_id', v_id, 'tipo', 'formulario.enviado',
    'ocorrido_em', to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI:SS') || '-03:00',
    'pessoa', jsonb_strip_nulls(jsonb_build_object('telefone', v_tel, 'email', v_email)),
    'origem', jsonb_build_object('canal', 'chat do site'),
    'consentimento', jsonb_build_object('base_legal', 'pedido_do_titular', 'texto_versao', p_politica_versao),
    'dados', jsonb_strip_nulls(jsonb_build_object('formulario', 'chat-site', 'mensagem', ml.texto_curto(v_frase, 200))));
  r := ml.api_receber_evento_da_marca('avx', v_corpo, octet_length(v_corpo::text), CASE WHEN v_tel IS NOT NULL THEN p_telefone_hmac END);
  IF COALESCE((r->>'codigo')::int, 0) NOT IN (200, 202) THEN
    RETURN jsonb_build_object('resultado', 'erro', 'campo', 'evento', 'codigo', (r->>'codigo')::int);
  END IF;
  -- A hora do primeiro contato fica: o que a pessoa disse depois dele já foi lido na hora.
  UPDATE ml.chat_site_conversas SET contato_hash = p_contato_hash, contato_em = COALESCE(contato_em, now()), evento_id = v_id, so_email = v_tel IS NULL WHERE id = c.id;
  IF NOT v_troca THEN UPDATE ml.chat_site_dia SET com_contato = com_contato + 1 WHERE dia = ml.chat_site_hoje(); END IF;
  RETURN jsonb_build_object('resultado', 'ok', 'evento_id', v_id);
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_contato(uuid, text, text, text, text, text) IS 'Workflow 98: o contato achado por regra fixa vira o formulario.enviado da AVX, entrada "chat do site", base legal do pedido do titular, com a versão da Política (travas 95 e 136); uma vez por conversa, 3 conversas por contato em 24 horas. Só com o e-mail, no site da AVX: DEC-561.';
REVOKE ALL ON FUNCTION ml.chat_site_contato(uuid, text, text, text, text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chat_site_ligar(e ml.api_eventos, p_origem_antes bigint)
 RETURNS text
 LANGUAGE plpgsql
 SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.chat_site_conversas; v_contato bigint; m record; v text; v_antes text; v_pref boolean := false; v_hmac text;
BEGIN
  IF e.marca IS DISTINCT FROM 'avx' OR e.tipo IS DISTINCT FROM 'formulario.enviado' OR e.evento_id IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO c FROM ml.chat_site_conversas x WHERE x.evento_id = e.evento_id AND x.contato_em IS NOT NULL FOR UPDATE;
  IF NOT FOUND THEN RETURN NULL; END IF;
  -- Só com o e-mail (DEC-561), o contato é o do resumo do e-mail.
  v_hmac := COALESCE(e.telefone_hmac, ml.marca_do_email(ml.email_do_evento(e.corpo)));
  IF v_hmac IS NULL THEN RETURN 'sem_vinculo'; END IF;
  SELECT o.contato_id INTO v_contato
  FROM ml.origens_do_contato o JOIN ml.contatos k ON k.id = o.contato_id
  WHERE o.id > COALESCE(p_origem_antes, 0) AND o.marca = 'avx' AND o.evento = 'formulario.enviado'
    AND k.marca = 'avx' AND k.numero_hmac = v_hmac AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
  ORDER BY o.id DESC LIMIT 1;
  IF v_contato IS NULL THEN RETURN 'sem_vinculo'; END IF;
  PERFORM set_config('ml.chat_site_ligando', c.id::text, true);
  UPDATE ml.chat_site_conversas SET contato_id = v_contato, ligada_em = COALESCE(ligada_em, now()),
    -- A única origem do contato é a deste evento: ele nasceu agora, desta conversa (DEC-561).
    criou_contato = (SELECT count(*) = 1 AND min(o.id) > COALESCE(p_origem_antes, 0) FROM ml.origens_do_contato o WHERE o.contato_id = v_contato)
  WHERE id = c.id;
  PERFORM set_config('ml.chat_site_ligando', '', true);
  -- O telefone que chegou depois do e-mail, na mesma conversa: a conversa passa ao contato do telefone, e o do e-mail sai (DEC-561).
  IF c.contato_id IS DISTINCT FROM v_contato THEN PERFORM ml.avx_juntar_so_email(c.contato_id, v_contato, c.criou_contato); END IF;
  -- O que já estava gravado passa pelo gatilho ml.chat_site_texto_ligado (o telefone sem o DDD sai).
  UPDATE ml.chat_site_mensagens SET texto = texto WHERE conversa_id = c.id;
  -- O pedido sobre os dados dito antes, na mesma conversa, vale: quem pediu para apagar pode ter deixado o contato só para ser
  -- achada (DEC-554). Segura e avisa, e o Jean decide.
  -- Na troca do e-mail pelo telefone, o de antes já foi lido na primeira vez.
  IF NOT c.pedido_dados AND c.ligada_em IS NULL THEN
    FOR m IN SELECT x.texto FROM ml.chat_site_mensagens x
             WHERE x.conversa_id = c.id AND x.quem = 'pessoa' AND x.modo IN ('maria', 'mordomo') AND x.em <= c.contato_em ORDER BY x.id LOOP
      IF ml.chat_site_pede_sobre_os_dados(m.texto) THEN c.pedido_dados := true; v_antes := ml.chat_site_juntar_frase(v_antes, ml.chat_site_frase(m.texto)); END IF;
    END LOOP;
    IF c.pedido_dados THEN
      UPDATE ml.chat_site_conversas SET pedido = CASE WHEN pedido = 'parar' THEN pedido ELSE 'duvida' END, pedido_em = now(), pedido_dados = true, pedido_ambiguo = false,
        parar_em = COALESCE(parar_em, now()), pedido_frase = ml.chat_site_juntar_frase(v_antes, pedido_frase), avisar_pedido = true
      WHERE id = c.id RETURNING parar_em INTO c.parar_em;
    END IF;
    v_antes := NULL;
  END IF;
  -- O que ela disse antes de deixar o contato também vale, junto com o de depois; e a preferência dita noutra conversa do
  -- mesmo contato, nos últimos 30 dias. O "não me chamem" e o ambíguo de antes, não: ela deixou o contato depois.
  IF c.parar_em IS NULL THEN
    SELECT o.pedido_frase INTO v_antes FROM ml.chat_site_conversas o
    WHERE o.contato_id = v_contato AND o.id <> c.id AND o.pedido = 'preferencia' AND NOT o.pedido_ambiguo AND o.pedido_em > now() - interval '30 days'
    ORDER BY o.pedido_em DESC LIMIT 1;
    v_pref := FOUND;
    FOR m IN SELECT x.texto, x.leitura_ia, x.modo FROM ml.chat_site_mensagens x
             WHERE x.conversa_id = c.id AND x.quem = 'pessoa' AND x.modo IN ('maria', 'mordomo') AND x.em <= c.contato_em AND c.ligada_em IS NULL ORDER BY x.id LOOP
      v := CASE WHEN m.modo = 'mordomo' THEN ml.chat_site_ler_na_demonstracao(m.texto) ELSE ml.chat_site_leitura(m.texto, NULLIF(m.leitura_ia, 'parar')) END;
      IF v IN ('preferencia', 'whatsapp') THEN
        v_pref := v_pref OR v = 'preferencia';
        v_antes := ml.chat_site_juntar_frase(v_antes, ml.chat_site_frase(m.texto));
        IF c.pedido IS NULL THEN c.pedido := 'whatsapp'; END IF;
      END IF;
    END LOOP;
    IF v_antes IS NOT NULL THEN
      UPDATE ml.chat_site_conversas SET pedido = CASE WHEN v_pref THEN 'preferencia' ELSE c.pedido END, pedido_em = now(), pedido_ambiguo = pedido_ambiguo AND NOT v_pref,
        pedido_frase = ml.chat_site_juntar_frase(v_antes, c.pedido_frase), avisar_pedido = avisar_pedido OR (v_pref AND pedido_avisos < 3)
      WHERE id = c.id;
    END IF;
  END IF;
  PERFORM ml.chat_site_aplicar_pedido(c.id);
  IF c.parar_em IS NOT NULL THEN RETURN 'ligada_segurada'; END IF;
  RETURN 'ligada';
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_ligar(ml.api_eventos, bigint) IS 'O motor (DEC-504, DEC-506, trava 147): liga a conversa do site que gerou o formulario.enviado da AVX ao contato da marca AVX que o evento criou ou juntou, na mesma transação; sem contato da AVX, sem vínculo. Com o pedido para não ser chamada, ou o pedido sobre os dados, também dito antes do contato (DEC-554), segura o contato. Só com o e-mail, no site da AVX: DEC-561.';
REVOKE ALL ON FUNCTION ml.chat_site_ligar(ml.api_eventos, bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chat_site_avisos()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.chat_site_conversas; v jsonb := '[]'; v_apelido text;
BEGIN
  FOR c IN SELECT * FROM ml.chat_site_conversas WHERE avisar_pedido AND contato_id IS NOT NULL ORDER BY ultima_em LIMIT 10 FOR UPDATE SKIP LOCKED LOOP
    v_apelido := ml.apelido_do_contato(c.contato_id);
    UPDATE ml.chat_site_conversas SET avisar_pedido = false,
      pedido_avisos = pedido_avisos + CASE WHEN c.pedido = 'preferencia' AND c.pedido_ambiguo THEN 0 ELSE 1 END,
      ambiguo_avisos = ambiguo_avisos + CASE WHEN c.pedido = 'preferencia' AND c.pedido_ambiguo THEN 1 ELSE 0 END WHERE id = c.id;
    CONTINUE WHEN v_apelido IS NULL;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'chat_site_pedido', 'detalhe', jsonb_strip_nulls(jsonb_build_object(
      'apelido', v_apelido, 'email', (SELECT k.email FROM ml.contatos k WHERE k.id = c.contato_id AND k.numero IS NULL), 'tipo', CASE WHEN c.pedido_dados THEN 'dados' WHEN c.pedido = 'preferencia' AND c.pedido_ambiguo THEN 'ambiguo' ELSE c.pedido END, 'frase', c.pedido_frase,
      'ja_escrevi', CASE WHEN EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = c.contato_id AND m.direcao = 'saida' AND m.estado = 'enviada') THEN true END))::text));
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_avisos() IS 'O motor (DEC-506, trava 147): os avisos chat_site_pedido ao Jean, a dúvida (segurada) e a preferência de hora ou de meio, e o pedido sobre os dados pessoais (DEC-554), com o apelido e a frase da pessoa, até 3 por conversa, e até 2 da frase ambígua da demonstração, à parte. Só com o e-mail, no site da AVX: DEC-561.';
REVOKE ALL ON FUNCTION ml.chat_site_avisos() FROM PUBLIC;
