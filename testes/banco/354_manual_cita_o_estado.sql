-- Teste: o que os manuais do Projeto mandam ler na "Ler estado" existe na resposta dela (DEC-617). Só lê; nada fica gravado.
--   1. O caminho com ponto (`a.b`), fora o touch point e o nome de arquivo, abre a partir da raiz da resposta, no resumo ou no completo.
--   2. O campo citado junto da "Ler estado" ("em `x`", "a lista `x`", "traz os `x`", "(`x`)") é um campo que as funções da leitura escrevem.
\set manual `cat manuais/projeto.md manuais/projeto_detalhe.md`
BEGIN;
CREATE TEMP TABLE m354 AS SELECT regexp_replace(:'manual', '\s+', ' ', 'g') AS t;
DO $t$
DECLARE
  man text; achados text; x text; n int := 0;
  c jsonb := ml.ler_estado(); r jsonb := ml.ler_estado_resumo();
  fonte text := (SELECT string_agg(prosrc, ' ') FROM pg_proc WHERE pronamespace = 'ml'::regnamespace AND proname IN ('ler_estado', 'ler_estado_resumo', 'ler_estado_do_projeto'));
BEGIN
  SELECT t INTO man FROM m354;
  ASSERT length(man) > 50000 AND man LIKE '%Ler estado%', 'os manuais não foram lidos';
  FOR x IN SELECT DISTINCT p[1] FROM regexp_matches(man, '`([a-z_]+\.[a-z_]+)`', 'g') p
           WHERE p[1] !~ '^(geral|rxsync|avx|jean)\.' AND p[1] !~ '\.(md|txt|json|mjs)$' LOOP
    ASSERT c #> string_to_array(x, '.') IS NOT NULL OR r #> string_to_array(x, '.') IS NOT NULL, 'o manual cita `' || x || '`, e a "Ler estado" não tem esse caminho';
  END LOOP;
  FOR x IN SELECT DISTINCT p[1] FROM regexp_matches(man, '"Ler estado"(?: completa)?(?:, | )(?:e na "Ler CRM", )?(?:\()?(?:em|nos|a lista|traz os|traz a lista|aparece em|mostra em)? ?`([a-z_]+)`', 'g') p
           UNION SELECT p[1] FROM regexp_matches(man, '"Ler estado" completa mostra em `([a-z_]+)`', 'g') p
           UNION SELECT p[1] FROM regexp_matches(man, ' e em `([a-z_]+)` as respostas "pra todos"', 'g') p LOOP
    n := n + 1;
    ASSERT c ? x OR r ? x OR fonte LIKE '%''' || x || '''%', 'o manual manda ler `' || x || '` na "Ler estado", e ela não escreve esse campo';
  END LOOP;
  ASSERT n >= 8, 'o teste achou só ' || n || ' campos citados: a frase do manual mudou, e a procura precisa acompanhar';
  -- O que o Projeto lê do completo fica na raiz.
  ASSERT c ?& ARRAY['painel', 'registro_tecnico', 'respostas_pra_todos', 'modelos', 'ultima_troca'], 'falta uma chave na raiz do estado completo';
  RAISE NOTICE 'campos conferidos: %', n;
END
$t$;
ROLLBACK;
