-- Teste do sql/356 (DEC-617; travas 1, 28, 63 e 65): monta de volta, com dados inventados, o que ele tira, e aplica duas vezes. Prova as três paradas,
-- que as tabelas das pessoas ficam com as mesmas linhas, que o diário perde só os quatro papéis e que os totais da Maria somam o mesmo.
BEGIN;
-- ---------- O que havia ----------
CREATE TABLE ml.leads (id bigint GENERATED ALWAYS AS IDENTITY, numero_hmac text, missao_id bigint, usado_em timestamptz);
CREATE TABLE ml.testes_li (nicho text PRIMARY KEY); CREATE TABLE ml.frentes (id bigint PRIMARY KEY, nicho text REFERENCES ml.testes_li (nicho));
CREATE TABLE ml.cerca (id boolean); CREATE TABLE ml.abordagens (id bigint);
CREATE VIEW consulta.frentes AS SELECT id FROM ml.frentes; CREATE VIEW consulta.leads AS SELECT id FROM ml.leads;
ALTER TABLE ml.missoes ADD da_empresa boolean NOT NULL DEFAULT false, ADD frente_id bigint REFERENCES ml.frentes (id), ADD pausada_pela text;
ALTER TABLE ml.contatos ADD pausa text; ALTER TABLE ml.modelos ADD batch boolean;
ALTER TABLE ml.diario ADD frente text, DROP CONSTRAINT diario_papel_check, DROP CONSTRAINT diario_operacao_check;
ALTER TABLE ml.diario_dias DROP CONSTRAINT diario_dias_pkey, ADD frente text NOT NULL DEFAULT '', ADD PRIMARY KEY (dia, papel, operacao, resultado, empresa, modelo, frente, missao_id);
ALTER TABLE ml.diario_meses DROP CONSTRAINT diario_meses_pkey, ADD frente text NOT NULL DEFAULT '', ADD PRIMARY KEY (mes, papel, operacao, resultado, empresa, modelo, frente);
ALTER TABLE ml.modelos DROP CONSTRAINT modelos_papel_check; ALTER TABLE ml.trocas_modelo DROP CONSTRAINT trocas_modelo_papel_check; ALTER TABLE ml.escaladas DROP CONSTRAINT escaladas_saida_check;
CREATE FUNCTION ml.cerca_so_responde(p bigint) RETURNS boolean LANGUAGE sql AS 'SELECT true';
DO $t$
DECLARE mi bigint; k bigint; p text; h text; i int;
BEGIN
  INSERT INTO ml.testes_li VALUES ('inventado'); INSERT INTO ml.frentes VALUES (1, 'inventado'); INSERT INTO ml.cerca VALUES (true);
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, papel, negocio, marca, papel_negocio, aprovar_antes)
  VALUES ('em_andamento', 'Teste 356', 'clínicas', 'RXSync', 'prospeccao', 'rxsync', 'rxsync', 4, false) RETURNING id INTO mi;
  FOR i IN 1..3 LOOP
    h := encode(sha256(('t356' || i)::bytea), 'hex');
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio)
    VALUES (mi, 'empresa', 'Teste356 ' || i, '5548' || (900000350 + i), h, 'pesquisa', 'busca inventada', 'legítimo interesse', 'rxsync', 4) RETURNING id INTO k;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h, 'entrada', 'Uma fala inventada.', 'recebida');
    INSERT INTO ml.leads (numero_hmac, missao_id, usado_em) VALUES (h, mi, now());
  END LOOP;
  INSERT INTO ml.leads (numero_hmac) VALUES (repeat('0', 64)); -- nunca usado: sai sem contato
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (encode(sha256('t356 saiu'::bytea), 'hex'));
  INSERT INTO ml.escaladas (contato_id, saida, tipo, estado) VALUES (k, 'pausar', 'hostil', 'usada');
  FOREACH p IN ARRAY ARRAY['diretora', 'supervisora', 'pesquisadora', 'analista'] LOOP
    INSERT INTO ml.modelos (papel, empresa, modelo, reserva, esforco, batch, mudou_por) SELECT p, empresa, modelo, reserva, esforco, false, mudou_por FROM ml.modelos WHERE papel = 'maria';
    INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('papel_' || p, 'inventado', repeat('a', 40)), ('testes_' || p, 'inventado', repeat('a', 40)) ON CONFLICT DO NOTHING;
    INSERT INTO ml.diario (papel, operacao, resultado, custo_reais) VALUES (p, 'chat', 'ok', 1);
    INSERT INTO ml.diario_dias (dia, papel, operacao, resultado, empresa, modelo, frente, missao_id, passos, contatos, tokens_entrada, tokens_saida, tokens_cache, custo_usd, custo_reais)
    VALUES ('2026-12-10', p, 'chat', 'ok', '', '', '', 0, 1, 0, 0, 0, 0, 0, 1);
  END LOOP;
  INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, resultado) VALUES ('n8n', 'pedir', 'n8n', 'diretora', 'ok'), ('n8n', 'busca', 'n8n', 'serpapi', 'ok');
  INSERT INTO ml.diario (papel, operacao, resultado, custo_reais, resumo) VALUES ('maria', 'chat', 'ok', 5, 'teste_356');
  -- O pedido sobre os dados de um contato comum, anotado com o nome antigo: fica. Outra escalada do mesmo papel: sai.
  INSERT INTO ml.diario (em, papel, operacao, de_quem, para_quem, missao_id, resultado, resumo)
  VALUES ('2026-12-20 10:00-03', 'supervisora', 'reter', 'supervisora', 'jean', mi, 'escalar', 'lgpd'), ('2026-12-20 11:00-03', 'supervisora', 'reter', 'supervisora', 'jean', mi, 'escalar', 'hostil');
  -- Duas linhas da Maria no mesmo dia que só diferem pela coluna que sai: viram uma, com a soma.
  INSERT INTO ml.diario_dias (dia, papel, operacao, resultado, empresa, modelo, frente, missao_id, passos, contatos, tokens_entrada, tokens_saida, tokens_cache, custo_usd, custo_reais)
  VALUES ('2026-12-10', 'maria', 'chat', 'ok', '', 'x356', '', 0, 2, 2, 0, 0, 0, 0, 2), ('2026-12-10', 'maria', 'chat', 'ok', '', 'x356', 'rxsync-inventado', 0, 3, 1, 0, 0, 0, 0, 3);
  INSERT INTO ml.diario_meses (mes, papel, operacao, resultado, empresa, modelo, frente, passos, tokens_entrada, tokens_saida, tokens_cache, custo_usd, custo_reais)
  VALUES ('2026-12-01', 'maria', 'chat', 'ok', '', 'x356', '', 2, 0, 0, 0, 0, 2), ('2026-12-01', 'maria', 'chat', 'ok', '', 'x356', 'rxsync-inventado', 3, 0, 0, 0, 0, 3);
  INSERT INTO ml.touch_points (nome, marca, o_que, ordem, comando) VALUES ('rxsync.prospeccao', 'rxsync', 'inventado', 99, 'inventado') ON CONFLICT DO NOTHING;
  INSERT INTO ml.avisos (evento, canal) VALUES ('freio', 'whatsapp'), ('escalada', 'whatsapp');
