-- 245_metricas_sem_automatica.sql — As métricas de resposta descontam a mensagem automática da empresa (DEC-492; a
-- continuação da DEC-481, trava 129).
-- Quem usa: o painel de TV (a ml.painel_numeros, o funil dos 30 dias), a Analista (a ml.contatos_medidos, a taxa de
-- resposta de cada abertura, pela ml.medir_frente do 83), a Diretora e a "Ler estado" (a ml.totais_das_frentes, as
-- respostas de cada frente) e os workflows 17 e 18 (a ml.numeros_da_prospeccao, o "responderam" de cada versão).
-- Pode rodar de novo: sim. Só CREATE OR REPLACE.
-- Apaga dado: não.
--
-- O que é: a DEC-481 (sql/237) marca a entrada que é a resposta automática da empresa (a ausência, a saudação, o
-- horário, o catálogo) em ml.mensagens.automatica e devolve o contato a "contatado", mas as contas de "respondeu"
-- olhavam só a direcao = 'entrada' e contavam a saudação automática como resposta. Agora as quatro contam só a entrada
-- sem a marca (AND e.automatica IS NULL): quem só teve a saudação automática fica fora do "responderam" e da taxa, e a
-- pessoa que escreve depois dela entra, como sempre. O resto de cada função fica igual ao arquivo de origem (o
-- sql/208, o sql/091, o sql/097 e o sql/011).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O funil dos 30 dias do painel de TV ----------
-- A do sql/208; o "responderam" do funil conta só a entrada que não é automática.
CREATE OR REPLACE FUNCTION ml.painel_numeros()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH t AS (SELECT ml.totais_do_painel() AS j),
  hoje AS (SELECT (now() AT TIME ZONE 'America/Sao_Paulo')::date AS dia),
  -- Os passos da última hora (sem as passagens, a busca uma vez), por papel e em 12 pedaços de 5 minutos.
  ultima AS (SELECT g.papel, least(11, floor(extract(epoch FROM g.em - (now() - interval '1 hour')) / 300))::int AS k
             FROM ml.diario g
             WHERE g.em > now() - interval '1 hour' AND g.em <= now() AND ml.painel_conta_passo(g.operacao, g.de_quem)),
  papeis AS (SELECT unnest(ARRAY['diretora', 'supervisora', 'pesquisadora', 'maria', 'revisora', 'analista']) AS papel),
  -- O teto cortado (a ml.verba): todos parados até voltar. Só enquanto a conta ainda corta: depois da meia-noite ou do
  -- teto mudado, o 06 já deixa chamar, e a TV não espera a volta de hora em hora do 05 (DEC-289).
  teto AS (SELECT v.cortada IS NOT NULL AND (ml.verba_conta()->>'corta') IS NOT NULL AS cortado FROM ml.verba v WHERE v.id),
  -- O tipo de agora: o último passo de cada papel, nos últimos 2 minutos, que está na lista fixa.
  agora AS (SELECT p.papel, (SELECT x.tipo FROM (
              SELECT g.id, ml.painel_tipo(g.papel, g.operacao) AS tipo
              FROM ml.diario g
              WHERE g.em >= now() - interval '2 minutes' AND g.papel = p.papel AND g.operacao <> 'teto') x
              WHERE x.tipo IS NOT NULL ORDER BY x.id DESC LIMIT 1) AS tipo
            FROM papeis p),
  -- Os passos de cada papel em cada hora de hoje (horário de Brasília).
  porhora AS (SELECT g.papel, extract(hour FROM g.em AT TIME ZONE 'America/Sao_Paulo')::int AS h, count(*) AS n
              FROM ml.diario g, hoje
              WHERE g.em >= hoje.dia::timestamp AT TIME ZONE 'America/Sao_Paulo' AND ml.painel_conta_passo(g.operacao, g.de_quem)
              GROUP BY 1, 2),
  -- As passagens de hoje entre os nós da cena (a chamada à IA não é passagem).
  ligadas AS (SELECT g.id, g.em, ml.painel_no(g.de_quem) AS de, ml.painel_no(g.para_quem) AS para, g.operacao
              FROM ml.diario g, hoje
              WHERE g.em >= hoje.dia::timestamp AT TIME ZONE 'America/Sao_Paulo' AND g.em <= now()
                AND ml.painel_no(g.de_quem) IS NOT NULL AND ml.painel_no(g.para_quem) IS NOT NULL),
  -- As dos últimos 15 segundos: de quem, para quem, o tipo e há quantos segundos; as iguais no mesmo segundo viram uma,
  -- com a conta (os contatos todos juntos).
  pass AS (SELECT l.de, l.para, l.operacao, floor(extract(epoch FROM now() - l.em))::int AS segundos, min(l.id) AS primeiro,
                  count(*) AS quantas
           FROM ligadas l WHERE l.em >= now() - interval '15 seconds'
           GROUP BY 1, 2, 3, 4),
  -- O gasto da IA de cada dia do mês, como a ml.verba_conta() conta (DEC-431): todas as chamadas à IA, da Maria e da
  -- empresa, que é o que o teto da IA corta.
  dias AS (SELECT (x.em AT TIME ZONE 'America/Sao_Paulo')::date AS dia, sum(x.custo_reais) AS reais FROM ml.diario x
           WHERE x.em >= date_trunc('month', now() AT TIME ZONE 'America/Sao_Paulo') AT TIME ZONE 'America/Sao_Paulo'
           GROUP BY 1),
  -- Os abordados de cada um dos 30 dias, como o resumo do dia conta: a primeira mensagem ao contato saiu naquele dia, e
  -- uma do lote saiu no mesmo dia.
  desde AS (SELECT ((SELECT dia FROM hoje) - 29)::timestamp AT TIME ZONE 'America/Sao_Paulo' AS em),
  primeira AS (SELECT m.contato_id, min(m.enviada_em) AS em FROM ml.mensagens m
               WHERE m.direcao = 'saida' AND m.estado = 'enviada'
                 AND m.contato_id IN (SELECT x.contato_id FROM ml.mensagens x, desde
                                      WHERE x.direcao = 'saida' AND x.estado = 'enviada' AND x.enviada_em >= desde.em)
               GROUP BY 1),
  abord AS (SELECT ml.marca_do_contato(p.contato_id) AS marca, p.contato_id, p.em, (p.em AT TIME ZONE 'America/Sao_Paulo')::date AS dia
            FROM primeira p, desde
            WHERE p.em >= desde.em
              AND EXISTS (SELECT 1 FROM ml.mensagens l WHERE l.contato_id = p.contato_id AND l.direcao = 'saida'
                            AND l.estado = 'enviada' AND l.lote_id IS NOT NULL
                            AND (l.enviada_em AT TIME ZONE 'America/Sao_Paulo')::date = (p.em AT TIME ZONE 'America/Sao_Paulo')::date)),
  -- Os leads dos 30 dias anteriores aos últimos 30, contados como os dos últimos (cada entrada, cada pessoa uma vez).
  anteriores AS (SELECT o.marca, o.evento, count(DISTINCT o.contato_id) AS n FROM ml.origens_do_contato o
                 WHERE o.em >= now() - interval '60 days' AND o.em < now() - interval '30 days' GROUP BY 1, 2)
  SELECT jsonb_build_object(
    'em', (SELECT j->>'em' FROM t),
    -- O que espera o Jean (seção 3 do fluxo): as conversas escaladas, os lotes a aprovar, o plano da Diretora a decidir
    -- e as frentes freadas, que só ele retoma. As propostas da Analista viram PR e não entram.
    'esperam', jsonb_build_object(
      'conversas', COALESCE((SELECT sum((m->>'esperam_o_jean')::int) FROM t, jsonb_array_elements(t.j->'marcas') m), 0),
      'lotes', (SELECT count(*) FROM ml.lotes l JOIN ml.missoes mi ON mi.id = l.missao_id
                WHERE NOT l.liberado AND NOT l.recusado AND l.decidido_em IS NULL AND mi.estado <> 'encerrada'),
      'plano', (SELECT count(*) FROM ml.planos p WHERE p.estado = 'proposta' AND p.decidido_em IS NULL),
      'frentes_freadas', (SELECT count(*) FROM ml.frentes f WHERE f.estado = 'freada')),
    'empresa', jsonb_build_object(
      'cerca', (SELECT c.estado FROM ml.cerca c WHERE c.id),
      'frentes_ativas', (SELECT count(*) FROM ml.frentes f WHERE f.estado = 'ativa'),
      'frentes_freadas', (SELECT count(*) FROM ml.frentes f WHERE f.estado = 'freada'),
      'passos_ultima_hora', (SELECT count(*) FROM ultima u WHERE u.papel IN (SELECT papel FROM papeis)),
      'passos_5_minutos', (SELECT jsonb_agg((SELECT count(*) FROM ultima u WHERE u.papel IN (SELECT papel FROM papeis) AND u.k = kk) ORDER BY kk)
                           FROM generate_series(0, 11) kk),
      'papeis', (SELECT jsonb_object_agg(p.papel, jsonb_build_object(
          'passos', COALESCE((SELECT (j->'funcoes'->p.papel->>'passos')::int FROM t), 0),
          'contatos', COALESCE((SELECT (j->'funcoes'->p.papel->>'contatos')::int FROM t), 0),
          'ultima_hora', (SELECT count(*) FROM ultima u WHERE u.papel = p.papel),
          'agora', CASE WHEN COALESCE((SELECT cortado FROM teto), false) THEN 'parado_no_teto'
                        ELSE COALESCE((SELECT a.tipo FROM agora a WHERE a.papel = p.papel), 'esperando') END,
          'por_hora', (SELECT jsonb_agg(COALESCE((SELECT ph.n FROM porhora ph WHERE ph.papel = p.papel AND ph.h = hh), 0) ORDER BY hh)
                       FROM generate_series(0, 23) hh)))
        FROM papeis p),
      'passagens', COALESCE((SELECT jsonb_agg(jsonb_build_object('de', x.de, 'para', x.para, 'operacao', x.operacao,
                                'segundos', x.segundos, 'quantas', x.quantas) ORDER BY x.primeiro)
                              FROM pass x), '[]'::jsonb),
      -- O total de hoje de cada ligação (de quem, para quem).
      'ligacoes_hoje', COALESCE((SELECT jsonb_agg(jsonb_build_object('de', l.de, 'para', l.para, 'quantas', l.n) ORDER BY l.de, l.para)
                                 FROM (SELECT de, para, count(*) AS n FROM ligadas GROUP BY 1, 2) l), '[]'::jsonb)),
    -- Cada negócio: os abordados hoje e ontem, os leads dos 30 dias e dos 30 anteriores, as reuniões dos próximos 7 dias
    -- e, na RXSync, as clínicas em acompanhamento (na AVX, os pedidos de orçamento dos 30 dias); os abordados de cada um
    -- dos 30 dias e o funil dos 30 dias (abordados, os que responderam, os leads e os resultados do negócio, DEC-207).
    'marcas', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'marca', m->>'marca',
        'abordados_hoje', COALESCE((m->'hoje'->>'abordados')::int, 0),
        'abordados_ontem', (SELECT count(*) FROM abord b, hoje WHERE b.marca = m->>'marca' AND b.dia = hoje.dia - 1),
        'leads_30_dias', COALESCE((SELECT sum(v::int) FROM jsonb_each_text(m->'leads_30_dias') AS e(k, v)), 0),
        'leads_30_anteriores', COALESCE((SELECT sum(a.n) FROM anteriores a WHERE a.marca = m->>'marca'), 0),
        'reunioes_proximos_7_dias', COALESCE((m->>'reunioes_proximos_7_dias')::int, 0),
        'quarto', CASE m->>'marca'
          WHEN 'rxsync' THEN COALESCE((SELECT sum(v::int) FROM jsonb_each_text(m->'clinicas') AS e(k, v)), 0)
          ELSE COALESCE((m->>'pedidos_de_orcamento_30_dias')::int, 0) END,
        'abordados_30_dias', (SELECT jsonb_agg((SELECT count(*) FROM abord b WHERE b.marca = m->>'marca' AND b.dia = d) ORDER BY d)
                              FROM hoje, generate_series(hoje.dia - 29, hoje.dia, interval '1 day') g(x), LATERAL (SELECT g.x::date AS d) dd),
        'funil_30_dias', jsonb_build_object(
          'abordados', (SELECT count(*) FROM abord b WHERE b.marca = m->>'marca'),
          'responderam', (SELECT count(*) FROM abord b WHERE b.marca = m->>'marca'
                            AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = b.contato_id AND e.direcao = 'entrada' AND e.automatica IS NULL AND e.criada_em >= b.em)),
          'leads', COALESCE((SELECT sum(v::int) FROM jsonb_each_text(m->'leads_30_dias') AS e(k, v)), 0),
          'resultados', (SELECT count(DISTINCT r.pessoa_id) FROM ml.relacoes r
                         WHERE ml.ordem_da_etapa(r.etapa) >= 3
                           AND r.contato_id IN (SELECT b.contato_id FROM abord b WHERE b.marca = m->>'marca')))) ORDER BY o)
      FROM t, jsonb_array_elements(t.j->'marcas') WITH ORDINALITY AS a(m, o)), '[]'::jsonb),
    -- As frentes (DEC-288): o número, o negócio, o nicho e a cidade da cerca do Jean (DEC-447), o estado, a meta, quem pôs
    -- e quando, os contatos medidos desde a meta e os resultados do negócio desses contatos (DEC-207).
    'frentes', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'frente', f.id, 'negocio', f.negocio, 'nicho', f.nicho, 'cidade', f.cidade, 'estado', f.estado,
        'amostra_minima', f.amostra_minima, 'resultados_meta', f.resultados_meta,
        'meta_por', COALESCE(f.meta_por, 'partida'),
        'meta_em', to_char(f.meta_em AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD'),
        'contatos', (SELECT count(*) FROM ml.contatos_medidos(f.id, f.meta_em)),
        'resultados', (SELECT count(DISTINCT r.pessoa_id) FROM ml.relacoes r
                       WHERE ml.ordem_da_etapa(r.etapa) >= 3
                         AND r.contato_id IN (SELECT cm.contato_id FROM ml.contatos_medidos(f.id, f.meta_em) cm))) ORDER BY f.id)
      FROM ml.frentes f WHERE f.estado <> 'fora'), '[]'::jsonb),
    -- A verba é a da IA inteira (DEC-431): o gasto de hoje e do mês da ml.verba_conta() contra o teto da ml.verba (o
    -- do mês e o do dia, DEC-343). A da empresa sozinha (a ml.gasto_da_empresa() contra a verba da cerca) ficava em zero
    -- com a cerca desligada, mesmo com a Maria gastando.
    -- O que está acontecendo agora (DEC-447, seção 3.4 do fluxo): só estados da lista fixa, horas e contagens; nunca o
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
      'teto_dia', floor(COALESCE((SELECT v.teto_dia_reais FROM ml.verba v WHERE v.id), 0))::int,
      'por_dia', (SELECT jsonb_agg(floor(COALESCE((SELECT d.reais FROM dias d WHERE extract(day FROM d.dia) = dd), 0))::int ORDER BY dd)
                  FROM hoje, generate_series(1, extract(day FROM hoje.dia)::int) dd)));
