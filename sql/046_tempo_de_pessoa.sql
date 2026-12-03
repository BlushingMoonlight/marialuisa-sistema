-- 046_tempo_de_pessoa.sql — Ela espera a pessoa terminar e responde no tempo de uma pessoa.
--
-- Quem usa: o 21 (responder) e o 22 (enviar).
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS, CREATE OR REPLACE.
-- O que é: a análise da missão 4 (DEC-173). O fornecedor manda a resposta em 2 a 4 mensagens seguidas (texto e áudio),
--   e ela respondia a cada pedaço, em 13 a 20 segundos, com perguntas repetidas.
--   - ml.silencio_segundos(p_mensagem): quanto o 21 espera sem mensagem nova antes de responder; de 40 a 55 segundos,
--     e de 55 a 63 se veio áudio no último minuto (abaixo dos 65 segundos em que o n8n guarda a execução no banco: a
--     foto que vem junto nunca fica guardada, DEC-168).
--   - ml.tirar_respostas_na_fila(p_contato): a resposta dela que ainda não saiu (nem está saindo) sai da fila
--     (descartada, substituida) quando ela vai responder de novo, com a conversa inteira; assim não saem duas
--     respostas à mesma coisa.
--   - ml.dar_um_tempo(p_contato): a resposta que acabou de entrar na fila só sai depois de um tempo de pessoa, variado
--     (às vezes logo, às vezes 1 ou 2 minutos, às vezes alguns); as partes da mesma resposta saem juntas, uma depois
--     da outra, com o "digitando..." entre elas.
--   - ml.mensagens.sai_depois_de e a ml.fila_para_enviar (a do 030) que espera esse tempo.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS sai_depois_de timestamptz;
COMMENT ON COLUMN ml.mensagens.sai_depois_de IS 'A resposta da IA só sai depois desta hora: o tempo de uma pessoa, variado (DEC-173). Vazio, sai assim que puder.';

CREATE OR REPLACE FUNCTION ml.silencio_segundos(p_mensagem bigint)
RETURNS integer
LANGUAGE sql VOLATILE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.mensagens a ON a.contato_id = m.contato_id
                            WHERE m.id = p_mensagem AND a.direcao = 'entrada' AND a.tipo = 'audio'
                              AND a.criada_em >= m.criada_em - interval '60 seconds')
              THEN 55 + floor(random() * 9)::int
              ELSE 40 + floor(random() * 16)::int END;
$fn$;
COMMENT ON FUNCTION ml.silencio_segundos(bigint) IS 'Workflow 21: os segundos de silêncio antes de responder, de 40 a 55, e de 55 a 63 com áudio no último minuto (DEC-173).';

CREATE OR REPLACE FUNCTION ml.tirar_respostas_na_fila(p_contato bigint)
RETURNS integer
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH t AS (
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida'
    WHERE contato_id = p_contato AND direcao = 'saida' AND estado = 'na_fila' AND lote_id IS NULL AND tipo = 'texto'
      -- A que está saindo agora (o "digitando...") não volta atrás.
      AND (enviando_em IS NULL OR enviando_em < now() - interval '5 minutes')
      -- Nem a parte de uma resposta cuja primeira já saiu: ela sai inteira.
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de
                      AND (p.estado = 'enviada' OR p.enviando_em > now() - interval '5 minutes'))
    RETURNING 1)
  SELECT count(*)::int FROM t;
$fn$;
COMMENT ON FUNCTION ml.tirar_respostas_na_fila(bigint) IS 'Workflow 21: antes de responder de novo, a resposta dela que ainda não saiu sai da fila (substituida); a nova é escrita com a conversa inteira (DEC-173).';

CREATE OR REPLACE FUNCTION ml.dar_um_tempo(p_contato bigint)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r double precision := random(); v interval; n integer;
BEGIN
  -- Quase sempre logo (até 20 segundos a mais), às vezes 1 ou 2 minutos, às vezes alguns.
  v := CASE WHEN r < 0.55 THEN make_interval(secs => floor(random() * 21))
            WHEN r < 0.85 THEN make_interval(secs => 30 + floor(random() * 61))
            ELSE make_interval(secs => 120 + floor(random() * 121)) END;
  UPDATE ml.mensagens SET sai_depois_de = now() + v
  WHERE contato_id = p_contato AND direcao = 'saida' AND estado = 'na_fila' AND lote_id IS NULL AND tipo = 'texto'
    AND sai_depois_de IS NULL AND enviando_em IS NULL AND criada_em >= now() - interval '1 minute';
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.dar_um_tempo(bigint) IS 'Workflow 21: a resposta que acabou de entrar na fila espera um tempo de pessoa, variado; as partes juntas (DEC-173).';

-- A ml.fila_para_enviar do 030, com o tempo de pessoa.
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
  v_venda text[];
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
    -- O lembrete (sem mensagem do contato antes) espera a janela, mas não depois de o contato escrever nem depois de 7 dias
    -- (DEC-145).
    IF m.lote_id IS NULL AND m.tipo = 'texto'
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
       AND (EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id > m.id)
            OR m.criada_em < now() - interval '7 days') THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'lembrete_velho' WHERE id = m.id;
      CONTINUE;
    END IF;
    -- Só a resposta a quem escreveu envelhece; o lembrete dela espera a janela (DEC-145).
    IF m.lote_id IS NULL AND m.tipo = 'texto' AND m.criada_em < now() - interval '24 hours'
       AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id) THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha' WHERE id = m.id;
      -- As outras respostas velhas do mesmo contato saem junto: uma só volta ao 21 (DEC-145).
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
      WHERE contato_id = m.contato_id AND estado = 'na_fila' AND lote_id IS NULL AND tipo = 'texto' AND id <> m.id
        AND criada_em < now() - interval '24 hours';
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
    -- A conferência de venda (DEC-131, DEC-133, trava 42): na prospecção, o preço fora da tabela da RXSync, o desconto,
    -- o valor da AVX, a comissão por escrito e os claims proibidos também retêm.
    v_venda := ml.conferir_venda(m.texto, k.missao_id, k.id);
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

COMMENT ON FUNCTION ml.fila_para_enviar(integer, text[]) IS 'Workflow 22: o que sai agora, com as conferências; a resposta velha volta ao 21 uma vez por contato, e o lembrete espera a janela até 7 dias (DEC-145); a resposta da IA espera o tempo de pessoa (sai_depois_de, DEC-173).';

REVOKE ALL ON FUNCTION ml.silencio_segundos(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.tirar_respostas_na_fila(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.dar_um_tempo(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.fila_para_enviar(integer, text[]) FROM PUBLIC;
