-- 063_diario_de_bordo.sql — O diário de bordo (DEC-217, trava 65) e o teto de verba que soma a Anthropic e a OpenAI
-- (DEC-206, DEC-225, trava 62).
--
-- Quem usa: o 06 (cada resposta da IA: ml.registrar_ia; o teto antes de chamar: ml.verba_livre), os gatilhos da
--   ml.mensagens (cada mensagem que chega, sai ou é descartada), o 22 (refaz os totais a cada minuto), o 02 (limpa o
--   que passou dos 6 meses), o 05 (a verba que voltou, ml.verba_livre_agora) e, mais tarde, os outros papéis, o relatório e o painel.
-- Pode rodar de novo: sim. CREATE TABLE IF NOT EXISTS, as linhas de partida com ON CONFLICT DO NOTHING,
--   CREATE OR REPLACE, DROP TRIGGER IF EXISTS antes de cada gatilho.
-- O que é:
--   - ml.diario: uma linha por passo, só de acréscimo (nada se edita; só sai o que passou dos 6 meses), com os nomes do
--     padrão GenAI do OpenTelemetry e nenhum texto de mensagem; o resumo é um código do vocabulário fixo.
--   - ml.apelidos: o apelido de cada contato (c-xxxxxxxx). O diário guarda só o apelido; no "esquece", no opt-out e na
--     saída, a ligação com o contato é apagada na hora, e o diário fica sem como chegar à pessoa.
--   - ml.diario_dias e ml.diario_meses: os totais, refeitos a cada minuto; os dias ficam 6 meses, os meses ficam.
--   - ml.verba: o teto de R$ 150 por mês (e o do dia, quando houver), em reais, somando as duas empresas pelo diário.
-- Apaga dado: não (a limpeza dos 6 meses roda no 02, pela ml.limpar_diario).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- Os apelidos ----------
CREATE TABLE IF NOT EXISTS ml.apelidos (
  contato_id bigint      PRIMARY KEY REFERENCES ml.contatos ON DELETE CASCADE,
  apelido    text        NOT NULL UNIQUE CHECK (apelido ~ '^c-[0-9a-f]{8}$'),
  criado_em  timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  ml.apelidos IS 'O apelido de cada contato no diário de bordo (DEC-217). Apagado na hora no esquece, no opt-out e na saída (trava 65).';
COMMENT ON COLUMN ml.apelidos.contato_id IS 'O contato.';
COMMENT ON COLUMN ml.apelidos.apelido IS 'O apelido, c- e 8 letras sorteadas; não diz nada da pessoa.';
COMMENT ON COLUMN ml.apelidos.criado_em IS 'Quando o apelido nasceu.';

-- O apelido de um contato, criado na primeira vez. Quem foi esquecido, saiu, teve os dados apagados ou pediu para sair
-- não ganha apelido (nada no diário volta a apontar para ele).
CREATE OR REPLACE FUNCTION ml.apelido_do_contato(p_contato bigint)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v text;
BEGIN
  IF p_contato IS NULL THEN RETURN NULL; END IF;
  SELECT apelido INTO v FROM ml.apelidos WHERE contato_id = p_contato;
  IF FOUND THEN RETURN v; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL OR k.estado = 'saiu'
     OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac) THEN
    RETURN NULL;
  END IF;
  LOOP
    v := 'c-' || substr(md5(random()::text || clock_timestamp()::text), 1, 8);
    INSERT INTO ml.apelidos (contato_id, apelido) VALUES (p_contato, v) ON CONFLICT DO NOTHING;
    IF FOUND THEN RETURN v; END IF;
    SELECT apelido INTO v FROM ml.apelidos WHERE contato_id = p_contato;
    IF FOUND THEN RETURN v; END IF;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.apelido_do_contato(bigint) IS 'O apelido do contato no diário, criado na primeira vez; nenhum para quem foi esquecido, saiu ou pediu para sair (DEC-217).';
REVOKE ALL ON FUNCTION ml.apelido_do_contato(bigint) FROM PUBLIC;

