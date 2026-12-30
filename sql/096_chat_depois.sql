-- 096_chat_depois.sql. O que é: o que ficou para depois no chat do site do RXSync (DEC-287, seção 3.3 de
-- `docs/fluxo/negocios.md`). Quem usa: o 93 (a vez do chat, pela `ml.chats_a_fazer`), o 21 (a gravação, pela
-- `ml.gravar_retomada`, e o contexto da conversa, pela `ml.duvida_do_chat`).
-- Pode rodar de novo: sim. `ADD COLUMN IF NOT EXISTS`, `DROP CONSTRAINT IF EXISTS` e `CREATE OR REPLACE`.
--   - Se o 21 falha (a IA fora, o tempo acabou, a resposta longa demais), a vez do chat volta uma vez, 10 minutos
--     depois, e outra, se falhar de novo: até 2 tentativas a mais, dentro do mesmo 1 dia da pergunta, com as mesmas
--     conferências da saída, e só sem resposta da pessoa no WhatsApp, sem outra vez do site dela aberta e sem um chat
--     mais novo dela. A resposta entra uma vez só, mesmo com um 21 atrasado e a volta ao mesmo tempo (`ja_saiu`). Cada
--     falha continua avisando o Jean (a falha do 93).
--   - Quando ela não sabe (o `precisa_do_jean`), a dúvida fica na vez por até 7 dias, e o 21 a recebe no modo de sempre
--     quando a pessoa responde no WhatsApp: a apresentação fixa não diz qual era a dúvida, e sem ela a Maria não sabe do
--     que a pessoa está falando. Quando ela respondeu, a dúvida sai na hora, como antes (a resposta já está na conversa).
--   - A dúvida sai antes dos 7 dias quando a vez para, quando nada saiu no prazo de 1 dia (a apresentação descartada
--     conta como nada), ou quando a pessoa sai, é esquecida, apagada, bloqueada ou entra na lista do não.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. As tentativas da vez do chat.
-- ---------------------------------------------------------------------------------------------------------------
ALTER TABLE ml.retomadas ADD COLUMN IF NOT EXISTS chat_tentativas smallint NOT NULL DEFAULT 0;
ALTER TABLE ml.retomadas DROP CONSTRAINT IF EXISTS retomadas_chat_tentativas_check;
ALTER TABLE ml.retomadas ADD CONSTRAINT retomadas_chat_tentativas_check CHECK (chat_tentativas BETWEEN 0 AND 2);
COMMENT ON COLUMN ml.retomadas.chat_tentativas IS 'Na vez do chat do site (DEC-287): quantas vezes ela voltou porque o 21 falhou (até 2). Zero no resto.';
COMMENT ON COLUMN ml.retomadas.detalhe IS 'Os campos fixos do evento (DEC-266), a cidade da ficha da AVX (DEC-267) ou a dúvida do chat do site (DEC-284, até 1.000 letras, sem e-mail nem número longo). A dúvida sai quando ela responde; quando ela não sabe, fica até 7 dias, para o 21 entender a resposta da pessoa (DEC-287).';

-- ---------------------------------------------------------------------------------------------------------------
-- 2. A gravação: a dúvida fica quando ela não sabe ou quando a resposta não entrou.
-- ---------------------------------------------------------------------------------------------------------------

-- A do 094 (DEC-284), com a dúvida guardada quando ela não sabe e quando a resposta veio longa demais (o 93 tenta de
-- novo, DEC-287). O resto, como antes.
CREATE OR REPLACE FUNCTION ml.gravar_retomada(p_retomada bigint, p_texto text, p_estado text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; v_texto text := NULLIF(btrim(COALESCE(p_texto, '')), ''); v_fila bigint; v_chat boolean; v_jean boolean; v_espera text;
BEGIN
  SELECT * INTO r FROM ml.retomadas WHERE id = p_retomada FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale'); END IF;
  v_chat := r.gatilho = 'chat.iniciado';
  -- A resposta deste chat já entrou (um 21 atrasado e a volta, ao mesmo tempo): nada entra de novo (DEC-287).
  IF v_chat AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = r.contato_id AND m.direcao = 'saida' AND m.chamada_em = r.evento_em) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'ja_saiu');
  END IF;
  IF NOT ml.retomada_vale(p_retomada) THEN
    -- A vez já não vale: a dúvida sai.
    IF v_chat AND r.detalhe ? 'duvida' THEN UPDATE ml.retomadas SET detalhe = detalhe - 'duvida' WHERE id = r.id; END IF;
    RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale');
  END IF;
  -- Quando ela não sabe, a resposta depende do Jean (ele já tem a dúvida pelo aviso do lead novo). A primeira mensagem
  -- vem de um número que a pessoa não conhece: a apresentação fixa e a espera curta (a fixa, se já saiu uma hoje).
  v_jean := v_chat AND lower(btrim(COALESCE(p_estado, ''))) = 'precisa_do_jean';
  IF v_jean THEN
    v_espera := COALESCE(NULLIF(ml.espera_curta(r.contato_id), ''), 'vou confirmar isso e já te falo');
    v_texto := 'Oi, aqui é a Maria, da RXSync, sobre a sua dúvida no chat do site. '
            || upper(left(v_espera, 1)) || substr(v_espera, 2) || '.';
  END IF;
  -- Longa demais: nada entra e a dúvida fica, para a vez voltar (DEC-287).
  IF length(v_texto) > 1500 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_longa'); END IF;
  -- Ela respondeu (ou não valia escrever): a dúvida sai, e fica só o que ela respondeu na conversa. Quando ela não
  -- sabe, a dúvida fica até 7 dias (DEC-287).
  IF v_chat AND NOT v_jean AND r.detalhe ? 'duvida' THEN UPDATE ml.retomadas SET detalhe = detalhe - 'duvida' WHERE id = r.id; END IF;
  IF v_texto IS NULL THEN RETURN jsonb_build_object('ok', true, 'na_fila', NULL); END IF;
  v_fila := ml.enfileirar_resposta(r.contato_id, v_texto, 'texto');
  IF v_chat THEN
    PERFORM ml.marcar_chamada(v_fila, r.evento_em);
  ELSE
    PERFORM ml.marcar_iniciativa(v_fila, 'retomada');
  END IF;
  RETURN jsonb_build_object('ok', true, 'na_fila', v_fila, 'missao_id', (SELECT k.missao_id FROM ml.contatos k WHERE k.id = r.contato_id));
