-- 294_checkin_na_fila.sql — Dois acertos do check-in da RXSync (DEC-546; trava 169; seção 3.7 de docs/fluxo/negocios.md).
-- Quem usa: o 61 (a ml.retomadas_a_fazer do sql/293) e o 22 (a ml.reservar_envio).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: não. Nada sai no Merge.
-- O que é:
--   1. O check-in do 3º dia que não saiu até o 10º dia no ar é pulado.
--   2. O check-in que já está na fila não sai se o WhatsApp da clínica caiu depois: ele volta a esperar, sem perder a vez.
-- Funções recriadas a partir da última versão: preparar_os_checkins (293) e reservar_envio (289).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.checkin_ainda_vale(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; r ml.retomadas; v_raiz bigint;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  -- Só o check-in que ainda não começou a sair; o resto da fila passa.
  IF NOT FOUND OR m.iniciativa IS DISTINCT FROM 'retomada' OR m.contato_id IS NULL OR ml.continua_parte(p_mensagem) OR NOT ml.whatsapp_da_clinica_fora(m.contato_id) THEN RETURN true; END IF;
  v_raiz := COALESCE(m.parte_de, m.id);
  -- Primeiro a mensagem, e só depois a vez, como a ml.texto_fixo_ainda_vale.
  PERFORM 1 FROM ml.mensagens WHERE id = v_raiz OR parte_de = v_raiz ORDER BY id FOR UPDATE;
  IF NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE id = v_raiz AND estado = 'na_fila' AND tentou_em IS DISTINCT FROM 'infinity'::timestamptz) THEN RETURN true; END IF;
  -- A vez que pôs esta mensagem na fila é a última do contato que andou antes dela.
  SELECT * INTO r FROM ml.retomadas x WHERE x.contato_id = m.contato_id AND x.passo > 0 AND x.ultima_vez_em <= m.criada_em
  ORDER BY x.ultima_vez_em DESC, x.id DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND OR r.gatilho <> 'cliente.golive' OR NOT (r.estado = 'ativa' OR (r.estado = 'fim' AND r.motivo = 'tres_contatos')) THEN RETURN true; END IF;
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'clinica_fora_do_ar' WHERE (id = v_raiz OR parte_de = v_raiz) AND estado = 'na_fila';
  -- A vez não se gasta: espera a volta, com o prazo que conta dela (a ml.prazo_do_checkin).
  BEGIN
    UPDATE ml.retomadas SET passo = passo - 1, estado = 'ativa', motivo = NULL, acabou_em = NULL, proximo_em = now(),
      detalhe = detalhe || jsonb_build_object('fora_do_ar_ate', now())
    WHERE id = r.id;
  EXCEPTION WHEN unique_violation THEN NULL;  -- Outro go-live da clínica já abriu a vez dele: vale o novo.
  END;
  RETURN false;
END
$fn$;
COMMENT ON FUNCTION ml.checkin_ainda_vale(bigint) IS 'Na hora de sair (DEC-546, trava 169): o check-in que está na fila não sai com o WhatsApp da clínica fora do ar; sai da fila, e a vez volta a esperar.';
REVOKE ALL ON FUNCTION ml.checkin_ainda_vale(bigint) FROM PUBLIC;

-- ---------- As funções de antes ----------
CREATE OR REPLACE FUNCTION ml.preparar_os_checkins()
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  -- O do 3º dia que não saiu até o 10º dia no ar é pulado (DEC-546), e com ele o que o 30º alcançou: fica só o do 30º.
  UPDATE ml.retomadas SET passo = 1, proximo_em = evento_em + interval '30 days'
  WHERE gatilho = 'cliente.golive' AND estado IN ('esperando', 'ativa') AND passo = 0
    AND now() > evento_em + interval '10 days';
  -- A última vez que a clínica foi vista fora do ar com o check-in do 30º dia na vez: o prazo conta dali.
  UPDATE ml.retomadas SET detalhe = detalhe || jsonb_build_object('fora_do_ar_ate', now())
  WHERE gatilho = 'cliente.golive' AND estado IN ('esperando', 'ativa') AND passo = 1 AND evento_em + interval '30 days' <= now() AND ml.whatsapp_da_clinica_fora(contato_id);