-- No esquece, na saída, no apagar dos 6 meses e no opt-out, a ligação do apelido com o contato sai na hora.
CREATE OR REPLACE FUNCTION ml.apelido_apagar_contato()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.esquecido_em IS NOT NULL OR NEW.apagado_em IS NOT NULL OR NEW.estado = 'saiu' THEN
    DELETE FROM ml.apelidos WHERE contato_id = NEW.id;
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.apelido_apagar_contato() IS 'Gatilho da ml.contatos: o esquecido, o que saiu ou teve os dados apagados perde o apelido do diário (trava 65).';
REVOKE ALL ON FUNCTION ml.apelido_apagar_contato() FROM PUBLIC;
DROP TRIGGER IF EXISTS apelido_apagar ON ml.contatos;
CREATE TRIGGER apelido_apagar AFTER UPDATE OF esquecido_em, apagado_em, estado ON ml.contatos
  FOR EACH ROW EXECUTE FUNCTION ml.apelido_apagar_contato();

CREATE OR REPLACE FUNCTION ml.apelido_apagar_bloqueio()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  DELETE FROM ml.apelidos a USING ml.contatos k WHERE a.contato_id = k.id AND k.numero_hmac = NEW.numero_hmac;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.apelido_apagar_bloqueio() IS 'Gatilho da ml.bloqueios: quem pediu para sair perde o apelido do diário, em todas as missões (trava 65).';
REVOKE ALL ON FUNCTION ml.apelido_apagar_bloqueio() FROM PUBLIC;
DROP TRIGGER IF EXISTS apelido_apagar ON ml.bloqueios;
CREATE TRIGGER apelido_apagar AFTER INSERT ON ml.bloqueios FOR EACH ROW EXECUTE FUNCTION ml.apelido_apagar_bloqueio();

-- O apelido que já existe, de quem está bloqueado, esquecido ou saiu, sai também (rodar de novo não traz de volta).
DELETE FROM ml.apelidos a USING ml.contatos k
WHERE a.contato_id = k.id AND (k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL OR k.estado = 'saiu'
  OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac));

