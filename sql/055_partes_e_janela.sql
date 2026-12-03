-- 055_partes_e_janela.sql — Duas mensagens seguidas só com um intervalo de pessoa, a abertura em duas e quem ficou sem
-- a primeira mensagem.
--
-- Quem usa: o 22 (enviar) e o 12 (encerrar a missão).
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS e CREATE OR REPLACE.
-- O que é: as correções da prospecção dos dentistas de Blumenau, a missão 5 (DEC-195).
--   - Duas mensagens seguidas (as partes de uma resposta, DEC-127) saíam com 6 segundos entre elas. Agora a parte 2 ou 3
--     espera a anterior sair e um intervalo de pessoa, o tempo de escrevê-la (ml.intervalo_entre_partes,
--     ml.parte_pode_sair); a parte que continua uma mensagem não espera de novo a janela nem o ritmo, e não conta no
--     ritmo (ml.continua_parte; cópias da ml.liberar_envio do 052 e da ml.ritmo_segura do 011).
--   - A abertura da prospecção com uma quebra de linha sai em duas mensagens: a apresentação e, depois do intervalo, a
--     pergunta (ml.separar_abertura). Se a pessoa responder à primeira antes, a segunda não sai.
--   - O que não sai na janela fica na fila e sai no começo da próxima (já era assim; o teste 61 confere). Se a missão
--     acabar (encerrada, ou parada pelo ritmo) com alguém sem a primeira mensagem, o Jean é avisado, uma vez por missão
--     (ml.avisar_sem_receber, missoes.sem_receber_avisado_em; o 22 manda o "sem_receber" ao 30); no encerrar, a resposta
--     do 12 diz quantos (ml.comando_pausar_missao, cópia da do 004, e ml.quantos_sem_receber).
--   - A ml.fila_para_enviar do 052 com tudo isso.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.missoes ADD COLUMN IF NOT EXISTS sem_receber_avisado_em timestamptz;
ALTER TABLE ml.missoes ADD COLUMN IF NOT EXISTS sem_receber_no_fim integer;
COMMENT ON COLUMN ml.missoes.sem_receber_no_fim IS 'No encerrar, quantos ficaram sem a primeira mensagem (DEC-195); o 17 diz ao Jean na resposta.';
COMMENT ON COLUMN ml.missoes.sem_receber_avisado_em IS 'Quando o Jean foi avisado de que a missão acabou com alguém sem a primeira mensagem (DEC-195); uma vez por missão, de novo depois de uma retomada.';

-- O intervalo de pessoa entre duas mensagens seguidas: o tempo de escrever a próxima (1 segundo a cada 5 letras, de 6
-- a 30) mais de 4 a 14 segundos, variando pela mensagem. O 22 roda a cada minuto, então, na prática, a próxima sai de
-- uns 20 segundos a pouco mais de um minuto depois, com o "digitando..." antes.
CREATE OR REPLACE FUNCTION ml.intervalo_entre_partes(p_texto text, p_id bigint)
RETURNS interval
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT make_interval(secs => LEAST(GREATEST(length(btrim(COALESCE(p_texto, ''))) / 5, 6), 30) + 4 + (COALESCE(p_id, 0) % 11));
$fn$;
COMMENT ON FUNCTION ml.intervalo_entre_partes(text, bigint) IS 'O intervalo de pessoa antes da parte seguinte: o tempo de escrevê-la (1 s a cada 5 letras, de 6 a 30 s) mais 4 a 14 s (DEC-195).';
REVOKE ALL ON FUNCTION ml.intervalo_entre_partes(text, bigint) FROM PUBLIC;

-- A parte 2 ou 3 continua uma mensagem cuja primeira já saiu.
CREATE OR REPLACE FUNCTION ml.continua_parte(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.mensagens p ON p.id = m.parte_de
                 WHERE m.id = p_mensagem AND p.estado = 'enviada');
