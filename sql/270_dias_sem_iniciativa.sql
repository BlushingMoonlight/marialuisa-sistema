-- 270_dias_sem_iniciativa.sql — Nada por iniciativa dela em 24, 25 e 31/12 e 1º/01, em todos os anos e marcas (DEC-521;
-- trava 154).
-- Quem usa: o 22 (a fila), o 61 (os retornos e as retomadas), o 93 (a mensagem pedida), o 23 (o lembrete) e o 78 (o lote).
-- Pode rodar de novo: sim (CREATE OR REPLACE; na segunda vez, não há data para mudar).
-- Apaga dado: não. Muda dado de produção: só o retorno_em e o proximo_em que caem nos quatro dias.
-- O que é: (1) a ml.dia_sem_iniciativa, a lista dos quatro dias, e a ml.depois_do_dia_sem_iniciativa, que leva a data que
--   caiu num deles ao próximo dia útil, na mesma hora. (2) A porta de saída: a ml.liberar_envio e a ml.reservar_envio
--   seguram na fila, nesses dias, tudo o que é iniciativa dela (a ml.espera_o_dia): a abertura, o retorno, o lembrete, a
--   retomada, a cobrança, o check-in e a mensagem pedida. (3) Quem escreve essas mensagens não as escreve nesses dias: a
--   ml.retornos_a_fazer, a ml.retorno_vale, a ml.retomadas_a_fazer, a ml.mensagens_pedidas_a_enfileirar, a
--   ml.contatos_para_lembrar e a ml.frente_abre_lote. (4) As datas: dois gatilhos (ml.relacoes.retorno_em e
--   ml.retomadas.proximo_em) nunca deixam um vencimento num desses dias; os prazos (a retomada, a mensagem pedida e o
--   lembrete) crescem os dias que ela ficou parada, para nada se perder. (5) No Merge, o que já estava marcado para esses
--   dias passa pela mesma regra. (6) A abertura que o Jean solta sai com a saudação da hora do envio (a
--   ml.fila_para_enviar). (7) O aviso ao Jean do WhatsApp de clínica que não voltou e da mensalidade em aberto não espera:
--   sai no próprio dia, uma vez por caso, e só a mensagem à clínica fica para depois.
-- O que continua: a resposta a quem escreve (no WhatsApp ou no chat do site), a resposta a quem pediu o contato pelo
--   formulário do site, o recado do Jean e o agradecimento.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. Os quatro dias e o próximo dia útil ----------
CREATE OR REPLACE FUNCTION ml.dia_sem_iniciativa(p_dia date)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(to_char(p_dia, 'MM-DD') IN ('12-24', '12-25', '12-31', '01-01'), false);
$fn$;
COMMENT ON FUNCTION ml.dia_sem_iniciativa(date) IS 'Os dias em que nada sai por iniciativa dela, em todos os anos e marcas: 24, 25 e 31/12 e 1º/01 (DEC-521, trava 154).';
REVOKE ALL ON FUNCTION ml.dia_sem_iniciativa(date) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.depois_do_dia_sem_iniciativa(p_quando timestamptz)
RETURNS timestamptz
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_local timestamp := p_quando AT TIME ZONE 'America/Sao_Paulo';
BEGIN
  IF p_quando IS NULL OR p_quando IN ('infinity', '-infinity') OR NOT ml.dia_sem_iniciativa(v_local::date) THEN RETURN p_quando; END IF;
  FOR i IN 1..15 LOOP
    v_local := v_local + interval '1 day';
    EXIT WHEN extract(isodow FROM v_local) < 6 AND NOT ml.feriado_nacional(v_local::date) AND NOT ml.dia_sem_iniciativa(v_local::date);
  END LOOP;
  RETURN v_local AT TIME ZONE 'America/Sao_Paulo';
END
$fn$;
COMMENT ON FUNCTION ml.depois_do_dia_sem_iniciativa(timestamptz) IS 'A data que cai em 24, 25 ou 31/12 ou 1º/01 passa ao próximo dia útil (sem os feriados), na mesma hora de Brasília; as outras ficam iguais (DEC-521).';
REVOKE ALL ON FUNCTION ml.depois_do_dia_sem_iniciativa(timestamptz) FROM PUBLIC;

-- Quantos dias um prazo que começa em p_de e dura p_prazo cresce: um por dia sem iniciativa dentro dele, também os que
-- entram pelo crescimento, e o fim nunca cai antes do próximo dia útil.
CREATE OR REPLACE FUNCTION ml.prazo_sem_os_dias_parados(p_de timestamptz, p_prazo interval)
RETURNS timestamptz
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_fim timestamptz := p_de + p_prazo; v_dia date := (p_de AT TIME ZONE 'America/Sao_Paulo')::date; v_parou boolean := false; v_ultimo timestamptz;
BEGIN
  IF v_fim IS NULL THEN RETURN NULL; END IF;
  WHILE v_dia <= (v_fim AT TIME ZONE 'America/Sao_Paulo')::date AND v_dia < (p_de AT TIME ZONE 'America/Sao_Paulo')::date + 60 LOOP
    IF ml.dia_sem_iniciativa(v_dia) THEN
      v_fim := v_fim + interval '1 day';
      v_parou := true;
      v_ultimo := ml.depois_do_dia_sem_iniciativa((v_dia + time '23:59') AT TIME ZONE 'America/Sao_Paulo');
    END IF;
    v_dia := v_dia + 1;
  END LOOP;
  RETURN CASE WHEN v_parou THEN GREATEST(v_fim, v_ultimo) ELSE v_fim END;
END
$fn$;
COMMENT ON FUNCTION ml.prazo_sem_os_dias_parados(timestamptz, interval) IS 'O fim de um prazo contado sem os dias em que ela não toma a iniciativa: cada um deles dá um dia a mais, e o fim nunca vem antes do fim do próximo dia útil (DEC-521).';
REVOKE ALL ON FUNCTION ml.prazo_sem_os_dias_parados(timestamptz, interval) FROM PUBLIC;

