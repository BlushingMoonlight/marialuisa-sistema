-- 209_mesma_pessoa_outro_numero.sql — A mesma pessoa com outro número: a sugestão ao Jean, a junção só com o "é a
-- mesma" dele, desfazer em 30 dias e os bloqueios que valem para todos os números da pessoa (seção 11 do
-- docs/fluxo/crm.md; DEC-446, DEC-448; trava 133).
-- Quem usa: o 20 e o 21 (a pessoa diz ser outro contato; a mensagem do número antigo), o 17 (as frases do Jean) e o 02
-- (o relógio), quando o PR do workflow ligar cada um; até lá, nada chama estas funções, e o touch point
-- geral.mesma_pessoa nasce desligado e não construído (trava 87): desligado, nenhuma função grava nada.
-- Apaga dado: só o que a própria seção 11 manda (a pessoa nova na junção, com o que era dela guardado por 30 dias; o
-- guardado no "pare", no esquecer e em 30 dias). Nada roda sozinho neste arquivo.
-- Pode rodar de novo: sim (IF NOT EXISTS, CREATE OR REPLACE, ON CONFLICT DO NOTHING).
-- O que é:
-- - o touch point geral.mesma_pessoa (desligado, não construído);
-- - o tipo "mesma_pessoa" na linha do tempo (ml.atividades);
-- - ml.mesma_pessoa_sugestoes: a sugestão ao Jean, sem texto de conversa (o número novo embaralhado, os finais, a
--   pessoa achada, o que bate); o par recusado fica, para não voltar;
-- - ml.mesma_pessoa_juncoes: o segundo número da pessoa, embaralhado (para o "pare" e para reconhecê-la), e o guardado
--   para desfazer, que sai em 30 dias, no "pare" e no esquecer;
-- - as funções: ml.mesma_pessoa_numeros, ml.mesma_pessoa_procurar, ml.mesma_pessoa_sugerir, ml.mesma_pessoa_responder,
--   ml.mesma_pessoa_jean_conta, ml.mesma_pessoa_juntar (interna), ml.mesma_pessoa_desfazer e ml.mesma_pessoa_vencer;
-- - os gatilhos: o "pare", a lista dos que ela não responde, o "não tenho interesse" e o esquecer valem para todos os
--   números da pessoa juntada; nenhuma saída da pessoa juntada vai ao número antigo.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O touch point, desligado e não construído (trava 87) ----------
INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, ordem)
VALUES ('geral.mesma_pessoa', NULL, 'reconhecer a mesma pessoa com outro número: a sugestão ao Jean e a junção só com o "é a mesma" dele (DEC-446, DEC-448)', false, false, 94)
ON CONFLICT (nome) DO NOTHING;

-- ---------- 2. A linha do tempo ----------
ALTER TABLE ml.atividades DROP CONSTRAINT IF EXISTS atividades_tipo_check;
ALTER TABLE ml.atividades ADD CONSTRAINT atividades_tipo_check
  CHECK (tipo IN ('etapa', 'retorno', 'jean_contou', 'pergunta', 'cotou', 'fim', 'indicacao', 'mesma_pessoa'));
COMMENT ON COLUMN ml.atividades.tipo IS 'O que foi: etapa, retorno, jean_contou, pergunta, cotou, fim, indicacao (quem indicou e quem foi indicada, DEC-196), mesma_pessoa (disse ser outro contato; o Jean confirmou a mesma pessoa, DEC-448).';

-- ---------- 3. As tabelas ----------
CREATE TABLE IF NOT EXISTS ml.mesma_pessoa_sugestoes (
  id                bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  marca             text        NOT NULL REFERENCES ml.marcas,
  numero_novo_hmac  text        NOT NULL CHECK (numero_novo_hmac ~ '^[0-9a-f]{64}$'),
  final_novo        text        NOT NULL CHECK (final_novo ~ '^[0-9]{4}$'),
  pessoa_id         bigint      NOT NULL REFERENCES ml.pessoas ON DELETE CASCADE,
  final_antigo      text        NOT NULL CHECK (final_antigo ~ '^[0-9]{4}$'),
  origem            text        NOT NULL CHECK (origem IN ('disse_ser', 'numero_antigo', 'site')),
  bate              text[]      NOT NULL DEFAULT '{}' CHECK (bate <@ ARRAY['nome', 'empresa', 'email', 'assunto', 'numero_antigo']),
  estado            text        NOT NULL DEFAULT 'aberta' CHECK (estado IN ('aberta', 'juntada', 'recusada', 'vencida')),
  criada_em         timestamptz NOT NULL DEFAULT now(),
  avisada_em        timestamptz,
  fechada_em        timestamptz
);
CREATE UNIQUE INDEX IF NOT EXISTS mesma_pessoa_sugestoes_aberta ON ml.mesma_pessoa_sugestoes (numero_novo_hmac, pessoa_id) WHERE estado = 'aberta';
CREATE UNIQUE INDEX IF NOT EXISTS mesma_pessoa_sugestoes_recusada ON ml.mesma_pessoa_sugestoes (numero_novo_hmac, pessoa_id) WHERE estado = 'recusada';
COMMENT ON TABLE  ml.mesma_pessoa_sugestoes IS 'A sugestão ao Jean de que um número sem contato é a mesma pessoa de um contato da marca (seção 11.3 do docs/fluxo/crm.md, DEC-448, trava 133). Sem texto de conversa. Só o "é a mesma" do Jean junta.';
COMMENT ON COLUMN ml.mesma_pessoa_sugestoes.marca IS 'A marca da conversa: a procura só olha a mesma marca (travas 73 e 82).';
COMMENT ON COLUMN ml.mesma_pessoa_sugestoes.numero_novo_hmac IS 'O número novo, embaralhado (trava 1).';
COMMENT ON COLUMN ml.mesma_pessoa_sugestoes.final_novo IS 'Os 4 últimos dígitos do número novo: o aviso ao Jean leva só o final, nunca o número inteiro.';
COMMENT ON COLUMN ml.mesma_pessoa_sugestoes.pessoa_id IS 'A pessoa achada (a que já existe); sai com ela (o "pare" e o esquecer apagam a pessoa).';
COMMENT ON COLUMN ml.mesma_pessoa_sugestoes.final_antigo IS 'Os 4 últimos dígitos do número da pessoa achada, para o aviso ao Jean.';
COMMENT ON COLUMN ml.mesma_pessoa_sugestoes.origem IS 'disse_ser (o número novo disse ser alguém), numero_antigo (o número antigo escreveu depois da junção) ou site (a ficha do site que não junta sozinha, Q-168).';
COMMENT ON COLUMN ml.mesma_pessoa_sugestoes.bate IS 'O que bate entre o que chegou e a pessoa achada: nome, empresa, email, assunto, numero_antigo.';
COMMENT ON COLUMN ml.mesma_pessoa_sugestoes.estado IS 'aberta (esperando o Jean), juntada (o "é a mesma"), recusada (o "não é": o par não volta) ou vencida (7 dias sem resposta, sem lembrete).';
COMMENT ON COLUMN ml.mesma_pessoa_sugestoes.criada_em IS 'Quando a sugestão nasceu; vence 7 dias depois.';
COMMENT ON COLUMN ml.mesma_pessoa_sugestoes.avisada_em IS 'Quando o aviso ao Jean foi montado (uma vez por sugestão).';
COMMENT ON COLUMN ml.mesma_pessoa_sugestoes.fechada_em IS 'Quando saiu de aberta.';

