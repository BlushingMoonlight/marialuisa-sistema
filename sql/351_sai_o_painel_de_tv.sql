-- 351_sai_o_painel_de_tv.sql. O que é: o painel de TV sai do banco (DEC-613, ordem do Jean de 28/12/2026; travas 70, 87 e 94).
--   1. Saem a porta da TV (a ml.painel_pedido) e a entrada dela: o código, o aparelho e a sessão, com as 3 tabelas.
--   2. A leitura que o resumo pelo WhatsApp do Jean também usa fica, só com o que ele mostra: a ml.painel_numeros e a ml.totais_do_painel.
--   3. Saem as funções que só a cena da TV usava, e o touch point geral.painel, com o registro dele.
--   4. O usuário ml_painel fica sem permissão nenhuma. Quem o apaga é o Jean (DROP ROLE), porque o ml_n8n não cria nem apaga usuário.
-- Quem usa: o 17 (o resumo pelo WhatsApp, a ml.painel_whatsapp). O 84 sai na mesma publicação.
-- Pode rodar de novo: sim. Apaga dado: sim, só da TV (os códigos, os aparelhos e as sessões, e o touch point), por ordem do Jean.
-- Sai de propósito: painel_numeros — os passos, a cena, as séries e o funil, que só a TV mostrava.
-- Sai de propósito: totais_do_painel — as funções, as retomadas, as clínicas e os pedidos, que só a TV mostrava.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A porta e a entrada da TV ----------
DROP FUNCTION IF EXISTS ml.painel_pedido(text, text);
DROP FUNCTION IF EXISTS ml.painel_abrir(bigint);
DROP FUNCTION IF EXISTS ml.painel_sortear();
DROP FUNCTION IF EXISTS ml.painel_sha(text);
DROP TABLE IF EXISTS ml.painel_sessoes;
DROP TABLE IF EXISTS ml.painel_codigos;
DROP TABLE IF EXISTS ml.painel_aparelhos;

-- ---------- 2. A leitura do resumo pelo WhatsApp ----------
-- Só números por negócio; nunca texto, nome nem telefone (trava 70).
CREATE OR REPLACE FUNCTION ml.totais_do_painel()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH hoje AS (SELECT (now() AT TIME ZONE 'America/Sao_Paulo')::date AS d),
  r AS (SELECT ml.resumo_do_dia((SELECT d FROM hoje)) AS j),
  -- Cada entrada, cada pessoa uma vez.
  leads AS (SELECT x.marca, sum(x.n) AS n
            FROM (SELECT o.marca, o.evento, count(DISTINCT o.contato_id) AS n FROM ml.origens_do_contato o
                  WHERE o.em >= now() - interval '30 days' GROUP BY o.marca, o.evento) x GROUP BY x.marca),
  reunioes AS (SELECT ml.marca_do_contato(v.contato_id) AS marca, count(*) AS n FROM ml.reservas v
               WHERE v.estado = 'confirmada' AND v.inicio >= now() AND v.inicio < now() + interval '7 days' GROUP BY 1),
  escaladas AS (SELECT ml.marca_do_contato(e.contato_id) AS marca, count(*) AS n FROM ml.escaladas e WHERE e.estado = 'esperando' GROUP BY 1)
  SELECT jsonb_build_object(
    'em', to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI'),
    'marcas', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'marca', mc.marca,
        'abordados_hoje', COALESCE((SELECT (h->>'abordados')::int FROM jsonb_array_elements((SELECT j FROM r)->'marcas') h WHERE h->>'marca' = mc.marca), 0),
        'leads_30_dias', COALESCE((SELECT l.n FROM leads l WHERE l.marca = mc.marca), 0),
        'reunioes_proximos_7_dias', COALESCE((SELECT v.n FROM reunioes v WHERE v.marca = mc.marca), 0),
        'esperam_o_jean', COALESCE((SELECT e.n FROM escaladas e WHERE e.marca = mc.marca), 0))
      ORDER BY CASE mc.marca WHEN 'rxsync' THEN 1 WHEN 'avx' THEN 2 ELSE 3 END, mc.marca)
      FROM ml.marcas mc WHERE mc.marca NOT IN ('teste', 'jean')), '[]'::jsonb));
