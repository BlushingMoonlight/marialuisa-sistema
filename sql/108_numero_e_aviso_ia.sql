-- 108_numero_e_aviso_ia.sql — A troca do número sem instância reserva (DEC-307; travas 12, 17 e 78) e a comparação do
-- aviso de IA no resumo da semana (DEC-306, a resposta da Q-132).
-- O que é:
--   - a troca do número: o Jean emite o número novo (BR DID), pede o "trocar o número" (o 82), desconecta o antigo e
--     conecta o novo na instância de sempre; o 04 confere que o número conectado mudou (pelo HMAC do dono da
--     instância, nunca o número) e ela segue, com o mesmo histórico (as conversas ficam no banco dela). Sem a reserva: a
--     instância ativa é sempre a principal.
--   - ml.taxa_das_primeiras e ml.comparar_aviso_ia: com o <marca>.aviso_ia ligado há 14 dias ou mais, a taxa de resposta
--     das primeiras mensagens com o aviso e a das 8 semanas de antes, sem ele; o resumo da semana (o 31 e o 30) leva o
--     resultado ao Jean e, na RXSync, com a queda de até 20%, a sugestão de ligar o avx.aviso_ia. Só números.
-- Pode rodar de novo: sim. DROP CONSTRAINT IF EXISTS, ADD COLUMN IF NOT EXISTS, UPDATE idempotente, CREATE OR REPLACE.
-- Quem usa: o 82 (ml.pedir_troca_de_numero, ml.situacao_do_numero), o 04 (ml.conferir_troca, que também anota o dono), o 25
--   (ml.instancia_ativa) e o 31 (ml.resumo_da_semana).
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. A troca do número na instância de sempre (DEC-307)
-- ---------------------------------------------------------------------------------------------------------------

-- A troca é sempre na principal: a regra antiga (a outra instância) sai.
ALTER TABLE ml.trocas_de_numero DROP CONSTRAINT IF EXISTS trocas_de_numero_check;
ALTER TABLE ml.trocas_de_numero ADD COLUMN IF NOT EXISTS desconectou_em timestamptz;
COMMENT ON COLUMN ml.trocas_de_numero.desconectou_em IS 'Quando o 04 viu a instância desconectada duas vezes seguidas depois do pedido; sem o dono conhecido, só depois disso a conexão conta como o número novo (DEC-307).';
ALTER TABLE ml.trocas_de_numero ADD COLUMN IF NOT EXISTS dono_antigo text;
COMMENT ON COLUMN ml.trocas_de_numero.dono_antigo IS 'O HMAC do número conectado antes do pedido (nunca o número): a troca só vale com outro dono conectado (DEC-307).';
ALTER TABLE ml.trocas_de_numero ADD COLUMN IF NOT EXISTS fechado_seguidos integer NOT NULL DEFAULT 0;
COMMENT ON COLUMN ml.trocas_de_numero.fechado_seguidos IS 'Quantas vezes seguidas o 04 viu a instância desconectada durante a troca (o connecting de um reinício não conta como saída: precisa de 2).';
ALTER TABLE ml.estado_geral ADD COLUMN IF NOT EXISTS dono_hmac text;
COMMENT ON COLUMN ml.estado_geral.dono_hmac IS 'O HMAC do número conectado na instância, anotado pelo 04 fora da troca (nunca o número): o dono antigo da próxima troca (DEC-307).';
COMMENT ON COLUMN ml.trocas_de_numero.de IS 'A instância: sempre a principal desde a DEC-307 (a reserva não existe).';
COMMENT ON COLUMN ml.trocas_de_numero.para IS 'A instância: sempre a principal desde a DEC-307 (a reserva não existe).';
COMMENT ON COLUMN ml.trocas_de_numero.estado IS 'pedida (esperando desconectar o antigo e conectar o novo, até 30 minutos), feita ou falhou (nada mudou).';
COMMENT ON TABLE  ml.trocas_de_numero IS 'Cada troca do número pedida pelo Jean (o comando 82, DEC-261, DEC-307): o número novo na instância de sempre. Sem número de telefone nem código de pareamento.';
UPDATE ml.estado_geral SET instancia_ativa = 'principal' WHERE id AND instancia_ativa <> 'principal';
COMMENT ON COLUMN ml.estado_geral.instancia_ativa IS 'Sempre a principal desde a DEC-307 (a instância reserva não existe); o 25 fala só pela instância de sempre.';
UPDATE ml.touch_points SET construido = true,
  o_que = 'a troca do número: o Jean conecta o número novo na instância de sempre, e ela segue (seção 7.9)'
