-- 192_aviso_da_protecao.sql — O aviso ao WhatsApp do Jean a cada uso da "Proteger" do Projeto (o 18), feito, já assim ou
-- recusado (DEC-416; travas 76 e 116). As Pendências do PR #244.
-- O que é: a tabela ml.avisos_da_protecao (cada uso da "Proteger" que o Jean ainda não sabe: o item, o resultado, o
--   motivo da recusa, a missão e a função pelo número e pelo nome fixo do banco, e a hora; nunca a frase do Jean nem
--   texto de terceiro); a ml.fazer_protecao (o corpo de antes da ml.proteger_pelo_projeto, do sql/191, igual); a
--   ml.proteger_pelo_projeto de novo, que faz e anota o aviso (ml.anotar_aviso_da_protecao); e a
--   ml.protecoes_a_avisar, que o 32 lê a cada minuto, como o 75 lê os freios.
-- Quem usa: o 18 (a "Proteger", pelo ml_leitura) e o 32 (o aviso, pelo 30).
-- Pode rodar de novo: sim. IF NOT EXISTS e CREATE OR REPLACE FUNCTION.
-- Apaga dado: só o aviso da "Proteger" com mais de 30 dias (o mesmo prazo do registro das ordens diretas).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- Cada uso da "Proteger" que o Jean ainda não sabe (DEC-416). Só códigos e números do banco: a frase do Jean fica no
-- registro das ordens diretas (trava 119), e nada de conversa entra aqui.
CREATE TABLE IF NOT EXISTS ml.avisos_da_protecao (
  id         bigserial   PRIMARY KEY,
  item       text        NOT NULL CHECK (item IN ('pausar_missao', 'parar_tudo', 'desligar_touch_point', 'outro')),
  resultado  text        NOT NULL CHECK (resultado IN ('feito', 'ja_esta', 'recusado')),
  motivo     text        CHECK (motivo ~ '^[a-z_]{1,40}$'),
  missao_id  bigint,
  nome       text        CHECK (nome ~ '^[a-z]{2,20}\.[a-z_]{2,40}$'),
  criada_em  timestamptz NOT NULL DEFAULT now(),
  avisado_em timestamptz
);
COMMENT ON TABLE  ml.avisos_da_protecao IS 'Cada uso da "Proteger" do Projeto (o 18), para o 32 avisar o Jean pelo WhatsApp (DEC-416, trava 116). Sem a frase do Jean e sem texto de terceiro; sai em 30 dias.';
COMMENT ON COLUMN ml.avisos_da_protecao.id IS 'O número do aviso.';
COMMENT ON COLUMN ml.avisos_da_protecao.item IS 'O item pedido: pausar_missao, parar_tudo, desligar_touch_point, ou outro (o que a "Proteger" não faz).';
COMMENT ON COLUMN ml.avisos_da_protecao.resultado IS 'feito (mudou na hora), ja_esta (já estava assim, nada mudou) ou recusado.';
COMMENT ON COLUMN ml.avisos_da_protecao.motivo IS 'O código da recusa (desligado, nao_so_protege, pede_o_pode, limite_hora...); vazio no feito.';
COMMENT ON COLUMN ml.avisos_da_protecao.missao_id IS 'A missão do pausar, só quando ela existe (o 30 a chama pelo nome, ml.nome_da_missao).';
COMMENT ON COLUMN ml.avisos_da_protecao.nome IS 'O nome fixo da função do desligar, só quando ela existe em ml.touch_points.';
COMMENT ON COLUMN ml.avisos_da_protecao.criada_em IS 'Quando a "Proteger" foi usada (o aviso diz a hora de Brasília).';
COMMENT ON COLUMN ml.avisos_da_protecao.avisado_em IS 'Quando o 32 passou o aviso ao 30; vazio, ainda não avisado.';

