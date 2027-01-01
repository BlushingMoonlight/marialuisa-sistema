-- 405_data_nao_e_preco.sql — O dia de uma data não conta como preço na conferência da saída (DEC-665, travado; trava 42).
-- Quem usa: o 24 (a Revisora), o 21, o 22 e o que mais confere a saída.
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: não. Nada sai a contato ao rodar e nada liga.
-- O que é: "Fica para 12/01" não fica mais retido como preço fora da tabela. O "fica 99/mês" continua retido.
-- Função recriada a partir da última versão: conferir_venda (403).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.conferir_venda(p_texto text, p_missao bigint, p_contato bigint)
RETURNS text[]
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  mi   ml.missoes;
  -- A data ("12/01", "12/01/2027") sai antes: o dia dela não é preço (DEC-665). Com o cifrão antes ou "reais" depois, fica.
  v_s  text := ' ' || regexp_replace(ml.simplificar(regexp_replace(ml.texto_para_conferir(p_texto),
    '(?<![0-9.,/$]|[$] )(0?[1-9]|[12][0-9]|3[01])/(0?[1-9]|1[0-2])(/[0-9]{2}([0-9]{2})?)?(?![0-9/,.][0-9]|[0-9]|\s*(reais|real|%))', ' ', 'gi')), '[^a-z0-9%$,.]+', ' ', 'g') || ' ';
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
