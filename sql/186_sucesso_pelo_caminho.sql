-- 186_sucesso_pelo_caminho.sql — O sucesso conta só para a falha aberta cujo nó rodou nessa execução (DEC-412, trava 125).
-- O que é: muda em parte a DEC-405 (sql/185), que contava o sucesso pelo número do workflow: o caminho diário que falhava
--   ganhava os sucessos do outro gatilho (e o subworkflow e o webhook de muitas ações, os dos outros caminhos). Agora a
--   conta é da falha (ml.falhas.sucessos_seguidos e sucessos_execucoes); o nó já era guardado (ml.falhas.no, pelo 01).
--   ml.marcar_sucesso(workflow, execução, nós): soma um sucesso, uma vez por execução, em cada falha aberta do workflow
--   cujo nó está na lista dos que rodaram ({"rodaram","fora"} em JSON, limpos como no 01); a falha sem nó conta pelo
--   workflow, e também a do nó fora de qualquer caminho até o sinal (o "Parar com alerta", o "Devolver o resultado"),
--   que vem na lista fixa "fora". A de dois argumentos (o sinal antigo, até a publicação trocar) só conta para a sem
--   nó. A ml.registrar_falha zera a conta da falha que se repetiu; a ml.vigiar_falhas_e_comandos fecha a falha com 3 dela. A chave rodou_bem de
--   ml.estado_workflows deixa de ser usada (as linhas ficam).
-- Quem usa: o 01 e o "Anotar que rodou bem" de todos os workflows (gerado pelo scripts/sinal_caminho.mjs).
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS e CREATE OR REPLACE.
-- Apaga dado: não. As falhas abertas começam com a conta em zero: precisam de 3 sucessos do caminho delas.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.falhas ADD COLUMN IF NOT EXISTS sucessos_seguidos smallint NOT NULL DEFAULT 0
  CHECK (sucessos_seguidos BETWEEN 0 AND 999);
ALTER TABLE ml.falhas ADD COLUMN IF NOT EXISTS sucessos_execucoes text NOT NULL DEFAULT ''
  CHECK (length(sucessos_execucoes) <= 124);
COMMENT ON COLUMN ml.falhas.sucessos_seguidos IS 'Quantos sucessos seguidos do caminho desta falha (o nó dela rodou e o caminho chegou ao fim), depois da última vez que ela se repetiu; 3 fecham (DEC-405, DEC-412).';
COMMENT ON COLUMN ml.falhas.sucessos_execucoes IS 'Os ids das 3 últimas execuções que contaram para esta falha, separados por vírgula: a mesma execução conta uma vez (DEC-405). Só os ids, nada de conversa.';

-- O sinal com os nós: soma um sucesso em cada falha aberta do workflow cujo nó rodou nessa execução (ou sem nó).
CREATE OR REPLACE FUNCTION ml.marcar_sucesso(p_workflow smallint, p_execucao text, p_nos text)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_exec text := left(regexp_replace(COALESCE(p_execucao, ''), '[^A-Za-z0-9-]', '', 'g'), 40);
  v_nos  text[];
  v_fora text[];
  v_json jsonb;
