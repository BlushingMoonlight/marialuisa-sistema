-- 170: os retornos que o robô parou, as pendências dos revisores de 10/12 (DEC-385, sobre o sql/053, o sql/136 e o
-- sql/156).
-- O que é:
-- 1. A marca do Jean: o "parar retornos" do comando 60 grava relacoes.parados_pelo_jean_em (antes, a desmarcação do robô
--    procurava a frase da atividade na linha do tempo); o "voltar retornos" tira as duas marcas. As relações paradas
--    hoje recebem a marca pela última atividade do Jean em cada uma (só na carga desta vez).
-- 2. A marca do robô sai também do mesmo número sem ficha: a ml.desmarcar_so_robo devolve os retornos das relações de
--    todo contato com o mesmo número, com ficha no CRM ou sem.
-- 3. A junção das fichas leva as duas marcas: a relação que fica não perde a data do robô (antes ficava parada até o
--    Jean voltar os retornos), nem a base do retorno que o robô parou, e a marca do Jean vence.
-- Quem usa: o 60 (ml.comando_atualizar_crm), o 21 (ml.desmarcar_so_robo) e a junção das fichas (o gatilho do sql/136).
-- Pode rodar de novo: sim (ADD COLUMN IF NOT EXISTS, CREATE OR REPLACE; a carga só marca quem ainda não tem marca).
-- Apaga dado: não.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS parados_pelo_jean_em timestamptz;
COMMENT ON COLUMN ml.relacoes.parados_pelo_jean_em IS 'Quando o Jean pediu para parar os retornos desta relação (o comando 60, DEC-185); vazio quando ele não pediu ou pediu para voltar. A volta pelo robô (DEC-372) nunca tira esta marca (DEC-385).';

-- A carga: a relação parada cujo último pedido do Jean na linha do tempo foi o de parar recebe a marca, com a data dele.
UPDATE ml.relacoes rl SET parados_pelo_jean_em = u.quando
FROM (SELECT DISTINCT ON (a.relacao_id) a.relacao_id, a.quando, a.texto
      FROM ml.atividades a
      WHERE a.tipo = 'jean_contou' AND a.quem = 'jean'
        AND a.texto IN ('O Jean pediu: os retornos param', 'O Jean pediu: os retornos voltam')
      ORDER BY a.relacao_id, a.quando DESC, a.id DESC) u
WHERE u.relacao_id = rl.id AND u.texto = 'O Jean pediu: os retornos param'
  AND rl.retornos_parados AND rl.parados_pelo_jean_em IS NULL;