-- ---------- O diário ----------
CREATE TABLE IF NOT EXISTS ml.diario (
  id              bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  em              timestamptz NOT NULL DEFAULT now(),
  rastro          text        CHECK (rastro ~ '^[A-Za-z0-9_-]{1,64}$'),
  papel           text        NOT NULL CHECK (papel IN ('diretora', 'supervisora', 'pesquisadora', 'maria', 'revisora', 'analista', 'n8n')),
  manual_versao   text        CHECK (manual_versao ~ '^[0-9a-f]{40}$'),
  operacao        text        NOT NULL CHECK (operacao IN ('chat', 'batch', 'busca', 'receber', 'enviar', 'descartar', 'reter', 'teto')),
  de_quem         text        CHECK (de_quem ~ '^[a-z0-9_-]{1,40}$'),
  para_quem       text        CHECK (para_quem ~ '^[a-z0-9_-]{1,40}$'),
  missao_id       bigint,
  frente          text        CHECK (frente ~ '^[a-z0-9_-]{1,80}$'),
  apelido         text        CHECK (apelido ~ '^c-[0-9a-f]{8}$'),
  resultado       text        NOT NULL CHECK (resultado ~ '^[a-z_]{1,40}$'),
  empresa         text        CHECK (empresa IN ('anthropic', 'openai')),
  modelo          text        CHECK (modelo ~ '^[a-z0-9][a-z0-9.-]{2,60}$'),
  tokens_entrada  bigint      NOT NULL DEFAULT 0 CHECK (tokens_entrada >= 0),
  tokens_saida    bigint      NOT NULL DEFAULT 0 CHECK (tokens_saida >= 0),
  tokens_cache    bigint      NOT NULL DEFAULT 0 CHECK (tokens_cache >= 0),
  custo_usd       numeric     NOT NULL DEFAULT 0 CHECK (custo_usd >= 0),
  custo_reais     numeric     NOT NULL DEFAULT 0 CHECK (custo_reais >= 0),
  cache_acertou   boolean,
  erro_tipo       text        CHECK (erro_tipo ~ '^[a-z0-9_]{1,40}$'),
  resumo          text        CHECK (resumo ~ '^[a-z0-9_]{1,40}( [a-z0-9_]{1,40}){0,5}$')
);
CREATE INDEX IF NOT EXISTS diario_em ON ml.diario (em);
COMMENT ON TABLE  ml.diario IS 'O diário de bordo (DEC-217, trava 65): uma linha por passo, só de acréscimo, sem texto de mensagem; guarda 6 meses.';
COMMENT ON COLUMN ml.diario.id IS 'O número da linha.';
COMMENT ON COLUMN ml.diario.em IS 'A hora do passo.';
COMMENT ON COLUMN ml.diario.rastro IS 'O rastro que junta os passos de uma mesma coisa (o trace do OpenTelemetry), quando houver.';
COMMENT ON COLUMN ml.diario.papel IS 'Quem fez o passo: um dos 6 papéis ou o n8n.';
COMMENT ON COLUMN ml.diario.manual_versao IS 'O commit do manual que o papel leu, quando leu.';
COMMENT ON COLUMN ml.diario.operacao IS 'O que foi feito (gen_ai.operation.name): chat, batch, busca, receber, enviar, descartar, reter ou teto.';
COMMENT ON COLUMN ml.diario.de_quem IS 'De quem veio (o papel, contato ou jean).';
COMMENT ON COLUMN ml.diario.para_quem IS 'Para quem foi (o papel, contato ou jean).';
COMMENT ON COLUMN ml.diario.missao_id IS 'A missão, quando houver (sem chave estrangeira: a linha fica quando a missão sai).';
COMMENT ON COLUMN ml.diario.frente IS 'A frente do plano (negócio, nicho e cidade), quando houver (DEC-207).';
COMMENT ON COLUMN ml.diario.apelido IS 'O apelido do contato (ml.apelidos), nunca o número nem o nome.';
COMMENT ON COLUMN ml.diario.resultado IS 'Como acabou, num código fixo (ok, enviada, descartada, o motivo).';
COMMENT ON COLUMN ml.diario.empresa IS 'A empresa da IA (gen_ai.provider.name): anthropic ou openai.';
COMMENT ON COLUMN ml.diario.modelo IS 'O modelo da IA (gen_ai.request.model).';
COMMENT ON COLUMN ml.diario.tokens_entrada IS 'Tokens de entrada sem cache (gen_ai.usage.input_tokens).';
COMMENT ON COLUMN ml.diario.tokens_saida IS 'Tokens de saída (gen_ai.usage.output_tokens).';
COMMENT ON COLUMN ml.diario.tokens_cache IS 'Tokens lidos do cache.';
COMMENT ON COLUMN ml.diario.custo_usd IS 'O custo do passo, em dólares, pela tabela de preços (ml.ia_config).';
COMMENT ON COLUMN ml.diario.custo_reais IS 'O custo em reais, pelo câmbio da ml.verba na hora do passo (o teto soma esta coluna).';
COMMENT ON COLUMN ml.diario.cache_acertou IS 'Se o cache foi lido.';
COMMENT ON COLUMN ml.diario.erro_tipo IS 'O tipo do erro (error.type), num código fixo, quando houver.';
COMMENT ON COLUMN ml.diario.resumo IS 'Um resumo curto montado pelo código, só com palavras do vocabulário fixo (até 6 códigos); nunca texto livre.';

-- Só de acréscimo: nada se edita; só sai o que passou dos 6 meses.
CREATE OR REPLACE FUNCTION ml.diario_so_acrescimo()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF TG_OP = 'UPDATE' THEN RAISE EXCEPTION 'o diário de bordo não se edita (trava 65)'; END IF;
  IF OLD.em > now() - interval '6 months' THEN RAISE EXCEPTION 'o diário de bordo só perde o que passou dos 6 meses (trava 65)'; END IF;
  RETURN OLD;
END
$fn$;
COMMENT ON FUNCTION ml.diario_so_acrescimo() IS 'Gatilho da ml.diario: nenhuma edição; só sai a linha com mais de 6 meses (trava 65).';
REVOKE ALL ON FUNCTION ml.diario_so_acrescimo() FROM PUBLIC;
DROP TRIGGER IF EXISTS so_acrescimo ON ml.diario;
CREATE TRIGGER so_acrescimo BEFORE UPDATE OR DELETE ON ml.diario FOR EACH ROW EXECUTE FUNCTION ml.diario_so_acrescimo();