-- No primeiro dia útil depois dos dias parados, quantos dias se passaram desde o começo deles; nos outros dias, 0. É o
-- que o lembrete (o 23, uma vez por dia, com uma janela curta de datas) precisa olhar para trás.
CREATE OR REPLACE FUNCTION ml.dias_parados_ate(p_dia date)
RETURNS integer
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v date := p_dia - 1; v_ultimo date;
BEGIN
  IF p_dia IS NULL OR extract(isodow FROM p_dia) >= 6 OR ml.feriado_nacional(p_dia) OR ml.dia_sem_iniciativa(p_dia) THEN RETURN 0; END IF;
  WHILE ml.dia_sem_iniciativa(v) OR extract(isodow FROM v) >= 6 OR ml.feriado_nacional(v) LOOP
    IF ml.dia_sem_iniciativa(v) THEN v_ultimo := v; END IF;
    v := v - 1;
  END LOOP;
  RETURN COALESCE(p_dia - v_ultimo, 0);
END
$fn$;
COMMENT ON FUNCTION ml.dias_parados_ate(date) IS 'No primeiro dia útil depois de 24, 25 e 31/12 e 1º/01, quantos dias desde que ela parou; nos outros dias, 0 (DEC-521): o lembrete que venceria neles sai nesse dia.';
REVOKE ALL ON FUNCTION ml.dias_parados_ate(date) FROM PUBLIC;

-- ---------- 2. A porta de saída ----------
CREATE OR REPLACE FUNCTION ml.espera_o_dia(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date) AND COALESCE((
    SELECT m.direcao = 'saida'
       -- O recado do Jean, o agradecimento e a resposta a quem escreveu saem; a iniciativa marcada e o retorno, nunca.
       AND (m.iniciativa IS NOT NULL OR m.retorno OR NOT ml.sai_na_hora(m.id))
       -- A parte que continua uma mensagem que já saiu não fica pela metade.
       AND NOT ml.continua_parte(m.id)
       -- A primeira mensagem a quem acabou de pedir o contato pelo formulário do site é a resposta a um pedido.
       AND NOT (COALESCE(m.iniciativa, '') = 'retomada' AND EXISTS (
             SELECT 1 FROM ml.retomadas r WHERE r.contato_id = m.contato_id AND r.gatilho = 'formulario.enviado' AND r.passo = 1
               AND r.ultima_vez_em > now() - interval '1 day'))
    FROM ml.mensagens m WHERE m.id = p_mensagem), false);
$fn$;
COMMENT ON FUNCTION ml.espera_o_dia(bigint) IS 'Hoje é 24, 25 ou 31/12 ou 1º/01, e a mensagem é iniciativa dela: espera na fila (DEC-521, trava 154). O recado do Jean, a resposta a quem escreveu e a primeira a quem pediu o contato pelo formulário do site saem.';
REVOKE ALL ON FUNCTION ml.espera_o_dia(bigint) FROM PUBLIC;

-- A do sql/267, com os dias sem iniciativa.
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
  -- O que nunca pode sair, com o motivo (a ml.motivo_de_descarte, a mesma do comando do Jean; DEC-512).
  v_descartar := ml.motivo_de_descarte(m.id);
  SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF m.lote_id IS NOT NULL THEN SELECT * INTO l FROM ml.lotes WHERE id = m.lote_id; END IF;
  IF v_descartar IS NOT NULL THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = v_descartar WHERE id = m.id;
    RETURN jsonb_build_object('liberar', false, 'motivo', v_descartar);
  END IF;
  -- Fica na fila (trava 7, a pausa e o horário).
  IF m.lote_id IS NOT NULL AND NOT l.liberado THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'lote_nao_liberado'); END IF;
  -- A cerca pausada pelo Jean (DEC-518, trava 153): a abertura, o retorno e o resto que é iniciativa dela esperam na
  -- fila; a resposta a quem escreveu e o recado do Jean seguem.
  IF mi.da_empresa AND ml.cerca_so_responde(mi.frente_id) AND COALESCE(l.tipo, '') <> 'recado'
     AND NOT ml.responde_a_quem_escreveu(m.id) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'cerca_pausada');
  END IF;
  -- Quem escreveu antes de a abertura sair e já teve resposta dela (na pausa, isso leva dias): a abertura não sai mais.
  IF mi.da_empresa AND COALESCE(l.tipo, '') = 'primeiro' AND m.parte_de IS NULL
     AND EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.id > m.id AND s.estado IN ('na_fila', 'enviada')
                   AND ml.responde_a_quem_escreveu(s.id)) THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'ja_em_conversa' WHERE id = m.id;
    RETURN jsonb_build_object('liberar', false, 'motivo', 'ja_em_conversa');
  END IF;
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
  -- O jean.tudo desligado segura tudo do papel 1 (a parte pessoal), menos a ordem do Jean (o recado e o agradecimento),
  -- como a pausa (DEC-308). Os papéis 2, 3 e 4 não passam por aqui.
  IF COALESCE(mi.marca, 'jean') = 'jean' AND COALESCE(mi.papel_negocio, CASE WHEN mi.papel = 'prospeccao' THEN 4 ELSE 1 END) = 1
     AND COALESCE(l.tipo, '') NOT IN ('recado', 'agradecimento') AND NOT ml.touch_point_ligado('jean.tudo') THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'jean_parado');
  END IF;
  -- A prospecção da AVX só com o avx.prospeccao ligado (DEC-462, trava 140): desligado (ou o avx.tudo), a iniciativa
  -- dela (a abertura, o lote, o retorno) fica na fila; a resposta a quem escreveu, a ordem do Jean e a parte que
  -- continua uma mensagem seguem.
  IF mi.papel = 'prospeccao' AND mi.negocio = 'avx' AND (m.iniciativa IS NOT NULL OR m.retorno OR NOT ml.sai_na_hora(m.id))
     AND NOT ml.continua_parte(m.id) AND NOT ml.touch_point_ligado('avx.prospeccao') THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'avx_prospeccao_desligada');
  END IF;
  -- Os dias em que ela não toma a iniciativa (DEC-521, trava 154): fica na fila até o próximo dia.
  IF ml.espera_o_dia(m.id) THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'dia_sem_iniciativa'); END IF;
  -- A janela e o horário limitam só a iniciativa dela; a resposta a quem escreveu e a ordem do Jean (o recado, o
  -- agradecimento) saem na hora (DEC-093, DEC-097).
  -- A parte 2 ou 3 de uma mensagem cuja primeira já saiu (a abertura em duas, a resposta separada) continua o que
  -- começou: não espera de novo a janela nem o ritmo (DEC-195).
  -- A mensagem por iniciativa dela (a pedida, a cobrança, a vez da retomada) espera a janela, mesmo a quem já escreveu
  -- (DEC-277): ela entrou na fila na janela, mas a pausa ou o número fora podem tê-la segurado até a noite.
  IF (m.iniciativa IS NOT NULL OR NOT ml.sai_na_hora(m.id)) AND NOT ml.continua_parte(m.id)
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
  -- A cota de abordagens novas (DEC-418, trava 126), repartida entre as frentes (DEC-423): a primeira mensagem da
  -- empresa, sem cota no horário ou fora da vez da frente dela, volta ao fim da fila (o 22 marca a tentativa) e não prende
  -- as outras; a ml.reservar_envio conta de verdade, na hora de sair.
  IF mi.da_empresa AND COALESCE(l.tipo, '') = 'primeiro' AND m.parte_de IS NULL
     AND NOT EXISTS (SELECT 1 FROM ml.abordagens a WHERE a.mensagem_id = m.id) AND ml.cota_do_horario_cheia(m.id) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'cota_do_horario');
  END IF;
  RETURN jsonb_build_object('liberar', true, 'motivo', NULL);
