-- 021_mensagens_seguidas.sql — As mensagens seguidas do Jean viram uma ordem só.
--
-- O que é: o pedido do Jean de 02/12/2026 (DEC-122). Ele escreve em pedaços ("manda pro fornecedor" / "aquele das
--   camisetas" / "pergunta o prazo"), e ela respondia a cada pedaço. Agora o 17 guarda cada pedaço, espera uns segundos
--   de silêncio e só a execução do último pedaço junta tudo e entende a ordem. Os contatos não precisam de tabela: a
--   mensagem deles já fica em ml.mensagens, e a ml.contexto_da_resposta já para a execução que não é a da mais nova.
-- Quem usa: o 17 (ml.guardar_pedaco e ml.juntar_pedacos).
-- Pode rodar de novo: sim. IF NOT EXISTS e CREATE OR REPLACE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- Os pedaços de texto do Jean que ainda não viraram ordem. Ficam no máximo um dia (saem na próxima junção).
CREATE TABLE IF NOT EXISTS ml.pedacos_do_jean (
  id          bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  texto       text        NOT NULL CHECK (length(texto) <= 8000),
  recebido_em timestamptz NOT NULL DEFAULT now(),
  usado_em    timestamptz
);
COMMENT ON TABLE  ml.pedacos_do_jean IS 'Workflow 17: os pedaços de texto que o Jean manda seguidos, juntados numa ordem só depois de uns segundos de silêncio (DEC-122). Saem em um dia.';
COMMENT ON COLUMN ml.pedacos_do_jean.id IS 'A ordem de chegada.';
COMMENT ON COLUMN ml.pedacos_do_jean.texto IS 'O texto do pedaço, como o Jean escreveu (só texto dele, nunca encaminhado).';
COMMENT ON COLUMN ml.pedacos_do_jean.recebido_em IS 'Quando o pedaço chegou.';
COMMENT ON COLUMN ml.pedacos_do_jean.usado_em IS 'Quando o pedaço entrou numa ordem (vazio: ainda esperando).';

-- Guarda um pedaço e devolve o número dele.
CREATE OR REPLACE FUNCTION ml.guardar_pedaco(p_texto text)
RETURNS bigint
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  INSERT INTO ml.pedacos_do_jean (texto) VALUES (left(btrim(p_texto), 8000)) RETURNING id;
$fn$;
COMMENT ON FUNCTION ml.guardar_pedaco(text) IS 'Workflow 17: guarda um pedaço de texto do Jean e devolve o número dele (DEC-122).';

-- Depois do silêncio: se chegou um pedaço depois deste, a execução dele é que junta (mais_nova). Senão, junta os
-- pedaços que esperam (dos últimos 10 minutos), na ordem de chegada, um por linha, e os marca como usados. Duas
-- execuções nunca pegam o mesmo pedaço (FOR UPDATE SKIP LOCKED e usado_em).
CREATE OR REPLACE FUNCTION ml.juntar_pedacos(p_pedaco bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_texto text; n integer;
BEGIN
  DELETE FROM ml.pedacos_do_jean WHERE recebido_em < now() - interval '1 day';
  IF EXISTS (SELECT 1 FROM ml.pedacos_do_jean WHERE id > p_pedaco) THEN
    RETURN jsonb_build_object('mais_nova', true);
  END IF;
  WITH u AS (
    UPDATE ml.pedacos_do_jean p SET usado_em = now()
    WHERE p.id IN (SELECT x.id FROM ml.pedacos_do_jean x
                   WHERE x.usado_em IS NULL AND x.id <= p_pedaco AND x.recebido_em > now() - interval '10 minutes'
                   FOR UPDATE SKIP LOCKED)
    RETURNING p.id, p.texto)
  SELECT string_agg(u.texto, E'\n' ORDER BY u.id), count(*) INTO v_texto, n FROM u;
  IF n = 0 THEN RETURN jsonb_build_object('mais_nova', false, 'texto', NULL, 'pedacos', 0); END IF;
  RETURN jsonb_build_object('mais_nova', false, 'texto', left(v_texto, 8000), 'pedacos', n);
END
$fn$;
COMMENT ON FUNCTION ml.juntar_pedacos(bigint) IS 'Workflow 17: depois do silêncio, só o último pedaço junta os que esperam numa ordem só; os outros param (mais_nova) (DEC-122).';

REVOKE ALL ON ml.pedacos_do_jean FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.guardar_pedaco(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.juntar_pedacos(bigint) FROM PUBLIC;
