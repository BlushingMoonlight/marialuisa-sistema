-- 205_estado_da_rxsync_respostas.sql — As respostas do Jean à Q-161, à Q-162 e à Q-163 na pergunta à RXSync (DEC-441,
-- DEC-439, trava 132; seção 3.22 de docs/fluxo/negocios.md).
--
-- Quem usa: o gatilho `estado_rxsync_antes` da ml.retomadas, o workflow 97 ("API - Ler estado da RXSync", pela
--   ml.estado_rxsync_resultado) e o resumo do dia (o 31 e o 30, pela ml.resumo_do_dia).
-- Pode rodar de novo: sim. DROP CONSTRAINT IF EXISTS antes do ADD, CREATE OR REPLACE e UPDATE do texto.
--
-- O que é: tudo só com o touch point `rxsync.estado` ligado; desligado, nada muda no que sai hoje.
--   - Q-161: no `teste.acabando`, além de "No ar", param as etapas "Aguardando dados" e "Em implantação" (já contratou:
--     `ja_tem`) e "Cancelada" e "Dados apagados" (já saiu: `ja_saiu`). As outras seguem como hoje.
--   - Q-162: o `whatsapp.caiu` (o caso do papel 2 da queda da conexão) também pergunta, e só ele além dos dois de antes
--     (nem o lead, nem os outros casos das clínicas). Para quando a RXSync devolve `whatsapp_conectado` igual a true
--     (o campo do contrato do `POST /webhook/maria/estado`): a queda já foi resolvida (`ja_voltou`), como o
--     `whatsapp.voltou` já faz. Qualquer outro valor, ou o campo ausente, segue como hoje.
--   - Q-163: o resumo do dia leva, por marca, só a contagem dos casos que pararam hoje pela resposta da RXSync
--     (`parados_pelo_estado`); nada de aviso a cada vez, nada do caso nem da clínica.
--   - A resposta continua dado, nunca ordem: só campos fixos com valores fixos, e só a decisão é guardada.
-- Muda dado: só o texto do touch point. Nada é apagado.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. As decisões novas ----------
ALTER TABLE ml.retomadas DROP CONSTRAINT IF EXISTS retomadas_estado_rxsync_check;
ALTER TABLE ml.retomadas ADD CONSTRAINT retomadas_estado_rxsync_check
  CHECK (estado_rxsync IN ('esperando', 'seguir', 'ja_tem', 'ja_saiu', 'ja_pagou', 'ja_voltou', 'sem_resposta', 'erro'));
COMMENT ON COLUMN ml.retomadas.estado_rxsync IS 'A pergunta à RXSync antes do caso (DEC-439, DEC-441, trava 132): esperando (o caso está segurado), seguir (a resposta não mudou nada), ja_tem (No ar, Aguardando dados ou Em implantação: o teste acabando parou), ja_saiu (Cancelada ou Dados apagados: o teste acabando parou), ja_pagou (a cobrança está em dia: a cobrança parou), ja_voltou (o WhatsApp conectado: a queda parou), sem_resposta (404, 503, desligado ou 15 minutos sem decisão: segue como hoje) ou erro (400, 401 ou fora do contrato: segue como hoje, e o 01 avisa). Nunca a resposta. Vazio: não perguntou.';

UPDATE ml.touch_points
SET o_que = 'perguntar à RXSync o estado da clínica antes do teste acabando, da cobrança e do WhatsApp que caiu (DEC-439, DEC-441)'
WHERE nome = 'rxsync.estado';

-- ---------- 2. Segurar o caso enquanto pergunta: com o WhatsApp que caiu (Q-162) ----------
CREATE OR REPLACE FUNCTION ml.estado_rxsync_antes()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.marca = 'rxsync' AND NEW.gatilho IN ('teste.acabando', 'cobranca.atrasada', 'whatsapp.caiu') AND ml.touch_point_ligado('rxsync.estado')
     AND EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = NEW.contato_id AND k.marca = 'rxsync' AND k.papel_negocio = 2
                   AND COALESCE(k.ref_externa, '') ~ '^[A-Za-z0-9._-]{1,80}$') THEN
    NEW.estado_rxsync := 'esperando';
    -- A vez espera a decisão, no máximo 15 minutos (a ml.estados_a_consultar solta depois disso).
    NEW.proximo_em := GREATEST(COALESCE(NEW.proximo_em, now()), now() + interval '15 minutes');
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.estado_rxsync_antes() IS 'Gatilho da ml.retomadas (DEC-439, DEC-441, trava 132): com o rxsync.estado ligado, o teste acabando, a cobrança e o WhatsApp que caiu da clínica cliente da RXSync (o papel 2, com o código) esperam a pergunta à RXSync, no máximo 15 minutos.';
REVOKE ALL ON FUNCTION ml.estado_rxsync_antes() FROM PUBLIC;

