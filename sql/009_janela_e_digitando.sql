-- 009_janela_e_digitando.sql — A janela só limita a iniciativa dela, o tempo do "digitando..." e o comando "mudar janela".
--
-- O que é: (1) a resposta a quem escreveu sai a qualquer hora, com a missão em andamento: a janela do Jean e o horário
--   do contato passam a valer só para o que ela manda por iniciativa própria (a primeira mensagem, a rodada nova, o
--   recado, o agradecimento, o lembrete; DEC-093); as respostas que esperavam na fila só por causa disso saem na hora;
--   (2) o tempo que ela espera, com o "digitando...", antes de mandar cada mensagem, proporcional ao tamanho (DEC-093);
--   (3) o comando 19, "mudar janela", que muda a janela de uma missão e reavalia a fila dela na hora (DEC-094).
-- Quem usa: o 22 (ml.liberar_envio, pela ml.fila_para_enviar; ml.tempo_digitando), o 19 (ml.mudar_janela) e o 17 (a
--   ordem "mudar_janela" espera o "pode" com o código, trava 29).
-- Pode rodar de novo: sim. Tudo é CREATE OR REPLACE, e a restrição das ordens é refeita com o mesmo texto.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. A resposta e a iniciativa (DEC-093)
-- ---------------------------------------------------------------------------------------------------------------
-- É resposta a mensagem que não é de lote e foi escrita depois de o contato ter escrito para ela: a resposta da IA e a
-- resposta fixa. A iniciativa dela é sempre um lote (a primeira mensagem, a rodada nova, o recado, o agradecimento) ou
-- o lembrete do 23, que só vai a quem nunca escreveu.
CREATE OR REPLACE FUNCTION ml.e_resposta(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT m.lote_id IS NULL AND m.direcao = 'saida'
                     AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                                   AND e.id < m.id)
                   FROM ml.mensagens m WHERE m.id = p_mensagem), false);
$fn$;
COMMENT ON FUNCTION ml.e_resposta(bigint) IS 'A mensagem é resposta a quem escreveu (fora de lote, depois de uma mensagem do contato)? A janela não vale para ela (DEC-093).';

-- A mesma ml.liberar_envio do 002, com uma mudança só: a janela do Jean e o horário do contato não seguram a resposta.
-- Todo o resto continua igual e na mesma ordem: o parar tudo, o número no ar, o bloqueio, a lista, a missão em
-- andamento (pausada ou aguardando, a resposta espera) e o lote liberado.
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
  ELSIF mi.estado <> 'em_andamento' THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'missao_' || mi.estado);
  END IF;
  -- A janela e o horário limitam só a iniciativa dela; a resposta a quem escreveu sai a qualquer hora (DEC-093).
  IF NOT ml.e_resposta(m.id)
     AND (NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now())) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'fora_do_horario');                                       -- trava 2
  END IF;
  RETURN jsonb_build_object('liberar', true, 'motivo', NULL);
END
$fn$;
COMMENT ON FUNCTION ml.liberar_envio(bigint) IS 'Workflow 22: parar tudo, número no ar, bloqueio, lista, missão, lote liberado; a janela do Jean e o horário do contato só para a iniciativa dela, nunca para a resposta (travas 1, 2, 7, 12, 13 e 28; DEC-093).';

-- As respostas que esperavam na fila só pela janela voltam para a frente da fila: o 22 as pega na rodada seguinte, com
-- todas as travas (DEC-093). Vale também para a missão 1, que estava em andamento quando a regra mudou.
UPDATE ml.mensagens m SET tentou_em = NULL
WHERE m.estado = 'na_fila' AND m.direcao = 'saida' AND m.tentou_em IS NOT NULL AND ml.e_resposta(m.id);

