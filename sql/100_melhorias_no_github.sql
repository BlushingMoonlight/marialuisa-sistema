-- 100_melhorias_no_github.sql — As melhorias no GitHub (o PR seguinte ao PR 20 da fase 6 do plano
-- docs/planos/maria-funcionaria.md; DEC-294; o fluxo na seção 3.13 de `docs/fluxo/negocios.md`; travas 29 e 86). O que
-- o 85 precisa, agora com o token: os PRs que esperam o Jean, vindos do GitHub, com o que saiu da lista; o "não" do Jean
-- gravado (a etiqueta "não do Jean" e nenhuma pergunta de novo); a ordem do ok que venceu dita como tal; e o
-- geral.melhorias construído (desligado até o Jean ligar).
-- Quem usa: o 85 (ml.prs_que_esperam, ml.recusas_a_marcar, ml.recusa_marcada); o 17 (ml.recusar_ultima_ordem e
--   ml.confirmar_ultima_ordem, as de sempre); o 31 (o resumo do dia, pela ml.melhorias_do_dia).
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS, CREATE OR REPLACE e o UPDATE do touch point só quando falta.
-- O que é:
--   - ml.melhorias_prs: o "não" (recusado_em), a etiqueta dele (recusa_marcada_em) e o PR que saiu da lista do GitHub
--     (saiu_em: fechado, com Merge ou sem a etiqueta "espera o Jean").
--   - ml.prs_que_esperam: o que o 85 leu no GitHub; marca o que saiu e, das 8h às 20h, pergunta ao Jean por um PR (o
--     mais antigo, sem ok, sem "não", não perguntado hoje), pela ml.pedir_ok_do_jean.
--   - ml.pedir_ok_do_jean: não pergunta pelo PR que saiu ou que o Jean recusou.
--   - ml.recusar_ultima_ordem (a do 043): o "não" a um ok_do_jean, nos 15 minutos e sem outro aviso dela ao Jean pelo
--     WhatsApp depois da pergunta, grava a recusa.
--   - ml.confirmar_ultima_ordem (a do 044): a vencida diz o comando, para o 17 falar do PR.
--   - ml.recusas_a_marcar, ml.recusa_marcada e a ml.melhorias_do_dia com os recusados de hoje e sem o que saiu.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. O "não" e o PR que saiu
-- ---------------------------------------------------------------------------------------------------------------
ALTER TABLE ml.melhorias_prs ADD COLUMN IF NOT EXISTS recusado_em timestamptz;
ALTER TABLE ml.melhorias_prs ADD COLUMN IF NOT EXISTS recusa_marcada_em timestamptz;
ALTER TABLE ml.melhorias_prs ADD COLUMN IF NOT EXISTS saiu_em timestamptz;
COMMENT ON COLUMN ml.melhorias_prs.recusado_em IS 'Quando o Jean disse "não" à ordem deste PR: ela não pergunta mais, e o 85 põe a etiqueta "não do Jean" (DEC-294).';
COMMENT ON COLUMN ml.melhorias_prs.recusa_marcada_em IS 'Quando o 85 pôs a etiqueta "não do Jean" no PR.';
COMMENT ON COLUMN ml.melhorias_prs.saiu_em IS 'Quando o PR saiu da lista do GitHub (fechado, com Merge ou sem a etiqueta "espera o Jean"); volta a vazio se ele voltar à lista.';

