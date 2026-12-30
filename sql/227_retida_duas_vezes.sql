-- 227_retida_duas_vezes.sql — A resposta que a Revisora reteve duas vezes (DEC-470, trava 142;
-- docs/fluxo/prospeccao.md, seção 6.1): a escalada "retida" guarda as duas respostas e as regras; o Jean solta a última
-- ou dá a informação para a Maria escrever do jeito dela; na prospecção, a espera curta sai só depois de 2 horas sem ele.
-- Quem usa: o 21 (a ml.registrar_retida com 7 argumentos), o 17 (a ml.pedir_liberar_contato com o modo), o 73 (a
--   ml.soltar_resposta_retida e a ml.responder_retida) e o 93 (a ml.esperas_das_retidas, de minuto em minuto).
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS e CREATE OR REPLACE.
-- Apaga dado: não.
-- O que é: o que o Jean aprovou em 17/12/2026, às 14h35, para a resposta retida duas vezes.
--
-- O que muda:
--   - ml.escaladas: o texto_retido_antes (a primeira resposta retida; o texto_retido fica com a última), a retida_em,
--     a espera_em (quando a espera das 2 horas foi decidida) e a pela_maria (a informação do Jean vai à Maria);
--   - a ml.registrar_retida ganha o 7º argumento (a primeira retida); na prospecção, a espera curta não sai na hora
--     (muda em parte a DEC-259), e o aviso diz que ela sai depois de 2 horas; fora da prospecção, igual;
--   - a ml.resposta_do_jean_literal diz não quando o Jean respondeu com informação (pela_maria) e em toda retida da
--     prospecção: lá, também o "libera a escalada N" vai à Maria como informação (o Jean, 17/12, 14h35);
--   - a ml.pedir_liberar_contato com o modo (soltar ou responder, só na retida), a ml.soltar_resposta_retida e a
--     ml.responder_retida;
--   - a ml.esperas_das_retidas: a escalada retida da prospecção que espera há 2 horas ou mais, dentro da janela da
--     missão e do horário do contato, ganha a espera curta (uma por dia por contato, a ml.espera_curta), uma vez.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.escaladas ADD COLUMN IF NOT EXISTS texto_retido_antes text CHECK (length(texto_retido_antes) <= 600);
ALTER TABLE ml.escaladas ADD COLUMN IF NOT EXISTS retida_em timestamptz;
ALTER TABLE ml.escaladas ADD COLUMN IF NOT EXISTS espera_em timestamptz;
ALTER TABLE ml.escaladas ADD COLUMN IF NOT EXISTS pela_maria boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ml.escaladas.texto_retido_antes IS 'Na retida pela Revisora, a primeira resposta retida (a original); o texto_retido é a última (DEC-470). Texto da Maria, limpo.';
COMMENT ON COLUMN ml.escaladas.retida_em IS 'Quando a resposta foi retida pela última vez (o começo das 2 horas da espera, DEC-470).';
COMMENT ON COLUMN ml.escaladas.espera_em IS 'Quando a espera das 2 horas foi decidida (saiu, ou não saiu porque já tinha saído uma no dia); uma vez por retenção (DEC-470).';
COMMENT ON COLUMN ml.escaladas.pela_maria IS 'O Jean respondeu com informação ("responde a retida da escalada N"): a Maria escreve do jeito dela, e a resposta passa pela Revisora (DEC-470).';

-- A conversa é de uma missão de prospecção (a da cerca e a do comando 10).
CREATE OR REPLACE FUNCTION ml.contato_na_prospeccao(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT mi.papel = 'prospeccao' FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id WHERE k.id = p_contato), false);
$fn$;
COMMENT ON FUNCTION ml.contato_na_prospeccao(bigint) IS 'O contato é de uma missão de prospecção (DEC-470).';
REVOKE ALL ON FUNCTION ml.contato_na_prospeccao(bigint) FROM PUBLIC;

