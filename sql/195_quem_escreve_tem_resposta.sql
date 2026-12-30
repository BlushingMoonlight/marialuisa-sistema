-- 195_quem_escreve_tem_resposta.sql — Os 3 defeitos da Maria vistos em 14/12/2026 (DEC-419, DEC-420 e DEC-421; trava 127).
-- Quem usa: o 93 (a ml.respostas_para_avisar, a cada minuto, que vai ao 30) e o 73 (a ml.liberar_contato).
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS e CREATE OR REPLACE.
-- Apaga dado: não.
--
-- O que é: em 3 partes.
--   1. Quem escreve e fica sem resposta (DEC-419), fora das missões da empresa (que tem os alarmes dela): a mensagem que ficou "sem resposta da IA" (a IA que falhou, ou a
--      missão pausada, que guarda a mensagem para a volta) e a mensagem do contato pausado por uma escalada ou da
--      conversa segurada pelo Projeto, que a Maria não responde, viram um aviso ao Jean na hora (o 93 roda a cada
--      minuto), com o porquê e o que ele manda para destravar. Uma vez por contato a cada hora. Antes, o Jean só ficava
--      sabendo ao abrir a conversa. A IA parada e o teto de verba já avisam o Jean (uma vez) e ficam de fora.
--   2. O aviso de que o contato respondeu diz a verdade (DEC-420): com o contato pausado, a conversa segurada ou a missão
--      pausada, o aviso leva o porquê (o 30 diz que ela não responde e o que destrava), no lugar do "sigo a conversa sem
--      esperar você".
--   3. A resposta do Jean à pergunta e à resposta retida sai com as palavras dele (DEC-421): fora das missões da empresa
--      e fora do chat do suporte, o "libera a escalada N, e a resposta" põe a resposta do Jean na fila do contato como
--      ele escreveu, sem passar pela IA, como o recado. Antes, a IA reescrevia a resposta e acrescentava fatos da
--      conversa (uma data), a conferência de saída (trava 80) segurava a versão dela, e a conversa voltava ao Jean, em
--      volta. A conferência das respostas na fila (a ml.desmentidos_na_fila, trava 103) não segura o que o Jean escreveu;
--      como no recado, o 22 tira os sinais de sempre (dois-pontos, travessão) e passa a ml.conferir_saida (emoji, se dizer
--      humana, fechar ou pagar, CPF e CNPJ, dado do Jean) e a conferência de venda (o nome do Jean para fora, trava 101).
--      Nas missões da empresa e no suporte, nada muda.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- As colunas ----------
ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS sem_resposta_avisada_em timestamptz;
COMMENT ON COLUMN ml.contatos.sem_resposta_avisada_em IS 'Quando o Jean foi avisado de que uma mensagem deste contato ficou sem resposta, e por quê (DEC-419): no máximo uma vez por hora.';
ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS palavras_do_jean boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ml.mensagens.palavras_do_jean IS 'A resposta do Jean a uma pergunta ou a uma resposta retida, na fila como ele escreveu (DEC-421): a conferência das respostas da Maria na fila não a segura.';

-- ---------- 1 e 2. O porquê de ela não responder agora ----------
-- A resposta do Jean a esta escalada sai como ele escreveu (DEC-421)? Na pergunta e na resposta retida, com a mensagem
-- da pessoa, fora das missões da empresa e fora do chat do suporte (DEC-400, em que ela responde como quem sabe). A
-- ml.liberar_contato e o aviso (o que o Jean escreve para destravar) usam a mesma conta.
CREATE OR REPLACE FUNCTION ml.resposta_do_jean_literal(p_escalada bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT e.tipo IN ('pergunta', 'retida') AND e.mensagem_id IS NOT NULL
       AND NOT COALESCE(mi.da_empresa, false) AND NOT COALESCE(ml.chat_de_suporte(e.contato_id), false)
    FROM ml.escaladas e JOIN ml.contatos c ON c.id = e.contato_id LEFT JOIN ml.missoes mi ON mi.id = c.missao_id
    WHERE e.id = p_escalada), false);
$fn$;
COMMENT ON FUNCTION ml.resposta_do_jean_literal(bigint) IS 'A resposta do Jean a esta escalada vai à fila como ele escreveu, sem a IA (DEC-421): a pergunta e a retida, fora da empresa e do suporte.';
REVOKE ALL ON FUNCTION ml.resposta_do_jean_literal(bigint) FROM PUBLIC;

