-- 287_falha_que_nao_se_repete.sql — A falha aberta que não se repete fecha sozinha, sem esconder a que continua (DEC-538, trava
-- 125).
--
-- O que é: a regra inteira fica na ml.regra_que_fecha. A falha fecha:
--   (a) pelo caminho dela: 3 sucessos seguidos (DEC-405, DEC-412), ou 1 sucesso e 24 horas sem se repetir. A que pode ter deixado
--       alguém para trás (ml.efeito_da_falha, DEC-525) só fecha assim, e os 3 sucessos valem com 1 hora sem se repetir, ou 24
--       horas se ela já fechou e voltou no último dia. A dela num nó fora do caminho (o "Parar com alerta") ou sem nó só conta
--       o sucesso em que o nó de prova rodou (ml.prova_da_falha), nunca um pedido recusado ou de robô;
--   (b) a técnica, com o workflow rodando bem por outro caminho e 8 dias sem se repetir;
--   (c) a dos workflows sem o sinal (07, 08, 18 e 84), com 48 horas sem se repetir.
--   Em (b) e (c), nunca menos que o dobro do intervalo entre as repetições. A que nunca mais roda fica aberta e calada, como antes.
--   A regra que fechou fica em ml.falhas.fechada_por, e o 30 a lê (ml.como_fechou) para dizer só o que aconteceu.
-- Quem usa: o "Anotar que rodou bem" de todos (ml.marcar_sucesso), o 01 (ml.registrar_falha e, de hora em hora,
--   ml.vigiar_falhas_e_comandos) e o 30 (ml.como_fechou).
-- Pode rodar de novo: sim (ADD COLUMN IF NOT EXISTS, CREATE OR REPLACE).
-- Apaga dado: não. Muda dado de produção: não no Merge; daí em diante, o 01 fecha as falhas pela regra.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.falhas ADD COLUMN IF NOT EXISTS sucesso_workflow_em timestamptz;
COMMENT ON COLUMN ml.falhas.sucesso_workflow_em IS 'O último sucesso do workflow depois da falha, por qualquer caminho (DEC-538); volta a vazio quando ela se repete.';

ALTER TABLE ml.falhas ADD COLUMN IF NOT EXISTS fechada_por text CHECK (fechada_por IN ('caminho', 'outro_caminho', 'sem_sinal'));
COMMENT ON COLUMN ml.falhas.fechada_por IS 'A regra que fechou a falha (DEC-538): caminho (o dela rodou bem), outro_caminho (só o workflow, e ela não se repetiu) ou sem_sinal (só não se repetiu); vazio nas de antes e na do 30.';

CREATE OR REPLACE FUNCTION ml.regra_que_fecha(f ml.falhas)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN f.sucessos_seguidos >= 1 AND f.ultima_em <= now() - interval '24 hours' THEN 'caminho'
    -- A que pode ter deixado alguém para trás: só pelo caminho dela, e sem abrir e fechar várias vezes no mesmo dia.
    WHEN x.efeito THEN
      CASE WHEN f.sucessos_seguidos >= 3 AND f.ultima_em <= now() - CASE
             WHEN EXISTS (SELECT 1 FROM ml.falhas a WHERE a.workflow_nome = f.workflow_nome AND a.tipo = f.tipo AND a.id <> f.id
                            AND a.resolvida_em > now() - interval '24 hours') THEN interval '24 hours' ELSE interval '1 hour' END THEN 'caminho' END
    WHEN f.sucessos_seguidos >= 3 THEN 'caminho'
    WHEN f.sucesso_workflow_em > f.ultima_em THEN CASE WHEN f.ultima_em <= now() - GREATEST(interval '8 days', x.dobro) THEN 'outro_caminho' END
    WHEN f.workflow_nome ~ '^(07|08|18|84) - ' THEN CASE WHEN f.ultima_em <= now() - GREATEST(interval '48 hours', x.dobro) THEN 'sem_sinal' END
  END
  -- O dobro do intervalo médio entre as repetições: a que falha toda semana não fecha entre uma falha e outra.
  FROM (SELECT CASE WHEN f.vezes > 1 THEN (f.ultima_em - f.primeira_em) * 2 / (f.vezes - 1) ELSE interval '0' END AS dobro,
               ml.efeito_da_falha(f.workflow_nome || ' (x) no nó ' || f.no) IS NOT NULL AS efeito) x;
