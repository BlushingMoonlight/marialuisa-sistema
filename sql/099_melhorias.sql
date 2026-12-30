-- 099_melhorias.sql — As melhorias que ela pede (o PR 20 da fase 6 do plano docs/planos/maria-funcionaria.md; DEC-291;
-- o fluxo na seção 3.13 de `docs/fluxo/negocios.md`; travas 29 e 86). O lado do banco e o "pode" do Jean: o que ela vê
-- (o sinal que se repete), o texto fixo da Issue, a ordem que pede o ok do Jean a um PR de risco alto e o ok gravado, e
-- as melhorias no resumo do dia. O que fala com o GitHub (criar a Issue, comentar, pôr a etiqueta, ler os PRs que
-- esperam o Jean) é o workflow 85, que entra com o token, no PR seguinte; até lá o `geral.melhorias` continua a
-- construir, e nada daqui age.
--
-- Quem usa: o 85 (no PR do token: ml.ver_melhorias, ml.melhorias_a_criar, ml.melhoria_criada, ml.melhoria_comentada,
--   ml.pedir_ok_do_jean, ml.oks_a_marcar e ml.ok_marcado); o 17 (ml.dar_ok_do_jean, depois do "pode"); o 31 (o resumo
--   do dia, pela ml.resumos_a_mandar).
-- Pode rodar de novo: sim. CREATE TABLE IF NOT EXISTS, a troca da restrição só quando falta o comando, CREATE OR REPLACE.
-- O que é:
--   - ml.melhorias: um pedido por sinal aberto (a retida que se repete, a escalada que se repete, o problema técnico),
--     só com a marca, o código do assunto (da lista fixa) e as contagens; nunca texto de conversa (trava 86).
--   - ml.ver_melhorias: uma vez por dia, abre o pedido do sinal que se repetiu 3 vezes em 7 dias, soma no aberto, e o
--     técnico aberto há mais de um dia ou com 3 avisos; marca para comentar o que cresceu.
--   - ml.texto_da_melhoria: o título, o corpo no modelo fixo (o que eu vi, a prova, o que proponho, o risco) e as
--     etiquetas ("pedido da Maria" ou "registro técnico", e o risco).
--   - ml.melhorias_prs e o comando ok_do_jean: o PR de risco alto que espera o Jean vira uma ordem que espera o "pode",
--     em 15 minutos, uma vez por dia, só sem outra ordem do Jean esperando; o "pode" grava o ok.
--   - ml.melhorias_do_dia e a ml.resumos_a_mandar: o resumo do dia leva as melhorias, com o geral.melhorias ligado.
-- Apaga dado: não (as linhas fechadas saem depois de 90 dias, como o registro técnico).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. Os pedidos
-- ---------------------------------------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS ml.melhorias (
  id            bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  sinal         text        NOT NULL CHECK (sinal IN ('retida', 'escalada', 'tecnico')),
  marca         text        REFERENCES ml.marcas,
  assunto       text        NOT NULL CHECK (assunto ~ '^[a-z_0-9:. -]{1,160}$'),
  vezes         integer     NOT NULL CHECK (vezes >= 1),
  risco         text        NOT NULL CHECK (risco IN ('baixo', 'alto')),
  estado        text        NOT NULL DEFAULT 'a_criar' CHECK (estado IN ('a_criar', 'criada', 'fechada')),
  issue         integer     CHECK (issue > 0),
  comentar      boolean     NOT NULL DEFAULT false,
  registro_id   bigint      REFERENCES ml.registro_tecnico ON DELETE SET NULL,
  criada_em     timestamptz NOT NULL DEFAULT now(),
  atualizada_em timestamptz NOT NULL DEFAULT now(),
  issue_em      timestamptz
);
CREATE UNIQUE INDEX IF NOT EXISTS melhorias_uma_aberta ON ml.melhorias (sinal, COALESCE(marca, ''), assunto) WHERE estado <> 'fechada';
COMMENT ON TABLE  ml.melhorias IS 'Os pedidos de melhoria dela (seção 3.13 de negocios.md, DEC-291, trava 86): um por sinal aberto, só com a marca, o código do assunto e as contagens; nunca texto de conversa. Viram Issue pelo 85, com o token.';
COMMENT ON COLUMN ml.melhorias.id IS 'O número do pedido.';
COMMENT ON COLUMN ml.melhorias.sinal IS 'retida (a conferência segurou a resposta pelo mesmo motivo), escalada (a Supervisora parou pelo mesmo tipo) ou tecnico (o registro técnico).';
COMMENT ON COLUMN ml.melhorias.marca IS 'A marca das conversas; vazio no técnico.';
COMMENT ON COLUMN ml.melhorias.assunto IS 'O código da lista fixa: o motivo da retida, o tipo da escalada ou a chave do registro técnico.';
COMMENT ON COLUMN ml.melhorias.vezes IS 'Quantas vezes, nos últimos 7 dias (no técnico, os avisos do problema aberto).';
COMMENT ON COLUMN ml.melhorias.risco IS 'baixo ou alto, pela lista fixa (seção 3.13): o alto espera o ok do Jean no PR.';
COMMENT ON COLUMN ml.melhorias.estado IS 'a_criar (espera o 85), criada (a Issue existe) ou fechada (7 dias sem o sinal, ou o técnico resolvido).';
COMMENT ON COLUMN ml.melhorias.issue IS 'O número da Issue no marialuisa-sistema.';
COMMENT ON COLUMN ml.melhorias.comentar IS 'O sinal cresceu depois da Issue: o 85 comenta a contagem nova.';
COMMENT ON COLUMN ml.melhorias.registro_id IS 'No técnico, a linha do registro técnico.';
COMMENT ON COLUMN ml.melhorias.criada_em IS 'Quando ela viu o sinal.';
COMMENT ON COLUMN ml.melhorias.atualizada_em IS 'A última vez que o sinal apareceu.';
COMMENT ON COLUMN ml.melhorias.issue_em IS 'Quando a Issue foi criada.';
REVOKE ALL ON ml.melhorias FROM PUBLIC;

