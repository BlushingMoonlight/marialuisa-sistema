-- 344_a_casa_tem_o_nome_dela.sql — Na demonstração do aplicativo, a assistente da casa é o Mordomo ou a Ava, nunca a Maria, e não divide a conversa com ela
--   (DEC-605, travas 136 e 137).
-- Quem usa: o 98 (a "Ler o histórico" e a "Conferir a saída", agora com o modo).
-- Pode rodar de novo: sim. Depende do 343. Apaga dado: não. Muda dado: não.
-- O que é:
--   1. ml.chat_site_historico: com o modo, só o que foi dito naquele modo. O id da conversa e os limites continuam um só (o site de hoje manda o mesmo id).
--   2. ml.chat_site_conferir_saida: no modo mordomo, o nome da Maria (Maria, Luísa, Malu) só sai chamando a pessoa que o escreveu, ou negando.
--   3. ml.chat_site_ja_deixou_contato: se a equipe já tem o contato desta conversa, também o deixado na casa, para a Maria não pedir de novo.
-- As duas primeiras ganham um parâmetro com valor padrão: a de antes sai, e quem chama do jeito de antes continua funcionando até o 98 novo entrar.
-- Recriadas a partir da última versão: chat_site_historico (218) e chat_site_conferir_saida (219).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

DROP FUNCTION IF EXISTS ml.chat_site_historico(uuid);
CREATE OR REPLACE FUNCTION ml.chat_site_historico(p_conversa uuid, p_modo text DEFAULT NULL)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_agg(jsonb_build_object('quem', h.quem, 'texto', h.texto) ORDER BY h.id), '[]'::jsonb)
  FROM (SELECT m.id, m.quem, m.texto FROM ml.chat_site_mensagens m
        JOIN ml.chat_site_conversas c ON c.id = m.conversa_id
        WHERE m.conversa_id = p_conversa AND c.aberta_em > now() - make_interval(hours => (ml.chat_site_limites()->>'horas')::int)
          -- Só o que foi dito no mesmo modo: o que a pessoa fala com a casa não vai à Maria, e o contrário também não (DEC-605).
          AND (p_modo IS NULL OR COALESCE(CASE WHEN m.quem <> 'pessoa' THEN m.quem END, m.modo) = p_modo)
        ORDER BY m.id DESC LIMIT 2 * (ml.chat_site_limites()->>'turnos')::int) h;
$fn$;
COMMENT ON FUNCTION ml.chat_site_historico(uuid, text) IS 'Workflow 98: os últimos 10 turnos da conversa, lidos do banco (o site nunca manda o histórico); a mensagem da pessoa é texto de terceiro e já está sem o contato (trava 136). Com o modo, só o que foi dito nele: a Maria e a assistente da casa não dividem a conversa (DEC-605).';
REVOKE ALL ON FUNCTION ml.chat_site_historico(uuid, text) FROM PUBLIC;

DROP FUNCTION IF EXISTS ml.chat_site_conferir_saida(uuid, text);
CREATE OR REPLACE FUNCTION ml.chat_site_conferir_saida(p_conversa uuid, p_texto text, p_modo text DEFAULT 'maria')
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.conhecimento; v_prob text[] := '{}'; v_valores numeric[]; v_l text; v_ok boolean; v_n text; v_conversa text;
  v_nomes text[]; s jsonb; v_s text; v_arq text; v_dig text; v_fontes text[]; v_da_pessoa text;