-- O que impede a Maria de responder a este contato agora: a conversa segurada pelo Projeto, o contato pausado por uma
-- escalada (com o número dela) ou a missão pausada; nada, quando ela responde.
CREATE OR REPLACE FUNCTION ml.por_que_nao_responde(p_contato bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN k.segurada_em IS NOT NULL THEN jsonb_build_object('parada', 'conversa_segurada')
    WHEN k.pausado_em IS NOT NULL THEN (
      SELECT jsonb_strip_nulls(jsonb_build_object('parada', 'contato_pausado', 'esc', e.id,
        -- Como o Jean destrava: "e a resposta" quando ela sai como ele escreveu; "e o que eu faço" quando vai à IA.
        'como', CASE WHEN e.id IS NULL THEN NULL WHEN ml.resposta_do_jean_literal(e.id) THEN 'resposta' ELSE 'orientacao' END))
      FROM (SELECT 1) um LEFT JOIN LATERAL (SELECT x.id FROM ml.escaladas x WHERE x.contato_id = k.id AND x.estado = 'esperando'
                                           ORDER BY x.id DESC LIMIT 1) e ON true)
    WHEN k.ativo AND mi.estado = 'pausada' THEN jsonb_build_object('parada', 'missao_pausada')
  END
  FROM ml.contatos k LEFT JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE k.id = p_contato;
$fn$;
COMMENT ON FUNCTION ml.por_que_nao_responde(bigint) IS 'O que impede a Maria de responder ao contato agora (DEC-419, DEC-420): a conversa segurada, o contato pausado por uma escalada (com o número e como o Jean destrava: a resposta, que sai como ele escreveu, ou o que ela faz) ou a missão pausada; nada, quando ela responde.';
REVOKE ALL ON FUNCTION ml.por_que_nao_responde(bigint) FROM PUBLIC;

-- A do sql/161, com o porquê no aviso da resposta (DEC-420) e o aviso da mensagem que ficou sem resposta (DEC-419). O 93
-- manda ao 30 só o evento "contato_respondeu": o que ficou sem resposta vai com ele, com a marca "sem_resposta".
CREATE OR REPLACE FUNCTION ml.respostas_para_avisar()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record; v jsonb := '[]'; v_por jsonb; v_motivo text; g ml.estado_geral; v_teto boolean;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('respostas_para_avisar'));
  -- 1. Quem respondeu depois de pelo menos 1 hora sem escrever (DEC-353), agora com o porquê, quando ela não responde.
  FOR x IN
    SELECT k.id, k.missao_id, k.marca, k.nome, k.numero, min(m.criada_em) AS em
    FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
    WHERE m.direcao = 'entrada' AND m.criada_em > now() - interval '30 minutes'
      AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      -- O contato da secretária já avisa pelo recado (DEC-110, DEC-376), e o grupo não é uma pessoa: nenhum dos dois.
      AND k.tipo <> 'grupo'
      AND NOT EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.papel = 'secretaria')
      AND (k.resposta_avisada_em IS NULL OR k.resposta_avisada_em < m.criada_em)
      AND EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.estado = 'enviada'
                  AND s.criada_em < m.criada_em)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada' AND e.id <> m.id
                      AND e.criada_em < m.criada_em AND e.criada_em > m.criada_em - interval '1 hour')
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
    GROUP BY k.id, k.missao_id, k.marca, k.nome, k.numero
    ORDER BY k.id
    LIMIT 20
  LOOP
    v_por := ml.por_que_nao_responde(x.id);
    -- O porquê já foi dito: a mesma mensagem não vira um segundo aviso pela parte 2.
    UPDATE ml.contatos SET resposta_avisada_em = now(),
      sem_resposta_avisada_em = CASE WHEN v_por IS NOT NULL THEN now() ELSE sem_resposta_avisada_em END
    WHERE id = x.id;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'contato_respondeu', 'contato_id', x.id, 'missao_id', x.missao_id,
      'detalhe', (jsonb_strip_nulls(jsonb_build_object(
        'marca', CASE x.marca WHEN 'rxsync' THEN 'RXSync' WHEN 'avx' THEN 'AVX' END,
        'nome', ml.texto_curto(substring(regexp_replace(COALESCE(x.nome, ''), '[^[:alpha:] ''-]', ' ', 'g') from '([[:alpha:]''-]+)'), 40),
        'final', NULLIF(right(regexp_replace(COALESCE(x.numero, ''), '[^0-9]', '', 'g'), 4), ''),
        'contato', x.id)) || COALESCE(v_por, '{}'))::text));
  END LOOP;
  -- 2. A mensagem que ficou sem resposta (DEC-419): a "sem resposta da IA" (a IA que falhou ou a missão pausada) e a do
  -- contato pausado ou da conversa segurada, que ninguém responde, depois de 1 minuto. Uma vez por contato a cada hora.
  -- Fica de fora: a IA parada e o teto de verba (já avisam o Jean, uma vez, e o 05 responde quando voltarem), o áudio
  -- ainda na transcrição (a resposta vem com ele), a mensagem que a resposta fixa atendeu, a que já tem resposta, a que
  -- abriu a escalada que espera ou veio antes dela (o aviso da escalada já saiu), quem saiu, o grupo, a lista do não, os
  -- bloqueados e os contatos das missões da empresa de agentes (a empresa tem os alarmes dela).
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  v_teto := COALESCE((SELECT vb.cortada IS NOT NULL FROM ml.verba vb WHERE vb.id), false);
  FOR x IN
    SELECT DISTINCT ON (k.id) k.id, k.missao_id, k.marca, k.nome, k.numero, m.estado AS estado_msg
    FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
    WHERE m.direcao = 'entrada' AND m.criada_em > now() - interval '30 minutes'
      AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.tipo <> 'grupo'
      AND (k.sem_resposta_avisada_em IS NULL OR (k.sem_resposta_avisada_em < m.criada_em AND k.sem_resposta_avisada_em < now() - interval '1 hour'))
      AND NOT ml.tratada_pela_fixa(m.id)
      AND m.id > COALESCE((SELECT max(e.mensagem_id) FROM ml.escaladas e WHERE e.contato_id = k.id AND e.estado = 'esperando'), 0)
      AND NOT EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.da_empresa)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.id > m.id
                      AND s.estado IN ('na_fila', 'enviada', 'enviando'))
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      AND ((m.estado = 'sem_resposta_ia' AND NOT COALESCE(g.ia_parada, false) AND NOT v_teto
            AND (k.audio_chegou_em IS NULL OR k.audio_chegou_em < now() - interval '3 minutes'))
           OR (m.estado = 'recebida' AND m.criada_em < now() - interval '1 minute'
               AND (k.pausado_em IS NOT NULL OR k.segurada_em IS NOT NULL)))
    ORDER BY k.id, m.id DESC
    LIMIT 20
  LOOP
    v_por := ml.por_que_nao_responde(x.id);
    v_motivo := COALESCE(v_por->>'parada', CASE WHEN x.estado_msg = 'sem_resposta_ia' THEN 'erro_da_ia' END);
    CONTINUE WHEN v_motivo IS NULL;
    UPDATE ml.contatos SET sem_resposta_avisada_em = now(), resposta_avisada_em = now() WHERE id = x.id;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'contato_respondeu', 'contato_id', x.id, 'missao_id', x.missao_id,
      'detalhe', (jsonb_strip_nulls(jsonb_build_object(
        'marca', CASE x.marca WHEN 'rxsync' THEN 'RXSync' WHEN 'avx' THEN 'AVX' END,
        'nome', ml.texto_curto(substring(regexp_replace(COALESCE(x.nome, ''), '[^[:alpha:] ''-]', ' ', 'g') from '([[:alpha:]''-]+)'), 40),
        'final', NULLIF(right(regexp_replace(COALESCE(x.numero, ''), '[^0-9]', '', 'g'), 4), ''),
        'contato', x.id, 'sem_resposta', true, 'parada', v_motivo)) || COALESCE(v_por, '{}'))::text));
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.respostas_para_avisar() IS 'Workflow 93, a cada minuto, ao 30 como "contato_respondeu": quem respondeu à Maria depois de pelo menos 1 hora sem escrever, uma vez por resposta, com o porquê quando ela não responde (DEC-353, DEC-420); e a mensagem que ficou sem resposta (a IA que falhou, a missão pausada, o contato pausado, a conversa segurada), com o porquê, uma vez por contato a cada hora (DEC-419, trava 127). A marca, o primeiro nome, o final do número e o contato; nunca o texto.';
REVOKE ALL ON FUNCTION ml.respostas_para_avisar() FROM PUBLIC;

