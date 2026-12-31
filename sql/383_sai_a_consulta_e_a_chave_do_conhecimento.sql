-- 383_sai_a_consulta_e_a_chave_do_conhecimento.sql — O que é: sai do banco o que servia à consulta do lead e à chave do conhecimento (DEC-637, travado;
-- travas 71 e 174).
--   1. A ml.api_consultar e o uso "consulta" das chaves: o 92 só responde 403, sem perguntar nada ao banco.
--   2. As chaves do uso "conhecimento": o 91 só aceita a prova do GitHub. Ficam as duas linhas "prova do github", que são a passagem dela (o "vale_ate"
--      no passado desliga a de uma marca), e todas as chaves dos eventos, com o mesmo resumo e o mesmo prazo.
-- Roda: depois dos workflows (o passo 7 da publicação, DEC-615): o 91 e o 92 já subiram sem elas.
-- Quem usa: ninguém. Pode rodar de novo: sim.
-- Apaga dado: SIM, com o ok do Jean de 31/12/2026: só os resumos (SHA-256) das chaves do conhecimento, que nenhuma porta lê mais.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

DO $do$
BEGIN
  -- Sem a passagem das duas marcas valendo, tirar a chave deixaria uma delas sem publicar.
  IF (SELECT count(DISTINCT c.marca) FROM ml.marcas_chaves c WHERE c.rotulo = 'prova do github' AND c.marca IN ('rxsync', 'avx')
        AND 'conhecimento' = ANY (c.pode) AND (c.vale_ate IS NULL OR c.vale_ate > now())) <> 2 THEN
    RAISE EXCEPTION 'nada mudou: falta a passagem da prova do GitHub (sql/364) de uma das marcas, ou ela está desligada';
  END IF;
END
$do$;

DROP FUNCTION IF EXISTS ml.api_consultar(text, jsonb, integer, text);

-- A chave que também pode mandar eventos só perde os outros usos; a que não pode, sai.
UPDATE ml.marcas_chaves SET pode = '{eventos}' WHERE 'eventos' = ANY (pode) AND pode <> '{eventos}';
DELETE FROM ml.marcas_chaves WHERE NOT 'eventos' = ANY (pode) AND rotulo <> 'prova do github';
ALTER TABLE ml.marcas_chaves DROP CONSTRAINT IF EXISTS marcas_chaves_pode_check;
ALTER TABLE ml.marcas_chaves ADD CONSTRAINT marcas_chaves_pode_check CHECK (cardinality(pode) > 0 AND pode <@ ARRAY['eventos', 'conhecimento']);
COMMENT ON TABLE ml.marcas_chaves IS 'As chaves dos eventos da API (seção 8.2 do plano, DEC-256): só o SHA-256 de cada uma. As linhas "prova do github" não são chave: são a passagem da prova da Action de cada marca (DEC-630).';
COMMENT ON COLUMN ml.marcas_chaves.pode IS 'O que a linha pode: eventos (a chave) ou conhecimento (só a passagem da prova do GitHub, DEC-637).';
COMMENT ON FUNCTION ml.api_publicar_conhecimento_github(jsonb, jsonb, integer) IS 'Workflow 91, só com a prova do GitHub (DEC-630 e DEC-637, trava 174): a marca sai da prova, e o resto é a ml.api_publicar_conhecimento.';
