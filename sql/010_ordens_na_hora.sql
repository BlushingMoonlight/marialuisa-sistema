-- 010_ordens_na_hora.sql — O que o Jean manda é cumprido na hora: o "pode" sem código, a ordem que não repete, a fila
-- que manda uma de cada vez, os sinais que ela não usa e o acerto da missão 1.
--
-- O que é: as correções do Jean de 02/12/2026, depois de usar o WhatsApp dela (DEC-097 a DEC-099); a lista abaixo.
-- Quem usa: o 22 (ml.fila_para_enviar, ml.liberar_envio, ml.limpar_sinais, ml.antes_de_mandar), o 17
--   (ml.descartar_pendentes, ml.criar_ordem_pendente, ml.confirmar_ultima_ordem, ml.envios_da_ordem) e o 10 (ml.comando_criar_missao).
-- Pode rodar de novo: sim. Tudo é CREATE OR REPLACE; o acerto da missão 1 só roda enquanto há o que acertar.
-- O que muda:
--   (1) A ordem do Jean sai na hora, sem janela: o recado e o agradecimento saem como a resposta a quem escreveu; a
--       janela fica só para a iniciativa dela (a primeira mensagem de uma missão nova, a rodada nova, o lembrete). O
--       recado nasce liberado, porque o Jean já o confirmou, e sai também com a missão pausada ou com o parecer pronto.
--   (2) O "pode" sem código: a ordem pendente é uma só, por 15 minutos, e o "pode" confirma a última
--       (ml.confirmar_ultima_ordem); outra mensagem do Jean descarta a que esperava. A mensagem que repete uma dos
--       últimos 30 minutos aos mesmos contatos não sai de novo (ml.mensagem_repetida).
--   (3) A fila manda da mais velha para a mais nova, e o 22, uma de cada vez: duas mensagens do mesmo contato saem na
--       mesma rodada, na ordem; a que vem depois de uma que falhou espera (ml.antes_de_mandar).
--   (4) Sem dois-pontos, travessão, meia-risca, aspas angulares e reticências no que ela manda (ml.limpar_sinais).
--   (5) O que o 17 conta ao Jean depois da ordem: quantas mensagens da ordem saíram (ml.envios_da_ordem).
--   (6) A missão 1: o recado repetido sai da fila, a rodada nova de 02/12/2026 conta como recado, e os dois saem na
--       hora, um depois do outro.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. Os sinais que ela não usa (DEC-098)
-- ---------------------------------------------------------------------------------------------------------------
-- Travessão e meia-risca viram vírgula (entre dois números, hífen: 10-15 dias); aspas angulares, aspas comuns;
-- reticências, ponto; dois-pontos, vírgula, menos numa hora (08:00) e no começo de um endereço (https://). Os espaços e
-- as vírgulas que sobram no fim de uma linha saem.
CREATE OR REPLACE FUNCTION ml.limpar_sinais(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_texto IS NULL THEN NULL ELSE
    regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(
      p_texto,
      '([0-9])[ \t]*[\u2014\u2013][ \t]*([0-9])', '\1-\2', 'g'),
      '[ \t]*[\u2014\u2013][ \t]*', ', ', 'g'),
      '[\u00ab\u00bb]', '"', 'g'),
      '[ \t]*(\u2026|\.{3,})', '.', 'g'),
      '[ \t]*(?<![0-9]):(?!//)[ \t]*|[ \t]*:(?![0-9]|//)[ \t]*', ', ', 'g'),
      ',[ \t]*([,.!?])', '\1', 'g'),
      '^[ \t,]+', '', 'g'),
      '[ \t,]+$', '', 'g'),
      '[ \t,]+\n', E'\n', 'g'),
      '[ \t]{2,}', ' ', 'g')
  END;
$fn$;
COMMENT ON FUNCTION ml.limpar_sinais(text) IS 'Tira dois-pontos (menos na hora e no endereço), travessão, meia-risca, aspas angulares e reticências do texto que ela manda (DEC-098).';