END
$fn$;
COMMENT ON FUNCTION ml.gravar_retomada(bigint, text, text) IS 'Workflow 21, no modo "retomada": o contato na fila, que sai pelas travas de sempre; vazio conta como feito (DEC-260); a mensagem vai marcada como iniciativa (DEC-277), menos a resposta ao chat do site, que leva a hora do pedido e, quando ela não sabe, é a apresentação fixa com a espera curta (DEC-284). No chat, a resposta entra uma vez só (ja_saiu), e a dúvida sai quando ela responde e fica quando ela não sabe ou quando a resposta veio longa demais (DEC-287).';
REVOKE ALL ON FUNCTION ml.gravar_retomada(bigint, text, text) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. A vez do chat, de minuto em minuto, com a volta quando o 21 falhou.
-- ---------------------------------------------------------------------------------------------------------------

-- A do 094 (DEC-284), com a limpeza nova da dúvida e a volta da vez cujo 21 falhou (DEC-287). A vez acabada que
-- volta: a do chat, dada como feita há mais de 10 minutos, ainda com a dúvida (a gravação não rodou ou a resposta veio
-- longa demais), sem nada saído com a hora do pedido, dentro do prazo, com o rxsync.chat ligado, menos de 2 voltas,
-- com as conferências da saída, sem resposta da pessoa no WhatsApp, sem outra vez do site dela aberta e sem um chat
-- mais novo dela (pelo número, na marca). Ela volta ativa e sai pela mesma conferência de sempre.
CREATE OR REPLACE FUNCTION ml.chats_a_fazer(p_limite integer)
RETURNS TABLE (retomada_id bigint, missao_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; v record;
BEGIN
  -- A dúvida que já não serve sai: a vez parada; a acabada de outro jeito; a de mais de 7 dias; a que passou do prazo
  -- sem nada ter saído (a apresentação descartada conta como nada); a de quem saiu, foi esquecido, apagado, bloqueado
  -- ou está na lista do não.
  UPDATE ml.retomadas r SET detalhe = r.detalhe - 'duvida'
  WHERE r.gatilho = 'chat.iniciado' AND r.detalhe ? 'duvida'
    AND (r.estado = 'parada'
      OR (r.estado = 'fim' AND (r.motivo IS DISTINCT FROM 'tres_contatos' OR r.acabou_em < now() - interval '7 days'))
      OR (r.estado = 'fim' AND now() > r.evento_em + ml.prazo_do_caso(r.gatilho)
          AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = r.contato_id AND m.direcao = 'saida' AND m.chamada_em = r.evento_em
                            AND m.estado IN ('na_fila', 'enviada')))
      OR EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = r.contato_id
                   AND (k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
                        OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
                        OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac))));
  -- Com o "parar tudo" ou o número fora, nada (travas 12 e 13).
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- A vez cujo 21 falhou volta (DEC-287), com as mesmas conferências da saída (o contato e a missão, o bloqueio, a lista
  -- do não), só a mais nova da pessoa na marca e com nenhuma outra vez do site dela aberta, olhando o número, como a
  -- ml.abrir_retomada, e com a mesma trava dela.
  FOR v IN
    SELECT q.id, q.marca, k.numero_hmac, k.id AS contato FROM ml.retomadas q
      JOIN ml.contatos k ON k.id = q.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE q.gatilho = 'chat.iniciado' AND q.estado = 'fim' AND q.motivo = 'tres_contatos' AND q.detalhe ? 'duvida'
      AND q.chat_tentativas < 2 AND q.acabou_em < now() - interval '10 minutes'
      AND now() <= q.evento_em + ml.prazo_do_caso(q.gatilho)
      AND ml.retomada_ligada(q.marca, q.gatilho)
      AND k.ativo AND k.pausado_em IS NULL AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      AND mi.estado = 'em_andamento'
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.chamada_em = q.evento_em)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= q.evento_em)
    ORDER BY q.evento_em, q.id
  LOOP
    PERFORM pg_advisory_xact_lock(hashtext('retomada:' || v.marca || ':' || COALESCE(v.numero_hmac, v.contato::text)));
    UPDATE ml.retomadas r SET estado = 'ativa', passo = 0, motivo = NULL, acabou_em = NULL, proximo_em = now(),
                              chat_tentativas = r.chat_tentativas + 1
    WHERE r.id = v.id AND r.estado = 'fim'
      -- Nenhuma outra vez do site da pessoa aberta, nem um chat mais novo, em nenhum contato do número na marca.
      AND NOT EXISTS (SELECT 1 FROM ml.retomadas o JOIN ml.contatos ko ON ko.id = o.contato_id
                      WHERE o.id <> v.id AND o.marca = v.marca
                        AND (ko.id = v.contato OR ko.numero_hmac = v.numero_hmac)
                        AND ((o.estado IN ('esperando', 'ativa')
                              AND o.gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido', 'ficha.concluida', 'chat.iniciado'))
                          OR (o.gatilho = 'chat.iniciado' AND (o.evento_em, o.id) > (r.evento_em, r.id))));
  END LOOP;
  RETURN QUERY
  WITH c AS (
    SELECT r.id FROM ml.retomadas r
      JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE r.gatilho = 'chat.iniciado' AND r.estado = 'ativa' AND r.passo = 0 AND r.proximo_em <= now()
      AND now() <= r.evento_em + ml.prazo_do_caso(r.gatilho)
      AND ml.retomada_ligada(r.marca, r.gatilho)
      AND k.ativo AND k.pausado_em IS NULL AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      AND mi.estado = 'em_andamento'
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= r.evento_em)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
    ORDER BY r.proximo_em, r.id LIMIT GREATEST(COALESCE(p_limite, 5), 0) FOR UPDATE OF r SKIP LOCKED
  ), u AS (
    UPDATE ml.retomadas r SET passo = 1, ultima_vez_em = now(), estado = 'fim', motivo = 'tres_contatos', acabou_em = now()
    FROM c WHERE r.id = c.id
    RETURNING r.id, r.contato_id
  )
  SELECT u.id, k.missao_id FROM u JOIN ml.contatos k ON k.id = u.contato_id ORDER BY u.id;
