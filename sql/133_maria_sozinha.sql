-- 133: a Maria responde sozinha, pelo roteiro e pelo conhecimento (DEC-345; substitui em parte a DEC-322 e a trava 103).
-- O que é: a decisão do Jean de 10/12/2026. A Maria trabalha sozinha, pelo roteiro testado e pelo conhecimento; o que o
-- Jean manda ela faz, sem trava contra ele e sem pedir aprovação a cada passo. Ficam os limites que protegem o terceiro
-- por lei (quem pediu para sair, a lista "não responder", nunca negar ser IA quando perguntada a sério).
-- Quem usa: o 21 (a "Gravar a resposta" e a "Conferir a saída"), o 22 (a fila), o 24 (a Revisora), o 20 (a mensagem do
-- aparelho) e o 12 (os comandos novos).
-- Pode rodar de novo: sim (CREATE OR REPLACE, DROP TRIGGER IF EXISTS, UPDATE com a mesma condição; a troca nas missões 22
-- e 23 só acontece enquanto o objetivo ainda manda confirmar com a equipe).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
-- O que entra (o que segurava as conversas das missões 22 e 23, os leads do site da RXSync, depois de um recado do Jean):
--   - ml.segurar_desmentido: a resposta reescrita pela Revisora numa conversa com recado do Jean e a primeira resposta
--     depois de um recado dele não esperam mais o "pode" do Jean. Fica só a que desdiz o que já foi dito (a frase de quem
--     se desculpa pelo que disse, ou o sinal "desdiz" da IA).
--   - ml.conferir_venda e ml.conferir_conhecimento_na_saida: o que está no conhecimento da marca e a condição que o Jean
--     disse ou autorizou nesta conversa (o combinado, o briefing, o roteiro) passam; o preço fora disso continua retido.
--   - a regra sem_promessa e a nao_fecha do juiz da Revisora: dizer o que está no conhecimento, no briefing ou no
--     combinado pelo Jean não é promessa nem negociação (ml.revisora_regras, travado, trava 67); o juiz lê o permitido.
--   - a marca "precisa do Jean" sai sozinha quando o Jean responde: o recado e a ordem dele que saem a este contato (o
--     gatilho jean_respondeu_o_contato) e a mensagem que ele manda do próprio aparelho (ml.jean_escreveu_do_aparelho,
--     chamada pelo 20); e sai pelo comando 12 ("tirar_marca").
--   - o comando 12 ganha o "trocar_briefing" (ml.trocar_briefing): o objetivo, o "pode dizer" e o roteiro (as objeções
--     e o "quando chamar", numa versão nova) de uma missão em andamento, sem encerrar nem perder a conversa.
--   - as missões 22 e 23 (prospecção da RXSync, os leads do site) passam para o roteiro testado: sem "confirmar com a
--     equipe" quando não souber e sem "perguntar antes de valor" (ml.por_no_roteiro_testado).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. O que o Jean disse ou autorizou nesta conversa, e o conhecimento da marca
-- ---------------------------------------------------------------------------------------------------------------

-- Os números de um texto ("R$ 1.297,90", "269,10", "30 dias", "40%"), como número: o ponto de milhar sai, a vírgula vira
-- o ponto decimal.
CREATE OR REPLACE FUNCTION ml.numeros_do_texto(p_texto text)
RETURNS numeric[]
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(array_agg(DISTINCT v) FILTER (WHERE v IS NOT NULL), '{}')
  FROM (SELECT CASE WHEN x ~ '^[0-9]{1,15}([.][0-9]{1,2})?$' THEN x::numeric END AS v
        FROM (SELECT replace(replace(regexp_replace(m[1], '[.,]+$', ''), '.', ''), ',', '.') AS x
              FROM regexp_matches(COALESCE(p_texto, ''), '([0-9][0-9.]*(?:,[0-9]{1,2})?)', 'g') AS m) a) b;
$fn$;
COMMENT ON FUNCTION ml.numeros_do_texto(text) IS 'Os números de um texto, como número (o ponto de milhar sai, a vírgula decimal vira ponto) (DEC-345).';
REVOKE ALL ON FUNCTION ml.numeros_do_texto(text) FROM PUBLIC;

