-- 404_pode_do_ultimo_aviso.sql — O "pode" vale só para o aviso que o Jean acabou de ler (DEC-665, travado; trava 29).
-- Quem usa: o 17.
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: não. Nada sai a contato ao rodar e nada liga.
-- O que é: a ordem que ela mesma abriu num aviso (a mensagem retida, os textos de antes) só se confirma se aquele aviso foi a última mensagem dela ao
-- Jean; depois de outra, ela pergunta de novo. A ordem que o Jean deu continua igual.
-- Função recriada a partir da última versão: confirmar_ultima_ordem (291).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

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
    RETURN jsonb_build_object('ok', false, 'motivo', 'vencida', 'comando', o.comando);
  END IF;
  -- A mensagem já saiu (ou está para sair) enquanto a ordem esperava (trava 35): não roda de novo.
  IF ml.ordem_repetida(o.comando, o.campos) IS NOT NULL THEN
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'repetida', 'situacao', ml.ordem_repetida(o.comando, o.campos));
  END IF;
  -- O texto que vai a público (DEC-507): qualquer sim só vale se o texto mostrado foi a última mensagem dela ao Jean.
  -- Depois de outra mensagem (o áudio que ela não entendeu, uma recusa, um aviso), a ordem cai, e ela mostra de novo.
  IF o.comando = 'publicar_resposta_oficial' AND NOT ml.pode_foi_a_ultima(o.criada_em) THEN
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'mostrar_de_novo', 'resposta_id', o.campos->'resposta_id');
  END IF;
  -- A ordem que ela mesma abriu num aviso (a mensagem retida, por 2 horas; os textos de antes, por 24 horas) só se
  -- confirma se aquele aviso foi a última mensagem dela ao Jean (DEC-665). Depois de outro aviso ou de outra resposta, ela
  -- pergunta de novo, e o "pode" a essa pergunta vale. O primeiro aviso de WhatsApp depois da ordem é o dela própria.
  IF o.expira_em > o.criada_em + interval '1 hour' AND NOT ml.pode_foi_a_ultima(o.criada_em)
     AND ((SELECT count(*) FROM ml.avisos a WHERE a.canal = 'whatsapp' AND a.enviado_em >= o.criada_em) > 1
          OR EXISTS (SELECT 1 FROM ml.ultima_ao_jean u WHERE u.um = 1 AND u.em > o.criada_em)) THEN
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'perguntar_de_novo');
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
  -- A missão e o recado levam a hora da ordem (DEC-544): o que chegou entre ela e o "pode", o Jean não tinha visto.
  RETURN jsonb_build_object('ok', true, 'comando', o.comando, 'campos',
    CASE WHEN o.comando = 'criar_missao' AND jsonb_typeof(o.campos->'briefing') = 'object'
         THEN jsonb_set(o.campos, '{briefing,ordem_em}', to_jsonb(o.criada_em)) ELSE o.campos END);
END
$fn$;
