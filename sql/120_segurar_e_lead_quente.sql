-- 120: segurar a conversa na hora e reler antes de responder ao lead quente (DEC-323 e DEC-324, travas 104 e 105).
-- O que é: o resto do incidente de 07/12/2026 (docs/incidentes/2026-12-07-oferta-desmentida.md).
-- Quem usa: o 18 (a "Segurar a conversa"), o 12 (o "retomar"), o 21 (a "Ler a supervisão" e a "Gravar a resposta") e
--   o 22 (a "Pegar a fila").
-- Pode rodar de novo: sim (ADD COLUMN IF NOT EXISTS, CREATE OR REPLACE, DROP TRIGGER IF EXISTS).
-- O que entra:
--   - ml.contatos.segurada_em: a marca própria da conversa segurada pelo Projeto, separada da pausa da Supervisora e
--     da escalada (pausado_em). Só o "retomar" do comando 12 a limpa; a ml.liberar_contato e as outras liberações não
--     mexem nela. O gatilho ml.fila_do_segurado, a ml.fila_para_enviar e a "Ler a supervisão" do 21
--     (ml.contato_segurado) olham para ela.
--   - ml.segurar_conversa: o Projeto segura a conversa de um contato pela leitura (o 18, o ml_leitura), sem esperar a
--     aprovação do execute_workflow. O que estava na fila fica retido (segurada), menos o recado do Jean e o que já
--     está saindo neste instante. Até 10 por hora; cada recusa fica anotada (ml.comandos). Só protege (trava 104).
--   - ml.comando_pausar_missao: o "retomar" solta a conversa segurada, também na missão da empresa: com escolhidos,
--     solta só eles, sem retomar a missão pausada; sem escolhidos, numa missão em andamento ou da empresa, solta todos
--     os segurados dela. O que era de um lote volta para a fila; a resposta velha sai, e a última mensagem do contato
--     sem resposta volta ao 21 (responder_ao_soltar, pela ml.reler_quentes).
--   - ml.lead_quente, ml.esperar_o_lead_quente e ml.reler_quentes: a resposta ao lead quente espera 3 minutos e relê
--     a conversa antes de sair, comparando com a mensagem que ela responde (reler_desde), não com a própria resposta;
--     se chegou mensagem nova do contato ou saiu um recado do Jean depois, ela sai da fila e o 21 escreve de novo
--     (trava 105).
--   - ml.fila_para_enviar (a do 113): sem a resposta que ainda vai ser relida e sem nada ao contato segurado.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS segurada_em timestamptz;
COMMENT ON COLUMN ml.contatos.segurada_em IS 'A conversa segurada pelo Projeto (DEC-323, trava 104): nada sai, menos o recado do Jean; só o "retomar" do comando 12 limpa.';
ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS responder_ao_soltar bigint;
COMMENT ON COLUMN ml.contatos.responder_ao_soltar IS 'Ao soltar a conversa segurada, a última mensagem do contato sem resposta: a ml.reler_quentes a manda de volta ao 21 (DEC-323).';
ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS relido_ate bigint;
COMMENT ON COLUMN ml.contatos.relido_ate IS 'A última mensagem da conversa quando a ml.reler_quentes mandou o 21 escrever de novo: o recado do Jean até ela já está no pedido novo (DEC-324).';
ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS reler boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ml.mensagens.reler IS 'A resposta ao lead quente espera e é relida antes de sair: se a conversa andou, volta ao 21 (DEC-324, trava 105).';
ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS reler_desde bigint;
COMMENT ON COLUMN ml.mensagens.reler_desde IS 'A mensagem do contato que a resposta ao lead quente responde: a releitura compara com ela (DEC-324).';

-- O contato segurado (DEC-323): a "Ler a supervisão" do 21 para antes da IA.
CREATE OR REPLACE FUNCTION ml.contato_segurado(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = p_contato AND k.segurada_em IS NOT NULL);
$fn$;
COMMENT ON FUNCTION ml.contato_segurado(bigint) IS 'Workflow 21: a conversa segurada pelo Projeto não recebe resposta (DEC-323, trava 104).';
REVOKE ALL ON FUNCTION ml.contato_segurado(bigint) FROM PUBLIC;