-- O que a "Proteger" faz, igual ao sql/191 (DEC-415): o corpo de antes, agora com o nome ml.fazer_protecao, que só a
-- ml.proteger_pelo_projeto chama.
CREATE OR REPLACE FUNCTION ml.fazer_protecao(p_item text, p_campos jsonb, p_frase text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  i text := lower(btrim(COALESCE(p_item, '')));
  k jsonb := CASE WHEN jsonb_typeof(p_campos) = 'object' THEN p_campos ELSE '{}'::jsonb END;
  v_missao bigint; v_nome text; r jsonb; g jsonb; x jsonb; v_feito boolean;
BEGIN
  IF i NOT IN ('pausar_missao', 'parar_tudo', 'desligar_touch_point') THEN
    RETURN ml.recusar_comando('proteger', NULL, 'nao_so_protege');
  END IF;
  IF NOT ml.ordens_diretas_pelo_jean() THEN RETURN ml.recusar_comando('proteger', NULL, 'desligado'); END IF;
  IF i = 'pausar_missao' THEN
    IF COALESCE(btrim(k->>'missao_id'), '') !~ '^[0-9]{1,18}$' THEN RETURN ml.recusar_comando('proteger', NULL, 'missao_invalida'); END IF;
    v_missao := btrim(k->>'missao_id')::bigint;
    IF NOT EXISTS (SELECT 1 FROM ml.missoes m WHERE m.id = v_missao AND m.estado <> 'encerrada' AND NOT m.da_empresa) THEN
      RETURN ml.recusar_comando('proteger', v_missao, 'nao_achei');
    END IF;
    k := jsonb_build_object('missao_id', v_missao);
    IF EXISTS (SELECT 1 FROM ml.missoes m WHERE m.id = v_missao AND m.estado = 'pausada') THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'ja_esta', 'item', i, 'missao_id', v_missao);
    END IF;
  ELSIF i = 'parar_tudo' THEN
    k := '{}'::jsonb;
    IF COALESCE((SELECT g0.parado FROM ml.estado_geral g0 WHERE g0.id), false) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'ja_esta', 'item', i);
    END IF;
  ELSE
    v_nome := lower(btrim(COALESCE(k->>'nome', '')));
    IF v_nome !~ '^[a-z]{2,20}\.[a-z_]{2,40}$' THEN RETURN ml.recusar_comando('proteger', NULL, 'nome_invalido'); END IF;
    k := jsonb_build_object('nome', v_nome);
    -- O desligar que tira uma proteção (a saída do "pare", os avisos ao Jean) pede o "pode": vai pelo comando.
    IF ml.grupo_da_ordem(i, k) IS DISTINCT FROM 'direto' THEN RETURN ml.recusar_comando('proteger', NULL, 'pede_o_pode'); END IF;
    -- O ensaio, como na ml.guardar_ordem: o que não muda não registra.
    BEGIN
      x := ml.mudar_touch_point(jsonb_build_object('acao', 'desligar', 'nome', v_nome));
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'ensaio';
    EXCEPTION WHEN raise_exception THEN NULL;
    END;
    IF NOT COALESCE((x->>'ok')::boolean, false) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', CASE WHEN x->>'motivo' = 'nada_muda' THEN 'ja_esta' ELSE 'touch_point_' || COALESCE(x->>'motivo', 'nao_deu') END,
                                'item', i, 'nome', v_nome);
    END IF;
  END IF;
  -- O registro e o limite (trava 119): com o parar tudo ligado, ou a 21ª da hora, vai pelo comando, com a aprovação.
  g := ml.registrar_ordem_direta(i, k, p_frase, 'projeto');
  IF NOT COALESCE((g->>'direta')::boolean, false) THEN
    RETURN ml.recusar_comando('proteger', v_missao, CASE g->>'motivo' WHEN 'limite' THEN 'limite_hora' WHEN 'desligado' THEN 'parar_tudo_ligado' ELSE 'pede_o_pode' END);
  END IF;
  r := CASE i
    WHEN 'pausar_missao' THEN ml.comando_pausar_missao(v_missao, 'pausar', NULL, ARRAY[]::bigint[], NULL)
    WHEN 'parar_tudo' THEN ml.parar_tudo(true)
    ELSE ml.mudar_touch_point(jsonb_build_object('acao', 'desligar', 'nome', v_nome)) END;
  v_feito := COALESCE((r->>'ok')::boolean, false);
  -- A que não mudou nada fica sem efeito e não se desfaz (ml.anotar_ordem_direta, trava 119).
  RETURN r || jsonb_build_object('item', i, 'ordem_direta', g->'id',
    'desfazivel', ml.anotar_ordem_direta(g->>'id', jsonb_build_object('feito', v_feito)),
    'para_desfazer', 'pedir o desfazer pelo WhatsApp, ou o comando contrário aqui, com a aprovação');
END
$fn$;

COMMENT ON FUNCTION ml.fazer_protecao(text, jsonb, text) IS 'O que a "Proteger" faz (o corpo da ml.proteger_pelo_projeto do sql/191, igual): só pausa uma missão, liga o parar tudo ou desliga um touch point do grupo direto, com o geral.ordens_diretas ligado; só pela ml.proteger_pelo_projeto (DEC-415, DEC-416).';

-- Anota o aviso de um uso (DEC-416): o feito, o "já está assim" e a recusa. Só o item, o código, a missão que existe
-- e a função que existe; nunca a frase. A recusa e o "já está assim" avisam até 20 por hora (o feito já tem o limite
-- de 20 por hora da trava 119): o Projeto que insiste não enche o WhatsApp do Jean. Uma falha aqui nunca desfaz a
-- proteção: o aviso fica sem anotar.
CREATE OR REPLACE FUNCTION ml.anotar_aviso_da_protecao(p_item text, p_campos jsonb, p_r jsonb)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  i text := lower(btrim(COALESCE(p_item, '')));
  k jsonb := CASE WHEN jsonb_typeof(p_campos) = 'object' THEN p_campos ELSE '{}'::jsonb END;
  v_res text; v_motivo text; v_missao bigint; v_nome text;
