-- 079_resumos.sql — O resumo do dia e o da semana (o passo 8 do plano docs/planos/maria-funcionaria.md, seção 7.10;
-- DEC-262). Tudo depende dos touch points geral.resumo_dia e geral.resumo_semana, construídos aqui e desligados: sem
-- eles ligados, nada sai e o resumo por missão (o 31, DEC-088) segue como antes.
--
-- Quem usa: o 31 (ml.resumos_a_mandar, de 10 em 10 minutos, e ml.missoes_para_resumo, de hora em hora) e o 30, que
--   escreve o aviso a partir dos números.
-- Pode rodar de novo: sim. CREATE TABLE IF NOT EXISTS, CREATE OR REPLACE e o UPDATE só quando ainda não construído.
-- O que é:
--   - ml.marca_do_contato: a marca de cada contato (a do contato, a da missão, a da frente; sem nenhuma, as missões
--     do próprio Jean).
--   - ml.resumo_do_dia: por marca, só números, nunca texto de conversa: quem deixou o telefone no site e onde, as
--     empresas abordadas pela primeira vez, as retomadas que começaram, as reuniões marcadas, as perguntas que esperam
--     o Jean, as mensagens seguradas e as missões pausadas com mensagem esperando; e quantas frentes da empresa
--     andaram.
--   - ml.resumo_da_semana: quantas vezes ela chamou o Jean, quantas respostas dele viraram resposta para todos, o que
--     ficou sem resposta e as respostas do arquivo oficial que passaram da data de revisão (o assunto e o id, que o
--     Jean escreveu no arquivo). As frases das pessoas vão à parte, só para a IA agrupar os temas.
--   - ml.resumos e ml.resumos_a_mandar: o do dia nos dias úteis, a partir das 17h50; o da semana na sexta, a partir das
--     17h40 (DEC-247); cada um uma vez por dia, mesmo que o aviso não saia.
--   - ml.missoes_para_resumo (a do 047): com o resumo do dia ligado, o resumo por missão para; e a ml.aviso_vai_agora
--     (a do 013): com ele ligado, o "só no resumo" não segura mais o aviso, só o "não me avise".
-- Apaga dado: não no ar. Daqui em diante, a linha de ml.resumos com mais de 90 dias sai sozinha.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. Os touch points e a tabela
-- ---------------------------------------------------------------------------------------------------------------

UPDATE ml.touch_points SET construido = true WHERE nome IN ('geral.resumo_dia', 'geral.resumo_semana') AND NOT construido;

CREATE TABLE IF NOT EXISTS ml.resumos (
  id        bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tipo      text        NOT NULL CHECK (tipo IN ('resumo_dia', 'resumo_semana')),
  dia       date        NOT NULL,
  dados     jsonb       NOT NULL CHECK (jsonb_typeof(dados) = 'object'),
  criado_em timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tipo, dia)
);
COMMENT ON TABLE  ml.resumos IS 'Cada resumo do dia e da semana já escolhido para sair (seção 7.10, DEC-262): um por tipo e por dia. Só números e os assuntos do arquivo oficial, nunca texto de conversa. Sai sozinho em 90 dias.';
COMMENT ON COLUMN ml.resumos.tipo IS 'resumo_dia ou resumo_semana.';
COMMENT ON COLUMN ml.resumos.dia IS 'O dia, no horário de Brasília.';
COMMENT ON COLUMN ml.resumos.dados IS 'Os números que foram ao 30.';
COMMENT ON COLUMN ml.resumos.criado_em IS 'Quando foi escolhido.';

-- ---------------------------------------------------------------------------------------------------------------
-- 2. A marca de cada contato
-- ---------------------------------------------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION ml.marca_do_contato(p_contato bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(k.marca, mi.marca, f.negocio, 'jean')
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id LEFT JOIN ml.frentes f ON f.id = mi.frente_id
  WHERE k.id = p_contato;
$fn$;
COMMENT ON FUNCTION ml.marca_do_contato(bigint) IS 'A marca do contato: a dele, a da missão ou a da frente da empresa; sem nenhuma, as missões do próprio Jean (DEC-262).';

-- ---------------------------------------------------------------------------------------------------------------
-- 3. O resumo do dia
-- ---------------------------------------------------------------------------------------------------------------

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
    SELECT r.marca, count(*) AS n FROM ml.retomadas r, dia d WHERE r.criada_em >= d.de AND r.criada_em < d.ate GROUP BY 1),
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
COMMENT ON FUNCTION ml.resumo_do_dia(date) IS 'O resumo do dia (seção 7.10, DEC-262): por marca, só números (o site e onde, as abordadas, as retomadas, as reuniões, as perguntas que esperam o Jean, as seguradas, as pausadas com mensagem esperando) e as frentes que andaram; nunca texto de conversa.';