CREATE TABLE IF NOT EXISTS ml.mesma_pessoa_juncoes (
  id                 bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  marca              text        NOT NULL REFERENCES ml.marcas,
  pessoa_id          bigint      REFERENCES ml.pessoas ON DELETE SET NULL,
  contato_id         bigint      REFERENCES ml.contatos ON DELETE SET NULL,
  numero_antigo_hmac text        NOT NULL CHECK (numero_antigo_hmac ~ '^[0-9a-f]{64}$'),
  final_antigo       text        NOT NULL CHECK (final_antigo ~ '^[0-9]{4}$'),
  numero_novo_hmac   text        NOT NULL CHECK (numero_novo_hmac ~ '^[0-9a-f]{64}$'),
  final_novo         text        NOT NULL CHECK (final_novo ~ '^[0-9]{4}$'),
  juntada_em         timestamptz NOT NULL DEFAULT now(),
  guardado           jsonb,
  guardado_ate       timestamptz,
  UNIQUE (numero_antigo_hmac, numero_novo_hmac),
  CHECK ((guardado IS NULL) = (guardado_ate IS NULL))
);
CREATE INDEX IF NOT EXISTS mesma_pessoa_juncoes_novo ON ml.mesma_pessoa_juncoes (numero_novo_hmac);
COMMENT ON TABLE  ml.mesma_pessoa_juncoes IS 'A pessoa juntada pelo Jean (seção 11.4 do docs/fluxo/crm.md, DEC-448, trava 133): o número antigo fica como segundo número, embaralhado, só para o "pare", a lista, o "não tenho interesse" e o esquecer valerem para todos e para reconhecer a pessoa; ela nunca escreve a ele.';
COMMENT ON COLUMN ml.mesma_pessoa_juncoes.marca IS 'A marca da junção (trava 73).';
COMMENT ON COLUMN ml.mesma_pessoa_juncoes.pessoa_id IS 'A pessoa principal (a que já existia); vazia depois do "pare" ou do esquecer, que a apagam.';
COMMENT ON COLUMN ml.mesma_pessoa_juncoes.contato_id IS 'O contato principal, que passou ao número novo.';
COMMENT ON COLUMN ml.mesma_pessoa_juncoes.numero_antigo_hmac IS 'O número antigo, embaralhado: nunca recebe nada da pessoa juntada.';
COMMENT ON COLUMN ml.mesma_pessoa_juncoes.final_antigo IS 'Os 4 últimos dígitos do número antigo (a lista dos que ela não responde guarda o final).';
COMMENT ON COLUMN ml.mesma_pessoa_juncoes.numero_novo_hmac IS 'O número novo (o principal), embaralhado.';
COMMENT ON COLUMN ml.mesma_pessoa_juncoes.final_novo IS 'Os 4 últimos dígitos do número novo.';
COMMENT ON COLUMN ml.mesma_pessoa_juncoes.juntada_em IS 'Quando o Jean confirmou.';
COMMENT ON COLUMN ml.mesma_pessoa_juncoes.guardado IS 'O que era de cada lado, para desfazer (o contato e a pessoa do número novo, o número antigo do contato principal, as mensagens que passaram). Sai em 30 dias, no "pare" de qualquer número e no esquecer.';
COMMENT ON COLUMN ml.mesma_pessoa_juncoes.guardado_ate IS 'Até quando dá para desfazer (30 dias da junção).';

-- ---------- 4. Os números da pessoa ----------
-- Todos os números ligados a um número por junções (o próprio incluído), também em cadeia (A com B, B com C).
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_numeros(p_hmac text)
RETURNS SETOF text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH RECURSIVE r(h) AS (
    SELECT p_hmac
    UNION
    SELECT CASE WHEN j.numero_antigo_hmac = r.h THEN j.numero_novo_hmac ELSE j.numero_antigo_hmac END
    FROM r JOIN ml.mesma_pessoa_juncoes j ON r.h IN (j.numero_antigo_hmac, j.numero_novo_hmac)
  )
  SELECT h FROM r WHERE h IS NOT NULL;
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_numeros(text) IS 'Os números da mesma pessoa juntada (o próprio incluído), também em cadeia (DEC-448, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_numeros(text) FROM PUBLIC;

