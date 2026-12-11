-- 136: as notas dos revisores do #201, do #206 e do #207 (DEC-367, DEC-368 e DEC-369).
-- O que é:
-- 1. A conferência de venda (DEC-367, sobre o sql/133): a condição que o Jean deu numa coisa ("50% off no setup") só
--    autoriza o desconto naquela coisa, nunca "50% de desconto" solto (ml.objeto_da_condicao, ml.condicao_autorizada);
--    e o valor escrito numa frase com negação no combinado, no objetivo ou no "pode dizer" ("nunca por R$ 199") não
--    vale como preço autorizado (ml.texto_autorizado sem as frases que negam).
-- 2. O aviso de IA que saiu (DEC-368, sobre o sql/135): o registro dos touch points ganha a passagem de ligado para
--    desligado do rxsync.aviso_ia, e o painel mostra "saiu", não "a construir".
-- 3. A junção das duas fichas do CRM (DEC-369, sobre o sql/150): na relação que fica, o que ela não tem e a que sai tem
--    (o contato da conversa, os retornos, o próximo passo, a volta, a reunião, a missão de origem) passa a ela.
-- Quem usa: o 22 e a Revisora (ml.conferir_venda, ml.conferir_conhecimento_na_saida), o 81 e a "Ler estado"
-- (ml.painel_touch_points), o 93 e o 90 (ml.juntar_pessoas_crm, pelo gatilho crm_juntar_fichas).
-- Pode rodar de novo: sim (CREATE OR REPLACE, DROP TRIGGER IF EXISTS; o registro só entra se a última passagem ainda for "ligado",
-- ml.registrar_aviso_ia_desligado).
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. A conferência de venda (DEC-367)
-- ---------------------------------------------------------------------------------------------------------------

-- O que o Jean escreveu para esta conversa, sem as frases que negam: "nunca por R$ 199", "não dê 30% de desconto". A
-- frase é cortada no ponto, no ponto e vírgula, na linha e na vírgula seguida de espaço (o "R$ 1.297,90" fica inteiro):
-- "nunca por R$ 199, só por R$ 249" deixa o 249 e tira o 199. É a fonte dos números que podem sair.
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
    WHERE btrim(f) <> '' AND ml.simplificar(f) !~ '\m(nao|nunca|nem|jamais|sem desconto|sem abatimento)\M'), '');
$fn$;
COMMENT ON FUNCTION ml.texto_autorizado(bigint) IS 'O que o Jean escreveu para esta conversa (o combinado, as aberturas, o objetivo e o "pode dizer" da missão), sem as frases que negam: o "nunca por R$ 199" não autoriza o 199 (DEC-345, DEC-367).';
REVOKE ALL ON FUNCTION ml.texto_autorizado(bigint) FROM PUBLIC;

-- A coisa em que vale o desconto de uma frase do Jean: "50% off no setup" é o setup; "desconto de 10% na implantação",
-- a implantação ("em vez de", "pra você" e "pra clínica" não são coisa; o grátis e o isento seguem como antes). Volta o padrão que a mensagem precisa ter perto da condição (o setup, a implantação e a adesão são a
-- mesma coisa), ou nulo quando a condição não diz em quê (ou diz "em tudo"). p_frase já vem simplificada.
CREATE OR REPLACE FUNCTION ml.objeto_da_condicao(p_frase text)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v text;
BEGIN
  v := substring(COALESCE(p_frase, '') FROM
    '(?:desconto|abatimento|off)(?: de [0-9][0-9.,]* ?%?)? (?:no|na|nos|nas|em|do|da|dos|das|sobre|pro|pra|para) (?:o |a |os |as )?([a-z]{3,})');
  IF v IS NULL OR v IN ('tudo', 'geral', 'total', 'todo', 'toda', 'qualquer', 'cada', 'vez', 'cima', 'troca', 'voce', 'voces', 'ela', 'ele', 'eles', 'elas', 'clinica', 'cliente') THEN
    RETURN NULL;
  END IF;
  v := regexp_replace(v, 's$', '');
  IF v IN ('setup', 'implantacao', 'implantacoe', 'adesao', 'adesoe', 'instalacao', 'instalacoe') THEN
    RETURN '(setup|implantac(ao|oes)|ades(ao|oes)|instalac(ao|oes))';
  END IF;
  RETURN v || 's?';