-- ---------------------------------------------------------------------------------------------------------------
-- 4. O resumo da semana
-- ---------------------------------------------------------------------------------------------------------------

-- As respostas do arquivo oficial de cada marca (o conhecimento publicado) com a data de revisão vencida: o assunto e
-- o id, do arquivo que o Jean aprovou. A data que não existe também conta como vencida (o arquivo precisa ser
-- corrigido).
CREATE OR REPLACE FUNCTION ml.respostas_vencidas(p_dia date)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c record; v_parte text; v_assunto text; v_id text; v_data text; v_vence date;
  v_lista jsonb := '[]'::jsonb; v_total int := 0;
BEGIN
  FOR c IN SELECT marca, arquivo FROM ml.conhecimento WHERE atual ORDER BY marca LOOP
    -- Só a seção "As respostas", até a seção seguinte, com o mesmo recorte da publicação (o 074); o fim de linha do
    -- Windows não atrapalha.
    v_parte := E'\n' || replace(c.arquivo, E'\r', '');
    IF strpos(v_parte, E'\n## As respostas') = 0 THEN CONTINUE; END IF;
    v_parte := split_part(split_part(v_parte, E'\n## As respostas', 2), E'\n## ', 1);
    FOR v_assunto IN SELECT p FROM regexp_split_to_table(E'\n' || v_parte, '\n###[ \t]+') WITH ORDINALITY AS t(p, i) WHERE i > 1 LOOP
      v_data := substring(v_assunto FROM '\n-[ \t]*revisar em:[ \t]*([0-9]{4}-[0-9]{2}-[0-9]{2})');
      v_id := substring(v_assunto FROM '\n-[ \t]*id:[ \t]*(R-[0-9]{1,5})');
      v_vence := NULL;
      IF v_data IS NOT NULL THEN
        BEGIN v_vence := v_data::date; EXCEPTION WHEN OTHERS THEN v_vence := NULL; END;
      END IF;
      IF v_vence IS NULL OR v_vence < p_dia THEN
        v_total := v_total + 1;
        IF jsonb_array_length(v_lista) < 3 THEN
          v_lista := v_lista || jsonb_build_object('marca', c.marca, 'id', COALESCE(v_id, ''),
            'assunto', left(btrim(split_part(v_assunto, E'\n', 1)), 60));
        END IF;
      END IF;
    END LOOP;
  END LOOP;
  RETURN jsonb_build_object('total', v_total, 'lista', v_lista);
END
$fn$;
COMMENT ON FUNCTION ml.respostas_vencidas(date) IS 'As respostas do arquivo oficial com a data de revisão vencida (ou sem data válida): o total e as 3 primeiras, com a marca, o id e o assunto (seção 9 do plano, DEC-262).';

CREATE OR REPLACE FUNCTION ml.resumo_da_semana(p_dia date)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH sem AS (SELECT ((p_dia - 6)::timestamp AT TIME ZONE 'America/Sao_Paulo') AS de)
  SELECT jsonb_build_object(
    'dia', to_char(p_dia, 'YYYY-MM-DD'),
    -- Cada vez que ela chamou o Jean: a pergunta que não sabia e a resposta que segurou.
    'chamou', (SELECT count(*) FROM ml.escaladas e, sem s WHERE e.tipo IN ('pergunta', 'retida') AND e.criada_em >= s.de),
    'oficiais', (SELECT count(*) FROM ml.respostas_oficiais r, sem s WHERE r.estado <> 'recusada' AND r.criada_em >= s.de),
    'sem_resposta', (SELECT count(*) FROM ml.escaladas e, sem s WHERE e.tipo IN ('pergunta', 'retida') AND e.estado = 'esperando' AND e.criada_em >= s.de),
    'vencidas', ml.respostas_vencidas(p_dia));
$fn$;
COMMENT ON FUNCTION ml.resumo_da_semana(date) IS 'O resumo da semana (seção 7.10, DEC-262): quantas vezes ela chamou o Jean, quantas respostas viraram para todos, o que ficou sem resposta e as respostas vencidas; só números e os assuntos do arquivo oficial.';

