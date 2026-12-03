-- 041_fotos_da_vez.sql — Até 3 fotos da mesma sequência vão juntas à IA.
--
-- O que é: a resposta do Jean à Q-073 (DEC-168). Quando um contato manda várias fotos em seguida, a IA olha as
--   primeiras, até 3, e responde como quem olhou. Cada foto chega numa execução do 21, e só uma delas responde
--   (DEC-122); para a que responde ver as outras, cada foto fica aqui só até a resposta:
--   - ml.guardar_foto: o 21 guarda a foto que chegou, se o contato ainda não tem 3 esperando;
--   - ml.tirar_fotos_da_vez: o 21, na hora de perguntar à IA, tira (apaga e devolve) as fotos do contato, até 3, na
--     ordem em que chegaram;
--   - ml.apagar_fotos_velhas: o 01, de hora em hora, apaga a que ficou (a IA que falhou, a execução que caiu).
--   A foto nunca fica mais de 3 minutos em uso nem mais de uma hora e pouco no banco; não vai à "Ler conversa", ao
--   ml_leitura nem a nenhum aviso.
-- Quem usa: o 21 e o 01.
-- Pode rodar de novo: sim. CREATE TABLE IF NOT EXISTS e CREATE OR REPLACE.
-- Apaga dado: não (a tabela é nova; ela mesma só guarda a foto até a resposta).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE UNLOGGED TABLE IF NOT EXISTS ml.fotos_da_vez (
  mensagem_id bigint      PRIMARY KEY REFERENCES ml.mensagens ON DELETE CASCADE,
  contato_id  bigint      NOT NULL,
  imagem      text        NOT NULL CHECK (length(imagem) BETWEEN 1 AND 6800000),
  tipo        text        NOT NULL CHECK (tipo ~ '^image/(jpeg|png|webp|gif)$'),
  criada_em   timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  ml.fotos_da_vez IS 'A foto de um contato só até a resposta da IA, para a execução que responde ver até 3 fotos da sequência (DEC-168). Apagada na resposta ou, a que sobrar, de hora em hora.';
COMMENT ON COLUMN ml.fotos_da_vez.mensagem_id IS 'A mensagem da foto (some com ela, no esquecer).';
COMMENT ON COLUMN ml.fotos_da_vez.contato_id IS 'O contato que mandou.';
COMMENT ON COLUMN ml.fotos_da_vez.imagem IS 'A foto em base64, como chegou da Evolution (até uns 5 MB).';
COMMENT ON COLUMN ml.fotos_da_vez.tipo IS 'O tipo da imagem (jpeg, png, webp ou gif).';
COMMENT ON COLUMN ml.fotos_da_vez.criada_em IS 'Quando chegou: depois de 3 minutos, não vai mais à IA nem conta no limite das 3.';

-- O 21: guarda a foto que chegou, se for a de um contato e ele ainda não tiver 3 esperando (só as primeiras contam).
CREATE OR REPLACE FUNCTION ml.guardar_foto(p_mensagem bigint, p_imagem text, p_tipo text)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens;
BEGIN
  DELETE FROM ml.fotos_da_vez WHERE criada_em < now() - interval '3 minutes';
  IF p_imagem IS NULL OR p_imagem = '' OR length(p_imagem) > 6800000 OR COALESCE(p_tipo, '') !~ '^image/(jpeg|png|webp|gif)$' THEN
    RETURN false;
  END IF;
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem AND direcao = 'entrada' AND tipo = 'foto' AND contato_id IS NOT NULL;
  IF NOT FOUND THEN RETURN false; END IF;
  IF (SELECT count(*) FROM ml.fotos_da_vez f WHERE f.contato_id = m.contato_id) >= 3 THEN RETURN false; END IF;
  INSERT INTO ml.fotos_da_vez (mensagem_id, contato_id, imagem, tipo) VALUES (m.id, m.contato_id, p_imagem, p_tipo)
  ON CONFLICT (mensagem_id) DO NOTHING;
  RETURN FOUND;
END
$fn$;
COMMENT ON FUNCTION ml.guardar_foto(bigint, text, text) IS 'Workflow 21: guarda a foto que chegou até a resposta, no máximo 3 por contato, as primeiras (DEC-168).';

-- O 21, na hora de perguntar à IA: tira as fotos do contato (apaga e devolve), até 3, na ordem em que chegaram.
CREATE OR REPLACE FUNCTION ml.tirar_fotos_da_vez(p_contato bigint)
RETURNS jsonb
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH tiradas AS (
    DELETE FROM ml.fotos_da_vez f WHERE f.contato_id = p_contato RETURNING f.mensagem_id, f.imagem, f.tipo, f.criada_em
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object('imagem', t.imagem, 'tipo', t.tipo) ORDER BY t.mensagem_id), '[]'::jsonb)
  FROM (SELECT * FROM tiradas WHERE criada_em >= now() - interval '3 minutes' ORDER BY mensagem_id LIMIT 3) t;
$fn$;
COMMENT ON FUNCTION ml.tirar_fotos_da_vez(bigint) IS 'Workflow 21: as fotos do contato que esperam a resposta, até 3, as primeiras; saem do banco na hora (DEC-168).';

-- O 01, de hora em hora: a foto que sobrou (a IA que falhou, a execução que caiu) sai.
CREATE OR REPLACE FUNCTION ml.apagar_fotos_velhas()
RETURNS integer
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH d AS (DELETE FROM ml.fotos_da_vez WHERE criada_em < now() - interval '3 minutes' RETURNING 1)
  SELECT count(*)::int FROM d;
$fn$;
COMMENT ON FUNCTION ml.apagar_fotos_velhas() IS 'Workflow 01, de hora em hora: apaga a foto que ficou mais de 3 minutos esperando a resposta (DEC-168).';

REVOKE ALL ON ml.fotos_da_vez FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.guardar_foto(bigint, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.tirar_fotos_da_vez(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.apagar_fotos_velhas() FROM PUBLIC;
