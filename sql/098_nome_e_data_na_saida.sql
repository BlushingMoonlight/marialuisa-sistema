-- 098_nome_e_data_na_saida.sql — O nome e a data conferidos na saída (trava 80, DEC-290; o fluxo na seção 1.6 de
-- `docs/fluxo/negocios.md`). A conferência de saída do sql/075 já segurava o preço fora da tabela, o link fora do
-- arquivo, o marcador sobrando e o nome de outra marca; agora segura também o nome com que ela chama a pessoa e a data
-- ou a hora que não saíram do dado.
--
-- Quem usa: o 21, no nó "Conferir a saída", depois da Revisora e antes da fila (o 21 passa também o horário que a
--   pessoa pediu, para o servidor conferir de novo na agenda).
-- Pode rodar de novo: sim. DROP FUNCTION IF EXISTS e CREATE OR REPLACE.
-- O que é:
--   - ml.sem_acento: o texto em minúsculas e sem acento, para comparar.
--   - ml.horas_do_texto, ml.datas_do_texto, ml.dias_do_texto e ml.semana_do_texto: a hora ("às 10h", "10h30", "10:30"),
--     a data ("4/12", "4 de dezembro"), o dia ("dia 4") e o dia da semana ("na quinta") de um texto, num formato só.
--   - ml.nomes_chamados: o nome com que a resposta chama a pessoa ("Oi, Ana", "Bom dia Ana", "Ana, tudo bem?").
--   - ml.conferir_conhecimento_na_saida passa a ter 3 argumentos (o horário pedido, vazio por padrão) e segura também:
--       nome_fora_do_dado: o nome chamado não é o do contato no banco, nem o do CRM, nem uma palavra da conversa (o
--         que a pessoa escreveu e o que já saiu a ela), nem o do Jean, o da Maria ou o da marca;
--       data_fora_do_dado: a data, o dia ou o dia da semana não estão na conversa, nos horários que o servidor
--         ofereceu, na conferência do horário pedido nem na reserva do contato; a hora, também não no arquivo da marca
--         nem nos manuais do negócio e de vendas.
--     "Hoje", "amanhã" e a semana que vem não são conferidos. Com o <marca>.conhecimento desligado, nada muda.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. Os pedaços de um texto, num formato só
-- ---------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION ml.sem_acento(p text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT translate(lower(COALESCE(p, '')), 'áàâãäéèêëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc');
$fn$;
COMMENT ON FUNCTION ml.sem_acento(text) IS 'O texto em minúsculas e sem acento, para comparar (trava 80, DEC-290).';
REVOKE ALL ON FUNCTION ml.sem_acento(text) FROM PUBLIC;

-- A hora de relógio. Na resposta (p_fonte falso): depois de "às", "das", "pelas", "até as", "depois das", "antes das"
-- ou "a partir das", o número com o "h" ou os minutos, ou o número que fecha ali ("às 10", "das 9 às 18", "às 10 e
-- meia", "às 3 da tarde"); em qualquer lugar, "10h30" e "10:30". A quantidade e a duração ("até 3 profissionais", "em
-- até 12x", "respondo em 2h") não contam. Nas fontes (p_fonte verdadeiro), também qualquer "10h" e "10 horas", para
-- ler a hora que a pessoa escreveu solta ("quinta 10h"). "E meia" é :30; "da tarde" e "da noite" somam 12 à hora
-- menor que 12. Fica "H:MM", de 0:00 a 23:59.
CREATE OR REPLACE FUNCTION ml.horas_do_texto(p text, p_fonte boolean DEFAULT false)
RETURNS text[]
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(array_agg(DISTINCT x.hh || ':' || lpad(x.mm::text, 2, '0')), '{}') FROM (
    SELECT CASE WHEN m[5] IN ('tarde', 'noite') AND m[1]::int < 12 THEN m[1]::int + 12 ELSE m[1]::int END AS hh,
           COALESCE(NULLIF(m[2], ''), NULLIF(m[3], ''), CASE WHEN m[4] IS NOT NULL THEN '30' END, '0')::int AS mm
    FROM regexp_matches(ml.sem_acento(p),
      '(?:^|[^a-z0-9])(?:as|das|pelas|ate as|depois das|antes das|a partir das)\s+([0-9]{1,2})(?:\s*(?:h|hs|hrs|horas?)\s*([0-9]{2})?(?![0-9a-z])|:([0-9]{2})(?![0-9])|(?=\s*(?:$|[.,;!?)]|(?:as|a|e|ou|da|de|em)(?![a-z]))))(\s+e\s+meia)?(?:\s+d[ae]\s+(manha|tarde|noite))?', 'g') m
    UNION ALL
    SELECT m[1]::int, m[2]::int
    FROM regexp_matches(ml.sem_acento(p), '(?:^|[^0-9:])([0-9]{1,2})(?:h|:)([0-9]{2})(?![0-9])', 'g') m
    UNION ALL
    SELECT CASE WHEN m[3] IN ('tarde', 'noite') AND m[1]::int < 12 THEN m[1]::int + 12 ELSE m[1]::int END,
           COALESCE(NULLIF(m[2], ''), '0')::int
    FROM regexp_matches(ml.sem_acento(p), '(?:^|[^0-9:])([0-9]{1,2})\s*(?:h|hs|hrs|horas?)(?![a-z])\s*([0-9]{2})?(?:\s+d[ae]\s+(manha|tarde|noite))?', 'g') m
    WHERE p_fonte
  ) x
  WHERE x.hh BETWEEN 0 AND 23 AND x.mm BETWEEN 0 AND 59;
$fn$;
COMMENT ON FUNCTION ml.horas_do_texto(text, boolean) IS 'As horas de relógio de um texto, como H:MM (trava 80, DEC-290); a quantidade e a duração não contam na resposta; nas fontes, também a hora solta.';
REVOKE ALL ON FUNCTION ml.horas_do_texto(text, boolean) FROM PUBLIC;

-- A data com o mês: "4/12", "04/12/2026", "4 de dezembro". A fração ("1/2 hora", "2/3 do valor") e o "24/7" não
-- contam. Fica "D/M".
CREATE OR REPLACE FUNCTION ml.datas_do_texto(p text)
RETURNS text[]
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(array_agg(DISTINCT x.d || '/' || x.m), '{}') FROM (
    SELECT m[1]::int AS d, m[2]::int AS m
    FROM regexp_matches(ml.sem_acento(p), '(?:^|[^0-9/])([0-9]{1,2})/([0-9]{1,2})(?:/[0-9]{2,4})?(?![0-9/])(?!\s*(?:hora|dia|semana|mes|parte|do|da|de)(?![a-z]))', 'g') m
    WHERE m[1] || '/' || m[2] <> '24/7'
    UNION ALL
    SELECT m[1]::int, array_position(ARRAY['janeiro', 'fevereiro', 'marco', 'abril', 'maio', 'junho', 'julho', 'agosto',
                                            'setembro', 'outubro', 'novembro', 'dezembro'], m[2])
    FROM regexp_matches(ml.sem_acento(p), '(?:^|[^0-9])([0-9]{1,2})\s+de\s+(janeiro|fevereiro|marco|abril|maio|junho|julho|agosto|setembro|outubro|novembro|dezembro)', 'g') m
  ) x
  WHERE x.d BETWEEN 1 AND 31 AND x.m BETWEEN 1 AND 12;
$fn$;
COMMENT ON FUNCTION ml.datas_do_texto(text) IS 'As datas com o mês de um texto, como D/M (trava 80, DEC-290).';
REVOKE ALL ON FUNCTION ml.datas_do_texto(text) FROM PUBLIC;

-- O dia sem o mês: "dia 4". Fica "D".
CREATE OR REPLACE FUNCTION ml.dias_do_texto(p text)
RETURNS text[]
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(array_agg(DISTINCT m[1]::int::text), '{}')
  FROM regexp_matches(ml.sem_acento(p), '(?:^|[^a-z0-9])dia\s+([0-9]{1,2})(?![0-9/])', 'g') m
  WHERE m[1]::int BETWEEN 1 AND 31;
$fn$;
COMMENT ON FUNCTION ml.dias_do_texto(text) IS 'Os dias sem o mês de um texto ("dia 4"), como D (trava 80, DEC-290).';
REVOKE ALL ON FUNCTION ml.dias_do_texto(text) FROM PUBLIC;

-- O dia da semana. Na resposta (p_marcado), só o que marca um dia: "na quinta", "nesta sexta", "pra segunda", "no
-- sábado", "próxima terça"; "na segunda vez" e "a segunda etapa" não contam. Nas fontes, qualquer um.
CREATE OR REPLACE FUNCTION ml.semana_do_texto(p text, p_marcado boolean DEFAULT true)
RETURNS text[]
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(array_agg(DISTINCT m[1]), '{}')
  FROM regexp_matches(ml.sem_acento(p),
    CASE WHEN p_marcado
      THEN '(?:^|[^a-z])(?:na|no|nesta|neste|nessa|nesse|pra|para|proxima|proximo|ate|toda|todo)\s+(segunda|terca|quarta|quinta|sexta|sabado|domingo)(?!\s+(?:vez|etapa|parte|opcao|mensagem|reuniao|fase|pagina|via|conversa|pergunta|semana)\M)(?![a-z])'
      ELSE '(?:^|[^a-z])(segunda|terca|quarta|quinta|sexta|sabado|domingo)(?![a-z])' END, 'g') m;
$fn$;
COMMENT ON FUNCTION ml.semana_do_texto(text, boolean) IS 'Os dias da semana de um texto, sem acento e sem o "-feira" (trava 80, DEC-290).';
REVOKE ALL ON FUNCTION ml.semana_do_texto(text, boolean) FROM PUBLIC;

-- O nome com que a resposta chama a pessoa: depois de "oi", "olá", "bom dia", "boa tarde", "boa noite", "obrigada",
-- "valeu" ou "prazer" (com ou sem vírgula), fechado por pontuação ou pelo fim ("Oi, Ana!", "Bom dia Ana,"), ou no
-- começo da frase, antes de ", tudo bem" e da saudação. Só a palavra com maiúscula, fora da lista de palavras comuns
-- ("Entendi", "Opa", "Ok"); vem sem acento e em minúsculas.
CREATE OR REPLACE FUNCTION ml.nomes_chamados(p text)
RETURNS text[]
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(array_agg(DISTINCT ml.sem_acento(x.n)), '{}') FROM (
    SELECT m[1] AS n
    FROM regexp_matches(COALESCE(p, ''),
      '(?:^|[^[:alpha:]])(?:[Oo]i|[Oo]l[áa]|[Bb]om dia|[Bb]oa tarde|[Bb]oa noite|[Oo]brigad[ao]|[Vv]aleu|[Pp]razer)(?:,\s*|\s+)([[:upper:]][[:lower:]]+)(?=\s*(?:[,!?.]|$))', 'g') m
    UNION ALL
    SELECT m[1]
    FROM regexp_matches(COALESCE(p, ''),
      '(?:^|[.!?]\s+)([[:upper:]][[:lower:]]+),\s*(?:tudo bem|td bem|tudo certo|bom dia|boa tarde|boa noite)', 'g') m
  ) x
  WHERE ml.sem_acento(x.n) NOT IN ('oi', 'ola', 'obrigado', 'obrigada', 'valeu', 'prazer', 'tudo', 'td', 'que', 'como',
    'pessoal', 'gente', 'aqui', 'sim', 'entao', 'voce', 'vc', 'senhor', 'senhora', 'sr', 'sra', 'dr', 'dra', 'doutor',
    'doutora', 'tambem', 'mais', 'muito', 'muita', 'pela', 'pelo', 'de', 'em', 'novamente', 'desculpe', 'perdao', 'claro',
    'certo', 'otimo', 'perfeito', 'combinado', 'beleza', 'ok', 'opa', 'ei', 'ah', 'entendi', 'show', 'legal', 'pronto',
    'feito', 'nossa', 'imagina', 'anotado', 'excelente', 'maravilha', 'bom', 'boa', 'sou', 'meu', 'minha', 'fico', 'ate',
    'abraco', 'poxa', 'puxa', 'equipe', 'certinho', 'isso', 'exato', 'verdade', 'oba', 'eba');
$fn$;
COMMENT ON FUNCTION ml.nomes_chamados(text) IS 'O nome com que a resposta chama a pessoa, sem acento (trava 80, DEC-290).';
REVOKE ALL ON FUNCTION ml.nomes_chamados(text) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. A conferência de saída, com o nome e a data (trava 80)
-- ---------------------------------------------------------------------------------------------------------------
-- A de 2 argumentos (sql/075) sai: a nova tem o horário pedido como terceiro, vazio por padrão, e as duas juntas
-- deixariam a chamada de 2 argumentos ambígua.
DROP FUNCTION IF EXISTS ml.conferir_conhecimento_na_saida(bigint, text);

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
COMMENT ON FUNCTION ml.conferir_conhecimento_na_saida(bigint, text, text) IS 'Workflow 21, depois da Revisora e antes da fila: com o <marca>.conhecimento ligado, o valor em reais só da tabela, o link só do arquivo, nenhum marcador sobrando, nenhuma outra marca do Jean, o nome com que chama a pessoa e a data e a hora só do dado; o que falha não sai e vai ao Jean (trava 80, DEC-258, DEC-290).';
REVOKE ALL ON FUNCTION ml.conferir_conhecimento_na_saida(bigint, text, text) FROM PUBLIC;
