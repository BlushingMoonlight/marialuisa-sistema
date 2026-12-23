-- 318_preco_so_o_publicado.sql — O preço de tabela é só o que a marca publicou pela API dela (DEC-573, trava 42).
-- O que é: os 9 valores da RXSync que estavam escritos na conferência, e os 2 de reserva na resposta pronta, saem. Vale o ml.conhecimento
--   (a publicação da RXSync no 91), com o total do anual parcelado calculado. Sem publicação, a mensagem com preço fica retida e o
--   Jean é chamado. O manual do negócio leva o marcador {{preco:...}}, trocado na leitura.
-- Quem usa: o 21, o 22 e o 24 (a ml.conferir_venda, a ml.fatos_da_marca e a ml.ler_manual) e o gatilho do preço aprovado.
-- Pode rodar de novo: sim. Apaga dado: não.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- Os preços que a marca publicou, com o total das 12 parcelas do anual; vazio sem publicação.
CREATE OR REPLACE FUNCTION ml.precos_publicados(p_marca text)
RETURNS numeric[]
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(array_agg(DISTINCT v.valor ORDER BY v.valor), '{}')
  FROM ml.conhecimento c, jsonb_each(c.precos) x,
       LATERAL (SELECT (x.value #>> '{}')::numeric AS valor UNION ALL SELECT (x.value #>> '{}')::numeric * 12 WHERE x.key LIKE '%.parcelado') v
  WHERE c.marca = p_marca AND c.atual AND jsonb_typeof(x.value) = 'number' AND v.valor > 0;
$fn$;
COMMENT ON FUNCTION ml.precos_publicados(text) IS 'A tabela de preços que a marca publicou pela API dela, a única fonte do preço de tabela; vazia sem publicação (DEC-573, trava 42).';
REVOKE ALL ON FUNCTION ml.precos_publicados(text) FROM PUBLIC;

-- Recriada (a última era a do sql/133): a mesma tabela, pela marca do contato.
CREATE OR REPLACE FUNCTION ml.precos_do_conhecimento(p_contato bigint)
RETURNS numeric[]
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.precos_publicados(ml.marca_do_contato(p_contato));
$fn$;

-- O texto não cita preço, ou só cita o que a marca publica hoje.
CREATE OR REPLACE FUNCTION ml.precos_em_dia(p_texto text, p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(ml.numeros_no_sentido(p_texto, 'reais'), '{}') <@ ml.precos_do_conhecimento(p_contato);
$fn$;
COMMENT ON FUNCTION ml.precos_em_dia(text, bigint) IS 'Os valores em reais do texto estão todos na tabela publicada da marca do contato (DEC-573).';
REVOKE ALL ON FUNCTION ml.precos_em_dia(text, bigint) FROM PUBLIC;

-- Recriada (a última era a do sql/001): o marcador de preço do manual do negócio vira o preço publicado; sem ele, a equipe.
CREATE OR REPLACE FUNCTION ml.ler_manual(p_papel text)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v text; p record;
BEGIN
  SELECT m.texto INTO v FROM ml.manuais m WHERE m.papel = p_papel;
  IF strpos(COALESCE(v, ''), '{{preco:') = 0 THEN RETURN v; END IF;
  FOR p IN SELECT x.key, x.value FROM ml.conhecimento c, jsonb_each(c.precos) x
           WHERE 'negocio_' || c.marca = p_papel AND c.atual AND jsonb_typeof(x.value) = 'number' LOOP
    v := replace(v, '{{preco:' || p.key || '}}', ml.preco_em_reais((p.value #>> '{}')::numeric));
  END LOOP;
  RETURN regexp_replace(v, '\{\{preco:[^{}]*\}\}', '(sem valor agora, veja com a equipe)', 'g');
END
$fn$;

-- Recriada (a última era a do sql/133).
CREATE OR REPLACE FUNCTION ml.condicao_do_jean(p_contato bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(concat_ws(E'\n',
           (SELECT string_agg(x->>'texto', E'\n') FROM jsonb_array_elements(ml.combinados_com_o_contato(k.id)) x
            WHERE x->>'de' IS DISTINCT FROM 'orientacao'),
           -- A abertura do roteiro que cita um preço que a marca não publica mais não autoriza nada (DEC-573).
           CASE WHEN ml.precos_em_dia(ro.abertura_a, k.id) THEN ro.abertura_a END, CASE WHEN ml.precos_em_dia(ro.abertura_b, k.id) THEN ro.abertura_b END), '')
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id LEFT JOIN ml.roteiros ro ON ro.id = mi.roteiro_id
  WHERE k.id = p_contato;
$fn$;

-- Recriada (a última era a do sql/286).
CREATE OR REPLACE FUNCTION ml.valores_fora_da_tabela(p_texto text, p_contato bigint)
RETURNS numeric[]
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(array_agg(DISTINCT v ORDER BY v), '{}')
  FROM regexp_split_to_table(COALESCE(p_texto, ''), '[.;!?](?:\s|$)|\n|,?\s(?:mas|enquanto)\s|,?\se\s(?=a gente|aqui)|,\s(?=a gente|aqui)') s,
       regexp_split_to_table(s, ',\s') f,
       LATERAL (SELECT ml.simplificar(s) AS sp, ml.simplificar(f) AS fp) x,
       unnest(COALESCE(ml.numeros_no_sentido(f, 'reais'), '{}') || COALESCE(ml.numeros_no_sentido(f, 'preco'), '{}')) v
  WHERE x.fp !~ '\m(nao|nunca|nem|jamais)\M'
    AND x.sp ~ '\m(fica|ficaria|sai|sairia|faco|faz|fazemos|fazer|fecho|fechamos|deixo|deixamos|consigo|conseguimos|cobramos|cobro|fechar (em|por)|dou por|damos por|(valor|preco|total|mensalidade) (final |especial |todo |total |do periodo |pra voces |para voces |com (o )?desconto )?(e|eh|de|fica)|e o valor|especial|r\$ ?[0-9.,]+ ((por|ao|o|no|pelo|pra|para) (mes|periodo|voces|voce|valor)|mensais))\M'
    AND x.sp !~ ('\m(secretari[ao]s?|recepcionistas?|funcionari[oa]s?|atendentes?|concorrentes?|outr[oa]s?( [a-z]+)?|pessoa|clt|mercado|anuncios?|implantes?|procedimentos?|tratamentos?|cirurgias?|exames?|sessao|sessoes|clareamentos?|alugue(l|is)|(?<!sem )multas?|impostos?)( (?!e )[a-z]+){0,4} (faz|fazem|vende|vendem|custa|custam|custaria|ganha|ganham|cobra|cobram|sai|fica|recebe|paga|pagam)\M'
                -- A clínica que cobra, e não a oferta "pra sua clínica fica R$ 250".
                || '|\m(clinicas?|consultorios?|medic[oa]s?)( (?!e )[a-z]+){0,4} (cobra|cobram|recebe|recebem|paga|pagam|ganha|ganham)\M'
                || '|\m(convenios?|salario|economi\w+|perde\w*|perda|prejuizo|fatur\w+|em media|no mercado|(uns|umas|cerca de|mais de|por volta de) (r\$|[0-9])|consulta)')
    AND v > 0 AND NOT v = ANY (ml.precos_do_conhecimento(p_contato));
$fn$;

-- Recriada (a última era a do sql/313).
CREATE OR REPLACE FUNCTION ml.conferir_venda(p_texto text, p_missao bigint, p_contato bigint)
RETURNS text[]
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  mi   ml.missoes;
  v_s  text := ' ' || regexp_replace(ml.simplificar(COALESCE(p_texto, '')), '[^a-z0-9%$,.]+', ' ', 'g') || ' ';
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
  -- O desconto com número ("10% de desconto", "desconto de 50", "faço por 249"): dizer que o desconto é com o Jean pode.
  -- A condição que o Jean disse ou aprovou a este contato (DEC-345): com o número e o mesmo tipo de condição que ele
  -- usou, a mensagem que repete a condição passa (ml.condicao_autorizada).
  IF ml.condicao_autorizada(v_s, ml.condicao_do_jean(p_contato)) THEN
    NULL;
  ELSIF v_s ~ ' (desconto|abatimento)( [a-z]+){0,3} [0-9]| [0-9][0-9.,]* ?%?( [a-z]+){0,2} (de )?(desconto|abatimento) | (faco|consigo fazer|deixo) por [0-9]' THEN
    v_m := v_m || 'desconto'::text;
  -- O grátis e o "off" fora do teste oficial: "primeiro mês grátis", "3 meses de graça", "50% off", "metade do preço"
  -- (DEC-146). O "teste grátis de 7 dias" e os "12 meses pelo preço de 10" são da tabela e passam.
  ELSIF v_s ~ ' (primeiro|1o|1) mes( [a-z]+)? (gratis|de graca)| ([0-9]+|dois|tres|quatro|seis) meses (gratis|de graca)| ([0-689]|[0-9]{2,}) dias (gratis|de graca)| (sai|fica|e|eh) de graca| isent[oa] | [0-9]+ ?% off | metade do (preco|valor) ' THEN
    v_m := v_m || 'desconto'::text;
  END IF;
  -- Promessa de resultado e número sem fonte, nos dois negócios (DEC-146): "reduz 40% das faltas", "mais de 500 clínicas".
  -- O número que está no conhecimento da marca ou no que o Jean disse tem fonte (DEC-345).
  IF v_s ~ ' (reduz|diminui|aumenta|corta|dobra|triplica|economi)[a-z]*( [a-z]+){0,4} [0-9]+ ?(%|por cento)'
     AND NOT COALESCE(ml.numeros_no_sentido(v_s, 'pct'), '{}') <@ v_pct THEN v_m := v_m || 'promessa_de_resultado'::text; END IF;
  IF v_s ~ ' mais de [0-9.]+ (clinicas|clientes|casas|projetos|instalacoes|empresas|medicos|usuarios) '
     AND NOT COALESCE(ml.numeros_no_sentido(v_s, 'mais_de'), '{}') <@ v_mais THEN v_m := v_m || 'numero_sem_fonte'::text; END IF;
  -- Parceria com as marcas de referência e certificação que não é a ISO 9001 nem a ISO 27001 (o padrão de marca).
  IF v_s ~ ' (parceir[oa]s?|parceria|representante|revendedor)( [a-z]+){0,3} (da |do |de )?(tesla|rolls royce|patek|palantir|anduril|spacex|starlink)'
     AND v_s !~ ' nao (somos|e|eh|temos|tem) (parceir|parceria|representante|revendedor|vinculo)' THEN v_m := v_m || 'claim_proibido'::text; END IF;
  IF v_s ~ ' iso ?(?!9001 |27001 )[0-9]+ ' THEN v_m := v_m || 'claim_proibido'::text; END IF;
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
    IF v_s ~ ' r\$ ?[0-9]| [0-9][0-9.,]* ?(reais|mil|k) | (vinte|trinta|quarenta|cinquenta|sessenta|setenta|oitenta|noventa|cem|duzentos|trezentos|quatrocentos|quinhentos) mil ' THEN v_m := v_m || 'valor_na_avx'::text; END IF;
    IF v_s ~ ' (comissao|reserva tecnica|rt)( [a-z]+){0,3} ([0-9]|cinco|dez|quinze|vinte)| [0-9][0-9.,]* ?%( [a-z]+){0,2} (de )?(comissao|reserva tecnica|rt) ' THEN
      v_m := v_m || 'comissao_por_escrito'::text;
    END IF;
    -- Os claims que não entram (o "2.500 dispositivos" saiu do site; o "22% mais rápido", só com a ressalva, fica fora
    -- da conversa pelo relatório de vendas).
    IF v_s ~ ' (2[.]?500|mais de 2 mil|2 mil e 500|dois mil e quinhentos)( [a-z]+){0,2} (dispositivos|aparelhos|marcas|produtos|equipamentos)| 22 ?(%|por cento)( [a-z]+){0,2} mais rapid| valorizacao garantida| (garantimos|garante|garantida) (a |uma )?valorizacao| garantia (vitalicia|eterna|para sempre)| ([0-46-9]|[0-9]{2,}|dez|vinte) anos de garantia| garantia de ([0-46-9]|[0-9]{2,}|dez|vinte) anos' THEN
      v_m := v_m || 'claim_proibido'::text;
    END IF;
  END IF;
  RETURN v_m;
END
$fn$;

-- Recriada (a última era a do sql/266).
CREATE OR REPLACE FUNCTION ml.fatos_da_marca(p_marca text)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_strip_nulls(CASE p_marca
    WHEN 'rxsync' THEN jsonb_build_object(
      'site', 'O site da RXSync, rxsync.com.br',
      'quem_e', 'Aqui é a Maria, da RXSync. A gente tem uma assistente virtual que atende o WhatsApp da clínica quando a recepção não consegue, agenda e passa pra equipe tudo o que é clínico',
      'o_que_e', 'É sobre a RXSync, uma assistente virtual que atende o WhatsApp da clínica quando a recepção não consegue, agenda e passa pra equipe tudo o que é clínico',
      -- Sem os dois preços publicados, não há resposta pronta de preço (DEC-573).
      'preco', 'O Essencial é ' || ml.preco_em_reais((c.precos->>'essencial.mensal')::numeric) || ' por mês e o Gestão Inteligente é '
               || ml.preco_em_reais((c.precos->>'gestao.mensal')::numeric) || ' por mês, os dois sem fidelidade. Antes tem 7 dias grátis, sem cartão',
      'teste', 'São 7 dias grátis, sem cartão, contados de quando a assistente entra no ar')
    WHEN 'avx' THEN jsonb_build_object(
      'site', 'O site da AVX, avxautomacao.com.br',
      'quem_e', 'Aqui é a Maria, da AVX. A gente faz automação residencial, com iluminação, cortinas, climatização, multimídia e segurança num só sistema',
      'o_que_e', 'É sobre a AVX, que faz automação residencial, com iluminação, cortinas, climatização, multimídia e segurança num só sistema',
      'preco', 'Cada projeto é desenhado para a casa, e o valor vem na proposta, que a equipe da AVX trata na reunião')
    END)
  FROM (SELECT 1) u LEFT JOIN ml.conhecimento c ON c.marca = p_marca AND c.atual;
$fn$;
