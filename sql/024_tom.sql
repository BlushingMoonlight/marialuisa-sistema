-- 024_tom.sql — O guia de tom: soar como gente no WhatsApp, sem deixar passar o proibido.
--
-- O que é: o pedido do Jean de 02/12/2026 (DEC-127), a partir de docs/pesquisa/vendas/tom_whatsapp.md e do capítulo 3
--   do relatório. A IA escreve como uma pessoa e pode mandar a resposta em duas ou três mensagens (separadas por uma
--   linha em branco); o servidor guarda cada uma como uma mensagem na fila, na ordem; os sinais da IA (DEC-118) valem
--   para todas; o teto (DEC-115) conta a vez de responder, não as mensagens (a coluna parte_de); e a limpeza tira o que denuncia o molde:
--   o asterisco do negrito, o marcador de lista, o "Claro!" do começo, o "fico à disposição" do fim e o ponto final da
--   última frase, só na resposta da IA (o texto do Jean sai como ele aprovou). Os limites fixos não mudam: sem emoji, sem dois-pontos, travessão, meia-risca, aspas angulares nem
--   reticências, e ela nunca nega ser IA.
-- Quem usa: o 21 (ml.gravar_resposta, pela ml.enfileirar_resposta; ml.sinais_da_resposta) e o 22 (ml.fila_para_enviar,
--   com a ml.limpar_tom só na resposta da IA).
-- Pode rodar de novo: sim. CREATE OR REPLACE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- As mensagens 2 e 3 de uma resposta separada apontam para a primeira; o teto conta só a primeira (DEC-127).
ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS parte_de bigint REFERENCES ml.mensagens (id) ON DELETE CASCADE;
CREATE INDEX IF NOT EXISTS mensagens_parte_de ON ml.mensagens (parte_de) WHERE parte_de IS NOT NULL;
COMMENT ON COLUMN ml.mensagens.parte_de IS 'Na resposta que a IA separou em duas ou três mensagens, a primeira; vazio na primeira e na resposta que não foi separada (DEC-127).';

-- O que denuncia o molde de IA no WhatsApp (DEC-127), só na resposta da IA (o texto do Jean, no lote, no recado e no
-- lembrete, sai como ele aprovou): o asterisco (no WhatsApp, o negrito), o marcador de lista no começo da linha, o
-- "Claro!", "Com certeza!" ou "Ótima pergunta!" do começo, o "fico à disposição" quando começa a última frase e o
-- ponto final da última frase. O "?" e o "!" ficam; o endereço e a hora, também. Se sobrar nada, fica o texto de antes.
CREATE OR REPLACE FUNCTION ml.limpar_tom(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_texto IS NULL THEN NULL ELSE COALESCE(
    NULLIF(btrim(
      regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(
        btrim(replace(p_texto, '*', ''), E' \t\n'),
        '(^|\n)[ \t]*([-•·]|[0-9]{1,2}[.)])[ \t]+', '\1', 'g'),
        '^(claro|com certeza|ótima pergunta|otima pergunta|excelente pergunta)[ \t]*!+[ \t\n]*', '', 'i'),
        '(^|[.!?][ \t]+|\n)(fico|estou|sigo|permaneço) (à|a) (sua )?disposição[^.!?\n]*[.!]?[ \t]*$', '\1', 'i'),
        '(?<![.])\.[ \t]*$', ''),
        '[ \t]{2,}', ' ', 'g'), E' \t\n'), ''),
    NULLIF(btrim(replace(p_texto, '*', ''), E' \t\n'), ''), p_texto) END;
$fn$;
COMMENT ON FUNCTION ml.limpar_tom(text) IS 'Na resposta da IA: tira o que denuncia o molde de IA no WhatsApp (o asterisco, o marcador de lista, o "Claro!" do começo, o "fico à disposição" que começa a última frase e o ponto final dela) (DEC-127).';

-- A ml.enfileirar_resposta do 005, com as mensagens separadas (DEC-127): a resposta da IA com uma linha em branco vira
-- até três mensagens na fila, na ordem (o que passar da terceira vai junto na terceira). A fixa vai sempre inteira.
-- Devolve o número da primeira.
CREATE OR REPLACE FUNCTION ml.enfileirar_resposta(p_contato bigint, p_texto text, p_tipo text)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_id    bigint;
  v_prim  bigint;
  v_parte text;
  v_partes text[];
BEGIN
  IF p_tipo = 'texto' THEN
    v_partes := ARRAY(SELECT btrim(x, E' \t\n') FROM regexp_split_to_table(COALESCE(p_texto, ''), '\n[ \t]*\n[ \t\n]*') WITH ORDINALITY t(x, o)
                      WHERE btrim(x, E' \t\n') <> '' ORDER BY o);
    IF cardinality(v_partes) > 3 THEN
      v_partes := v_partes[1:2] || array_to_string(v_partes[3:], E'\n');
    END IF;
  END IF;
  IF v_partes IS NULL OR cardinality(v_partes) = 0 THEN v_partes := ARRAY[p_texto]; END IF;
  FOREACH v_parte IN ARRAY v_partes LOOP
    INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, parte_de)
    SELECT k.id, k.numero_hmac, NULL, 'saida', v_parte, p_tipo, 'na_fila', v_prim FROM ml.contatos k WHERE k.id = p_contato
    RETURNING id INTO v_id;
    v_prim := COALESCE(v_prim, v_id);
  END LOOP;
  RETURN v_prim;
