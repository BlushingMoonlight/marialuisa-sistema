-- 370_fatos_pela_api.sql — O fato de cada negócio sai da versão que ele publicou, e não mais de uma cópia aqui (DEC-631, travado; travas 42, 80 e
-- 152; ADR 0026 do documento Padrões da operação).
-- Quem usa: o 21, o 24 e o 98 (a ml.ler_manual e a conferência de saída), a resposta pronta à pergunta simples e o 91 (a porta).
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: não. Nada sai, nada entra na fila, nada é solto e nada liga.
-- Só entra com a RXSync e a AVX já tendo publicado tudo o que a lista pede: se faltar um fato ou um texto de uma delas, este arquivo falha inteiro,
-- diz a marca e as chaves, e tudo segue como está.
-- O que é:
--   1. As listas: ml.fatos_obrigatorios (18 da RXSync e 13 da AVX) e, na ml.momentos_da_marca, as 6 aberturas da AVX.
--   2. ml.fato_publicado e ml.com_os_fatos: {{fato:...}}, {{texto:...}} e {{preco:...}} viram o que a marca publicou. O que falta vira o aviso
--      "(sem esta informação agora, veja com a equipe)", que é para ela e nunca sai: a conferência de saída retém quem o copiar.
--   3. A ml.ler_manual usa a de cima, a ml.fatos_da_marca lê do publicado, e a ml.resposta_pronta pega o endereço de lá. Sem o fato, a resposta
--      pronta não sai, e a pergunta vai ao Jean pelo caminho da retida.
--   4. A porta recusa a versão sem um obrigatório, e a de antes segue valendo.
-- Função recriada a partir da última versão: momentos_da_marca (323), tem_marcador (237), chat_site_conferir_saida (344),
-- conferir_conhecimento_na_saida (335), resposta_pronta (331), api_publicar_conhecimento (323).
-- Sai de propósito: ler_manual — a troca do marcador passou para a ml.com_os_fatos (a de antes é a do 318).
-- Sai de propósito: fatos_da_marca — os fatos vêm da publicação (a de antes é a do 318).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O que cada marca tem de publicar ----------
CREATE OR REPLACE FUNCTION ml.fatos_obrigatorios(p_marca text)
RETURNS text[]
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE p_marca
    WHEN 'rxsync' THEN ARRAY['site', 'quem_e', 'o_que_e', 'preco', 'teste', 'teste_curto', 'endereco', 'link_teste', 'link_pagamento',
      'oferta_essencial', 'oferta_gestao', 'oferta_implantacao', 'oferta_teste', 'agenda', 'outros_sistemas', 'lembrete_do_sistema', 'cadastro_parado', 'conexao']
    WHEN 'avx' THEN ARRAY['site', 'quem_e', 'o_que_e', 'preco', 'endereco', 'onde_atende', 'instalacao', 'garantia', 'sem_internet',
      'interruptor', 'valorizacao', 'certificacoes', 'cidades_da_prospeccao']
    ELSE '{}' END;