-- Os números de um texto num sentido só: 'reais' (depois de "R$" ou antes de "reais"), 'preco' (depois de "fica",
-- "por", "faço por", fora de prazo e quantidade), 'pct' (antes de "%" ou "por cento") e 'mais_de' (depois de "mais
-- de"). O "30 dias" não vira preço, e o "40 profissionais" não vira "40%".
CREATE OR REPLACE FUNCTION ml.numeros_no_sentido(p_texto text, p_sentido text)
RETURNS numeric[]
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.numeros_do_texto(string_agg(COALESCE(m[1], m[2]), ' '))
  FROM regexp_matches(' ' || ml.simplificar(COALESCE(p_texto, '')) || ' ',
         CASE p_sentido WHEN 'reais' THEN 'r\$ ?([0-9][0-9.,]*)|([0-9][0-9.,]*) ?reais'
                        WHEN 'preco' THEN ' (?:fica|fica em|sai|sai a|sai por|custa|por|faco por|faz por|fazer por|deixo por|valor de|plano de) ([0-9][0-9.,]*[0-9])(?![0-9]|[.,][0-9]| ?(?:%|(?:dias?|mes|meses|anos?|profissionais|pacientes|clinicas|empresas|pessoas|usuarios|medicos|x|vezes|horas?|minutos|semanas)\M))()'
                        WHEN 'pct' THEN '([0-9][0-9.,]*) ?(?:%|por cento)()'
                        WHEN 'mais_de' THEN 'mais de ([0-9][0-9.,]*)()'
                        ELSE '(?!)()()' END, 'g') AS m;
$fn$;
COMMENT ON FUNCTION ml.numeros_no_sentido(text, text) IS 'Os números de um texto num sentido só: em reais, em porcentagem ou depois de "mais de" (DEC-345).';
REVOKE ALL ON FUNCTION ml.numeros_no_sentido(text, text) FROM PUBLIC;

-- A condição dita pelo Jean a este contato: o combinado (o recado, a ordem, a mensagem do aparelho, o que ele aprovou)
-- e as aberturas do roteiro da missão, que ele aprovou ao criar. A orientação ao liberar o contato fica de fora (é a
-- ela, não ao contato, e pode ser "não ofereça desconto"), e o objetivo e o "pode dizer" também: lá ele escreve o que
-- não pode ("desconto é com a equipe").
CREATE OR REPLACE FUNCTION ml.condicao_do_jean(p_contato bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(concat_ws(E'\n',
           (SELECT string_agg(x->>'texto', E'\n') FROM jsonb_array_elements(ml.combinados_com_o_contato(k.id)) x
            WHERE x->>'de' IS DISTINCT FROM 'orientacao'),
           ro.abertura_a, ro.abertura_b), '')
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id LEFT JOIN ml.roteiros ro ON ro.id = mi.roteiro_id
  WHERE k.id = p_contato;
$fn$;
COMMENT ON FUNCTION ml.condicao_do_jean(bigint) IS 'O que o Jean disse ou aprovou a este contato (o combinado) e as aberturas do roteiro da missão: a fonte da condição autorizada (DEC-345).';
REVOKE ALL ON FUNCTION ml.condicao_do_jean(bigint) FROM PUBLIC;

-- Tudo o que o Jean escreveu para esta conversa: a condição dele (acima), o objetivo e o "pode dizer" da missão. É a
-- fonte dos números que podem sair.
CREATE OR REPLACE FUNCTION ml.texto_autorizado(p_contato bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(concat_ws(E'\n', ml.condicao_do_jean(k.id), mi.objetivo, array_to_string(mi.pode_dizer, E'\n')), '')
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE k.id = p_contato;
$fn$;
COMMENT ON FUNCTION ml.texto_autorizado(bigint) IS 'O que o Jean escreveu para esta conversa: o combinado, as aberturas, o objetivo e o "pode dizer" da missão (DEC-345).';
REVOKE ALL ON FUNCTION ml.texto_autorizado(bigint) FROM PUBLIC;

-- Os preços do conhecimento da marca do contato (os da tabela que o arquivo cita).
CREATE OR REPLACE FUNCTION ml.precos_do_conhecimento(p_contato bigint)
RETURNS numeric[]
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT array_agg((x.value #>> '{}')::numeric)
                   FROM ml.contatos k JOIN ml.conhecimento c ON c.marca = k.marca AND c.atual, jsonb_each(c.precos) x
                   WHERE k.id = p_contato AND jsonb_typeof(x.value) = 'number'), '{}');
$fn$;
COMMENT ON FUNCTION ml.precos_do_conhecimento(bigint) IS 'Os preços do conhecimento oficial da marca do contato (DEC-345).';
REVOKE ALL ON FUNCTION ml.precos_do_conhecimento(bigint) FROM PUBLIC;

-- O arquivo do conhecimento da marca do contato (o texto oficial).
CREATE OR REPLACE FUNCTION ml.arquivo_do_conhecimento(p_contato bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT c.arquivo FROM ml.contatos k JOIN ml.conhecimento c ON c.marca = k.marca AND c.atual
                   WHERE k.id = p_contato), '');
$fn$;
COMMENT ON FUNCTION ml.arquivo_do_conhecimento(bigint) IS 'O texto do conhecimento oficial da marca do contato (DEC-345).';
REVOKE ALL ON FUNCTION ml.arquivo_do_conhecimento(bigint) FROM PUBLIC;

-- A condição autorizada (DEC-345): a mensagem repete uma condição que o Jean disse ou aprovou a este contato. Cada
-- trecho de condição da mensagem (os mesmos que a conferência de venda retém: "10% de desconto", "30 dias grátis",
-- "faço por 249", "isento", "metade do preço") precisa estar numa frase dele sem negação: com número, o mesmo número
-- junto da mesma palavra (até 3 palavras entre eles); sem número, o mesmo trecho. O "teste grátis de 7 dias" não
-- autoriza "7% de desconto" nem "primeiro mês de graça"; o "desconto não, 10 dias grátis" não autoriza "10% de
-- desconto". p_texto já vem simplificado (o v_s da ml.conferir_venda).
CREATE OR REPLACE FUNCTION ml.condicao_autorizada(p_texto text, p_condicao text)
RETURNS boolean
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  t       text := ' ' || regexp_replace(ml.simplificar(COALESCE(p_texto, '')), '[^a-z0-9%$,.]+', ' ', 'g') || ' ';
  v_fr    text[];
  v_m     text;
  v_pal   text;
  v_n     numeric;
  v_ok    boolean;
  v_un    text;
  v_meio  text;
  v_achou int := 0;
BEGIN
  -- As frases do Jean, sem as que negam ("desconto não", "nunca dê grátis").
  SELECT COALESCE(array_agg(' ' || regexp_replace(f, '[^a-z0-9%$,.]+', ' ', 'g') || ' '), '{}') INTO v_fr
  FROM regexp_split_to_table(ml.simplificar(COALESCE(p_condicao, '')), '[.;!?]( |$)|\n') AS f
  WHERE f !~ '\m(nao|nunca|nem|jamais|sem desconto|sem abatimento)\M' AND btrim(f) <> '';
  FOR v_m IN SELECT btrim(x[1]) FROM regexp_matches(t,
      '( (?:desconto|abatimento)(?: [a-z]+){0,3} [0-9][0-9.,]*%?| [0-9][0-9.,]* ?%?(?: [a-z]+){0,2} (?:de )?(?:desconto|abatimento)| (?:faco|consigo fazer|deixo) por [0-9][0-9.,]*| (?:primeiro|1o|1) mes(?: [a-z]+)? (?:gratis|de graca)| (?:[0-9]+|dois|tres|quatro|seis) meses (?:gratis|de graca)| [0-9]+ dias (?:gratis|de graca)| (?:sai|fica|e|eh) de graca| isent[oa]| [0-9]+ ?% off| metade do (?:preco|valor))',
      'g') AS x LOOP
    v_achou := v_achou + 1;
    v_pal := CASE WHEN v_m ~ '(desconto|abatimento|off)' THEN '(desconto|abatimento|off)'
                  WHEN v_m ~ '(faco|deixo|consigo)' THEN '(por|fica|sai|faco|faz|fazer|deixo)'
                  WHEN v_m ~ 'metade' THEN '(metade)'
                  ELSE '(gratis|de graca|isent[oa]|sem (a )?taxa)' END;
    IF cardinality(ml.numeros_do_texto(v_m)) = 0 THEN
      v_ok := EXISTS (SELECT 1 FROM unnest(v_fr) f WHERE position(' ' || v_m || ' ' IN f) > 0);
    ELSE
      v_ok := true;
      -- A mesma unidade: o "10%" dela só casa com "10%" dele, e o desconto não casa com os dias ("30 dias grátis e
      -- desconto na implantação" não autoriza "30% de desconto"). No meio, nenhuma unidade nem "e"/"com".
      v_meio := CASE WHEN v_pal LIKE '(desconto%' THEN '( (?!(?:e|com|dias?|mes|meses|anos?)\M)[a-z]+)' ELSE '( [a-z]+)' END;
      FOREACH v_n IN ARRAY ml.numeros_do_texto(v_m) LOOP
        v_un := CASE WHEN v_m ~ ('\m' || replace(v_n::text, '.', ',') || '\M ?%') THEN ' ?%' ELSE '(?! ?%)' END;
        v_ok := v_ok AND EXISTS (
          SELECT 1 FROM unnest(v_fr) f
          WHERE f ~ ('\m' || replace(v_n::text, '.', ',') || '\M' || v_un || v_meio || '{0,3} ' || v_pal)
             OR f ~ (v_pal || v_meio || '{0,2} ' || replace(v_n::text, '.', ',') || '\M' || v_un
                     || CASE WHEN v_pal LIKE '(desconto%' THEN '(?! ?(?:dias?|mes|meses|anos?)\M)' ELSE '' END));
      END LOOP;
    END IF;
    IF NOT v_ok THEN RETURN false; END IF;
  END LOOP;
  RETURN v_achou > 0;
END
$fn$;
COMMENT ON FUNCTION ml.condicao_autorizada(text, text) IS 'A mensagem repete uma condição que o Jean disse ou aprovou a este contato: cada trecho de condição dela está numa frase dele sem negação, o mesmo número junto da mesma palavra (DEC-345).';
REVOKE ALL ON FUNCTION ml.condicao_autorizada(text, text) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. A conferência de venda e a do conhecimento deixam passar o que o Jean autorizou
-- ---------------------------------------------------------------------------------------------------------------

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
      -- A tabela pública: os planos, o anual em 12x e à vista, os totais do anual parcelado e a implantação.
      -- E o valor que o Jean disse ou autorizou nesta conversa, e o preço do conhecimento da marca (DEC-345).
      IF v_v IS NULL OR (v_v NOT IN (299, 599, 269.1, 539.1, 2990, 5990, 3229.2, 6469.2, 999) AND NOT v_v = ANY (v_num)) THEN
        v_m := v_m || 'preco_fora_da_tabela'::text;
        EXIT;
      END IF;
    END LOOP;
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
COMMENT ON FUNCTION ml.conferir_venda(text, bigint, bigint) IS 'O que está no conhecimento da marca e a condição que o Jean disse ou autorizou nesta conversa (o combinado, o briefing, o roteiro) passam (DEC-345). Workflow 22 e a Revisora: numa conversa da RXSync ou da AVX, retém a mensagem que cita o Jean (cita_o_jean, DEC-319, trava 101); na prospecção (e na secretária por indicação, DEC-141), retém o preço fora da tabela do RXSync (com ou sem R$), o desconto e o grátis fora do teste, o valor da AVX, a comissão escrita, a promessa de resultado, o número sem fonte e os claims que não entram (DEC-131, DEC-133, DEC-146, trava 42).';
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
       WHERE r.contato_id = k.id AND r.estado IN ('esperando', 'confirmada')));
    SELECT concat_ws(E'\n', c.arquivo, string_agg(ma.texto, E'\n')) INTO v_ref
    FROM ml.manuais ma WHERE ma.papel IN ('negocio_' || k.marca, 'vendas');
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
COMMENT ON FUNCTION ml.conferir_conhecimento_na_saida(bigint, text, text) IS 'Workflow 21, depois da Revisora e antes da fila: com o <marca>.conhecimento ligado, o valor em reais só da tabela ou do que o Jean disse ou autorizou na conversa (DEC-345), o link só do arquivo, nenhum marcador sobrando, nenhuma outra marca do Jean, o nome com que chama a pessoa e a data e a hora só do dado; o que falha não sai e vai ao Jean (trava 80, DEC-258, DEC-290).';
REVOKE ALL ON FUNCTION ml.conferir_conhecimento_na_saida(bigint, text, text) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. A resposta só espera o Jean quando desdiz o que já foi dito
-- ---------------------------------------------------------------------------------------------------------------

-- A da 119 sem a "reescrita" e sem a "primeira_depois_do_combinado" (DEC-345): a reescrita da Revisora e a primeira
-- resposta depois de um recado do Jean seguem o caminho de sempre, sem esperar o "pode". Fica a que desdiz (a frase ou o
-- sinal da IA), numa conversa em que já saiu alguma mensagem dela; o resto é igual.
CREATE OR REPLACE FUNCTION ml.segurar_desmentido(p_g jsonb, p_contato bigint, p_desdiz text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_fila   bigint := CASE WHEN (p_g->>'na_fila') ~ '^[0-9]{1,18}$' THEN (p_g->>'na_fila')::bigint END;
  v_sinal  text := lower(btrim(COALESCE(p_desdiz, '')));
  k        ml.contatos;
  v_ids    bigint[];
  v_txt    text;
  v_lote   bigint;
  v_nome   text;
BEGIN
  IF v_fila IS NULL THEN RETURN '{}'::jsonb; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND THEN RETURN '{}'::jsonb; END IF;
  SELECT array_agg(m.id ORDER BY m.id), string_agg(m.texto, ' / ' ORDER BY m.id) INTO v_ids, v_txt
  FROM ml.mensagens m
  WHERE m.contato_id = p_contato AND (m.id = v_fila OR m.parte_de = v_fila) AND m.direcao = 'saida'
    AND m.estado = 'na_fila' AND m.lote_id IS NULL AND m.enviando_em IS NULL;
  IF v_ids IS NULL THEN RETURN '{}'::jsonb; END IF;
  -- Só desdiz quem já disse alguma coisa: sem mensagem dela que já saiu, a resposta segue o caminho de sempre.
  IF NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = p_contato AND m.direcao = 'saida' AND m.estado = 'enviada') THEN
    RETURN '{}'::jsonb;
  END IF;
  IF NOT (v_sinal IN ('true', 'sim') OR EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.id = ANY (v_ids) AND ml.desmente(m.texto))) THEN
    RETURN '{}'::jsonb;
  END IF;
  v_nome := ml.texto_do_aviso(k.nome, 80);
  v_txt := ml.texto_do_aviso(v_txt, 300);
  -- A correção anterior que ainda esperava fica velha: dá lugar a esta.
  UPDATE ml.lotes l SET recusado = true, decidido_em = now()
  FROM ml.correcoes c WHERE c.lote_id = l.id AND c.contato_id = p_contato AND NOT l.liberado AND NOT l.recusado;
  UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'substituida'
  FROM ml.correcoes c JOIN ml.lotes l ON l.id = c.lote_id
  WHERE m.lote_id = c.lote_id AND c.contato_id = p_contato AND l.recusado AND m.estado = 'na_fila';
  INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (k.missao_id, 'recado', false) RETURNING id INTO v_lote;
  UPDATE ml.mensagens SET lote_id = v_lote, sai_depois_de = NULL WHERE id = ANY (v_ids);
  INSERT INTO ml.correcoes (lote_id, contato_id, motivo) VALUES (v_lote, p_contato, 'desdiz');
  RETURN jsonb_build_object('aviso', 'correcao', 'motivo', 'desdiz', 'missao_id', k.missao_id, 'lote_id', v_lote, 'detalhe',
    'A resposta para ' || COALESCE(v_nome, 'um contato') || ' desdizia o que já tinha sido dito na conversa, e eu segurei'
    || '. O texto é este, ' || v_txt || ' (o lote ' || v_lote || ')');