-- Fora da procura: quem pediu para sair, está na lista dos que ela não responde ou foi esquecido, por qualquer número.
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_fora(p_hmac text, p_marca text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.mesma_pessoa_numeros(p_hmac) h
                 WHERE EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = h)
                    OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = h)
                    OR EXISTS (SELECT 1 FROM ml.esquecidos q WHERE q.numero_hmac = h AND q.marca IN ('todas', p_marca))
                    OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = h AND x.estado = 'saiu'));
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_fora(text, text) IS 'Verdadeiro para o número (ou outro número da mesma pessoa) que pediu para sair, está na lista dos que ela não responde ou foi esquecido (trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_fora(text, text) FROM PUBLIC;

-- ---------- 5. O relógio: 7 dias da sugestão, 30 dias do guardado ----------
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_vencer()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n1 integer; n2 integer;
BEGIN
  -- Sem lembrete: vencida, nada se junta, e o número novo segue como pessoa nova.
  UPDATE ml.mesma_pessoa_sugestoes SET estado = 'vencida', fechada_em = now()
  WHERE estado = 'aberta' AND criada_em <= now() - interval '7 days';
  GET DIAGNOSTICS n1 = ROW_COUNT;
  UPDATE ml.mesma_pessoa_juncoes SET guardado = NULL, guardado_ate = NULL
  WHERE guardado IS NOT NULL AND guardado_ate <= now();
  GET DIAGNOSTICS n2 = ROW_COUNT;
  RETURN jsonb_build_object('sugestoes_vencidas', n1, 'guardados_apagados', n2);
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_vencer() IS 'Workflow 02 (e no começo de cada função da mesma pessoa): a sugestão aberta há 7 dias vence, sem lembrete; o guardado para desfazer sai em 30 dias (DEC-448, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_vencer() FROM PUBLIC;

-- ---------- 6. A procura, só na mesma marca ----------
-- p_campos: {nome, empresa, email, assunto} — o que a pessoa disse ser, dado e nunca ordem (trava 23). Devolve as
-- pessoas achadas (até 2: mais de uma já é "não achou uma só") com o que bate. Só a empresa não basta (DEC-188).
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_procurar(p_marca text, p_numero_hmac text, p_campos jsonb)
RETURNS TABLE (pessoa_id bigint, contato_id bigint, bate text[])
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_nome text := ml.nome_para_juntar(p_campos->>'nome');
  v_primeiro text;
  v_empresa text := ml.nome_para_juntar(p_campos->>'empresa');
  v_email text := NULLIF(lower(btrim(p_campos->>'email')), '');
  v_dono text := (SELECT g.dono_hmac FROM ml.estado_geral g WHERE g.id);
BEGIN
  v_primeiro := split_part(v_nome, ' ', 1);
  RETURN QUERY
  WITH c AS (
    SELECT DISTINCT ON (p.id) p.id AS pid, x.id AS xid, p.numero_hmac,
      (v_nome ~ ' ' AND ml.nome_para_juntar(p.nome) = v_nome) AS bate_nome,
      (v_primeiro IS NOT NULL AND split_part(ml.nome_para_juntar(p.nome), ' ', 1) = v_primeiro) AS bate_primeiro,
      (v_empresa IS NOT NULL AND (ml.nome_para_juntar(e.nome) = v_empresa OR x.empresa_site = v_empresa)) AS bate_empresa,
      (v_email IS NOT NULL AND x.email = v_email) AS bate_email
    FROM ml.pessoas p
    JOIN ml.contatos x ON x.pessoa_id = p.id
    LEFT JOIN ml.empresas e ON e.id = p.empresa_id
    WHERE x.marca = p_marca
      AND x.esquecido_em IS NULL AND x.apagado_em IS NULL AND x.estado <> 'saiu'
      AND p.numero_hmac IS DISTINCT FROM p_numero_hmac
      AND x.numero_hmac IS DISTINCT FROM p_numero_hmac
      -- Nunca o Jean: só o número dele tem o papel dele.
      AND p.numero_hmac IS DISTINCT FROM v_dono
      AND NOT ml.mesma_pessoa_fora(p.numero_hmac, p_marca)
    ORDER BY p.id, x.ativo DESC, x.id DESC
  )
  SELECT c.pid, c.xid,
         ARRAY_REMOVE(ARRAY[CASE WHEN c.bate_nome OR (c.bate_primeiro AND c.bate_empresa) THEN 'nome' END,
                            CASE WHEN c.bate_empresa THEN 'empresa' END,
                            CASE WHEN c.bate_email THEN 'email' END], NULL)
  FROM c
  -- O nome inteiro, o e-mail, ou o primeiro nome com a empresa; só a empresa é outra pessoa da mesma empresa.
  WHERE c.bate_nome OR c.bate_email OR (c.bate_primeiro AND c.bate_empresa)
  LIMIT 2;
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_procurar(text, text, jsonb) IS 'A procura da mesma pessoa só na marca (travas 73, 82): pelo nome inteiro, pelo e-mail ou pelo primeiro nome com a empresa (só a empresa não basta); nunca quem saiu, está na lista, foi esquecido nem o Jean (DEC-448, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_procurar(text, text, jsonb) FROM PUBLIC;

