-- 236_desmentido_diz_o_robo.sql — O aviso da correção diz quando do outro lado pode ser um robô (DEC-480; travas 103 e 129;
-- seção 3.17 do docs/fluxo/negocios.md).
-- O que é: no "Gravar a resposta" do 21, o desmentido roda antes da marca do robô (DEC-477). A resposta a um robô em
--   sequência (DEC-373) ou a uma resposta automática de ausência ou de saudação (DEC-424, trava 129) que desdiz algo vai
--   para o lote do desmentido e espera o "pode" do Jean, e o aviso "correção" não dizia que do outro lado era robô. Agora
--   a ml.segurar_desmentido devolve também o texto com a frase dos outros avisos ("Pode ser um robô do outro lado."), e
--   a ml.correcao_com_robo, chamada no fim do "Gravar a resposta" (depois da marca do robô), escolhe esse texto quando a
--   IA viu o robô e a marca contou esta mensagem como robô seguido ou como resposta automática: as mesmas condições em
--   que a ml.marcar_so_robo descarta a resposta fora do lote.
-- Quem usa: o 21 (o "Gravar a resposta").
-- Pode rodar de novo: sim. Só CREATE OR REPLACE. Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- O desmentido devolve as duas versões do aviso ----------
CREATE OR REPLACE FUNCTION ml.segurar_desmentido(p_g jsonb, p_contato bigint, p_desdiz text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_fila   bigint := CASE WHEN (p_g->>'na_fila') ~ '^[0-9]{1,18}$' THEN (p_g->>'na_fila')::bigint END;
  v_sinal  text := lower(btrim(COALESCE(p_desdiz, '')));
  k        ml.contatos;
  v_ids    bigint[];
  v_txt    text;
  v_lote   bigint;
  v_nome   text;
  v_pode   text;
  v_cab    text;
BEGIN
  IF v_fila IS NULL THEN RETURN '{}'::jsonb; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND THEN RETURN '{}'::jsonb; END IF;
  SELECT array_agg(m.id ORDER BY m.id), string_agg(m.texto, ' / ' ORDER BY m.id) INTO v_ids, v_txt
  FROM ml.mensagens m
  WHERE m.contato_id = p_contato AND (m.id = v_fila OR m.parte_de = v_fila) AND m.direcao = 'saida'
    AND m.estado = 'na_fila' AND m.lote_id IS NULL AND m.enviando_em IS NULL;
  IF v_ids IS NULL THEN RETURN '{}'::jsonb; END IF;
  -- Só desdiz quem já disse alguma coisa: sem mensagem dela que já saiu, a resposta segue o caminho de sempre.
  IF NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = p_contato AND m.direcao = 'saida' AND m.estado = 'enviada') THEN
    RETURN '{}'::jsonb;
  END IF;
  IF NOT (v_sinal IN ('true', 'sim') OR EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.id = ANY (v_ids) AND ml.desmente(m.texto))) THEN
    RETURN '{}'::jsonb;
  END IF;
  v_nome := ml.texto_do_aviso(k.nome, 80);
  v_txt := ml.texto_do_aviso(v_txt, 300);
  -- A correção anterior que ainda esperava fica velha: dá lugar a esta.
  UPDATE ml.lotes l SET recusado = true, decidido_em = now()
  FROM ml.correcoes c WHERE c.lote_id = l.id AND c.contato_id = p_contato AND NOT l.liberado AND NOT l.recusado;
  UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'substituida'
  FROM ml.correcoes c JOIN ml.lotes l ON l.id = c.lote_id
  WHERE m.lote_id = c.lote_id AND c.contato_id = p_contato AND l.recusado AND m.estado = 'na_fila';
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (k.missao_id, 'recado', false) RETURNING id INTO v_lote;
  UPDATE ml.mensagens SET lote_id = v_lote, sai_depois_de = NULL WHERE id = ANY (v_ids);
  INSERT INTO ml.correcoes (lote_id, contato_id, motivo) VALUES (v_lote, p_contato, 'desdiz');
  v_pode := CASE WHEN ml.esperar_o_pode('aprovar_lote', jsonb_build_object('lote_id', v_lote::text, 'decisao', 'aprovar'))
                 THEN '. Se puder sair assim, me responda pode' ELSE ' (o lote ' || v_lote || ')' END;
  v_cab := 'A resposta para ' || COALESCE(v_nome, 'um contato') || ' desdizia o que já tinha sido dito na conversa, e eu segurei';
  -- Duas versões do texto: a de sempre e a com o robô do outro lado (DEC-480, trava 129). Quem escolhe é a
  -- ml.correcao_com_robo, no fim do "Gravar a resposta" do 21, depois da marca do robô; o texto do contato nunca é
  -- recortado para isso.
  RETURN jsonb_build_object('aviso', 'correcao', 'motivo', 'desdiz', 'missao_id', k.missao_id, 'lote_id', v_lote,
    'detalhe', v_cab || '. O texto é este, ' || v_txt || v_pode,
    'detalhe_robo', v_cab || '. Pode ser um robô do outro lado. O texto é este, ' || v_txt || v_pode);
