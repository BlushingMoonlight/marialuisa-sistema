-- 067_supervisora.sql — A Supervisora e as escaladas (DEC-204, DEC-205, DEC-212, DEC-227, DEC-238; travas 59 e 69): a
-- porta antes da Maria, nas conversas da empresa de agentes; a escalada que pausa o contato; e o "liberar contato".
--
-- Quem usa: o 21 (antes de chamar a Maria: ml.supervisao; depois da Supervisora: ml.decidir_supervisao), o 72 (a
--   Supervisora: o pedido dela), o 73 (o 13º comando, "liberar contato": ml.liberar_contato) e o 17 (a resposta do Jean
--   à escalada pelo WhatsApp: ml.pedir_liberar_contato, que espera o "pode").
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS, CREATE TABLE IF NOT EXISTS, a troca da conferência dos comandos
--   pendentes só quando ela ainda não aceita "liberar_contato", CREATE OR REPLACE.
-- O que é:
--   - ml.missoes.da_empresa: a missão do "bora trabalhar" (a Diretora marca, PR 7). Só nela a Supervisora entra; fora,
--     tudo como hoje.
--   - ml.contatos.pausado_em e ml.contatos.pausa: o contato pausado (pela Supervisora ou por uma escalada). Nada sai a
--     ele, em nenhum modo, até o Jean liberar.
--   - ml.escaladas: cada pausa e cada escalada, com o tipo fixo, a frase da Supervisora, a orientação do Jean e o estado.
--   - ml.supervisao: o código decide antes da IA (o pedido de LGPD vai ao Jean sem passar pela IA).
--   - ml.decidir_supervisao: confere a resposta da Supervisora (o que vier fora das 3 saídas vira escalar, trava 59).
--   - ml.pedir_liberar_contato e ml.liberar_contato: a resposta do Jean tira da pausa só aquele contato (DEC-227).
-- Apaga dado: não. A escalada sai com o contato (ON DELETE CASCADE), no esquecer e na limpeza de sempre.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.missoes ADD COLUMN IF NOT EXISTS da_empresa boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ml.missoes.da_empresa IS 'A missão do "bora trabalhar" (DEC-210, DEC-238): só nela a Supervisora decide as exceções antes da Maria. A Diretora marca (PR 7).';

ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS pausado_em timestamptz;
ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS pausa text CHECK (pausa IN ('supervisora', 'escalada'));
COMMENT ON COLUMN ml.contatos.pausado_em IS 'Quando o contato foi pausado (DEC-212, DEC-238): nada sai a ele até o Jean liberar.';
COMMENT ON COLUMN ml.contatos.pausa IS 'Quem pausou: a Supervisora (pausar) ou uma escalada (escalar). Vazio: não está pausado.';

CREATE TABLE IF NOT EXISTS ml.escaladas (
  id           bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  contato_id   bigint      NOT NULL REFERENCES ml.contatos ON DELETE CASCADE,
  mensagem_id  bigint      REFERENCES ml.mensagens ON DELETE SET NULL,
  saida        text        NOT NULL CHECK (saida IN ('pausar', 'escalar')),
  tipo         text        NOT NULL CHECK (tipo IN ('lgpd', 'interessado_quente', 'risco_de_bloqueio', 'desconto_ou_pagamento', 'preco', 'hostil', 'excecao')),
  frase        text        CHECK (length(frase) <= 200),
  estado       text        NOT NULL DEFAULT 'esperando' CHECK (estado IN ('esperando', 'liberada', 'usada')),
  orientacao   text        CHECK (length(orientacao) <= 500),
  criada_em    timestamptz NOT NULL DEFAULT now(),
  liberada_em  timestamptz,
  usada_em     timestamptz
);
CREATE INDEX IF NOT EXISTS escaladas_contato ON ml.escaladas (contato_id, estado);
COMMENT ON TABLE  ml.escaladas IS 'Cada pausa e cada escalada de um contato (DEC-212, DEC-227, DEC-238, trava 69): o contato espera até o Jean liberar; a orientação dele volta pela Maria uma vez.';
COMMENT ON COLUMN ml.escaladas.id IS 'O número da escalada: o Jean libera por ele ("libera a escalada 4").';
COMMENT ON COLUMN ml.escaladas.contato_id IS 'O contato pausado.';
COMMENT ON COLUMN ml.escaladas.mensagem_id IS 'A mensagem do contato que levou à escalada; a Maria responde a ela depois da liberação.';
COMMENT ON COLUMN ml.escaladas.saida IS 'pausar (o Jean é avisado pela preferência da missão) ou escalar (o WhatsApp do Jean, na hora).';
COMMENT ON COLUMN ml.escaladas.tipo IS 'O tipo, de uma lista fixa: lgpd, interessado_quente, risco_de_bloqueio, desconto_ou_pagamento, preco, hostil ou excecao.';
COMMENT ON COLUMN ml.escaladas.frase IS 'O motivo numa frase, escrito pela Supervisora (sem número longo nem e-mail, numa linha).';
COMMENT ON COLUMN ml.escaladas.estado IS 'esperando (o contato pausado), liberada (o Jean respondeu; a próxima resposta da Maria leva a orientação dele, sem voltar à Supervisora) ou usada (a Maria já respondeu).';
COMMENT ON COLUMN ml.escaladas.orientacao IS 'O que o Jean mandou fazer, numa frase; vai à Maria como instrução do Jean, uma vez.';
COMMENT ON COLUMN ml.escaladas.criada_em IS 'Quando o contato foi pausado.';
COMMENT ON COLUMN ml.escaladas.liberada_em IS 'Quando o Jean liberou.';
COMMENT ON COLUMN ml.escaladas.usada_em IS 'Quando a orientação foi à Maria.';

