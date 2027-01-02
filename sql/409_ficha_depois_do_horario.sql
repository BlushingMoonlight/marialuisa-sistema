-- 409_ficha_depois_do_horario.sql — O que a pessoa diz depois de dar o dia e a hora entra na ficha de passagem e chega ao Jean (DEC-670; trava 90).
-- Quem usa: o workflow 21 ("Gravar a resposta", pela ml.gravar_ficha).
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: não. Nada sai a contato ao rodar e nada liga.
-- O que é: no treino, a condição que aparecia depois do horário ("só se for presencial", "só vou se a visita não for cobrada") se perdia: a ficha só
-- valia na hora do pedido, e o mesmo horário escrito de outro jeito avisava "o horário mudou". Agora o mesmo dia e hora, mesmo com outras
-- palavras, atualiza a ficha. Função recriada a partir da última versão: gravar_ficha (084).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.fichas_passagem ADD COLUMN IF NOT EXISTS acrescimos integer NOT NULL DEFAULT 0;
COMMENT ON COLUMN ml.fichas_passagem.acrescimos IS 'Quantas vezes o Jean foi avisado de algo que a pessoa disse depois do horário; até 2 (DEC-670).';

-- O mesmo horário, com outras palavras? Na dúvida, não: cada texto tem de trazer uma hora só e um dia só, e a hora, o dia da semana, a data, o mês
-- e a semana ("hoje", "que vem", "outra semana") têm de bater. Palavra de mudança (mudou, não dá, desmarcou) nunca é o mesmo horário.
CREATE OR REPLACE FUNCTION ml.mesmo_horario(p_a text, p_b text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH t AS (
    SELECT o, translate(lower(COALESCE(x, '')), 'áàâãéêíóôõúç', 'aaaaeeiooouc') AS s FROM unnest(ARRAY[p_a, p_b]) WITH ORDINALITY u(x, o)),
  x AS (
    SELECT t.o, t.s,
      -- A hora em minutos, com "da tarde" e "da noite" somando 12; "às 19", sem o h, também é hora.
      ARRAY(SELECT DISTINCT (CASE WHEN m[1]::int BETWEEN 1 AND 11 AND t.s ~ '\m(tarde|noite)\M' THEN m[1]::int + 12 ELSE m[1]::int END) * 60
                   + CASE WHEN m[2] IS NOT NULL THEN m[2]::int WHEN t.s ~ '\d\s*(h|hs|horas)?\s*e meia' THEN 30 ELSE 0 END
            FROM regexp_matches(t.s, '(\d{1,2})\s*(?:horas?|hs?|:)(?:\s*([0-5]\d)(?![\d/])\s*h?)?', 'g') m
            UNION SELECT m[1]::int * 60 FROM regexp_matches(t.s, '\m(?:as|a partir das|pras|ate)\s+(\d{1,2})(?!\s*[\dh:/])', 'g') m) AS horas,
      ARRAY(SELECT DISTINCT m[1] FROM regexp_matches(t.s, '\m(domingo|segunda|terca|quarta|quinta|sexta|sabado)', 'g') m) AS semana,
      ARRAY(SELECT DISTINCT m[1]::int FROM regexp_matches(t.s, '(?:\mdia\s+|\m(?=\d{1,2}/\d))(\d{1,2})', 'g') m) AS dia,
      ARRAY(SELECT DISTINCT m[1]::int FROM regexp_matches(t.s, '\d{1,2}/(\d{1,2})', 'g') m) AS mes,
      ARRAY(SELECT DISTINCT m[1] FROM regexp_matches(t.s,
        '\m(hoje|amanha|que vem|proxim[ao]|seguinte|outr[ao]s? (?:semana|dia|data|hora|horario|segunda|terca|quarta|quinta|sexta|sabado|domingo))', 'g') m ORDER BY 1) AS quando,
      t.s ~ '\m(mud|desmarc|cancel|remarc|reagend|adi[ao]|antecip|transfer|troc|desist|em vez|ao inves|melhor (as|na|no|em)|nao (da|pode|posso|vai|vou|consegue|consigo|quer|serve|rola)\M|meio.?dia|as (uma|duas|tres|quatro|cinco|seis|sete|oito|nove|dez|onze|doze)\M)' AS mudou
    FROM t)
  SELECT a.s = b.s OR (NOT a.mudou AND NOT b.mudou AND cardinality(a.horas) = 1 AND a.horas = b.horas
         AND cardinality(a.semana) <= 1 AND cardinality(b.semana) <= 1 AND (a.semana = b.semana OR a.semana = '{}' OR b.semana = '{}')
         AND cardinality(a.dia) <= 1 AND cardinality(b.dia) <= 1 AND (a.dia = b.dia OR a.dia = '{}' OR b.dia = '{}')
         AND cardinality(a.mes) <= 1 AND cardinality(b.mes) <= 1 AND (a.mes = b.mes OR a.mes = '{}' OR b.mes = '{}')
         AND a.quando = b.quando
         AND (a.semana <> '{}' AND b.semana <> '{}' OR a.dia <> '{}' AND b.dia <> '{}'))
  FROM x a, x b WHERE a.o = 1 AND b.o = 2
$fn$;
COMMENT ON FUNCTION ml.mesmo_horario(text, text) IS 'O próximo passo de duas fichas fala do mesmo dia e da mesma hora, mesmo com outras palavras? (DEC-670). Na dúvida, não.';
REVOKE ALL ON FUNCTION ml.mesmo_horario(text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.gravar_ficha(p_contato bigint, p_estado text, p_dor text, p_orcamento text,
                                           p_quem_decide text, p_objecoes text, p_proximo_passo text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k  ml.contatos;
  mi ml.missoes;
  t  text[];
  v_id bigint;
  v_sd boolean;
  v_so boolean;
  a  ml.fichas_passagem;
BEGIN
  t := ARRAY(SELECT NULLIF(left(btrim(regexp_replace(COALESCE(x, ''), '\s+', ' ', 'g')), 200), '')
             FROM unnest(ARRAY[p_dor, p_orcamento, p_quem_decide, p_objecoes, p_proximo_passo]) WITH ORDINALITY u(x, o) ORDER BY o);
  IF p_contato IS NULL OR p_estado IS DISTINCT FROM 'lead' OR t[5] IS NULL THEN RETURN NULL; END IF;
  -- Saúde e vida pessoal ficam fora da ficha (DEC-270, L-013, trava 90): a dor e as objeções com uma palavra da lista
  -- da trava 53 não são gravadas nem vão no aviso; o Jean lê a conversa, se precisar.
  -- No aviso, o que ficou de fora diz "fica só na conversa", e não "não sei".
  v_sd := ml.nota_sensivel(t[1]);
  v_so := ml.nota_sensivel(t[4]);
  IF v_sd THEN t[1] := NULL; END IF;
  IF v_so THEN t[4] := NULL; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- Na prospecção, e na secretária para quem chegou por indicação para a AVX ou o RXSync (DEC-141).
  -- Também no acompanhamento depois da missão (DEC-184).
  IF NOT FOUND OR NOT (mi.papel = 'prospeccao' OR (mi.papel = 'secretaria' AND k.negocio_interesse IS NOT NULL))
     OR NOT (k.ativo OR ml.acompanhamento_aberto(k.id) IS NOT NULL) OR k.estado = 'saiu' THEN RETURN NULL; END IF;
  -- O horário aceito é a reunião marcada, o fim do acompanhamento dela: daí em diante o passo é do Jean (DEC-184).
  PERFORM ml.marcar_reuniao_pela_ficha(k.id);
  DELETE FROM ml.fichas_passagem WHERE criada_em < now() - interval '6 months';
  SELECT id INTO v_id FROM ml.fichas_passagem WHERE contato_id = k.id AND criada_em > now() - interval '24 hours' ORDER BY id DESC LIMIT 1;
  IF v_id IS NOT NULL THEN
    SELECT f.* INTO a FROM ml.fichas_passagem f WHERE f.id = v_id;
    -- O mesmo horário (DEC-670): a ficha guarda o que a pessoa disse depois. O Jean é avisado se quem decide, as objeções ou o próximo passo
    -- mudou, até 2 vezes por ficha; o resto entra em silêncio, como antes.
    IF ml.mesmo_horario(a.proximo_passo, t[5]) THEN
      UPDATE ml.fichas_passagem SET dor = COALESCE(t[1], dor), orcamento = COALESCE(t[2], orcamento),
        quem_decide = COALESCE(t[3], quem_decide), objecoes = COALESCE(t[4], objecoes), proximo_passo = t[5] WHERE id = v_id;
      IF a.acrescimos >= 2 OR (lower(COALESCE(t[4], a.objecoes, '')) = lower(COALESCE(a.objecoes, ''))
         AND lower(COALESCE(t[3], a.quem_decide, '')) = lower(COALESCE(a.quem_decide, ''))
         AND lower(t[5]) = lower(a.proximo_passo)) THEN RETURN NULL; END IF;
      UPDATE ml.fichas_passagem SET acrescimos = acrescimos + 1 WHERE id = v_id;
      SELECT ARRAY[f.dor, f.orcamento, f.quem_decide, f.objecoes, f.proximo_passo] INTO t FROM ml.fichas_passagem f WHERE f.id = v_id;
      RETURN jsonb_build_object('aviso', CASE WHEN mi.papel = 'secretaria' THEN 'ficha_secretaria' ELSE 'ficha_de_passagem' END, 'missao_id', mi.id, 'detalhe',
        'o horário é o mesmo, e a pessoa disse mais. Quem decide, ' || COALESCE(t[3], 'não sei') || '. As objeções, '
        || COALESCE(t[4], CASE WHEN v_so THEN 'ficam só na conversa' ELSE 'nenhuma' END) || '. O próximo passo, ' || t[5]);
    END IF;
    UPDATE ml.fichas_passagem SET dor = COALESCE(t[1], dor), orcamento = COALESCE(t[2], orcamento),
      quem_decide = COALESCE(t[3], quem_decide), objecoes = COALESCE(t[4], objecoes), proximo_passo = t[5] WHERE id = v_id;
    SELECT ARRAY[f.dor, f.orcamento, f.quem_decide, f.objecoes, t[5]] INTO t FROM ml.fichas_passagem f WHERE f.id = v_id;
    RETURN jsonb_build_object('aviso', CASE WHEN mi.papel = 'secretaria' THEN 'ficha_secretaria' ELSE 'ficha_de_passagem' END, 'missao_id', mi.id, 'detalhe',
      'o horário mudou. A dor, ' || COALESCE(t[1], CASE WHEN v_sd THEN 'fica só na conversa' ELSE 'não sei' END) || '. O orçamento, ' || COALESCE(t[2], 'não sei') || '. Quem decide, '
      || COALESCE(t[3], 'não sei') || '. As objeções, ' || COALESCE(t[4], CASE WHEN v_so THEN 'ficam só na conversa' ELSE 'nenhuma' END) || '. O próximo passo, ' || t[5]);
  END IF;
  INSERT INTO ml.fichas_passagem (missao_id, contato_id, dor, orcamento, quem_decide, objecoes, proximo_passo)
  VALUES (mi.id, k.id, t[1], t[2], t[3], t[4], t[5]);
  RETURN jsonb_build_object('aviso', CASE WHEN mi.papel = 'secretaria' THEN 'ficha_secretaria' ELSE 'ficha_de_passagem' END, 'missao_id', mi.id, 'detalhe',
    'a dor, ' || COALESCE(t[1], CASE WHEN v_sd THEN 'fica só na conversa' ELSE 'não sei' END) || '. O orçamento, ' || COALESCE(t[2], 'não sei') || '. Quem decide, '
    || COALESCE(t[3], 'não sei') || '. As objeções, ' || COALESCE(t[4], CASE WHEN v_so THEN 'ficam só na conversa' ELSE 'nenhuma' END) || '. O próximo passo, ' || t[5]);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_ficha(bigint, text, text, text, text, text, text) IS 'Workflow 21: a ficha de passagem quando o lead aceita um horário (na prospecção, na indicação e no acompanhamento), com a reunião marcada no CRM (DEC-137, DEC-141, DEC-184); o que a pessoa diz depois do horário entra na mesma ficha, com até 2 avisos ao Jean (DEC-670); a dor e as objeções com dado de saúde ou de vida pessoal não são gravadas (DEC-270, trava 90).';
REVOKE ALL ON FUNCTION ml.gravar_ficha(bigint, text, text, text, text, text, text) FROM PUBLIC;