END
$fn$;
COMMENT ON FUNCTION ml.chats_a_fazer(integer) IS 'Workflow 93, a cada minuto: a vez do chat do site do RXSync que sai agora, a qualquer hora, uma por chat (DEC-284), e a que volta, até 2 vezes, quando o 21 falhou (DEC-287); o 21 escreve no modo "retomada". Nada com o "parar tudo", o número fora, o rxsync.chat desligado, o bloqueio, a lista do não, a pausa ou algo na fila; a dúvida que já não serve sai do detalhe.';
REVOKE ALL ON FUNCTION ml.chats_a_fazer(integer) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. A dúvida no contexto da conversa, quando a pessoa responde depois.
-- ---------------------------------------------------------------------------------------------------------------

-- O 21, no modo de sempre (DEC-287): a dúvida do chat que ela não soube responder, da vez mais nova dos últimos 7 dias,
-- quando a apresentação fixa saiu (ou está na fila). Só do contato ativo, que não saiu, nem foi esquecido nem apagado.
CREATE OR REPLACE FUNCTION ml.duvida_do_chat(p_contato bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT r.detalhe->>'duvida'
  FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id
  WHERE r.contato_id = p_contato AND r.gatilho = 'chat.iniciado' AND r.estado = 'fim' AND r.motivo = 'tres_contatos'
    AND r.detalhe ? 'duvida' AND r.acabou_em >= now() - interval '7 days'
    AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = r.contato_id AND m.direcao = 'saida' AND m.chamada_em = r.evento_em
                  AND m.estado IN ('na_fila', 'enviada'))
    AND k.ativo AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
  ORDER BY r.evento_em DESC, r.id DESC
  LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.duvida_do_chat(bigint) IS 'Workflow 21, no modo de sempre: a dúvida do chat do site que ela não soube responder (a apresentação fixa saiu), por até 7 dias, para entender a resposta da pessoa (DEC-287). Vazia no resto.';
REVOKE ALL ON FUNCTION ml.duvida_do_chat(bigint) FROM PUBLIC;