$fn$;
COMMENT ON FUNCTION ml.painel_numeros() IS 'Os números da TV (DEC-282, DEC-288, DEC-289, DEC-447, trava 70): o que espera o Jean; a empresa (os passos da última hora e de cada 5 minutos, o que cada papel faz agora pela lista fixa, os passos de cada hora, as passagens dos últimos 15 segundos e o total de hoje de cada ligação); o andamento (os estados da cerca, do plano, das sondagens, da pesquisa, do lote do dia, das abordagens, da verba e das falhas, com as horas e as contagens); cada negócio (hoje e ontem, os leads dos 30 dias e dos 30 anteriores, os abordados de cada dia e o funil dos 30 dias); as frentes com o nicho, a cidade e a meta; e o gasto da IA de cada dia contra o teto da IA (DEC-431), em reais inteiros. Nunca texto de conversa, nome de pessoa ou de empresa, apelido, recusa, tipo de falha nem número de telefone. A entrada automática da empresa não conta como resposta (DEC-492).';
REVOKE ALL ON FUNCTION ml.painel_numeros() FROM PUBLIC;

-- ---------- 2. A taxa de resposta de cada abertura (a Analista) ----------
-- A do sql/091; o "respondeu" conta só a entrada que não é automática.
CREATE OR REPLACE FUNCTION ml.contatos_medidos(p_frente bigint, p_desde timestamptz)
RETURNS TABLE (contato_id bigint, primeira_em timestamptz, respondeu boolean, saiu boolean)
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT k.id, min(COALESCE(m.enviada_em, m.criada_em)),
    EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada' AND e.automatica IS NULL)
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac),
    EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
  FROM ml.contatos k
  JOIN ml.missoes mi ON mi.id = k.missao_id
  JOIN ml.mensagens m ON m.contato_id = k.id AND m.direcao = 'saida' AND m.estado = 'enviada'
  WHERE mi.frente_id = p_frente
  GROUP BY k.id, k.numero_hmac
  HAVING min(COALESCE(m.enviada_em, m.criada_em)) < now() - interval '3 days'
     AND min(COALESCE(m.enviada_em, m.criada_em)) >= COALESCE(p_desde, '-infinity'::timestamptz);
