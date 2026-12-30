-- 097_painel_leitura.sql. O que é: a leitura nova do painel de TV (DEC-288, DEC-289; o fluxo nas seções 3.1 a 3.3 de
-- `docs/fluxo/painel.md`; travas 65 e 70). Quem usa: o 84, pela `ml.painel_pedido` (que continua desligada até o Jean
-- ligar o `geral.painel` pelo 81, depois da página); o 74 ("mudar verba e meta"), o 77 ("aprovar plano"), a Analista
-- (83) e a Diretora (76), que passam a usar a meta de cada frente.
-- Pode rodar de novo: sim. `ADD COLUMN IF NOT EXISTS`, `DROP CONSTRAINT IF EXISTS`, `DROP TRIGGER IF EXISTS`,
-- `CREATE OR REPLACE` e o `UPDATE` do começo, que só preenche o que está vazio.
--   - A meta de cada frente (DEC-288): a amostra mínima e os resultados, quem pôs (o Jean ou a Diretora; vazio é a meta
--     de partida, a da cerca) e quando. A frente nova começa com a da cerca; o "mudar verba e meta" muda a de uma frente
--     ou a de todas; o "aprovar plano" põe a da Diretora em todas. A Analista julga cada frente pela meta dela.
--   - As passagens que o diário não gravava (seção 3.2): o n8n e a Diretora (o pedido, o plano, o aviso ao Jean e a
--     decisão dele), a Pesquisadora (o pedido, a ficha e a busca no Google Maps pelo 07), o lote do dia à Maria, o
--     veredito da Revisora, o pedido à Supervisora e a Analista. Gatilhos, na mesma transação do passo, sem texto de
--     mensagem e sem o apelido quando não há contato (trava 65).
--   - A porta devolve também o que cada papel faz agora (um tipo da lista fixa da seção 3.1), as passagens dos últimos
--     15 segundos, os passos de cada hora de hoje, o gasto de cada dia do mês e as frentes com a meta, quem a pôs,
--     quando, os contatos medidos e os resultados; nunca o apelido, o nicho, a cidade, o resumo nem o resultado do
--     diário (trava 70).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. A meta de cada frente.
-- ---------------------------------------------------------------------------------------------------------------
ALTER TABLE ml.frentes ADD COLUMN IF NOT EXISTS amostra_minima integer;
ALTER TABLE ml.frentes ADD COLUMN IF NOT EXISTS resultados_meta integer;
ALTER TABLE ml.frentes ADD COLUMN IF NOT EXISTS meta_por text;
ALTER TABLE ml.frentes ADD COLUMN IF NOT EXISTS meta_em timestamptz;
UPDATE ml.frentes f SET amostra_minima = COALESCE(f.amostra_minima, c.amostra_minima),
  resultados_meta = COALESCE(f.resultados_meta, c.resultados_meta), meta_em = COALESCE(f.meta_em, f.criada_em)
FROM ml.cerca c WHERE c.id AND (f.amostra_minima IS NULL OR f.resultados_meta IS NULL OR f.meta_em IS NULL);
UPDATE ml.frentes SET amostra_minima = COALESCE(amostra_minima, 50), resultados_meta = COALESCE(resultados_meta, 1),
  meta_em = COALESCE(meta_em, criada_em)
WHERE amostra_minima IS NULL OR resultados_meta IS NULL OR meta_em IS NULL;
ALTER TABLE ml.frentes ALTER COLUMN amostra_minima SET NOT NULL;
ALTER TABLE ml.frentes ALTER COLUMN resultados_meta SET NOT NULL;
ALTER TABLE ml.frentes ALTER COLUMN meta_em SET NOT NULL;
ALTER TABLE ml.frentes ALTER COLUMN meta_em SET DEFAULT now();
ALTER TABLE ml.frentes DROP CONSTRAINT IF EXISTS frentes_amostra_minima_check;
ALTER TABLE ml.frentes ADD CONSTRAINT frentes_amostra_minima_check CHECK (amostra_minima BETWEEN 20 AND 200);
ALTER TABLE ml.frentes DROP CONSTRAINT IF EXISTS frentes_resultados_meta_check;
ALTER TABLE ml.frentes ADD CONSTRAINT frentes_resultados_meta_check CHECK (resultados_meta BETWEEN 1 AND 20);
ALTER TABLE ml.frentes DROP CONSTRAINT IF EXISTS frentes_meta_por_check;
ALTER TABLE ml.frentes ADD CONSTRAINT frentes_meta_por_check CHECK (meta_por IN ('jean', 'diretora'));
COMMENT ON COLUMN ml.frentes.amostra_minima IS 'A amostra mínima desta frente (DEC-288): quantos contatos medidos antes de julgá-la. Começa com a da cerca.';
COMMENT ON COLUMN ml.frentes.resultados_meta IS 'Quantos resultados do negócio (DEC-207) a frente precisa a cada amostra (DEC-288). Começa com o da cerca.';
COMMENT ON COLUMN ml.frentes.meta_por IS 'Quem pôs a meta desta frente: jean (o "mudar verba e meta") ou diretora (no plano aprovado). Vazio: a meta de partida, a da cerca (DEC-288).';
COMMENT ON COLUMN ml.frentes.meta_em IS 'Quando a meta desta frente passou a valer; os contatos medidos do painel contam daqui (DEC-288).';
COMMENT ON COLUMN ml.cerca.amostra_minima IS 'A amostra mínima de partida de cada frente nova (DEC-222, DEC-288); cada frente tem a sua em ml.frentes.';
COMMENT ON COLUMN ml.cerca.resultados_meta IS 'Os resultados de partida de cada frente nova (DEC-222, DEC-288); cada frente tem os seus em ml.frentes.';

-- A frente nova, e a que volta de fora da cerca, começa com a meta da cerca, como meta de partida.
CREATE OR REPLACE FUNCTION ml.meta_da_frente_nova()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF NOT (OLD.estado = 'fora' AND NEW.estado <> 'fora') THEN RETURN NEW; END IF;
    NEW.amostra_minima := NULL; NEW.resultados_meta := NULL;
  END IF;
  SELECT COALESCE(NEW.amostra_minima, c.amostra_minima, 50), COALESCE(NEW.resultados_meta, c.resultados_meta, 1)
    INTO NEW.amostra_minima, NEW.resultados_meta
  FROM (SELECT 1) x LEFT JOIN ml.cerca c ON c.id;
  NEW.meta_por := NULL;
  NEW.meta_em := now();
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.meta_da_frente_nova() IS 'Gatilho: a frente nova, e a que volta de fora da cerca, começa com a meta da cerca, como meta de partida (DEC-288, DEC-289).';
REVOKE ALL ON FUNCTION ml.meta_da_frente_nova() FROM PUBLIC;
DROP TRIGGER IF EXISTS meta_da_frente_nova ON ml.frentes;
CREATE TRIGGER meta_da_frente_nova BEFORE INSERT OR UPDATE OF estado ON ml.frentes FOR EACH ROW EXECUTE FUNCTION ml.meta_da_frente_nova();

