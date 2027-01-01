-- 401_o_site_nao_diz_quem_e.sql — O que se digita no site não muda o contato de outra pessoa: quem junta é o Jean (DEC-661; travas 133, 147 e 162).
-- Quem usa: o 93 (a ficha e o chat do site), o 21 (o contexto), o 22 e o 61 (a mesma clínica).
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: só marca os e-mails que já estavam nos contatos (a coluna email_certo). Nada sai a contato ao rodar e nada liga.
-- O que é:
--   1. ml.api_evento_da_pessoa: outro número é outro contato, também com o mesmo e-mail e nome; a sugestão ao Jean já sai da ml.mesma_pessoa_do_site (sql/212).
--      Sai a ml.mesma_pessoa_outro_numero, que juntava sozinha (substitui a DEC-356).
--   2. ml.contatos_da_clinica: só o e-mail igual é dúvida. O e-mail que já estava no contato, ou que o Jean informou, continua valendo.
--   3. O chat do site da AVX: quem já conversava no WhatsApp não é segurado, e a IA não lê o que se escreveu no site; o Jean é avisado e decide.
-- Funções recriadas a partir da última versão: api_evento_da_pessoa (308), contatos_da_clinica (316), chat_site_aplicar_pedido (255), chat_site_avisos (340),
-- chat_site_ligar (340) e avx_juntar_so_email (308). Novas: chat_site_ja_conversava e chat_site_para_a_ia.
-- Sai de propósito: api_evento_da_pessoa — a junção automática da DEC-356 acabou.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O número do contato não muda pela ficha ----------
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
  -- Outro número é outro contato, também com o mesmo e-mail e o mesmo nome: quem junta é o Jean, com o "é a mesma" (DEC-661). A sugestão a ele
  -- sai da ml.mesma_pessoa_do_site, logo depois.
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
COMMENT ON FUNCTION ml.api_evento_da_pessoa(ml.api_eventos) IS 'Workflow 93: a pessoa que deixou o telefone no site entra no contato da marca (o mesmo número é a mesma pessoa, trava 73; outro número é outro contato, e só o Jean junta, DEC-661) ou na missão permanente, com a origem; com o touch point da vez ligado (o avx.ficha no formulário da AVX, DEC-267; o da entrada no RXSync, DEC-276; o rxsync.chat no chat, com a dúvida, DEC-284), abre a vez; o pedido do titular (o chat sem a caixa) grava a base legal do art. 7º, V, e o contato novo só recebe a resposta (DEC-312, trava 95); a ficha concluída para a retomada (DEC-260) e, com o rxsync.ficha ligado, abre as boas-vindas (DEC-276); o evento com mais de 72 horas e o de quem já conversa com ela na marca (a missão do Jean com o negócio da marca conta) só juntam a origem ao contato (DEC-315, trava 97); a ficha do site da AVX, um pedido da própria pessoa, abre a vez dela, que é a resposta, uma vez só (DEC-331, trava 108). Só com o e-mail, no site da AVX: DEC-561.';
REVOKE ALL ON FUNCTION ml.api_evento_da_pessoa(ml.api_eventos) FROM PUBLIC;

DROP FUNCTION IF EXISTS ml.mesma_pessoa_outro_numero(text, jsonb, text);

-- ---------- 2. O e-mail igual é dúvida, e não certeza ----------
DO $do$
BEGIN
  -- Só na primeira vez: os e-mails que já estavam nos contatos seguem valendo como antes.
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'ml' AND table_name = 'contatos' AND column_name = 'email_certo') THEN
    ALTER TABLE ml.contatos ADD COLUMN email_certo boolean NOT NULL DEFAULT false;
    UPDATE ml.contatos SET email_certo = true WHERE email IS NOT NULL;
  END IF;
END
$do$;
COMMENT ON COLUMN ml.contatos.email_certo IS 'O e-mail já estava no contato antes da DEC-661: entre dois assim, o e-mail igual é a mesma clínica. Nos contatos novos fica falso, e o e-mail igual é só dúvida.';

