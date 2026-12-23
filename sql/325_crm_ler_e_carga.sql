-- 325_crm_ler_e_carga.sql — O que o CRM da RXSync manda e responde à Maria, e a carga dos contatos que já existem (DEC-581, trava 171).
--
-- Quem usa: o 90 e o 93 (o crm.mudou e o crm.saiu), o workflow 64 ("CRM - Ler da RXSync": a agenda e a conferência do dia) e o Jean, no
--   terminal do banco, uma vez (a carga).
-- Pode rodar de novo: sim. Depende do 324. Apaga dado: não. Nenhuma mensagem entra na fila de envio nem sai por causa deste arquivo.
--
-- O que é:
--   1. ml.crm_evento: o crm.mudou guarda o retrato novo; o crm.saiu ("Pediu para não chamar") bloqueia o número e apaga a pessoa daqui.
--   2. ml.crm_perguntas e ml.crm_respostas: de 10 em 10 minutos, as ações dela que venceram; uma vez por dia, os códigos e as versões.
--   3. ml.crm_carga_simular (só conta), ml.crm_carga_comecar (só com a chave ligada) e ml.crm_andamento (os totais).
--   4. A porta dos eventos aceita os dois tipos novos.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O que chega da RXSync ----------
CREATE OR REPLACE FUNCTION ml.crm_evento(e ml.api_eventos)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_dados jsonb := COALESCE(e.corpo->'dados', '{}'); v_refs text[]; p ml.crm_pessoas; v_contato bigint; v_hmac text; v_quem text; v text;
BEGIN
  v_refs := ARRAY(SELECT r FROM jsonb_array_elements_text(CASE WHEN jsonb_typeof(v_dados->'refs') = 'array' THEN v_dados->'refs' ELSE '[]' END) r WHERE r ~ '^[A-Za-z0-9_.:-]{1,60}$');
  SELECT * INTO p FROM ml.crm_pessoas WHERE lead = e.ref_externa;
  -- Quem veio pelo site ela conhece pelo código que a RXSync mandou antes. Um código de clínica com dois números não diz quem é.
  IF p.id IS NULL AND (SELECT count(DISTINCT k.numero_hmac) FROM ml.contatos k WHERE k.marca = 'rxsync' AND k.esquecido_em IS NULL AND (k.ref_externa = ANY (v_refs) OR k.ref_clinica = ANY (v_refs))) = 1 THEN
    SELECT k.id, k.numero_hmac INTO v_contato, v_hmac FROM ml.contatos k WHERE k.marca = 'rxsync' AND k.esquecido_em IS NULL AND (k.ref_externa = ANY (v_refs) OR k.ref_clinica = ANY (v_refs)) ORDER BY k.id DESC LIMIT 1;
    SELECT * INTO p FROM ml.crm_pessoas WHERE numero_hmac = v_hmac;
  END IF;
  -- Os códigos levaram a uma pessoa que aqui já tem outro LEAD-: não é a mesma. O pedido de não chamar vai ao Jean, sem apagar quem não pediu.
  IF p.lead IS NOT NULL AND p.lead <> e.ref_externa THEN RETURN CASE e.tipo WHEN 'crm.saiu' THEN 'esquecer_recusado' ELSE 'desconhecido' END; END IF;
  v_hmac := COALESCE(p.numero_hmac, v_hmac);

  IF e.tipo = 'crm.saiu' THEN
    -- Mais de um número com os códigos: ela não sabe quem pediu, e o Jean resolve. Nenhum: não há nada a apagar aqui.
    IF v_hmac IS NULL THEN RETURN CASE WHEN EXISTS (SELECT 1 FROM ml.contatos k WHERE k.marca = 'rxsync' AND k.esquecido_em IS NULL AND (k.ref_externa = ANY (v_refs) OR k.ref_clinica = ANY (v_refs))) THEN 'esquecer_recusado' ELSE 'desconhecido' END; END IF;
    BEGIN
      DELETE FROM ml.crm_pessoas WHERE numero_hmac = v_hmac;
      -- O "não chamar" bloqueia o número antes de apagar; o "esquecer", como o pessoa.esquecer de sempre. O motivo desconhecido bloqueia.
      IF v_dados->>'motivo' IS DISTINCT FROM 'esquecer' THEN PERFORM ml.registrar_saida(v_hmac); END IF;
      v := ml.api_esquecer_pessoa('rxsync', NULL, v_hmac);
    EXCEPTION WHEN others THEN
      RAISE WARNING 'o crm.saiu falhou: %', SQLSTATE;
      RETURN 'esquecer_recusado';
    END;
    RETURN CASE WHEN v = 'esquecer_recusado' THEN v ELSE 'saiu_na_rxsync' END;
  END IF;

  IF NOT ml.crm_ligado('veio') THEN RETURN 'desligado'; END IF;
  BEGIN
    IF v_dados->'retrato'->>'lead' IS DISTINCT FROM e.ref_externa THEN RETURN 'retrato_invalido'; END IF;
    -- Já a conhece e ainda não a registrou: o código chegou antes. O registro que já saiu espera a resposta dele.
    IF p.id IS NOT NULL AND p.lead IS NULL AND p.estado IN ('a_registrar', 'recusada', 'erro') AND p.corpo IS NULL AND ml.crm_ligado(p.quem) THEN
      UPDATE ml.crm_pessoas SET estado = 'registrada', lead = e.ref_externa, versao = NULL, mudou_em = now() WHERE id = p.id;
    ELSIF p.id IS NULL AND v_contato IS NOT NULL THEN
      v_quem := ml.crm_quem(v_contato);
      IF v_quem IS NULL OR NOT ml.crm_ligado(v_quem) THEN RETURN 'fora_do_crm'; END IF;
      INSERT INTO ml.crm_pessoas (numero_hmac, contato_id, quem, estado, lead) VALUES (v_hmac, v_contato, v_quem, 'registrada', e.ref_externa) RETURNING * INTO p;
    END IF;
    IF p.id IS NULL THEN RETURN 'desconhecido'; END IF;
    RETURN CASE ml.crm_guardar_retrato(p.id, v_dados->'retrato') WHEN 'guardado' THEN 'retrato_guardado' WHEN 'velho' THEN 'retrato_velho' ELSE 'retrato_invalido' END;
  EXCEPTION WHEN others THEN
    RAISE WARNING 'o crm.mudou falhou: %', SQLSTATE;
    RETURN 'retrato_falhou';
  END;