$fn$;
COMMENT ON FUNCTION ml.contatos_medidos(bigint, timestamptz) IS 'A Analista (DEC-280): os contatos da frente com a primeira mensagem há mais de 3 dias, desde uma hora, com a resposta e o pedido para sair; só números. A entrada automática da empresa não conta como resposta (DEC-492).';
REVOKE ALL ON FUNCTION ml.contatos_medidos(bigint, timestamptz) FROM PUBLIC;

-- ---------- 3. As respostas de cada frente (a Diretora e a "Ler estado") ----------
-- A do sql/097; o "respondeu" conta só a entrada que não é automática.
CREATE OR REPLACE FUNCTION ml.totais_das_frentes()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH k AS (
    SELECT mi.frente_id, k.id, k.numero_hmac, mi.id AS missao_id,
      EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.estado = 'enviada') AS recebeu,
      EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.automatica IS NULL) AS respondeu
    FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE mi.frente_id IS NOT NULL)
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'frente', f.id, 'negocio', f.negocio, 'nicho', f.nicho, 'cidade', f.cidade, 'estado', f.estado, 'freio', f.freio,
    'amostra_minima', f.amostra_minima, 'resultados_meta', f.resultados_meta, 'meta_por', COALESCE(f.meta_por, 'partida'),
    'contatos', (SELECT count(*) FROM k WHERE k.frente_id = f.id AND k.recebeu),
    'respostas', (SELECT count(*) FROM k WHERE k.frente_id = f.id AND k.recebeu AND k.respondeu),
    'resultados', (SELECT count(DISTINCT r.pessoa_id) FROM ml.relacoes r
                   WHERE ml.ordem_da_etapa(r.etapa) >= 3
                     AND (r.contato_id IN (SELECT k.id FROM k WHERE k.frente_id = f.id)
                          OR r.missao_origem_id IN (SELECT mi.id FROM ml.missoes mi WHERE mi.frente_id = f.id))),
    'pedidos_para_sair', (SELECT count(DISTINCT b.numero_hmac) FROM k JOIN ml.bloqueios b ON b.numero_hmac = k.numero_hmac
                          WHERE k.frente_id = f.id),
    'gasto_reais', (SELECT round(COALESCE(sum(x.custo_reais), 0), 2) FROM ml.diario x
                    WHERE x.missao_id IN (SELECT mi.id FROM ml.missoes mi WHERE mi.frente_id = f.id)),
    'leads_prontos', (SELECT count(*) FROM ml.leads l WHERE l.negocio = f.negocio AND l.nicho = f.nicho AND l.cidade = f.cidade
                        AND l.estado IN ('com_ficha', 'sem_ficha') AND l.usado_em IS NULL)
    ) ORDER BY f.id), '[]')
  FROM ml.frentes f WHERE f.estado <> 'fora';