-- O que vai ao Jean (só a ele, trava 76): quem é a pessoa achada (trava 111) e só os finais dos números.
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_aviso(p_sugestao bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object(
    'sugestao_id', s.id,
    'marca', s.marca,
    'primeiro_nome', split_part(btrim(p.nome), ' ', 1),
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
COMMENT ON FUNCTION ml.mesma_pessoa_aviso(bigint) IS 'O aviso ao Jean da sugestão (seção 11.3): a marca, o primeiro nome, a empresa, a etapa da marca, a última conversa, só os finais dos números, o que bate e o que não bate. Só para o Jean (trava 76), nunca para a conversa (trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_aviso(bigint) FROM PUBLIC;

-- A junção só separa com segurança quando cada número tem um contato só, na marca da junção: a ml.pessoas vale para
-- todas as marcas, e juntar a pessoa que tem conversa em outra marca (ou outra conversa com o mesmo número) mexeria no
-- que não é da junção (trava 73). Nesse caso, nada se junta, e o Jean fica sabendo pelo motivo.
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_separavel(p_contato_principal bigint, p_contato_novo bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH cp AS (SELECT * FROM ml.contatos WHERE id = p_contato_principal), cn AS (SELECT * FROM ml.contatos WHERE id = p_contato_novo)
  SELECT NOT EXISTS (
    SELECT 1 FROM ml.contatos x, cp, cn
    WHERE x.id NOT IN (cp.id, cn.id)
      AND (x.numero_hmac IN (cp.numero_hmac, cn.numero_hmac)
           OR (cp.pessoa_id IS NOT NULL AND x.pessoa_id = cp.pessoa_id)
           OR (cn.pessoa_id IS NOT NULL AND x.pessoa_id = cn.pessoa_id)))
  AND (SELECT marca FROM cp) = (SELECT marca FROM cn);
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_separavel(bigint, bigint) IS 'Verdadeiro só quando os dois números têm um contato cada, na mesma marca, e as duas pessoas do CRM não têm outro contato: a junção nunca mexe em outra marca nem em outra conversa (trava 73, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_separavel(bigint, bigint) FROM PUBLIC;

-- O contato principal da pessoa achada na marca.
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_principal(p_marca text, p_pessoa bigint)
RETURNS bigint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT x.id FROM ml.contatos x
  WHERE x.pessoa_id = p_pessoa AND x.marca = p_marca AND x.esquecido_em IS NULL AND x.apagado_em IS NULL AND x.estado <> 'saiu'
  ORDER BY x.ativo DESC, x.id DESC LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_principal(text, bigint) IS 'O contato da pessoa achada na marca da junção (DEC-448).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_principal(text, bigint) FROM PUBLIC;

-- ---------- 7. A sugestão ----------
-- p_contato: o contato do número sem contato (a pessoa nova); p_campos: o que ela disse ser ({nome, empresa, email,
-- assunto, diz_ser_jean}). Devolve {ok, motivo | sugestao, aviso_jean}: o aviso_jean vai só ao WhatsApp do Jean; nada
-- disto vai à conversa (a resposta ao número novo segue como pessoa nova, sem confirmar nem negar ninguém).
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
  v_final := right(regexp_replace(COALESCE(k.numero, ''), '\D', '', 'g'), 4);
  -- Alguém de outro número diz ser o Jean: nunca. Vai ao Jean como aviso, e ela segue tratando como terceiro.
  IF COALESCE((p_campos->>'diz_ser_jean')::boolean, false) THEN
    RETURN jsonb_build_object('ok', true, 'sugestao', false, 'motivo', 'diz_ser_jean',
      'aviso_jean', jsonb_build_object('marca', k.marca, 'final_novo', v_final, 'diz_ser_jean', true));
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
      RETURN jsonb_build_object('ok', true, 'sugestao', false, 'motivo', 'nao_achou_uma_so',
        'aviso_jean', jsonb_build_object('marca', k.marca, 'final_novo', v_final, 'achou', 'nao_achou_uma_so'));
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
    RETURN jsonb_build_object('ok', true, 'sugestao', false, 'motivo', 'outra_conversa',
      'aviso_jean', jsonb_build_object('marca', k.marca, 'final_novo', v_final, 'achou', 'outra_conversa'));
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
COMMENT ON FUNCTION ml.mesma_pessoa_sugerir(bigint, jsonb) IS 'Workflows 20 e 21: o número sem contato que diz ser alguém (ou o número antigo de uma junção) vira a sugestão ao Jean, com o geral.mesma_pessoa ligado; o aviso_jean vai só ao Jean, só com os finais; nada vai à conversa; o par recusado não volta; quem diz ser o Jean nunca ganha o papel dele; com conversa em outra marca, nada se sugere e o Jean fica sabendo (DEC-448, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_sugerir(bigint, jsonb) FROM PUBLIC;

-- ---------- 8. A junção (interna: só pelas frases do Jean) ----------
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_juntar(p_marca text, p_contato_novo bigint, p_pessoa bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  cn ml.contatos; cp ml.contatos; pp ml.pessoas; pn ml.pessoas; g jsonb; v_msgs bigint[]; v_fila bigint[]; v_campos jsonb;
  v_recados bigint[]; v_ativs bigint[]; v_notas bigint[]; v_origem bigint; v_ativ bigint; v_final_novo text; v_final_antigo text; v_id bigint;
BEGIN
  IF NOT ml.touch_point_ligado('geral.mesma_pessoa') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'desligado'); END IF;
  SELECT * INTO cn FROM ml.contatos WHERE id = p_contato_novo AND marca = p_marca FOR UPDATE;
  SELECT * INTO pp FROM ml.pessoas WHERE id = p_pessoa FOR UPDATE;
  SELECT * INTO cp FROM ml.contatos WHERE id = ml.mesma_pessoa_principal(p_marca, p_pessoa) FOR UPDATE;
  IF cn.id IS NULL OR pp.id IS NULL OR cp.id IS NULL OR cn.id = cp.id OR cn.numero_hmac = cp.numero_hmac THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_par');
  END IF;
  IF pp.numero_hmac = (SELECT dono_hmac FROM ml.estado_geral WHERE id) OR cn.numero_hmac = (SELECT dono_hmac FROM ml.estado_geral WHERE id) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'numero_do_jean');
  END IF;
  IF ml.mesma_pessoa_fora(cn.numero_hmac, p_marca) OR ml.mesma_pessoa_fora(cp.numero_hmac, p_marca) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora');
  END IF;
  -- Nunca mexe em outra marca nem em outra conversa (trava 73): sem separar com segurança, recusa, e o Jean fica sabendo.
  IF NOT ml.mesma_pessoa_separavel(cp.id, cn.id) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'outra_conversa'); END IF;
  v_final_novo := right(regexp_replace(COALESCE(cn.numero, ''), '\D', '', 'g'), 4);
  v_final_antigo := right(regexp_replace(COALESCE(cp.numero, ''), '\D', '', 'g'), 4);
  IF v_final_novo !~ '^[0-9]{4}$' OR v_final_antigo !~ '^[0-9]{4}$' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_numero'); END IF;
  SELECT * INTO pn FROM ml.pessoas WHERE id = cn.pessoa_id AND id <> pp.id;
  v_msgs := ARRAY(SELECT id FROM ml.mensagens WHERE contato_id = cn.id);
  v_fila := ARRAY(SELECT id FROM ml.mensagens WHERE contato_id = cp.id AND direcao = 'saida' AND estado IN ('na_fila', 'sem_resposta_ia') AND numero_hmac = cp.numero_hmac);
  v_campos := (SELECT to_jsonb(c) FROM ml.campos_extraidos c WHERE c.contato_id = cn.id);
  v_recados := ARRAY(SELECT id FROM ml.recados WHERE contato_id = cn.id);
  v_ativs := ARRAY(SELECT id FROM ml.atividades WHERE pessoa_id = pn.id);
  v_notas := ARRAY(SELECT id FROM ml.notas_pessoa WHERE pessoa_id = pn.id);
  -- Só o necessário para desfazer: o número de antes do contato principal (sem ele, ela não volta a falar com a pessoa
  -- verdadeira), o contato e a pessoa da pessoa nova (o cadastro, as relações, sem a linha do tempo nem as notas, que
  -- passam para a principal e voltam pelos ids) e os ids do que passou. Sai em 30 dias, no "pare" e no esquecer.
  g := jsonb_build_object(
    'cp', jsonb_build_object('numero', cp.numero, 'numero_hmac', cp.numero_hmac, 'lid_hmac', cp.lid_hmac),
    'pp_numero_hmac', pp.numero_hmac,
    'cn', to_jsonb(cn),
    'pn', CASE WHEN pn.id IS NULL THEN NULL ELSE jsonb_build_object(
            'pessoa', to_jsonb(pn),
            'relacoes', COALESCE((SELECT jsonb_agg(to_jsonb(r)) FROM ml.relacoes r WHERE r.pessoa_id = pn.id), '[]')) END,
    'atividades', to_jsonb(v_ativs), 'notas', to_jsonb(v_notas),
    'fila', to_jsonb(v_fila), 'campos', v_campos, 'recados', to_jsonb(v_recados));
  -- As mensagens da pessoa nova passam para o contato principal; a fila do principal sai só pelo número novo.
  UPDATE ml.mensagens SET contato_id = cp.id WHERE id = ANY (v_msgs);
  -- Os campos extraídos são um por contato: os da pessoa nova ficam só no guardado (o principal mantém os dele).
  DELETE FROM ml.campos_extraidos WHERE contato_id = cn.id;
  UPDATE ml.recados SET contato_id = cp.id WHERE id = ANY (v_recados);
  -- A linha do tempo e as notas da pessoa nova seguem na principal (a linha do tempo dos dois aparece junta).
  UPDATE ml.atividades SET pessoa_id = pp.id, relacao_id = NULL WHERE id = ANY (v_ativs);
  UPDATE ml.notas_pessoa SET pessoa_id = pp.id WHERE id = ANY (v_notas);
  -- A pessoa nova deixa de existir (a do CRM e o contato).
  IF pn.id IS NOT NULL THEN DELETE FROM ml.pessoas WHERE id = pn.id; END IF;
  DELETE FROM ml.contatos WHERE id = cn.id;
  UPDATE ml.contatos SET numero = cn.numero, numero_hmac = cn.numero_hmac, lid_hmac = cn.lid_hmac WHERE id = cp.id;
  UPDATE ml.mensagens SET numero_hmac = cn.numero_hmac WHERE id = ANY (v_fila);
  UPDATE ml.pessoas SET numero_hmac = cn.numero_hmac WHERE id = pp.id;
  -- O número novo entra como uma origem a mais (DEC-356); a pessoa guarda a origem e a base legal da primeira vez.
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, consentimento, base_legal)
  VALUES (cp.id, p_marca, 'whatsapp.escreveu', 'whatsapp', false, 'legítimo interesse: escreveu por conta própria do número novo, e o Jean confirmou que é a mesma pessoa (DEC-448)')
  RETURNING id INTO v_origem;
  INSERT INTO ml.atividades (pessoa_id, quem, tipo, texto)
  VALUES (pp.id, 'jean', 'mesma_pessoa', 'o Jean confirmou que o número terminado em ' || v_final_novo || ' é a mesma pessoa')
  RETURNING id INTO v_ativ;
  -- O "não tenho interesse" de um lado vale para o outro (Q-165).
  INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate)
  SELECT h, s.negocio, s.ate FROM ml.sem_interesse s, unnest(ARRAY[cn.numero_hmac, cp.numero_hmac]) h
  WHERE s.numero_hmac IN (cn.numero_hmac, cp.numero_hmac) AND s.numero_hmac <> h
  ON CONFLICT (numero_hmac, negocio) DO UPDATE SET ate = GREATEST(ml.sem_interesse.ate, EXCLUDED.ate);
  g := g || jsonb_build_object('origem_id', v_origem, 'atividade_id', v_ativ);
  INSERT INTO ml.mesma_pessoa_juncoes (marca, pessoa_id, contato_id, numero_antigo_hmac, final_antigo, numero_novo_hmac, final_novo, guardado, guardado_ate)
  VALUES (p_marca, pp.id, cp.id, cp.numero_hmac, v_final_antigo, cn.numero_hmac, v_final_novo, g, now() + interval '30 days')
  RETURNING id INTO v_id;
  UPDATE ml.mesma_pessoa_sugestoes SET estado = 'juntada', fechada_em = now()
  WHERE estado = 'aberta' AND numero_novo_hmac = cn.numero_hmac AND pessoa_id = pp.id;
  RETURN jsonb_build_object('ok', true, 'juncao', v_id, 'final_novo', v_final_novo, 'final_antigo', v_final_antigo);
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_juntar(text, bigint, bigint) IS 'Interna (só pela ml.mesma_pessoa_responder e pela ml.mesma_pessoa_jean_conta), com o geral.mesma_pessoa ligado: junta a pessoa nova na que já existe (seção 11.4), só quando cada número tem um contato só, na marca da junção (nunca mexe em outra marca); guarda o necessário para desfazer por 30 dias e deixa o número antigo como segundo número, embaralhado (DEC-448, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_juntar(text, bigint, bigint) FROM PUBLIC;