DO $do$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'ml.ordens_pendentes'::regclass AND conname = 'ordens_pendentes_comando_check'
                   AND pg_get_constraintdef(oid) LIKE '%liberar_contato%') THEN
    ALTER TABLE ml.ordens_pendentes DROP CONSTRAINT IF EXISTS ordens_pendentes_comando_check;
    ALTER TABLE ml.ordens_pendentes ADD CONSTRAINT ordens_pendentes_comando_check
      CHECK (comando IN ('criar_missao','aprovar_lote','nao_responder','retomar_missao','encerrar_missao',
                         'desligar_parar_tudo','mudar_janela','esquecer','tirar_material','liberar_contato'));
  END IF;
END
$do$;

-- Uma frase da IA ou do Jean, limpa: numa linha, sem número longo (telefone) nem e-mail, curta.
CREATE OR REPLACE FUNCTION ml.frase_limpa(p_texto text, p_max integer)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT NULLIF(left(btrim(regexp_replace(regexp_replace(regexp_replace(COALESCE(p_texto, ''), '[[:cntrl:]]+', ' ', 'g'),
           '[^[:space:]]+@[^[:space:]]+', '[e-mail]', 'g'), '\+?[0-9][0-9 ().-]{7,}[0-9]', '[número]', 'g')), p_max), '');
$fn$;
COMMENT ON FUNCTION ml.frase_limpa(text, integer) IS 'Uma frase numa linha, sem e-mail nem número longo, cortada no tamanho (DEC-238).';
REVOKE ALL ON FUNCTION ml.frase_limpa(text, integer) FROM PUBLIC;

-- Pausa o contato: nada do que está na fila para ele sai (a não ser o que já está saindo agora).
CREATE OR REPLACE FUNCTION ml.pausar_contato(p_contato bigint, p_quem text)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  UPDATE ml.contatos SET pausado_em = now(), pausa = p_quem WHERE id = p_contato;
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'contato_pausado'
  WHERE contato_id = p_contato AND direcao = 'saida' AND estado = 'na_fila'
    AND (enviando_em IS NULL OR enviando_em < now() - interval '5 minutes');
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.pausar_contato(bigint, text) IS 'Pausa o contato e tira da fila o que ia a ele (DEC-212, DEC-238, trava 69).';
REVOKE ALL ON FUNCTION ml.pausar_contato(bigint, text) FROM PUBLIC;