-- ---------- 3. A decisão pela resposta: as etapas da Q-161 e o WhatsApp da Q-162 ----------
CREATE OR REPLACE FUNCTION ml.estado_rxsync_resultado(p_retomada bigint, p_codigo integer, p_corpo jsonb)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; k ml.contatos; v text;
BEGIN
  SELECT * INTO r FROM ml.retomadas WHERE id = p_retomada FOR UPDATE;
  IF NOT FOUND OR r.estado_rxsync IS DISTINCT FROM 'esperando' THEN RETURN 'ignorado'; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = r.contato_id;
  v := CASE
    -- Só o papel 2 da RXSync (trava 82): outro contato nunca decide por aqui.
    WHEN k.id IS NULL OR k.marca IS DISTINCT FROM 'rxsync' OR k.papel_negocio IS DISTINCT FROM 2 THEN 'sem_resposta'
    -- A resposta certa: a clínica perguntada, por campos fixos e valores fixos. Nada do texto vira ordem.
    WHEN p_codigo = 200 AND jsonb_typeof(p_corpo) = 'object' AND p_corpo->>'tipo' = 'clinica' AND p_corpo->>'ref' = k.ref_externa THEN
      CASE WHEN r.gatilho = 'teste.acabando' AND p_corpo->>'etapa' IN ('No ar', 'Aguardando dados', 'Em implantação') THEN 'ja_tem'
           WHEN r.gatilho = 'teste.acabando' AND p_corpo->>'etapa' IN ('Cancelada', 'Dados apagados') THEN 'ja_saiu'
           WHEN r.gatilho = 'cobranca.atrasada' AND p_corpo->>'cobranca' = 'em_dia' THEN 'ja_pagou'
           -- Só o booleano true; o texto "true", o nulo e o campo ausente seguem como hoje.
           WHEN r.gatilho = 'whatsapp.caiu' AND p_corpo->'whatsapp_conectado' = 'true'::jsonb THEN 'ja_voltou'
           ELSE 'seguir' END
    -- O 429, o 5xx (menos o 503) e a falta de resposta: de novo no minuto seguinte, até os 15 minutos.
    WHEN COALESCE(p_codigo, 0) = 0 OR p_codigo = 429 OR (p_codigo >= 500 AND p_codigo <> 503) THEN 'esperando'
    -- O 404 (a RXSync não conhece ou não é da Maria) e o 503 (desligada): segue como hoje, sem supor nada.
    WHEN p_codigo IN (404, 503) THEN 'sem_resposta'
    -- O 400, o 401 e a resposta fora do contrato: segue como hoje, e o 97 para com erro.
    ELSE 'erro' END;
  IF v = 'esperando' THEN RETURN 'tentar_de_novo'; END IF;
  IF v IN ('ja_tem', 'ja_saiu', 'ja_pagou', 'ja_voltou') THEN
    UPDATE ml.retomadas SET estado_rxsync = v, estado = 'parada', motivo = 'resolvido', acabou_em = now() WHERE id = r.id;
  ELSE
    UPDATE ml.retomadas SET estado_rxsync = v, proximo_em = LEAST(proximo_em, now()) WHERE id = r.id;
  END IF;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.estado_rxsync_resultado(bigint, integer, jsonb) IS 'Workflow 97 (DEC-439, DEC-441, trava 132): a decisão pela resposta da RXSync, sem guardar a resposta. 200 da clínica perguntada: o teste acabando para em No ar, Aguardando dados e Em implantação (ja_tem) e em Cancelada e Dados apagados (ja_saiu), a cobrança para se está em_dia (ja_pagou), o WhatsApp que caiu para se whatsapp_conectado é true (ja_voltou), o resto segue; 404 e 503 seguem como hoje (sem_resposta); 429, 5xx e sem resposta tentam de novo; 400, 401 e o fora do contrato seguem como hoje e devolvem erro.';
REVOKE ALL ON FUNCTION ml.estado_rxsync_resultado(bigint, integer, jsonb) FROM PUBLIC;

-- ---------- 4. O resumo do dia: a contagem dos casos parados pela RXSync (Q-163) ----------
-- A do 094, com o `parados_pelo_estado` por marca (só o número; o 30 escreve a linha).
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
            'parados_pelo_estado', COALESCE((SELECT n FROM parados_pelo_estado WHERE marca = mc.marca), 0),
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

COMMENT ON FUNCTION ml.resumo_do_dia(date) IS 'O resumo do dia (seção 7.10, DEC-262): por marca, só números (o site e onde, as abordadas, as retomadas, os casos das clínicas parados pela resposta da RXSync (DEC-441), as reuniões, as perguntas que esperam o Jean, as seguradas, as pausadas com mensagem esperando) e as frentes que andaram; nunca texto de conversa. As boas-vindas e o chat não contam como retomada (DEC-276, DEC-284).';
REVOKE ALL ON FUNCTION ml.resumo_do_dia(date) FROM PUBLIC;
