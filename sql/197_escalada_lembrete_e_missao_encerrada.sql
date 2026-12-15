-- 197_escalada_lembrete_e_missao_encerrada.sql — A escalada que espera o Jean não some do radar dele (DEC-426, DEC-427,
-- trava 130) e o "›" dos caminhos sai como "›" (DEC-428).
-- Quem usa: o 93 (a ml.escaladas_para_lembrar, a cada minuto, que vai ao 30 como "escaladas_esperando"); o gatilho
--   ml.fechar_escaladas_da_missao, em todo encerramento de missão (o comando do 12, o esquecer, o fim do lote, o
--   encerramento pela API); o 22 (a ml.limpar_sinais, na fila).
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS, a troca da conferência do estado só quando ela ainda não aceita
--   "fechada", CREATE OR REPLACE e o gatilho recriado.
-- Apaga dado: não. Não mexe nas escaladas que já estão abertas: a limpeza das que ficaram abertas com a missão já
--   encerrada é um SQL à parte, descrito no PR, que espera o ok do Jean.
--
-- O que é: em 3 partes.
--   1. O lembrete da escalada esperando (DEC-426): a escalada que espera o Jean desde um dia anterior volta a ele uma
--      vez por dia, num aviso só com todas as que esperam, pelo WhatsApp dele (trava 76), na primeira checagem entre 9h
--      e 18h de Brasília, nunca no dia em que ela abriu (o aviso da hora já saiu), como o lembrete por dia dos Alertas
--      do RXSync (rxsync-sistema DEC-386). Antes, a escalada de 07/12/2026 deixou a missão parada uma semana sem lembrar.
--   2. A missão encerrada fecha as escaladas dela (DEC-427), fora a permanente (ela reabre com o lead novo, DEC-365, e
--      o contato pausado precisa da escalada para o Jean liberar): a escalada que espera ou que foi liberada e ainda não foi
--      usada passa a "fechada", com a marca de que fechou porque a missão foi encerrada e a hora. Antes, uma ficou aberta
--      e foi fechada à mão em 14/12/2026.
--   3. O "›" dos caminhos (DEC-428): a ml.limpar_sinais trocava toda aspa angular, também o "›" sozinho dos caminhos
--      ("Agenda › Nova consulta"), por aspas. Agora só o par ‹palavra› vira aspas; o "›" sozinho fica.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- As colunas ----------
ALTER TABLE ml.escaladas ADD COLUMN IF NOT EXISTS lembrada_em timestamptz;
COMMENT ON COLUMN ml.escaladas.lembrada_em IS 'O último lembrete ao Jean de que esta escalada ainda espera por ele (DEC-426): no máximo um por dia.';
ALTER TABLE ml.escaladas ADD COLUMN IF NOT EXISTS fechada_em timestamptz;
COMMENT ON COLUMN ml.escaladas.fechada_em IS 'Quando a escalada fechou sem a resposta do Jean (DEC-427).';
ALTER TABLE ml.escaladas ADD COLUMN IF NOT EXISTS fechada_por text CHECK (fechada_por IN ('missao_encerrada'));
COMMENT ON COLUMN ml.escaladas.fechada_por IS 'Por que a escalada fechou sem a resposta do Jean (DEC-427): missao_encerrada (a missão do contato foi encerrada).';

DO $do$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'ml.escaladas'::regclass AND conname = 'escaladas_estado_check'
                   AND pg_get_constraintdef(oid) LIKE '%fechada%') THEN
    ALTER TABLE ml.escaladas DROP CONSTRAINT IF EXISTS escaladas_estado_check;
    ALTER TABLE ml.escaladas ADD CONSTRAINT escaladas_estado_check CHECK (estado IN ('esperando', 'liberada', 'usada', 'fechada'));
  END IF;