-- ---------------------------------------------------------------------------------------------------------------
-- 2. A ordem do Jean sai na hora (DEC-097)
-- ---------------------------------------------------------------------------------------------------------------
-- Sai na hora, sem a janela: a resposta a quem escreveu (DEC-093) e a ordem do Jean, o recado e o agradecimento. A
-- janela fica para a iniciativa dela: a primeira mensagem de uma missão nova, a rodada nova e o lembrete.
CREATE OR REPLACE FUNCTION ml.sai_na_hora(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.e_resposta(p_mensagem)
      OR EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id
                 WHERE m.id = p_mensagem AND l.tipo IN ('recado', 'agradecimento'));
$fn$;
COMMENT ON FUNCTION ml.sai_na_hora(bigint) IS 'A mensagem sai sem esperar a janela: a resposta a quem escreveu e a ordem do Jean, o recado e o agradecimento (DEC-093, DEC-097).';

-- A mesma ml.liberar_envio do 009, com a ml.sai_na_hora no lugar da ml.e_resposta.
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
    ELSIF mi.estado = 'encerrada' AND COALESCE(l.tipo, '') <> 'agradecimento' THEN v_descartar := 'missao_encerrada';
    END IF;
  END IF;
  IF v_descartar IS NOT NULL THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = v_descartar WHERE id = m.id;
    RETURN jsonb_build_object('liberar', false, 'motivo', v_descartar);
  END IF;
  -- Fica na fila (trava 7, a pausa e o horário).
  IF m.lote_id IS NOT NULL AND NOT l.liberado THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'lote_nao_liberado'); END IF;
  IF mi.estado = 'encerrada' THEN NULL;                                                  -- só o agradecimento chega aqui
  -- O recado do Jean sai com a missão pausada ou com o parecer pronto (DEC-097); na que ainda espera a aprovação do
  -- primeiro lote, espera com ela, para não chegar antes da primeira mensagem.
  ELSIF mi.estado <> 'em_andamento' AND NOT (COALESCE(l.tipo, '') = 'recado' AND mi.estado IN ('pausada', 'parecer_pronto')) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'missao_' || mi.estado);
  END IF;
  -- A janela e o horário limitam só a iniciativa dela; a resposta a quem escreveu e a ordem do Jean (o recado, o
  -- agradecimento) saem na hora (DEC-093, DEC-097).
  IF NOT ml.sai_na_hora(m.id)
     AND (NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now())) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'fora_do_horario');                                       -- trava 2
  END IF;
  RETURN jsonb_build_object('liberar', true, 'motivo', NULL);
END
$fn$;
COMMENT ON FUNCTION ml.liberar_envio(bigint) IS 'Workflow 22: parar tudo, número no ar, bloqueio, lista, missão, lote liberado; a janela do Jean e o horário do contato só para a iniciativa dela, nunca para a resposta nem para a ordem do Jean (travas 1, 2, 7, 12, 13 e 28; DEC-093, DEC-097).';

