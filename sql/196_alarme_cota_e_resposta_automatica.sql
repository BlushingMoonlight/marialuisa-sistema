-- 196_alarme_cota_e_resposta_automatica.sql — Três defeitos vistos na empresa de agentes em 14 e 15/12/2026 (DEC-422 a
-- DEC-425; travas 126, 128 e 129). Travado (trava 67): cita o teto de verba.
-- Quem usa: o 06 (a ml.verba_livre(true), que avisa), o 05 (a ml.verba_livre_agora), o 01 (a
-- ml.vigiar_falhas_e_comandos), o 22 (a ml.liberar_envio e a ml.reservar_envio, pela ml.contar_abordagem), o 21 (a
-- ml.marcar_so_robo e a ml.desmarcar_so_robo, com o sinal de pessoa da IA) e o 30 (a ml.quando_foi, pela ml.contexto_do_aviso).
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS, DROP FUNCTION IF EXISTS e CREATE OR REPLACE.
-- Apaga dado: não.
--
-- O que é: em 4 partes.
--   1. O alarme do teto de verba que se perdia (DEC-422, trava 128): a ml.verba_livre() marcava o corte e dizia "avisar"
--      a quem chamasse primeiro; o 70, o 76 e o 83 chamam a mesma função e não avisam, então, quando um deles chegava
--      antes do 06, a marca ficava gasta e o 06 nunca mandava o e-mail. Agora a marca do corte e a do alarme são duas: só
--      o 06 (a ml.verba_livre(true)) avisa e marca o alarme como dado, e o 01, de hora em hora, avisa o corte que ficou
--      sem alarme por mais de 5 minutos. O 05, quando a verba volta, tira as duas.
--   2. A cota repartida entre as frentes (DEC-423, trava 126): as 5 abordagens de cada horário vão por vez entre as
--      frentes que têm primeira mensagem esperando; uma frente só pega mais uma quando nenhuma outra frente que espera tem
--      menos do que ela no horário. Continua no máximo 5 por horário e 15 por dia.
--   3. A resposta automática (DEC-424, trava 129): a mensagem de ausência e a de saudação do WhatsApp Business (o texto
--      que a empresa deixa pronto e o aplicativo manda sozinho) é reconhecida pelo banco, mesmo que a IA não veja: conta
--      como robô (DEC-370), a resposta dela não sai já na primeira, e ela espera a resposta de uma pessoa. Só conta com
--      as três coisas juntas: o texto pronto de empresa (padrões ancorados, nunca com "?"), a hora (até 5 minutos depois
--      de uma mensagem dela, ou a primeira entrada depois da abertura) e nenhum sinal de pessoa da IA (perguntou se é IA,
--      interesse, lead, quer fechar, proposta, pediu para sair).
--   4. A data nos avisos ao Jean (DEC-425): "hoje" ou a data ("em 13/12"), nunca "ontem" nem "há 3 dias".
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O alarme do teto de verba ----------
ALTER TABLE ml.verba ADD COLUMN IF NOT EXISTS avisada text CHECK (avisada IN ('dia', 'mes'));
COMMENT ON COLUMN ml.verba.avisada IS 'O teto (dia ou mes) cujo alarme já foi ao Jean neste corte (DEC-422, trava 128); vazio, o alarme do corte de agora ainda não saiu. Sai junto com a marca do corte.';

