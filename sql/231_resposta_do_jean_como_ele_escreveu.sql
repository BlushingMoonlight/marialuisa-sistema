-- 231_resposta_do_jean_como_ele_escreveu.sql — A resposta que o Jean libera numa escalada sai como ele escreveu
-- (DEC-473; trava 127).
-- O que é: o sql/217 (DEC-457) deixou passar, na resposta do Jean que vai à fila do contato, só o e-mail e o telefone
--   que já estavam gravados no cadastro do próprio contato; quem chegou pelo WhatsApp não tem e-mail gravado, e o
--   e-mail que o Jean escreveu saiu como "[e-mail]" de novo. A resposta é ordem do Jean, escrita por ele: agora a
--   ml.frase_do_jean com o contato (a resposta literal, que vai à fila do contato) guarda o texto do Jean inteiro, com
--   qualquer e-mail, telefone ou número que ele escreveu, numa linha só e sem palavra cortada. Sem o contato (a
--   orientação que vai à IA e a resposta "pra todos", que vai ao arquivo do negócio), a limpeza continua igual: sem
--   e-mail nem número longo (trava 81). A ml.frase_limpa (sql/070) dos outros caminhos, o texto que vem de terceiro e o
--   que a IA escreve não mudam.
-- Quem usa: o 17 (a ml.pedir_liberar_contato, que guarda a resposta na ordem pendente até o "pode") e o 73 (a
--   ml.liberar_contato); as duas, do sql/217, não mudam: só a ml.frase_do_jean muda.
-- Pode rodar de novo: sim (CREATE OR REPLACE).
-- Apaga dado: não. Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.frase_do_jean(p_texto text, p_max integer, p_contato bigint DEFAULT NULL,
                                            p_veio_cortado boolean DEFAULT NULL)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE t text;
BEGIN
  IF p_texto IS NULL THEN RETURN NULL; END IF;
  t := regexp_replace(p_texto, '[[:cntrl:]]+', ' ', 'g');
  -- Sem o contato, o que vai à IA ou ao arquivo do negócio: sem e-mail nem número longo (trava 81), como a
  -- ml.frase_limpa. Com o contato, a resposta do Jean que vai à fila dele: como ele escreveu (DEC-473).
  IF p_contato IS NULL THEN
    t := regexp_replace(t, '[^[:space:]]+@[^[:space:]]+', '[e-mail]', 'g');
    t := regexp_replace(t, '\+?[0-9][0-9 ().-]{7,}[0-9]', '[número]', 'g');
  END IF;
  RETURN NULLIF(ml.cortar_sem_quebrar(btrim(t), p_max, COALESCE(p_veio_cortado, length(p_texto) >= p_max)), '');
END
$fn$;
COMMENT ON FUNCTION ml.frase_do_jean(text, integer, bigint, boolean) IS 'A resposta do Jean numa linha, cortada sem quebrar palavra (DEC-457): com o contato (a resposta que vai à fila dele), como o Jean escreveu, com qualquer e-mail ou telefone (DEC-473); sem o contato (a orientação para a IA e o "pra todos"), sem e-mail nem número longo, como a ml.frase_limpa (trava 81).';
REVOKE ALL ON FUNCTION ml.frase_do_jean(text, integer, bigint, boolean) FROM PUBLIC;