BEGIN
  -- A lista vem do n8n como {"rodaram": [...], "fora": [...]}: os nós do caminho que rodaram nesta execução e os nós fora
  -- de qualquer caminho até o sinal (o "Parar com alerta", o "Devolver o resultado"), cuja falha conta pelo workflow
  -- inteiro, como a sem nó. Um array sozinho vale como "rodaram"; o que não for isso vale como listas vazias.
  BEGIN
    v_json := p_nos::jsonb;
    IF jsonb_typeof(v_json) = 'array' THEN v_json := jsonb_build_object('rodaram', v_json); END IF;
    IF jsonb_typeof(v_json) <> 'object' THEN v_json := '{}'; END IF;
    SELECT COALESCE(array_agg(left(x, 120)), '{}') INTO v_nos FROM jsonb_array_elements_text(
      CASE WHEN jsonb_typeof(v_json -> 'rodaram') = 'array' THEN v_json -> 'rodaram' ELSE '[]'::jsonb END) x;
    SELECT COALESCE(array_agg(left(x, 120)), '{}') INTO v_fora FROM jsonb_array_elements_text(
      CASE WHEN jsonb_typeof(v_json -> 'fora') = 'array' THEN v_json -> 'fora' ELSE '[]'::jsonb END) x;
  EXCEPTION WHEN others THEN
    v_nos := '{}'; v_fora := '{}';
  END;
  UPDATE ml.falhas fa SET
    sucessos_seguidos = least(fa.sucessos_seguidos + 1, 999),
    sucessos_execucoes = array_to_string(
      (ARRAY[v_exec] || (string_to_array(NULLIF(fa.sucessos_execucoes, ''), ',')))[1:3], ',')
  WHERE fa.resolvida_em IS NULL
    AND fa.workflow_nome ~ '^[0-9]{2} - '
    AND substring(fa.workflow_nome FROM 1 FOR 2)::smallint = p_workflow
    AND (fa.no = '' OR fa.no = ANY (v_nos) OR fa.no = ANY (v_fora))
    -- A mesma execução (entre as 3 últimas desta falha) não conta de novo: A, B, A soma 2.
    AND NOT (v_exec <> '' AND v_exec = ANY (string_to_array(fa.sucessos_execucoes, ',')));
END
$fn$;
COMMENT ON FUNCTION ml.marcar_sucesso(smallint, text, text) IS 'O nó "Anotar que rodou bem" (DEC-405, DEC-412, trava 125): com o id da execução e {"rodaram","fora"}, soma um sucesso seguido só na falha aberta do workflow cujo nó rodou (a sem nó e a de nó fora de qualquer caminho até o sinal, pelo workflow), uma vez por execução; 3 seguidos fecham.';
REVOKE ALL ON FUNCTION ml.marcar_sucesso(smallint, text, text) FROM PUBLIC;

-- O sinal antigo (sem os nós), enquanto a publicação não troca todos: só a falha sem nó, que não tem caminho.
CREATE OR REPLACE FUNCTION ml.marcar_sucesso(p_workflow smallint, p_execucao text)
RETURNS void
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.marcar_sucesso(p_workflow, p_execucao, '{}');
$fn$;
COMMENT ON FUNCTION ml.marcar_sucesso(smallint, text) IS 'O sinal antigo, sem os nós (DEC-412): conta só para a falha aberta sem nó; a de um caminho espera o sinal novo.';
REVOKE ALL ON FUNCTION ml.marcar_sucesso(smallint, text) FROM PUBLIC;