END
$do$;
COMMENT ON COLUMN ml.escaladas.estado IS 'esperando (o contato pausado), liberada (o Jean respondeu; a resposta da Maria à mensagem da escalada leva a orientação dele, sem voltar à Supervisora), usada (a resposta entrou na fila, ou uma escalada nova a substituiu) ou fechada (a missão do contato foi encerrada antes; fechada_por diz por quê, DEC-427).';

-- ---------- 1. O lembrete da escalada esperando ----------
CREATE OR REPLACE FUNCTION ml.escaladas_para_lembrar(p_agora timestamptz DEFAULT now())
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_local timestamp := p_agora AT TIME ZONE 'America/Sao_Paulo';
  v_hoje  date := (p_agora AT TIME ZONE 'America/Sao_Paulo')::date;
  v_ids   bigint[];
  v_lista jsonb;
BEGIN
  -- Duas execuções do 93 ao mesmo tempo não mandam o lembrete duas vezes: a segunda espera a primeira gravar.
  PERFORM pg_advisory_xact_lock(hashtext('ml.escaladas_para_lembrar'));
  -- Só na faixa de 9h às 18h de Brasília, como o lembrete dos Alertas do RXSync (rxsync-sistema DEC-386).
  IF extract(hour FROM v_local) < 9 OR extract(hour FROM v_local) >= 18 THEN RETURN '[]'::jsonb; END IF;
  -- Uma vez por dia: se alguma já foi lembrada hoje, o lembrete do dia já saiu (todas vão juntas).
  IF EXISTS (SELECT 1 FROM ml.escaladas WHERE estado = 'esperando'
               AND (lembrada_em AT TIME ZONE 'America/Sao_Paulo')::date = v_hoje) THEN
    RETURN '[]'::jsonb;
  END IF;
  -- As que esperam desde um dia anterior (no dia em que abriu, o aviso da hora já saiu), do contato que ainda existe.
  SELECT array_agg(e.id ORDER BY e.id) INTO v_ids
  FROM ml.escaladas e JOIN ml.contatos c ON c.id = e.contato_id
  WHERE e.estado = 'esperando' AND (e.criada_em AT TIME ZONE 'America/Sao_Paulo')::date < v_hoje
    AND c.esquecido_em IS NULL AND c.apagado_em IS NULL;
  IF v_ids IS NULL THEN RETURN '[]'::jsonb; END IF;
  UPDATE ml.escaladas SET lembrada_em = p_agora WHERE id = ANY (v_ids);
  -- Sem o texto do contato: o número da escalada, o negócio, desde quando e como o Jean destrava; até 10 na lista.
  SELECT jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'esc', e.id,
           'marca', CASE c.marca WHEN 'rxsync' THEN 'RXSync' WHEN 'avx' THEN 'AVX' END,
           'desde', ml.quando_foi(e.criada_em, p_agora),
           'como', CASE WHEN ml.resposta_do_jean_literal(e.id) THEN 'resposta' ELSE 'orientacao' END)) ORDER BY e.id)
  INTO v_lista
  FROM (SELECT x.* FROM ml.escaladas x WHERE x.id = ANY (v_ids) ORDER BY x.id LIMIT 10) e
  JOIN ml.contatos c ON c.id = e.contato_id;
  RETURN jsonb_build_array(jsonb_build_object('evento', 'escaladas_esperando',
    'detalhe', jsonb_build_object('total', cardinality(v_ids), 'escaladas', v_lista)::text));
END
$fn$;
COMMENT ON FUNCTION ml.escaladas_para_lembrar(timestamptz) IS 'Workflow 93, a cada minuto, ao 30 como "escaladas_esperando" (DEC-426, trava 130): as escaladas que esperam o Jean desde um dia anterior, num aviso só, uma vez por dia, na primeira checagem entre 9h e 18h de Brasília. O número, o negócio, desde quando e como destravar; nunca o texto.';
REVOKE ALL ON FUNCTION ml.escaladas_para_lembrar(timestamptz) FROM PUBLIC;