END
$fn$;
COMMENT ON FUNCTION ml.liberar_envio(bigint) IS 'As travas na hora de enviar: o parar tudo, o jean.tudo no papel 1 (menos a ordem do Jean, DEC-308), o número, o bloqueio, a lista do não responder, quem só pediu a resposta (nada por iniciativa dela, DEC-312, trava 95, menos o retorno que a própria pessoa pediu, um por pedido, DEC-327, trava 107), o lote, a missão, a janela e o horário (menos para a resposta, a ordem do Jean e a parte que continua uma mensagem) e o ritmo da prospecção (o retorno também, menos o parar em), e a cota de abordagens novas da empresa, repartida entre as frentes (DEC-418, DEC-423) (DEC-093, DEC-097, DEC-101, DEC-178, DEC-182, DEC-195); a iniciativa marcada espera a janela também a quem já escreveu (DEC-277); a iniciativa numa prospecção da AVX só com o avx.prospeccao ligado (DEC-462, trava 140). Em 24, 25 e 31/12 e 1º/01, nada por iniciativa dela (DEC-521, trava 154).';
REVOKE ALL ON FUNCTION ml.liberar_envio(bigint) FROM PUBLIC;

-- A do sql/267, com a mesma conferência na hora de mandar.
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

-- ---------- 3. Quem escreve por iniciativa dela não escreve nesses dias ----------
CREATE OR REPLACE FUNCTION ml.retornos_a_fazer(p_limite integer)
RETURNS TABLE(relacao_id bigint, acao text, contato_id bigint, missao_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; v_hoje integer; v_resta integer;
BEGIN
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'retorno_velho'
  WHERE retorno AND estado = 'na_fila' AND criada_em < now() - interval '20 hours';
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR g.retornos_pausados OR NOT g.numero_no_ar THEN RETURN; END IF;
  v_hoje := (SELECT count(*) FROM ml.mensagens m WHERE m.retorno AND m.parte_de IS NULL AND m.estado IN ('na_fila', 'enviada')
             AND (m.criada_em AT TIME ZONE 'America/Sao_Paulo')::date = (now() AT TIME ZONE 'America/Sao_Paulo')::date);
  v_resta := LEAST(GREATEST(COALESCE(p_limite, 10), 0), GREATEST(10 - v_hoje, 0));
  RETURN QUERY
  WITH c AS (
    SELECT r.id, k.id AS kid, k.missao_id AS mid, r.etapa, r.ultima_resposta_em,
           r.retornos_feitos >= ml.retornos_maximos(r.id) AS acabou,
           ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now()) AS na_janela,
           -- Quem só pediu a resposta (DEC-312, DEC-327): só o retorno que a pessoa pediu, vencido.
           (NOT ml.so_responder_na_marca(k.id)
            OR EXISTS (SELECT 1 FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(k.id) AND p.para_em <= now())) AS pode
    FROM ml.relacoes r
    JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos
    JOIN ml.contatos k ON k.id = r.contato_id
    JOIN ml.missoes mi ON mi.id = k.missao_id
    -- Na prospecção encerrada (DEC-434, DEC-437), o fim não espera a data de um retorno que não vem mais: vem depois da
    -- janela de silêncio de sempre, contada da última mensagem (trava 52).
    WHERE r.aberta AND (r.retorno_em <= now() OR ml.fim_da_prospeccao_encerrada(r.id)) AND NOT r.retornos_parados
      -- Quem espera o Jean (precisa do Jean, quer fechar) não recebe retorno: o silêncio é dele.
      AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pessoa_id = r.pessoa_id
      AND mi.estado <> 'pausada' AND mi.pausada_pela IS NULL
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      -- Só um robô respondeu, neste contato ou em outro da pessoa (DEC-370): nada mais a frio.
      AND NOT ml.so_robo_na_pessoa(k.id)
      -- O número numa outra missão aberta: a conversa é a dela, e o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id)
      -- Algo dela ainda na fila: o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
  )
  (SELECT c.id, 'fim'::text, c.kid, c.mid FROM c WHERE c.acabou ORDER BY c.id)
  UNION ALL
  (SELECT c.id, 'retorno'::text, c.kid, c.mid FROM c WHERE NOT c.acabou AND c.na_janela AND c.pode
     -- Os dias sem iniciativa (DEC-521, trava 154): o que venceu espera o próximo dia, com o mesmo limite de 10.
     AND NOT ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date)
   ORDER BY ml.ordem_da_etapa(c.etapa) DESC, c.ultima_resposta_em DESC NULLS LAST, c.id
   LIMIT v_resta);
