-- 211_mesma_pessoa_so_numero_novo.sql — A mesma pessoa com outro número, as correções do revisor do #271 (DEC-451;
-- trava 133; seção 11 do docs/fluxo/crm.md).
-- O que é:
-- - o nome que é rótulo nunca vira o primeiro nome do aviso ao Jean (DEC-449, trava 134): ml.mesma_pessoa_aviso;
-- - só o número sem conversa anterior vira sugestão (11.2 e 11.3): ml.mesma_pessoa_numero_novo, que o 21 também lê
--   antes de perguntar à IA, e que a ml.mesma_pessoa_sugerir confere de novo;
-- - os avisos sem sugestão ("não achou uma só", "outra conversa", "diz ser o Jean"), no máximo um por número por dia:
--   ml.mesma_pessoa_avisos_do_dia e ml.mesma_pessoa_avisar_hoje; a ml.mesma_pessoa_vencer apaga o de dias passados.
-- Quem usa: o 21 (a "Ler o contexto" e a "Gravar a resposta") e o 02 (o relógio). Com o geral.mesma_pessoa desligado,
-- nada muda: a sugerir devolve "desligado" antes de tudo.
-- Apaga dado: só a linha do aviso do dia, de dias passados (o número embaralhado e o dia, sem texto).
-- Pode rodar de novo: sim (IF NOT EXISTS, CREATE OR REPLACE).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O aviso sem sugestão, um por número por dia ----------
CREATE TABLE IF NOT EXISTS ml.mesma_pessoa_avisos_do_dia (
  numero_hmac text NOT NULL CHECK (numero_hmac ~ '^[0-9a-f]{64}$'),
  dia         date NOT NULL,
  PRIMARY KEY (numero_hmac, dia)
);
COMMENT ON TABLE  ml.mesma_pessoa_avisos_do_dia IS 'O aviso ao Jean sem sugestão (não achou uma só, outra conversa, diz ser o Jean) já saiu hoje para este número: no máximo um por número por dia (DEC-451, trava 133). Sem texto; sai no dia seguinte (ml.mesma_pessoa_vencer).';
COMMENT ON COLUMN ml.mesma_pessoa_avisos_do_dia.numero_hmac IS 'O número que disse ser alguém, embaralhado (trava 1).';
COMMENT ON COLUMN ml.mesma_pessoa_avisos_do_dia.dia IS 'O dia de Brasília do aviso.';