-- O TRUNCATE não passa pelo gatilho de cada linha: um gatilho próprio o recusa sempre.
CREATE OR REPLACE FUNCTION ml.diario_sem_truncate()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  RAISE EXCEPTION 'diario_so_acrescimo';
END
$fn$;
COMMENT ON FUNCTION ml.diario_sem_truncate() IS 'Gatilho da ml.diario: recusa o TRUNCATE (trava 65).';
REVOKE ALL ON FUNCTION ml.diario_sem_truncate() FROM PUBLIC;
DROP TRIGGER IF EXISTS sem_truncate ON ml.diario;
CREATE TRIGGER sem_truncate BEFORE TRUNCATE ON ml.diario FOR EACH STATEMENT EXECUTE FUNCTION ml.diario_sem_truncate();

-- ---------- A verba (DEC-206, DEC-225) ----------
CREATE TABLE IF NOT EXISTS ml.verba (
  id             boolean     PRIMARY KEY DEFAULT true CHECK (id),
  teto_mes_reais numeric     NOT NULL CHECK (teto_mes_reais > 0),
  teto_dia_reais numeric     CHECK (teto_dia_reais > 0),
  cambio         numeric     NOT NULL CHECK (cambio > 0),
  cortada        text        CHECK (cortada IN ('dia', 'mes')),
  cortada_em     timestamptz,
  mudou_em       timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE  ml.verba IS 'O teto de verba da IA (DEC-206, DEC-225, trava 62): por mês e, quando houver, por dia, em reais, somando a Anthropic e a OpenAI pelo diário.';
COMMENT ON COLUMN ml.verba.id IS 'Linha única.';
COMMENT ON COLUMN ml.verba.teto_mes_reais IS 'O teto do mês do calendário (horário de Brasília), em reais.';
COMMENT ON COLUMN ml.verba.teto_dia_reais IS 'O teto do dia, em reais; vazio, sem teto do dia (o da cerca entra com o "bora trabalhar", DEC-210).';
COMMENT ON COLUMN ml.verba.cambio IS 'Reais por dólar, para converter o custo de cada passo.';
COMMENT ON COLUMN ml.verba.cortada IS 'O teto que cortou a IA agora (dia ou mes), ou vazio.';
COMMENT ON COLUMN ml.verba.cortada_em IS 'Quando cortou.';
COMMENT ON COLUMN ml.verba.mudou_em IS 'Quando o teto ou o câmbio mudou.';
-- R$ 150 por mês (DEC-206); o câmbio da estimativa de 03/12/2026 (R$ 5,59), corrigido por um SQL novo.
INSERT INTO ml.verba (id, teto_mes_reais, teto_dia_reais, cambio) VALUES (true, 150, NULL, 5.59) ON CONFLICT (id) DO NOTHING;

-- A conta, só de leitura: o gasto de hoje e do mês, em reais, pelo diário (as duas empresas), e o teto que corta agora.
CREATE OR REPLACE FUNCTION ml.verba_conta()
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v ml.verba;
  v_hoje  timestamptz := date_trunc('day', now() AT TIME ZONE 'America/Sao_Paulo') AT TIME ZONE 'America/Sao_Paulo';
  v_mes   timestamptz := date_trunc('month', now() AT TIME ZONE 'America/Sao_Paulo') AT TIME ZONE 'America/Sao_Paulo';
  v_dia_g numeric; v_mes_g numeric;
BEGIN
  SELECT * INTO v FROM ml.verba WHERE id;
  SELECT COALESCE(sum(custo_reais) FILTER (WHERE em >= v_hoje), 0), COALESCE(sum(custo_reais), 0)
    INTO v_dia_g, v_mes_g FROM ml.diario WHERE em >= v_mes;
  RETURN jsonb_build_object('corta', CASE WHEN v_mes_g >= v.teto_mes_reais THEN 'mes'
                                          WHEN v.teto_dia_reais IS NOT NULL AND v_dia_g >= v.teto_dia_reais THEN 'dia' END,
    'gasto_dia', round(v_dia_g, 2), 'gasto_mes', round(v_mes_g, 2), 'teto_dia', v.teto_dia_reais, 'teto_mes', v.teto_mes_reais);
END
$fn$;
COMMENT ON FUNCTION ml.verba_conta() IS 'A conta do teto, só de leitura: o gasto do dia e do mês em reais, pelo diário, e o teto que corta agora (DEC-225).';
REVOKE ALL ON FUNCTION ml.verba_conta() FROM PUBLIC;

-- O 06, antes de chamar a IA: se a IA ainda pode ser chamada. Quando um teto corta, marca uma vez (avisar: true só na
-- primeira, para o aviso ao Jean sair uma vez e o diário ganhar uma linha só por corte).
CREATE OR REPLACE FUNCTION ml.verba_livre()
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
    v_avisar := true;
  END IF;
  RETURN (c - 'corta') || jsonb_build_object('ok', v_corta IS NULL, 'motivo', CASE WHEN v_corta IS NOT NULL THEN 'teto_do_' || v_corta END,
    'avisar', v_avisar);
END
$fn$;
COMMENT ON FUNCTION ml.verba_livre() IS 'Workflow 06, antes de chamar a IA: o gasto do dia e do mês em reais, pelo diário, somando as duas empresas, e se um teto cortou (avisar só na primeira vez, DEC-225, trava 62).';
REVOKE ALL ON FUNCTION ml.verba_livre() FROM PUBLIC;

-- O 05, de hora em hora, antes de mandar de novo à IA as mensagens que esperam: true se a verba está livre pela conta
-- de agora (não só pela marca). O corte que acabou (o dia ou o mês virou, ou o teto subiu) sai da marca e ganha a linha
-- "voltou" no diário; com o teto ainda cortando, nada volta, nada se grava e as tentativas de cada mensagem não se gastam.
CREATE OR REPLACE FUNCTION ml.verba_livre_agora()
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v ml.verba;
BEGIN
  SELECT * INTO v FROM ml.verba WHERE id FOR UPDATE;
  IF ml.verba_conta()->>'corta' IS NOT NULL THEN RETURN false; END IF;
  IF v.cortada IS NOT NULL THEN
    UPDATE ml.verba SET cortada = NULL, cortada_em = NULL WHERE id;
    INSERT INTO ml.diario (papel, operacao, resultado, resumo) VALUES ('n8n', 'teto', 'voltou', 'teto_do_' || v.cortada);
  END IF;
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.verba_livre_agora() IS 'Workflow 05: true quando a verba está livre pela conta de agora; o corte que acabou sai da marca, com a linha "voltou" no diário; com o teto cortando, nada se grava (DEC-225).';
REVOKE ALL ON FUNCTION ml.verba_livre_agora() FROM PUBLIC;
DROP FUNCTION IF EXISTS ml.verba_voltou();

-- ---------- O registro de cada passo ----------
-- Uma resposta da IA: soma o gasto como antes (ml.somar_uso, o ciclo dos créditos) e grava a linha do diário, com o
-- custo em reais. Na mesma transação: se a gravação falhar, o passo para (trava 65).
CREATE OR REPLACE FUNCTION ml.registrar_ia(p_papel text, p_operacao text, p_modelo text, p_entrada bigint, p_saida bigint,
                                           p_cache bigint, p_resultado text DEFAULT 'ok', p_missao bigint DEFAULT NULL,
                                           p_contato bigint DEFAULT NULL, p_frente text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_preco jsonb; v_custo numeric; v_cambio numeric; r jsonb; v_manual text;
BEGIN
  r := ml.somar_uso(p_modelo, p_entrada, p_saida, p_cache);
  v_preco := (SELECT precos -> p_modelo FROM ml.ia_config WHERE id);
  v_custo := (COALESCE(p_entrada, 0) * (v_preco->>'entrada')::numeric + COALESCE(p_saida, 0) * (v_preco->>'saida')::numeric
            + COALESCE(p_cache, 0) * (v_preco->>'cache_leitura')::numeric) / 1000000;
  v_cambio := (SELECT cambio FROM ml.verba WHERE id);
  v_manual := (SELECT commit_origem FROM ml.manuais WHERE papel = 'papel_' || p_papel);
  -- A missão vem do contato, quando quem chamou passou só o contato (o 21).
  p_missao := COALESCE(p_missao, (SELECT missao_id FROM ml.contatos WHERE id = p_contato));
  INSERT INTO ml.diario (papel, manual_versao, operacao, de_quem, para_quem, missao_id, frente, apelido, resultado, empresa,
                         modelo, tokens_entrada, tokens_saida, tokens_cache, custo_usd, custo_reais, cache_acertou)
  VALUES (p_papel, v_manual, p_operacao, p_papel, CASE WHEN v_preco->>'provedor' = 'claude' THEN 'anthropic' ELSE 'openai' END,
          p_missao, p_frente, ml.apelido_do_contato(p_contato), p_resultado,
          CASE WHEN v_preco->>'provedor' = 'claude' THEN 'anthropic' ELSE 'openai' END, p_modelo,
          COALESCE(p_entrada, 0), COALESCE(p_saida, 0), COALESCE(p_cache, 0), v_custo, v_custo * v_cambio, COALESCE(p_cache, 0) > 0);
  RETURN r || jsonb_build_object('custo_reais', round(v_custo * v_cambio, 4));
END
$fn$;
COMMENT ON FUNCTION ml.registrar_ia(text, text, text, bigint, bigint, bigint, text, bigint, bigint, text) IS 'Os que chamam a IA (o 06): soma o gasto (ml.somar_uso) e grava a linha do diário com o custo em reais (DEC-217, DEC-225).';
REVOKE ALL ON FUNCTION ml.registrar_ia(text, text, text, bigint, bigint, bigint, text, bigint, bigint, text) FROM PUBLIC;

-- Cada mensagem que chega, sai, é retida ou descartada, pelo gatilho da ml.mensagens: o diário fica completo sem mexer
-- em cada workflow, e a gravação vai na mesma transação do passo.
CREATE OR REPLACE FUNCTION ml.diario_da_mensagem()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_op text; v_res text; v_mis bigint;
BEGIN
  IF TG_OP = 'INSERT' AND NEW.direcao = 'entrada' THEN v_op := 'receber'; v_res := 'recebida';
  ELSIF TG_OP = 'UPDATE' AND NEW.estado IS DISTINCT FROM OLD.estado AND NEW.direcao = 'saida' THEN
    v_op := CASE NEW.estado WHEN 'enviada' THEN 'enviar' WHEN 'descartada' THEN 'descartar' WHEN 'retida' THEN 'reter' END;
    v_res := CASE NEW.estado WHEN 'enviada' THEN 'enviada' ELSE COALESCE(NEW.motivo, NEW.estado) END;
  END IF;
  IF v_op IS NULL THEN RETURN NULL; END IF;
  v_mis := (SELECT missao_id FROM ml.contatos WHERE id = NEW.contato_id);
  INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, missao_id, apelido, resultado, resumo)
  VALUES ('maria', v_op,
          CASE WHEN NEW.direcao = 'entrada' THEN 'contato' ELSE 'maria' END,
          CASE WHEN NEW.direcao = 'entrada' THEN 'maria' ELSE 'contato' END,
          v_mis, ml.apelido_do_contato(NEW.contato_id), v_res,
          NEW.tipo || CASE WHEN NEW.direcao = 'saida' AND NEW.parte_de IS NOT NULL THEN ' parte' ELSE '' END
                   || CASE WHEN NEW.direcao = 'saida' AND NEW.retorno THEN ' retorno' ELSE '' END);
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.diario_da_mensagem() IS 'Gatilho da ml.mensagens: grava no diário cada mensagem que chega, sai, é retida ou descartada, sem o texto (DEC-217).';
REVOKE ALL ON FUNCTION ml.diario_da_mensagem() FROM PUBLIC;
DROP TRIGGER IF EXISTS diario ON ml.mensagens;
CREATE TRIGGER diario AFTER INSERT OR UPDATE OF estado ON ml.mensagens FOR EACH ROW EXECUTE FUNCTION ml.diario_da_mensagem();

-- ---------- Os totais ----------
CREATE TABLE IF NOT EXISTS ml.diario_dias (
  dia            date    NOT NULL,
  papel          text    NOT NULL,
  operacao       text    NOT NULL,
  resultado      text    NOT NULL,
  empresa        text    NOT NULL DEFAULT '',
  modelo         text    NOT NULL DEFAULT '',
  frente         text    NOT NULL DEFAULT '',
  missao_id      bigint  NOT NULL DEFAULT 0,
  passos         bigint  NOT NULL,
  contatos       bigint  NOT NULL,
  tokens_entrada bigint  NOT NULL,
  tokens_saida   bigint  NOT NULL,
  tokens_cache   bigint  NOT NULL,
  custo_usd      numeric NOT NULL,
  custo_reais    numeric NOT NULL,
  PRIMARY KEY (dia, papel, operacao, resultado, empresa, modelo, frente, missao_id)
);
COMMENT ON TABLE  ml.diario_dias IS 'Os totais do diário por dia (horário de Brasília), refeitos a cada minuto pelo 22; ficam 6 meses (DEC-217).';
COMMENT ON COLUMN ml.diario_dias.dia IS 'O dia.';
COMMENT ON COLUMN ml.diario_dias.papel IS 'O papel.';
COMMENT ON COLUMN ml.diario_dias.operacao IS 'A operação.';
COMMENT ON COLUMN ml.diario_dias.resultado IS 'O resultado.';
COMMENT ON COLUMN ml.diario_dias.empresa IS 'A empresa da IA, ou vazio.';
COMMENT ON COLUMN ml.diario_dias.modelo IS 'O modelo, ou vazio.';
COMMENT ON COLUMN ml.diario_dias.frente IS 'A frente, ou vazio.';
COMMENT ON COLUMN ml.diario_dias.missao_id IS 'A missão, ou 0.';
COMMENT ON COLUMN ml.diario_dias.passos IS 'Quantas linhas.';
COMMENT ON COLUMN ml.diario_dias.contatos IS 'Quantos apelidos diferentes.';
COMMENT ON COLUMN ml.diario_dias.tokens_entrada IS 'A soma dos tokens de entrada.';
COMMENT ON COLUMN ml.diario_dias.tokens_saida IS 'A soma dos tokens de saída.';
COMMENT ON COLUMN ml.diario_dias.tokens_cache IS 'A soma dos tokens do cache.';
COMMENT ON COLUMN ml.diario_dias.custo_usd IS 'A soma do custo em dólares.';
COMMENT ON COLUMN ml.diario_dias.custo_reais IS 'A soma do custo em reais.';

CREATE TABLE IF NOT EXISTS ml.diario_meses (
  mes            date    NOT NULL,
  papel          text    NOT NULL,
  operacao       text    NOT NULL,
  resultado      text    NOT NULL,
  empresa        text    NOT NULL DEFAULT '',
  modelo         text    NOT NULL DEFAULT '',
  frente         text    NOT NULL DEFAULT '',
  passos         bigint  NOT NULL,
  tokens_entrada bigint  NOT NULL,
  tokens_saida   bigint  NOT NULL,
  tokens_cache   bigint  NOT NULL,
  custo_usd      numeric NOT NULL,
  custo_reais    numeric NOT NULL,
  PRIMARY KEY (mes, papel, operacao, resultado, empresa, modelo, frente)
);
COMMENT ON TABLE  ml.diario_meses IS 'Os totais do diário por mês, que ficam depois dos 6 meses (DEC-217).';
COMMENT ON COLUMN ml.diario_meses.mes IS 'O primeiro dia do mês.';
COMMENT ON COLUMN ml.diario_meses.papel IS 'O papel.';
COMMENT ON COLUMN ml.diario_meses.operacao IS 'A operação.';
COMMENT ON COLUMN ml.diario_meses.resultado IS 'O resultado.';
COMMENT ON COLUMN ml.diario_meses.empresa IS 'A empresa da IA, ou vazio.';
COMMENT ON COLUMN ml.diario_meses.modelo IS 'O modelo, ou vazio.';
COMMENT ON COLUMN ml.diario_meses.frente IS 'A frente, ou vazio.';
COMMENT ON COLUMN ml.diario_meses.passos IS 'Quantas linhas.';
COMMENT ON COLUMN ml.diario_meses.tokens_entrada IS 'A soma dos tokens de entrada.';
COMMENT ON COLUMN ml.diario_meses.tokens_saida IS 'A soma dos tokens de saída.';
COMMENT ON COLUMN ml.diario_meses.tokens_cache IS 'A soma dos tokens do cache.';
COMMENT ON COLUMN ml.diario_meses.custo_usd IS 'A soma do custo em dólares.';
COMMENT ON COLUMN ml.diario_meses.custo_reais IS 'A soma do custo em reais.';

-- O 22, a cada minuto: refaz os totais de ontem e de hoje e os do mês atual e do anterior (os meses de antes ficam como
-- estão: os dias deles podem já ter saído).
CREATE OR REPLACE FUNCTION ml.refazer_totais()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  v_de   date;
  v_mes  date;
  n integer;
BEGIN
  -- Uma rodada de cada vez (o minuto e o "Enviar agora" juntos não brigam).
  IF NOT pg_try_advisory_xact_lock(hashtext('ml.refazer_totais')) THEN RETURN 0; END IF;
  -- Desde ontem, ou desde o último dia guardado, se o 22 ficou parado mais tempo (nenhum dia fica de fora); no máximo
  -- os 6 meses que o diário guarda.
  v_de := GREATEST(LEAST(v_hoje - 1, COALESCE((SELECT max(dia) FROM ml.diario_dias), v_hoje - 1)), v_hoje - 186);
  v_mes := date_trunc('month', v_de)::date;
  DELETE FROM ml.diario_dias WHERE dia >= v_de;
  INSERT INTO ml.diario_dias
  SELECT (d.em AT TIME ZONE 'America/Sao_Paulo')::date, d.papel, d.operacao, d.resultado, COALESCE(d.empresa, ''),
         COALESCE(d.modelo, ''), COALESCE(d.frente, ''), COALESCE(d.missao_id, 0), count(*), count(DISTINCT d.apelido),
         sum(d.tokens_entrada), sum(d.tokens_saida), sum(d.tokens_cache), sum(d.custo_usd), sum(d.custo_reais)
  FROM ml.diario d
  WHERE d.em >= v_de::timestamp AT TIME ZONE 'America/Sao_Paulo'
  GROUP BY 1, 2, 3, 4, 5, 6, 7, 8;
  GET DIAGNOSTICS n = ROW_COUNT;
  DELETE FROM ml.diario_meses WHERE mes >= v_mes;
  INSERT INTO ml.diario_meses
  SELECT date_trunc('month', dia)::date, papel, operacao, resultado, empresa, modelo, frente, sum(passos),
         sum(tokens_entrada), sum(tokens_saida), sum(tokens_cache), sum(custo_usd), sum(custo_reais)
  FROM ml.diario_dias WHERE dia >= v_mes
  GROUP BY 1, 2, 3, 4, 5, 6, 7;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.refazer_totais() IS 'Workflow 22, a cada minuto: refaz os totais do diário desde ontem (ou desde o último dia guardado, se ficou parado) e os dos meses desses dias (DEC-217).';
REVOKE ALL ON FUNCTION ml.refazer_totais() FROM PUBLIC;

-- O 02, todo dia: o que passou dos 6 meses sai do diário e dos totais por dia; os totais por mês ficam.
CREATE OR REPLACE FUNCTION ml.limpar_diario()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n_linhas integer; n_dias integer;
BEGIN
  DELETE FROM ml.diario WHERE em < now() - interval '6 months';
  GET DIAGNOSTICS n_linhas = ROW_COUNT;
  DELETE FROM ml.diario_dias WHERE dia < ((now() - interval '6 months') AT TIME ZONE 'America/Sao_Paulo')::date;
  GET DIAGNOSTICS n_dias = ROW_COUNT;
  RETURN jsonb_build_object('linhas', n_linhas, 'dias', n_dias);
END
$fn$;
COMMENT ON FUNCTION ml.limpar_diario() IS 'Workflow 02, todo dia: o diário e os totais por dia guardam 6 meses; os totais por mês ficam (DEC-217).';
REVOKE ALL ON FUNCTION ml.limpar_diario() FROM PUBLIC;
