-- 145_ritmo_minimo.sql — A prospecção nunca sai mais de uma a frio por minuto, e a abertura em andamento conta por 5
-- minutos (DEC-355; os dois pontos do revisor do PR #200, que pôs o 22 de 20 em 20 segundos, DEC-344).
-- O que é:
-- - ml.ritmo_valido (sobre a do sql/011): o intervalo_min, quando vem, vai de 1 a 1440 minutos; o 0 é recusado (antes,
--   com o 22 de 20 em 20 segundos, o 0 deixava sair até 3 a frio por minuto);
-- - ml.ritmo_segura (sobre a do sql/055): o mesmo texto, com o intervalo de no mínimo 1 minuto também na missão que já
--   existe sem o intervalo ou com o 0, e a mensagem que está saindo (enviando_em) contada por 5 minutos, e não 2 (a
--   abertura em 5º lugar numa rodada lenta do 22 passava dos 2 minutos e deixava de contar);
-- - os dados: a missão que guardou o intervalo_min 0 passa a guardar 1, para o Projeto ler o que vale.
-- Quem usa: o 10 e os outros "criar missão" (a ml.ritmo_valido) e o 22 (a ml.ritmo_segura, pela ml.fila_para_enviar).
-- Apaga dado: não.
-- Pode rodar de novo: sim (CREATE OR REPLACE; a atualização só pega o 0 que ainda existe).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.ritmo_valido(p_ritmo jsonb)
RETURNS boolean
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF p_ritmo IS NULL OR jsonb_typeof(p_ritmo) = 'null' THEN RETURN true; END IF;
  IF jsonb_typeof(p_ritmo) <> 'object' THEN RETURN false; END IF;
  IF p_ritmo ? 'por_dia' AND NOT (COALESCE(p_ritmo->>'por_dia', '') ~ '^[0-9]{1,3}$' AND (p_ritmo->>'por_dia')::int BETWEEN 1 AND 200) THEN RETURN false; END IF;
  -- No mínimo 1 minuto entre duas a frio (DEC-355): o 0 é recusado.
  IF p_ritmo ? 'intervalo_min' AND NOT (COALESCE(p_ritmo->>'intervalo_min', '') ~ '^[0-9]{1,4}$' AND (p_ritmo->>'intervalo_min')::int BETWEEN 1 AND 1440) THEN RETURN false; END IF;
  IF p_ritmo ? 'parar_com_leads' AND NOT (COALESCE(p_ritmo->>'parar_com_leads', '') ~ '^[0-9]{1,4}$' AND (p_ritmo->>'parar_com_leads')::int BETWEEN 1 AND 1000) THEN RETURN false; END IF;
  IF p_ritmo ? 'parar_em' THEN
    IF COALESCE(p_ritmo->>'parar_em', '') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RETURN false; END IF;
    BEGIN PERFORM (p_ritmo->>'parar_em')::date; EXCEPTION WHEN others THEN RETURN false; END;
  END IF;
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.ritmo_valido(jsonb) IS 'Workflow 10: o ritmo da prospecção vale? por_dia, intervalo_min (de 1 a 1440, DEC-355), parar_em e parar_com_leads, todos opcionais (DEC-101).';

CREATE OR REPLACE FUNCTION ml.ritmo_segura(p_missao bigint)
RETURNS text
LANGUAGE plpgsql VOLATILE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  mi     ml.missoes;
  rt     jsonb;
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  v_int  integer;
BEGIN
  -- Duas rodadas do 22 ao mesmo tempo não furam o ritmo: a segunda não pega a vez da missão que a primeira está olhando.
  IF NOT pg_try_advisory_xact_lock(hashtext('ml.ritmo'), hashtext(p_missao::text)) THEN RETURN 'intervalo'; END IF;
  SELECT * INTO mi FROM ml.missoes WHERE id = p_missao;
  rt := mi.ritmo_prospeccao;
  IF rt IS NULL OR jsonb_typeof(rt) <> 'object' THEN RETURN NULL; END IF;
  IF rt ? 'parar_em' AND (rt->>'parar_em')::date < v_hoje THEN RETURN 'ritmo_parou'; END IF;
  IF rt ? 'parar_com_leads' AND (SELECT count(*) FROM ml.contatos k WHERE k.missao_id = p_missao AND k.estado = 'lead')
       >= (rt->>'parar_com_leads')::int THEN RETURN 'ritmo_parou'; END IF;
  -- A mensagem que está saindo conta por 5 minutos (DEC-355; eram 2).
  IF rt ? 'por_dia' AND (SELECT count(*) FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
                         WHERE k.missao_id = p_missao AND m.direcao = 'saida' AND NOT ml.sai_na_hora(m.id) AND m.parte_de IS NULL
                           AND ((m.estado = 'enviada' AND (m.enviada_em AT TIME ZONE 'America/Sao_Paulo')::date = v_hoje)
                                OR (m.estado = 'na_fila' AND m.enviando_em > now() - interval '5 minutes')))
       >= (rt->>'por_dia')::int THEN RETURN 'limite_do_dia'; END IF;
  -- No mínimo 1 minuto entre duas a frio, também na missão sem o intervalo ou com o 0 (DEC-355).
  v_int := GREATEST(COALESCE((rt->>'intervalo_min')::int, 1), 1);
  IF EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
             WHERE k.missao_id = p_missao AND m.direcao = 'saida' AND NOT ml.sai_na_hora(m.id) AND m.parte_de IS NULL
               AND ((m.estado = 'enviada' AND m.enviada_em > now() - make_interval(mins => v_int))
                    OR (m.estado = 'na_fila' AND m.enviando_em > now() - interval '5 minutes'))) THEN
    RETURN 'intervalo';
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.ritmo_segura(bigint) IS 'Workflow 22: o que o ritmo da prospecção segura agora (limite_do_dia, intervalo, ritmo_parou), ou NULL; a parte 2 de uma mensagem não conta; no mínimo 1 minuto entre duas a frio, e a que está saindo conta por 5 minutos (trava 30, DEC-101, DEC-195, DEC-355).';
REVOKE ALL ON FUNCTION ml.ritmo_segura(bigint) FROM PUBLIC;

-- A missão que guardou o 0 passa a guardar o 1, que é o que vale (DEC-355).
UPDATE ml.missoes SET ritmo_prospeccao = jsonb_set(ritmo_prospeccao, '{intervalo_min}', '1')
WHERE jsonb_typeof(ritmo_prospeccao) = 'object' AND ritmo_prospeccao->>'intervalo_min' = '0';