-- ---------------------------------------------------------------------------------------------------------------
-- 3. A fila: da mais velha para a mais nova, com o texto limpo (DEC-097, DEC-098)
-- ---------------------------------------------------------------------------------------------------------------
-- A mesma ml.fila_para_enviar do 009, sem a uma por contato: o 22 passou a mandar uma de cada vez, na ordem em que a
-- fila devolve, então duas do mesmo contato saem na mesma rodada, sem trocar. Continua: nada do contato que tem uma
-- sendo enviada por outra rodada ou esperando a nova tentativa.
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
    r := ml.liberar_envio(m.id);
    IF NOT (r->>'liberar')::boolean THEN
      UPDATE ml.mensagens SET tentou_em = now() WHERE id = m.id AND estado = 'na_fila';
      CONTINUE;
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    n := n + 1;
    IF m.lote_id IS NULL AND m.tipo = 'texto' AND m.criada_em < now() - interval '24 hours' THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha' WHERE id = m.id;
      RETURN QUERY SELECT m.id, 'reescrever'::text, NULL::text, NULL::text, NULL::text, k.missao_id, k.id,
        (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada');
      CONTINUE;
    END IF;
    -- Sem dois-pontos, travessão, meia-risca, aspas angulares nem reticências (DEC-098): o texto que sai é o limpo, e
    -- é ele que fica gravado.
    v_texto := ml.limpar_sinais(m.texto);
    IF COALESCE(btrim(v_texto), '') = '' THEN                                   -- só sinais: não sai mensagem vazia
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'vazia' WHERE id = m.id;
      CONTINUE;
    END IF;
    IF v_texto IS DISTINCT FROM m.texto THEN
      UPDATE ml.mensagens SET texto = v_texto WHERE id = m.id;
      m.texto := v_texto;
    END IF;
    cs := ml.conferir_saida(m.texto, k.missao_id, p_dados_jean);
    IF NOT (cs->>'ok')::boolean THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = cs->'motivos'->>0 WHERE id = m.id;
      RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, (cs->'motivos'->>0), k.missao_id, k.id, NULL::bigint;
      CONTINUE;
    END IF;
    UPDATE ml.mensagens SET tentativas = tentativas + 1, tentou_em = now(), enviando_em = now() WHERE id = m.id;
    RETURN QUERY SELECT m.id, 'enviar'::text, k.numero, m.texto, NULL::text, k.missao_id, k.id, NULL::bigint;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.fila_para_enviar(integer, text[]) IS 'Workflow 22: as mensagens que podem sair agora, da mais velha para a mais nova, já liberadas (ml.liberar_envio), com o texto limpo (ml.limpar_sinais) e conferidas (ml.conferir_saida); a retida não sai (DEC-083, DEC-097, DEC-098).';

-- ---------------------------------------------------------------------------------------------------------------
-- 4. O "pode" sem código e a ordem que não repete (DEC-097, DEC-099)
-- ---------------------------------------------------------------------------------------------------------------
-- A mensagem já foi aos mesmos contatos (a mesma, sem os sinais) nos últimos 30 minutos? 'enviada' (saiu para todos),
-- 'ja_na_fila' (está para todos, mas não saiu para todos) ou NULL (não é repetida). Vale para a ordem que leva uma
-- mensagem a contatos que já estão numa missão (o recado e a rodada nova); é o estado das mensagens, não da ordem, que
-- decide: só se diz "já mandei" do que saiu (DEC-081).
CREATE OR REPLACE FUNCTION ml.mensagem_repetida(p_contatos jsonb, p_mensagem text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH alvo AS (SELECT CASE WHEN (e->>'contato_id') ~ '^[0-9]{1,18}$' THEN (e->>'contato_id')::bigint END AS id
                FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_contatos) = 'array' THEN p_contatos ELSE '[]' END) e),
       achou AS (SELECT a.id, (SELECT bool_or(x.estado = 'enviada') FROM ml.mensagens x
                               WHERE x.contato_id = a.id AND x.direcao = 'saida' AND x.estado IN ('na_fila', 'enviada')
                                 AND x.criada_em > now() - interval '30 minutes'
                                 AND ml.limpar_sinais(x.texto) = ml.limpar_sinais(p_mensagem)) AS saiu
                 FROM alvo a)
  SELECT CASE WHEN NOT EXISTS (SELECT 1 FROM achou) OR COALESCE(btrim(p_mensagem), '') = '' THEN NULL
              WHEN EXISTS (SELECT 1 FROM achou WHERE saiu IS NULL) THEN NULL
              WHEN bool_and(saiu) THEN 'enviada' ELSE 'ja_na_fila' END
  FROM achou;
$fn$;
COMMENT ON FUNCTION ml.mensagem_repetida(jsonb, text) IS 'Workflows 10 e 17: a mesma mensagem já foi (enviada) ou está para ir (ja_na_fila) aos mesmos contatos nos últimos 30 minutos (trava 35, DEC-099).';

-- A ordem pelo WhatsApp que repete uma mensagem já mandada (ou que está para sair): a situação dela, ou NULL.
CREATE OR REPLACE FUNCTION ml.ordem_repetida(p_comando text, p_campos jsonb)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_comando = 'criar_missao' AND p_campos->'briefing' ? 'origem'
              THEN ml.mensagem_repetida(p_campos->'contatos', p_campos->>'mensagem') END;
