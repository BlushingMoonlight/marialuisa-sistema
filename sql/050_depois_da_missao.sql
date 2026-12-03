-- 050_depois_da_missao.sql — Quem já conversou numa missão e volta a escrever não cai na secretária.
--
-- O que é: a decisão do Jean de 03/12/2026 (DEC-178, trava 47). Quem já conversou com ela numa missão de orçamento ou de
--   prospecção e não está mais nela (a missão acabou, ou saiu como "não atende") e volta a escrever não cai na
--   secretária: recebe uma resposta só, curta, no assunto da missão; depois, a cortesia fica sem resposta, e o que é
--   novo vai ao Jean, sem negociar; nada de recado nem ficha. A marca mensagens.depois_da_missao, cinco funções novas
--   e as do 016, do 030 e do 031 que levam o caminho do 20 ao 22 e a retomada do 05 (o detalhe em cada seção).
-- Quem usa: o 20 (receber), o 21 (responder), o 22 (enviar) e o 05 (retomar).
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS e CREATE OR REPLACE.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. A marca
-- ---------------------------------------------------------------------------------------------------------------
ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS depois_da_missao boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ml.mensagens.depois_da_missao IS 'A mensagem de quem voltou a escrever depois da missão, e a resposta dela a essa pessoa (DEC-178): fora da secretária e fora da missão.';

-- ---------------------------------------------------------------------------------------------------------------
-- 2. Quem volta depois da missão e o que é só cortesia
-- ---------------------------------------------------------------------------------------------------------------
-- O contato de uma missão de orçamento ou de prospecção com quem ela já conversou (alguma mensagem dela saiu), que não
-- está mais na missão, não pediu para sair e não foi esquecido, nos 6 meses de guarda da missão. O mais recente.
CREATE OR REPLACE FUNCTION ml.contato_depois_da_missao(p_hmac text)
RETURNS bigint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT k.id FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE k.numero_hmac = p_hmac AND NOT k.ativo AND mi.papel <> 'secretaria' AND k.tipo <> 'grupo'
    AND k.estado <> 'saiu' AND k.apagado_em IS NULL AND k.esquecido_em IS NULL
    AND (mi.estado <> 'encerrada' OR mi.encerrada_em > now() - interval '6 months')
    AND EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.estado = 'enviada')
    AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = p_hmac)
  ORDER BY COALESCE(mi.encerrada_em, now()) DESC, k.id DESC LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.contato_depois_da_missao(text) IS 'Workflow 20: o contato de missão (orçamento ou prospecção) que voltou a escrever depois de sair dela; não vai à secretária (DEC-178).';

-- Só cortesia: a mensagem inteira é agradecimento, "ok", "blz", saudação ou emoji, sem nada novo. Na dúvida, não é
-- (e a IA decide, com a regra do 21).
CREATE OR REPLACE FUNCTION ml.so_cortesia(p_texto text)
RETURNS boolean
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE t text;
BEGIN
  IF p_texto IS NULL OR length(p_texto) > 80 THEN RETURN false; END IF;
  t := translate(lower(p_texto), 'áàâãéêíóôõúüç', 'aaaaeeiooouuc');
  IF t ~ '[0-9?]' THEN RETURN false; END IF;
  t := btrim(regexp_replace(regexp_replace(t, '[^a-z ]', ' ', 'g'), '\s+', ' ', 'g'));
  RETURN t = '' OR t ~ ('^((ok|okay|oks|blz|beleza|obrigad[oa]s?|obrigadao|brigad[oa]|obg|vlw|valeu|show|top|tmj|certo|certinho'
    || '|combinado|tranquilo|tranquila|perfeito|otimo|de|nada|abraco|abracos|abs|bom|boa|dia|tarde|noite|tudo|bem|igualmente'
    || '|disponha|precisando|estamos|estou|ai|a|o|e|por|ordem|entendi|entendido|fico|no|aguardo|sim|ta|esta|joia|kk+|rs+|opa|ola|oi'
    || '|muito|mt|mto|grato|grata|eu|que|qualquer|coisa|chama|nos|entao|agradeco|pelo|pela|retorno|atencao|contato|ate|mais|logo'
    || '|so|chamar|disposicao|bola|tchau|falou|flw|sucesso)( |$))+$');
END
$fn$;
COMMENT ON FUNCTION ml.so_cortesia(text) IS 'Workflow 20: a mensagem é só cortesia (agradecimento, ok, saudação, emoji), sem número nem pergunta (DEC-178).';