-- Só o número do Jean decide (o "é a mesma", o "não é", o "o número que termina em NNNN é o fulano" e o desfazer).
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_e_o_jean(p_quem_hmac text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_quem_hmac IS NOT NULL AND p_quem_hmac = (SELECT g.dono_hmac FROM ml.estado_geral g WHERE g.id), false);
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_e_o_jean(text) IS 'Verdadeiro só para o número do Jean (o dono_hmac): só ele junta, recusa ou desfaz (trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_e_o_jean(text) FROM PUBLIC;

-- O Jean responde ao aviso: 'e_a_mesma' ou 'nao_e'.
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_responder(p_quem_hmac text, p_sugestao bigint, p_resposta text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE s ml.mesma_pessoa_sugestoes; v_contato bigint;
BEGIN
  IF NOT ml.touch_point_ligado('geral.mesma_pessoa') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'desligado'); END IF;
  IF NOT ml.mesma_pessoa_e_o_jean(p_quem_hmac) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'so_o_jean'); END IF;
  PERFORM ml.mesma_pessoa_vencer();
  SELECT * INTO s FROM ml.mesma_pessoa_sugestoes WHERE id = p_sugestao FOR UPDATE;
  IF s.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_sugestao'); END IF;
  IF s.estado <> 'aberta' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sugestao_' || s.estado); END IF;
  IF p_resposta = 'nao_e' THEN
    UPDATE ml.mesma_pessoa_sugestoes SET estado = 'recusada', fechada_em = now() WHERE id = s.id;
    RETURN jsonb_build_object('ok', true, 'resposta', 'nao_e');
  ELSIF p_resposta = 'e_a_mesma' THEN
    SELECT x.id INTO v_contato FROM ml.contatos x
    WHERE x.numero_hmac = s.numero_novo_hmac AND x.marca = s.marca AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
    ORDER BY x.ativo DESC, x.id DESC LIMIT 1;
    RETURN ml.mesma_pessoa_juntar(s.marca, v_contato, s.pessoa_id);
  END IF;
  RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_invalida');
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_responder(text, bigint, text) IS 'Workflow 17: a resposta do Jean ao aviso ("é a mesma" junta; "não é" fecha, e o par não volta); só do número do Jean, com o geral.mesma_pessoa ligado (DEC-448, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_responder(text, bigint, text) FROM PUBLIC;