CREATE OR REPLACE FUNCTION ml.contatos_da_clinica(p_contato bigint)
RETURNS TABLE (contato_id bigint, certeza text)
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE v_ids bigint[] := ARRAY[p_contato]; v_novos bigint[] := v_ids;
BEGIN
  -- Só quem tem alguma ligação com o contato (o número, a pessoa, o e-mail, o código ou a empresa), de ligação em ligação.
  WHILE cardinality(v_novos) > 0 LOOP
    v_novos := ARRAY(
      SELECT DISTINCT n.id FROM ml.contatos n LEFT JOIN ml.pessoas pn ON pn.id = n.pessoa_id
      WHERE n.marca = 'rxsync' AND n.esquecido_em IS NULL AND n.apagado_em IS NULL AND n.id <> ALL (v_ids)
        AND (n.numero_hmac = ANY (ARRAY(SELECT o.numero_hmac FROM ml.contatos o WHERE o.id = ANY (v_novos) AND o.marca = 'rxsync'))
          OR n.pessoa_id = ANY (ARRAY(SELECT o.pessoa_id FROM ml.contatos o WHERE o.id = ANY (v_novos) AND o.marca = 'rxsync'))
          OR n.email = ANY (ARRAY(SELECT o.email FROM ml.contatos o WHERE o.id = ANY (v_novos) AND o.marca = 'rxsync'))
          OR COALESCE(n.ref_clinica, n.ref_externa) = ANY (ARRAY(SELECT COALESCE(o.ref_clinica, substring(o.ref_externa FROM '^CLI-.+$')) FROM ml.contatos o WHERE o.id = ANY (v_novos) AND o.marca = 'rxsync'))
          OR pn.empresa_id = ANY (ARRAY(SELECT po.empresa_id FROM ml.contatos o JOIN ml.pessoas po ON po.id = o.pessoa_id WHERE o.id = ANY (v_novos) AND o.marca = 'rxsync'))));
    v_ids := v_ids || v_novos;
  END LOOP;
  RETURN QUERY
  WITH c AS MATERIALIZED (
    SELECT x.id, COALESCE('p' || x.pessoa_id, x.numero_hmac) AS dono, x.email, x.pessoa_id,
      -- O e-mail só dá certeza se já valia antes da DEC-661 ou se foi o Jean quem informou; o que se digita no site é dúvida.
      CASE WHEN x.email_certo OR x.email_origem IS NOT NULL THEN x.email END AS email_certo,
      COALESCE(x.ref_clinica, substring(x.ref_externa FROM '^CLI-.+$')) AS codigo,
      -- A empresa só do CRM da RXSync, ou sem negócio escrito (a da AVX não conta).
      CASE WHEN COALESCE(p.empresa_negocio, 'rxsync') = 'rxsync' THEN p.empresa_id END AS empresa
    FROM ml.contatos x LEFT JOIN ml.pessoas p ON p.id = x.pessoa_id
    WHERE x.id = ANY (v_ids) AND x.marca = 'rxsync' AND x.tipo <> 'grupo' AND x.esquecido_em IS NULL AND x.apagado_em IS NULL),
  -- Os códigos de cada pessoa, por qualquer número dela: com um só, ele vale para o contato que não tem código.
  g AS (
    SELECT d.id, count(DISTINCT d.codigo) AS quantos, min(d.codigo) AS um
    FROM (SELECT a.id, b.codigo FROM c a JOIN c b ON b.dono = a.dono WHERE b.codigo IS NOT NULL
          UNION ALL SELECT a.id, b.codigo FROM c a JOIN c b ON b.email_certo = a.email_certo WHERE b.codigo IS NOT NULL) d GROUP BY d.id),
  y AS (
    SELECT c.*, COALESCE(c.codigo, CASE WHEN g.quantos = 1 THEN g.um END) AS cli, COALESCE(g.quantos, 0) > 1 AS varios
    FROM c LEFT JOIN g ON g.id = c.id)
  SELECT x.id, r.certeza
  FROM y k JOIN y x ON true CROSS JOIN LATERAL (SELECT CASE
    WHEN x.id = k.id OR x.cli = k.cli THEN 'sim'
    -- Dois códigos: a mesma pessoa pode ter dois negócios, ou ter refeito o cadastro; só a empresa em comum é uma rede.
    WHEN x.cli IS NOT NULL AND k.cli IS NOT NULL THEN CASE WHEN x.dono = k.dono OR x.email = k.email THEN 'duvida' END
    WHEN x.dono = k.dono OR x.email_certo = k.email_certo
      -- O Jean disse no CRM que são a mesma empresa: a certeza é dele, e só vale para as duas da mesma palavra (o comando grava as duas
      -- linhas na mesma hora). Duas palavras dele, cada uma sobre outra pessoa, não juntam estas duas.
      OR x.empresa = k.empresa AND EXISTS (SELECT 1 FROM ml.atividades a JOIN ml.atividades b ON b.quando = a.quando
           WHERE a.pessoa_id = x.pessoa_id AND b.pessoa_id = k.pessoa_id
             AND a.quem = 'jean' AND a.tipo = 'jean_contou' AND a.texto LIKE '%é a mesma empresa de outra pessoa do CRM%'
             AND b.quem = 'jean' AND b.tipo = 'jean_contou' AND b.texto LIKE '%é a mesma empresa de outra pessoa do CRM%')
      -- A pessoa com mais de um código: não dá para saber de qual clínica é o contato sem código.
      THEN CASE WHEN x.varios OR k.varios THEN 'duvida' ELSE 'sim' END
    WHEN x.email = k.email OR x.empresa = k.empresa THEN 'duvida' END AS certeza) r
  WHERE k.id = p_contato AND r.certeza IS NOT NULL;