END
$fn$;
COMMENT ON FUNCTION ml.retornos_a_fazer(integer) IS 'Workflow 61: os retornos que podem sair agora (na janela da missão de origem e no horário da empresa, até 10 por dia, os mais quentes primeiro) e os que acabaram; nada com o "parar tudo" ou o "pausa os retornos"; a quem só pediu a resposta, só o retorno que a pessoa pediu, vencido (DEC-182, DEC-185, DEC-192, DEC-228, DEC-327, DEC-370, travas 52 e 107); na prospecção encerrada, o fim depois da janela de silêncio, sem esperar a data de um retorno que não vem mais (DEC-437). Em 24, 25 e 31/12 e 1º/01, nada por iniciativa dela (DEC-521, trava 154).';
REVOKE ALL ON FUNCTION ml.retornos_a_fazer(integer) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.retorno_vale(p_relacao bigint)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos
      JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id, ml.estado_geral g
    WHERE g.id AND r.id = p_relacao AND r.aberta AND r.retorno_em <= now() AND NOT r.retornos_parados
      AND r.retornos_feitos < ml.retornos_maximos(r.id)
      AND NOT g.parado AND NOT g.retornos_pausados AND g.numero_no_ar
      AND NOT ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date)   -- DEC-521, trava 154
      AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pessoa_id = r.pessoa_id AND mi.estado <> 'pausada' AND mi.pausada_pela IS NULL
      AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      -- Só um robô respondeu, neste contato ou em outro da pessoa (DEC-370): nada mais a frio.
      AND NOT ml.so_robo_na_pessoa(k.id)
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
      AND (SELECT count(*) FROM ml.mensagens m WHERE m.retorno AND m.parte_de IS NULL AND m.estado IN ('na_fila', 'enviada')
           AND (m.criada_em AT TIME ZONE 'America/Sao_Paulo')::date = (now() AT TIME ZONE 'America/Sao_Paulo')::date) < 10
      -- Quem só pediu a resposta (DEC-312, DEC-327): só o retorno que a pessoa pediu, vencido.
      AND (NOT ml.so_responder_na_marca(k.id)
           OR EXISTS (SELECT 1 FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(k.id) AND p.para_em <= now())));
