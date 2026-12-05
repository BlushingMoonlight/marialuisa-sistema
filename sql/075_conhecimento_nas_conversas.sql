-- 075_conhecimento_nas_conversas.sql — O conhecimento oficial de cada marca nas conversas (o passo 4 do plano
-- docs/planos/maria-funcionaria.md, seção 10; DEC-258): o arquivo padrão publicado pelo 91 entra no pedido à IA, com os
-- preços da tabela oficial no lugar dos marcadores; a resposta passa pela conferência de saída (trava 80); o pedido leva
-- só o manual do papel e o conhecimento da marca da conversa (trava 82); e, na RXSync, o interessado quente recebe o
-- link na hora, sem esperar o Jean (DEC-252). Tudo só age com o <marca>.conhecimento ligado (trava 87).
--
-- Quem usa: o 21 (o nó "Ler o contexto" lê a ml.conhecimento_da_conversa; o nó "Conferir a saída" chama a
--   ml.conferir_saida), o gatilho da passagem de papel (o papel 4 entrega o lead ao 2 ou ao 3) e o 21 de novo, na
--   decisão da Supervisora (ml.decidir_supervisao, a do 070 com a DEC-252).
-- Pode rodar de novo: sim. CREATE TABLE IF NOT EXISTS, CREATE OR REPLACE, DROP TRIGGER IF EXISTS e UPDATE que dá o
--   mesmo resultado.
-- O que é:
--   - ml.preco_em_reais: o preço da tabela escrito como a pessoa lê ("R$ 197" ou "R$ 1.297,90").
--   - ml.conhecimento_da_conversa: o arquivo da marca do contato, com os preços no lugar dos marcadores, sem os modelos
--     de mensagem; e, nos papéis 2 e 3, o manual do negócio e o de vendas no lugar do da missão. Nada com o touch point
--     desligado, sem arquivo publicado ou no papel 1.
--   - ml.conferir_saida: o valor em reais só da tabela, o link só do arquivo, nenhum marcador sobrando e nenhuma outra
--     marca do Jean na resposta (trava 80).
--   - ml.passagens_de_papel e o gatilho ml.passar_ao_papel_do_negocio: o lead da prospecção passa ao papel da marca.
--   - ml.decidir_supervisao: a do 070, e o interessado quente da RXSync segue com a Maria e o link (DEC-252).
--   - Os touch points rxsync.conhecimento e avx.conhecimento passam a construídos (continuam desligados).
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. O preço como a pessoa lê
-- ---------------------------------------------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION ml.preco_em_reais(p_valor numeric)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Sem depender da língua do servidor: o milhar com ponto e os centavos com vírgula, montados à mão.
  SELECT CASE WHEN p_valor IS NULL THEN NULL
              ELSE 'R$ ' || regexp_replace(trunc(round(p_valor, 2))::text, '(\d)(?=(\d{3})+$)', '\1.', 'g')
                   || CASE WHEN round(p_valor, 2) = trunc(round(p_valor, 2)) THEN ''
                           ELSE ',' || lpad(((round(p_valor, 2) - trunc(round(p_valor, 2))) * 100)::integer::text, 2, '0') END END;
$fn$;
COMMENT ON FUNCTION ml.preco_em_reais(numeric) IS 'O preço da tabela oficial escrito em reais, como a pessoa lê: R$ 197 ou R$ 1.297,90 (DEC-258).';
REVOKE ALL ON FUNCTION ml.preco_em_reais(numeric) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. O conhecimento da conversa (travas 82 e 87)
-- ---------------------------------------------------------------------------------------------------------------

