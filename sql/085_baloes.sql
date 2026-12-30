-- 085_baloes.sql — A primeira mensagem, o recado e a rodada nova em balões, um por linha, e nenhum balão descartado
-- por uma mensagem que chega no meio (DEC-271, o pedido do Projeto; muda a DEC-234 e a parte da DEC-195 que
-- descartava a segunda parte da abertura).
--
-- Quem usa: o workflow 22 (a fila, pela ml.fila_para_enviar, que chama a ml.separar_abertura e a ml.parte_pode_sair), o
--   21 (o "Quem responde", pela ml.quem_responde) e os comandos que conferem a mensagem repetida (o 10 e o 17, pela
--   ml.mensagem_repetida, trava 35).
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS e CREATE OR REPLACE; o UPDATE só marca o que já saiu.
-- O que é:
--   - ml.separar_abertura: a mensagem de um lote (a primeira, a rodada nova ou o recado), com mais de uma linha não
--     vazia, vira um balão por linha, na ordem, até 6 (o que passar fica no sexto). A linha que começa como item de
--     lista ("-", "*", "•", "1.", "1)") fica no balão da linha de cima: a lista de um pedido de orçamento não se parte.
--     Só antes de sair e só uma vez. A resposta da IA continua como era (as partes separadas por linha em branco).
--   - ml.parte_pode_sair: o balão de um envio de lote não é descartado porque a pessoa respondeu no meio (os que faltam
--     saem, cada um depois do intervalo de pessoa, com o "digitando..."); só o de mais de 2 horas sai da fila (o n8n
--     ficou fora). O retorno continua como era. A DEC-173 (a resposta da IA que sai da fila) não mudou.
--   - ml.baloes_saindo(contato) e ml.quem_responde: enquanto os balões de um envio saem, e até a fila conferir depois
--     do último, o 21 não responde; a ml.fila_para_enviar devolve "reescrever" uma vez, e o 22 chama o 21 para responder
--     ao que a pessoa escreveu (no meio ou pouco antes do primeiro balão, menos o que a resposta fixa já respondeu),
--     lendo os balões todos (mensagens.baloes_conferidos_em). Só a fila responde: nunca duas respostas.
--   - ml.mensagem_repetida (trava 35): compara a mensagem inteira, com os balões juntos, e não só o primeiro.
--   - A conferência de saída e a de venda (trava 42) conferem o envio inteiro, com os balões juntos, já no primeiro; o
--     balão retido retém os outros.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS baloes_conferidos_em timestamptz;
COMMENT ON COLUMN ml.mensagens.baloes_conferidos_em IS 'No primeiro balão de um envio de lote: quando a fila viu os balões todos saírem e conferiu se a pessoa escreveu no meio (DEC-271).';
-- O que já saiu antes deste arquivo não é conferido de novo (não chama o 21 para conversas antigas).
UPDATE ml.mensagens SET baloes_conferidos_em = now()
WHERE direcao = 'saida' AND lote_id IS NOT NULL AND parte_de IS NULL AND baloes_conferidos_em IS NULL AND estado <> 'na_fila';

-- As linhas de uma mensagem, uma por balão: sem as vazias, com o item de lista junto da linha de cima, até 6.
CREATE OR REPLACE FUNCTION ml.baloes_do_texto(p_texto text)
RETURNS text[]
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v text; r text[] := '{}';
BEGIN
  FOREACH v IN ARRAY regexp_split_to_array(COALESCE(p_texto, ''), E'\r?\n') LOOP
    v := btrim(v, E' \t\r');
    CONTINUE WHEN v = '';
    IF cardinality(r) > 0 AND (v ~ '^([-*•]|[0-9]{1,2}[.)])\s' OR cardinality(r) >= 6) THEN
      r[cardinality(r)] := r[cardinality(r)] || E'\n' || v;
    ELSE
      r := r || v;
    END IF;
  END LOOP;
  RETURN r;
END
$fn$;
COMMENT ON FUNCTION ml.baloes_do_texto(text) IS 'Os balões de uma mensagem de lote: uma linha não vazia por balão, o item de lista junto da linha de cima, até 6 (DEC-271).';
REVOKE ALL ON FUNCTION ml.baloes_do_texto(text) FROM PUBLIC;

