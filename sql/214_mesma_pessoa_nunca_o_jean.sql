-- 214_mesma_pessoa_nunca_o_jean.sql — A mesma pessoa com outro número: o "nunca o Jean" de verdade (DEC-452; trava 133;
-- seção 11 do docs/fluxo/crm.md).
-- Quem usa: o 17 (as frases do Jean). A sugestão pelo 21 e pelo 93 segue igual. Desligado o geral.mesma_pessoa, nada muda.
-- Pode rodar de novo: sim (CREATE OR REPLACE). Apaga dado: não.
-- O que é:
-- - ml.mesma_pessoa_procurar e ml.mesma_pessoa_juntar com o número do Jean (4 argumentos): o "nunca o Jean" do sql/209
--   comparava com o dono_hmac, que é o número dela (sql/108); agora a procura e a junção pelo Jean excluem o número que
--   o 17 manda, e o número dela continua excluído. As de 3 argumentos ficam (a sugestão, sem o número do Jean);
-- - ml.mesma_pessoa_quem_e_jean: o motivo da recusa, para o 17 dizer claro quando o número do Jean também é um contato
--   (jean_e_contato) em vez de "não consigo conferir o seu número"; a ml.mesma_pessoa_e_o_jean passa a lê-la;
-- - ml.mesma_pessoa_responder, ml.mesma_pessoa_jean_conta, ml.mesma_pessoa_desfazer e ml.mesma_pessoa_jean_conta_frase:
--   o mesmo de antes, com o motivo e o número do Jean passados à procura e à junção.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. Quem é o Jean ----------
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_quem_e_jean(p_quem_hmac text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN COALESCE(p_quem_hmac, '') !~ '^[0-9a-f]{64}$' THEN 'so_o_jean'
    WHEN p_quem_hmac = (SELECT g.dono_hmac FROM ml.estado_geral g WHERE g.id) THEN 'so_o_jean'
    WHEN EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = p_quem_hmac)
      OR EXISTS (SELECT 1 FROM ml.pessoas p WHERE p.numero_hmac = p_quem_hmac) THEN 'jean_e_contato'
  END;
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_quem_e_jean(text) IS 'Vazio quando o número que o 17 mandou pode decidir a mesma pessoa; so_o_jean para o vazio e o número dela (o dono_hmac); jean_e_contato quando o número do Jean também é um contato ou uma pessoa dela (um teste do site, por exemplo): aí nada se junta, recusa ou desfaz por ele, e o 17 diz isso (DEC-452, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_quem_e_jean(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.mesma_pessoa_e_o_jean(p_quem_hmac text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.mesma_pessoa_quem_e_jean(p_quem_hmac) IS NULL;
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_e_o_jean(text) IS 'Verdadeiro quando a ml.mesma_pessoa_quem_e_jean não acha motivo: o 17 manda o HMAC do número do Jean (o 20 só leva a ele o número do Jean), e o banco recusa o vazio, o número dela (o dono_hmac) e o número que também é contato ou pessoa dela (DEC-452, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_e_o_jean(text) FROM PUBLIC;

-- ---------- 2. A procura e a junção, nunca o número do Jean ----------
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_procurar(p_marca text, p_numero_hmac text, p_campos jsonb, p_jean_hmac text)
RETURNS TABLE (pessoa_id bigint, contato_id bigint, bate text[])
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_nome text := ml.nome_para_juntar(p_campos->>'nome');
  v_primeiro text;
  v_empresa text := ml.nome_para_juntar(p_campos->>'empresa');
  v_email text := NULLIF(lower(btrim(p_campos->>'email')), '');
  v_dono text := (SELECT g.dono_hmac FROM ml.estado_geral g WHERE g.id);