CREATE OR REPLACE FUNCTION ml.mesma_pessoa_avisar_hoje(p_hmac text, p_r jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  INSERT INTO ml.mesma_pessoa_avisos_do_dia (numero_hmac, dia)
  VALUES (p_hmac, (now() AT TIME ZONE 'America/Sao_Paulo')::date) ON CONFLICT DO NOTHING;
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n = 0 THEN RETURN (p_r - 'aviso_jean') || jsonb_build_object('ja_avisado_hoje', true); END IF;
  RETURN p_r;
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_avisar_hoje(text, jsonb) IS 'Interna (ml.mesma_pessoa_sugerir): o aviso sem sugestão sai uma vez por número por dia; nas outras vezes, a resposta vai sem o aviso_jean (DEC-451, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_avisar_hoje(text, jsonb) FROM PUBLIC;

-- ---------- 2. Só o número sem conversa anterior ----------
-- Sem conversa anterior neste número: nenhum outro contato da marca com o mesmo número, e foi a pessoa quem escreveu
-- primeiro (ela não falou antes com o número, como na prospecção ou num retorno).
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_numero_novo(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.marca = k.marca AND x.id <> k.id)
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida'
                       AND s.criada_em < COALESCE((SELECT min(e.criada_em) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada'), 'infinity'))
    FROM ml.contatos k WHERE k.id = p_contato), false);
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_numero_novo(bigint) IS 'O 21 (antes de perguntar à IA) e a ml.mesma_pessoa_sugerir: verdadeiro só para o número sem conversa anterior na marca (nenhum outro contato com ele, e a pessoa escreveu primeiro), seção 11.2 do docs/fluxo/crm.md (DEC-446, DEC-451, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_numero_novo(bigint) FROM PUBLIC;

-- ---------- 3. O relógio também apaga o aviso do dia de dias passados ----------
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_vencer()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n1 integer; n2 integer; n3 integer;
BEGIN
  -- Sem lembrete: vencida, nada se junta, e o número novo segue como pessoa nova; se a pessoa disser de novo quem é,
  -- a sugestão volta (DEC-450).
  UPDATE ml.mesma_pessoa_sugestoes SET estado = 'vencida', fechada_em = now()
  WHERE estado = 'aberta' AND criada_em <= now() - interval '7 days';
  GET DIAGNOSTICS n1 = ROW_COUNT;
  UPDATE ml.mesma_pessoa_juncoes SET guardado = NULL, guardado_ate = NULL
  WHERE guardado IS NOT NULL AND guardado_ate <= now();
  GET DIAGNOSTICS n2 = ROW_COUNT;
  DELETE FROM ml.mesma_pessoa_avisos_do_dia WHERE dia < (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  GET DIAGNOSTICS n3 = ROW_COUNT;
  RETURN jsonb_build_object('sugestoes_vencidas', n1, 'guardados_apagados', n2, 'avisos_do_dia_apagados', n3);
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_vencer() IS 'Workflow 02 (e no começo de cada função da mesma pessoa): a sugestão aberta há 7 dias vence, sem lembrete; o guardado para desfazer sai em 30 dias; o aviso do dia sai no dia seguinte (DEC-448, DEC-451, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_vencer() FROM PUBLIC;

-- ---------- 4. O aviso ao Jean, sem o nome que é rótulo ----------
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_aviso(p_sugestao bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object(
    'sugestao_id', s.id,
    'marca', s.marca,
    -- O nome que é rótulo nunca vira nome (DEC-449, trava 134): sem nome, o 30 diz "uma pessoa".
    'primeiro_nome', CASE WHEN ml.nome_e_rotulo(p.nome) THEN NULL ELSE split_part(btrim(p.nome), ' ', 1) END,
    'empresa', e.nome,
    -- A etapa só da marca da sugestão (trava 73).
    'etapa', (SELECT r.etapa FROM ml.relacoes r JOIN ml.contatos x ON x.id = r.contato_id
              WHERE r.pessoa_id = p.id AND x.marca = s.marca ORDER BY r.atualizada_em DESC LIMIT 1),
    'ultima_conversa', to_char(p.ultima_conversa_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY'),
    'final_novo', s.final_novo,
    'final_antigo', s.final_antigo,
    'bate', to_jsonb(s.bate),
    'nao_bate', to_jsonb(ARRAY(SELECT b FROM unnest(ARRAY['nome', 'empresa', 'email']) b WHERE NOT b = ANY (s.bate))),
    'origem', s.origem,
    'respostas', jsonb_build_array('é a mesma', 'não é'))
  FROM ml.mesma_pessoa_sugestoes s JOIN ml.pessoas p ON p.id = s.pessoa_id LEFT JOIN ml.empresas e ON e.id = p.empresa_id
  WHERE s.id = p_sugestao;
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_aviso(bigint) IS 'O nome que é rótulo sai vazio (DEC-449, DEC-451). O aviso ao Jean da sugestão (seção 11.3): a marca, o primeiro nome, a empresa, a etapa da marca, a última conversa, só os finais dos números, o que bate e o que não bate. Só para o Jean (trava 76), nunca para a conversa (trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_aviso(bigint) FROM PUBLIC;

-- ---------- 5. A sugestão: só o número novo, e o aviso sem sugestão uma vez por dia ----------
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_sugerir(p_contato bigint, p_campos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; v_achadas jsonb; v_bate text[]; v_pessoa bigint; v_origem text := 'disse_ser'; s ml.mesma_pessoa_sugestoes;
  v_final text; v_antigo text;
BEGIN
  IF NOT ml.touch_point_ligado('geral.mesma_pessoa') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'desligado'); END IF;
  PERFORM ml.mesma_pessoa_vencer();
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF k.id IS NULL OR k.tipo = 'grupo' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_contato');
  END IF;
  -- Quem saiu, está na lista ou foi esquecido: como hoje, nenhuma procura (travas 1 e 28).
  IF ml.mesma_pessoa_fora(k.numero_hmac, k.marca) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'fora'); END IF;
  -- Só o número sem conversa anterior (seção 11.2 e 11.3, DEC-446, DEC-451): o contato com conversa antiga neste número
  -- não vira sugestão, por mais que diga ser alguém. O número antigo de uma junção chega aqui como número sem contato.
  IF NOT ml.mesma_pessoa_numero_novo(k.id) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'conversa_anterior'); END IF;
  v_final := right(regexp_replace(COALESCE(k.numero, ''), '\D', '', 'g'), 4);
  -- Alguém de outro número diz ser o Jean: nunca. Vai ao Jean como aviso, e ela segue tratando como terceiro.
  IF COALESCE((p_campos->>'diz_ser_jean')::boolean, false) THEN
    RETURN ml.mesma_pessoa_avisar_hoje(k.numero_hmac, jsonb_build_object('ok', true, 'sugestao', false, 'motivo', 'diz_ser_jean',
      'aviso_jean', jsonb_build_object('marca', k.marca, 'final_novo', v_final, 'diz_ser_jean', true)));
  END IF;
  IF v_final !~ '^[0-9]{4}$' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_numero'); END IF;
  -- O número antigo de uma junção da marca que volta a escrever: a sugestão com a mesma pessoa (11.4).
  SELECT j.pessoa_id INTO v_pessoa FROM ml.mesma_pessoa_juncoes j
  WHERE j.numero_antigo_hmac = k.numero_hmac AND j.marca = k.marca AND j.pessoa_id IS NOT NULL
  ORDER BY j.juntada_em DESC LIMIT 1;
  IF v_pessoa IS NOT NULL THEN
    v_origem := 'numero_antigo'; v_bate := ARRAY['numero_antigo'];
  ELSE
    -- Uma procura só.
    SELECT COALESCE(jsonb_agg(jsonb_build_object('pessoa_id', f.pessoa_id, 'bate', to_jsonb(f.bate))), '[]') INTO v_achadas
    FROM ml.mesma_pessoa_procurar(k.marca, k.numero_hmac, COALESCE(p_campos, '{}')) f;
    IF jsonb_array_length(v_achadas) <> 1 THEN
      -- Nenhuma, mais de uma, ou só quem saiu: pessoa nova; o aviso diz que não achou uma só, sem dizer quem era.
      RETURN ml.mesma_pessoa_avisar_hoje(k.numero_hmac, jsonb_build_object('ok', true, 'sugestao', false, 'motivo', 'nao_achou_uma_so',
        'aviso_jean', jsonb_build_object('marca', k.marca, 'final_novo', v_final, 'achou', 'nao_achou_uma_so')));
    END IF;
    v_pessoa := (v_achadas->0->>'pessoa_id')::bigint;
    v_bate := ARRAY(SELECT jsonb_array_elements_text(v_achadas->0->'bate'));
    IF NULLIF(btrim(p_campos->>'assunto'), '') IS NOT NULL THEN v_bate := v_bate || 'assunto'::text; END IF;
    IF NULLIF(btrim(p_campos->>'origem'), '') = 'site' THEN v_origem := 'site'; END IF;
  END IF;
  -- O par recusado ("não é") não volta.
  IF EXISTS (SELECT 1 FROM ml.mesma_pessoa_sugestoes x WHERE x.numero_novo_hmac = k.numero_hmac AND x.pessoa_id = v_pessoa AND x.estado = 'recusada') THEN
    RETURN jsonb_build_object('ok', true, 'sugestao', false, 'motivo', 'par_recusado');
  END IF;
  -- Uma sugestão aberta por par: o aviso sai uma vez só.
  IF EXISTS (SELECT 1 FROM ml.mesma_pessoa_sugestoes x WHERE x.numero_novo_hmac = k.numero_hmac AND x.pessoa_id = v_pessoa AND x.estado = 'aberta') THEN
    RETURN jsonb_build_object('ok', true, 'sugestao', false, 'motivo', 'ja_aberta');
  END IF;
  -- Conversa em outra marca ou outra conversa do mesmo número: não dá para juntar sem mexer nela; o Jean fica sabendo,
  -- só com o final do número novo.
  IF v_origem <> 'numero_antigo' AND NOT ml.mesma_pessoa_separavel(ml.mesma_pessoa_principal(k.marca, v_pessoa), k.id) THEN
    RETURN ml.mesma_pessoa_avisar_hoje(k.numero_hmac, jsonb_build_object('ok', true, 'sugestao', false, 'motivo', 'outra_conversa',
      'aviso_jean', jsonb_build_object('marca', k.marca, 'final_novo', v_final, 'achou', 'outra_conversa')));
  END IF;
  IF v_origem = 'numero_antigo' THEN
    v_antigo := (SELECT j.final_novo FROM ml.mesma_pessoa_juncoes j WHERE j.numero_antigo_hmac = k.numero_hmac AND j.pessoa_id = v_pessoa ORDER BY j.juntada_em DESC LIMIT 1);
  ELSE
    SELECT right(regexp_replace(COALESCE(x.numero, ''), '\D', '', 'g'), 4) INTO v_antigo
    FROM ml.contatos x WHERE x.id = ml.mesma_pessoa_principal(k.marca, v_pessoa);
  END IF;
  IF COALESCE(v_antigo, '') !~ '^[0-9]{4}$' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_numero'); END IF;
  INSERT INTO ml.mesma_pessoa_sugestoes (marca, numero_novo_hmac, final_novo, pessoa_id, final_antigo, origem, bate, avisada_em)
  VALUES (k.marca, k.numero_hmac, v_final, v_pessoa, v_antigo, v_origem, COALESCE(v_bate, '{}'), now())
  RETURNING * INTO s;
  -- A linha do tempo da pessoa nova (texto fixo, sem nome nem conversa); a pessoa achada não muda.
  IF k.pessoa_id IS NOT NULL THEN
    INSERT INTO ml.atividades (pessoa_id, missao_id, quem, tipo, texto)
    VALUES (k.pessoa_id, k.missao_id, 'pessoa', 'mesma_pessoa', 'disse ser outro contato');
  END IF;
  RETURN jsonb_build_object('ok', true, 'sugestao', true, 'aviso_jean', ml.mesma_pessoa_aviso(s.id));
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_sugerir(bigint, jsonb) IS 'Só o número sem conversa anterior; os avisos sem sugestão, um por número por dia (DEC-451). Workflows 20 e 21: o número sem contato que diz ser alguém (ou o número antigo de uma junção) vira a sugestão ao Jean, com o geral.mesma_pessoa ligado; o aviso_jean vai só ao Jean, só com os finais; nada vai à conversa; o par recusado não volta; quem diz ser o Jean nunca ganha o papel dele; com conversa em outra marca, nada se sugere e o Jean fica sabendo (DEC-448, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_sugerir(bigint, jsonb) FROM PUBLIC;