END
$fn$;
COMMENT ON FUNCTION ml.crm_evento(ml.api_eventos) IS 'Workflow 93 (DEC-581, trava 171): o crm.mudou guarda o retrato, só o de versão maior; o crm.saiu bloqueia o número, menos no "esquecer", e apaga a pessoa e o CRM dela daqui, também com a chave desligada. Um erro aqui não para a fila dos eventos, e o crm.saiu que falha, ou que não diz de quem é, vai ao Jean.';
REVOKE ALL ON FUNCTION ml.crm_evento(ml.api_eventos) FROM PUBLIC;

-- ---------- 2. A leitura ----------
CREATE OR REPLACE FUNCTION ml.crm_perguntas()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN NOT ml.crm_ligado('veio') THEN '[]'::jsonb ELSE
    jsonb_build_array(jsonb_build_object('id', 'agenda', 'corpo', jsonb_build_object('tipo', 'agenda', 'ate', to_char(h.agora, 'YYYY-MM-DD'))))
    -- A conferência do dia, a partir das 5h; a que não coube em uma página continua na rodada seguinte.
    || CASE WHEN h.agora::time >= '05:00' AND (e.conferida_em IS NULL OR (e.conferida_em AT TIME ZONE 'America/Sao_Paulo')::date < h.agora::date)
            THEN jsonb_build_array(jsonb_build_object('id', 'conferir', 'corpo', jsonb_build_object('tipo', 'conferir', 'depois_de', e.conferir_de))) ELSE '[]'::jsonb END END
  FROM ml.crm_estado e, (SELECT now() AT TIME ZONE 'America/Sao_Paulo' AS agora) h WHERE e.id;