BEGIN
  v_primeiro := split_part(v_nome, ' ', 1);
  RETURN QUERY
  WITH c AS (
    SELECT DISTINCT ON (p.id) p.id AS pid, x.id AS xid, p.numero_hmac,
      (v_nome ~ ' ' AND ml.nome_para_juntar(p.nome) = v_nome) AS bate_nome,
      (v_primeiro IS NOT NULL AND split_part(ml.nome_para_juntar(p.nome), ' ', 1) = v_primeiro) AS bate_primeiro,
      (v_empresa IS NOT NULL AND (ml.nome_para_juntar(e.nome) = v_empresa OR x.empresa_site = v_empresa)) AS bate_empresa,
      (v_email IS NOT NULL AND x.email = v_email) AS bate_email
    FROM ml.pessoas p
    JOIN ml.contatos x ON x.pessoa_id = p.id
    LEFT JOIN ml.empresas e ON e.id = p.empresa_id
    WHERE x.marca = p_marca
      AND x.esquecido_em IS NULL AND x.apagado_em IS NULL AND x.estado <> 'saiu'
      AND p.numero_hmac IS DISTINCT FROM p_numero_hmac
      AND x.numero_hmac IS DISTINCT FROM p_numero_hmac
      -- Nunca o Jean: só o número dele tem o papel dele.
      AND p.numero_hmac IS DISTINCT FROM v_dono
      -- E nunca o número do Jean, que o 17 manda (DEC-452): nem a pessoa, nem o contato.
      AND (p_jean_hmac IS NULL OR (p.numero_hmac IS DISTINCT FROM p_jean_hmac AND x.numero_hmac IS DISTINCT FROM p_jean_hmac))
      AND NOT ml.mesma_pessoa_fora(p.numero_hmac, p_marca)
    ORDER BY p.id, x.ativo DESC, x.id DESC
  )
  SELECT c.pid, c.xid,
         ARRAY_REMOVE(ARRAY[CASE WHEN c.bate_nome OR (c.bate_primeiro AND c.bate_empresa) THEN 'nome' END,
                            CASE WHEN c.bate_empresa THEN 'empresa' END,
                            CASE WHEN c.bate_email THEN 'email' END], NULL)
  FROM c
  -- O nome inteiro, o e-mail, ou o primeiro nome com a empresa; só a empresa é outra pessoa da mesma empresa.
  WHERE c.bate_nome OR c.bate_email OR (c.bate_primeiro AND c.bate_empresa)
  LIMIT 2;
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_procurar(text, text, jsonb, text) IS 'A procura da mesma pessoa só na marca (travas 73, 82): pelo nome inteiro, pelo e-mail ou pelo primeiro nome com a empresa (só a empresa não basta); nunca quem saiu, está na lista, foi esquecido, o número dela (o dono_hmac) nem o número do Jean, quando o 17 o manda (DEC-448, DEC-452, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_procurar(text, text, jsonb, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.mesma_pessoa_procurar(p_marca text, p_numero_hmac text, p_campos jsonb)
RETURNS TABLE (pessoa_id bigint, contato_id bigint, bate text[])
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT * FROM ml.mesma_pessoa_procurar(p_marca, p_numero_hmac, p_campos, NULL);
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_procurar(text, text, jsonb) IS 'A procura sem o número do Jean (a sugestão pelo 21 e pelo 93, que não o têm): a mesma da de 4 argumentos; a junção, só pelo Jean, usa a de 4 (DEC-452, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_procurar(text, text, jsonb) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.mesma_pessoa_juntar(p_marca text, p_contato_novo bigint, p_pessoa bigint, p_jean_hmac text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  -- O número do Jean nunca se junta a ninguém (o da pessoa, o do contato novo e o do contato principal); o número dela
  -- continua recusado na de 3 argumentos (sql/209).
  IF p_jean_hmac IS NOT NULL AND (
       EXISTS (SELECT 1 FROM ml.pessoas p WHERE p.id = p_pessoa AND p.numero_hmac = p_jean_hmac)
    OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.id IN (p_contato_novo, ml.mesma_pessoa_principal(p_marca, p_pessoa)) AND x.numero_hmac = p_jean_hmac)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'numero_do_jean');
  END IF;
  RETURN ml.mesma_pessoa_juntar(p_marca, p_contato_novo, p_pessoa);
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_juntar(text, bigint, bigint, text) IS 'Interna (a ml.mesma_pessoa_responder e a ml.mesma_pessoa_jean_conta): recusa o número do Jean de verdade, o que o 17 manda, e segue para a junção do sql/209 (DEC-452, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_juntar(text, bigint, bigint, text) FROM PUBLIC;

