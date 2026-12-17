-- 217_resposta_liberada_inteira.sql — A resposta que o Jean libera numa escalada sai inteira para o contato (DEC-457;
-- trava 127): o e-mail e o telefone do próprio contato passam, e o corte nunca quebra uma palavra.
-- Quem usa: o 17 (a ml.pedir_liberar_contato, no "libera a escalada N, <resposta>", que guarda a resposta na ordem
--   pendente até o "pode") e o 73 (a ml.liberar_contato, pelo Projeto ou pelo 17 depois do "pode").
-- Pode rodar de novo: sim. Só CREATE OR REPLACE.
-- Apaga dado: não.
--
-- O que é: o defeito de 17/12/2026. A resposta do Jean passava pela ml.frase_limpa (sql/070), que troca todo e-mail por
-- "[e-mail]", todo número longo por "[número]" e corta pelo tamanho com left(). O Jean mandou o e-mail da própria
-- contato para ela entrar no sistema, e saiu "[e-mail]"; outra resposta saiu cortada no meio da palavra. Agora:
--   1. ml.cortar_sem_quebrar: corta no fim da última frase (se ela guarda a maior parte do texto) ou da última palavra
--      inteira que cabe; quando o texto chega já no limite (o 17 e o 73 cortam em 500 antes do banco), a última
--      palavra pode ter vindo cortada e sai.
--   2. ml.frase_do_jean: a mesma limpeza da ml.frase_limpa (uma linha, sem e-mail nem número longo), com o corte da
--      ml.cortar_sem_quebrar; com o contato, o e-mail e o telefone que JÁ estão gravados no cadastro dele
--      (ml.contatos.email e ml.contatos.numero, o telefone só pela forma única inteira, nunca o de grupo) passam inteiros;
--      qualquer outro e-mail ou telefone continua trocado.
--   3. ml.pedir_liberar_contato e ml.liberar_contato (as do sql/199, o resto igual): a resposta que vai à fila do
--      contato, com as palavras do Jean (DEC-421), usa a ml.frase_do_jean com o contato; o que fica para a IA (a
--      orientação da escalada, que a ml.usar_orientacao entrega ao 21) e a resposta "pra todos" (que vai ao arquivo do
--      negócio) continuam sem o e-mail e sem o telefone (trava 81), agora sem cortar palavra.
-- A ml.frase_limpa não muda: os outros caminhos (as fichas, o CRM, a empresa de agentes) continuam como estavam.
-- A conferência de saída do 22 (ml.conferir_saida e a de venda) continua valendo para a resposta.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O corte sem quebrar palavra ----------
CREATE OR REPLACE FUNCTION ml.cortar_sem_quebrar(p_texto text, p_max integer, p_veio_cortado boolean DEFAULT false)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE s text; f text;
BEGIN
  IF p_texto IS NULL OR p_max IS NULL OR p_max < 1 THEN RETURN NULL; END IF;
  IF length(p_texto) <= p_max AND NOT COALESCE(p_veio_cortado, false) THEN RETURN p_texto; END IF;
  s := left(p_texto, p_max);
  -- A última palavra só cabe inteira quando o que vem logo depois do corte é um espaço; senão, sai. Uma "palavra" maior
  -- que o limite inteiro (sem espaço nenhum) fica como está: não há onde cortar.
  IF NOT (length(p_texto) > p_max AND substr(p_texto, p_max + 1, 1) ~ '[[:space:]]') THEN
    s := COALESCE(substring(s FROM '^(.*)[[:space:]]'), s);
  END IF;
  -- O fim da última frase que cabe, quando ele guarda a maior parte do texto (60% ou mais).
  f := substring(s FROM '^(.*[.!?…])(?:[[:space:]]|$)');
  IF f IS NOT NULL AND length(f) >= length(s) * 0.6 THEN s := f; END IF;
  RETURN NULLIF(regexp_replace(s, '[[:space:],;:–—-]+$', ''), '');
