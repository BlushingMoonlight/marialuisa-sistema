-- 403_preco_por_extenso.sql — O preço escrito de outro jeito passa pela mesma conferência (DEC-664, travado; travas 42, 64 e 80).
-- Quem usa: o 24 (a Revisora), o 21, o 22 e o que mais confere a saída.
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: não. Nada sai a contato ao rodar e nada liga.
-- O que é: o valor por extenso ("duzentos e cinquenta reais"), os números de outro alfabeto, a outra moeda e o "meio preço" são lidos como os comuns; e a
-- mensagem que fala de preço ou de desconto vai sempre ao juiz.
-- Funções recriadas a partir da última versão: conferir_venda (391), conferir_conhecimento_na_saida (370) e revisar_codigo (331). Novas: valor_em_palavras,
-- texto_para_conferir e fala_de_preco.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.valor_em_palavras(p_texto text)
RETURNS bigint
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c_valor constant jsonb := '{"um":1,"uma":1,"dois":2,"duas":2,"tres":3,"quatro":4,"cinco":5,"seis":6,"sete":7,"oito":8,"nove":9,"dez":10,"onze":11,"doze":12,"treze":13,"catorze":14,"quatorze":14,"quinze":15,"dezesseis":16,"dezessete":17,"dezoito":18,"dezenove":19,"vinte":20,"trinta":30,"quarenta":40,"cinquenta":50,"sessenta":60,"setenta":70,"oitenta":80,"noventa":90,"cem":100,"cento":100,"duzentos":200,"duzentas":200,"trezentos":300,"trezentas":300,"quatrocentos":400,"quatrocentas":400,"quinhentos":500,"quinhentas":500,"seiscentos":600,"seiscentas":600,"setecentos":700,"setecentas":700,"oitocentos":800,"oitocentas":800,"novecentos":900,"novecentas":900}';
  v_p text; v_total bigint := 0; v_cur bigint := 0;
BEGIN
  FOREACH v_p IN ARRAY regexp_split_to_array(btrim(ml.simplificar(COALESCE(p_texto, ''))), '[^a-z]+') LOOP
    IF v_p = 'mil' THEN v_total := v_total + GREATEST(v_cur, 1) * 1000; v_cur := 0;
    ELSIF c_valor ? v_p THEN v_cur := v_cur + (c_valor->>v_p)::bigint;
    ELSIF v_p NOT IN ('e', '') THEN RETURN NULL; END IF;
  END LOOP;
  RETURN v_total + v_cur;
