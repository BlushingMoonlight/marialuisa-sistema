-- 225_marca_das_prospeccoes_antigas.sql — As prospecções que já existiam ganham a marca do negócio e o papel 4 (DEC-467),
-- como a prospecção nova desde a DEC-462.
-- Quem usa: este arquivo, uma vez, no Merge (a ml.corrigir_marca_das_prospeccoes); depois, só o Jean, por um SQL novo,
--   se a mesma coisa acontecer de novo.
-- Pode rodar de novo: sim. CREATE OR REPLACE; a chamada só muda a missão de prospecção da RXSync ou da AVX que ainda
--   está com a marca jean, e o contato dela que ainda está com a marca jean; na segunda vez, não acha nada (0 e 0).
-- Apaga dado: não. Só muda a marca e o papel do negócio, na missão e nos contatos dela.
--
-- O que é: o gatilho missoes_marca (sql/074) roda antes de o "criar missão" gravar o papel e o negócio, e por isso
-- toda prospecção criada pelo comando 10 (a do Projeto e a da cerca, pelo 78) nascia com a marca jean e o papel 1. A
-- DEC-462 (sql/223) consertou só as novas. As antigas ficaram sem o conhecimento da RXSync (a
-- ml.conhecimento_da_conversa só o manda com o papel 2 a 4 e marca que não seja jean, sql/075) e com a conferência de
-- saída do papel 1. O Jean aprovou corrigi-las em 17/12/2026 (DEC-467).
-- O que muda, como a DEC-462 faz na nova:
--   - a missão com o papel prospeccao, o negócio rxsync ou avx e a marca jean (em andamento, pausada ou encerrada):
--     a marca do negócio e o papel 4;
--   - o contato dessa missão que está com a marca jean: a mesma marca e o papel 4.
-- O que não muda: a secretária, o orçamento, a vendas e tudo o que é do Jean (o papel não é prospeccao ou o negócio não
-- é rxsync nem avx); a missão ou o contato que já tem outra marca. Os gatilhos de sempre rodam (o "pode dizer" troca o
-- Jean pela equipe, DEC-319; o "como chegou" grava a fonte prospeccao com o <marca>.como_chegou ligado, DEC-455).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.corrigir_marca_das_prospeccoes()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n_missoes integer; n_contatos integer; v_ids bigint[];
BEGIN
  WITH mudou AS (
    UPDATE ml.missoes mi SET marca = mi.negocio, papel_negocio = 4
    WHERE mi.papel = 'prospeccao' AND mi.negocio IN ('rxsync', 'avx') AND mi.marca = 'jean'
    RETURNING mi.id
  ) SELECT COALESCE(array_agg(id), '{}') INTO v_ids FROM mudou;
  n_missoes := cardinality(v_ids);
  -- Os contatos de qualquer prospecção do negócio que ainda estão com a marca jean (também os da missão já corrigida
  -- por uma rodada anterior, se algum ficou para trás).
  UPDATE ml.contatos k SET marca = mi.marca, papel_negocio = 4
  FROM ml.missoes mi
  WHERE mi.id = k.missao_id AND mi.papel = 'prospeccao' AND mi.negocio IN ('rxsync', 'avx')
    AND mi.marca = mi.negocio AND k.marca = 'jean';
  GET DIAGNOSTICS n_contatos = ROW_COUNT;
  RETURN jsonb_build_object('missoes', n_missoes, 'contatos', n_contatos);
END
$fn$;
COMMENT ON FUNCTION ml.corrigir_marca_das_prospeccoes() IS 'DEC-467: a missão de prospecção da RXSync ou da AVX que nasceu com a marca jean (antes da DEC-462) ganha a marca do negócio e o papel 4, e os contatos dela com a marca jean também; nada mais muda. Devolve quantas missões e quantos contatos mudaram.';
REVOKE ALL ON FUNCTION ml.corrigir_marca_das_prospeccoes() FROM PUBLIC;

SELECT ml.corrigir_marca_das_prospeccoes();