END
$fn$;
COMMENT ON FUNCTION ml.cortar_sem_quebrar(text, integer, boolean) IS 'Corta no limite sem quebrar palavra (DEC-457): no fim da última frase que guarda a maior parte do texto ou da última palavra inteira; com p_veio_cortado (o texto chegou já cortado no limite), a última palavra sai.';
REVOKE ALL ON FUNCTION ml.cortar_sem_quebrar(text, integer, boolean) FROM PUBLIC;

-- ---------- 2. A frase do Jean ----------
CREATE OR REPLACE FUNCTION ml.frase_do_jean(p_texto text, p_max integer, p_contato bigint DEFAULT NULL,
                                            p_veio_cortado boolean DEFAULT NULL)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  t text; v_email text; v_numero text; v_tok text;
  v_guardados text[] := '{}'; v_marca text; i integer;
BEGIN
  IF p_texto IS NULL THEN RETURN NULL; END IF;
  t := regexp_replace(p_texto, '[[:cntrl:]]+', ' ', 'g');
  IF p_contato IS NOT NULL THEN
    SELECT NULLIF(lower(btrim(k.email)), ''), NULLIF(btrim(k.numero), '') INTO v_email, v_numero
    FROM ml.contatos k WHERE k.id = p_contato;
  END IF;
  -- O e-mail do próprio contato: o mesmo que está no cadastro (sem a pontuação em volta, sem diferença de maiúscula)
  -- fica guardado numa marca, que a troca geral não pega, e volta no fim.
  IF v_email IS NOT NULL THEN
    FOR v_tok IN SELECT DISTINCT x[1] FROM regexp_matches(t, '([^[:space:]]+@[^[:space:]]+)', 'g') x LOOP
      CONTINUE WHEN lower(regexp_replace(v_tok, '^[^[:alnum:]]+|[^[:alnum:]]+$', '', 'g')) <> v_email;
      v_guardados := v_guardados || v_tok;
      v_marca := chr(1) || cardinality(v_guardados) || chr(1);
      t := regexp_replace(t, '(^|[[:space:]])' || regexp_replace(v_tok, '([^[:alnum:][:space:]])', '\\\1', 'g')
                             || '(?=[[:space:]]|$)', '\1' || v_marca, 'g');
    END LOOP;
  END IF;
  t := regexp_replace(t, '[^[:space:]]+@[^[:space:]]+', '[e-mail]', 'g');
  -- O telefone do próprio contato: só quando a forma única do número escrito (a ml.normalizar_numero, com ou sem o 55,
  -- o 9 e os sinais) é igual, inteira, ao número do cadastro. O que não vira número de telefone (o CPF, o número de
  -- fora sem o "+", dois números colados) não passa, e o contato de grupo (o identificador, não um telefone) nunca passa.
  IF v_numero ~ '^[0-9]{10,15}$' THEN
    FOR v_tok IN SELECT DISTINCT x[1] FROM regexp_matches(t, '(\+?[0-9][0-9 ().-]{7,}[0-9])', 'g') x LOOP
      CONTINUE WHEN NOT COALESCE(ml.normalizar_numero(v_tok) = v_numero, false);
      v_guardados := v_guardados || v_tok;
      v_marca := chr(1) || cardinality(v_guardados) || chr(1);
      t := regexp_replace(t, '(^|[^0-9+])' || regexp_replace(v_tok, '([^[:alnum:][:space:]])', '\\\1', 'g')
                             || '(?=[^0-9]|$)', '\1' || v_marca, 'g');
    END LOOP;
  END IF;
  t := regexp_replace(t, '\+?[0-9][0-9 ().-]{7,}[0-9]', '[número]', 'g');
  FOR i IN 1 .. COALESCE(cardinality(v_guardados), 0) LOOP
    t := replace(t, chr(1) || i || chr(1), v_guardados[i]);
  END LOOP;
  RETURN NULLIF(ml.cortar_sem_quebrar(btrim(t), p_max, COALESCE(p_veio_cortado, length(p_texto) >= p_max)), '');