$fn$;
COMMENT ON FUNCTION ml.crm_perguntas() IS 'Workflow 64: o que perguntar à RXSync agora, com o corpo pronto (DEC-581): a agenda sempre, e a conferência uma vez por dia; nada com a chave desligada.';
REVOKE ALL ON FUNCTION ml.crm_perguntas() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_respostas(p_lista jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x jsonb; a jsonb; p ml.crm_pessoas; v_corpo jsonb; v_bem boolean := true; v_de text; v_ate text; v_mais boolean;
BEGIN
  FOR x IN SELECT e FROM jsonb_array_elements(COALESCE(p_lista, '[]')) e LOOP
    v_corpo := x->'corpo';
    IF (x->>'codigo')::integer IS DISTINCT FROM 200 OR v_corpo->>'tipo' IS DISTINCT FROM x->>'id' THEN v_bem := false; CONTINUE; END IF;
    IF x->>'id' = 'agenda' THEN
      -- Só guarda o retrato: quem escreve são os retornos de sempre, com todas as travas; o que uma trava segura, a ml.crm_adiar conta.
      FOR a IN SELECT e FROM jsonb_array_elements(CASE WHEN jsonb_typeof(v_corpo->'acoes') = 'array' THEN v_corpo->'acoes' ELSE '[]' END) e LOOP
        SELECT * INTO p FROM ml.crm_pessoas WHERE lead = a->>'lead';
        IF FOUND THEN PERFORM ml.crm_guardar_retrato(p.id, a->'retrato'); END IF;
      END LOOP;
      UPDATE ml.crm_estado SET agenda_em = now() WHERE id;
    ELSIF x->>'id' = 'conferir' AND jsonb_typeof(v_corpo->'leads') = 'array' THEN
      v_de := (SELECT conferir_de FROM ml.crm_estado WHERE id);
      v_mais := COALESCE((v_corpo->>'mais')::boolean, false) AND jsonb_array_length(v_corpo->'leads') > 0;
      v_ate := CASE WHEN v_mais THEN (SELECT max((l->>'lead') COLLATE "C") FROM jsonb_array_elements(v_corpo->'leads') l) END;
      -- A versão diferente pede o registro de novo, que traz o retrato de agora (nenhuma outra pergunta o traz), e só vira aviso se continuar. O
      -- código que a RXSync não tem mais volta a ser registrado (se a pessoa saiu lá, a resposta é 410, e ela sai daqui também), menos o de quem não
      -- fala com ela há 5 meses: esse a RXSync apagou no prazo de 6 meses, e registrar de novo se repetiria todo dia. O que mudou há menos de 1 hora pode ser mais novo que a resposta.
      FOR p IN SELECT q.* FROM ml.crm_pessoas q WHERE q.estado = 'registrada' AND q.mudou_em < now() - interval '1 hour'
                 AND (v_de IS NULL OR q.lead COLLATE "C" > v_de COLLATE "C") AND (v_ate IS NULL OR q.lead COLLATE "C" <= v_ate COLLATE "C") FOR UPDATE LOOP
        a := (SELECT l FROM jsonb_array_elements(v_corpo->'leads') l WHERE l->>'lead' = p.lead LIMIT 1);
        IF a IS NULL AND NOT EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id WHERE k.numero_hmac = p.numero_hmac AND k.marca = 'rxsync'
             AND m.estado NOT IN ('na_fila', 'retida', 'descartada') AND COALESCE(m.enviada_em, m.criada_em) > now() - interval '5 months') THEN
          DELETE FROM ml.crm_pessoas WHERE id = p.id;
        ELSIF a IS NULL THEN
          UPDATE ml.crm_pessoas SET estado = 'a_registrar', lead = NULL, versao = NULL, evento_id = gen_random_uuid(), tentativas = 0, proxima_em = now(), diferente_desde = NULL, mudou_em = now() WHERE id = p.id;
        ELSIF a->>'versao' = p.versao::text THEN
          UPDATE ml.crm_pessoas SET diferente_desde = NULL WHERE id = p.id;
        ELSE
          UPDATE ml.crm_pessoas SET diferente_desde = COALESCE(diferente_desde, now()), estado = 'a_registrar', evento_id = gen_random_uuid(), tentativas = 0, proxima_em = now(), mudou_em = now() WHERE id = p.id;
        END IF;
      END LOOP;
      UPDATE ml.crm_estado SET conferir_de = v_ate, conferida_em = CASE WHEN v_mais THEN conferida_em ELSE now() END WHERE id;
    ELSE v_bem := false; END IF;
  END LOOP;
  UPDATE ml.crm_estado SET leitura_falhas = CASE WHEN v_bem THEN 0 ELSE leitura_falhas + 1 END WHERE id;
  RETURN jsonb_build_object('bem', v_bem, 'alerta', ml.crm_alerta());
END
$fn$;
COMMENT ON FUNCTION ml.crm_respostas(jsonb) IS 'Workflow 64: guarda os retratos da agenda e confere os códigos e as versões do dia; devolve {bem, alerta} (DEC-581, trava 171). A ação que venceu não autoriza nada: nenhuma mensagem nasce daqui.';
REVOKE ALL ON FUNCTION ml.crm_respostas(jsonb) FROM PUBLIC;

-- ---------- 3. A carga ----------
-- Um contato por pessoa, o mais novo, de quem já trocou ao menos uma mensagem com ela pela RXSync.
CREATE OR REPLACE FUNCTION ml.crm_da_carga()
RETURNS TABLE (contato_id bigint, numero_hmac text, quem text, fora text)
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT k.id, k.numero_hmac, ml.crm_quem(k.id), CASE WHEN ml.crm_quem(k.id) IS NULL THEN CASE
      WHEN EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac) THEN 'pediu_para_sair'
      WHEN EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN 'nao_responde'
      WHEN k.nao_conta_em IS NOT NULL THEN 'teste_nosso' WHEN k.numero_da_assistente_em IS NOT NULL THEN 'numero_da_assistente'
      WHEN k.papel_negocio = 1 THEN 'pessoal_do_jean' WHEN k.numero IS NULL THEN 'sem_numero' ELSE 'outro' END END
  FROM (SELECT DISTINCT ON (x.numero_hmac) x.* FROM ml.contatos x
        WHERE x.marca = 'rxsync' AND x.tipo <> 'grupo' AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
          AND EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos y ON y.id = m.contato_id WHERE y.numero_hmac = x.numero_hmac AND y.marca = 'rxsync'
                      AND (m.direcao = 'entrada' OR (m.estado = 'enviada' AND m.tipo <> 'confirmacao_saida')))
        ORDER BY x.numero_hmac, x.id DESC) k;
$fn$;
COMMENT ON FUNCTION ml.crm_da_carga() IS 'Quem entra na carga do CRM da RXSync (DEC-581): uma linha por pessoa que já trocou mensagem com ela pela RXSync, com quem ela é ou por que fica de fora. Só lê.';
REVOKE ALL ON FUNCTION ml.crm_da_carga() FROM PUBLIC;

