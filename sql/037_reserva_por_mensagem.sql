-- 037_reserva_por_mensagem.sql — A OpenAI responde a mensagem que o Claude não conseguiu, e sai o aviso dos 80%.
--
-- O que é: as respostas do Jean às Q-068 e Q-071 (DEC-160 e DEC-161).
--   - DEC-160: depois de 2 tentativas com erro do Claude que não é de crédito, a OpenAI responde só aquela mensagem;
--     ela avisa o Jean no máximo uma vez por dia (ml.avisar_claude_falhou, a data do último aviso em
--     ml.estado_workflows, workflow 6).
--   - DEC-161: sai o aviso dos 80% dos créditos do Claude, com tudo o que só existia para ele: o valor dos créditos
--     (ml.ia_config.creditos_usd fica vazia e sem uso, porque o 001 a cita) e a tabela ml.ciclo_ia (se o aviso do
--     ciclo já tinha saído). A ml.somar_uso continua
--     somando o gasto em números (ml.uso_ia), sem dizer quando avisar.
-- Quem usa: o 06.
-- Pode rodar de novo: sim. DROP ... IF EXISTS e CREATE OR REPLACE.
-- Apaga dado: o valor de creditos_usd (um valor de configuração, 100) e a tabela ciclo_ia (só as marcas "o aviso dos 80%
--   já saiu" de cada ciclo). Nada de conversa nem de contato.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- DEC-161: o aviso dos 80% sai.
DROP TABLE IF EXISTS ml.ciclo_ia;
-- A coluna do valor fica vazia e sem uso, sem sair: o 001, que pode rodar de novo, ainda a cita no INSERT da linha única.
ALTER TABLE ml.ia_config ALTER COLUMN creditos_usd DROP NOT NULL;
UPDATE ml.ia_config SET creditos_usd = NULL WHERE creditos_usd IS NOT NULL;
COMMENT ON COLUMN ml.ia_config.creditos_usd IS 'Sem uso desde a DEC-161 (o aviso dos 80% saiu); fica vazia porque o 001 ainda a cita.';
COMMENT ON TABLE ml.ia_config IS 'O dia em que os créditos do Claude renovam (o ciclo do gasto) e o preço de cada modelo (DEC-069, DEC-161). Muda por SQL novo.';

CREATE OR REPLACE FUNCTION ml.somar_uso(p_modelo text, p_entrada bigint, p_saida bigint, p_cache bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_cfg    ml.ia_config;
  v_preco  jsonb;
  v_ciclo  date := ml.ciclo_de(now());
  v_custo  numeric;
  v_total  numeric;
BEGIN
  SELECT * INTO v_cfg FROM ml.ia_config WHERE id;
  v_preco := v_cfg.precos -> p_modelo;
  IF v_preco IS NULL THEN RAISE EXCEPTION 'modelo sem preço na ml.ia_config'; END IF;
  IF p_entrada < 0 OR p_saida < 0 OR p_cache < 0 THEN RAISE EXCEPTION 'tokens negativos'; END IF;
  v_custo := (COALESCE(p_entrada, 0) * (v_preco->>'entrada')::numeric
            + COALESCE(p_saida, 0) * (v_preco->>'saida')::numeric
            + COALESCE(p_cache, 0) * (v_preco->>'cache_leitura')::numeric) / 1000000;
  INSERT INTO ml.uso_ia (ciclo, modelo, tokens_entrada, tokens_saida, tokens_cache, custo_usd)
  VALUES (v_ciclo, p_modelo, COALESCE(p_entrada, 0), COALESCE(p_saida, 0), COALESCE(p_cache, 0), v_custo)
  ON CONFLICT (ciclo, modelo) DO UPDATE SET
    tokens_entrada = ml.uso_ia.tokens_entrada + EXCLUDED.tokens_entrada,
    tokens_saida   = ml.uso_ia.tokens_saida + EXCLUDED.tokens_saida,
    tokens_cache   = ml.uso_ia.tokens_cache + EXCLUDED.tokens_cache,
    custo_usd      = ml.uso_ia.custo_usd + EXCLUDED.custo_usd;
  SELECT COALESCE(sum(u.custo_usd), 0) INTO v_total FROM ml.uso_ia u WHERE u.ciclo = v_ciclo;
  RETURN jsonb_build_object('custo_ciclo', round(v_total, 4));
END
$fn$;
COMMENT ON FUNCTION ml.somar_uso(text, bigint, bigint, bigint) IS 'Soma o gasto de uma resposta da IA, em números (DEC-069); o aviso dos 80% saiu (DEC-161).';

-- DEC-160: o aviso de que a OpenAI respondeu no lugar do Claude, no máximo uma vez por dia (horário de Brasília).
CREATE OR REPLACE FUNCTION ml.avisar_claude_falhou()
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_hoje text := to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD');
BEGIN
  INSERT INTO ml.estado_workflows (workflow, chave, valor, atualizado_em)
  VALUES (6, 'aviso_claude_falhou', v_hoje, now())
  ON CONFLICT (workflow, chave) DO UPDATE SET valor = EXCLUDED.valor, atualizado_em = EXCLUDED.atualizado_em
    WHERE ml.estado_workflows.valor IS DISTINCT FROM EXCLUDED.valor;
  RETURN FOUND;
END
$fn$;
COMMENT ON FUNCTION ml.avisar_claude_falhou() IS 'Workflow 06: diz se avisa o Jean de que a OpenAI respondeu no lugar do Claude (uma vez por dia, DEC-160).';

REVOKE ALL ON FUNCTION ml.somar_uso(text, bigint, bigint, bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.avisar_claude_falhou() FROM PUBLIC;