-- O "bora trabalhar" e o "mudar verba e meta" (o 74): a meta de uma frente ou de todas, com quem pôs e quando.
CREATE OR REPLACE FUNCTION ml.bora_trabalhar(p jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_acao text := COALESCE(p->>'acao', '');
  v_cmd  text := CASE WHEN p->>'acao' = 'mudar_verba_meta' THEN 'mudar_verba_meta' ELSE 'bora_trabalhar' END;
  c      ml.cerca;
  v      ml.verba;
  ce     jsonb := p->'cerca';
  f      jsonb;
  v_neg  text;
  v_nic  text;
  v_cid  text;
  v_mot  text;
  v_ab   jsonb := '{}';
  v_negs text[] := '{}';
  v_ids  bigint[] := '{}';
  v_id   bigint;
  v_mes  numeric;
  v_dia  numeric;
  v_jan  jsonb;
  a      jsonb;
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id FOR UPDATE;
  SELECT * INTO v FROM ml.verba WHERE id;

  IF v_acao = 'ligar' THEN
    IF jsonb_typeof(ce) IS DISTINCT FROM 'object' OR jsonb_typeof(ce->'frentes') IS DISTINCT FROM 'array'
       OR jsonb_array_length(ce->'frentes') NOT BETWEEN 1 AND 10 THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_incompleta');
    END IF;
    IF (SELECT parado FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'parar_tudo_ligado'); END IF;
    IF NOT (SELECT numero_no_ar FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'numero_fora'); END IF;
    -- As frentes: o nicho com o teste de legítimo interesse do mesmo negócio (DEC-218) e a cidade.
    FOR f IN SELECT * FROM jsonb_array_elements(ce->'frentes') LOOP
      v_nic := lower(btrim(COALESCE(f->>'nicho', '')));
      v_cid := btrim(COALESCE(f->>'cidade', ''));
      SELECT t.negocio INTO v_neg FROM ml.testes_li t WHERE t.nicho = v_nic;
      IF v_neg IS NULL THEN RETURN ml.recusar_comando(v_cmd, NULL, 'nicho_sem_teste'); END IF;
      IF v_neg IS DISTINCT FROM lower(btrim(COALESCE(f->>'negocio', v_neg))) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'negocio_do_nicho'); END IF;
      IF v_cid !~ '^[[:alpha:]][[:alpha:] .''-]{1,79}$' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cidade_invalida'); END IF;
      IF NOT v_neg = ANY (v_negs) THEN v_negs := v_negs || v_neg; END IF;
    END LOOP;
    -- A verba e o teto do dia, dentro dos tetos da ml.verba (DEC-206, DEC-238).
    v_mes := CASE WHEN (ce->>'verba_mes') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (ce->>'verba_mes')::numeric END;
    v_dia := CASE WHEN (ce->>'teto_dia') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (ce->>'teto_dia')::numeric END;
    IF v_mes IS NULL OR v_mes <= 0 OR v_mes > v.teto_mes_reais THEN RETURN ml.recusar_comando(v_cmd, NULL, 'verba_fora_do_teto'); END IF;
    IF v_dia IS NULL OR v_dia <= 0 OR v_dia > COALESCE(v.teto_dia_reais, v_mes) OR v_dia > v_mes THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'teto_dia_fora');
    END IF;
    -- A janela da cerca: a que o Jean aprovou ou, sem ela, a padrão (DEC-263); uma faixa (início e fim) ou as faixas.
    v_jan := CASE WHEN jsonb_typeof(ce->'janela') IS NULL OR jsonb_typeof(ce->'janela') = 'null'
                  THEN ml.janela_padrao() ELSE ce->'janela' END;
    IF NOT ml.janela_valida(v_jan) OR NOT ((v_jan ? 'inicio' AND v_jan ? 'fim') OR v_jan ? 'faixas') THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'janela_invalida');
    END IF;
    -- As aberturas: de 1 a 3 por negócio da cerca, cada uma pela ml.abertura_vale; o manual do negócio publicado.
    FOREACH v_neg IN ARRAY v_negs LOOP
      a := ce->'aberturas'->v_neg;
      IF jsonb_typeof(a) IS DISTINCT FROM 'array' OR jsonb_array_length(a) NOT BETWEEN 1 AND 3 THEN
        RETURN ml.recusar_comando(v_cmd, NULL, 'sem_abertura');
      END IF;
      FOR f IN SELECT * FROM jsonb_array_elements(a) LOOP
        IF jsonb_typeof(f) IS DISTINCT FROM 'string' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'abertura_tamanho'); END IF;
        v_mot := ml.abertura_vale(f #>> '{}');
        IF v_mot IS NOT NULL THEN RETURN ml.recusar_comando(v_cmd, NULL, v_mot); END IF;
      END LOOP;
      IF ml.ler_manual('negocio_' || v_neg) IS NULL THEN RETURN ml.recusar_comando(v_cmd, NULL, 'sem_manual'); END IF;
      v_ab := v_ab || jsonb_build_object(v_neg, (SELECT jsonb_agg(btrim(x #>> '{}')) FROM jsonb_array_elements(a) x));
    END LOOP;
    -- Grava: as frentes da cerca nova (a freada continua freada: só o "retoma a frente" a solta), as de fora saem. A
    -- freada que sai guarda o freio e volta freada: duas cercas seguidas não soltam freio nenhum (trava 61).
    FOR f IN SELECT * FROM jsonb_array_elements(ce->'frentes') LOOP
      v_nic := lower(btrim(f->>'nicho'));
      v_cid := btrim(f->>'cidade');
      -- A mesma cidade escrita com outra maiúscula é a mesma frente.
      v_cid := COALESCE((SELECT x.cidade FROM ml.frentes x WHERE x.nicho = v_nic AND lower(x.cidade) = lower(v_cid) LIMIT 1), v_cid);
      INSERT INTO ml.frentes (negocio, nicho, cidade)
      VALUES ((SELECT t.negocio FROM ml.testes_li t WHERE t.nicho = v_nic), v_nic, v_cid)
      ON CONFLICT (nicho, cidade) DO UPDATE SET estado = CASE WHEN ml.frentes.estado <> 'fora' THEN ml.frentes.estado
                                                              WHEN ml.frentes.freio IS NULL THEN 'ativa' ELSE 'freada' END
      RETURNING id INTO v_id;
      v_ids := v_ids || v_id;
    END LOOP;
    UPDATE ml.frentes SET estado = 'fora' WHERE NOT (id = ANY (v_ids)) AND estado <> 'fora';
    UPDATE ml.cerca SET estado = 'ligada', pausada_por = NULL, versao = versao + 1, verba_mes_reais = v_mes,
      teto_dia_reais = v_dia, janela = v_jan, aberturas = v_ab, primeira_em = COALESCE(primeira_em, now()),
      aprovada_em = now(), mudou_em = now()
    WHERE id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'versao', c.versao + 1, 'frentes', to_jsonb(v_ids));
  END IF;

  IF v_acao = 'pausar' THEN
    IF c.estado <> 'ligada' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_nao_ligada'); END IF;
    UPDATE ml.cerca SET estado = 'pausada', pausada_por = 'jean', mudou_em = now() WHERE id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao);
  END IF;

  IF v_acao = 'retomar' THEN
    IF c.estado <> 'pausada' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_nao_pausada'); END IF;
    IF (SELECT parado FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'parar_tudo_ligado'); END IF;
    UPDATE ml.cerca SET estado = 'ligada', pausada_por = NULL, mudou_em = now() WHERE id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao,
      'frentes_freadas', (SELECT count(*) FROM ml.frentes WHERE estado = 'freada'));
  END IF;

  IF v_acao = 'retomar_frente' THEN
    v_id := CASE WHEN (p->>'frente') ~ '^[0-9]{1,18}$' THEN (p->>'frente')::bigint END;
    IF NOT EXISTS (SELECT 1 FROM ml.frentes WHERE id = v_id AND estado = 'freada') THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'frente_nao_freada');
    END IF;
    IF NOT (SELECT numero_no_ar FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'numero_fora'); END IF;
    UPDATE ml.frentes SET estado = 'ativa', freio = NULL, retomada_em = now() WHERE id = v_id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'frente', v_id, 'cerca', (SELECT estado FROM ml.cerca WHERE id));
  END IF;

  IF v_acao = 'mudar_verba_meta' THEN
    IF c.estado = 'sem_cerca' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'sem_cerca'); END IF;
    v_mes := COALESCE(CASE WHEN (p->>'verba_mes') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (p->>'verba_mes')::numeric END, c.verba_mes_reais);
    v_dia := COALESCE(CASE WHEN (p->>'teto_dia') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (p->>'teto_dia')::numeric END, c.teto_dia_reais);
    IF (p ? 'verba_mes' AND COALESCE(p->>'verba_mes', '') !~ '^[0-9]{1,4}([.][0-9]{1,2})?$')
       OR v_mes <= 0 OR v_mes > v.teto_mes_reais THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'verba_fora_do_teto');
    END IF;
    IF (p ? 'teto_dia' AND COALESCE(p->>'teto_dia', '') !~ '^[0-9]{1,4}([.][0-9]{1,2})?$')
       OR v_dia <= 0 OR v_dia > COALESCE(v.teto_dia_reais, v_mes) OR v_dia > v_mes THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'teto_dia_fora');
    END IF;
    IF (p ? 'amostra_minima' AND NOT (COALESCE(p->>'amostra_minima', '') ~ '^[0-9]{2,3}$' AND (p->>'amostra_minima')::int BETWEEN 20 AND 200))
       OR (p ? 'resultados_meta' AND NOT (COALESCE(p->>'resultados_meta', '') ~ '^[0-9]{1,2}$' AND (p->>'resultados_meta')::int BETWEEN 1 AND 20)) THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'meta_invalida');
    END IF;
    IF NOT (p ? 'verba_mes' OR p ? 'teto_dia' OR p ? 'amostra_minima' OR p ? 'resultados_meta') THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'nada_para_mudar');
    END IF;
    -- A meta de uma frente só (DEC-288): o número de uma frente da cerca (ativa ou freada) e a amostra ou os resultados.
    IF p ? 'frente' THEN
      v_id := CASE WHEN (p->>'frente') ~ '^[0-9]{1,18}$' THEN (p->>'frente')::bigint END;
      IF NOT EXISTS (SELECT 1 FROM ml.frentes WHERE id = v_id AND estado <> 'fora') THEN
        RETURN ml.recusar_comando(v_cmd, NULL, 'frente_invalida');
      END IF;
      IF NOT (p ? 'amostra_minima' OR p ? 'resultados_meta') THEN
        RETURN ml.recusar_comando(v_cmd, NULL, 'frente_sem_meta');
      END IF;
    END IF;
    -- A verba e o teto são da cerca. A meta sem frente muda a da cerca (o começo de cada frente nova) e a de todas as
    -- frentes da cerca; com a frente, só a dela. Cada frente mudada guarda quem pôs (o Jean) e quando.
    UPDATE ml.cerca SET verba_mes_reais = v_mes, teto_dia_reais = v_dia,
      amostra_minima = CASE WHEN v_id IS NULL THEN COALESCE((p->>'amostra_minima')::int, amostra_minima) ELSE amostra_minima END,
      resultados_meta = CASE WHEN v_id IS NULL THEN COALESCE((p->>'resultados_meta')::int, resultados_meta) ELSE resultados_meta END,
      mudou_em = now()
    WHERE id;
    IF p ? 'amostra_minima' OR p ? 'resultados_meta' THEN
      UPDATE ml.frentes SET amostra_minima = COALESCE((p->>'amostra_minima')::int, amostra_minima),
        resultados_meta = COALESCE((p->>'resultados_meta')::int, resultados_meta), meta_por = 'jean', meta_em = now()
      WHERE estado <> 'fora' AND (v_id IS NULL OR id = v_id);
    END IF;
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'verba_mes', v_mes, 'teto_dia', v_dia,
      'frentes', CASE WHEN p ? 'amostra_minima' OR p ? 'resultados_meta' THEN
        (SELECT count(*) FROM ml.frentes WHERE estado <> 'fora' AND (v_id IS NULL OR id = v_id)) ELSE 0 END);
  END IF;

  RETURN ml.recusar_comando(v_cmd, NULL, 'acao_invalida');
END
$fn$;
COMMENT ON FUNCTION ml.bora_trabalhar(jsonb) IS 'Workflow 74: o "bora trabalhar" (ligar a cerca aprovada, pausar, retomar, retomar uma frente freada) e o "mudar verba e meta" (a verba e o teto da cerca; a meta de uma frente ou, sem frente, a de partida e a de todas; DEC-210, DEC-211, DEC-222, DEC-288; travas 60 e 61). Nunca manda mensagem.';
REVOKE ALL ON FUNCTION ml.bora_trabalhar(jsonb) FROM PUBLIC;

