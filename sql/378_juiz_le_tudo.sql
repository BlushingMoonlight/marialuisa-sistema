-- 378_juiz_le_tudo.sql — O juiz da Revisora lê o conhecimento e o manual da marca inteiros (DEC-635, travado; travas 64 e 152).
-- Quem usa: o 24, em toda mensagem sorteada, antes de chamar o juiz.
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: não. Nada sai, nada entra na fila e nada liga.
-- O que é:
--   1. ml.limite_do_juiz: até quantas letras o juiz lê de cada texto. É de segurança, com mais que o dobro do que cada marca tem hoje.
--   2. A ml.permitido_para_o_juiz deixa de cortar em 6.000 letras do conhecimento e 12.000 do manual. Se um dia um texto passar do limite, o corte
--      fica no registro técnico (juiz_sem_espaco, uma linha por marca), que se resolve sozinho quando o texto volta a caber.
-- As regras do juiz não mudam: só o que ele tem à mão para julgar.
-- Função recriada a partir da última versão: permitido_para_o_juiz (266).
-- Sai de propósito: permitido_para_o_juiz — os cortes de 6000 e 12000 e o STABLE, porque agora ela pode anotar.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- O pedido inteiro do juiz tem de ficar abaixo de 100.000 tokens: daí em diante, o Haiku 5.5 cobra 5 vezes mais pelo pedido todo.
CREATE OR REPLACE FUNCTION ml.limite_do_juiz(p_texto text)
RETURNS integer
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE p_texto WHEN 'conhecimento' THEN 120000 WHEN 'manual' THEN 40000 END;
$fn$;
COMMENT ON FUNCTION ml.limite_do_juiz(text) IS 'Até quantas letras o juiz lê do conhecimento e do manual da marca (DEC-635). O verificar.mjs e o corte.mjs conferem que os de hoje cabem.';
REVOKE ALL ON FUNCTION ml.limite_do_juiz(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.permitido_para_o_juiz(p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE mi ml.missoes; v_marca text; v_con text; v_man text := ''; v_passou text; v_chave text;
BEGIN
  SELECT m.* INTO mi FROM ml.contatos k JOIN ml.missoes m ON m.id = k.missao_id WHERE k.id = p_contato;
  IF NOT FOUND THEN RETURN NULL; END IF;
  v_marca := ml.marca_do_contato(p_contato);
  v_con := COALESCE(ml.conhecimento_da_conversa(p_contato)->>'texto', '');
  IF v_marca IN ('rxsync', 'avx') THEN
    v_man := COALESCE(ml.ler_manual('negocio_' || v_marca), '');
  END IF;
  -- O que passou do limite, com os tamanhos: o corte nunca é calado.
  v_passou := NULLIF(concat_ws('; ',
    CASE WHEN length(v_con) > ml.limite_do_juiz('conhecimento') THEN format('o conhecimento tem %s letras, e o juiz lê %s', length(v_con), ml.limite_do_juiz('conhecimento')) END,
    CASE WHEN length(v_man) > ml.limite_do_juiz('manual') THEN format('o manual tem %s letras, e o juiz lê %s', length(v_man), ml.limite_do_juiz('manual')) END), '');
  v_chave := 'juiz_sem_espaco:' || v_marca;
  -- A anotação que falha não segura a mensagem de ninguém.
  BEGIN
    IF v_passou IS NOT NULL THEN
      INSERT INTO ml.registro_tecnico (chave, evento, detalhe) VALUES (v_chave, 'juiz_sem_espaco', left(v_marca || ': ' || v_passou, 300))
      ON CONFLICT (chave) WHERE resolvido_em IS NULL DO UPDATE SET detalhe = EXCLUDED.detalhe, vezes = ml.registro_tecnico.vezes + 1, ultima_em = now();
    ELSIF v_con <> '' AND v_man <> '' THEN
      -- Só com os dois textos à mão: o conhecimento desligado não é volta.
      UPDATE ml.registro_tecnico SET resolvido_em = now(), ultima_em = now() WHERE chave = v_chave AND resolvido_em IS NULL;
    END IF;
  EXCEPTION WHEN others THEN
    RAISE WARNING 'o corte do juiz não foi anotado: %', SQLSTATE;
  END;
  RETURN jsonb_build_object(
    'objetivo', COALESCE(left(mi.objetivo, 2000), ''),
    'pode_dizer', COALESCE(to_jsonb(mi.pode_dizer), '[]'::jsonb),
    'conhecimento', left(v_con, ml.limite_do_juiz('conhecimento')),
    'fatos', COALESCE((SELECT jsonb_agg(f.value ORDER BY f.key) FROM jsonb_each_text(ml.fatos_da_marca(v_marca)) f), '[]'::jsonb),
    'origem', CASE WHEN v_marca IN ('rxsync', 'avx') THEN COALESCE(ml.origem_que_o_banco_tem(p_contato)->>'texto', '') ELSE '' END,
    'manual', left(v_man, ml.limite_do_juiz('manual')));
END
$fn$;
COMMENT ON FUNCTION ml.permitido_para_o_juiz(bigint) IS 'Workflow 24: o que o juiz lê como permitido (DEC-345): o objetivo e o "pode dizer" da missão, os fatos da marca, a origem que o banco tem do contato (DEC-517) e o conhecimento e o manual da marca, inteiros até a ml.limite_do_juiz; o que passar dela fica no registro técnico (DEC-635).';
REVOKE ALL ON FUNCTION ml.permitido_para_o_juiz(bigint) FROM PUBLIC;
