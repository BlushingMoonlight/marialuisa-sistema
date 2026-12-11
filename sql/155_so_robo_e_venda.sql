-- 155: "só um robô respondeu", a coisa do desconto da conferência de venda e o soltar para quem saiu (DEC-370, DEC-371
-- e DEC-372).
-- O que é:
-- 1. O "só um robô respondeu" (DEC-370): a coluna contatos.so_robo_em, gravada pelo 21 quando a IA diz que a resposta
--    do contato é automática (ausência, menu de atendimento, robô de outra empresa), pela ml.marcar_so_robo; na
--    prospecção, os retornos dela para aquele contato param (nada mais a frio por iniciativa dela; a missão que o Jean
--    criar fica fora, DEC-342). A ml.so_robo_respondeu(contato) é a pergunta que outra regra pode chamar.
-- 2. A coisa do desconto (DEC-371, sobre o sql/136): a coisa escrita antes ("Setup com 50% off"), com número ("no 1º
--    mês", "nas 3 primeiras mensalidades"), a frase do Jean com duas condições (cada número com a coisa dele) e o "de
--    jeito nenhum" e o "proibido" na negação (ml.coisa_do_desconto, ml.condicao_na_mesma_coisa,
--    ml.condicao_autorizada, ml.texto_autorizado).
-- 3. O soltar para quem saiu (DEC-372, sobre o sql/134): a ml.soltar_mensagem recusa, com o motivo, a mensagem de quem
--    pediu para sair, de quem foi bloqueado e de quem está na lista "não responder"; o 17 diz o motivo em frase de gente.
-- Quem usa: o 21 (ml.marcar_so_robo), o 22 e a Revisora (a conferência de venda), o 12 e o 17 (ml.soltar_mensagem).
-- Pode rodar de novo: sim (ADD COLUMN IF NOT EXISTS, CREATE OR REPLACE).
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. Só um robô respondeu (DEC-370)
-- ---------------------------------------------------------------------------------------------------------------

ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS so_robo_em timestamptz;
COMMENT ON COLUMN ml.contatos.so_robo_em IS 'Quando a IA do 21 viu que a resposta do contato era automática (ausência, menu de atendimento, robô de outra empresa): na prospecção, nada mais a frio por iniciativa dela (DEC-370).';

-- A pergunta: este contato só teve resposta de robô? Para outra regra chamar (a iniciativa dela na prospecção).
CREATE OR REPLACE FUNCTION ml.so_robo_respondeu(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT k.so_robo_em IS NOT NULL FROM ml.contatos k WHERE k.id = p_contato), false);
$fn$;
COMMENT ON FUNCTION ml.so_robo_respondeu(bigint) IS 'O contato só teve resposta automática (o sinal so_robo do 21): na prospecção, nada mais a frio por iniciativa dela (DEC-370).';
REVOKE ALL ON FUNCTION ml.so_robo_respondeu(bigint) FROM PUBLIC;