END
$t$;
CREATE FUNCTION pg_temp.pessoas() RETURNS TABLE (t text, r text) LANGUAGE plpgsql AS $f$
DECLARE x text;
BEGIN
  FOREACH x IN ARRAY ARRAY['bloqueios', 'nao_responder', 'sem_interesse', 'esquecidos', 'crm_frio', 'mensagens', 'relacoes', 'atividades', 'pessoas', 'empresas', 'leads_novos', 'leads_negocio',
      'precos_aprovados', 'roteiros', 'lotes', 'comandos', 'crm_pessoas', 'crm_fila'] LOOP
    RETURN QUERY EXECUTE format('SELECT %L::text, md5(COALESCE(string_agg((to_jsonb(x) - ''cota_esperou_em'' - ''aprovada_em'')::text, '','' ORDER BY x::text), '''')) FROM ml.%I x', x, x);
  END LOOP;
  RETURN QUERY SELECT 'contatos', md5(string_agg((to_jsonb(k) - 'pausa')::text, ',' ORDER BY k.id)) FROM ml.contatos k;
  RETURN QUERY SELECT 'missoes', md5(string_agg((to_jsonb(k) - 'da_empresa' - 'frente_id' - 'pausada_pela')::text, ',' ORDER BY k.id)) FROM ml.missoes k;
END $f$;
CREATE TEMP TABLE antes AS SELECT * FROM pg_temp.pessoas();
CREATE TEMP TABLE conta AS SELECT (SELECT count(*) FROM ml.diario WHERE papel IN ('maria', 'revisora', 'mordomo', 'n8n') AND operacao NOT IN ('pedir', 'busca')) + 1 AS diario, (SELECT max(id) FROM ml.diario WHERE papel = 'supervisora' AND resumo = 'lgpd') AS lgpd, (SELECT sum(custo_reais) FROM ml.diario_dias WHERE papel = 'maria') AS dias;

-- ---------- As três paradas ----------
\set arquivo `cat sql/356_so_o_que_a_maria_usa.sql`
CREATE FUNCTION pg_temp.para(p_estraga text, p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
BEGIN EXECUTE p_estraga; EXECUTE p_sql; RAISE EXCEPTION 'seguiu'; EXCEPTION WHEN others THEN RETURN SQLERRM; END $f$;
CREATE TEMP TABLE parou AS SELECT
  pg_temp.para($s$UPDATE ml.missoes SET da_empresa = true WHERE objetivo = 'Teste 356'$s$, :'arquivo') AS marca,
  pg_temp.para($s$UPDATE ml.contatos SET base_legal = ' ' WHERE nome = 'Teste356 1'$s$, :'arquivo') AS art37,
  pg_temp.para($s$DELETE FROM ml.crm_pessoas WHERE numero_hmac = encode(sha256('t3562'::bytea), 'hex'); INSERT INTO ml.crm_pessoas (numero_hmac, quem) VALUES (encode(sha256('t3562'::bytea), 'hex'), 'procurada')$s$, :'arquivo') AS central;
DO $t$ BEGIN
  ASSERT (SELECT marca LIKE '356: 1 missão%' FROM parou), 'seguiu com a marca antiga: ' || (SELECT marca FROM parou);
  ASSERT (SELECT art37 LIKE '356: 1 pessoa(s) procurada(s)%' FROM parou), 'seguiu sem a base legal: ' || (SELECT art37 FROM parou);
  ASSERT (SELECT central LIKE '356: 1 pessoa(s) por registrar%' FROM parou), 'seguiu com o registro sem origem: ' || (SELECT central FROM parou);
  ASSERT to_regclass('ml.leads') IS NOT NULL, 'a parada apagou';
END $t$;

-- ---------- De verdade, duas vezes ----------
\i sql/356_so_o_que_a_maria_usa.sql
DROP TABLE fica_356, dias_356, meses_356;
\i sql/356_so_o_que_a_maria_usa.sql
DO $t$
DECLARE v text;
BEGIN
  SELECT string_agg(a.t, ', ') INTO v FROM antes a JOIN pg_temp.pessoas() d USING (t) WHERE a.r IS DISTINCT FROM d.r;
  ASSERT v IS NULL, 'mexeu em: ' || v;
  ASSERT (SELECT count(*) FROM antes) = 20, 'faltou tabela na conferência';
  ASSERT (SELECT saida = 'escalar' FROM ml.escaladas WHERE tipo = 'hostil'), 'a escalada antiga';
  ASSERT (SELECT count(*) FROM ml.diario) = (SELECT diario FROM conta) AND EXISTS (SELECT 1 FROM ml.diario WHERE resumo = 'teste_356'), 'o diário da Maria';
  ASSERT (SELECT d.papel = 'n8n' AND d.de_quem = 'n8n' AND d.para_quem = 'jean' AND d.resultado = 'escalar' AND d.missao_id IS NOT NULL AND d.em = '2026-12-20 10:00-03'
          FROM ml.diario d JOIN conta c ON c.lgpd = d.id), 'o registro do pedido sobre os dados se perdeu';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.diario WHERE resumo = 'hostil' AND em = '2026-12-20 11:00-03'), 'a outra escalada ficou';
  ASSERT (SELECT sum(custo_reais) FROM ml.diario_dias WHERE papel = 'maria') = (SELECT dias FROM conta), 'o total da Maria mudou';
  ASSERT (SELECT count(*) = 1 AND max(passos) = 5 AND max(custo_reais) = 5 FROM ml.diario_dias WHERE modelo = 'x356') AND (SELECT count(*) = 1 AND max(custo_reais) = 5 FROM ml.diario_meses WHERE modelo = 'x356'), 'as linhas do mesmo dia não somaram';
  -- O diário continua só de acréscimo.
  BEGIN DELETE FROM ml.diario WHERE resumo = 'teste_356'; ASSERT false, 'o diário deixou apagar'; EXCEPTION WHEN assert_failure THEN RAISE; WHEN others THEN NULL; END;
  -- O que saiu, saiu de tudo: tabela, coluna, função, visão, linha e comentário.
  SELECT string_agg(x, ', ') INTO v FROM (
    SELECT relname::text AS x FROM pg_class WHERE relnamespace IN ('ml'::regnamespace, 'consulta'::regnamespace) AND relkind IN ('r', 'v')
      AND relname IN ('cerca', 'frentes', 'testes_li', 'leads', 'fichas', 'buscas_frente', 'pesquisa_lotes', 'planos', 'sondagens', 'trabalho_dia', 'relatorios_dia', 'analises', 'analista_noites', 'abordagens', 'partes_avisadas')
    UNION ALL SELECT c.relname || '.' || a.attname FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid WHERE c.relnamespace = 'ml'::regnamespace AND c.relkind = 'r' AND NOT a.attisdropped
      AND a.attname IN ('da_empresa', 'frente_id', 'pausada_pela', 'cota_esperou_em', 'frente', 'pausa', 'batch')
    UNION ALL SELECT p.oid::regprocedure::text FROM pg_proc p WHERE p.pronamespace IN ('ml'::regnamespace, 'consulta'::regnamespace) AND (p.proname ~ '(cerca|frente|supervisao|diretora|analista|sondagem|lead_pesquisa)'
      OR p.prosrc ~* '(\mda_empresa\M|frente_id|pausada_pela|cota_esperou|supervisora|pesquisadora|bora trabalhar|empresa de agentes|ml\.(cerca|frentes|leads|planos|abordagens|testes_li|analises|sondagens|fichas)\M)')
    UNION ALL SELECT 'comentário: ' || d.description FROM pg_description d JOIN pg_class c ON c.oid = d.objoid AND c.relnamespace IN ('ml'::regnamespace, 'consulta'::regnamespace)
      WHERE d.description ~* '(empresa de agentes|bora trabalhar|supervisora|pesquisadora|\mdiretora|analista|\ma cerca\M|da frente\M)'
    UNION ALL SELECT 'comentário da função ' || p.proname FROM pg_description d JOIN pg_proc p ON p.oid = d.objoid AND d.classoid = 'pg_proc'::regclass WHERE p.pronamespace = 'ml'::regnamespace
      AND d.description ~* '(empresa de agentes|bora trabalhar|supervisora|pesquisadora|\mdiretora|analista|\ma cerca\M|testes_li|vez_da_frente|ml\.(leads|frentes|planos)\M|\mBatch\M)'
    UNION ALL SELECT 'modelo ' || papel FROM ml.modelos WHERE papel NOT IN ('maria', 'revisora', 'mordomo')
    UNION ALL SELECT 'manual ' || papel FROM ml.manuais WHERE papel ~ '(diretora|supervisora|pesquisadora|analista)' OR papel = 'papel_maria'
    UNION ALL SELECT nome FROM ml.touch_points WHERE nome = 'rxsync.prospeccao'
    UNION ALL SELECT 'aviso ' || evento FROM ml.avisos WHERE evento = 'freio') y;
  ASSERT v IS NULL, 'sobrou: ' || v;
  ASSERT EXISTS (SELECT 1 FROM ml.avisos WHERE evento = 'escalada'), 'apagou aviso que fica';
END
$t$;
ROLLBACK;