$fn$;
COMMENT ON FUNCTION ml.totais_do_painel() IS 'Os totais de cada negócio para o resumo pelo WhatsApp do Jean (ml.painel_numeros; trava 70): só números; nunca texto, nome nem número de telefone (DEC-268, DEC-613).';
REVOKE ALL ON FUNCTION ml.totais_do_painel() FROM PUBLIC;

-- A do sql/245, sem o que só a TV mostrava.
CREATE OR REPLACE FUNCTION ml.painel_numeros()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH t AS (SELECT ml.totais_do_painel() AS j),
  hoje AS (SELECT (now() AT TIME ZONE 'America/Sao_Paulo')::date AS dia)
  SELECT jsonb_build_object(
    'em', (SELECT j->>'em' FROM t),
    -- O que espera o Jean (docs/fluxo/painel-whatsapp.md, seção 4): as conversas escaladas, os lotes a aprovar, o plano da Diretora a decidir
    -- e as frentes freadas, que só ele retoma. As propostas da Analista viram PR e não entram.
    'esperam', jsonb_build_object(
      'conversas', COALESCE((SELECT sum((m->>'esperam_o_jean')::int) FROM t, jsonb_array_elements(t.j->'marcas') m), 0),
      'lotes', (SELECT count(*) FROM ml.lotes l JOIN ml.missoes mi ON mi.id = l.missao_id
                WHERE NOT l.liberado AND NOT l.recusado AND l.decidido_em IS NULL AND mi.estado <> 'encerrada'),
      'plano', (SELECT count(*) FROM ml.planos p WHERE p.estado = 'proposta' AND p.decidido_em IS NULL),
      'frentes_freadas', (SELECT count(*) FROM ml.frentes f WHERE f.estado = 'freada')),
    'empresa', jsonb_build_object(
      'frentes_ativas', (SELECT count(*) FROM ml.frentes f WHERE f.estado = 'ativa'),
      'frentes_freadas', (SELECT count(*) FROM ml.frentes f WHERE f.estado = 'freada')),
    -- Cada negócio: os abordados de hoje, os leads dos 30 dias e as reuniões dos próximos 7 dias.
    'marcas', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'marca', m->>'marca',
        'abordados_hoje', COALESCE((m->>'abordados_hoje')::int, 0),
        'leads_30_dias', COALESCE((m->>'leads_30_dias')::int, 0),
        'reunioes_proximos_7_dias', COALESCE((m->>'reunioes_proximos_7_dias')::int, 0)) ORDER BY o)
      FROM t, jsonb_array_elements(t.j->'marcas') WITH ORDINALITY AS a(m, o)), '[]'::jsonb),
    -- As frentes (DEC-288): o número, o negócio, o nicho e a cidade da cerca do Jean (DEC-447), o estado, a meta,
    -- os contatos medidos desde a meta e os resultados do negócio desses contatos (DEC-207).
    'frentes', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'frente', f.id, 'negocio', f.negocio, 'nicho', f.nicho, 'cidade', f.cidade, 'estado', f.estado,
        'amostra_minima', f.amostra_minima, 'resultados_meta', f.resultados_meta,
        'contatos', (SELECT count(*) FROM ml.contatos_medidos(f.id, f.meta_em)),
        'resultados', (SELECT count(DISTINCT r.pessoa_id) FROM ml.relacoes r
                       WHERE ml.ordem_da_etapa(r.etapa) >= 3
                         AND r.contato_id IN (SELECT cm.contato_id FROM ml.contatos_medidos(f.id, f.meta_em) cm))) ORDER BY f.id)
      FROM ml.frentes f WHERE f.estado <> 'fora'), '[]'::jsonb),
    -- A verba é a da IA inteira (DEC-431): o gasto de hoje e do mês da ml.verba_conta() contra o teto da ml.verba (o
    -- do mês e o do dia, DEC-343). A da empresa sozinha (a ml.gasto_da_empresa() contra a verba da cerca) ficava em zero
    -- com a cerca desligada, mesmo com a Maria gastando.
    -- O que está acontecendo agora (DEC-447; docs/fluxo/painel-whatsapp.md, seção 4.1): só estados da lista fixa, horas e contagens; nunca o
    -- texto da Diretora, a recusa, o tipo da falha nem nada de contato.
    'andamento', (SELECT jsonb_build_object(
        'parar_tudo', COALESCE((SELECT g.parado FROM ml.estado_geral g WHERE g.id), false),
        'cerca', c.estado,
        'pausada_por', CASE WHEN c.estado = 'pausada' THEN c.pausada_por END,
        'cerca_desde', to_char(c.mudou_em AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI'),
        'janela', CASE WHEN ml.dentro_da_janela(c.janela, now()) THEN 'dentro' ELSE 'fora' END,
        'janela_fim', to_char(ml.fim_da_janela(c.janela, now()), 'HH24:MI'),
        -- A próxima abertura da janela hoje, quando ela ainda vai abrir (o começo de uma faixa de hoje depois de agora).
        'janela_volta', (SELECT to_char(min((f->>'inicio')::time), 'HH24:MI')
                         FROM jsonb_array_elements(CASE WHEN c.janela ? 'faixas' THEN c.janela->'faixas'
                                                        WHEN ml.janela_valida(c.janela) AND c.janela ? 'inicio' THEN jsonb_build_array(c.janela) END) f
                         WHERE (NOT f ? 'dias' OR (f->'dias') @> to_jsonb(extract(isodow FROM now() AT TIME ZONE 'America/Sao_Paulo')::int))
                           AND (f->>'inicio') ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
                           AND (f->>'inicio')::time > (now() AT TIME ZONE 'America/Sao_Paulo')::time),
        'plano', (SELECT jsonb_build_object('numero', p.id, 'estado', p.estado, 'caminho', p.caminho,
                    'pedido_em', to_char(p.pedido_em AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI'),
                    'feito_em', to_char(p.feito_em AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI'),
                    'decidido_em', to_char(p.decidido_em AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI'))
                  FROM ml.planos p ORDER BY p.id DESC LIMIT 1),
        'plano_valendo', (SELECT p.id FROM ml.planos p WHERE p.estado = 'valendo'),
        'sondagens_pedidas', (SELECT count(*) FROM ml.sondagens s WHERE s.estado = 'pedida'),
        'sondagem_pedida_em', (SELECT to_char(min(s.pedida_em) AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI')
                               FROM ml.sondagens s WHERE s.estado = 'pedida'),
        'pesquisa_pedida_em', (SELECT to_char(max(t.pesquisa_em) AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI')
                               FROM ml.trabalho_dia t, hoje WHERE t.dia = hoje.dia),
        'pesquisas_no_lote', (SELECT count(*) FROM ml.pesquisa_lotes pl WHERE pl.estado = 'enviado'),
        'pesquisa_enviada_em', (SELECT to_char(max(pl.enviado_em) AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI')
                                FROM ml.pesquisa_lotes pl WHERE pl.estado = 'enviado'),
        'pesquisa_lida_em', (SELECT to_char(max(pl.fechado_em) AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI')
                             FROM ml.pesquisa_lotes pl, hoje
                             WHERE pl.estado = 'fechado' AND (pl.fechado_em AT TIME ZONE 'America/Sao_Paulo')::date = hoje.dia),
        'lotes_do_dia', (SELECT count(*) FROM ml.trabalho_dia t, hoje WHERE t.dia = hoje.dia AND t.lote_em IS NOT NULL AND t.resultado = 'ok'),
        'lote_do_dia_em', (SELECT to_char(max(t.lote_em) AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI')
                           FROM ml.trabalho_dia t, hoje WHERE t.dia = hoje.dia AND t.resultado = 'ok'),
        'lote_contatos', (SELECT COALESCE(sum(t.contatos), 0) FROM ml.trabalho_dia t, hoje WHERE t.dia = hoje.dia AND t.resultado = 'ok'),
        'lotes_recusados', (SELECT count(*) FROM ml.trabalho_dia t, hoje
                            WHERE t.dia = hoje.dia AND t.lote_em IS NOT NULL AND t.resultado IS DISTINCT FROM 'ok'),
        -- As abordagens da empresa: as mensagens dos lotes das missões dela na fila agora e as que saíram hoje.
        'na_fila', (SELECT count(*) FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id JOIN ml.missoes mi ON mi.id = l.missao_id
                    WHERE mi.da_empresa AND m.direcao = 'saida' AND m.estado = 'na_fila'),
        'saidas_hoje', (SELECT count(*) FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id JOIN ml.missoes mi ON mi.id = l.missao_id, hoje
                        WHERE mi.da_empresa AND m.direcao = 'saida' AND m.estado = 'enviada'
                          AND (m.enviada_em AT TIME ZONE 'America/Sao_Paulo')::date = hoje.dia),
        'ultima_saida_em', (SELECT to_char(max(m.enviada_em) AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI')
                            FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id JOIN ml.missoes mi ON mi.id = l.missao_id, hoje
                            WHERE mi.da_empresa AND m.direcao = 'saida' AND m.estado = 'enviada'
                              AND (m.enviada_em AT TIME ZONE 'America/Sao_Paulo')::date = hoje.dia),
        -- O teto que segura agora: o da IA inteira (a ml.verba, DEC-343) ou o da empresa (a verba da cerca, DEC-238).
        'verba', CASE WHEN ml.verba_conta()->>'corta' = 'mes' THEN 'ia_mes'
                      WHEN ml.verba_conta()->>'corta' = 'dia' THEN 'ia_dia'
                      WHEN c.estado = 'ligada' AND (ml.gasto_da_empresa()->>'mes')::numeric >= c.verba_mes_reais THEN 'cerca_mes'
                      WHEN c.estado = 'ligada' AND (ml.gasto_da_empresa()->>'hoje')::numeric >= c.teto_dia_reais THEN 'cerca_dia' END,
        'falhas_abertas', (SELECT count(*) FROM ml.falhas x WHERE x.resolvida_em IS NULL))
      FROM ml.cerca c WHERE c.id),
    'verba', jsonb_build_object(
      'gasto_hoje', floor(COALESCE((ml.verba_conta()->>'gasto_dia')::numeric, 0))::int,
      'gasto_mes', floor(COALESCE((ml.verba_conta()->>'gasto_mes')::numeric, 0))::int,
      'verba_mes', floor(COALESCE((SELECT v.teto_mes_reais FROM ml.verba v WHERE v.id), 0))::int,
      'teto_dia', floor(COALESCE((SELECT v.teto_dia_reais FROM ml.verba v WHERE v.id), 0))::int));
$fn$;
COMMENT ON FUNCTION ml.painel_numeros() IS 'Os números do resumo pelo WhatsApp do Jean (ml.painel_whatsapp; trava 70): só estados de lista fixa, horas e contagens, e o nicho e a cidade de cada frente. Nada de nome, telefone nem texto (DEC-499, DEC-613).';
REVOKE ALL ON FUNCTION ml.painel_numeros() FROM PUBLIC;
COMMENT ON FUNCTION ml.painel_whatsapp(boolean) IS 'Workflow 17: o resumo do painel pelo WhatsApp do Jean (DEC-495, DEC-499; travas 70 e 87). Pela lista fixa, a conversa pendente vem antes (conversa_pendente); desligado, nada sai (desligado); ligado, os números da ml.painel_numeros. Não grava nada.';

-- ---------- 3. O que só a cena usava, e o touch point ----------
DROP FUNCTION IF EXISTS ml.painel_tipo(text, text);
DROP FUNCTION IF EXISTS ml.painel_no(text);
DROP FUNCTION IF EXISTS ml.painel_conta_passo(text, text);
DELETE FROM ml.touch_points_registro WHERE nome = 'geral.painel';
DELETE FROM ml.touch_points WHERE nome = 'geral.painel';
UPDATE ml.touch_points SET o_que = 'o resumo da empresa e dos negócios pelo WhatsApp do Jean: só números e tipos, só ao Jean (DEC-495, DEC-499; docs/fluxo/painel-whatsapp.md)'
WHERE nome = 'geral.painel_whatsapp';

-- ---------- 4. O usuário do painel, sem permissão nenhuma ----------
DO $do$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ml_painel') THEN
    REVOKE ALL ON FUNCTION ml.totais_do_painel() FROM ml_painel;
    REVOKE ALL ON SCHEMA ml FROM ml_painel;
    EXECUTE format('REVOKE ALL ON DATABASE %I FROM ml_painel', current_database());
  END IF;
END
$do$;