END
$fn$;
COMMENT ON FUNCTION ml.frase_do_jean(text, integer, bigint, boolean) IS 'A resposta do Jean numa linha (DEC-457): sem e-mail nem número longo, como a ml.frase_limpa, cortada sem quebrar palavra; com o contato, o e-mail e o telefone gravados no cadastro dele passam inteiros, e qualquer outro continua trocado.';
REVOKE ALL ON FUNCTION ml.frase_do_jean(text, integer, bigint, boolean) FROM PUBLIC;

-- ---------- 3. A liberação ----------
-- A do sql/199, com a resposta pela ml.frase_do_jean com o contato (ela vai inteira para a ordem pendente, e o 73 a
-- recebe depois do "pode"); o resto igual.
CREATE OR REPLACE FUNCTION ml.pedir_liberar_contato(p_escalada bigint, p_orientacao text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.escaladas; r jsonb; v_resposta text;
BEGIN
  SELECT * INTO e FROM ml.escaladas WHERE id = p_escalada;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei'); END IF;
  -- A fechada (DEC-430): nunca "já foi liberada"; o 17 diz quando, por quê e o que o Jean pode fazer.
  IF e.estado = 'fechada' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'fechada') || ml.escalada_fechada(e.id); END IF;
  IF e.estado <> 'esperando' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_liberada', 'escalada_id', e.id); END IF;
  v_resposta := COALESCE(ml.frase_do_jean(p_orientacao, 500, e.contato_id), '');
  r := ml.criar_ordem_pendente('liberar_contato', jsonb_build_object('escalada_id', e.id, 'orientacao', v_resposta));
  RETURN r || jsonb_build_object('escalada_id', e.id, 'tipo', e.tipo, 'apelido', ml.apelido_do_contato(e.contato_id),
                                 'orientacao', v_resposta);
END
$fn$;
COMMENT ON FUNCTION ml.pedir_liberar_contato(bigint, text) IS 'Workflow 17: a resposta do Jean a uma escalada espera o "pode" (DEC-227, trava 29), guardada inteira, com o e-mail e o telefone do próprio contato e sem palavra cortada (DEC-457); a escalada fechada volta com o motivo "fechada", a data, a hora, o porquê gravado e se o contato continua pausado (DEC-430), nunca como liberada.';
REVOKE ALL ON FUNCTION ml.pedir_liberar_contato(bigint, text) FROM PUBLIC;

