-- 223_prospeccao_avx_missao.sql — A missão de prospecção da AVX (DEC-462, trava 140; parte 2 de prospeccao-avx.md).
-- O que é: os três nichos da AVX na lista; a ml.prospeccao_avx_recusa; a ml.comando_criar_missao (do sql/221) com a
--   recusa no começo e a marca e o papel 4 da prospecção nova; a ml.liberar_envio (do sql/196) com o avx.prospeccao.
-- Quem usa: o 10 (o "criar missão") e o 22 (a liberação de cada envio).
-- Pode rodar de novo: sim (ON CONFLICT DO NOTHING e CREATE OR REPLACE).
-- Apaga dado: não. Muda dado: até três linhas novas na ml.testes_li. Sem BEGIN/COMMIT (já roda numa transação).
-- O detalhe:
--   - a prospecção nova da AVX só com o avx.prospeccao ligado (avx_prospeccao_desligada) e só nos três nichos da AVX
--     do fluxo (nicho_fora_da_avx; o antigo `arquitetura`, do sql/069, fica só para os leads antigos); outro negócio
--     num nicho da AVX, negocio_do_nicho; a rodada nova e a indicação da AVX também só com ele ligado; o recado passa;
--   - a prospecção nova ganha a marca do negócio (rxsync ou avx) e o papel 4, na missão e nos contatos: o gatilho
--     missoes_marca (sql/074) rodava antes de o papel e o negócio serem gravados e deixava a marca jean e o papel 1;
--   - na AVX, o "pode dizer" leva "a equipe da AVX, que cuida pessoalmente de cada projeto", nunca o Jean (trava 101);
--   - com o avx.prospeccao desligado, a iniciativa dela numa prospecção da AVX (a abertura, o retorno) fica na fila;
--     a resposta a quem escreveu e a ordem do Jean seguem. Substitui a DEC-336.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. Os nichos da AVX (seção 2 do fluxo) ----------
-- A chave é a da ml.chave_do_nicho; o termo é o que a busca do Google Maps procura (DEC-243).
INSERT INTO ml.testes_li (nicho, negocio, versao, arquivo, termo) VALUES
  ('escritorios_de_arquitetura', 'avx', '2026-12-v2', 'docs/juridico/legitimo-interesse-arquitetura.md', 'escritório de arquitetura'),
  ('escritorios_de_design_de_interiores', 'avx', NULL, NULL, 'escritório de design de interiores'),
  ('construtoras_e_incorporadoras', 'avx', NULL, NULL, 'construtora e incorporadora')
ON CONFLICT (nicho) DO NOTHING;

-- ---------- 2. A recusa da prospecção da AVX ----------
-- O motivo da recusa, ou nada: a prospecção nova da AVX só com o avx.prospeccao ligado (ligado, construído, com o
-- avx.tudo e sem o "parar tudo") e num nicho da AVX da lista; o nicho da AVX nunca noutro negócio; a rodada nova e a
-- indicação numa prospecção da AVX também só com ele ligado. O recado do Jean e o que não é prospecção passam.
CREATE OR REPLACE FUNCTION ml.prospeccao_avx_recusa(p_briefing jsonb)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_papel text;
  v_neg   text;
  v_nneg  text;