$fn$;
COMMENT ON FUNCTION ml.ordem_repetida(text, jsonb) IS 'Workflow 17: a ordem de recado ou de rodada nova que repete uma mensagem dos últimos 30 minutos (trava 35, DEC-099).';

-- Uma mensagem nova do Jean que não é o "pode" descarta a ordem que esperava: o "pode" só confirma o que acabou de ser
-- mostrado (DEC-097).
CREATE OR REPLACE FUNCTION ml.descartar_pendentes()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  UPDATE ml.ordens_pendentes SET descartada = true WHERE usada_em IS NULL AND NOT descartada;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.descartar_pendentes() IS 'Workflow 17: descarta a ordem que esperava o "pode" quando o Jean manda outra mensagem (DEC-097).';

-- A mesma ml.criar_ordem_pendente do 002: descarta a que esperava e recusa a ordem que repete uma mensagem já mandada
-- (ou que está para sair). O código
-- continua sendo gerado (a coluna pede), mas não vai mais ao Jean: o "pode" confirma a última (DEC-097).
CREATE OR REPLACE FUNCTION ml.criar_ordem_pendente(p_comando text, p_campos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c text;
BEGIN
  UPDATE ml.ordens_pendentes SET descartada = true WHERE usada_em IS NULL AND NOT descartada;
  -- A mesma mensagem aos mesmos contatos, nos últimos 30 minutos: não volta a esperar o "pode" (DEC-099, trava 35).
  c := ml.ordem_repetida(p_comando, p_campos);
  IF c IS NOT NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'repetida', 'situacao', c); END IF;
  LOOP
    c := lpad((('x' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 8))::bit(32)::bigint % 1000000)::text, 6, '0');
    EXIT WHEN NOT EXISTS (SELECT 1 FROM ml.ordens_pendentes WHERE codigo = c);
  END LOOP;
  INSERT INTO ml.ordens_pendentes (comando, campos, codigo, expira_em)
  VALUES (p_comando, COALESCE(p_campos, '{}'), c, now() + interval '15 minutes');
  RETURN jsonb_build_object('ok', true, 'codigo', c);
END
$fn$;
COMMENT ON FUNCTION ml.criar_ordem_pendente(text, jsonb) IS 'Workflow 17: a ordem que espera o "pode", por 15 minutos, uma de cada vez; a que repete uma mensagem dos últimos 30 minutos é recusada (repetida, com a situação) (trava 29, trava 35, DEC-097, DEC-099).';

-- O "pode" do Jean, sem código: confirma a última ordem, se ainda estiver esperando e dentro dos 15 minutos. Já
-- confirmada (nos últimos 30 minutos), diz ja_confirmada, com a situação da mensagem (se saiu, se está para sair);
-- repete uma mensagem já mandada, repetida; nada esperando, nada_esperando; passou dos 15 minutos, vencida.
CREATE OR REPLACE FUNCTION ml.confirmar_ultima_ordem()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE o ml.ordens_pendentes;
BEGIN
  -- A última ordem, qualquer que seja: se foi descartada (por uma mensagem nova do Jean ou uma ordem nova), não há o que
  -- confirmar.
  SELECT * INTO o FROM ml.ordens_pendentes ORDER BY id DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND OR o.descartada THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nada_esperando'); END IF;
  IF o.usada_em IS NOT NULL THEN
    IF o.usada_em <= now() - interval '30 minutes' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nada_esperando'); END IF;
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'ja_confirmada',
                              'situacao', ml.ordem_repetida(o.comando, o.campos));
  END IF;
  IF o.expira_em < now() THEN
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    RETURN jsonb_build_object('ok', false, 'motivo', 'vencida');
  END IF;
  -- A mensagem já saiu (ou está para sair) enquanto a ordem esperava (trava 35): não roda de novo.
  IF ml.ordem_repetida(o.comando, o.campos) IS NOT NULL THEN
    UPDATE ml.ordens_pendentes SET descartada = true WHERE id = o.id;
    RETURN jsonb_build_object('ok', false, 'comando', o.comando, 'motivo', 'repetida', 'situacao', ml.ordem_repetida(o.comando, o.campos));
  END IF;
  UPDATE ml.ordens_pendentes SET usada_em = now() WHERE id = o.id;
  RETURN jsonb_build_object('ok', true, 'comando', o.comando, 'campos', o.campos);
