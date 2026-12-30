-- 109_jean_tudo.sql — O jean.tudo (DEC-308; travas 87 e 13): o "parar tudo" só da parte pessoal (o papel 1).
-- O que é:
--   - ml.touch_points: o jean.tudo passa a construído (continua ligado; nada muda até o Jean desligar);
--   - ml.liberar_envio: a do 089, e com o jean.tudo desligado a mensagem do papel 1 fica na fila (jean_parado), menos o
--     recado e o agradecimento do Jean, como na pausa. Os papéis 2, 3 e 4 não mudam;
--   - ml.retomar_jean_tudo (gatilho): ligado de novo, as missões do papel 1 em andamento ganham a retomada_em, como na
--     volta de uma pausa: a resposta escrita antes volta ao 21 para ser reescrita (DEC-176).
-- Quem usa: o 22 (a fila, pela ml.fila_para_enviar), o 81 e o 17 (ligar e desligar, com o "pode").
-- Pode rodar de novo: sim. UPDATE idempotente, CREATE OR REPLACE, DROP TRIGGER IF EXISTS e REVOKE. Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

UPDATE ml.touch_points SET construido = true, o_que = 'parar ou soltar tudo da parte pessoal (o papel 1), sem mexer nos outros'
WHERE nome = 'jean.tudo';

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
  RETURN jsonb_build_object('liberar', true, 'motivo', NULL);
END
$fn$;
COMMENT ON FUNCTION ml.liberar_envio(bigint) IS 'As travas na hora de enviar: o parar tudo, o jean.tudo no papel 1 (menos a ordem do Jean, DEC-308), o número, o bloqueio, a lista do não responder, o lote, a missão, a janela e o horário (menos para a resposta, a ordem do Jean e a parte que continua uma mensagem) e o ritmo da prospecção (o retorno também, menos o parar em) (DEC-093, DEC-097, DEC-101, DEC-178, DEC-182, DEC-195); a iniciativa marcada espera a janela também a quem já escreveu (DEC-277).';
REVOKE ALL ON FUNCTION ml.liberar_envio(bigint) FROM PUBLIC;

-- Ligado de novo, a conversa pode ter andado (o Jean pode ter cuidado dela pelo telefone dele): como na volta de uma
-- pausa, a resposta escrita antes volta ao 21 para ser reescrita, e o retorno escrito antes sai da fila (DEC-176).
CREATE OR REPLACE FUNCTION ml.retomar_jean_tudo()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.nome = 'jean.tudo' AND NEW.ligado AND NOT OLD.ligado THEN
    UPDATE ml.missoes SET retomada_em = now()
    WHERE marca = 'jean' AND papel_negocio = 1 AND estado = 'em_andamento';
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.retomar_jean_tudo() IS 'Gatilho da ml.touch_points: o jean.tudo ligado de novo anota a retomada nas missões do papel 1 em andamento, como na volta de uma pausa (DEC-176, DEC-308).';
REVOKE ALL ON FUNCTION ml.retomar_jean_tudo() FROM PUBLIC;
DROP TRIGGER IF EXISTS retomar_jean_tudo ON ml.touch_points;
CREATE TRIGGER retomar_jean_tudo AFTER UPDATE OF ligado ON ml.touch_points
  FOR EACH ROW EXECUTE FUNCTION ml.retomar_jean_tudo();