-- Os fatos da carga: a primeira mensagem de cada vez que um lado falou.
CREATE OR REPLACE FUNCTION ml.crm_fatos_da_carga(p_hmac text)
RETURNS TABLE (mensagem_id bigint, contato_id bigint, o_que text, em timestamptz)
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT v.id, v.contato_id, CASE v.direcao WHEN 'entrada' THEN 'respondeu' ELSE 'escreveu' END, COALESCE(v.enviada_em, v.criada_em)
  FROM (SELECT m.*, lag(m.direcao) OVER (ORDER BY m.id) AS antes FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
        WHERE k.numero_hmac = p_hmac AND k.marca = 'rxsync' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
          AND (m.direcao = 'entrada' OR (m.estado = 'enviada' AND m.parte_de IS NULL AND m.tipo <> 'confirmacao_saida'))) v
  WHERE v.antes IS DISTINCT FROM v.direcao AND NOT EXISTS (SELECT 1 FROM ml.crm_fila f WHERE f.mensagem_id = v.id) ORDER BY v.id;
$fn$;
COMMENT ON FUNCTION ml.crm_fatos_da_carga(text) IS 'As vezes em que cada lado falou, só com a hora, do que ainda não foi contado à RXSync (DEC-581). O texto não sai.';
REVOKE ALL ON FUNCTION ml.crm_fatos_da_carga(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_carga_simular()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH c AS (SELECT * FROM ml.crm_da_carga()),
  g AS (SELECT q.quem, count(c.contato_id) AS pessoas, count(p.id) FILTER (WHERE p.estado = 'registrada') AS ja_registradas,
               COALESCE(sum((SELECT count(*) FROM ml.crm_fatos_da_carga(c.numero_hmac))), 0) AS fatos
        FROM (VALUES ('veio'), ('procurada')) q(quem) LEFT JOIN c ON c.quem = q.quem LEFT JOIN ml.crm_pessoas p ON p.numero_hmac = c.numero_hmac GROUP BY q.quem)
  SELECT jsonb_build_object('so_conta', true,
    'pessoas', (SELECT jsonb_object_agg(g.quem, jsonb_build_object('pessoas', g.pessoas, 'ja_registradas', g.ja_registradas, 'fatos', g.fatos, 'chave_ligada', ml.crm_ligado(g.quem))) FROM g),
    'fora', COALESCE((SELECT jsonb_object_agg(f.fora, f.n) FROM (SELECT c.fora, count(*) AS n FROM c WHERE c.quem IS NULL GROUP BY c.fora) f), '{}'));
$fn$;
COMMENT ON FUNCTION ml.crm_carga_simular() IS 'A simulação da carga do CRM da RXSync (DEC-581): só conta, também com as chaves desligadas; nada é gravado nem mandado.';
REVOKE ALL ON FUNCTION ml.crm_carga_simular() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_carga_comecar(p_quem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c record; x record; v_estado text; v_pessoa bigint; n integer := 0; n_fatos integer := 0;
BEGIN
  IF p_quem IS NULL OR p_quem NOT IN ('veio', 'procurada') THEN RETURN '{"ok": false, "motivo": "quem_invalido"}'; END IF;
  IF NOT ml.crm_ligado(p_quem) THEN RETURN '{"ok": false, "motivo": "chave_desligada"}'; END IF;
  FOR c IN SELECT * FROM ml.crm_da_carga() d WHERE d.quem = p_quem ORDER BY d.contato_id LOOP
    v_pessoa := ml.crm_pessoa(c.contato_id, true);
    CONTINUE WHEN v_pessoa IS NULL;
    n := n + 1;
    FOR x IN SELECT * FROM ml.crm_fatos_da_carga(c.numero_hmac) LOOP
      IF ml.crm_anotar(x.contato_id, x.o_que, x.em, x.mensagem_id, CASE WHEN x.o_que = 'escreveu' THEN ml.crm_assunto(x.mensagem_id) END, NULL, NULL, '0', true) IS NOT NULL THEN n_fatos := n_fatos + 1; END IF;
    END LOOP;
    -- Como terminou, uma vez: o não, o "agora não" e o fim das tentativas.
    SELECT k.estado INTO v_estado FROM ml.contatos k WHERE k.id = c.contato_id;
    IF v_estado NOT IN ('sem_interesse', 'agora_nao') THEN
      v_estado := (SELECT 'fim_das_tentativas' FROM ml.relacoes r JOIN ml.contatos k ON k.id = r.contato_id WHERE k.numero_hmac = c.numero_hmac AND r.tipo = 'venda_rxsync' AND r.fim = 'sem_resposta' LIMIT 1);
    END IF;
    IF v_estado IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ml.crm_fila f WHERE f.pessoa_id = v_pessoa AND f.o_que = v_estado) THEN
      PERFORM ml.crm_anotar(c.contato_id, v_estado, (SELECT max(COALESCE(m.enviada_em, m.criada_em)) FROM ml.mensagens m WHERE m.contato_id = c.contato_id), NULL, NULL, NULL, NULL, '0', true);
      n_fatos := n_fatos + 1;
    END IF;
    IF ml.crm_preco(c.numero_hmac)->>'valor' IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ml.crm_fila f WHERE f.pessoa_id = v_pessoa AND f.tipo = 'crm.preco') THEN PERFORM ml.crm_anotar_preco(c.contato_id, true); END IF;
  END LOOP;
  RETURN jsonb_build_object('ok', true, 'quem', p_quem, 'pessoas', n, 'fatos', n_fatos);