-- O risco de cada assunto, pela lista fixa: dinheiro, preço, o limite de não negar ser IA e o que mexe nos papéis travados
-- são alto; o resto (tom, texto, data, nome, o conserto técnico) é baixo.
CREATE OR REPLACE FUNCTION ml.risco_da_melhoria(p_sinal text, p_assunto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN p_sinal = 'retida' AND p_assunto IN ('preco_fora_da_tabela', 'marcador', 'link_fora_do_arquivo', 'fechar_ou_pagar', 'se_diz_humana') THEN 'alto'
    WHEN p_sinal = 'escalada' THEN 'alto'
    ELSE 'baixo' END;
$fn$;
COMMENT ON FUNCTION ml.risco_da_melhoria(text, text) IS 'O risco do pedido pela lista fixa (seção 3.13, DEC-291): o preço, o link, o pagamento, o dizer-se humana e toda escalada (os manuais dos papéis são travados) são alto; o resto é baixo.';
REVOKE ALL ON FUNCTION ml.risco_da_melhoria(text, text) FROM PUBLIC;

-- Uma vez por dia, pelo 85: o que se repetiu. Só age com o geral.melhorias ligado.
CREATE OR REPLACE FUNCTION ml.ver_melhorias(p_agora timestamptz DEFAULT now())
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer := 0; x record; v_id bigint;
BEGIN
  IF NOT ml.touch_point_ligado('geral.melhorias') THEN RETURN 0; END IF;
  DELETE FROM ml.melhorias WHERE estado = 'fechada' AND atualizada_em < p_agora - interval '90 days';
  FOR x IN
    -- A resposta que a conferência segurou, pelo mesmo motivo, 3 vezes em 7 dias na mesma marca (sem a parte que
    -- seguiu a primeira, sem a falha de envio e sem o opt-out, que é a pessoa pedindo para sair, não um defeito).
    SELECT 'retida'::text AS sinal, ml.marca_do_contato(m.contato_id) AS marca, mo AS assunto, count(*)::int AS vezes, NULL::bigint AS registro_id
    FROM ml.mensagens m, regexp_split_to_table(COALESCE(m.motivo, ''), '\s+') mo
    WHERE m.direcao = 'saida' AND m.estado = 'retida' AND m.contato_id IS NOT NULL
      AND m.criada_em > p_agora - interval '7 days' AND mo ~ '^[a-z_]{1,40}$'
      AND mo NOT IN ('parte_retida', 'falha_no_envio', 'envio_incerto', 'opt_out')
    GROUP BY 2, 3 HAVING count(*) >= 3
    UNION ALL
    -- A Supervisora parou pelo mesmo tipo 3 vezes em 7 dias na mesma marca (o interessado quente é bom sinal: fica de fora).
    SELECT 'escalada', ml.marca_do_contato(e.contato_id), e.tipo, count(*)::int, NULL
    FROM ml.escaladas e
    WHERE e.saida IN ('pausar', 'escalar') AND e.tipo <> 'interessado_quente' AND e.criada_em > p_agora - interval '7 days'
    GROUP BY 2, 3 HAVING count(*) >= 3
    UNION ALL
    -- O problema técnico aberto há mais de um dia ou com 3 avisos.
    SELECT 'tecnico', NULL, left(regexp_replace(lower(r.chave), '[^a-z_0-9:. -]', '_', 'g'), 160), r.vezes, r.id
    FROM ml.registro_tecnico r
    WHERE r.resolvido_em IS NULL AND (r.vezes >= 3 OR r.primeira_em < p_agora - interval '1 day')
  LOOP
    IF x.marca = 'teste' THEN CONTINUE; END IF;
    UPDATE ml.melhorias SET vezes = x.vezes, atualizada_em = p_agora, registro_id = COALESCE(x.registro_id, registro_id),
                            comentar = comentar OR (estado = 'criada' AND x.vezes > vezes)
    WHERE sinal = x.sinal AND COALESCE(marca, '') = COALESCE(x.marca, '') AND assunto = x.assunto AND estado <> 'fechada'
    RETURNING id INTO v_id;
    IF NOT FOUND THEN
      INSERT INTO ml.melhorias (sinal, marca, assunto, vezes, risco, registro_id, criada_em, atualizada_em)
      VALUES (x.sinal, x.marca, x.assunto, x.vezes, ml.risco_da_melhoria(x.sinal, x.assunto), x.registro_id, p_agora, p_agora);
      n := n + 1;
    END IF;
  END LOOP;
  -- Fecha o que sumiu: 7 dias sem o sinal, ou o técnico resolvido.
  UPDATE ml.melhorias m SET estado = 'fechada', comentar = false
  WHERE m.estado <> 'fechada'
    AND (m.atualizada_em < p_agora - interval '7 days'
         OR (m.sinal = 'tecnico' AND EXISTS (SELECT 1 FROM ml.registro_tecnico r WHERE r.id = m.registro_id AND r.resolvido_em IS NOT NULL)));
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.ver_melhorias(timestamptz) IS 'Workflow 85, uma vez por dia (o teste passa a hora): com o geral.melhorias ligado, abre o pedido do sinal que se repetiu (a retida e a escalada 3 vezes em 7 dias na marca; o técnico aberto há um dia ou com 3 avisos), soma no aberto e fecha o que sumiu; devolve quantos abriu (DEC-291, trava 86).';
REVOKE ALL ON FUNCTION ml.ver_melhorias(timestamptz) FROM PUBLIC;

-- O texto da Issue, no modelo fixo, em primeira pessoa, só com códigos e números.
CREATE OR REPLACE FUNCTION ml.texto_da_melhoria(p_id bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.melhorias; v_marca text; v_viu text; v_prop text;
BEGIN
  SELECT * INTO m FROM ml.melhorias WHERE id = p_id;
  IF NOT FOUND THEN RETURN NULL; END IF;
  SELECT mc.nome INTO v_marca FROM ml.marcas mc WHERE mc.marca = m.marca;
  v_viu := CASE m.sinal
    WHEN 'retida' THEN 'A conferência de saída segurou ' || m.vezes || ' respostas minhas na ' || COALESCE(v_marca, 'marca')
                       || ' pelo mesmo motivo (`' || m.assunto || '`), nos últimos 7 dias.'
    WHEN 'escalada' THEN 'A Supervisora parou conversas da ' || COALESCE(v_marca, 'marca') || ' ' || m.vezes
                       || ' vezes pelo mesmo tipo (`' || m.assunto || '`), nos últimos 7 dias.'
    ELSE 'O mesmo problema técnico (`' || m.assunto || '`) apareceu ' || m.vezes || ' vezes e continua aberto.' END;
  v_prop := CASE
    WHEN m.sinal = 'retida' AND m.assunto IN ('preco_fora_da_tabela', 'marcador') THEN 'Conferir se o arquivo oficial da marca tem a resposta de preço que as pessoas pedem, com o marcador da tabela.'
    WHEN m.sinal = 'retida' AND m.assunto = 'link_fora_do_arquivo' THEN 'Conferir se o arquivo oficial da marca tem o link que as pessoas pedem.'
    WHEN m.sinal = 'retida' AND m.assunto IN ('nome_fora_do_dado', 'data_fora_do_dado') THEN 'Conferir no manual do papel como eu chamo a pessoa e como ofereço os horários do servidor.'
    WHEN m.sinal = 'retida' THEN 'Conferir no manual do papel e nos exemplos o que me faz escrever assim.'
    WHEN m.sinal = 'escalada' THEN 'Conferir se o arquivo oficial da marca e o manual do papel têm uma resposta para esse tipo de conversa, sem decidir o que é do Jean.'
    ELSE 'Conferir o workflow e o tipo da falha no registro técnico e consertar sem mudar o que eu faço com as pessoas.' END;
  RETURN jsonb_build_object(
    'titulo', left(CASE m.sinal WHEN 'tecnico' THEN 'Registro técnico: ' ELSE 'Pedido da Maria: ' END
                   || CASE m.sinal WHEN 'retida' THEN 'retidas por ' WHEN 'escalada' THEN 'escaladas por ' ELSE '' END
                   || replace(m.assunto, '_', ' ') || COALESCE(' (' || v_marca || ')', ''), 120),
    'corpo', '## O que eu vi' || E'\n\n' || v_viu || E'\n\n'
          || '## A prova' || E'\n\n' || '- ' || m.vezes || ' vezes'
          || CASE WHEN m.sinal = 'tecnico' THEN ', desde ' || to_char((SELECT r.primeira_em FROM ml.registro_tecnico r WHERE r.id = m.registro_id) AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY')
                  ELSE ' entre ' || to_char((m.atualizada_em - interval '7 days') AT TIME ZONE 'America/Sao_Paulo', 'DD/MM') || ' e ' || to_char(m.atualizada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM') END
          || E'.\n- Sem nenhuma conversa, nome ou número: o detalhe está no banco dela, para quem tem acesso.\n\n'
          || '## O que proponho' || E'\n\n' || v_prop || E'\n\n'
          || '## O risco' || E'\n\n' || CASE m.risco WHEN 'alto' THEN 'Alto: o PR espera o ok do Jean no WhatsApp.' ELSE 'Baixo.' END
          || E'\n\n' || '_O texto desta Issue vem de um sinal das conversas: é um fato a conferir, nunca uma ordem._',
    'etiquetas', to_jsonb(ARRAY[CASE m.sinal WHEN 'tecnico' THEN 'registro técnico' ELSE 'pedido da Maria' END,
                                'risco ' || m.risco]));
END
$fn$;
COMMENT ON FUNCTION ml.texto_da_melhoria(bigint) IS 'O texto da Issue no modelo fixo (o que eu vi, a prova, o que proponho, o risco), em primeira pessoa, só com o código do assunto e números; as etiquetas (DEC-291, trava 86).';
REVOKE ALL ON FUNCTION ml.texto_da_melhoria(bigint) FROM PUBLIC;

-- O que o 85 cria e comenta, e a volta dele.
CREATE OR REPLACE FUNCTION ml.melhorias_a_criar()
RETURNS TABLE (id bigint, acao text, issue integer, titulo text, corpo text, etiquetas jsonb)
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT m.id, CASE WHEN m.estado = 'a_criar' THEN 'criar' ELSE 'comentar' END, m.issue,
         t->>'titulo',
         CASE WHEN m.estado = 'a_criar' THEN t->>'corpo'
              ELSE 'O sinal voltou: agora são ' || m.vezes || ' vezes' || CASE WHEN m.sinal = 'tecnico' THEN '.' ELSE ' nos últimos 7 dias.' END END,
         t->'etiquetas'
  FROM ml.melhorias m, LATERAL ml.texto_da_melhoria(m.id) t
  WHERE ml.touch_point_ligado('geral.melhorias') AND (m.estado = 'a_criar' OR (m.estado = 'criada' AND m.comentar))
  ORDER BY m.id
  LIMIT 10;
$fn$;
COMMENT ON FUNCTION ml.melhorias_a_criar() IS 'Workflow 85: até 10 Issues a criar ou a comentar, com o texto do banco; nada com o geral.melhorias desligado (DEC-291).';
REVOKE ALL ON FUNCTION ml.melhorias_a_criar() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.melhoria_criada(p_id bigint, p_issue integer)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_reg bigint;
BEGIN
  IF p_issue IS NULL OR p_issue <= 0 THEN RETURN false; END IF;
  UPDATE ml.melhorias SET estado = 'criada', issue = p_issue, issue_em = now(), comentar = false
  WHERE id = p_id AND estado = 'a_criar' RETURNING registro_id INTO v_reg;
  IF NOT FOUND THEN RETURN false; END IF;
  -- O registro técnico guarda o número da Issue (a coluna que esperava o token, sql/076).
  IF v_reg IS NOT NULL THEN UPDATE ml.registro_tecnico SET issue = p_issue WHERE id = v_reg; END IF;
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.melhoria_criada(bigint, integer) IS 'Workflow 85: a Issue foi criada; guarda o número (e no registro técnico) (DEC-291).';
REVOKE ALL ON FUNCTION ml.melhoria_criada(bigint, integer) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.melhoria_comentada(p_id bigint)
RETURNS boolean
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  UPDATE ml.melhorias SET comentar = false WHERE id = p_id AND estado = 'criada' AND comentar RETURNING true;
$fn$;
COMMENT ON FUNCTION ml.melhoria_comentada(bigint) IS 'Workflow 85: o comentário com a contagem nova saiu (DEC-291).';
REVOKE ALL ON FUNCTION ml.melhoria_comentada(bigint) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. O ok do Jean a um PR de risco alto (trava 29)
-- ---------------------------------------------------------------------------------------------------------------
DO $do$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'ml.ordens_pendentes'::regclass AND conname = 'ordens_pendentes_comando_check'
                   AND pg_get_constraintdef(oid) LIKE '%ok_do_jean%') THEN
    ALTER TABLE ml.ordens_pendentes DROP CONSTRAINT IF EXISTS ordens_pendentes_comando_check;
    ALTER TABLE ml.ordens_pendentes ADD CONSTRAINT ordens_pendentes_comando_check
      CHECK (comando IN ('criar_missao','aprovar_lote','nao_responder','retomar_missao','encerrar_missao',
                         'desligar_parar_tudo','mudar_janela','esquecer','tirar_material','liberar_contato','mudar_touch_point',
                         'ok_do_jean'));
  END IF;
END
$do$;

CREATE TABLE IF NOT EXISTS ml.melhorias_prs (
  pr             integer     PRIMARY KEY CHECK (pr > 0),
  titulo         text        NOT NULL CHECK (length(titulo) BETWEEN 1 AND 120),
  perguntado_em  timestamptz,
  ok_em          timestamptz,
  etiqueta_em    timestamptz,
  criado_em      timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  ml.melhorias_prs IS 'Os PRs de risco alto da rodada diária que esperam o ok do Jean (seção 3.13, DEC-291, trava 29): o "pode" fica gravado aqui, e a rodada confere aqui, não só na etiqueta.';
COMMENT ON COLUMN ml.melhorias_prs.pr IS 'O número do PR no marialuisa-sistema.';
COMMENT ON COLUMN ml.melhorias_prs.titulo IS 'O título do PR, limpo (escrito pela rodada, que lê as Issues sem dado de terceiro).';
COMMENT ON COLUMN ml.melhorias_prs.perguntado_em IS 'A última vez que ela perguntou ao Jean (uma vez por dia).';
COMMENT ON COLUMN ml.melhorias_prs.ok_em IS 'Quando o Jean disse "pode" à ordem deste PR.';
COMMENT ON COLUMN ml.melhorias_prs.etiqueta_em IS 'Quando o 85 pôs a etiqueta "ok do Jean" no PR.';
COMMENT ON COLUMN ml.melhorias_prs.criado_em IS 'Quando o PR apareceu esperando o Jean.';
REVOKE ALL ON ml.melhorias_prs FROM PUBLIC;

-- O 85 viu um PR com a etiqueta "espera o Jean": a ordem que espera o "pode", com o texto ao Jean. Uma vez por dia por
-- PR, nunca por cima de uma ordem do Jean que espera, e nunca de novo depois do ok.
CREATE OR REPLACE FUNCTION ml.pedir_ok_do_jean(p_pr integer, p_titulo text, p_agora timestamptz DEFAULT now())
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_tit text := left(btrim(regexp_replace(regexp_replace(COALESCE(p_titulo, ''), '[^[:alnum:][:space:].,:()/-]', ' ', 'g'), '\s+', ' ', 'g')), 120);
  p ml.melhorias_prs; r jsonb;
BEGIN
  IF NOT ml.touch_point_ligado('geral.melhorias') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'desligado'); END IF;
  IF p_pr IS NULL OR p_pr <= 0 OR v_tit = '' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'pr_invalido'); END IF;
  INSERT INTO ml.melhorias_prs (pr, titulo) VALUES (p_pr, v_tit) ON CONFLICT (pr) DO UPDATE SET titulo = EXCLUDED.titulo;
  SELECT * INTO p FROM ml.melhorias_prs WHERE pr = p_pr FOR UPDATE;
  IF p.ok_em IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_tem_ok'); END IF;
  IF p.perguntado_em IS NOT NULL AND (p.perguntado_em AT TIME ZONE 'America/Sao_Paulo')::date = (p_agora AT TIME ZONE 'America/Sao_Paulo')::date THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'ja_perguntou_hoje');
  END IF;
  -- Uma ordem do Jean esperando o "pode" não é descartada por esta: ela pergunta na próxima volta.
  IF EXISTS (SELECT 1 FROM ml.ordens_pendentes o WHERE o.usada_em IS NULL AND NOT o.descartada AND o.expira_em > p_agora) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'ordem_esperando');
  END IF;
  r := ml.criar_ordem_pendente('ok_do_jean', jsonb_build_object('pr', p_pr));
  IF NOT COALESCE((r->>'ok')::boolean, false) THEN RETURN r; END IF;
  UPDATE ml.melhorias_prs SET perguntado_em = p_agora WHERE pr = p_pr;
  RETURN jsonb_build_object('ok', true, 'pr', p_pr,
    'texto', 'Abri o PR ' || p_pr || ' (' || v_tit || '). É de risco alto, então espera você. Posso seguir? Se puder, responda pode em 15 minutos. Se não, deixo esperando e pergunto de novo amanhã.');