END
$fn$;
COMMENT ON FUNCTION ml.confirmar_ultima_ordem() IS 'Workflow 17: o "pode" sem código confirma a última ordem que espera, em 15 minutos; já confirmada ou repetida, não roda de novo, e diz a situação da mensagem (trava 29, trava 35, DEC-097, DEC-099).';

-- A mesma ml.comando_criar_missao do 004, com a mensagem repetida recusada e o recado do Jean liberado.
CREATE OR REPLACE FUNCTION ml.comando_criar_missao(p_briefing jsonb, p_contatos jsonb, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  r     jsonb;
  v_ids bigint[];
  n     integer;
BEGIN
  IF COALESCE(trim(p_mensagem), '') = '' THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'sem_mensagem');
  END IF;
  IF length(p_mensagem) > 4000 THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'mensagem_longa');
  END IF;
  IF jsonb_typeof(p_briefing) IS DISTINCT FROM 'object' THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'briefing_incompleto');
  END IF;
  -- A mesma mensagem, para os mesmos contatos, nos últimos 30 minutos: é a ordem repetida, e não sai de novo
  -- (DEC-099, trava 35). O motivo diz se ela saiu (mensagem_repetida) ou se ainda está para sair (mensagem_ja_na_fila).
  IF p_briefing ? 'origem' THEN
    CASE ml.mensagem_repetida(p_contatos, p_mensagem)
      WHEN 'enviada' THEN RETURN ml.recusar_comando('criar_missao',
        CASE WHEN (p_briefing->>'origem') ~ '^[0-9]{1,18}$' THEN (p_briefing->>'origem')::bigint END, 'mensagem_repetida');
      WHEN 'ja_na_fila' THEN RETURN ml.recusar_comando('criar_missao',
        CASE WHEN (p_briefing->>'origem') ~ '^[0-9]{1,18}$' THEN (p_briefing->>'origem')::bigint END, 'mensagem_ja_na_fila');
      ELSE NULL;
    END CASE;
  END IF;
  r := ml.criar_missao(p_briefing, p_contatos);
  IF NOT (r->>'ok')::boolean THEN
    IF r ? 'recusas' THEN
      -- O comando que a ml.criar_missao acabou de anotar, nesta mesma sessão (o currval não vê o de outra).
      UPDATE ml.comandos SET recusas = r->'recusas'
      WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
    END IF;
    RETURN r;
  END IF;
  IF p_briefing ? 'origem' THEN
    v_ids := ARRAY(SELECT (e->>'contato_id')::bigint FROM jsonb_array_elements(p_contatos) e);
  ELSE
    v_ids := ARRAY(SELECT k.id FROM ml.contatos k WHERE k.missao_id = (r->>'missao_id')::bigint);
  END IF;
  -- O recado é ordem do Jean, que ele já viu e confirmou: sai sem esperar o "aprovar lote" (DEC-097).
  IF p_briefing->>'tipo_lote' = 'recado' THEN
    UPDATE ml.lotes SET liberado = true, decidido_em = COALESCE(decidido_em, now()) WHERE id = (r->>'lote_id')::bigint;
  END IF;
  n := ml.enfileirar_lote((r->>'lote_id')::bigint, p_mensagem, v_ids);
  RETURN r || jsonb_build_object('na_fila', n);
END
$fn$;
COMMENT ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) IS 'Workflow 10: a ml.criar_missao com a mensagem do lote na fila; a mesma mensagem aos mesmos contatos em 30 minutos é recusada (mensagem_repetida ou mensagem_ja_na_fila); o recado nasce liberado; recusado, as recusas ficam no comando (DEC-080, DEC-097, DEC-099).';