-- O envio em balões (DEC-271): a mensagem de lote com mais de uma linha vira um balão por linha. Substitui a abertura
-- inteira da DEC-234 e a abertura em duas da DEC-195.
CREATE OR REPLACE FUNCTION ml.separar_abertura(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; v_b text[]; i integer;
BEGIN
  SELECT x.* INTO m FROM ml.mensagens x JOIN ml.lotes l ON l.id = x.lote_id
  WHERE x.id = p_mensagem AND x.estado = 'na_fila' AND x.direcao = 'saida' AND x.parte_de IS NULL AND NOT x.retorno
    AND x.tipo = 'texto' AND l.tipo IN ('primeiro', 'retomada', 'recado');
  IF NOT FOUND OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id) THEN RETURN false; END IF;
  v_b := ml.baloes_do_texto(m.texto);
  IF cardinality(v_b) < 2 THEN RETURN false; END IF;
  UPDATE ml.mensagens SET texto = v_b[1] WHERE id = m.id;
  FOR i IN 2 .. cardinality(v_b) LOOP
    INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, parte_de, depois_da_missao)
    VALUES (m.contato_id, m.numero_hmac, m.lote_id, 'saida', v_b[i], m.tipo, 'na_fila', m.id, m.depois_da_missao);
  END LOOP;
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.separar_abertura(bigint) IS 'Workflow 22: a primeira mensagem, a rodada nova e o recado com mais de uma linha saem um balão por linha, na ordem, com o intervalo de pessoa entre eles (DEC-271; substitui a DEC-234 e a abertura em duas da DEC-195).';
REVOKE ALL ON FUNCTION ml.separar_abertura(bigint) FROM PUBLIC;

-- A parte 2 em diante pode sair agora? NULL: pode. 'esperar': a anterior ainda não saiu, ou o intervalo de pessoa não
-- passou. Outro texto: não sai mais. O balão de um envio de lote não sai da fila porque a pessoa respondeu (DEC-271).
CREATE OR REPLACE FUNCTION ml.parte_pode_sair(p_mensagem bigint)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; a ml.mensagens;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  IF NOT FOUND OR m.parte_de IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO a FROM ml.mensagens p
  WHERE (p.id = m.parte_de OR p.parte_de = m.parte_de) AND p.id < m.id ORDER BY p.id DESC LIMIT 1;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF a.estado IN ('descartada', 'retida') THEN RETURN 'parte_sem_a_anterior'; END IF;
  IF a.estado <> 'enviada' THEN RETURN 'esperar'; END IF;
  a.enviada_em := COALESCE(a.enviada_em, a.criada_em);
  IF m.retorno AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                             AND e.criada_em >= a.enviada_em) THEN
    RETURN 'respondeu_a_primeira';
  END IF;
  IF (m.lote_id IS NOT NULL OR m.retorno) AND a.enviada_em < now() - interval '2 hours' THEN RETURN 'parte_velha'; END IF;
  IF a.enviada_em > now() - ml.intervalo_entre_partes(m.texto, m.id) THEN RETURN 'esperar'; END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.parte_pode_sair(bigint) IS 'Workflow 22: a parte 2 em diante só sai depois da anterior e de um intervalo de pessoa; o balão de um envio de lote sai mesmo que a pessoa responda no meio, e só o de mais de 2 horas sai da fila (DEC-271); no retorno, não sai se a pessoa respondeu à primeira (DEC-195).';
REVOKE ALL ON FUNCTION ml.parte_pode_sair(bigint) FROM PUBLIC;

-- Os balões de um envio de lote deste contato ainda estão saindo (o primeiro saiu ou está saindo, e falta algum).
CREATE OR REPLACE FUNCTION ml.baloes_saindo(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.mensagens p JOIN ml.mensagens h ON h.id = p.parte_de
                 WHERE p.contato_id = p_contato AND p.direcao = 'saida' AND p.estado = 'na_fila' AND p.lote_id IS NOT NULL
                   AND NOT p.retorno AND p.criada_em > now() - interval '2 hours'
                   AND (h.estado = 'enviada' OR h.enviando_em > now() - interval '5 minutes'))
      -- O último já saiu, e a fila ainda não conferiu: quem responde é a fila, uma vez (não o 21 e a fila juntos).
      OR EXISTS (SELECT 1 FROM ml.mensagens h
                 WHERE h.contato_id = p_contato AND h.direcao = 'saida' AND h.lote_id IS NOT NULL AND h.parte_de IS NULL
                   AND NOT h.retorno AND h.estado = 'enviada' AND h.baloes_conferidos_em IS NULL
                   AND h.enviada_em > now() - interval '1 day'
                   AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = h.id));