$fn$;
COMMENT ON FUNCTION ml.regra_que_fecha(ml.falhas) IS 'Por qual regra a falha aberta fecha agora (DEC-538, trava 125), ou vazio: caminho, outro_caminho (só a técnica) ou sem_sinal (07, 08, 18 e 84).';
REVOKE ALL ON FUNCTION ml.regra_que_fecha(ml.falhas) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.como_fechou(p_evento text, p_detalhe text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_evento = 'falha_voltou' THEN (
    SELECT f.fechada_por FROM ml.falhas f
    WHERE f.resolvida_em > now() - interval '1 hour' AND ml.chave_da_falha(f.workflow_nome || ' (' || f.tipo || ')') = ml.chave_da_falha(p_detalhe)
    ORDER BY f.resolvida_em DESC, f.id DESC LIMIT 1) END;
$fn$;
COMMENT ON FUNCTION ml.como_fechou(text, text) IS 'Workflow 30, no "voltou": por qual regra a ml.vigiar_falhas_e_comandos fechou a falha, para o texto dizer só o que aconteceu (DEC-538).';
REVOKE ALL ON FUNCTION ml.como_fechou(text, text) FROM PUBLIC;

-- Uma linha por nó, lida também pelo scripts/conferir_n8n.mjs, que cobra a linha de todo nó fora do caminho com efeito.
CREATE OR REPLACE FUNCTION ml.prova_da_falha(p_workflow text, p_no text, p_nos text[])
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM (VALUES
    -- Sem nó: o passo que prova que o workflow voltou a fazer o que a falha pode ter perdido.
    ('20', '', ARRAY['Decidir']),
    ('21', '', ARRAY['Gravar a resposta']),
    ('22', '', ARRAY['Marcar enviada']),
    ('90', '', ARRAY['Gravar o evento']),
    ('93', '', ARRAY['Confirmar os leads avisados']),
    ('95', '', ARRAY['Gravar a ficha']),
    ('98', '', ARRAY['Gravar o contato']),
    -- O 95: a ficha gravada ou, com o avx.site desligado, o e-mail que saiu (com ele ligado de novo, o da ficha gravada).
    ('95', 'Enviar e-mail ao Jean (sem gravar)', ARRAY['Gravar a ficha']),
    ('95', 'Parar com alerta (gravar)', ARRAY['Gravar a ficha']),
    ('95', 'Parar com alerta (gravar e e-mail)', ARRAY['Gravar a ficha']),
    ('95', 'Parar com alerta (desligado)', ARRAY['Enviar e-mail ao Jean (desligado)']),
    ('95', 'Parar com alerta (desligado)', ARRAY['Enviar e-mail ao Jean']),
    -- O 98: o banco, a IA e o contato, cada um pelo passo dele. A frase fixa do pedido para não ser chamada grava a resposta sem
    -- a IA, e a "Gravar o contato" só roda quando há contato.
    ('98', 'Responder (fora do ar)', ARRAY['Registrar a mensagem']),
    ('98', 'Parar com alerta (banco)', ARRAY['Registrar a mensagem']),
    ('98', 'Parar com alerta (IA)', ARRAY['Perguntar à IA (06)', 'Gravar a resposta']),
    ('98', 'Parar com alerta (contato)', ARRAY['Gravar o contato'])
  ) p(workflow, no, prova) WHERE p.workflow = left(p_workflow, 2) AND p.no = COALESCE(p_no, '') AND p_nos @> p.prova);
$fn$;
COMMENT ON FUNCTION ml.prova_da_falha(text, text, text[]) IS 'A falha com efeito num nó fora do caminho até o sinal, ou sem nó: se os nós que rodaram bem provam que ela passou (todos os da linha; DEC-538, trava 125).';
REVOKE ALL ON FUNCTION ml.prova_da_falha(text, text, text[]) FROM PUBLIC;

-- A do sql/186, que anota também o sucesso por outro caminho e, na falha com efeito, cobra o nó de prova.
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
  -- inteiro, como a sem nó (menos a com efeito, DEC-538). Um array sozinho vale como "rodaram"; o que não for isso vale como listas vazias.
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
  -- Qualquer sucesso do workflow, mesmo por outro caminho (DEC-538): sozinho, só fecha a técnica parada há 8 dias.
  UPDATE ml.falhas fa SET sucesso_workflow_em = now()
  WHERE fa.resolvida_em IS NULL AND fa.workflow_nome ~ '^[0-9]{2} - ' AND substring(fa.workflow_nome FROM 1 FOR 2)::smallint = p_workflow;
  UPDATE ml.falhas fa SET
    sucessos_seguidos = least(fa.sucessos_seguidos + 1, 999),
    sucessos_execucoes = array_to_string(
      (ARRAY[v_exec] || (string_to_array(NULLIF(fa.sucessos_execucoes, ''), ',')))[1:3], ',')
  WHERE fa.resolvida_em IS NULL
    AND fa.workflow_nome ~ '^[0-9]{2} - '
    AND substring(fa.workflow_nome FROM 1 FOR 2)::smallint = p_workflow
    AND CASE WHEN ml.efeito_da_falha(fa.workflow_nome || ' (x) no nó ' || fa.no) IS NOT NULL
          -- Pode ter deixado alguém para trás (DEC-538): o próprio nó ou o de prova, nunca qualquer sucesso do workflow.
          THEN (fa.no <> '' AND fa.no = ANY (v_nos)) OR ml.prova_da_falha(fa.workflow_nome, fa.no, v_nos)
          ELSE fa.no = '' OR fa.no = ANY (v_nos) OR fa.no = ANY (v_fora) END
    -- A mesma execução (entre as 3 últimas desta falha) não conta de novo: A, B, A soma 2.
    AND NOT (v_exec <> '' AND v_exec = ANY (string_to_array(fa.sucessos_execucoes, ',')));