-- ---------------------------------------------------------------------------------------------------------------
-- 5. O que saiu da ordem (DEC-098): para o 17 dizer "Mandei" só do que saiu (DEC-081)
-- ---------------------------------------------------------------------------------------------------------------
-- As mensagens dos lotes que o comando feito logo depois do ponto criou, com o nome de quem recebe, em cada situação:
-- enviadas; saindo (podem sair agora, outra rodada do 22 pegou); horario (a rodada nova, que espera a janela);
-- esperando (outra espera, com o motivo: o parar tudo, o número fora, a aprovação do lote ou a missão parada);
-- retidas (a conferência segurou; o Jean recebe o aviso com o motivo) e descartadas (bloqueio, lista, saída).
CREATE OR REPLACE FUNCTION ml.envios_da_ordem(p_ponto bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH c AS (SELECT x.quando, x.missao_id FROM ml.comandos x WHERE x.id > COALESCE(p_ponto, 0) AND x.feito ORDER BY x.id LIMIT 1),
       g AS (SELECT * FROM ml.estado_geral WHERE id),
       m AS (SELECT y.estado, COALESCE(k.nome, 'o contato') AS nome,
                    CASE WHEN y.estado <> 'na_fila' THEN y.estado
                         WHEN (SELECT parado FROM g) THEN 'esperando:parar_tudo'
                         WHEN NOT (SELECT numero_no_ar FROM g) THEN 'esperando:numero_fora'
                         WHEN NOT l.liberado THEN 'esperando:aprovacao'
                         WHEN mi.estado = 'encerrada' AND l.tipo <> 'agradecimento' THEN 'esperando:missao_encerrada'
                         WHEN mi.estado NOT IN ('em_andamento', 'encerrada')
                              AND NOT (l.tipo = 'recado' AND mi.estado IN ('pausada', 'parecer_pronto')) THEN 'esperando:missao_' || mi.estado
                         WHEN NOT ml.sai_na_hora(y.id) THEN 'horario'
                         ELSE 'saindo' END AS sit
             FROM ml.mensagens y JOIN ml.lotes l ON l.id = y.lote_id JOIN ml.contatos k ON k.id = y.contato_id
               JOIN ml.missoes mi ON mi.id = l.missao_id, c
             WHERE l.missao_id = c.missao_id AND l.criado_em = c.quando)
  SELECT jsonb_build_object(
    'enviadas', COALESCE((SELECT jsonb_agg(DISTINCT nome) FROM m WHERE sit = 'enviada'), '[]'),
    'saindo', COALESCE((SELECT jsonb_agg(DISTINCT nome) FROM m WHERE sit = 'saindo'), '[]'),
    'horario', COALESCE((SELECT jsonb_agg(DISTINCT nome) FROM m WHERE sit = 'horario'), '[]'),
    'esperando', COALESCE((SELECT jsonb_agg(DISTINCT nome) FROM m WHERE sit LIKE 'esperando:%'), '[]'),
    'espera_motivo', (SELECT min(substr(sit, 11)) FROM m WHERE sit LIKE 'esperando:%'),
    'retidas', COALESCE((SELECT jsonb_agg(DISTINCT nome) FROM m WHERE sit = 'retida'), '[]'),
    'descartadas', COALESCE((SELECT jsonb_agg(DISTINCT nome) FROM m WHERE sit = 'descartada'), '[]'));
$fn$;
COMMENT ON FUNCTION ml.envios_da_ordem(bigint) IS 'Workflow 17: das mensagens que a ordem pôs na fila, os nomes de quem já recebeu, de quem está recebendo, de quem espera o horário ou outra coisa (com o motivo) e de quem não vai receber (DEC-081, DEC-098).';

-- ---------------------------------------------------------------------------------------------------------------
-- 6. A missão 1 (DEC-099): o recado repetido sai, os outros saem na hora, um depois do outro
-- ---------------------------------------------------------------------------------------------------------------
-- A mensagem de lote na fila igual a uma anterior do mesmo contato (na fila ou enviada), dos 30 minutos antes dela, é
-- a ordem repetida: sai da fila como descartada (motivo repetida). Fica como função, para o teste conferir.
CREATE OR REPLACE FUNCTION ml.descartar_repetidas()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer;
BEGIN
  UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'repetida'
  WHERE m.estado = 'na_fila' AND m.direcao = 'saida' AND m.lote_id IS NOT NULL
    AND (m.enviando_em IS NULL OR m.enviando_em < now() - interval '2 minutes')
    AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'saida' AND e.id < m.id
                  AND e.estado IN ('na_fila', 'enviada') AND e.criada_em > m.criada_em - interval '30 minutes'
                  AND ml.limpar_sinais(e.texto) = ml.limpar_sinais(m.texto));
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.descartar_repetidas() IS 'Tira da fila a mensagem de lote igual a uma anterior do mesmo contato, dos 30 minutos antes dela (a ordem repetida, DEC-099).';

