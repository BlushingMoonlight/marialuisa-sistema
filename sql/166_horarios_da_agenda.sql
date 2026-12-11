-- 166_horarios_da_agenda.sql — A reunião pelos horários livres do Jean nas entradas da AVX e da RXSync (DEC-384,
-- trava 112, seção 1 de docs/fluxo/mecanismos.md).
--
-- O que é: resposta do Jean (11/12/2026): ela oferece 2 horários livres da agenda dele. A ml.horarios_para_oferecer
--   (sobre a do sql/124) passa a devolver os dois primeiros livres também quando a agenda do Jean foi lida na última
--   hora (o endereço na variável ML_AGENDA_ICAL, lido pelo 09) e o contato veio de uma entrada da AVX ou da RXSync que
--   está ligada (avx.ficha; rxsync.ficha, rxsync.chat ou rxsync.demonstracao), nos papéis 2 e 3, fora dos clientes.
--   Sem a agenda lida, vale só a regra de antes (com o avx.ficha ou o rxsync.retomada ligado), e a conversa segue como
--   hoje. Nada é ligado aqui: a regra só segue as entradas que o Jean já ligou. O livre continua sendo o da
--   ml.horario_livre (a faixa da marca, as exceções, os ocupados da agenda e as reservas), e a escolha passa pela mesma
--   conferência e pela mesma reserva até o Jean confirmar (ml.conferir_horario, ml.reservar_horario).
-- Quem usa: o 21 ("Ler o contexto"), que leva ao modelo só os dois horários, nunca a agenda.
-- Pode rodar de novo: sim (CREATE OR REPLACE).
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- A agenda do Jean está valendo: o 09 leu o endereço da ML_AGENDA_ICAL na última hora. Sem a variável, nunca.
CREATE OR REPLACE FUNCTION ml.agenda_do_jean_lida()
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT l.lido_em > now() - interval '1 hour' FROM ml.agenda_leitura l WHERE l.id = 1), false);
$fn$;
COMMENT ON FUNCTION ml.agenda_do_jean_lida() IS 'Se o 09 leu a agenda do Jean (a variável ML_AGENDA_ICAL) na última hora (DEC-384); sem a variável, false.';
REVOKE ALL ON FUNCTION ml.agenda_do_jean_lida() FROM PUBLIC;

-- A entrada do contato está ligada: só as entradas de quem pede contato pelos sites, nunca os clientes.
CREATE OR REPLACE FUNCTION ml.entrada_que_oferece_horario(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT COALESCE(k.papel_negocio, 0) IN (2, 3) AND k.origem IS DISTINCT FROM 'cliente'
       AND CASE k.marca
             WHEN 'avx' THEN ml.touch_point_ligado('avx.ficha')
             WHEN 'rxsync' THEN ml.touch_point_ligado('rxsync.ficha') OR ml.touch_point_ligado('rxsync.chat')
                                OR ml.touch_point_ligado('rxsync.demonstracao')
             ELSE false END
    FROM ml.contatos k WHERE k.id = p_contato), false);
$fn$;
COMMENT ON FUNCTION ml.entrada_que_oferece_horario(bigint) IS 'O contato veio de uma entrada ligada da AVX (avx.ficha) ou da RXSync (rxsync.ficha, rxsync.chat, rxsync.demonstracao), nos papéis 2 e 3, fora dos clientes (DEC-384).';
REVOKE ALL ON FUNCTION ml.entrada_que_oferece_horario(bigint) FROM PUBLIC;

-- Os dois horários para oferecer (seção 7.11): os dois primeiros livres, em dias diferentes, de meia em meia hora.
CREATE OR REPLACE FUNCTION ml.horarios_para_oferecer(p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE cfg ml.reuniao_config; k ml.contatos; d date; h time; t timestamptz; r jsonb := '[]'::jsonb;
  hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR COALESCE(k.papel_negocio, 0) NOT IN (2, 3) OR (ml.contato_da_reuniao(p_contato)).id IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;
  -- Com a agenda do Jean lida (DEC-384): nas entradas ligadas da AVX e da RXSync. Sem ela, a regra de antes: com a
  -- retomada da marca ligada (DEC-260) ou, na AVX, com a ficha (DEC-331); desligada, a conversa fica como antes.
  IF NOT ((ml.agenda_do_jean_lida() AND ml.entrada_que_oferece_horario(p_contato))
          OR ml.touch_point_ligado(k.marca || CASE WHEN k.marca = 'avx' THEN '.ficha' ELSE '.retomada' END)) THEN
    RETURN '[]'::jsonb;
  END IF;
  SELECT * INTO cfg FROM ml.reuniao_config WHERE id = 1;
  FOR i IN 0..LEAST(COALESCE(cfg.ate_dias, 30), 30) LOOP
    d := hoje + i;
    h := time '06:00';
    WHILE h <= time '22:00' LOOP
      t := (d + h) AT TIME ZONE 'America/Sao_Paulo';
      IF ml.horario_livre(p_contato, t) = 'livre' THEN
        r := r || jsonb_build_object('quando', to_char(d + h, 'YYYY-MM-DD"T"HH24:MI'), 'falado', ml.horario_falado(t));
        EXIT;
      END IF;
      h := h + interval '30 minutes';
    END LOOP;
    EXIT WHEN jsonb_array_length(r) >= 2;
  END LOOP;
  RETURN r;
END
$fn$;
COMMENT ON FUNCTION ml.horarios_para_oferecer(bigint) IS 'Workflow 21: os dois primeiros horários livres de reunião, em dias diferentes, na faixa da marca, sem os ocupados da agenda e as reservas, nas conversas dos papéis 2 e 3: com a agenda do Jean lida, nas entradas ligadas da AVX e da RXSync (DEC-384); sem ela, com o avx.ficha ou o rxsync.retomada (DEC-260, DEC-331). Só os horários, nunca a agenda.';
REVOKE ALL ON FUNCTION ml.horarios_para_oferecer(bigint) FROM PUBLIC;