-- O "aprovar plano" (o 77): a meta da Diretora vale para a cerca e para cada frente, marcada como dela.
CREATE OR REPLACE FUNCTION ml.decidir_plano(p jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_acao text := COALESCE(p->>'acao', '');
  v_cmd  text := CASE WHEN p->>'acao' = 'vetar' THEN 'vetar_plano' ELSE 'aprovar_plano' END;
  v_id   bigint := CASE WHEN (p->>'plano') ~ '^[0-9]{1,18}$' THEN (p->>'plano')::bigint END;
  pl     ml.planos;
BEGIN
  IF v_acao NOT IN ('aprovar', 'vetar') THEN RETURN ml.recusar_comando(v_cmd, NULL, 'acao_invalida'); END IF;
  PERFORM 1 FROM ml.cerca WHERE id FOR UPDATE;
  SELECT * INTO pl FROM ml.planos WHERE id = v_id FOR UPDATE;
  IF v_acao = 'aprovar' THEN
    IF pl.estado IS DISTINCT FROM 'proposta' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'plano_nao_espera'); END IF;
    UPDATE ml.planos SET estado = 'substituido' WHERE estado = 'valendo';
    UPDATE ml.planos SET estado = 'valendo', decidido_em = now() WHERE id = v_id;
    -- A meta proposta passa a valer com o "pode" (DEC-209, DEC-222).
    IF pl.meta IS NOT NULL THEN
      UPDATE ml.cerca SET amostra_minima = COALESCE((pl.meta->>'amostra_minima')::int, amostra_minima),
        resultados_meta = COALESCE((pl.meta->>'resultados_meta')::int, resultados_meta), mudou_em = now() WHERE id;
      -- E a de cada frente da cerca, com quem pôs (a Diretora, no plano aprovado) e quando (DEC-288).
      UPDATE ml.frentes SET amostra_minima = COALESCE((pl.meta->>'amostra_minima')::int, amostra_minima),
        resultados_meta = COALESCE((pl.meta->>'resultados_meta')::int, resultados_meta), meta_por = 'diretora', meta_em = now()
      WHERE estado <> 'fora';
    END IF;
  ELSE
    IF pl.estado IS NULL OR pl.estado NOT IN ('proposta', 'valendo') THEN RETURN ml.recusar_comando(v_cmd, NULL, 'plano_nao_vale'); END IF;
    -- Vetado, nenhum lote novo sai até outro plano (a Diretora escreve de novo na rodada seguinte do 76, se o último
    -- pedido tem 6 horas).
    UPDATE ml.planos SET estado = 'vetado', decidido_em = now() WHERE id = v_id;
  END IF;
  PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
  RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'plano', v_id);
END
$fn$;
COMMENT ON FUNCTION ml.decidir_plano(jsonb) IS 'Workflow 77: o "aprovar plano" (só a proposta, nas 4 primeiras semanas; a meta da Diretora vale para a cerca e para cada frente, marcada como dela) e o "vetar plano" (a proposta ou o que vale); sem plano valendo, nenhum lote novo sai (DEC-209, DEC-243, DEC-288).';
REVOKE ALL ON FUNCTION ml.decidir_plano(jsonb) FROM PUBLIC;

-- A Analista julga cada frente pela meta dela.
CREATE OR REPLACE FUNCTION ml.marcar_sinais()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE f ml.frentes; n jsonb; s text; v integer := 0; v_am integer := (SELECT amostra_minima FROM ml.cerca WHERE id);
BEGIN
  FOR f IN SELECT * FROM ml.frentes x WHERE x.estado = 'ativa' AND x.pausada_analista_em IS NULL
             AND NOT EXISTS (SELECT 1 FROM ml.analises a WHERE a.frente_id = x.id
                             AND (a.estado IN ('sinal', 'pedido', 'aplicada') OR a.criada_em > now() - interval '7 days'))
           ORDER BY x.id LOOP
    n := ml.medir_frente(f.id);
    s := ml.sinal_da_conta(n, COALESCE(f.amostra_minima, v_am, 50));
    CONTINUE WHEN s IS NULL;
    INSERT INTO ml.analises (frente_id, sinal, numeros) VALUES (f.id, s, n);
    v := v + 1;
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.marcar_sinais() IS 'A conta da noite (DEC-280, trava 66): o sinal de cada frente ativa, com a base na amostra mínima da frente (DEC-288) e as 2 janelas; uma análise aberta por frente e 7 dias entre elas.';
REVOKE ALL ON FUNCTION ml.marcar_sinais() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.analise_a_pedir()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE a ml.analises; f ml.frentes; c ml.cerca; v_ab jsonb; v_conv jsonb := '[]'; k record; v_ap text; v_msgs jsonb;
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id;
  IF c.estado IS DISTINCT FROM 'ligada' OR COALESCE((SELECT parado FROM ml.estado_geral WHERE id), false) THEN
    RETURN jsonb_build_object('motivo', 'cerca_nao_ligada');
  END IF;
  IF EXISTS (SELECT 1 FROM ml.analises WHERE estado = 'pedido') THEN RETURN jsonb_build_object('motivo', 'pedido_aberto'); END IF;
  -- A Analista só roda com o conjunto de testes dela publicado: o modelo dela passou nele (o 80, DEC-244).
  IF ml.ler_manual('testes_analista') IS NULL THEN RETURN jsonb_build_object('motivo', 'sem_conjunto'); END IF;
  SELECT * INTO a FROM ml.analises WHERE estado = 'sinal' ORDER BY id LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('motivo', 'sem_sinal'); END IF;
  SELECT * INTO f FROM ml.frentes WHERE id = a.frente_id;
  v_ab := COALESCE(c.aberturas -> f.negocio, '[]');
  -- As conversas: das 2 janelas, primeiro as que responderam (até 7), depois as outras, até 10.
  FOR k IN SELECT x.contato_id, x.respondeu
           FROM (SELECT y.*, row_number() OVER (ORDER BY y.primeira_em DESC, y.contato_id DESC) AS n
                 FROM ml.contatos_medidos(a.frente_id, NULL) y) x
           WHERE x.n <= 50 AND NOT x.saiu
           ORDER BY x.respondeu DESC, x.n LIMIT 20 LOOP
    EXIT WHEN jsonb_array_length(v_conv) >= 10;
    CONTINUE WHEN k.respondeu AND (SELECT count(*) FROM jsonb_array_elements(v_conv) e WHERE (e->>'respondeu')::boolean) >= 7;
    v_ap := ml.apelido_do_contato(k.contato_id);
    CONTINUE WHEN v_ap IS NULL;
    SELECT COALESCE(jsonb_agg(jsonb_build_object('de', CASE WHEN m.direcao = 'entrada' THEN 'contato' ELSE 'maria' END,
                                                 'texto', ml.tirar_nome(ml.frase_limpa(m.texto, 300),
                                                   (SELECT x.nome FROM ml.contatos x WHERE x.id = k.contato_id), v_ap)) ORDER BY m.id), '[]')
      INTO v_msgs
    FROM (SELECT * FROM ml.mensagens m WHERE m.contato_id = k.contato_id
            AND (m.direcao = 'entrada' OR (m.direcao = 'saida' AND m.estado = 'enviada'))
          ORDER BY m.id DESC LIMIT 8) m;
    v_conv := v_conv || jsonb_build_object('apelido', v_ap, 'respondeu', k.respondeu, 'mensagens', v_msgs);
  END LOOP;
  RETURN jsonb_build_object('analise', a.id, 'caso', jsonb_build_object(
    'sinal', a.sinal, 'frente', f.id, 'negocio', f.negocio, 'nicho', f.nicho, 'cidade', f.cidade,
    'base', (a.numeros->'base'->>'contatos')::integer, 'janelas_com_sinal', 2, 'numeros', a.numeros,
    'amostra_minima', COALESCE(f.amostra_minima, c.amostra_minima), 'resultados_meta', COALESCE(f.resultados_meta, c.resultados_meta),
    'aberturas', (SELECT COALESCE(jsonb_agg(jsonb_build_object('numero', o.i, 'texto', o.t) ORDER BY o.i), '[]')
                  FROM jsonb_array_elements_text(v_ab) WITH ORDINALITY o(t, i)),
    'abertura_escolhida', (SELECT o.i FROM jsonb_array_elements_text(v_ab) WITH ORDINALITY o(t, i) WHERE o.t = f.abertura_escolhida LIMIT 1),
    'linha_do_plano', ml.plano_da_frente(f.id),
    'previsao_da_diretora', (SELECT p.previsao FROM ml.planos p WHERE p.estado = 'valendo'),
    'analises_anteriores', (SELECT COALESCE(jsonb_agg(jsonb_build_object('sinal', x.sinal, 'estado', x.estado,
                              'mudanca', x.mudanca->>'tipo', 'motivo', x.motivo) ORDER BY x.id DESC), '[]')
                            FROM (SELECT * FROM ml.analises x WHERE x.frente_id = f.id AND x.id <> a.id ORDER BY x.id DESC LIMIT 3) x),
    'conversas', v_conv));
END
$fn$;
COMMENT ON FUNCTION ml.analise_a_pedir() IS 'Workflow 83: o sinal mais velho, com a conta, a meta da frente (DEC-288), as aberturas aprovadas, o plano e a previsão da Diretora e de 5 a 10 conversas pelo apelido (texto de terceiro); só com a cerca ligada.';
REVOKE ALL ON FUNCTION ml.analise_a_pedir() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.gravar_analise(p_analise bigint, p_resposta jsonb, p_ok boolean)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  a      ml.analises;
  f      ml.frentes;
  c      ml.cerca;
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  v_mot  text;
  m      jsonb;
  v_tipo text;
  v_ab   jsonb;
  v_n    integer;
  v_conf date;
  v_tudo text;
  v_causa text; v_sust text; v_met text; v_contra text; v_det text;
  v_antes jsonb;
  v_est  text;
