-- 327_resposta_que_parou_no_meio.sql — A pessoa que escreveu e ficou sem resposta porque o 21 parou no meio (DEC-583; trava 159).
-- Quem usa: o 20 (ml.receber_e_atender), o 21 (ml.mensagem_tratada) e o 05 (ml.recuperar_paradas).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: não. As mensagens que já estavam no banco nascem sem a marca e não entram.
-- O que é: a mensagem chega "recebida", o 21 espera, chama a IA e só grava no fim. Se o n8n reiniciava ou a gravação falhava, ela ficava
--   "recebida" para sempre, e ninguém respondia. Agora ela leva a marca de que espera resposta, e o 21 a tira quando responde ou decide
--   calar. A que continua marcada depois de 15 minutos volta à IA pelo mesmo caminho das outras (o 05); a de mais de 24 horas vai ao Jean.
-- Função recriada a partir da última versão: receber_e_atender (305).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS pendente_desde timestamptz;
COMMENT ON COLUMN ml.mensagens.pendente_desde IS 'Desde quando a mensagem do contato espera a IA; vazio, o 21 já tratou dela (respondeu ou decidiu calar) ou ela nunca foi à IA (DEC-583).';
CREATE INDEX IF NOT EXISTS mensagens_pendentes ON ml.mensagens (pendente_desde) WHERE pendente_desde IS NOT NULL;

CREATE OR REPLACE FUNCTION ml.receber_e_atender(p_hmac_pessoa text, p_hmac_conversa text, p_grupo boolean, p_texto text,
                                                p_tipo text, p_citados text[], p_numero text, p_nome text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; v_antiga bigint; v_contato_antigo bigint;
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
    SELECT k.missao_id, k.id INTO v_antiga, v_contato_antigo FROM ml.contatos k
    JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE k.numero_hmac = p_hmac_conversa AND k.apagado_em IS NULL AND k.estado <> 'saiu' AND mi.papel <> 'secretaria'
      -- Quem pediu para sair nunca vira aviso de quem voltou (trava 1).
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = p_hmac_conversa)
      AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.criada_em > now() - interval '6 months')
    ORDER BY k.id DESC LIMIT 1;
    -- O contato antigo vai junto (DEC-435), só para o aviso dizer quem é: nada mais no 20 lê esta chave.
    IF v_antiga IS NOT NULL THEN r := r || jsonb_build_object('aviso', 'voltou_a_escrever', 'missao_id', v_antiga, 'contato_antigo', v_contato_antigo); END IF;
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
  -- A mensagem depois do parecer (DEC-435): a ml.receber_mensagem não devolve o contato nesse ramo; ele vai junto, pelo
  -- número que escreveu e pela missão do aviso, só para o aviso dizer quem é. Nada mais no 20 lê esta chave.
  IF r->>'aviso' = 'mensagem_depois_do_parecer' AND r->>'contato_id' IS NULL AND COALESCE(r->>'missao_id', '') ~ '^[0-9]{1,18}$' THEN
    SELECT k.id INTO v_contato_antigo FROM ml.contatos k
    WHERE k.numero_hmac IN (p_hmac_pessoa, p_hmac_conversa) AND k.missao_id = (r->>'missao_id')::bigint AND k.apagado_em IS NULL
    ORDER BY k.ativo DESC, k.id DESC LIMIT 1;
    IF v_contato_antigo IS NOT NULL THEN r := r || jsonb_build_object('contato_do_aviso', v_contato_antigo); END IF;
  END IF;
  -- O pedido sobre os dados pessoais (DEC-558): vai ao Jean, por último, depois de a mensagem já estar guardada.
  r := ml.entrada_sobre_os_dados(r, p_hmac_conversa, p_grupo, p_texto);
  -- A que vai à IA espera resposta até o 21 dizer que tratou dela (DEC-583): se ele parar no meio, o 05 a recupera.
  IF r->>'acao' = 'ia' AND (r->>'mensagem_id') ~ '^[0-9]{1,18}$' THEN
    UPDATE ml.mensagens SET pendente_desde = now() WHERE id = (r->>'mensagem_id')::bigint AND direcao = 'entrada' AND estado = 'recebida';
  END IF;
  RETURN r;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.mensagem_tratada(p_mensagem bigint)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  -- A resposta à mais nova vale pelas de antes (DEC-083). A que chegou depois tem a vez dela.
  UPDATE ml.mensagens m SET pendente_desde = NULL FROM ml.mensagens e
  WHERE e.id = p_mensagem AND m.contato_id = e.contato_id AND m.id <= e.id AND m.pendente_desde IS NOT NULL;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.mensagem_tratada(bigint) IS 'Workflow 21, na mesma gravação da resposta e quando a Supervisora para a conversa: a mensagem, e as de antes dela, não esperam mais a IA (DEC-583, trava 159).';