END
$fn$;
COMMENT ON FUNCTION ml.objeto_da_condicao(text) IS 'A coisa em que vale a condição de uma frase do Jean ("50% off no setup": o setup), como padrão para achar na mensagem; nulo quando a condição vale para tudo (DEC-367).';
REVOKE ALL ON FUNCTION ml.objeto_da_condicao(text) FROM PUBLIC;

-- A condição autorizada (DEC-345, sobre a do sql/133): cada trecho de condição da mensagem precisa estar numa frase do
-- Jean sem negação (o mesmo número junto da mesma palavra) e, quando a frase dele diz em quê ("no setup"), a mensagem
-- diz a mesma coisa perto do trecho (até 6 palavras antes ou depois): o "50% off no setup" autoriza "50% de desconto no
-- setup", nunca "50% de desconto" solto nem "50% de desconto na mensalidade" (DEC-367).
CREATE OR REPLACE FUNCTION ml.condicao_autorizada(p_texto text, p_condicao text)
RETURNS boolean
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  t       text := ' ' || regexp_replace(regexp_replace(ml.simplificar(COALESCE(p_texto, '')), '[+/&]', ' e ', 'g'), '[^a-z0-9%$,.]+', ' ', 'g') || ' ';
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
  -- As frases do Jean, sem as que negam ("desconto não", "nunca dê grátis").
  SELECT COALESCE(array_agg(' ' || regexp_replace(f, '[^a-z0-9%$,.]+', ' ', 'g') || ' '), '{}') INTO v_fr
  FROM regexp_split_to_table(ml.simplificar(COALESCE(p_condicao, '')), '[.;!?]( |$)|\n') AS f
  WHERE f !~ '\m(nao|nunca|nem|jamais|sem desconto|sem abatimento)\M' AND btrim(f) <> '';
  FOR v_m IN SELECT btrim(x[1]) FROM regexp_matches(t,
      '( (?:desconto|abatimento)(?: [a-z]+){0,3} [0-9][0-9.,]*%?| [0-9][0-9.,]* ?%?(?: [a-z]+){0,2} (?:de )?(?:desconto|abatimento)| (?:faco|consigo fazer|deixo) por [0-9][0-9.,]*| (?:primeiro|1o|1) mes(?: [a-z]+)? (?:gratis|de graca)| (?:[0-9]+|dois|tres|quatro|seis) meses (?:gratis|de graca)| [0-9]+ dias (?:gratis|de graca)| (?:sai|fica|e|eh) de graca| isent[oa]| [0-9]+ ?% off| metade do (?:preco|valor))',
      'g') AS x LOOP
    v_achou := v_achou + 1;
    -- O trecho da mensagem como padrão, para achar a coisa perto dele.
    v_mre := regexp_replace(v_m, '([.$%,()|*+?\\^{}\[\]])', '\\\1', 'g');
    v_pal := CASE WHEN v_m ~ '(desconto|abatimento|off)' THEN '(desconto|abatimento|off)'
                  WHEN v_m ~ '(faco|deixo|consigo)' THEN '(por|fica|sai|faco|faz|fazer|deixo)'
                  WHEN v_m ~ 'metade' THEN '(metade)'
                  ELSE '(gratis|de graca|isent[oa]|sem (a )?taxa)' END;
    IF cardinality(ml.numeros_do_texto(v_m)) = 0 THEN
      v_ok := EXISTS (SELECT 1 FROM unnest(v_fr) f WHERE position(' ' || v_m || ' ' IN f) > 0
                        AND ml.condicao_na_mesma_coisa(t, v_mre, f));
    ELSE
      v_ok := true;
      -- A mesma unidade: o "10%" dela só casa com "10%" dele, e o desconto não casa com os dias ("30 dias grátis e
      -- desconto na implantação" não autoriza "30% de desconto"). No meio, nenhuma unidade nem "e"/"com".
      v_meio := CASE WHEN v_pal LIKE '(desconto%' THEN '( (?!(?:e|com|dias?|mes|meses|anos?)\M)[a-z]+)' ELSE '( [a-z]+)' END;
      FOREACH v_n IN ARRAY ml.numeros_do_texto(v_m) LOOP
        v_un := CASE WHEN v_m ~ ('\m' || replace(v_n::text, '.', ',') || '\M ?%') THEN ' ?%' ELSE '(?! ?%)' END;
        v_ok := v_ok AND EXISTS (
          SELECT 1 FROM unnest(v_fr) f
          WHERE (f ~ ('\m' || replace(v_n::text, '.', ',') || '\M' || v_un || v_meio || '{0,3} ' || v_pal)
                 OR f ~ (v_pal || v_meio || '{0,2} ' || replace(v_n::text, '.', ',') || '\M' || v_un
                         || CASE WHEN v_pal LIKE '(desconto%' THEN '(?! ?(?:dias?|mes|meses|anos?)\M)' ELSE '' END))
            AND ml.condicao_na_mesma_coisa(t, v_mre, f));
      END LOOP;
    END IF;
    IF NOT v_ok THEN RETURN false; END IF;
  END LOOP;
  RETURN v_achou > 0;
END
$fn$;
COMMENT ON FUNCTION ml.condicao_autorizada(text, text) IS 'A mensagem repete uma condição que o Jean disse ou aprovou a este contato: cada trecho de condição dela está numa frase dele sem negação, o mesmo número junto da mesma palavra, e na mesma coisa quando ele disse em quê ("50% off no setup" não autoriza "50% de desconto" solto) (DEC-345, DEC-367).';
REVOKE ALL ON FUNCTION ml.condicao_autorizada(text, text) FROM PUBLIC;

-- A mensagem diz a coisa da frase do Jean: a que ela liga ao desconto, logo depois dele, é a mesma; sem coisa ligada,
-- a dele aparece perto do trecho (até 6 palavras antes ou depois). Sem coisa na frase dele, vale. p_texto e p_frase já vêm simplificados; p_trecho já é padrão.
CREATE OR REPLACE FUNCTION ml.condicao_na_mesma_coisa(p_texto text, p_trecho text, p_frase text)
RETURNS boolean
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_obj text := ml.objeto_da_condicao(p_frase);
  v_fill constant text := '(?: (?:pra|para|voce|voces|vc|no|na|nos|nas|em|o|a|os|as|do|da|dos|das|sobre|so|somente|apenas|sua|seu|suas|seus)\M)*';
  r text[];
  v_any boolean := false;
BEGIN
  IF v_obj IS NULL THEN RETURN true; END IF;
  -- Conservador (revisores do #209): com a condição do Jean presa a uma coisa, na dúvida a mensagem fica retida e o
  -- Jean solta com o "pode". 1) Qualquer outra coisa que se cobra citada na mensagem, que não seja a dele, segura.
  IF EXISTS (SELECT 1 FROM regexp_matches(p_texto,
               '\m(mensalidades?|mensal|mensais|planos?|assinaturas?|anual|anuidades?|ano|anos|parcelas?|mes|meses|setup|implantac(?:ao|oes)|ades(?:ao|oes)|instalac(?:ao|oes)|treinamentos?|suportes?|integrac(?:ao|oes)|pacotes?|cobrancas?)\M', 'g') AS c
             WHERE NOT c[1] ~ ('^' || v_obj || '$')) THEN
    RETURN false;
  END IF;
  -- 2) As palavras que esticam o desconto para tudo seguram.
  IF p_texto ~ '\m(tudo|total|resto|restante|integral|inteiro|inteira|valor)\M' THEN RETURN false; END IF;
  -- 2b) Qualquer "no/na/pro/pra/ao <coisa>" que não seja a do Jean, e os jeitos de juntar coisas ("ou", "+", "/",
  --     "idem", "o mesmo", "igual") seguram (revisor do #209: a coisa fora da lista, antes ou depois do desconto).
  IF EXISTS (SELECT 1 FROM regexp_matches(p_texto,
               '\m(?:no|na|nos|nas|pro|pra|pros|pras|ao|aos)(?: (?:seu|sua|seus|suas|o|a|os|as))? ([a-z]{3,})', 'g') AS c
             WHERE NOT c[1] ~ ('^' || v_obj || '$') AND c[1] NOT IN ('voce', 'voces')) THEN
    RETURN false;
  END IF;
  IF p_texto ~ '(\m(ou|idem|mesmo|mesma|igual|tambem)\M)' THEN RETURN false; END IF;
  -- 3) Cada vez que o trecho aparece, a coisa logo depois dele precisa ser a do Jean, e o resto da frase não pode ligar
  --    o desconto a mais nada ("e no ..."); sem coisa depois, a dele aparece antes, até 6 palavras.
  FOR r IN SELECT x FROM regexp_matches(p_texto, p_trecho || v_fill || '( [a-z]+)?([^.!?]*)', 'g') AS x LOOP
    v_any := true;
    IF COALESCE(btrim(r[1]), '') = '' THEN
      IF NOT p_texto ~ ('\m' || v_obj || '[,.]?( [a-z0-9%$,.]+){0,6} ' || p_trecho) THEN RETURN false; END IF;
    ELSIF NOT btrim(r[1]) ~ ('^' || v_obj || '$') THEN
      RETURN false;
    ELSIF COALESCE(r[2], '') ~ '\m(e|com|mais|tambem|alem)\M' THEN
      RETURN false;
    END IF;
  END LOOP;
  RETURN v_any;