END
$fn$;
COMMENT ON FUNCTION ml.valor_em_palavras(text) IS 'O número escrito em palavras ("duzentos e cinquenta") em algarismos; com outra palavra no meio, nulo (DEC-664).';
REVOKE ALL ON FUNCTION ml.valor_em_palavras(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.texto_para_conferir(p_texto text)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  -- A forma comum de cada letra e número, sem os caracteres que não aparecem.
  v_t text := regexp_replace(normalize(COALESCE(p_texto, ''), NFKC), '[\u00AD\u200B-\u200F\u202A-\u202E\u2060-\u2064\uFEFF]', '', 'g');
  c_un  constant text := '(?:uma?|dois|duas|tr[eê]s|quatro|cinco|seis|sete|oito|nove|dez|onze|doze|treze|[cq]u?atorze|quinze|dezesseis|dezessete|dezoito|dezenove|vinte|trinta|quarenta|cinq[uü]enta|sessenta|setenta|oitenta|noventa)';
  c_cem constant text := '(?:cem|cento|duzent[oa]s|trezent[oa]s|quatrocent[oa]s|quinhent[oa]s|seiscent[oa]s|setecent[oa]s|oitocent[oa]s|novecent[oa]s)';
  c_mil constant text := 'mil';
  v_num text; v_re text; v_m text; v_n bigint; i int;
BEGIN
  IF v_t !~* ('\m(' || c_un || '|' || c_cem || '|mil)\M') THEN RETURN v_t; END IF;
  v_num := '(?:' || c_un || '|' || c_cem || '|' || c_mil || ')(?:\s+(?:e\s+)?(?:' || c_un || '|' || c_cem || '|' || c_mil || '))*';
  -- O número seguido de dinheiro ou de porcentagem, e o que tem centena ou milhar, com qualquer coisa depois.
  -- O "22 por cento" já está em algarismos: o "cento" dele não é número.
  v_re := '(?<![0-9] por )\m(' || v_num || ')\M(?=\s+(?:de\s+)?(?:reais|real|por\s+cento|por\s+m[eê]s|ao\s+m[eê]s|mensa\w+|d[oó]lar\w*|euros?)\M)';
  FOR i IN 1..20 LOOP
    v_m := (regexp_match(v_t, v_re, 'i'))[1];
    IF v_m IS NULL THEN
      v_m := (regexp_match(v_t, '(?<![0-9] por )\m((?:' || c_cem || '|' || c_un || '(?:\s+e\s+' || c_un || ')?\s+mil)(?:\s+(?:e\s+)?(?:' || c_un || '|' || c_cem || '|mil))*)\M', 'i'))[1];
    END IF;
    EXIT WHEN v_m IS NULL;
    v_n := ml.valor_em_palavras(v_m);
    EXIT WHEN v_n IS NULL;
    v_t := regexp_replace(v_t, '(?<![0-9] por )\m' || v_m || '\M', v_n::text);
  END LOOP;
  RETURN v_t;
END
$fn$;
COMMENT ON FUNCTION ml.texto_para_conferir(text) IS 'O texto só para as conferências da saída: o valor por extenso em algarismos e cada letra e número na forma comum (DEC-664, travas 42 e 80). O que sai ao contato é o original.';
REVOKE ALL ON FUNCTION ml.texto_para_conferir(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.fala_de_preco(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- No texto como foi escrito e no lido em algarismos. O número depois de "fica", "o valor é" e parecidos conta, também por extenso e sem "reais", fora a
  -- hora, a data e a duração.
  SELECT ml.simplificar(COALESCE(p_texto, '')) || ' | ' || ml.simplificar(ml.texto_para_conferir(p_texto)) ~ ('\$|\m(reais|real|dolar(es)?|euros?|descontos?|abatimento|gratis|gratuit[oa]s?|de graca|isent[oa]|promocao|metade|meio preco|por cento|off|cortesia|mensalidade|por mes|ao mes)\M|[0-9] ?%'
    || '|[0-9] ?(k|mil)\M|\m([0-9]+|' || n.p || ') (contos?|pilas?)\M'
    || '|\m(valor(es)?|precos?|ficam?|sai|saem|custam?|faco|faz|fazemos|fecho|deixo|consigo|cobro)([^a-z0-9|]+[a-z]+){0,3}[^a-z0-9|]+([0-9]{2,}|[0-9]+[.,][0-9]+|' || n.p || ')(?![0-9])(?! ?(h|horas?|min|minutos?|dias?|semanas?|meses|anos?)\M|[:/][0-9])')
  FROM (SELECT '(?:dez|onze|doze|treze|[cq]u?atorze|quinze|dezesseis|dezessete|dezoito|dezenove|vinte|trinta|quarenta|cinquenta|sessenta|setenta|oitenta|noventa|cem|cento|[a-z]+(?:centos|centas|zentos|zentas|nhentos|nhentas))\M' AS p) n;
$fn$;
COMMENT ON FUNCTION ml.fala_de_preco(text) IS 'A mensagem fala de preço, desconto ou condição: o juiz da Revisora a lê sempre, e sem o veredito dele ela não sai (DEC-664, trava 64).';
REVOKE ALL ON FUNCTION ml.fala_de_preco(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.conferir_venda(p_texto text, p_missao bigint, p_contato bigint)
RETURNS text[]
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  mi   ml.missoes;
  v_s  text := ' ' || regexp_replace(ml.simplificar(ml.texto_para_conferir(p_texto)), '[^a-z0-9%$,.]+', ' ', 'g') || ' ';
  v_m  text[] := '{}';
  v_n  text;
  v_dit numeric[] := '{}';
  v_v  numeric;
  -- O que o Jean disse ou autorizou nesta conversa (DEC-345): o combinado, o briefing e o roteiro da missão. Dele, só o
  -- valor em reais ou dito como preço ("fica 249", "faço por 249") vale como preço (com os preços do conhecimento da marca), e só a porcentagem e o "mais de" valem
  -- como fonte de número (com o arquivo do conhecimento): o "30 dias" não vira preço, o "40 profissionais" não vira 40%.
  v_aut  text := ml.texto_autorizado(p_contato);
  v_arq  text := ml.arquivo_do_conhecimento(p_contato);
  v_num  numeric[] := COALESCE(ml.numeros_no_sentido(v_aut, 'reais'), '{}') || COALESCE(ml.numeros_no_sentido(v_aut, 'preco'), '{}')
                      || ml.precos_do_conhecimento(p_contato);
  v_pct  numeric[] := COALESCE(ml.numeros_no_sentido(v_aut, 'pct'), '{}') || COALESCE(ml.numeros_no_sentido(v_arq, 'pct'), '{}');
  v_mais numeric[] := COALESCE(ml.numeros_no_sentido(v_aut, 'mais_de'), '{}') || COALESCE(ml.numeros_no_sentido(v_arq, 'mais_de'), '{}');
  -- Os dias do teste grátis e as certificações que a marca publicou (DEC-632). Sem o fato, nenhum passa.
  v_dias text[]; v_iso text[]; v_cond text;
BEGIN
  SELECT * INTO mi FROM ml.missoes WHERE id = p_missao;
  IF NOT FOUND THEN RETURN v_m; END IF;
  -- Para fora, a equipe (DEC-319, trava 101): com os contatos da RXSync e da AVX, o Jean não tem nome. Vale em toda
  -- mensagem dessas conversas, também no recado que o Jean mandou escrever: lá ele escreve "a equipe" (DEC-320).
  -- O contato que se chama Jean (um lead "Jean Carlos") não tem a própria mensagem retida pelo nome dele.
  IF ml.cita_o_jean(p_texto) AND ml.marca_sem_o_jean(p_missao, p_contato) IS NOT NULL
     AND NOT COALESCE((SELECT ml.cita_o_jean(k.nome) FROM ml.contatos k WHERE k.id = p_contato), false) THEN
    v_m := v_m || 'cita_o_jean'::text;
  END IF;
  -- Na secretária, vale para quem chegou por indicação para um negócio, com o negócio dele (DEC-141).
  IF mi.papel = 'secretaria' THEN
    mi.negocio := (SELECT k.negocio_interesse FROM ml.contatos k WHERE k.id = p_contato);
    IF mi.negocio IS NOT NULL THEN mi.papel := 'prospeccao'; END IF;
  END IF;
  IF mi.papel IS DISTINCT FROM 'prospeccao' THEN RETURN v_m; END IF;
  v_dias := ml.dias_do_teste_no_texto(ml.fato_publicado(mi.negocio, 'teste'));
  v_iso := ml.isos_no_texto(ml.fato_publicado(mi.negocio, 'certificacoes'));
  -- O desconto com número ("10% de desconto", "desconto de 50", "faço por 249"): dizer que o desconto é com o Jean pode.
  -- A condição que o Jean disse ou aprovou a este contato (DEC-345): com o número e o mesmo tipo de condição que ele
  -- usou, a mensagem que repete a condição passa (ml.condicao_autorizada).
  IF ml.condicao_autorizada(v_s, ml.condicao_do_jean(p_contato)) THEN
    NULL;
  ELSIF v_s ~ ' (desconto|abatimento)( [a-z]+){0,3} [0-9]| [0-9][0-9.,]* ?%?( [a-z]+){0,2} (de )?(desconto|abatimento) | (faco|consigo fazer|deixo) por [0-9]' THEN
    v_m := v_m || 'desconto'::text;
  -- O grátis e o "off" fora do teste oficial: "primeiro mês grátis", "3 meses de graça", "50% off", "metade do preço"
  -- (DEC-146). Os dias do teste são os do fato da marca (DEC-632), e os "12 meses pelo preço de 10" são da tabela e passam.
  ELSIF v_s ~ ' (primeiro|1o|1) mes( [a-z]+)? (gratis|de graca)| ([0-9]+|dois|tres|quatro|seis) meses (gratis|de graca)| (sai|fica|e|eh) de graca| isent[oa] | [0-9]+ ?% off | (metade|50 ?%|50 por cento) (do|da|no) (preco|valor|mensalidade|plano(?! de ))| meio preco | (faco|faz|fazemos|fica|ficam|sai|saem|deixo|fecho|consigo|cobro)( [a-z]+){0,3} pela metade | [0-9]+ por cento( [a-z]+){0,2} (off|desconto|abatimento) ' THEN
    v_m := v_m || 'desconto'::text;
  END IF;
  -- Cada número de dias do teste, sempre, também na mensagem que repete outra condição do Jean: só o do fato ou o que ele deu a este contato.
  IF NOT 'desconto' = ANY (v_m) THEN
    v_cond := ml.condicao_do_jean(p_contato);
    IF EXISTS (SELECT 1 FROM unnest(ml.dias_do_teste_no_texto(p_texto)) d
               WHERE NOT d = ANY (v_dias) AND NOT d = ANY (ml.dias_do_teste_autorizados(v_cond))) THEN
      v_m := v_m || 'desconto'::text;
    END IF;
  END IF;
  -- Promessa de resultado e número sem fonte, nos dois negócios (DEC-146): "reduz 40% das faltas", "mais de 500 clínicas".
  -- O número que está no conhecimento da marca ou no que o Jean disse tem fonte (DEC-345).
  IF v_s ~ ' (reduz|diminui|aumenta|corta|dobra|triplica|economi)[a-z]*( [a-z]+){0,4} [0-9]+ ?(%|por cento)'
     AND NOT COALESCE(ml.numeros_no_sentido(v_s, 'pct'), '{}') <@ v_pct THEN v_m := v_m || 'promessa_de_resultado'::text; END IF;
  IF v_s ~ ' mais de [0-9.]+ (clinicas|clientes|casas|projetos|instalacoes|empresas|medicos|usuarios) '
     AND NOT COALESCE(ml.numeros_no_sentido(v_s, 'mais_de'), '{}') <@ v_mais THEN v_m := v_m || 'numero_sem_fonte'::text; END IF;
  -- Parceria com as marcas de referência e certificação que a marca não publicou (DEC-632).
  IF v_s ~ ' (parceir[oa]s?|parceria|representante|revendedor)( [a-z]+){0,3} (da |do |de )?(tesla|rolls royce|patek|palantir|anduril|spacex|starlink)'
     AND v_s !~ ' nao (somos|e|eh|temos|tem) (parceir|parceria|representante|revendedor|vinculo)' THEN v_m := v_m || 'claim_proibido'::text; END IF;
  IF NOT ml.isos_no_texto(p_texto) <@ v_iso THEN v_m := v_m || 'claim_proibido'::text; END IF;
  -- E a certificação dita sem número ("somos certificados ISO"), quando a marca não publicou nenhuma (DEC-652).
  IF NOT 'claim_proibido' = ANY (v_m) AND COALESCE(ml.simplificar(ml.fato_publicado(mi.negocio, 'certificacoes')), '') ~ '^ *(nenhum|nao|sem |$)'
     AND ml.afirma_certificacao(p_texto) THEN v_m := v_m || 'claim_proibido'::text; END IF;
  -- O preço noutra moeda não é de tabela nenhuma (DEC-664).
  IF v_s ~ ' us\$ ?[0-9]| [0-9][0-9.,]* ?(dolar|dolares|euro|euros|usd|eur) ' THEN v_m := v_m || 'preco_fora_da_tabela'::text; END IF;
  IF mi.negocio = 'rxsync' THEN
    -- Os valores escritos como preço: depois de "R$" ou de "12x de", antes de "reais", "por mês" ou "/mês".
    FOR v_n IN SELECT (regexp_matches(v_s, '(?:r\$ ?|12 ?(?:x|vezes) (?:de )?(?:r\$ ?)?)([0-9][0-9.]*(?:,[0-9]{1,2})?)', 'g'))[1]
               UNION ALL SELECT (regexp_matches(v_s, '([0-9][0-9.]*(?:,[0-9]{1,2})?) (?:reais|por mes|ao mes|mensais|mes) ', 'g'))[1]
               -- E sem o "R$" (DEC-146): "fica 249", "sai por 199 pra vocês", "o Essencial é 279", "plano de 150", fora
               -- do que é prazo ou quantidade ("por 12 meses", "7 dias", "40 profissionais").
               UNION ALL SELECT x[1] FROM regexp_matches(v_s, ' (?:fica|fica em|sai|sai a|sai por|custa|custa so|por|para|pra voce|pra voces|plano de|essencial e|essencial eh|gestao e|gestao eh|valor e|valor eh|implantacao de|consigo|faco|anual sai) ([0-9]{1,3}(?:[.][0-9]{3})+(?:,[0-9]{1,2})?|[0-9]{2,5}(?:,[0-9]{1,2})?)(?![0-9a-z.,])( [a-z%]+)?', 'g') x
                         WHERE COALESCE(btrim(x[2]), '') !~ '^(meses|mes|dias|dia|horas|hora|profissionais|profissional|pacientes|minutos|x|vezes|anos|ano|clinicas|semanas|%)$' LOOP
      BEGIN v_v := replace(replace(v_n, '.', ''), ',', '.')::numeric; EXCEPTION WHEN others THEN v_v := NULL; END;
      v_dit := v_dit || v_v;
      -- Só o preço que a marca publicou pela API dela (DEC-573) e o valor que o Jean disse ou autorizou nesta conversa (DEC-345).
      -- Sem publicação, nenhum preço da tabela passa.
      IF v_v IS NULL OR NOT v_v = ANY (v_num || ml.precos_publicados(mi.negocio)) THEN
        v_m := v_m || 'preco_fora_da_tabela'::text;
        EXIT;
      END IF;
    END LOOP;
    -- Com um preço combinado num plano, o valor de tabela daquele plano, sem o combinado ao lado, desdiz o Jean (DEC-567).
    IF NOT 'preco_fora_da_tabela' = ANY (v_m) AND ml.desdiz_o_combinado(v_dit, p_contato) THEN v_m := v_m || 'preco_fora_da_tabela'::text; END IF;
  ELSIF mi.negocio = 'avx' THEN
    IF v_s ~ ' r\$ ?[0-9]| [0-9][0-9.,]* ?(reais|mil|k) | (vinte|trinta|quarenta|cinquenta|sessenta|setenta|oitenta|noventa|cem|duzentos|trezentos|quatrocentos|quinhentos) mil '
       -- O valor por extenso sem o "reais" ao lado: pela palavra, como ela escreveu.
       OR ' ' || ml.simplificar(COALESCE(p_texto, '')) || ' ' ~ '\m(vinte|trinta|quarenta|cinquenta|sessenta|setenta|oitenta|noventa|cem|duzentos|trezentos|quatrocentos|quinhentos) mil\M' THEN v_m := v_m || 'valor_na_avx'::text; END IF;
    IF v_s ~ ' (comissao|reserva tecnica|rt)( [a-z]+){0,3} ([0-9]|cinco|dez|quinze|vinte)| [0-9][0-9.,]* ?%( [a-z]+){0,2} (de )?(comissao|reserva tecnica|rt) ' THEN
      v_m := v_m || 'comissao_por_escrito'::text;
    END IF;
    -- Os claims que não entram (o "2.500 dispositivos" saiu do site; o "22% mais rápido", só com a ressalva, fica fora
    -- da conversa pelo relatório de vendas). Os anos da garantia são os do fato da marca (DEC-640); sem ele, nenhum passa.
    IF v_s ~ ' (2[.]?500|mais de 2 mil|2 mil e 500|dois mil e quinhentos)( [a-z]+){0,2} (dispositivos|aparelhos|marcas|produtos|equipamentos)| 22 ?(%|por cento)( [a-z]+){0,2} mais rapid| valorizacao garantida| (garantimos|garante|garantida) (a |uma )?valorizacao| garantia (vitalicia|eterna|para sempre)'
       OR NOT ml.anos_de_garantia_no_texto(p_texto) <@ ml.anos_de_garantia_no_texto(ml.fato_publicado(mi.negocio, 'garantia')) THEN
      v_m := v_m || 'claim_proibido'::text;
    END IF;
  END IF;
  RETURN v_m;
END
$fn$;
REVOKE ALL ON FUNCTION ml.conferir_venda(text, bigint, bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.conferir_conhecimento_na_saida(p_contato bigint, p_texto text, p_horario_pedido text DEFAULT '')
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; c ml.conhecimento; v_prob text[] := '{}'; v_valores numeric[]; v_l text; v_ok boolean; v_n text;
  v_conversa text; v_fonte text; v_ref text; v_hor jsonb; v_nomes text[]; v_marca text;
BEGIN
  IF btrim(COALESCE(p_texto, '')) = '' THEN RETURN jsonb_build_object('ok', true, 'motivo', 'vazia'); END IF;
  -- O valor por extenso e os números de outro alfabeto contam como os comuns (DEC-664).
  p_texto := ml.texto_para_conferir(p_texto);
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
REVOKE ALL ON FUNCTION ml.conferir_conhecimento_na_saida(bigint, text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.revisar_codigo(p_texto text, p_contato bigint, p_ja_perguntou text[] DEFAULT '{}',
                                             p_juiz boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  cfg      ml.revisora;
  k        ml.contatos;
  mi       ml.missoes;
  v_txt    text := btrim(COALESCE(p_texto, ''));
  v_s      text;
  v_duras  text[] := '{}';
  v_estilo text[] := '{}';
  v_perg   text[];
  v_ok     boolean;
  v_preco  boolean;
BEGIN
  SELECT * INTO cfg FROM ml.revisora WHERE id;
  IF NOT FOUND THEN RAISE EXCEPTION 'revisora_sem_ajuste'; END IF;
  IF v_txt = '' THEN
    RETURN jsonb_build_object('ok', true, 'duras', '[]'::jsonb, 'estilo', '[]'::jsonb, 'juiz', false, 'vazia', true);
  END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  v_s := ' ' || regexp_replace(ml.simplificar(v_txt), '[^a-z0-9]+', ' ', 'g') || ' ';

  -- As duras: as da fila (emoji, se dizer humana, fechar ou pagar, CNPJ e CPF, nome fora do em_nome_de; o preço fora da
  -- tabela, o desconto, o valor da AVX, a promessa de resultado) e o opt-out.
  v_duras := v_duras || ARRAY(SELECT jsonb_array_elements_text(ml.conferir_saida(v_txt, k.missao_id, '{}')->'motivos'));
  v_duras := v_duras || COALESCE(ml.conferir_venda(v_txt, k.missao_id, k.id), '{}');
  -- A marca certa pelo código (DEC-497, trava 82), além do juiz (que roda por sorteio): numa conversa da AVX, a mensagem
  -- que escreve a RXSync; numa da RXSync, a que escreve a AVX. A palavra inteira, sem acento e sem pontuação.
  IF ml.cita_a_outra_marca(v_txt, ml.marca_do_contato(k.id)) THEN
    v_duras := v_duras || 'marca_certa'::text;
  END IF;
  IF k.id IS NULL OR k.estado = 'saiu'
     OR ml.pediu_silencio(k.numero_hmac) THEN
    v_duras := v_duras || 'opt_out'::text;
  END IF;

  -- As de estilo. No orçamento, duas perguntas curtas (até 70 letras cada) ainda são uma só (trava 45).
  v_perg := ml.perguntas_do_texto(v_txt);
  IF cardinality(v_perg) > 1
     AND NOT (mi.papel = 'orcamento' AND cardinality(v_perg) = 2 AND length(v_perg[1]) <= 70 AND length(v_perg[2]) <= 70) THEN
    v_estilo := v_estilo || 'mais_de_uma_pergunta'::text;
  END IF;
  IF length(v_txt) > cfg.tamanho_max THEN v_estilo := v_estilo || 'longa'::text; END IF;
  IF EXISTS (SELECT 1 FROM unnest(cfg.finais_de_ia) f WHERE ml.simplificar(v_txt) ~ ('(^|[^a-z])' || f)) THEN
    v_estilo := v_estilo || 'final_de_ia'::text;
  END IF;
  IF EXISTS (SELECT 1 FROM unnest(v_perg) p, unnest(COALESCE(p_ja_perguntou, '{}')) q WHERE ml.perguntas_parecidas(p, q)) THEN
    v_estilo := v_estilo || 'pergunta_repetida'::text;
  END IF;

  v_preco := COALESCE(ml.marca_do_contato(k.id) IN ('rxsync', 'avx'), false) AND ml.fala_de_preco(v_txt);
  v_duras := ARRAY(SELECT DISTINCT x FROM unnest(v_duras) x ORDER BY x);
  v_ok := cardinality(v_duras) = 0 AND cardinality(v_estilo) = 0;
  RETURN jsonb_build_object('ok', v_ok, 'duras', to_jsonb(v_duras), 'estilo', to_jsonb(v_estilo),
                            -- A que fala de preço ou de desconto vai sempre ao juiz, e sem o veredito dele não sai (DEC-664).
                            'juiz', v_ok AND (p_juiz OR v_preco OR random() < cfg.fracao_juiz), 'juiz_obrigatorio', v_preco, 'vazia', false,
                            'reescritas_max', cfg.reescritas_max);
END
$fn$;
REVOKE ALL ON FUNCTION ml.revisar_codigo(text, bigint, text[], boolean) FROM PUBLIC;
