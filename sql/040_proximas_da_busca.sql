-- 040_proximas_da_busca.sql — "As próximas" da busca de empresas começam de onde a busca parou.
--
-- O que é: a resposta do Jean à Q-074 (DEC-167). A busca guarda até onde foi (ml.buscas.ate_onde, a última posição que
--   entrou numa prospecção aberta); "manda as próximas 30" começa da posição seguinte.
--   - ml.preparar_prospeccao ganha o p_proximas: com ele, usa a última busca (de até 7 dias) a partir de ate_onde, e
--     diz quais posições pegou (de, ate); sem ele, é como antes (as primeiras da busca das últimas 24 horas).
--   - ml.comando_criar_missao (a do 039, com isto a mais): quando a prospecção abre com o busca_id e o busca_ate que o
--     17 pôs no briefing, a busca anda até ali. Só anda para a frente, e só quando a missão abriu (com o "pode").
-- Quem usa: o 17 (preparar a prospecção) e o 10 (criar missão).
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS, DROP FUNCTION IF EXISTS e CREATE OR REPLACE.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.buscas ADD COLUMN IF NOT EXISTS ate_onde integer NOT NULL DEFAULT 0 CHECK (ate_onde >= 0);
COMMENT ON COLUMN ml.buscas.ate_onde IS 'A última posição desta busca que entrou numa prospecção aberta; "as próximas" começam na seguinte (DEC-167).';

-- A preparar_prospeccao de três argumentos (do 012) sai: a nova tem o p_proximas.
DROP FUNCTION IF EXISTS ml.preparar_prospeccao(integer, text, text);

CREATE OR REPLACE FUNCTION ml.preparar_prospeccao(p_quantos integer, p_negocio text, p_nicho text, p_proximas boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  b   ml.buscas;
  ro  ml.roteiros;
  v_neg text := lower(btrim(COALESCE(p_negocio, '')));
  v_q   int := LEAST(GREATEST(COALESCE(p_quantos, 30), 1), 120);
  v_contatos jsonb;
  v_de  int := 0;   -- as posições antes desta ficam de fora: 0 nas primeiras; até onde a busca foi, nas próximas (DEC-167)
  v_ate int;
BEGIN
  IF COALESCE(p_proximas, false) THEN
    -- "As próximas": a última busca (as buscas ficam 7 dias), a partir de onde ela parou.
    SELECT * INTO b FROM ml.buscas ORDER BY id DESC LIMIT 1;
    IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_busca'); END IF;
    v_de := b.ate_onde;
    IF v_de >= jsonb_array_length(b.itens) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'busca_acabou', 'termo', b.termo, 'cidade', b.cidade, 'ate', v_de);
    END IF;
  ELSE
    SELECT * INTO b FROM ml.buscas WHERE criada_em > now() - interval '24 hours' ORDER BY id DESC LIMIT 1;
    IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_busca'); END IF;
  END IF;
  v_ate := LEAST(v_de + v_q, jsonb_array_length(b.itens));
  -- O roteiro: o do nicho que o Jean disse; sem o nicho, o do negócio cujo nicho é o termo da busca.
  SELECT * INTO ro FROM ml.roteiros
  WHERE negocio = v_neg AND lower(nicho) = lower(btrim(COALESCE(NULLIF(p_nicho, ''), b.termo)))
  ORDER BY versao DESC LIMIT 1;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_roteiro', 'termo', b.termo, 'cidade', b.cidade);
  END IF;
  <<janela>>
  LOOP
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'tipo', 'empresa', 'nome', x.e->>'nome', 'numero', x.e->>'telefone', 'origem', 'pesquisa',
           'origem_detalhe', left('Google Maps pela SerpAPI, place_id ' || COALESCE(NULLIF(x.e->>'place_id', ''), 'sem') || ', busca "'
                                  || b.termo || '" em ' || b.cidade || ', ' || to_char(b.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY'), 500),
           'base_legal', 'legítimo interesse (LGPD, art. 7º, IX): oferta ligada à atividade da empresa, com a saída na primeira mensagem')
         ORDER BY x.n), '[]')
    INTO v_contatos
  FROM (SELECT DISTINCT ON (ml.normalizar_numero(e->>'telefone')) e, n
        FROM jsonb_array_elements(b.itens) WITH ORDINALITY AS t(e, n)
        WHERE n > v_de AND n <= v_ate AND (e->>'telefone') IS NOT NULL AND (e->>'tem_whatsapp')::boolean IS NOT FALSE
          AND ml.normalizar_numero(e->>'telefone') IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM ml.contatos k WHERE k.ativo AND k.numero = ml.normalizar_numero(e->>'telefone'))
        ORDER BY ml.normalizar_numero(e->>'telefone'), n) x;
    -- Nas próximas, a janela sem ninguém aproveitável não trava a busca: ela segue até achar alguém ou até o fim.
    EXIT janela WHEN jsonb_array_length(v_contatos) > 0 OR NOT COALESCE(p_proximas, false) OR v_ate >= jsonb_array_length(b.itens);
    v_ate := LEAST(v_ate + v_q, jsonb_array_length(b.itens));
  END LOOP;
  IF jsonb_array_length(v_contatos) = 0 THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_whatsapp', 'termo', b.termo, 'cidade', b.cidade, 'de', v_de + 1, 'ate', v_ate);
  END IF;
  RETURN jsonb_build_object('ok', true, 'busca_id', b.id, 'termo', b.termo, 'cidade', b.cidade, 'contatos', v_contatos,
    'pedidos', v_ate - v_de, 'de', v_de + 1, 'ate', v_ate, 'achados', jsonb_array_length(v_contatos),
    'nao_conferidos', (SELECT count(*) FROM jsonb_array_elements(v_contatos) c
                       WHERE (SELECT (e->>'tem_whatsapp') FROM jsonb_array_elements(b.itens) e
                              WHERE ml.normalizar_numero(e->>'telefone') = ml.normalizar_numero(c->>'numero') LIMIT 1) IS NULL),
    'em_nome_de', (SELECT mi.em_nome_de FROM ml.missoes mi WHERE mi.negocio = v_neg ORDER BY mi.id DESC LIMIT 1),
    'mensagem', ro.abertura_a,
    'roteiro', jsonb_strip_nulls(jsonb_build_object('nicho', ro.nicho, 'abertura_b', ro.abertura_b, 'objecoes', ro.objecoes,
                 'quando_chamar', ro.quando_chamar, 'pesquisa', ro.pesquisa, 'motivo', ro.motivo)),
    'roteiro_versao', ro.versao);