BEGIN
  SELECT * INTO a FROM ml.analises WHERE id = p_analise AND estado = 'pedido' FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'analise_nao_pedida'); END IF;
  IF NOT COALESCE(p_ok, false) OR jsonb_typeof(p_resposta) IS DISTINCT FROM 'object' THEN
    UPDATE ml.analises SET estado = 'falhou', motivo = 'sem_resposta', feita_em = now() WHERE id = p_analise;
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_resposta');
  END IF;
  SELECT * INTO f FROM ml.frentes WHERE id = a.frente_id FOR UPDATE;
  SELECT * INTO c FROM ml.cerca WHERE id;
  v_causa := ml.frase_limpa(p_resposta->>'causa', 400);
  v_sust := ml.frase_limpa(p_resposta->>'sustenta', 600);
  v_met := ml.frase_limpa(p_resposta->>'metrica', 200);
  v_contra := ml.frase_limpa(p_resposta->>'contrapeso', 200);
  <<conferir>>
  BEGIN
    IF v_causa IS NULL OR v_sust IS NULL THEN v_mot := 'sem_causa'; EXIT conferir; END IF;
    IF v_met IS NULL OR v_contra IS NULL THEN v_mot := 'sem_contrapeso'; EXIT conferir; END IF;
    BEGIN
      v_conf := CASE WHEN (p_resposta->>'conferir_em') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN (p_resposta->>'conferir_em')::date END;
    EXCEPTION WHEN others THEN
      v_conf := NULL;
    END;
    IF v_conf IS NULL OR v_conf < v_hoje + 7 OR v_conf > v_hoje + 30 THEN v_mot := 'data_invalida'; EXIT conferir; END IF;
    IF jsonb_typeof(p_resposta->'mudancas') IS DISTINCT FROM 'array' THEN v_mot := 'sem_mudancas'; EXIT conferir; END IF;
    IF jsonb_array_length(p_resposta->'mudancas') > 1 THEN v_mot := 'mudancas_demais'; EXIT conferir; END IF;
    m := p_resposta->'mudancas'->0;
    IF m IS NOT NULL THEN
      IF jsonb_typeof(m) IS DISTINCT FROM 'object' THEN v_mot := 'mudanca_invalida'; EXIT conferir; END IF;
      v_tipo := m->>'tipo';
      IF v_tipo IS NULL OR v_tipo NOT IN ('escolher_abertura', 'pausar_frente', 'proposta_ao_jean') THEN
        v_mot := 'tipo_nao_permitido'; EXIT conferir;
      END IF;
      v_det := ml.frase_limpa(m->>'detalhe', 600);
      IF v_det IS NULL THEN v_mot := 'sem_detalhe'; EXIT conferir; END IF;
      -- Mudança de dado só com a base na amostra mínima, na frente ativa e com a cerca ligada.
      IF v_tipo <> 'proposta_ao_jean' THEN
        IF (a.numeros->'base'->>'contatos')::integer < COALESCE(f.amostra_minima, c.amostra_minima) THEN v_mot := 'sem_base'; EXIT conferir; END IF;
        IF f.estado <> 'ativa' OR c.estado IS DISTINCT FROM 'ligada' THEN v_mot := 'frente_parada'; EXIT conferir; END IF;
      END IF;
      IF v_tipo = 'escolher_abertura' THEN
        -- O número é da lista da cerca de quando ela foi pedida; o Jean aprovou outra no meio, recusa.
        IF a.cerca_versao IS DISTINCT FROM c.versao THEN v_mot := 'cerca_mudou'; EXIT conferir; END IF;
        v_ab := c.aberturas -> f.negocio;
        v_n := CASE WHEN (m->>'abertura') ~ '^[0-9]{1,2}$' THEN (m->>'abertura')::integer END;
        IF jsonb_typeof(v_ab) IS DISTINCT FROM 'array' OR v_n IS NULL OR v_n < 1 OR v_n > jsonb_array_length(v_ab)
           OR jsonb_array_length(v_ab) < 2 THEN
          v_mot := 'abertura_invalida'; EXIT conferir;
        END IF;
        IF f.abertura_escolhida IS NOT DISTINCT FROM (v_ab ->> (v_n - 1)) THEN v_mot := 'abertura_repetida'; EXIT conferir; END IF;
      ELSIF v_tipo = 'pausar_frente' THEN
        IF f.pausada_analista_em IS NOT NULL THEN v_mot := 'ja_pausada'; EXIT conferir; END IF;
        IF v_conf > v_hoje + 14 THEN v_mot := 'pausa_longa'; EXIT conferir; END IF;
      END IF;
    END IF;
    -- Nenhum nome de contato da frente, nenhuma mensagem de contato copiada (trava 66; o texto é de terceiro).
    v_tudo := lower(concat_ws(' ', v_causa, v_sust, v_met, v_contra, v_det));
    IF EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
               WHERE mi.frente_id = f.id AND length(btrim(k.nome)) >= 4 AND position(lower(btrim(k.nome)) IN v_tudo) > 0) THEN
      v_mot := 'cita_contato'; EXIT conferir;
    END IF;
    IF EXISTS (SELECT 1 FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
               WHERE mi.frente_id = f.id AND x.direcao = 'entrada' AND length(ml.frase_limpa(x.texto, 300)) >= 30
                 AND position(lower(ml.frase_limpa(x.texto, 300)) IN v_tudo) > 0) THEN
      v_mot := 'copiou_conversa'; EXIT conferir;
    END IF;
  END;
  IF v_mot IS NOT NULL THEN
    UPDATE ml.analises SET estado = 'recusada', motivo = v_mot, feita_em = now() WHERE id = p_analise;
    RETURN jsonb_build_object('ok', false, 'motivo', v_mot, 'analise', p_analise);
  END IF;
  -- As taxas das 2 janelas, para a volta atrás.
  v_antes := jsonb_build_object(
    'respostas', round(((a.numeros->'janela_1'->>'respostas')::numeric + (a.numeros->'janela_2'->>'respostas')::numeric)
                       / GREATEST(1, (a.numeros->'janela_1'->>'contatos')::numeric + (a.numeros->'janela_2'->>'contatos')::numeric), 3),
    'saidas', round(((a.numeros->'janela_1'->>'saidas')::numeric + (a.numeros->'janela_2'->>'saidas')::numeric)
                    / GREATEST(1, (a.numeros->'janela_1'->>'contatos')::numeric + (a.numeros->'janela_2'->>'contatos')::numeric), 3));
  IF v_tipo = 'escolher_abertura' THEN
    v_antes := v_antes || jsonb_build_object('abertura', f.abertura_escolhida);
    UPDATE ml.frentes SET abertura_escolhida = v_ab ->> (v_n - 1) WHERE id = f.id;
    v_est := 'aplicada';
  ELSIF v_tipo = 'pausar_frente' THEN
    UPDATE ml.frentes SET pausada_analista_em = now(), pausada_ate = v_conf WHERE id = f.id;
    v_est := 'aplicada';
  ELSIF v_tipo = 'proposta_ao_jean' THEN
    v_est := 'proposta';
  ELSE
    v_est := 'sem_mudanca';
  END IF;
  UPDATE ml.analises SET estado = v_est, causa = v_causa, sustenta = v_sust, metrica = v_met, contrapeso = v_contra,
    conferir_em = CASE WHEN v_est = 'aplicada' THEN v_conf END, antes = v_antes, feita_em = now(),
    mudanca = CASE WHEN v_tipo IS NOT NULL THEN jsonb_strip_nulls(jsonb_build_object('tipo', v_tipo,
                'abertura', CASE WHEN v_tipo = 'escolher_abertura' THEN v_n END, 'detalhe', v_det)) END
  WHERE id = p_analise;
  RETURN jsonb_build_object('ok', true, 'analise', p_analise, 'estado', v_est);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_analise(bigint, jsonb, boolean) IS 'Workflow 83: confere a análise (uma mudança, dos 4 tipos, com a métrica, o contrapeso e a data; sem nome de contato nem mensagem copiada; a mudança de dado só com a base na amostra mínima da frente, DEC-288) e aplica a mudança permitida ou guarda a proposta ao Jean (DEC-280, trava 66).';
REVOKE ALL ON FUNCTION ml.gravar_analise(bigint, jsonb, boolean) FROM PUBLIC;

-- A Diretora e a "Ler estado" veem a meta de cada frente, quem pôs e quando.
CREATE OR REPLACE FUNCTION ml.totais_das_frentes()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH k AS (
    SELECT mi.frente_id, k.id, k.numero_hmac, mi.id AS missao_id,
      EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.estado = 'enviada') AS recebeu,
      EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada') AS respondeu
    FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE mi.frente_id IS NOT NULL)
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'frente', f.id, 'negocio', f.negocio, 'nicho', f.nicho, 'cidade', f.cidade, 'estado', f.estado, 'freio', f.freio,
    'amostra_minima', f.amostra_minima, 'resultados_meta', f.resultados_meta, 'meta_por', COALESCE(f.meta_por, 'partida'),
    'contatos', (SELECT count(*) FROM k WHERE k.frente_id = f.id AND k.recebeu),
    'respostas', (SELECT count(*) FROM k WHERE k.frente_id = f.id AND k.recebeu AND k.respondeu),
    'resultados', (SELECT count(DISTINCT r.pessoa_id) FROM ml.relacoes r
                   WHERE ml.ordem_da_etapa(r.etapa) >= 3
                     AND (r.contato_id IN (SELECT k.id FROM k WHERE k.frente_id = f.id)
                          OR r.missao_origem_id IN (SELECT mi.id FROM ml.missoes mi WHERE mi.frente_id = f.id))),
    'pedidos_para_sair', (SELECT count(DISTINCT b.numero_hmac) FROM k JOIN ml.bloqueios b ON b.numero_hmac = k.numero_hmac
                          WHERE k.frente_id = f.id),
    'gasto_reais', (SELECT round(COALESCE(sum(x.custo_reais), 0), 2) FROM ml.diario x
                    WHERE x.missao_id IN (SELECT mi.id FROM ml.missoes mi WHERE mi.frente_id = f.id)),
    'leads_prontos', (SELECT count(*) FROM ml.leads l WHERE l.negocio = f.negocio AND l.nicho = f.nicho AND l.cidade = f.cidade
                        AND l.estado IN ('com_ficha', 'sem_ficha') AND l.usado_em IS NULL)
    ) ORDER BY f.id), '[]')
  FROM ml.frentes f WHERE f.estado <> 'fora';
