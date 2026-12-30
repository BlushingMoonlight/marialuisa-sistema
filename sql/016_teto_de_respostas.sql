-- 016_teto_de_respostas.sql — O teto de respostas por contato: nenhum laço de mensagens sem freio.
--
-- O que é: a correção do item 1 da revisão independente da Fase 2 (DEC-115). Antes, toda mensagem de um contato ia à IA
--   e a resposta saía na hora, sem teto: um robô do outro lado mandando 40 mensagens seguidas recebia 40 respostas.
-- Quem usa: o 20 (ml.receber_mensagem, pela ml.receber_e_atender) e o 21 (ml.gravar_resposta).
-- Pode rodar de novo: sim. IF NOT EXISTS e CREATE OR REPLACE.
-- O que muda:
--   (1) o teto: ao chegar a 20 respostas a um contato na última hora ou a 60 no último dia (as respostas da IA e as fixas, as que saem
--       fora de lote); acima dele, ela não responde (nem a IA é chamada) e o Jean é avisado uma vez por dia por contato;
--   (2) vale para a secretária, o orçamento e a prospecção; a saída (o opt-out) continua valendo sempre;
--   (3) a ml.receber_mensagem e a ml.gravar_resposta do 013, com o teto (o resto igual).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. O teto
-- ---------------------------------------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS ml.tetos_avisados (
  contato_id bigint NOT NULL REFERENCES ml.contatos ON DELETE CASCADE,
  dia        date   NOT NULL,
  PRIMARY KEY (contato_id, dia)
);
COMMENT ON TABLE  ml.tetos_avisados IS 'O dia em que o Jean foi avisado de que um contato passou do teto de respostas: um aviso por contato por dia (DEC-115). Sai em 2 dias.';
COMMENT ON COLUMN ml.tetos_avisados.contato_id IS 'O contato que passou do teto.';
COMMENT ON COLUMN ml.tetos_avisados.dia IS 'O dia do aviso, no horário de Brasília.';

