-- 383_sai_a_consulta_e_a_chave_do_conhecimento.sql — O que é: sai do banco a função da consulta do lead (DEC-637, travado;
-- travas 71 e 174).
--   1. A ml.api_consultar: o 92 só responde 403, sem perguntar nada ao banco.
--   2. As chaves do uso "conhecimento" não abrem mais nada: o 91 só aceita a prova do GitHub. As linhas delas ficam no banco, sem uso. As duas linhas
--      "prova do github" são a passagem da prova (o "vale_ate" no passado desliga a de uma marca), e as chaves dos eventos continuam iguais.
-- Roda: depois dos workflows (o passo 7 da publicação, DEC-615): o 91 e o 92 já subiram sem elas.
-- Quem usa: ninguém. Pode rodar de novo: sim.
-- Apaga dado: não.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

DO $do$
BEGIN
  -- Sem a passagem das duas marcas valendo, uma delas ficaria sem publicar: o 91 não lê mais a chave.
  IF (SELECT count(DISTINCT c.marca) FROM ml.marcas_chaves c WHERE c.rotulo = 'prova do github' AND c.marca IN ('rxsync', 'avx')
        AND 'conhecimento' = ANY (c.pode) AND (c.vale_ate IS NULL OR c.vale_ate > now())) <> 2 THEN
    RAISE EXCEPTION 'nada mudou: falta a passagem da prova do GitHub (sql/364) de uma das marcas, ou ela está desligada';
  END IF;
END
$do$;

DROP FUNCTION IF EXISTS ml.api_consultar(text, jsonb, integer, text);

COMMENT ON FUNCTION ml.api_publicar_conhecimento_github(jsonb, jsonb, integer) IS 'Workflow 91, só com a prova do GitHub (DEC-630 e DEC-637, trava 174): a marca sai da prova, e o resto é a ml.api_publicar_conhecimento.';