-- Ela já respondeu depois da missão: a resposta marcada ou o agradecimento do encerrar, que já é a resposta de quem
-- volta só para agradecer (não vira um pingue-pongue de agradecimentos).
CREATE OR REPLACE FUNCTION ml.ja_respondeu_depois(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.mensagens s JOIN ml.contatos k ON k.id = s.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
                 WHERE s.contato_id = p_contato AND s.direcao = 'saida' AND s.estado <> 'descartada'
                   -- o agradecimento retido nunca saiu: não conta
                   AND (s.depois_da_missao OR (mi.encerrada_em IS NOT NULL AND s.criada_em >= mi.encerrada_em
                                               AND s.estado <> 'retida')));
$fn$;
COMMENT ON FUNCTION ml.ja_respondeu_depois(bigint) IS 'Workflows 20 e 21: ela já respondeu a quem voltou depois da missão (a resposta marcada ou o agradecimento do encerrar, DEC-178).';

-- ---------------------------------------------------------------------------------------------------------------
-- 3. Receber e gravar a resposta de quem volta depois da missão
-- ---------------------------------------------------------------------------------------------------------------
-- Chamada pela ml.receber_mensagem depois da lista e do opt-out: o teto de respostas, o áudio, as palavras fixas e,
-- então, a IA uma vez; depois, a cortesia fica sem resposta, e o resto vai à IA, que só passa ao Jean.
CREATE OR REPLACE FUNCTION ml.receber_depois_da_missao(p_contato bigint, p_pessoa text, p_texto text, p_tipo text,
                                                       p_citados text[], p_c jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k      ml.contatos;
  mi     ml.missoes;
  v_msg  bigint;
  v_fila bigint;
  v_fixa text;
  v_ja   boolean;
  v_pend boolean;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- O teto de respostas (DEC-115) vale aqui também.
  IF ml.passou_do_teto(k.id) THEN
    INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, depois_da_missao)
    VALUES (k.id, p_pessoa, 'entrada', p_texto, p_tipo, 'recebida', true);
    PERFORM ml.anotar_citados(p_citados);                                                       -- travas 9 e 24
    RETURN jsonb_build_object('acao', 'nada', 'contato_id', k.id, 'missao_id', mi.id,
                              'aviso', CASE WHEN ml.avisar_teto(k.id) THEN 'teto_de_respostas' END);
  END IF;
  -- O áudio é transcrito antes (o 20 chama de novo, com o texto).
  IF p_tipo = 'audio' AND p_texto IS NULL THEN
    RETURN jsonb_build_object('acao', 'transcrever', 'contato_id', k.id);
  END IF;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, depois_da_missao)
  VALUES (k.id, p_pessoa, 'entrada', p_texto, p_tipo, 'recebida', true) RETURNING id INTO v_msg;
  PERFORM ml.anotar_citados(p_citados);                                                         -- travas 9 e 24
  v_ja := ml.ja_respondeu_depois(k.id);
  -- Uma mensagem anterior com algo novo (ou foto) que ainda espera a resposta, dos últimos 30 minutos: a execução dela
  -- para pela mais nova (mais_nova), então esta responde pelas duas, mesmo que seja só cortesia.
  v_pend := EXISTS (SELECT 1 FROM ml.mensagens x
                    WHERE x.contato_id = k.id AND x.direcao = 'entrada' AND x.depois_da_missao AND x.id < v_msg
                      AND x.criada_em > now() - interval '30 minutes'
                      AND NOT (x.texto IS NOT NULL AND ml.so_cortesia(x.texto)) AND NOT ml.tratada_pela_fixa(x.id)
                      AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida'
                                        AND s.depois_da_missao AND s.id > x.id));

  -- As palavras fixas de sempre (travas 4 e 5): é IA, para quem e o fechar, que vai ao Jean.
  IF (p_c->>'robo')::boolean THEN v_fixa := 'robo';
  ELSIF (p_c->>'para_quem')::boolean THEN v_fixa := 'para_quem';
  ELSIF (p_c->>'fechar')::boolean THEN v_fixa := 'fechar';
  END IF;
  IF v_fixa IS NOT NULL THEN
    v_fila := ml.enfileirar_resposta(k.id, ml.texto_fixo_da_missao(v_fixa, mi.id), 'fixa');
    UPDATE ml.mensagens SET depois_da_missao = true WHERE id = v_fila OR parte_de = v_fila;
    RETURN jsonb_build_object('acao', 'fixa', 'mensagem_id', v_msg, 'contato_id', k.id, 'missao_id', mi.id,
                              'aviso', CASE WHEN v_fixa = 'fechar' THEN 'quer_fechar' END);
  END IF;
  -- Depois da resposta dela (ou do agradecimento), a cortesia fica sem resposta e sem aviso. A foto vai à IA: pode ser
  -- um orçamento novo, que vai ao Jean.
  IF v_ja AND NOT v_pend AND p_texto IS NOT NULL AND ml.so_cortesia(p_texto) THEN
    RETURN jsonb_build_object('acao', 'nada', 'contato_id', k.id, 'missao_id', mi.id);
  END IF;
  RETURN jsonb_build_object('acao', 'ia', 'mensagem_id', v_msg, 'contato_id', k.id, 'missao_id', mi.id, 'depois_da_missao', true);
