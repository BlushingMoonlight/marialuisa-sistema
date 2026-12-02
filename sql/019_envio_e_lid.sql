-- 019_envio_e_lid.sql — O envio sem duplicata e o contato que só aparece pelo LID.
--
-- O que é: a correção dos itens 3 e 13 da revisão independente da Fase 2 (DEC-120).
-- Quem usa: o 22 (ml.reservar_envio, ml.marcar_enviada, ml.falha_no_envio, ml.envios_presos), o 20
--   (ml.numero_pelo_lid, ml.avisar_sem_numero) e o 17 (ml.envios_da_ordem).
-- Pode rodar de novo: sim. IF NOT EXISTS, CREATE OR REPLACE, e a restrição refeita com o mesmo texto.
-- O que muda:
--   (1) a mensagem é marcada "enviando" antes de ir à Evolution: a rodada seguinte não a pega de novo;
--   (2) o que a Evolution devolve (o id da mensagem e, se vier, o LID do contato) fica gravado com a mensagem enviada;
--   (3) a Evolution recusou (com resposta): volta à fila, até a terceira vez; a Evolution não respondeu (o tempo acabou)
--       ou o 22 parou no meio (presa em "enviando" por 10 minutos): a mensagem fica retida como "envio incerto" e o Jean
--       é avisado, em vez de sair de novo e chegar duas vezes;
--   (4) o LID do contato (o identificador interno do WhatsApp), guardado embaralhado (HMAC) no envio, casa a mensagem
--       que chega só com o LID, sem o telefone, com o contato: o "PARE" dele vale, e a conversa segue; sem casar, o
--       Jean recebe o aviso "uma mensagem sem o número" uma vez por dia por LID.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. As colunas, a tabela e a restrição
-- ---------------------------------------------------------------------------------------------------------------
ALTER TABLE ml.mensagens DROP CONSTRAINT IF EXISTS mensagens_estado_check;
ALTER TABLE ml.mensagens ADD CONSTRAINT mensagens_estado_check
  CHECK (estado IN ('recebida','sem_resposta_ia','na_fila','enviando','enviada','retida','descartada'));
ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS evolution_id text CHECK (evolution_id ~ '^[A-Za-z0-9_-]{1,100}$');
COMMENT ON COLUMN ml.mensagens.evolution_id IS 'O id que a Evolution deu à mensagem enviada (DEC-120).';
ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS lid_hmac text CHECK (lid_hmac ~ '^[0-9a-f]{64}$');
COMMENT ON COLUMN ml.contatos.lid_hmac IS 'O LID do contato (o identificador interno do WhatsApp), embaralhado com a chave do servidor como o número (trava 1), visto na resposta da Evolution a um envio (DEC-120).';
CREATE INDEX IF NOT EXISTS contatos_lid ON ml.contatos (lid_hmac) WHERE lid_hmac IS NOT NULL;
CREATE TABLE IF NOT EXISTS ml.sem_numero_avisados (
  lid_hmac text NOT NULL CHECK (lid_hmac ~ '^[0-9a-f]{64}$'),
  dia      date NOT NULL,
  PRIMARY KEY (lid_hmac, dia)
);
COMMENT ON TABLE  ml.sem_numero_avisados IS 'O dia em que o Jean foi avisado de uma mensagem só com o LID, sem casar com um contato: um aviso por LID por dia (DEC-120). Sai em 2 dias.';
COMMENT ON COLUMN ml.sem_numero_avisados.lid_hmac IS 'O LID, embaralhado.';
COMMENT ON COLUMN ml.sem_numero_avisados.dia IS 'O dia do aviso, no horário de Brasília.';

