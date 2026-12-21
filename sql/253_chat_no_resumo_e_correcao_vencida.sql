-- 253_chat_no_resumo_e_correcao_vencida.sql — O chat do site da AVX no resumo do dia, a correção com o nome dela na
-- "Ler estado" e o aviso ao Jean quando a correção vence (DEC-502; travas 103 e 145; docs/fluxo/chat-site-avx.md,
-- seção 6; docs/fluxo/negocios.md, seção 3.17).
-- O que é:
--   - ml.resumos_a_mandar: a do sql/216, com o "chat_site" no resumo do dia (as conversas no site e quantas deixaram o
--     contato, da ml.chat_site_do_dia), só quando houve conversa; só números;
--   - ml.tipo_do_lote: a do sql/243, que mostra "correcao" no lote que espera o "pode" do Jean pela trava 103 (antes,
--     "recado", o tipo gravado);
--   - ml.vencer_correcoes_avisos: a regra da ml.vencer_correcoes (sql/241), que devolve a missão e o apelido de cada
--     correção que venceu; a ml.vencer_correcoes passa a chamá-la e devolve a contagem, como antes;
--   - ml.vencer_reservas: a do sql/241, que devolve também o aviso "correcao_vencida" (o 09 já manda ao 30 cada linha).
-- Quem usa: o 31 (a ml.resumos_a_mandar), o 30 (o texto da linha do chat e do correcao_vencida), o 18 e o 17 (o tipo do
-- lote, pela ml.ler_estado e pelo resumo) e o 09 (a ml.vencer_reservas, de 15 em 15 minutos).
-- Pode rodar de novo: sim. Só CREATE OR REPLACE. Apaga dado: não. Não manda nada a ninguém.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O resumo do dia com o chat do site (DEC-456, DEC-502) ----------
CREATE OR REPLACE FUNCTION ml.resumos_a_mandar(p_agora timestamptz DEFAULT now())
RETURNS TABLE (tipo text, detalhe text, frases jsonb)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  v_agora timestamp := p_agora AT TIME ZONE 'America/Sao_Paulo';
  v_dia date := (p_agora AT TIME ZONE 'America/Sao_Paulo')::date;
  v_dow int := extract(isodow FROM (p_agora AT TIME ZONE 'America/Sao_Paulo'))::int;
  v_dados jsonb;
  v_chegou jsonb;
  v_chat jsonb;
BEGIN
  DELETE FROM ml.resumos WHERE criado_em < p_agora - interval '90 days';
  IF v_dow = 5 AND v_agora::time >= time '17:40' AND v_agora::time < time '23:00' AND ml.touch_point_ligado('geral.resumo_semana') THEN
    v_dados := ml.resumo_da_semana(v_dia);
    -- Como chegaram, pela boca deles, na semana (DEC-455): por marca, a contagem, quantas batem com o link e a "outra".
    v_chegou := ml.como_chegou_da_semana(v_dia);
    IF v_chegou <> '{}'::jsonb THEN v_dados := v_dados || jsonb_build_object('como_chegou', v_chegou); END IF;
    INSERT INTO ml.resumos (tipo, dia, dados) VALUES ('resumo_semana', v_dia, v_dados) ON CONFLICT (tipo, dia) DO NOTHING;
    IF FOUND THEN
      tipo := 'resumo_semana'; detalhe := v_dados::text; frases := ml.frases_da_semana(v_dia);
      RETURN NEXT;
    END IF;
  END IF;
  IF v_dow BETWEEN 1 AND 5 AND v_agora::time >= time '17:50' AND v_agora::time < time '23:00' AND ml.touch_point_ligado('geral.resumo_dia') THEN
    v_dados := ml.resumo_do_dia(v_dia);
    IF ml.touch_point_ligado('geral.melhorias') THEN v_dados := v_dados || jsonb_build_object('melhorias', ml.melhorias_do_dia(v_dia)); END IF;
    -- Como chegaram, pela boca deles, hoje (DEC-455): por marca, quantos disseram cada fonte.
    v_chegou := ml.como_chegou_do_dia(v_dia);
    IF v_chegou <> '{}'::jsonb THEN v_dados := v_dados || jsonb_build_object('como_chegou', v_chegou); END IF;
    -- O chat do site da AVX (DEC-456, DEC-502): as conversas e quantas deixaram o contato, só com conversa no dia.
    v_chat := ml.chat_site_do_dia(v_dia);
    IF COALESCE((v_chat->>'conversas')::int, 0) > 0 THEN v_dados := v_dados || jsonb_build_object('chat_site', v_chat); END IF;
    INSERT INTO ml.resumos (tipo, dia, dados) VALUES ('resumo_dia', v_dia, v_dados) ON CONFLICT (tipo, dia) DO NOTHING;
    IF FOUND THEN
      tipo := 'resumo_dia'; detalhe := v_dados::text; frases := '[]'::jsonb;
      RETURN NEXT;
    END IF;
  END IF;
