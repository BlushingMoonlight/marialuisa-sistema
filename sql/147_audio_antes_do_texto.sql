-- 147_audio_antes_do_texto.sql — O áudio longo seguido de texto: a resposta ao texto não sai antes de o áudio transcrito
-- entrar (DEC-357; o terceiro ponto do revisor do PR #200). Antes, a linha do áudio só entrava no banco depois da
-- transcrição, e o texto que chegava logo depois era respondido sozinho, de 8 a 12 segundos depois, sem o áudio.
-- O que é:
-- - a coluna audio_chegou_em da ml.contatos: quando chegou o áudio que ainda está na transcrição;
-- - ml.receber_e_atender (sobre a do sql/030): o mesmo texto; quando a resposta é "transcrever", marca o contato;
-- - ml.audio_entrou e o gatilho audio_entrou (novos): a linha do áudio (ou a marca do que não deu para ouvir) que entra
--   tira a marca;
-- - ml.quem_responde (sobre a do sql/085): o mesmo texto; com o áudio marcado há menos de 3 minutos, a execução do texto
--   não responde e deixa a mensagem sem resposta da IA (o 05 pega, se o áudio nunca entrar); a do áudio responde por
--   tudo. Passa de STABLE a VOLATILE, porque grava o estado.
-- Quem usa: o 20 (a ml.receber_e_atender) e o 21 (a ml.quem_responde). Nada muda nos workflows.
-- Apaga dado: não.
-- Pode rodar de novo: sim (IF NOT EXISTS, CREATE OR REPLACE, DROP TRIGGER IF EXISTS).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS audio_chegou_em timestamptz;
COMMENT ON COLUMN ml.contatos.audio_chegou_em IS 'Quando chegou o áudio da pessoa que ainda está na transcrição; sai quando a linha dele entra. Enquanto isso (até 3 minutos), a resposta a um texto espera o áudio (DEC-357).';

CREATE OR REPLACE FUNCTION ml.receber_e_atender(p_hmac_pessoa text, p_hmac_conversa text, p_grupo boolean, p_texto text,
                                                p_tipo text, p_citados text[], p_numero text, p_nome text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; v_antiga bigint;
BEGIN
  r := ml.receber_mensagem(p_hmac_pessoa, p_hmac_conversa, p_grupo, p_texto, p_tipo, p_citados);
  IF r->>'acao' = 'secretaria' THEN
    IF ml.entrar_na_secretaria(p_hmac_conversa, p_numero, p_nome) IS NULL THEN
      -- Sem o número, ou quem pediu para sair: como antes, a mensagem de fora (o Jean fica sabendo uma vez por dia).
      IF NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.numero_hmac = p_hmac_conversa AND m.contato_id IS NULL
                     AND m.direcao = 'entrada' AND m.criada_em > now() - interval '24 hours') THEN
        INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
        VALUES (NULL, p_hmac_conversa, 'entrada', NULL, CASE WHEN p_tipo IN ('texto', 'foto', 'audio') THEN p_tipo ELSE 'texto' END, 'recebida');
        RETURN jsonb_build_object('acao', 'nada', 'aviso', 'mensagem_de_fora');
      END IF;
      RETURN jsonb_build_object('acao', 'nada');
    END IF;
    r := ml.receber_mensagem(p_hmac_pessoa, p_hmac_conversa, p_grupo, p_texto, p_tipo, p_citados);
  END IF;
  -- Quem volta (DEC-140): o número de fora que já esteve numa missão, nos 6 meses de guarda, vira o aviso "voltou a
  -- escrever", com a missão antiga (o 30 diz o nome dela), em vez da mensagem de fora sem contexto. O texto continua
  -- não guardado, e o aviso continua um por dia por número.
  IF r->>'aviso' = 'mensagem_de_fora' THEN
    SELECT k.missao_id INTO v_antiga FROM ml.contatos k
    JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE k.numero_hmac = p_hmac_conversa AND k.apagado_em IS NULL AND k.estado <> 'saiu' AND mi.papel <> 'secretaria'
      -- Quem pediu para sair nunca vira aviso de quem voltou (trava 1).
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = p_hmac_conversa)
      AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.criada_em > now() - interval '6 months')
    ORDER BY k.id DESC LIMIT 1;
    IF v_antiga IS NOT NULL THEN r := r || jsonb_build_object('aviso', 'voltou_a_escrever', 'missao_id', v_antiga); END IF;
  END IF;
  -- A mensagem que chega com a missão pausada fica guardada para quando ela voltar (DEC-145): o 05 responde a ela
  -- depois do "retomar", como a que ficou sem a IA.
  IF r->>'acao' = 'nada' AND COALESCE(r->>'aviso', '') = '' THEN
    UPDATE ml.mensagens m SET estado = 'sem_resposta_ia'
    WHERE m.id = (SELECT max(x.id) FROM ml.mensagens x WHERE x.numero_hmac IN (p_hmac_conversa, p_hmac_pessoa) AND x.direcao = 'entrada'
                    AND x.contato_id IS NOT NULL AND x.criada_em > now() - interval '1 minute')
      AND m.estado = 'recebida'
      AND EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
                  WHERE k.id = m.contato_id AND k.ativo AND k.estado <> 'saiu' AND mi.estado = 'pausada');
  END IF;
  -- O áudio que vai ser transcrito (DEC-357): fica marcado no contato até a linha dele entrar no banco, e a resposta a
  -- um texto que chegue nesse meio tempo espera por ele (a ml.quem_responde).
  IF r->>'acao' = 'transcrever' AND (r->>'contato_id') ~ '^[0-9]{1,18}$' THEN
    UPDATE ml.contatos SET audio_chegou_em = now() WHERE id = (r->>'contato_id')::bigint;
  END IF;
  RETURN r;