END
$fn$;
COMMENT ON FUNCTION ml.enfileirar_resposta(bigint, text, text) IS 'Põe uma resposta na fila de um contato, em até três mensagens quando a IA as separa por uma linha em branco (DEC-127); a saída segue a ml.liberar_envio e a conferência de saída (DEC-083).';

-- A ml.sinais_da_resposta do 017, para todas as mensagens da resposta (DEC-127): o compromisso retém todas; a pergunta
-- "é IA?" troca a primeira pela resposta fixa e descarta as outras.
CREATE OR REPLACE FUNCTION ml.sinais_da_resposta(p_g jsonb, p_contato bigint, p_compromisso text, p_perguntou_ia text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_fila bigint := CASE WHEN (p_g->>'na_fila') ~ '^[0-9]{1,18}$' THEN (p_g->>'na_fila')::bigint END;
  v_mis  bigint;
BEGIN
  IF v_fila IS NULL THEN RETURN '{}'::jsonb; END IF;
  SELECT k.missao_id INTO v_mis FROM ml.contatos k WHERE k.id = p_contato;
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
COMMENT ON FUNCTION ml.sinais_da_resposta(jsonb, bigint, text, text) IS 'Workflow 21: o compromisso que a IA viu na resposta retém todas as mensagens dela; a pergunta "é IA?" que ela viu põe a resposta fixa na primeira e descarta as outras (travas 3 e 5, DEC-118, DEC-127).';

-- A ml.passou_do_teto do 016, contando a vez de responder (DEC-127): as mensagens 2 e 3 de uma resposta não contam.
CREATE OR REPLACE FUNCTION ml.passou_do_teto(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT count(*) FILTER (WHERE m.criada_em > now() - interval '1 hour') >= 20
      OR count(*) >= 60
  FROM ml.mensagens m
  WHERE m.contato_id = p_contato AND m.direcao = 'saida' AND m.lote_id IS NULL AND m.parte_de IS NULL
    AND m.estado <> 'descartada' AND m.criada_em > now() - interval '1 day';
$fn$;
COMMENT ON FUNCTION ml.passou_do_teto(bigint) IS 'Workflows 20 e 21: o contato chegou a 20 respostas na última hora ou a 60 no último dia; as mensagens de uma mesma resposta contam uma vez (DEC-115, DEC-127).';

-- A ml.fila_para_enviar do 011, com as partes de uma resposta separada juntas (DEC-127): a resposta velha volta ao 21
-- uma vez só, e a parte retida segura as outras.
CREATE OR REPLACE FUNCTION ml.fila_para_enviar(p_limite integer, p_dados_jean text[])
RETURNS TABLE (mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint,
               entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  m   ml.mensagens;
  k   ml.contatos;
  g   ml.estado_geral;
  r   jsonb;
  cs  jsonb;
  n   integer := 0;
  v_texto text;
  v_frio bigint[] := '{}';
BEGIN
  PERFORM ml.fechar_encerradas();
  -- Com o "parar tudo" ou o número fora, nada sai (travas 12 e 13): nem olha a fila.
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- Fica de fora o que já se sabe que espera (o lote sem aprovação, a missão parada), para não ocupar a vez de quem
  -- pode sair. O que espera pelo horário volta para o fim da fila (tentou_em), e a vez passa (DEC-083).
  FOR m IN SELECT x.* FROM ml.mensagens x
             JOIN ml.contatos kk ON kk.id = x.contato_id
             JOIN ml.missoes mm ON mm.id = kk.missao_id
             LEFT JOIN ml.lotes ll ON ll.id = x.lote_id
           WHERE x.estado = 'na_fila' AND x.direcao = 'saida'
             AND (x.tentou_em IS NULL OR x.tentou_em < now() - interval '5 minutes')
             AND (mm.estado IN ('em_andamento', 'encerrada') OR kk.estado = 'saiu' OR NOT kk.ativo
                  OR (ll.tipo = 'recado' AND mm.estado IN ('pausada', 'parecer_pronto')))
             AND (ll.id IS NULL OR ll.liberado OR ll.recusado)
             -- Nada do mesmo contato enquanto outra mensagem dele está sendo enviada (o "digitando..." e o envio levam
             -- até uns 25 segundos) ou espera a nova tentativa depois de uma falha (5 minutos): assim a ordem não troca
             -- (DEC-093).
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = x.contato_id AND y.id <> x.id
                               AND y.estado = 'na_fila' AND y.enviando_em > now() - interval '5 minutes')
           -- Da mais velha para a mais nova (o 22 manda uma de cada vez, nesta ordem, DEC-097); a que nunca foi olhada vem
           -- antes da que já esperou o horário, para a ordem do Jean não ficar atrás das que esperam.
           ORDER BY (x.tentou_em IS NULL) DESC, x.criada_em, x.id LIMIT GREATEST(p_limite, 1) * 10
           FOR UPDATE OF x SKIP LOCKED LOOP
    EXIT WHEN n >= p_limite;
    -- Uma mensagem a frio por prospecção em cada rodada: o intervalo do ritmo vale entre elas (trava 30).
    CONTINUE WHEN m.contato_id IS NOT NULL AND NOT ml.sai_na_hora(m.id)
      AND (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id) = ANY (v_frio);
    r := ml.liberar_envio(m.id);
    IF NOT (r->>'liberar')::boolean THEN
      UPDATE ml.mensagens SET tentou_em = now() WHERE id = m.id AND estado = 'na_fila';
      CONTINUE;
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    n := n + 1;
    IF NOT ml.sai_na_hora(m.id) AND (SELECT papel FROM ml.missoes WHERE id = k.missao_id) = 'prospeccao' THEN
      v_frio := v_frio || k.missao_id;
    END IF;
    IF m.lote_id IS NULL AND m.tipo = 'texto' AND m.criada_em < now() - interval '24 hours' THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha' WHERE id = m.id;
      -- A parte 2 ou 3 de uma resposta separada (DEC-127) só sai junto: a primeira é que volta ao 21, uma vez.
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
      WHERE contato_id = m.contato_id AND estado = 'na_fila' AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
      -- A parte velha cuja primeira já saiu: não sai sozinha, e o Jean é avisado (o contato ficou com metade da resposta).
      IF m.parte_de IS NOT NULL THEN
        IF EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada') THEN
          RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, 'resposta_velha'::text, k.missao_id, k.id, NULL::bigint;
        END IF;
        CONTINUE;
      END IF;
      RETURN QUERY SELECT m.id, 'reescrever'::text, NULL::text, NULL::text, NULL::text, k.missao_id, k.id,
        (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada');
      CONTINUE;
    END IF;
    -- Sem dois-pontos, travessão, meia-risca, aspas angulares nem reticências (DEC-098): o texto que sai é o limpo, e
    -- é ele que fica gravado.
    v_texto := ml.limpar_sinais(m.texto);
    -- O guia de tom (DEC-127), só na resposta da IA (fora de lote, do tipo texto): o texto do Jean sai como ele aprovou.
    IF m.lote_id IS NULL AND m.tipo = 'texto' THEN v_texto := ml.limpar_tom(v_texto); END IF;
    IF COALESCE(btrim(v_texto), '') = '' THEN                                   -- só sinais: não sai mensagem vazia
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'vazia' WHERE id = m.id;
      CONTINUE;
    END IF;
    IF v_texto IS DISTINCT FROM m.texto THEN
      UPDATE ml.mensagens SET texto = v_texto WHERE id = m.id;
      m.texto := v_texto;
    END IF;
    cs := ml.conferir_saida(m.texto, k.missao_id, p_dados_jean);
    -- A resposta separada (DEC-127) também é conferida inteira: o que a conferência pegaria na frase toda não escapa por
    -- estar partido entre duas mensagens.
    -- Só as partes que saem ou já saíram contam; a resposta fixa ("é IA?") não passa por aqui.
    IF (cs->>'ok')::boolean AND m.tipo = 'texto' AND (m.parte_de IS NOT NULL OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id)) THEN
      cs := ml.conferir_saida((SELECT string_agg(ml.limpar_sinais(p.texto), ' ' ORDER BY p.id) FROM ml.mensagens p
                                WHERE (p.id = COALESCE(m.parte_de, m.id) OR p.parte_de = COALESCE(m.parte_de, m.id))
                                  AND p.estado IN ('na_fila', 'enviada')),
                              k.missao_id, p_dados_jean);
    END IF;
    IF NOT (cs->>'ok')::boolean THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = cs->'motivos'->>0 WHERE id = m.id;
      -- As outras partes da mesma resposta (DEC-127) não saem sem ela: ficam retidas também.
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'parte_retida'
      WHERE contato_id = m.contato_id AND estado = 'na_fila' AND id <> m.id
        AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
      RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, (cs->'motivos'->>0), k.missao_id, k.id, NULL::bigint;
      CONTINUE;
    END IF;
    UPDATE ml.mensagens SET tentativas = tentativas + 1, tentou_em = now(), enviando_em = now() WHERE id = m.id;
    RETURN QUERY SELECT m.id, 'enviar'::text, k.numero, m.texto, NULL::text, k.missao_id, k.id, NULL::bigint;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.fila_para_enviar(integer, text[]) IS 'Workflow 22: as mensagens que podem sair agora, da mais velha para a mais nova, uma a frio por prospecção em cada rodada, já liberadas (ml.liberar_envio), com o texto limpo e conferidas; as partes de uma resposta separada saem, são reescritas e são retidas juntas (DEC-083, DEC-097, DEC-098, DEC-101, DEC-127).';

REVOKE ALL ON FUNCTION ml.limpar_tom(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.enfileirar_resposta(bigint, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.sinais_da_resposta(jsonb, bigint, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.passou_do_teto(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.fila_para_enviar(integer, text[]) FROM PUBLIC;