BEGIN
  IF jsonb_typeof(p_briefing) IS DISTINCT FROM 'object' THEN RETURN NULL; END IF;
  IF p_briefing ? 'origem' THEN
    IF COALESCE(p_briefing->>'tipo_lote', '') = 'recado' OR COALESCE(p_briefing->>'origem', '') !~ '^[0-9]{1,18}$' THEN
      RETURN NULL;
    END IF;
    SELECT mi.papel, mi.negocio INTO v_papel, v_neg FROM ml.missoes mi WHERE mi.id = (p_briefing->>'origem')::bigint;
    IF v_papel = 'prospeccao' AND v_neg = 'avx' AND NOT ml.touch_point_ligado('avx.prospeccao') THEN
      RETURN 'avx_prospeccao_desligada';
    END IF;
    RETURN NULL;
  END IF;
  IF COALESCE(NULLIF(btrim(p_briefing->>'papel'), ''), 'orcamento') <> 'prospeccao' THEN RETURN NULL; END IF;
  v_neg := lower(btrim(COALESCE(p_briefing->>'negocio', '')));
  SELECT t.negocio INTO v_nneg FROM ml.testes_li t WHERE t.nicho = ml.chave_do_nicho(p_briefing->'roteiro'->>'nicho');
  IF v_neg = 'avx' THEN
    IF NOT ml.touch_point_ligado('avx.prospeccao') THEN RETURN 'avx_prospeccao_desligada'; END IF;
    -- Os três nichos do fluxo; o antigo `arquitetura` (sql/069) é o mesmo de escritorios_de_arquitetura e fica só
    -- para os leads antigos, sem abordagem nova.
    IF v_nneg IS DISTINCT FROM 'avx' OR ml.chave_do_nicho(p_briefing->'roteiro'->>'nicho') NOT IN
         ('escritorios_de_arquitetura', 'escritorios_de_design_de_interiores', 'construtoras_e_incorporadoras') THEN
      RETURN 'nicho_fora_da_avx';
    END IF;
  ELSIF v_nneg = 'avx' THEN
    RETURN 'negocio_do_nicho';
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.prospeccao_avx_recusa(jsonb) IS 'A recusa da prospecção da AVX no "criar missão" (DEC-462, trava 140): avx_prospeccao_desligada (a nova, a rodada nova ou a indicação, com o avx.prospeccao desligado), nicho_fora_da_avx (a nova fora dos nichos da AVX da ml.testes_li) ou negocio_do_nicho (outro negócio num nicho da AVX); nada no recado do Jean e no que não é prospecção.';
REVOKE ALL ON FUNCTION ml.prospeccao_avx_recusa(jsonb) FROM PUBLIC;

-- ---------- 3. A ml.comando_criar_missao do sql/221: a recusa no começo, a marca e o papel 4, o pode dizer da AVX ----------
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
  v_emp  text[] := '{}';
  v_chv  text[];
  v_neg  text := lower(btrim(COALESCE(p_briefing->>'negocio', '')));
  v_quem jsonb := '{}';