$fn$;
COMMENT ON FUNCTION ml.retorno_vale(bigint) IS 'O retorno ainda pode sair agora (as mesmas travas da ml.retornos_a_fazer, trava 52; nenhum no contatado, DEC-228; a quem só pediu a resposta, só o que a pessoa pediu, DEC-327, trava 107). Em 24, 25 e 31/12 e 1º/01, nada por iniciativa dela (DEC-521, trava 154).';
REVOKE ALL ON FUNCTION ml.retorno_vale(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.retomadas_a_fazer(p_limite integer)
RETURNS TABLE(retomada_id bigint, acao text, contato_id bigint, missao_id bigint, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; x record; v_txt text; v_fila bigint;
BEGIN
  -- O que para: quem saiu (o "pare" vale para todas as marcas, trava 1), foi esquecido, respondeu depois do evento (menos
  -- o check-in, que continua até o 30º dia), tem reunião (a retomada), passou do prazo, ou o touch point desligou.
  -- A clínica que quer cancelar ou parou de usar e respondeu: o Jean é avisado (a conversa fica na "Ler conversa").
  FOR x IN
    WITH u AS (
  UPDATE ml.retomadas r SET estado = CASE WHEN s.motivo IN ('prazo', 'tres_contatos') THEN 'fim' ELSE 'parada' END, motivo = s.motivo, acabou_em = now()
  FROM (SELECT r2.id, CASE
          WHEN k.id IS NULL OR k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
            OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
            OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN 'saiu'
          WHEN r2.gatilho <> 'cliente.golive'
            AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= r2.evento_em) THEN 'respondeu'
          WHEN NOT ml.caso_de_cliente(r2.gatilho)
            AND EXISTS (SELECT 1 FROM ml.reservas v WHERE v.contato_id = k.id AND (v.estado = 'confirmada' OR (v.estado = 'esperando' AND v.vence_em > now()))) THEN 'reuniao'
          WHEN now() > ml.prazo_sem_os_dias_parados(r2.evento_em, ml.prazo_do_caso(r2.gatilho)) THEN 'prazo'
          -- A vez que já escreveu o que pode (o <marca>.retomada desligado depois da 1ª) acaba aqui (DEC-276).
          WHEN r2.passo >= ml.vezes_do_caso(r2.marca, r2.gatilho) THEN 'tres_contatos'
          WHEN NOT ml.retomada_ligada(r2.marca, r2.gatilho) THEN 'desligada'
        END AS motivo
        FROM ml.retomadas r2 LEFT JOIN ml.contatos k ON k.id = r2.contato_id
        WHERE r2.estado IN ('esperando', 'ativa')) s
  WHERE r.id = s.id AND s.motivo IS NOT NULL
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.motivo
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id
    WHERE u.motivo = 'respondeu' AND u.gatilho IN ('cliente.cancelamento', 'cliente.parou') ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, NULL, NULL) || '{"respondeu": true}')::text;
    RETURN NEXT;
  END LOOP;
  DELETE FROM ml.retomadas WHERE acabou_em < now() - interval '6 months';
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- O contato da missão permanente que esperava a outra conversa do número acabar volta a ficar ativo quando o número
  -- fica livre (DEC-031): a outra conversa da permanente fica inativa depois de 7 dias sem mensagem (ml.limpar_permanente).
  UPDATE ml.contatos k SET ativo = true
  FROM ml.retomadas r, ml.missoes mi
  WHERE r.contato_id = k.id AND r.estado IN ('esperando', 'ativa') AND mi.id = k.missao_id AND mi.permanente AND NOT k.ativo
    AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id);
  -- O começo: o aviso ao Jean, na hora (fora da janela também; o contato espera a janela), nos casos que avisam. A vez
  -- que já foi no aviso do lead novo da mesma pessoa e marca (ou vai, com o lead ainda na fila) não avisa de novo: o
  -- Jean recebe um aviso por pessoa (DEC-285). A avisada_em fica marcada nos dois casos.
  FOR x IN
    WITH c AS (
      SELECT r.id FROM ml.retomadas r
      WHERE r.estado = 'esperando' AND r.comeca_em <= now() AND ml.retomada_ligada(r.marca, r.gatilho)
      ORDER BY r.id FOR UPDATE SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET estado = 'ativa',
        avisada_em = CASE WHEN r.gatilho IN ('onboarding.parado', 'teste.acabando', 'whatsapp.caiu', 'cliente.golive', 'cobranca.atrasada',
                                             'ficha.concluida', 'chat.iniciado')
                          THEN NULL ELSE now() END
      FROM c WHERE r.id = c.id
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.avisada_em
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero, k.ativo AS k_ativo
    FROM u JOIN ml.contatos k ON k.id = u.contato_id WHERE u.avisada_em IS NOT NULL AND NOT ml.vez_no_aviso_do_lead(u.id) ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    -- Quantas vezes ela vai escrever (1 só com a entrada; 3 com a retomada), para o aviso dizer o certo (DEC-276).
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, NOT x.k_ativo, NULL)
                || jsonb_build_object('vezes', ml.vezes_do_caso(x.marca, x.gatilho)))::text;
    RETURN NEXT;
  END LOOP;
  -- Nos dias sem iniciativa (DEC-521), só a mensagem à clínica espera: o Jean sabe no dia, uma vez por caso, do WhatsApp
  -- que caiu e não voltou em 1 hora e da mensalidade em aberto. O 97 já tem de ter dito que o caso continua (DEC-439).
  IF ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
    FOR x IN
      WITH u AS (
        UPDATE ml.retomadas r SET detalhe = r.detalhe || '{"avisado_no_dia_parado": true}'
        FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
        WHERE k.id = r.contato_id AND r.estado = 'ativa' AND r.passo < ml.vezes_do_caso(r.marca, r.gatilho)
          AND (r.gatilho = 'cobranca.atrasada' OR (r.gatilho = 'whatsapp.caiu' AND r.evento_em <= now() - interval '1 hour'))
          AND NOT r.detalhe ? 'avisado_no_dia_parado' AND r.estado_rxsync IS DISTINCT FROM 'esperando'
          AND ml.retomada_ligada(r.marca, r.gatilho) AND mi.estado = 'em_andamento'
          AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
        RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe
      )
      SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id ORDER BY u.id
    LOOP
      retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
      detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, NULL) || '{"dia_parado": true}')::text;
      RETURN NEXT;
    END LOOP;
  END IF;
  -- As vezes: na janela da missão e do contato, com o contato ativo (o número que conversa noutra marca espera), sem nada
  -- da pessoa na fila nem pausa; a vez conta no momento em que sai daqui. A cobrança vai à fila aqui, sem a IA.
  FOR x IN
    WITH c AS (
      SELECT r.id FROM ml.retomadas r
        JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
      WHERE r.estado = 'ativa' AND r.passo < ml.vezes_do_caso(r.marca, r.gatilho) AND r.proximo_em <= now()
        AND ml.retomada_ligada(r.marca, r.gatilho)
        -- O chat do site tem a vez dele, de minuto em minuto e fora da janela (ml.chats_a_fazer, o 93, DEC-284).
        AND r.gatilho <> 'chat.iniciado'
        -- Os dias sem iniciativa (DEC-521, trava 154): só a primeira vez de quem pediu o contato pelo formulário.
        AND (NOT ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date) OR (r.gatilho = 'formulario.enviado' AND r.passo = 0))
        AND k.ativo AND k.pausado_em IS NULL AND mi.estado = 'em_andamento' AND mi.pausada_pela IS NULL
        AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
        -- Nada da pessoa na fila, em qualquer contato dela na marca (DEC-285).
        AND NOT ml.numero_tem_fila(k.id)
        -- Uma vez por pessoa na rodada (o número dentro da marca, DEC-285): a outra fica para a próxima (a primeira põe
        -- algo na fila). A vez do chat não conta aqui (DEC-285, correção): ela não sai por esta lista, e antes podia
        -- segurar a vez de outra entrada da pessoa até acabar.
        AND NOT EXISTS (SELECT 1 FROM ml.retomadas r3 JOIN ml.contatos k3 ON k3.id = r3.contato_id
                        WHERE k3.numero_hmac = k.numero_hmac AND k3.marca IS NOT DISTINCT FROM k.marca
                          AND r3.id <> r.id AND r3.estado = 'ativa'
                          AND r3.proximo_em <= now() AND (r3.proximo_em, r3.id) < (r.proximo_em, r.id)
                          AND r3.passo < ml.vezes_do_caso(r3.marca, r3.gatilho) AND ml.retomada_ligada(r3.marca, r3.gatilho)
                          AND r3.gatilho <> 'chat.iniciado')
      ORDER BY r.proximo_em, r.id LIMIT GREATEST(COALESCE(p_limite, 5), 0) FOR UPDATE OF r SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET passo = r.passo + 1, ultima_vez_em = now(),
        estado = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN 'fim' ELSE r.estado END,
        motivo = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN 'tres_contatos' END,
        acabou_em = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN now() END,
        -- A retomada e o onboarding: o 2º no dia útil seguinte; o 3º, o último, no 4º dia depois do evento. O WhatsApp:
        -- o 2º 1 hora depois. O check-in: o 2º no 30º dia do go-live.
        proximo_em = CASE WHEN r.gatilho = 'whatsapp.caiu' THEN now() + interval '1 hour'
                          WHEN r.gatilho = 'cliente.golive' THEN r.evento_em + interval '30 days'
                          ELSE CASE r.passo + 1 WHEN 1 THEN ml.somar_dias_uteis(now(), 1)
                                                WHEN 2 THEN GREATEST(ml.somar_dias_uteis(now(), 1), r.evento_em + interval '3 days') END END
      FROM c WHERE r.id = c.id
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.passo
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id ORDER BY u.id
  LOOP
    retomada_id := x.id; contato_id := x.contato_id; missao_id := x.k_missao;
    IF x.gatilho = 'cobranca.atrasada' THEN
      -- A cobrança: só o texto aprovado, sem a IA (trava 85); sem ele, nada sai e o Jean é avisado.
      v_txt := ml.texto_da_cobranca(x.marca, x.detalhe);
      IF v_txt IS NULL THEN
        UPDATE ml.retomadas SET estado = 'parada', motivo = 'sem_texto', acabou_em = now() WHERE id = x.id;
      ELSE
        v_fila := ml.enfileirar_resposta(x.contato_id, v_txt, 'texto');
        PERFORM ml.marcar_iniciativa(v_fila, 'cobranca');
      END IF;
      -- O Jean já soube no dia parado: de novo, só se a cobrança não saiu (DEC-521).
      CONTINUE WHEN v_txt IS NOT NULL AND x.detalhe ? 'avisado_no_dia_parado';
      acao := 'aviso';
      detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, v_txt IS NOT NULL)::text;
      RETURN NEXT;
      CONTINUE;
    END IF;
    acao := 'contato'; detalhe := NULL;
    RETURN NEXT;
    -- O WhatsApp que não voltou depois da 2ª vez: o aviso ao Jean, junto.
    IF x.gatilho = 'whatsapp.caiu' AND x.passo >= 2 AND NOT x.detalhe ? 'avisado_no_dia_parado' THEN
      acao := 'aviso';
      detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, NULL)::text;
      RETURN NEXT;
    END IF;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.retomadas_a_fazer(integer) IS 'Workflow 61 (DEC-267: as vezes pela marca; DEC-276: as entradas do RXSync e as boas-vindas, sem aviso, e quantas vezes no aviso; DEC-277: a cobrança marcada como iniciativa; DEC-284: o chat do site só para aqui, a vez dele é da ml.chats_a_fazer; DEC-285: o começo que já foi no aviso do lead novo não avisa de novo, e o "nada na fila" e a "uma por rodada" pelo número dentro da marca): para a retomada ou o caso que deve parar (sempre); com o touch point ligado, os avisos ao Jean e as vezes que saem agora, na janela: a retomada (até 3 em 5 dias, trava 75, DEC-260) e os casos das clínicas (seção 7.7, DEC-266), com a cobrança na fila pelo texto aprovado (trava 85). Em 24, 25 e 31/12 e 1º/01, nada por iniciativa dela (DEC-521, trava 154).';
