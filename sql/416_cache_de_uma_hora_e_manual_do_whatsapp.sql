-- 416_cache_de_uma_hora_e_manual_do_whatsapp.sql
-- O que é: a mesma Maria gastando menos (DEC-677). Nenhum modelo, regra de conversa nem conferência muda.
--   1. Liga o cache de 1 hora (o ajuste cache_1h, pronto desde o sql/358): só a resposta a uma pessoa o usa, porque o 21 é quem o pede ao 06.
--      Voltar: UPDATE ml.ia_config SET cache_1h = false WHERE id;   (vale na mensagem seguinte)
--   2. A ml.manual_do_whatsapp: as instruções do Projeto sem as seções que só servem ao app, para a ordem do Jean pelo WhatsApp.
-- Quem usa: o 06 (o ajuste) e o 17 (a função). Pode rodar de novo: sim. Apaga dado: não.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O cache de 1 hora ----------
UPDATE ml.ia_config SET cache_1h = true WHERE id;
COMMENT ON COLUMN ml.ia_config.cache_1h IS 'O texto fixo da resposta a uma pessoa fica 1 hora no cache (a escrita a 2x a entrada), e não 5 minutos (1,25x). Ligado desde a DEC-677; o que ela escreve por conta própria e as ordens do Jean seguem com 5 minutos.';

-- ---------- 2. O manual das ordens pelo WhatsApp ----------
CREATE OR REPLACE FUNCTION ml.manual_do_whatsapp()
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  -- As seções do projeto_detalhe que só servem ao app: as ferramentas de pesquisa (2), o recado marcado (4.3), a tabela das recusas (5.1,
  -- que o 17 já diz ao Jean pelo código), montar uma prospecção (10; os números ficam na 10.1), as sugestões (12), a revisão das conversas
  -- (13), as ferramentas do conector (18) e o e-mail (19). O limite que protege alguém está no projeto.md, que vai inteiro.
  c_fora   constant text[] := ARRAY['2', '4.3', '5.1', '10', '12', '13', '18', '19'];
  v_linha  text;
  v_vai    boolean := true;
  v_detalhe text := '';
  v_fora   text[] := '{}';
BEGIN
  FOREACH v_linha IN ARRAY string_to_array(COALESCE(ml.ler_manual('projeto_detalhe'), ''), E'\n') LOOP
    IF v_linha ~ '^## ' THEN
      v_vai := rtrim(split_part(substr(v_linha, 4), ' ', 1), '.') <> ALL (c_fora);
      IF NOT v_vai THEN v_fora := v_fora || btrim(substr(v_linha, 4)); END IF;
    END IF;
    IF v_vai THEN v_detalhe := v_detalhe || v_linha || E'\n'; END IF;
  END LOOP;
  RETURN NULLIF(concat_ws(E'\n\n', ml.ler_manual('projeto'), NULLIF(rtrim(v_detalhe, E'\n'), ''),
    CASE WHEN cardinality(v_fora) > 0 THEN 'Estas seções do detalhe são só do Projeto e não vieram: ' || array_to_string(v_fora, '; ')
      || '. Se o Jean pedir algo que depende de uma delas, e as regras e a seção "Pelo WhatsApp do Jean" não disserem como fazer, não adivinhe: diga que isso vocês fazem no Projeto.' END), '');
END
$fn$;
COMMENT ON FUNCTION ml.manual_do_whatsapp() IS 'O 17: o projeto inteiro e o projeto_detalhe sem as seções que só servem ao app, com o aviso de quais ficaram de fora (DEC-677). Só lê.';
REVOKE ALL ON FUNCTION ml.manual_do_whatsapp() FROM PUBLIC;