-- ---------------------------------------------------------------------------------------------------------------
-- 2. O "digitando..." (DEC-093)
-- ---------------------------------------------------------------------------------------------------------------
-- Quanto tempo ela fica "digitando..." antes de mandar: 3 segundos mais 1 segundo a cada 20 letras, nunca menos de 4
-- nem mais de 20 segundos. O 22 passa esse tempo à Evolution, que mostra o "digitando..." e só então manda.
CREATE OR REPLACE FUNCTION ml.tempo_digitando(p_texto text)
RETURNS integer
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT LEAST(20000, GREATEST(4000, 3000 + 50 * char_length(COALESCE(p_texto, ''))));
$fn$;
COMMENT ON FUNCTION ml.tempo_digitando(text) IS 'Workflow 22: os milissegundos de "digitando..." antes de mandar, proporcionais ao tamanho: 3 s mais 1 s a cada 20 letras, de 4 a 20 s (DEC-093).';

-- ---------------------------------------------------------------------------------------------------------------
-- 3. O comando 19, "mudar janela" (DEC-094)
-- ---------------------------------------------------------------------------------------------------------------
-- A ordem pelo WhatsApp do Jean espera o "pode" com o código, como as outras que fazem mensagem sair (trava 29).
ALTER TABLE ml.ordens_pendentes DROP CONSTRAINT IF EXISTS ordens_pendentes_comando_check;
ALTER TABLE ml.ordens_pendentes ADD CONSTRAINT ordens_pendentes_comando_check
  CHECK (comando IN ('criar_missao','aprovar_lote','nao_responder','retomar_missao','encerrar_missao',
                     'desligar_parar_tudo','mudar_janela'));

-- Muda a janela de uma missão: início e fim em HH:MM (o início antes do fim) e, se vierem, os dias de 1 a 7. A missão
-- precisa existir e não estar encerrada. As mensagens da missão na fila são reavaliadas na hora: o 22 as pega na rodada
-- seguinte, e o que couber na janela nova sai pela fila normal, com todas as travas.
CREATE OR REPLACE FUNCTION ml.mudar_janela(p_missao bigint, p_janela jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_m ml.missoes;
  n   integer;
BEGIN
  SELECT * INTO v_m FROM ml.missoes WHERE id = p_missao FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM ml.anotar_comando('mudar_janela', NULL, false, 'missao_invalida');
    RETURN jsonb_build_object('ok', false, 'motivo', 'missao_invalida');
  END IF;
  IF v_m.estado = 'encerrada' THEN
    PERFORM ml.anotar_comando('mudar_janela', p_missao, false, 'missao_encerrada');
    RETURN jsonb_build_object('ok', false, 'motivo', 'missao_encerrada');
  END IF;
  IF NOT ml.janela_valida(p_janela) OR NOT (p_janela ? 'inicio' AND p_janela ? 'fim')
     OR (p_janela->>'inicio')::time >= (p_janela->>'fim')::time THEN
    PERFORM ml.anotar_comando('mudar_janela', p_missao, false, 'janela_invalida');
    RETURN jsonb_build_object('ok', false, 'motivo', 'janela_invalida');
  END IF;
  UPDATE ml.missoes SET janela = jsonb_strip_nulls(jsonb_build_object('inicio', p_janela->'inicio', 'fim', p_janela->'fim',
                                                                       'dias', p_janela->'dias'))
  WHERE id = p_missao;
  UPDATE ml.mensagens m SET tentou_em = NULL
  FROM ml.contatos k WHERE m.contato_id = k.id AND k.missao_id = p_missao AND m.estado = 'na_fila' AND m.direcao = 'saida';
  GET DIAGNOSTICS n = ROW_COUNT;
  PERFORM ml.anotar_comando('mudar_janela', p_missao, true, NULL);
  RETURN jsonb_build_object('ok', true, 'missao_id', p_missao, 'na_fila', n);
END
$fn$;
COMMENT ON FUNCTION ml.mudar_janela(bigint, jsonb) IS 'Workflow 19: a janela nova de uma missão (início antes do fim, dias opcionais); a fila dela é reavaliada na hora (DEC-094).';

REVOKE ALL ON ALL FUNCTIONS IN SCHEMA ml FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.ler_estado() TO ml_leitura;
GRANT EXECUTE ON FUNCTION ml.ler_conversa(bigint) TO ml_leitura;