-- As frases das pessoas nas perguntas da semana, só para a IA agrupar os temas (texto de terceiro: vai marcado, e do
-- que a IA devolve só os assuntos curtos chegam ao Jean).
CREATE OR REPLACE FUNCTION ml.frases_da_semana(p_dia date)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_agg(jsonb_build_object('marca', x.marca, 'frase', x.frase) ORDER BY x.id), '[]'::jsonb)
  FROM (SELECT e.id, ml.marca_do_contato(e.contato_id) AS marca, left(e.frase_pessoa, 300) AS frase
        FROM ml.escaladas e
        WHERE e.tipo = 'pergunta' AND e.frase_pessoa IS NOT NULL
          AND e.criada_em >= ((p_dia - 6)::timestamp AT TIME ZONE 'America/Sao_Paulo')
        ORDER BY e.id DESC LIMIT 40) x;
$fn$;
COMMENT ON FUNCTION ml.frases_da_semana(date) IS 'Workflow 31: as frases das pessoas nas perguntas da semana (até 40), só para a IA agrupar os temas do resumo da semana (DEC-262). Texto de terceiro.';

-- ---------------------------------------------------------------------------------------------------------------
-- 5. Quando sai
-- ---------------------------------------------------------------------------------------------------------------

-- De 10 em 10 minutos, pelo 31: o do dia nos dias úteis a partir das 17h50, o da semana na sexta a partir das 17h40
-- (DEC-247), até as 23h, com o touch point ligado. Cada um uma vez por dia: a linha em ml.resumos é gravada aqui, e o
-- aviso que não sair não volta.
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
    INSERT INTO ml.resumos (tipo, dia, dados) VALUES ('resumo_dia', v_dia, v_dados) ON CONFLICT (tipo, dia) DO NOTHING;
    IF FOUND THEN
      tipo := 'resumo_dia'; detalhe := v_dados::text; frases := '[]'::jsonb;
      RETURN NEXT;
    END IF;
  END IF;
END
$fn$;
COMMENT ON FUNCTION ml.resumos_a_mandar(timestamptz) IS 'Workflow 31 (sem argumento, agora; o teste passa a hora): o resumo do dia (dias úteis, a partir das 17h50) e o da semana (sexta, a partir das 17h40), até as 23h, uma vez por dia, com o touch point ligado (seção 7.10, DEC-247, DEC-262).';

-- ---------------------------------------------------------------------------------------------------------------
-- 6. O resumo por missão para quando o do dia ligar
-- ---------------------------------------------------------------------------------------------------------------

-- A mesma ml.missoes_para_resumo do 047, com o resumo do dia desligado (com ele ligado, o por missão para; DEC-262).
CREATE OR REPLACE FUNCTION ml.missoes_para_resumo()
RETURNS TABLE (missao_id bigint, detalhe text)
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH agora AS (SELECT (now() AT TIME ZONE 'America/Sao_Paulo') AS t),
  pedidas AS (
    SELECT p.missao_id,
           COALESCE((regexp_match(ml.simplificar(p.preferencia), '(^|[^a-z])as ([01]?[0-9]|2[0-3]) ?(h|:[0-5][0-9]|horas)'))[2]::int, 18) AS hora
    FROM ml.avisos_preferencias p JOIN ml.missoes mi ON mi.id = p.missao_id
    WHERE mi.estado <> 'encerrada' AND ml.simplificar(p.preferencia) ~ 'resumo'
      AND ml.simplificar(p.preferencia) !~ '(nao quero|sem|nada de|nao precisa( de)?) (o |um )?resumo'
      -- O touch point lido direto (ligado e construído): o "parar tudo" não religa o resumo por missão.
      AND NOT EXISTS (SELECT 1 FROM ml.touch_points t WHERE t.nome = 'geral.resumo_dia' AND t.ligado AND t.construido))
  SELECT q.missao_id,
    CASE WHEN (SELECT papel FROM ml.missoes WHERE id = q.missao_id) = 'secretaria' THEN
      -- Na secretária, os recados do dia (DEC-110).
      'recados de hoje ' || (SELECT count(*) FROM ml.recados r WHERE r.missao_id = q.missao_id
                              AND (r.criado_em AT TIME ZONE 'America/Sao_Paulo')::date = a.t::date)
      || '. urgentes ' || (SELECT count(*) FROM ml.recados r WHERE r.missao_id = q.missao_id AND r.urgente
                            AND (r.criado_em AT TIME ZONE 'America/Sao_Paulo')::date = a.t::date)
      || '. pessoas atendidas hoje ' || (SELECT count(DISTINCT m.contato_id) FROM ml.mensagens m JOIN ml.contatos kk ON kk.id = m.contato_id
                            WHERE kk.missao_id = q.missao_id AND m.direcao = 'entrada'
                              AND (m.criada_em AT TIME ZONE 'America/Sao_Paulo')::date = a.t::date)
    ELSE
         'a contatar ' || count(*) FILTER (WHERE k.estado = 'a_contatar')
      || '. contatados ' || count(*) FILTER (WHERE k.estado = 'contatado')
      || '. responderam ' || count(*) FILTER (WHERE k.estado = 'respondeu')
      || '. com proposta ' || count(*) FILTER (WHERE k.estado = 'proposta_recebida')
      || '. querem fechar ' || count(*) FILTER (WHERE k.estado = 'quer_fechar')
      || '. precisam de você ' || count(*) FILTER (WHERE k.estado = 'precisa_do_jean')
      || '. sem resposta ' || count(*) FILTER (WHERE k.estado = 'sem_resposta')
      || '. saíram ' || count(*) FILTER (WHERE k.estado = 'saiu')
      || '. não atendem ' || count(*) FILTER (WHERE k.estado = 'nao_atende')
      || '. mensagens retidas em 24 horas ' || (SELECT count(*) FROM ml.mensagens m JOIN ml.contatos kk ON kk.id = m.contato_id
                                           WHERE kk.missao_id = q.missao_id AND m.estado = 'retida'
                                             AND m.criada_em > now() - interval '24 hours')
    END
  FROM pedidas q CROSS JOIN agora a LEFT JOIN ml.contatos k ON k.missao_id = q.missao_id
  WHERE q.hora = extract(hour FROM a.t)::int
    AND NOT EXISTS (SELECT 1 FROM ml.avisos v WHERE v.missao_id = q.missao_id AND v.evento = 'resumo'
                    AND (v.enviado_em AT TIME ZONE 'America/Sao_Paulo')::date = a.t::date)
  GROUP BY q.missao_id, a.t
  ORDER BY q.missao_id;