BEGIN
  BEGIN
    v_res := CASE WHEN COALESCE((p_r->>'ok')::boolean, false) THEN 'feito' WHEN p_r->>'motivo' = 'ja_esta' THEN 'ja_esta' ELSE 'recusado' END;
    v_motivo := CASE WHEN v_res = 'recusado' THEN CASE WHEN COALESCE(p_r->>'motivo', '') ~ '^[a-z_]{1,40}$' THEN p_r->>'motivo' ELSE 'nao_deu' END END;
    IF i NOT IN ('pausar_missao', 'parar_tudo', 'desligar_touch_point') THEN i := 'outro'; END IF;
    IF i = 'pausar_missao' AND COALESCE(btrim(k->>'missao_id'), '') ~ '^[0-9]{1,18}$' THEN
      SELECT m.id INTO v_missao FROM ml.missoes m WHERE m.id = btrim(k->>'missao_id')::bigint;
    END IF;
    IF i = 'desligar_touch_point' THEN
      SELECT t.nome INTO v_nome FROM ml.touch_points t WHERE t.nome = lower(btrim(COALESCE(k->>'nome', '')));
    END IF;
    IF v_res <> 'feito' AND (SELECT count(*) FROM ml.avisos_da_protecao a
                             WHERE a.resultado <> 'feito' AND a.criada_em > now() - interval '1 hour') >= 20 THEN
      RETURN false;
    END IF;
    INSERT INTO ml.avisos_da_protecao (item, resultado, motivo, missao_id, nome) VALUES (i, v_res, v_motivo, v_missao, v_nome);
    RETURN true;
  EXCEPTION WHEN OTHERS THEN
    RETURN false;
  END;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_aviso_da_protecao(text, jsonb, jsonb) IS 'A "Proteger": anota o aviso ao Jean de cada uso (feito, já assim ou recusado), só com códigos e números do banco; a recusa e o "já assim" até 20 por hora; uma falha aqui não desfaz a proteção (DEC-416).';

-- A "Proteger" do 18 (DEC-411, DEC-415, DEC-416; trava 116): faz o mesmo de antes e avisa o Jean a cada uso. A
-- consulta do 18 não muda (o regras_n8n.mjs só aceita ela).
CREATE OR REPLACE FUNCTION ml.proteger_pelo_projeto(p_item text, p_campos jsonb, p_frase text)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb;
BEGIN
  r := ml.fazer_protecao(p_item, p_campos, p_frase);
  RETURN r || jsonb_build_object('aviso_ao_jean', ml.anotar_aviso_da_protecao(p_item, p_campos, r));
END
$fn$;
COMMENT ON FUNCTION ml.proteger_pelo_projeto(text, jsonb, text) IS 'O 18 (o Projeto, sem a aprovação do execute_workflow): só pausa uma missão, liga o parar tudo ou desliga um touch point do grupo direto, com o geral.ordens_diretas ligado; registra a ordem direta (de "projeto"), com o limite de 20 por hora; qualquer outro item é recusado; e cada uso, feito, já assim ou recusado, avisa o Jean pelo WhatsApp, pelo 32 (DEC-411, DEC-415, DEC-416; travas 116 e 119).';

-- O 32, a cada minuto: os usos da "Proteger" que o Jean ainda não sabe, até 10 por vez, na ordem. Marca como avisados
-- (o aviso falhado volta pela falha do 30, que o 01 já trata, como na ml.freios_a_avisar). O detalhe, no formato que o
-- "Montar o aviso" do 30 lê: "protecao <resultado> <item> <HH:MM> [<função>] [(<motivo>)]", a hora de Brasília. Tira o
-- aviso com mais de 30 dias.
CREATE OR REPLACE FUNCTION ml.protecoes_a_avisar()
RETURNS TABLE (missao text, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  DELETE FROM ml.avisos_da_protecao a WHERE a.criada_em < now() - interval '30 days';
  RETURN QUERY
  WITH s AS (SELECT a.id FROM ml.avisos_da_protecao a WHERE a.avisado_em IS NULL ORDER BY a.id LIMIT 10 FOR UPDATE SKIP LOCKED),
       u AS (UPDATE ml.avisos_da_protecao a SET avisado_em = now() FROM s WHERE a.id = s.id
             RETURNING a.id, a.item, a.resultado, a.motivo, a.missao_id, a.nome, a.criada_em)
  SELECT COALESCE(u.missao_id::text, ''),
         concat_ws(' ', 'protecao', u.resultado, u.item, to_char(u.criada_em AT TIME ZONE 'America/Sao_Paulo', 'HH24:MI'),
                   u.nome, '(' || u.motivo || ')')
  FROM u ORDER BY u.id;
END
$fn$;
COMMENT ON FUNCTION ml.protecoes_a_avisar() IS 'Workflow 32: os usos da "Proteger" que o Jean ainda não sabe (até 10), com o detalhe só de códigos, a função e a hora, sem texto de conversa; tira o aviso com mais de 30 dias (DEC-416).';

REVOKE ALL ON TABLE ml.avisos_da_protecao FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.fazer_protecao(text, jsonb, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.anotar_aviso_da_protecao(text, jsonb, jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.protecoes_a_avisar() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.proteger_pelo_projeto(text, jsonb, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.proteger_pelo_projeto(text, jsonb, text) TO ml_leitura;