-- Nada entra na fila para o contato segurado, venha de onde vier: a resposta sai (descartada); a mensagem de um lote
-- fica retida (segurada) e volta no "retomar". Só o recado do Jean passa (DEC-323).
CREATE OR REPLACE FUNCTION ml.fila_do_segurado()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.direcao = 'saida' AND NEW.estado = 'na_fila' AND NEW.contato_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = NEW.contato_id AND k.segurada_em IS NOT NULL)
     AND NOT EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = NEW.lote_id AND l.tipo = 'recado') THEN
    IF NEW.lote_id IS NULL THEN
      NEW.estado := 'descartada';
      NEW.motivo := 'contato_segurado';
    ELSE
      NEW.estado := 'retida';
      NEW.motivo := 'segurada';
    END IF;
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.fila_do_segurado() IS 'Gatilho: para o contato segurado, a resposta nova sai e a mensagem de lote fica retida até o "retomar"; só o recado do Jean passa (DEC-323, trava 104).';
DROP TRIGGER IF EXISTS fila_do_segurado ON ml.mensagens;
CREATE TRIGGER fila_do_segurado BEFORE INSERT OR UPDATE OF estado ON ml.mensagens FOR EACH ROW EXECUTE FUNCTION ml.fila_do_segurado();

-- Segurar a conversa (DEC-323, trava 104): pelo número interno do contato (o contato_id do "Ler estado" ou do "Ler
-- CRM"). Só protege. Devolve quantas mensagens ficaram retidas.
CREATE OR REPLACE FUNCTION ml.segurar_conversa(p_contato text)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos;
  n integer;
BEGIN
  IF COALESCE(btrim(p_contato), '') !~ '^[0-9]{1,18}$' THEN
    RETURN ml.recusar_comando('segurar_conversa', NULL, 'contato_invalido');
  END IF;
  -- Até 10 por hora: o Projeto não usa a leitura para segurar a lista inteira.
  IF (SELECT count(*) FROM ml.comandos c WHERE c.comando = 'segurar_conversa' AND c.feito
        AND c.quando > now() - interval '1 hour') >= 10 THEN
    RETURN ml.recusar_comando('segurar_conversa', NULL, 'limite_hora');
  END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = btrim(p_contato)::bigint FOR UPDATE;
  IF NOT FOUND OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL THEN
    RETURN ml.recusar_comando('segurar_conversa', NULL, 'nao_achei');
  END IF;
  UPDATE ml.contatos SET segurada_em = COALESCE(segurada_em, now()), responder_ao_soltar = NULL WHERE id = k.id;
  -- O que estava na fila fica retido, menos o recado do Jean e o que já está saindo neste instante.
  UPDATE ml.mensagens m SET estado = 'retida', motivo = 'segurada'
  WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.estado = 'na_fila'
    AND (m.enviando_em IS NULL OR m.enviando_em < now() - interval '5 minutes')
    AND NOT EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'recado');
  GET DIAGNOSTICS n = ROW_COUNT;
  PERFORM ml.anotar_comando('segurar_conversa', k.missao_id, true, NULL);
  RETURN jsonb_build_object('ok', true, 'contato_id', k.id, 'missao_id', k.missao_id, 'retidas', n,
    'ja_estava', k.segurada_em IS NOT NULL,
    'saindo_agora', (SELECT count(*) FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.estado = 'na_fila'
                       AND NOT EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'recado')),
    'para_soltar', 'retomar a missão ' || k.missao_id || ' com este contato escolhido, pelo comando de pausa (com a aprovação)');