-- A do sql/076 com a primeira resposta retida; na prospecção, a espera fica para depois de 2 horas sem o Jean.
CREATE OR REPLACE FUNCTION ml.registrar_retida(p_contato bigint, p_mensagem bigint, p_evento text, p_detalhe text, p_retido text,
                                               p_motivo text, p_retido_antes text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; v_espera text := ''; v_esc bigint; v_antes text; v_prosp boolean;
BEGIN
  IF p_mensagem IS NOT NULL AND ml.touch_point_ligado('geral.avisos_de_negocio') THEN
    r := ml.perguntar_ao_jean(p_contato, p_mensagem, 'retida', p_retido, p_motivo);
    IF r IS NOT NULL THEN
      v_esc := NULLIF((r->>'detalhe')::jsonb->>'escalada', '')::bigint;
      v_antes := ml.frase_limpa(p_retido_antes, 600);
      IF v_antes IS NOT DISTINCT FROM ml.frase_limpa(p_retido, 600) THEN v_antes := NULL; END IF;
      v_prosp := ml.contato_na_prospeccao(p_contato);
      UPDATE ml.escaladas SET texto_retido_antes = v_antes, retida_em = now(), espera_em = NULL WHERE id = v_esc;
      IF NOT v_prosp THEN v_espera := ml.espera_curta(p_contato); END IF;
      RETURN jsonb_set(r, '{detalhe}', to_jsonb(((r->>'detalhe')::jsonb
               || jsonb_build_object('espera', v_espera <> '', 'espera_em_2h', v_prosp, 'retido_antes', COALESCE(v_antes, '')))::text))
             || jsonb_build_object('espera', v_espera);
    END IF;
  END IF;
  RETURN jsonb_build_object('evento', p_evento, 'detalhe', COALESCE(p_detalhe, ''), 'espera', '');
END
$fn$;
COMMENT ON FUNCTION ml.registrar_retida(bigint, bigint, text, text, text, text, text) IS 'Workflow 21: a resposta que não saiu (DEC-259); a escalada "retida" com as duas respostas (a primeira e a última) e as regras; na prospecção, a espera curta só depois de 2 horas sem o Jean (DEC-470, trava 142).';
REVOKE ALL ON FUNCTION ml.registrar_retida(bigint, bigint, text, text, text, text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.registrar_retida(p_contato bigint, p_mensagem bigint, p_evento text, p_detalhe text, p_retido text, p_motivo text)
RETURNS jsonb
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.registrar_retida(p_contato, p_mensagem, p_evento, p_detalhe, p_retido, p_motivo, NULL::text);
$fn$;
COMMENT ON FUNCTION ml.registrar_retida(bigint, bigint, text, text, text, text) IS 'A assinatura antiga: a mesma, sem a primeira resposta retida (DEC-470).';
REVOKE ALL ON FUNCTION ml.registrar_retida(bigint, bigint, text, text, text, text) FROM PUBLIC;

-- A do sql/195: a informação do Jean (pela_maria) e a resposta à retida da prospecção nunca saem literais.
CREATE OR REPLACE FUNCTION ml.resposta_do_jean_literal(p_escalada bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT e.tipo IN ('pergunta', 'retida') AND e.mensagem_id IS NOT NULL AND NOT e.pela_maria
       AND NOT (e.tipo = 'retida' AND ml.contato_na_prospeccao(e.contato_id))
       AND NOT COALESCE(mi.da_empresa, false) AND NOT COALESCE(ml.chat_de_suporte(e.contato_id), false)
    FROM ml.escaladas e JOIN ml.contatos c ON c.id = e.contato_id LEFT JOIN ml.missoes mi ON mi.id = c.missao_id
    WHERE e.id = p_escalada), false);
$fn$;
COMMENT ON FUNCTION ml.resposta_do_jean_literal(bigint) IS 'A resposta do Jean a esta escalada vai à fila como ele escreveu, sem a IA (DEC-421): a pergunta e a retida, fora da empresa e do suporte; nunca a informação para a Maria nem a resposta à retida da prospecção (DEC-470).';
REVOKE ALL ON FUNCTION ml.resposta_do_jean_literal(bigint) FROM PUBLIC;

-- O "pode" da retida (trava 29): soltar a última retida ou responder com a informação do Jean; sem o modo, o de sempre.
CREATE OR REPLACE FUNCTION ml.pedir_liberar_contato(p_escalada bigint, p_orientacao text, p_modo text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.escaladas; r jsonb; v_info text := '';
BEGIN
  IF COALESCE(p_modo, '') = '' THEN RETURN ml.pedir_liberar_contato(p_escalada, p_orientacao); END IF;
  IF p_modo NOT IN ('soltar', 'responder') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'modo_invalido'); END IF;
  SELECT * INTO e FROM ml.escaladas WHERE id = p_escalada;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei'); END IF;
  IF e.estado = 'fechada' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'fechada') || ml.escalada_fechada(e.id); END IF;
  IF e.estado <> 'esperando' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_liberada', 'escalada_id', e.id); END IF;
  IF e.tipo <> 'retida' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_e_retida', 'escalada_id', e.id); END IF;
  IF p_modo = 'soltar' AND COALESCE(e.texto_retido, '') = '' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_texto', 'escalada_id', e.id);
  END IF;
  IF p_modo = 'responder' THEN
    -- A informação vai à IA: sem e-mail nem telefone (trava 81).
    v_info := COALESCE(ml.frase_do_jean(p_orientacao, 500, NULL), '');
    IF v_info = '' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_informacao', 'escalada_id', e.id); END IF;
  END IF;
  r := ml.criar_ordem_pendente('liberar_contato', jsonb_build_object('escalada_id', e.id, 'orientacao', v_info, 'modo', p_modo));
  RETURN r || jsonb_build_object('escalada_id', e.id, 'tipo', e.tipo, 'apelido', ml.apelido_do_contato(e.contato_id),
                                 'orientacao', v_info, 'modo', p_modo);