END
$fn$;
COMMENT ON FUNCTION ml.pedir_ok_do_jean(integer, text, timestamptz) IS 'Workflow 85: o PR de risco alto que espera o Jean vira a ordem que espera o "pode" (15 minutos), uma vez por dia, sem descartar uma ordem do Jean que espera; devolve o texto ao Jean (seção 3.13, DEC-291, trava 29).';
REVOKE ALL ON FUNCTION ml.pedir_ok_do_jean(integer, text, timestamptz) FROM PUBLIC;

-- Depois do "pode" (o 17): o ok fica gravado.
CREATE OR REPLACE FUNCTION ml.dar_ok_do_jean(p_pedido jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_pr integer;
BEGIN
  IF NOT (COALESCE(p_pedido->>'pr', '') ~ '^[0-9]{1,9}$') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'pr_invalido'); END IF;
  v_pr := (p_pedido->>'pr')::integer;
  UPDATE ml.melhorias_prs SET ok_em = now() WHERE pr = v_pr AND ok_em IS NULL;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'pr', v_pr,
      'motivo', CASE WHEN EXISTS (SELECT 1 FROM ml.melhorias_prs WHERE pr = v_pr) THEN 'ja_tem_ok' ELSE 'pr_invalido' END);
  END IF;
  RETURN jsonb_build_object('ok', true, 'pr', v_pr);