-- As respostas que saíram (ou vão sair) a um contato, fora de lote: as da IA e as fixas.
CREATE OR REPLACE FUNCTION ml.passou_do_teto(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT count(*) FILTER (WHERE m.criada_em > now() - interval '1 hour') >= 20
      OR count(*) >= 60
  FROM ml.mensagens m
  WHERE m.contato_id = p_contato AND m.direcao = 'saida' AND m.lote_id IS NULL
    AND m.estado <> 'descartada' AND m.criada_em > now() - interval '1 day';
$fn$;
COMMENT ON FUNCTION ml.passou_do_teto(bigint) IS 'Workflows 20 e 21: o contato chegou a 20 respostas na última hora ou a 60 no último dia (DEC-115).';

-- Avisa uma vez por dia por contato: devolve true só na primeira vez do dia.
CREATE OR REPLACE FUNCTION ml.avisar_teto(p_contato bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  DELETE FROM ml.tetos_avisados WHERE dia < (now() AT TIME ZONE 'America/Sao_Paulo')::date - 2;
  INSERT INTO ml.tetos_avisados (contato_id, dia) VALUES (p_contato, (now() AT TIME ZONE 'America/Sao_Paulo')::date)
  ON CONFLICT DO NOTHING;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n = 1;
END
$fn$;
COMMENT ON FUNCTION ml.avisar_teto(bigint) IS 'Workflows 20 e 21: o aviso do teto de respostas, uma vez por dia por contato (DEC-115).';

-- ---------------------------------------------------------------------------------------------------------------
-- 2. A ml.receber_mensagem do 013, com o teto antes das palavras fixas e da IA
-- ---------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION ml.receber_mensagem(p_hmac_pessoa text, p_hmac_conversa text, p_grupo boolean, p_texto text,
                                               p_tipo text, p_citados text[])
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_pessoa text := CASE WHEN p_hmac_pessoa ~ '^[0-9a-f]{64}$' THEN p_hmac_pessoa END;
  v_tipo   text := CASE WHEN p_tipo IN ('texto', 'foto', 'audio') THEN p_tipo ELSE 'texto' END;
  v_texto  text := NULLIF(left(btrim(COALESCE(p_texto, '')), 20000), '');
  c        jsonb;
  k        ml.contatos;
  mi       ml.missoes;
  v_msg    bigint;
  v_fixa   text;
  v_novo   boolean;
BEGIN
  IF COALESCE(p_hmac_conversa, '') !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'conversa sem número'; END IF;
  -- Num grupo, sem o telefone de quem escreveu, não dá para conferir a lista nem o opt-out da pessoa: não vai à IA, não
  -- guarda o texto, e o Jean fica sabendo uma vez por dia por grupo (DEC-083).
  IF p_grupo AND v_pessoa IS NULL THEN
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.numero_hmac = p_hmac_conversa AND m.contato_id IS NULL
                   AND m.direcao = 'entrada' AND m.criada_em > now() - interval '24 hours') THEN
      INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
      VALUES (NULL, p_hmac_conversa, 'entrada', NULL, v_tipo, 'recebida');
      RETURN jsonb_build_object('acao', 'nada', 'aviso', 'mensagem_sem_numero');
    END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;
  v_pessoa := COALESCE(v_pessoa, p_hmac_conversa);
  c := CASE WHEN v_texto IS NULL THEN '{}'::jsonb ELSE ml.conferir_entrada(v_texto) END;

  -- A lista dos que ela não responde (trava 28): nada vai à IA, nada é guardado; o pedido de saída vale em silêncio.
  IF ml.registrar_ignorado(v_pessoa) THEN
    IF (c->>'sair')::boolean THEN PERFORM ml.registrar_saida(v_pessoa); END IF;
    RETURN jsonb_build_object('acao', 'ignorar');
  END IF;

  SELECT * INTO k FROM ml.contatos WHERE numero_hmac = p_hmac_conversa AND ativo;
  -- O contato da secretária com ela pausada ou encerrada: como quem escreve de fora (DEC-110).
  IF k.id IS NOT NULL AND EXISTS (SELECT 1 FROM ml.missoes x WHERE x.id = k.missao_id AND x.papel = 'secretaria' AND x.estado <> 'em_andamento') THEN
    k := NULL;
  END IF;

  -- O opt-out, de qualquer número (trava 1). No grupo, bloqueia a pessoa e para de escrever no grupo (trava 21).
  IF (c->>'sair')::boolean THEN
    v_novo := NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = v_pessoa);
    PERFORM ml.registrar_saida(v_pessoa, CASE WHEN p_grupo THEN k.id END);
    -- Confirma uma vez só: depois, silêncio (o fluxo, seção 4).
    IF v_novo AND NOT p_grupo AND ml.pode_confirmar_saida() THEN
      RETURN jsonb_build_object('acao', 'confirmar_saida', 'texto', ml.texto_fixo('saida', NULL));
    END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;

  -- De fora de missão, com a secretária ligada e fora de grupo: ela atende (DEC-110). O 20 manda o número, e a
  -- ml.entrar_na_secretaria abre (ou reabre) o contato na secretária.
  IF k.id IS NULL AND NOT p_grupo AND ml.secretaria_ligada() IS NOT NULL THEN
    RETURN jsonb_build_object('acao', 'secretaria');
  END IF;
  -- De fora de missão: não responde, não guarda o texto; o Jean fica sabendo uma vez por dia por número.
  IF k.id IS NULL THEN
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.numero_hmac = v_pessoa AND m.contato_id IS NULL
                   AND m.direcao = 'entrada' AND m.criada_em > now() - interval '24 hours') THEN
      INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
      VALUES (NULL, v_pessoa, 'entrada', NULL, v_tipo, 'recebida');
      RETURN jsonb_build_object('acao', 'nada', 'aviso', 'mensagem_de_fora');
    END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;

  -- O teto de respostas por contato (DEC-115): chegou a 20 respostas na última hora ou a 60 no último dia, a mensagem
  -- fica guardada, ela não responde (nem a IA, nem a resposta fixa, nem o áudio é transcrito) e o Jean é avisado uma vez
  -- por dia por contato. A saída (acima) continua valendo sempre.
  -- O contato fica preso enquanto esta mensagem é decidida: duas ao mesmo tempo não passam juntas do teto.
  PERFORM 1 FROM ml.contatos WHERE id = k.id FOR UPDATE;
  IF ml.passou_do_teto(k.id) THEN
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
    VALUES (k.id, v_pessoa, 'entrada', v_texto, v_tipo, 'recebida');
    PERFORM ml.anotar_citados(p_citados);                                                       -- travas 9 e 24
    RETURN jsonb_build_object('acao', 'nada', 'contato_id', k.id, 'missao_id', k.missao_id,
                              'aviso', CASE WHEN ml.avisar_teto(k.id) THEN 'teto_de_respostas' END);
  END IF;

  -- O áudio de um contato de missão é transcrito antes das conferências (o 20 chama de novo, com o texto).
  IF v_tipo = 'audio' AND v_texto IS NULL THEN
    RETURN jsonb_build_object('acao', 'transcrever', 'contato_id', k.id);
  END IF;

  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
  VALUES (k.id, v_pessoa, 'entrada', v_texto, v_tipo, 'recebida') RETURNING id INTO v_msg;
  PERFORM ml.anotar_citados(p_citados);                                                         -- travas 9 e 24
  UPDATE ml.contatos SET estado = 'respondeu' WHERE id = k.id AND estado IN ('a_contatar', 'contatado', 'sem_resposta');

  -- As palavras fixas, antes da IA (travas 3, 4 e 5), na ordem do fluxo.
  IF (c->>'robo')::boolean THEN v_fixa := 'robo';
  ELSIF (c->>'para_quem')::boolean THEN v_fixa := 'para_quem';
  ELSIF (c->>'fechar')::boolean THEN v_fixa := 'fechar';
  END IF;
  IF v_fixa IS NOT NULL THEN
    PERFORM ml.enfileirar_resposta(k.id, ml.texto_fixo_da_missao(v_fixa, mi.id), 'fixa');
    IF v_fixa = 'fechar' THEN
      UPDATE ml.contatos SET estado = 'quer_fechar' WHERE id = k.id;
      RETURN jsonb_build_object('acao', 'fixa', 'mensagem_id', v_msg, 'contato_id', k.id, 'missao_id', mi.id, 'aviso', 'quer_fechar');
    END IF;
    RETURN jsonb_build_object('acao', 'fixa', 'mensagem_id', v_msg, 'contato_id', k.id, 'missao_id', mi.id,
                              'aviso', CASE WHEN mi.estado = 'parecer_pronto' THEN 'mensagem_depois_do_parecer' END);
  END IF;

  IF mi.estado = 'em_andamento' THEN
    RETURN jsonb_build_object('acao', 'ia', 'mensagem_id', v_msg, 'contato_id', k.id, 'missao_id', mi.id);
  ELSIF mi.estado = 'parecer_pronto' THEN
    RETURN jsonb_build_object('acao', 'nada', 'missao_id', mi.id, 'aviso', 'mensagem_depois_do_parecer');
  END IF;
  RETURN jsonb_build_object('acao', 'nada', 'missao_id', mi.id);                       -- pausada ou aguardando: guardada