$fn$;
COMMENT ON FUNCTION ml.continua_parte(bigint) IS 'A mensagem é a parte 2 ou 3 de uma cuja primeira já saiu: não espera de novo a janela nem o ritmo (DEC-195).';
REVOKE ALL ON FUNCTION ml.continua_parte(bigint) FROM PUBLIC;

-- A parte 2 ou 3 pode sair agora? NULL: pode. 'esperar': a anterior ainda não saiu, ou o intervalo de pessoa não passou.
-- Outro texto: não sai mais, e é o motivo de a tirar da fila (a anterior não vai sair; na abertura, a pessoa já
-- respondeu à primeira, ou a primeira saiu há mais de 2 horas; o mesmo no retorno).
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
  IF m.lote_id IS NOT NULL OR m.retorno THEN
    IF EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.criada_em >= a.enviada_em) THEN
      RETURN 'respondeu_a_primeira';
    END IF;
    IF a.enviada_em < now() - interval '2 hours' THEN RETURN 'parte_velha'; END IF;
  END IF;
  IF a.enviada_em > now() - ml.intervalo_entre_partes(m.texto, m.id) THEN RETURN 'esperar'; END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.parte_pode_sair(bigint) IS 'Workflow 22: a parte 2 ou 3 só sai depois da anterior e de um intervalo de pessoa; na iniciativa dela (a abertura, o lote, o retorno), não sai se a pessoa já respondeu à primeira ou se ela saiu há mais de 2 horas (DEC-195).';
REVOKE ALL ON FUNCTION ml.parte_pode_sair(bigint) FROM PUBLIC;

-- A abertura da prospecção em duas (DEC-195): a mensagem a frio do primeiro lote ou da rodada nova, com uma quebra de
-- linha, vira a apresentação (esta) e a pergunta (a parte 2, na fila). Só uma vez, só antes de sair, e só a quem ainda
-- não escreveu. Sem a quebra de linha, sai num balão só, como o Jean escreveu.
CREATE OR REPLACE FUNCTION ml.separar_abertura(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; v_um text; v_dois text;
BEGIN
  SELECT x.* INTO m FROM ml.mensagens x
    JOIN ml.lotes l ON l.id = x.lote_id
    JOIN ml.contatos k ON k.id = x.contato_id
    JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE x.id = p_mensagem AND x.estado = 'na_fila' AND x.direcao = 'saida' AND x.parte_de IS NULL AND NOT x.retorno
    AND l.tipo IN ('primeiro', 'retomada') AND mi.papel = 'prospeccao';
  IF NOT FOUND OR m.texto !~ '\S[ \t]*\n\s*\S' THEN RETURN false; END IF;
  IF EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id)
     OR EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada') THEN
    RETURN false;
  END IF;
  v_um := btrim(substring(m.texto FROM '^[^\n]*'), E' \t\r');
  v_dois := btrim(substring(m.texto FROM position(E'\n' IN m.texto) + 1), E' \t\r\n');
  IF v_um = '' OR v_dois = '' THEN RETURN false; END IF;
  UPDATE ml.mensagens SET texto = v_um WHERE id = m.id;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, parte_de)
  VALUES (m.contato_id, m.numero_hmac, m.lote_id, 'saida', v_dois, m.tipo, 'na_fila', m.id);
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.separar_abertura(bigint) IS 'Workflow 22: a abertura da prospecção com uma quebra de linha sai em duas, a apresentação e a pergunta, com um intervalo de pessoa entre elas (DEC-195).';
REVOKE ALL ON FUNCTION ml.separar_abertura(bigint) FROM PUBLIC;

-- Quantos da missão ainda não receberam nada e têm a abertura na fila (ou tirada dela pelo encerrar).
CREATE OR REPLACE FUNCTION ml.quantos_sem_receber(p_missao bigint)
RETURNS integer
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT count(DISTINCT k.id)::int FROM ml.contatos k
    JOIN ml.mensagens x ON x.contato_id = k.id
    JOIN ml.lotes l ON l.id = x.lote_id
  WHERE k.missao_id = p_missao AND l.tipo IN ('primeiro', 'retomada') AND x.parte_de IS NULL AND x.direcao = 'saida'
    AND (x.estado = 'na_fila' OR (x.estado = 'descartada' AND x.motivo = 'missao_encerrada'))
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = k.id AND y.direcao = 'saida' AND y.estado = 'enviada')
    -- Quem nunca receberia (pediu para sair, está na lista dos que ela não responde) não conta.
    AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
    AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac);