END
$fn$;
COMMENT ON FUNCTION ml.preparar_prospeccao(integer, text, text, boolean) IS 'Workflow 17: as primeiras empresas com WhatsApp da última busca (ou as próximas, de onde a busca parou, DEC-167) e o roteiro do nicho já aprovado, no formato do "criar missão"; sem roteiro, a prospecção nasce no Projeto (DEC-105, DEC-109).';

-- A busca lembra até onde foi (DEC-167): só para a frente e nunca além do tamanho da lista. Chamada pela
-- ml.comando_criar_missao quando a prospecção abre ou quando todas as empresas da janela foram recusadas.
CREATE OR REPLACE FUNCTION ml.andar_busca(p_briefing jsonb)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF COALESCE(p_briefing->>'busca_id', '') ~ '^[0-9]{1,18}$' AND COALESCE(p_briefing->>'busca_ate', '') ~ '^[0-9]{1,4}$' THEN
    UPDATE ml.buscas SET ate_onde = GREATEST(ate_onde, LEAST((p_briefing->>'busca_ate')::int, jsonb_array_length(itens)))
    WHERE id = (p_briefing->>'busca_id')::bigint;
  END IF;
END
$fn$;
COMMENT ON FUNCTION ml.andar_busca(jsonb) IS 'A busca anda até a posição oferecida na prospecção (só para a frente, no máximo até o fim da lista), DEC-167.';
REVOKE ALL ON FUNCTION ml.andar_busca(jsonb) FROM PUBLIC;