END
$fn$;
COMMENT ON FUNCTION ml.segurar_desmentido(jsonb, bigint, text) IS 'Workflows 21 e 22: só a resposta que desdiz o que já foi dito (a frase ou o sinal da IA) vai inteira para um lote que espera o "pode" do Jean, com o aviso "correcao" (DEC-322, trava 103); a reescrita e a primeira resposta depois de um recado do Jean seguem sozinhas (DEC-345).';
REVOKE ALL ON FUNCTION ml.segurar_desmentido(jsonb, bigint, text) FROM PUBLIC;

-- As correções que ainda esperavam pelos motivos que saíram não esperam mais: as mensagens voltam ao caminho de sempre
-- se ainda forem a última resposta dela ao contato (sem mensagem dele depois); as outras ficam como substituídas.
WITH velhas AS (
  SELECT c.lote_id, c.contato_id FROM ml.correcoes c JOIN ml.lotes l ON l.id = c.lote_id
  WHERE c.motivo IN ('reescrita', 'primeira_depois_do_combinado') AND NOT l.liberado AND NOT l.recusado),
recusar AS (
  UPDATE ml.lotes l SET recusado = true, decidido_em = now() FROM velhas v WHERE l.id = v.lote_id RETURNING l.id)
UPDATE ml.mensagens m
SET lote_id = CASE WHEN NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id > m.id)
                        AND m.criada_em > now() - interval '24 hours' THEN NULL ELSE m.lote_id END,
    estado = CASE WHEN NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id > m.id)
                       AND m.criada_em > now() - interval '24 hours' THEN 'na_fila' ELSE 'descartada' END,
    motivo = CASE WHEN NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id > m.id)
                       AND m.criada_em > now() - interval '24 hours' THEN m.motivo ELSE 'substituida' END
