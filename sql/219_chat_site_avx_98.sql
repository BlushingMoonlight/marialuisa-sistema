-- 219_chat_site_avx_98.sql — O que o workflow 98 (o chat do site da AVX e o mordomo da demonstração) precisa além do
-- sql/218 (docs/fluxo/chat-site-avx.md, DEC-456, DEC-458, DEC-459; travas 136 e 137): o manual e o conhecimento da AVX
-- para a IA, a conferência de saída da fala (sem contato no banco) e o aviso técnico do dia.
-- Quem usa: o 98 (a ml.chat_site_ia, a ml.chat_site_limpar_contexto e a ml.chat_site_conferir_saida); o 30 e o registro técnico (o evento
-- chat_site_teto, nas listas ml.aviso_e_tecnico e ml.aviso_do_sistema).
-- Não grava nada; os touch points avx.chat_site e avx.mordomo_demo continuam desligados (sql/218, trava 87).
-- Pode rodar de novo: sim (CREATE OR REPLACE).
-- O que é:
-- - ml.chat_site_ia: o conhecimento e o manual da AVX para a IA do 98;
-- - ml.chat_site_conferir_saida: a conferência de saída de sempre, para a fala sem contato no banco;
-- - ml.chat_site_limpar_contexto: o telefone e o e-mail saem também do contexto, antes de gravar e de ir à IA;
-- - o evento chat_site_teto nas listas ml.aviso_e_tecnico e ml.aviso_do_sistema (técnico, trava 83) e na
--   ml.desviar_tecnico (resolvido depois de 7 dias sem repetir, como os outros sem aviso de volta).

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O que vai à IA (travas 81, 82 e 136) ----------
-- Só a marca AVX: o conhecimento oficial (sem a seção dos modelos de mensagem, com o preço da tabela no lugar de cada
-- marcador, como a ml.conhecimento_da_conversa) e, no modo maria, o manual do negócio da AVX. Sem o avx.conhecimento
-- ligado ou sem o arquivo, NULL: o 98 não chama a IA.
CREATE OR REPLACE FUNCTION ml.chat_site_ia(p_modo text)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.conhecimento; v_txt text; v_resto text; v_ini integer; p record;
BEGIN
  IF p_modo NOT IN ('maria', 'mordomo') OR NOT ml.touch_point_ligado('avx.conhecimento') THEN RETURN NULL; END IF;
  SELECT * INTO c FROM ml.conhecimento x WHERE x.marca = 'avx' AND x.atual;
  IF NOT FOUND THEN RETURN NULL; END IF;
  v_txt := E'\n' || c.arquivo;
  v_ini := strpos(v_txt, E'\n## Os modelos de mensagem');
  IF v_ini > 0 THEN
    v_resto := substr(v_txt, v_ini + 1);
    v_txt := left(v_txt, v_ini - 1) || COALESCE(substr(v_resto, NULLIF(strpos(v_resto, E'\n## '), 0)), '');
  END IF;
  FOR p IN SELECT x.key, x.value FROM jsonb_each(c.precos) x LOOP
    v_txt := replace(v_txt, '{{preco:' || p.key || '}}', ml.preco_em_reais((p.value #>> '{}')::numeric));
  END LOOP;
  RETURN jsonb_build_object('conhecimento', btrim(v_txt, E'\n'),
    'manual', CASE WHEN p_modo = 'maria' THEN ml.ler_manual('negocio_avx') END);
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_ia(text) IS 'Workflow 98: o conhecimento da AVX (sem os modelos de mensagem, com os preços da tabela) e, no modo maria, o manual do negócio da AVX; nunca de outra marca (travas 82 e 136). NULL sem o avx.conhecimento ou sem o arquivo.';
REVOKE ALL ON FUNCTION ml.chat_site_ia(text) FROM PUBLIC;

-- O contexto também é texto de quem escreve (trava 136): toda string dele passa pela mesma regra fixa do contato
-- (o telefone e o e-mail viram "[contato recebido]"), antes de gravar e antes de ir à IA. Os números e as chaves ficam.
CREATE OR REPLACE FUNCTION ml.chat_site_limpar_contexto(p jsonb)
RETURNS jsonb
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r jsonb; k text; v jsonb;
BEGIN
  IF p IS NULL THEN RETURN NULL; END IF;
  CASE jsonb_typeof(p)
    WHEN 'string' THEN RETURN to_jsonb(ml.chat_site_tirar_contato(p #>> '{}')->>'texto');
    WHEN 'array' THEN
      SELECT COALESCE(jsonb_agg(ml.chat_site_limpar_contexto(e) ORDER BY o), '[]'::jsonb) INTO r
      FROM jsonb_array_elements(p) WITH ORDINALITY x(e, o);
      RETURN r;
    WHEN 'object' THEN
      r := '{}'::jsonb;
      FOR k, v IN SELECT * FROM jsonb_each(p) LOOP r := r || jsonb_build_object(k, ml.chat_site_limpar_contexto(v)); END LOOP;
      RETURN r;
    ELSE RETURN p;
  END CASE;
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_limpar_contexto(jsonb) IS 'Workflow 98: toda string do contexto do simulador ou do retrato da casa passa pela regra fixa do contato antes de gravar e de ir à IA (trava 136).';
REVOKE ALL ON FUNCTION ml.chat_site_limpar_contexto(jsonb) FROM PUBLIC;

-- ---------- 2. A conferência de saída da fala (seção 3 do fluxo; travas 80, 101, 136 e 137) ----------
-- A de sempre, sem o contato no banco (a conversa do site não tem contato): a ml.conferir_saida (emoji, se dizer
-- humana, fechar ou pagar, CNPJ e CPF, nome fechado) e as da ml.conferir_conhecimento_na_saida (o marcador, o preço só
-- da tabela da AVX, o link só do arquivo da AVX, nenhuma outra marca do Jean, o nome e a data e a hora só do que está na
-- conversa), mais o Jean citado (trava 101). O que falha não sai: o site recebe só o código.
CREATE OR REPLACE FUNCTION ml.chat_site_conferir_saida(p_conversa uuid, p_texto text)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.conhecimento; v_prob text[] := '{}'; v_valores numeric[]; v_l text; v_ok boolean; v_n text; v_conversa text;
  v_nomes text[]; s jsonb; v_s text; v_arq text; v_dig text; v_fontes text[];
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
  IF p_texto ~ '\{\{|\}\}' THEN v_prob := v_prob || 'marcador'::text; END IF;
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
  SELECT string_agg(m.texto, E'\n') INTO v_conversa FROM ml.chat_site_mensagens m WHERE m.conversa_id = p_conversa;
  v_nomes := ml.nomes_chamados(p_texto);
  IF cardinality(v_nomes) > 0 AND EXISTS (
      SELECT 1 FROM unnest(v_nomes) n
      WHERE n NOT IN ('maria', 'luisa', 'avx')
        AND NOT n = ANY (regexp_split_to_array(ml.sem_acento(COALESCE(v_conversa, '')), '[^a-z0-9]+'))) THEN
    v_prob := v_prob || 'nome_fora_do_dado'::text;
  END IF;
  IF NOT ml.horas_do_texto(p_texto) <@ ml.horas_do_texto(concat_ws(E'\n', v_conversa, c.arquivo, ml.ler_manual('negocio_avx')), true)
     OR NOT ml.datas_do_texto(p_texto) <@ ml.datas_do_texto(COALESCE(v_conversa, ''))
     OR NOT ml.dias_do_texto(p_texto) <@ ml.dias_do_texto(COALESCE(v_conversa, ''))
     OR NOT ml.semana_do_texto(p_texto) <@ ml.semana_do_texto(COALESCE(v_conversa, ''), false) THEN
    v_prob := v_prob || 'data_fora_do_dado'::text;
  END IF;
  IF cardinality(v_prob) = 0 THEN RETURN jsonb_build_object('ok', true); END IF;
  RETURN jsonb_build_object('ok', false, 'problemas', to_jsonb(v_prob));
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_conferir_saida(uuid, text) IS 'Workflow 98: a conferência de saída de sempre na fala do chat do site e do mordomo (travas 80, 101, 136 e 137): a ml.conferir_saida, o nome fechado que não é a AVX, o Jean citado, o marcador, o preço, o link, o telefone e o e-mail só do arquivo da AVX, nenhuma outra marca, o nome e a data e a hora só da conversa. O que falha não sai.';
REVOKE ALL ON FUNCTION ml.chat_site_conferir_saida(uuid, text) FROM PUBLIC;

-- ---------- 3. O aviso técnico do dia (seção 6 do fluxo) ----------
-- O evento chat_site_teto (o teto das conversas do dia ou a parte da verba do chat): técnico, ao registro técnico e ao
-- e-mail, nunca ao WhatsApp do Jean (trava 83). As duas listas, iguais às de antes, mais o evento novo.
CREATE OR REPLACE FUNCTION ml.aviso_e_tecnico(p_evento text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_evento, '') IN ('falha', 'falha_continua', 'falha_voltou', 'ia_claude_falhou', 'ia_reserva', 'ia_voltou',
    'agenda_sem_ler', 'comandos_demais', 'audio_sem_arquivo', 'chat_site_teto');
$fn$;

CREATE OR REPLACE FUNCTION ml.aviso_do_sistema(p_evento text, p_detalhe text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_evento, '') IN (
    -- falhas dos workflows e o vigia dos comandos
    'falha', 'falha_continua', 'falha_voltou', 'comandos_demais',
    -- a IA: a reserva, o erro do Claude, a parada e a volta
    'ia_claude_falhou', 'ia_reserva', 'ia_voltou', 'ia_parada', 'ia_destravou',
    -- o teto de verba
    'teto_do_dia', 'teto_do_mes',
    -- o número dela e a troca
    'numero_caiu', 'numero_voltou', 'numero_trocado', 'troca_falhou', 'fora_do_ar',
    -- o que o sistema não conseguiu fazer
    'agenda_sem_ler', 'audio_sem_arquivo', 'envio_incerto', 'falha_no_envio', 'parecer_nao_saiu', 'mensagem_sem_numero',
    -- os avisos da "Proteger" que ficaram sem chegar ao Jean (DEC-417)
    'protecao_sem_aviso',
    -- o teto do dia do chat do site da AVX (DEC-459)
    'chat_site_teto')
  -- os de nome composto, pelo estado no detalhe (o mesmo formato que o "Montar o aviso" do 30 lê)
  OR (p_evento = 'plano' AND COALESCE(p_detalhe, '') ~ '^plano [0-9]{1,9} semana [0-9]{1,4} (recusado|falhou)( |$)')
  OR (p_evento = 'troca_modelo' AND COALESCE(p_detalhe, '') ~ '^troca [0-9]{1,9} [a-z]+ falhou( |$)')
  OR (p_evento = 'analise' AND COALESCE(p_detalhe, '') ~ '^analise [0-9]{1,9} frente [0-9]{1,9} [a-z]+ [a-z_]+ (recusada|falhou)( |$)')
  OR (p_evento = 'freio' AND COALESCE(p_detalhe, '') ~ '\(numero_fora\)$');
$fn$;

-- O registro técnico (trava 83): o chat_site_teto não tem aviso de volta, então se dá por resolvido depois de 7 dias sem
-- repetir, como o erro do Claude, a agenda sem ler, o vigia dos comandos e o áudio sem o arquivo. O resto, igual.
CREATE OR REPLACE FUNCTION ml.desviar_tecnico(p_evento text, p_detalhe text)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_det text := left(btrim(regexp_replace(COALESCE(p_detalhe, ''), '[[:cntrl:]]+', ' ', 'g')), 300); v_chave text;
BEGIN
  IF NOT ml.aviso_e_tecnico(p_evento) OR NOT ml.touch_point_ligado('geral.avisos_de_negocio') THEN RETURN false; END IF;
  -- A falha é o workflow e o tipo ("17 - Comandos - Ordens do Jean (WhatsApp) (erro)"): o nome do workflow pode ter
  -- parênteses, o tipo é só minúsculas; o que vem depois (as vezes, o nó) não faz parte da chave.
  v_chave := CASE WHEN p_evento IN ('falha', 'falha_continua', 'falha_voltou')
                    THEN 'falha:' || left(COALESCE(substring(v_det from '^(.*?\([a-z_0-9]+\))'), v_det), 150)
                  WHEN p_evento IN ('ia_claude_falhou', 'ia_reserva', 'ia_voltou') THEN 'ia'
                  ELSE p_evento END;
  -- O que não tem aviso de volta (o erro do Claude, a agenda sem ler, o vigia dos comandos, o áudio sem o arquivo, o
  -- teto do dia do chat do site) se dá por resolvido depois de 7 dias sem repetir.
  UPDATE ml.registro_tecnico SET resolvido_em = now()
  WHERE resolvido_em IS NULL AND ultima_em < now() - interval '7 days'
    AND evento IN ('ia_claude_falhou', 'agenda_sem_ler', 'comandos_demais', 'audio_sem_arquivo', 'chat_site_teto');
  IF p_evento IN ('falha_voltou', 'ia_voltou') THEN
    UPDATE ml.registro_tecnico SET resolvido_em = now(), ultima_em = now() WHERE chave = v_chave AND resolvido_em IS NULL;
  ELSE
    INSERT INTO ml.registro_tecnico (chave, evento, detalhe) VALUES (v_chave, p_evento, v_det)
    ON CONFLICT (chave) WHERE resolvido_em IS NULL
    DO UPDATE SET evento = EXCLUDED.evento, detalhe = EXCLUDED.detalhe, vezes = ml.registro_tecnico.vezes + 1, ultima_em = now();
  END IF;
  DELETE FROM ml.registro_tecnico WHERE resolvido_em < now() - interval '90 days';
  RETURN true;
END
$fn$;