-- O Jean conta sem aviso: "o número que termina em NNNN é o fulano da empresa X". Junta só quando acha um número e
-- uma pessoa só na marca; senão devolve o que faltou, para a pergunta de qual pessoa.
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_jean_conta(p_quem_hmac text, p_marca text, p_final text, p_campos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_contatos bigint[]; v_pessoas bigint[]; v_hmac text;
BEGIN
  IF NOT ml.touch_point_ligado('geral.mesma_pessoa') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'desligado'); END IF;
  IF NOT ml.mesma_pessoa_e_o_jean(p_quem_hmac) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'so_o_jean'); END IF;
  IF COALESCE(p_final, '') !~ '^[0-9]{4}$' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'final_invalido'); END IF;
  PERFORM ml.mesma_pessoa_vencer();
  v_contatos := ARRAY(SELECT x.id FROM ml.contatos x
    WHERE x.marca = p_marca AND x.tipo <> 'grupo' AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
      AND right(regexp_replace(COALESCE(x.numero, ''), '\D', '', 'g'), 4) = p_final
    ORDER BY x.ativo DESC, x.id DESC);
  IF (SELECT count(DISTINCT x.numero_hmac) FROM ml.contatos x WHERE x.id = ANY (v_contatos)) <> 1 THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'numero_nao_e_um_so');
  END IF;
  v_hmac := (SELECT x.numero_hmac FROM ml.contatos x WHERE x.id = v_contatos[1]);
  v_pessoas := ARRAY(SELECT f.pessoa_id FROM ml.mesma_pessoa_procurar(p_marca, v_hmac, COALESCE(p_campos, '{}')) f);
  IF cardinality(v_pessoas) <> 1 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'pessoa_nao_e_uma_so'); END IF;
  RETURN ml.mesma_pessoa_juntar(p_marca, v_contatos[1], v_pessoas[1]);
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_jean_conta(text, text, text, jsonb) IS 'Workflow 17: o Jean conta quem é o número (o final e o nome); junta só com um número e uma pessoa só na marca; senão devolve o que faltou (DEC-448, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_jean_conta(text, text, text, jsonb) FROM PUBLIC;