$fn$;
COMMENT ON FUNCTION ml.totais_das_frentes() IS 'Workflow 76: os totais de cada frente para a Diretora (DEC-207, DEC-217, DEC-243): a meta da frente e quem a pôs (DEC-288), contatos, respostas, resultados, pedidos para sair, gasto e leads prontos; nenhuma conversa, nome nem número. A entrada automática da empresa não conta como resposta (DEC-492).';
REVOKE ALL ON FUNCTION ml.totais_das_frentes() FROM PUBLIC;

-- ---------- 4. O "responderam" de cada versão da abertura da prospecção ----------
-- A do sql/011; o "responderam" conta só a entrada que não é automática.
CREATE OR REPLACE FUNCTION ml.numeros_da_prospeccao(p_missao bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_object_agg(v.versao, v.n), '{}') FROM (
    SELECT COALESCE(k.versao, 'a') AS versao, jsonb_build_object(
      'contatos', count(*),
      'receberam', count(*) FILTER (WHERE EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id
                                                WHERE m.contato_id = k.id AND l.tipo = 'primeiro' AND m.estado = 'enviada')),
      'responderam', count(*) FILTER (WHERE EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada' AND e.automatica IS NULL)),
      'interessados', count(*) FILTER (WHERE k.estado = 'interessado'),
      'leads', count(*) FILTER (WHERE k.estado = 'lead'),
      'sem_interesse', count(*) FILTER (WHERE k.estado = 'sem_interesse'),
      'sairam', count(*) FILTER (WHERE k.estado = 'saiu')) AS n
    FROM ml.contatos k WHERE k.missao_id = p_missao GROUP BY COALESCE(k.versao, 'a')) v;
$fn$;
COMMENT ON FUNCTION ml.numeros_da_prospeccao(bigint) IS 'Workflows 17 e 18: os números da prospecção por versão da abertura (quantos receberam a abertura, escreveram de volta, se interessaram, viraram lead, disseram não e saíram) (DEC-105). A entrada automática da empresa não conta como resposta (DEC-492).';