END
$fn$;
COMMENT ON FUNCTION ml.crm_carga_comecar(text) IS 'A carga dos contatos que já existem (DEC-581, trava 171), de quem veio ou de quem ela procurou: põe na fila, e o 63 manda pela API, até 20 por minuto. Só com a chave daquele grupo ligada. Pode rodar de novo: o que já foi contado não vai outra vez, e a pessoa com erro ou recusada volta.';
REVOKE ALL ON FUNCTION ml.crm_carga_comecar(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_andamento()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('pessoas', COALESCE((SELECT jsonb_object_agg(x.quem || ' ' || x.estado, x.n) FROM (SELECT p.quem, p.estado, count(*) AS n FROM ml.crm_pessoas p GROUP BY 1, 2) x), '{}'),
    'fatos', COALESCE((SELECT jsonb_object_agg(x.estado, x.n) FROM (SELECT f.estado, count(*) AS n FROM ml.crm_fila f GROUP BY 1) x), '{}'),
    'versao_diferente', (SELECT count(*) FROM ml.crm_pessoas WHERE diferente_desde IS NOT NULL),
    'agenda_em', (SELECT ml.crm_hora(agenda_em) FROM ml.crm_estado WHERE id), 'conferida_em', (SELECT ml.crm_hora(conferida_em) FROM ml.crm_estado WHERE id));
$fn$;
COMMENT ON FUNCTION ml.crm_andamento() IS 'Os totais da troca com o CRM da RXSync (DEC-581): as pessoas e os fatos por estado, e a última leitura. Só contagens.';
REVOKE ALL ON FUNCTION ml.crm_andamento() FROM PUBLIC;

-- ---------- 4. A porta dos eventos (os sql/124 e sql/280, com os dois tipos do CRM) ----------
CREATE OR REPLACE FUNCTION ml.api_receber_evento_da_marca(p_marca text, p_corpo jsonb, p_tamanho integer, p_telefone_hmac text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_marca text; v_tipo text; v_id uuid; v_hash text; v_ref text; v_tel text; v_tp text; v_ligado boolean;
  v_campo text; e ml.api_eventos; v_res text;
BEGIN
  -- A marca vem de quem chama: a chave do negócio (a ml.api_receber_evento) ou a ficha do site da AVX (DEC-331).
  v_marca := p_marca;
  IF NOT EXISTS (SELECT 1 FROM ml.marcas m WHERE m.marca = v_marca) THEN RETURN ml.api_resposta(401, '{"erro": "chave"}'); END IF;
  IF COALESCE(p_tamanho, 0) > 16384 THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "tamanho"}'); END IF;
  IF jsonb_typeof(p_corpo) IS DISTINCT FROM 'object' THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "corpo"}'); END IF;
  -- A marca vem da chave: o campo "marca" no corpo é recusado (trava 71), como qualquer campo fora do envelope.
  SELECT k INTO v_campo FROM jsonb_object_keys(p_corpo) k
  WHERE k NOT IN ('versao', 'evento_id', 'tipo', 'ocorrido_em', 'ref_externa', 'pessoa', 'empresa', 'origem', 'consentimento', 'dados')
  ORDER BY k = 'marca' DESC, k LIMIT 1;
  IF v_campo IS NOT NULL THEN RETURN ml.api_resposta(400, jsonb_build_object('erro', 'campo', 'campo', left(v_campo, 40))); END IF;
  IF p_corpo->'versao' IS DISTINCT FROM '1'::jsonb THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "versao"}'); END IF;
  IF COALESCE(p_corpo->>'evento_id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "evento_id"}');
  END IF;
  v_id := (p_corpo->>'evento_id')::uuid;
  v_tipo := COALESCE(p_corpo->>'tipo', '');
  IF NOT EXISTS (SELECT 1 FROM ml.marcas m WHERE m.marca = 'teste' AND v_tipo = ANY (m.tipos)) THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "tipo"}');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM ml.marcas m WHERE m.marca = v_marca AND v_tipo = ANY (m.tipos)) THEN
    RETURN ml.api_resposta(403, '{"erro": "tipo_nao_permitido"}');
  END IF;
  IF COALESCE(p_corpo->>'ocorrido_em', '') !~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d{1,6})?)?(Z|[+-]\d{2}:\d{2})$' THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ocorrido_em"}');
  END IF;
  -- A data precisa existir (o 30 de fevereiro passa no formato): senão, o 93 travaria a fila inteira (DEC-260).
  BEGIN
    PERFORM (p_corpo->>'ocorrido_em')::timestamptz;
  EXCEPTION WHEN others THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ocorrido_em"}');
  END;
  v_ref := p_corpo->>'ref_externa';
  IF v_ref IS NOT NULL AND v_ref !~ '^[A-Za-z0-9_.:-]{1,60}$' THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ref_externa"}'); END IF;
  FOREACH v_campo IN ARRAY ARRAY['pessoa', 'empresa', 'origem', 'consentimento', 'dados'] LOOP
    IF p_corpo ? v_campo AND jsonb_typeof(p_corpo->v_campo) NOT IN ('object', 'null') THEN
      RETURN ml.api_resposta(400, jsonb_build_object('erro', 'campo', 'campo', v_campo));
    END IF;
  END LOOP;
  -- O telefone vem só com dígitos e precisa virar um número de verdade (o 90 manda o HMAC, ou vazio se não normalizou).
  IF COALESCE(p_corpo->'pessoa'->>'telefone', '') <> '' THEN
    IF (p_corpo->'pessoa'->>'telefone') !~ '^[0-9]{8,15}$' OR COALESCE(p_telefone_hmac, '') !~ '^[0-9a-f]{64}$' THEN
      -- Na importação dos contatos antigos da AVX (DEC-331), o telefone que não vira número sai do evento, e o contato
      -- entra pelo e-mail (ou volta 422, sem contato): o contato antigo nunca fica parado num 400.
      IF v_tipo <> 'contato.importacao' THEN
        RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "pessoa.telefone"}');
      END IF;
      p_corpo := p_corpo #- '{pessoa,telefone}';
    ELSE
      v_tel := p_telefone_hmac;
    END IF;
  END IF;
  IF v_tipo = 'pessoa.esquecer' AND v_ref IS NULL AND v_tel IS NULL THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ref_externa"}');
  END IF;
  -- Os dois do CRM da RXSync (DEC-581): o código LEAD- é obrigatório.
  IF v_tipo IN ('crm.mudou', 'crm.saiu') AND COALESCE(v_ref, '') !~ '^LEAD-[0-9]{6,18}$' THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "ref_externa"}'); END IF;
  v_hash := encode(sha256(convert_to(p_corpo::text, 'UTF8')), 'hex');
  -- O reenvio: o mesmo evento com o mesmo conteúdo é recebido de novo sem fazer nada; com outro conteúdo, é erro.
  SELECT * INTO e FROM ml.api_eventos WHERE marca = v_marca AND evento_id = v_id;
  IF FOUND THEN
    IF e.conteudo_hash = v_hash THEN
      -- A importação reenviada responde o mesmo que da primeira vez (gravado ou recusado), nunca um ok que não houve.
      IF e.tipo = 'contato.importacao' THEN RETURN ml.api_resposta_da_importacao(e.motivo, v_id::text, true); END IF;
      RETURN ml.api_resposta(200, jsonb_build_object('recebido', true, 'evento_id', v_id, 'duplicado', true));
    END IF;
    RETURN ml.api_resposta(409, '{"erro": "evento_id_repetido"}');
  END IF;
  -- O limite por chave: 60 eventos por minuto por marca.
  IF (SELECT count(*) FROM ml.api_eventos WHERE marca = v_marca AND recebido_em > now() - interval '1 minute') >= 60 THEN
    RETURN ml.api_resposta(429, '{"erro": "limite", "tente_depois_min": 1}');
  END IF;
  -- Com o touch point desligado, fica só o id e o tipo: ligar depois não age sobre o que já passou (seção 8.5).
  -- Os eventos da retomada também são guardados inteiros com o <marca>.retomada ligado (DEC-260).
  v_tp := ml.api_touch_point(v_marca, v_tipo);
  v_ligado := CASE WHEN v_tipo IN ('pessoa.esquecer', 'contato.importacao', 'crm.mudou', 'crm.saiu') THEN true
                   ELSE ml.touch_point_ligado(v_tp) OR ml.api_evento_da_retomada(v_marca, v_tipo) END;
  INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, ref_externa, telefone_hmac, corpo, estado, motivo)
  VALUES (v_marca, v_id, v_tipo, v_hash,
          CASE WHEN v_ligado THEN v_ref END, CASE WHEN v_ligado THEN v_tel END,
          CASE WHEN v_ligado AND v_tipo <> 'pessoa.esquecer' THEN p_corpo END,
          CASE WHEN v_ligado THEN 'a_trabalhar' ELSE 'guardado' END,
          CASE WHEN v_ligado THEN NULL WHEN v_tp IS NULL THEN 'sem_touch_point' ELSE 'desligado' END)
  ON CONFLICT (marca, evento_id) DO NOTHING;
  IF NOT FOUND THEN
    -- Dois envios do mesmo evento ao mesmo tempo: o segundo confere com o primeiro.
    SELECT * INTO e FROM ml.api_eventos WHERE marca = v_marca AND evento_id = v_id;
    IF e.conteudo_hash = v_hash THEN
      -- A importação reenviada responde o mesmo que da primeira vez (gravado ou recusado), nunca um ok que não houve.
      IF e.tipo = 'contato.importacao' THEN RETURN ml.api_resposta_da_importacao(e.motivo, v_id::text, true); END IF;
      RETURN ml.api_resposta(200, jsonb_build_object('recebido', true, 'evento_id', v_id, 'duplicado', true));
    END IF;
    RETURN ml.api_resposta(409, '{"erro": "evento_id_repetido"}');
  END IF;
  -- O lead novo (DEC-272, trava 91): o evento de lead vai à fila do aviso ao Jean, mesmo com o touch point da entrada
  -- desligado; o reenvio não chega aqui.
  IF ml.entrada_do_lead(v_marca, v_tipo) IS NOT NULL THEN
    PERFORM ml.anotar_lead_do_evento(v_marca, v_tipo, p_corpo, v_tel, v_ligado);
  END IF;
  -- A importação dos contatos antigos da AVX (DEC-331): vai ao CRM na hora, sem conversa nenhuma, nesta mesma
  -- transação; o 90 só responde depois de o banco gravar, e só o que foi gravado (ou juntado) responde 200: é a
  -- confirmação de recebimento que a AVX conta antes de apagar o banco dela. O evento fica trabalhado e sem o corpo.
  IF v_tipo = 'contato.importacao' THEN
    SELECT * INTO e FROM ml.api_eventos WHERE marca = v_marca AND evento_id = v_id;
    v_res := ml.api_importar_contato(e);
    UPDATE ml.api_eventos SET estado = 'trabalhado', motivo = v_res, trabalhado_em = now(), corpo = NULL,
      ref_externa = NULL, telefone_hmac = NULL
    WHERE id = e.id;
    RETURN ml.api_resposta_da_importacao(v_res, v_id::text, false);
  END IF;
  RETURN ml.api_resposta(202, jsonb_build_object('recebido', true, 'evento_id', v_id, 'duplicado', false));