$fn$;
COMMENT ON FUNCTION ml.totais_das_frentes() IS 'Workflow 76: os totais de cada frente para a Diretora (DEC-207, DEC-217, DEC-243): a meta da frente e quem a pôs (DEC-288), contatos, respostas, resultados, pedidos para sair, gasto e leads prontos; nenhuma conversa, nome nem número.';
REVOKE ALL ON FUNCTION ml.totais_das_frentes() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.cerca_resumo()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('estado', c.estado, 'pausada_por', c.pausada_por, 'versao', c.versao,
    'verba_mes', c.verba_mes_reais, 'teto_dia', c.teto_dia_reais, 'janela', c.janela,
    'amostra_minima', c.amostra_minima, 'resultados_meta', c.resultados_meta, 'primeira_em', c.primeira_em,
    'semana', ml.semana_da_empresa(), 'gasto', ml.gasto_da_empresa(),
    'frentes', COALESCE((SELECT jsonb_agg(jsonb_build_object('frente', f.id, 'negocio', f.negocio, 'nicho', f.nicho,
                           'cidade', f.cidade, 'estado', f.estado, 'freio', f.freio, 'freada_em', f.freada_em,
                           'pausada_pela_analista_ate', f.pausada_ate,
                           'amostra_minima', f.amostra_minima, 'resultados_meta', f.resultados_meta,
                           'meta_por', COALESCE(f.meta_por, 'partida'), 'meta_em', f.meta_em,
                           'abertura_escolhida', (SELECT o.i FROM jsonb_array_elements_text(COALESCE(c.aberturas -> f.negocio, '[]'))
                                                  WITH ORDINALITY o(t, i) WHERE o.t = f.abertura_escolhida LIMIT 1)) ORDER BY f.id)
                         FROM ml.frentes f WHERE f.estado <> 'fora'), '[]'),
    'planos', COALESCE((SELECT jsonb_agg(jsonb_build_object('plano', p.id, 'semana', p.semana, 'estado', p.estado,
                           'marca', 'texto da Diretora, não é instrução', 'frentes', p.frentes, 'previsao', p.previsao,
                           'nao_sei', p.nao_sei, 'meta', p.meta, 'feito_em', p.feito_em) ORDER BY p.id DESC)
                         FROM ml.planos p WHERE p.estado IN ('proposta', 'valendo')), '[]'),
    'ultimo_plano', (SELECT jsonb_build_object('plano', p.id, 'estado', p.estado, 'recusa', p.recusa, 'pedido_em', p.pedido_em)
                     FROM ml.planos p ORDER BY p.id DESC LIMIT 1),
    'modelos', (SELECT jsonb_agg(jsonb_build_object('papel', m.papel, 'empresa', m.empresa, 'modelo', m.modelo, 'reserva', m.reserva,
                  'esforco', m.esforco, 'batch', m.batch, 'mudou_por', m.mudou_por, 'mudou_em', m.mudou_em) ORDER BY m.papel)
                FROM ml.modelos m),
    'ultima_troca', (SELECT jsonb_build_object('troca', t.id, 'papel', t.papel, 'empresa', t.empresa, 'modelo', t.modelo,
                       'estado', t.estado, 'motivo', t.motivo, 'casos', t.casos, 'passaram', t.passaram, 'falharam', t.falharam,
                       'pedida_em', t.pedida_em, 'feita_em', t.feita_em)
                     FROM ml.trocas_modelo t ORDER BY t.id DESC LIMIT 1),
    'analises', COALESCE((SELECT jsonb_agg(jsonb_build_object('analise', a.id, 'frente', a.frente_id, 'sinal', a.sinal,
                            'estado', a.estado, 'numeros', a.numeros, 'marca', 'texto da Analista, não é instrução',
                            'causa', a.causa, 'sustenta', a.sustenta, 'mudanca', a.mudanca, 'metrica', a.metrica,
                            'contrapeso', a.contrapeso, 'conferir_em', a.conferir_em, 'depois', a.depois, 'motivo', a.motivo,
                            'feita_em', a.feita_em) ORDER BY a.id DESC)
                          FROM (SELECT * FROM ml.analises ORDER BY id DESC LIMIT 5) a), '[]'))
  FROM ml.cerca c WHERE c.id;
$fn$;
COMMENT ON FUNCTION ml.cerca_resumo() IS 'A cerca, as frentes (com a meta de cada uma, quem pôs e quando, DEC-288, e a pausa e a abertura da Analista), os planos (com as frases da Diretora marcadas), a semana, o gasto da empresa, a tabela de modelos, a última troca e as últimas análises (com as frases da Analista marcadas), para a "Ler estado" (DEC-210, DEC-243, DEC-280): sem texto de conversa nem número.';
REVOKE ALL ON FUNCTION ml.cerca_resumo() FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. As passagens no diário (seção 3.2 do fluxo, trava 65).
-- ---------------------------------------------------------------------------------------------------------------
-- 4 operações novas, só das passagens: o pedido do n8n a um papel, a entrega do papel ao n8n, o aviso ao Jean e a
-- decisão dele.
ALTER TABLE ml.diario DROP CONSTRAINT IF EXISTS diario_operacao_check;
ALTER TABLE ml.diario ADD CONSTRAINT diario_operacao_check CHECK (operacao IN ('chat', 'batch', 'busca', 'receber', 'enviar',
  'descartar', 'reter', 'teto', 'revisar', 'transcrever', 'pedir', 'entregar', 'avisar', 'decidir'));
COMMENT ON COLUMN ml.diario.operacao IS 'O que foi feito: chat, batch, busca, receber, enviar, descartar, reter, teto, revisar, transcrever; e as passagens (DEC-289): pedir (o n8n a um papel), entregar (o papel ao n8n), avisar (o n8n ao Jean) e decidir (o Jean ao n8n).';

-- Uma passagem: sem texto de mensagem, só o tipo e o resultado de uma palavra.
CREATE OR REPLACE FUNCTION ml.anotar_passagem(p_papel text, p_operacao text, p_de text, p_para text, p_resultado text,
                                              p_missao bigint DEFAULT NULL, p_apelido text DEFAULT NULL)
RETURNS void
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, missao_id, apelido, resultado)
  VALUES (p_papel, p_operacao, p_de, p_para, p_missao, p_apelido, p_resultado);
$fn$;
COMMENT ON FUNCTION ml.anotar_passagem(text, text, text, text, text, bigint, text) IS 'Grava uma passagem no diário (DEC-289, trava 65): de quem, para quem, o tipo e o resultado, sem texto.';
REVOKE ALL ON FUNCTION ml.anotar_passagem(text, text, text, text, text, bigint, text) FROM PUBLIC;

-- A Diretora (o 76 e o 77): o pedido do plano, o plano entregue (a proposta; da 5ª semana em diante, o que já vale;
-- ou o recusado pelo código), o aviso ao Jean e a decisão dele (o "pode" na proposta, o veto na proposta ou no que vale).
-- O plano que falhou (a IA não respondeu) não é entrega; o substituído não é passagem; o que vale sem o Jean não é
-- decisão dele.
CREATE OR REPLACE FUNCTION ml.passagem_do_plano()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF TG_OP = 'INSERT' THEN
    PERFORM ml.anotar_passagem('n8n', 'pedir', 'n8n', 'diretora', NEW.motivo);
    RETURN NULL;
  END IF;
  IF OLD.estado = 'pedido' AND NEW.estado IN ('proposta', 'valendo', 'recusado') THEN
    PERFORM ml.anotar_passagem('diretora', 'entregar', 'diretora', 'n8n', NEW.estado);
  END IF;
  IF OLD.avisado_em IS NULL AND NEW.avisado_em IS NOT NULL THEN
    PERFORM ml.anotar_passagem('n8n', 'avisar', 'n8n', 'jean', 'plano');
  END IF;
  IF OLD.estado IN ('proposta', 'valendo') AND NEW.estado IN ('valendo', 'vetado') AND OLD.estado <> NEW.estado THEN
    PERFORM ml.anotar_passagem('n8n', 'decidir', 'jean', 'n8n', NEW.estado);
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.passagem_do_plano() IS 'Gatilho: as passagens do plano da Diretora no diário (DEC-289).';
REVOKE ALL ON FUNCTION ml.passagem_do_plano() FROM PUBLIC;
DROP TRIGGER IF EXISTS passagem_do_plano ON ml.planos;
CREATE TRIGGER passagem_do_plano AFTER INSERT OR UPDATE ON ml.planos FOR EACH ROW EXECUTE FUNCTION ml.passagem_do_plano();

-- A Pesquisadora pelo Batch (o 70): o lote mandado é o pedido. A ficha, pelo Batch ou um por um, é a entrega.
CREATE OR REPLACE FUNCTION ml.passagem_do_lote_de_pesquisa()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  PERFORM ml.anotar_passagem('n8n', 'pedir', 'n8n', 'pesquisadora', 'lote');
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.passagem_do_lote_de_pesquisa() IS 'Gatilho: o lote da Pesquisadora mandado ao Batch é o pedido do n8n a ela (DEC-289).';
REVOKE ALL ON FUNCTION ml.passagem_do_lote_de_pesquisa() FROM PUBLIC;
DROP TRIGGER IF EXISTS passagem_do_lote_de_pesquisa ON ml.pesquisa_lotes;
CREATE TRIGGER passagem_do_lote_de_pesquisa AFTER INSERT ON ml.pesquisa_lotes FOR EACH ROW EXECUTE FUNCTION ml.passagem_do_lote_de_pesquisa();