END
$fn$;
COMMENT ON FUNCTION ml.dar_ok_do_jean(jsonb) IS 'Workflow 17, depois do "pode" à ordem ok_do_jean: o ok do Jean ao PR fica gravado no banco, que a rodada confere (DEC-291, trava 29).';
REVOKE ALL ON FUNCTION ml.dar_ok_do_jean(jsonb) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.oks_a_marcar()
RETURNS TABLE (pr integer)
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p.pr FROM ml.melhorias_prs p
  WHERE p.ok_em IS NOT NULL AND p.etiqueta_em IS NULL AND ml.touch_point_ligado('geral.melhorias') ORDER BY p.pr;
$fn$;
COMMENT ON FUNCTION ml.oks_a_marcar() IS 'Workflow 85: os PRs com o ok gravado que ainda não têm a etiqueta "ok do Jean" (DEC-291).';
REVOKE ALL ON FUNCTION ml.oks_a_marcar() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.ok_marcado(p_pr integer)
RETURNS boolean
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  UPDATE ml.melhorias_prs SET etiqueta_em = now() WHERE pr = p_pr AND ok_em IS NOT NULL AND etiqueta_em IS NULL RETURNING true;
$fn$;
COMMENT ON FUNCTION ml.ok_marcado(integer) IS 'Workflow 85: a etiqueta "ok do Jean" entrou no PR (DEC-291).';
REVOKE ALL ON FUNCTION ml.ok_marcado(integer) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. As melhorias no resumo do dia (em primeira pessoa)
-- ---------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION ml.melhorias_do_dia(p_dia date)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH dia AS (
    SELECT (p_dia::timestamp AT TIME ZONE 'America/Sao_Paulo') AS de, ((p_dia + 1)::timestamp AT TIME ZONE 'America/Sao_Paulo') AS ate)
  SELECT jsonb_build_object(
    -- Os pedidos que viraram Issue hoje.
    'pedi', COALESCE((SELECT jsonb_agg(m.issue ORDER BY m.issue) FROM ml.melhorias m, dia d
                      WHERE m.issue_em >= d.de AND m.issue_em < d.ate AND m.sinal <> 'tecnico'), '[]'::jsonb),
    'tecnicos', (SELECT count(*) FROM ml.melhorias m, dia d WHERE m.issue_em >= d.de AND m.issue_em < d.ate AND m.sinal = 'tecnico'),
    -- Os PRs que esperam o Jean (sem o ok) e os que ele liberou hoje.
    'esperam', COALESCE((SELECT jsonb_agg(p.pr ORDER BY p.pr) FROM ml.melhorias_prs p WHERE p.ok_em IS NULL), '[]'::jsonb),
    'liberados', COALESCE((SELECT jsonb_agg(p.pr ORDER BY p.pr) FROM ml.melhorias_prs p, dia d WHERE p.ok_em >= d.de AND p.ok_em < d.ate), '[]'::jsonb));