REVOKE ALL ON FUNCTION ml.retomadas_a_fazer(integer) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.mensagens_pedidas_a_enfileirar()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE g ml.estado_geral; p ml.mensagens_pedidas; k ml.contatos; mi ml.missoes; v_txt text; v_motivo text; n integer := 0;
BEGIN
  -- O que aconteceu com a mensagem que foi à fila: saiu (enviada), foi tirada (descartada, com o motivo dela: o "pare",
  -- a iniciativa velha, a missão encerrada...) ou ficou retida; a que sumiu (o contato apagado) conta como descartada.
  UPDATE ml.mensagens_pedidas q SET
    estado = CASE WHEN f.id IS NULL THEN 'descartada' WHEN f.estado = 'enviada' THEN 'enviada' WHEN f.estado = 'retida' THEN 'retida' ELSE 'descartada' END,
    motivo = CASE WHEN f.id IS NULL THEN 'apagada' WHEN f.estado = 'enviada' THEN NULL ELSE COALESCE(f.motivo, 'sem_motivo') END,
    acabou_em = now()
  FROM ml.mensagens_pedidas q2 LEFT JOIN ml.mensagens f ON f.id = q2.mensagem_id
  WHERE q.id = q2.id AND q2.estado = 'na_fila' AND (f.id IS NULL OR f.estado <> 'na_fila');
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  FOR p IN SELECT * FROM ml.mensagens_pedidas WHERE estado = 'esperando' ORDER BY id LIMIT 20 FOR UPDATE SKIP LOCKED LOOP
    SELECT * INTO k FROM ml.contatos WHERE id = p.contato_id;
    SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
    v_txt := ml.texto_do_modelo(p.marca, p.modelo);
    v_motivo := CASE
      WHEN k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
        OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
        OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.estado = 'saiu')
        OR EXISTS (SELECT 1 FROM ml.nao_responder x WHERE x.numero_hmac = k.numero_hmac) THEN 'saiu'
      -- O desligado para (também o "parar tudo" e o "tudo" da empresa, que desligam os touch points dela).
      WHEN NOT ml.touch_point_ligado(p.marca || '.mensagem_pedido') OR NOT ml.touch_point_ligado(p.marca || '.conhecimento') THEN 'desligada'
      WHEN v_txt IS NULL THEN 'sem_texto'
      WHEN now() > ml.prazo_sem_os_dias_parados(p.recebida_em, interval '2 days') THEN 'prazo'
    END;
    IF v_motivo IS NOT NULL THEN
      UPDATE ml.mensagens_pedidas SET estado = 'parada', motivo = v_motivo, acabou_em = now() WHERE id = p.id;
      CONTINUE;
    END IF;
    -- Espera: o número fora do ar, a janela da missão e do contato, o contato ativo e livre, nada da pessoa na fila em
    -- nenhum contato dela na marca (nem os balões de um envio saindo, DEC-285). O que ela faz porque o negócio pediu é
    -- iniciativa dela (DEC-026).
    CONTINUE WHEN ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date)   -- DEC-521, trava 154
      OR NOT g.numero_no_ar OR NOT k.ativo OR k.pausado_em IS NOT NULL OR mi.estado <> 'em_andamento' OR mi.pausada_pela IS NOT NULL
      OR NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now())
      OR ml.numero_tem_fila(k.id);
    UPDATE ml.mensagens_pedidas SET estado = 'na_fila', acabou_em = now(),
      mensagem_id = ml.enfileirar_resposta(k.id, v_txt, 'texto') WHERE id = p.id;
    PERFORM ml.marcar_iniciativa((SELECT x.mensagem_id FROM ml.mensagens_pedidas x WHERE x.id = p.id), 'pedida');
    n := n + 1;
  END LOOP;
  DELETE FROM ml.mensagens_pedidas WHERE recebida_em < now() - interval '30 days';
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.mensagens_pedidas_a_enfileirar() IS 'Workflow 93, a cada minuto: o pedido na fila conta o que aconteceu com a mensagem (enviada, descartada com o motivo, retida, DEC-285); a mensagem pedida (DEC-274) vai à fila na janela da missão e do contato, com o contato ativo e nada da pessoa na fila na marca (DEC-285); a de mais de 2 dias, a do touch point desligado, a sem o modelo e a de quem saiu param; o 22 manda com as conferências de sempre; a mensagem vai marcada como iniciativa (DEC-277). Em 24, 25 e 31/12 e 1º/01, nada por iniciativa dela (DEC-521, trava 154).';
REVOKE ALL ON FUNCTION ml.mensagens_pedidas_a_enfileirar() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.contatos_para_lembrar()
RETURNS TABLE(contato_id bigint)
LANGUAGE sql
STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT k.id FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE NOT ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date)   -- DEC-521, trava 154
    AND k.ativo AND k.estado = 'contatado' AND mi.estado = 'em_andamento' AND mi.pausada_pela IS NULL
    -- A prospecção só com o retorno a frio que o Jean ligou na missão (DEC-183).
    AND (mi.papel = 'orcamento' OR (mi.papel = 'prospeccao' AND mi.retorno_a_frio))
    AND (mi.prazo_decisao IS NULL OR mi.prazo_decisao >= (now() AT TIME ZONE 'America/Sao_Paulo')::date)
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada')
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
    AND (SELECT count(*) FROM ml.mensagens s WHERE s.contato_id = k.id AND s.estado = 'enviada') = 1
    -- No orçamento, entre 2 e 3 dias depois; na prospecção, de 3 a 5 dias úteis depois da abertura (DEC-183). O 23, uma
    -- vez por dia, pergunta à IA uma vez só; se ela não quis lembrar, fica assim.
    AND CASE WHEN mi.papel = 'orcamento' THEN
          (SELECT max(s.enviada_em) FROM ml.mensagens s WHERE s.contato_id = k.id AND s.estado = 'enviada')
          BETWEEN now() - interval '3 days' - make_interval(days => ml.dias_parados_ate((now() AT TIME ZONE 'America/Sao_Paulo')::date)) AND now() - interval '2 days'
        ELSE
          (SELECT ml.somar_dias_uteis(max(s.enviada_em), 3) <= now() AND ml.somar_dias_uteis(max(s.enviada_em), 5) > now() - make_interval(days => ml.dias_parados_ate((now() AT TIME ZONE 'America/Sao_Paulo')::date))
           FROM ml.mensagens s WHERE s.contato_id = k.id AND s.estado = 'enviada')
          AND NOT EXISTS (SELECT 1 FROM ml.mensagens d WHERE d.contato_id = k.id AND d.direcao = 'saida' AND d.lote_id IS NULL
                            AND d.estado = 'descartada' AND d.motivo = 'lembrete_velho')
        END
  ORDER BY k.id;