-- Devolve {ok, motivo, acao, candidatos (quando não sabe qual), pessoa (o nome achado), tipo, etapa}.
CREATE OR REPLACE FUNCTION ml.comando_atualizar_crm(p_pedido jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_acao   text := lower(btrim(COALESCE(p_pedido->>'acao', '')));
  v_tipo   text;
  v_ids    bigint[];
  v_pes    ml.pessoas;
  v_outra  ml.pessoas;
  r        ml.relacoes;
  v_etapa  text;
  v_motivo text;
  v_data   timestamptz;
  v_txt    text;
  v_rec    text;
  v_emp    bigint;
  v_vel    bigint;
  v_lista  text[];
  v_falta  text;
  v_n      integer;
  v_certo  boolean;
  v_dtxt   text;
  -- Acha uma pessoa pelo id que o Jean escolheu ou pelo nome e o final; devolve os ids achados.
BEGIN
  IF v_acao NOT IN ('etapa', 'proximo_passo', 'nota', 'parar_retornos', 'voltar_retornos', 'pausar_todos', 'voltar_todos',
                    'mesma_empresa') THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'acao_invalida');
  END IF;

  -- Todos os retornos param ou voltam (DEC-185): sem pessoa.
  IF v_acao IN ('pausar_todos', 'voltar_todos') THEN
    UPDATE ml.estado_geral SET retornos_pausados = (v_acao = 'pausar_todos');
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao);
  END IF;

  -- O tipo, se o Jean disse o negócio.
  IF NULLIF(btrim(COALESCE(p_pedido->>'negocio', '')), '') IS NOT NULL THEN
    v_tipo := ml.tipo_pelo_nome(p_pedido->>'negocio');
    IF v_tipo IS NULL THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'negocio_invalido'); END IF;
  END IF;

  -- A pessoa: pelo id escolhido, ou pelo nome (e o final do número).
  IF COALESCE(p_pedido->>'pessoa_id', '') ~ '^[0-9]{1,18}$' THEN
    v_ids := ARRAY(SELECT id FROM ml.pessoas WHERE id = (p_pedido->>'pessoa_id')::bigint);
    v_certo := true;
  ELSE
    SELECT array_agg(a.id), bool_and(a.certo) INTO v_ids, v_certo
    FROM ml.achar_pessoas(p_pedido->>'pessoa', NULLIF(regexp_replace(COALESCE(p_pedido->>'final', ''), '\D', '', 'g'), ''), v_tipo) a;
    v_ids := COALESCE(v_ids, '{}');
  END IF;
  IF cardinality(v_ids) = 0 THEN
    PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'pessoa_nao_achada');
    RETURN jsonb_build_object('ok', false, 'motivo', 'pessoa_nao_achada', 'acao', v_acao, 'candidatos', '[]'::jsonb);
  ELSIF cardinality(v_ids) > 1 OR NOT v_certo THEN
    -- Mais de uma, ou uma só por um pedaço do nome: não grava e pergunta qual.
    PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'qual_pessoa');
    RETURN jsonb_build_object('ok', false, 'motivo', 'qual_pessoa', 'acao', v_acao, 'candidatos', ml.candidatos_crm(v_ids[1:5]));
  END IF;
  SELECT * INTO v_pes FROM ml.pessoas WHERE id = v_ids[1] FOR UPDATE;

  -- A nota é da pessoa, não da relação.
  IF v_acao = 'nota' THEN
    v_rec := ml.anotar_nota(v_pes.id, 'jean', p_pedido->>'nota');
    IF v_rec = 'ja_era' THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
      RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'ja_era', true);
    END IF;
    IF v_rec IS NOT NULL THEN RETURN ml.recusar_comando('atualizar_crm', NULL, v_rec); END IF;
    INSERT INTO ml.atividades (pessoa_id, quem, tipo, texto) VALUES (v_pes.id, 'jean', 'jean_contou', 'O Jean anotou uma nota');
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  -- "A A e a B são a mesma empresa" (DEC-188: o Jean dá a certeza).
  IF v_acao = 'mesma_empresa' THEN
    IF COALESCE(p_pedido->>'outra_id', '') ~ '^[0-9]{1,18}$' THEN
      v_ids := ARRAY(SELECT id FROM ml.pessoas WHERE id = (p_pedido->>'outra_id')::bigint);
      v_certo := true;
    ELSE
      SELECT array_agg(a.id), bool_and(a.certo) INTO v_ids, v_certo
      FROM ml.achar_pessoas(p_pedido->>'outra', NULLIF(regexp_replace(COALESCE(p_pedido->>'outra_final', ''), '\D', '', 'g'), ''), NULL) a
      WHERE a.id <> v_pes.id;
      v_ids := COALESCE(v_ids, '{}');
    END IF;
    v_ids := array_remove(v_ids, v_pes.id);
    IF cardinality(v_ids) = 0 THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'outra_nao_achada');
      RETURN jsonb_build_object('ok', false, 'motivo', 'outra_nao_achada', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'candidatos', '[]'::jsonb);
    ELSIF cardinality(v_ids) > 1 OR NOT v_certo THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'qual_outra');
      RETURN jsonb_build_object('ok', false, 'motivo', 'qual_outra', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'candidatos', ml.candidatos_crm(v_ids[1:5]));
    END IF;
    SELECT * INTO v_outra FROM ml.pessoas WHERE id = v_ids[1] FOR UPDATE;
    IF v_pes.empresa_id IS NOT NULL AND v_pes.empresa_id = v_outra.empresa_id THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
      RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'outra', left(v_outra.nome, 80), 'ja_era', true);
    END IF;
    v_emp := COALESCE(v_pes.empresa_id, v_outra.empresa_id);
    IF v_emp IS NULL THEN
      INSERT INTO ml.empresas (nome) VALUES (left(COALESCE(NULLIF(btrim(p_pedido->>'empresa'), ''), v_pes.nome), 200)) RETURNING id INTO v_emp;
    END IF;
    -- As duas empresas viram uma: quem estava na outra vem para esta, e a outra sai, deixando o CNPJ, o site e o lugar
    -- que esta não tinha.
    v_vel := CASE WHEN v_outra.empresa_id IS DISTINCT FROM v_emp THEN v_outra.empresa_id
                  WHEN v_pes.empresa_id IS DISTINCT FROM v_emp THEN v_pes.empresa_id END;
    IF v_vel IS NOT NULL THEN
      UPDATE ml.pessoas SET empresa_id = v_emp WHERE empresa_id = v_vel;
      WITH velha AS (DELETE FROM ml.empresas WHERE id = v_vel RETURNING cnpj, site_dominio, place_id)
      UPDATE ml.empresas e SET cnpj = COALESCE(e.cnpj, velha.cnpj), site_dominio = COALESCE(e.site_dominio, velha.site_dominio),
        place_id = COALESCE(e.place_id, velha.place_id)
      FROM velha WHERE e.id = v_emp;
    END IF;
    UPDATE ml.pessoas SET empresa_id = v_emp WHERE id IN (v_pes.id, v_outra.id);
    INSERT INTO ml.atividades (pessoa_id, quem, tipo, texto) VALUES
      (v_pes.id, 'jean', 'jean_contou', 'O Jean contou: é a mesma empresa de outra pessoa do CRM'),
      (v_outra.id, 'jean', 'jean_contou', 'O Jean contou: é a mesma empresa de outra pessoa do CRM');
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'outra', left(v_outra.nome, 80));
  END IF;

  -- A relação: a do tipo que o Jean disse; senão, a única de venda (ou a única que houver).
  IF v_tipo IS NULL THEN
    v_lista := ARRAY(SELECT r2.tipo FROM ml.relacoes r2 JOIN ml.tipos_crm t ON t.chave = r2.tipo
                     WHERE r2.pessoa_id = v_pes.id AND (t.funil OR v_acao IN ('parar_retornos', 'voltar_retornos', 'proximo_passo')) ORDER BY r2.id);
    IF cardinality(v_lista) > 1 AND v_acao IN ('parar_retornos', 'voltar_retornos') THEN
      v_lista := ARRAY(SELECT r2.tipo FROM ml.relacoes r2 JOIN ml.tipos_crm t ON t.chave = r2.tipo
                       WHERE r2.pessoa_id = v_pes.id AND t.retornos ORDER BY r2.id);
    END IF;
    IF cardinality(v_lista) = 0 THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'sem_relacao');
      RETURN jsonb_build_object('ok', false, 'motivo', 'sem_relacao', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
    ELSIF cardinality(v_lista) > 1 AND v_acao NOT IN ('parar_retornos', 'voltar_retornos') THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'qual_negocio');
      RETURN jsonb_build_object('ok', false, 'motivo', 'qual_negocio', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80),
        'candidatos', ml.candidatos_crm(ARRAY[v_pes.id]));
    END IF;
  ELSE
    v_lista := ARRAY[v_tipo];
  END IF;

  -- Parar ou voltar os retornos de uma pessoa: em todas as relações dela com retornos (ou na do negócio dito). Não
  -- bloqueia o número: se ela escrever, ela responde.
  IF v_acao IN ('parar_retornos', 'voltar_retornos') THEN
    -- A marca do Jean (DEC-385): o "parar" grava a data em parados_pelo_jean_em, que o robô nunca tira; o "voltar" tira
    -- a marca dele e a do robô.
    UPDATE ml.relacoes SET retornos_parados = (v_acao = 'parar_retornos'),
           parados_pelo_jean_em = CASE WHEN v_acao = 'parar_retornos' THEN now() END,
           parados_por_robo_em = CASE WHEN v_acao = 'parar_retornos' THEN parados_por_robo_em END
    WHERE pessoa_id = v_pes.id AND tipo = ANY (v_lista);
    GET DIAGNOSTICS v_n = ROW_COUNT;
    IF v_n = 0 THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'sem_relacao');
      RETURN jsonb_build_object('ok', false, 'motivo', 'sem_relacao', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
    END IF;
    FOR r IN SELECT * FROM ml.relacoes WHERE pessoa_id = v_pes.id AND tipo = ANY (v_lista) LOOP
      PERFORM ml.ajustar_acompanhamento(r.id);
      INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto)
      VALUES (v_pes.id, r.id, 'jean', 'jean_contou', CASE WHEN v_acao = 'parar_retornos' THEN 'O Jean pediu: os retornos param' ELSE 'O Jean pediu: os retornos voltam' END);
    END LOOP;
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  SELECT * INTO r FROM ml.relacoes WHERE pessoa_id = v_pes.id AND tipo = v_lista[1] FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'sem_relacao');
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_relacao', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  -- O próximo passo do Jean (até 120 letras) e, se ele disse, a data.
  IF v_acao = 'proximo_passo' THEN
    v_txt := btrim(regexp_replace(COALESCE(p_pedido->>'passo', ''), '\s+', ' ', 'g'));
    IF v_txt = '' THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'sem_passo'); END IF;
    IF length(v_txt) > 120 THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'passo_longo'); END IF;
    IF ml.nota_sensivel(v_txt) THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'nota_sensivel'); END IF;
    v_dtxt := NULLIF(btrim(COALESCE(p_pedido->>'data', '')), '');
    v_data := ml.data_do_jean(v_dtxt);
    -- A data que veio e não vale (ou já passou) não some calada: ela pergunta de novo.
    IF v_dtxt IS NOT NULL AND (v_data IS NULL OR (v_data AT TIME ZONE 'America/Sao_Paulo')::date < (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
      RETURN ml.recusar_comando('atualizar_crm', NULL, 'data_invalida');
    END IF;
    UPDATE ml.relacoes SET proximo_passo = v_txt, proximo_passo_em = (v_data AT TIME ZONE 'America/Sao_Paulo')::date WHERE id = r.id;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto) VALUES (v_pes.id, r.id, 'jean', 'jean_contou', left('Próximo passo do Jean: ' || v_txt, 200));
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'tipo', r.tipo,
      'data', to_char(v_data AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD'));
  END IF;

  -- A etapa (DEC-185): só nos tipos com funil.
  IF NOT (SELECT funil FROM ml.tipos_crm WHERE chave = r.tipo) THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'sem_funil');
  END IF;
  v_etapa := lower(btrim(COALESCE(p_pedido->>'etapa', '')));
  IF v_etapa NOT IN ('interessado', 'lead', 'reuniao_marcada', 'reuniao_feita', 'proposta_enviada', 'negociacao', 'ganho', 'perdido', 'agora_nao') THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'etapa_invalida');
  END IF;
  IF v_etapa = 'perdido' THEN
    v_motivo := lower(btrim(COALESCE(p_pedido->>'motivo', '')));
    IF v_motivo NOT IN ('sem_interesse', 'sem_resposta', 'sem_decisao', 'preco', 'ja_tem_outro', 'sem_orcamento', 'nao_decide',
                        'nao_atende', 'pediu_para_sair', 'outro') THEN
      v_motivo := 'outro';
    END IF;
  END IF;
  v_dtxt := NULLIF(btrim(COALESCE(p_pedido->>'data', '')), '');
  v_data := ml.data_do_jean(v_dtxt);
  IF v_dtxt IS NOT NULL AND v_etapa IN ('reuniao_marcada', 'agora_nao')
     AND (v_data IS NULL OR (v_data AT TIME ZONE 'America/Sao_Paulo')::date < (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
    -- A data que veio e não vale, ou a reunião no passado: não grava calado (o Jean diz de novo).
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'data_invalida');
  END IF;
  IF v_data IS NOT NULL AND v_etapa = 'agora_nao'
     AND ((v_data AT TIME ZONE 'America/Sao_Paulo')::date <= (now() AT TIME ZONE 'America/Sao_Paulo')::date
          OR (v_data AT TIME ZONE 'America/Sao_Paulo')::date > (now() AT TIME ZONE 'America/Sao_Paulo')::date + 150) THEN
    -- Até 5 meses, como a da conversa (DEC-181, DEC-189).
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'data_invalida');
  END IF;

  UPDATE ml.relacoes SET etapa = v_etapa, motivo_perda = v_motivo, etapa_por = 'jean', atualizada_em = now(),
    -- O fim que veio do fim dos retornos sai: a etapa nova é do Jean.
    fim = NULL,
    reuniao_em = CASE WHEN v_etapa = 'reuniao_marcada' THEN COALESCE(v_data, reuniao_em) ELSE reuniao_em END,
    volta_em = CASE WHEN v_etapa = 'agora_nao' THEN (v_data AT TIME ZONE 'America/Sao_Paulo')::date END,
    -- A etapa dada pelo Jean recomeça a contagem dos retornos a partir de agora (DEC-186: a proposta enviada; o "agora
    -- não" com data, até a volta): reabrir uma relação parada nunca faz um retorno ou o fim sair na hora (trava 53).
    retorno_base_em = now(), retornos_feitos = 0, ultimo_retorno_em = NULL
  WHERE id = r.id;
  PERFORM ml.ajustar_acompanhamento(r.id);
  INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto)
  VALUES (v_pes.id, r.id, 'jean', 'jean_contou', 'O Jean contou: ' || CASE v_etapa
      WHEN 'interessado' THEN 'interessado' WHEN 'lead' THEN 'lead' WHEN 'reuniao_marcada' THEN 'reunião marcada'
      WHEN 'reuniao_feita' THEN 'reunião feita' WHEN 'proposta_enviada' THEN 'proposta enviada' WHEN 'negociacao' THEN 'negociação'
      WHEN 'ganho' THEN 'fechou' WHEN 'perdido' THEN 'perdido (' || replace(v_motivo, '_', ' ') || ')' ELSE 'agora não' END
      || CASE WHEN v_data IS NOT NULL AND v_etapa IN ('reuniao_marcada', 'agora_nao') THEN ', ' || to_char(v_data AT TIME ZONE 'America/Sao_Paulo', 'DD/MM') ELSE '' END);
  PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
  RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'tipo', r.tipo, 'etapa', v_etapa,
    'data', CASE WHEN v_etapa IN ('reuniao_marcada', 'agora_nao') THEN to_char(v_data AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD') END);
END
$fn$;
COMMENT ON FUNCTION ml.comando_atualizar_crm(jsonb) IS 'Workflow 60 (DEC-185): o Jean conta e ela anota a etapa, o próximo passo, a reunião, a nota, os retornos parados ou voltando e a mesma empresa. Nunca manda mensagem e nunca cria pessoa; com nenhuma ou várias pessoas, devolve as achadas para ela perguntar qual (trava 53).';
REVOKE ALL ON FUNCTION ml.comando_atualizar_crm(jsonb) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.juntar_campos_da_relacao(p_fica bigint, p_sai ml.relacoes)
RETURNS void
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  UPDATE ml.relacoes r SET
    contato_id = COALESCE(r.contato_id, p_sai.contato_id),
    missao_origem_id = COALESCE(r.missao_origem_id, p_sai.missao_origem_id),
    retorno_em = CASE WHEN r.retorno_em IS NULL THEN p_sai.retorno_em ELSE r.retorno_em END,
    -- A base e a contagem vêm também da que sai parada pelo robô (que tirou a data do retorno), quando a que fica não tem
    -- base: sem ela, o retorno não voltaria quando uma pessoa responde (DEC-385).
    retorno_base_em = CASE WHEN r.retorno_em IS NULL AND (p_sai.retorno_em IS NOT NULL OR (p_sai.parados_por_robo_em IS NOT NULL AND r.retorno_base_em IS NULL))
                           THEN p_sai.retorno_base_em ELSE r.retorno_base_em END,
    retornos_feitos = CASE WHEN r.retorno_em IS NULL AND (p_sai.retorno_em IS NOT NULL OR (p_sai.parados_por_robo_em IS NOT NULL AND r.retorno_base_em IS NULL))
                           THEN p_sai.retornos_feitos ELSE r.retornos_feitos END,
    -- O "parar os retornos" do Jean (DEC-185) sempre vence, de qualquer uma das duas.
    retornos_parados = r.retornos_parados OR p_sai.retornos_parados,
    -- As duas marcas do parado vêm junto (DEC-385): a do Jean, de qualquer uma das duas, vence; a data do robô só fica
    -- quando o robô é o único motivo do parado (o parado sem marca nenhuma, de antes da data, segura a relação).
    parados_pelo_jean_em = GREATEST(CASE WHEN r.retornos_parados THEN r.parados_pelo_jean_em END,
                                    CASE WHEN p_sai.retornos_parados THEN p_sai.parados_pelo_jean_em END),
    parados_por_robo_em = CASE WHEN (r.retornos_parados AND (r.parados_por_robo_em IS NULL OR r.parados_pelo_jean_em IS NOT NULL))
                                 OR (p_sai.retornos_parados AND p_sai.parados_pelo_jean_em IS NOT NULL)
                                 OR (p_sai.retornos_parados AND p_sai.parados_por_robo_em IS NULL) THEN NULL
                               ELSE GREATEST(r.parados_por_robo_em, p_sai.parados_por_robo_em) END,
    ultimo_retorno_em = GREATEST(r.ultimo_retorno_em, p_sai.ultimo_retorno_em),
    proximo_passo = CASE WHEN r.proximo_passo IS NULL THEN p_sai.proximo_passo ELSE r.proximo_passo END,
    proximo_passo_em = CASE WHEN r.proximo_passo IS NULL AND p_sai.proximo_passo IS NOT NULL THEN p_sai.proximo_passo_em ELSE r.proximo_passo_em END,
    volta_em = COALESCE(r.volta_em, p_sai.volta_em),
    reuniao_em = COALESCE(r.reuniao_em, p_sai.reuniao_em)
  WHERE r.id = p_fica;
$fn$;
COMMENT ON FUNCTION ml.juntar_campos_da_relacao(bigint, ml.relacoes) IS 'Na junção das fichas: no que a relação que fica não tem, o contato da conversa, a missão de origem, os retornos, o próximo passo, a volta e a reunião da que sai (DEC-369); as marcas do parado, a do Jean e a do robô, vêm junto (DEC-385).';
REVOKE ALL ON FUNCTION ml.juntar_campos_da_relacao(bigint, ml.relacoes) FROM PUBLIC;

-- Como entra na junção sem mudar a ml.juntar_pessoas_crm do sql/150 (que, montada do zero, vem depois deste arquivo):
-- antes de o contato trocar de ficha, a troca fica anotada na transação (ml.ficha_trocando, as duas fichas); quando a


-- A marca sai (DEC-372): uma pessoa respondeu. Tira a marca de todos os contatos da pessoa, zera a contagem e devolve
-- os retornos que o robô parou, com a data calculada de novo. Volta se havia marca.
CREATE OR REPLACE FUNCTION ml.desmarcar_so_robo(p_contato bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_tinha boolean; r record;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  v_tinha := ml.so_robo_na_pessoa(k.id);
  UPDATE ml.contatos x SET robo_seguidas = 0, robo_ultima_entrada = NULL WHERE x.id = k.id AND x.robo_seguidas <> 0;
  IF NOT v_tinha THEN RETURN false; END IF;
  UPDATE ml.contatos x SET so_robo_em = NULL
  WHERE x.so_robo_em IS NOT NULL
    AND (x.id = k.id OR x.numero_hmac = k.numero_hmac OR (k.pessoa_id IS NOT NULL AND x.pessoa_id = k.pessoa_id));
  -- Os retornos que o robô parou voltam, menos onde o Jean pediu para parar (a marca parados_pelo_jean_em, DEC-385):
  -- esses só tiram a marca do robô e continuam parados. Valem as relações do contato, de todo contato com o mesmo número
  -- (com ficha no CRM ou sem) e das fichas desses contatos (DEC-385).
  FOR r IN SELECT rl.id, rl.parados_pelo_jean_em IS NOT NULL AS jean_parou
           FROM ml.relacoes rl
           WHERE rl.parados_por_robo_em IS NOT NULL
             AND (rl.contato_id IN (SELECT x.id FROM ml.contatos x WHERE x.id = k.id OR x.numero_hmac = k.numero_hmac)
                  OR rl.pessoa_id IN (SELECT x.pessoa_id FROM ml.contatos x
                                      WHERE x.pessoa_id IS NOT NULL AND (x.id = k.id OR x.numero_hmac = k.numero_hmac)))
  LOOP
    IF r.jean_parou THEN
      UPDATE ml.relacoes SET parados_por_robo_em = NULL WHERE id = r.id;
    ELSE
      UPDATE ml.relacoes SET retornos_parados = false, parados_por_robo_em = NULL WHERE id = r.id;
      PERFORM ml.agendar_retorno(r.id);
    END IF;
  END LOOP;
  RETURN true;
END
$fn$;