WHERE nome = 'geral.trocar_numero' AND (NOT construido OR o_que <> 'a troca do número: o Jean conecta o número novo na instância de sempre, e ela segue (seção 7.9)');

CREATE OR REPLACE FUNCTION ml.instancia_ativa()
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT 'principal'::text;
$fn$;
COMMENT ON FUNCTION ml.instancia_ativa() IS 'Workflow 25: a instância de sempre, a principal (DEC-307: a reserva não existe).';
REVOKE ALL ON FUNCTION ml.instancia_ativa() FROM PUBLIC;

-- O comando 82, "trocar o número": com o geral.trocar_numero ligado, abre a troca (30 minutos para o Jean desconectar o
-- número antigo e conectar o novo na instância de sempre), guardando o HMAC do dono de agora. A troca só vale quando o
-- 04 vê outro dono conectado; sem o dono conhecido, quando vê a instância desconectada duas vezes seguidas e depois
-- conectada. A resposta diz ao Jean se o antigo ainda está conectado. Nunca manda mensagem.
CREATE OR REPLACE FUNCTION ml.pedir_troca_de_numero()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE t ml.trocas_de_numero;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM ml.touch_points WHERE nome = 'geral.trocar_numero' AND construido) THEN
    PERFORM ml.anotar_comando('trocar_numero', NULL, false, 'ainda_nao_construido');
    RETURN jsonb_build_object('ok', false, 'motivo', 'ainda_nao_construido');
  END IF;
  IF NOT ml.touch_point_ligado('geral.trocar_numero') THEN
    PERFORM ml.anotar_comando('trocar_numero', NULL, false, 'desligado');
    RETURN jsonb_build_object('ok', false, 'motivo', 'desligado');
  END IF;
  PERFORM 1 FROM ml.estado_geral WHERE id FOR UPDATE;
  -- A mesma ordem dos travamentos da ml.conferir_troca: o estado geral, depois a troca.
  SELECT * INTO t FROM ml.trocas_de_numero WHERE estado = 'pedida' FOR UPDATE;
  IF FOUND AND t.pedida_em > now() - interval '30 minutes' THEN
    PERFORM ml.anotar_comando('trocar_numero', NULL, true, 'ja_pedida');
    RETURN jsonb_build_object('ok', true, 'troca_id', t.id, 'ja_pedida', true, 'espera_min', 30,
                              'antigo_conectado', (SELECT numero_no_ar FROM ml.estado_geral WHERE id));
  END IF;
  IF FOUND THEN
    UPDATE ml.trocas_de_numero SET estado = 'falhou', acabou_em = now() WHERE id = t.id AND estado = 'pedida';
  END IF;
  -- O "fora do ar" do pedido não prova que o número antigo saiu (pode ser uma queda passageira): vale o dono conectado.
  INSERT INTO ml.trocas_de_numero (de, para, dono_antigo)
  SELECT 'principal', 'principal', g.dono_hmac FROM ml.estado_geral g WHERE g.id
  RETURNING * INTO t;
  PERFORM ml.anotar_comando('trocar_numero', NULL, true, NULL);
  RETURN jsonb_build_object('ok', true, 'troca_id', t.id, 'ja_pedida', false, 'espera_min', 30,
                            'antigo_conectado', (SELECT numero_no_ar FROM ml.estado_geral WHERE id));
END
$fn$;
COMMENT ON FUNCTION ml.pedir_troca_de_numero() IS 'Comando 82: com o geral.trocar_numero ligado, abre a troca do número na instância de sempre (30 minutos para o Jean desconectar o antigo e conectar o novo); nunca manda mensagem (seção 7.9, DEC-307).';
REVOKE ALL ON FUNCTION ml.pedir_troca_de_numero() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.situacao_do_numero()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('ok', true, 'no_ar', g.numero_no_ar, 'conferido_em', g.numero_conferido_em,
           'troca_construida', COALESCE((SELECT t.construido FROM ml.touch_points t WHERE t.nome = 'geral.trocar_numero'), false),
           'troca_ligada', ml.touch_point_ligado('geral.trocar_numero'),
           'ultima_troca', (SELECT jsonb_build_object('id', x.id, 'pedida_em', x.pedida_em, 'desconectou_em', x.desconectou_em,
                                                      'estado', x.estado, 'acabou_em', x.acabou_em, 'avisos', x.avisos)
                            FROM ml.trocas_de_numero x ORDER BY x.id DESC LIMIT 1))
  FROM ml.estado_geral g WHERE g.id;