END
$fn$;
COMMENT ON FUNCTION ml.segurar_desmentido(jsonb, bigint, text) IS 'Workflows 21 e 22: só a resposta que desdiz o que já foi dito (a frase ou o sinal da IA) vai inteira para um lote que espera o "pode" do Jean, com o aviso "correcao" (DEC-322, trava 103); a reescrita e a primeira resposta depois de um recado do Jean seguem sozinhas (DEC-345); devolve o aviso "correcao", com o texto de sempre e o texto com o robô do outro lado (detalhe_robo), que a ml.correcao_com_robo escolhe (DEC-480).';
REVOKE ALL ON FUNCTION ml.segurar_desmentido(jsonb, bigint, text) FROM PUBLIC;

-- ---------- A escolha do texto, depois da marca do robô ----------
-- p_so_robo: a IA viu que a última mensagem do contato é automática (o sinal so_robo do 21), e esta é a resposta a uma
-- mensagem do contato (no lembrete, com o $1 vazio, o 21 passa false). p_humano: o sinal de pessoa
-- da IA, o mesmo que vai à ml.marcar_so_robo. O robô conta com as mesmas condições em que a marca descarta a resposta:
-- a segunda seguida ou a resposta automática de ausência ou de saudação. Sem o aviso, devolve o que recebeu.
CREATE OR REPLACE FUNCTION ml.correcao_com_robo(p_cor jsonb, p_contato bigint, p_so_robo boolean, p_humano boolean)
RETURNS jsonb
LANGUAGE sql VOLATILE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- VOLATILE, e não STABLE: chamada na mesma consulta em que a ml.marcar_so_robo sobe o robo_seguidas, ela precisa ver a
  -- escrita da marca (uma função STABLE lê o estado do começo da consulta e não veria a segunda seguida).
  SELECT CASE
    WHEN p_cor IS NULL OR NOT (p_cor ? 'detalhe_robo') THEN p_cor
    WHEN COALESCE(p_so_robo, false)
         AND EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = p_contato
                       AND (k.robo_seguidas >= 2 OR ml.entrada_automatica(k.id, COALESCE(p_humano, false)) IS NOT NULL))
      THEN (p_cor - 'detalhe_robo') || jsonb_build_object('detalhe', p_cor->>'detalhe_robo', 'robo', true)
    ELSE p_cor - 'detalhe_robo'
  END;
$fn$;
COMMENT ON FUNCTION ml.correcao_com_robo(jsonb, bigint, boolean, boolean) IS 'Workflow 21: o aviso "correcao" com "Pode ser um robô do outro lado." quando a resposta segurada pelo desmentido respondia a um robô em sequência ou a uma resposta automática (DEC-480, trava 129); chamada no fim do "Gravar a resposta", depois da marca do robô.';
REVOKE ALL ON FUNCTION ml.correcao_com_robo(jsonb, bigint, boolean, boolean) FROM PUBLIC;