END
$fn$;
COMMENT ON FUNCTION ml.pedir_liberar_contato(bigint, text, text) IS 'Workflow 17: o "pode" da escalada com o modo (DEC-470): soltar a última resposta retida ou responder com a informação do Jean, só na retida; sem o modo, a de 2 argumentos.';
REVOKE ALL ON FUNCTION ml.pedir_liberar_contato(bigint, text, text) FROM PUBLIC;

-- "solta a retida da escalada N": a última retida vai à fila como a Maria escreveu, e o 22 confere a saída de sempre.
CREATE OR REPLACE FUNCTION ml.soltar_resposta_retida(p_escalada bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.escaladas; v_fila bigint;
BEGIN
  SELECT * INTO e FROM ml.escaladas WHERE id = p_escalada FOR UPDATE;
  IF NOT FOUND THEN RETURN ml.recusar_comando('liberar_contato', NULL, 'nao_achei'); END IF;
  IF e.estado = 'fechada' THEN RETURN ml.recusar_comando('liberar_contato', NULL, 'fechada') || ml.escalada_fechada(e.id); END IF;
  IF e.estado <> 'esperando' THEN RETURN ml.recusar_comando('liberar_contato', NULL, 'ja_liberada') || jsonb_build_object('escalada_id', e.id); END IF;
  IF e.tipo <> 'retida' THEN RETURN ml.recusar_comando('liberar_contato', NULL, 'nao_e_retida') || jsonb_build_object('escalada_id', e.id); END IF;
  IF COALESCE(e.texto_retido, '') = '' THEN RETURN ml.recusar_comando('liberar_contato', NULL, 'sem_texto') || jsonb_build_object('escalada_id', e.id); END IF;
  -- A espera que ainda não saiu (ou a resposta que ela escreveu sem saber) sai da fila (trava 77).
  PERFORM ml.tirar_respostas_na_fila(e.contato_id);
  v_fila := ml.enfileirar_resposta(e.contato_id, e.texto_retido, 'texto');
  UPDATE ml.escaladas SET estado = 'usada', liberada_em = now(), usada_em = now()
  WHERE contato_id = e.contato_id AND estado = 'esperando';
  UPDATE ml.contatos SET pausado_em = NULL, pausa = NULL WHERE id = e.contato_id;
  INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, missao_id, apelido, resultado, resumo)
  SELECT 'n8n', 'receber', 'jean', 'maria', c.missao_id, ml.apelido_do_contato(c.id), 'liberado', 'soltar_retida' FROM ml.contatos c WHERE c.id = e.contato_id;
  PERFORM ml.anotar_comando('liberar_contato', (SELECT missao_id FROM ml.contatos WHERE id = e.contato_id), true, NULL);
  RETURN jsonb_build_object('ok', true, 'escalada_id', e.id, 'contato_id', e.contato_id, 'na_fila', v_fila,
                            'apelido', ml.apelido_do_contato(e.contato_id), 'solta', true);