END
$fn$;
COMMENT ON FUNCTION ml.receber_depois_da_missao(bigint, text, text, text, text[], jsonb) IS 'Workflow 20: quem volta depois da missão; uma resposta da IA, a cortesia depois sem resposta, as palavras fixas, o teto (DEC-178).';

-- Chamada pela ml.gravar_resposta: a resposta curta na fila, com a marca, e o aviso ao Jean quando a pessoa trouxe algo
-- novo. Nada de preço, estado, recado nem ficha.
CREATE OR REPLACE FUNCTION ml.gravar_depois_da_missao(p_mensagem bigint, p_contato bigint, p_texto text, p_estado text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k       ml.contatos;
  v_texto text := NULLIF(btrim(COALESCE(p_texto, '')), '');
  v_fila  bigint;
  v_aviso text;
  v_teto  boolean := false;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  IF NOT FOUND OR k.estado = 'saiu' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'fora_de_missao'); END IF;
  IF EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'entrada' AND x.id > p_mensagem
             AND NOT ml.tratada_pela_fixa(x.id)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'mais_nova');
  END IF;
  UPDATE ml.mensagens SET estado = 'recebida' WHERE id = p_mensagem AND contato_id = k.id AND estado = 'sem_resposta_ia';
  IF length(v_texto) > 4000 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_longa'); END IF;
  IF v_texto IS NOT NULL AND ml.passou_do_teto(k.id) THEN
    v_texto := NULL;
    v_teto := true;
  END IF;
  IF v_texto IS NOT NULL THEN
    v_fila := ml.enfileirar_resposta(k.id, v_texto, 'texto');
    UPDATE ml.mensagens SET depois_da_missao = true WHERE id = v_fila OR parte_de = v_fila;
  END IF;
  -- O que é novo vai ao Jean; o estado do contato na missão que acabou não muda.
  IF p_estado IN ('precisa_do_jean', 'quer_fechar', 'lead', 'proposta_recebida', 'interessado') THEN v_aviso := 'depois_da_missao'; END IF;
  IF v_teto AND v_aviso IS NULL AND ml.avisar_teto(k.id) THEN v_aviso := 'teto_de_respostas'; END IF;
  RETURN jsonb_build_object('ok', true, 'missao_id', k.missao_id, 'na_fila', v_fila, 'aviso', v_aviso, 'depois_da_missao', true);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_depois_da_missao(bigint, bigint, text, text) IS 'Workflow 21: a resposta a quem voltou depois da missão, com a marca, e o aviso ao Jean quando há algo novo (DEC-178).';