$fn$;
COMMENT ON FUNCTION ml.baloes_saindo(bigint) IS 'Workflow 21: os balões de um envio de lote deste contato ainda estão saindo, ou o último saiu e a fila ainda não conferiu; a resposta espera, e quem chama o 21 é a fila (DEC-271).';
REVOKE ALL ON FUNCTION ml.baloes_saindo(bigint) FROM PUBLIC;

-- A ml.quem_responde do 030, que espera os balões de um envio saírem (DEC-271).
CREATE OR REPLACE FUNCTION ml.quem_responde(p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; n ml.mensagens;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem AND direcao = 'entrada';
  IF NOT FOUND THEN RETURN jsonb_build_object('responder', false, 'motivo', 'mensagem_invalida'); END IF;
  -- Os balões de um envio ainda saindo (DEC-271): a resposta espera o último; a fila chama o 21 depois dele.
  IF ml.baloes_saindo(m.contato_id) THEN RETURN jsonb_build_object('responder', false, 'motivo', 'baloes_saindo'); END IF;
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
COMMENT ON FUNCTION ml.quem_responde(bigint) IS 'Workflow 21: qual mensagem do contato a IA responde depois do silêncio, sem contar a que já recebeu a resposta fixa, e nenhuma enquanto os balões de um envio de lote saem (DEC-122, DEC-145, DEC-271).';
REVOKE ALL ON FUNCTION ml.quem_responde(bigint) FROM PUBLIC;

-- A mensagem repetida (trava 35, DEC-099): compara a mensagem inteira, com os balões juntos (DEC-271), sem diferença de
-- espaço e de quebra de linha.
CREATE OR REPLACE FUNCTION ml.mensagem_repetida(p_contatos jsonb, p_mensagem text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH alvo AS (SELECT CASE WHEN (e->>'contato_id') ~ '^[0-9]{1,18}$' THEN (e->>'contato_id')::bigint END AS id
                FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_contatos) = 'array' THEN p_contatos ELSE '[]' END) e),
       achou AS (SELECT a.id, (SELECT bool_or(x.estado = 'enviada') FROM ml.mensagens x
                               WHERE x.contato_id = a.id AND x.direcao = 'saida' AND x.estado IN ('na_fila', 'enviada')
                                 AND x.parte_de IS NULL AND x.criada_em > now() - interval '30 minutes'
                                 AND btrim(regexp_replace(ml.limpar_sinais(
                                       (SELECT string_agg(p.texto, E'\n' ORDER BY p.id) FROM ml.mensagens p
                                        WHERE p.id = x.id OR p.parte_de = x.id)), '\s+', ' ', 'g'))
                                   = btrim(regexp_replace(ml.limpar_sinais(p_mensagem), '\s+', ' ', 'g'))) AS saiu
                 FROM alvo a)
  SELECT CASE WHEN NOT EXISTS (SELECT 1 FROM achou) OR COALESCE(btrim(p_mensagem), '') = '' THEN NULL
              WHEN EXISTS (SELECT 1 FROM achou WHERE saiu IS NULL) THEN NULL
              WHEN bool_and(saiu) THEN 'enviada' ELSE 'ja_na_fila' END
  FROM achou;
$fn$;
COMMENT ON FUNCTION ml.mensagem_repetida(jsonb, text) IS 'Workflows 10 e 17: a mesma mensagem, com os balões juntos, já foi (enviada) ou está para ir (ja_na_fila) aos mesmos contatos nos últimos 30 minutos (trava 35, DEC-099, DEC-271).';
REVOKE ALL ON FUNCTION ml.mensagem_repetida(jsonb, text) FROM PUBLIC;