$fn$;
COMMENT ON FUNCTION ml.contatos_para_lembrar() IS 'Workflow 23: o orçamento, 2 a 3 dias depois da primeira mensagem sem resposta; a prospecção com o retorno a frio ligado, de 3 a 5 dias úteis depois (DEC-031, DEC-104, DEC-183). Em 24, 25 e 31/12 e 1º/01, nada por iniciativa dela (DEC-521, trava 154). O lembrete que venceria neles sai no próximo dia útil.';
REVOKE ALL ON FUNCTION ml.contatos_para_lembrar() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.frente_abre_lote(p_frente bigint)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.frente_trabalha(p_frente)
     AND NOT ml.feriado_nacional((now() AT TIME ZONE 'America/Sao_Paulo')::date)
     AND NOT ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date)
     AND NOT COALESCE((SELECT f.pausada_analista_em IS NOT NULL AND f.pausada_ate > (now() AT TIME ZONE 'America/Sao_Paulo')::date
                       FROM ml.frentes f WHERE f.id = p_frente), false);
$fn$;
COMMENT ON FUNCTION ml.frente_abre_lote(bigint) IS 'A frente pode pesquisar e abrir o lote do dia: trabalha, não está na pausa da Analista, que vale até a data, e hoje não é feriado nacional (DEC-280, DEC-501, trava 60, trava 66, trava 126). Nem em 24 e 31/12 (DEC-521, trava 154).';
REVOKE ALL ON FUNCTION ml.frente_abre_lote(bigint) FROM PUBLIC;