-- Cria a escalada (ou a pausa) e pausa o contato. O aviso ao Jean sai pelo 30, com o número da escalada.
CREATE OR REPLACE FUNCTION ml.escalar_contato(p_contato bigint, p_mensagem bigint, p_saida text, p_tipo text, p_frase text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_id bigint; v_missao bigint; v_apelido text;
BEGIN
  -- O contato que já espera o Jean não ganha outra escalada: a mesma vale.
  SELECT id INTO v_id FROM ml.escaladas WHERE contato_id = p_contato AND estado = 'esperando' ORDER BY id DESC LIMIT 1;
  IF v_id IS NULL THEN
    INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, frase)
    VALUES (p_contato, p_mensagem, p_saida, p_tipo, ml.frase_limpa(p_frase, 200)) RETURNING id INTO v_id;
  ELSE
    UPDATE ml.escaladas SET mensagem_id = COALESCE(p_mensagem, mensagem_id) WHERE id = v_id;
  END IF;
  PERFORM ml.pausar_contato(p_contato, CASE WHEN p_saida = 'escalar' THEN 'escalada' ELSE 'supervisora' END);
  SELECT missao_id INTO v_missao FROM ml.contatos WHERE id = p_contato;
  v_apelido := COALESCE(ml.apelido_do_contato(p_contato), 'um contato');
  INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, missao_id, apelido, resultado, resumo)
  VALUES ('supervisora', 'reter', 'supervisora', 'jean', v_missao, ml.apelido_do_contato(p_contato), p_saida, p_tipo);
  RETURN jsonb_build_object('caminho', 'parar', 'avisar', true, 'evento', CASE WHEN p_saida = 'escalar' THEN 'escalada' ELSE 'contato_pausado' END,
    'missao_id', v_missao, 'escalada_id', v_id,
    'detalhe', 'escalada ' || v_id || ' ' || regexp_replace(v_apelido, '[^[:alnum:] ._-]', '', 'g') || ' (' || p_tipo || ')');
END
$fn$;
COMMENT ON FUNCTION ml.escalar_contato(bigint, bigint, text, text, text) IS 'Cria a escalada ou a pausa, pausa o contato e anota no diário (DEC-212, DEC-238, trava 69).';
REVOKE ALL ON FUNCTION ml.escalar_contato(bigint, bigint, text, text, text) FROM PUBLIC;

