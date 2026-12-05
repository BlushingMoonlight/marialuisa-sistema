-- 083_totais_do_painel.sql. O que é: os totais do painel de TV por empresa e por função (seção 7.12 do plano
-- `docs/planos/maria-funcionaria.md`, o lado da Maria do PR 18; DEC-268; trava 70): só números, nunca texto de conversa,
-- nome nem número de telefone. Quem usa: o workflow de leitura do painel, com o login (ADR 0009, item 6), que entra com
-- o painel; até lá, ninguém. O usuário próprio do painel (`ml_painel`) ganha a leitura se já existir; senão, a leitura
-- fica só com o dono. Pode rodar de novo: só `CREATE OR REPLACE` e `GRANT`.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- Os totais agora: por marca (o dia de hoje, os últimos 30 dias, as clínicas, o que espera o Jean, os pedidos de
-- orçamento) e por função (os passos e os contatos de hoje no diário de bordo). A marca de teste e a do Jean ficam de
-- fora: o painel é por empresa.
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
    WHERE x.criada_em >= now() - interval '30 days' AND NOT ml.caso_de_cliente(x.gatilho) GROUP BY 1, 2),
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
    -- Por função: os passos de hoje e os contatos diferentes (pelo apelido), contados no diário, sem somar grupos.
    'funcoes', COALESCE((SELECT jsonb_object_agg(f.papel, jsonb_build_object('passos', f.passos, 'contatos', f.contatos))
      FROM (SELECT g.papel, count(*) AS passos, count(DISTINCT g.apelido) AS contatos FROM ml.diario g
            WHERE g.em >= (SELECT d FROM hoje)::timestamp AT TIME ZONE 'America/Sao_Paulo'
              AND g.em < ((SELECT d FROM hoje) + 1)::timestamp AT TIME ZONE 'America/Sao_Paulo'
            GROUP BY g.papel) f), '{}'::jsonb));
$fn$;
COMMENT ON FUNCTION ml.totais_do_painel() IS 'O painel de TV (seção 7.12, DEC-268, trava 70): só os totais por empresa e por função; nunca texto, nome nem número de telefone. Lida pelo ml_painel, quando ele existir.';
REVOKE ALL ON FUNCTION ml.totais_do_painel() FROM PUBLIC;

-- O usuário do painel lê só esta função (trava 70); sem ele, nada a conceder.
DO $do$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ml_painel') THEN
    EXECUTE 'GRANT USAGE ON SCHEMA ml TO ml_painel';
    EXECUTE 'GRANT EXECUTE ON FUNCTION ml.totais_do_painel() TO ml_painel';
  END IF;
END
$do$;
