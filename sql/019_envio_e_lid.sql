-- 019_envio_e_lid.sql — O envio sem duplicata e o contato que só aparece pelo LID.
--
-- O que é: a correção dos itens 3 e 13 da revisão independente da Fase 2 (DEC-120).
-- Quem usa: o 22 (ml.reservar_envio, ml.marcar_enviada, ml.falha_no_envio, ml.envios_presos) e o 20
--   (ml.numero_pelo_lid, ml.avisar_sem_numero).
-- Pode rodar de novo: sim. IF NOT EXISTS e CREATE OR REPLACE.
-- O que muda:
--   (1) a mensagem é reservada antes de ir à Evolution: continua "na fila" (as travas de ordem e de ritmo a enxergam
--       como sempre), mas com a última tentativa (tentou_em) no infinito, e a rodada seguinte não a pega de novo;
--   (2) o que a Evolution devolve (o id da mensagem e, se vier, o LID do contato) fica gravado com a mensagem enviada;
--   (3) a Evolution recusou (com resposta): volta à fila, até a terceira vez; a Evolution não respondeu (o tempo acabou)
--       ou o 22 parou no meio (reservada há mais de 5 minutos): a mensagem fica retida como "envio incerto" e o Jean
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
-- Antes de mandar: a mensagem pode sair agora (ml.antes_de_mandar) e fica reservada, numa só consulta. Ela continua
-- "na fila", com o envio de agora (enviando_em), e as travas de ordem e de ritmo a enxergam como sempre; a última
-- tentativa (tentou_em) vai para o infinito, e a ml.fila_para_enviar, que só pega o que foi tentado há mais de 5
-- minutos, não a pega de novo.
CREATE OR REPLACE FUNCTION ml.reservar_envio(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NOT ml.antes_de_mandar(p_mensagem) THEN RETURN false; END IF;
  UPDATE ml.mensagens SET tentou_em = 'infinity', enviando_em = now()
  WHERE id = p_mensagem AND estado = 'na_fila' AND tentou_em IS DISTINCT FROM 'infinity'::timestamptz;
  RETURN FOUND;
END
$fn$;
COMMENT ON FUNCTION ml.reservar_envio(bigint) IS 'Workflow 22: a mensagem pode sair agora e fica reservada (a última tentativa no infinito) antes de ir à Evolution; a rodada seguinte não a pega de novo (DEC-120).';

-- A Evolution aceitou: enviada, com o id dela e, se veio, o LID do contato.
CREATE OR REPLACE FUNCTION ml.marcar_enviada(p_mensagem bigint, p_evolution_id text, p_lid_hmac text)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now(),
         evolution_id = CASE WHEN p_evolution_id ~ '^[A-Za-z0-9_-]{1,100}$' THEN p_evolution_id END
  WHERE id = p_mensagem AND estado = 'na_fila';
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

-- A de sempre (uma só entrada).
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
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem AND estado = 'na_fila' FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('retida', false); END IF;
  -- O erro vem como o código, a mensagem e a situação HTTP (nunca o texto da mensagem). 502 e 504: o proxy na frente
  -- da Evolution desistiu de esperar, e a mensagem pode ter saído.
  IF COALESCE(p_erro, '') ~* '(timeout|timed out|etimedout|esockettimedout|econnaborted|econnreset|socket hang up|aborted|(^|[^0-9])50[24]([^0-9]|$))' THEN
    UPDATE ml.mensagens SET estado = 'retida', motivo = 'envio_incerto' WHERE id = m.id;
    RETURN jsonb_build_object('retida', true, 'motivo', 'envio_incerto');
  END IF;
  IF m.tentativas >= 3 THEN
    UPDATE ml.mensagens SET estado = 'retida', motivo = 'falha_no_envio' WHERE id = m.id;
    RETURN jsonb_build_object('retida', true, 'motivo', 'falha_no_envio');
  END IF;
  -- Volta à fila: a rodada de daqui a 5 minutos a pega de novo.
  UPDATE ml.mensagens SET tentou_em = now() WHERE id = m.id;
  RETURN jsonb_build_object('retida', false);
END
$fn$;
COMMENT ON FUNCTION ml.falha_no_envio(bigint, text) IS 'Workflow 22: a Evolution recusou (volta à fila; retida na terceira) ou não respondeu (retida como envio incerto, sem sair de novo) (DEC-120).';

-- A cada rodada: a mensagem reservada há mais de 5 minutos (o 22 parou no meio, ou o "Marcar enviada" falhou; os mesmos 5 minutos em
-- que a trava de ordem segura as outras do contato) fica
-- retida como envio incerto, e o 22 avisa o Jean.
CREATE OR REPLACE FUNCTION ml.envios_presos()
RETURNS TABLE (mensagem_id bigint, missao_id bigint)
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  UPDATE ml.mensagens m SET estado = 'retida', motivo = 'envio_incerto'
  FROM ml.contatos k
  WHERE m.estado = 'na_fila' AND m.tentou_em = 'infinity'::timestamptz AND m.enviando_em < now() - interval '5 minutes'
    AND k.id = m.contato_id
  RETURNING m.id, k.missao_id;
$fn$;
COMMENT ON FUNCTION ml.envios_presos() IS 'Workflow 22: a mensagem reservada há mais de 5 minutos vira envio incerto, retida, e o Jean é avisado (DEC-120).';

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

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.ler_estado() TO ml_leitura;
GRANT EXECUTE ON FUNCTION ml.ler_conversa(bigint) TO ml_leitura;

-- A ml.pode_reavaliar do 009, sem a reservada: a "mudar janela" e as ordens na hora não desfazem uma reserva (a
-- mensagem que foi à Evolution e não teve resposta não volta para a fila, nem depois dos 2 minutos).
CREATE OR REPLACE FUNCTION ml.pode_reavaliar(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT m.estado = 'na_fila' AND m.direcao = 'saida'
                     AND m.tentou_em IS DISTINCT FROM 'infinity'::timestamptz
                     AND (m.enviando_em IS NULL OR m.enviando_em < now() - interval '2 minutes')
                   FROM ml.mensagens m WHERE m.id = p_mensagem), false);
$fn$;
COMMENT ON FUNCTION ml.pode_reavaliar(bigint) IS 'A mensagem está na fila, não está sendo enviada nem reservada: pode voltar para a frente da fila (DEC-093, DEC-094, DEC-120).';