END
$fn$;
COMMENT ON FUNCTION ml.preparar_os_checkins() IS 'O começo da rodada do 61 (DEC-545, trava 169): pula o check-in do 3º dia que não saiu até o 10º (DEC-546) e anota até quando a clínica ficou fora do ar.';
REVOKE ALL ON FUNCTION ml.preparar_os_checkins() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.reservar_envio(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; g ml.estado_geral; k ml.contatos; mi ml.missoes; l ml.lotes; p ml.mensagens;
BEGIN
  IF NOT ml.antes_de_mandar(p_mensagem) THEN RETURN false; END IF;
  -- O texto aprovado só sai se ninguém escreveu desde que ele entrou na fila (DEC-540).
  IF NOT ml.texto_fixo_ainda_vale(p_mensagem) THEN RETURN false; END IF;
  -- E o check-in, se o WhatsApp da clínica não caiu nesse tempo (DEC-546).
  IF NOT ml.checkin_ainda_vale(p_mensagem) THEN RETURN false; END IF;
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
  -- O contato pausado (DEC-241, trava 69): nada sai, nem a mensagem que tinha começado a sair antes da pausa e vai
  -- tentar de novo; só o recado do Jean.
  IF k.pausado_em IS NOT NULL AND COALESCE(l.tipo, '') <> 'recado' THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'contato_pausado' WHERE id = m.id AND estado = 'na_fila';
    RETURN false;
  END IF;
  -- A missão da empresa (DEC-242): só com a frente trabalhando (a cerca ligada, a frente ativa, sem o "parar tudo"),
  -- em qualquer estado da missão; o recado do Jean passa. Com a cerca pausada pelo Jean, passa também a resposta a quem
  -- escreveu, e só ela (DEC-518, trava 153).
  IF mi.da_empresa AND NOT ml.frente_trabalha(mi.frente_id) AND COALESCE(l.tipo, '') <> 'recado'
     AND NOT (ml.cerca_so_responde(mi.frente_id) AND ml.responde_a_quem_escreveu(m.id)) THEN RETURN false; END IF;
  IF mi.estado <> 'em_andamento' AND NOT (m.depois_da_missao AND mi.estado <> 'pausada')
     AND NOT (mi.estado = 'encerrada' AND COALESCE(l.tipo, '') = 'agradecimento')
     AND NOT (COALESCE(l.tipo, '') IN ('recado', 'agradecimento') AND mi.estado IN ('pausada', 'parecer_pronto')) THEN
    RETURN false;
  END IF;
  -- Os dias em que ela não toma a iniciativa (DEC-521, trava 154): a fila já segura, e aqui de novo.
  IF ml.espera_o_dia(m.id) THEN RETURN false; END IF;
  -- A parte 2 ou 3 só sai depois da 1; se a 1 não vai sair (retida, descartada), a irmã fica retida junto.
  IF m.parte_de IS NOT NULL THEN
    SELECT * INTO p FROM ml.mensagens WHERE id = m.parte_de;
    IF p.estado IN ('retida', 'descartada') THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'parte_retida' WHERE id = m.id AND estado = 'na_fila';
      RETURN false;
    END IF;
    IF p.estado <> 'enviada' THEN RETURN false; END IF;
  END IF;
  -- A cota de abordagens novas (DEC-418, trava 126): a primeira mensagem da empresa a um contato novo, por último,
  -- para contar só a que vai sair agora; fora da cota, espera na fila.
  IF mi.da_empresa AND COALESCE(l.tipo, '') = 'primeiro' AND m.parte_de IS NULL
     AND NOT EXISTS (SELECT 1 FROM ml.abordagens a WHERE a.mensagem_id = m.id) THEN
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE id = p_mensagem AND estado = 'na_fila'
                   AND tentou_em IS DISTINCT FROM 'infinity'::timestamptz) THEN
      RETURN false;
    END IF;
    IF NOT ml.contar_abordagem(m.id) THEN RETURN false; END IF;
  END IF;
  UPDATE ml.mensagens SET tentou_em = 'infinity', enviando_em = now()
  WHERE id = p_mensagem AND estado = 'na_fila' AND tentou_em IS DISTINCT FROM 'infinity'::timestamptz;
  RETURN FOUND;
END
$fn$;
COMMENT ON FUNCTION ml.reservar_envio(bigint) IS 'Workflow 22: reserva a mensagem para o envio, conferindo de novo o parar tudo, o número, o bloqueio, a lista, a missão e a parte 1 (DEC-145); a resposta depois da missão não espera a missão (DEC-178). O contato pausado não recebe nada, menos o recado do Jean (DEC-241). A missão da empresa só manda com a frente trabalhando, em qualquer estado, menos o recado do Jean (DEC-242), e a primeira mensagem dela só dentro da cota de abordagens novas, 5 por horário e 15 por dia, nos dias úteis (DEC-418, trava 126). Em 24, 25 e 31/12 e 1º/01, nada por iniciativa dela (DEC-521, trava 154).';
REVOKE ALL ON FUNCTION ml.reservar_envio(bigint) FROM PUBLIC;