END
$fn$;
COMMENT ON FUNCTION ml.api_receber_evento_da_marca(text, jsonb, integer, text) IS 'A entrada de um evento de uma marca (o envelope, o reenvio, o limite, o touch point, o lead novo; o contato antigo da AVX vai ao CRM na hora, com o resultado na resposta): a ml.api_receber_evento, depois de conferir a chave, e a ml.site_avx_ficha, com a marca avx (DEC-256, DEC-272, DEC-331). O crm.mudou e o crm.saiu são sempre guardados, com o código LEAD- (DEC-581).';
REVOKE ALL ON FUNCTION ml.api_receber_evento_da_marca(text, jsonb, integer, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.api_trabalhar_eventos()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.api_eventos; v_motivo text; v_feitos integer := 0; v_jean integer := 0; v_apagados integer;
  v_avisos jsonb := '[]'; v_pedido bigint; v_pedidas integer; v_origem bigint;
BEGIN
  FOR e IN SELECT * FROM ml.api_eventos WHERE estado = 'a_trabalhar' ORDER BY id LIMIT 50 FOR UPDATE SKIP LOCKED LOOP
    -- O aviso da clínica sem telefone, o fim do teste resolvido e o número que voltou a ser da pessoa (DEC-531, trava 163).
    PERFORM ml.anotar_a_clinica(e);
    -- O código da clínica deste evento, para a vez que ele abrir (o gatilho zz_texto_fixo lê daqui).
    PERFORM set_config('ml.ref_da_clinica', CASE WHEN e.marca = 'rxsync' AND e.ref_externa LIKE 'CLI-_%' THEN e.ref_externa ELSE '' END, true);
    IF e.tipo = 'pessoa.esquecer' THEN
      v_motivo := ml.api_esquecer_pessoa(e.marca, e.ref_externa, e.telefone_hmac);
    -- O CRM da RXSync (DEC-581): antes da marca de teste, que não tem CRM.
    ELSIF e.marca = 'rxsync' AND e.tipo IN ('crm.mudou', 'crm.saiu') THEN
      v_motivo := ml.crm_evento(e);
    ELSIF e.marca = 'teste' THEN
      v_motivo := 'registrado';
    -- O chat do site do RXSync entra pelo mesmo caminho da pessoa (DEC-284).
    ELSIF e.tipo IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido', 'chat.iniciado') THEN
      v_origem := COALESCE((SELECT max(o.id) FROM ml.origens_do_contato o), 0);
      v_motivo := ml.api_evento_da_pessoa(e);
      -- A conversa do site da AVX que gerou este evento liga ao contato, na mesma transação (DEC-506, trava 147). Um
      -- erro aqui não para a fila: a conversa fica sem vínculo e sai na limpeza de 24 horas.
      IF e.marca = 'avx' AND e.tipo = 'formulario.enviado' THEN
        BEGIN
          PERFORM ml.chat_site_ligar(e, v_origem);
        EXCEPTION WHEN others THEN
          RAISE WARNING 'conversa do site não ligada: %', SQLSTATE;
        END;
      END IF;
    ELSIF ml.caso_de_cliente(e.tipo) OR e.tipo IN ('whatsapp.voltou', 'cliente.pagou') THEN
      v_motivo := ml.api_evento_do_cliente(e);
    ELSIF e.tipo = 'orcamento.pedido' THEN
      v_pedido := ml.api_evento_do_orcamento(e);
      v_motivo := CASE WHEN v_pedido IS NOT NULL THEN 'pedido_guardado'
        WHEN e.marca <> 'avx' OR NOT ml.touch_point_ligado('avx.orcamento_fornecedores') THEN 'desligado' ELSE 'sem_itens' END;
      IF v_pedido IS NOT NULL THEN
        v_avisos := v_avisos || jsonb_build_object('evento', 'orcamento_pedido', 'detalhe', (SELECT jsonb_build_object('marca', m.nome,
          'pedido_id', p.id, 'itens', jsonb_array_length(p.itens)) FROM ml.pedidos_de_orcamento p JOIN ml.marcas m ON m.marca = p.marca WHERE p.id = v_pedido)::text);
      END IF;
    ELSIF e.tipo = 'mensagem.pedido' THEN
      -- A mensagem que o negócio pede (DEC-274): só o nome de um modelo do arquivo oficial, a quem já conversa com ela.
      v_motivo := ml.api_mensagem_pedida(e);
    ELSE
      v_motivo := 'sem_trabalho_construido';
    END IF;
    -- O código da clínica fica no contato: quem fez o mini teste antes guarda, na ref_externa, o código do lead (DEC-531).
    IF e.marca = 'rxsync' AND e.ref_externa LIKE 'CLI-_%' AND e.telefone_hmac IS NOT NULL AND e.tipo <> 'pessoa.esquecer' THEN
      UPDATE ml.contatos SET ref_clinica = e.ref_externa
      WHERE marca = e.marca AND numero_hmac = e.telefone_hmac AND ref_clinica IS DISTINCT FROM e.ref_externa AND esquecido_em IS NULL AND apagado_em IS NULL;
    END IF;
    UPDATE ml.api_eventos SET estado = CASE WHEN v_motivo = 'esquecer_recusado' THEN 'precisa_do_jean' ELSE 'trabalhado' END,
      motivo = v_motivo, trabalhado_em = now(), corpo = NULL,
      -- O esquecer recusado guarda quem é, para o Jean refazer; o resto perde o que identifica a pessoa.
      ref_externa = CASE WHEN v_motivo = 'esquecer_recusado' THEN e.ref_externa END,
      telefone_hmac = CASE WHEN v_motivo = 'esquecer_recusado' THEN e.telefone_hmac END
    WHERE id = e.id;
    IF v_motivo = 'esquecer_recusado' THEN v_jean := v_jean + 1; ELSE v_feitos := v_feitos + 1; END IF;
  END LOOP;
  -- O que a pessoa disse no chat do site sobre ser chamada (DEC-506): a dúvida e a preferência avisam o Jean.
  BEGIN
    v_avisos := v_avisos || ml.chat_site_avisos();
  EXCEPTION WHEN others THEN
    RAISE WARNING 'avisos do chat do site não montados: %', SQLSTATE;
  END;
  PERFORM set_config('ml.ref_da_clinica', '', true);
  -- As mensagens pedidas que podem sair agora vão à fila (DEC-274); um erro aqui não desfaz os eventos da rodada.
  BEGIN
    v_pedidas := ml.mensagens_pedidas_a_enfileirar();
  EXCEPTION WHEN others THEN
    RAISE WARNING 'mensagens pedidas não enfileiradas: %', SQLSTATE;
    v_pedidas := NULL;
  END;
  DELETE FROM ml.api_eventos WHERE recebido_em < now() - interval '30 days';
  GET DIAGNOSTICS v_apagados = ROW_COUNT;
  -- Depois da contagem: o apagados conta só os eventos.
  DELETE FROM ml.pedidos_de_orcamento WHERE recebido_em < now() - interval '30 days';
  RETURN jsonb_build_object('trabalhados', v_feitos, 'precisa_do_jean', v_jean, 'apagados', v_apagados, 'avisos', v_avisos,
    'mensagens_pedidas', v_pedidas);
END
$fn$;
COMMENT ON FUNCTION ml.api_trabalhar_eventos() IS 'Workflow 93: trabalha os eventos guardados (a pessoa, o cliente, o orçamento, a mensagem pedida, o esquecer, o CRM da RXSync); depois do formulario.enviado da AVX, liga a conversa do site que o gerou ao contato da AVX, na mesma transação (DEC-506, trava 147; DEC-581).';
REVOKE ALL ON FUNCTION ml.api_trabalhar_eventos() FROM PUBLIC;

UPDATE ml.marcas SET tipos = tipos || '{crm.mudou,crm.saiu}'::text[] WHERE marca IN ('rxsync', 'teste') AND NOT 'crm.mudou' = ANY (tipos);