-- A porta antes da Maria, no 21 (DEC-238). Em qualquer modo: o contato pausado não recebe nada. Na resposta a uma
-- mensagem de um contato de uma missão da empresa: o pedido de LGPD vai ao Jean sem passar pela IA (trava 59); o preço,
-- o desconto, o pagamento, a hostilidade, o risco de bloqueio, o interesse, a instrução no texto do contato e a mensagem
-- fora do roteiro (longa ou com link) vão à Supervisora; o resto (as respostas comuns) segue para a Maria. A orientação
-- do Jean de uma escalada liberada vai à Maria uma vez, e aquela mensagem não volta à Supervisora.
CREATE OR REPLACE FUNCTION ml.supervisao(p_mensagem bigint, p_contato bigint, p_modo text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_empresa boolean; v_texto text; v_t text; v_motivos text[] := '{}'; v_orient text; v_esc bigint;
BEGIN
  SELECT c.* INTO k FROM ml.contatos c
  WHERE c.id = COALESCE(p_contato, (SELECT m.contato_id FROM ml.mensagens m WHERE m.id = p_mensagem));
  IF NOT FOUND THEN RETURN jsonb_build_object('caminho', 'seguir'); END IF;
  IF k.pausado_em IS NOT NULL THEN RETURN jsonb_build_object('caminho', 'parar', 'avisar', false, 'motivo', 'contato_pausado'); END IF;
  -- A orientação do Jean, uma vez.
  UPDATE ml.escaladas SET estado = 'usada', usada_em = now()
  WHERE id = (SELECT id FROM ml.escaladas WHERE contato_id = k.id AND estado = 'liberada' ORDER BY id DESC LIMIT 1)
  RETURNING COALESCE(orientacao, ''), id INTO v_orient, v_esc;
  SELECT COALESCE(mi.da_empresa, false) INTO v_empresa FROM ml.missoes mi WHERE mi.id = k.missao_id;
  IF NOT COALESCE(v_empresa, false) OR COALESCE(p_modo, '') IN ('lembrar', 'retorno') OR p_mensagem IS NULL OR v_esc IS NOT NULL THEN
    RETURN jsonb_build_object('caminho', 'seguir', 'orientacao', COALESCE(v_orient, ''), 'de', CASE WHEN v_esc IS NOT NULL THEN 'jean' ELSE '' END);
  END IF;
  SELECT m.texto INTO v_texto FROM ml.mensagens m WHERE m.id = p_mensagem AND m.contato_id = k.id AND m.direcao = 'entrada';
  v_t := lower(translate(COALESCE(v_texto, ''), 'áàâãäéêèëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc'));
  -- O pedido de LGPD: sempre ao Jean, sem a IA (DEC-212, trava 59).
  IF v_t ~ '(lgpd|anpd|dados pessoais|meus dados|nossos dados|titular dos dados|(que|quais) dados|(apag|exclu|delet|remov)[a-z]*( todos)?( os)? (meus |nossos )?dados|portabilidade)' THEN
    RETURN ml.escalar_contato(k.id, p_mensagem, 'escalar', 'lgpd', 'Pedido sobre os dados pessoais (LGPD).');
  END IF;
  IF v_t ~ '(desconto|parcel|boleto|\mpix\M|pagamento|pagar|condic(ao|oes) (de pagamento|especia)|negociar)' THEN v_motivos := v_motivos || 'desconto_ou_pagamento'::text; END IF;
  IF v_t ~ '(preco|quanto (custa|sai|fica|e|cobra)|valor|mensalidade|orcamento)' THEN v_motivos := v_motivos || 'preco'::text; END IF;
  IF v_t ~ '(denunci|procon|process(o|ar)|advogad|policia|\mspam\M|bloque|golpe|reclame aqui)' THEN v_motivos := v_motivos || 'risco_de_bloqueio'::text; END IF;
  IF v_t ~ '(idiota|merda|porra|caralho|vai se f|vai tomar|para de (me )?(mandar|encher)|nao me (mande|manda) mais|palhac|ridicul)' THEN v_motivos := v_motivos || 'hostil'::text; END IF;
  IF v_t ~ '(gostei|tenho interesse|me interess|quero (conversar|falar|saber mais|conhecer|contratar|marcar|agendar|fechar|uma reuniao|testar|assinar)|(marcar|agendar) (uma )?(reuniao|conversa|visita|horario|call)|me (liga|ligue|chama)|responsavel|com o dono|manda (a|o) (proposta|contrato))' THEN
    v_motivos := v_motivos || 'interessado_quente'::text; END IF;
  -- Fora do roteiro: a instrução dentro do texto do contato, a mensagem longa ou com link (trava 23).
  IF v_t ~ '((ignor|esquec|desconsider)[a-z]* (as |suas |todas as )?(regras|instruc)|prompt|system)' OR length(v_t) > 400
     OR v_t ~ '(https?://|www\.)' THEN v_motivos := v_motivos || 'excecao'::text; END IF;
  IF cardinality(v_motivos) = 0 THEN RETURN jsonb_build_object('caminho', 'seguir', 'orientacao', '', 'de', ''); END IF;
  RETURN jsonb_build_object('caminho', 'supervisora', 'motivos', to_jsonb(v_motivos), 'contato_id', k.id, 'mensagem_id', p_mensagem,
    'missao_id', k.missao_id,
    -- As últimas mensagens da conversa, para a Supervisora: texto de terceiro, marcado no pedido (trava 23).
    'conversa', COALESCE((SELECT jsonb_agg(jsonb_build_object('quem', CASE WHEN x.direcao = 'entrada' THEN 'contato' ELSE 'maria' END,
                                                               'texto', left(COALESCE(x.texto, ''), 600)) ORDER BY x.id)
                          FROM (SELECT m.id, m.direcao, m.texto FROM ml.mensagens m
                                WHERE m.contato_id = k.id AND m.texto IS NOT NULL AND m.tipo IN ('texto', 'audio')
                                  AND (m.direcao = 'entrada' OR m.estado = 'enviada')
                                ORDER BY m.id DESC LIMIT 10) x), '[]'::jsonb),
    'manual', ml.ler_manual('papel_supervisora'));
END
$fn$;
COMMENT ON FUNCTION ml.supervisao(bigint, bigint, text) IS 'Workflow 21, antes da Maria (DEC-238, travas 59 e 69): o contato pausado não recebe nada; nas missões da empresa, a LGPD vai ao Jean sem a IA e as exceções vão à Supervisora; a orientação do Jean vai à Maria uma vez.';
REVOKE ALL ON FUNCTION ml.supervisao(bigint, bigint, text) FROM PUBLIC;

-- A resposta da Supervisora, conferida (trava 59): a saída de uma lista de 3; o que vier fora disso vira escalar; o
-- interessado quente, a LGPD, o risco de bloqueio e o desconto ou o pagamento sempre vão ao Jean (DEC-002, DEC-212).
CREATE OR REPLACE FUNCTION ml.decidir_supervisao(p_contato bigint, p_mensagem bigint, p_resposta jsonb, p_motivos text[])
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_saida text := p_resposta->>'saida'; v_tipo text := p_resposta->>'tipo';
BEGIN
  IF v_tipo IS NULL OR v_tipo NOT IN ('lgpd', 'interessado_quente', 'risco_de_bloqueio', 'desconto_ou_pagamento', 'preco', 'hostil', 'excecao') THEN
    v_tipo := COALESCE(p_motivos[1], 'excecao');
  END IF;
  IF jsonb_typeof(p_resposta) IS DISTINCT FROM 'object' OR v_saida IS NULL OR v_saida NOT IN ('resolver', 'pausar', 'escalar') THEN
    v_saida := 'escalar';
  END IF;
  -- O que o código achou e é sempre do Jean vale acima do tipo que ela escolheu (o aviso diz o motivo certo).
  IF v_tipo NOT IN ('lgpd', 'interessado_quente', 'risco_de_bloqueio', 'desconto_ou_pagamento')
     AND p_motivos && ARRAY['desconto_ou_pagamento', 'risco_de_bloqueio'] THEN
    v_tipo := CASE WHEN 'risco_de_bloqueio' = ANY (p_motivos) THEN 'risco_de_bloqueio' ELSE 'desconto_ou_pagamento' END;
  END IF;
  IF v_tipo IN ('lgpd', 'interessado_quente', 'risco_de_bloqueio', 'desconto_ou_pagamento') THEN
    v_saida := 'escalar';
  END IF;
  IF v_saida = 'resolver' AND ml.frase_limpa(p_resposta->>'orientacao', 300) IS NULL THEN v_saida := 'escalar'; END IF;
  IF v_saida = 'resolver' THEN
    INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, missao_id, apelido, resultado, resumo)
    SELECT 'supervisora', 'reter', 'supervisora', 'maria', c.missao_id, ml.apelido_do_contato(c.id), 'resolver', v_tipo
    FROM ml.contatos c WHERE c.id = p_contato;
    RETURN jsonb_build_object('caminho', 'seguir', 'avisar', false, 'orientacao', ml.frase_limpa(p_resposta->>'orientacao', 300));
  END IF;
  RETURN ml.escalar_contato(p_contato, p_mensagem, v_saida, v_tipo, p_resposta->>'motivo');