$fn$;
COMMENT ON FUNCTION ml.quantos_sem_receber(bigint) IS 'Quantos da missão ficaram sem a primeira mensagem: a abertura na fila, ou tirada dela pelo encerrar (DEC-195).';
REVOKE ALL ON FUNCTION ml.quantos_sem_receber(bigint) FROM PUBLIC;

-- A missão acabou (encerrada, ou parada pelo ritmo: a data de parar ou os leads de parar) com a abertura de alguém
-- ainda na fila: quantos ficaram sem a primeira mensagem, para o aviso ao Jean. Uma vez por missão (de novo depois de
-- uma retomada); 0 quando não é o caso ou já avisou.
CREATE OR REPLACE FUNCTION ml.avisar_sem_receber(p_mensagem bigint)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; v_mis bigint;
BEGIN
  SELECT x.* INTO m FROM ml.mensagens x JOIN ml.lotes l ON l.id = x.lote_id
  WHERE x.id = p_mensagem AND x.direcao = 'saida' AND x.parte_de IS NULL AND NOT x.retorno AND l.tipo IN ('primeiro', 'retomada');
  IF NOT FOUND THEN RETURN 0; END IF;
  IF EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = m.contato_id AND y.direcao = 'saida' AND y.estado = 'enviada') THEN
    RETURN 0;
  END IF;
  UPDATE ml.missoes mi SET sem_receber_avisado_em = now()
  FROM ml.contatos k
  WHERE k.id = m.contato_id AND mi.id = k.missao_id
    AND (mi.sem_receber_avisado_em IS NULL OR mi.sem_receber_avisado_em < COALESCE(mi.retomada_em, '-infinity'))
  RETURNING mi.id INTO v_mis;
  IF v_mis IS NULL THEN RETURN 0; END IF;
  RETURN ml.quantos_sem_receber(v_mis);
END
$fn$;
COMMENT ON FUNCTION ml.avisar_sem_receber(bigint) IS 'Workflow 22: a missão acabou com alguém sem a primeira mensagem; devolve quantos, uma vez por missão (de novo depois de uma retomada), para o aviso "sem_receber" (DEC-195).';
REVOKE ALL ON FUNCTION ml.avisar_sem_receber(bigint) FROM PUBLIC;

-- O encerrar (o 12) tira da fila as aberturas que não saíram: a resposta diz quantos ficaram sem a primeira mensagem,
-- e o Jean fica sabendo na hora, pelo WhatsApp ou pelo Projeto (DEC-195). A mesma ml.comando_pausar_missao do 004.
CREATE OR REPLACE FUNCTION ml.comando_pausar_missao(p_missao bigint, p_acao text, p_agradecer boolean, p_escolhidos bigint[], p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  r jsonb;
  n integer := 0;
  v_sem integer := 0;
BEGIN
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
  RETURN r || jsonb_build_object('na_fila', n);
END
$fn$;
COMMENT ON FUNCTION ml.comando_pausar_missao(bigint, text, boolean, bigint[], text) IS 'Workflow 12: a ml.encerrar_missao com o agradecimento na fila (DEC-080); no encerrar, quantos ficaram sem a primeira mensagem (sem_receber, DEC-195).';
REVOKE ALL ON FUNCTION ml.comando_pausar_missao(bigint, text, boolean, bigint[], text) FROM PUBLIC;

-- O resultado do comando (a mesma do 006) leva, no encerrar, quantos ficaram sem a primeira mensagem (DEC-195).
CREATE OR REPLACE FUNCTION ml.resultado_do_comando(p_depois bigint, p_comando text)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT jsonb_build_object('comando', c.comando, 'missao_id', c.missao_id, 'feito', c.feito,
                     'motivo', c.motivo, 'recusas', c.recusas,
                     'sem_receber', CASE WHEN c.comando = 'pausar_missao' AND c.feito
                                         THEN (SELECT mi.sem_receber_no_fim FROM ml.missoes mi WHERE mi.id = c.missao_id AND mi.estado = 'encerrada') END)
                   FROM ml.comandos c WHERE c.id > COALESCE(p_depois, 0) AND c.comando = p_comando ORDER BY c.id DESC LIMIT 1),
                  jsonb_build_object('feito', NULL));