REVOKE ALL ON FUNCTION ml.contato_depois_da_missao(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.so_cortesia(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.ja_respondeu_depois(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.receber_depois_da_missao(bigint, text, text, text, text[], jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.gravar_depois_da_missao(bigint, bigint, text, text) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. A ml.receber_mensagem do 016, com quem volta depois da missão antes da secretária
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
  v_depois bigint;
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

  -- Quem já conversou com ela numa missão de orçamento ou de prospecção e não está mais nela (a missão acabou, ou ele
  -- saiu como "não atende") não cai na secretária (DEC-178): ela responde uma vez, curto, dentro do assunto da missão;
  -- a cortesia depois não tem resposta, e o assunto novo vai ao Jean.
  IF k.id IS NULL AND NOT p_grupo THEN
    v_depois := ml.contato_depois_da_missao(p_hmac_conversa);
    IF v_depois IS NOT NULL THEN
      RETURN ml.receber_depois_da_missao(v_depois, v_pessoa, v_texto, v_tipo, p_citados, c);
    END IF;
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
COMMENT ON FUNCTION ml.receber_mensagem(text, text, boolean, text, text, text[]) IS 'Workflow 20: a lista dos que ela não responde, o opt-out, quem volta depois de uma missão (DEC-178), a secretária para quem escreve de fora, o contato de missão, o teto de respostas e as palavras fixas, nessa ordem; diz o que o 20 faz (DEC-083, DEC-104, DEC-110, DEC-115).';

-- ---------------------------------------------------------------------------------------------------------------
-- 5. A ml.contexto_da_resposta do 030, com quem volta depois da missão
-- ---------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION ml.contexto_da_resposta(p_mensagem bigint, p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  m  ml.mensagens;
  k  ml.contatos;
  mi ml.missoes;
  g  ml.estado_geral;
  v_manual text;
  v_depois boolean := false;
BEGIN
  IF p_mensagem IS NOT NULL THEN
    SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem AND direcao = 'entrada';
    IF NOT FOUND OR m.estado NOT IN ('recebida', 'sem_resposta_ia') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'mensagem_invalida'); END IF;
    IF EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND x.id > m.id
               AND NOT ml.tratada_pela_fixa(x.id)) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'mais_nova');                    -- a mais nova responde pelas duas
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    v_depois := m.depois_da_missao;
  ELSE
    SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
    IF NOT FOUND OR k.estado <> 'contatado' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_lembrar'); END IF;
  END IF;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- Quem volta depois da missão (DEC-178) responde fora dela: a conversa é a da missão, e as regras do 21 são outras.
  IF k.estado = 'saiu' OR (NOT v_depois AND (NOT k.ativo OR mi.estado <> 'em_andamento')) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_de_missao');
  END IF;
  v_manual := ml.ler_manual(mi.papel);
  IF v_manual IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
  -- Na prospecção, a base de vendas e o manual do negócio vão junto (DEC-128), quando existem.
  IF mi.papel = 'prospeccao' THEN
    v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('vendas'), '')
             || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || regexp_replace(COALESCE(mi.negocio, ''), '[^a-z0-9_]', '_', 'g')), '');
  -- Na secretária, quem chegou por indicação para a AVX ou o RXSync (DEC-141): o manual de vendas e o do negócio.
  ELSIF mi.papel = 'secretaria' AND k.negocio_interesse IS NOT NULL THEN
    v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('vendas'), '')
             || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || k.negocio_interesse), '');
  END IF;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  RETURN jsonb_build_object(
    'ok', true, 'contato_id', k.id, 'missao_id', mi.id, 'reserva', g.ia_reserva, 'parada', g.ia_parada,
    'papel', mi.papel, 'negocio', mi.negocio,
    -- Depois da missão (DEC-178): se ela já respondeu uma vez a quem voltou, a próxima só passa ao Jean.
    'depois_da_missao', v_depois,
    'ja_respondeu_depois', v_depois AND ml.ja_respondeu_depois(k.id),
    'missao_encerrada', mi.estado = 'encerrada',
    -- O roteiro do nicho (prospecção), aprovado pelo Jean: a abertura que este contato recebeu, as objeções e quando
    -- chamar o Jean (DEC-105). Nunca vem de uma conversa.
    'roteiro', (SELECT jsonb_build_object('nicho', ro.nicho, 'versao', ro.versao, 'objecoes', ro.objecoes,
                  'quando_chamar', ro.quando_chamar, 'abertura', CASE WHEN k.versao = 'b' THEN ro.abertura_b ELSE ro.abertura_a END)
                FROM ml.roteiros ro WHERE ro.id = mi.roteiro_id),
    'manual', v_manual,
    'briefing', jsonb_build_object('objetivo', mi.objetivo, 'publico', mi.publico, 'faixa', mi.faixa,
      'prazo_decisao', mi.prazo_decisao, 'prazo_entrega', mi.prazo_entrega, 'tom', mi.tom, 'em_nome_de', mi.em_nome_de,
      'pode_dizer', to_jsonb(mi.pode_dizer)),
    -- O negócio de quem chegou por indicação (avx ou rxsync, um valor fixo) vai no contato (DEC-141).
    'contato', jsonb_strip_nulls(jsonb_build_object('tipo', k.tipo, 'nome', k.nome, 'estado', k.estado, 'versao', k.versao, 'negocio_interesse', k.negocio_interesse)),
    -- Quem volta (DEC-140): na secretária, as conversas anteriores deste número noutras missões, nos 6 meses de guarda
    -- (ml.historico_do_numero). Texto de terceiro, como a conversa.
    'antes', CASE WHEN mi.papel = 'secretaria' THEN ml.historico_do_numero(k.numero_hmac, k.id) END,
    -- A ordem dos planos da RXSync (DEC-132), calculada aqui e não pela IA: com o teste de abertura rodando (o roteiro
    -- tem a abertura B), do maior para o menor para todos; sem ele, pelo número do contato, par do maior para o menor e
    -- ímpar do menor para o maior. A ordem que cada contato ouviu se refaz depois pelo número e pelo roteiro.
    'ordem_planos', CASE WHEN (mi.papel = 'prospeccao' AND mi.negocio = 'rxsync') OR k.negocio_interesse = 'rxsync' THEN
      CASE WHEN EXISTS (SELECT 1 FROM ml.roteiros ro WHERE ro.id = mi.roteiro_id AND ro.abertura_b IS NOT NULL) OR k.id % 2 = 0
           THEN 'do maior para o menor (o Gestão Inteligente primeiro)' ELSE 'do menor para o maior (o Essencial primeiro)' END END,
    'conversa', COALESCE((SELECT jsonb_agg(jsonb_build_object('de', CASE x.direcao WHEN 'entrada' THEN 'contato' ELSE 'voce' END,
        'quando', to_char(x.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM HH24:MI'), 'tipo', x.tipo, 'texto', x.texto,
        -- O momento exato (DEC-139): quando chegou, ou quando saiu (a dela; vazio na que ainda não saiu), para o 21 dizer
        -- o dia da semana, o ano e o tempo entre uma e outra. A conversa vai na ordem em que as mensagens chegaram e saíram.
        'em', CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END,
        'saiu', x.direcao = 'entrada' OR x.estado = 'enviada')
        ORDER BY COALESCE(CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END, x.criada_em), x.id)
      FROM (SELECT * FROM ml.mensagens WHERE contato_id = k.id AND texto IS NOT NULL
              AND (direcao = 'entrada' OR estado IN ('enviada', 'na_fila'))
            ORDER BY criada_em DESC, id DESC LIMIT 60) x), '[]'::jsonb));
END
$fn$;
COMMENT ON FUNCTION ml.contexto_da_resposta(bigint, bigint) IS 'Workflow 21: o manual, o briefing, o contato e a conversa; quem volta depois da missão responde fora dela, com a marca depois_da_missao (DEC-178).';

-- ---------------------------------------------------------------------------------------------------------------
-- 6. A ml.gravar_resposta do 030, que passa quem volta depois da missão à ml.gravar_depois_da_missao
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
  -- Quem volta depois da missão (DEC-178): só a resposta curta e, se a pessoa trouxe algo novo, o aviso ao Jean. Nada
  -- de preço, estado, recado nem ficha: a missão acabou.
  IF FOUND AND p_mensagem IS NOT NULL AND k.estado <> 'saiu'
     AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.id = p_mensagem AND e.contato_id = k.id AND e.direcao = 'entrada' AND e.depois_da_missao) THEN
    RETURN ml.gravar_depois_da_missao(p_mensagem, k.id, p_texto, p_estado);
  END IF;
  IF NOT FOUND OR NOT k.ativo OR k.estado = 'saiu' OR mi.estado <> 'em_andamento' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_de_missao');
  END IF;
  -- O lembrete (sem a mensagem) só vale para quem nunca escreveu: se o contato escreveu enquanto a IA pensava, o
  -- lembrete não entra, e a mensagem dele é respondida pelo caminho de sempre (DEC-093).
  IF p_mensagem IS NULL AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada') THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_escreveu');
  END IF;
  -- Chegou outra mensagem enquanto a IA respondia: vale só a resposta à mais nova (DEC-083).
  IF p_mensagem IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'entrada' AND x.id > p_mensagem
                                     AND NOT ml.tratada_pela_fixa(x.id)) THEN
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
          -- Na secretária, quem chegou por indicação para um negócio também vira lead (DEC-141).
          OR (mi.papel = 'secretaria' AND p_estado = 'lead' AND k.negocio_interesse IS NOT NULL)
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
COMMENT ON FUNCTION ml.gravar_resposta(bigint, bigint, text, text, text, text, text) IS 'Workflow 21: a resposta na fila, os campos (trava 10) e o estado do contato, de uma lista fixa por papel (orçamento, prospecção, secretária); diz quando avisar o Jean; o teto de respostas (DEC-083, DEC-093, DEC-104, DEC-110, DEC-115); na secretária, o lead de quem chegou por indicação para um negócio (DEC-141); a mais nova que recebeu a fixa não conta (DEC-145); quem volta depois da missão vai à ml.gravar_depois_da_missao (DEC-178).';