-- O acerto roda só enquanto há na fila algo da missão 1 criado naquela madrugada (02:50 a 03:00 em UTC, de
-- 02/12/2026): rodado de novo depois, não mexe em nada (nem retoma a missão que o Jean tenha pausado depois).
DO $do$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id
                 WHERE l.missao_id = 1 AND m.estado = 'na_fila'
                   AND l.criado_em BETWEEN '2026-12-02 02:50:00+00' AND '2026-12-02 03:00:00+00') THEN
    RETURN;
  END IF;
  PERFORM ml.descartar_repetidas();
  -- A rodada nova que o Jean mandou de madrugada, com a missão em andamento, era um recado: passa a contar como recado.
  UPDATE ml.lotes l SET tipo = 'recado', liberado = true, decidido_em = COALESCE(l.decidido_em, now())
  WHERE l.missao_id = 1 AND l.tipo = 'retomada'
    AND l.criado_em BETWEEN '2026-12-02 02:50:00+00' AND '2026-12-02 03:00:00+00'
    AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.lote_id = l.id AND m.estado = 'na_fila');
  -- Se a missão 1 estiver pausada, volta a andar.
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = 1 AND estado = 'pausada';
  -- O que agora sai na hora volta para a frente da fila: o 22 manda na rodada seguinte, um depois do outro. Fica como
  -- está o que o 22 antigo pode estar mandando agora.
  UPDATE ml.mensagens m SET tentou_em = NULL
  WHERE m.estado = 'na_fila' AND m.direcao = 'saida' AND m.tentou_em IS NOT NULL AND ml.sai_na_hora(m.id)
    AND ml.pode_reavaliar(m.id) AND (m.tentativas = 0 OR m.tentou_em < now() - interval '2 minutes');
END
$do$;

-- ---------------------------------------------------------------------------------------------------------------
-- 7. Uma de cada vez, sem passar a que falhou (DEC-097)
-- ---------------------------------------------------------------------------------------------------------------
-- Antes de mandar cada mensagem da rodada, o 22 pergunta: há uma mensagem mais velha do mesmo contato que foi entregue
-- ao 22 há pouco e ainda não saiu (a Evolution recusou nesta rodada)? Se há, esta não sai agora, para a ordem não
-- trocar, e a tentativa dela não conta; ela volta depois da mais velha.
CREATE OR REPLACE FUNCTION ml.antes_de_mandar(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  IF NOT FOUND OR m.estado <> 'na_fila' THEN RETURN false; END IF;
  IF EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = m.contato_id AND y.id < m.id AND y.direcao = 'saida'
               AND y.estado = 'na_fila' AND y.enviando_em > now() - interval '5 minutes') THEN
    -- Volta para a frente da fila, sem a tentativa: sai na rodada seguinte, depois da mais velha.
    UPDATE ml.mensagens SET tentativas = GREATEST(tentativas - 1, 0), tentou_em = NULL, enviando_em = NULL WHERE id = m.id;
    RETURN false;
  END IF;
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.antes_de_mandar(bigint) IS 'Workflow 22: a mensagem pode sair agora? Não, se uma mais velha do mesmo contato falhou nesta rodada; a tentativa não conta (DEC-097).';

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.ler_estado() TO ml_leitura;
GRANT EXECUTE ON FUNCTION ml.ler_conversa(bigint) TO ml_leitura;