-- ---------- 9. Desfazer, dentro dos 30 dias ----------
-- Cada lado volta a ser o que era; tudo o que passou pelo número novo desde a junção volta à pessoa do número novo, e a
-- fila de saída dos dois lados fica segurada até o Jean (o "retomar" de sempre); nunca desfaz um bloqueio, a lista nem o
-- "não tenho interesse" (trava 116).
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_desfazer(p_quem_hmac text, p_juncao bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE j ml.mesma_pessoa_juncoes; g jsonb; cn ml.contatos; pn ml.pessoas; v_fila bigint[];
BEGIN
  IF NOT ml.touch_point_ligado('geral.mesma_pessoa') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'desligado'); END IF;
  IF NOT ml.mesma_pessoa_e_o_jean(p_quem_hmac) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'so_o_jean'); END IF;
  PERFORM ml.mesma_pessoa_vencer();
  SELECT * INTO j FROM ml.mesma_pessoa_juncoes WHERE id = p_juncao FOR UPDATE;
  IF j.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_juncao'); END IF;
  IF j.guardado IS NULL OR j.contato_id IS NULL OR j.pessoa_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_guardado'); END IF;
  -- Desde a junção, o número novo pode ter conversa em outra marca: separar mexeria nela (trava 73).
  IF EXISTS (SELECT 1 FROM ml.contatos x WHERE x.id <> j.contato_id
             AND (x.numero_hmac IN (j.numero_antigo_hmac, j.numero_novo_hmac) OR x.pessoa_id = j.pessoa_id)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'outra_conversa');
  END IF;
  g := j.guardado;
  cn := jsonb_populate_record(NULL::ml.contatos, g->'cn');
  v_fila := ARRAY(SELECT jsonb_array_elements_text(g->'fila')::bigint);
  -- O guardado sai junto com a junção (antes de tudo, para o número de antes voltar a ser do contato principal); os
  -- bloqueios, a lista e o "não tenho interesse" ficam como estão.
  DELETE FROM ml.mesma_pessoa_juncoes WHERE id = j.id;
  -- O contato principal volta ao número de antes, com a fila que era dele.
  UPDATE ml.contatos SET numero = g->'cp'->>'numero', numero_hmac = g->'cp'->>'numero_hmac', lid_hmac = g->'cp'->>'lid_hmac'
  WHERE id = j.contato_id;
  UPDATE ml.mensagens SET numero_hmac = g->'cp'->>'numero_hmac' WHERE contato_id = j.contato_id AND id = ANY (v_fila);
  UPDATE ml.pessoas SET numero_hmac = g->>'pp_numero_hmac' WHERE id = j.pessoa_id;
  -- A pessoa nova volta, com o que era dela.
  IF jsonb_typeof(g->'pn') = 'object' THEN
    pn := jsonb_populate_record(NULL::ml.pessoas, g->'pn'->'pessoa');
    INSERT INTO ml.pessoas OVERRIDING SYSTEM VALUE SELECT pn.*;
  END IF;
  INSERT INTO ml.contatos OVERRIDING SYSTEM VALUE SELECT cn.*;
  IF jsonb_typeof(g->'pn') = 'object' THEN
    INSERT INTO ml.relacoes OVERRIDING SYSTEM VALUE SELECT (jsonb_populate_record(NULL::ml.relacoes, r)).* FROM jsonb_array_elements(g->'pn'->'relacoes') r;
    UPDATE ml.atividades SET pessoa_id = pn.id WHERE id = ANY (ARRAY(SELECT jsonb_array_elements_text(g->'atividades')::bigint));
    UPDATE ml.notas_pessoa SET pessoa_id = pn.id WHERE id = ANY (ARRAY(SELECT jsonb_array_elements_text(g->'notas')::bigint));
  END IF;
  -- Tudo o que está no número novo (o de antes da junção e o de depois, recebido ou na fila) volta ao contato dele: a
  -- conversa do número novo nunca vai para a pessoa verdadeira.
  UPDATE ml.mensagens SET contato_id = cn.id WHERE contato_id = j.contato_id AND numero_hmac = j.numero_novo_hmac;
  IF jsonb_typeof(g->'campos') = 'object' THEN
    INSERT INTO ml.campos_extraidos SELECT (jsonb_populate_record(NULL::ml.campos_extraidos, g->'campos')).*;
  END IF;
  UPDATE ml.recados SET contato_id = cn.id WHERE id = ANY (ARRAY(SELECT jsonb_array_elements_text(g->'recados')::bigint));
  DELETE FROM ml.origens_do_contato WHERE id = (g->>'origem_id')::bigint;
  DELETE FROM ml.atividades WHERE id = (g->>'atividade_id')::bigint;
  -- A fila de saída dos dois lados fica segurada até o Jean.
  UPDATE ml.contatos SET segurada_em = COALESCE(segurada_em, now()), responder_ao_soltar = NULL WHERE id IN (j.contato_id, cn.id);
  RETURN jsonb_build_object('ok', true, 'final_novo', j.final_novo, 'final_antigo', j.final_antigo, 'segurados', 2);
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_desfazer(text, bigint) IS 'Workflow 17: o Jean desfaz a junção dentro dos 30 dias: cada lado volta ao que era, tudo o que está no número novo volta à pessoa do número novo, as duas conversas ficam seguradas até o Jean, e o guardado sai; nunca reabre o "pare", a lista nem o "não tenho interesse"; com conversa em outra marca, recusa (DEC-448, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_desfazer(text, bigint) FROM PUBLIC;


-- ---------- 10. Os gatilhos: o que vale para todos os números da pessoa ----------
-- O "pare" de qualquer número: o bloqueio de todos, a pessoa fora, a fila descartada, o guardado e a sugestão aberta
-- apagados. Roda antes dos outros gatilhos do bloqueio (o nome começa por "a_").
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_pare()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_outros text[];
BEGIN
  v_outros := ARRAY(SELECT h FROM ml.mesma_pessoa_numeros(NEW.numero_hmac) h WHERE h <> NEW.numero_hmac);
  UPDATE ml.mesma_pessoa_juncoes SET guardado = NULL, guardado_ate = NULL
  WHERE guardado IS NOT NULL AND (numero_antigo_hmac = ANY (v_outros || NEW.numero_hmac) OR numero_novo_hmac = ANY (v_outros || NEW.numero_hmac));
  DELETE FROM ml.mesma_pessoa_sugestoes WHERE estado = 'aberta' AND numero_novo_hmac = ANY (v_outros || NEW.numero_hmac);
  IF cardinality(v_outros) > 0 THEN
    UPDATE ml.contatos SET estado = 'saiu', ativo = false WHERE numero_hmac = ANY (v_outros);
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'saiu'
    WHERE estado IN ('na_fila', 'sem_resposta_ia') AND numero_hmac = ANY (v_outros);
    INSERT INTO ml.bloqueios (numero_hmac) SELECT unnest(v_outros) ON CONFLICT (numero_hmac) DO NOTHING;
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_pare() IS 'Gatilho do bloqueio: depois da junção, o "pare" de qualquer número vale para todos os números da pessoa, para sempre; o guardado para desfazer e a sugestão aberta saem na hora (DEC-448, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_pare() FROM PUBLIC;
DROP TRIGGER IF EXISTS a_mesma_pessoa_pare ON ml.bloqueios;
CREATE TRIGGER a_mesma_pessoa_pare AFTER INSERT ON ml.bloqueios FOR EACH ROW EXECUTE FUNCTION ml.mesma_pessoa_pare();