-- ---------- 3. As frases do Jean ----------
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_responder(p_quem_hmac text, p_sugestao bigint, p_resposta text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE s ml.mesma_pessoa_sugestoes; v_contato bigint; v_quem text;
BEGIN
  IF NOT ml.touch_point_ligado('geral.mesma_pessoa') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'desligado'); END IF;
  v_quem := ml.mesma_pessoa_quem_e_jean(p_quem_hmac);
  IF v_quem IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', v_quem); END IF;
  PERFORM ml.mesma_pessoa_vencer();
  SELECT * INTO s FROM ml.mesma_pessoa_sugestoes WHERE id = p_sugestao FOR UPDATE;
  IF s.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_sugestao'); END IF;
  IF s.estado <> 'aberta' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sugestao_' || s.estado); END IF;
  IF p_resposta = 'nao_e' THEN
    UPDATE ml.mesma_pessoa_sugestoes SET estado = 'recusada', fechada_em = now() WHERE id = s.id;
    RETURN jsonb_build_object('ok', true, 'resposta', 'nao_e');
  ELSIF p_resposta = 'e_a_mesma' THEN
    SELECT x.id INTO v_contato FROM ml.contatos x
    WHERE x.numero_hmac = s.numero_novo_hmac AND x.marca = s.marca AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
    ORDER BY x.ativo DESC, x.id DESC LIMIT 1;
    RETURN ml.mesma_pessoa_juntar(s.marca, v_contato, s.pessoa_id, p_quem_hmac);
  END IF;
  RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_invalida');
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_responder(text, bigint, text) IS 'Workflow 17: a resposta do Jean ao aviso ("é a mesma" junta; "não é" fecha, e o par não volta); só do número do Jean, com o geral.mesma_pessoa ligado (DEC-448, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_responder(text, bigint, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.mesma_pessoa_jean_conta(p_quem_hmac text, p_marca text, p_final text, p_campos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_contatos bigint[]; v_pessoas bigint[]; v_hmac text; v_quem text;
BEGIN
  IF NOT ml.touch_point_ligado('geral.mesma_pessoa') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'desligado'); END IF;
  v_quem := ml.mesma_pessoa_quem_e_jean(p_quem_hmac);
  IF v_quem IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', v_quem); END IF;
  IF COALESCE(p_final, '') !~ '^[0-9]{4}$' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'final_invalido'); END IF;
  PERFORM ml.mesma_pessoa_vencer();
  v_contatos := ARRAY(SELECT x.id FROM ml.contatos x
    WHERE x.marca = p_marca AND x.tipo <> 'grupo' AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
      AND right(regexp_replace(COALESCE(x.numero, ''), '\D', '', 'g'), 4) = p_final
    ORDER BY x.ativo DESC, x.id DESC);
  IF (SELECT count(DISTINCT x.numero_hmac) FROM ml.contatos x WHERE x.id = ANY (v_contatos)) <> 1 THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'numero_nao_e_um_so');
  END IF;
  v_hmac := (SELECT x.numero_hmac FROM ml.contatos x WHERE x.id = v_contatos[1]);
  v_pessoas := ARRAY(SELECT f.pessoa_id FROM ml.mesma_pessoa_procurar(p_marca, v_hmac, COALESCE(p_campos, '{}'), p_quem_hmac) f);
  IF cardinality(v_pessoas) <> 1 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'pessoa_nao_e_uma_so'); END IF;
  RETURN ml.mesma_pessoa_juntar(p_marca, v_contatos[1], v_pessoas[1], p_quem_hmac);
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_jean_conta(text, text, text, jsonb) IS 'Workflow 17: o Jean conta quem é o número (o final e o nome); junta só com um número e uma pessoa só na marca; senão devolve o que faltou (DEC-448, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_jean_conta(text, text, text, jsonb) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.mesma_pessoa_desfazer(p_quem_hmac text, p_juncao bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE j ml.mesma_pessoa_juncoes; g jsonb; cn ml.contatos; pn ml.pessoas; v_fila bigint[]; v_quem text;
BEGIN
  IF NOT ml.touch_point_ligado('geral.mesma_pessoa') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'desligado'); END IF;
  v_quem := ml.mesma_pessoa_quem_e_jean(p_quem_hmac);
  IF v_quem IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', v_quem); END IF;
  PERFORM ml.mesma_pessoa_vencer();
  SELECT * INTO j FROM ml.mesma_pessoa_juncoes WHERE id = p_juncao FOR UPDATE;
  IF j.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_juncao'); END IF;
  IF j.guardado IS NULL OR j.contato_id IS NULL OR j.pessoa_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_guardado'); END IF;
  -- Desde a junção, o número novo pode ter conversa em outra marca: separar mexeria nela (trava 73).
  IF EXISTS (SELECT 1 FROM ml.contatos x WHERE x.id <> j.contato_id
             AND (x.numero_hmac IN (j.numero_antigo_hmac, j.numero_novo_hmac) OR x.pessoa_id = j.pessoa_id)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'outra_conversa');
  END IF;
  g := j.guardado;
  cn := jsonb_populate_record(NULL::ml.contatos, g->'cn');
  v_fila := ARRAY(SELECT jsonb_array_elements_text(g->'fila')::bigint);
  -- O guardado sai junto com a junção (antes de tudo, para o número de antes voltar a ser do contato principal); os
  -- bloqueios, a lista e o "não tenho interesse" ficam como estão.
  DELETE FROM ml.mesma_pessoa_juncoes WHERE id = j.id;
  -- O contato principal volta ao número de antes, com a fila que era dele.
  UPDATE ml.contatos SET numero = g->'cp'->>'numero', numero_hmac = g->'cp'->>'numero_hmac', lid_hmac = g->'cp'->>'lid_hmac'
  WHERE id = j.contato_id;
  UPDATE ml.mensagens SET numero_hmac = g->'cp'->>'numero_hmac' WHERE contato_id = j.contato_id AND id = ANY (v_fila);
  UPDATE ml.pessoas SET numero_hmac = g->>'pp_numero_hmac' WHERE id = j.pessoa_id;
  -- A pessoa nova volta, com o que era dela.
  IF jsonb_typeof(g->'pn') = 'object' THEN
    pn := jsonb_populate_record(NULL::ml.pessoas, g->'pn'->'pessoa');
    INSERT INTO ml.pessoas OVERRIDING SYSTEM VALUE SELECT pn.*;
  END IF;
  INSERT INTO ml.contatos OVERRIDING SYSTEM VALUE SELECT cn.*;
  IF jsonb_typeof(g->'pn') = 'object' THEN
    INSERT INTO ml.relacoes OVERRIDING SYSTEM VALUE SELECT (jsonb_populate_record(NULL::ml.relacoes, r)).* FROM jsonb_array_elements(g->'pn'->'relacoes') r;
    UPDATE ml.atividades SET pessoa_id = pn.id WHERE id = ANY (ARRAY(SELECT jsonb_array_elements_text(g->'atividades')::bigint));
    UPDATE ml.notas_pessoa SET pessoa_id = pn.id WHERE id = ANY (ARRAY(SELECT jsonb_array_elements_text(g->'notas')::bigint));
  END IF;
  -- Tudo o que está no número novo (o de antes da junção e o de depois, recebido ou na fila) volta ao contato dele: a
  -- conversa do número novo nunca vai para a pessoa verdadeira.
  UPDATE ml.mensagens SET contato_id = cn.id WHERE contato_id = j.contato_id AND numero_hmac = j.numero_novo_hmac;
  IF jsonb_typeof(g->'campos') = 'object' THEN
    INSERT INTO ml.campos_extraidos SELECT (jsonb_populate_record(NULL::ml.campos_extraidos, g->'campos')).*;
  END IF;
  UPDATE ml.recados SET contato_id = cn.id WHERE id = ANY (ARRAY(SELECT jsonb_array_elements_text(g->'recados')::bigint));
  DELETE FROM ml.origens_do_contato WHERE id = (g->>'origem_id')::bigint;
  DELETE FROM ml.atividades WHERE id = (g->>'atividade_id')::bigint;
  -- A fila de saída dos dois lados fica segurada até o Jean.
  UPDATE ml.contatos SET segurada_em = COALESCE(segurada_em, now()), responder_ao_soltar = NULL WHERE id IN (j.contato_id, cn.id);
  RETURN jsonb_build_object('ok', true, 'final_novo', j.final_novo, 'final_antigo', j.final_antigo, 'segurados', 2);
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_desfazer(text, bigint) IS 'Workflow 17: o Jean desfaz a junção dentro dos 30 dias: cada lado volta ao que era, tudo o que está no número novo volta à pessoa do número novo, as duas conversas ficam seguradas até o Jean, e o guardado sai; nunca reabre o "pare", a lista nem o "não tenho interesse"; com conversa em outra marca, recusa (DEC-448, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_desfazer(text, bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.mesma_pessoa_jean_conta_frase(p_quem_hmac text, p_final text, p_texto text, p_marca text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_marcas text[]; v_marca text; v_hmac text; v_texto text := btrim(regexp_replace(COALESCE(p_texto, ''), '\s+', ' ', 'g'));
  v_campos jsonb[]; v_c jsonb; v_quem text; v_pessoas bigint[]; v_achou bigint[] := '{}'; v_escolhido jsonb;