-- A do sql/199: a resposta que vai à fila do contato (as palavras do Jean, DEC-421) pela ml.frase_do_jean com o
-- contato; a orientação que fica para a IA e a resposta "pra todos", pela ml.frase_do_jean sem o contato (trava 81);
-- o resto igual.
CREATE OR REPLACE FUNCTION ml.liberar_contato(p_escalada bigint, p_orientacao text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.escaladas; v_msg bigint; v_orient text; v_resposta text; v_bruta text := p_orientacao; v_todos boolean := false;
        v_cortado boolean := length(COALESCE(p_orientacao, '')) >= 500;
        v_oficial text; v_motivo text; k ml.contatos; v_palavras boolean := false; v_fila bigint;
BEGIN
  SELECT * INTO e FROM ml.escaladas WHERE id = p_escalada FOR UPDATE;
  IF NOT FOUND THEN RETURN ml.recusar_comando('liberar_contato', NULL, 'nao_achei'); END IF;
  -- A fechada (DEC-431): pelo Projeto, a mesma resposta do WhatsApp (DEC-430), nunca "já liberada".
  IF e.estado = 'fechada' THEN
    RETURN ml.recusar_comando('liberar_contato', NULL, 'fechada') || ml.escalada_fechada(e.id);
  END IF;
  IF e.estado <> 'esperando' THEN RETURN ml.recusar_comando('liberar_contato', NULL, 'ja_liberada') || jsonb_build_object('escalada_id', e.id); END IF;
  -- "pra todos" (DEC-259): a resposta vale também para as próximas pessoas, depois do PR no arquivo do negócio. O
  -- começo sai da orientação; a Maria recebe só a resposta.
  -- Só com a vírgula (ou dois-pontos, ponto e vírgula, traço) depois: "para todos os planos tem lembrete" é a resposta.
  IF e.tipo IN ('pergunta', 'retida')
     AND regexp_replace(COALESCE(v_bruta, ''), '[[:cntrl:]]+', ' ', 'g') ~* '^\s*(pra|para) (todos|todo mundo)\s*[,:;-]' THEN
    v_todos := true;
    v_bruta := regexp_replace(regexp_replace(v_bruta, '[[:cntrl:]]+', ' ', 'g'), '^\s*(pra|para) (todos|todo mundo)\s*[,:;-]+\s*', '', 'i');
  END IF;
  -- O que fica para a IA e para o arquivo do negócio: sem e-mail nem telefone (trava 81). O que vai ao contato: com o
  -- e-mail e o telefone do cadastro dele (DEC-457). Os dois sem palavra cortada.
  v_orient := ml.frase_do_jean(v_bruta, 500, NULL, v_cortado);
  v_resposta := ml.frase_do_jean(v_bruta, 500, e.contato_id, v_cortado);
  -- A resposta do Jean sai com as palavras dele (DEC-421): na pergunta e na resposta retida, fora das missões da empresa
  -- e fora do chat do suporte (DEC-400, em que ela responde como quem sabe), com a resposta escrita.
  v_palavras := v_resposta IS NOT NULL AND ml.resposta_do_jean_literal(e.id);
  -- Liberada mesmo sem orientação: a próxima resposta da Maria a este contato não volta à Supervisora (senão a mesma
  -- mensagem escalaria de novo); a orientação, quando há, vai junto, uma vez.
  UPDATE ml.escaladas SET estado = 'liberada', orientacao = v_orient, liberada_em = now() WHERE id = e.id;
  -- Outras pausas do mesmo contato que ainda esperavam saem junto: o contato é um só.
  UPDATE ml.escaladas SET estado = 'usada', liberada_em = now(), usada_em = now() WHERE contato_id = e.contato_id AND estado = 'esperando';
  UPDATE ml.contatos SET pausado_em = NULL, pausa = NULL WHERE id = e.contato_id;
  -- Na pergunta e na resposta retida (DEC-259), a resposta do Jean tira da fila a dela que ainda não saiu (trava 77): a
  -- espera curta ou a que ela escreveu sem saber.
  IF e.tipo IN ('pergunta', 'retida') THEN PERFORM ml.tirar_respostas_na_fila(e.contato_id); END IF;
  IF v_palavras THEN
    -- Na fila como o Jean escreveu, sem a IA (DEC-421, trava 127): o gatilho ml.usar_orientacao gasta a escalada, e o 73
    -- não chama o 21 (nada de mensagem da pessoa para responder).
    v_fila := ml.enfileirar_resposta(e.contato_id, v_resposta, 'texto');
    UPDATE ml.mensagens SET palavras_do_jean = true WHERE id = v_fila OR parte_de = v_fila;
    UPDATE ml.escaladas SET estado = 'usada', usada_em = now() WHERE id = e.id AND estado = 'liberada';
  ELSE
    SELECT m.id INTO v_msg FROM ml.mensagens m
    WHERE m.contato_id = e.contato_id AND m.direcao = 'entrada' AND m.id >= COALESCE(e.mensagem_id, 0)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = m.contato_id AND s.direcao = 'saida' AND s.id > m.id AND s.estado IN ('na_fila', 'enviada'))
    ORDER BY m.id DESC LIMIT 1;
    -- Na pergunta e na resposta retida, a conversa não parou: ela já respondeu depois, e a resposta do Jean vai à última
    -- mensagem da pessoa (a da escalada já tem uma mais nova, e o 21 não responderia a ela).
    IF v_msg IS NULL AND e.tipo IN ('pergunta', 'retida') AND v_orient IS NOT NULL THEN
      SELECT max(m.id) INTO v_msg FROM ml.mensagens m WHERE m.contato_id = e.contato_id AND m.direcao = 'entrada';
    END IF;
  END IF;
  -- O "precisa do Jean" sai com a resposta dele: a próxima pergunta que ela não sabe avisa de novo.
  IF e.tipo = 'pergunta' THEN
    UPDATE ml.contatos SET estado = 'respondeu' WHERE id = e.contato_id AND estado = 'precisa_do_jean';
  END IF;
  -- A resposta "pra todos": preço, desconto e exceção nunca viram resposta oficial (trava 74); o resto espera o PR.
  IF v_todos AND v_orient IS NOT NULL THEN
    SELECT * INTO k FROM ml.contatos WHERE id = e.contato_id;
    -- Qualquer número, por algarismo ou por extenso, conta como preço: a resposta oficial com número vem do arquivo.
    v_motivo := CASE WHEN lower(v_orient) ~ '([0-9]|r\$|\mreais\M|\mreal\M|\mpre[cç]o|\mvalor|\mcust|\mpor m[eê]s|\mmensal|\manual\M|\mmil\M|\mcem\M|\mcento\M|\m(duzent|trezent|quatrocent|quinhent|seiscent|setecent|oitocent|novecent)|\m(vinte|trinta|quarenta|cinquenta|sessenta|setenta|oitenta|noventa)\M|%|\mpor cento)' THEN 'preco'
                     WHEN lower(v_orient) ~ '(\mdesconto|\mabatimento|\mbrinde|\mgratis\M|\mgrátis\M)' THEN 'desconto'
                     WHEN lower(v_orient) ~ '(\mexce[cç][aã]o|\mexcepcional|\msó (pra|para) (você|voce|ele|ela)|\mdessa vez)' THEN 'excecao' END;
    v_oficial := CASE WHEN v_motivo IS NULL THEN 'esperando_pr' ELSE 'recusada' END;
    IF k.marca IN (SELECT marca FROM ml.marcas) THEN
      INSERT INTO ml.respostas_oficiais (marca, escalada_id, pergunta, texto, estado, motivo)
      VALUES (k.marca, e.id, e.frase_pessoa, v_orient, v_oficial, v_motivo);
    END IF;
  END IF;
  INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, missao_id, apelido, resultado, resumo)
  SELECT 'n8n', 'receber', 'jean', 'maria', c.missao_id, ml.apelido_do_contato(c.id), 'liberado', e.tipo FROM ml.contatos c WHERE c.id = e.contato_id;
  PERFORM ml.anotar_comando('liberar_contato', (SELECT missao_id FROM ml.contatos WHERE id = e.contato_id), true, NULL);
  RETURN jsonb_build_object('ok', true, 'escalada_id', e.id, 'contato_id', e.contato_id, 'mensagem_id', v_msg,
                            'com_orientacao', v_orient IS NOT NULL, 'apelido', ml.apelido_do_contato(e.contato_id),
                            'pra_todos', v_oficial, 'motivo_recusa', v_motivo, 'palavras_do_jean', v_palavras,
                            'na_fila', v_fila);
END
$fn$;
COMMENT ON FUNCTION ml.liberar_contato(bigint, text) IS 'O 13º comando, "liberar contato" (o 73; DEC-227, DEC-241): tira da pausa só aquele contato e guarda a orientação do Jean para a Maria, uma vez; na pergunta e na resposta retida, tira da fila a resposta dela que não saiu e guarda o "pra todos" para o PR (DEC-259, travas 74 e 77); fora da empresa e do suporte, a resposta do Jean vai à fila como ele escreveu, sem a IA (DEC-421, trava 127), com o e-mail e o telefone do próprio contato e sem palavra cortada (DEC-457); a orientação para a IA continua sem contato (trava 81); a escalada fechada volta com o motivo "fechada", como no WhatsApp (DEC-431).';
REVOKE ALL ON FUNCTION ml.liberar_contato(bigint, text) FROM PUBLIC;