-- ---------- 2. A missão encerrada fecha as escaladas dela ----------
CREATE OR REPLACE FUNCTION ml.fechar_escaladas_da_missao()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  UPDATE ml.escaladas e SET estado = 'fechada', fechada_em = now(), fechada_por = 'missao_encerrada'
  FROM ml.contatos c
  WHERE c.id = e.contato_id AND c.missao_id = NEW.id AND e.estado IN ('esperando', 'liberada');
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.fechar_escaladas_da_missao() IS 'Gatilho: a missão encerrada (fora a permanente, que reabre com o lead novo e guarda a escalada para o Jean liberar), por qualquer caminho, fecha as escaladas dos contatos dela que esperam o Jean ou que ainda não foram usadas, com a marca missao_encerrada (DEC-427, trava 130).';
REVOKE ALL ON FUNCTION ml.fechar_escaladas_da_missao() FROM PUBLIC;

DROP TRIGGER IF EXISTS fechar_escaladas_da_missao ON ml.missoes;
CREATE TRIGGER fechar_escaladas_da_missao
  AFTER UPDATE OF estado ON ml.missoes
  FOR EACH ROW WHEN (NEW.estado = 'encerrada' AND OLD.estado IS DISTINCT FROM 'encerrada' AND NOT NEW.permanente)
  EXECUTE FUNCTION ml.fechar_escaladas_da_missao();

-- ---------- 3. O "›" dos caminhos ----------
-- A do sql/031, com as aspas angulares só em par (DEC-428): o "‹palavra›" e o "«palavra»" viram aspas, e o "«", o
-- "»" e o "‹" que sobram também; só o "›" sozinho, o dos caminhos ("Agenda › Nova consulta"), fica.
CREATE OR REPLACE FUNCTION ml.limpar_sinais(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_texto IS NULL THEN NULL ELSE
    regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(
      translate(replace(replace(p_texto, '<<', '"'), '>>', '"'), '：﹕∶꞉⋯−‑⸺﹘－', '::::…--–––'),
      '([0-9])[ \t]*[‒–—―][ \t]*([0-9])', '\1-\2', 'g'),
      -- Entre duas palavras sem espaço ("segunda–sexta", "10h–12h"): "a".
      '([[:alnum:]])[‒–]([[:alnum:]])', '\1 a \2', 'g'),
      '[ \t]*[‒–—―][ \t]*', ', ', 'g'),
      -- O hífen com espaço dos dois lados, usado como travessão.
      '([[:alpha:]]) - ([[:alpha:]])', '\1, \2', 'g'),
      -- As aspas angulares em par viram aspas; o sinal sozinho dos caminhos fica (DEC-428).
      '[«‹]([^«»‹›\n]*)[»›]', '"\1"', 'g'),
      '[«»‹]', '"', 'g'),
      '[ \t]*(…|\.{2,})', '.', 'g'),
      '[ \t]*(?<![0-9]):(?!//)[ \t]*|[ \t]*:(?![0-9]|//)[ \t]*', ', ', 'g'),
      ',[ \t]*([,.!?])', '\1', 'g'),
      '[ \t]+([,.!?])', '\1', 'g'),
      -- As reticências que a junção acima pode ter criado ("Olha . . . vamos").
      '\.{2,}', '.', 'g'),
      '^[ \t,]+', '', 'g'),
      '[ \t,]+$', '', 'g'),
      '[ \t,]+\n', E'\n', 'g'),
      '[ \t]{2,}', ' ', 'g')
  END;
$fn$;
COMMENT ON FUNCTION ml.limpar_sinais(text) IS 'Workflow 22: tira dois-pontos, travessão, meia-risca, aspas angulares em par e reticências, com os parecidos (DEC-098, DEC-146); a hora, o endereço e o "›" dos caminhos ficam (DEC-428).';
REVOKE ALL ON FUNCTION ml.limpar_sinais(text) FROM PUBLIC;