-- O 21 grava o sinal. Na prospecção: os retornos dela para esse contato param, e o retorno que estava na fila sai
-- dela. O recado do Jean e a missão que ele criar não mudam (DEC-342). Volta se marcou agora.
CREATE OR REPLACE FUNCTION ml.marcar_so_robo(p_contato bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_papel text;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  IF k.so_robo_em IS NULL THEN UPDATE ml.contatos SET so_robo_em = now() WHERE id = k.id; END IF;
  SELECT mi.papel INTO v_papel FROM ml.missoes mi WHERE mi.id = k.missao_id;
  IF v_papel = 'prospeccao' THEN
    UPDATE ml.relacoes SET retornos_parados = true, retorno_em = NULL WHERE contato_id = k.id AND NOT retornos_parados;
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'so_robo'
    WHERE contato_id = k.id AND retorno AND estado IN ('na_fila', 'retida');
  END IF;
  RETURN k.so_robo_em IS NULL;
END
$fn$;
COMMENT ON FUNCTION ml.marcar_so_robo(bigint) IS 'Workflow 21: grava que só um robô respondeu e, na prospecção, para os retornos dela para o contato e tira da fila o retorno que estava lá (DEC-370).';
REVOKE ALL ON FUNCTION ml.marcar_so_robo(bigint) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. A coisa do desconto (DEC-371)
-- ---------------------------------------------------------------------------------------------------------------

-- O texto do jeito de comparar a coisa: o plural sai, o "1º", "1a" e "primeira" viram "primeiro", os números por
-- extenso viram algarismos, e o setup, a implantação, a adesão e a instalação viram "setup". p_texto já vem
-- simplificado (só letras sem acento, números e % $ , .).
CREATE OR REPLACE FUNCTION ml.texto_da_coisa(p_texto text)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE t text := ' ' || COALESCE(p_texto, '') || ' ';
BEGIN
  t := regexp_replace(t, '\m(mes|meses)\M', 'mes', 'g');
  t := regexp_replace(t, '\m(mensalidades)\M', 'mensalidade', 'g');
  t := regexp_replace(t, '\m(implantacao|implantacoes|adesao|adesoes|instalacao|instalacoes|setups)\M', 'setup', 'g');
  t := regexp_replace(t, '\m(primeiras|primeiros)\M', 'primeiro', 'g');
  t := regexp_replace(t, '\m(1o|1a|primeira)\M', 'primeiro', 'g');
  t := regexp_replace(t, '\m1 (mes|mensalidade|ano|parcela|boleto)\M', 'primeiro \1', 'g');
  t := regexp_replace(t, '\m(dois|duas)\M', '2', 'g');
  t := regexp_replace(t, '\mtres\M', '3', 'g');
  t := regexp_replace(t, '\mquatro\M', '4', 'g');
  t := regexp_replace(t, '\mcinco\M', '5', 'g');
  t := regexp_replace(t, '\mseis\M', '6', 'g');
  t := regexp_replace(t, '\m(anos)\M', 'ano', 'g');
  t := regexp_replace(t, '\m(parcelas)\M', 'parcela', 'g');
  RETURN t;
END
$fn$;
COMMENT ON FUNCTION ml.texto_da_coisa(text) IS 'O texto do jeito de comparar a coisa do desconto: sem plural, "primeiro" para 1º e primeira, números por extenso em algarismos, e o setup para a implantação, a adesão e a instalação (DEC-371).';
REVOKE ALL ON FUNCTION ml.texto_da_coisa(text) FROM PUBLIC;

-- A coisa do desconto em volta de um trecho (o número ou o trecho de condição da mensagem): primeiro a que vem logo
-- depois ("50% off no setup", "desconto de 10% no primeiro mes", "nas 3 primeiro mensalidade"), senão a que vem logo
-- antes ("setup com 50% off"). Nulo quando não diz coisa ou diz "em tudo". p_texto já passou pela ml.texto_da_coisa;
-- p_trecho é padrão.
CREATE OR REPLACE FUNCTION ml.coisa_do_desconto(p_texto text, p_trecho text)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v text; v_depois text; v_antes text;
  v_nada text[] := ARRAY['tudo', 'geral', 'total', 'todo', 'toda', 'qualquer', 'cada', 'vez', 'cima', 'troca', 'voce', 'voce',
                         'ela', 'ele', 'eles', 'elas', 'clinica', 'cliente', 'pode', 'dar', 'dou', 'consigo', 'faco', 'fazer',
                         'oferecer', 'ofereca', 'libera', 'liberar', 'ate', 'so', 'mas', 'que', 'pra', 'para', 'nao', 'com',
                         'equipe', 'jean', 'maria', 'oferta', 'condicao', 'desconto', 'abatimento', 'off', 'promocao'];
BEGIN
  v_depois := substring(p_texto FROM p_trecho || '.*$');
  IF v_depois IS NOT NULL THEN
    v := substring(v_depois FROM
      '^(?:[0-9a-z%$.,]+ ){0,4}?(?:[0-9a-z%$.,]* )?(?:desconto|abatimento|off)(?: de [0-9][0-9.,]* ?%?)? (?:no|na|nos|nas|em|do|da|dos|das|sobre|pro|pra|para) (?:o |a |os |as )?((?:primeiro |segundo |terceiro |[0-9]+ primeiro |[0-9]+ )?[a-z]{3,})\M');
    IF v IS NULL THEN
      v := substring(v_depois FROM
        '^[^a-z]*(?:de |do |da )?(?:desconto|abatimento|off)? ?(?:no|na|nos|nas|em|sobre|pro|pra|para) (?:o |a |os |as )?((?:primeiro |segundo |terceiro |[0-9]+ primeiro |[0-9]+ )?[a-z]{3,})\M');
    END IF;
  END IF;
  IF v IS NULL THEN
    v_antes := substring(p_texto FROM '^(.*?)' || p_trecho);
    v := substring(COALESCE(v_antes, '') FROM
      '((?:primeiro |segundo |terceiro |[0-9]+ primeiro )?[a-z]{3,})[,.]?(?: (?:com|a|de|tem|fica com|sai com|sai|fica|por|no|na|em))? $');
  END IF;
  IF v IS NULL OR split_part(v, ' ', array_length(string_to_array(v, ' '), 1)) = ANY (v_nada) THEN RETURN NULL; END IF;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.coisa_do_desconto(text, text) IS 'A coisa em que vale o desconto em volta de um trecho: a de depois ("50% off no setup"), senão a de antes ("setup com 50% off"); com o número ("primeiro mes"); nula quando vale para tudo (DEC-371).';
REVOKE ALL ON FUNCTION ml.coisa_do_desconto(text, text) FROM PUBLIC;

-- A coisa de uma frase do Jean (a primeira condição dela), para quem já usava (sobre a do sql/136).
CREATE OR REPLACE FUNCTION ml.objeto_da_condicao(p_frase text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.coisa_do_desconto(ml.texto_da_coisa(p_frase), '(?:[0-9][0-9.,]* ?%? ?(?:de )?)?(?:desconto|abatimento|off)');
$fn$;
COMMENT ON FUNCTION ml.objeto_da_condicao(text) IS 'A coisa em que vale a primeira condição de uma frase do Jean (DEC-367, DEC-371).';
REVOKE ALL ON FUNCTION ml.objeto_da_condicao(text) FROM PUBLIC;

-- A mensagem diz a coisa da condição do Jean (sobre a do sql/136). A do Jean é a do número dele (p_n), na frase com
-- duas condições cada número tem a sua; a da mensagem é a que ela liga ao trecho, e precisa ser a mesma. Sem coisa
-- ligada na mensagem, a do Jean aparece perto do trecho (até 6 palavras). Sem coisa na frase dele, vale.
CREATE OR REPLACE FUNCTION ml.condicao_na_mesma_coisa(p_texto text, p_trecho text, p_frase text, p_n numeric)
RETURNS boolean
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  f text := ml.texto_da_coisa(p_frase);
  t text := ml.texto_da_coisa(p_texto);
  tr text := btrim(ml.texto_da_coisa(p_trecho));
  v_obj text; v_dela text;
BEGIN
  v_obj := CASE WHEN p_n IS NULL THEN ml.coisa_do_desconto(f, '(?:[0-9][0-9.,]* ?%? ?(?:de )?)?(?:desconto|abatimento|off)')
                ELSE ml.coisa_do_desconto(f, '\m' || replace(p_n::text, '.', ',') || '\M') END;
  IF v_obj IS NULL THEN RETURN true; END IF;
  v_dela := ml.coisa_do_desconto(t, tr);
  IF v_dela IS NOT NULL THEN RETURN v_dela = v_obj; END IF;
  RETURN t ~ (tr || '( [a-z0-9%$,.]+){0,6} ' || v_obj || '\M')
      OR t ~ ('\m' || v_obj || '[,.]?( [a-z0-9%$,.]+){0,6} ' || tr);
END
$fn$;
COMMENT ON FUNCTION ml.condicao_na_mesma_coisa(text, text, text, numeric) IS 'A mensagem diz a mesma coisa da condição do Jean, a do número dele: a que ela liga ao trecho, ou, sem coisa ligada, a dele por perto; sem coisa na frase dele, vale (DEC-367, DEC-371).';
REVOKE ALL ON FUNCTION ml.condicao_na_mesma_coisa(text, text, text, numeric) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.condicao_na_mesma_coisa(p_texto text, p_trecho text, p_frase text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.condicao_na_mesma_coisa(p_texto, p_trecho, p_frase, NULL::numeric);
$fn$;
COMMENT ON FUNCTION ml.condicao_na_mesma_coisa(text, text, text) IS 'A mesma coisa, sem o número do Jean (DEC-367, DEC-371).';
REVOKE ALL ON FUNCTION ml.condicao_na_mesma_coisa(text, text, text) FROM PUBLIC;

-- A condição autorizada (sobre a do sql/136): o mesmo de lá, com a coisa do número dele, e o "de jeito nenhum" e o
-- "proibido" na negação.
CREATE OR REPLACE FUNCTION ml.condicao_autorizada(p_texto text, p_condicao text)
RETURNS boolean
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  t       text := ' ' || regexp_replace(ml.simplificar(COALESCE(p_texto, '')), '[^a-z0-9%$,.]+', ' ', 'g') || ' ';
  v_fr    text[];
  v_m     text;
  v_mre   text;
  v_pal   text;
  v_n     numeric;
  v_ok    boolean;
  v_un    text;
  v_meio  text;
  v_achou int := 0;
BEGIN
  -- As frases do Jean, sem as que negam ("desconto não", "nunca dê grátis", "de jeito nenhum", "proibido").
  SELECT COALESCE(array_agg(' ' || regexp_replace(f, '[^a-z0-9%$,.]+', ' ', 'g') || ' '), '{}') INTO v_fr
  FROM regexp_split_to_table(ml.simplificar(COALESCE(p_condicao, '')), '[.;!?]( |$)|\n') AS f
  WHERE f !~ '\m(nao|nunca|nem|jamais|sem desconto|sem abatimento|de jeito nenhum|proibid[oa]s?)\M' AND btrim(f) <> '';
  FOR v_m IN SELECT btrim(x[1]) FROM regexp_matches(t,
      '( (?:desconto|abatimento)(?: [a-z]+){0,3} [0-9][0-9.,]*%?| [0-9][0-9.,]* ?%?(?: [a-z]+){0,2} (?:de )?(?:desconto|abatimento)| (?:faco|consigo fazer|deixo) por [0-9][0-9.,]*| (?:primeiro|1o|1) mes(?: [a-z]+)? (?:gratis|de graca)| (?:[0-9]+|dois|tres|quatro|seis) meses (?:gratis|de graca)| [0-9]+ dias (?:gratis|de graca)| (?:sai|fica|e|eh) de graca| isent[oa]| [0-9]+ ?% off| metade do (?:preco|valor))',
      'g') AS x LOOP
    v_achou := v_achou + 1;
    v_mre := regexp_replace(v_m, '([.$%,()|*+?\\^{}\[\]])', '\\\1', 'g');
    v_pal := CASE WHEN v_m ~ '(desconto|abatimento|off)' THEN '(desconto|abatimento|off)'
                  WHEN v_m ~ '(faco|deixo|consigo)' THEN '(por|fica|sai|faco|faz|fazer|deixo)'
                  WHEN v_m ~ 'metade' THEN '(metade)'
                  ELSE '(gratis|de graca|isent[oa]|sem (a )?taxa)' END;
    IF cardinality(ml.numeros_do_texto(v_m)) = 0 THEN
      v_ok := EXISTS (SELECT 1 FROM unnest(v_fr) f WHERE position(' ' || v_m || ' ' IN f) > 0
                        AND ml.condicao_na_mesma_coisa(t, v_mre, f, NULL::numeric));
    ELSE
      v_ok := true;
      v_meio := CASE WHEN v_pal LIKE '(desconto%' THEN '( (?!(?:e|com|dias?|mes|meses|anos?)\M)[a-z]+)' ELSE '( [a-z]+)' END;
      FOREACH v_n IN ARRAY ml.numeros_do_texto(v_m) LOOP
        v_un := CASE WHEN v_m ~ ('\m' || replace(v_n::text, '.', ',') || '\M ?%') THEN ' ?%' ELSE '(?! ?%)' END;
        v_ok := v_ok AND EXISTS (
          SELECT 1 FROM unnest(v_fr) f
          WHERE (f ~ ('\m' || replace(v_n::text, '.', ',') || '\M' || v_un || v_meio || '{0,3} ' || v_pal)
                 OR f ~ (v_pal || v_meio || '{0,2} ' || replace(v_n::text, '.', ',') || '\M' || v_un
                         || CASE WHEN v_pal LIKE '(desconto%' THEN '(?! ?(?:dias?|mes|meses|anos?)\M)' ELSE '' END))
            AND ml.condicao_na_mesma_coisa(t, v_mre, f, CASE WHEN v_pal LIKE '(desconto%' THEN v_n END));
      END LOOP;
    END IF;
    IF NOT v_ok THEN RETURN false; END IF;
  END LOOP;
  RETURN v_achou > 0;
END
$fn$;
COMMENT ON FUNCTION ml.condicao_autorizada(text, text) IS 'A mensagem repete uma condição que o Jean disse ou aprovou a este contato: cada trecho dela está numa frase dele sem negação, o mesmo número junto da mesma palavra, e na mesma coisa do número dele (DEC-345, DEC-367, DEC-371).';
REVOKE ALL ON FUNCTION ml.condicao_autorizada(text, text) FROM PUBLIC;

-- O que o Jean escreveu para esta conversa, sem as frases que negam (sobre a do sql/136): também o "de jeito nenhum"
-- e o "proibido".
CREATE OR REPLACE FUNCTION ml.texto_autorizado(p_contato bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT string_agg(f, E'\n')
    FROM regexp_split_to_table(
           (SELECT concat_ws(E'\n', ml.condicao_do_jean(k.id), mi.objetivo, array_to_string(mi.pode_dizer, E'\n'))
            FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id WHERE k.id = p_contato),
           '[.;!?](?:\s|$)|\n|,\s') AS f
    WHERE btrim(f) <> '' AND ml.simplificar(f) !~ '\m(nao|nunca|nem|jamais|sem desconto|sem abatimento|de jeito nenhum|proibid[oa]s?)\M'), '');
$fn$;
COMMENT ON FUNCTION ml.texto_autorizado(bigint) IS 'O que o Jean escreveu para esta conversa (o combinado, as aberturas, o objetivo e o "pode dizer"), sem as frases que negam, também com "de jeito nenhum" e "proibido" (DEC-345, DEC-367, DEC-371).';
REVOKE ALL ON FUNCTION ml.texto_autorizado(bigint) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. O soltar para quem saiu (DEC-372, sobre a do sql/134)
-- ---------------------------------------------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION ml.soltar_mensagem(p_missao bigint, p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; v_cab bigint; n integer;
BEGIN
  IF p_mensagem IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei'); END IF;
  SELECT x.* INTO m FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
  WHERE x.id = p_mensagem AND x.direcao = 'saida' AND (p_missao IS NULL OR k.missao_id = p_missao)
  FOR UPDATE OF x;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_achei'); END IF;
  v_cab := COALESCE(m.parte_de, m.id);
  -- Quem saiu não recebe, nem com o "pode" (DEC-372): o motivo volta, e o 17 diz em frase de gente. A retida fica.
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = m.numero_hmac) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_bloqueado');
  END IF;
  IF EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = m.numero_hmac) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_nao_responder');
  END IF;
  IF EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = m.contato_id AND (k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_saiu');
  END IF;
  -- Os limites que ficam: o "sou uma pessoa" (DEC-033) e o emoji (trava 6) não saem nem soltos.
  -- A conversa segurada se solta inteira, com o "soltar_conversa".
  IF EXISTS (SELECT 1 FROM ml.mensagens x WHERE (x.id = v_cab OR x.parte_de = v_cab) AND x.estado = 'retida' AND x.motivo = 'segurada') THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'conversa_segurada');
  END IF;
  IF EXISTS (SELECT 1 FROM ml.mensagens x WHERE (x.id = v_cab OR x.parte_de = v_cab) AND x.estado = 'retida' AND ml.nao_se_solta(x.motivo)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'nao_sai_assim');
  END IF;
  -- A conversa andou: o contato escreveu depois da retida, e a resposta nova já leu o que ele disse. A velha não sai
  -- (nada em dobro nem fora de ordem, DEC-346); vira substituída.
  IF m.lote_id IS NULL AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                                     AND e.criada_em > (SELECT c.criada_em FROM ml.mensagens c WHERE c.id = v_cab)) THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida' WHERE (id = v_cab OR parte_de = v_cab) AND estado = 'retida';
    RETURN jsonb_build_object('ok', false, 'motivo', 'conversa_andou');
  END IF;
  UPDATE ml.mensagens SET estado = 'na_fila', motivo = NULL, liberada_pelo_jean = true, tentou_em = NULL, enviando_em = NULL,
                          sai_depois_de = NULL, reler = false
  WHERE (id = v_cab OR parte_de = v_cab) AND estado = 'retida';
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n = 0 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_esta_retida'); END IF;
  RETURN jsonb_build_object('ok', true, 'soltas', n, 'mensagem_id', v_cab, 'contato_id', m.contato_id);
END
$fn$;
COMMENT ON FUNCTION ml.soltar_mensagem(bigint, bigint) IS 'Comando 12 ("soltar_mensagem") e o "pode" do Jean ao aviso da retida: a mensagem retida (e as partes dela) volta à fila e sai como está, sem as conferências de venda e de saída; o "sou uma pessoa", o emoji e a conversa segurada não (DEC-346); nem a de quem saiu, foi bloqueado ou está no "não responder", com o motivo (DEC-372).';
REVOKE ALL ON FUNCTION ml.soltar_mensagem(bigint, bigint) FROM PUBLIC;