BEGIN
  IF NOT ml.touch_point_ligado('geral.mesma_pessoa') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'desligado'); END IF;
  v_quem := ml.mesma_pessoa_quem_e_jean(p_quem_hmac);
  IF v_quem IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', v_quem); END IF;
  IF COALESCE(p_final, '') !~ '^[0-9]{4}$' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'final_invalido'); END IF;
  -- O artigo do começo ("o João", "a Lia") não é nome.
  v_texto := regexp_replace(v_texto, '^(o|a)\s+', '', 'i');
  IF v_texto = '' OR length(v_texto) > 200 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'pessoa_nao_e_uma_so'); END IF;
  -- A marca: a que ele disse, ou a única em que o final aparece (trava 73: a procura nunca cruza marcas).
  v_marcas := ARRAY(SELECT DISTINCT x.marca FROM ml.contatos x
    WHERE x.tipo <> 'grupo' AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
      AND right(regexp_replace(COALESCE(x.numero, ''), '\D', '', 'g'), 4) = p_final
      AND (NULLIF(p_marca, '') IS NULL OR x.marca = p_marca));
  IF cardinality(v_marcas) = 0 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'numero_nao_e_um_so'); END IF;
  IF cardinality(v_marcas) > 1 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'qual_marca'); END IF;
  v_marca := v_marcas[1];
  -- O número novo: o mesmo que a ml.mesma_pessoa_jean_conta vai achar (um só, senão ela recusa).
  SELECT x.numero_hmac INTO v_hmac FROM ml.contatos x
  WHERE x.marca = v_marca AND x.tipo <> 'grupo' AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
    AND right(regexp_replace(COALESCE(x.numero, ''), '\D', '', 'g'), 4) = p_final
  ORDER BY x.ativo DESC, x.id DESC LIMIT 1;
  -- As leituras da frase: o nome inteiro; e, a cada "da", "do", "de", "das" ou "dos", o nome antes e a empresa depois.
  v_campos := ARRAY[jsonb_build_object('nome', v_texto)];
  -- Cada ponto de corte conta ("Maria da Silva da Clínica X" tem dois).
  v_campos := v_campos || ARRAY(
    SELECT jsonb_build_object('nome', array_to_string(w[1:i], ' '), 'empresa', array_to_string(w[i + 2:], ' '))
    FROM (SELECT string_to_array(v_texto, ' ') AS w) z, generate_series(1, cardinality(z.w) - 2) i
    WHERE lower(w[i + 1]) IN ('da', 'do', 'de', 'das', 'dos'));
  FOREACH v_c IN ARRAY v_campos LOOP
    v_pessoas := ARRAY(SELECT f.pessoa_id FROM ml.mesma_pessoa_procurar(v_marca, v_hmac, v_c, p_quem_hmac) f);
    IF cardinality(v_pessoas) > 1 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'pessoa_nao_e_uma_so'); END IF;
    IF cardinality(v_pessoas) = 1 THEN
      v_achou := v_achou || v_pessoas[1];
      IF v_escolhido IS NULL THEN v_escolhido := v_c; END IF;
    END IF;
  END LOOP;
  -- Toda leitura que acha alguém tem de achar a mesma pessoa; senão, ela pergunta.
  IF cardinality(ARRAY(SELECT DISTINCT unnest(v_achou))) <> 1 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'pessoa_nao_e_uma_so'); END IF;
  RETURN ml.mesma_pessoa_jean_conta(p_quem_hmac, v_marca, p_final, v_escolhido) || jsonb_build_object('marca', v_marca);
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_jean_conta_frase(text, text, text, text) IS 'Workflow 17: o "o número que termina em NNNN é o fulano" do Jean; acha a marca pelo final (ou a que ele disse) e lê o nome e a empresa da frase de todos os jeitos; só junta (pela ml.mesma_pessoa_jean_conta) quando toda leitura que acha alguém acha a mesma pessoa; senão devolve o que faltou (DEC-452, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_jean_conta_frase(text, text, text, text) FROM PUBLIC;