-- O 85 leu no GitHub os PRs abertos com a etiqueta "espera o Jean" (p_abertos: [{"pr", "titulo"}]; vazio se a leitura
-- falhou, e então nada sai da lista). Das 8h às 20h, pergunta por um.
CREATE OR REPLACE FUNCTION ml.prs_que_esperam(p_abertos jsonb, p_agora timestamptz DEFAULT now())
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_prs integer[]; x record; r jsonb; v_hora int := extract(hour FROM (p_agora AT TIME ZONE 'America/Sao_Paulo'))::int;
BEGIN
  IF NOT ml.touch_point_ligado('geral.melhorias') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'desligado'); END IF;
  IF p_abertos IS NULL OR jsonb_typeof(p_abertos) <> 'array' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_leitura'); END IF;
  SELECT COALESCE(array_agg((e->>'pr')::int), '{}') INTO v_prs
  FROM jsonb_array_elements(p_abertos) e WHERE COALESCE(e->>'pr', '') ~ '^[0-9]{1,9}$';
  -- O que saiu da lista; o que voltou, volta.
  UPDATE ml.melhorias_prs SET saiu_em = p_agora WHERE saiu_em IS NULL AND NOT (pr = ANY (v_prs));
  UPDATE ml.melhorias_prs SET saiu_em = NULL WHERE saiu_em IS NOT NULL AND pr = ANY (v_prs);
  IF v_hora < 8 OR v_hora >= 20 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'fora_do_horario'); END IF;
  -- Um por vez: o mais antigo que ainda espera o Jean.
  FOR x IN
    SELECT (e->>'pr')::int AS pr, COALESCE(e->>'titulo', '') AS titulo
    FROM jsonb_array_elements(p_abertos) e
    WHERE COALESCE(e->>'pr', '') ~ '^[0-9]{1,9}$'
      AND NOT EXISTS (SELECT 1 FROM ml.melhorias_prs p WHERE p.pr = (e->>'pr')::int
                        AND (p.ok_em IS NOT NULL OR p.recusado_em IS NOT NULL
                             OR (p.perguntado_em AT TIME ZONE 'America/Sao_Paulo')::date = (p_agora AT TIME ZONE 'America/Sao_Paulo')::date))
    ORDER BY 1
    LIMIT 1
  LOOP
    r := ml.pedir_ok_do_jean(x.pr, x.titulo, p_agora);
    RETURN r || jsonb_build_object('pr', x.pr, 'titulo', (SELECT p.titulo FROM ml.melhorias_prs p WHERE p.pr = x.pr));
  END LOOP;
  RETURN jsonb_build_object('ok', false, 'motivo', 'nada_a_perguntar');
END
$fn$;
COMMENT ON FUNCTION ml.prs_que_esperam(jsonb, timestamptz) IS 'Workflow 85, de hora em hora: os PRs abertos com a etiqueta "espera o Jean", lidos no GitHub; marca o que saiu da lista e, das 8h às 20h, pede o ok do Jean a um (o mais antigo sem ok, sem "não" e não perguntado hoje); devolve o texto que o 30 manda (DEC-294, trava 29).';
REVOKE ALL ON FUNCTION ml.prs_que_esperam(jsonb, timestamptz) FROM PUBLIC;

-- A do 099, sem perguntar pelo PR que saiu ou que o Jean recusou.
CREATE OR REPLACE FUNCTION ml.pedir_ok_do_jean(p_pr integer, p_titulo text, p_agora timestamptz DEFAULT now())
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_tit text := left(btrim(regexp_replace(regexp_replace(COALESCE(p_titulo, ''), '[^[:alnum:][:space:].,:()/-]', ' ', 'g'), '\s+', ' ', 'g')), 120);
  p ml.melhorias_prs; r jsonb;