END
$fn$;

-- A do sql/274, que apaga essa anotação quando a falha se repete.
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
  v_antes text;
  -- O efeito de cada nó (DEC-525): a falha é uma linha por workflow e tipo, e o nó com efeito vale mais que o técnico.
  v_efeito boolean := ml.efeito_da_falha(v_nome || ' (x) no nó ' || v_no) IS NOT NULL;
BEGIN
  SELECT f.no INTO v_antes FROM ml.falhas f WHERE f.workflow_nome = v_nome AND f.tipo = v_tipo AND f.resolvida_em IS NULL FOR UPDATE;
  INSERT INTO ml.falhas (workflow_nome, no, tipo)
  VALUES (v_nome, v_no, v_tipo)
  ON CONFLICT (workflow_nome, tipo) WHERE resolvida_em IS NULL
  DO UPDATE SET vezes = ml.falhas.vezes + 1, ultima_em = now(),
                no = CASE WHEN EXCLUDED.no = '' THEN ml.falhas.no
                          WHEN NOT v_efeito AND ml.efeito_da_falha(ml.falhas.workflow_nome || ' (x) no nó ' || ml.falhas.no) IS NOT NULL THEN ml.falhas.no
                          ELSE EXCLUDED.no END,
                sucessos_seguidos = 0, sucessos_execucoes = '', sucesso_workflow_em = NULL
  RETURNING id, (xmax = 0) INTO v_id, v_nova;
  -- Só o e-mail tinha saído, e agora alguém pode ter ficado para trás: avisa como nova.
  IF NOT v_nova AND v_efeito AND v_no <> '' AND v_antes IS NOT NULL
     AND ml.efeito_da_falha(v_nome || ' (x) no nó ' || v_antes) IS NULL THEN
    UPDATE ml.falhas SET avisada_em = now() WHERE id = v_id;
    v_nova := true;
  END IF;
  RETURN jsonb_build_object('id', v_id, 'nova', v_nova);
END
$fn$;

-- A do sql/196, com a falha que parou.
CREATE OR REPLACE FUNCTION ml.vigiar_falhas_e_comandos()
RETURNS TABLE(evento text, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  f       record;
  v_qtos  integer;
BEGIN
  -- Desde a DEC-538, a regra inteira está na ml.regra_que_fecha, e a que fechou fica no fechada_por, para o 30.
  -- Antes: só quando o caminho da falha rodou bem 3 vezes seguidas depois dela, sem ela no meio (DEC-405,
  -- DEC-412): a conta é da própria falha, e só o sucesso em que o nó dela rodou soma. Uma vez só: fecha no UPDATE.
  FOR f IN UPDATE ml.falhas fa SET resolvida_em = now(), fechada_por = ml.regra_que_fecha(fa)
           WHERE fa.resolvida_em IS NULL AND fa.workflow_nome ~ '^[0-9]{2} - ' AND ml.regra_que_fecha(fa) IS NOT NULL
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
  -- Os avisos da "Proteger" que ficaram sem chegar ao Jean (DEC-417): o 32 parou no meio da rodada, ou o 30 falhou 5
  -- vezes seguidas. Nunca são mandados de novo (podem ter saído): o 01 diz quantos, uma vez por aviso, por e-mail.
  WITH c AS (UPDATE ml.avisos_da_protecao a SET perdido_contado_em = now()
             WHERE a.perdido_em IS NOT NULL AND a.perdido_contado_em IS NULL RETURNING a.vezes)
  SELECT COALESCE(sum(c.vezes), 0) INTO v_qtos FROM c;
  IF v_qtos > 0 THEN evento := 'protecao_sem_aviso'; detalhe := v_qtos::text; RETURN NEXT; END IF;
  -- O teto de verba que cortou e cujo alarme ainda não saiu (DEC-422, trava 128): o corte marcado por um workflow que não
  -- avisa (o 70, o 76, o 83), ou o 06 que caiu antes de avisar. Espera 5 minutos para o 06 avisar primeiro; depois, o
  -- 01 avisa, uma vez por corte, por e-mail (a lista dos alarmes do sistema).
  UPDATE ml.verba vb SET avisada = vb.cortada
  WHERE vb.id AND vb.cortada IS NOT NULL AND vb.avisada IS DISTINCT FROM vb.cortada
    AND vb.cortada_em <= now() - interval '5 minutes'
  RETURNING 'teto_do_' || vb.cortada INTO evento;
  IF evento IS NOT NULL THEN detalhe := ''; RETURN NEXT; END IF;
END
$fn$;
