-- 044_esquecer_sim_forte.sql — O esquecer só com o sim forte.
--
-- Quem usa: o 17 (as ordens do Jean pelo WhatsApp).
-- Pode rodar de novo: sim. CREATE OR REPLACE.
-- O que é: a resposta do Jean à Q-077 (DEC-171). O "esquece o fulano", que apaga sem volta, só é confirmado pelo sim
--   forte escrito ("pode", "manda", "sim", "confirmo"); o sim fraco ("ok", "beleza", "certo", "show") e o joinha,
--   digitado ou como reação, nunca o confirmam, nem logo depois do "Pode?" (DEC-154 e DEC-155 continuam valendo para os
--   outros comandos). A ordem continua esperando, e o 17 pede o "pode" com o motivo so_sim_forte.
--   - ml.confirmar_ultima_ordem (a do 043), com o so_sim_forte.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- A ml.confirmar_ultima_ordem do 043, com o esquecer só pelo sim forte (DEC-171).
CREATE OR REPLACE FUNCTION ml.confirmar_ultima_ordem(p_forte boolean DEFAULT true, p_reacao_a text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE o ml.ordens_pendentes;
BEGIN
  -- A última ordem, qualquer que seja: se foi descartada (por uma mensagem nova do Jean ou uma ordem nova), não há o que
  -- confirmar.
  SELECT * INTO o FROM ml.ordens_pendentes ORDER BY id DESC LIMIT 1 FOR UPDATE;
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
  -- O esquecer não tem volta: só o sim forte escrito ("pode", "manda", "sim", "confirmo") o confirma; o sim fraco e o
  -- joinha, digitado ou como reação, nunca, nem logo depois do "Pode?". Ela pede o "pode", e a ordem continua esperando
  -- (DEC-171).
  IF o.comando = 'esquecer' AND (NOT COALESCE(p_forte, true) OR p_reacao_a IS NOT NULL) THEN
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'so_sim_forte');
  END IF;
  -- O sim fraco ("ok", "beleza", "certo", "show", o joinha) só confirma se o "Pode?" desta ordem foi a última mensagem
  -- dela ao Jean; senão ela pergunta de novo, e a ordem continua esperando (DEC-154, DEC-155).
  -- A reação de joinha só vale na própria mensagem do "Pode?" (DEC-155): a outra mensagem, ela pergunta de novo.
  IF (NOT COALESCE(p_forte, true) AND NOT ml.pode_foi_a_ultima(o.criada_em))
     OR (p_reacao_a IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ml.ultima_ao_jean u WHERE u.um = 1 AND u.msg_id = p_reacao_a)) THEN
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'perguntar_de_novo');
  END IF;
  UPDATE ml.ordens_pendentes SET usada_em = now() WHERE id = o.id;
  RETURN jsonb_build_object('ok', true, 'comando', o.comando, 'campos', o.campos);
END
$fn$;
COMMENT ON FUNCTION ml.confirmar_ultima_ordem(boolean, text) IS 'Workflow 17: o sim confirma a última ordem que espera, em 15 minutos; o sim fraco, só se o "Pode?" foi a última mensagem dela ao Jean, e a reação, só na mensagem do "Pode?"; o esquecer, só o sim forte (DEC-097, DEC-124, DEC-154, DEC-155, DEC-170, DEC-171).';

REVOKE ALL ON FUNCTION ml.confirmar_ultima_ordem(boolean, text) FROM PUBLIC;
