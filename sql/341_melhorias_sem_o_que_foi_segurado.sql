-- 341_melhorias_sem_o_que_foi_segurado.sql — O que o Jean ou uma proteção segurou de propósito não conta como resposta reprovada (DEC-601, trava 86).
-- Quem usa: o 85 (a ml.ver_melhorias, uma vez por dia) e o 31 (a ml.resumo_do_dia).
-- Pode rodar de novo: sim (CREATE OR REPLACE; o UPDATE só acha os pedidos ainda abertos).
-- O que é:
--   - ml.segurada_de_proposito: a lista única dos motivos de uma mensagem retida que não falam da escrita dela.
--   - recriadas, a ml.ver_melhorias (099) e a ml.resumo_do_dia (281), que deixam de contar esses motivos.
--   - fecha os pedidos de melhoria já abertos por esses motivos, sem comentário novo na Issue.
-- Apaga dado: não. Não solta, não segura e não manda nenhuma mensagem.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.segurada_de_proposito(p_motivo text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- segurada: a conversa que o Jean mandou segurar (trava 104); recado_preso: o recado dele que não conseguiu sair;
  -- data_velha: o texto esperou na fila até a data passar (trava 30); duvida_da_clinica: pode ser a mesma clínica de outro número.
  SELECT COALESCE(p_motivo, '') IN ('segurada', 'recado_preso', 'data_velha', 'duvida_da_clinica');
$fn$;
COMMENT ON FUNCTION ml.segurada_de_proposito(text) IS 'O motivo da mensagem retida que vem do Jean ou de uma proteção, e não da escrita dela: fica fora dos pedidos de melhoria e das seguradas do resumo do dia (DEC-601, trava 86).';
REVOKE ALL ON FUNCTION ml.segurada_de_proposito(text) FROM PUBLIC;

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
      -- nem o que o Jean ou uma proteção segurou de propósito, que não é defeito da escrita dela (DEC-601).
      AND NOT ml.segurada_de_proposito(mo)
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
COMMENT ON FUNCTION ml.ver_melhorias(timestamptz) IS 'Workflow 85, uma vez por dia (o teste passa a hora): com o geral.melhorias ligado, abre o pedido do sinal que se repetiu (a retida e a escalada 3 vezes em 7 dias na marca; o técnico aberto há um dia ou com 3 avisos), soma no aberto e fecha o que sumiu; devolve quantos abriu (DEC-291, trava 86). O que foi segurado de propósito não conta (DEC-601).';
REVOKE ALL ON FUNCTION ml.ver_melhorias(timestamptz) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.resumo_do_dia(p_dia date)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH dia AS (
    SELECT (p_dia::timestamp AT TIME ZONE 'America/Sao_Paulo') AS de,
           ((p_dia + 1)::timestamp AT TIME ZONE 'America/Sao_Paulo') AS ate),
  site AS (
    SELECT o.marca, o.evento, count(DISTINCT o.contato_id) AS n
    FROM ml.origens_do_contato o, dia d WHERE o.em >= d.de AND o.em < d.ate GROUP BY o.marca, o.evento),
  -- Cada pessoa conta uma vez no total, mesmo que tenha passado pela ficha e pelo formulário no mesmo dia.
  site_total AS (
    SELECT o.marca, count(DISTINCT o.contato_id) AS n
    FROM ml.origens_do_contato o, dia d WHERE o.em >= d.de AND o.em < d.ate GROUP BY o.marca),
  -- A empresa abordada pela primeira vez hoje: a primeira mensagem dela a esse contato saiu hoje.
  abordados AS (
    SELECT ml.marca_do_contato(m.contato_id) AS marca, count(DISTINCT m.contato_id) AS n
    FROM ml.mensagens m, dia d
    WHERE m.direcao = 'saida' AND m.estado = 'enviada' AND m.enviada_em >= d.de AND m.enviada_em < d.ate AND m.lote_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens a WHERE a.contato_id = m.contato_id AND a.direcao = 'saida'
                      AND a.estado = 'enviada' AND a.enviada_em < d.de)
    GROUP BY 1),
  retomadas AS (
    SELECT r.marca, count(*) AS n FROM ml.retomadas r, dia d WHERE r.criada_em >= d.de AND r.criada_em < d.ate
      AND NOT ml.caso_de_cliente(r.gatilho) AND r.gatilho NOT IN ('ficha.concluida', 'chat.iniciado') GROUP BY 1),  -- as boas-vindas e o chat não são retomada (DEC-276, DEC-284)
  -- Os casos das clínicas que pararam hoje pela resposta da RXSync (Q-163, DEC-441): só o número.
  parados_pelo_estado AS (
    SELECT r.marca, count(*) AS n FROM ml.retomadas r, dia d WHERE r.acabou_em >= d.de AND r.acabou_em < d.ate
      AND r.estado_rxsync IN ('ja_tem', 'ja_saiu', 'ja_pagou', 'ja_voltou') GROUP BY 1),
  -- As clínicas que só têm o número da assistente (DEC-531, DEC-532): o texto não saiu, e só a conta vai ao Jean.
  so_assistente AS (
    SELECT e.marca, count(*) AS n FROM ml.api_eventos e, dia d
    WHERE e.motivo = 'so_numero_da_assistente' AND e.trabalhado_em >= d.de AND e.trabalhado_em < d.ate GROUP BY 1),
  reunioes AS (
    SELECT ml.marca_do_contato(r.contato_id) AS marca, count(*) AS n
    FROM ml.reservas r, dia d WHERE r.criada_em >= d.de AND r.criada_em < d.ate AND r.estado IN ('esperando', 'confirmada')
    GROUP BY 1),
  -- As perguntas que esperam o Jean agora, de qualquer dia.
  perguntas AS (
    SELECT ml.marca_do_contato(e.contato_id) AS marca, count(*) AS n
    FROM ml.escaladas e WHERE e.tipo = 'pergunta' AND e.estado = 'esperando' GROUP BY 1),
  seguradas AS (
    SELECT ml.marca_do_contato(m.contato_id) AS marca, count(*) AS n
    FROM ml.mensagens m, dia d
    -- Só o que a conferência segurou: sem as partes que seguiram a primeira e sem a falha de envio.
    WHERE m.direcao = 'saida' AND m.estado = 'retida' AND m.contato_id IS NOT NULL AND m.criada_em >= d.de AND m.criada_em < d.ate
      AND COALESCE(m.motivo, '') NOT IN ('parte_retida', 'falha_no_envio', 'envio_incerto')
      -- nem o que o Jean ou uma proteção segurou de propósito (DEC-601).
      AND NOT ml.segurada_de_proposito(m.motivo)
    GROUP BY 1),
  pausadas AS (
    SELECT COALESCE(mi.marca, f.negocio, 'jean') AS marca, count(*) AS n
    FROM ml.missoes mi LEFT JOIN ml.frentes f ON f.id = mi.frente_id
    WHERE mi.estado = 'pausada'
      AND EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
                  WHERE k.missao_id = mi.id AND m.estado = 'na_fila')
    GROUP BY 1)
  SELECT jsonb_build_object(
    'dia', to_char(p_dia, 'YYYY-MM-DD'),
    'marcas', COALESCE((
      SELECT jsonb_agg(x.o ORDER BY x.ordem, x.o->>'marca') FROM (
        SELECT CASE mc.marca WHEN 'rxsync' THEN 1 WHEN 'avx' THEN 2 ELSE 3 END AS ordem,
          jsonb_build_object(
            'marca', mc.marca,
            'site', COALESCE((SELECT jsonb_object_agg(s.evento, s.n) FROM site s WHERE s.marca = mc.marca), '{}'::jsonb),
            'site_total', COALESCE((SELECT n FROM site_total WHERE marca = mc.marca), 0),
            'abordados', COALESCE((SELECT n FROM abordados WHERE marca = mc.marca), 0),
            'retomadas', COALESCE((SELECT n FROM retomadas WHERE marca = mc.marca), 0),
            'parados_pelo_estado', COALESCE((SELECT n FROM parados_pelo_estado WHERE marca = mc.marca), 0),
            'so_assistente', COALESCE((SELECT n FROM so_assistente WHERE marca = mc.marca), 0),
            'reunioes', COALESCE((SELECT n FROM reunioes WHERE marca = mc.marca), 0),
            'perguntas', COALESCE((SELECT n FROM perguntas WHERE marca = mc.marca), 0),
            'seguradas', COALESCE((SELECT n FROM seguradas WHERE marca = mc.marca), 0),
            'pausadas', COALESCE((SELECT n FROM pausadas WHERE marca = mc.marca), 0)) AS o
        FROM ml.marcas mc) x), '[]'::jsonb),
    -- As frentes da empresa que andaram hoje: alguma mensagem saiu numa missão dela (o relatório do 78 continua).
    'frentes', (SELECT count(DISTINCT mi.frente_id) FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
                JOIN ml.missoes mi ON mi.id = k.missao_id, dia d
                WHERE mi.frente_id IS NOT NULL AND m.direcao = 'saida' AND m.estado = 'enviada'
                  AND m.enviada_em >= d.de AND m.enviada_em < d.ate));
$fn$;
COMMENT ON FUNCTION ml.resumo_do_dia(date) IS 'O resumo do dia (seção 7.10, DEC-262): por marca, só números (o site e onde, as abordadas, as retomadas, os casos das clínicas parados pela resposta da RXSync (DEC-441), as reuniões, as perguntas que esperam o Jean, as seguradas, as pausadas com mensagem esperando) e as frentes que andaram; nunca texto de conversa. As boas-vindas e o chat não contam como retomada (DEC-276, DEC-284). As seguradas são só as que a conferência reprovou (DEC-601).';
REVOKE ALL ON FUNCTION ml.resumo_do_dia(date) FROM PUBLIC;

-- Os pedidos que nasceram do diagnóstico errado: fechados, sem comentar a contagem.
UPDATE ml.melhorias SET estado = 'fechada', comentar = false
WHERE sinal = 'retida' AND estado <> 'fechada' AND ml.segurada_de_proposito(assunto);