END
$fn$;
COMMENT ON FUNCTION ml.segurar_conversa(text) IS 'O 18 (o Projeto, sem a aprovação do execute_workflow): segura a conversa de um contato na hora (segurada_em); o que estava na fila fica retido, menos o recado do Jean, e nada novo sai. Até 10 por hora, cada recusa anotada. Só protege (DEC-323, trava 104).';
REVOKE ALL ON FUNCTION ml.segurar_conversa(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.segurar_conversa(text) TO ml_leitura;

-- Soltar a conversa segurada (DEC-323): só pelo "retomar" do comando 12. Solta só os contatos dados; não mexe na
-- missão nem na pausa da Supervisora e da escalada.
CREATE OR REPLACE FUNCTION ml.soltar_conversas(p_missao bigint, p_escolhidos bigint[])
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_ids bigint[]; v_voltaram integer := 0; v_tiradas integer := 0; v_responder integer := 0; c bigint; v_entrada bigint;
BEGIN
  SELECT COALESCE(array_agg(x.id ORDER BY x.id), '{}') INTO v_ids
  FROM (SELECT k.id FROM ml.contatos k
        WHERE k.missao_id = p_missao AND k.segurada_em IS NOT NULL
          AND (COALESCE(cardinality(p_escolhidos), 0) = 0 OR k.id = ANY (p_escolhidos))
        FOR UPDATE) x;
  IF cardinality(v_ids) = 0 THEN RETURN jsonb_build_object('soltos', 0); END IF;
  UPDATE ml.contatos SET segurada_em = NULL WHERE id = ANY (v_ids);
  -- A resposta velha sai (a conversa pode ter andado); o que era de um lote volta para a fila, na ordem.
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'segurada_solta'
  WHERE contato_id = ANY (v_ids) AND estado = 'retida' AND motivo = 'segurada' AND lote_id IS NULL;
  GET DIAGNOSTICS v_tiradas = ROW_COUNT;
  UPDATE ml.mensagens SET estado = 'na_fila', motivo = NULL, tentou_em = NULL
  WHERE contato_id = ANY (v_ids) AND estado = 'retida' AND motivo = 'segurada' AND lote_id IS NOT NULL;
  GET DIAGNOSTICS v_voltaram = ROW_COUNT;
  -- A última mensagem do contato que ficou sem resposta volta ao 21 (pela ml.reler_quentes, no 22).
  FOREACH c IN ARRAY v_ids LOOP
    SELECT max(e.id) INTO v_entrada FROM ml.mensagens e WHERE e.contato_id = c AND e.direcao = 'entrada';
    IF v_entrada IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = c AND s.direcao = 'saida'
         AND s.id > v_entrada AND s.estado IN ('na_fila', 'enviada')) THEN
      UPDATE ml.contatos SET responder_ao_soltar = v_entrada WHERE id = c;
      v_responder := v_responder + 1;
    END IF;
  END LOOP;
  RETURN jsonb_build_object('soltos', cardinality(v_ids), 'voltaram', v_voltaram, 'tiradas', v_tiradas, 'vai_responder', v_responder);
END
$fn$;
COMMENT ON FUNCTION ml.soltar_conversas(bigint, bigint[]) IS 'Comando 12, no "retomar": solta a conversa segurada dos contatos dados (ou de todos os da missão); o lote volta para a fila, a resposta velha sai e a última mensagem sem resposta volta ao 21 (DEC-323).';
REVOKE ALL ON FUNCTION ml.soltar_conversas(bigint, bigint[]) FROM PUBLIC;