BEGIN
  -- A prospecção da AVX (DEC-462, trava 140): só com o avx.prospeccao ligado e só nos nichos da AVX da lista; o nicho da
  -- AVX nunca numa prospecção de outro negócio. Antes de tudo, também para a rodada nova e a indicação.
  v_mot := ml.prospeccao_avx_recusa(p_briefing);
  IF v_mot IS NOT NULL THEN
    RETURN ml.recusar_comando('criar_missao',
      CASE WHEN (p_briefing->>'origem') ~ '^[0-9]{1,18}$' THEN (p_briefing->>'origem')::bigint END, v_mot);
  END IF;
  -- A indicação de quem decide, pela ordem do Jean (DEC-465): o caminho da DEC-196 numa prospecção que já existe.
  IF p_briefing->>'tipo_lote' = 'indicacao' THEN
    RETURN ml.indicacao_do_jean(p_briefing, p_contatos, p_mensagem);
  END IF;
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
  -- O recado a um contato que já está no banco (DEC-354): pelo número dele no banco (o contato_id) ou pelo nome do
  -- CRM, sem o Jean digitar o telefone. Vira o recado na missão do contato, como o recado a quem escreveu.
  IF NOT (p_briefing ? 'origem') AND COALESCE(p_briefing->>'tipo_lote', '') = 'recado' THEN
    r := ml.contato_do_recado(p_contatos);
    IF r IS NOT NULL THEN
      IF NOT (r->>'ok')::boolean THEN RETURN r; END IF;
      v_quem := jsonb_build_object('para', jsonb_build_object('contato_id', (r->>'contato_id')::bigint, 'nome', r->>'nome'));
      p_briefing := jsonb_build_object('origem', r->>'missao_id', 'tipo_lote', 'recado');
      p_contatos := jsonb_build_array(jsonb_build_object('contato_id', (r->>'contato_id')::bigint));
    END IF;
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
  -- Os retornos da prospecção (DEC-182, DEC-183): 0, 1 ou 2 (vazio é 2) e o retorno a frio, ligado ou não.
  IF (p_briefing ? 'retornos' AND NOT (jsonb_typeof(p_briefing->'retornos') = 'number' AND p_briefing->>'retornos' IN ('0', '1', '2')))
     OR (p_briefing ? 'retorno_a_frio' AND jsonb_typeof(p_briefing->'retorno_a_frio') <> 'boolean') THEN
    RETURN ml.recusar_comando('criar_missao', NULL, 'retornos_invalidos');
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
      v_chv := ml.chaves_da_empresa(p_briefing, c->>'numero');
      v_mot := CASE
        WHEN ml.normalizar_numero(c->>'numero') IS NULL OR COALESCE(c->>'numero_hmac', '') !~ '^[0-9a-f]{64}$' THEN 'numero_invalido'
        WHEN (c->>'numero_hmac') = ANY (v_vis) THEN 'numero_repetido'
        WHEN EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = c->>'numero_hmac') THEN 'bloqueado'
        WHEN EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = c->>'numero_hmac') THEN 'nao_responder'
        WHEN EXISTS (SELECT 1 FROM ml.contatos k WHERE k.numero_hmac = c->>'numero_hmac' AND k.ativo) THEN 'ja_em_missao_ativa'
        WHEN EXISTS (SELECT 1 FROM ml.sem_interesse s WHERE s.numero_hmac = c->>'numero_hmac'
                       AND s.negocio = lower(btrim(COALESCE(p_briefing->>'negocio', ''))) AND s.ate > now()) THEN 'sem_interesse_recente'
        -- Quem conversou com ela neste negócio nos 6 meses, e a mesma empresa (DEC-181, DEC-188, trava 51).
        WHEN ml.no_crm_recente(c->>'numero_hmac', v_neg) THEN 'no_crm_recente'
        -- Quem já recebeu mensagem a frio dela, em qualquer missão, não recebe outra de uma lista (DEC-391, trava 51).
        WHEN COALESCE(c->>'origem', '') = 'pesquisa' AND ml.recebeu_frio(c->>'numero_hmac') THEN 'ja_recebeu_a_frio'
        WHEN ml.empresa_de_fora(c->>'numero_hmac', v_chv, v_emp, v_neg) THEN 'mesma_empresa'
        WHEN COALESCE(c->>'origem', '') NOT IN ('indicacao_jean', 'pedido_demonstracao')
             AND EXISTS (SELECT 1 FROM ml.numeros_citados x WHERE x.numero_hmac = c->>'numero_hmac') THEN 'numero_de_conversa'
      END;
      IF v_mot IS NULL THEN
        v_ok := v_ok || jsonb_build_array(c);
        v_vis := v_vis || (c->>'numero_hmac');
        v_emp := v_emp || v_chv;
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
  -- A rodada nova de uma prospecção (iniciativa dela): nunca para quem disse não (DEC-103). A mensagem não precisa
  -- dizer como sair (DEC-177).
  IF v_papel = 'prospeccao' AND p_briefing ? 'origem' AND p_briefing->>'tipo_lote' = 'retomada' THEN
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
    -- Quem disse "não tenho interesse" a este negócio nos últimos 6 meses não entra (DEC-103).
    -- E quem conversou com ela neste negócio nos 6 meses, ou é da mesma empresa de alguém assim ou de outro desta
    -- prospecção (DEC-181, DEC-188, trava 51).
    DELETE FROM ml.sem_interesse WHERE ate < now();
    v_emp := '{}';
    FOR c IN SELECT * FROM jsonb_array_elements(p_contatos) LOOP
      v_chv := ml.chaves_da_empresa(p_briefing, c->>'numero');
      IF EXISTS (SELECT 1 FROM ml.sem_interesse s WHERE s.numero_hmac = c->>'numero_hmac'
                   AND s.negocio = lower(btrim(p_briefing->>'negocio'))) THEN
        v_rec := v_rec || jsonb_build_object('posicao', i, 'motivo', 'sem_interesse_recente');
      ELSIF ml.no_crm_recente(c->>'numero_hmac', v_neg) THEN
        v_rec := v_rec || jsonb_build_object('posicao', i, 'motivo', 'no_crm_recente');
      -- Quem já recebeu mensagem a frio dela, em qualquer missão, não recebe outra de uma lista (DEC-391, trava 51);
      -- a pessoa que o Jean nomeia (indicacao_jean) segue livre (DEC-342).
      ELSIF COALESCE(c->>'origem', '') = 'pesquisa' AND ml.recebeu_frio(c->>'numero_hmac') THEN
        v_rec := v_rec || jsonb_build_object('posicao', i, 'motivo', 'ja_recebeu_a_frio');
      ELSIF ml.empresa_de_fora(c->>'numero_hmac', v_chv, v_emp, v_neg) THEN
        v_rec := v_rec || jsonb_build_object('posicao', i, 'motivo', 'mesma_empresa');
      END IF;
      v_emp := v_emp || v_chv;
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
  -- As pessoas da prospecção que veio de uma busca ficam ligadas à empresa, pelo site ou pelo lugar (DEC-188).
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') THEN PERFORM ml.ligar_empresas_da_busca(p_briefing, v_mis); END IF;
  -- O apelido (o nome da missão nos avisos, DEC-106) e, na prospecção, o negócio, o ritmo e o roteiro (DEC-104, DEC-105).
  IF NOT (p_briefing ? 'origem') THEN
    UPDATE ml.missoes SET papel = v_papel, apelido = NULLIF(left(btrim(p_briefing->>'apelido'), 120), ''),
      negocio = CASE WHEN v_papel = 'prospeccao' THEN lower(btrim(p_briefing->>'negocio')) END,
      ritmo_prospeccao = CASE WHEN v_papel = 'prospeccao' THEN p_briefing->'ritmo_prospeccao' END,
      retornos = CASE WHEN v_papel = 'prospeccao' THEN (p_briefing->>'retornos')::smallint END,
      retorno_a_frio = v_papel = 'prospeccao' AND COALESCE((p_briefing->>'retorno_a_frio')::boolean, false),
      -- A marca e o papel 4 da prospecção (DEC-256, DEC-462): o gatilho missoes_marca rodou antes do papel e do negócio.
      marca = CASE WHEN v_papel = 'prospeccao' AND v_neg IN ('rxsync', 'avx') THEN v_neg ELSE marca END,
      papel_negocio = CASE WHEN v_papel = 'prospeccao' THEN 4 ELSE papel_negocio END
    WHERE id = v_mis;
    IF v_papel = 'prospeccao' THEN
      UPDATE ml.contatos k SET marca = mi.marca, papel_negocio = mi.papel_negocio
      FROM ml.missoes mi WHERE mi.id = v_mis AND k.missao_id = v_mis
        AND (k.marca IS DISTINCT FROM mi.marca OR k.papel_negocio IS DISTINCT FROM mi.papel_negocio);
    END IF;
  END IF;
  -- Na prospecção nova, o Jean entra no "pode dizer" como ela o apresenta (DEC-130): sem isso, a conferência de saída
  -- reteria toda mensagem que cita o Jean ("isso eu levo ao Jean").
  -- Na AVX, para fora é sempre a equipe, nunca o nome do Jean (trava 101, DEC-333, DEC-462): a frase do manual da AVX.
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') THEN
    v_mot := CASE WHEN v_neg = 'avx' THEN 'a equipe da AVX, que cuida pessoalmente de cada projeto'
                  ELSE 'o Jean, que cuida pessoalmente da implantação' END;
    UPDATE ml.missoes SET pode_dizer = array_append(COALESCE(pode_dizer, '{}'), v_mot)
    WHERE id = v_mis AND NOT (v_mot = ANY (COALESCE(pode_dizer, '{}')));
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
  RETURN r || jsonb_build_object('na_fila', n) || v_quem;