$fn$;
COMMENT ON FUNCTION ml.resultado_do_comando(bigint, text) IS 'Workflow 17: o resultado do comando que a ordem rodou (do tipo esperado, depois do ponto); sem ele, feito vazio; no encerrar, sem_receber (DEC-081, DEC-085, DEC-195).';
REVOKE ALL ON FUNCTION ml.resultado_do_comando(bigint, text) FROM PUBLIC;

-- A ml.liberar_envio do 052, a ml.ritmo_segura do 011 e a ml.fila_para_enviar do 052, com as partes (DEC-195).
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
  -- A parte 2 ou 3 de uma mensagem cuja primeira já saiu (a abertura em duas, a resposta separada) continua o que
  -- começou: não espera de novo a janela nem o ritmo (DEC-195).
  IF NOT ml.sai_na_hora(m.id) AND NOT ml.continua_parte(m.id)
     AND (NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now())) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'fora_do_horario');                                       -- trava 2
  END IF;
  -- O ritmo da prospecção, o que o Jean mandou no briefing (trava 30, DEC-101): só a iniciativa dela.
  IF mi.papel = 'prospeccao' AND NOT ml.sai_na_hora(m.id) AND NOT ml.continua_parte(m.id) THEN
    v_descartar := ml.ritmo_segura(mi.id);
    -- O retorno (DEC-182) segue o ritmo (o por dia e o intervalo), mas o "parar em" do ritmo só para as aberturas: o
    -- acompanhamento de quem se interessou precisa chegar a um fim (DEC-184).
    IF v_descartar = 'ritmo_parou' AND m.retorno THEN v_descartar := NULL; END IF;
    IF v_descartar IS NOT NULL THEN RETURN jsonb_build_object('liberar', false, 'motivo', v_descartar); END IF;
  END IF;
  RETURN jsonb_build_object('liberar', true, 'motivo', NULL);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.ritmo_segura(p_missao bigint)
RETURNS text
LANGUAGE plpgsql VOLATILE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  mi     ml.missoes;
  rt     jsonb;
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  -- Duas rodadas do 22 ao mesmo tempo (o minuto e o "Enviar agora") não furam o ritmo: a segunda não pega a vez da
  -- missão que a primeira está olhando, e a mensagem espera a rodada seguinte (sem esperar o lock, para não travar).
  IF NOT pg_try_advisory_xact_lock(hashtext('ml.ritmo'), hashtext(p_missao::text)) THEN RETURN 'intervalo'; END IF;
  SELECT * INTO mi FROM ml.missoes WHERE id = p_missao;
  rt := mi.ritmo_prospeccao;
  IF rt IS NULL OR jsonb_typeof(rt) <> 'object' THEN RETURN NULL; END IF;
  IF rt ? 'parar_em' AND (rt->>'parar_em')::date < v_hoje THEN RETURN 'ritmo_parou'; END IF;
  IF rt ? 'parar_com_leads' AND (SELECT count(*) FROM ml.contatos k WHERE k.missao_id = p_missao AND k.estado = 'lead')
       >= (rt->>'parar_com_leads')::int THEN RETURN 'ritmo_parou'; END IF;
  IF rt ? 'por_dia' AND (SELECT count(*) FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
                         WHERE k.missao_id = p_missao AND m.direcao = 'saida' AND NOT ml.sai_na_hora(m.id) AND m.parte_de IS NULL
                           AND ((m.estado = 'enviada' AND (m.enviada_em AT TIME ZONE 'America/Sao_Paulo')::date = v_hoje)
                                OR (m.estado = 'na_fila' AND m.enviando_em > now() - interval '2 minutes')))
       >= (rt->>'por_dia')::int THEN RETURN 'limite_do_dia'; END IF;
  IF COALESCE((rt->>'intervalo_min')::int, 0) > 0
     AND EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
                 WHERE k.missao_id = p_missao AND m.direcao = 'saida' AND NOT ml.sai_na_hora(m.id) AND m.parte_de IS NULL
                   AND ((m.estado = 'enviada' AND m.enviada_em > now() - make_interval(mins => (rt->>'intervalo_min')::int))
                        OR (m.estado = 'na_fila' AND m.enviando_em > now() - interval '2 minutes'))) THEN
    RETURN 'intervalo';
  END IF;
  RETURN NULL;
