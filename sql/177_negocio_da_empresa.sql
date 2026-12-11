-- 177_negocio_da_empresa.sql — O negócio que ligou a empresa à pessoa do CRM (DEC-393, o plano do #218, trava 111).
--
-- O que é: o plano do #218, aprovado pelo Jean (11/12/2026). A coluna pessoas.empresa_negocio (avx, rxsync ou vazio),
--   gravada junto da empresa pela pesquisa da prospecção (ml.ligar_empresas_da_busca, sobre a do sql/051), a indicação
--   de quem decide (ml.registrar_indicacao, sobre a do sql/151), o "mesma empresa" do comando 60
--   (ml.comando_atualizar_crm, sobre a do sql/170) e a junção das fichas (ml.juntar_pessoas_crm, sobre a do sql/150). A
--   ficha do site da AVX não liga empresa do CRM. A ml.contexto_do_aviso (sobre a do sql/163) mostra a empresa quando o
--   negócio guardado é o do contato; no vazio, a DEC-378. O que já existe fica vazio (nada por chute).
-- Quem usa: o 30 (o aviso), o 50, o 60 e o 21, pelas funções acima.
-- Pode rodar de novo: sim (ADD COLUMN IF NOT EXISTS, CREATE OR REPLACE).
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.pessoas ADD COLUMN IF NOT EXISTS empresa_negocio text CHECK (empresa_negocio IN ('avx', 'rxsync'));
COMMENT ON COLUMN ml.pessoas.empresa_negocio IS 'O negócio que ligou a empresa a esta pessoa (avx ou rxsync); vazio quando não se sabe (o que já existia antes da DEC-393).';

CREATE OR REPLACE FUNCTION ml.ligar_empresas_da_busca(p_briefing jsonb, p_missao bigint)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k record; e jsonb; v_dom text; v_lugar text; v_emp bigint; n integer := 0;
  v_neg text := (SELECT CASE WHEN mi.negocio IN ('avx', 'rxsync') THEN mi.negocio END FROM ml.missoes mi WHERE mi.id = p_missao);
BEGIN
  IF COALESCE(p_briefing->>'busca_id', '') !~ '^[0-9]{1,18}$' THEN RETURN 0; END IF;
  FOR k IN SELECT c.id, c.numero, c.pessoa_id FROM ml.contatos c WHERE c.missao_id = p_missao AND c.pessoa_id IS NOT NULL LOOP
    SELECT x INTO e FROM ml.buscas b, jsonb_array_elements(b.itens) x
    WHERE b.id = (p_briefing->>'busca_id')::bigint AND ml.normalizar_numero(x->>'telefone') = k.numero LIMIT 1;
    CONTINUE WHEN e IS NULL;
    v_dom := ml.dominio_do_site(e->>'site');
    v_lugar := NULLIF(left(btrim(COALESCE(e->>'place_id', '')), 200), '');
    CONTINUE WHEN v_dom IS NULL AND v_lugar IS NULL;
    SELECT id INTO v_emp FROM ml.empresas WHERE site_dominio = v_dom OR place_id = v_lugar ORDER BY id LIMIT 1;
    IF v_emp IS NULL THEN
      INSERT INTO ml.empresas (nome, site_dominio, place_id)
      VALUES (left(COALESCE(NULLIF(btrim(e->>'nome'), ''), 'sem nome'), 200), v_dom, v_lugar) RETURNING id INTO v_emp;
    ELSE
      UPDATE ml.empresas SET site_dominio = COALESCE(site_dominio, v_dom)
      WHERE id = v_emp AND site_dominio IS NULL AND NOT EXISTS (SELECT 1 FROM ml.empresas x WHERE x.site_dominio = v_dom);
      UPDATE ml.empresas SET place_id = COALESCE(place_id, v_lugar)
      WHERE id = v_emp AND place_id IS NULL AND NOT EXISTS (SELECT 1 FROM ml.empresas x WHERE x.place_id = v_lugar);
    END IF;
    -- O negócio da missão vai junto (DEC-393): o aviso mostra a empresa só no aviso daquele negócio.
    UPDATE ml.pessoas SET empresa_id = v_emp, empresa_negocio = v_neg WHERE id = k.pessoa_id AND empresa_id IS NULL;
    n := n + 1;
    v_emp := NULL;
  END LOOP;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.ligar_empresas_da_busca(jsonb, bigint) IS 'As pessoas de uma prospecção que veio de uma busca ficam ligadas à empresa pelo site ou pelo lugar (DEC-188), com o negócio da missão (DEC-393).';
REVOKE ALL ON FUNCTION ml.ligar_empresas_da_busca(jsonb, bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.registrar_indicacao(p_contato bigint, p_nome text, p_numero text, p_normalizado text,
                                                  p_hmac text, p_papel text, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_neg_emp text;
  k      ml.contatos;
  mi     ml.missoes;
  v_nome text := ml.texto_do_aviso(p_nome, 80);
  v_pap  text := ml.texto_do_aviso(p_papel, 80);
  v_msg  text := btrim(COALESCE(p_mensagem, ''));
  v_norm text := ml.normalizar_numero(p_numero);
  v_mot  text;
  v_neg  text;
  v_novo bigint;
  v_lote bigint;
  v_emp  bigint;
  v_de   bigint;
  v_pes  bigint;
  v_txt  text;
  v_ant  ml.indicacoes;
BEGIN
  IF v_nome = '' THEN RETURN NULL; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR NOT k.ativo THEN RETURN NULL; END IF;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- Só na prospecção em andamento, e uma indicação por contato: a IA marca de novo nas respostas seguintes. A que
  -- falhou só por não ter número (ou por um número que não estava na conversa) ganha nova chance quando o número vem.
  IF mi.papel IS DISTINCT FROM 'prospeccao' OR mi.estado <> 'em_andamento' THEN RETURN NULL; END IF;
  SELECT * INTO v_ant FROM ml.indicacoes WHERE de_contato = k.id;
  IF FOUND AND (v_ant.contato_id IS NOT NULL
                OR v_ant.motivo IS NULL OR v_ant.motivo NOT IN ('sem_numero', 'numero_fora_da_conversa')) THEN
    RETURN NULL;
  END IF;
  v_neg := mi.negocio;
  -- O número: o que o banco normaliza (o mesmo que o 21 embaralhou), e que apareceu na conversa (trava 55).
  IF v_norm IS NULL OR v_norm IS DISTINCT FROM p_normalizado OR COALESCE(p_hmac, '') !~ '^[0-9a-f]{64}$' THEN
    v_mot := 'sem_numero';
  ELSIF NOT ml.numero_na_conversa(k.id, v_norm) THEN
    v_mot := 'numero_fora_da_conversa';
  ELSIF p_hmac = k.numero_hmac THEN
    RETURN NULL;
  ELSIF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = p_hmac) THEN v_mot := 'bloqueado';
  ELSIF EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = p_hmac) THEN v_mot := 'nao_responder';
  ELSIF EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = p_hmac AND x.ativo) THEN v_mot := 'ja_em_missao_ativa';
  ELSIF EXISTS (SELECT 1 FROM ml.sem_interesse s WHERE s.numero_hmac = p_hmac AND s.negocio = v_neg AND s.ate > now()) THEN
    v_mot := 'sem_interesse_recente';
  -- Não incomodar (DEC-364): quem já é lead, terminou o cadastro ou conversou com ela nas últimas 2 semanas.
  ELSIF ml.nao_incomodar(p_hmac, v_neg) THEN v_mot := 'no_crm_recente';
  ELSIF v_msg = '' OR length(v_msg) > 600 THEN v_mot := 'sem_mensagem';
  END IF;
  -- A nova chance: se o número ainda não veio (ou não está na conversa), nada muda e nenhum aviso repete.
  IF v_ant.id IS NOT NULL THEN
    IF v_mot IN ('sem_numero', 'numero_fora_da_conversa') THEN RETURN NULL; END IF;
    DELETE FROM ml.indicacoes WHERE id = v_ant.id;
  END IF;

  v_de := k.pessoa_id;
  IF v_mot IS NULL THEN
    -- A pessoa indicada entra na mesma missão, com o horário da empresa; a origem e a base legal dizem de onde veio.
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, horario_atendimento)
    VALUES (k.missao_id, 'pessoa', v_nome, v_norm, p_hmac, 'indicacao_empresa',
            left('indicada por ' || k.nome || ' na conversa da missão ' || k.missao_id || ' como quem decide', 500),
            'legítimo interesse: indicada pela própria empresa como o contato para propostas comerciais',
            k.horario_atendimento)
    RETURNING id, pessoa_id INTO v_novo, v_pes;
    -- A primeira mensagem espera o ok do Jean (o lote não liberado): ele aprova ou recusa pelo número do lote.
    INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (k.missao_id, 'retomada', false) RETURNING id INTO v_lote;
    PERFORM ml.enfileirar_lote(v_lote, v_msg, ARRAY[v_novo]);
    -- A mesma empresa (DEC-188): a indicação é a certeza. Sem empresa ainda, ela nasce com o nome do contato.
    IF v_de IS NOT NULL AND v_pes IS NOT NULL THEN
      -- O negócio que liga a empresa vai junto (DEC-393): o da missão; a indicada leva o da empresa de quem indicou.
      SELECT empresa_id, empresa_negocio INTO v_emp, v_neg_emp FROM ml.pessoas WHERE id = v_de;
      IF v_emp IS NULL THEN
        v_neg_emp := CASE WHEN v_neg IN ('avx', 'rxsync') THEN v_neg END;
        INSERT INTO ml.empresas (nome) VALUES (left(COALESCE(NULLIF(btrim(k.nome), ''), 'sem nome'), 200)) RETURNING id INTO v_emp;
        UPDATE ml.pessoas SET empresa_id = v_emp, empresa_negocio = v_neg_emp WHERE id = v_de;
      END IF;
      UPDATE ml.pessoas SET empresa_id = v_emp, empresa_negocio = v_neg_emp WHERE id = v_pes AND empresa_id IS NULL;
    END IF;
    IF v_pes IS NOT NULL THEN
      INSERT INTO ml.atividades (pessoa_id, missao_id, quem, tipo, texto)
      VALUES (v_pes, k.missao_id, 'pessoa', 'indicacao', left('Indicada por ' || k.nome || ' como quem decide', 200));
    END IF;
  END IF;
  -- O nome de quem está bloqueado ou na lista dos que ela não responde não fica na linha do tempo (só no aviso).
  IF v_de IS NOT NULL AND v_ant.id IS NULL THEN
    INSERT INTO ml.atividades (pessoa_id, missao_id, quem, tipo, texto)
    VALUES (v_de, k.missao_id, 'pessoa', 'indicacao',
            CASE WHEN v_mot IN ('bloqueado', 'nao_responder') THEN 'Indicou alguém como quem decide'
                 ELSE left('Indicou ' || v_nome || ' como quem decide', 200) END);
  END IF;
  INSERT INTO ml.indicacoes (missao_id, de_contato, contato_id, lote_id, motivo)
  VALUES (k.missao_id, k.id, v_novo, v_lote, v_mot);

  -- O detalhe do aviso, que o 30 completa com o que o Jean faz.
  v_txt := ml.texto_do_aviso(k.nome, 80) || ' indicou ' || v_nome || CASE WHEN v_pap <> '' THEN ' (' || v_pap || ')' ELSE '' END
    || ' como quem decide' || CASE WHEN v_norm IS NOT NULL AND v_mot IS DISTINCT FROM 'sem_numero' THEN ', final ' || right(v_norm, 4) ELSE '' END;
  IF v_mot IS NULL THEN
    v_txt := v_txt || '. A primeira mensagem para ' || v_nome || ', que só sai com o seu ok, é esta, ' || ml.texto_do_aviso(v_msg, 600)
      || ' (o lote ' || v_lote || ')';
  ELSE
    v_txt := v_txt || '. Não posso chamar, porque ' || CASE v_mot
      WHEN 'sem_numero' THEN 'não veio um número que dê para usar'
      WHEN 'numero_fora_da_conversa' THEN 'o número não está na conversa'
      WHEN 'bloqueado' THEN 'esse número pediu para não receber mais mensagens'
      WHEN 'nao_responder' THEN 'esse número está na lista dos que eu não respondo'
      WHEN 'ja_em_missao_ativa' THEN 'esse número já está numa missão aberta'
      WHEN 'sem_interesse_recente' THEN 'esse número disse que não tinha interesse há menos de 6 meses'
      WHEN 'no_crm_recente' THEN 'esse número já é lead, terminou o cadastro ou conversou comigo nas últimas 2 semanas neste negócio'
      ELSE 'não consegui escrever a primeira mensagem' END;
  END IF;
  RETURN jsonb_build_object('aviso', 'indicacao', 'missao_id', k.missao_id, 'detalhe', v_txt, 'lote_id', v_lote);
