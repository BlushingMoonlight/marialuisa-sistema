-- 021_mensagens_seguidas.sql — As mensagens seguidas do Jean viram uma ordem só.
--
-- O que é: o pedido do Jean de 02/12/2026 (DEC-122). Ele escreve em pedaços ("manda pro fornecedor" / "aquele das
--   camisetas" / "pergunta o prazo"), e ela respondia a cada pedaço. Agora o 17 guarda cada pedaço, espera uns segundos
--   de silêncio e só a execução do último pedaço junta tudo e entende a ordem. Com os contatos, a mensagem já fica em
--   ml.mensagens: depois do silêncio, a ml.quem_responde diz qual execução responde (a da mais nova, ou a da foto que
--   veio logo antes de um texto, para a IA ver a foto).
-- Quem usa: o 17 (ml.guardar_pedaco e ml.juntar_pedacos) e o 21 (ml.quem_responde).
-- Pode rodar de novo: sim. IF NOT EXISTS e CREATE OR REPLACE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- Os pedaços de texto do Jean que ainda não viraram ordem. Saem depois de um dia, apagados na mensagem seguinte do Jean.
CREATE TABLE IF NOT EXISTS ml.pedacos_do_jean (
  id          bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  texto       text        NOT NULL CHECK (length(texto) <= 8000),
  recebido_em timestamptz NOT NULL DEFAULT now(),
  usado_em    timestamptz
);
COMMENT ON TABLE  ml.pedacos_do_jean IS 'Workflow 17: os pedaços de texto que o Jean manda seguidos, juntados numa ordem só depois de uns segundos de silêncio (DEC-122). Saem depois de um dia, na mensagem seguinte do Jean.';
COMMENT ON COLUMN ml.pedacos_do_jean.id IS 'A ordem de chegada.';
COMMENT ON COLUMN ml.pedacos_do_jean.texto IS 'O texto do pedaço, como o Jean escreveu (só texto dele, nunca encaminhado).';
COMMENT ON COLUMN ml.pedacos_do_jean.recebido_em IS 'Quando o pedaço chegou.';
COMMENT ON COLUMN ml.pedacos_do_jean.usado_em IS 'Quando o pedaço entrou numa ordem (vazio: ainda esperando).';

-- Guarda um pedaço e devolve o número dele. Apaga os pedaços de mais de um dia.
CREATE OR REPLACE FUNCTION ml.guardar_pedaco(p_texto text)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_id bigint;
BEGIN
  DELETE FROM ml.pedacos_do_jean WHERE recebido_em < now() - interval '1 day';
  INSERT INTO ml.pedacos_do_jean (texto) VALUES (left(btrim(p_texto), 8000)) RETURNING id INTO v_id;
  RETURN v_id;
END
$fn$;
COMMENT ON FUNCTION ml.guardar_pedaco(text) IS 'Workflow 17: guarda um pedaço de texto do Jean e devolve o número dele; apaga os de mais de um dia (DEC-122).';

-- Depois do silêncio: se chegou um pedaço depois deste, a execução dele é que junta (mais_nova). Senão, junta este e os
-- que vieram logo antes dele, na ordem de chegada, um por linha: a sequência para no primeiro intervalo de mais de 20
-- segundos. Os pedaços mais velhos que ficaram sem uso (a execução deles caiu) são descartados, para não entrarem numa
-- ordem que não é deles. Duas execuções nunca pegam o mesmo pedaço (FOR UPDATE SKIP LOCKED e usado_em).
CREATE OR REPLACE FUNCTION ml.juntar_pedacos(p_pedaco bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  r       record;
  v_ids   bigint[] := '{}';
  v_texto text := '';
  v_antes timestamptz;
BEGIN
  IF EXISTS (SELECT 1 FROM ml.pedacos_do_jean WHERE id > p_pedaco) THEN
    RETURN jsonb_build_object('mais_nova', true);
  END IF;
  FOR r IN SELECT x.id, x.texto, x.recebido_em FROM ml.pedacos_do_jean x
           WHERE x.usado_em IS NULL AND x.id <= p_pedaco
           ORDER BY x.id DESC FOR UPDATE SKIP LOCKED LOOP
    EXIT WHEN v_antes IS NOT NULL AND v_antes - r.recebido_em > interval '20 seconds';
    v_ids := r.id || v_ids;
    v_texto := r.texto || CASE WHEN v_texto = '' THEN '' ELSE E'\n' || v_texto END;
    v_antes := r.recebido_em;
  END LOOP;
  -- O que ficou sem uso antes da sequência (de uma execução que caiu) não vira ordem.
  UPDATE ml.pedacos_do_jean SET usado_em = now() WHERE usado_em IS NULL AND id <= p_pedaco;
  IF cardinality(v_ids) = 0 THEN RETURN jsonb_build_object('mais_nova', false, 'texto', NULL, 'pedacos', 0); END IF;
  RETURN jsonb_build_object('mais_nova', false, 'texto', left(v_texto, 8000), 'pedacos', cardinality(v_ids));
END
$fn$;
COMMENT ON FUNCTION ml.juntar_pedacos(bigint) IS 'Workflow 17: depois do silêncio, só o último pedaço junta a sequência dele (sem intervalo de mais de 20 segundos) numa ordem só; os outros param (mais_nova); o pedaço velho sem uso é descartado (DEC-122).';

-- Os contatos (o 21), depois dos 9 segundos de silêncio: qual execução responde, e por qual mensagem.
-- - A da mensagem mais nova do contato responde por ela, lendo a conversa inteira; menos quando uma foto chegou até 8
--   segundos antes dela: aí quem responde é a execução da foto, que é a única que tem a imagem.
-- - A execução de uma foto que não é a mais nova responde pela mais nova (com a imagem) quando é a última foto e a
--   mais nova chegou até 8 segundos depois dela; se veio mais tarde, a mais nova responde sozinha.
-- - As outras param. Como cada execução acorda pelo menos 9 segundos depois da mensagem dela, o que chegou até 8
--   segundos depois já está no banco quando ela decide: as duas pontas veem a mesma coisa.
CREATE OR REPLACE FUNCTION ml.quem_responde(p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; n ml.mensagens;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem AND direcao = 'entrada';
  IF NOT FOUND THEN RETURN jsonb_build_object('responder', false, 'motivo', 'mensagem_invalida'); END IF;
  SELECT * INTO n FROM ml.mensagens WHERE contato_id = m.contato_id AND direcao = 'entrada' ORDER BY id DESC LIMIT 1;
  IF n.id = m.id THEN
    IF m.tipo <> 'foto' AND EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = m.contato_id AND f.direcao = 'entrada'
                AND f.tipo = 'foto' AND f.id < m.id AND f.criada_em >= m.criada_em - interval '8 seconds') THEN
      RETURN jsonb_build_object('responder', false, 'motivo', 'a_foto_responde');
    END IF;
    RETURN jsonb_build_object('responder', true, 'mensagem_id', m.id, 'com_imagem', m.tipo = 'foto');
  END IF;
  IF m.tipo = 'foto' AND n.criada_em <= m.criada_em + interval '8 seconds'
     AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = m.contato_id AND f.direcao = 'entrada'
                       AND f.tipo = 'foto' AND f.id > m.id) THEN
    RETURN jsonb_build_object('responder', true, 'mensagem_id', n.id, 'com_imagem', true);
  END IF;
  RETURN jsonb_build_object('responder', false, 'motivo', 'mais_nova');
END
$fn$;
COMMENT ON FUNCTION ml.quem_responde(bigint) IS 'Workflow 21: depois do silêncio, qual execução responde ao contato e por qual mensagem; a foto que veio logo antes de um texto responde pelos dois, com a imagem (DEC-122).';

REVOKE ALL ON ml.pedacos_do_jean FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.guardar_pedaco(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.juntar_pedacos(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.quem_responde(bigint) FROM PUBLIC;