$fn$;
COMMENT ON FUNCTION ml.missoes_para_resumo() IS 'Workflow 31: as missões com resumo pedido, na hora escolhida, uma vez por dia; só a contagem, sem conversa, com quem não atende à parte; na secretária, os recados do dia; com o resumo do dia ligado, nenhuma (DEC-088, DEC-110, DEC-175, DEC-262).';

-- A ml.aviso_vai_agora do 013: com o resumo do dia ligado, o resumo por missão para, e o "só no resumo" deixaria o
-- Jean sem saber de quem quer fechar ou precisa dele. Então, com ele ligado, só o "não me avise" segura (DEC-262).
CREATE OR REPLACE FUNCTION ml.aviso_vai_agora(p_evento text, p_missao bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN p_evento NOT IN ('quer_fechar', 'precisa_do_jean', 'mensagem_depois_do_parecer', 'parecer_pronto', 'lead', 'recado') OR p_missao IS NULL THEN true
    WHEN EXISTS (SELECT 1 FROM ml.touch_points t WHERE t.nome = 'geral.resumo_dia' AND t.ligado AND t.construido) THEN
      NOT COALESCE((SELECT ml.simplificar(p.preferencia) ~ '(nao (me )?avis|nao precisa (me )?avis|sem avis)'
                    FROM ml.avisos_preferencias p WHERE p.missao_id = p_missao), false)
    ELSE NOT COALESCE((SELECT ml.simplificar(p.preferencia) ~ '(nao (me )?avis|nao precisa (me )?avis|sem avis|so (no |pelo |por )?resumo|apenas (no |pelo |por )?resumo)'
                       FROM ml.avisos_preferencias p WHERE p.missao_id = p_missao), false)
  END;
$fn$;
COMMENT ON FUNCTION ml.aviso_vai_agora(text, bigint) IS 'Workflow 30: o aviso que segue a preferência da missão (quer fechar, precisa do Jean, lead, recado, mensagem depois do parecer, parecer pronto) vai agora? Os de trava e o recado urgente vão sempre; com o resumo do dia ligado, o "só no resumo" não segura mais (DEC-088, DEC-104, DEC-110, DEC-262).';

REVOKE ALL ON FUNCTION ml.aviso_vai_agora(text, bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.marca_do_contato(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.resumo_do_dia(date) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.respostas_vencidas(date) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.resumo_da_semana(date) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.frases_da_semana(date) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.resumos_a_mandar(timestamptz) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.missoes_para_resumo() FROM PUBLIC;