-- O comando 12 (a do 071), com o "retomar" que solta a conversa segurada (DEC-323), antes da recusa da missão da
-- empresa: com escolhidos, solta só eles e não retoma a missão pausada; sem escolhidos, numa missão em andamento ou da
-- empresa, solta todos os segurados dela. A missão pausada, sem escolhidos, retoma como sempre, e a conversa segurada
-- continua segurada (ainda_seguradas).
CREATE OR REPLACE FUNCTION ml.comando_pausar_missao(p_missao bigint, p_acao text, p_agradecer boolean, p_escolhidos bigint[], p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  r jsonb;
  s jsonb;
  n integer := 0;
  v_sem integer := 0;
  mi ml.missoes;
BEGIN
  SELECT * INTO mi FROM ml.missoes WHERE id = p_missao;
  IF p_acao = 'retomar' AND FOUND AND mi.estado <> 'encerrada'
     AND (COALESCE(cardinality(p_escolhidos), 0) > 0 OR mi.da_empresa OR mi.estado <> 'pausada')
     AND EXISTS (SELECT 1 FROM ml.contatos k WHERE k.missao_id = p_missao AND k.segurada_em IS NOT NULL
                   AND (COALESCE(cardinality(p_escolhidos), 0) = 0 OR k.id = ANY (p_escolhidos))) THEN
    s := ml.soltar_conversas(p_missao, p_escolhidos);
    PERFORM ml.anotar_comando('pausar_missao', p_missao, true, NULL);
    RETURN jsonb_build_object('ok', true, 'missao_id', p_missao, 'acao', 'retomar', 'na_fila', 0,
                              'missao_continua', mi.estado) || s;
  END IF;
  IF mi.da_empresa THEN
    RETURN ml.recusar_comando('pausar_missao', p_missao, 'missao_da_empresa');
  END IF;
  IF p_acao = 'encerrar' AND COALESCE(p_agradecer, false) AND COALESCE(trim(p_mensagem), '') = '' THEN
    RETURN ml.recusar_comando('pausar_missao', p_missao, 'sem_mensagem');
  END IF;
  IF p_acao = 'encerrar' AND COALESCE(p_agradecer, false) AND length(p_mensagem) > 4000 THEN
    RETURN ml.recusar_comando('pausar_missao', p_missao, 'mensagem_longa');
  END IF;
  IF p_acao = 'encerrar' THEN v_sem := ml.quantos_sem_receber(p_missao); END IF;
  r := ml.encerrar_missao(p_missao, p_acao, p_agradecer, p_escolhidos);
  IF (r->>'ok')::boolean AND jsonb_typeof(r->'lote_agradecimento') = 'number' THEN
    n := ml.enfileirar_lote((r->>'lote_agradecimento')::bigint, p_mensagem,
                            ARRAY(SELECT jsonb_array_elements_text(r->'agradecer_a')::bigint));
  END IF;
  IF (r->>'ok')::boolean AND p_acao = 'encerrar' THEN
    UPDATE ml.missoes SET sem_receber_avisado_em = now(), sem_receber_no_fim = v_sem WHERE id = p_missao;
    r := r || jsonb_build_object('sem_receber', v_sem);
  END IF;
  IF (r->>'ok')::boolean AND p_acao = 'retomar' THEN
    r := r || jsonb_build_object('ainda_seguradas', (SELECT count(*) FROM ml.contatos k WHERE k.missao_id = p_missao AND k.segurada_em IS NOT NULL));
  END IF;
  RETURN r || jsonb_build_object('na_fila', n);
END
$fn$;
COMMENT ON FUNCTION ml.comando_pausar_missao(bigint, text, boolean, bigint[], text) IS 'Workflow 12: a ml.encerrar_missao com o agradecimento na fila (DEC-080); no encerrar, quantos ficaram sem a primeira mensagem (sem_receber, DEC-195); o retomar solta a conversa segurada (com escolhidos, só eles, sem retomar a missão; também na missão da empresa, DEC-323). Fora isso, a missão da empresa só muda pelo 74 (missao_da_empresa, DEC-242).';
REVOKE ALL ON FUNCTION ml.comando_pausar_missao(bigint, text, boolean, bigint[], text) FROM PUBLIC;

-- O lead quente (DEC-324): o estado (interessado, lead, quer fechar), a última mensagem dele nas 2 últimas horas que
-- diz que quer testar, pede o link ou aceita, ou a resposta dele a um recado do Jean nas últimas 48 horas.
CREATE OR REPLACE FUNCTION ml.lead_quente(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = p_contato AND k.estado IN ('interessado', 'lead', 'quer_fechar'))
      OR EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = p_contato AND e.direcao = 'entrada'
                   AND e.criada_em > now() - interval '2 hours'
                   AND ml.simplificar(COALESCE(e.texto, '')) ~ ('(quero|queria|vamos|bora|topo|aceito|gostaria de) ?(sim|testar|experimentar|contratar|fechar|assinar|comecar|o teste|o link|a demonstracao)'
                     || '|(manda|mande|me passa|me envia|envia|pode mandar)( o| me)? link|faz sentido|tenho interesse|vamos fechar|fechado|^aceito|que otimo|perfeito'))
      OR EXISTS (SELECT 1 FROM ml.mensagens s JOIN ml.lotes l ON l.id = s.lote_id
                 WHERE s.contato_id = p_contato AND s.direcao = 'saida' AND s.estado = 'enviada' AND l.tipo = 'recado'
                   AND s.enviada_em > now() - interval '48 hours'
                   AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = p_contato AND e.direcao = 'entrada' AND e.criada_em > s.enviada_em));