END
$fn$;
COMMENT ON FUNCTION ml.registrar_indicacao(bigint, text, text, text, text, text, text) IS 'Workflow 21: a empresa indicou quem decide na prospecção; anota no CRM, põe a pessoa indicada na missão com a primeira mensagem num lote que espera o ok do Jean e devolve o aviso "indicacao" (DEC-196, trava 55). Desde a DEC-364, a pessoa indicada que já é lead, terminou o cadastro ou conversou nas últimas 2 semanas fica de fora.';
REVOKE ALL ON FUNCTION ml.registrar_indicacao(bigint, text, text, text, text, text, text) FROM PUBLIC;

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
    -- O negócio que o Jean disse vai junto (DEC-393); sem ele, o que a empresa já tinha, e senão vazio.
    UPDATE ml.pessoas SET empresa_id = v_emp,
      empresa_negocio = COALESCE(CASE WHEN p_pedido->>'negocio' IN ('avx', 'rxsync') THEN p_pedido->>'negocio' END,
                                 v_pes.empresa_negocio, v_outra.empresa_negocio)
    WHERE id IN (v_pes.id, v_outra.id);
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

CREATE OR REPLACE FUNCTION ml.juntar_pessoas_crm(p_de bigint, p_para bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.relacoes; q ml.relacoes; d ml.pessoas;
BEGIN
  IF p_de IS NULL OR p_para IS NULL OR p_de = p_para THEN RETURN; END IF;
  SELECT * INTO d FROM ml.pessoas WHERE id = p_de FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM ml.pessoas WHERE id = p_para) THEN RETURN; END IF;
  -- As relações: uma por tipo (UNIQUE). No mesmo tipo, fica a que mudou por último, e a outra entrega a ela a linha do
  -- tempo e as perguntas ao Jean antes de sair.
  FOR r IN SELECT * FROM ml.relacoes WHERE pessoa_id = p_de ORDER BY id LOOP
    SELECT * INTO q FROM ml.relacoes WHERE pessoa_id = p_para AND tipo = r.tipo FOR UPDATE;
    IF NOT FOUND THEN
      UPDATE ml.relacoes SET pessoa_id = p_para WHERE id = r.id;
    ELSIF r.atualizada_em > q.atualizada_em THEN
      PERFORM ml.juntar_datas_da_relacao(r.id, q);
      UPDATE ml.perguntas_crm g SET respondida_em = COALESCE(g.respondida_em, o.respondida_em) FROM ml.perguntas_crm o
      WHERE g.relacao_id = r.id AND o.relacao_id = q.id AND o.tipo = g.tipo AND o.referencia = g.referencia;
      UPDATE ml.atividades SET relacao_id = r.id WHERE relacao_id = q.id;
      UPDATE ml.perguntas_crm g SET relacao_id = r.id WHERE g.relacao_id = q.id
        AND NOT EXISTS (SELECT 1 FROM ml.perguntas_crm o WHERE o.relacao_id = r.id AND o.tipo = g.tipo AND o.referencia = g.referencia);
      DELETE FROM ml.relacoes WHERE id = q.id;
      UPDATE ml.relacoes SET pessoa_id = p_para WHERE id = r.id;
    ELSE
      PERFORM ml.juntar_datas_da_relacao(q.id, r);
      UPDATE ml.perguntas_crm g SET respondida_em = COALESCE(g.respondida_em, o.respondida_em) FROM ml.perguntas_crm o
      WHERE g.relacao_id = q.id AND o.relacao_id = r.id AND o.tipo = g.tipo AND o.referencia = g.referencia;
      UPDATE ml.atividades SET relacao_id = q.id WHERE relacao_id = r.id;
      UPDATE ml.perguntas_crm g SET relacao_id = q.id WHERE g.relacao_id = r.id
        AND NOT EXISTS (SELECT 1 FROM ml.perguntas_crm o WHERE o.relacao_id = q.id AND o.tipo = g.tipo AND o.referencia = g.referencia);
      DELETE FROM ml.relacoes WHERE id = r.id;
    END IF;
  END LOOP;
  UPDATE ml.atividades SET pessoa_id = p_para WHERE pessoa_id = p_de;
  UPDATE ml.notas_pessoa SET pessoa_id = p_para WHERE pessoa_id = p_de;
  UPDATE ml.contatos SET pessoa_id = p_para WHERE pessoa_id = p_de;
  UPDATE ml.pessoas SET primeira_conversa_em = LEAST(primeira_conversa_em, d.primeira_conversa_em),
    ultima_conversa_em = GREATEST(ultima_conversa_em, d.ultima_conversa_em),
    -- A empresa e o negócio que a ligou andam juntos (DEC-393).
    empresa_negocio = CASE WHEN empresa_id IS NULL THEN d.empresa_negocio ELSE empresa_negocio END,
    empresa_id = COALESCE(empresa_id, d.empresa_id)
  WHERE id = p_para;
  DELETE FROM ml.pessoas WHERE id = p_de;