BEGIN
  IF NOT ml.touch_point_ligado('geral.melhorias') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'desligado'); END IF;
  IF p_pr IS NULL OR p_pr <= 0 OR v_tit = '' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'pr_invalido'); END IF;
  INSERT INTO ml.melhorias_prs (pr, titulo) VALUES (p_pr, v_tit) ON CONFLICT (pr) DO UPDATE SET titulo = EXCLUDED.titulo;
  SELECT * INTO p FROM ml.melhorias_prs WHERE pr = p_pr FOR UPDATE;
  IF p.ok_em IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_tem_ok'); END IF;
  IF p.recusado_em IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'recusado'); END IF;
  IF p.saiu_em IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'saiu'); END IF;
  IF p.perguntado_em IS NOT NULL AND (p.perguntado_em AT TIME ZONE 'America/Sao_Paulo')::date = (p_agora AT TIME ZONE 'America/Sao_Paulo')::date THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'ja_perguntou_hoje');
  END IF;
  -- Uma ordem do Jean esperando o "pode" não é descartada por esta: ela pergunta na próxima volta.
  IF EXISTS (SELECT 1 FROM ml.ordens_pendentes o WHERE o.usada_em IS NULL AND NOT o.descartada AND o.expira_em > p_agora) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'ordem_esperando');
  END IF;
  r := ml.criar_ordem_pendente('ok_do_jean', jsonb_build_object('pr', p_pr));
  IF NOT COALESCE((r->>'ok')::boolean, false) THEN RETURN r; END IF;
  UPDATE ml.melhorias_prs SET perguntado_em = p_agora WHERE pr = p_pr;
  RETURN jsonb_build_object('ok', true, 'pr', p_pr,
    'texto', 'Abri o PR ' || p_pr || ' (' || v_tit || '). É de risco alto, então espera você. Posso seguir? Se puder, responda pode em 15 minutos. Se responder não, ele fica parado de vez. Sem resposta, pergunto de novo amanhã.');
END
$fn$;
COMMENT ON FUNCTION ml.pedir_ok_do_jean(integer, text, timestamptz) IS 'Workflow 85 (pela ml.prs_que_esperam): o PR de risco alto que espera o Jean vira a ordem que espera o "pode" (15 minutos), uma vez por dia, sem descartar uma ordem do Jean que espera, e nunca pelo PR que saiu ou que o Jean recusou; devolve o texto ao Jean (seção 3.13, DEC-291, DEC-294, trava 29).';
REVOKE ALL ON FUNCTION ml.pedir_ok_do_jean(integer, text, timestamptz) FROM PUBLIC;

-- A do 043, com o "não" ao ok_do_jean gravado (DEC-294): ela não pergunta mais por esse PR. Como a recusa não tem
-- volta, só vale o "não" nos 15 minutos, sem nada do Jean no meio (a mensagem nova dele descarta a ordem) e sem outro
-- aviso dela pelo WhatsApp depois da pergunta (o "não" seria a outra coisa). Fora disso, a ordem só é descartada, e ela
-- pergunta de novo amanhã.
CREATE OR REPLACE FUNCTION ml.recusar_ultima_ordem()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE o ml.ordens_pendentes; v_pr integer;
BEGIN
  SELECT * INTO o FROM ml.ordens_pendentes ORDER BY id DESC LIMIT 1 FOR UPDATE;
  -- A última já rodou há pouco: o "não" chegou tarde, e ela diz como parar (pausar a missão ou o "parar tudo").
  IF FOUND AND o.usada_em IS NOT NULL AND o.usada_em > now() - interval '30 minutes' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'ja_confirmada', 'comando', o.comando);
  END IF;
  IF FOUND AND o.comando = 'ok_do_jean' AND o.usada_em IS NULL AND NOT o.descartada AND o.expira_em >= now()
     AND COALESCE(o.campos->>'pr', '') ~ '^[0-9]{1,9}$'
     AND NOT EXISTS (SELECT 1 FROM ml.avisos a WHERE a.canal = 'whatsapp' AND a.evento <> 'ok_do_jean' AND a.enviado_em > o.criada_em) THEN
    v_pr := (o.campos->>'pr')::integer;
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    UPDATE ml.melhorias_prs SET recusado_em = now() WHERE pr = v_pr AND recusado_em IS NULL AND ok_em IS NULL;
    RETURN jsonb_build_object('ok', true, 'comando', o.comando, 'pr', v_pr);
  END IF;
  IF NOT FOUND OR o.usada_em IS NOT NULL OR o.descartada OR o.expira_em < now() THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'nada_esperando');
  END IF;
  UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
  RETURN jsonb_build_object('ok', true, 'comando', o.comando);
