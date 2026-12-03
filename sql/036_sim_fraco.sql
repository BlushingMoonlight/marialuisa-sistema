-- 036_sim_fraco.sql — O sim fraco e o joinha só depois do "Pode?" (as respostas do Jean às Q-057 e Q-058).
--
-- O que é: a DEC-154 e a DEC-155. O sim fraco ("ok", "beleza", "certo", "show" e o joinha) só confirma a ordem que
--   espera se o "Pode?" dela foi a última mensagem que ela mandou ao Jean pelo WhatsApp; se depois saiu outra (uma
--   resposta do 17 ou um aviso do 30), ela pergunta de novo, e a ordem continua esperando. O sim forte ("pode", "manda",
--   "sim", "confirmo") vale nos 15 minutos, como antes.
-- Quem usa: o 17 (ml.anotar_ao_jean depois de cada mensagem ao Jean; ml.confirmar_ultima_ordem com o sim forte ou
--   fraco) e o 30 (os avisos já ficam em ml.avisos).
-- Pode rodar de novo: sim. IF NOT EXISTS, CREATE OR REPLACE e DROP FUNCTION IF EXISTS.
-- O que muda: a ml.confirmar_ultima_ordem do 029 ganha o parâmetro p_forte (padrão: forte, para o 17 de antes da
--   publicação continuar funcionando no minuto entre o SQL e o workflow).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE TABLE IF NOT EXISTS ml.ultima_ao_jean (
  um       smallint    PRIMARY KEY DEFAULT 1 CHECK (um = 1),
  em       timestamptz NOT NULL,
  era_pode boolean     NOT NULL,
  msg_id   text        CHECK (length(msg_id) <= 100)
);
COMMENT ON TABLE  ml.ultima_ao_jean IS 'A última mensagem que o 17 mandou ao Jean pelo WhatsApp: quando e se era um "Pode?" (DEC-154). Sem o texto.';
COMMENT ON COLUMN ml.ultima_ao_jean.msg_id IS 'O id da mensagem na Evolution, para a reação de joinha valer só no "Pode?" (DEC-155).';
COMMENT ON COLUMN ml.ultima_ao_jean.um IS 'Sempre 1: a tabela tem uma linha só.';
COMMENT ON COLUMN ml.ultima_ao_jean.em IS 'Quando saiu.';
COMMENT ON COLUMN ml.ultima_ao_jean.era_pode IS 'Se era o "Pode?" de uma ordem (ou a pergunta de novo sobre ela).';

-- O 17, depois de cada mensagem ao Jean.
CREATE OR REPLACE FUNCTION ml.anotar_ao_jean(p_era_pode boolean, p_msg_id text DEFAULT NULL)
RETURNS void
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  INSERT INTO ml.ultima_ao_jean (um, em, era_pode, msg_id) VALUES (1, now(), COALESCE(p_era_pode, false), left(NULLIF(p_msg_id, ''), 100))
  ON CONFLICT (um) DO UPDATE SET em = EXCLUDED.em, era_pode = EXCLUDED.era_pode, msg_id = EXCLUDED.msg_id;
$fn$;
COMMENT ON FUNCTION ml.anotar_ao_jean(boolean, text) IS 'Workflow 17: anota a última mensagem ao Jean, sem o texto, e se era um "Pode?" (DEC-154).';

-- O "Pode?" da ordem (criada em p_desde) foi a última mensagem dela ao Jean pelo WhatsApp: nenhuma resposta do 17
-- depois dele e nenhum aviso do 30 pelo WhatsApp depois dele (o e-mail não conta: não é a conversa do WhatsApp).
CREATE OR REPLACE FUNCTION ml.pode_foi_a_ultima(p_desde timestamptz)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT u.era_pode AND u.em >= p_desde
                     AND NOT EXISTS (SELECT 1 FROM ml.avisos a WHERE a.canal = 'whatsapp' AND a.enviado_em > u.em)
                   FROM ml.ultima_ao_jean u WHERE u.um = 1), false);
$fn$;
COMMENT ON FUNCTION ml.pode_foi_a_ultima(timestamptz) IS 'Workflow 17: o "Pode?" da ordem foi a última mensagem dela ao Jean pelo WhatsApp (DEC-154).';

DROP FUNCTION IF EXISTS ml.confirmar_ultima_ordem();
CREATE OR REPLACE FUNCTION ml.confirmar_ultima_ordem(p_forte boolean DEFAULT true, p_reacao_a text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE o ml.ordens_pendentes;
BEGIN
  -- A última ordem, qualquer que seja: se foi descartada (por uma mensagem nova do Jean ou uma ordem nova), não há o que
  -- confirmar.
  -- A ordem de esquecer pedida pelo Projeto só vale com o código, nunca com um "sim" no WhatsApp (DEC-142).
  SELECT * INTO o FROM ml.ordens_pendentes WHERE COALESCE(campos->>'origem', '') <> 'projeto' ORDER BY id DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND OR o.descartada THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nada_esperando'); END IF;
  IF o.usada_em IS NOT NULL THEN
    IF o.usada_em <= now() - interval '30 minutes' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nada_esperando'); END IF;
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'ja_confirmada',
                              'situacao', ml.ordem_repetida(o.comando, o.campos));
  END IF;
  IF o.expira_em < now() THEN
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    RETURN jsonb_build_object('ok', false, 'motivo', 'vencida');
  END IF;
  -- A mensagem já saiu (ou está para sair) enquanto a ordem esperava (trava 35): não roda de novo.
  IF ml.ordem_repetida(o.comando, o.campos) IS NOT NULL THEN
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'repetida', 'situacao', ml.ordem_repetida(o.comando, o.campos));
  END IF;
  -- O sim fraco ("ok", "beleza", "certo", "show", o joinha) só confirma se o "Pode?" desta ordem foi a última mensagem
  -- dela ao Jean; senão ela pergunta de novo, e a ordem continua esperando (DEC-154, DEC-155).
  -- A reação de joinha só vale na própria mensagem do "Pode?" (DEC-155): a outra mensagem, ela pergunta de novo.
  IF (NOT COALESCE(p_forte, true) AND NOT ml.pode_foi_a_ultima(o.criada_em))
     OR (p_reacao_a IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ml.ultima_ao_jean u WHERE u.um = 1 AND u.msg_id = p_reacao_a)) THEN
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'perguntar_de_novo');
  END IF;
  UPDATE ml.ordens_pendentes SET usada_em = now() WHERE id = o.id;
  -- O código vai junto: o "esquecer" só apaga com ele (DEC-142).
  RETURN jsonb_build_object('ok', true, 'comando', o.comando, 'campos', o.campos, 'codigo', o.codigo);
END
$fn$;
COMMENT ON FUNCTION ml.confirmar_ultima_ordem(boolean, text) IS 'Workflow 17: o sim confirma a última ordem que espera, em 15 minutos; o sim fraco, só se o "Pode?" foi a última mensagem dela ao Jean, e a reação, só na mensagem do "Pode?" (DEC-097, DEC-124, DEC-154, DEC-155).';

REVOKE ALL ON FUNCTION ml.anotar_ao_jean(boolean, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.pode_foi_a_ultima(timestamptz) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.confirmar_ultima_ordem(boolean, text) FROM PUBLIC;