$fn$;
COMMENT ON FUNCTION ml.lead_quente(bigint) IS 'O lead quente: o estado, a frase de quem quer testar, pede o link, aceita, diz "perfeito" ou "fechado" (2 horas), ou a resposta a um recado do Jean (48 horas) (DEC-324, trava 105).';
REVOKE ALL ON FUNCTION ml.lead_quente(bigint) FROM PUBLIC;

-- Na "Gravar a resposta" do 21: a resposta que acabou de entrar na fila, ao lead quente, espera pelo menos 3 minutos e
-- fica marcada para reler, com a mensagem que ela responde (p_entrada; sem ela, a última do contato até agora)
-- (DEC-324). Devolve quantas mensagens esperam.
CREATE OR REPLACE FUNCTION ml.esperar_o_lead_quente(p_contato bigint, p_entrada text)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer := 0; v_desde bigint;
BEGIN
  IF NOT ml.lead_quente(p_contato) THEN RETURN 0; END IF;
  v_desde := CASE WHEN COALESCE(btrim(p_entrada), '') ~ '^[0-9]{1,18}$' THEN btrim(p_entrada)::bigint END;
  IF v_desde IS NULL OR NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.id = v_desde AND e.contato_id = p_contato AND e.direcao = 'entrada') THEN
    SELECT max(e.id) INTO v_desde FROM ml.mensagens e WHERE e.contato_id = p_contato AND e.direcao = 'entrada';
  END IF;
  UPDATE ml.mensagens SET reler = true, reler_desde = COALESCE(v_desde, 0),
         sai_depois_de = GREATEST(COALESCE(sai_depois_de, now()), now() + interval '3 minutes')
  WHERE contato_id = p_contato AND direcao = 'saida' AND estado = 'na_fila' AND lote_id IS NULL AND tipo = 'texto'
    AND enviando_em IS NULL AND criada_em >= now() - interval '1 minute' AND COALESCE(iniciativa, '') = '' AND NOT retorno;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.esperar_o_lead_quente(bigint, text) IS 'Workflow 21: a resposta ao lead quente espera 3 minutos e é relida antes de sair, comparando com a mensagem que ela responde (DEC-324, trava 105).';
REVOKE ALL ON FUNCTION ml.esperar_o_lead_quente(bigint, text) FROM PUBLIC;