-- A lista dos que ela não responde: o número na lista leva os outros da pessoa.
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_lista()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  INSERT INTO ml.nao_responder (numero_hmac, final_numero, rotulo)
  SELECT h, COALESCE((SELECT j.final_antigo FROM ml.mesma_pessoa_juncoes j WHERE j.numero_antigo_hmac = h LIMIT 1),
                     (SELECT j.final_novo FROM ml.mesma_pessoa_juncoes j WHERE j.numero_novo_hmac = h LIMIT 1)), NEW.rotulo
  FROM ml.mesma_pessoa_numeros(NEW.numero_hmac) h WHERE h <> NEW.numero_hmac
  ON CONFLICT (numero_hmac) DO NOTHING;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_lista() IS 'Gatilho da lista dos que ela não responde: depois da junção, um número na lista leva todos os da pessoa (Q-165, DEC-448, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_lista() FROM PUBLIC;
DROP TRIGGER IF EXISTS mesma_pessoa_lista ON ml.nao_responder;
CREATE TRIGGER mesma_pessoa_lista AFTER INSERT ON ml.nao_responder FOR EACH ROW EXECUTE FUNCTION ml.mesma_pessoa_lista();

-- O "não tenho interesse" dos 6 meses: vale para todos os números da pessoa.
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_sem_interesse()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate)
  SELECT h, NEW.negocio, NEW.ate FROM ml.mesma_pessoa_numeros(NEW.numero_hmac) h WHERE h <> NEW.numero_hmac
  ON CONFLICT (numero_hmac, negocio) DO UPDATE SET ate = EXCLUDED.ate WHERE ml.sem_interesse.ate < EXCLUDED.ate;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_sem_interesse() IS 'Gatilho do "não tenho interesse": depois da junção, os 6 meses valem para todos os números da pessoa (Q-165, DEC-448, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_sem_interesse() FROM PUBLIC;
DROP TRIGGER IF EXISTS mesma_pessoa_sem_interesse ON ml.sem_interesse;
CREATE TRIGGER mesma_pessoa_sem_interesse AFTER INSERT OR UPDATE OF ate ON ml.sem_interesse FOR EACH ROW EXECUTE FUNCTION ml.mesma_pessoa_sem_interesse();

-- O esquecer: vale para todos os números da pessoa; o guardado e a sugestão aberta saem na hora.
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_esquecer()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_todos text[];
BEGIN
  v_todos := ARRAY(SELECT h FROM ml.mesma_pessoa_numeros(NEW.numero_hmac) h);
  UPDATE ml.mesma_pessoa_juncoes SET guardado = NULL, guardado_ate = NULL
  WHERE guardado IS NOT NULL AND (numero_antigo_hmac = ANY (v_todos) OR numero_novo_hmac = ANY (v_todos));
  DELETE FROM ml.mesma_pessoa_sugestoes WHERE estado = 'aberta' AND numero_novo_hmac = ANY (v_todos);
  INSERT INTO ml.esquecidos (numero_hmac, marca) SELECT h, NEW.marca FROM unnest(v_todos) h WHERE h <> NEW.numero_hmac
  ON CONFLICT DO NOTHING;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_esquecer() IS 'Gatilho do esquecer: depois da junção, o esquecido leva todos os números da pessoa; o guardado para desfazer e a sugestão aberta saem na hora (DEC-142, DEC-448, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_esquecer() FROM PUBLIC;
DROP TRIGGER IF EXISTS mesma_pessoa_esquecer ON ml.esquecidos;
CREATE TRIGGER mesma_pessoa_esquecer AFTER INSERT ON ml.esquecidos FOR EACH ROW EXECUTE FUNCTION ml.mesma_pessoa_esquecer();

-- Nunca escrever ao número antigo: a saída do contato principal só pelo número dele (o novo).
CREATE OR REPLACE FUNCTION ml.mesma_pessoa_saida()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.direcao = 'saida' AND NEW.contato_id IS NOT NULL AND EXISTS (
       SELECT 1 FROM ml.mesma_pessoa_juncoes j
       WHERE j.numero_antigo_hmac = NEW.numero_hmac
         AND j.contato_id = NEW.contato_id) THEN
    RAISE EXCEPTION 'mesma_pessoa: a saída da pessoa juntada vai só pelo número principal (trava 133)';
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.mesma_pessoa_saida() IS 'Gatilho das mensagens: nenhuma saída da pessoa juntada vai ao número antigo, só ao principal (Q-169, DEC-448, trava 133).';
REVOKE ALL ON FUNCTION ml.mesma_pessoa_saida() FROM PUBLIC;
DROP TRIGGER IF EXISTS mesma_pessoa_saida ON ml.mensagens;
CREATE TRIGGER mesma_pessoa_saida BEFORE INSERT OR UPDATE OF numero_hmac, contato_id ON ml.mensagens
  FOR EACH ROW EXECUTE FUNCTION ml.mesma_pessoa_saida();