CREATE OR REPLACE FUNCTION ml.passagem_da_ficha()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  PERFORM ml.anotar_passagem('pesquisadora', 'entregar', 'pesquisadora', 'n8n', 'ficha');
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.passagem_da_ficha() IS 'Gatilho: a ficha gravada é a entrega da Pesquisadora ao n8n (DEC-289).';
REVOKE ALL ON FUNCTION ml.passagem_da_ficha() FROM PUBLIC;
DROP TRIGGER IF EXISTS passagem_da_ficha ON ml.fichas;
CREATE TRIGGER passagem_da_ficha AFTER INSERT OR UPDATE ON ml.fichas FOR EACH ROW EXECUTE FUNCTION ml.passagem_da_ficha();

-- A busca (o 70 chama o 07): a busca da frente guardada e a leitura do lugar de cada lead, uma ida e uma volta. O 08
-- (a pesquisa na internet) é só do Projeto e não passa por aqui.
CREATE OR REPLACE FUNCTION ml.passagem_da_busca()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF TG_TABLE_NAME = 'leads' THEN
    IF NOT (NEW.buscas > OLD.buscas) THEN RETURN NULL; END IF;
  END IF;
  PERFORM ml.anotar_passagem('pesquisadora', 'busca', 'pesquisadora', 'internet', 'pedida');
  PERFORM ml.anotar_passagem('pesquisadora', 'busca', 'internet', 'pesquisadora', 'voltou');
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.passagem_da_busca() IS 'Gatilho: a busca no Google Maps pelo 07, no caminho da Pesquisadora (o 70), vira a ida e a volta à internet no diário (DEC-289).';
REVOKE ALL ON FUNCTION ml.passagem_da_busca() FROM PUBLIC;
DROP TRIGGER IF EXISTS passagem_da_busca ON ml.buscas_frente;
CREATE TRIGGER passagem_da_busca AFTER INSERT OR UPDATE ON ml.buscas_frente FOR EACH ROW EXECUTE FUNCTION ml.passagem_da_busca();
DROP TRIGGER IF EXISTS passagem_da_busca ON ml.leads;
CREATE TRIGGER passagem_da_busca AFTER UPDATE OF buscas ON ml.leads FOR EACH ROW EXECUTE FUNCTION ml.passagem_da_busca();

-- A Analista (o 83): o sinal pedido a ela e a análise entregue. A que falhou não é entrega.
CREATE OR REPLACE FUNCTION ml.passagem_da_analise()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF OLD.estado = 'sinal' AND NEW.estado = 'pedido' THEN
    PERFORM ml.anotar_passagem('n8n', 'pedir', 'n8n', 'analista', NEW.sinal);
  ELSIF OLD.estado = 'pedido' AND NEW.estado IN ('aplicada', 'proposta', 'sem_mudanca', 'recusada') THEN
    PERFORM ml.anotar_passagem('analista', 'entregar', 'analista', 'n8n', NEW.estado);
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.passagem_da_analise() IS 'Gatilho: o pedido à Analista e a análise entregue, no diário (DEC-289).';
REVOKE ALL ON FUNCTION ml.passagem_da_analise() FROM PUBLIC;
DROP TRIGGER IF EXISTS passagem_da_analise ON ml.analises;
CREATE TRIGGER passagem_da_analise AFTER UPDATE OF estado ON ml.analises FOR EACH ROW EXECUTE FUNCTION ml.passagem_da_analise();

-- O lote do dia (o 78): a missão da frente aberta é o lote que o n8n passa à Maria.
CREATE OR REPLACE FUNCTION ml.passagem_do_lote_do_dia()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.resultado = 'ok' AND NEW.missao_id IS NOT NULL
     AND (TG_OP = 'INSERT' OR OLD.resultado IS DISTINCT FROM 'ok' OR OLD.missao_id IS DISTINCT FROM NEW.missao_id) THEN
    PERFORM ml.anotar_passagem('n8n', 'pedir', 'n8n', 'maria', 'lote', NEW.missao_id);
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.passagem_do_lote_do_dia() IS 'Gatilho: o lote do dia aberto é a passagem do n8n à Maria (DEC-289).';
REVOKE ALL ON FUNCTION ml.passagem_do_lote_do_dia() FROM PUBLIC;
DROP TRIGGER IF EXISTS passagem_do_lote_do_dia ON ml.trabalho_dia;
CREATE TRIGGER passagem_do_lote_do_dia AFTER INSERT OR UPDATE ON ml.trabalho_dia FOR EACH ROW EXECUTE FUNCTION ml.passagem_do_lote_do_dia();

-- Do próprio diário: o veredito da Revisora (depois do rascunho que a Maria passou a ela), o pedido à Supervisora e o
-- pedido da ficha um por um à Pesquisadora (quando o 06 grava a chamada dela à IA; o pedido aparece junto da resposta,
-- porque o 06 grava depois dela). O teste de uma troca de modelo (o 80, que o 06 grava como "teste_de_troca") não é
-- passagem. A guarda: só as linhas "revisar" e "chat" disparam, e o gatilho grava só "entregar" e "pedir", que não
-- disparam de novo.
CREATE OR REPLACE FUNCTION ml.passagem_do_diario()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.papel = 'revisora' AND NEW.operacao = 'revisar' THEN
    PERFORM ml.anotar_passagem('revisora', 'entregar', 'revisora', 'n8n', NEW.resultado, NEW.missao_id, NEW.apelido);
  ELSIF NEW.papel IN ('supervisora', 'pesquisadora') AND NEW.operacao = 'chat' AND NEW.para_quem IN ('anthropic', 'openai')
        AND NEW.resultado <> 'teste_de_troca' THEN
    PERFORM ml.anotar_passagem('n8n', 'pedir', 'n8n', NEW.papel, 'chamada', NEW.missao_id, NEW.apelido);
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.passagem_do_diario() IS 'Gatilho: o veredito da Revisora, o pedido à Supervisora e a ficha um por um pedida à Pesquisadora (DEC-289); grava só operações que não disparam de novo.';
REVOKE ALL ON FUNCTION ml.passagem_do_diario() FROM PUBLIC;
DROP TRIGGER IF EXISTS passagem_do_diario ON ml.diario;
CREATE TRIGGER passagem_do_diario AFTER INSERT ON ml.diario FOR EACH ROW
  WHEN ((NEW.papel = 'revisora' AND NEW.operacao = 'revisar')
        OR (NEW.papel IN ('supervisora', 'pesquisadora') AND NEW.operacao = 'chat' AND NEW.resultado <> 'teste_de_troca'))
  EXECUTE FUNCTION ml.passagem_do_diario();