$fn$;
COMMENT ON FUNCTION ml.situacao_do_numero() IS 'Comando 82, "ver": o número no ar e a última troca (DEC-261, DEC-307).';
REVOKE ALL ON FUNCTION ml.situacao_do_numero() FROM PUBLIC;

-- Com a troca aberta, a instância de sempre (vazio sem troca aberta).
CREATE OR REPLACE FUNCTION ml.troca_pendente()
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN EXISTS (SELECT 1 FROM ml.trocas_de_numero t WHERE t.estado = 'pedida') THEN 'principal' ELSE '' END;
$fn$;
COMMENT ON FUNCTION ml.troca_pendente() IS 'Com a troca aberta, a instância de sempre (a principal), ou vazio (DEC-307); o 04 passa a perguntar sempre, pela ml.conferir_troca.';
REVOKE ALL ON FUNCTION ml.troca_pendente() FROM PUBLIC;

-- O 04, de 5 em 5 minutos: p_estado é 'open' (a Evolution diz conectada), 'fechado' (diz que não está) ou
-- 'sem_resposta'; p_dono é o HMAC do número conectado (nunca o número), ou vazio quando a Evolution não diz. Sem troca
-- aberta, só anota o dono. Com a troca aberta, ela vale quando outro dono conecta; sem o dono conhecido (antes ou
-- agora), quando a instância foi vista desconectada duas vezes seguidas e depois conectada (o connecting de um
-- reinício não conta). O mesmo dono de volta é o número antigo: espera. Conectado o novo, o número fica no ar, e cada
-- conversa em andamento recebe o aviso do número novo, na fila (as mesmas regras da DEC-261). Sem trocar em 30
-- minutos, ou com o touch point desligado no meio, a troca falha e nada muda.
DROP FUNCTION IF EXISTS ml.conferir_troca(text);
CREATE OR REPLACE FUNCTION ml.conferir_troca(p_estado text, p_dono text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  t ml.trocas_de_numero; n integer := 0;
  v_dono text := CASE WHEN p_dono ~ '^[0-9a-f]{64}$' THEN p_dono END;
BEGIN
  PERFORM 1 FROM ml.estado_geral WHERE id FOR UPDATE;
  SELECT * INTO t FROM ml.trocas_de_numero WHERE estado = 'pedida' FOR UPDATE;
  IF NOT FOUND THEN
    IF p_estado = 'open' AND v_dono IS NOT NULL THEN
      UPDATE ml.estado_geral SET dono_hmac = v_dono WHERE id AND dono_hmac IS DISTINCT FROM v_dono;
    END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;
  IF NOT ml.touch_point_ligado('geral.trocar_numero') THEN
    UPDATE ml.trocas_de_numero SET estado = 'falhou', acabou_em = now() WHERE id = t.id;
    RETURN jsonb_build_object('acao', 'falhou', 'troca_id', t.id, 'motivo', 'desligado');
  END IF;
  IF t.pedida_em <= now() - interval '30 minutes' THEN
    UPDATE ml.trocas_de_numero SET estado = 'falhou', acabou_em = now() WHERE id = t.id;
    RETURN jsonb_build_object('acao', 'falhou', 'troca_id', t.id);
  END IF;
  IF p_estado = 'fechado' THEN
    UPDATE ml.trocas_de_numero SET fechado_seguidos = fechado_seguidos + 1,
      desconectou_em = CASE WHEN fechado_seguidos + 1 >= 2 THEN COALESCE(desconectou_em, now()) ELSE desconectou_em END
    WHERE id = t.id RETURNING * INTO t;
    IF t.fechado_seguidos = 2 THEN RETURN jsonb_build_object('acao', 'desconectou', 'troca_id', t.id); END IF;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;
  IF p_estado IS DISTINCT FROM 'open' THEN RETURN jsonb_build_object('acao', 'nada'); END IF;
  -- Conectada: com os dois donos conhecidos, só outro dono é o número novo; sem eles, só depois de desconectar.
  IF (v_dono IS NOT NULL AND t.dono_antigo IS NOT NULL AND v_dono = t.dono_antigo)
     OR ((v_dono IS NULL OR t.dono_antigo IS NULL) AND t.desconectou_em IS NULL) THEN
    UPDATE ml.trocas_de_numero SET fechado_seguidos = 0 WHERE id = t.id AND fechado_seguidos <> 0;
    RETURN jsonb_build_object('acao', 'nada');
  END IF;
  UPDATE ml.estado_geral SET instancia_ativa = 'principal', numero_no_ar = true, numero_conferido_em = now(),
    dono_hmac = COALESCE(v_dono, dono_hmac) WHERE id;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
  SELECT k.id, k.numero_hmac, NULL, 'saida', ml.texto_do_numero_novo(), 'fixa', 'na_fila'
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE k.ativo AND k.tipo <> 'grupo' AND k.pausado_em IS NULL AND k.estado <> 'saiu'
    AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND mi.estado = 'em_andamento'
    AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em > now() - interval '7 days')
    AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
    AND NOT EXISTS (SELECT 1 FROM ml.nao_responder x WHERE x.numero_hmac = k.numero_hmac);
  GET DIAGNOSTICS n = ROW_COUNT;
  UPDATE ml.trocas_de_numero SET estado = 'feita', acabou_em = now(), avisos = n WHERE id = t.id;
  RETURN jsonb_build_object('acao', 'feita', 'troca_id', t.id, 'avisos', n);