END
$fn$;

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
           -- A parte 2 ou 3 cuja primeira já saiu vem na frente (DEC-195): ela continua uma conversa e não pode ficar
           -- atrás das aberturas que esperam o ritmo.
           ORDER BY (x.parte_de IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = x.parte_de AND p.estado = 'enviada')) DESC, (x.tentou_em IS NULL) DESC, x.criada_em, x.id LIMIT GREATEST(p_limite, 1) * 10
           FOR UPDATE OF x SKIP LOCKED LOOP
    EXIT WHEN n >= p_limite;
    -- Uma mensagem a frio por prospecção em cada rodada: o intervalo do ritmo vale entre elas (trava 30).
    -- A parte que continua uma mensagem não é uma a frio nova: não ocupa a vez da missão nem espera por ela.
    CONTINUE WHEN m.contato_id IS NOT NULL AND m.parte_de IS NULL AND NOT ml.sai_na_hora(m.id)
      AND (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id) = ANY (v_frio);
    r := ml.liberar_envio(m.id);
    IF NOT (r->>'liberar')::boolean THEN
      UPDATE ml.mensagens SET tentou_em = now() WHERE id = m.id AND estado = 'na_fila';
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
    -- A abertura da prospecção em duas mensagens (DEC-195): com uma quebra de linha, a apresentação sai agora e a
    -- pergunta fica na fila, como a parte 2, para sair depois de um intervalo de pessoa.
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
COMMENT ON FUNCTION ml.liberar_envio(bigint) IS 'As travas na hora de enviar: o parar tudo, o número, o bloqueio, a lista do não responder, o lote, a missão, a janela e o horário (menos para a resposta, a ordem do Jean e a parte que continua uma mensagem) e o ritmo da prospecção (o retorno também, menos o parar em) (DEC-093, DEC-097, DEC-101, DEC-178, DEC-182, DEC-195).';
COMMENT ON FUNCTION ml.ritmo_segura(bigint) IS 'Workflow 22: o que o ritmo da prospecção segura agora (limite_do_dia, intervalo, ritmo_parou), ou NULL; a parte 2 de uma mensagem não conta (trava 30, DEC-101, DEC-195).';
COMMENT ON FUNCTION ml.fila_para_enviar(integer, text[]) IS 'Workflow 22: o que sai agora, com as conferências; a parte 2 ou 3 só depois da anterior e de um intervalo de pessoa, e a abertura da prospecção em duas; a missão que acabou com alguém sem a primeira mensagem avisa o Jean (sem_receber); a resposta velha volta ao 21 uma vez por contato, e o lembrete espera a janela até 7 dias (DEC-145, DEC-176, DEC-195); a resposta da IA espera o tempo de pessoa (DEC-173). O retorno velho só sai da fila (DEC-182).';
REVOKE ALL ON FUNCTION ml.liberar_envio(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.ritmo_segura(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.fila_para_enviar(integer, text[]) FROM PUBLIC;
