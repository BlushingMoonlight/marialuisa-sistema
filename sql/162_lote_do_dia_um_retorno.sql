-- 162_lote_do_dia_um_retorno.sql — O lote do dia da empresa de agentes com o máximo de retornos de hoje (DEC-377).
--
-- O que é: a nota do revisor do #209. A ml.lote_do_dia montava o briefing com 'retornos', 2, mas desde a DEC-364 o
--   máximo é 1 (a ml.retornos_maximos já cortava em 1). O briefing passa a dizer 1, igual ao que vale. Nada mais muda
--   na função (a do sql/151, com o "não incomodar" como está).
-- Quem usa: o 78.
-- Pode rodar de novo: sim. CREATE OR REPLACE.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- A do sql/151, com 'retornos', 1.
CREATE OR REPLACE FUNCTION ml.lote_do_dia(p_frente bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c      ml.cerca;
  f      ml.frentes;
  t      ml.trabalho_dia;
  pf     jsonb;
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  v_ab   jsonb;
  v_txt  text;
  v_ids  bigint[];
  v_cont jsonb;
  v_brf  jsonb;
  r      jsonb;
  v_mis  bigint;
  v_cota integer;
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id;
  SELECT * INTO f FROM ml.frentes WHERE id = p_frente;
  SELECT * INTO t FROM ml.trabalho_dia WHERE dia = v_hoje AND frente_id = p_frente FOR UPDATE;
  pf := ml.plano_da_frente(p_frente);
  v_cota := COALESCE((pf->>'contatos_dia')::integer, 0);
  -- Conferido de novo aqui, na mesma transação do lote: nada sai fora da cerca (trava 60).
  IF NOT FOUND OR t.lote_em IS NOT NULL OR NOT ml.frente_abre_lote(p_frente) OR v_cota = 0
     OR NOT ml.dentro_da_janela(c.janela, now()) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_da_cerca');
  END IF;
  -- A verba da cerca de novo: entre a lista do dia e o lote, a pesquisa (o 70) gastou.
  IF (ml.gasto_da_empresa()->>'hoje')::numeric >= c.teto_dia_reais OR (ml.gasto_da_empresa()->>'mes')::numeric >= c.verba_mes_reais THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'verba_da_cerca');
  END IF;
  -- O teto de contatos por dia é da frente: a primeira mensagem que ainda espera na fila das missões dela sai da cota
  -- de hoje. Conta a mensagem na fila, não o estado do contato: a retida pela Revisora ou descartada não enche a fila.
  v_cota := v_cota - (SELECT count(DISTINCT x.contato_id) FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
                      JOIN ml.missoes mi ON mi.id = k.missao_id
                      WHERE mi.frente_id = p_frente AND mi.estado <> 'encerrada' AND x.direcao = 'saida'
                        AND x.estado = 'na_fila' AND k.estado = 'a_contatar');
  IF v_cota <= 0 THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'fila_cheia' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'fila_cheia');
  END IF;
  v_ab := c.aberturas -> f.negocio;
  IF jsonb_typeof(v_ab) IS DISTINCT FROM 'array' OR jsonb_array_length(v_ab) = 0 THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'sem_abertura' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_abertura');
  END IF;
  -- A abertura da vez: a que a Analista escolheu, se ainda está entre as aprovadas (DEC-280); senão, uma por dia,
  -- alternando entre as aprovadas.
  IF f.abertura_escolhida IS NOT NULL AND v_ab ? f.abertura_escolhida THEN
    v_txt := f.abertura_escolhida;
  ELSE
    v_txt := v_ab ->> ((extract(doy FROM v_hoje)::integer + p_frente::integer) % jsonb_array_length(v_ab));
  END IF;
  IF ml.abertura_vale(v_txt) IS NOT NULL THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'abertura_invalida' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'abertura_invalida');
  END IF;
  -- Não incomodar (DEC-364): quem, desde a pesquisa, virou lead, terminou o cadastro ou conversou com ela nas últimas
  -- 2 semanas no negócio fica de fora, marcado como usado para não voltar no lote de amanhã.
  UPDATE ml.leads l SET usado_em = now()
  WHERE l.negocio = f.negocio AND l.nicho = f.nicho AND l.cidade = f.cidade AND l.estado IN ('com_ficha', 'sem_ficha')
    AND l.usado_em IS NULL AND ml.nao_incomodar(l.numero_hmac, f.negocio);
  SELECT array_agg(l.id ORDER BY l.id),
         jsonb_agg(jsonb_build_object('tipo', 'empresa', 'nome', l.nome, 'numero', l.numero, 'numero_hmac', l.numero_hmac,
           'origem', 'pesquisa',
           'origem_detalhe', 'Google Maps, busca de ' || to_char(l.buscado_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY')
                             || ', teste de legítimo interesse ' || l.teste_versao,
           'base_legal', 'Legítimo interesse (art. 7º, IX, da LGPD)') ORDER BY l.id)
    INTO v_ids, v_cont
  FROM (SELECT * FROM ml.leads l WHERE l.negocio = f.negocio AND l.nicho = f.nicho AND l.cidade = f.cidade
          AND l.estado IN ('com_ficha', 'sem_ficha') AND l.usado_em IS NULL
        ORDER BY l.id LIMIT v_cota FOR UPDATE SKIP LOCKED) l;
  IF v_ids IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_lead'); END IF;
  v_brf := jsonb_build_object('papel', 'prospeccao', 'negocio', f.negocio, 'roteiro', jsonb_build_object('nicho', f.nicho),
    'objetivo', 'Frente ' || f.id || ' do bora trabalhar', 'publico', f.nicho || ' em ' || f.cidade,
    'em_nome_de', CASE f.negocio WHEN 'rxsync' THEN 'RXSync' ELSE 'AVX' END, 'aprovar_antes', false,
    'janela', c.janela, 'ritmo_prospeccao', jsonb_build_object('por_dia', v_cota), 'retornos', 1,
    'pular_recusados', true, 'apelido', 'Empresa, frente ' || f.id || ', ' || to_char(v_hoje, 'DD/MM'));
  r := ml.comando_criar_missao(v_brf, v_cont, v_txt);
  -- O lead que foi para o lote não vai de novo, entrando ou ficando de fora pelas conferências dos contatos; numa recusa
  -- do sistema (sem manual, briefing), ele fica livre para o lote de amanhã.
  IF COALESCE((r->>'ok')::boolean, false) OR r->>'motivo' IN ('contato_recusado', 'sem_contatos') THEN
    UPDATE ml.leads SET usado_em = now() WHERE id = ANY (v_ids);
  END IF;
  IF NOT COALESCE((r->>'ok')::boolean, false) THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = left(COALESCE(r->>'motivo', 'recusado'), 40)
    WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', r->>'motivo', 'frente', p_frente);
  END IF;
  v_mis := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET da_empresa = true, frente_id = p_frente WHERE id = v_mis;
  UPDATE ml.leads l SET missao_id = v_mis
  WHERE l.id = ANY (v_ids) AND EXISTS (SELECT 1 FROM ml.contatos k WHERE k.missao_id = v_mis AND k.numero_hmac = l.numero_hmac);
  UPDATE ml.trabalho_dia SET lote_em = now(), missao_id = v_mis, contatos = COALESCE((r->>'na_fila')::integer, 0), resultado = 'ok'
  WHERE dia = v_hoje AND frente_id = p_frente;
  RETURN jsonb_build_object('ok', true, 'frente', p_frente, 'missao_id', v_mis, 'na_fila', COALESCE((r->>'na_fila')::integer, 0));
END
$fn$;
COMMENT ON FUNCTION ml.lote_do_dia(bigint) IS 'Workflow 78: o lote do dia de uma frente, conferido de novo com a cerca, pela ml.comando_criar_missao (as mesmas conferências do 10), com a abertura que a Analista escolheu (se ainda aprovada) ou a aprovada da vez, e a missão marcada da empresa (DEC-210, DEC-243, DEC-280, trava 60), sem quem a regra de não incomodar deixa de fora (DEC-364).';
REVOKE ALL ON FUNCTION ml.lote_do_dia(bigint) FROM PUBLIC;