END
$fn$;
COMMENT ON FUNCTION ml.contatos_da_clinica(bigint) IS 'Os contatos da RXSync da mesma clínica deste, com ele junto (DEC-570, trava 162): sim (o mesmo código CLI; a mesma pessoa ou número sem códigos diferentes; ou a mesma empresa pela palavra do Jean) ou duvida (a mesma pessoa com dois códigos, só o mesmo e-mail, DEC-661, ou só a empresa achada na busca, que pode ser uma rede). As unidades com códigos diferentes não vêm.';
REVOKE ALL ON FUNCTION ml.contatos_da_clinica(bigint) FROM PUBLIC;

-- ---------- 3. O chat do site da AVX e quem já conversa no WhatsApp ----------
CREATE OR REPLACE FUNCTION ml.chat_site_ja_conversava(p_conversa uuid)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.chat_site_conversas c JOIN ml.contatos k ON k.id = c.contato_id JOIN ml.mensagens m ON m.numero_hmac = k.numero_hmac
                 WHERE c.id = p_conversa AND m.direcao = 'entrada' AND m.contato_id IS NOT NULL 
                   -- A hora do último contato deixado: o telefone pode chegar bem depois do e-mail, e aí vale a dele.
                   AND m.criada_em < GREATEST(c.contato_em, (SELECT max(e.recebido_em) FROM ml.api_eventos e WHERE e.evento_id = c.evento_id)));
