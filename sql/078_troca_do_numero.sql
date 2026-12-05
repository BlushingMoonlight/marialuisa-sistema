-- 078_troca_do_numero.sql — A troca do número (o passo 7 do plano docs/planos/maria-funcionaria.md, seção 7.9;
-- DEC-261; travas 12, 17 e 78). Tudo depende do geral.trocar_numero, que continua a construir: a instância reserva e a
-- credencial dela no n8n ainda não existem, então o "trocar o número" (o comando 82) sempre recusa e nada muda. O que
-- vale já no Merge é só o caminho novo dos envios (o 25 lê aqui qual instância está ativa: a principal, até a troca).
--
-- Quem usa: o 25 (ml.instancia_ativa), o 82 (ml.pedir_troca_de_numero, ml.situacao_do_numero), o 04 (ml.troca_pendente,
--   ml.conferir_troca) e o 22, que manda o aviso do número novo pela fila de sempre.
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS, CREATE TABLE IF NOT EXISTS e CREATE OR REPLACE.
-- O que é:
--   - ml.estado_geral.instancia_ativa: a principal ou a reserva; nasce na principal.
--   - ml.trocas_de_numero: cada troca pedida, sem número nenhum (só quando, o estado e quantos avisos saíram).
--   - ml.pedir_troca_de_numero: com o geral.trocar_numero ligado (construído, sem o "parar tudo"), abre a troca; a
--     troca aberta vale 10 minutos.
--   - ml.conferir_troca: o 04 pergunta à Evolution se a reserva conectou; conectada, a reserva vira a ativa, o número
--     fica no ar e as conversas em andamento recebem o aviso curto do número novo, na fila de envio; sem conectar em 10
--     minutos, a troca falha e nada muda.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. A instância ativa e as trocas
-- ---------------------------------------------------------------------------------------------------------------

ALTER TABLE ml.estado_geral ADD COLUMN IF NOT EXISTS instancia_ativa text NOT NULL DEFAULT 'principal'
  CHECK (instancia_ativa IN ('principal', 'reserva'));
COMMENT ON COLUMN ml.estado_geral.instancia_ativa IS 'Por qual instância da Evolution ela fala: a principal ou a reserva, depois da troca do número (DEC-261, trava 78). O 25 lê aqui; os nomes das instâncias ficam só no 25.';

CREATE TABLE IF NOT EXISTS ml.trocas_de_numero (
  id          bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  de          text        NOT NULL CHECK (de IN ('principal', 'reserva')),
  para        text        NOT NULL CHECK (para IN ('principal', 'reserva') AND para <> de),
  pedida_em   timestamptz NOT NULL DEFAULT now(),
  estado      text        NOT NULL DEFAULT 'pedida' CHECK (estado IN ('pedida', 'feita', 'falhou')),
  acabou_em   timestamptz,
  avisos      integer     NOT NULL DEFAULT 0 CHECK (avisos >= 0)
);
COMMENT ON TABLE  ml.trocas_de_numero IS 'Cada troca do número pedida pelo Jean (o comando 82, DEC-261). Sem número de telefone nem código de pareamento.';
COMMENT ON COLUMN ml.trocas_de_numero.id IS 'O número da troca.';
COMMENT ON COLUMN ml.trocas_de_numero.de IS 'A instância que estava ativa.';
COMMENT ON COLUMN ml.trocas_de_numero.para IS 'A instância que passa a ser a ativa quando conectar.';
COMMENT ON COLUMN ml.trocas_de_numero.pedida_em IS 'Quando o Jean pediu.';
COMMENT ON COLUMN ml.trocas_de_numero.estado IS 'pedida (esperando a conexão, até 10 minutos), feita ou falhou (não conectou a tempo; nada mudou).';
COMMENT ON COLUMN ml.trocas_de_numero.acabou_em IS 'Quando ficou feita ou falhou.';
COMMENT ON COLUMN ml.trocas_de_numero.avisos IS 'Quantas conversas em andamento receberam o aviso do número novo.';
CREATE UNIQUE INDEX IF NOT EXISTS trocas_uma_pedida ON ml.trocas_de_numero ((true)) WHERE estado = 'pedida';