END
$fn$;
COMMENT ON FUNCTION ml.receber_mensagem(text, text, boolean, text, text, text[]) IS 'Workflow 20: a lista dos que ela não responde, o opt-out, a secretária para quem escreve de fora, o contato de missão, o teto de respostas e as palavras fixas, nessa ordem; diz o que o 20 faz (DEC-083, DEC-104, DEC-110, DEC-115).';


-- ---------------------------------------------------------------------------------------------------------------
-- 3. A ml.gravar_resposta do 013, com o teto antes de pôr a resposta na fila
-- ---------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION ml.gravar_resposta(p_mensagem bigint, p_contato bigint, p_texto text, p_preco text,
                                              p_prazo text, p_condicoes text, p_estado text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k        ml.contatos;
  mi       ml.missoes;
  v_preco  numeric;
  v_prazo  date;
  v_cond   text := NULLIF(left(btrim(COALESCE(p_condicoes, '')), 200), '');
  v_texto  text := NULLIF(btrim(COALESCE(p_texto, '')), '');
  v_aviso  text;
  v_fila   bigint;
  v_teto   boolean := false;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF NOT FOUND OR NOT k.ativo OR k.estado = 'saiu' OR mi.estado <> 'em_andamento' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_de_missao');
  END IF;
  -- O lembrete (sem a mensagem) só vale para quem nunca escreveu: se o contato escreveu enquanto a IA pensava, o
  -- lembrete não entra, e a mensagem dele é respondida pelo caminho de sempre (DEC-093).
  IF p_mensagem IS NULL AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada') THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_escreveu');
  END IF;
  -- Chegou outra mensagem enquanto a IA respondia: vale só a resposta à mais nova (DEC-083).
  IF p_mensagem IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'entrada' AND x.id > p_mensagem) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'mais_nova');
  END IF;
  IF p_mensagem IS NOT NULL THEN
    UPDATE ml.mensagens SET estado = 'recebida' WHERE id = p_mensagem AND contato_id = k.id AND estado = 'sem_resposta_ia';
  END IF;
  IF length(v_texto) > 4000 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_longa'); END IF;
  -- O teto de respostas (DEC-115), de novo aqui: a resposta que a IA escreveu enquanto o contato passava do teto não sai.
  -- O aviso do teto vai no fim, só se não houver outro (o "quer fechar" vem antes, e o do teto sai na vez seguinte).
  IF v_texto IS NOT NULL AND ml.passou_do_teto(k.id) THEN
    v_texto := NULL;
    v_teto := true;
  END IF;
  IF v_texto IS NOT NULL THEN v_fila := ml.enfileirar_resposta(k.id, v_texto, 'texto'); END IF;

  -- Os campos (trava 10): só o que veio certo; o resto fica como estava.
  IF replace(btrim(COALESCE(p_preco, '')), ',', '.') ~ '^[0-9]{1,12}(\.[0-9]{1,2})?$' THEN
    v_preco := replace(btrim(p_preco), ',', '.')::numeric;
  END IF;
  IF btrim(COALESCE(p_prazo, '')) ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
    BEGIN v_prazo := btrim(p_prazo)::date; EXCEPTION WHEN others THEN v_prazo := NULL; END;
  END IF;
  IF p_mensagem IS NOT NULL AND (v_preco IS NOT NULL OR v_prazo IS NOT NULL OR v_cond IS NOT NULL) THEN
    INSERT INTO ml.campos_extraidos (contato_id, preco, prazo, condicoes) VALUES (k.id, v_preco, v_prazo, v_cond)
    ON CONFLICT (contato_id) DO UPDATE SET preco = COALESCE(EXCLUDED.preco, ml.campos_extraidos.preco),
      prazo = COALESCE(EXCLUDED.prazo, ml.campos_extraidos.prazo),
      condicoes = COALESCE(EXCLUDED.condicoes, ml.campos_extraidos.condicoes), atualizado_em = now();
  END IF;

  -- O estado, de uma lista fixa por papel; a IA nunca marca "saiu" nem "sem resposta" e nunca rebaixa: "quer fechar",
  -- "precisa do Jean" e "lead" só o Jean tira, e "proposta recebida" e "interessado" não voltam a "respondeu".
  IF p_mensagem IS NOT NULL AND p_estado <> k.estado
     AND ((mi.papel = 'prospeccao' AND p_estado IN ('respondeu', 'interessado', 'lead', 'sem_interesse', 'precisa_do_jean'))
          OR (mi.papel = 'secretaria' AND p_estado IN ('respondeu', 'precisa_do_jean'))
          OR (mi.papel = 'orcamento' AND p_estado IN ('respondeu', 'proposta_recebida', 'quer_fechar', 'precisa_do_jean')))
     AND NOT (k.estado IN ('quer_fechar', 'precisa_do_jean', 'lead') AND p_estado IN ('respondeu', 'proposta_recebida', 'interessado', 'sem_interesse'))
     AND NOT (k.estado IN ('proposta_recebida', 'interessado') AND p_estado = 'respondeu') THEN
    UPDATE ml.contatos SET estado = p_estado WHERE id = k.id;
    IF p_estado IN ('quer_fechar', 'precisa_do_jean', 'lead') THEN v_aviso := p_estado; END IF;
    -- Mudou de ideia (interessado ou lead depois de dizer não): sai da lista do não.
    IF p_estado IN ('interessado', 'lead') AND mi.negocio IS NOT NULL THEN
      DELETE FROM ml.sem_interesse WHERE numero_hmac = k.numero_hmac AND negocio = mi.negocio;
    END IF;
    -- "Não tenho interesse" não volta numa prospecção do mesmo negócio por 6 meses (DEC-103).
    IF p_estado = 'sem_interesse' AND mi.negocio IS NOT NULL THEN
      INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate) VALUES (k.numero_hmac, mi.negocio, now() + interval '6 months')
      ON CONFLICT (numero_hmac, negocio) DO UPDATE SET ate = EXCLUDED.ate;
    END IF;
  END IF;
  IF v_teto AND v_aviso IS NULL AND ml.avisar_teto(k.id) THEN v_aviso := 'teto_de_respostas'; END IF;
  RETURN jsonb_build_object('ok', true, 'missao_id', mi.id, 'na_fila', v_fila, 'aviso', v_aviso);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_resposta(bigint, bigint, text, text, text, text, text) IS 'Workflow 21: a resposta na fila, os campos (trava 10) e o estado do contato, de uma lista fixa por papel (orçamento, prospecção, secretária); diz quando avisar o Jean; o teto de respostas (DEC-083, DEC-093, DEC-104, DEC-110, DEC-115).';


REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.ler_estado() TO ml_leitura;
GRANT EXECUTE ON FUNCTION ml.ler_conversa(bigint) TO ml_leitura;