$fn$;
COMMENT ON FUNCTION ml.fatos_obrigatorios(text) IS 'As chaves dos fatos que ela lê do que o negócio publicou; a publicação sem uma delas é recusada (DEC-631). Igual ao x-fatos do contrato, conferido pelo fronteira.mjs.';
REVOKE ALL ON FUNCTION ml.fatos_obrigatorios(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.momentos_da_marca(p_marca text)
RETURNS text[]
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE p_marca WHEN 'rxsync' THEN ARRAY['mini_teste', 'cadastro_parado', 'conta_sem_whatsapp', 'conta_3_dia', 'conta_7_dia', 'link_1_dia', 'link_3_dia',
    'link_7_dia', 'abertura', 'teste_acabando', 'oferta_direta_a', 'oferta_direta_b']
    WHEN 'avx' THEN ARRAY['arquitetura_a', 'arquitetura_b', 'interiores_a', 'interiores_b', 'construtoras_a', 'construtoras_b'] ELSE '{}' END;
$fn$;
COMMENT ON FUNCTION ml.momentos_da_marca(text) IS 'Os momentos cujo texto ela lê do que o negócio publicou: os 12 da RXSync (DEC-579) e as 6 aberturas da prospecção da AVX (DEC-631).';

-- ---------- 2. O fato da versão que vale, e a troca dos marcadores ----------
CREATE OR REPLACE FUNCTION ml.fato_publicado(p_marca text, p_chave text)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.conhecimento; v text; p record;
BEGIN
  SELECT * INTO c FROM ml.conhecimento x WHERE x.marca = p_marca AND x.atual;
  IF NOT FOUND THEN RETURN NULL; END IF;
  -- O traço longo é da redação da marca; o jeito de escrever é dela, com vírgula.
  v := regexp_replace(c.fatos->>p_chave, '\s+[—–]\s+', ', ', 'g');
  FOR p IN SELECT e.key, e.value FROM jsonb_each(c.precos) e WHERE jsonb_typeof(e.value) = 'number' LOOP
    v := replace(v, '{{preco:' || p.key || '}}', ml.preco_em_reais((p.value #>> '{}')::numeric));
  END LOOP;
  -- Sobrou marcador de preço: o fato não vale pela metade.
  RETURN CASE WHEN v ~ '[{}]' THEN NULL ELSE NULLIF(btrim(v), '') END;
END
$fn$;
COMMENT ON FUNCTION ml.fato_publicado(text, text) IS 'O fato de uma chave, como o negócio publicou na versão que vale, com o preço da tabela e sem o traço longo (DEC-631). Vazio: não há.';
REVOKE ALL ON FUNCTION ml.fato_publicado(text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.com_os_fatos(p_marca text, p_texto text)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v text := p_texto; m record; p record;
BEGIN
  FOR m IN SELECT DISTINCT x[1] AS tipo, x[2] AS chave FROM regexp_matches(COALESCE(p_texto, ''), '\{\{(fato|texto):([^{}]*)\}\}', 'g') x LOOP
    v := replace(v, '{{' || m.tipo || ':' || m.chave || '}}', COALESCE(
           CASE m.tipo WHEN 'fato' THEN ml.fato_publicado(p_marca, m.chave) ELSE ml.texto_publicado(p_marca, m.chave) END,
           '(sem esta informação agora, veja com a equipe)'));
  END LOOP;
  FOR p IN SELECT x.key, x.value FROM ml.conhecimento c, jsonb_each(c.precos) x WHERE c.marca = p_marca AND c.atual AND jsonb_typeof(x.value) = 'number' LOOP
    v := replace(v, '{{preco:' || p.key || '}}', ml.preco_em_reais((p.value #>> '{}')::numeric));
  END LOOP;
  RETURN regexp_replace(v, '\{\{preco:[^{}]*\}\}', '(sem valor agora, veja com a equipe)', 'g');
END
$fn$;
COMMENT ON FUNCTION ml.com_os_fatos(text, text) IS 'O texto com os marcadores de fato, texto e preço trocados pelo que a marca publicou; o que falta ou não existe vira o aviso para ela ver com a equipe (DEC-631, travas 42 e 80).';
REVOKE ALL ON FUNCTION ml.com_os_fatos(text, text) FROM PUBLIC;

-- Os dois avisos da ml.com_os_fatos são para ela, nunca para a pessoa.
CREATE OR REPLACE FUNCTION ml.diz_que_falta(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_texto, '') ~* 'sem\s+esta\s+informa[cç][aã]o\s+agora|sem\s+valor\s+agora,?\s+veja\s+com\s+a\s+equipe';
$fn$;
COMMENT ON FUNCTION ml.diz_que_falta(text) IS 'A mensagem copiou o aviso que a ml.com_os_fatos põe no lugar do que não foi publicado: não sai (DEC-631, trava 80).';
REVOKE ALL ON FUNCTION ml.diz_que_falta(text) FROM PUBLIC;

-- ---------- 3. Quem lê ----------
CREATE OR REPLACE FUNCTION ml.ler_manual(p_papel text)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v text;
BEGIN
  SELECT m.texto INTO v FROM ml.manuais m WHERE m.papel = p_papel;
  IF COALESCE(v, '') !~ '\{\{(preco|fato|texto):' THEN RETURN v; END IF;
  RETURN ml.com_os_fatos(CASE WHEN p_papel LIKE 'negocio\_%' THEN substr(p_papel, 9) END, v);
END
$fn$;
COMMENT ON FUNCTION ml.ler_manual(text) IS 'Lê a cópia de um manual (os workflows da IA), com os marcadores do manual do negócio já trocados pelo que a marca publicou (DEC-573, DEC-631). Ninguém lê a tabela manuais direto.';

-- Os mesmos 5 de sempre: os outros chegam ao juiz pelo manual.
CREATE OR REPLACE FUNCTION ml.fatos_da_marca(p_marca text)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_object_agg(k, ml.fato_publicado(p_marca, k)) FILTER (WHERE ml.fato_publicado(p_marca, k) IS NOT NULL), '{}')
  FROM unnest(ARRAY['site', 'quem_e', 'o_que_e', 'preco', 'teste']) k;
$fn$;
COMMENT ON FUNCTION ml.fatos_da_marca(text) IS 'O site, quem é, o que é, o preço público e o teste, como a marca publicou (DEC-631). O juiz os lê como verdade, e a resposta pronta sai deles; o que falta não aparece (DEC-517, trava 152).';

CREATE OR REPLACE FUNCTION ml.resposta_pronta(p_contato bigint, p_mensagem bigint)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_q text; v_t text; v_nome text; v_orig text;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR k.marca NOT IN ('rxsync', 'avx') OR k.estado = 'saiu' OR k.apagado_em IS NOT NULL OR k.esquecido_em IS NOT NULL
     OR k.segurada_em IS NOT NULL OR ml.pediu_silencio(k.numero_hmac) THEN RETURN NULL; END IF;
  SELECT ml.pergunta_simples(m.texto) INTO v_q FROM ml.mensagens m WHERE m.id = p_mensagem AND m.contato_id = k.id AND m.direcao = 'entrada';
  -- Se a pessoa também perguntou se fala com uma pessoa, um texto pronto que não responde isso esconderia a verdade (DEC-033).
  IF v_q IS NULL OR ml.perguntou_se_e_ia(k.id) THEN RETURN NULL; END IF;
  IF v_q = 'origem' THEN
    -- O nome e o endereço que a marca publicou; sem o endereço, só o nome (DEC-631).
    SELECT concat_ws(', ', m.nome, ml.fato_publicado(k.marca, 'endereco')) INTO v_nome FROM ml.marcas m WHERE m.marca = k.marca;
    v_orig := ml.origem_que_o_banco_tem(k.id)->>'chave';
    IF v_orig IN ('google', 'indicacao', 'cliente') AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida'
         AND m.estado = 'enviada' AND m.texto ~* '\m(no|pelo) (nosso )?site\M') THEN RETURN NULL; END IF;
    v_t := CASE v_orig
      WHEN 'teste_no_site' THEN 'Foi pelo teste que você fez no site da ' || v_nome
      WHEN 'cadastro_no_site' THEN 'Foi pelo cadastro que você começou no site da ' || v_nome
      WHEN 'chat_do_site' THEN 'Foi pelo chat do site da ' || v_nome
      WHEN 'site' THEN 'Você deixou o contato no site da ' || v_nome
      WHEN 'google' THEN 'Achei o número no Google'
      WHEN 'indicacao' THEN 'Seu contato chegou por indicação'
      WHEN 'cliente' THEN 'É o contato do seu cadastro na ' || split_part(v_nome, ',', 1) END;
  ELSE
    v_t := ml.fatos_da_marca(k.marca)->>v_q;
  END IF;
  IF v_t IS NULL OR EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.estado IN ('na_fila', 'enviada')
       AND m.criada_em > now() - interval '24 hours' AND ml.simplificar(m.texto) = ml.simplificar(v_t)) THEN RETURN NULL; END IF;
  IF NOT (ml.conferir_saida(v_t, k.missao_id, '{}')->>'ok')::boolean OR cardinality(COALESCE(ml.conferir_venda(v_t, k.missao_id, k.id), '{}')) > 0
     OR NOT (ml.conferir_resposta_na_saida(k.id, v_t, '')->>'ok')::boolean OR ml.cita_a_outra_marca(v_t, k.marca) THEN RETURN NULL; END IF;
  RETURN v_t;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.tem_marcador(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_texto, '') ~ '\[\s*[[:alpha:]][[:alpha:] _/-]{0,39}\s*\]' OR COALESCE(p_texto, '') ~ '\{\{|\}\}'
         OR ml.diz_que_falta(p_texto);
$fn$;
COMMENT ON FUNCTION ml.tem_marcador(text) IS 'O texto tem um campo por preencher: [e-mail], [número], [nome] ou chaves duplas (DEC-482), ou o aviso do que não foi publicado (DEC-631); trava 80.';

CREATE OR REPLACE FUNCTION ml.conferir_conhecimento_na_saida(p_contato bigint, p_texto text, p_horario_pedido text DEFAULT '')
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; c ml.conhecimento; v_prob text[] := '{}'; v_valores numeric[]; v_l text; v_ok boolean; v_n text;
  v_conversa text; v_fonte text; v_ref text; v_hor jsonb; v_nomes text[]; v_marca text;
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
  -- E o valor em reais que o Jean disse ou autorizou nesta conversa: o combinado, o briefing e o roteiro (DEC-345).
  v_valores := COALESCE(v_valores, '{}') || COALESCE(ml.numeros_no_sentido(ml.texto_autorizado(k.id), 'reais'), '{}')
               || COALESCE(ml.numeros_no_sentido(ml.texto_autorizado(k.id), 'preco'), '{}');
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

  -- A conversa (DEC-290): o que a pessoa escreveu e o que já saiu a ela nos últimos 30 dias (o que saiu passou por esta
  -- conferência ou pelo Jean). É a fonte do nome, da data, do dia e do dia da semana.
  SELECT string_agg(mm.texto, E'\n') INTO v_conversa FROM ml.mensagens mm
  WHERE mm.contato_id = k.id AND mm.texto IS NOT NULL AND mm.criada_em > now() - interval '30 days'
    AND (mm.direcao = 'entrada' OR mm.estado = 'enviada');

  -- O nome: o que chama a pessoa é uma parte do nome do contato no banco, o de quem ela é no CRM, uma palavra da conversa,
  -- o do Jean, o da Maria ou o da marca. O arquivo e os manuais não contam.
  v_nomes := ml.nomes_chamados(p_texto);
  IF cardinality(v_nomes) > 0 THEN
    SELECT m.nome INTO v_marca FROM ml.marcas m WHERE m.marca = k.marca;
    IF EXISTS (
      SELECT 1 FROM unnest(v_nomes) n
      WHERE n NOT IN ('jean', 'maria', 'luisa')
        AND NOT n = ANY (regexp_split_to_array(ml.sem_acento(k.nome || ' ' || COALESCE(v_marca, '') || ' ' ||
              COALESCE((SELECT p.nome FROM ml.pessoas p WHERE p.id = k.pessoa_id), '') || ' ' || COALESCE(v_conversa, '')), '[^a-z0-9]+'))) THEN
      v_prob := v_prob || 'nome_fora_do_dado'::text;
    END IF;
  END IF;

  -- A data e a hora: à conversa somam-se os horários que o servidor oferece agora, a conferência do horário pedido (o
  -- livre ou o mais perto, DEC-197) e a reserva do contato que ainda vale. Na hora, também o arquivo da marca e os
  -- manuais do negócio e de vendas (o horário de atendimento); na data e no dia da semana, não (o cabeçalho e o "de
  -- segunda a sexta" deles não abrem nada).
  IF cardinality(ml.horas_do_texto(p_texto)) + cardinality(ml.datas_do_texto(p_texto)) + cardinality(ml.dias_do_texto(p_texto))
     + cardinality(ml.semana_do_texto(p_texto)) > 0 THEN
    v_hor := CASE WHEN btrim(COALESCE(p_horario_pedido, '')) <> '' THEN ml.conferir_horario(k.id, p_horario_pedido) END;
    v_fonte := concat_ws(E'\n', v_conversa,
      (SELECT string_agg(h->>'falado', E'\n') FROM jsonb_array_elements(ml.horarios_para_oferecer(k.id)) h),
      v_hor->>'falado', v_hor->>'sugestao_falada',
      (SELECT string_agg(ml.horario_falado(r.inicio), E'\n') FROM ml.reservas r
       WHERE r.contato_id = k.id AND r.estado IN ('esperando', 'confirmada')),
      -- O dia em que ela chama quem pediu para ser chamado num dia sem iniciativa (DEC-590).
      ml.dias_da_volta(k.id));
    -- O manual como a IA o leu, com o fato no lugar do marcador (DEC-631): a hora que veio de um fato publicado passa.
    v_ref := concat_ws(E'\n', c.arquivo, ml.ler_manual('negocio_' || k.marca), ml.ler_manual('vendas'));
    IF NOT ml.horas_do_texto(p_texto) <@ ml.horas_do_texto(concat_ws(E'\n', v_fonte, v_ref), true)
       OR NOT ml.datas_do_texto(p_texto) <@ ml.datas_do_texto(v_fonte)
       OR NOT ml.dias_do_texto(p_texto) <@ (ml.dias_do_texto(v_fonte)
            || ARRAY(SELECT split_part(d, '/', 1) FROM unnest(ml.datas_do_texto(v_fonte)) d))
       OR NOT ml.semana_do_texto(p_texto) <@ ml.semana_do_texto(v_fonte, false) THEN
      v_prob := v_prob || 'data_fora_do_dado'::text;
    END IF;
  END IF;

  IF cardinality(v_prob) = 0 THEN RETURN jsonb_build_object('ok', true); END IF;
  RETURN jsonb_build_object('ok', false, 'problemas', to_jsonb(v_prob));
END
$fn$;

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
  IF p_texto ~ '\{\{|\}\}' OR ml.diz_que_falta(p_texto) THEN v_prob := v_prob || 'marcador'::text; END IF;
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

-- ---------- 4. A versão sem um obrigatório não entra ----------
CREATE OR REPLACE FUNCTION ml.api_publicar_conhecimento(p_chave_hash text, p_corpo jsonb, p_tamanho integer)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_marca text; v_arq text; v_respostas text; v_assuntos text[]; v_ids text[]; v_marc text; v_campo text; v_erro jsonb;
BEGIN
  v_marca := ml.api_chave(p_chave_hash, 'conhecimento');
  IF v_marca IS NULL THEN RETURN ml.api_resposta(401, '{"erro": "chave"}'); END IF;
  IF COALESCE(p_tamanho, 0) > 524288 THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "tamanho"}'); END IF;
  IF jsonb_typeof(p_corpo) IS DISTINCT FROM 'object' THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "corpo"}'); END IF;
  SELECT k INTO v_campo FROM jsonb_object_keys(p_corpo) k WHERE k NOT IN ('versao_modelo', 'commit', 'arquivo', 'precos', 'textos', 'fatos')
  ORDER BY k = 'marca' DESC, k LIMIT 1;
  IF v_campo IS NOT NULL THEN RETURN ml.api_resposta(400, jsonb_build_object('erro', 'campo', 'campo', left(v_campo, 40))); END IF;
  IF p_corpo->'versao_modelo' IS DISTINCT FROM '1'::jsonb THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "versao_modelo"}'); END IF;
  IF COALESCE(p_corpo->>'commit', '') !~ '^[0-9a-f]{7,40}$' THEN RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "commit"}'); END IF;
  v_arq := p_corpo->>'arquivo';
  IF jsonb_typeof(p_corpo->'arquivo') IS DISTINCT FROM 'string' OR btrim(v_arq) = '' OR length(v_arq) > 524288 THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "arquivo"}');
  END IF;
  IF jsonb_typeof(p_corpo->'precos') IS DISTINCT FROM 'object'
     OR EXISTS (SELECT 1 FROM jsonb_each(p_corpo->'precos') x WHERE x.key !~ '^[a-z_]{1,30}(\.[a-z_]{1,30})?$' OR jsonb_typeof(x.value) <> 'number') THEN
    RETURN ml.api_resposta(400, '{"erro": "campo", "campo": "precos"}');
  END IF;
  -- Cada título de seção ("## ") uma vez só: um título repetido esconderia o texto depois dele das conferências.
  IF EXISTS (SELECT 1 FROM regexp_matches(E'\n' || v_arq, '\n(## [^\n]+)', 'g') m GROUP BY btrim(lower(m[1])) HAVING count(*) > 1) THEN
    RETURN ml.api_resposta(400, '{"erro": "arquivo", "motivo": "secao_repetida"}');
  END IF;
  -- Preço só por marcador (seção 9 do plano): nenhum R$, nenhum desconto nem "condição especial" no texto, fora a
  -- seção "O que ela nunca diz", que lista justamente o que ela não diz.
  IF (split_part(E'\n' || v_arq, E'\n## O que ela nunca diz', 1)
      || COALESCE(substr(split_part(E'\n' || v_arq, E'\n## O que ela nunca diz', 2),
                         NULLIF(strpos(split_part(E'\n' || v_arq, E'\n## O que ela nunca diz', 2), E'\n## '), 0)), ''))
     ~* 'R\$|desconto|condi[cç][aã]o especial|s[oó] pra voc[eê]|s[oó] para voc[eê]' THEN
    RETURN ml.api_resposta(400, '{"erro": "arquivo", "motivo": "preco_ou_desconto_no_texto"}');
  END IF;
  SELECT m[1] INTO v_marc FROM regexp_matches(v_arq, '\{\{preco:([^}]*)\}\}', 'g') m
  WHERE NOT (p_corpo->'precos') ? m[1] LIMIT 1;
  IF v_marc IS NOT NULL THEN
    RETURN ml.api_resposta(400, jsonb_build_object('erro', 'arquivo', 'motivo', 'marcador_sem_preco', 'marcador', left(v_marc, 40)));
  END IF;
  -- Um assunto por resposta e um id por resposta, na seção "As respostas".
  -- A seção vai do "## As respostas" até o próximo "## " (sem expressão gulosa, que pegaria as seções seguintes).
  IF strpos(E'\n' || v_arq, E'\n## As respostas') = 0 THEN v_respostas := NULL;
  ELSE v_respostas := split_part(split_part(E'\n' || v_arq, E'\n## As respostas', 2), E'\n## ', 1);
  END IF;
  IF v_respostas IS NULL THEN RETURN ml.api_resposta(400, '{"erro": "arquivo", "motivo": "sem_respostas"}'); END IF;
  v_assuntos := ARRAY(SELECT lower(btrim(m[1])) FROM regexp_matches(v_respostas, '(?:^|\n)### ([^\n]+)', 'g') m);
  v_ids := ARRAY(SELECT m[1] FROM regexp_matches(v_respostas, '(?:^|\n)- id: (R-[0-9]{3,4})\s*(?=\n|$)', 'g') m);
  IF cardinality(v_assuntos) <> (SELECT count(DISTINCT x) FROM unnest(v_assuntos) x) THEN
    RETURN ml.api_resposta(400, '{"erro": "arquivo", "motivo": "assunto_repetido"}');
  END IF;
  IF cardinality(v_ids) <> cardinality(v_assuntos) OR cardinality(v_ids) <> (SELECT count(DISTINCT x) FROM unnest(v_ids) x) THEN
    RETURN ml.api_resposta(400, '{"erro": "arquivo", "motivo": "id_faltando_ou_repetido"}');
  END IF;
  -- Os textos aprovados e os fatos do negócio (DEC-577): o que não passa recusa a publicação inteira, e a versão de antes segue valendo.
  v_erro := ml.erro_nos_textos(p_corpo->'textos', p_corpo->'precos');
  IF v_erro IS NOT NULL THEN RETURN ml.api_resposta(400, v_erro); END IF;
  -- Os momentos que ela já lê daqui (DEC-579): a versão sem um deles não entra, para nenhum texto sumir.
  SELECT m INTO v_marc FROM unnest(ml.momentos_da_marca(v_marca)) m
  WHERE NOT EXISTS (SELECT 1 FROM jsonb_array_elements(COALESCE(p_corpo->'textos', '[]')) x WHERE x->>'momento' = m) ORDER BY m LIMIT 1;
  IF v_marc IS NOT NULL THEN RETURN ml.api_resposta(400, jsonb_build_object('erro', 'textos', 'motivo', 'faltando', 'momento', v_marc)); END IF;
  v_erro := ml.erro_nos_fatos(p_corpo->'fatos', p_corpo->'precos');
  IF v_erro IS NOT NULL THEN RETURN ml.api_resposta(400, v_erro); END IF;
  -- Os fatos que ela já lê daqui (DEC-631): a versão sem um deles não entra, para nenhum fato sumir.
  SELECT f INTO v_marc FROM unnest(ml.fatos_obrigatorios(v_marca)) f WHERE NOT COALESCE(p_corpo->'fatos', '{}') ? f ORDER BY f LIMIT 1;
  IF v_marc IS NOT NULL THEN RETURN ml.api_resposta(400, jsonb_build_object('erro', 'fatos', 'motivo', 'faltando', 'chave', v_marc)); END IF;
  -- A marca inteira de uma vez; a anterior fica (sem valer) para o "desfaz".
  UPDATE ml.conhecimento SET atual = false WHERE marca = v_marca AND atual;
  INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas, textos, fatos)
  VALUES (v_marca, p_corpo->>'commit', v_arq, p_corpo->'precos', cardinality(v_assuntos), p_corpo->'textos', p_corpo->'fatos');
  -- Ficam as 5 últimas versões de cada marca.
  DELETE FROM ml.conhecimento c WHERE c.marca = v_marca AND c.id NOT IN (
    SELECT x.id FROM ml.conhecimento x WHERE x.marca = v_marca ORDER BY x.id DESC LIMIT 5);
  RETURN ml.api_resposta(200, jsonb_build_object('publicado', true, 'respostas', cardinality(v_assuntos))
    || CASE WHEN p_corpo ? 'textos' THEN jsonb_build_object('textos', jsonb_array_length(p_corpo->'textos')) ELSE '{}' END
    || CASE WHEN p_corpo ? 'fatos' THEN jsonb_build_object('fatos', (SELECT count(*) FROM jsonb_object_keys(p_corpo->'fatos'))) ELSE '{}' END);