-- ---------------------------------------------------------------------------------------------------------------
-- 2. As funções
-- ---------------------------------------------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION ml.instancia_ativa()
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT g.instancia_ativa FROM ml.estado_geral g WHERE g.id), 'principal');
$fn$;
COMMENT ON FUNCTION ml.instancia_ativa() IS 'Workflow 25: por qual instância ela fala agora, a principal ou a reserva (DEC-261).';
REVOKE ALL ON FUNCTION ml.instancia_ativa() FROM PUBLIC;

-- O comando 82, "trocar o número": com o geral.trocar_numero ligado, abre a troca para a outra instância e devolve qual
-- conectar. Nunca manda mensagem; a troca aberta vale 10 minutos (depois, o 04 a marca como falha).
CREATE OR REPLACE FUNCTION ml.pedir_troca_de_numero()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE g ml.estado_geral; t ml.trocas_de_numero; v_para text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM ml.touch_points WHERE nome = 'geral.trocar_numero' AND construido) THEN
    PERFORM ml.anotar_comando('trocar_numero', NULL, false, 'ainda_nao_construido');
    RETURN jsonb_build_object('ok', false, 'motivo', 'ainda_nao_construido');
  END IF;
  IF NOT ml.touch_point_ligado('geral.trocar_numero') THEN
    PERFORM ml.anotar_comando('trocar_numero', NULL, false, 'desligado');
    RETURN jsonb_build_object('ok', false, 'motivo', 'desligado');
  END IF;
  SELECT * INTO g FROM ml.estado_geral WHERE id FOR UPDATE;
  -- A mesma ordem dos travamentos da ml.conferir_troca: o estado geral, depois a troca.
  SELECT * INTO t FROM ml.trocas_de_numero WHERE estado = 'pedida' FOR UPDATE;
  IF FOUND AND t.pedida_em > now() - interval '10 minutes' THEN
    PERFORM ml.anotar_comando('trocar_numero', NULL, true, 'ja_pedida');
    RETURN jsonb_build_object('ok', true, 'troca_id', t.id, 'conectar', t.para, 'ja_pedida', true);
  END IF;
  IF FOUND THEN
    UPDATE ml.trocas_de_numero SET estado = 'falhou', acabou_em = now() WHERE id = t.id AND estado = 'pedida';
  END IF;
  v_para := CASE WHEN g.instancia_ativa = 'principal' THEN 'reserva' ELSE 'principal' END;
  INSERT INTO ml.trocas_de_numero (de, para) VALUES (g.instancia_ativa, v_para) RETURNING * INTO t;
  PERFORM ml.anotar_comando('trocar_numero', NULL, true, NULL);
  RETURN jsonb_build_object('ok', true, 'troca_id', t.id, 'conectar', t.para, 'ja_pedida', false);
END
$fn$;
COMMENT ON FUNCTION ml.pedir_troca_de_numero() IS 'Comando 82: com o geral.trocar_numero ligado, abre a troca para a outra instância (10 minutos para conectar); nunca manda mensagem (seção 7.9, DEC-261).';
REVOKE ALL ON FUNCTION ml.pedir_troca_de_numero() FROM PUBLIC;

-- O comando 82 com a ação "ver": qual instância está ativa, se o número está no ar e a última troca.
CREATE OR REPLACE FUNCTION ml.situacao_do_numero()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('ok', true, 'ativa', g.instancia_ativa, 'no_ar', g.numero_no_ar,
           'conferido_em', g.numero_conferido_em,
           'troca_construida', COALESCE((SELECT t.construido FROM ml.touch_points t WHERE t.nome = 'geral.trocar_numero'), false),
           'troca_ligada', ml.touch_point_ligado('geral.trocar_numero'),
           'ultima_troca', (SELECT jsonb_build_object('id', x.id, 'de', x.de, 'para', x.para, 'pedida_em', x.pedida_em,
                                                      'estado', x.estado, 'acabou_em', x.acabou_em, 'avisos', x.avisos)
                            FROM ml.trocas_de_numero x ORDER BY x.id DESC LIMIT 1))
  FROM ml.estado_geral g WHERE g.id;
$fn$;
COMMENT ON FUNCTION ml.situacao_do_numero() IS 'Comando 82, "ver": a instância ativa, o número no ar e a última troca (DEC-261).';
REVOKE ALL ON FUNCTION ml.situacao_do_numero() FROM PUBLIC;