END
$fn$;
COMMENT ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) IS 'O recado também pelo contato_id ou pelo nome do CRM (DEC-354, sql/141). Workflow 10: a ml.criar_missao com a mensagem do lote na fila; na prospecção, o negócio, o ritmo, o roteiro, as aberturas e quem não pode entrar fora; na secretária, a missão sempre aberta, sem contatos, e o recado do Jean a quem escreveu e a um número novo (DEC-080, DEC-097, DEC-099, DEC-103 a DEC-105, DEC-109, DEC-110, DEC-125, DEC-130); a prospecção de um negócio sem manual é recusada (DEC-164); a busca lembra até onde foi (DEC-167); a abertura não precisa dizer como sair (DEC-177); quem conversou no negócio nos 6 meses e a mesma empresa ficam de fora, e as empresas se ligam pela busca (DEC-181, DEC-188); os retornos e o retorno a frio (DEC-182, DEC-183); a origem pedido_demonstracao (DEC-272); quem já recebeu mensagem a frio dela, de uma lista, fica de fora (DEC-391); a indicação de quem decide pela ordem do Jean, no tipo_lote indicacao (DEC-465); a prospecção da AVX só com o avx.prospeccao ligado e só nos nichos da AVX, e o nicho da AVX só na AVX; na AVX, o pode dizer leva a equipe, nunca o Jean; a prospecção nova com a marca do negócio e o papel 4 (DEC-256, DEC-462, trava 140, trava 101).';
REVOKE ALL ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) FROM PUBLIC;

