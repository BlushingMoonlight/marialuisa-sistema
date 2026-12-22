-- 286_preco_aprovado_oferta_e_prazo.sql — A oferta que cita a clínica, o preço de outra coisa e mais prazos (completa o sql/272;
-- DEC-523, trava 42).
-- Quem usa: a ml.anotar_preco_aprovado (o gatilho preco_aprovado, quando sai a mensagem do Jean).
-- Pode rodar de novo: sim (CREATE OR REPLACE). Apaga dado: não. Os preços já gravados não mudam.
-- O que é:
--   1. "Pra sua clínica fica R$ 250" é oferta; o preço do concorrente, do procedimento, do aluguel e da multa, não.
--   2. "No mês que vem", "no Natal", "na Black Friday", "só agora", "no trimestre" e os parecidos são prazo a confirmar.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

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
    AND v > 0 AND NOT v = ANY (ml.precos_do_conhecimento(p_contato))
    -- A tabela pública da ml.conferir_venda.
    AND v NOT IN (299, 599, 269.1, 539.1, 2990, 5990, 3229.2, 6469.2, 999);
$fn$;

CREATE OR REPLACE FUNCTION ml.fala_de_prazo(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.sem_periodo_do_servico(p_texto) ~ ('\m(ate|vale|valem|valendo|valid[oa]s?|validade|prazo|termina\w*|acaba\w*|encerra\w*|expira\w*|vence\w*|limitad[oa]|ultimos? dias?|hoje|amanha|enquanto|por enquanto'
    || '|(essa|esta|nessa|nesta|desta|dessa) (semana|quinzena)|(esse|este|nesse|neste|deste|desse) mes|((por|em|durante|proxim[oa]s|primeir[oa]s|ultim[oa]s) )+(mais |so |apenas )?([0-9]+|dois|duas|tres|quatro|cinco|seis|sete|dez) (primeir[oa]s |proxim[oa]s )?(dias?|semanas?|horas?|mes(es)?)|(nas|nos) [0-9]* ?(proxim|primeir)[oa]s'
    || '|antes (do|da|de|que)|(primeir|proxim)[oa]s?( [0-9]+)? (mes|meses|semanas?|dias?|ano)|[0-9]+ primeiros|a partir de|depois (sobe|volta|passa)|promoc\w*|promocional|condic(ao|oes)|(so|somente|apenas) (dessa|desta|essa|esta) vez|oportunidade|lancamento'
    || '|(mes|semana|quinzena|trimestre|semestre|ano|dia) que vem|bimestre|trimestre|semestre|natal|pascoa|carnaval|reveillon|ano novo|(fim|final) (de|do) ano|feriado|black friday|(so|somente|apenas) agora|garanto|garantid[oa]'
    || '|janeiro|fevereiro|marco|abril|maio|junho|julho|agosto|setembro|outubro|novembro|dezembro|se (voce |voces )?(fechar|contratar|assinar)\w*)\M');
$fn$;