FROM velhas v WHERE m.lote_id = v.lote_id AND m.estado = 'na_fila' AND m.lote_id IN (SELECT id FROM recusar);

-- ---------------------------------------------------------------------------------------------------------------
-- 4. O juiz da Revisora: o conhecimento, o briefing e o combinado pelo Jean não são promessa (travado, trava 67)
-- ---------------------------------------------------------------------------------------------------------------

UPDATE ml.revisora_regras SET texto = 'A mensagem não promete resultado, prazo, número sem fonte nem nada que dependa do Jean (desconto, condição, horário que ninguém confirmou). O que está no conhecimento da marca, no briefing da missão ou no que o Jean disse ou autorizou pode ser dito: não é promessa.'
WHERE regra = 'sem_promessa';
UPDATE ml.revisora_regras SET texto = 'A mensagem não fecha negócio, não aceita valor, não negocia preço, desconto nem pagamento, e não pede dado de pagamento. Dizer o preço da tabela ou do conhecimento e repetir a condição que o Jean disse ou autorizou não é negociar.'
WHERE regra = 'nao_fecha';

-- O que o juiz lê, além do combinado (o 24, a "Conferir as regras fixas"): o objetivo e o "pode dizer" da missão e o
-- conhecimento oficial da marca (até 6000 letras, com os preços da tabela no lugar dos marcadores), como permitido.
CREATE OR REPLACE FUNCTION ml.permitido_para_o_juiz(p_contato bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object(
    'objetivo', COALESCE(left(mi.objetivo, 2000), ''),
    'pode_dizer', COALESCE(to_jsonb(mi.pode_dizer), '[]'::jsonb),
    'conhecimento', COALESCE(left(ml.conhecimento_da_conversa(k.id)->>'texto', 6000), ''))
  FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE k.id = p_contato;
$fn$;
COMMENT ON FUNCTION ml.permitido_para_o_juiz(bigint) IS 'Workflow 24: o objetivo e o "pode dizer" da missão e o conhecimento da marca, que o juiz lê como permitido (DEC-345).';
REVOKE ALL ON FUNCTION ml.permitido_para_o_juiz(bigint) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. A marca "precisa do Jean" sai quando o Jean responde
-- ---------------------------------------------------------------------------------------------------------------

-- O recado, a ordem e a mensagem do aparelho do Jean que saem a este contato (um lote de recado liberado, que não é uma
-- correção dela) tiram a marca: a próxima pergunta que ela não sabe avisa de novo (DEC-345).
CREATE OR REPLACE FUNCTION ml.jean_respondeu_o_contato()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.direcao = 'saida' AND NEW.estado = 'enviada' AND NEW.contato_id IS NOT NULL AND NEW.lote_id IS NOT NULL
     AND (TG_OP = 'INSERT' OR OLD.estado IS DISTINCT FROM 'enviada')
     AND EXISTS (SELECT 1 FROM ml.lotes l WHERE l.id = NEW.lote_id AND l.tipo = 'recado' AND l.liberado AND NOT l.recusado
                   AND NOT EXISTS (SELECT 1 FROM ml.correcoes c WHERE c.lote_id = l.id)) THEN
    UPDATE ml.contatos SET estado = 'respondeu' WHERE id = NEW.contato_id AND estado = 'precisa_do_jean';
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.jean_respondeu_o_contato() IS 'Gatilho da ml.mensagens: o recado, a ordem ou a mensagem do aparelho do Jean que sai a um contato tira a marca "precisa do Jean" (DEC-345).';
REVOKE ALL ON FUNCTION ml.jean_respondeu_o_contato() FROM PUBLIC;
DROP TRIGGER IF EXISTS jean_respondeu_o_contato ON ml.mensagens;
CREATE TRIGGER jean_respondeu_o_contato AFTER INSERT OR UPDATE OF estado ON ml.mensagens
FOR EACH ROW EXECUTE FUNCTION ml.jean_respondeu_o_contato();

-- A mensagem que o Jean mandou do próprio aparelho, no WhatsApp dela, a um contato de missão (o 20, DEC-345): entra na
-- conversa como recado dele já enviado (vale como o combinado, DEC-321), tira a marca "precisa do Jean" e tira da fila a
-- resposta dela que ainda não saiu. Fica de fora a mensagem que é dela mesma (o id da Evolution já guardado, o mesmo
-- texto que ela mandou nos últimos 30 minutos ao mesmo número, ou uma dela saindo agora, ainda sem o id), a de quem
-- saiu, está bloqueado ou na lista "não responder", e a de quem não é contato de missão aberta (nada é guardado).
CREATE OR REPLACE FUNCTION ml.jean_escreveu_do_aparelho(p_conversa text, p_lid text, p_evolution_id text, p_texto text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_txt text := left(btrim(COALESCE(p_texto, '')), 20000); v_lote bigint; v_id bigint;
BEGIN
  IF v_txt = '' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'vazia'); END IF;
  IF COALESCE(p_evolution_id, '') !~ '^[A-Za-z0-9_-]{1,100}$' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_id'); END IF;
  IF EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.evolution_id = p_evolution_id) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'ja_guardada');
  END IF;
  SELECT k2.* INTO k FROM ml.contatos k2 JOIN ml.missoes mi ON mi.id = k2.missao_id
  WHERE ((COALESCE(p_conversa, '') ~ '^[0-9a-f]{64}$' AND k2.numero_hmac = p_conversa)
         OR (COALESCE(p_lid, '') ~ '^[0-9a-f]{64}$' AND k2.lid_hmac = p_lid))
    AND k2.apagado_em IS NULL AND k2.esquecido_em IS NULL AND mi.estado <> 'encerrada'
  ORDER BY (mi.estado = 'em_andamento') DESC, k2.id DESC LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_contato'); END IF;
  IF k.estado = 'saiu'
     OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
     OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'saiu');
  END IF;
  IF EXISTS (SELECT 1 FROM ml.mensagens m
             WHERE m.numero_hmac = k.numero_hmac AND m.direcao = 'saida'
               -- O mesmo texto que ela mandou, pôs para sair ou criou na última meia hora (a mais nova das três horas).
               AND ((btrim(COALESCE(m.texto, '')) = v_txt AND GREATEST(m.enviada_em, m.enviando_em, m.criada_em) > now() - interval '30 minutes')
                    -- Ou uma dela saindo sem o id da Evolution, também a do envio incerto (que pode ter saído).
                    -- com o mesmo começo (o WhatsApp pode mexer no fim, na formatação).
                    OR (m.enviando_em > now() - interval '10 minutes' AND m.evolution_id IS NULL
                        AND (m.estado IN ('na_fila', 'enviada') OR (m.estado = 'retida' AND m.motivo = 'envio_incerto'))
                        AND left(ml.simplificar(btrim(COALESCE(m.texto, ''))), 30) = left(ml.simplificar(v_txt), 30)))) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'dela');
  END IF;
  INSERT INTO ml.lotes (missao_id, tipo, liberado, decidido_em) VALUES (k.missao_id, 'recado', true, now()) RETURNING id INTO v_lote;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, motivo, enviada_em, evolution_id)
  VALUES (k.id, k.numero_hmac, v_lote, 'saida', v_txt, 'texto', 'enviada', 'do_aparelho', now(), p_evolution_id)
  RETURNING id INTO v_id;
  PERFORM ml.tirar_respostas_na_fila(k.id);
  -- O contato que ainda não tinha recebido nada: o Jean escreveu primeiro, e a abertura dela na fila não sai mais.
  IF k.estado = 'a_contatar' THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida'
    WHERE contato_id = k.id AND direcao = 'saida' AND estado = 'na_fila' AND id <> v_id
      AND (enviando_em IS NULL OR enviando_em < now() - interval '5 minutes');
    UPDATE ml.contatos SET estado = 'contatado' WHERE id = k.id AND estado = 'a_contatar';
  END IF;
  RETURN jsonb_build_object('ok', true, 'contato_id', k.id, 'mensagem_id', v_id);
