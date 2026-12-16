-- 207_recusa_do_nicho.sql — O "bora trabalhar" diz qual nicho recusou (DEC-445; completa a DEC-418 e a DEC-442).
-- Quem usa: o 74 (a ml.bora_trabalhar); o Projeto mostra a recusa ao Jean (seção 5.2 do detalhe do Projeto).
-- Pode rodar de novo: sim. CREATE OR REPLACE.
-- Apaga dado: não. Não muda dado nenhum.
--
-- O que é: em 16/12/2026, a recusa `nicho_sem_abertura` não dizia qual nicho da cerca não tinha abertura, e o Jean não
--   sabia qual corrigir. Agora a recusa traz `nichos`: os nichos das frentes que não estão na lista dos nichos
--   (ml.testes_li) nem têm um roteiro da RXSync de mesma chave, com o nome como o Jean escreveu (até 60 letras, sem
--   caractere de controle), sem repetir. É a ml.bora_trabalhar do sql/194 com só essa mudança: a ordem das conferências,
--   os outros motivos e o que ela grava ficam iguais. O nome do nicho é do Jean, não de terceiro, e não vai ao registro
--   do comando (ml.comandos guarda só o motivo).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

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
  v_reg  text;
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id FOR UPDATE;
  SELECT * INTO v FROM ml.verba WHERE id;

  IF v_acao = 'ligar' THEN
    IF jsonb_typeof(ce) IS DISTINCT FROM 'object' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_incompleta'); END IF;
    -- A região (DEC-304): "Brasil" ou uma UF. Com ela, as frentes do Jean são opcionais e a Diretora escolhe as cidades
    -- e os nichos dentro dela; sem ela, como antes, de 1 a 10 frentes.
    v_reg := CASE WHEN jsonb_typeof(ce->'regiao') = 'string' THEN ml.regiao_normal(ce->>'regiao') END;
    IF COALESCE(jsonb_typeof(ce->'regiao'), 'null') <> 'null' AND v_reg IS NULL THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'regiao_invalida');
    END IF;
    IF COALESCE(jsonb_typeof(ce->'frentes'), 'array') <> 'array'
       OR jsonb_array_length(COALESCE(ce->'frentes', '[]')) > 10
       OR (v_reg IS NULL AND jsonb_array_length(COALESCE(ce->'frentes', '[]')) = 0) THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_incompleta');
    END IF;
    IF (SELECT parado FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'parar_tudo_ligado'); END IF;
    IF NOT (SELECT numero_no_ar FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'numero_fora'); END IF;
    -- As frentes: o nicho e a cidade. Sem o teste de legítimo interesse (DEC-418): o nicho é o da lista dos nichos ou,
    -- novo, o de um roteiro da RXSync que o Jean aprovou (ml.roteiros, pela chave do nicho); sem nenhum dos dois, não
    -- há abertura do nicho, e a cerca recusa.
    FOR f IN SELECT * FROM jsonb_array_elements(COALESCE(ce->'frentes', '[]')) LOOP
      v_nic := ml.chave_do_nicho(f->>'nicho');
      v_cid := btrim(COALESCE(f->>'cidade', ''));
      SELECT t.negocio INTO v_neg FROM ml.testes_li t WHERE t.nicho = v_nic;
      IF v_neg IS NULL AND EXISTS (SELECT 1 FROM ml.roteiros r WHERE r.negocio = 'rxsync' AND ml.chave_do_nicho(r.nicho) = v_nic) THEN
        v_neg := 'rxsync';
      END IF;
      -- O nicho sem abertura diz quais (DEC-445): todos os nichos das frentes que não estão na lista dos nichos nem têm
      -- um roteiro da RXSync de mesma chave, com o nome como o Jean escreveu (curto e sem caractere de controle), para o
      -- Projeto mostrar a ele. A cerca inteira continua não ligando.
      IF v_nic IS NULL OR v_neg IS NULL THEN
        RETURN ml.recusar_comando(v_cmd, NULL, 'nicho_sem_abertura') || jsonb_build_object('nichos', COALESCE((
          SELECT jsonb_agg(DISTINCT x.nome) FROM (
            SELECT left(btrim(regexp_replace(COALESCE(g->>'nicho', ''), '[[:cntrl:]]+', ' ', 'g')), 60) AS nome, ml.chave_do_nicho(g->>'nicho') AS chave
            FROM jsonb_array_elements(ce->'frentes') g) x
          WHERE x.nome <> ''
            AND (x.chave IS NULL OR NOT (EXISTS (SELECT 1 FROM ml.testes_li t WHERE t.nicho = x.chave)
                                      OR EXISTS (SELECT 1 FROM ml.roteiros r WHERE r.negocio = 'rxsync' AND ml.chave_do_nicho(r.nicho) = x.chave)))),
          '[]'::jsonb));
      END IF;
      IF v_neg IS DISTINCT FROM lower(btrim(COALESCE(f->>'negocio', v_neg))) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'negocio_do_nicho'); END IF;
      -- A AVX ficou só com o site (DEC-331, trava 108): ela não prospecta para a AVX.
      IF v_neg = 'avx' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'avx_so_site'); END IF;
      IF v_cid !~ '^[[:alpha:]][[:alpha:] .''-]{1,79}$' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cidade_invalida'); END IF;
      IF NOT v_neg = ANY (v_negs) THEN v_negs := v_negs || v_neg; END IF;
    END LOOP;
    -- Com a região, o negócio da cerca é a RXSync, o único que a empresa prospecta (DEC-331, DEC-418).
    IF v_reg IS NOT NULL AND NOT 'rxsync' = ANY (v_negs) THEN v_negs := v_negs || 'rxsync'::text; END IF;
    IF cardinality(v_negs) = 0 THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_incompleta'); END IF;
    -- A verba e o teto do dia, dentro dos tetos da ml.verba (DEC-206, DEC-238).
    v_mes := CASE WHEN (ce->>'verba_mes') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (ce->>'verba_mes')::numeric END;
    v_dia := CASE WHEN (ce->>'teto_dia') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (ce->>'teto_dia')::numeric END;
    IF v_mes IS NULL OR v_mes <= 0 OR v_mes > v.teto_mes_reais THEN RETURN ml.recusar_comando(v_cmd, NULL, 'verba_fora_do_teto'); END IF;
    IF v_dia IS NULL OR v_dia <= 0 OR v_dia > COALESCE(v.teto_dia_reais, v_mes) OR v_dia > v_mes THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'teto_dia_fora');
    END IF;
    -- A janela da cerca: a que o Jean aprovou ou, sem ela, a padrão (DEC-263); uma faixa (início e fim) ou as faixas.
    -- Sem a janela do Jean, a da empresa: a padrão só nos dias úteis, das 8h às 19h (DEC-263, DEC-418), sem o sábado.
    v_jan := CASE WHEN jsonb_typeof(ce->'janela') IS NULL OR jsonb_typeof(ce->'janela') = 'null'
                  THEN '{"faixas": [{"dias": [1, 2, 3, 4, 5], "inicio": "08:00", "fim": "19:00"}]}'::jsonb ELSE ce->'janela' END;
    IF NOT ml.janela_valida(v_jan) OR NOT ((v_jan ? 'inicio' AND v_jan ? 'fim') OR v_jan ? 'faixas') THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'janela_invalida');
    END IF;
    -- As aberturas não vêm mais na cerca (DEC-418): cada nicho usa a abertura testada dele (ml.abertura_do_nicho), no
    -- lote do dia. O manual do negócio continua publicado.
    FOREACH v_neg IN ARRAY v_negs LOOP
      IF ml.ler_manual('negocio_' || v_neg) IS NULL THEN RETURN ml.recusar_comando(v_cmd, NULL, 'sem_manual'); END IF;
      -- A chave do negócio fica na cerca (a Diretora lê dela os negócios da cerca), sem abertura nenhuma.
      v_ab := v_ab || jsonb_build_object(v_neg, '[]'::jsonb);
    END LOOP;
    -- Grava: as frentes da cerca nova (a freada continua freada: só o "retoma a frente" a solta), as de fora saem. A
    -- freada que sai guarda o freio e volta freada: duas cercas seguidas não soltam freio nenhum (trava 61).
    FOR f IN SELECT * FROM jsonb_array_elements(COALESCE(ce->'frentes', '[]')) LOOP
      v_nic := ml.chave_do_nicho(f->>'nicho');
      v_cid := btrim(f->>'cidade');
      -- O nicho novo entra na lista, ligado ao roteiro dele (o mais novo com a mesma chave), sem teste (DEC-418).
      INSERT INTO ml.testes_li (nicho, negocio, termo, roteiro_nicho)
      SELECT v_nic, 'rxsync', CASE WHEN r.nicho ~ '^[^[:cntrl:]<>]{2,60}$' THEN r.nicho END, r.nicho
      FROM ml.roteiros r WHERE r.negocio = 'rxsync' AND ml.chave_do_nicho(r.nicho) = v_nic
      ORDER BY r.id DESC LIMIT 1
      ON CONFLICT (nicho) DO NOTHING;
      -- A mesma cidade escrita com outra maiúscula é a mesma frente.
      v_cid := COALESCE((SELECT x.cidade FROM ml.frentes x WHERE x.nicho = v_nic AND lower(x.cidade) = lower(v_cid) LIMIT 1), v_cid);
      INSERT INTO ml.frentes (negocio, nicho, cidade)
      VALUES ((SELECT t.negocio FROM ml.testes_li t WHERE t.nicho = v_nic), v_nic, v_cid)
      ON CONFLICT (nicho, cidade) DO UPDATE SET estado = CASE WHEN ml.frentes.estado <> 'fora' THEN ml.frentes.estado
                                                              WHEN ml.frentes.freio IS NULL THEN 'ativa' ELSE 'freada' END
      RETURNING id INTO v_id;
      v_ids := v_ids || v_id;
    END LOOP;
    -- As frentes que a Diretora escolheu ficam, se continuam na região e num negócio da cerca.
    UPDATE ml.frentes SET estado = 'fora' WHERE NOT (id = ANY (v_ids)) AND estado <> 'fora'
      AND NOT (v_reg IS NOT NULL AND origem = 'diretora' AND negocio = ANY (v_negs) AND (v_reg = 'Brasil' OR uf = v_reg));
    UPDATE ml.cerca SET estado = 'ligada', pausada_por = NULL, versao = versao + 1, verba_mes_reais = v_mes,
      teto_dia_reais = v_dia, janela = v_jan, aberturas = v_ab, regiao = v_reg, primeira_em = COALESCE(primeira_em, now()),
      aprovada_em = now(), mudou_em = now()
    WHERE id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    -- O Projeto mostra ao Jean os nichos da cerca que ainda não têm abertura testada: eles não recebem abordagem.
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'versao', c.versao + 1, 'regiao', v_reg, 'frentes', to_jsonb(v_ids),
      'nichos_sem_abertura', COALESCE((SELECT jsonb_agg(DISTINCT x.nicho) FROM ml.frentes x
                                       WHERE x.id = ANY (v_ids) AND ml.abertura_do_nicho(x.nicho) IS NULL), '[]'::jsonb));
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
COMMENT ON FUNCTION ml.bora_trabalhar(jsonb) IS 'Workflow 74: o "bora trabalhar" (ligar a cerca aprovada, com a região no lugar das cidades, DEC-304, pausar, retomar, retomar uma frente freada) e o "mudar verba e meta" (a verba e o teto da cerca; a meta de uma frente ou, sem frente, a de partida e a de todas; DEC-210, DEC-211, DEC-222, DEC-288; travas 60 e 61). Nunca manda mensagem; a AVX não entra na cerca, que só aceita a RXSync (DEC-331, trava 108). Desde a DEC-418, sem o teste de legítimo interesse e sem as aberturas na cerca: o nicho é o da lista ou o de um roteiro da RXSync, e cada nicho usa a abertura testada dele (trava 126). O nicho_sem_abertura traz em nichos os nomes recusados, como o Jean escreveu (DEC-445).';
REVOKE ALL ON FUNCTION ml.bora_trabalhar(jsonb) FROM PUBLIC;