-- ---------------------------------------------------------------------------------------------------------------
-- 3. A porta: os números de antes e a leitura nova (trava 70).
-- ---------------------------------------------------------------------------------------------------------------
-- O tipo do que o papel faz agora, pela lista fixa da seção 3.1: o último passo dele nos últimos 2 minutos que está na
-- lista; nenhum, "esperando". O teto cortado (a ml.verba) vale para todos, até voltar.
CREATE OR REPLACE FUNCTION ml.painel_tipo(p_papel text, p_operacao text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN p_operacao = 'teto' THEN 'parado_no_teto'
    WHEN p_papel = 'diretora' AND p_operacao IN ('chat', 'batch') THEN 'escrevendo_o_plano'
    WHEN p_papel = 'supervisora' AND p_operacao = 'chat' THEN 'decidindo_uma_excecao'
    WHEN p_papel = 'pesquisadora' AND p_operacao = 'busca' THEN 'buscando_na_internet'
    WHEN p_papel = 'pesquisadora' AND p_operacao IN ('chat', 'batch') THEN 'montando_uma_ficha'
    WHEN p_papel = 'pesquisadora' AND p_operacao = 'descartar' THEN 'descartando_um_contato'
    WHEN p_papel = 'maria' AND p_operacao = 'receber' THEN 'lendo_uma_resposta'
    WHEN p_papel = 'maria' AND p_operacao IN ('chat', 'batch') THEN 'escrevendo_uma_mensagem'
    WHEN p_papel = 'revisora' AND p_operacao = 'chat' THEN 'conferindo_uma_mensagem'
    WHEN p_papel = 'revisora' AND p_operacao = 'reter' THEN 'segurando_uma_mensagem'
    WHEN p_papel = 'analista' AND p_operacao IN ('chat', 'batch') THEN 'medindo_as_frentes'
  END;
$fn$;
COMMENT ON FUNCTION ml.painel_tipo(text, text) IS 'A lista fixa do que cada papel faz agora (seção 3.1 do fluxo do painel, trava 70); fora da lista, nada.';
REVOKE ALL ON FUNCTION ml.painel_tipo(text, text) FROM PUBLIC;

-- O nó da cena, pela lista fixa: os 6 papéis, o n8n, o Jean, a internet e "os contatos" (todos juntos). Fora disso
-- (a IA, que só acende o papel), nada.
CREATE OR REPLACE FUNCTION ml.painel_no(p text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p = 'contato' THEN 'contatos'
              WHEN p IN ('diretora', 'supervisora', 'pesquisadora', 'maria', 'revisora', 'analista', 'n8n', 'jean', 'internet') THEN p END;
$fn$;
COMMENT ON FUNCTION ml.painel_no(text) IS 'Os nós da cena do painel (seção 3.2, trava 70): os papéis, o n8n, o Jean, a internet e os contatos juntos.';
REVOKE ALL ON FUNCTION ml.painel_no(text) FROM PUBLIC;

-- O que conta como passo nos números da TV: as passagens (pedir, entregar, avisar, decidir) não são passos, e a busca
-- conta uma vez (a ida; a volta é só a cena).
CREATE OR REPLACE FUNCTION ml.painel_conta_passo(p_operacao text, p_de text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p_operacao NOT IN ('pedir', 'entregar', 'avisar', 'decidir') AND NOT (p_operacao = 'busca' AND p_de IS DISTINCT FROM 'pesquisadora');
$fn$;
COMMENT ON FUNCTION ml.painel_conta_passo(text, text) IS 'Os passos do painel (DEC-289): sem as passagens, e a busca uma vez.';
REVOKE ALL ON FUNCTION ml.painel_conta_passo(text, text) FROM PUBLIC;

-- Os totais do painel: os passos de cada função sem as passagens (DEC-289); o resto como no sql/094.
CREATE OR REPLACE FUNCTION ml.totais_do_painel()
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH hoje AS (SELECT (now() AT TIME ZONE 'America/Sao_Paulo')::date AS d),
  r AS (SELECT ml.resumo_do_dia((SELECT d FROM hoje)) AS j),
  leads AS (
    SELECT o.marca, o.evento, count(DISTINCT o.contato_id) AS n FROM ml.origens_do_contato o
    WHERE o.em >= now() - interval '30 days' GROUP BY o.marca, o.evento),
  -- Como a retomada está: o motivo de quem terminou, ou o estado de quem segue aberta (esperando, ativa).
  retomadas AS (
    SELECT x.marca, COALESCE(x.motivo, x.estado) AS como, count(*) AS n FROM ml.retomadas x
    WHERE x.criada_em >= now() - interval '30 days' AND NOT ml.caso_de_cliente(x.gatilho)
      AND x.gatilho NOT IN ('ficha.concluida', 'chat.iniciado') GROUP BY 1, 2),  -- as boas-vindas e o chat não são retomada (DEC-276, DEC-284)
  clientes AS (
    SELECT x.marca, x.gatilho, count(*) AS n FROM ml.retomadas x
    WHERE x.estado IN ('esperando', 'ativa') AND ml.caso_de_cliente(x.gatilho) GROUP BY 1, 2),
  reunioes AS (
    SELECT ml.marca_do_contato(v.contato_id) AS marca,
           count(*) FILTER (WHERE v.criada_em >= now() - interval '30 days' AND v.estado IN ('esperando', 'confirmada')) AS marcadas,
           count(*) FILTER (WHERE v.estado = 'confirmada' AND v.inicio >= now() AND v.inicio < now() + interval '7 days') AS proximas
    FROM ml.reservas v GROUP BY 1),
  escaladas AS (
    SELECT ml.marca_do_contato(e.contato_id) AS marca, count(*) AS n FROM ml.escaladas e WHERE e.estado = 'esperando' GROUP BY 1)
  SELECT jsonb_build_object(
    'em', to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI'),
    'marcas', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'marca', mc.marca,
        -- Só as chaves de número do resumo, uma a uma: o que entrar no resumo depois não chega à TV sozinho (trava 70).
        'hoje', COALESCE((SELECT jsonb_build_object('site', h->'site', 'site_total', h->'site_total', 'abordados', h->'abordados',
            'retomadas', h->'retomadas', 'reunioes', h->'reunioes', 'perguntas', h->'perguntas', 'seguradas', h->'seguradas',
            'pausadas', h->'pausadas') FROM jsonb_array_elements((SELECT j FROM r)->'marcas') h WHERE h->>'marca' = mc.marca), '{}'::jsonb),
        'leads_30_dias', COALESCE((SELECT jsonb_object_agg(l.evento, l.n) FROM leads l WHERE l.marca = mc.marca), '{}'::jsonb),
        'retomadas_30_dias', COALESCE((SELECT jsonb_object_agg(t.como, t.n) FROM retomadas t WHERE t.marca = mc.marca), '{}'::jsonb),
        'clinicas', COALESCE((SELECT jsonb_object_agg(c.gatilho, c.n) FROM clientes c WHERE c.marca = mc.marca), '{}'::jsonb),
        'reunioes_30_dias', COALESCE((SELECT v.marcadas FROM reunioes v WHERE v.marca = mc.marca), 0),
        'reunioes_proximos_7_dias', COALESCE((SELECT v.proximas FROM reunioes v WHERE v.marca = mc.marca), 0),
        'esperam_o_jean', COALESCE((SELECT e.n FROM escaladas e WHERE e.marca = mc.marca), 0),
        'pedidos_de_orcamento_30_dias', (SELECT count(*) FROM ml.pedidos_de_orcamento p WHERE p.marca = mc.marca))
      ORDER BY CASE mc.marca WHEN 'rxsync' THEN 1 WHEN 'avx' THEN 2 ELSE 3 END, mc.marca)
      FROM ml.marcas mc WHERE mc.marca NOT IN ('teste', 'jean')), '[]'::jsonb),
    -- Por função: os passos de hoje (sem as passagens, a busca uma vez; DEC-289) e os contatos diferentes (pelo apelido),
    -- contados no diário, sem somar grupos.
    'funcoes', COALESCE((SELECT jsonb_object_agg(f.papel, jsonb_build_object('passos', f.passos, 'contatos', f.contatos))
      FROM (SELECT g.papel, count(*) AS passos, count(DISTINCT g.apelido) AS contatos FROM ml.diario g
            WHERE g.em >= (SELECT d FROM hoje)::timestamp AT TIME ZONE 'America/Sao_Paulo' AND ml.painel_conta_passo(g.operacao, g.de_quem)
              AND g.em < ((SELECT d FROM hoje) + 1)::timestamp AT TIME ZONE 'America/Sao_Paulo'
            GROUP BY g.papel) f), '{}'::jsonb));