BEGIN
  IF btrim(COALESCE(p_texto, '')) = '' THEN RETURN jsonb_build_object('ok', false, 'problemas', '["vazia"]'::jsonb); END IF;
  s := ml.conferir_saida(p_texto, NULL::bigint, '{}'::text[]);
  IF NOT (s->>'ok')::boolean THEN v_prob := v_prob || ARRAY(SELECT jsonb_array_elements_text(s->'motivos')); END IF;
  -- O chat é da AVX: o nome dela não é nome fora do "em nome de quem". O nome fechado só segura quando é outro (o Jean
  -- segura pela ml.cita_o_jean, a outra marca pela outra_marca, abaixo).
  IF 'nome_fora_do_em_nome_de' = ANY (v_prob) THEN
    v_s := ' ' || regexp_replace(ml.simplificar(p_texto), '[^a-z0-9]+', ' ', 'g') || ' ';
    IF NOT EXISTS (SELECT 1 FROM ml.nomes_fechados f
                   WHERE regexp_replace(ml.simplificar(f.nome), '[^a-z0-9]+', ' ', 'g') <> 'avx'
                     AND position(' ' || regexp_replace(ml.simplificar(f.nome), '[^a-z0-9]+', ' ', 'g') || ' ' IN v_s) > 0) THEN
      v_prob := array_remove(v_prob, 'nome_fora_do_em_nome_de');
    END IF;
  END IF;
  IF ml.cita_o_jean(p_texto) THEN v_prob := v_prob || 'cita_o_jean'::text; END IF;
  SELECT * INTO c FROM ml.conhecimento x WHERE x.marca = 'avx' AND x.atual;
  -- O telefone e o e-mail na fala, como o link: só os que estão no arquivo da AVX (nunca o que a pessoa escreveu).
  v_arq := lower(COALESCE(c.arquivo, ''));
  IF EXISTS (SELECT 1 FROM regexp_matches(p_texto, '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}', 'g') m
             WHERE position(lower(m[1]) IN v_arq) = 0) THEN
    v_prob := v_prob || 'contato_fora_do_arquivo'::text;
  END IF;
  v_fontes := ARRAY(SELECT regexp_replace(m[1], '[^0-9]', '', 'g') FROM regexp_matches(v_arq, '((?:[+(][+( ]*)?[0-9][0-9 ().-]*[0-9])', 'g') m);
  FOR v_dig IN SELECT regexp_replace(m[1], '[^0-9]', '', 'g') FROM regexp_matches(p_texto, '((?:[+(][+( ]*)?[0-9][0-9 ().-]*[0-9])', 'g') m LOOP
    CONTINUE WHEN length(v_dig) < 8;
    IF NOT EXISTS (SELECT 1 FROM unnest(v_fontes) f WHERE position(v_dig IN f) > 0) THEN
      v_prob := v_prob || 'contato_fora_do_arquivo'::text; EXIT;
    END IF;
  END LOOP;
  IF p_texto ~ '\{\{|\}\}' THEN v_prob := v_prob || 'marcador'::text; END IF;
  SELECT array_agg((x.value #>> '{}')::numeric) INTO v_valores FROM jsonb_each(COALESCE(c.precos, '{}'::jsonb)) x;
  IF EXISTS (
    SELECT 1 FROM regexp_matches(p_texto, '(?:R\$|\mRS)\s*([0-9][0-9.,]*)(\s*mil\M)?|\m([0-9][0-9.,]*)(\s*mil)?\s*(?:reais|real|R\$)', 'gi') m
    WHERE NOT COALESCE(ml.valor_em_reais(COALESCE(m[1], m[3]), COALESCE(m[2], m[4]) IS NOT NULL) = ANY (COALESCE(v_valores, '{}')), false)) THEN
    v_prob := v_prob || 'preco_fora_da_tabela'::text;
  END IF;
  FOREACH v_l IN ARRAY ml.links_do_texto(p_texto) LOOP
    SELECT bool_or(v_l = a OR v_l LIKE a || '/%' OR v_l LIKE a || '?%') INTO v_ok FROM unnest(ml.links_do_texto(COALESCE(c.arquivo, ''))) a;
    IF NOT COALESCE(v_ok, false) THEN v_prob := v_prob || 'link_fora_do_arquivo'::text; EXIT; END IF;
  END LOOP;
  FOR v_n IN SELECT m.nome FROM ml.marcas m WHERE m.marca NOT IN ('avx', 'jean', 'teste') LOOP
    IF p_texto ~* ('(?<![[:alnum:]])' || regexp_replace(v_n, '([.^$*+?()\[\]{}|\\])', '\\\1', 'g') || '(?![[:alnum:]])') THEN
      v_prob := v_prob || 'outra_marca'::text; EXIT;
    END IF;
  END LOOP;
  -- A conversa do site é a fonte do nome, da data e da hora (a mensagem da pessoa já sem o contato).
  SELECT string_agg(m.texto, E'\n'), string_agg(m.texto, E'\n') FILTER (WHERE m.quem = 'pessoa' AND m.modo = 'mordomo') INTO v_conversa, v_da_pessoa FROM ml.chat_site_mensagens m WHERE m.conversa_id = p_conversa;
  v_nomes := ml.nomes_chamados(p_texto);
  IF cardinality(v_nomes) > 0 AND EXISTS (
      SELECT 1 FROM unnest(v_nomes) n
      WHERE n NOT IN ('maria', 'luisa', 'avx') AND NOT (p_modo = 'mordomo' AND n IN ('ava', 'mordomo'))
        AND NOT n = ANY (regexp_split_to_array(ml.sem_acento(COALESCE(v_conversa, '')), '[^a-z0-9]+'))) THEN
    v_prob := v_prob || 'nome_fora_do_dado'::text;
  END IF;
  IF NOT ml.horas_do_texto(p_texto) <@ ml.horas_do_texto(concat_ws(E'\n', v_conversa, c.arquivo, ml.ler_manual('negocio_avx')), true)
     OR NOT ml.datas_do_texto(p_texto) <@ ml.datas_do_texto(COALESCE(v_conversa, ''))
     OR NOT ml.dias_do_texto(p_texto) <@ ml.dias_do_texto(COALESCE(v_conversa, ''))
     OR NOT ml.semana_do_texto(p_texto) <@ ml.semana_do_texto(COALESCE(v_conversa, ''), false) THEN
    v_prob := v_prob || 'data_fora_do_dado'::text;
  END IF;
  -- A assistente da casa de demonstração nunca é a Maria (DEC-605, trava 137). O nome dela, o inteiro ou o apelido, só sai se a pessoa o escreveu à casa, e
  -- só chamando a pessoa ("Pronto, Maria.") ou negando ("não sou a Maria"): o que sobra depois de tirar os dois é apresentação, assinatura ou recado.
  IF p_modo = 'mordomo' THEN
    v_s := regexp_replace(ml.sem_acento(lower(p_texto)), '\s+', ' ', 'g');
    v_l := regexp_replace(v_s, '\mnao (sou |me chamo |e )?(a )?(maria luisa|maria|luisa|malu|mariazinha)\M', '', 'g');
    -- "Sou eu, Maria." e o nome sozinho no fim, depois do ponto, são dela, não da pessoa.
    v_l := regexp_replace(v_l, '\m(sou eu|quem fala|aqui), (maria luisa|maria|luisa|malu|mariazinha)\M', '\1 \2', 'g');
    v_l := regexp_replace(v_l, '(^|[.!?] )(maria luisa|maria|luisa|malu|mariazinha)(?=\s*[,!?])', '', 'g');
    v_l := regexp_replace(v_l, '(, |\m(oi|ola|prazer|bom dia|boa tarde|boa noite) )(maria luisa|maria|luisa|malu|mariazinha)(?=\s*([,.!?]|$))', '', 'g');
    FOREACH v_n IN ARRAY ARRAY['maria', 'luisa', 'malu', 'mariazinha'] LOOP
      IF v_l ~ ('\m' || v_n || '\M') OR (v_s ~ ('\m' || v_n || '\M') AND ml.sem_acento(lower(COALESCE(v_da_pessoa, ''))) !~ ('\m' || v_n || '\M')) THEN
        v_prob := v_prob || 'outro_nome'::text; EXIT;
      END IF;
    END LOOP;
  END IF;
  IF cardinality(v_prob) = 0 THEN RETURN jsonb_build_object('ok', true); END IF;
  RETURN jsonb_build_object('ok', false, 'problemas', to_jsonb(v_prob));
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_conferir_saida(uuid, text, text) IS 'Workflow 98: a conferência de saída de sempre na fala do chat do site e do mordomo (travas 80, 101, 136 e 137): a ml.conferir_saida, o nome fechado que não é a AVX, o Jean citado, o marcador, o preço, o link, o telefone e o e-mail só do arquivo da AVX, nenhuma outra marca, o nome e a data e a hora só da conversa. O que falha não sai. No modo mordomo, também o nome: a assistente da casa nunca é a Maria (DEC-605).';
REVOKE ALL ON FUNCTION ml.chat_site_conferir_saida(uuid, text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chat_site_ja_deixou_contato(p_conversa uuid)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT COALESCE((SELECT c.contato_em IS NOT NULL FROM ml.chat_site_conversas c WHERE c.id = p_conversa), false) $fn$;
COMMENT ON FUNCTION ml.chat_site_ja_deixou_contato(uuid) IS 'Workflow 98: se o contato desta conversa já foi gravado, na Maria ou na casa de demonstração, sem dizer qual (DEC-605): cada modo só lê o que foi dito nele.';
REVOKE ALL ON FUNCTION ml.chat_site_ja_deixou_contato(uuid) FROM PUBLIC;