-- ---------------------------------------------------------------------------------------------------------------
-- 7. A ml.liberar_envio e a ml.reservar_envio do 030, que deixam sair a resposta depois da missão
-- ---------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION ml.liberar_envio(p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  g ml.estado_geral;
  m ml.mensagens;
  k ml.contatos;
  mi ml.missoes;
  l ml.lotes;
  v_descartar text;
BEGIN
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem FOR UPDATE;
  IF NOT FOUND OR m.estado <> 'na_fila' OR m.direcao <> 'saida' THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'nao_esta_na_fila'); END IF;
  IF g.parado THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'parar_tudo'); END IF;              -- trava 13
  IF NOT g.numero_no_ar THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'numero_fora'); END IF;   -- trava 12
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = m.numero_hmac) THEN v_descartar := 'bloqueado';      -- trava 1
  ELSIF EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = m.numero_hmac) THEN v_descartar := 'nao_responder'; -- trava 28
  ELSIF m.contato_id IS NULL THEN v_descartar := 'sem_contato';
  END IF;
  IF v_descartar IS NULL THEN
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
    IF m.lote_id IS NOT NULL THEN SELECT * INTO l FROM ml.lotes WHERE id = m.lote_id; END IF;
    IF k.estado = 'saiu' THEN v_descartar := 'saiu';
    ELSIF l.recusado THEN v_descartar := 'lote_recusado';
    ELSIF mi.estado = 'encerrada' AND COALESCE(l.tipo, '') <> 'agradecimento' AND NOT m.depois_da_missao THEN v_descartar := 'missao_encerrada';
    END IF;
  END IF;
  IF v_descartar IS NOT NULL THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = v_descartar WHERE id = m.id;
    RETURN jsonb_build_object('liberar', false, 'motivo', v_descartar);
  END IF;
  -- Fica na fila (trava 7, a pausa e o horário).
  IF m.lote_id IS NOT NULL AND NOT l.liberado THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'lote_nao_liberado'); END IF;
  -- Só o agradecimento e a resposta a quem voltou depois da missão (DEC-178) chegam aqui com a missão encerrada; a
  -- resposta depois da missão não espera a missão (ela já acabou, ou o contato saiu dela), menos a pausa.
  -- A missão pausada segura também a resposta a quem saiu dela como "não atende".
  IF mi.estado = 'encerrada' OR (m.depois_da_missao AND mi.estado <> 'pausada') THEN NULL;
  -- O recado do Jean sai com a missão pausada ou com o parecer pronto (DEC-097); na que ainda espera a aprovação do
  -- primeiro lote, espera com ela, para não chegar antes da primeira mensagem.
  -- O agradecimento também (o do "esquecer", DEC-145).
  ELSIF mi.estado <> 'em_andamento' AND NOT (COALESCE(l.tipo, '') IN ('recado', 'agradecimento') AND mi.estado IN ('pausada', 'parecer_pronto')) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'missao_' || mi.estado);
  END IF;
  -- A janela e o horário limitam só a iniciativa dela; a resposta a quem escreveu e a ordem do Jean (o recado, o
  -- agradecimento) saem na hora (DEC-093, DEC-097).
  IF NOT ml.sai_na_hora(m.id)
     AND (NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now())) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'fora_do_horario');                                       -- trava 2
  END IF;
  -- O ritmo da prospecção, o que o Jean mandou no briefing (trava 30, DEC-101): só a iniciativa dela.
  IF mi.papel = 'prospeccao' AND NOT ml.sai_na_hora(m.id) THEN
    v_descartar := ml.ritmo_segura(mi.id);
    IF v_descartar IS NOT NULL THEN RETURN jsonb_build_object('liberar', false, 'motivo', v_descartar); END IF;
  END IF;
  RETURN jsonb_build_object('liberar', true, 'motivo', NULL);