-- ---------- 4. A ml.liberar_envio do sql/196, com só o avx.prospeccao na prospecção da AVX ----------
CREATE OR REPLACE FUNCTION ml.liberar_envio(p_mensagem bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  g ml.estado_geral;
  m ml.mensagens;
  k ml.contatos;
  mi ml.missoes;
  l ml.lotes;
  v_descartar text;
BEGIN
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem FOR UPDATE;
  IF NOT FOUND OR m.estado <> 'na_fila' OR m.direcao <> 'saida' THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'nao_esta_na_fila'); END IF;
  IF g.parado THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'parar_tudo'); END IF;              -- trava 13
  IF NOT g.numero_no_ar THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'numero_fora'); END IF;   -- trava 12
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = m.numero_hmac) THEN v_descartar := 'bloqueado';      -- trava 1
  ELSIF EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = m.numero_hmac) THEN v_descartar := 'nao_responder'; -- trava 28
  ELSIF m.contato_id IS NULL THEN v_descartar := 'sem_contato';
  END IF;
  IF v_descartar IS NULL THEN
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
    IF m.lote_id IS NOT NULL THEN SELECT * INTO l FROM ml.lotes WHERE id = m.lote_id; END IF;
    IF k.estado = 'saiu' THEN v_descartar := 'saiu';
    ELSIF l.recusado THEN v_descartar := 'lote_recusado';
    -- Quem só pediu a resposta (o pedido do titular, DEC-312, trava 95): nada por iniciativa dela, nem pelo contato de
    -- outra missão da mesma marca com o mesmo número (a pedida, a cobrança, a vez da retomada, o retorno, o lote da
    -- prospecção). A resposta a quem escreveu e a ordem do Jean (o recado, o agradecimento) seguem. O retorno que a
    -- própria pessoa pediu na conversa passa: só o ligado a um pedido válido dela, um por pedido (DEC-327, trava 107).
    ELSIF (m.iniciativa IS NOT NULL OR m.retorno OR (m.lote_id IS NOT NULL AND COALESCE(l.tipo, '') NOT IN ('recado', 'agradecimento')))
          AND EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = m.numero_hmac AND x.so_responder
                        AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
                        AND x.marca IS NOT DISTINCT FROM COALESCE(k.marca, mi.marca))
          AND NOT (m.retorno AND m.iniciativa IS NULL AND m.lote_id IS NULL
                   AND EXISTS (SELECT 1 FROM ml.retornos_pedidos p
                               WHERE p.mensagem_id = COALESCE(m.parte_de, m.id) AND p.contato_id = m.contato_id
                                 AND p.cancelado_em IS NULL)) THEN v_descartar := 'so_responder';
    ELSIF mi.estado = 'encerrada' AND COALESCE(l.tipo, '') <> 'agradecimento' AND NOT m.depois_da_missao THEN v_descartar := 'missao_encerrada';
    END IF;
  END IF;
  IF v_descartar IS NOT NULL THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = v_descartar WHERE id = m.id;
    RETURN jsonb_build_object('liberar', false, 'motivo', v_descartar);
  END IF;
  -- Fica na fila (trava 7, a pausa e o horário).
  IF m.lote_id IS NOT NULL AND NOT l.liberado THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'lote_nao_liberado'); END IF;
  -- Só o agradecimento e a resposta a quem voltou depois da missão (DEC-178) chegam aqui com a missão encerrada; a
  -- resposta depois da missão não espera a missão (ela já acabou, ou o contato saiu dela), menos a pausa.
  -- A missão pausada segura também a resposta a quem saiu dela como "não atende".
  IF mi.estado = 'encerrada' OR (m.depois_da_missao AND mi.estado <> 'pausada') THEN NULL;
  -- O recado do Jean sai com a missão pausada ou com o parecer pronto (DEC-097); na que ainda espera a aprovação do
  -- primeiro lote, espera com ela, para não chegar antes da primeira mensagem.
  -- O agradecimento também (o do "esquecer", DEC-145).
  ELSIF mi.estado <> 'em_andamento' AND NOT (COALESCE(l.tipo, '') IN ('recado', 'agradecimento') AND mi.estado IN ('pausada', 'parecer_pronto')) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'missao_' || mi.estado);
  END IF;
  -- O jean.tudo desligado segura tudo do papel 1 (a parte pessoal), menos a ordem do Jean (o recado e o agradecimento),
  -- como a pausa (DEC-308). Os papéis 2, 3 e 4 não passam por aqui.
  IF COALESCE(mi.marca, 'jean') = 'jean' AND COALESCE(mi.papel_negocio, CASE WHEN mi.papel = 'prospeccao' THEN 4 ELSE 1 END) = 1
     AND COALESCE(l.tipo, '') NOT IN ('recado', 'agradecimento') AND NOT ml.touch_point_ligado('jean.tudo') THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'jean_parado');
  END IF;
  -- A prospecção da AVX só com o avx.prospeccao ligado (DEC-462, trava 140): desligado (ou o avx.tudo), a iniciativa
  -- dela (a abertura, o lote, o retorno) fica na fila; a resposta a quem escreveu, a ordem do Jean e a parte que
  -- continua uma mensagem seguem.
  IF mi.papel = 'prospeccao' AND mi.negocio = 'avx' AND (m.iniciativa IS NOT NULL OR m.retorno OR NOT ml.sai_na_hora(m.id))
     AND NOT ml.continua_parte(m.id) AND NOT ml.touch_point_ligado('avx.prospeccao') THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'avx_prospeccao_desligada');
  END IF;
  -- A janela e o horário limitam só a iniciativa dela; a resposta a quem escreveu e a ordem do Jean (o recado, o
  -- agradecimento) saem na hora (DEC-093, DEC-097).
  -- A parte 2 ou 3 de uma mensagem cuja primeira já saiu (a abertura em duas, a resposta separada) continua o que
  -- começou: não espera de novo a janela nem o ritmo (DEC-195).
  -- A mensagem por iniciativa dela (a pedida, a cobrança, a vez da retomada) espera a janela, mesmo a quem já escreveu
  -- (DEC-277): ela entrou na fila na janela, mas a pausa ou o número fora podem tê-la segurado até a noite.
  IF (m.iniciativa IS NOT NULL OR NOT ml.sai_na_hora(m.id)) AND NOT ml.continua_parte(m.id)
     AND (NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now())) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'fora_do_horario');                                       -- trava 2
  END IF;
  -- O ritmo da prospecção, o que o Jean mandou no briefing (trava 30, DEC-101): só a iniciativa dela.
  IF mi.papel = 'prospeccao' AND NOT ml.sai_na_hora(m.id) AND NOT ml.continua_parte(m.id) THEN
    v_descartar := ml.ritmo_segura(mi.id);
    -- O retorno (DEC-182) segue o ritmo (o por dia e o intervalo), mas o "parar em" do ritmo só para as aberturas: o
    -- acompanhamento de quem se interessou precisa chegar a um fim (DEC-184).
    IF v_descartar = 'ritmo_parou' AND m.retorno THEN v_descartar := NULL; END IF;
    IF v_descartar IS NOT NULL THEN RETURN jsonb_build_object('liberar', false, 'motivo', v_descartar); END IF;
  END IF;
  -- A cota de abordagens novas (DEC-418, trava 126), repartida entre as frentes (DEC-423): a primeira mensagem da
  -- empresa, sem cota no horário ou fora da vez da frente dela, volta ao fim da fila (o 22 marca a tentativa) e não prende
  -- as outras; a ml.reservar_envio conta de verdade, na hora de sair.
  IF mi.da_empresa AND COALESCE(l.tipo, '') = 'primeiro' AND m.parte_de IS NULL
     AND NOT EXISTS (SELECT 1 FROM ml.abordagens a WHERE a.mensagem_id = m.id) AND ml.cota_do_horario_cheia(m.id) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'cota_do_horario');
  END IF;
  RETURN jsonb_build_object('liberar', true, 'motivo', NULL);
END
$fn$;
COMMENT ON FUNCTION ml.liberar_envio(bigint) IS 'As travas na hora de enviar: o parar tudo, o jean.tudo no papel 1 (menos a ordem do Jean, DEC-308), o número, o bloqueio, a lista do não responder, quem só pediu a resposta (nada por iniciativa dela, DEC-312, trava 95, menos o retorno que a própria pessoa pediu, um por pedido, DEC-327, trava 107), o lote, a missão, a janela e o horário (menos para a resposta, a ordem do Jean e a parte que continua uma mensagem) e o ritmo da prospecção (o retorno também, menos o parar em), e a cota de abordagens novas da empresa, repartida entre as frentes (DEC-418, DEC-423) (DEC-093, DEC-097, DEC-101, DEC-178, DEC-182, DEC-195); a iniciativa marcada espera a janela também a quem já escreveu (DEC-277); a iniciativa numa prospecção da AVX só com o avx.prospeccao ligado (DEC-462, trava 140).';
REVOKE ALL ON FUNCTION ml.liberar_envio(bigint) FROM PUBLIC;