END
$fn$;
COMMENT ON FUNCTION ml.receber_e_atender(text, text, boolean, text, text, text[], text, text) IS 'Workflow 20: a ml.receber_mensagem, a secretária (DEC-110), o aviso de quem voltou (DEC-140), a mensagem guardada da missão pausada (DEC-145) e a marca do áudio na transcrição (DEC-357).';
REVOKE ALL ON FUNCTION ml.receber_e_atender(text, text, boolean, text, text, text[], text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.audio_entrou()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  UPDATE ml.contatos SET audio_chegou_em = NULL WHERE id = NEW.contato_id AND audio_chegou_em IS NOT NULL;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.audio_entrou() IS 'Gatilho da ml.mensagens: o áudio da pessoa que entrou (transcrito ou não) tira a marca do contato (DEC-357).';
REVOKE ALL ON FUNCTION ml.audio_entrou() FROM PUBLIC;
DROP TRIGGER IF EXISTS audio_entrou ON ml.mensagens;
CREATE TRIGGER audio_entrou AFTER INSERT ON ml.mensagens FOR EACH ROW
  WHEN (NEW.direcao = 'entrada' AND NEW.tipo = 'audio' AND NEW.contato_id IS NOT NULL)
  EXECUTE FUNCTION ml.audio_entrou();

CREATE OR REPLACE FUNCTION ml.quem_responde(p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; n ml.mensagens;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem AND direcao = 'entrada';
  IF NOT FOUND THEN RETURN jsonb_build_object('responder', false, 'motivo', 'mensagem_invalida'); END IF;
  -- Os balões de um envio ainda saindo (DEC-271): a resposta espera o último; a fila chama o 21 depois dele.
  IF ml.baloes_saindo(m.contato_id) THEN RETURN jsonb_build_object('responder', false, 'motivo', 'baloes_saindo'); END IF;
  -- O áudio que chegou antes e ainda está na transcrição (DEC-357): esta execução não responde; a do áudio, quando a
  -- linha dele entrar, responde por tudo, lendo a conversa inteira. A mensagem fica sem resposta da IA, e o 05 a pega
  -- se o áudio nunca entrar (a ml.retomar_sem_resposta_ia a solta quando chega uma mais nova). Vale por 3 minutos.
  IF EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = m.contato_id AND k.audio_chegou_em > now() - interval '3 minutes') THEN
    UPDATE ml.mensagens SET estado = 'sem_resposta_ia' WHERE id = m.id AND estado = 'recebida';
    RETURN jsonb_build_object('responder', false, 'motivo', 'audio_na_transcricao');
  END IF;
  -- A mais nova que a IA responde: a que recebeu a resposta fixa (a saída, o "é IA?", o fechar) já foi atendida, e não
  -- tira a vez da anterior (DEC-145).
  SELECT * INTO n FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND NOT ml.tratada_pela_fixa(x.id) ORDER BY x.id DESC LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('responder', false, 'motivo', 'mais_nova'); END IF;
  IF n.id = m.id THEN
    IF m.tipo <> 'foto' AND EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = m.contato_id AND f.direcao = 'entrada'
                AND f.tipo = 'foto' AND f.id < m.id AND f.criada_em >= m.criada_em - interval '6 seconds'
                AND NOT ml.tratada_pela_fixa(f.id)) THEN
      RETURN jsonb_build_object('responder', false, 'motivo', 'a_foto_responde');
    END IF;
    RETURN jsonb_build_object('responder', true, 'mensagem_id', m.id, 'com_imagem', m.tipo = 'foto');
  END IF;
  IF m.tipo = 'foto' AND n.criada_em <= m.criada_em + interval '6 seconds'
     AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = m.contato_id AND f.direcao = 'entrada'
                       AND f.tipo = 'foto' AND f.id > m.id) THEN
    RETURN jsonb_build_object('responder', true, 'mensagem_id', n.id, 'com_imagem', true);
  END IF;
  RETURN jsonb_build_object('responder', false, 'motivo', 'mais_nova');
END
$fn$;
COMMENT ON FUNCTION ml.quem_responde(bigint) IS 'Workflow 21: qual mensagem do contato a IA responde depois do silêncio, sem contar a que já recebeu a resposta fixa, nenhuma enquanto os balões de um envio de lote saem, e nenhuma enquanto um áudio que chegou antes está na transcrição (DEC-122, DEC-145, DEC-271, DEC-357).';
REVOKE ALL ON FUNCTION ml.quem_responde(bigint) FROM PUBLIC;