END
$fn$;
COMMENT ON FUNCTION ml.liberar_envio(bigint) IS 'Workflow 22: libera, descarta ou segura a mensagem (as travas 1, 2, 7, 12, 13 e 28); o agradecimento e a resposta a quem voltou depois da missão saem com a missão encerrada (DEC-178).';

CREATE OR REPLACE FUNCTION ml.reservar_envio(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; g ml.estado_geral; k ml.contatos; mi ml.missoes; l ml.lotes; p ml.mensagens;
BEGIN
  IF NOT ml.antes_de_mandar(p_mensagem) THEN RETURN false; END IF;
  -- Na hora de mandar, confere de novo o que pode ter mudado desde a fila (DEC-145), sem refazer a janela nem o ritmo
  -- (a fila já fez, e a própria mensagem contaria no ritmo): o "parar tudo", o número, o bloqueio, a lista dos que ela
  -- não responde, quem saiu e a missão.
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN false; END IF;
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = m.numero_hmac)
     OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = m.numero_hmac) THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'bloqueado' WHERE id = m.id AND estado = 'na_fila';
    RETURN false;
  END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF m.lote_id IS NOT NULL THEN SELECT * INTO l FROM ml.lotes WHERE id = m.lote_id; END IF;
  IF k.estado = 'saiu' THEN RETURN false; END IF;
  IF mi.estado <> 'em_andamento' AND NOT (m.depois_da_missao AND mi.estado <> 'pausada')
     AND NOT (mi.estado = 'encerrada' AND COALESCE(l.tipo, '') = 'agradecimento')
     AND NOT (COALESCE(l.tipo, '') IN ('recado', 'agradecimento') AND mi.estado IN ('pausada', 'parecer_pronto')) THEN
    RETURN false;
  END IF;
  -- A parte 2 ou 3 só sai depois da 1; se a 1 não vai sair (retida, descartada), a irmã fica retida junto.
  IF m.parte_de IS NOT NULL THEN
    SELECT * INTO p FROM ml.mensagens WHERE id = m.parte_de;
    IF p.estado IN ('retida', 'descartada') THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'parte_retida' WHERE id = m.id AND estado = 'na_fila';
      RETURN false;
    END IF;
    IF p.estado <> 'enviada' THEN RETURN false; END IF;
  END IF;
  UPDATE ml.mensagens SET tentou_em = 'infinity', enviando_em = now()
  WHERE id = p_mensagem AND estado = 'na_fila' AND tentou_em IS DISTINCT FROM 'infinity'::timestamptz;
  RETURN FOUND;