END
$fn$;
COMMENT ON FUNCTION ml.recusar_ultima_ordem() IS 'Workflow 17: o "não", "deixa" ou "cancela" do Jean descarta a ordem que espera o "pode"; a que já rodou há pouco diz ja_confirmada; o "não" ao ok de um PR (nos 15 minutos, sem outro aviso dela no meio) fica gravado, e ela não pergunta mais por ele (DEC-124, DEC-170, DEC-294).';
REVOKE ALL ON FUNCTION ml.recusar_ultima_ordem() FROM PUBLIC;

-- A do 044, com o comando na ordem vencida (DEC-294): o 17 diz que pergunta de novo amanhã, no ok de um PR.
CREATE OR REPLACE FUNCTION ml.confirmar_ultima_ordem(p_forte boolean DEFAULT true, p_reacao_a text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE o ml.ordens_pendentes;
BEGIN
  -- A última ordem, qualquer que seja: se foi descartada (por uma mensagem nova do Jean ou uma ordem nova), não há o que
  -- confirmar.
  SELECT * INTO o FROM ml.ordens_pendentes ORDER BY id DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND OR o.descartada THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nada_esperando'); END IF;
  IF o.usada_em IS NOT NULL THEN
    IF o.usada_em <= now() - interval '30 minutes' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nada_esperando'); END IF;
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'ja_confirmada',
                              'situacao', ml.ordem_repetida(o.comando, o.campos));
  END IF;
  IF o.expira_em < now() THEN
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    RETURN jsonb_build_object('ok', false, 'motivo', 'vencida', 'comando', o.comando);
  END IF;
  -- A mensagem já saiu (ou está para sair) enquanto a ordem esperava (trava 35): não roda de novo.
  IF ml.ordem_repetida(o.comando, o.campos) IS NOT NULL THEN
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'repetida', 'situacao', ml.ordem_repetida(o.comando, o.campos));
  END IF;
  -- O esquecer não tem volta: só o sim forte escrito ("pode", "manda", "sim", "confirmo") o confirma; o sim fraco e o
  -- joinha, digitado ou como reação, nunca, nem logo depois do "Pode?". Ela pede o "pode", e a ordem continua esperando
  -- (DEC-171).
  IF o.comando = 'esquecer' AND (NOT COALESCE(p_forte, true) OR p_reacao_a IS NOT NULL) THEN
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'so_sim_forte');
  END IF;
  -- O sim fraco ("ok", "beleza", "certo", "show", o joinha) só confirma se o "Pode?" desta ordem foi a última mensagem
  -- dela ao Jean; senão ela pergunta de novo, e a ordem continua esperando (DEC-154, DEC-155).
  -- A reação de joinha só vale na própria mensagem do "Pode?" (DEC-155): a outra mensagem, ela pergunta de novo.
  IF (NOT COALESCE(p_forte, true) AND NOT ml.pode_foi_a_ultima(o.criada_em))
     OR (p_reacao_a IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ml.ultima_ao_jean u WHERE u.um = 1 AND u.msg_id = p_reacao_a)) THEN
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'perguntar_de_novo');
  END IF;
  UPDATE ml.ordens_pendentes SET usada_em = now() WHERE id = o.id;
  RETURN jsonb_build_object('ok', true, 'comando', o.comando, 'campos', o.campos);