-- No 22, antes da fila (a "Pegar a fila"):
--   1. a conversa solta pelo "retomar" (responder_ao_soltar): a última mensagem do contato volta ao 21;
--   2. a resposta ao lead quente que já pode sair é relida. Se, depois da mensagem que ela responde (reler_desde),
--      chegou mensagem do contato, ou saiu (ou está saindo) um recado do Jean que o pedido ainda não tinha (relido_ate),
--      ela e as partes saem da fila (conversa_andou) e o 21 escreve de novo (reescrever, com a última mensagem do
--      contato); senão, segue para a fila como sempre.
CREATE OR REPLACE FUNCTION ml.reler_quentes()
RETURNS TABLE (mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint,
               entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE m ml.mensagens; k ml.contatos; v_andou boolean; v_entrada bigint;
BEGIN
  FOR k IN SELECT * FROM ml.contatos x WHERE x.responder_ao_soltar IS NOT NULL AND x.segurada_em IS NULL
             ORDER BY x.id LIMIT 20 FOR UPDATE SKIP LOCKED LOOP
    UPDATE ml.contatos SET responder_ao_soltar = NULL, relido_ate = (SELECT max(y.id) FROM ml.mensagens y WHERE y.contato_id = k.id)
    WHERE id = k.id;
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida'
                     AND s.id > k.responder_ao_soltar AND s.estado IN ('na_fila', 'enviada')) THEN
      RETURN QUERY SELECT k.responder_ao_soltar, 'reescrever'::text, NULL::text, NULL::text, 'conversa_solta'::text,
        k.missao_id, k.id, k.responder_ao_soltar;
    END IF;
  END LOOP;
  FOR m IN SELECT * FROM ml.mensagens x WHERE x.reler AND x.estado = 'na_fila' AND x.direcao = 'saida' AND x.parte_de IS NULL
             AND (x.sai_depois_de IS NULL OR x.sai_depois_de <= now()) ORDER BY x.id LIMIT 20 FOR UPDATE SKIP LOCKED LOOP
    IF m.lote_id IS NOT NULL THEN
      UPDATE ml.mensagens SET reler = false WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
      CONTINUE;
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    SELECT max(e.id) INTO v_entrada FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada';
    v_andou := EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                         AND e.id > COALESCE(m.reler_desde, m.id))
            OR EXISTS (SELECT 1 FROM ml.mensagens s JOIN ml.lotes l ON l.id = s.lote_id
                       WHERE s.contato_id = m.contato_id AND s.direcao = 'saida' AND l.tipo = 'recado' AND l.liberado
                         AND s.id > GREATEST(COALESCE(m.reler_desde, m.id), COALESCE(k.relido_ate, 0))
                         AND s.estado IN ('na_fila', 'enviada'));
    IF v_andou THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'conversa_andou', reler = false
      WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
      -- O recado até aqui já vai estar no pedido novo: não conta de novo (senão, o 21 reescreveria sem fim).
      UPDATE ml.contatos SET relido_ate = (SELECT max(y.id) FROM ml.mensagens y WHERE y.contato_id = m.contato_id)
      WHERE id = m.contato_id;
      IF v_entrada IS NOT NULL THEN
        RETURN QUERY SELECT m.id, 'reescrever'::text, NULL::text, NULL::text, 'conversa_andou'::text,
          k.missao_id, m.contato_id, v_entrada;
      END IF;
    ELSE
      UPDATE ml.mensagens SET reler = false WHERE (id = m.id OR parte_de = m.id) AND estado = 'na_fila';
    END IF;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.reler_quentes() IS 'Workflow 22: a conversa solta pelo "retomar" volta ao 21 (DEC-323); a resposta ao lead quente é relida antes de sair, comparando com a mensagem que ela responde; se a conversa andou (mensagem nova do contato, recado do Jean), sai da fila e volta ao 21 (DEC-324, trava 105).';
REVOKE ALL ON FUNCTION ml.reler_quentes() FROM PUBLIC;