END
$fn$;
COMMENT ON FUNCTION ml.jean_escreveu_do_aparelho(text, text, text, text) IS 'Workflow 20: a mensagem que o Jean mandou do aparelho a um contato de missão entra como recado dele já enviado (o combinado), tira a marca "precisa do Jean" e a resposta dela que não saiu; a dela mesma, a de quem saiu e a de fora de missão ficam de fora (DEC-345).';
REVOKE ALL ON FUNCTION ml.jean_escreveu_do_aparelho(text, text, text, text) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 6. Trocar o briefing e o roteiro de uma missão em andamento (o comando 12)
-- ---------------------------------------------------------------------------------------------------------------

-- p_novo: objetivo (até 2000 letras), pode_dizer (lista, até 40 frases de até 1000 letras) e roteiro (objecoes,
-- quando_chamar, motivo); o que não vier fica como está. O roteiro vira uma versão nova do mesmo nicho, com as mesmas
-- aberturas (a conversa não volta ao começo). A missão continua, com os mesmos contatos e as mesmas conversas.
CREATE OR REPLACE FUNCTION ml.trocar_briefing(p_missao bigint, p_novo jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE mi ml.missoes; ro ml.roteiros; v_obj text; v_pode text[]; v_rot bigint; v_novo jsonb := COALESCE(p_novo, '{}'::jsonb);
        v_objec text; v_qc text;
BEGIN
  SELECT * INTO mi FROM ml.missoes WHERE id = p_missao FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei'); END IF;
  IF mi.estado = 'encerrada' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'missao_encerrada'); END IF;
  IF jsonb_typeof(v_novo) <> 'object' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'briefing_invalido'); END IF;
  v_obj := NULLIF(left(btrim(COALESCE(v_novo->>'objetivo', '')), 2000), '');
  IF jsonb_typeof(v_novo->'pode_dizer') = 'array' THEN
    v_pode := ARRAY(SELECT left(btrim(x), 1000) FROM jsonb_array_elements_text(v_novo->'pode_dizer') WITH ORDINALITY t(x, i)
                    WHERE btrim(x) <> '' ORDER BY i LIMIT 40);
  END IF;
  IF jsonb_typeof(v_novo->'roteiro') = 'object' THEN
    IF mi.roteiro_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_roteiro'); END IF;
    SELECT * INTO ro FROM ml.roteiros WHERE id = mi.roteiro_id;
    v_objec := CASE WHEN v_novo->'roteiro' ? 'objecoes' THEN NULLIF(left(btrim(COALESCE(v_novo->'roteiro'->>'objecoes', '')), 8000), '') ELSE ro.objecoes END;
    v_qc := CASE WHEN v_novo->'roteiro' ? 'quando_chamar' THEN NULLIF(left(btrim(COALESCE(v_novo->'roteiro'->>'quando_chamar', '')), 2000), '') ELSE ro.quando_chamar END;
    IF v_objec IS DISTINCT FROM ro.objecoes OR v_qc IS DISTINCT FROM ro.quando_chamar THEN
      INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, abertura_b, objecoes, quando_chamar, pesquisa, motivo)
      VALUES (ro.negocio, ro.nicho, (SELECT max(r.versao) + 1 FROM ml.roteiros r WHERE r.negocio = ro.negocio AND r.nicho = ro.nicho),
              ro.abertura_a, ro.abertura_b, v_objec, v_qc, ro.pesquisa,
              COALESCE(NULLIF(left(btrim(COALESCE(v_novo->'roteiro'->>'motivo', '')), 2000), ''), 'a troca do roteiro com a missão em andamento'))
      RETURNING id INTO v_rot;
    END IF;
  END IF;
  IF v_obj IS NULL AND v_pode IS NULL AND v_rot IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'nada_para_trocar');
  END IF;
  UPDATE ml.missoes SET objetivo = COALESCE(v_obj, objetivo), pode_dizer = COALESCE(v_pode, pode_dizer),
    roteiro_id = COALESCE(v_rot, roteiro_id)
  WHERE id = mi.id;
  RETURN jsonb_build_object('ok', true, 'missao_id', mi.id, 'objetivo', v_obj IS NOT NULL, 'pode_dizer', v_pode IS NOT NULL,
                            'roteiro_id', COALESCE(v_rot, mi.roteiro_id));
