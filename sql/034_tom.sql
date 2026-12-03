-- 034_tom.sql — A revisão ampla de 02/12/2026, 6: o tom.
--
-- O que é: a DEC-149. A limpeza do tom no servidor (a ml.limpar_tom, na fila) tira também as aberturas de molde
--   ("Perfeito!", "Entendido!", "Maravilha!", "Que ótimo!"), deixa só a primeira exclamação de cada mensagem (as outras
--   viram ponto) e junta numa frase as linhas soltas que sobram de uma lista.
-- Quem usa: o 22 (ml.fila_para_enviar, que chama a ml.limpar_tom na resposta da IA).
-- Pode rodar de novo: sim. CREATE OR REPLACE.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- A ml.limpar_tom do 024, com as aberturas que faltavam (por baixo, a de antes, renomeada).
CREATE OR REPLACE FUNCTION ml.limpar_tom_base(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_texto IS NULL THEN NULL ELSE COALESCE(
    NULLIF(btrim(
      regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(
        btrim(replace(p_texto, '*', ''), E' \t\n'),
        '(^|\n)[ \t]*([-•·]|[0-9]{1,2}[.)])[ \t]+', '\1', 'g'),
        '^(claro|com certeza|ótima pergunta|otima pergunta|excelente pergunta|perfeito|entendido|maravilha|que ótimo|que otimo|ótimo|otimo|entendi|que bom)[ \t]*!+[ \t\n]*', '', 'i'),
        '(^|[.!?][ \t]+|\n)(fico|estou|sigo|permaneço) (à|a) (sua )?disposição[^.!?\n]*[.!]?[ \t]*$', '\1', 'i'),
        '(?<![.])\.[ \t]*$', ''),
        '[ \t]{2,}', ' ', 'g'), E' \t\n'), ''),
    NULLIF(btrim(replace(p_texto, '*', ''), E' \t\n'), ''), p_texto) END;
$fn$;

COMMENT ON FUNCTION ml.limpar_tom_base(text) IS 'A limpeza do molde do 024 (DEC-127), com as aberturas da DEC-149; a ml.limpar_tom a completa.';

-- A limpeza inteira: a base, depois uma exclamação só e as linhas soltas numa frase.
CREATE OR REPLACE FUNCTION ml.limpar_tom(p_texto text)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE t text := ml.limpar_tom_base(p_texto); p int;
BEGIN
  IF t IS NULL THEN RETURN NULL; END IF;
  -- As linhas soltas (o que sobra de uma lista) viram uma frase: as linhas "Preciso saber", "o preço" e "o prazo"
  -- viram "Preciso saber, o preço, o prazo".
  -- (A linha seguinte que começa com maiúscula é outra frase: vira ponto, não vírgula.)
  t := regexp_replace(t, E'([^\n.!?,:;])[ \t]*\n(?!\n)[ \t]*(?=[[:upper:]])', E'\\1. ', 'g');
  t := regexp_replace(t, E'([^\n.!?,:;])[ \t]*\n(?!\n)[ \t]*', E'\\1, ', 'g');
  t := regexp_replace(t, E'([.!?,;:])[ \t]*\n(?!\n)[ \t]*', E'\\1 ', 'g');
  -- Uma exclamação só por mensagem: as outras, no fim de uma frase, viram ponto (a do meio de um nome fica).
  p := position('!' IN t);
  IF p > 0 THEN t := left(t, p) || regexp_replace(substr(t, p + 1), '!(?=\s|$)', '.', 'g'); END IF;
  -- E o ponto final que a troca deixou sai de novo (o guia de tom, DEC-127).
  t := regexp_replace(t, '(?<![.])\.[ \t]*$', '');
  RETURN t;
END
$fn$;
COMMENT ON FUNCTION ml.limpar_tom(text) IS 'Workflow 22: o guia de tom na resposta da IA (DEC-127): sem asterisco, lista, "Claro!", "fico à disposição", o ponto final; e, desde a DEC-149, sem "Perfeito!" e parecidos no começo, uma exclamação só e as linhas soltas numa frase.';

REVOKE ALL ON FUNCTION ml.limpar_tom_base(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.limpar_tom(text) FROM PUBLIC;