END
$fn$;
COMMENT ON FUNCTION ml.conferir_troca(text, text) IS 'Workflow 04: anota o dono da instância (o HMAC, nunca o número) e, com a troca aberta, confere que outro dono conectou (sem o dono, a instância desconectada duas vezes seguidas e depois conectada): as conversas em andamento recebem o aviso do número novo, na fila; sem trocar em 30 minutos, nada muda (seção 7.9, trava 78, DEC-307).';
REVOKE ALL ON FUNCTION ml.conferir_troca(text, text) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. O aviso de IA: com e sem, no resumo da semana (DEC-306)
-- ---------------------------------------------------------------------------------------------------------------

-- As primeiras mensagens de prospecção de uma marca num período, com ou sem o aviso, e quantas tiveram resposta em até
-- 3 dias (só as que já passaram de 3 dias contam). Só números.
CREATE OR REPLACE FUNCTION ml.taxa_das_primeiras(p_marca text, p_aviso boolean, p_de timestamptz, p_ate timestamptz)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('enviadas', x.enviadas, 'responderam', x.responderam,
           'taxa', CASE WHEN x.enviadas > 0 THEN round(100.0 * x.responderam / x.enviadas, 1) END)
  FROM (SELECT count(*) AS enviadas,
               count(*) FILTER (WHERE EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = h.contato_id AND e.direcao = 'entrada'
                                               AND e.criada_em >= h.enviada_em AND e.criada_em < h.enviada_em + interval '3 days')) AS responderam
        FROM ml.mensagens h JOIN ml.lotes l ON l.id = h.lote_id JOIN ml.contatos k ON k.id = h.contato_id
        JOIN ml.missoes mi ON mi.id = k.missao_id
        WHERE h.direcao = 'saida' AND h.parte_de IS NULL AND h.estado = 'enviada' AND l.tipo = 'primeiro'
          AND mi.papel = 'prospeccao' AND mi.negocio = p_marca AND h.aviso_ia = p_aviso
          AND h.enviada_em >= p_de AND h.enviada_em < LEAST(p_ate, now() - interval '3 days')) x;
$fn$;
COMMENT ON FUNCTION ml.taxa_das_primeiras(text, boolean, timestamptz, timestamptz) IS 'As primeiras mensagens de prospecção de uma marca num período, com ou sem o aviso de IA, e a taxa de resposta em até 3 dias (DEC-306). Só números.';
REVOKE ALL ON FUNCTION ml.taxa_das_primeiras(text, boolean, timestamptz, timestamptz) FROM PUBLIC;