END
$fn$;
COMMENT ON FUNCTION ml.juntar_pessoas_crm(bigint, bigint) IS 'Junta duas fichas do CRM da mesma pessoa: as relações (no mesmo tipo, a mais recente, com a linha do tempo e as perguntas da outra), a linha do tempo, as notas e os contatos passam à ficha "para", e só então a "de" sai (DEC-363).';
REVOKE ALL ON FUNCTION ml.juntar_pessoas_crm(bigint, bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.contexto_do_aviso(p_evento text, p_missao text, p_detalhe text)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  d jsonb; k ml.contatos; v_id bigint; v_marca text; v_final text; v_nome text; v_ids bigint[];
  v_evento timestamptz := now(); v_corte timestamptz;
  v_primeira timestamptz; v_entrada timestamptz; v_saida timestamptz; v_etapa text; v_empresa text; v_ultima text;
BEGIN
  IF COALESCE(p_evento, '') NOT IN ('lead_novo', 'retomada', 'contato_respondeu', 'lead', 'quer_fechar', 'precisa_do_jean',
                                    'pergunta_ao_jean', 'resposta_retida') THEN RETURN NULL; END IF;
  BEGIN d := p_detalhe::jsonb; EXCEPTION WHEN OTHERS THEN RETURN NULL; END;
  IF jsonb_typeof(d) IS DISTINCT FROM 'object' THEN RETURN NULL; END IF;
  IF COALESCE(d->>'contato', '') ~ '^[0-9]{1,18}$' THEN
    v_id := (d->>'contato')::bigint;
  ELSIF COALESCE(d->>'escalada', '') ~ '^[0-9]{1,18}$' THEN
    SELECT e.contato_id INTO v_id FROM ml.escaladas e WHERE e.id = (d->>'escalada')::bigint;
  ELSE
    -- Sem o número do contato, só com tudo junto (não chuta): o final, o primeiro nome e a marca conhecida, e mais a
    -- prova de que é este contato: no lead novo, um evento do site do mesmo número na última hora; na retomada, a vez
    -- dele que começou agora; nos outros, a missão do aviso.
    v_final := CASE WHEN COALESCE(d->>'final', '') ~ '^[0-9]{4}$' THEN d->>'final' END;
    SELECT ma.marca INTO v_marca FROM ml.marcas ma WHERE ma.nome = d->>'marca' AND ma.marca <> 'jean';
    v_nome := NULLIF(ml.simplificar(split_part(btrim(COALESCE(d->>'nome', '')), ' ', 1)), '');
    IF v_final IS NULL OR v_marca IS NULL OR v_nome IS NULL THEN RETURN NULL; END IF;
    IF p_evento NOT IN ('lead_novo', 'retomada') AND COALESCE(p_missao, '') !~ '^[0-9]{1,18}$' THEN RETURN NULL; END IF;
    v_ids := ARRAY(
      SELECT x.id FROM ml.contatos x
      WHERE x.apagado_em IS NULL AND x.esquecido_em IS NULL
        AND right(regexp_replace(COALESCE(x.numero, ''), '[^0-9]', '', 'g'), 4) = v_final
        AND x.marca = v_marca
        AND (COALESCE(p_missao, '') !~ '^[0-9]{1,18}$' OR x.missao_id = p_missao::bigint)
        AND (ml.simplificar(split_part(btrim(x.nome), ' ', 1)) = v_nome OR ml.simplificar(x.nome) = ml.simplificar(btrim(d->>'nome')))
        AND (p_evento <> 'lead_novo' OR EXISTS (SELECT 1 FROM ml.api_eventos ev WHERE ev.telefone_hmac = x.numero_hmac
                                                AND ev.marca = v_marca AND ev.recebido_em > now() - interval '1 hour'))
        AND (p_evento <> 'retomada' OR EXISTS (SELECT 1 FROM ml.retomadas rt WHERE rt.contato_id = x.id
                                               AND rt.avisada_em > now() - interval '15 minutes'))
      ORDER BY x.ativo DESC, x.id DESC LIMIT 2);
    IF cardinality(v_ids) <> 1 THEN RETURN NULL; END IF;
    v_id := v_ids[1];
  END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = v_id AND apagado_em IS NULL AND esquecido_em IS NULL;
  IF NOT FOUND THEN RETURN NULL; END IF;
  -- A hora do evento do aviso: o "antes" conta a partir dela (o cadastro parado avisa 2 horas depois, e quem chegou na
  -- mesma visita não "voltou"). Na retomada, a hora do evento do site que a abriu; no lead novo, o primeiro evento do
  -- site daquele número na última hora; nos outros, agora.
  IF p_evento = 'retomada' THEN
    v_evento := COALESCE((SELECT rt.evento_em FROM ml.retomadas rt WHERE rt.contato_id = k.id AND rt.avisada_em > now() - interval '15 minutes'
                          ORDER BY rt.avisada_em DESC LIMIT 1), now());
  ELSIF p_evento = 'lead_novo' THEN
    v_evento := COALESCE((SELECT min(ev.recebido_em) FROM ml.api_eventos ev WHERE ev.telefone_hmac = k.numero_hmac AND ev.marca = k.marca
                          AND ev.recebido_em > now() - interval '1 hour'), now());
  END IF;
  v_corte := v_evento - interval '15 minutes';
  -- O que aconteceu antes, só na marca do contato (trava 82): as mensagens do contato (que é de uma marca só), a
  -- relação do CRM do negócio dele e os eventos do site dele naquela marca.
  SELECT max(m.criada_em) FILTER (WHERE m.direcao = 'entrada'),
         max(m.criada_em) FILTER (WHERE m.direcao = 'saida' AND m.estado = 'enviada'),
         min(m.criada_em)
  INTO v_entrada, v_saida, v_primeira
  FROM ml.mensagens m WHERE m.contato_id = k.id AND m.criada_em < v_corte;
  SELECT r.etapa INTO v_etapa FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.negocio = k.marca
  WHERE r.pessoa_id = k.pessoa_id AND r.criada_em < v_corte
  ORDER BY r.aberta DESC, r.atualizada_em DESC LIMIT 1;
  v_primeira := least(v_primeira,
    (SELECT min(r.criada_em) FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.negocio = k.marca
     WHERE r.pessoa_id = k.pessoa_id AND r.criada_em < v_corte),
    (SELECT min(ev.recebido_em) FROM ml.api_eventos ev WHERE ev.telefone_hmac = k.numero_hmac AND ev.marca = k.marca
     AND ev.recebido_em < v_corte));
  -- A empresa do CRM é da pessoa, que é uma só nas duas marcas, e o banco não guarda qual negócio a ligou: só entra
  -- quando a pessoa tem relação no negócio do contato e nenhuma relação noutro negócio (DEC-378, trava 82). Na dúvida,
  -- fica de fora: a empresa ligada numa prospecção da AVX nunca aparece num aviso da RXSync.
  SELECT left(ml.frase_limpa(e.nome, 60), 60) INTO v_empresa
  FROM ml.pessoas p JOIN ml.empresas e ON e.id = p.empresa_id
  WHERE p.id = k.pessoa_id
    -- Com o negócio que ligou a empresa guardado (DEC-393), vale ele: só no aviso daquele negócio. No vazio (o que já
    -- existia, ou um caminho sem negócio), a regra da DEC-378.
    AND (p.empresa_negocio = k.marca
         OR (p.empresa_negocio IS NULL
             AND EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.negocio = k.marca
                         WHERE r.pessoa_id = p.id)
             AND NOT EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo
                             WHERE r.pessoa_id = p.id AND COALESCE(t.negocio, '') <> '' AND t.negocio IS DISTINCT FROM k.marca)));
  v_ultima := CASE
    WHEN v_etapa = 'ganho' THEN 'cliente'
    WHEN v_etapa = 'reuniao_marcada' THEN 'reuniao_marcada'
    WHEN v_etapa = 'reuniao_feita' THEN 'reuniao_feita'
    WHEN v_entrada IS NOT NULL THEN 'conversou'
    WHEN v_saida IS NOT NULL THEN 'sem_resposta'
    WHEN v_primeira IS NOT NULL AND k.origem = 'site' THEN 'site'
    WHEN v_primeira IS NOT NULL THEN 'conhecida' END;
  RETURN jsonb_strip_nulls(jsonb_build_object(
    -- Conhecida: alguma coisa dela, na marca, aconteceu mais de 2 horas antes do evento.
    'conhecida', COALESCE(v_primeira < v_evento - interval '2 hours', false),
    'desde', CASE WHEN v_primeira < v_evento - interval '2 hours' THEN ml.quando_foi(v_primeira) END,
    'ultima', CASE WHEN v_primeira < v_evento - interval '2 hours' THEN v_ultima END,
    'quando', CASE v_ultima WHEN 'conversou' THEN ml.quando_foi(v_entrada) WHEN 'sem_resposta' THEN ml.quando_foi(v_saida) END,
    'empresa', NULLIF(v_empresa, ''),
    'outro_numero', CASE WHEN k.numero_trocado_em > now() - interval '1 day' THEN true END));
END
$fn$;
COMMENT ON FUNCTION ml.contexto_do_aviso(text, text, text) IS 'Workflow 30: o contexto do aviso de um contato (DEC-375, trava 111): se a pessoa já era conhecida e desde quando, a última coisa que aconteceu, a etapa do CRM, a empresa do CRM (só com relação no negócio do contato e nenhuma noutro, DEC-378) e se o número mudou; só fatos do banco, nunca texto de conversa nem o número; sem achar um contato só, nada.';
REVOKE ALL ON FUNCTION ml.contexto_do_aviso(text, text, text) FROM PUBLIC;