-- A mesma ml.comando_criar_missao do 039, com a busca que anda quando a prospecção abre (DEC-167).
CREATE OR REPLACE FUNCTION ml.comando_criar_missao(p_briefing jsonb, p_contatos jsonb, p_mensagem text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  r      jsonb;
  v_ids  bigint[];
  n      integer;
  v_papel text := COALESCE(NULLIF(btrim(p_briefing->>'papel'), ''), 'orcamento');
  v_rec  jsonb := '[]';
  v_rot  bigint;
  v_mis  bigint;
  i      int := 0;
  c      jsonb;
  v_pul  jsonb := '[]';
  v_ok   jsonb := '[]';
  v_vis  text[] := '{}';
  v_mot  text;
BEGIN
  -- A secretária (DEC-110): uma missão sempre aberta, sem contatos nem mensagem; só uma de cada vez.
  IF p_briefing->>'papel' = 'secretaria' AND NOT (p_briefing ? 'origem') THEN
    -- Contatos ou mensagem não entram: ela não procura ninguém (trava 39).
    IF jsonb_array_length(CASE WHEN jsonb_typeof(p_contatos) = 'array' THEN p_contatos ELSE '[]' END) > 0
       OR COALESCE(btrim(p_mensagem), '') <> '' THEN
      RETURN ml.recusar_comando('criar_missao', NULL, 'secretaria_sem_contatos');
    END IF;
    RETURN ml.criar_secretaria(p_briefing);
  END IF;
  IF COALESCE(trim(p_mensagem), '') = '' THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'sem_mensagem');
  END IF;
  IF length(p_mensagem) > 4000 THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'mensagem_longa');
  END IF;
  -- O recado avulso do Jean a um número novo (DEC-125): o contato entra na secretária, com a origem "indicação do
  -- Jean", e o recado segue como o recado a quem escreveu (o lote liberado, a resposta atendida pela secretária).
  IF NOT (p_briefing ? 'origem') AND COALESCE(p_briefing->>'tipo_lote', '') = 'recado' THEN
    r := ml.preparar_recado_avulso(p_contatos);
    IF NOT (r->>'ok')::boolean THEN RETURN r; END IF;
    p_briefing := jsonb_build_object('origem', r->>'missao_id', 'tipo_lote', 'recado');
    p_contatos := jsonb_build_array(jsonb_build_object('contato_id', (r->>'contato_id')::bigint));
  END IF;
  IF jsonb_typeof(p_briefing) IS DISTINCT FROM 'object' THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'briefing_incompleto');
  END IF;
  -- A mesma mensagem, para os mesmos contatos, nos últimos 30 minutos: é a ordem repetida, e não sai de novo
  -- (DEC-099, trava 35). O motivo diz se ela saiu (mensagem_repetida) ou se ainda está para sair (mensagem_ja_na_fila).
  IF p_briefing ? 'origem' THEN
    CASE ml.mensagem_repetida(p_contatos, p_mensagem)
      WHEN 'enviada' THEN RETURN ml.recusar_comando('criar_missao',
        CASE WHEN (p_briefing->>'origem') ~ '^[0-9]{1,18}$' THEN (p_briefing->>'origem')::bigint END, 'mensagem_repetida');
      WHEN 'ja_na_fila' THEN RETURN ml.recusar_comando('criar_missao',
        CASE WHEN (p_briefing->>'origem') ~ '^[0-9]{1,18}$' THEN (p_briefing->>'origem')::bigint END, 'mensagem_ja_na_fila');
      ELSE NULL;
    END CASE;
  END IF;
  -- O papel e o briefing da prospecção (DEC-104): o negócio, o nicho, o roteiro e o ritmo. Na rodada nova, o papel vem
  -- da missão de origem.
  IF p_briefing ? 'origem' AND (p_briefing->>'origem') ~ '^[0-9]{1,18}$' THEN
    SELECT papel INTO v_papel FROM ml.missoes WHERE id = (p_briefing->>'origem')::bigint;
    v_papel := COALESCE(v_papel, 'orcamento');
  END IF;
  IF v_papel NOT IN ('orcamento', 'prospeccao', 'secretaria') THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'papel_invalido');
  END IF;
  -- Na secretária, só o recado do Jean a quem escreveu (DEC-114: a resposta depois que ele marcou o horário no
  -- Projeto, por exemplo); a rodada nova não existe, porque ela não procura ninguém.
  IF v_papel = 'secretaria' AND (NOT (p_briefing ? 'origem') OR COALESCE(p_briefing->>'tipo_lote', '') <> 'recado') THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'papel_invalido');
  END IF;
  IF NOT ml.ritmo_valido(p_briefing->'ritmo_prospeccao') THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'ritmo_invalido');
  END IF;
  IF jsonb_typeof(p_contatos) IS DISTINCT FROM 'array' THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'sem_contatos');
  END IF;
  -- A prospecção a partir de uma busca (DEC-109): quem não pode entrar (o número que não é telefone, o repetido, o
  -- bloqueado, o da lista dos que ela não responde, o que já está numa missão aberta, o que disse não ao negócio há
  -- menos de 6 meses, o que só apareceu numa conversa) fica de fora, em vez de derrubar a prospecção inteira. Quem
  -- ficou de fora vai nas recusas do comando feito, para o Jean saber.
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') AND (p_briefing->>'pular_recusados')::boolean IS TRUE THEN
    FOR c IN SELECT * FROM jsonb_array_elements(p_contatos) LOOP
      v_mot := CASE
        WHEN ml.normalizar_numero(c->>'numero') IS NULL OR COALESCE(c->>'numero_hmac', '') !~ '^[0-9a-f]{64}$' THEN 'numero_invalido'
        WHEN (c->>'numero_hmac') = ANY (v_vis) THEN 'numero_repetido'
        WHEN EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = c->>'numero_hmac') THEN 'bloqueado'
        WHEN EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = c->>'numero_hmac') THEN 'nao_responder'
        WHEN EXISTS (SELECT 1 FROM ml.contatos k WHERE k.numero_hmac = c->>'numero_hmac' AND k.ativo) THEN 'ja_em_missao_ativa'
        WHEN EXISTS (SELECT 1 FROM ml.sem_interesse s WHERE s.numero_hmac = c->>'numero_hmac'
                       AND s.negocio = lower(btrim(COALESCE(p_briefing->>'negocio', ''))) AND s.ate > now()) THEN 'sem_interesse_recente'
        WHEN COALESCE(c->>'origem', '') <> 'indicacao_jean'
             AND EXISTS (SELECT 1 FROM ml.numeros_citados x WHERE x.numero_hmac = c->>'numero_hmac') THEN 'numero_de_conversa'
      END;
      IF v_mot IS NULL THEN
        v_ok := v_ok || jsonb_build_array(c);
        v_vis := v_vis || (c->>'numero_hmac');
      ELSE
        v_pul := v_pul || jsonb_build_object('posicao', i, 'motivo', v_mot);
      END IF;
      i := i + 1;
    END LOOP;
    i := 0;
    IF jsonb_array_length(v_ok) = 0 THEN
      -- Todos recusados: a busca anda do mesmo jeito, para "as próximas" não oferecerem a mesma janela de novo (DEC-167).
      IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') THEN PERFORM ml.andar_busca(p_briefing); END IF;
      PERFORM ml.anotar_comando('criar_missao', NULL, false, 'contato_recusado');
      UPDATE ml.comandos SET recusas = v_pul WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
      RETURN jsonb_build_object('ok', false, 'motivo', 'contato_recusado', 'recusas', v_pul);
    END IF;
    p_contatos := v_ok;
  END IF;
  -- A rodada nova de uma prospecção (iniciativa dela): a saída na mensagem, e nunca para quem disse não (DEC-103).
  IF v_papel = 'prospeccao' AND p_briefing ? 'origem' AND p_briefing->>'tipo_lote' = 'retomada' THEN
    IF NOT ml.tem_saida(p_mensagem) THEN RETURN ml.recusar_comando('criar_missao', NULL, 'sem_saida'); END IF;
    FOR c IN SELECT * FROM jsonb_array_elements(p_contatos) LOOP
      IF EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
                 WHERE k.id = CASE WHEN (c->>'contato_id') ~ '^[0-9]{1,18}$' THEN (c->>'contato_id')::bigint END
                   AND (k.estado = 'sem_interesse'
                        OR EXISTS (SELECT 1 FROM ml.sem_interesse s WHERE s.numero_hmac = k.numero_hmac
                                     AND s.negocio = mi.negocio AND s.ate > now()))) THEN
        v_rec := v_rec || jsonb_build_object('posicao', i, 'motivo', 'sem_interesse_recente');
      END IF;
      i := i + 1;
    END LOOP;
    IF jsonb_array_length(v_rec) > 0 THEN
      PERFORM ml.anotar_comando('criar_missao', (p_briefing->>'origem')::bigint, false, 'contato_recusado');
      UPDATE ml.comandos SET recusas = v_rec WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
      RETURN jsonb_build_object('ok', false, 'motivo', 'contato_recusado', 'recusas', v_rec);
    END IF;
  END IF;
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') THEN
    IF COALESCE(btrim(p_briefing->>'negocio'), '') = '' OR COALESCE(btrim(p_briefing->'roteiro'->>'nicho'), '') = '' THEN
      RETURN ml.recusar_comando('criar_missao', NULL, 'briefing_incompleto');
    END IF;
    IF lower(btrim(p_briefing->>'negocio')) !~ '^[a-z0-9 _-]{1,60}$' THEN
      RETURN ml.recusar_comando('criar_missao', NULL, 'negocio_invalido');
    END IF;
    -- Sem o manual do negócio (manuais/negocio_<nome>.md, publicado no Merge), ela ficaria sem fatos e sem preço:
    -- recusa, e o Projeto diz ao Jean que falta o manual, que entra por PR (DEC-164).
    IF ml.ler_manual('negocio_' || regexp_replace(lower(btrim(p_briefing->>'negocio')), '[^a-z0-9_]', '_', 'g')) IS NULL THEN
      RETURN ml.recusar_comando('criar_missao', NULL, 'sem_manual');
    END IF;
    -- A abertura diz como sair (trava 31): a A (a mensagem) e, se houver, a B.
    IF NOT ml.tem_saida(p_mensagem) OR (COALESCE(btrim(p_briefing->'roteiro'->>'abertura_b'), '') <> ''
                                        AND NOT ml.tem_saida(p_briefing->'roteiro'->>'abertura_b')) THEN
      RETURN ml.recusar_comando('criar_missao', NULL, 'sem_saida');
    END IF;
    -- Quem disse "não tenho interesse" a este negócio nos últimos 6 meses não entra (DEC-103).
    DELETE FROM ml.sem_interesse WHERE ate < now();
    FOR c IN SELECT * FROM jsonb_array_elements(p_contatos) LOOP
      IF EXISTS (SELECT 1 FROM ml.sem_interesse s WHERE s.numero_hmac = c->>'numero_hmac'
                   AND s.negocio = lower(btrim(p_briefing->>'negocio'))) THEN
        v_rec := v_rec || jsonb_build_object('posicao', i, 'motivo', 'sem_interesse_recente');
      END IF;
      i := i + 1;
    END LOOP;
    IF jsonb_array_length(v_rec) > 0 THEN
      PERFORM ml.anotar_comando('criar_missao', NULL, false, 'contato_recusado');
      UPDATE ml.comandos SET recusas = v_rec WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
      RETURN jsonb_build_object('ok', false, 'motivo', 'contato_recusado', 'recusas', v_rec);
    END IF;
  END IF;
  -- Quem só está ativo na secretária, sem nada para sair, pode entrar num orçamento ou numa prospecção: o contato da
  -- secretária fica inativo antes (DEC-110), e reabre se a pessoa voltar a escrever depois.
  IF jsonb_typeof(p_contatos) = 'array' THEN
    UPDATE ml.contatos k SET ativo = false
    FROM ml.missoes mi
    WHERE mi.id = k.missao_id AND mi.papel = 'secretaria' AND k.ativo
      AND k.numero_hmac IN (SELECT e->>'numero_hmac' FROM jsonb_array_elements(p_contatos) e WHERE e ? 'numero_hmac')
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.estado = 'na_fila');
  END IF;
  -- O recado do Jean a quem escreveu à secretária reabre o contato que ficou inativo pelos 7 dias (DEC-114), como quando
  -- a pessoa volta a escrever: só o contato daquela secretária, que não pediu para sair e não está noutra missão aberta.
  IF v_papel = 'secretaria' AND jsonb_typeof(p_contatos) = 'array' THEN
    UPDATE ml.contatos k SET ativo = true
    WHERE k.missao_id = (p_briefing->>'origem')::bigint AND NOT k.ativo AND k.estado <> 'saiu' AND k.apagado_em IS NULL
      AND EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.estado <> 'encerrada')
      AND k.id IN (SELECT (e->>'contato_id')::bigint FROM jsonb_array_elements(p_contatos) e WHERE (e->>'contato_id') ~ '^[0-9]{1,18}$')
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo);
  END IF;
  r := ml.criar_missao(p_briefing, p_contatos);
  IF NOT (r->>'ok')::boolean THEN
    IF r ? 'recusas' THEN
      -- O comando que a ml.criar_missao acabou de anotar, nesta mesma sessão (o currval não vê o de outra).
      UPDATE ml.comandos SET recusas = r->'recusas'
      WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
    END IF;
    RETURN r;
  END IF;
  IF p_briefing ? 'origem' THEN
    v_ids := ARRAY(SELECT (e->>'contato_id')::bigint FROM jsonb_array_elements(p_contatos) e);
  ELSE
    v_ids := ARRAY(SELECT k.id FROM ml.contatos k WHERE k.missao_id = (r->>'missao_id')::bigint);
  END IF;
  -- O recado é ordem do Jean, que ele já viu e confirmou: sai sem esperar o "aprovar lote" (DEC-097).
  IF p_briefing->>'tipo_lote' = 'recado' THEN
    UPDATE ml.lotes SET liberado = true, decidido_em = COALESCE(decidido_em, now()) WHERE id = (r->>'lote_id')::bigint;
  END IF;
  v_mis := (r->>'missao_id')::bigint;
  -- O apelido (o nome da missão nos avisos, DEC-106) e, na prospecção, o negócio, o ritmo e o roteiro (DEC-104, DEC-105).
  IF NOT (p_briefing ? 'origem') THEN
    UPDATE ml.missoes SET papel = v_papel, apelido = NULLIF(left(btrim(p_briefing->>'apelido'), 120), ''),
      negocio = CASE WHEN v_papel = 'prospeccao' THEN lower(btrim(p_briefing->>'negocio')) END,
      ritmo_prospeccao = CASE WHEN v_papel = 'prospeccao' THEN p_briefing->'ritmo_prospeccao' END
    WHERE id = v_mis;
  END IF;
  -- Na prospecção nova, o Jean entra no "pode dizer" como ela o apresenta (DEC-130): sem isso, a conferência de saída
  -- reteria toda mensagem que cita o Jean ("isso eu levo ao Jean").
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') THEN
    UPDATE ml.missoes SET pode_dizer = array_append(COALESCE(pode_dizer, '{}'), 'o Jean, que cuida pessoalmente da implantação')
    WHERE id = v_mis AND NOT ('o Jean, que cuida pessoalmente da implantação' = ANY (COALESCE(pode_dizer, '{}')));
  END IF;
  -- O roteiro entra só com a prospecção nova: a versão nova vale para as próximas empresas (DEC-105).
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') AND jsonb_typeof(p_briefing->'roteiro') = 'object' THEN
    v_rot := ml.guardar_roteiro(v_mis, p_briefing->'roteiro', p_mensagem);
    UPDATE ml.missoes SET roteiro_id = v_rot WHERE id = v_mis;
  END IF;
  -- A prospecção que veio de uma busca pelo WhatsApp (DEC-109): a busca lembra até onde foi, e "as próximas" começam
  -- dali (DEC-167). Só anda para a frente, e só quando a missão abriu.
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') THEN PERFORM ml.andar_busca(p_briefing); END IF;
  n := ml.enfileirar_lote((r->>'lote_id')::bigint, p_mensagem, v_ids);
  -- As duas aberturas (DEC-105): com a versão B no roteiro, metade dos contatos do lote, alternando, recebe a B.
  IF v_papel = 'prospeccao' THEN PERFORM ml.dividir_aberturas((r->>'lote_id')::bigint); END IF;
  -- Os que ficaram de fora vão nas recusas do comando feito (o último anotado nesta sessão, o da ml.criar_missao).
  IF jsonb_array_length(v_pul) > 0 THEN
    UPDATE ml.comandos SET recusas = v_pul WHERE id = currval(pg_get_serial_sequence('ml.comandos', 'id'));
    r := r || jsonb_build_object('pulados', v_pul);
  END IF;
  RETURN r || jsonb_build_object('na_fila', n);
END
$fn$;
COMMENT ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) IS 'Workflow 10: a ml.criar_missao com a mensagem do lote na fila; na prospecção, o negócio, o ritmo, o roteiro, as aberturas e quem não pode entrar fora; na secretária, a missão sempre aberta, sem contatos, e o recado do Jean a quem escreveu e a um número novo (DEC-080, DEC-097, DEC-099, DEC-103 a DEC-105, DEC-109, DEC-110, DEC-125, DEC-130); a prospecção de um negócio sem manual é recusada (DEC-164); a busca lembra até onde foi (DEC-167).';

REVOKE ALL ON FUNCTION ml.preparar_prospeccao(integer, text, text, boolean) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) FROM PUBLIC;