-- O 04: a instância que a troca aberta quer conectar, para perguntar à Evolution (vazio sem troca aberta).
CREATE OR REPLACE FUNCTION ml.troca_pendente()
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT t.para FROM ml.trocas_de_numero t WHERE t.estado = 'pedida'), '');
$fn$;
COMMENT ON FUNCTION ml.troca_pendente() IS 'Workflow 04: a instância que a troca aberta quer conectar, ou vazio (DEC-261).';
REVOKE ALL ON FUNCTION ml.troca_pendente() FROM PUBLIC;

-- O aviso curto do número novo: texto fixo, sem IA, sem emoji (DEC-007), sem o nome de quem quer que seja.
CREATE OR REPLACE FUNCTION ml.texto_do_numero_novo()
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT 'Oi, aqui é a Maria Luísa. Troquei de número: daqui em diante a nossa conversa segue por este aqui.'::text;
$fn$;
COMMENT ON FUNCTION ml.texto_do_numero_novo() IS 'O aviso curto que as conversas em andamento recebem do número novo (seção 7.9, DEC-261).';
REVOKE ALL ON FUNCTION ml.texto_do_numero_novo() FROM PUBLIC;

-- O 04, com a troca aberta: 'open' quando a Evolution diz que a instância nova conectou. Conectada, ela vira a ativa, o
-- número fica no ar, e cada conversa em andamento (a pessoa escreveu nos últimos 7 dias, a missão andando, o contato
-- ativo e sem pausa, fora do "pare" e da lista do Jean, nunca um grupo) recebe o aviso do número novo, na fila: para
-- quem escreveu, é resposta e sai na hora, pela conferência de sempre. Sem conectar em 10 minutos, ou com o "parar
-- tudo" ou o touch point desligado no meio, a troca falha e nada muda.
CREATE OR REPLACE FUNCTION ml.conferir_troca(p_estado text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE t ml.trocas_de_numero; n integer := 0;
BEGIN
  -- A mesma ordem dos travamentos da ml.pedir_troca_de_numero: o estado geral, depois a troca.
  PERFORM 1 FROM ml.estado_geral WHERE id FOR UPDATE;
  SELECT * INTO t FROM ml.trocas_de_numero WHERE estado = 'pedida' FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('acao', 'nada'); END IF;
  -- O "parar tudo" ou o touch point desligado no meio da troca: ela falha, e nada muda.
  IF NOT ml.touch_point_ligado('geral.trocar_numero') THEN
    UPDATE ml.trocas_de_numero SET estado = 'falhou', acabou_em = now() WHERE id = t.id;
    RETURN jsonb_build_object('acao', 'falhou', 'troca_id', t.id, 'motivo', 'desligado');
  END IF;
  IF p_estado = 'open' AND t.pedida_em > now() - interval '10 minutes' THEN
    UPDATE ml.estado_geral SET instancia_ativa = t.para, numero_no_ar = true, numero_conferido_em = now() WHERE id;
    INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado)
    SELECT k.id, k.numero_hmac, NULL, 'saida', ml.texto_do_numero_novo(), 'fixa', 'na_fila'
    FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE k.ativo AND k.tipo <> 'grupo' AND k.pausado_em IS NULL AND k.estado <> 'saiu'
      AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND mi.estado = 'em_andamento'
      -- Só quem escreveu nos últimos 7 dias: para essa pessoa o aviso é resposta, e sai na hora pela fila, sem contar
      -- no ritmo da prospecção nem esperar a janela.
      AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em > now() - interval '7 days')
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder x WHERE x.numero_hmac = k.numero_hmac);
    GET DIAGNOSTICS n = ROW_COUNT;
    UPDATE ml.trocas_de_numero SET estado = 'feita', acabou_em = now(), avisos = n WHERE id = t.id;
    RETURN jsonb_build_object('acao', 'feita', 'troca_id', t.id, 'avisos', n);
  END IF;
  IF t.pedida_em <= now() - interval '10 minutes' THEN
    UPDATE ml.trocas_de_numero SET estado = 'falhou', acabou_em = now() WHERE id = t.id;
    RETURN jsonb_build_object('acao', 'falhou', 'troca_id', t.id);
  END IF;
  RETURN jsonb_build_object('acao', 'nada');
END
$fn$;
COMMENT ON FUNCTION ml.conferir_troca(text) IS 'Workflow 04: a troca aberta conectou (a nova vira a ativa, e as conversas em andamento recebem o aviso do número novo, na fila) ou falhou em 10 minutos (nada muda); seção 7.9, trava 78, DEC-261.';
REVOKE ALL ON FUNCTION ml.conferir_troca(text) FROM PUBLIC;