-- O arquivo da marca do contato, nunca de outra: a marca vem do contato, que veio da missão ou da chave (trava 71).
-- Os modelos de mensagem (a cobrança, de alto risco) saem do pedido: só o fluxo de cada um usa o texto aprovado.
CREATE OR REPLACE FUNCTION ml.conhecimento_da_conversa(p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; c ml.conhecimento; v_txt text; v_manual text; p record; v_ini integer; v_resto text;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR k.papel_negocio NOT IN (2, 3, 4) OR k.marca IN ('jean') THEN RETURN NULL; END IF;
  IF NOT ml.touch_point_ligado(k.marca || '.conhecimento') THEN RETURN NULL; END IF;
  SELECT * INTO c FROM ml.conhecimento x WHERE x.marca = k.marca AND x.atual;
  IF NOT FOUND THEN RETURN NULL; END IF;
  v_txt := E'\n' || c.arquivo;
  -- Sem a seção dos modelos de mensagem (até a próxima "## " ou o fim).
  v_ini := strpos(v_txt, E'\n## Os modelos de mensagem');
  IF v_ini > 0 THEN
    v_resto := substr(v_txt, v_ini + 1);
    v_txt := left(v_txt, v_ini - 1) || COALESCE(substr(v_resto, NULLIF(strpos(v_resto, E'\n## '), 0)), '');
  END IF;
  -- O preço da tabela no lugar de cada marcador (o 91 já recusou marcador sem preço).
  FOR p IN SELECT x.key, x.value FROM jsonb_each(c.precos) x LOOP
    v_txt := replace(v_txt, '{{preco:' || p.key || '}}', ml.preco_em_reais((p.value #>> '{}')::numeric));
  END LOOP;
  -- Nos papéis 2 e 3, o manual é o do negócio, com o de vendas; o da missão (a prospecção) não vai.
  IF k.papel_negocio IN (2, 3) THEN
    v_manual := ml.ler_manual('negocio_' || k.marca);
    IF v_manual IS NOT NULL THEN v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('vendas'), ''); END IF;
  END IF;
  RETURN jsonb_build_object('marca', k.marca, 'nome', (SELECT m.nome FROM ml.marcas m WHERE m.marca = k.marca),
    'papel', k.papel_negocio, 'commit', c.commit_git, 'texto', btrim(v_txt, E'\n'), 'manual', v_manual);
END
$fn$;
COMMENT ON FUNCTION ml.conhecimento_da_conversa(bigint) IS 'Workflow 21: o conhecimento oficial da marca do contato (os preços da tabela no lugar dos marcadores, sem os modelos de mensagem) e, nos papéis 2 e 3, o manual do negócio; nada com o <marca>.conhecimento desligado, sem arquivo ou no papel 1 (travas 82 e 87, DEC-258).';
REVOKE ALL ON FUNCTION ml.conhecimento_da_conversa(bigint) FROM PUBLIC;

-- Os links de um texto, do jeito que se comparam: sem o protocolo, sem o "www.", em minúsculas e sem a pontuação do fim.
CREATE OR REPLACE FUNCTION ml.links_do_texto(p_texto text)
RETURNS text[]
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(array_agg(DISTINCT regexp_replace(regexp_replace(lower(m[1]), '^(https?://)?(www\.)?', ''), '[.,;:!?)]+$', '')), '{}')
  FROM regexp_matches(COALESCE(p_texto, ''),
    '((?:https?://|www\.)[^\s<>"]+|(?<![@\w.-])[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,}/[^\s<>"]*|(?<![@\w.-])[a-z0-9-]+(?:\.[a-z0-9-]+)*\.(?:com\.br|com|net\.br|net|org\.br|org|io|app|br|me|ly|co|gl|xyz|link|site|info|online|store|shop)(?![\w-]))', 'gi') m;
$fn$;
COMMENT ON FUNCTION ml.links_do_texto(text) IS 'Os links e os endereços de site de um texto, normalizados para comparar (trava 80, DEC-258).';
REVOKE ALL ON FUNCTION ml.links_do_texto(text) FROM PUBLIC;

-- Um valor escrito em reais, como número: "1.297,90", "197", "197.50" (o ponto com 1 ou 2 casas é decimal), "2 mil".
-- O que não se lê com segurança ("197,005") vira nulo, e nulo nunca é um preço da tabela.
CREATE OR REPLACE FUNCTION ml.valor_em_reais(p_txt text, p_mil boolean DEFAULT false)
RETURNS numeric
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE t text := regexp_replace(COALESCE(p_txt, ''), '[.,]+$', ''); v numeric;
BEGIN
  IF t ~ '^[0-9]{1,3}(\.[0-9]{3})+(,[0-9]{1,2})?$' OR t ~ '^[0-9]+(,[0-9]{1,2})?$' THEN
    v := replace(replace(t, '.', ''), ',', '.')::numeric;
  ELSIF t ~ '^[0-9]+\.[0-9]{1,2}$' THEN v := t::numeric;
  ELSIF t ~ '^[0-9]{1,3}(,[0-9]{3})+(\.[0-9]{1,2})?$' THEN v := replace(t, ',', '')::numeric;
  ELSE RETURN NULL;
  END IF;
  RETURN CASE WHEN p_mil THEN v * 1000 ELSE v END;
END
$fn$;
COMMENT ON FUNCTION ml.valor_em_reais(text, boolean) IS 'Um valor em reais escrito pela IA, como número, para comparar com a tabela (trava 80, DEC-258); nulo quando é ambíguo.';
REVOKE ALL ON FUNCTION ml.valor_em_reais(text, boolean) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. A conferência de saída (trava 80)
-- ---------------------------------------------------------------------------------------------------------------

-- O que a IA escreveu, antes da fila: com o conhecimento da marca ligado, o valor em reais só da tabela, o link só do
-- arquivo, nenhum marcador sobrando e nenhuma outra marca do Jean (as iscas). Com ele desligado, nada muda: ok.
CREATE OR REPLACE FUNCTION ml.conferir_conhecimento_na_saida(p_contato bigint, p_texto text)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; c ml.conhecimento; v_prob text[] := '{}'; v_valores numeric[]; v_l text; v_ok boolean; v_n text;
BEGIN
  IF btrim(COALESCE(p_texto, '')) = '' THEN RETURN jsonb_build_object('ok', true, 'motivo', 'vazia'); END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR k.papel_negocio NOT IN (2, 3, 4) OR k.marca = 'jean' OR NOT ml.touch_point_ligado(k.marca || '.conhecimento') THEN
    RETURN jsonb_build_object('ok', true, 'motivo', 'desligado');
  END IF;
  SELECT * INTO c FROM ml.conhecimento x WHERE x.marca = k.marca AND x.atual;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', true, 'motivo', 'desligado'); END IF;
  -- O marcador que sobrou é preço que não saiu da tabela.
  IF p_texto ~ '\{\{|\}\}' THEN v_prob := v_prob || 'marcador'::text; END IF;
  -- O valor em reais (R$ 197, R$ 1.297,90, 197 reais): só os da tabela.
  SELECT array_agg((x.value #>> '{}')::numeric) INTO v_valores FROM jsonb_each(c.precos) x;
  IF EXISTS (
    SELECT 1 FROM regexp_matches(p_texto, '(?:R\$|\mRS)\s*([0-9][0-9.,]*)(\s*mil\M)?|\m([0-9][0-9.,]*)(\s*mil)?\s*(?:reais|real|R\$)', 'gi') m
    WHERE NOT COALESCE(ml.valor_em_reais(COALESCE(m[1], m[3]), COALESCE(m[2], m[4]) IS NOT NULL) = ANY (COALESCE(v_valores, '{}')), false)) THEN
    v_prob := v_prob || 'preco_fora_da_tabela'::text;
  END IF;
  -- O link: só o que está no arquivo (o mesmo endereço, ou um caminho dentro dele).
  FOREACH v_l IN ARRAY ml.links_do_texto(p_texto) LOOP
    SELECT bool_or(v_l = a OR v_l LIKE a || '/%' OR v_l LIKE a || '?%') INTO v_ok FROM unnest(ml.links_do_texto(c.arquivo)) a;
    IF NOT COALESCE(v_ok, false) THEN v_prob := v_prob || 'link_fora_do_arquivo'::text; EXIT; END IF;
  END LOOP;
  -- As iscas: o nome de outra marca do Jean numa conversa desta (o papel não vaza, trava 82).
  FOR v_n IN SELECT m.nome FROM ml.marcas m WHERE m.marca NOT IN (k.marca, 'jean', 'teste') LOOP
    IF p_texto ~* ('(?<![[:alnum:]])' || regexp_replace(v_n, '([.^$*+?()\[\]{}|\\])', '\\\1', 'g') || '(?![[:alnum:]])') THEN
      v_prob := v_prob || 'outra_marca'::text; EXIT;
    END IF;
  END LOOP;
  IF cardinality(v_prob) = 0 THEN RETURN jsonb_build_object('ok', true); END IF;
  RETURN jsonb_build_object('ok', false, 'problemas', to_jsonb(v_prob));
END
$fn$;
COMMENT ON FUNCTION ml.conferir_conhecimento_na_saida(bigint, text) IS 'Workflow 21, depois da Revisora e antes da fila: com o <marca>.conhecimento ligado, o valor em reais só da tabela, o link só do arquivo, nenhum marcador sobrando e nenhuma outra marca do Jean; o que falha não sai e vai ao Jean (trava 80, DEC-258).';
REVOKE ALL ON FUNCTION ml.conferir_conhecimento_na_saida(bigint, text) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. A passagem do papel 4 ao 2 ou ao 3 (seção 2 do plano)
-- ---------------------------------------------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS ml.passagens_de_papel (
  id         bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  contato_id bigint      NOT NULL REFERENCES ml.contatos ON DELETE CASCADE,
  marca      text        NOT NULL REFERENCES ml.marcas,
  de         smallint    NOT NULL CHECK (de BETWEEN 1 AND 4),
  para       smallint    NOT NULL CHECK (para BETWEEN 1 AND 4),
  em         timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS passagens_de_papel_contato ON ml.passagens_de_papel (contato_id);
COMMENT ON TABLE  ml.passagens_de_papel IS 'Cada vez que a conversa muda de papel: o lead da prospecção (papel 4) passa ao papel da marca (2 na RXSync, 3 na AVX), na mesma conversa (seção 2 do plano, DEC-258).';
COMMENT ON COLUMN ml.passagens_de_papel.contato_id IS 'O contato; sai junto quando ele é apagado.';
COMMENT ON COLUMN ml.passagens_de_papel.marca IS 'A marca da conversa (não muda na passagem).';
COMMENT ON COLUMN ml.passagens_de_papel.de IS 'O papel de antes.';
COMMENT ON COLUMN ml.passagens_de_papel.para IS 'O papel novo.';
COMMENT ON COLUMN ml.passagens_de_papel.em IS 'Quando passou.';

-- Quando o contato vira lead no papel 4, com o conhecimento da marca ligado: o papel passa ao da marca, e fica anotado.
-- Com o conhecimento desligado, nada muda (a prospecção segue como hoje).
CREATE OR REPLACE FUNCTION ml.passar_ao_papel_do_negocio()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_para smallint;
BEGIN
  IF NEW.estado = 'lead' AND OLD.estado IS DISTINCT FROM 'lead' AND NEW.papel_negocio = 4
     AND NEW.marca IN ('rxsync', 'avx') AND ml.touch_point_ligado(NEW.marca || '.conhecimento') THEN
    v_para := CASE NEW.marca WHEN 'rxsync' THEN 2 ELSE 3 END;
    INSERT INTO ml.passagens_de_papel (contato_id, marca, de, para) VALUES (NEW.id, NEW.marca, NEW.papel_negocio, v_para);
    NEW.papel_negocio := v_para;
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.passar_ao_papel_do_negocio() IS 'O lead da prospecção (papel 4) passa ao papel da marca (2 ou 3) com o <marca>.conhecimento ligado, e a passagem fica anotada (seção 2 do plano, DEC-258).';
REVOKE ALL ON FUNCTION ml.passar_ao_papel_do_negocio() FROM PUBLIC;
DROP TRIGGER IF EXISTS contatos_passar_papel ON ml.contatos;
CREATE TRIGGER contatos_passar_papel BEFORE UPDATE OF estado ON ml.contatos
  FOR EACH ROW EXECUTE FUNCTION ml.passar_ao_papel_do_negocio();

-- ---------------------------------------------------------------------------------------------------------------
-- 5. O interessado quente da RXSync (DEC-252; travas 59 e 69)
-- ---------------------------------------------------------------------------------------------------------------

-- A do 070, com uma mudança: na RXSync, com o rxsync.conhecimento ligado, quem só mostrou interesse (o código achou só o
-- interessado quente, ou ele e o preço, e a Supervisora respondeu, ela mesma, interessado quente ou preço) segue com a
-- Maria, que manda o link oficial do arquivo; nada pausa, o próprio banco marca o lead, e o Jean recebe o aviso de lead
-- pelo 72 (não depende da IA). A LGPD, o risco de bloqueio, o desconto ou o pagamento, a instrução no texto, o hostil e
-- a exceção (achados pelo código ou pela Supervisora) e a Supervisora sem resposta continuam escalando. Na AVX, nada
-- muda (DEC-213).
CREATE OR REPLACE FUNCTION ml.decidir_supervisao(p_contato bigint, p_mensagem bigint, p_resposta jsonb, p_motivos text[])
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_saida text := p_resposta->>'saida'; v_tipo text := p_resposta->>'tipo'; k ml.contatos; v_virou boolean := false;
BEGIN
  IF v_tipo IS NULL OR v_tipo NOT IN ('lgpd', 'interessado_quente', 'risco_de_bloqueio', 'desconto_ou_pagamento', 'preco', 'hostil', 'excecao') THEN
    v_tipo := COALESCE(NULLIF(p_motivos[1], 'instrucao'), 'excecao');
  END IF;
  IF jsonb_typeof(p_resposta) IS DISTINCT FROM 'object' OR v_saida IS NULL OR v_saida NOT IN ('resolver', 'pausar', 'escalar') THEN
    v_saida := 'escalar';
  END IF;
  -- O que o código achou e é sempre do Jean vale acima do tipo que ela escolheu (o aviso diz o motivo certo).
  IF v_tipo NOT IN ('lgpd', 'interessado_quente', 'risco_de_bloqueio', 'desconto_ou_pagamento')
     AND p_motivos && ARRAY['desconto_ou_pagamento', 'risco_de_bloqueio', 'interessado_quente'] THEN
    v_tipo := CASE WHEN 'risco_de_bloqueio' = ANY (p_motivos) THEN 'risco_de_bloqueio'
                   WHEN 'desconto_ou_pagamento' = ANY (p_motivos) THEN 'desconto_ou_pagamento' ELSE 'interessado_quente' END;
  END IF;
  -- O interessado quente da RXSync (DEC-252): só ele (e o preço), com o conhecimento ligado, segue com a Maria e o link.
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  -- O julgamento dela vale: o tipo que ela mesma escolheu (antes da troca acima) e uma resposta de verdade.
  IF jsonb_typeof(p_resposta) = 'object' AND p_resposta->>'saida' IN ('resolver', 'pausar', 'escalar')
     AND p_resposta->>'tipo' IN ('interessado_quente', 'preco') AND 'interessado_quente' = ANY (p_motivos)
     AND p_motivos <@ ARRAY['interessado_quente', 'preco'] AND k.marca = 'rxsync'
     AND ml.touch_point_ligado('rxsync.conhecimento') THEN
    -- O lead marcado pelo banco (o gatilho passa ao papel 2); o aviso sai só quando o estado mudou.
    UPDATE ml.contatos SET estado = 'lead' WHERE id = k.id AND estado NOT IN ('lead', 'quer_fechar', 'precisa_do_jean');
    v_virou := FOUND;
    INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, missao_id, apelido, resultado, resumo)
    VALUES ('supervisora', 'reter', 'supervisora', 'maria', k.missao_id, ml.apelido_do_contato(k.id), 'resolver', 'interessado_quente_link');
    RETURN jsonb_build_object('caminho', 'seguir', 'avisar', v_virou, 'evento', CASE WHEN v_virou THEN 'lead' ELSE '' END,
      'missao_id', k.missao_id, 'orientacao',
      'A pessoa quer contratar: mande o link oficial de contratar que está no conhecimento da RXSync, com o preço público da tabela; a reunião com o Jean só se ela pedir; desconto, exceção e valor final são do Jean (DEC-252).');
  END IF;
  IF v_tipo IN ('lgpd', 'interessado_quente', 'risco_de_bloqueio', 'desconto_ou_pagamento') THEN
    v_saida := 'escalar';
  END IF;
  IF v_saida = 'resolver' AND ml.frase_limpa(p_resposta->>'orientacao', 300) IS NULL THEN v_saida := 'escalar'; END IF;
  -- Com instrução dentro do texto do contato, a Supervisora não resolve: a orientação dela nasceria de texto de terceiro
  -- (trava 23). Vai ao Jean.
  IF v_saida = 'resolver' AND 'instrucao' = ANY (p_motivos) THEN v_saida := 'escalar'; v_tipo := 'excecao'; END IF;
  IF v_saida = 'resolver' THEN
    INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, missao_id, apelido, resultado, resumo)
    SELECT 'supervisora', 'reter', 'supervisora', 'maria', c.missao_id, ml.apelido_do_contato(c.id), 'resolver', v_tipo
    FROM ml.contatos c WHERE c.id = p_contato;
    RETURN jsonb_build_object('caminho', 'seguir', 'avisar', false, 'orientacao', ml.frase_limpa(p_resposta->>'orientacao', 300));
  END IF;
  RETURN ml.escalar_contato(p_contato, p_mensagem, v_saida, v_tipo, p_resposta->>'motivo');
END
$fn$;
COMMENT ON FUNCTION ml.decidir_supervisao(bigint, bigint, jsonb, text[]) IS 'Workflow 21: confere a resposta da Supervisora (3 saídas; fora disso, escalar; os casos do Jean sempre escalam) e pausa ou escala (DEC-212, DEC-241, travas 59 e 69); na RXSync, com o rxsync.conhecimento ligado, o interessado quente segue com a Maria e o link oficial (DEC-252, DEC-258).';
REVOKE ALL ON FUNCTION ml.decidir_supervisao(bigint, bigint, jsonb, text[]) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 6. Os touch points construídos (continuam desligados: só o Jean liga, depois do PR 9 publicar o arquivo)
-- ---------------------------------------------------------------------------------------------------------------

UPDATE ml.touch_points SET construido = true WHERE nome IN ('rxsync.conhecimento', 'avx.conhecimento');