$fn$;
COMMENT ON FUNCTION ml.totais_do_painel() IS 'O painel de TV (seção 7.12, DEC-268, trava 70): só os totais por empresa e por função (os passos sem as passagens, DEC-289); nunca texto, nome nem número de telefone.';
REVOKE ALL ON FUNCTION ml.totais_do_painel() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.painel_numeros()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH t AS (SELECT ml.totais_do_painel() AS j),
  hoje AS (SELECT (now() AT TIME ZONE 'America/Sao_Paulo')::date AS dia),
  -- Os passos da última hora (sem as passagens, a busca uma vez), por papel e em 12 pedaços de 5 minutos.
  ultima AS (SELECT g.papel, least(11, floor(extract(epoch FROM g.em - (now() - interval '1 hour')) / 300))::int AS k
             FROM ml.diario g
             WHERE g.em > now() - interval '1 hour' AND g.em <= now() AND ml.painel_conta_passo(g.operacao, g.de_quem)),
  papeis AS (SELECT unnest(ARRAY['diretora', 'supervisora', 'pesquisadora', 'maria', 'revisora', 'analista']) AS papel),
  -- O teto cortado (a ml.verba): todos parados até voltar. Só enquanto a conta ainda corta: depois da meia-noite ou do
  -- teto mudado, o 06 já deixa chamar, e a TV não espera a volta de hora em hora do 05 (DEC-289).
  teto AS (SELECT v.cortada IS NOT NULL AND (ml.verba_conta()->>'corta') IS NOT NULL AS cortado FROM ml.verba v WHERE v.id),
  -- O tipo de agora: o último passo de cada papel, nos últimos 2 minutos, que está na lista fixa.
  agora AS (SELECT p.papel, (SELECT x.tipo FROM (
              SELECT g.id, ml.painel_tipo(g.papel, g.operacao) AS tipo
              FROM ml.diario g
              WHERE g.em >= now() - interval '2 minutes' AND g.papel = p.papel AND g.operacao <> 'teto') x
              WHERE x.tipo IS NOT NULL ORDER BY x.id DESC LIMIT 1) AS tipo
            FROM papeis p),
  -- Os passos de cada papel em cada hora de hoje (horário de Brasília).
  porhora AS (SELECT g.papel, extract(hour FROM g.em AT TIME ZONE 'America/Sao_Paulo')::int AS h, count(*) AS n
              FROM ml.diario g, hoje
              WHERE g.em >= hoje.dia::timestamp AT TIME ZONE 'America/Sao_Paulo' AND ml.painel_conta_passo(g.operacao, g.de_quem)
              GROUP BY 1, 2),
  -- As passagens de hoje entre os nós da cena (a chamada à IA não é passagem).
  ligadas AS (SELECT g.id, g.em, ml.painel_no(g.de_quem) AS de, ml.painel_no(g.para_quem) AS para, g.operacao
              FROM ml.diario g, hoje
              WHERE g.em >= hoje.dia::timestamp AT TIME ZONE 'America/Sao_Paulo' AND g.em <= now()
                AND ml.painel_no(g.de_quem) IS NOT NULL AND ml.painel_no(g.para_quem) IS NOT NULL),
  -- As dos últimos 15 segundos: de quem, para quem, o tipo e há quantos segundos; as iguais no mesmo segundo viram uma,
  -- com a conta (os contatos todos juntos).
  pass AS (SELECT l.de, l.para, l.operacao, floor(extract(epoch FROM now() - l.em))::int AS segundos, min(l.id) AS primeiro,
                  count(*) AS quantas
           FROM ligadas l WHERE l.em >= now() - interval '15 seconds'
           GROUP BY 1, 2, 3, 4),
  -- O gasto de cada dia do mês, como a ml.gasto_da_empresa() conta.
  dias AS (SELECT (x.em AT TIME ZONE 'America/Sao_Paulo')::date AS dia, sum(x.custo_reais) AS reais FROM ml.diario x
           WHERE x.em >= date_trunc('month', now() AT TIME ZONE 'America/Sao_Paulo') AT TIME ZONE 'America/Sao_Paulo'
             AND (x.papel IN ('diretora', 'pesquisadora', 'supervisora', 'analista')
                  OR x.missao_id IN (SELECT mi.id FROM ml.missoes mi WHERE mi.da_empresa))
           GROUP BY 1),
  -- Os abordados de cada um dos 30 dias, como o resumo do dia conta: a primeira mensagem ao contato saiu naquele dia, e
  -- uma do lote saiu no mesmo dia.
  desde AS (SELECT ((SELECT dia FROM hoje) - 29)::timestamp AT TIME ZONE 'America/Sao_Paulo' AS em),
  primeira AS (SELECT m.contato_id, min(m.enviada_em) AS em FROM ml.mensagens m
               WHERE m.direcao = 'saida' AND m.estado = 'enviada'
                 AND m.contato_id IN (SELECT x.contato_id FROM ml.mensagens x, desde
                                      WHERE x.direcao = 'saida' AND x.estado = 'enviada' AND x.enviada_em >= desde.em)
               GROUP BY 1),
  abord AS (SELECT ml.marca_do_contato(p.contato_id) AS marca, p.contato_id, p.em, (p.em AT TIME ZONE 'America/Sao_Paulo')::date AS dia
            FROM primeira p, desde
            WHERE p.em >= desde.em
              AND EXISTS (SELECT 1 FROM ml.mensagens l WHERE l.contato_id = p.contato_id AND l.direcao = 'saida'
                            AND l.estado = 'enviada' AND l.lote_id IS NOT NULL
                            AND (l.enviada_em AT TIME ZONE 'America/Sao_Paulo')::date = (p.em AT TIME ZONE 'America/Sao_Paulo')::date)),
  -- Os leads dos 30 dias anteriores aos últimos 30, contados como os dos últimos (cada entrada, cada pessoa uma vez).
  anteriores AS (SELECT o.marca, o.evento, count(DISTINCT o.contato_id) AS n FROM ml.origens_do_contato o
                 WHERE o.em >= now() - interval '60 days' AND o.em < now() - interval '30 days' GROUP BY 1, 2)
  SELECT jsonb_build_object(
    'em', (SELECT j->>'em' FROM t),
    -- O que espera o Jean (seção 3 do fluxo): as conversas escaladas, os lotes a aprovar, o plano da Diretora a decidir
    -- e as frentes freadas, que só ele retoma. As propostas da Analista viram PR e não entram.
    'esperam', jsonb_build_object(
      'conversas', COALESCE((SELECT sum((m->>'esperam_o_jean')::int) FROM t, jsonb_array_elements(t.j->'marcas') m), 0),
      'lotes', (SELECT count(*) FROM ml.lotes l JOIN ml.missoes mi ON mi.id = l.missao_id
                WHERE NOT l.liberado AND NOT l.recusado AND l.decidido_em IS NULL AND mi.estado <> 'encerrada'),
      'plano', (SELECT count(*) FROM ml.planos p WHERE p.estado = 'proposta' AND p.decidido_em IS NULL),
      'frentes_freadas', (SELECT count(*) FROM ml.frentes f WHERE f.estado = 'freada')),
    'empresa', jsonb_build_object(
      'cerca', (SELECT c.estado FROM ml.cerca c WHERE c.id),
      'frentes_ativas', (SELECT count(*) FROM ml.frentes f WHERE f.estado = 'ativa'),
      'frentes_freadas', (SELECT count(*) FROM ml.frentes f WHERE f.estado = 'freada'),
      'passos_ultima_hora', (SELECT count(*) FROM ultima u WHERE u.papel IN (SELECT papel FROM papeis)),
      'passos_5_minutos', (SELECT jsonb_agg((SELECT count(*) FROM ultima u WHERE u.papel IN (SELECT papel FROM papeis) AND u.k = kk) ORDER BY kk)
                           FROM generate_series(0, 11) kk),
      'papeis', (SELECT jsonb_object_agg(p.papel, jsonb_build_object(
          'passos', COALESCE((SELECT (j->'funcoes'->p.papel->>'passos')::int FROM t), 0),
          'contatos', COALESCE((SELECT (j->'funcoes'->p.papel->>'contatos')::int FROM t), 0),
          'ultima_hora', (SELECT count(*) FROM ultima u WHERE u.papel = p.papel),
          'agora', CASE WHEN COALESCE((SELECT cortado FROM teto), false) THEN 'parado_no_teto'
                        ELSE COALESCE((SELECT a.tipo FROM agora a WHERE a.papel = p.papel), 'esperando') END,
          'por_hora', (SELECT jsonb_agg(COALESCE((SELECT ph.n FROM porhora ph WHERE ph.papel = p.papel AND ph.h = hh), 0) ORDER BY hh)
                       FROM generate_series(0, 23) hh)))
        FROM papeis p),
      'passagens', COALESCE((SELECT jsonb_agg(jsonb_build_object('de', x.de, 'para', x.para, 'operacao', x.operacao,
                                'segundos', x.segundos, 'quantas', x.quantas) ORDER BY x.primeiro)
                              FROM pass x), '[]'::jsonb),
      -- O total de hoje de cada ligação (de quem, para quem).
      'ligacoes_hoje', COALESCE((SELECT jsonb_agg(jsonb_build_object('de', l.de, 'para', l.para, 'quantas', l.n) ORDER BY l.de, l.para)
                                 FROM (SELECT de, para, count(*) AS n FROM ligadas GROUP BY 1, 2) l), '[]'::jsonb)),
    -- Cada negócio: os abordados hoje e ontem, os leads dos 30 dias e dos 30 anteriores, as reuniões dos próximos 7 dias
    -- e, na RXSync, as clínicas em acompanhamento (na AVX, os pedidos de orçamento dos 30 dias); os abordados de cada um
    -- dos 30 dias e o funil dos 30 dias (abordados, os que responderam, os leads e os resultados do negócio, DEC-207).
    'marcas', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'marca', m->>'marca',
        'abordados_hoje', COALESCE((m->'hoje'->>'abordados')::int, 0),
        'abordados_ontem', (SELECT count(*) FROM abord b, hoje WHERE b.marca = m->>'marca' AND b.dia = hoje.dia - 1),
        'leads_30_dias', COALESCE((SELECT sum(v::int) FROM jsonb_each_text(m->'leads_30_dias') AS e(k, v)), 0),
        'leads_30_anteriores', COALESCE((SELECT sum(a.n) FROM anteriores a WHERE a.marca = m->>'marca'), 0),
        'reunioes_proximos_7_dias', COALESCE((m->>'reunioes_proximos_7_dias')::int, 0),
        'quarto', CASE m->>'marca'
          WHEN 'rxsync' THEN COALESCE((SELECT sum(v::int) FROM jsonb_each_text(m->'clinicas') AS e(k, v)), 0)
          ELSE COALESCE((m->>'pedidos_de_orcamento_30_dias')::int, 0) END,
        'abordados_30_dias', (SELECT jsonb_agg((SELECT count(*) FROM abord b WHERE b.marca = m->>'marca' AND b.dia = d) ORDER BY d)
                              FROM hoje, generate_series(hoje.dia - 29, hoje.dia, interval '1 day') g(x), LATERAL (SELECT g.x::date AS d) dd),
        'funil_30_dias', jsonb_build_object(
          'abordados', (SELECT count(*) FROM abord b WHERE b.marca = m->>'marca'),
          'responderam', (SELECT count(*) FROM abord b WHERE b.marca = m->>'marca'
                            AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = b.contato_id AND e.direcao = 'entrada' AND e.criada_em >= b.em)),
          'leads', COALESCE((SELECT sum(v::int) FROM jsonb_each_text(m->'leads_30_dias') AS e(k, v)), 0),
          'resultados', (SELECT count(DISTINCT r.pessoa_id) FROM ml.relacoes r
                         WHERE ml.ordem_da_etapa(r.etapa) >= 3
                           AND r.contato_id IN (SELECT b.contato_id FROM abord b WHERE b.marca = m->>'marca')))) ORDER BY o)
      FROM t, jsonb_array_elements(t.j->'marcas') WITH ORDINALITY AS a(m, o)), '[]'::jsonb),
    -- As frentes (DEC-288): o número, o negócio, o estado, a meta, quem pôs e quando, os contatos medidos desde a meta e
    -- os resultados do negócio desses contatos (DEC-207). Sem o nicho e sem a cidade.
    'frentes', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'frente', f.id, 'negocio', f.negocio, 'estado', f.estado,
        'amostra_minima', f.amostra_minima, 'resultados_meta', f.resultados_meta,
        'meta_por', COALESCE(f.meta_por, 'partida'),
        'meta_em', to_char(f.meta_em AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD'),
        'contatos', (SELECT count(*) FROM ml.contatos_medidos(f.id, f.meta_em)),
        'resultados', (SELECT count(DISTINCT r.pessoa_id) FROM ml.relacoes r
                       WHERE ml.ordem_da_etapa(r.etapa) >= 3
                         AND r.contato_id IN (SELECT cm.contato_id FROM ml.contatos_medidos(f.id, f.meta_em) cm))) ORDER BY f.id)
      FROM ml.frentes f WHERE f.estado <> 'fora'), '[]'::jsonb),
    'verba', jsonb_build_object(
      'gasto_hoje', floor(COALESCE((ml.gasto_da_empresa()->>'hoje')::numeric, 0))::int,
      'gasto_mes', floor(COALESCE((ml.gasto_da_empresa()->>'mes')::numeric, 0))::int,
      'verba_mes', floor(COALESCE((SELECT c.verba_mes_reais FROM ml.cerca c WHERE c.id), 0))::int,
      'teto_dia', floor(COALESCE((SELECT c.teto_dia_reais FROM ml.cerca c WHERE c.id), 0))::int,
      'por_dia', (SELECT jsonb_agg(floor(COALESCE((SELECT d.reais FROM dias d WHERE extract(day FROM d.dia) = dd), 0))::int ORDER BY dd)
                  FROM hoje, generate_series(1, extract(day FROM hoje.dia)::int) dd)));
$fn$;
COMMENT ON FUNCTION ml.painel_numeros() IS 'Os números da TV (DEC-282, DEC-288, DEC-289, trava 70): o que espera o Jean; a empresa (os passos da última hora e de cada 5 minutos, o que cada papel faz agora pela lista fixa, os passos de cada hora, as passagens dos últimos 15 segundos e o total de hoje de cada ligação); cada negócio (hoje e ontem, os leads dos 30 dias e dos 30 anteriores, os abordados de cada dia e o funil dos 30 dias); as frentes com a meta; e a verba de cada dia, em reais inteiros. Nunca texto, nome, apelido, nicho, cidade nem número de telefone.';
REVOKE ALL ON FUNCTION ml.painel_numeros() FROM PUBLIC;
