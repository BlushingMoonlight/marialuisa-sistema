-- 126: as respostas fixas da secretária sem o nome do Jean para o cliente e o lead da RXSync e da AVX (DEC-333).
-- O que é: a ml.texto_fixo_da_missao (sql/031) só recebe a missão, e as funções antigas que a chamam (sql/031 e
-- sql/050) não passam o contato. Um gatilho em ml.mensagens, que vê o contato, troca as três respostas fixas da
-- secretária que citam o Jean ("é robô?", "para quem você trabalha?" e o "fechar") pela voz da equipe da marca quando
-- a conversa tem a marca (a ml.marca_sem_o_jean não é nula, trava 101). Na secretária comum, no orçamento e nos
-- recados, a resposta fica como está, com o Jean (DEC-320, DEC-333).
-- Quem usa: o 20 e o 21, pelas funções que gravam a resposta fixa na fila.
-- Pode rodar de novo: sim (CREATE OR REPLACE e DROP TRIGGER IF EXISTS).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.fixa_sem_o_jean(p_texto text, p_marca text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_marca NOT IN ('rxsync', 'avx') OR p_marca IS NULL THEN p_texto
    ELSE CASE p_texto
      WHEN 'Sou uma assistente virtual, uma IA, e atendo pelo Jean. Quer deixar um recado?'
        THEN 'Sou uma assistente virtual, uma IA, e atendo pela equipe da ' || CASE p_marca WHEN 'avx' THEN 'AVX' ELSE 'RXSync' END
             || '. Quer deixar um recado?'
      WHEN 'Sou a assistente do Jean. Quer deixar um recado pra ele?'
        THEN 'Sou a assistente da equipe da ' || CASE p_marca WHEN 'avx' THEN 'AVX' ELSE 'RXSync' END
             || '. Quer deixar um recado pra equipe?'
      WHEN 'Isso é com o Jean. Vou avisar ele agora'
        THEN 'Isso é com a equipe. Vou avisar agora'
      ELSE p_texto END
  END;
$fn$;
COMMENT ON FUNCTION ml.fixa_sem_o_jean(text, text) IS 'A resposta fixa da secretária na voz da equipe da RXSync ou da AVX: as três que citam o Jean ("é robô?", "para quem", o "fechar"); o resto fica (DEC-333, trava 101).';
REVOKE ALL ON FUNCTION ml.fixa_sem_o_jean(text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.gatilho_fixa_sem_o_jean()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_marca text;
BEGIN
  IF NEW.tipo = 'fixa' AND NEW.direcao = 'saida' AND NEW.contato_id IS NOT NULL AND NEW.texto IS NOT NULL
     AND ml.cita_o_jean(NEW.texto) THEN
    SELECT ml.marca_sem_o_jean(k.missao_id, k.id) INTO v_marca FROM ml.contatos k WHERE k.id = NEW.contato_id;
    IF v_marca IS NOT NULL THEN NEW.texto := ml.fixa_sem_o_jean(NEW.texto, v_marca); END IF;
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.gatilho_fixa_sem_o_jean() IS 'Gatilho em ml.mensagens: a resposta fixa que cita o Jean, numa conversa da RXSync ou da AVX, sai na voz da equipe (DEC-333, trava 101).';
REVOKE ALL ON FUNCTION ml.gatilho_fixa_sem_o_jean() FROM PUBLIC;
DROP TRIGGER IF EXISTS fixa_sem_o_jean ON ml.mensagens;
CREATE TRIGGER fixa_sem_o_jean BEFORE INSERT OR UPDATE OF texto, tipo ON ml.mensagens
  FOR EACH ROW WHEN (NEW.tipo = 'fixa') EXECUTE FUNCTION ml.gatilho_fixa_sem_o_jean();
