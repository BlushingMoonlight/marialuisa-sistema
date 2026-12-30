-- 221_indicacao_pelo_jean.sql — A indicação de quem decide, pela ordem do Jean (DEC-465, trava 55).
-- O que é: o caminho da DEC-196 numa prospecção que já existe, quando o automático não rodou. O Jean manda pelo 10
--   (tipo_lote indicacao, a missão em origem, um contato: nome, número, papel em origem_detalhe; e a mensagem). A
--   ml.indicacao_do_jean acha quem indicou (o contato da missão cuja conversa tem esse número, com o mesmo DDD quando a
--   empresa o escreveu) e chama a ml.registrar_indicacao (sobre a do sql/177), que ganha o p_do_jean: cada recusa volta
--   com o motivo e não há o limite dos 7 dias; a de 7 parâmetros, a do 21, só chama a nova com false. A
--   ml.comando_criar_missao (sobre a do sql/176) ganha só o desvio do tipo_lote indicacao, no começo.
-- Quem usa: o 10 (o Projeto e o 17) e o 21.
-- Pode rodar de novo: sim (CREATE OR REPLACE).
-- Apaga dado: não. Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- O número inteiro, como o Jean lê: (DDD) 9XXXX-XXXX ou (DDD) XXXX-XXXX (DEC-465: o aviso mostra quem vai receber).
CREATE OR REPLACE FUNCTION ml.numero_por_extenso(p_norm text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_norm ~ '^55[0-9]{11}$' THEN '(' || substr(p_norm, 3, 2) || ') ' || substr(p_norm, 5, 5) || '-' || right(p_norm, 4)
              WHEN p_norm ~ '^55[0-9]{10}$' THEN '(' || substr(p_norm, 3, 2) || ') ' || substr(p_norm, 5, 4) || '-' || right(p_norm, 4)
              ELSE p_norm END;
$fn$;
COMMENT ON FUNCTION ml.numero_por_extenso(text) IS 'O número normalizado escrito como o Jean lê, com o DDD (DEC-465).';
REVOKE ALL ON FUNCTION ml.numero_por_extenso(text) FROM PUBLIC;

-- A regra da DEC-196, com o p_do_jean.
CREATE OR REPLACE FUNCTION ml.registrar_indicacao(p_contato bigint, p_nome text, p_numero text, p_normalizado text,
                                                  p_hmac text, p_papel text, p_mensagem text, p_do_jean boolean)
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
  -- Pela ordem do Jean (DEC-465), cada recusa volta com o motivo; pela conversa (o 21), o silêncio de sempre.
  IF v_nome = '' THEN
    RETURN CASE WHEN p_do_jean THEN jsonb_build_object('motivo', 'sem_nome') END;
  END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR NOT k.ativo THEN
    RETURN CASE WHEN p_do_jean THEN jsonb_build_object('motivo', 'contato_fora_da_prospeccao') END;
  END IF;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- Só na prospecção em andamento, e uma indicação por contato: a IA marca de novo nas respostas seguintes. A que
  -- falhou só por não ter número (ou por um número que não estava na conversa) ganha nova chance quando o número vem.
  IF mi.papel IS DISTINCT FROM 'prospeccao' OR mi.estado <> 'em_andamento' THEN
    RETURN CASE WHEN p_do_jean THEN jsonb_build_object('motivo', 'contato_fora_da_prospeccao') END;
  END IF;
  SELECT * INTO v_ant FROM ml.indicacoes WHERE de_contato = k.id;
  IF FOUND AND (v_ant.contato_id IS NOT NULL
                OR v_ant.motivo IS NULL OR v_ant.motivo NOT IN ('sem_numero', 'numero_fora_da_conversa')) THEN
    RETURN CASE WHEN p_do_jean THEN jsonb_build_object('motivo', 'ja_indicou') END;
  END IF;
  v_neg := mi.negocio;
  -- O número: o que o banco normaliza (o mesmo que o 21 embaralhou), e que apareceu na conversa (trava 55).
  IF v_norm IS NULL OR v_norm IS DISTINCT FROM p_normalizado OR COALESCE(p_hmac, '') !~ '^[0-9a-f]{64}$' THEN
    v_mot := 'sem_numero';
  -- Pela ordem do Jean, quem chama já conferiu o número na conversa inteira da empresa (ml.indicacao_do_jean).
  ELSIF NOT p_do_jean AND NOT ml.numero_na_conversa(k.id, v_norm) THEN
    v_mot := 'numero_fora_da_conversa';
  ELSIF p_hmac = k.numero_hmac THEN
    RETURN CASE WHEN p_do_jean THEN jsonb_build_object('motivo', 'mesmo_numero') END;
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
    IF v_mot IN ('sem_numero', 'numero_fora_da_conversa') THEN
      RETURN CASE WHEN p_do_jean THEN jsonb_build_object('motivo', v_mot) END;
    END IF;
    DELETE FROM ml.indicacoes WHERE id = v_ant.id;
  END IF;

  v_de := k.pessoa_id;
  IF v_mot IS NULL THEN
    -- A pessoa indicada entra na mesma missão, com o horário da empresa; a origem e a base legal dizem de onde veio.
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, horario_atendimento)
    VALUES (k.missao_id, 'pessoa', v_nome, v_norm, p_hmac, 'indicacao_empresa',
            left('indicada por ' || k.nome || ' na conversa da missão ' || k.missao_id || ' como quem decide'
                 || CASE WHEN p_do_jean THEN ', informada pelo Jean' ELSE '' END, 500),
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
    || ' como quem decide' || CASE WHEN v_norm IS NOT NULL AND v_mot IS DISTINCT FROM 'sem_numero'
                                   THEN CASE WHEN p_do_jean THEN ', no número ' || ml.numero_por_extenso(v_norm) ELSE ', final ' || right(v_norm, 4) END
                                   ELSE '' END;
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
  RETURN jsonb_build_object('aviso', 'indicacao', 'missao_id', k.missao_id, 'detalhe', v_txt, 'lote_id', v_lote, 'motivo', v_mot);
END
$fn$;
COMMENT ON FUNCTION ml.registrar_indicacao(bigint, text, text, text, text, text, text, boolean) IS 'A indicação de quem decide na prospecção (DEC-196, trava 55): anota no CRM, põe a pessoa indicada na missão com a primeira mensagem num lote que espera o ok do Jean e devolve o aviso "indicacao", ou por que não pode. Com p_do_jean (DEC-465, pela ml.indicacao_do_jean), cada recusa volta com o motivo e o número já foi conferido na conversa inteira; sem ele, a do 21. Desde a DEC-364, a pessoa indicada que já é lead, terminou o cadastro ou conversou nas últimas 2 semanas fica de fora.';
REVOKE ALL ON FUNCTION ml.registrar_indicacao(bigint, text, text, text, text, text, text, boolean) FROM PUBLIC;

-- A do 21 (7 parâmetros) continua igual: chama a regra com p_do_jean false.
CREATE OR REPLACE FUNCTION ml.registrar_indicacao(p_contato bigint, p_nome text, p_numero text, p_normalizado text,
                                                  p_hmac text, p_papel text, p_mensagem text)
RETURNS jsonb
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.registrar_indicacao(p_contato, p_nome, p_numero, p_normalizado, p_hmac, p_papel, p_mensagem, false);
$fn$;
COMMENT ON FUNCTION ml.registrar_indicacao(bigint, text, text, text, text, text, text) IS 'Workflow 21: a empresa indicou quem decide na prospecção (DEC-196, trava 55); a regra é a de 8 parâmetros, com p_do_jean false (DEC-465).';
REVOKE ALL ON FUNCTION ml.registrar_indicacao(bigint, text, text, text, text, text, text) FROM PUBLIC;

-- A ordem do Jean (DEC-465): acha quem indicou e chama a mesma regra.
CREATE OR REPLACE FUNCTION ml.indicacao_do_jean(p_briefing jsonb, p_contatos jsonb, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c      jsonb;
  v_mis  bigint;
  mi     ml.missoes;
  v_norm text;
  v_hmac text;
  v_nac  text;
  v_de   bigint;
  r      jsonb;
BEGIN
  -- A missão de prospecção em andamento, pelo número dela.
  IF COALESCE(p_briefing->>'origem', '') !~ '^[0-9]{1,18}$' THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'origem_invalida');
  END IF;
  v_mis := (p_briefing->>'origem')::bigint;
  SELECT * INTO mi FROM ml.missoes WHERE id = v_mis;
  IF NOT FOUND OR mi.papel IS DISTINCT FROM 'prospeccao' OR mi.estado <> 'em_andamento' THEN
    RETURN ml.recusar_comando('criar_missao', CASE WHEN FOUND THEN v_mis END, 'contato_fora_da_prospeccao');
  END IF;
  -- Uma pessoa indicada por ordem.
  IF jsonb_typeof(p_contatos) IS DISTINCT FROM 'array' OR jsonb_array_length(p_contatos) <> 1 THEN
    RETURN ml.recusar_comando('criar_missao', v_mis, 'um_contato_so');
  END IF;
  c := p_contatos->0;
  -- O número: o que o 10 normalizou e embaralhou com a chave do servidor (trava 1).
  v_norm := ml.normalizar_numero(c->>'numero');
  v_nac := substr(v_norm, 3);
  v_hmac := COALESCE(c->>'numero_hmac', '');
  IF v_norm IS NULL OR v_hmac !~ '^[0-9a-f]{64}$' THEN
    RETURN ml.recusar_comando('criar_missao', v_mis, 'numero_invalido');
  END IF;
  -- Quem indicou: o contato desta missão em cuja conversa a empresa escreveu esse número, em qualquer data (a indicação
  -- é da empresa, trava 55; o Jean só a traz). Se forem mais de um, o da conversa mais recente.
  -- Cada trecho com cara de telefone da mensagem: sem DDD, os últimos dígitos batem; com DDD, o número inteiro bate (o
  -- DDD também), para um DDD errado não mandar a outra pessoa.
  SELECT k.id INTO v_de
  FROM ml.contatos k JOIN ml.mensagens m ON m.contato_id = k.id
  WHERE k.missao_id = v_mis AND k.ativo AND k.numero_hmac IS DISTINCT FROM v_hmac AND m.direcao = 'entrada'
    AND EXISTS (SELECT 1 FROM regexp_matches(COALESCE(m.texto, ''), '\+?[0-9][0-9 ().-]*[0-9]', 'g') AS t(x)
                CROSS JOIN LATERAL (SELECT regexp_replace(regexp_replace(regexp_replace(t.x[1], '[^0-9]', '', 'g'),
                                    '^55(?=[0-9]{10,11}$)', ''), '^0(?=[0-9]{10,11}$)', '') AS d) dd
                WHERE dd.d LIKE '%' || right(v_norm, 8)
                  AND ((length(dd.d) <= 9 AND right(v_nac, length(dd.d)) = dd.d) OR dd.d = v_nac
                       OR dd.d = left(v_nac, 2) || right(v_nac, 8)))
  ORDER BY m.criada_em DESC LIMIT 1;
  IF v_de IS NULL THEN
    RETURN ml.recusar_comando('criar_missao', v_mis, 'numero_fora_da_conversa');
  END IF;
  r := ml.registrar_indicacao(v_de, c->>'nome', v_norm, v_norm, v_hmac, c->>'origem_detalhe', p_mensagem, true);
  IF r IS NULL OR r->>'motivo' IS NOT NULL OR r->>'lote_id' IS NULL THEN
    RETURN ml.recusar_comando('criar_missao', v_mis, COALESCE(r->>'motivo', 'sem_mensagem'));
  END IF;
  PERFORM ml.anotar_comando('criar_missao', v_mis, true, NULL);
  -- O 10 avisa o lote que espera o ok (o 30, "lote_para_aprovar"); o detalhe diz o que a ml.registrar_indicacao diria.
  RETURN jsonb_build_object('ok', true, 'aprovar_antes', true, 'missao_id', v_mis, 'lote_id', (r->>'lote_id')::bigint,
                            'na_fila', 1, 'indicacao', true, 'de_contato', v_de, 'detalhe', r->>'detalhe',
                            'numero', ml.numero_por_extenso(v_norm));
END
$fn$;
COMMENT ON FUNCTION ml.indicacao_do_jean(jsonb, jsonb, text) IS 'Workflow 10, tipo_lote indicacao (DEC-465, trava 55): o Jean traz a indicação de quem decide que ficou numa conversa de prospecção; acha quem indicou pela conversa (o número escrito pela empresa, em qualquer data) e roda a ml.registrar_indicacao com p_do_jean, com o lote que espera o ok dele.';
REVOKE ALL ON FUNCTION ml.indicacao_do_jean(jsonb, jsonb, text) FROM PUBLIC;

-- A ml.comando_criar_missao do sql/176, com o desvio do tipo_lote indicacao no começo (DEC-465).
CREATE OR REPLACE FUNCTION ml.comando_criar_missao(p_briefing jsonb, p_contatos jsonb, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  r      jsonb;
  v_ids  bigint[];
  n      integer;
  v_papel text := COALESCE(NULLIF(btrim(p_briefing->>'papel'), ''), 'orcamento');
  v_rec  jsonb := '[]';
  v_rot  bigint;
  v_mis  bigint;
  i      int := 0;
  c      jsonb;
  v_pul  jsonb := '[]';
  v_ok   jsonb := '[]';
  v_vis  text[] := '{}';
  v_mot  text;
  v_emp  text[] := '{}';
  v_chv  text[];
  v_neg  text := lower(btrim(COALESCE(p_briefing->>'negocio', '')));
  v_quem jsonb := '{}';
BEGIN
  -- A indicação de quem decide, pela ordem do Jean (DEC-465): o caminho da DEC-196 numa prospecção que já existe.
  IF p_briefing->>'tipo_lote' = 'indicacao' THEN
    RETURN ml.indicacao_do_jean(p_briefing, p_contatos, p_mensagem);
  END IF;
  -- A secretária (DEC-110): uma missão sempre aberta, sem contatos nem mensagem; só uma de cada vez.
  IF p_briefing->>'papel' = 'secretaria' AND NOT (p_briefing ? 'origem') THEN
    -- Contatos ou mensagem não entram: ela não procura ninguém (trava 39).
    IF jsonb_array_length(CASE WHEN jsonb_typeof(p_contatos) = 'array' THEN p_contatos ELSE '[]' END) > 0
       OR COALESCE(btrim(p_mensagem), '') <> '' THEN
      RETURN ml.recusar_comando('criar_missao', NULL, 'secretaria_sem_contatos');
    END IF;
    RETURN ml.criar_secretaria(p_briefing);
  END IF;
  IF COALESCE(trim(p_mensagem), '') = '' THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'sem_mensagem');
  END IF;
  IF length(p_mensagem) > 4000 THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'mensagem_longa');
  END IF;
  -- O recado a um contato que já está no banco (DEC-354): pelo número dele no banco (o contato_id) ou pelo nome do
  -- CRM, sem o Jean digitar o telefone. Vira o recado na missão do contato, como o recado a quem escreveu.
  IF NOT (p_briefing ? 'origem') AND COALESCE(p_briefing->>'tipo_lote', '') = 'recado' THEN
    r := ml.contato_do_recado(p_contatos);
    IF r IS NOT NULL THEN
      IF NOT (r->>'ok')::boolean THEN RETURN r; END IF;
      v_quem := jsonb_build_object('para', jsonb_build_object('contato_id', (r->>'contato_id')::bigint, 'nome', r->>'nome'));
      p_briefing := jsonb_build_object('origem', r->>'missao_id', 'tipo_lote', 'recado');
      p_contatos := jsonb_build_array(jsonb_build_object('contato_id', (r->>'contato_id')::bigint));
    END IF;
  END IF;
  -- O recado avulso do Jean a um número novo (DEC-125): o contato entra na secretária, com a origem "indicação do
  -- Jean", e o recado segue como o recado a quem escreveu (o lote liberado, a resposta atendida pela secretária).
  IF NOT (p_briefing ? 'origem') AND COALESCE(p_briefing->>'tipo_lote', '') = 'recado' THEN
    r := ml.preparar_recado_avulso(p_contatos);
    IF NOT (r->>'ok')::boolean THEN RETURN r; END IF;
    p_briefing := jsonb_build_object('origem', r->>'missao_id', 'tipo_lote', 'recado');
    p_contatos := jsonb_build_array(jsonb_build_object('contato_id', (r->>'contato_id')::bigint));
  END IF;
  IF jsonb_typeof(p_briefing) IS DISTINCT FROM 'object' THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'briefing_incompleto');
  END IF;
  -- A mesma mensagem, para os mesmos contatos, nos últimos 30 minutos: é a ordem repetida, e não sai de novo
  -- (DEC-099, trava 35). O motivo diz se ela saiu (mensagem_repetida) ou se ainda está para sair (mensagem_ja_na_fila).
  IF p_briefing ? 'origem' THEN
    CASE ml.mensagem_repetida(p_contatos, p_mensagem)
      WHEN 'enviada' THEN RETURN ml.recusar_comando('criar_missao',
        CASE WHEN (p_briefing->>'origem') ~ '^[0-9]{1,18}$' THEN (p_briefing->>'origem')::bigint END, 'mensagem_repetida');
      WHEN 'ja_na_fila' THEN RETURN ml.recusar_comando('criar_missao',
        CASE WHEN (p_briefing->>'origem') ~ '^[0-9]{1,18}$' THEN (p_briefing->>'origem')::bigint END, 'mensagem_ja_na_fila');
      ELSE NULL;
    END CASE;
  END IF;
  -- O papel e o briefing da prospecção (DEC-104): o negócio, o nicho, o roteiro e o ritmo. Na rodada nova, o papel vem
  -- da missão de origem.
  IF p_briefing ? 'origem' AND (p_briefing->>'origem') ~ '^[0-9]{1,18}$' THEN
    SELECT papel INTO v_papel FROM ml.missoes WHERE id = (p_briefing->>'origem')::bigint;
    v_papel := COALESCE(v_papel, 'orcamento');
  END IF;
  IF v_papel NOT IN ('orcamento', 'prospeccao', 'secretaria') THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'papel_invalido');
  END IF;
  -- Na secretária, só o recado do Jean a quem escreveu (DEC-114: a resposta depois que ele marcou o horário no
  -- Projeto, por exemplo); a rodada nova não existe, porque ela não procura ninguém.
  IF v_papel = 'secretaria' AND (NOT (p_briefing ? 'origem') OR COALESCE(p_briefing->>'tipo_lote', '') <> 'recado') THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'papel_invalido');
  END IF;
  IF NOT ml.ritmo_valido(p_briefing->'ritmo_prospeccao') THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'ritmo_invalido');
  END IF;
  -- Os retornos da prospecção (DEC-182, DEC-183): 0, 1 ou 2 (vazio é 2) e o retorno a frio, ligado ou não.
  IF (p_briefing ? 'retornos' AND NOT (jsonb_typeof(p_briefing->'retornos') = 'number' AND p_briefing->>'retornos' IN ('0', '1', '2')))
     OR (p_briefing ? 'retorno_a_frio' AND jsonb_typeof(p_briefing->'retorno_a_frio') <> 'boolean') THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'retornos_invalidos');
  END IF;
  IF jsonb_typeof(p_contatos) IS DISTINCT FROM 'array' THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'sem_contatos');
  END IF;
  -- A prospecção a partir de uma busca (DEC-109): quem não pode entrar (o número que não é telefone, o repetido, o
  -- bloqueado, o da lista dos que ela não responde, o que já está numa missão aberta, o que disse não ao negócio há
  -- menos de 6 meses, o que só apareceu numa conversa) fica de fora, em vez de derrubar a prospecção inteira. Quem
  -- ficou de fora vai nas recusas do comando feito, para o Jean saber.
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') AND (p_briefing->>'pular_recusados')::boolean IS TRUE THEN
    FOR c IN SELECT * FROM jsonb_array_elements(p_contatos) LOOP
      v_chv := ml.chaves_da_empresa(p_briefing, c->>'numero');
      v_mot := CASE
        WHEN ml.normalizar_numero(c->>'numero') IS NULL OR COALESCE(c->>'numero_hmac', '') !~ '^[0-9a-f]{64}$' THEN 'numero_invalido'
        WHEN (c->>'numero_hmac') = ANY (v_vis) THEN 'numero_repetido'
        WHEN EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = c->>'numero_hmac') THEN 'bloqueado'
        WHEN EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = c->>'numero_hmac') THEN 'nao_responder'
        WHEN EXISTS (SELECT 1 FROM ml.contatos k WHERE k.numero_hmac = c->>'numero_hmac' AND k.ativo) THEN 'ja_em_missao_ativa'
        WHEN EXISTS (SELECT 1 FROM ml.sem_interesse s WHERE s.numero_hmac = c->>'numero_hmac'
                       AND s.negocio = lower(btrim(COALESCE(p_briefing->>'negocio', ''))) AND s.ate > now()) THEN 'sem_interesse_recente'
        -- Quem conversou com ela neste negócio nos 6 meses, e a mesma empresa (DEC-181, DEC-188, trava 51).
        WHEN ml.no_crm_recente(c->>'numero_hmac', v_neg) THEN 'no_crm_recente'
        -- Quem já recebeu mensagem a frio dela, em qualquer missão, não recebe outra de uma lista (DEC-391, trava 51).
        WHEN COALESCE(c->>'origem', '') = 'pesquisa' AND ml.recebeu_frio(c->>'numero_hmac') THEN 'ja_recebeu_a_frio'
        WHEN ml.empresa_de_fora(c->>'numero_hmac', v_chv, v_emp, v_neg) THEN 'mesma_empresa'
        WHEN COALESCE(c->>'origem', '') NOT IN ('indicacao_jean', 'pedido_demonstracao')
             AND EXISTS (SELECT 1 FROM ml.numeros_citados x WHERE x.numero_hmac = c->>'numero_hmac') THEN 'numero_de_conversa'
      END;
      IF v_mot IS NULL THEN
        v_ok := v_ok || jsonb_build_array(c);
        v_vis := v_vis || (c->>'numero_hmac');
        v_emp := v_emp || v_chv;
      ELSE
        v_pul := v_pul || jsonb_build_object('posicao', i, 'motivo', v_mot);
      END IF;
      i := i + 1;
    END LOOP;
    i := 0;
    IF jsonb_array_length(v_ok) = 0 THEN
      -- Todos recusados: a busca anda do mesmo jeito, para "as próximas" não oferecerem a mesma janela de novo (DEC-167).
      IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') THEN PERFORM ml.andar_busca(p_briefing); END IF;
      PERFORM ml.anotar_comando('criar_missao', NULL, false, 'contato_recusado');
      UPDATE ml.comandos SET recusas = v_pul WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
      RETURN jsonb_build_object('ok', false, 'motivo', 'contato_recusado', 'recusas', v_pul);
    END IF;
    p_contatos := v_ok;
  END IF;
  -- A rodada nova de uma prospecção (iniciativa dela): nunca para quem disse não (DEC-103). A mensagem não precisa
  -- dizer como sair (DEC-177).
  IF v_papel = 'prospeccao' AND p_briefing ? 'origem' AND p_briefing->>'tipo_lote' = 'retomada' THEN
    FOR c IN SELECT * FROM jsonb_array_elements(p_contatos) LOOP
      IF EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
                 WHERE k.id = CASE WHEN (c->>'contato_id') ~ '^[0-9]{1,18}$' THEN (c->>'contato_id')::bigint END
                   AND (k.estado = 'sem_interesse'
                        OR EXISTS (SELECT 1 FROM ml.sem_interesse s WHERE s.numero_hmac = k.numero_hmac
                                     AND s.negocio = mi.negocio AND s.ate > now()))) THEN
        v_rec := v_rec || jsonb_build_object('posicao', i, 'motivo', 'sem_interesse_recente');
      END IF;
      i := i + 1;
    END LOOP;
    IF jsonb_array_length(v_rec) > 0 THEN
      PERFORM ml.anotar_comando('criar_missao', (p_briefing->>'origem')::bigint, false, 'contato_recusado');
      UPDATE ml.comandos SET recusas = v_rec WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
      RETURN jsonb_build_object('ok', false, 'motivo', 'contato_recusado', 'recusas', v_rec);
    END IF;
  END IF;
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') THEN
    IF COALESCE(btrim(p_briefing->>'negocio'), '') = '' OR COALESCE(btrim(p_briefing->'roteiro'->>'nicho'), '') = '' THEN
      RETURN ml.recusar_comando('criar_missao', NULL, 'briefing_incompleto');
    END IF;
    IF lower(btrim(p_briefing->>'negocio')) !~ '^[a-z0-9 _-]{1,60}$' THEN
      RETURN ml.recusar_comando('criar_missao', NULL, 'negocio_invalido');
    END IF;
    -- Sem o manual do negócio (manuais/negocio_<nome>.md, publicado no Merge), ela ficaria sem fatos e sem preço:
    -- recusa, e o Projeto diz ao Jean que falta o manual, que entra por PR (DEC-164).
    IF ml.ler_manual('negocio_' || regexp_replace(lower(btrim(p_briefing->>'negocio')), '[^a-z0-9_]', '_', 'g')) IS NULL THEN
      RETURN ml.recusar_comando('criar_missao', NULL, 'sem_manual');
    END IF;
    -- Quem disse "não tenho interesse" a este negócio nos últimos 6 meses não entra (DEC-103).
    -- E quem conversou com ela neste negócio nos 6 meses, ou é da mesma empresa de alguém assim ou de outro desta
    -- prospecção (DEC-181, DEC-188, trava 51).
    DELETE FROM ml.sem_interesse WHERE ate < now();
    v_emp := '{}';
    FOR c IN SELECT * FROM jsonb_array_elements(p_contatos) LOOP
      v_chv := ml.chaves_da_empresa(p_briefing, c->>'numero');
      IF EXISTS (SELECT 1 FROM ml.sem_interesse s WHERE s.numero_hmac = c->>'numero_hmac'
                   AND s.negocio = lower(btrim(p_briefing->>'negocio'))) THEN
        v_rec := v_rec || jsonb_build_object('posicao', i, 'motivo', 'sem_interesse_recente');
      ELSIF ml.no_crm_recente(c->>'numero_hmac', v_neg) THEN
        v_rec := v_rec || jsonb_build_object('posicao', i, 'motivo', 'no_crm_recente');
      -- Quem já recebeu mensagem a frio dela, em qualquer missão, não recebe outra de uma lista (DEC-391, trava 51);
      -- a pessoa que o Jean nomeia (indicacao_jean) segue livre (DEC-342).
      ELSIF COALESCE(c->>'origem', '') = 'pesquisa' AND ml.recebeu_frio(c->>'numero_hmac') THEN
        v_rec := v_rec || jsonb_build_object('posicao', i, 'motivo', 'ja_recebeu_a_frio');
      ELSIF ml.empresa_de_fora(c->>'numero_hmac', v_chv, v_emp, v_neg) THEN
        v_rec := v_rec || jsonb_build_object('posicao', i, 'motivo', 'mesma_empresa');
      END IF;
      v_emp := v_emp || v_chv;
      i := i + 1;
    END LOOP;
    IF jsonb_array_length(v_rec) > 0 THEN
      PERFORM ml.anotar_comando('criar_missao', NULL, false, 'contato_recusado');
      UPDATE ml.comandos SET recusas = v_rec WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
      RETURN jsonb_build_object('ok', false, 'motivo', 'contato_recusado', 'recusas', v_rec);
    END IF;
  END IF;
  -- Quem só está ativo na secretária, sem nada para sair, pode entrar num orçamento ou numa prospecção: o contato da
  -- secretária fica inativo antes (DEC-110), e reabre se a pessoa voltar a escrever depois.
  IF jsonb_typeof(p_contatos) = 'array' THEN
    UPDATE ml.contatos k SET ativo = false
    FROM ml.missoes mi
    WHERE mi.id = k.missao_id AND mi.papel = 'secretaria' AND k.ativo
      AND k.numero_hmac IN (SELECT e->>'numero_hmac' FROM jsonb_array_elements(p_contatos) e WHERE e ? 'numero_hmac')
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.estado = 'na_fila');
  END IF;
  -- O recado do Jean a quem escreveu à secretária reabre o contato que ficou inativo pelos 7 dias (DEC-114), como quando
  -- a pessoa volta a escrever: só o contato daquela secretária, que não pediu para sair e não está noutra missão aberta.
  IF v_papel = 'secretaria' AND jsonb_typeof(p_contatos) = 'array' THEN
    UPDATE ml.contatos k SET ativo = true
    WHERE k.missao_id = (p_briefing->>'origem')::bigint AND NOT k.ativo AND k.estado <> 'saiu' AND k.apagado_em IS NULL
      AND EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.estado <> 'encerrada')
      AND k.id IN (SELECT (e->>'contato_id')::bigint FROM jsonb_array_elements(p_contatos) e WHERE (e->>'contato_id') ~ '^[0-9]{1,18}$')
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo);
  END IF;
  r := ml.criar_missao(p_briefing, p_contatos);
  IF NOT (r->>'ok')::boolean THEN
    IF r ? 'recusas' THEN
      -- O comando que a ml.criar_missao acabou de anotar, nesta mesma sessão (o currval não vê o de outra).
      UPDATE ml.comandos SET recusas = r->'recusas'
      WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
    END IF;
    RETURN r;
  END IF;
  IF p_briefing ? 'origem' THEN
    v_ids := ARRAY(SELECT (e->>'contato_id')::bigint FROM jsonb_array_elements(p_contatos) e);
  ELSE
    v_ids := ARRAY(SELECT k.id FROM ml.contatos k WHERE k.missao_id = (r->>'missao_id')::bigint);
  END IF;
  -- O recado é ordem do Jean, que ele já viu e confirmou: sai sem esperar o "aprovar lote" (DEC-097).
  IF p_briefing->>'tipo_lote' = 'recado' THEN
    UPDATE ml.lotes SET liberado = true, decidido_em = COALESCE(decidido_em, now()) WHERE id = (r->>'lote_id')::bigint;
  END IF;
  v_mis := (r->>'missao_id')::bigint;
  -- As pessoas da prospecção que veio de uma busca ficam ligadas à empresa, pelo site ou pelo lugar (DEC-188).
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') THEN PERFORM ml.ligar_empresas_da_busca(p_briefing, v_mis); END IF;
  -- O apelido (o nome da missão nos avisos, DEC-106) e, na prospecção, o negócio, o ritmo e o roteiro (DEC-104, DEC-105).
  IF NOT (p_briefing ? 'origem') THEN
    UPDATE ml.missoes SET papel = v_papel, apelido = NULLIF(left(btrim(p_briefing->>'apelido'), 120), ''),
      negocio = CASE WHEN v_papel = 'prospeccao' THEN lower(btrim(p_briefing->>'negocio')) END,
      ritmo_prospeccao = CASE WHEN v_papel = 'prospeccao' THEN p_briefing->'ritmo_prospeccao' END,
      retornos = CASE WHEN v_papel = 'prospeccao' THEN (p_briefing->>'retornos')::smallint END,
      retorno_a_frio = v_papel = 'prospeccao' AND COALESCE((p_briefing->>'retorno_a_frio')::boolean, false)
    WHERE id = v_mis;
  END IF;
  -- Na prospecção nova, o Jean entra no "pode dizer" como ela o apresenta (DEC-130): sem isso, a conferência de saída
  -- reteria toda mensagem que cita o Jean ("isso eu levo ao Jean").
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') THEN
    UPDATE ml.missoes SET pode_dizer = array_append(COALESCE(pode_dizer, '{}'), 'o Jean, que cuida pessoalmente da implantação')
    WHERE id = v_mis AND NOT ('o Jean, que cuida pessoalmente da implantação' = ANY (COALESCE(pode_dizer, '{}')));
  END IF;
  -- O roteiro entra só com a prospecção nova: a versão nova vale para as próximas empresas (DEC-105).
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') AND jsonb_typeof(p_briefing->'roteiro') = 'object' THEN
    v_rot := ml.guardar_roteiro(v_mis, p_briefing->'roteiro', p_mensagem);
    UPDATE ml.missoes SET roteiro_id = v_rot WHERE id = v_mis;
  END IF;
  -- A prospecção que veio de uma busca pelo WhatsApp (DEC-109): a busca lembra até onde foi, e "as próximas" começam
  -- dali (DEC-167). Só anda para a frente, e só quando a missão abriu.
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') THEN PERFORM ml.andar_busca(p_briefing); END IF;
  n := ml.enfileirar_lote((r->>'lote_id')::bigint, p_mensagem, v_ids);
  -- As duas aberturas (DEC-105): com a versão B no roteiro, metade dos contatos do lote, alternando, recebe a B.
  IF v_papel = 'prospeccao' THEN PERFORM ml.dividir_aberturas((r->>'lote_id')::bigint); END IF;
  -- Os que ficaram de fora vão nas recusas do comando feito (o último anotado nesta sessão, o da ml.criar_missao).
  IF jsonb_array_length(v_pul) > 0 THEN
    UPDATE ml.comandos SET recusas = v_pul WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
    r := r || jsonb_build_object('pulados', v_pul);
  END IF;
  RETURN r || jsonb_build_object('na_fila', n) || v_quem;
END
$fn$;
COMMENT ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) IS 'O recado também pelo contato_id ou pelo nome do CRM (DEC-354, sql/141). Workflow 10: a ml.criar_missao com a mensagem do lote na fila; na prospecção, o negócio, o ritmo, o roteiro, as aberturas e quem não pode entrar fora; na secretária, a missão sempre aberta, sem contatos, e o recado do Jean a quem escreveu e a um número novo (DEC-080, DEC-097, DEC-099, DEC-103 a DEC-105, DEC-109, DEC-110, DEC-125, DEC-130); a prospecção de um negócio sem manual é recusada (DEC-164); a busca lembra até onde foi (DEC-167); a abertura não precisa dizer como sair (DEC-177); quem conversou no negócio nos 6 meses e a mesma empresa ficam de fora, e as empresas se ligam pela busca (DEC-181, DEC-188); os retornos e o retorno a frio (DEC-182, DEC-183); a origem pedido_demonstracao (DEC-272); quem já recebeu mensagem a frio dela, de uma lista, fica de fora (DEC-391); a indicação de quem decide pela ordem do Jean, no tipo_lote indicacao (DEC-465).';
REVOKE ALL ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) FROM PUBLIC;