-- ---------- 3. A resposta do Jean com as palavras dele ----------
-- A do sql/119, sem a resposta que o Jean escreveu (DEC-421).
CREATE OR REPLACE FUNCTION ml.desmentidos_na_fila()
RETURNS TABLE (mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint,
               entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE m ml.mensagens; r jsonb;
BEGIN
  FOR m IN SELECT x.* FROM ml.mensagens x
           WHERE x.direcao = 'saida' AND x.estado = 'na_fila' AND x.lote_id IS NULL AND x.parte_de IS NULL
             AND x.enviando_em IS NULL AND x.tipo = 'texto' AND x.contato_id IS NOT NULL
             AND NOT x.palavras_do_jean
             AND x.criada_em > now() - interval '7 days'
           ORDER BY x.id LIMIT 50
           FOR UPDATE OF x SKIP LOCKED LOOP
    r := ml.segurar_desmentido(jsonb_build_object('na_fila', m.id), m.contato_id, 'false');
    IF r ? 'aviso' THEN
      RETURN QUERY SELECT m.id, r->>'aviso', NULL::text, NULL::text, r->>'detalhe', (r->>'missao_id')::bigint, m.contato_id, NULL::bigint;
    END IF;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.desmentidos_na_fila() IS 'Workflow 22, antes da fila: a conferência da ml.segurar_desmentido em toda resposta dela na fila, de qualquer origem (o retorno, a retomada, o lembrete); a que não pode sair sozinha vai ao lote que espera o Jean, e o 22 avisa pelo 30 (DEC-322, trava 103). A resposta que o Jean escreveu não é conferida (DEC-421).';
REVOKE ALL ON FUNCTION ml.desmentidos_na_fila() FROM PUBLIC;

-- A do sql/076, com a resposta do Jean na fila como ele escreveu (DEC-421).
CREATE OR REPLACE FUNCTION ml.liberar_contato(p_escalada bigint, p_orientacao text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.escaladas; v_msg bigint; v_orient text := ml.frase_limpa(p_orientacao, 500); v_todos boolean := false;
        v_oficial text; v_motivo text; k ml.contatos; v_palavras boolean := false; v_fila bigint;
BEGIN
  SELECT * INTO e FROM ml.escaladas WHERE id = p_escalada FOR UPDATE;
  IF NOT FOUND THEN RETURN ml.recusar_comando('liberar_contato', NULL, 'nao_achei'); END IF;
  IF e.estado <> 'esperando' THEN RETURN ml.recusar_comando('liberar_contato', NULL, 'ja_liberada') || jsonb_build_object('escalada_id', e.id); END IF;
  -- "pra todos" (DEC-259): a resposta vale também para as próximas pessoas, depois do PR no arquivo do negócio. O
  -- começo sai da orientação; a Maria recebe só a resposta.
  -- Só com a vírgula (ou dois-pontos, ponto e vírgula, traço) depois: "para todos os planos tem lembrete" é a resposta.
  IF e.tipo IN ('pergunta', 'retida') AND v_orient ~* '^\s*(pra|para) (todos|todo mundo)\s*[,:;-]' THEN
    v_todos := true;
    v_orient := ml.frase_limpa(regexp_replace(v_orient, '^\s*(pra|para) (todos|todo mundo)\s*[,:;-]+\s*', '', 'i'), 500);
  END IF;
  -- A resposta do Jean sai com as palavras dele (DEC-421): na pergunta e na resposta retida, fora das missões da empresa
  -- e fora do chat do suporte (DEC-400, em que ela responde como quem sabe), com a resposta escrita.
  v_palavras := v_orient IS NOT NULL AND ml.resposta_do_jean_literal(e.id);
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
    v_fila := ml.enfileirar_resposta(e.contato_id, v_orient, 'texto');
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
COMMENT ON FUNCTION ml.liberar_contato(bigint, text) IS 'O 13º comando, "liberar contato" (o 73; DEC-227, DEC-241): tira da pausa só aquele contato e guarda a orientação do Jean para a Maria, uma vez; na pergunta e na resposta retida, tira da fila a resposta dela que não saiu e guarda o "pra todos" para o PR (DEC-259, travas 74 e 77); fora da empresa e do suporte, a resposta do Jean vai à fila como ele escreveu, sem a IA (DEC-421, trava 127).';
REVOKE ALL ON FUNCTION ml.liberar_contato(bigint, text) FROM PUBLIC;