END
$fn$;
COMMENT ON FUNCTION ml.resumos_a_mandar(timestamptz) IS 'Workflow 31 (sem argumento, agora; o teste passa a hora): o resumo do dia (dias úteis, a partir das 17h50) e o da semana (sexta, a partir das 17h40), até as 23h, uma vez por dia, com o touch point ligado; com o geral.melhorias ligado, o do dia leva as melhorias; com alguém que disse como chegou, os dois levam o como_chegou; com conversa no chat do site da AVX, o do dia leva o chat_site; só números (seção 7.10 e 3.23.5, DEC-247, DEC-262, DEC-291, DEC-455, DEC-502).';
REVOKE ALL ON FUNCTION ml.resumos_a_mandar(timestamptz) FROM PUBLIC;

-- ---------- 2. A correção com o nome dela na "Ler estado" (DEC-502, trava 103) ----------
-- A correção espera num lote do tipo "recado" (DEC-322); o Jean lia "recado" e achava que era um recado dele.
CREATE OR REPLACE FUNCTION ml.tipo_do_lote(p_lote bigint, p_tipo text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN EXISTS (SELECT 1 FROM ml.indicacoes i WHERE i.lote_id = p_lote) THEN 'indicacao'
              WHEN EXISTS (SELECT 1 FROM ml.correcoes c WHERE c.lote_id = p_lote) THEN 'correcao'
              ELSE p_tipo END;
$fn$;
COMMENT ON FUNCTION ml.tipo_do_lote(bigint, text) IS 'O tipo do lote como o Jean o lê: "indicacao" quando o lote é o da pessoa indicada (ml.indicacoes, DEC-488), "correcao" quando é a resposta segurada que espera o "pode" (ml.correcoes, trava 103, DEC-502), senão o tipo gravado.';
REVOKE ALL ON FUNCTION ml.tipo_do_lote(bigint, text) FROM PUBLIC;

-- ---------- 3. A correção que vence avisa o Jean (DEC-502, travas 103 e 145) ----------
-- A mesma regra da ml.vencer_correcoes do sql/241 (2 dias úteis sem o "pode", o lote em decisão fica para a próxima
-- rodada), devolvendo a missão e o apelido do contato de cada correção que venceu (sem o texto, que não sai).
CREATE OR REPLACE FUNCTION ml.vencer_correcoes_avisos()
RETURNS TABLE (missao_id bigint, apelido text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  v_ids bigint[];
BEGIN
  SELECT array_agg(l.id) INTO v_ids FROM (
    SELECT l.id FROM ml.lotes l JOIN ml.correcoes c ON c.lote_id = l.id
    WHERE NOT l.liberado AND NOT l.recusado AND ml.somar_dias_uteis(l.criado_em, 2) <= now()
    FOR UPDATE OF l SKIP LOCKED) l;
  IF v_ids IS NULL THEN RETURN; END IF;
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'correcao_vencida'
  WHERE lote_id = ANY (v_ids) AND estado IN ('na_fila', 'retida');
  UPDATE ml.lotes SET recusado = true, decidido_em = now() WHERE id = ANY (v_ids);
  RETURN QUERY
    SELECT l.missao_id, ml.apelido_do_contato(c.contato_id)
    FROM ml.lotes l JOIN ml.correcoes c ON c.lote_id = l.id
    WHERE l.id = ANY (v_ids) ORDER BY l.id;
END
$fn$;
COMMENT ON FUNCTION ml.vencer_correcoes_avisos() IS 'A regra da ml.vencer_correcoes (DEC-485, trava 145): a correção sem o "pode" em 2 dias úteis cai sem sair; devolve a missão e o apelido do contato de cada uma, para o aviso correcao_vencida (DEC-502).';
REVOKE ALL ON FUNCTION ml.vencer_correcoes_avisos() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.vencer_correcoes()
RETURNS integer
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT count(*)::integer FROM ml.vencer_correcoes_avisos();
$fn$;
COMMENT ON FUNCTION ml.vencer_correcoes() IS 'A correção que esperava o "pode" do Jean (trava 103) há 2 dias úteis cai sem sair, com a mensagem descartada como "correcao_vencida"; devolve quantas (DEC-485, trava 145). O 09 usa a ml.vencer_reservas, que avisa (DEC-502).';
REVOKE ALL ON FUNCTION ml.vencer_correcoes() FROM PUBLIC;

-- A ml.vencer_reservas do sql/241, que agora devolve o aviso de cada correção que venceu (DEC-502). O resto fica igual.
CREATE OR REPLACE FUNCTION ml.vencer_reservas()
RETURNS TABLE (aviso text, missao_id bigint, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  r ml.reservas;
  c record;
BEGIN
  -- A correção sem o "pode" em 2 dias úteis cai, e o Jean fica sabendo (DEC-485, DEC-502): só o apelido do contato.
  FOR c IN SELECT * FROM ml.vencer_correcoes_avisos() LOOP
    aviso := 'correcao_vencida';
    missao_id := c.missao_id;
    detalhe := COALESCE(c.apelido, 'um contato');
    RETURN NEXT;
  END LOOP;
  -- O lote que o Jean está decidindo agora fica para a próxima rodada (SKIP LOCKED): o ok e o vencimento nunca se
  -- travam um ao outro.
  FOR r IN SELECT rs.* FROM ml.reservas rs JOIN ml.lotes l ON l.id = rs.lote_id
           WHERE rs.estado = 'esperando' AND rs.vence_em <= now() AND NOT l.liberado AND NOT l.recusado
           FOR UPDATE OF rs, l SKIP LOCKED LOOP
    UPDATE ml.reservas SET estado = 'vencida', decidida_em = now() WHERE id = r.id;
    IF r.lote_id IS NOT NULL THEN
      UPDATE ml.lotes SET recusado = true, decidido_em = now() WHERE id = r.lote_id AND NOT liberado AND NOT recusado;
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'reserva_vencida' WHERE lote_id = r.lote_id AND estado = 'na_fila';
    END IF;
    aviso := 'reuniao_vencida';
    missao_id := r.missao_id;
    detalhe := COALESCE((SELECT ml.texto_do_aviso(k.nome, 80) FROM ml.contatos k WHERE k.id = r.contato_id), 'Um contato')
      || ' pediu uma reunião ' || ml.horario_falado(r.inicio);
    RETURN NEXT;
  END LOOP;
  -- As reservas decididas há mais de 6 meses saem, como as conversas (trava 14).
  DELETE FROM ml.reservas WHERE estado <> 'esperando' AND criada_em < now() - interval '6 months';
  -- A exceção do dia que já passou sai (DEC-202).
  DELETE FROM ml.reuniao_excecoes e WHERE e.dia < (now() AT TIME ZONE 'America/Sao_Paulo')::date;
END
$fn$;
COMMENT ON FUNCTION ml.vencer_reservas() IS 'Workflow 09: a reserva sem resposta do Jean em 2 dias úteis cai, sem mandar a confirmação, e devolve o aviso "reuniao_vencida" (DEC-197); a correção sem o "pode" em 2 dias úteis cai também e devolve o aviso "correcao_vencida", com o apelido do contato (DEC-485, DEC-502).';
REVOKE ALL ON FUNCTION ml.vencer_reservas() FROM PUBLIC;