END
$fn$;
COMMENT ON FUNCTION ml.api_publicar_conhecimento(text, jsonb, integer) IS 'A porta do conhecimento (o 91; DEC-256): confere o arquivo, os preços, os textos aprovados e os fatos (DEC-577), recusa a versão sem um texto (DEC-579) ou um fato (DEC-631) que ela usa e troca a versão da marca inteira de uma vez.';

-- ---------- 5. As duas marcas já publicaram tudo ----------
DO $do$
DECLARE v_marca text; v_faltam text[]; v_tudo text := '';
BEGIN
  -- O banco de teste nasce sem publicação e sem ninguém. O de verdade, com contatos, tem de ter as duas.
  IF NOT EXISTS (SELECT 1 FROM ml.conhecimento WHERE atual) AND NOT EXISTS (SELECT 1 FROM ml.contatos) THEN
    RAISE NOTICE 'sem nenhuma publicação: nada a conferir'; RETURN;
  END IF;
  FOREACH v_marca IN ARRAY ARRAY['rxsync', 'avx'] LOOP
    v_faltam := ARRAY(SELECT f FROM unnest(ml.fatos_obrigatorios(v_marca)) f WHERE ml.fato_publicado(v_marca, f) IS NULL)
             || ARRAY(SELECT 'texto ' || m FROM unnest(ml.momentos_da_marca(v_marca)) m WHERE ml.texto_publicado(v_marca, m) IS NULL);
    IF cardinality(v_faltam) > 0 THEN v_tudo := v_tudo || format(' %s: %s.', v_marca, array_to_string(v_faltam, ', ')); END IF;
  END LOOP;
  IF v_tudo <> '' THEN RAISE EXCEPTION 'falta na publicação que vale:% Nada mudou. Publique o conhecimento da marca e aplique de novo.', v_tudo; END IF;
END
$do$;