END
$fn$;
COMMENT ON FUNCTION ml.soltar_resposta_retida(bigint) IS 'O 73 (DEC-470, trava 142): a última resposta retida pela Revisora vai à fila como a Maria escreveu, depois do "pode"; o 22 confere a saída de sempre e segura o que não passa.';
REVOKE ALL ON FUNCTION ml.soltar_resposta_retida(bigint) FROM PUBLIC;

-- "responde a retida da escalada N: ...": a informação vai à Maria, que escreve do jeito dela (o 21 e a Revisora).
CREATE OR REPLACE FUNCTION ml.responder_retida(p_escalada bigint, p_informacao text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.escaladas;
BEGIN
  SELECT * INTO e FROM ml.escaladas WHERE id = p_escalada FOR UPDATE;
  IF NOT FOUND THEN RETURN ml.recusar_comando('liberar_contato', NULL, 'nao_achei'); END IF;
  IF e.estado = 'esperando' AND e.tipo <> 'retida' THEN RETURN ml.recusar_comando('liberar_contato', NULL, 'nao_e_retida') || jsonb_build_object('escalada_id', e.id); END IF;
  IF e.estado = 'esperando' AND COALESCE(ml.frase_do_jean(p_informacao, 500, NULL), '') = '' THEN
    RETURN ml.recusar_comando('liberar_contato', NULL, 'sem_informacao') || jsonb_build_object('escalada_id', e.id);
  END IF;
  IF e.estado = 'esperando' THEN UPDATE ml.escaladas SET pela_maria = true WHERE id = e.id; END IF;
  -- O resto é o "libera" de sempre (a fechada, a já liberada, a fila, a última mensagem da pessoa), sem as palavras do
  -- Jean na fila: o 73 chama o 21, que usa a informação como orientação, uma vez.
  RETURN ml.liberar_contato(p_escalada, p_informacao) || jsonb_build_object('pela_maria', true);
END
$fn$;
COMMENT ON FUNCTION ml.responder_retida(bigint, text) IS 'O 73 (DEC-470, trava 142): a informação do Jean na resposta retida vai à Maria como orientação; ela escreve do jeito dela, e a resposta passa de novo pela Revisora e pelo 22.';
REVOKE ALL ON FUNCTION ml.responder_retida(bigint, text) FROM PUBLIC;

-- O temporizador (o 93, de minuto em minuto): a espera curta da retida na prospecção, depois de 2 horas sem o Jean.
CREATE OR REPLACE FUNCTION ml.esperas_das_retidas()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record; v text; n integer := 0;
BEGIN
  FOR x IN
    SELECT e.id, e.contato_id FROM ml.escaladas e
    JOIN ml.contatos k ON k.id = e.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE e.tipo = 'retida' AND e.estado = 'esperando' AND e.retida_em IS NOT NULL AND e.espera_em IS NULL
      AND e.retida_em <= now() - interval '2 hours' AND mi.papel = 'prospeccao'
      AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
      AND k.estado <> 'saiu' AND k.apagado_em IS NULL AND k.esquecido_em IS NULL AND k.segurada_em IS NULL
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
    ORDER BY e.id
    FOR UPDATE OF e SKIP LOCKED
  LOOP
    v := ml.espera_curta(x.contato_id);
    UPDATE ml.escaladas SET espera_em = now() WHERE id = x.id;
    IF v <> '' THEN
      PERFORM ml.enfileirar_resposta(x.contato_id, v, 'texto');
      n := n + 1;
    END IF;
  END LOOP;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.esperas_das_retidas() IS 'O 93 (DEC-470, trava 142): a escalada retida da prospecção que espera o Jean há 2 horas ou mais, dentro da janela da missão e do horário do contato, ganha a espera curta da lista fixa, uma por dia por contato; nunca texto da IA.';
REVOKE ALL ON FUNCTION ml.esperas_das_retidas() FROM PUBLIC;