CREATE OR REPLACE FUNCTION ml.recuperar_paradas(p_agora timestamptz DEFAULT now())
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r record; n integer := 0;
BEGIN
  FOR r IN
    SELECT m.id FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    -- 15 minutos: mais que a execução mais longa do 21, com a revisão e a Supervisora.
    WHERE m.pendente_desde <= p_agora - interval '15 minutes' AND m.direcao = 'entrada' AND m.estado = 'recebida' AND m.automatica IS NULL
      -- Com quem ela pode falar agora: as mesmas portas da resposta comum.
      AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pausado_em IS NULL AND k.segurada_em IS NULL
      AND ((k.ativo AND mi.estado = 'em_andamento') OR (m.depois_da_missao AND mi.estado <> 'pausada'))
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder x WHERE x.numero_hmac = k.numero_hmac)
      -- A mais nova da pessoa, sem nada daqui depois: nem resposta, nem recado, nem retorno, nem a que ficou retida.
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'entrada' AND x.id > m.id AND NOT ml.tratada_pela_fixa(x.id))
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.id > m.id AND (s.estado <> 'descartada' OR s.enviada_em IS NOT NULL))
      AND ml.jean_ja_respondeu(m.id) IS NULL
      -- A que já está com o Jean (a escalada, a pergunta antiga) espera por ele.
      AND NOT EXISTS (SELECT 1 FROM ml.escaladas x WHERE x.contato_id = k.id AND (x.estado = 'esperando' OR x.mensagem_id >= m.id))
      AND NOT EXISTS (SELECT 1 FROM ml.perguntas_ao_jean p WHERE p.mensagem_id = m.id)
      -- O áudio na transcrição e os balões do recado que ainda saem: a vez vem depois deles.
      AND (k.audio_chegou_em IS NULL OR k.audio_chegou_em < now() - interval '3 minutes') AND NOT ml.baloes_saindo(k.id)
    ORDER BY m.id FOR UPDATE OF m SKIP LOCKED
  LOOP
    IF ml.pergunta_velha(r.id) THEN
      -- Mais de 24 horas: ela não responde sozinha, e o Jean decide, no aviso das perguntas antigas (DEC-557).
      PERFORM ml.guardar_para_o_jean(r.id, 'velha');
      UPDATE ml.mensagens SET pendente_desde = NULL WHERE id = r.id;
    ELSE
      UPDATE ml.mensagens SET estado = 'sem_resposta_ia' WHERE id = r.id;
      n := n + 1;
    END IF;
  END LOOP;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.recuperar_paradas(timestamptz) IS 'Workflow 05, de 10 em 10 minutos: a mensagem que esperava a IA há 15 minutos ou mais, sem nada depois, vira "sem resposta da IA", e a ml.retomar_sem_resposta_ia a manda de novo ao 21; a de mais de 24 horas vai ao aviso do Jean (DEC-583, trava 159). Devolve quantas voltam.';

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
