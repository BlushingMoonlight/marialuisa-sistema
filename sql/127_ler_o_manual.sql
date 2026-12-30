-- 127: a ferramenta "Ler o manual" do Projeto (DEC-334; ADR 0009, item 3, e ADR 0017, item 8, do saas-standards).
-- O que é: as instruções do Projeto ficaram enxutas (o manuais/projeto.md, com o que vale sempre), e o resto foi para
-- o manuais/projeto_detalhe.md, que o workflow 03 publica em ml.manuais (papel projeto_detalhe) como os outros
-- manuais. O Projeto lê o detalhe, uma seção por vez, pela "Ler o manual" do workflow 18, com o ml_leitura.
-- Quem usa: o 18 (a "Ler o manual"). O 17 não usa esta função: ele lê o projeto e o projeto_detalhe juntos pela
--   ml.ler_manual, como um manual só.
-- Pode rodar de novo: sim (CREATE OR REPLACE, REVOKE e GRANT).
-- O que entra:
--   - ml.ler_o_manual(secao): só o projeto_detalhe, nunca outro manual. Sem a seção, a lista das seções (os títulos
--     "## " do detalhe); com "tudo", o texto inteiro; com o número ("10", "4.1") ou um pedaço do título ("A
--     prospecção"), o texto daquela seção, com o título. Só lê: não grava nada, nem o pedido. O manual é do Jean, vem
--     do git pelo Merge e não é texto de terceiro.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.ler_o_manual(p_secao text)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  m ml.manuais;
  v_pedido text := lower(btrim(regexp_replace(COALESCE(p_secao, ''), '\s+', ' ', 'g')));
  v_titulos text[] := '{}';
  v_textos text[] := '{}';
  v_linha text;
  v_n integer;
  i integer;
  v_achou integer;
BEGIN
  SELECT * INTO m FROM ml.manuais WHERE papel = 'projeto_detalhe';
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
  IF length(v_pedido) > 120 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'secao_invalida'); END IF;
  -- As seções: cada linha que começa com "## " abre uma; o que vem antes da primeira (o cabeçalho) fica de fora.
  FOREACH v_linha IN ARRAY string_to_array(m.texto, E'\n') LOOP
    IF v_linha ~ '^## ' THEN
      v_titulos := v_titulos || btrim(substr(v_linha, 4));
      v_textos := v_textos || v_linha;
    ELSE
      v_n := COALESCE(array_length(v_textos, 1), 0);
      IF v_n > 0 THEN v_textos[v_n] := v_textos[v_n] || E'\n' || v_linha; END IF;
    END IF;
  END LOOP;
  IF v_pedido = '' THEN
    RETURN jsonb_build_object('ok', true, 'secoes', to_jsonb(v_titulos), 'commit', m.commit_origem,
      'como_pedir', 'Peça uma seção pelo número (como 10 ou 4.1) ou por um pedaço do título; "tudo" traz o detalhe inteiro.');
  END IF;
  IF v_pedido = 'tudo' THEN
    RETURN jsonb_build_object('ok', true, 'secao', 'tudo', 'texto', m.texto, 'commit', m.commit_origem);
  END IF;
  -- Primeiro pelo número ("10", "10.", "4.1") ou pelo título inteiro; depois por um pedaço do título.
  FOR i IN 1 .. COALESCE(array_length(v_titulos, 1), 0) LOOP
    IF rtrim(split_part(lower(v_titulos[i]), ' ', 1), '.') = rtrim(v_pedido, '.') OR lower(v_titulos[i]) = v_pedido THEN
      v_achou := i; EXIT;
    END IF;
  END LOOP;
  IF v_achou IS NULL THEN
    FOR i IN 1 .. COALESCE(array_length(v_titulos, 1), 0) LOOP
      IF strpos(lower(v_titulos[i]), v_pedido) > 0 THEN v_achou := i; EXIT; END IF;
    END LOOP;
  END IF;
  IF v_achou IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'secao_nao_achada', 'secoes', to_jsonb(v_titulos));
  END IF;
  RETURN jsonb_build_object('ok', true, 'secao', v_titulos[v_achou], 'texto', rtrim(v_textos[v_achou], E'\n'),
    'commit', m.commit_origem);
END
$fn$;
COMMENT ON FUNCTION ml.ler_o_manual(text) IS 'Workflow 18 ("Ler o manual", DEC-334): uma seção do detalhe das instruções do Projeto (o projeto_detalhe publicado), pelo número ou pelo título; sem a seção, a lista; "tudo", o texto inteiro. Só lê, e só o projeto_detalhe.';
REVOKE ALL ON FUNCTION ml.ler_o_manual(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION ml.ler_o_manual(text) TO ml_leitura;