END
$fn$;
COMMENT ON FUNCTION ml.condicao_na_mesma_coisa(text, text, text) IS 'A mensagem diz a coisa da condição do Jean ("no setup") perto do trecho da condição; sem coisa na frase dele, vale (DEC-367).';
REVOKE ALL ON FUNCTION ml.condicao_na_mesma_coisa(text, text, text) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. O aviso de IA que saiu (DEC-368)
-- ---------------------------------------------------------------------------------------------------------------

-- O histórico mostra a passagem: o aviso que estava ligado (a última linha do registro dele é "ligado") ganha a linha
-- de ligado para desligado.
CREATE OR REPLACE FUNCTION ml.registrar_aviso_ia_desligado()
RETURNS integer
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH n AS (
    INSERT INTO ml.touch_points_registro (nome, de, para)
    SELECT t.nome, true, false FROM ml.touch_points t
    WHERE t.nome IN ('rxsync.aviso_ia', 'avx.aviso_ia') AND NOT t.ligado
      AND (SELECT r.para FROM ml.touch_points_registro r WHERE r.nome = t.nome ORDER BY r.quando DESC, r.id DESC LIMIT 1)
    RETURNING 1)
  SELECT count(*)::integer FROM n;
$fn$;
COMMENT ON FUNCTION ml.registrar_aviso_ia_desligado() IS 'O aviso de IA que saiu (DEC-347) e cujo registro ainda termina em "ligado" ganha a linha de ligado para desligado; devolve quantas linhas entraram (DEC-368). Roda no sql/136.';
REVOKE ALL ON FUNCTION ml.registrar_aviso_ia_desligado() FROM PUBLIC;
SELECT ml.registrar_aviso_ia_desligado();