END
$fn$;
COMMENT ON FUNCTION ml.reservar_envio(bigint) IS 'Workflow 22: reserva a mensagem para o envio, conferindo de novo o parar tudo, o número, o bloqueio, a lista, a missão e a parte 1 (DEC-145); a resposta depois da missão não espera a missão (DEC-178).';

REVOKE ALL ON FUNCTION ml.receber_mensagem(text, text, boolean, text, text, text[]) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.contexto_da_resposta(bigint, bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.gravar_resposta(bigint, bigint, text, text, text, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.liberar_envio(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.reservar_envio(bigint) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 8. A ml.sinais_da_resposta do 031 e a ml.retomar_sem_resposta_ia do 030
-- ---------------------------------------------------------------------------------------------------------------
-- A resposta fixa do "é IA?" com a resposta da IA vazia leva a marca de quem voltou depois da missão.
CREATE OR REPLACE FUNCTION ml.sinais_da_resposta(p_g jsonb, p_contato bigint, p_compromisso text, p_perguntou_ia text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_fila bigint := CASE WHEN (p_g->>'na_fila') ~ '^[0-9]{1,18}$' THEN (p_g->>'na_fila')::bigint END;
  v_mis  bigint;
  v_fixa bigint;
BEGIN
  SELECT k.missao_id INTO v_mis FROM ml.contatos k WHERE k.id = p_contato;
  -- A pergunta "é IA?" com a resposta da IA vazia: a resposta fixa sai mesmo assim (DEC-146).
  IF v_fila IS NULL THEN
    -- (Não com o teto de respostas: nem a resposta fixa sai, DEC-115.)
    IF lower(btrim(COALESCE(p_perguntou_ia, ''))) IN ('true', 'sim') AND v_mis IS NOT NULL AND (p_g->>'ok') IS DISTINCT FROM 'false'
       AND NOT ml.passou_do_teto(p_contato) THEN
      v_fixa := ml.enfileirar_resposta(p_contato, ml.texto_fixo_da_missao('robo', v_mis), 'fixa');
      -- A quem voltou depois da missão (DEC-178), a fixa leva a marca, para sair com a missão encerrada.
      IF (p_g->>'depois_da_missao') = 'true' THEN
        UPDATE ml.mensagens SET depois_da_missao = true WHERE id = v_fixa OR parte_de = v_fixa;
      END IF;
    END IF;
    RETURN '{}'::jsonb;
  END IF;
  IF lower(btrim(COALESCE(p_perguntou_ia, ''))) IN ('true', 'sim') THEN
    UPDATE ml.mensagens SET texto = ml.texto_fixo_da_missao('robo', v_mis), tipo = 'fixa'
    WHERE id = v_fila AND contato_id = p_contato AND estado = 'na_fila';
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_fixa'
    WHERE contato_id = p_contato AND parte_de = v_fila AND estado = 'na_fila';
    RETURN '{}'::jsonb;
  END IF;
  IF lower(btrim(COALESCE(p_compromisso, ''))) IN ('true', 'sim') THEN
    UPDATE ml.mensagens SET estado = 'retida', motivo = 'compromisso'
    WHERE contato_id = p_contato AND (id = v_fila OR parte_de = v_fila) AND estado = 'na_fila';
    RETURN jsonb_build_object('aviso', 'mensagem_retida', 'detalhe', 'compromisso');
  END IF;
  RETURN '{}'::jsonb;
END
$fn$;
COMMENT ON FUNCTION ml.sinais_da_resposta(jsonb, bigint, text, text) IS 'Workflow 21: o compromisso que a IA viu na resposta retém todas as mensagens dela; a pergunta "é IA?" que ela viu põe a resposta fixa na primeira e descarta as outras, e sai mesmo com a resposta vazia, com a marca de quem voltou depois da missão (travas 3 e 5, DEC-118, DEC-127, DEC-146, DEC-178).';

-- A de quem voltou depois da missão também volta ao 21 quando a IA falhou (DEC-178), menos com a missão pausada.
CREATE OR REPLACE FUNCTION ml.retomar_sem_resposta_ia()
RETURNS TABLE (mensagem_id bigint, contato_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
BEGIN
  UPDATE ml.mensagens m SET estado = 'recebida'
  WHERE m.estado = 'sem_resposta_ia'
    AND (EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND x.id > m.id
                   AND NOT ml.tratada_pela_fixa(x.id))
         -- o contato saiu ou a missão terminou: não há o que responder, e a mensagem sai da espera; a missão pausada
         -- guarda a mensagem para quando voltar (DEC-145)
         OR NOT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
                        WHERE k.id = m.contato_id AND k.estado <> 'saiu'
                          AND ((k.ativo AND mi.estado IN ('em_andamento', 'pausada')) OR m.depois_da_missao)));
  -- Até 3 tentativas por mensagem: o que a IA recusa sempre (a imagem ruim, a recusa) não volta toda hora (DEC-145); a
  -- que passou disso fica para o Jean ver no Projeto.
  RETURN QUERY UPDATE ml.mensagens m SET tentativas = m.tentativas + 1
    FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE m.estado = 'sem_resposta_ia' AND k.id = m.contato_id AND m.tentativas < 3
      -- a de quem voltou depois da missão também (DEC-178), menos com a missão pausada
      AND (mi.estado = 'em_andamento' OR (m.depois_da_missao AND mi.estado <> 'pausada'))
    RETURNING m.id, m.contato_id;
END
$fn$;
COMMENT ON FUNCTION ml.retomar_sem_resposta_ia() IS 'Workflow 05: as mensagens que ficaram sem a resposta da IA (a IA que falhou, a missão que voltou da pausa), até 3 tentativas cada, das missões em andamento e de quem voltou depois da missão (DEC-069, DEC-145, DEC-178).';

REVOKE ALL ON FUNCTION ml.sinais_da_resposta(jsonb, bigint, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.retomar_sem_resposta_ia() FROM PUBLIC;