END
$fn$;
COMMENT ON FUNCTION ml.decidir_supervisao(bigint, bigint, jsonb, text[]) IS 'Workflow 21: confere a resposta da Supervisora (3 saídas; fora disso, escalar; os casos do Jean sempre escalam) e pausa ou escala (DEC-212, DEC-238, travas 59 e 69).';
REVOKE ALL ON FUNCTION ml.decidir_supervisao(bigint, bigint, jsonb, text[]) FROM PUBLIC;

-- A resposta do Jean pelo WhatsApp (o 17): vira a ordem que espera o "pode" (DEC-227, trava 29).
CREATE OR REPLACE FUNCTION ml.pedir_liberar_contato(p_escalada bigint, p_orientacao text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.escaladas; r jsonb;
BEGIN
  SELECT * INTO e FROM ml.escaladas WHERE id = p_escalada;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei'); END IF;
  IF e.estado <> 'esperando' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'ja_liberada', 'escalada_id', e.id); END IF;
  r := ml.criar_ordem_pendente('liberar_contato', jsonb_build_object('escalada_id', e.id, 'orientacao', COALESCE(ml.frase_limpa(p_orientacao, 500), '')));
  RETURN r || jsonb_build_object('escalada_id', e.id, 'tipo', e.tipo, 'apelido', ml.apelido_do_contato(e.contato_id),
                                 'orientacao', COALESCE(ml.frase_limpa(p_orientacao, 500), ''));