-- A falha grava como antes (sql/065, sql/185) e zera a conta dela mesma: a falha no meio zera.
CREATE OR REPLACE FUNCTION ml.registrar_falha(p_workflow_nome text, p_no text, p_tipo text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_nome text := left(COALESCE(NULLIF(trim(p_workflow_nome), ''), '(sem nome)'), 120);
  v_no   text := left(COALESCE(trim(p_no), ''), 120);
  v_tipo text := left(COALESCE(NULLIF(trim(p_tipo), ''), 'Erro'), 200);
  v_id   bigint;
  v_nova boolean;
BEGIN
  INSERT INTO ml.falhas (workflow_nome, no, tipo)
  VALUES (v_nome, v_no, v_tipo)
  ON CONFLICT (workflow_nome, tipo) WHERE resolvida_em IS NULL
  DO UPDATE SET vezes = ml.falhas.vezes + 1, ultima_em = now(),
                no = CASE WHEN EXCLUDED.no <> '' THEN EXCLUDED.no ELSE ml.falhas.no END,
                sucessos_seguidos = 0, sucessos_execucoes = ''
  RETURNING id, (xmax = 0) INTO v_id, v_nova;
  RETURN jsonb_build_object('id', v_id, 'nova', v_nova);
END
$fn$;
COMMENT ON FUNCTION ml.registrar_falha(text, text, text) IS 'Workflow 01: grava a falha só com onde (o workflow e o último nó que falhou) e o tipo; diz se ela abriu agora (nova) (DEC-234); zera os sucessos seguidos dela (DEC-405, DEC-412).';
REVOKE ALL ON FUNCTION ml.registrar_falha(text, text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.vigiar_falhas_e_comandos()
RETURNS TABLE (evento text, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  f       record;
  v_qtos  integer;
BEGIN
  -- Voltou a funcionar só quando o caminho da falha rodou bem 3 vezes seguidas depois dela, sem ela no meio (DEC-405,
  -- DEC-412): a conta é da própria falha, e só o sucesso em que o nó dela rodou soma. Uma vez só: fecha no UPDATE.
  FOR f IN UPDATE ml.falhas fa SET resolvida_em = now()
           WHERE fa.resolvida_em IS NULL AND fa.workflow_nome ~ '^[0-9]{2} - ' AND fa.sucessos_seguidos >= 3
           RETURNING fa.workflow_nome, fa.tipo, fa.no LOOP
    IF f.workflow_nome NOT LIKE '30 - %' THEN
      evento := 'falha_voltou';
      detalhe := left(f.workflow_nome || ' (' || f.tipo || ')' || CASE WHEN f.no <> '' THEN ' no nó ' || f.no ELSE '' END, 200);
      RETURN NEXT;
    END IF;
  END LOOP;
  -- A do próprio 30 nunca avisa (DEC-038; o e-mail da falha nova é do 01, DEC-402): fecha em silêncio, como antes.
  UPDATE ml.falhas SET resolvida_em = now()
  WHERE resolvida_em IS NULL AND workflow_nome LIKE '30 - %' AND ultima_em <= now() - interval '5 hours 55 minutes';
  -- A que se repetiu depois do último aviso, que foi há 6 horas ou mais, continua (DEC-162), com o nó (DEC-234). A que
  -- não se repete fica aberta e calada até o caminho dela rodar bem (DEC-405, DEC-412).
  FOR f IN UPDATE ml.falhas SET avisada_em = now()
           WHERE resolvida_em IS NULL AND ultima_em > COALESCE(avisada_em, primeira_em)
             AND COALESCE(avisada_em, primeira_em) <= now() - interval '5 hours 55 minutes'
           RETURNING workflow_nome, tipo, vezes, no LOOP
    IF f.workflow_nome NOT LIKE '30 - %' THEN
      evento := 'falha_continua';
      detalhe := left(f.workflow_nome || ' (' || f.tipo || ') ' || f.vezes || ' vezes'
                      || CASE WHEN f.no <> '' THEN ', no nó ' || f.no ELSE '' END, 200);
      RETURN NEXT;
    END IF;
  END LOOP;
  -- Os comandos da última hora: passou de 20, avisa no máximo uma vez por hora (DEC-163).
  SELECT count(*) INTO v_qtos FROM ml.comandos c WHERE c.quando > now() - interval '1 hour';
  IF v_qtos > 20 THEN
    INSERT INTO ml.estado_workflows (workflow, chave, valor, atualizado_em)
    VALUES (1, 'aviso_comandos', v_qtos::text, now())
    ON CONFLICT (workflow, chave) DO UPDATE SET valor = EXCLUDED.valor, atualizado_em = EXCLUDED.atualizado_em
      WHERE ml.estado_workflows.atualizado_em <= now() - interval '55 minutes';
    IF FOUND THEN evento := 'comandos_demais'; detalhe := v_qtos::text; RETURN NEXT; END IF;
  END IF;
END
$fn$;
COMMENT ON FUNCTION ml.vigiar_falhas_e_comandos() IS 'Workflow 01, de hora em hora: a falha que voltou a funcionar só com 3 sucessos seguidos do caminho dela (DEC-405, DEC-412, trava 125), a que continua (a cada 6 horas, só enquanto se repete; DEC-162, DEC-234) e os comandos demais numa hora (DEC-163).';
REVOKE ALL ON FUNCTION ml.vigiar_falhas_e_comandos() FROM PUBLIC;