-- O 06 (p_avisa true) e os outros (o 70, o 76, o 83, sem avisar), antes de chamar a IA. O corte se marca uma vez (a linha
-- do diário), por quem chegar primeiro; o "avisar" volta verdadeiro só ao 06, uma vez por corte, e fica marcado.
DROP FUNCTION IF EXISTS ml.verba_livre();
CREATE OR REPLACE FUNCTION ml.verba_livre(p_avisa boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v ml.verba; c jsonb; v_corta text; v_avisar boolean := false;
BEGIN
  -- A linha travada: duas chamadas ao mesmo tempo não marcam nem avisam duas vezes.
  SELECT * INTO v FROM ml.verba WHERE id FOR UPDATE;
  c := ml.verba_conta();
  v_corta := c->>'corta';
  IF v_corta IS NOT NULL AND v.cortada IS DISTINCT FROM v_corta THEN
    UPDATE ml.verba SET cortada = v_corta, cortada_em = now() WHERE id;
    INSERT INTO ml.diario (papel, operacao, resultado, resumo) VALUES ('n8n', 'teto', 'cortou', 'teto_do_' || v_corta);
  END IF;
  IF COALESCE(p_avisa, false) AND v_corta IS NOT NULL AND v.avisada IS DISTINCT FROM v_corta THEN
    UPDATE ml.verba SET avisada = v_corta WHERE id;
    v_avisar := true;
  END IF;
  RETURN (c - 'corta') || jsonb_build_object('ok', v_corta IS NULL, 'motivo', CASE WHEN v_corta IS NOT NULL THEN 'teto_do_' || v_corta END,
    'avisar', v_avisar);
END
$fn$;
COMMENT ON FUNCTION ml.verba_livre(boolean) IS 'Antes de chamar a IA: o gasto do dia e do mês em reais, pelo diário, somando as duas empresas, e se um teto cortou (DEC-225, trava 62). Só o 06 passa true e recebe o avisar, uma vez por corte; o 70, o 76 e o 83 leem sem gastar o alarme (DEC-422, trava 128).';
REVOKE ALL ON FUNCTION ml.verba_livre(boolean) FROM PUBLIC;

-- O 05: a do sql/063, que também tira a marca do alarme quando o corte acaba.
CREATE OR REPLACE FUNCTION ml.verba_livre_agora()
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v ml.verba;
BEGIN
  SELECT * INTO v FROM ml.verba WHERE id FOR UPDATE;
  IF ml.verba_conta()->>'corta' IS NOT NULL THEN RETURN false; END IF;
  IF v.cortada IS NOT NULL OR v.avisada IS NOT NULL THEN
    UPDATE ml.verba SET cortada = NULL, cortada_em = NULL, avisada = NULL WHERE id;
    IF v.cortada IS NOT NULL THEN
      INSERT INTO ml.diario (papel, operacao, resultado, resumo) VALUES ('n8n', 'teto', 'voltou', 'teto_do_' || v.cortada);
    END IF;
  END IF;
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.verba_livre_agora() IS 'Workflow 05: true quando a verba está livre pela conta de agora; o corte que acabou sai da marca, com a do alarme (DEC-422), e ganha a linha "voltou" no diário; com o teto cortando, nada se grava (DEC-225).';
REVOKE ALL ON FUNCTION ml.verba_livre_agora() FROM PUBLIC;

-- O 01, de hora em hora: a do sql/193, com o teto que cortou sem o alarme ter saído.
CREATE OR REPLACE FUNCTION ml.vigiar_falhas_e_comandos()
RETURNS TABLE (evento text, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  f       record;
  v_qtos  integer;
BEGIN
  -- Voltou a funcionar só quando o caminho da falha rodou bem 3 vezes seguidas depois dela, sem ela no meio (DEC-405,
  -- DEC-412): a conta é da própria falha, e só o sucesso em que o nó dela rodou soma. Uma vez só: fecha no UPDATE.
  FOR f IN UPDATE ml.falhas fa SET resolvida_em = now()
           WHERE fa.resolvida_em IS NULL AND fa.workflow_nome ~ '^[0-9]{2} - ' AND fa.sucessos_seguidos >= 3
           RETURNING fa.workflow_nome, fa.tipo, fa.no LOOP
    IF f.workflow_nome NOT LIKE '30 - %' THEN
      evento := 'falha_voltou';
      detalhe := left(f.workflow_nome || ' (' || f.tipo || ')' || CASE WHEN f.no <> '' THEN ' no nó ' || f.no ELSE '' END, 200);
      RETURN NEXT;
    END IF;
  END LOOP;
  -- A do próprio 30 nunca avisa (DEC-038; o e-mail da falha nova é do 01, DEC-402): fecha em silêncio, como antes.
  UPDATE ml.falhas SET resolvida_em = now()
  WHERE resolvida_em IS NULL AND workflow_nome LIKE '30 - %' AND ultima_em <= now() - interval '5 hours 55 minutes';
  -- A que se repetiu depois do último aviso, que foi há 6 horas ou mais, continua (DEC-162), com o nó (DEC-234). A que
  -- não se repete fica aberta e calada até o caminho dela rodar bem (DEC-405, DEC-412).
  FOR f IN UPDATE ml.falhas SET avisada_em = now()
           WHERE resolvida_em IS NULL AND ultima_em > COALESCE(avisada_em, primeira_em)
             AND COALESCE(avisada_em, primeira_em) <= now() - interval '5 hours 55 minutes'
           RETURNING workflow_nome, tipo, vezes, no LOOP
    IF f.workflow_nome NOT LIKE '30 - %' THEN
      evento := 'falha_continua';
      detalhe := left(f.workflow_nome || ' (' || f.tipo || ') ' || f.vezes || ' vezes'
                      || CASE WHEN f.no <> '' THEN ', no nó ' || f.no ELSE '' END, 200);
      RETURN NEXT;
    END IF;
  END LOOP;
  -- Os comandos da última hora: passou de 20, avisa no máximo uma vez por hora (DEC-163).
  SELECT count(*) INTO v_qtos FROM ml.comandos c WHERE c.quando > now() - interval '1 hour';
  IF v_qtos > 20 THEN
    INSERT INTO ml.estado_workflows (workflow, chave, valor, atualizado_em)
    VALUES (1, 'aviso_comandos', v_qtos::text, now())
    ON CONFLICT (workflow, chave) DO UPDATE SET valor = EXCLUDED.valor, atualizado_em = EXCLUDED.atualizado_em
      WHERE ml.estado_workflows.atualizado_em <= now() - interval '55 minutes';
    IF FOUND THEN evento := 'comandos_demais'; detalhe := v_qtos::text; RETURN NEXT; END IF;
  END IF;
  -- Os avisos da "Proteger" que ficaram sem chegar ao Jean (DEC-417): o 32 parou no meio da rodada, ou o 30 falhou 5
  -- vezes seguidas. Nunca são mandados de novo (podem ter saído): o 01 diz quantos, uma vez por aviso, por e-mail.
  WITH c AS (UPDATE ml.avisos_da_protecao a SET perdido_contado_em = now()
             WHERE a.perdido_em IS NOT NULL AND a.perdido_contado_em IS NULL RETURNING a.vezes)
  SELECT COALESCE(sum(c.vezes), 0) INTO v_qtos FROM c;
  IF v_qtos > 0 THEN evento := 'protecao_sem_aviso'; detalhe := v_qtos::text; RETURN NEXT; END IF;
  -- O teto de verba que cortou e cujo alarme ainda não saiu (DEC-422, trava 128): o corte marcado por um workflow que não
  -- avisa (o 70, o 76, o 83), ou o 06 que caiu antes de avisar. Espera 5 minutos para o 06 avisar primeiro; depois, o
  -- 01 avisa, uma vez por corte, por e-mail (a lista dos alarmes do sistema).
  UPDATE ml.verba vb SET avisada = vb.cortada
  WHERE vb.id AND vb.cortada IS NOT NULL AND vb.avisada IS DISTINCT FROM vb.cortada
    AND vb.cortada_em <= now() - interval '5 minutes'
  RETURNING 'teto_do_' || vb.cortada INTO evento;
  IF evento IS NOT NULL THEN detalhe := ''; RETURN NEXT; END IF;
END
$fn$;
COMMENT ON FUNCTION ml.vigiar_falhas_e_comandos() IS 'Workflow 01, de hora em hora: a falha que voltou a funcionar só com 3 sucessos seguidos do caminho dela (DEC-405, DEC-412, trava 125), a que continua (a cada 6 horas, só enquanto se repete; DEC-162, DEC-234) os comandos demais numa hora (DEC-163) e os avisos da Proteger que ficaram sem chegar ao Jean (DEC-417) e o teto de verba que cortou sem o alarme ter saído (DEC-422, trava 128).';
REVOKE ALL ON FUNCTION ml.vigiar_falhas_e_comandos() FROM PUBLIC;

-- ---------- 2. A cota repartida entre as frentes ----------
-- A frente da primeira mensagem da empresa (a missão dela), ou nada.
CREATE OR REPLACE FUNCTION ml.frente_da_mensagem(p_mensagem bigint)
RETURNS bigint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT mi.frente_id FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id JOIN ml.missoes mi ON mi.id = l.missao_id
  WHERE m.id = p_mensagem AND mi.da_empresa;
$fn$;
COMMENT ON FUNCTION ml.frente_da_mensagem(bigint) IS 'A frente da missão da empresa de uma mensagem (DEC-423), ou nada.';
REVOKE ALL ON FUNCTION ml.frente_da_mensagem(bigint) FROM PUBLIC;

-- A vez da frente no horário de agora (DEC-423): a frente da mensagem pode pegar mais uma abordagem só quando nenhuma
-- outra frente que trabalha e tem primeira mensagem esperando (na fila, de um lote primeiro liberado, ainda não contada)
-- tem menos abordagens do que ela neste horário. Assim as 5 do horário vão por vez entre as frentes que esperam, e a
-- frente sozinha usa as 5. Sem frente (a mensagem que não é da empresa), é sempre a vez.
CREATE OR REPLACE FUNCTION ml.vez_da_frente(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH agora AS (SELECT (now() AT TIME ZONE 'America/Sao_Paulo')::date AS dia, ml.horario_de_abordagem(now()) AS hor),
  usadas AS (SELECT mi.frente_id, count(*) AS n
             FROM ml.abordagens a JOIN agora ON a.dia = agora.dia AND a.horario = agora.hor
             JOIN ml.mensagens m ON m.id = a.mensagem_id JOIN ml.lotes l ON l.id = m.lote_id
             JOIN ml.missoes mi ON mi.id = l.missao_id
             WHERE mi.frente_id IS NOT NULL GROUP BY mi.frente_id),
  minha AS (SELECT ml.frente_da_mensagem(p_mensagem) AS f)
  SELECT minha.f IS NULL OR NOT EXISTS (
    SELECT 1 FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id AND l.tipo = 'primeiro' AND l.liberado
    JOIN ml.missoes mi ON mi.id = l.missao_id AND mi.da_empresa AND mi.estado = 'em_andamento'
    WHERE m.estado = 'na_fila' AND m.direcao = 'saida' AND m.parte_de IS NULL
      AND mi.frente_id IS NOT NULL AND mi.frente_id <> minha.f AND ml.frente_trabalha(mi.frente_id)
      AND NOT EXISTS (SELECT 1 FROM ml.abordagens a WHERE a.mensagem_id = m.id)
      AND COALESCE((SELECT u.n FROM usadas u WHERE u.frente_id = mi.frente_id), 0)
          < COALESCE((SELECT u.n FROM usadas u WHERE u.frente_id = minha.f), 0))
  FROM minha;
$fn$;
COMMENT ON FUNCTION ml.vez_da_frente(bigint) IS 'A cota repartida (DEC-423, trava 126): a frente da mensagem pega mais uma abordagem no horário só quando nenhuma outra frente que trabalha e espera tem menos do que ela; sem frente, sempre.';
REVOKE ALL ON FUNCTION ml.vez_da_frente(bigint) FROM PUBLIC;

-- A pergunta da ml.liberar_envio, com a mensagem: o horário cheio (a de sempre) ou fora da vez da frente dela.
CREATE OR REPLACE FUNCTION ml.cota_do_horario_cheia(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.cota_do_horario_cheia() OR NOT ml.vez_da_frente(p_mensagem);
$fn$;
COMMENT ON FUNCTION ml.cota_do_horario_cheia(bigint) IS 'Sem cota de abordagem agora para esta mensagem (DEC-418, DEC-423, trava 126): fora dos horários, as 5 do horário contadas ou fora da vez da frente dela.';
REVOKE ALL ON FUNCTION ml.cota_do_horario_cheia(bigint) FROM PUBLIC;

-- A conta, a do sql/194, com a vez da frente conferida depois da trava (dois envios ao mesmo tempo não passam a vez).
CREATE OR REPLACE FUNCTION ml.contar_abordagem(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_hor text := ml.horario_de_abordagem(now()); v_dia date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  -- Fora dos horários (noite, sábado, domingo), nenhuma abordagem sai, nem a que já foi contada e voltou à fila.
  IF v_hor IS NULL THEN RETURN false; END IF;
  PERFORM pg_advisory_xact_lock(hashtext('ml.abordagens'));
  -- Conferido depois da trava: duas rodadas do 22 com a mesma mensagem não contam duas vezes nem dão erro.
  IF EXISTS (SELECT 1 FROM ml.abordagens WHERE mensagem_id = p_mensagem) THEN RETURN true; END IF;
  IF (SELECT count(*) FROM ml.abordagens WHERE dia = v_dia AND horario = v_hor) >= 5 THEN RETURN false; END IF;
  -- A vez da frente (DEC-423): a frente que já tem mais que outra que espera aguarda a vez dela.
  IF NOT ml.vez_da_frente(p_mensagem) THEN RETURN false; END IF;
  INSERT INTO ml.abordagens (mensagem_id, dia, horario) VALUES (p_mensagem, v_dia, v_hor) ON CONFLICT (mensagem_id) DO NOTHING;
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.contar_abordagem(bigint) IS 'A cota de abordagens novas (DEC-418, trava 126): a primeira mensagem da empresa sai só se o horário de agora (manhã, tarde ou fim da tarde, nos dias úteis) tem menos de 5 e é a vez da frente dela (DEC-423); conta a mensagem uma vez. O que sobra num horário não passa ao seguinte.';
REVOKE ALL ON FUNCTION ml.contar_abordagem(bigint) FROM PUBLIC;

-- A ml.liberar_envio do sql/194, com a vez da frente na cota (ml.cota_do_horario_cheia(m.id)); o resto igual.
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
    -- Quem só pediu a resposta (o pedido do titular, DEC-312, trava 95): nada por iniciativa dela, nem pelo contato de
    -- outra missão da mesma marca com o mesmo número (a pedida, a cobrança, a vez da retomada, o retorno, o lote da
    -- prospecção). A resposta a quem escreveu e a ordem do Jean (o recado, o agradecimento) seguem. O retorno que a
    -- própria pessoa pediu na conversa passa: só o ligado a um pedido válido dela, um por pedido (DEC-327, trava 107).
    ELSIF (m.iniciativa IS NOT NULL OR m.retorno OR (m.lote_id IS NOT NULL AND COALESCE(l.tipo, '') NOT IN ('recado', 'agradecimento')))
          AND EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = m.numero_hmac AND x.so_responder
                        AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
                        AND x.marca IS NOT DISTINCT FROM COALESCE(k.marca, mi.marca))
          AND NOT (m.retorno AND m.iniciativa IS NULL AND m.lote_id IS NULL
                   AND EXISTS (SELECT 1 FROM ml.retornos_pedidos p
                               WHERE p.mensagem_id = COALESCE(m.parte_de, m.id) AND p.contato_id = m.contato_id
                                 AND p.cancelado_em IS NULL)) THEN v_descartar := 'so_responder';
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
  -- O jean.tudo desligado segura tudo do papel 1 (a parte pessoal), menos a ordem do Jean (o recado e o agradecimento),
  -- como a pausa (DEC-308). Os papéis 2, 3 e 4 não passam por aqui.
  IF COALESCE(mi.marca, 'jean') = 'jean' AND COALESCE(mi.papel_negocio, CASE WHEN mi.papel = 'prospeccao' THEN 4 ELSE 1 END) = 1
     AND COALESCE(l.tipo, '') NOT IN ('recado', 'agradecimento') AND NOT ml.touch_point_ligado('jean.tudo') THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'jean_parado');
  END IF;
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
COMMENT ON FUNCTION ml.liberar_envio(bigint) IS 'As travas na hora de enviar: o parar tudo, o jean.tudo no papel 1 (menos a ordem do Jean, DEC-308), o número, o bloqueio, a lista do não responder, quem só pediu a resposta (nada por iniciativa dela, DEC-312, trava 95, menos o retorno que a própria pessoa pediu, um por pedido, DEC-327, trava 107), o lote, a missão, a janela e o horário (menos para a resposta, a ordem do Jean e a parte que continua uma mensagem) e o ritmo da prospecção (o retorno também, menos o parar em), e a cota de abordagens novas da empresa, repartida entre as frentes (DEC-418, DEC-423) (DEC-093, DEC-097, DEC-101, DEC-178, DEC-182, DEC-195); a iniciativa marcada espera a janela também a quem já escreveu (DEC-277).';
REVOKE ALL ON FUNCTION ml.liberar_envio(bigint) FROM PUBLIC;

-- ---------- 3. A resposta automática ----------
-- O texto pronto da mensagem de ausência ou de saudação do WhatsApp Business (o aplicativo manda sozinho o texto que a
-- empresa deixou pronto): 'ausencia', 'saudacao' ou nada. Só frases de empresa, no plural ou impessoais ("não estamos
-- disponíveis", "fora do horário de atendimento", "retornaremos", "seja bem-vindo", "obrigado por entrar em contato");
-- a pessoa que escreve na primeira pessoa ("não estou podendo agora") não cai aqui.
CREATE OR REPLACE FUNCTION ml.resposta_automatica(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    -- Com "?" é uma pessoa perguntando (até "isso é mensagem automática?", que é perguntar se ela é IA): nunca conta.
    WHEN strpos(t, '?') > 0 THEN NULL
    -- A ausência: frases de empresa, ancoradas. "Esta é uma mensagem automática" (a declaração, não a palavra solta);
    -- "fora do horário de atendimento" (não "estou fora do horário"); "não estamos disponíveis"; "estamos ausentes";
    -- "retornaremos assim que possível"; "nosso horário de atendimento é".
    WHEN t ~ '(esta|essa|isto|isso) e uma (mensagem|resposta) automatica'
      OR t ~ '^(mensagem|resposta) automatica\M'
      OR t ~ 'fora do (nosso )?horario de (atendimento|funcionamento)'
      OR t ~ 'fora do (nosso )?expediente'
      OR t ~ 'nao estamos (disponiveis|atendendo|online|on line)'
      OR t ~ 'estamos (ausentes|indisponiveis|fora do escritorio)'
      OR t ~ '(retornaremos|responderemos)( o (seu )?contato| a sua mensagem| sua mensagem)? (assim que (possivel|pudermos)|em breve|o mais (breve|rapido) possivel|no proximo (dia|horario) util)'
      OR t ~ 'em breve (retornaremos|responderemos|entraremos em contato|um de nossos atendentes|uma de nossas atendentes|nossa equipe)'
      OR t ~ 'nosso horario de (atendimento|funcionamento) (e|eh|:)'
      THEN 'ausencia'
    -- A saudação: o boas-vindas e o "obrigado por entrar em contato" (nunca o "obrigado pelo contato" solto, que a pessoa
    -- também escreve).
    WHEN t ~ 'seja(m)? (muito )?bem ?-? ?vind[oa]s? (a|ao|na|no)\M'
      OR t ~ '(obrigad[oa]s?|agradecemos) por entrar em contato (com|conosco)'
      THEN 'saudacao'
  END
  FROM (SELECT regexp_replace(translate(lower(btrim(COALESCE(p_texto, ''))), 'áàâãäéèêëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc'),
                              '\s+', ' ', 'g') AS t) x;
$fn$;
COMMENT ON FUNCTION ml.resposta_automatica(text) IS 'O texto pronto da mensagem de ausência ou de saudação do WhatsApp Business (DEC-424, trava 129): ausencia, saudacao ou nada; só frases de empresa, ancoradas, e nunca com "?". Sozinho não basta: a ml.entrada_automatica confere também a hora.';
REVOKE ALL ON FUNCTION ml.resposta_automatica(text) FROM PUBLIC;

-- A última mensagem do contato é uma resposta automática? O tipo, ou nada. As três coisas juntas (DEC-424, trava 129):
--   - o texto pronto (ml.resposta_automatica, sem "?");
--   - a hora: o aplicativo manda a ausência e a saudação sozinho, assim que recebe a mensagem (com o celular da empresa
--     conectado): a entrada chega até 5 minutos depois de uma mensagem dela que saiu; ou é a primeira entrada do contato
--     depois da abertura (o celular estava fora da internet e mandou mais tarde). Quem escreve primeiro nunca conta;
--   - nenhum sinal de pessoa da IA nesta resposta (p_humano): perguntou se é IA, mostrou interesse, é lead, quer
--     fechar, mandou proposta ou pediu para sair.
DROP FUNCTION IF EXISTS ml.entrada_automatica(bigint);
CREATE OR REPLACE FUNCTION ml.entrada_automatica(p_contato bigint, p_humano boolean DEFAULT false)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.resposta_automatica(e.texto)
  FROM (SELECT x.* FROM ml.mensagens x WHERE x.contato_id = p_contato AND x.direcao = 'entrada' ORDER BY x.id DESC LIMIT 1) e
  WHERE NOT COALESCE(p_humano, false)
    AND (EXISTS (SELECT 1 FROM ml.mensagens s
                 WHERE s.contato_id = p_contato AND s.direcao = 'saida' AND s.estado = 'enviada'
                   AND s.enviada_em <= e.criada_em AND s.enviada_em > e.criada_em - interval '5 minutes')
         OR (EXISTS (SELECT 1 FROM ml.mensagens s
                     WHERE s.contato_id = p_contato AND s.direcao = 'saida' AND s.estado = 'enviada' AND s.enviada_em <= e.criada_em)
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens o
                             WHERE o.contato_id = p_contato AND o.direcao = 'entrada' AND o.id <> e.id AND o.criada_em <= e.criada_em)));
$fn$;
COMMENT ON FUNCTION ml.entrada_automatica(bigint, boolean) IS 'Workflow 21: se a última mensagem do contato é a resposta automática de ausência ou de saudação (DEC-424, trava 129): o texto pronto, sem "?", até 5 minutos depois de uma mensagem dela ou a primeira entrada depois da abertura, e sem sinal de pessoa da IA.';
REVOKE ALL ON FUNCTION ml.entrada_automatica(bigint, boolean) FROM PUBLIC;

-- A marca do robô, a do sql/156, com a resposta automática sem resposta já na primeira. O p_humano é o sinal de pessoa
-- da IA nesta resposta (o 21): com ele, a resposta dela nunca é descartada como resposta automática.
DROP FUNCTION IF EXISTS ml.marcar_so_robo(bigint);
CREATE OR REPLACE FUNCTION ml.marcar_so_robo(p_contato bigint, p_humano boolean DEFAULT false)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_papel text; v_tipo text; v_seguidas integer; v_ultima timestamptz; v_entrada bigint;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  -- Uma vez por mensagem do contato: a mesma respondida de novo (o 22, o 05) não conta duas vezes.
  v_entrada := (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada');
  UPDATE ml.contatos SET so_robo_em = COALESCE(so_robo_em, now()),
         robo_seguidas = robo_seguidas + CASE WHEN v_entrada IS NOT NULL AND v_entrada = robo_ultima_entrada THEN 0 ELSE 1 END,
         robo_ultima_entrada = v_entrada
  WHERE id = k.id RETURNING robo_seguidas INTO v_seguidas;
  SELECT mi.papel INTO v_papel FROM ml.missoes mi WHERE mi.id = k.missao_id;
  IF v_papel = 'prospeccao' THEN
    v_tipo := ml.tipo_do_contato(k.id);
    UPDATE ml.relacoes SET retornos_parados = true, parados_por_robo_em = now(), retorno_em = NULL
    WHERE NOT retornos_parados
      AND (contato_id = k.id OR (k.pessoa_id IS NOT NULL AND pessoa_id = k.pessoa_id AND tipo = v_tipo));
    UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'so_robo'
    WHERE m.retorno AND m.estado IN ('na_fila', 'retida')
      AND m.contato_id IN (SELECT x.id FROM ml.contatos x
                           WHERE x.id = k.id OR x.numero_hmac = k.numero_hmac
                              OR (k.pessoa_id IS NOT NULL AND x.pessoa_id = k.pessoa_id));
  END IF;
  -- O robô seguido (DEC-373): a resposta dela à mensagem automática não sai. A resposta automática de ausência ou de
  -- saudação (DEC-424, trava 129) não recebe resposta já na primeira: ela espera a resposta de uma pessoa. Só a dela a esta conversa (sem lote: o
  -- recado e a ordem do Jean ficam), gravada depois da última entrada do contato.
  IF v_seguidas >= 2 OR ml.entrada_automatica(k.id, p_humano) IS NOT NULL THEN
    v_ultima := (SELECT max(e.criada_em) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada');
    UPDATE ml.mensagens m SET estado = 'descartada', motivo = CASE WHEN v_seguidas >= 2 THEN 'robo_seguido' ELSE 'resposta_automatica' END
    WHERE m.contato_id = k.id AND m.direcao = 'saida' AND NOT m.retorno AND m.lote_id IS NULL
      AND m.estado IN ('na_fila', 'retida') AND m.criada_em >= COALESCE(v_ultima, '-infinity'::timestamptz);
  END IF;
  RETURN k.so_robo_em IS NULL;
END
$fn$;
COMMENT ON FUNCTION ml.marcar_so_robo(bigint, boolean) IS 'Workflow 21: grava que só um robô respondeu e conta a seguida; na prospecção, para os retornos dela para a pessoa e tira da fila o retorno; da segunda seguida em diante, a resposta dela não sai (DEC-370, DEC-373); a resposta automática de ausência ou de saudação não recebe resposta já na primeira (DEC-424, trava 129).';
REVOKE ALL ON FUNCTION ml.marcar_so_robo(bigint, boolean) FROM PUBLIC;

-- A marca sai, a do sql/170, menos na resposta automática. O p_humano é o sinal de pessoa da IA nesta resposta (o 21).
DROP FUNCTION IF EXISTS ml.desmarcar_so_robo(bigint);
CREATE OR REPLACE FUNCTION ml.desmarcar_so_robo(p_contato bigint, p_humano boolean DEFAULT false)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_tinha boolean; r record;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  -- A resposta automática (a mensagem de ausência ou de saudação do WhatsApp Business, DEC-424, trava 129) não é uma
  -- pessoa, mesmo que a IA não tenha visto: conta como robô, a resposta dela não sai e a marca fica. Só com o texto
  -- pronto, na hora dele e sem sinal de pessoa da IA (ml.entrada_automatica).
  IF ml.entrada_automatica(k.id, p_humano) IS NOT NULL THEN
    PERFORM ml.marcar_so_robo(k.id, p_humano);
    RETURN false;
  END IF;
  v_tinha := ml.so_robo_na_pessoa(k.id);
  UPDATE ml.contatos x SET robo_seguidas = 0, robo_ultima_entrada = NULL WHERE x.id = k.id AND x.robo_seguidas <> 0;
  IF NOT v_tinha THEN RETURN false; END IF;
  UPDATE ml.contatos x SET so_robo_em = NULL
  WHERE x.so_robo_em IS NOT NULL
    AND (x.id = k.id OR x.numero_hmac = k.numero_hmac OR (k.pessoa_id IS NOT NULL AND x.pessoa_id = k.pessoa_id));
  -- Os retornos que o robô parou voltam, menos onde o Jean pediu para parar (a marca parados_pelo_jean_em, DEC-385):
  -- esses só tiram a marca do robô e continuam parados. Valem as relações do contato, de todo contato com o mesmo número
  -- (com ficha no CRM ou sem) e das fichas desses contatos (DEC-385).
  FOR r IN SELECT rl.id, rl.parados_pelo_jean_em IS NOT NULL AS jean_parou
           FROM ml.relacoes rl
           WHERE rl.parados_por_robo_em IS NOT NULL
             AND (rl.contato_id IN (SELECT x.id FROM ml.contatos x WHERE x.id = k.id OR x.numero_hmac = k.numero_hmac)
                  OR rl.pessoa_id IN (SELECT x.pessoa_id FROM ml.contatos x
                                      WHERE x.pessoa_id IS NOT NULL AND (x.id = k.id OR x.numero_hmac = k.numero_hmac)))
  LOOP
    IF r.jean_parou THEN
      UPDATE ml.relacoes SET parados_por_robo_em = NULL WHERE id = r.id;
    ELSE
      UPDATE ml.relacoes SET retornos_parados = false, parados_por_robo_em = NULL WHERE id = r.id;
      PERFORM ml.agendar_retorno(r.id);
    END IF;
  END LOOP;
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.desmarcar_so_robo(bigint, boolean) IS 'Workflow 21: uma pessoa respondeu depois do robô; a marca sai da pessoa e do mesmo número, a contagem volta a 0 e os retornos que o robô parou voltam, menos os que o Jean parou (DEC-372, DEC-385); a resposta automática de ausência ou de saudação nunca tira a marca: conta como robô (DEC-424, trava 129).';
REVOKE ALL ON FUNCTION ml.desmarcar_so_robo(bigint, boolean) FROM PUBLIC;

-- ---------- 4. A data nos avisos ao Jean ----------
-- A do sql/160: "hoje" ou a data ("em 13/12", com o ano quando é de outro ano), nunca "ontem" nem "há 3 dias": o aviso
-- pode ser lido no dia seguinte (DEC-425).
CREATE OR REPLACE FUNCTION ml.quando_foi(p_em timestamptz, p_agora timestamptz DEFAULT now())
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN p_em IS NULL THEN NULL
    WHEN e >= a THEN 'hoje'
    WHEN extract(year FROM e) = extract(year FROM a) THEN 'em ' || to_char(e, 'DD/MM')
    ELSE 'em ' || to_char(e, 'DD/MM/YYYY') END
  FROM (SELECT (p_agora AT TIME ZONE 'America/Sao_Paulo')::date AS a, (p_em AT TIME ZONE 'America/Sao_Paulo')::date AS e) x;
$fn$;
COMMENT ON FUNCTION ml.quando_foi(timestamptz, timestamptz) IS 'A data nos avisos ao Jean: "hoje" ou "em DD/MM" (com o ano, se for de outro ano), nunca "ontem" nem "há N dias" (DEC-375, DEC-425).';
REVOKE ALL ON FUNCTION ml.quando_foi(timestamptz, timestamptz) FROM PUBLIC;