-- ---------- A saudação da abertura que o Jean soltou ----------
-- A abertura segurada volta à fila e já troca o "bom dia" pela hora do envio (DEC-515); faltava a que ele solta pela
-- mensagem (o "soltar_mensagem"), que saía com a saudação de quando foi escrita. O recado dele fica como ele escreveu.
CREATE OR REPLACE FUNCTION ml.fila_para_enviar(p_limite integer, p_dados_jean text[])
RETURNS TABLE(mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint, entrada_id bigint)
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
  v_jean boolean;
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
             -- Só o recado do Jean segurou o 21 enquanto saía (DEC-346): os balões dela não pedem outra resposta.
             -- A abertura em que só chegou resposta automática também o segurou (DEC-515).
             AND (EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = x.lote_id AND l.tipo = 'recado')
                  OR ml.abertura_com_automatica(x.contato_id) = x.id)
             AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id)
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = x.id AND p.estado = 'na_fila')
           ORDER BY x.id
           FOR UPDATE OF x SKIP LOCKED LOOP
    UPDATE ml.mensagens SET baloes_conferidos_em = now() WHERE id = h.id;
    -- A mais nova que a fixa não respondeu, também a que chegou pouco antes do primeiro balão (o 21 esperava o silêncio
    -- e parou quando os balões começaram); só se nenhuma resposta da IA veio depois dela.
    v_entrada := (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = h.contato_id AND e.direcao = 'entrada'
                    AND e.criada_em >= h.enviada_em - interval '10 minutes' AND NOT ml.tratada_pela_fixa(e.id) AND e.automatica IS NULL);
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
    -- O recado do Jean e a mensagem que ele soltou (DEC-346) saem como ele mandou: as conferências de venda e de saída não
    -- seguram, menos o "sou uma pessoa" (DEC-033) e o emoji (trava 6).
    v_jean := m.liberada_pelo_jean OR EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'recado'
                                                AND NOT EXISTS (SELECT 1 FROM ml.correcoes c WHERE c.lote_id = l.id));
    -- A saudação do começo segue a hora do envio (DEC-515): a abertura escrita de manhã que sai à tarde diz "boa tarde".
    -- O recado do Jean, o que ele soltou e a resposta com as palavras dele (trava 127) saem como ele escreveu.
    -- A abertura que ele soltou é texto do roteiro, não dele: também segue a hora (DEC-521).
    IF (NOT v_jean OR EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = m.lote_id AND l.tipo = 'primeiro'))
       AND NOT m.palavras_do_jean AND m.parte_de IS NULL AND m.tipo = 'texto' THEN
      v_texto := ml.saudacao_da_hora(m.texto, now());
      IF v_texto IS DISTINCT FROM m.texto THEN
        UPDATE ml.mensagens SET texto = v_texto, texto_aprovado = CASE WHEN m.lote_id IS NULL THEN texto_aprovado ELSE COALESCE(texto_aprovado, m.texto) END
        WHERE id = m.id;
        m.texto := v_texto;
      END IF;
    END IF;
    -- O envio em balões (DEC-271): a primeira mensagem, o recado e a rodada nova com mais de uma linha saem um balão por
    -- linha; este leva a primeira, e as outras ficam na fila, como partes, cada uma depois de um intervalo de pessoa.
    IF ml.separar_abertura(m.id) THEN
      SELECT x.texto, x.estado, x.motivo INTO m.texto, m.estado, m.motivo FROM ml.mensagens x WHERE x.id = m.id;
      -- A primeira mensagem que ainda se apresentaria duas vezes fica retida (DEC-314, trava 96): não sai.
      IF m.estado = 'retida' THEN
        RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, ml.aviso_da_retida(m.id, m.motivo), k.missao_id, k.id, NULL::bigint;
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
    IF v_jean THEN
      v_venda := '{}';
      cs := CASE WHEN COALESCE(cs->'motivos', '[]'::jsonb) ?| ARRAY['se_diz_humana', 'emoji']
                 THEN jsonb_build_object('ok', false, 'motivos', (SELECT jsonb_agg(x) FROM jsonb_array_elements_text(cs->'motivos') x
                                                                  WHERE x IN ('se_diz_humana', 'emoji')))
                 ELSE '{"ok": true}'::jsonb END;
    END IF;
    IF cardinality(v_venda) > 0 THEN
      cs := jsonb_build_object('ok', false, 'motivos', COALESCE(cs->'motivos', '[]'::jsonb) || to_jsonb(v_venda));
    END IF;
    IF NOT (cs->>'ok')::boolean THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = (CASE WHEN cs->'motivos' ? 'se_diz_humana' THEN 'se_diz_humana' WHEN cs->'motivos' ? 'emoji' THEN 'emoji' ELSE cs->'motivos'->>0 END) WHERE id = m.id;
      -- As outras partes da mesma resposta (DEC-127) não saem sem ela: ficam retidas também.
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'parte_retida'
      WHERE contato_id = m.contato_id AND estado = 'na_fila' AND id <> m.id
        AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
      -- O aviso leva o motivo, a mensagem e o "pode" que a solta (DEC-346).
      RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, ml.aviso_da_retida(m.id, (CASE WHEN cs->'motivos' ? 'se_diz_humana' THEN 'se_diz_humana' WHEN cs->'motivos' ? 'emoji' THEN 'emoji' ELSE cs->'motivos'->>0 END)), k.missao_id, k.id, NULL::bigint;
      CONTINUE;
    END IF;
    UPDATE ml.mensagens SET tentativas = tentativas + 1, tentou_em = now(), enviando_em = now() WHERE id = m.id;
    RETURN QUERY SELECT m.id, 'enviar'::text, k.numero, m.texto, NULL::text, k.missao_id, k.id, NULL::bigint;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.fila_para_enviar(integer, text[]) IS 'O 22 a cada minuto: o que sai agora, com a ordem, as travas e as conferências; a resposta automática no meio da abertura não tira os balões, e a saudação segue a hora do envio (DEC-515). A abertura solta pelo Jean também sai com a saudação da hora (DEC-521).';
REVOKE ALL ON FUNCTION ml.fila_para_enviar(integer, text[]) FROM PUBLIC;

-- ---------- 4. As datas nunca caem nesses dias ----------
CREATE OR REPLACE FUNCTION ml.retorno_fora_do_dia_parado()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  NEW.retorno_em := ml.depois_do_dia_sem_iniciativa(NEW.retorno_em);
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.retorno_fora_do_dia_parado() IS 'Gatilho da ml.relacoes: o retorno que venceria em 24, 25 ou 31/12 ou 1º/01 vence no próximo dia útil, venha a data de onde vier (DEC-521, trava 154).';
REVOKE ALL ON FUNCTION ml.retorno_fora_do_dia_parado() FROM PUBLIC;
DROP TRIGGER IF EXISTS zz_retorno_fora_do_dia_parado ON ml.relacoes;
CREATE TRIGGER zz_retorno_fora_do_dia_parado BEFORE INSERT OR UPDATE OF retorno_em ON ml.relacoes
  FOR EACH ROW WHEN (NEW.retorno_em IS NOT NULL) EXECUTE FUNCTION ml.retorno_fora_do_dia_parado();

CREATE OR REPLACE FUNCTION ml.retomada_fora_do_dia_parado()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  -- O chat do site e a primeira vez de quem pediu o contato pelo formulário respondem a quem chamou: não mudam.
  IF NEW.gatilho = 'chat.iniciado' OR (NEW.gatilho = 'formulario.enviado' AND NEW.passo = 0) THEN RETURN NEW; END IF;
  NEW.proximo_em := ml.depois_do_dia_sem_iniciativa(NEW.proximo_em);
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.retomada_fora_do_dia_parado() IS 'Gatilho da ml.retomadas: a vez que venceria em 24, 25 ou 31/12 ou 1º/01 vence no próximo dia útil, menos o chat do site e a primeira a quem pediu o contato pelo formulário (DEC-521, trava 154).';
REVOKE ALL ON FUNCTION ml.retomada_fora_do_dia_parado() FROM PUBLIC;
-- Sem a lista de colunas: o cadastro_parado_24_horas muda o proximo_em num UPDATE que não o cita.
DROP TRIGGER IF EXISTS zz_retomada_fora_do_dia_parado ON ml.retomadas;
CREATE TRIGGER zz_retomada_fora_do_dia_parado BEFORE INSERT OR UPDATE ON ml.retomadas
  FOR EACH ROW WHEN (NEW.proximo_em IS NOT NULL) EXECUTE FUNCTION ml.retomada_fora_do_dia_parado();

-- ---------- 5. O que já estava marcado para esses dias ----------
UPDATE ml.relacoes SET retorno_em = retorno_em
WHERE retorno_em >= now() - interval '1 day' AND ml.dia_sem_iniciativa((retorno_em AT TIME ZONE 'America/Sao_Paulo')::date);
UPDATE ml.retomadas SET proximo_em = proximo_em
WHERE estado IN ('esperando', 'ativa') AND proximo_em >= now() - interval '1 day'
  AND ml.dia_sem_iniciativa((proximo_em AT TIME ZONE 'America/Sao_Paulo')::date);