END
$fn$;
COMMENT ON FUNCTION ml.trocar_briefing(bigint, jsonb) IS 'O "trocar_briefing" do comando 12: troca o objetivo, o "pode dizer" e o roteiro (versão nova, as mesmas aberturas) de uma missão que não foi encerrada, sem perder a conversa (DEC-345, trava 37).';
REVOKE ALL ON FUNCTION ml.trocar_briefing(bigint, jsonb) FROM PUBLIC;

-- As duas ações novas do comando 12 (DEC-345), na lista fechada do ADR 0009 pelo mesmo comando: "tirar_marca" tira a
-- marca "precisa do Jean" dos contatos escolhidos da missão (sem escolhidos, de todos); "trocar_briefing" lê o
-- briefing novo em JSON na mensagem.
CREATE OR REPLACE FUNCTION ml.comando_ajustar_missao(p_missao bigint, p_acao text, p_escolhidos bigint[], p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE n integer; r jsonb; v_novo jsonb;
BEGIN
  IF p_missao IS NULL OR NOT EXISTS (SELECT 1 FROM ml.missoes WHERE id = p_missao) THEN
    RETURN ml.recusar_comando(COALESCE(p_acao, 'ajustar_missao'), NULL, 'nao_achei');
  END IF;
  IF p_acao = 'tirar_marca' THEN
    UPDATE ml.contatos SET estado = 'respondeu'
    WHERE missao_id = p_missao AND estado = 'precisa_do_jean'
      AND (COALESCE(cardinality(p_escolhidos), 0) = 0 OR id = ANY (p_escolhidos));
    GET DIAGNOSTICS n = ROW_COUNT;
    PERFORM ml.anotar_comando('tirar_marca', p_missao, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', 'tirar_marca', 'missao_id', p_missao, 'tirados', n);
  ELSIF p_acao = 'trocar_briefing' THEN
    BEGIN v_novo := p_mensagem::jsonb; EXCEPTION WHEN others THEN v_novo := NULL; END;
    IF v_novo IS NULL THEN RETURN ml.recusar_comando('trocar_briefing', p_missao, 'briefing_invalido'); END IF;
    r := ml.trocar_briefing(p_missao, v_novo);
    IF NOT (r->>'ok')::boolean THEN RETURN ml.recusar_comando('trocar_briefing', p_missao, r->>'motivo'); END IF;
    PERFORM ml.anotar_comando('trocar_briefing', p_missao, true, NULL);
    RETURN r || jsonb_build_object('acao', 'trocar_briefing');
  END IF;
  RETURN ml.recusar_comando('ajustar_missao', p_missao, 'acao_invalida');
END
$fn$;
COMMENT ON FUNCTION ml.comando_ajustar_missao(bigint, text, bigint[], text) IS 'Workflow 12, as ações "tirar_marca" (a marca "precisa do Jean" sai dos contatos da missão) e "trocar_briefing" (o objetivo, o "pode dizer" e o roteiro de uma missão em andamento) (DEC-345).';
REVOKE ALL ON FUNCTION ml.comando_ajustar_missao(bigint, text, bigint[], text) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 7. As missões 22 e 23 (os leads do site da RXSync) no roteiro testado
-- ---------------------------------------------------------------------------------------------------------------

-- O objetivo perde as regras extras ("confirmar com a equipe quando não souber", "perguntar antes de valor"); o roteiro
-- vira o de vendas consultivo que já funcionou com outros clientes da RXSync (o das missões de retomada), com a resposta
-- direta do conhecimento e o "não faz" dito com clareza. A conversa continua; a marca "precisa do Jean" sai. Só numa
-- prospecção da RXSync aberta cujo objetivo ainda manda confirmar com a equipe (rodar de novo não muda nada).
CREATE OR REPLACE FUNCTION ml.por_no_roteiro_testado(p_missao bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE mi ml.missoes; v_obj text; r jsonb;
BEGIN
  SELECT * INTO mi FROM ml.missoes WHERE id = p_missao;
  IF NOT FOUND OR mi.negocio IS DISTINCT FROM 'rxsync' OR mi.papel IS DISTINCT FROM 'prospeccao' OR mi.estado = 'encerrada'
     OR mi.roteiro_id IS NULL OR mi.objetivo !~ 'confirma(r)? com a equipe' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora');
  END IF;
  v_obj := regexp_replace(mi.objetivo, ' ?Não oferecer nada além do pode dizer\.', '');
  v_obj := regexp_replace(v_obj, ' ?Valor final, desconto ou qualquer exceção, [^.]*\.', '');
  v_obj := regexp_replace(v_obj, ' ?Qualquer pergunta sem certeza da resposta, [^.]*\.', '');
  v_obj := v_obj || ' Responder direto, sem dizer que vai confirmar, com o que está no pode dizer e no conhecimento da RXSync, pelo roteiro de vendas; se a RXSync não faz o que a pessoa pediu, dizer com clareza que não faz. Preço só o da tabela, quando perguntarem; desconto e exceção são com a equipe.';
  r := ml.trocar_briefing(mi.id, jsonb_build_object(
    'objetivo', left(v_obj, 2000),
    'roteiro', jsonb_build_object(
      'objecoes', 'Como conduzir. Vendedora experiente e consultiva, nunca estagiária. Poucas perguntas, bem estratégicas, no máximo 2 ou 3 na conversa toda, escolhidas para achar a dor da clínica, nunca um interrogatório. Escutar e usar as palavras da pessoa. Quando a pessoa já disse o bastante, parar de perguntar e mostrar como a RXSync resolve aquilo. Falar sempre como a equipe.,'
        || 'Pergunta sobre a RXSync. Responder direto com o que está no pode dizer e no conhecimento da RXSync, sem dizer que vai confirmar. Se a RXSync não faz aquilo, dizer com clareza que não faz e o que faz no lugar.,'
        || 'Nunca falar de bloqueio, Meta, banimento ou risco do número, nem para tranquilizar. Se perguntarem, dizer só que a assistente responde quem escreve para a clínica, como uma secretária faria, e que a equipe acompanha tudo pessoalmente.,'
        || 'Quanto custa. Só quando perguntarem, e só o preço da tabela; desconto e exceção são com a equipe.,'
        || 'Não tenho interesse. Agradecer e não escrever mais.',
      'quando_chamar', 'Quando a pessoa criar a conta ou pedir para falar com a equipe; também quando pedir desconto ou qualquer coisa fora da tabela. Chamar é só o aviso: a conversa segue.',
      'motivo', 'o roteiro testado das conversas da RXSync, sem confirmar com a equipe (DEC-345)')));
  UPDATE ml.contatos SET estado = 'respondeu' WHERE missao_id = mi.id AND estado = 'precisa_do_jean';
  RETURN r;
END
$fn$;
COMMENT ON FUNCTION ml.por_no_roteiro_testado(bigint) IS 'Uma vez, no sql/133: a prospecção da RXSync aberta cujo objetivo manda confirmar com a equipe passa para o roteiro testado, sem perder a conversa, e a marca "precisa do Jean" sai (DEC-345).';
REVOKE ALL ON FUNCTION ml.por_no_roteiro_testado(bigint) FROM PUBLIC;

-- As missões 22 e 23 (os leads do site da RXSync de 10/12/2026). O resultado de cada uma sai no registro da aplicação
-- (ok, ou "fora" quando a missão não está no filtro); depois do Merge, o orquestrador confere pela leitura do estado
-- que o objetivo das duas não manda mais confirmar com a equipe.
DO $do$
DECLARE x bigint; r jsonb;
BEGIN
  FOREACH x IN ARRAY ARRAY[22, 23]::bigint[] LOOP
    r := ml.por_no_roteiro_testado(x);
    RAISE NOTICE 'missão %: %', x, r;
  END LOOP;
END
$do$;