END
$fn$;
COMMENT ON FUNCTION ml.confirmar_ultima_ordem(boolean, text) IS 'Workflow 17: o sim confirma a última ordem que espera, em 15 minutos; o sim fraco, só se o "Pode?" foi a última mensagem dela ao Jean, e a reação, só na mensagem do "Pode?"; o esquecer, só o sim forte; a vencida diz o comando (DEC-097, DEC-124, DEC-154, DEC-155, DEC-170, DEC-171, DEC-294).';
REVOKE ALL ON FUNCTION ml.confirmar_ultima_ordem(boolean, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.recusas_a_marcar()
RETURNS TABLE (pr integer)
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p.pr FROM ml.melhorias_prs p
  WHERE p.recusado_em IS NOT NULL AND p.recusa_marcada_em IS NULL AND p.saiu_em IS NULL AND ml.touch_point_ligado('geral.melhorias')
  ORDER BY p.pr;
$fn$;
COMMENT ON FUNCTION ml.recusas_a_marcar() IS 'Workflow 85: os PRs que o Jean recusou e ainda não têm a etiqueta "não do Jean"; a rodada diária fecha o PR com o motivo (DEC-294).';
REVOKE ALL ON FUNCTION ml.recusas_a_marcar() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.recusa_marcada(p_pr integer)
RETURNS boolean
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  UPDATE ml.melhorias_prs SET recusa_marcada_em = now() WHERE pr = p_pr AND recusado_em IS NOT NULL AND recusa_marcada_em IS NULL RETURNING true;
$fn$;
COMMENT ON FUNCTION ml.recusa_marcada(integer) IS 'Workflow 85: a etiqueta "não do Jean" entrou no PR (DEC-294).';
REVOKE ALL ON FUNCTION ml.recusa_marcada(integer) FROM PUBLIC;

-- A do 099: o que espera o Jean sem o que saiu nem o recusado; e os recusados de hoje.
CREATE OR REPLACE FUNCTION ml.melhorias_do_dia(p_dia date)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH dia AS (
    SELECT (p_dia::timestamp AT TIME ZONE 'America/Sao_Paulo') AS de, ((p_dia + 1)::timestamp AT TIME ZONE 'America/Sao_Paulo') AS ate)
  SELECT jsonb_build_object(
    -- Os pedidos que viraram Issue hoje.
    'pedi', COALESCE((SELECT jsonb_agg(m.issue ORDER BY m.issue) FROM ml.melhorias m, dia d
                      WHERE m.issue_em >= d.de AND m.issue_em < d.ate AND m.sinal <> 'tecnico'), '[]'::jsonb),
    'tecnicos', (SELECT count(*) FROM ml.melhorias m, dia d WHERE m.issue_em >= d.de AND m.issue_em < d.ate AND m.sinal = 'tecnico'),
    -- Os PRs que esperam o Jean (sem o ok, sem o "não" e ainda na lista do GitHub), os que ele liberou e os que recusou hoje.
    'esperam', COALESCE((SELECT jsonb_agg(p.pr ORDER BY p.pr) FROM ml.melhorias_prs p
                         WHERE p.ok_em IS NULL AND p.recusado_em IS NULL AND p.saiu_em IS NULL), '[]'::jsonb),
    'liberados', COALESCE((SELECT jsonb_agg(p.pr ORDER BY p.pr) FROM ml.melhorias_prs p, dia d WHERE p.ok_em >= d.de AND p.ok_em < d.ate), '[]'::jsonb),
    'recusados', COALESCE((SELECT jsonb_agg(p.pr ORDER BY p.pr) FROM ml.melhorias_prs p, dia d WHERE p.recusado_em >= d.de AND p.recusado_em < d.ate), '[]'::jsonb));
$fn$;
COMMENT ON FUNCTION ml.melhorias_do_dia(date) IS 'O resumo do dia (DEC-291, DEC-294): os pedidos que viraram Issue hoje, os registros técnicos, os PRs que esperam o Jean (sem o que saiu da lista nem o recusado), os que ele liberou e os que recusou; só números.';
REVOKE ALL ON FUNCTION ml.melhorias_do_dia(date) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. O geral.melhorias construído, desligado até o Jean ligar ("liga geral.melhorias")
-- ---------------------------------------------------------------------------------------------------------------
UPDATE ml.touch_points SET construido = true, mudado_em = now(), mudado_por = 'pr',
       o_que = 'os pedidos de melhoria dela como Issue e o ok do Jean aos PRs de risco alto (seção 3.13; o 85, com o token)'
WHERE nome = 'geral.melhorias' AND NOT construido;