-- Para cada marca com o aviso ligado há 14 dias ou mais: a taxa com o aviso (desde que ligou) e a das 8 semanas de
-- antes, sem ele. A comparação só vale com 20 mensagens ou mais de cada lado; a queda é relativa (de 10% para 8% é
-- 20%). Na RXSync, com a queda de até 20% e o avx.aviso_ia desligado, ela sugere ligar o da AVX.
CREATE OR REPLACE FUNCTION ml.comparar_aviso_ia()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH t AS (
    SELECT l.marca, l.desde,
           ml.taxa_das_primeiras(l.marca, true, l.desde, now()) AS com,
           ml.taxa_das_primeiras(l.marca, false, l.desde - interval '56 days', l.desde) AS sem
    FROM (SELECT tp.marca,
                 -- A última vez que o Jean ligou (um PR que muda o texto do touch point não recomeça a conta).
                 COALESCE((SELECT max(r.quando) FROM ml.touch_points_registro r WHERE r.nome = tp.nome AND r.para AND NOT r.de),
                          tp.mudado_em) AS desde
          FROM ml.touch_points tp
          WHERE tp.nome IN ('rxsync.aviso_ia', 'avx.aviso_ia') AND tp.ligado AND tp.construido) l
    WHERE l.desde <= now() - interval '14 days'
      -- Sem 20 mensagens de cada lado em 10 semanas, a comparação sai do resumo (não repete "poucas" para sempre).
      AND l.desde > now() - interval '70 days'),
  c AS (
    SELECT t.*, (t.com->>'enviadas')::int >= 20 AND (t.sem->>'enviadas')::int >= 20 AND (t.sem->>'taxa')::numeric > 0 AS basta,
           CASE WHEN (t.sem->>'taxa')::numeric > 0
                THEN round(100 * ((t.sem->>'taxa')::numeric - COALESCE((t.com->>'taxa')::numeric, 0)) / (t.sem->>'taxa')::numeric) END AS queda
    FROM t)
  SELECT COALESCE(jsonb_agg(jsonb_build_object('marca', c.marca,
           'dias', (now()::date - (c.desde AT TIME ZONE 'America/Sao_Paulo')::date),
           'com', c.com, 'sem', c.sem, 'basta', c.basta, 'queda', CASE WHEN c.basta THEN c.queda END,
           'sugere_avx', c.marca = 'rxsync' AND c.basta AND c.queda <= 20
                         AND NOT EXISTS (SELECT 1 FROM ml.touch_points a WHERE a.nome = 'avx.aviso_ia' AND a.ligado))
         ORDER BY c.marca), '[]'::jsonb)
  FROM c;
$fn$;
COMMENT ON FUNCTION ml.comparar_aviso_ia() IS 'O resumo da semana: para cada marca com o aviso de IA ligado há 14 dias ou mais, a taxa de resposta das primeiras mensagens com o aviso e a das 8 semanas de antes, sem ele; a queda relativa só com 20 mensagens de cada lado; na RXSync, com a queda de até 20%, a sugestão de ligar o avx.aviso_ia (DEC-306). Só números.';
REVOKE ALL ON FUNCTION ml.comparar_aviso_ia() FROM PUBLIC;

-- O resumo da semana (a do 079), com a comparação do aviso de IA.
CREATE OR REPLACE FUNCTION ml.resumo_da_semana(p_dia date)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH sem AS (SELECT ((p_dia - 6)::timestamp AT TIME ZONE 'America/Sao_Paulo') AS de)
  SELECT jsonb_build_object(
    'dia', to_char(p_dia, 'YYYY-MM-DD'),
    -- Cada vez que ela chamou o Jean: a pergunta que não sabia e a resposta que segurou.
    'chamou', (SELECT count(*) FROM ml.escaladas e, sem s WHERE e.tipo IN ('pergunta', 'retida') AND e.criada_em >= s.de),
    'oficiais', (SELECT count(*) FROM ml.respostas_oficiais r, sem s WHERE r.estado <> 'recusada' AND r.criada_em >= s.de),
    'sem_resposta', (SELECT count(*) FROM ml.escaladas e, sem s WHERE e.tipo IN ('pergunta', 'retida') AND e.estado = 'esperando' AND e.criada_em >= s.de),
    'vencidas', ml.respostas_vencidas(p_dia),
    'aviso_ia', ml.comparar_aviso_ia());
$fn$;
COMMENT ON FUNCTION ml.resumo_da_semana(date) IS 'O resumo da semana (seção 7.10, DEC-262): quantas vezes ela chamou o Jean, quantas respostas viraram para todos, o que ficou sem resposta, as respostas vencidas e a comparação do aviso de IA (DEC-306); só números e os assuntos do arquivo oficial.';
REVOKE ALL ON FUNCTION ml.resumo_da_semana(date) FROM PUBLIC;