-- O painel (sobre o do sql/135): o touch point que saiu aparece como "saiu", não como "a construir".
CREATE OR REPLACE FUNCTION ml.painel_touch_points()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object(
    'touch_points', COALESCE((SELECT jsonb_agg(jsonb_build_object('nome', x.nome, 'o_que', x.o_que,
               'estado', CASE WHEN x.nome = 'geral.lead_novo' THEN 'sempre ligado'
                              WHEN x.comando IS NOT NULL THEN 'pelo comando ' || x.comando
                              WHEN NOT x.construido AND x.o_que LIKE 'saiu%' THEN 'saiu'
                              WHEN NOT x.construido THEN 'a construir'
                              WHEN ml.touch_point_ligado(x.nome) THEN 'ligado'
                              WHEN x.ligado THEN 'ligado, mas parado (o "tudo" da empresa ou o "parar tudo")'
                              ELSE 'desligado' END,
               'mudado_em', to_char(x.mudado_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI'),
               'mudado_por', x.mudado_por) ORDER BY x.ordem, x.nome) FROM ml.touch_points x), '[]'::jsonb),
    'eventos_7_dias', COALESCE((SELECT jsonb_object_agg(e.marca || ' ' || e.estado, e.n) FROM (
        SELECT marca, estado, count(*) AS n FROM ml.api_eventos WHERE recebido_em > now() - interval '7 days'
        GROUP BY marca, estado) e), '{}'::jsonb));
$fn$;
COMMENT ON FUNCTION ml.painel_touch_points() IS 'O painel de comando do Jean (seção 5 do plano, DEC-256): cada touch point com o estado (o geral.lead_novo, sempre ligado, DEC-272; o que saiu, "saiu", DEC-368) e os eventos dos últimos 7 dias por marca e estado, só números; a medição do aviso de IA saiu (DEC-347). Lido pela "Ler estado" e pelo "ver" do 81.';
REVOKE ALL ON FUNCTION ml.painel_touch_points() FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. A junção das duas fichas do CRM (DEC-369)
-- ---------------------------------------------------------------------------------------------------------------

-- O que a relação que fica não tem e a que sai tem passa a ela: o contato da conversa, a missão de origem, os retornos
-- (a data, a base, a contagem e o parado, juntos), o próximo passo (com a data), a volta e a reunião; a última volta de
-- retorno fica a mais nova. O que a que fica já tem não muda.
CREATE OR REPLACE FUNCTION ml.juntar_campos_da_relacao(p_fica bigint, p_sai ml.relacoes)
RETURNS void
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  UPDATE ml.relacoes r SET
    contato_id = COALESCE(r.contato_id, p_sai.contato_id),
    missao_origem_id = COALESCE(r.missao_origem_id, p_sai.missao_origem_id),
    retorno_em = CASE WHEN r.retorno_em IS NULL THEN p_sai.retorno_em ELSE r.retorno_em END,
    retorno_base_em = CASE WHEN r.retorno_em IS NULL AND p_sai.retorno_em IS NOT NULL THEN p_sai.retorno_base_em ELSE r.retorno_base_em END,
    retornos_feitos = CASE WHEN r.retorno_em IS NULL AND p_sai.retorno_em IS NOT NULL THEN p_sai.retornos_feitos ELSE r.retornos_feitos END,
    -- O "parar os retornos" do Jean (DEC-185) sempre vence, de qualquer uma das duas.
    retornos_parados = r.retornos_parados OR p_sai.retornos_parados,
    ultimo_retorno_em = GREATEST(r.ultimo_retorno_em, p_sai.ultimo_retorno_em),
    proximo_passo = CASE WHEN r.proximo_passo IS NULL THEN p_sai.proximo_passo ELSE r.proximo_passo END,
    proximo_passo_em = CASE WHEN r.proximo_passo IS NULL AND p_sai.proximo_passo IS NOT NULL THEN p_sai.proximo_passo_em ELSE r.proximo_passo_em END,
    volta_em = COALESCE(r.volta_em, p_sai.volta_em),
    reuniao_em = COALESCE(r.reuniao_em, p_sai.reuniao_em)
  WHERE r.id = p_fica;
$fn$;
COMMENT ON FUNCTION ml.juntar_campos_da_relacao(bigint, ml.relacoes) IS 'Na junção das fichas: no que a relação que fica não tem, o contato da conversa, a missão de origem, os retornos, o próximo passo, a volta e a reunião da que sai (DEC-369).';
REVOKE ALL ON FUNCTION ml.juntar_campos_da_relacao(bigint, ml.relacoes) FROM PUBLIC;

-- Como entra na junção sem mudar a ml.juntar_pessoas_crm do sql/150 (que, montada do zero, vem depois deste arquivo):
-- antes de o contato trocar de ficha, a troca fica anotada na transação (ml.ficha_trocando, as duas fichas); quando a
-- junção apaga a relação repetida, o gatilho dela passa os campos à outra relação do mesmo tipo das duas fichas. Depois
-- da troca, a anotação sai. Fora de uma troca de ficha, apagar uma relação não muda nada. Limite: a anotação guarda uma
-- troca por vez; hoje toda troca de ficha muda um contato por UPDATE (o sql/124 e o sql/146), e um UPDATE de vários
-- contatos de uma vez juntaria as fichas sem passar estes campos.
CREATE OR REPLACE FUNCTION ml.anotar_troca_de_ficha()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  PERFORM set_config('ml.ficha_trocando',
    CASE WHEN TG_WHEN = 'BEFORE' THEN OLD.pessoa_id::text || ',' || NEW.pessoa_id::text ELSE '' END, true);
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_troca_de_ficha() IS 'Gatilhos da ml.contatos: anota na transação as duas fichas enquanto o contato troca de ficha, para a junção passar os campos da relação que sai (DEC-369).';
REVOKE ALL ON FUNCTION ml.anotar_troca_de_ficha() FROM PUBLIC;
DROP TRIGGER IF EXISTS crm_ficha_trocando ON ml.contatos;
CREATE TRIGGER crm_ficha_trocando BEFORE UPDATE OF pessoa_id ON ml.contatos FOR EACH ROW
  WHEN (OLD.pessoa_id IS NOT NULL AND NEW.pessoa_id IS NOT NULL AND OLD.pessoa_id <> NEW.pessoa_id)
  EXECUTE FUNCTION ml.anotar_troca_de_ficha();
-- O nome vem depois de "crm_juntar_fichas" na ordem: a anotação só sai depois da junção.
DROP TRIGGER IF EXISTS crm_juntar_fichas_fim ON ml.contatos;
CREATE TRIGGER crm_juntar_fichas_fim AFTER UPDATE OF pessoa_id ON ml.contatos FOR EACH ROW
  WHEN (OLD.pessoa_id IS NOT NULL AND NEW.pessoa_id IS NOT NULL AND OLD.pessoa_id <> NEW.pessoa_id)
  EXECUTE FUNCTION ml.anotar_troca_de_ficha();

CREATE OR REPLACE FUNCTION ml.relacao_que_sai_na_juncao()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_par bigint[]; v_fica bigint;
BEGIN
  IF COALESCE(current_setting('ml.ficha_trocando', true), '') !~ '^[0-9]+,[0-9]+$' THEN RETURN OLD; END IF;
  v_par := string_to_array(current_setting('ml.ficha_trocando', true), ',')::bigint[];
  IF NOT OLD.pessoa_id = ANY (v_par) THEN RETURN OLD; END IF;
  SELECT r.id INTO v_fica FROM ml.relacoes r
  WHERE r.tipo = OLD.tipo AND r.id <> OLD.id AND r.pessoa_id = ANY (v_par) AND r.pessoa_id <> OLD.pessoa_id;
  IF v_fica IS NOT NULL THEN PERFORM ml.juntar_campos_da_relacao(v_fica, OLD); END IF;
  RETURN OLD;
END
$fn$;
COMMENT ON FUNCTION ml.relacao_que_sai_na_juncao() IS 'Gatilho da ml.relacoes: na junção das fichas (a troca anotada na transação), a relação repetida que sai passa à outra do mesmo tipo o que ela não tem (DEC-369).';
REVOKE ALL ON FUNCTION ml.relacao_que_sai_na_juncao() FROM PUBLIC;
DROP TRIGGER IF EXISTS crm_relacao_que_sai ON ml.relacoes;
CREATE TRIGGER crm_relacao_que_sai BEFORE DELETE ON ml.relacoes FOR EACH ROW
  EXECUTE FUNCTION ml.relacao_que_sai_na_juncao();