-- A ml.fila_para_enviar do 061, com os balões (DEC-271): a separação em balões e a resposta depois do último.
CREATE OR REPLACE FUNCTION ml.fila_para_enviar(p_limite integer, p_dados_jean text[])
RETURNS TABLE (mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint,
               entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  v_velha  timestamptz;
  v_retomada timestamptz;
  m   ml.mensagens;
  k   ml.contatos;
  g   ml.estado_geral;
  r   jsonb;
  cs  jsonb;
  n   integer := 0;
  v_texto text;
  v_venda text[];
  v_frio bigint[] := '{}';
  v_parte text;
  v_sem  integer;
  h   ml.mensagens;
  v_entrada bigint;
BEGIN
  PERFORM ml.fechar_encerradas();
  -- Com o "parar tudo" ou o número fora, nada sai (travas 12 e 13): nem olha a fila.
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- Os balões de um envio acabaram de sair (DEC-271): se a pessoa escreveu no meio, a resposta a ela é escrita agora,
  -- uma vez, com a conversa inteira (o 22 chama o 21, como na resposta velha). Enquanto os balões saíam, o 21 não
  -- respondia (ml.quem_responde, "baloes_saindo").
  FOR h IN SELECT x.* FROM ml.mensagens x
           WHERE x.direcao = 'saida' AND x.lote_id IS NOT NULL AND x.parte_de IS NULL AND NOT x.retorno
             AND x.baloes_conferidos_em IS NULL AND x.estado = 'enviada' AND x.enviada_em > now() - interval '1 day'
             AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id)
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id AND p.estado = 'na_fila')
           ORDER BY x.id
           FOR UPDATE OF x SKIP LOCKED LOOP
    UPDATE ml.mensagens SET baloes_conferidos_em = now() WHERE id = h.id;
    -- A mais nova que a fixa não respondeu, também a que chegou pouco antes do primeiro balão (o 21 esperava o silêncio
    -- e parou quando os balões começaram); só se nenhuma resposta da IA veio depois dela.
    v_entrada := (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = h.contato_id AND e.direcao = 'entrada'
                    AND e.criada_em >= h.enviada_em - interval '10 minutes' AND NOT ml.tratada_pela_fixa(e.id));
    IF v_entrada IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = h.contato_id AND s.direcao = 'saida'
                         AND s.lote_id IS NULL AND s.tipo <> 'fixa' AND s.id > v_entrada AND s.estado IN ('na_fila', 'enviada')) THEN
      RETURN QUERY SELECT h.id, 'reescrever'::text, NULL::text, NULL::text, 'depois_dos_baloes'::text,
        (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = h.contato_id), h.contato_id, v_entrada;
    END IF;
  END LOOP;
  -- Fica de fora o que já se sabe que espera (o lote sem aprovação, a missão parada), para não ocupar a vez de quem
  -- pode sair. O que espera pelo horário volta para o fim da fila (tentou_em), e a vez passa (DEC-083).
  FOR m IN SELECT x.* FROM ml.mensagens x
             JOIN ml.contatos kk ON kk.id = x.contato_id
             JOIN ml.missoes mm ON mm.id = kk.missao_id
             LEFT JOIN ml.lotes ll ON ll.id = x.lote_id
           WHERE x.estado = 'na_fila' AND x.direcao = 'saida'
             AND (x.tentou_em IS NULL OR x.tentou_em < now() - interval '5 minutes')
             -- A resposta dela espera o tempo de uma pessoa (DEC-173).
             AND (x.sai_depois_de IS NULL OR x.sai_depois_de <= now())
             AND (mm.estado IN ('em_andamento', 'encerrada') OR kk.estado = 'saiu' OR NOT kk.ativo
                  OR (ll.tipo IN ('recado', 'agradecimento') AND mm.estado IN ('pausada', 'parecer_pronto')))
             AND (ll.id IS NULL OR ll.liberado OR ll.recusado)
             -- Nada do mesmo contato enquanto outra mensagem dele está sendo enviada (o "digitando..." e o envio levam
             -- até uns 25 segundos) ou espera a nova tentativa depois de uma falha (5 minutos): assim a ordem não troca
             -- (DEC-093).
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = x.contato_id AND y.id <> x.id
                               AND y.estado = 'na_fila' AND y.enviando_em > now() - interval '5 minutes')
           -- Da mais velha para a mais nova (o 22 manda uma de cada vez, nesta ordem, DEC-097); a que nunca foi olhada vem
           -- antes da que já esperou o horário, para a ordem do Jean não ficar atrás das que esperam.
           -- A parte 2 ou 3 cuja primeira já saiu vem na frente (DEC-195): ela continua uma conversa e não pode ficar
           -- atrás das aberturas que esperam o ritmo.
           -- A resposta a quem escreveu e a ordem do Jean (o que sai na hora) vêm antes da iniciativa dela (DEC-229): a
           -- abertura que espera o intervalo não ganha mais o tentou_em e, com 50 ou mais na fila, ocuparia toda a
           -- leitura da rodada.
           ORDER BY (x.parte_de IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = x.parte_de AND p.estado = 'enviada')) DESC, ml.sai_na_hora(x.id) DESC, (x.tentou_em IS NULL) DESC, x.criada_em, x.id LIMIT GREATEST(p_limite, 1) * 10
           FOR UPDATE OF x SKIP LOCKED LOOP
    EXIT WHEN n >= p_limite;
    -- Uma mensagem a frio por prospecção em cada rodada: o intervalo do ritmo vale entre elas (trava 30).
    -- A parte que continua uma mensagem não é uma a frio nova: não ocupa a vez da missão nem espera por ela.
    CONTINUE WHEN m.contato_id IS NOT NULL AND m.parte_de IS NULL AND NOT ml.sai_na_hora(m.id)
      AND (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id) = ANY (v_frio);
    r := ml.liberar_envio(m.id);
    IF NOT (r->>'liberar')::boolean THEN
      -- O intervalo do ritmo é conferido de novo a cada minuto (DEC-229): marcar a tentativa daria mais 5 minutos de
      -- espera, e as aberturas sairiam de 12 em 12 minutos no lugar de 10 em 10.
      IF r->>'motivo' IS DISTINCT FROM 'intervalo' THEN
        UPDATE ml.mensagens SET tentou_em = now() WHERE id = m.id AND estado = 'na_fila';
      END IF;
      -- A janela de hoje acabou com aberturas na fila, antes do limite do dia: o Jean é avisado, uma vez por dia (DEC-229).
      IF r->>'motivo' = 'fora_do_horario' THEN
        v_sem := ml.avisar_abertura_adiada(m.id);
        IF v_sem > 0 THEN
          RETURN QUERY SELECT m.id, 'abertura_adiada'::text, NULL::text, NULL::text, v_sem::text,
            (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id), m.contato_id, NULL::bigint;
        END IF;
      END IF;
      -- A missão acabou (encerrada, ou parada pelo ritmo) com alguém sem a primeira mensagem: o Jean é avisado, uma vez
      -- por missão (DEC-195).
      IF r->>'motivo' IN ('missao_encerrada', 'ritmo_parou') THEN
        v_sem := ml.avisar_sem_receber(m.id);
        IF v_sem > 0 THEN
          RETURN QUERY SELECT m.id, 'sem_receber'::text, NULL::text, NULL::text, v_sem::text,
            (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id), m.contato_id, NULL::bigint;
        END IF;
      END IF;
      CONTINUE;
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    n := n + 1;
    IF m.parte_de IS NULL AND NOT ml.sai_na_hora(m.id) AND (SELECT papel FROM ml.missoes WHERE id = k.missao_id) = 'prospeccao' THEN
      v_frio := v_frio || k.missao_id;
    END IF;
    -- O retorno (DEC-182) não envelhece como a resposta: o de mais de 20 horas, ou escrito antes de a missão ser retomada,
    -- só sai da fila, e o 61 escreve outro na vez seguinte.
    IF m.retorno THEN
      IF m.criada_em < GREATEST(now() - interval '20 hours', (SELECT mi.retomada_em FROM ml.missoes mi WHERE mi.id = k.missao_id)) THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'retorno_velho' WHERE (id = m.id OR parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de) AND estado = 'na_fila';
        CONTINUE;
      END IF;
    ELSE
      -- O lembrete (sem mensagem do contato antes) espera a janela, mas não depois de o contato escrever nem depois de 7 dias
      -- (DEC-145).
      IF m.lote_id IS NULL AND m.tipo = 'texto'
         AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
         AND (EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id > m.id)
              OR m.criada_em < now() - interval '7 days') THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'lembrete_velho' WHERE id = m.id;
        CONTINUE;
      END IF;
      -- Só a resposta a quem escreveu envelhece; o lembrete dela espera a janela (DEC-145). Velha é a de mais de 24
      -- horas, ou a escrita antes de a missão ser retomada de uma pausa: a conversa pode ter andado (DEC-176).
      v_retomada := (SELECT mi.retomada_em FROM ml.missoes mi WHERE mi.id = k.missao_id);
      v_velha := GREATEST(now() - interval '24 hours', v_retomada);
      -- A parte de uma resposta cuja primeira já saiu, velha só pela retomada (menos de 24 horas), sai inteira, como na
      -- DEC-173: o contato não fica com meia resposta.
      IF m.lote_id IS NULL AND m.tipo = 'texto' AND m.criada_em < v_velha
         AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
         AND NOT (m.parte_de IS NOT NULL AND m.criada_em >= now() - interval '24 hours'
                  AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada')) THEN
        -- Escrita antes da retomada, com uma resposta nova escrita depois dela (a retomada do 05 respondeu antes): a velha
        -- só sai da fila (DEC-176).
        IF v_retomada IS NOT NULL AND m.criada_em < v_retomada
           AND EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = m.contato_id AND y.estado = 'na_fila' AND y.direcao = 'saida'
                         AND y.lote_id IS NULL AND y.tipo = 'texto' AND y.criada_em >= v_retomada) THEN
          UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida'
          WHERE contato_id = m.contato_id AND estado = 'na_fila' AND direcao = 'saida' AND lote_id IS NULL AND tipo = 'texto'
            AND criada_em < v_retomada
            AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de AND p.estado = 'enviada');
          CONTINUE;
        END IF;
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha' WHERE id = m.id;
        -- As outras respostas velhas do mesmo contato saem junto: uma só volta ao 21 (DEC-145).
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
        WHERE contato_id = m.contato_id AND estado = 'na_fila' AND lote_id IS NULL AND tipo = 'texto' AND id <> m.id
          AND criada_em < v_velha AND NOT retorno
          -- menos a parte de uma resposta cuja primeira já saiu, com menos de 24 horas: essa sai inteira (DEC-176).
          AND NOT (parte_de IS NOT NULL AND criada_em >= now() - interval '24 hours'
                   AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de AND p.estado = 'enviada'));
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
    END IF;
    -- Duas mensagens seguidas só com um intervalo de pessoa entre elas (DEC-195): a parte 2 ou 3 espera a anterior sair
    -- e o tempo de escrever (sem ocupar a vez); a segunda da abertura, se a pessoa já respondeu à primeira, não sai.
    v_parte := ml.parte_pode_sair(m.id);
    IF v_parte = 'esperar' THEN n := n - 1; CONTINUE; END IF;
    IF v_parte IS NOT NULL THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = v_parte WHERE id = m.id AND estado = 'na_fila';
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
    -- O envio em balões (DEC-271): a primeira mensagem, o recado e a rodada nova com mais de uma linha saem um balão por
    -- linha; este leva a primeira, e as outras ficam na fila, como partes, cada uma depois de um intervalo de pessoa.
    IF ml.separar_abertura(m.id) THEN
      SELECT x.texto INTO m.texto FROM ml.mensagens x WHERE x.id = m.id;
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
    -- A conferência de venda (DEC-131, DEC-133, trava 42): na prospecção, o preço fora da tabela da RXSync, o desconto,
    -- o valor da AVX, a comissão por escrito e os claims proibidos também retêm.
    -- Os balões e as partes também aqui, juntos (DEC-271): o que a conferência pega no quarto balão retém o primeiro.
    v_venda := ml.conferir_venda(CASE WHEN m.tipo = 'texto' AND (m.parte_de IS NOT NULL OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id))
                                      THEN (SELECT string_agg(p.texto, E'\n' ORDER BY p.id) FROM ml.mensagens p
                                            WHERE (p.id = COALESCE(m.parte_de, m.id) OR p.parte_de = COALESCE(m.parte_de, m.id))
                                              AND p.estado IN ('na_fila', 'enviada'))
                                      ELSE m.texto END, k.missao_id, k.id);
    IF cardinality(v_venda) > 0 THEN
      cs := jsonb_build_object('ok', false, 'motivos', COALESCE(cs->'motivos', '[]'::jsonb) || to_jsonb(v_venda));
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

COMMENT ON FUNCTION ml.fila_para_enviar(integer, text[]) IS 'Workflow 22: o que sai agora, com as conferências; a parte 2 em diante só depois da anterior e de um intervalo de pessoa, e a mensagem de lote em balões, um por linha, com a resposta a quem escreveu no meio depois do último (DEC-271); o intervalo do ritmo conferido a cada minuto e a janela que acaba com aberturas na fila avisam o Jean (abertura_adiada, DEC-229); a missão que acabou com alguém sem a primeira mensagem avisa o Jean (sem_receber); a resposta velha volta ao 21 uma vez por contato, e o lembrete espera a janela até 7 dias (DEC-145, DEC-176, DEC-195); a resposta da IA espera o tempo de pessoa (DEC-173). O retorno velho só sai da fila (DEC-182).';
REVOKE ALL ON FUNCTION ml.fila_para_enviar(integer, text[]) FROM PUBLIC;