-- A ml.fila_para_enviar do 113, igual, menos duas coisas: a resposta ao lead quente que ainda vai ser relida (reler)
-- não sai por aqui (DEC-324), e nada sai ao contato segurado, menos o recado do Jean (DEC-323).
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
             -- A resposta ao lead quente que ainda vai ser relida não sai por aqui (DEC-324): a ml.reler_quentes, que
             -- roda antes, solta ou tira; e nada sai ao contato segurado, menos o recado do Jean (DEC-323).
             AND NOT x.reler
             AND (kk.segurada_em IS NULL OR ll.tipo = 'recado')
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
    -- A mensagem por iniciativa dela (a pedida, a cobrança, a vez da retomada) não é resposta (DEC-277): a de mais de 24
    -- horas só sai da fila, com as partes dela, e o 21 não é chamado. A mais nova sai como antes, também depois de uma
    -- pausa, porque não responde a nada.
    -- A resposta ao chat do site (DEC-284) também: passadas 24 horas da pergunta, ela só sai da fila (chamada_velha).
    IF (m.iniciativa IS NOT NULL AND m.criada_em < now() - interval '24 hours')
       OR (m.chamada_em IS NOT NULL AND m.chamada_em < now() - interval '24 hours') THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = CASE WHEN m.iniciativa IS NOT NULL THEN 'iniciativa_velha' ELSE 'chamada_velha' END
      WHERE (id = m.id OR parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de) AND estado = 'na_fila';
      UPDATE ml.mensagens_pedidas SET estado = 'parada', motivo = 'prazo', acabou_em = now()
      WHERE mensagem_id = COALESCE(m.parte_de, m.id) AND estado = 'na_fila';
      -- O Jean é avisado quando é a cobrança (o caso já fechou) ou a parte cuja primeira já saiu (meia mensagem).
      IF m.iniciativa = 'cobranca'
         OR (m.parte_de IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada')) THEN
        RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text,
          (CASE WHEN m.iniciativa IS NOT NULL THEN 'iniciativa_velha' ELSE 'chamada_velha' END)::text, k.missao_id, k.id, NULL::bigint;
      END IF;
      CONTINUE;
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
      IF m.lote_id IS NULL AND m.tipo = 'texto' AND m.iniciativa IS NULL AND m.criada_em < v_velha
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
            AND criada_em < v_retomada AND COALESCE(iniciativa, '') NOT IN ('pedida', 'cobranca')
            AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de AND p.estado = 'enviada');
          CONTINUE;
        END IF;
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha' WHERE id = m.id;
        -- As outras respostas velhas do mesmo contato saem junto: uma só volta ao 21 (DEC-145).
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
        WHERE contato_id = m.contato_id AND estado = 'na_fila' AND lote_id IS NULL AND tipo = 'texto' AND id <> m.id
          AND criada_em < v_velha AND NOT retorno AND iniciativa IS NULL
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
      SELECT x.texto, x.estado, x.motivo INTO m.texto, m.estado, m.motivo FROM ml.mensagens x WHERE x.id = m.id;
      -- A primeira mensagem que ainda se apresentaria duas vezes fica retida (DEC-314, trava 96): não sai.
      IF m.estado = 'retida' THEN
        RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, m.motivo, k.missao_id, k.id, NULL::bigint;
        CONTINUE;
      END IF;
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

COMMENT ON FUNCTION ml.fila_para_enviar(integer, text[]) IS 'Workflow 22: o que sai agora (sem a resposta ao lead quente que ainda vai ser relida, DEC-324, e sem nada ao contato segurado, menos o recado do Jean, DEC-323), com as conferências; a parte 2 em diante só depois da anterior e de um intervalo de pessoa, e a mensagem de lote em balões, um por linha, com a resposta a quem escreveu no meio depois do último (DEC-271); o intervalo do ritmo conferido a cada minuto e a janela que acaba com aberturas na fila avisam o Jean (abertura_adiada, DEC-229); a missão que acabou com alguém sem a primeira mensagem avisa o Jean (sem_receber); a resposta velha volta ao 21 uma vez por contato, e o lembrete espera a janela até 7 dias (DEC-145, DEC-176, DEC-195); a resposta da IA espera o tempo de pessoa (DEC-173). O retorno velho só sai da fila (DEC-182). A mensagem por iniciativa dela, velha, só sai da fila, sem reescrever (DEC-277); a resposta ao chat do site também, 24 horas depois da pergunta (DEC-284).';
REVOKE ALL ON FUNCTION ml.fila_para_enviar(integer, text[]) FROM PUBLIC;