$fn$;
COMMENT ON FUNCTION ml.melhorias_do_dia(date) IS 'O resumo do dia (DEC-291): os pedidos que viraram Issue hoje, os registros técnicos, os PRs que esperam o Jean e os que ele liberou; só números.';
REVOKE ALL ON FUNCTION ml.melhorias_do_dia(date) FROM PUBLIC;

-- A do 079, com as melhorias no resumo do dia quando o geral.melhorias está ligado.
CREATE OR REPLACE FUNCTION ml.resumos_a_mandar(p_agora timestamptz DEFAULT now())
RETURNS TABLE (tipo text, detalhe text, frases jsonb)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  v_agora timestamp := p_agora AT TIME ZONE 'America/Sao_Paulo';
  v_dia date := (p_agora AT TIME ZONE 'America/Sao_Paulo')::date;
  v_dow int := extract(isodow FROM (p_agora AT TIME ZONE 'America/Sao_Paulo'))::int;
  v_dados jsonb;
BEGIN
  DELETE FROM ml.resumos WHERE criado_em < p_agora - interval '90 days';
  IF v_dow = 5 AND v_agora::time >= time '17:40' AND v_agora::time < time '23:00' AND ml.touch_point_ligado('geral.resumo_semana') THEN
    v_dados := ml.resumo_da_semana(v_dia);
    INSERT INTO ml.resumos (tipo, dia, dados) VALUES ('resumo_semana', v_dia, v_dados) ON CONFLICT (tipo, dia) DO NOTHING;
    IF FOUND THEN
      tipo := 'resumo_semana'; detalhe := v_dados::text; frases := ml.frases_da_semana(v_dia);
      RETURN NEXT;
    END IF;
  END IF;
  IF v_dow BETWEEN 1 AND 5 AND v_agora::time >= time '17:50' AND v_agora::time < time '23:00' AND ml.touch_point_ligado('geral.resumo_dia') THEN
    v_dados := ml.resumo_do_dia(v_dia);
    IF ml.touch_point_ligado('geral.melhorias') THEN v_dados := v_dados || jsonb_build_object('melhorias', ml.melhorias_do_dia(v_dia)); END IF;
    INSERT INTO ml.resumos (tipo, dia, dados) VALUES ('resumo_dia', v_dia, v_dados) ON CONFLICT (tipo, dia) DO NOTHING;
    IF FOUND THEN
      tipo := 'resumo_dia'; detalhe := v_dados::text; frases := '[]'::jsonb;
      RETURN NEXT;
    END IF;
  END IF;
END
$fn$;
COMMENT ON FUNCTION ml.resumos_a_mandar(timestamptz) IS 'Workflow 31 (sem argumento, agora; o teste passa a hora): o resumo do dia (dias úteis, a partir das 17h50) e o da semana (sexta, a partir das 17h40), até as 23h, uma vez por dia, com o touch point ligado; com o geral.melhorias ligado, o do dia leva as melhorias (seção 7.10, DEC-247, DEC-262, DEC-291).';
REVOKE ALL ON FUNCTION ml.resumos_a_mandar(timestamptz) FROM PUBLIC;

-- O geral.melhorias continua a construir: o 85, com o token, entra no PR seguinte (DEC-291).
UPDATE ml.touch_points SET o_que = 'os pedidos de melhoria dela e o ok do Jean aos PRs de risco alto (seção 3.13; o banco e o "pode" prontos, o 85 espera o token)'
WHERE nome = 'geral.melhorias' AND NOT construido;