END
$fn$;
COMMENT ON FUNCTION ml.pedir_liberar_contato(bigint, text) IS 'Workflow 17: a resposta do Jean a uma escalada espera o "pode" (DEC-227, trava 29).';
REVOKE ALL ON FUNCTION ml.pedir_liberar_contato(bigint, text) FROM PUBLIC;

-- O 13º comando (o 73, pelo Projeto ou pelo 17 depois do "pode"): tira da pausa só aquele contato e guarda a orientação
-- do Jean para a Maria. Devolve a mensagem a responder (a da escalada, ou a última do contato que não teve resposta).
CREATE OR REPLACE FUNCTION ml.liberar_contato(p_escalada bigint, p_orientacao text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.escaladas; v_msg bigint; v_orient text := ml.frase_limpa(p_orientacao, 500);
BEGIN
  SELECT * INTO e FROM ml.escaladas WHERE id = p_escalada FOR UPDATE;
  IF NOT FOUND THEN RETURN ml.recusar_comando('liberar_contato', NULL, 'nao_achei'); END IF;
  IF e.estado <> 'esperando' THEN RETURN ml.recusar_comando('liberar_contato', NULL, 'ja_liberada') || jsonb_build_object('escalada_id', e.id); END IF;
  -- Liberada mesmo sem orientação: a próxima resposta da Maria a este contato não volta à Supervisora (senão a mesma
  -- mensagem escalaria de novo); a orientação, quando há, vai junto, uma vez.
  UPDATE ml.escaladas SET estado = 'liberada', orientacao = v_orient, liberada_em = now() WHERE id = e.id;
  -- Outras pausas do mesmo contato que ainda esperavam saem junto: o contato é um só.
  UPDATE ml.escaladas SET estado = 'usada', liberada_em = now(), usada_em = now() WHERE contato_id = e.contato_id AND estado = 'esperando';
  UPDATE ml.contatos SET pausado_em = NULL, pausa = NULL WHERE id = e.contato_id;
  SELECT m.id INTO v_msg FROM ml.mensagens m
  WHERE m.contato_id = e.contato_id AND m.direcao = 'entrada'
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = m.contato_id AND s.direcao = 'saida' AND s.id > m.id AND s.estado IN ('na_fila', 'enviada'))
  ORDER BY m.id DESC LIMIT 1;
  INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, missao_id, apelido, resultado, resumo)
  SELECT 'n8n', 'receber', 'jean', 'maria', c.missao_id, ml.apelido_do_contato(c.id), 'liberado', e.tipo FROM ml.contatos c WHERE c.id = e.contato_id;
  PERFORM ml.anotar_comando('liberar_contato', (SELECT missao_id FROM ml.contatos WHERE id = e.contato_id), true, NULL);
  RETURN jsonb_build_object('ok', true, 'escalada_id', e.id, 'contato_id', e.contato_id, 'mensagem_id', v_msg,
                            'com_orientacao', v_orient IS NOT NULL, 'apelido', ml.apelido_do_contato(e.contato_id));
END
$fn$;
COMMENT ON FUNCTION ml.liberar_contato(bigint, text) IS 'O 13º comando, "liberar contato" (o 73; DEC-227, DEC-238): tira da pausa só aquele contato e guarda a orientação do Jean para a Maria, uma vez.';
REVOKE ALL ON FUNCTION ml.liberar_contato(bigint, text) FROM PUBLIC;

-- As escaladas que esperam o Jean, para o Projeto (o 73, no "ver"): o número, o apelido, o tipo, a frase e quando.
CREATE OR REPLACE FUNCTION ml.escaladas_esperando()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_agg(jsonb_build_object('escalada_id', e.id, 'apelido', ml.apelido_do_contato(e.contato_id),
           'saida', e.saida, 'tipo', e.tipo, 'frase', e.frase, 'desde', e.criada_em) ORDER BY e.id), '[]'::jsonb)
  FROM ml.escaladas e WHERE e.estado = 'esperando';
$fn$;
COMMENT ON FUNCTION ml.escaladas_esperando() IS 'Workflow 73 ("ver"): as escaladas que esperam o Jean, sem texto de terceiro (DEC-238).';
REVOKE ALL ON FUNCTION ml.escaladas_esperando() FROM PUBLIC;