$fn$;
COMMENT ON FUNCTION ml.chat_site_ja_conversava(uuid) IS 'O contato desta conversa do site já tinha escrito no WhatsApp antes de o telefone ser digitado nela (DEC-661, trava 147): o que foi dito no site não segura a conversa dele nem vai à IA; o Jean é avisado e decide.';
REVOKE ALL ON FUNCTION ml.chat_site_ja_conversava(uuid) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chat_site_para_a_ia(p_contato bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A mesma conversa que a ml.chat_site_da_conversa lê: a mais recente.
  SELECT CASE WHEN ml.chat_site_ja_conversava((SELECT x.id FROM ml.chat_site_conversas x WHERE x.contato_id = p_contato ORDER BY x.ultima_em DESC, x.aberta_em DESC LIMIT 1))
              THEN NULL ELSE ml.chat_site_da_conversa(p_contato) END;
$fn$;
COMMENT ON FUNCTION ml.chat_site_para_a_ia(bigint) IS 'O 21 (DEC-661, trava 147): a conversa do site que a IA lê, a da ml.chat_site_da_conversa, menos a de quem já conversava no WhatsApp. O Jean (o 17 e o 18) continua lendo todas.';
REVOKE ALL ON FUNCTION ml.chat_site_para_a_ia(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chat_site_aplicar_pedido(p_conversa uuid)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.chat_site_conversas; v_ja boolean;
BEGIN
  SELECT * INTO c FROM ml.chat_site_conversas WHERE id = p_conversa;
  IF c.contato_id IS NULL THEN RETURN; END IF;
  -- Uma coisa por vez com a ml.gravar_retomada: ou ela já vê o que a pessoa disse, ou o que ela pôs na fila sai aqui. O
  -- contato primeiro e depois a trava do chat, na mesma ordem da ml.gravar_retomada e do motor: um nunca espera o outro.
  PERFORM 1 FROM ml.contatos k WHERE k.id = c.contato_id FOR NO KEY UPDATE;
  PERFORM pg_advisory_xact_lock(hashtextextended('chat_site_ficha:' || c.contato_id, 0));
  -- Quem já conversa no WhatsApp não é segurado pelo que se escreveu no site (DEC-661): só a resposta automática da ficha para, e o Jean decide.
  v_ja := c.parar_em IS NOT NULL AND ml.chat_site_ja_conversava(c.id);
  IF c.parar_em IS NOT NULL AND NOT v_ja THEN PERFORM ml.chat_site_segurar_contato(c.contato_id); RETURN; END IF;
  IF c.pedido IS DISTINCT FROM 'preferencia' AND NOT v_ja THEN RETURN; END IF;
  -- Sem motivo novo na vez (o painel não ganha chave): o 'respondeu' aqui é "a própria pessoa disse como quer".
  UPDATE ml.retomadas SET estado = 'parada', motivo = 'respondeu', acabou_em = now()
  WHERE contato_id = c.contato_id AND marca = 'avx' AND gatilho = 'formulario.enviado' AND estado IN ('esperando', 'ativa');
  -- A resposta da ficha já escrita e ainda na fila também não sai; com a pessoa já escrevendo no WhatsApp, nada muda.
  UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'preferencia_do_site'
  WHERE m.contato_id = c.contato_id AND m.direcao = 'saida' AND m.estado = 'na_fila' AND m.lote_id IS NULL
    AND (m.enviando_em IS NULL OR m.enviando_em < now() - interval '5 minutes')
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = c.contato_id AND e.direcao = 'entrada');
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_aplicar_pedido(uuid) IS 'O chat do site da AVX (DEC-506, trava 147): no contato ligado, o pedido e a dúvida seguram a conversa, menos a de quem já conversava no WhatsApp (DEC-661); a preferência de hora ou de outro meio para só a resposta automática da ficha.';
REVOKE ALL ON FUNCTION ml.chat_site_aplicar_pedido(uuid) FROM PUBLIC;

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
  -- A conversa segurada não passa aqui: quem decide, com o contato do telefone, é a ml.chat_site_aplicar_pedido, logo depois (DEC-661).
  UPDATE ml.contatos SET email = COALESCE(email, a.email) WHERE id = p_telefone;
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
COMMENT ON FUNCTION ml.avx_juntar_so_email(bigint, bigint, boolean) IS 'O motor (DEC-561, trava 147): na mesma conversa do site, o contato que só tinha o e-mail passa ao do telefone (a origem e a ficha do CRM; se segura, quem decide é a ml.chat_site_aplicar_pedido, DEC-661) e sai, só se nasceu nela e não teve outra entrada; senão, fica como está.';
REVOKE ALL ON FUNCTION ml.avx_juntar_so_email(bigint, bigint, boolean) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chat_site_avisos()
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.chat_site_conversas; v jsonb := '[]'; v_apelido text;
BEGIN
  FOR c IN SELECT * FROM ml.chat_site_conversas WHERE (avisar_pedido OR avisar_citou) AND contato_id IS NOT NULL ORDER BY ultima_em LIMIT 10 FOR UPDATE SKIP LOCKED LOOP
    v_apelido := ml.apelido_do_contato(c.contato_id);
    UPDATE ml.chat_site_conversas SET avisar_pedido = false, avisar_citou = false,
      pedido_avisos = pedido_avisos + CASE WHEN NOT c.avisar_pedido OR c.pedido = 'preferencia' AND c.pedido_ambiguo THEN 0 ELSE 1 END,
      ambiguo_avisos = ambiguo_avisos + CASE WHEN c.avisar_pedido AND c.pedido = 'preferencia' AND c.pedido_ambiguo THEN 1 ELSE 0 END WHERE id = c.id;
    CONTINUE WHEN v_apelido IS NULL;
    -- O que ela só citou (DEC-600) vai à parte, sem dizer que a conversa foi segurada; o pedido sobre os dados, se veio junto, já diz tudo.
    IF c.avisar_citou AND NOT (c.avisar_pedido AND c.pedido_dados) THEN
      v := v || jsonb_build_array(jsonb_build_object('evento', 'chat_site_pedido', 'detalhe', jsonb_strip_nulls(jsonb_build_object(
        'apelido', v_apelido, 'email', (SELECT k.email FROM ml.contatos k WHERE k.id = c.contato_id AND k.numero IS NULL), 'tipo', 'dados_citou', 'segurada', CASE WHEN c.parar_em IS NOT NULL AND NOT ml.chat_site_ja_conversava(c.id) THEN true END, 'frase', c.citou_dados_frase))::text));
    END IF;
    CONTINUE WHEN NOT c.avisar_pedido;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'chat_site_pedido', 'detalhe', jsonb_strip_nulls(jsonb_build_object(
      'apelido', v_apelido, 'email', (SELECT k.email FROM ml.contatos k WHERE k.id = c.contato_id AND k.numero IS NULL), 'tipo', CASE WHEN c.pedido_dados THEN 'dados' WHEN c.pedido = 'preferencia' AND c.pedido_ambiguo THEN 'ambiguo' ELSE c.pedido END, 'frase', c.pedido_frase,
      'nao_segurei', CASE WHEN c.parar_em IS NOT NULL AND ml.chat_site_ja_conversava(c.id) THEN true END,
      'ja_escrevi', CASE WHEN EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = c.contato_id AND m.direcao = 'saida' AND m.estado = 'enviada') THEN true END))::text));
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_avisos() IS 'O motor (DEC-506, trava 147): os avisos chat_site_pedido ao Jean, o pedido para não ser chamada, a dúvida e o pedido sobre os dados pessoais (segurados), a preferência de hora ou de meio e o que só cita os dados (DEC-600, sem segurar), com o apelido e a frase da pessoa, até 3 por conversa, até 2 da frase ambígua e 1 do que só cita, à parte. Só com o e-mail, no site da AVX: DEC-561.';
REVOKE ALL ON FUNCTION ml.chat_site_avisos() FROM PUBLIC;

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
      IF ml.chat_site_cita_os_dados(m.texto) AND NOT ml.chat_site_segura_pelos_dados(m.texto) THEN
        UPDATE ml.chat_site_conversas SET citou_dados_em = now(), citou_dados_frase = ml.chat_site_frase(m.texto), avisar_citou = true WHERE id = c.id AND citou_dados_em IS NULL;
      END IF;
      IF ml.chat_site_segura_pelos_dados(m.texto) THEN c.pedido_dados := true; v_antes := ml.chat_site_juntar_frase(v_antes, ml.chat_site_frase(m.texto)); END IF;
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
  IF c.parar_em IS NOT NULL AND NOT ml.chat_site_ja_conversava(c.id) THEN RETURN 'ligada_segurada'; END IF;
  RETURN 'ligada';
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_ligar(ml.api_eventos, bigint) IS 'O motor (DEC-504, DEC-506, trava 147): liga a conversa do site que gerou o formulario.enviado da AVX ao contato da marca AVX que o evento criou ou juntou, na mesma transação; sem contato da AVX, sem vínculo. Com o pedido para não ser chamada, ou o pedido sobre os dados, também dito antes do contato (DEC-554), segura o contato; o que só cita os dados avisa (DEC-600). Só com o e-mail, no site da AVX: DEC-561.';
REVOKE ALL ON FUNCTION ml.chat_site_ligar(ml.api_eventos, bigint) FROM PUBLIC;