-- ---------------------------------------------------------------------------------------------------------------
-- 2. O envio (o 22)
-- ---------------------------------------------------------------------------------------------------------------
-- Antes de mandar: a mensagem pode sair agora (ml.antes_de_mandar) e passa a "enviando", numa só consulta.
CREATE OR REPLACE FUNCTION ml.reservar_envio(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NOT ml.antes_de_mandar(p_mensagem) THEN RETURN false; END IF;
  UPDATE ml.mensagens SET estado = 'enviando', enviando_em = now() WHERE id = p_mensagem AND estado = 'na_fila';
  RETURN FOUND;
END
$fn$;
COMMENT ON FUNCTION ml.reservar_envio(bigint) IS 'Workflow 22: a mensagem pode sair agora e passa a "enviando" antes de ir à Evolution; a rodada seguinte não a pega de novo (DEC-120).';

-- A Evolution aceitou: enviada, com o id dela e, se veio, o LID do contato.
CREATE OR REPLACE FUNCTION ml.marcar_enviada(p_mensagem bigint, p_evolution_id text, p_lid_hmac text)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now(),
         evolution_id = CASE WHEN p_evolution_id ~ '^[A-Za-z0-9_-]{1,100}$' THEN p_evolution_id END
  WHERE id = p_mensagem AND estado IN ('na_fila', 'enviando');
  UPDATE ml.contatos k SET estado = 'contatado'
  FROM ml.mensagens m WHERE m.id = p_mensagem AND k.id = m.contato_id AND k.estado = 'a_contatar';
  IF COALESCE(p_lid_hmac, '') ~ '^[0-9a-f]{64}$' THEN
    UPDATE ml.contatos k SET lid_hmac = p_lid_hmac
    FROM ml.mensagens m WHERE m.id = p_mensagem AND k.id = m.contato_id AND k.tipo <> 'grupo'
      AND k.lid_hmac IS DISTINCT FROM p_lid_hmac;
  END IF;
END
$fn$;
COMMENT ON FUNCTION ml.marcar_enviada(bigint, text, text) IS 'Workflow 22: a mensagem saiu, com o id da Evolution; o contato a contatar passa a contatado; o LID do contato fica guardado, embaralhado (DEC-120).';

-- A de sempre (uma só entrada), que também aceita a mensagem "enviando".
CREATE OR REPLACE FUNCTION ml.marcar_enviada(p_mensagem bigint)
RETURNS void
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT ml.marcar_enviada(p_mensagem, NULL, NULL); $fn$;
COMMENT ON FUNCTION ml.marcar_enviada(bigint) IS 'Workflow 22: a mensagem saiu (sem o id da Evolution).';

-- A Evolution não aceitou. Com resposta dela (um erro claro): volta à fila e tenta na rodada seguinte; na terceira
-- vez, retém. Sem resposta (o tempo acabou, a conexão caiu no meio): a mensagem pode ter saído, então fica retida como
-- "envio incerto" e o Jean confere, em vez de sair de novo. Devolve { retida, motivo }.
CREATE OR REPLACE FUNCTION ml.falha_no_envio(p_mensagem bigint, p_erro text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem AND estado IN ('na_fila', 'enviando') FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('retida', false); END IF;
  IF COALESCE(p_erro, '') ~* '(timeout|timed out|etimedout|esockettimedout|econnaborted|econnreset|socket hang up|aborted)' THEN
    UPDATE ml.mensagens SET estado = 'retida', motivo = 'envio_incerto' WHERE id = m.id;
    RETURN jsonb_build_object('retida', true, 'motivo', 'envio_incerto');
  END IF;
  IF m.tentativas >= 3 THEN
    UPDATE ml.mensagens SET estado = 'retida', motivo = 'falha_no_envio' WHERE id = m.id;
    RETURN jsonb_build_object('retida', true, 'motivo', 'falha_no_envio');
  END IF;
  UPDATE ml.mensagens SET estado = 'na_fila' WHERE id = m.id;
  RETURN jsonb_build_object('retida', false);
END
$fn$;
COMMENT ON FUNCTION ml.falha_no_envio(bigint, text) IS 'Workflow 22: a Evolution recusou (volta à fila; retida na terceira) ou não respondeu (retida como envio incerto, sem sair de novo) (DEC-120).';

-- A cada rodada: a mensagem que ficou em "enviando" por mais de 10 minutos (o 22 parou no meio) fica retida como envio
-- incerto, e o 22 avisa o Jean.
CREATE OR REPLACE FUNCTION ml.envios_presos()
RETURNS TABLE (mensagem_id bigint, missao_id bigint)
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  UPDATE ml.mensagens m SET estado = 'retida', motivo = 'envio_incerto'
  FROM ml.contatos k
  WHERE m.estado = 'enviando' AND m.enviando_em < now() - interval '10 minutes' AND k.id = m.contato_id
  RETURNING m.id, k.missao_id;
$fn$;
COMMENT ON FUNCTION ml.envios_presos() IS 'Workflow 22: a mensagem presa em "enviando" por 10 minutos vira envio incerto, retida, e o Jean é avisado (DEC-120).';

-- ---------------------------------------------------------------------------------------------------------------
-- 3. O LID (o 20)
-- ---------------------------------------------------------------------------------------------------------------
-- O número (embaralhado) do contato que tem este LID, do envio mais recente; ou NULL.
CREATE OR REPLACE FUNCTION ml.numero_pelo_lid(p_lid_hmac text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT k.numero_hmac FROM ml.contatos k
  WHERE COALESCE(p_lid_hmac, '') ~ '^[0-9a-f]{64}$' AND k.lid_hmac = p_lid_hmac AND k.numero_hmac ~ '^[0-9a-f]{64}$'
  ORDER BY k.ativo DESC, k.id DESC LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.numero_pelo_lid(text) IS 'Workflow 20: o número embaralhado do contato com este LID, para a mensagem que chega sem o telefone (DEC-120).';

-- O aviso da mensagem sem o número, uma vez por dia por LID (sem LID, uma vez por dia no total).
CREATE OR REPLACE FUNCTION ml.avisar_sem_numero(p_lid_hmac text)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer; v_lid text := CASE WHEN COALESCE(p_lid_hmac, '') ~ '^[0-9a-f]{64}$' THEN p_lid_hmac ELSE repeat('0', 64) END;
BEGIN
  DELETE FROM ml.sem_numero_avisados WHERE dia < (now() AT TIME ZONE 'America/Sao_Paulo')::date - 2;
  INSERT INTO ml.sem_numero_avisados (lid_hmac, dia) VALUES (v_lid, (now() AT TIME ZONE 'America/Sao_Paulo')::date)
  ON CONFLICT DO NOTHING;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n = 1;
END
$fn$;
COMMENT ON FUNCTION ml.avisar_sem_numero(text) IS 'Workflow 20: o aviso da mensagem só com o LID, sem casar com um contato, uma vez por dia por LID (DEC-120).';

-- ---------------------------------------------------------------------------------------------------------------
-- 4. A mensagem "enviando" conta como na fila (as do 010)
-- ---------------------------------------------------------------------------------------------------------------
-- A ml.mensagem_repetida do 010.
CREATE OR REPLACE FUNCTION ml.mensagem_repetida(p_contatos jsonb, p_mensagem text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH alvo AS (SELECT CASE WHEN (e->>'contato_id') ~ '^[0-9]{1,18}$' THEN (e->>'contato_id')::bigint END AS id
                FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_contatos) = 'array' THEN p_contatos ELSE '[]' END) e),
       achou AS (SELECT a.id, (SELECT bool_or(x.estado = 'enviada') FROM ml.mensagens x
                               WHERE x.contato_id = a.id AND x.direcao = 'saida' AND x.estado IN ('na_fila', 'enviando', 'enviada')
                                 AND x.criada_em > now() - interval '30 minutes'
                                 AND ml.limpar_sinais(x.texto) = ml.limpar_sinais(p_mensagem)) AS saiu
                 FROM alvo a)
  SELECT CASE WHEN NOT EXISTS (SELECT 1 FROM achou) OR COALESCE(btrim(p_mensagem), '') = '' THEN NULL
              WHEN EXISTS (SELECT 1 FROM achou WHERE saiu IS NULL) THEN NULL
              WHEN bool_and(saiu) THEN 'enviada' ELSE 'ja_na_fila' END
  FROM achou;
$fn$;
COMMENT ON FUNCTION ml.mensagem_repetida(jsonb, text) IS 'Workflows 10 e 17: a mesma mensagem já foi (enviada) ou está para ir (ja_na_fila) aos mesmos contatos nos últimos 30 minutos (trava 35, DEC-099); a que está saindo agora conta como na fila (DEC-120).';


-- A ml.descartar_repetidas do 010.
CREATE OR REPLACE FUNCTION ml.descartar_repetidas()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'repetida'
  WHERE m.estado = 'na_fila' AND m.direcao = 'saida' AND m.lote_id IS NOT NULL
    AND (m.enviando_em IS NULL OR m.enviando_em < now() - interval '2 minutes')
    AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'saida' AND e.id < m.id
                  AND e.estado IN ('na_fila', 'enviando', 'enviada') AND e.criada_em > m.criada_em - interval '30 minutes'
                  AND ml.limpar_sinais(e.texto) = ml.limpar_sinais(m.texto));
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.descartar_repetidas() IS 'Tira da fila a mensagem de lote igual a uma anterior do mesmo contato, dos 30 minutos antes dela (a ordem repetida, DEC-099; também a que está saindo, DEC-120).';


-- A ml.envios_da_ordem do 010.
CREATE OR REPLACE FUNCTION ml.envios_da_ordem(p_ponto bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH c AS (SELECT x.quando, x.missao_id FROM ml.comandos x WHERE x.id > COALESCE(p_ponto, 0) AND x.feito ORDER BY x.id LIMIT 1),
       g AS (SELECT * FROM ml.estado_geral WHERE id),
       m AS (SELECT y.estado, COALESCE(k.nome, 'o contato') AS nome,
                    CASE WHEN y.estado = 'enviando' THEN 'saindo'
                         WHEN y.estado <> 'na_fila' THEN y.estado
                         WHEN (SELECT parado FROM g) THEN 'esperando:parar_tudo'
                         WHEN NOT (SELECT numero_no_ar FROM g) THEN 'esperando:numero_fora'
                         WHEN NOT l.liberado THEN 'esperando:aprovacao'
                         WHEN mi.estado = 'encerrada' AND l.tipo <> 'agradecimento' THEN 'esperando:missao_encerrada'
                         WHEN mi.estado NOT IN ('em_andamento', 'encerrada')
                              AND NOT (l.tipo = 'recado' AND mi.estado IN ('pausada', 'parecer_pronto')) THEN 'esperando:missao_' || mi.estado
                         WHEN NOT ml.sai_na_hora(y.id) THEN 'horario'
                         ELSE 'saindo' END AS sit
             FROM ml.mensagens y JOIN ml.lotes l ON l.id = y.lote_id JOIN ml.contatos k ON k.id = y.contato_id
               JOIN ml.missoes mi ON mi.id = l.missao_id, c
             WHERE l.missao_id = c.missao_id AND l.criado_em = c.quando)
  SELECT jsonb_build_object(
    'enviadas', COALESCE((SELECT jsonb_agg(DISTINCT nome) FROM m WHERE sit = 'enviada'), '[]'),
    'saindo', COALESCE((SELECT jsonb_agg(DISTINCT nome) FROM m WHERE sit = 'saindo'), '[]'),
    'horario', COALESCE((SELECT jsonb_agg(DISTINCT nome) FROM m WHERE sit = 'horario'), '[]'),
    'esperando', COALESCE((SELECT jsonb_agg(DISTINCT nome) FROM m WHERE sit LIKE 'esperando:%'), '[]'),
    'espera_motivo', (SELECT min(substr(sit, 11)) FROM m WHERE sit LIKE 'esperando:%'),
    'retidas', COALESCE((SELECT jsonb_agg(DISTINCT nome) FROM m WHERE sit = 'retida'), '[]'),
    'descartadas', COALESCE((SELECT jsonb_agg(DISTINCT nome) FROM m WHERE sit = 'descartada'), '[]'));
$fn$;
COMMENT ON FUNCTION ml.envios_da_ordem(bigint) IS 'Workflow 17: das mensagens que a ordem pôs na fila, os nomes de quem já recebeu, de quem está recebendo, de quem espera o horário ou outra coisa (com o motivo) e de quem não vai receber (DEC-081, DEC-098); a que está saindo agora conta como saindo (DEC-120).';


REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.ler_estado() TO ml_leitura;
GRANT EXECUTE ON FUNCTION ml.ler_conversa(bigint) TO ml_leitura;
