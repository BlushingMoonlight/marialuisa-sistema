-- 247_prospeccao_sem_o_jean_e_pergunta_unica.sql — Três defeitos: o Jean fora do "pode dizer" da RXSync, a recusa a frio
-- entre a AVX e a RXSync, e a pergunta "como chegou" que saía duas vezes (DEC-496; trava 101; trava 135; seção 5 de
-- docs/fluxo/prospeccao-avx.md).
-- O que é:
--   1. O "pode dizer" da prospecção nova da RXSync nascia com "o Jean, que cuida pessoalmente da implantação" e dependia
--      do gatilho ml.pode_dizer_sem_o_jean para virar a equipe. A ml.comando_criar_missao grava direto "a equipe da
--      RXSync, que cuida pessoalmente da implantação" (e a da AVX continua com a frase dela); só o negócio sem marca
--      segue com o Jean. Acerto único: toda missão da RXSync ou da AVX que ainda cita o Jean no "pode dizer" passa pela
--      ml.sem_o_jean, e a da AVX com a frase da RXSync fica com a frase da AVX.
--   2. A ml.contato_da_outra_marca e o motivo contato_da_outra_marca: a lista de uma prospecção da RXSync recusa quem já
--      é contato da AVX, e a da AVX quem já é contato da RXSync (a pessoa com contato gravado na outra marca, fora o apagado e
--      o esquecido); a pessoa que o Jean nomeia (indicacao_jean) e o pedido de demonstração seguem livres (DEC-342).
--   3. A ml.como_chegou_gravar conta como perguntada a resposta retida que leva a pergunta: o Jean a soltava, a pergunta
--      chegava, e a resposta seguinte da pessoa perguntava de novo. Se a retida não sai, vale a regra da pergunta que não
--      saiu (sql/234).
-- Quem usa: o 10 (o "criar missão") e o 21 ("Gravar a resposta").
-- Pode rodar de novo: sim (CREATE OR REPLACE; o acerto só troca o que ainda cita o Jean). Apaga dado: não. Muda dado: o
--   "pode dizer" das missões de marca que ainda citam o Jean. Sem BEGIN/COMMIT (o arquivo inteiro já roda numa transação).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 2. Quem já é contato da outra marca ----------
CREATE OR REPLACE FUNCTION ml.contato_da_outra_marca(p_hmac text, p_negocio text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p_hmac IS NOT NULL AND p_negocio IN ('rxsync', 'avx') AND (
    EXISTS (SELECT 1 FROM ml.contatos k
            WHERE k.numero_hmac = p_hmac AND k.apagado_em IS NULL AND k.esquecido_em IS NULL
              AND (k.marca IN ('rxsync', 'avx') AND k.marca <> p_negocio
                   OR k.negocio_interesse IN ('rxsync', 'avx') AND k.negocio_interesse <> p_negocio)));
$fn$;
COMMENT ON FUNCTION ml.contato_da_outra_marca(text, text) IS 'O número já é contato da outra marca: a prospecção da RXSync não aborda a frio quem é da AVX, e a da AVX não aborda quem é da RXSync (DEC-496; fluxo prospeccao-avx.md, seção 5). Falso para outro negócio.';
REVOKE ALL ON FUNCTION ml.contato_da_outra_marca(text, text) FROM PUBLIC;

-- ---------- 1 e 2. A ml.comando_criar_missao do sql/223 ----------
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
        -- Uma marca não aborda a frio quem já é contato da outra (DEC-496, fluxo prospeccao-avx.md seção 5); a pessoa que o
        -- Jean nomeia (indicacao_jean) segue livre (DEC-342).
        WHEN COALESCE(c->>'origem', '') NOT IN ('indicacao_jean', 'pedido_demonstracao')
             AND ml.contato_da_outra_marca(c->>'numero_hmac', v_neg) THEN 'contato_da_outra_marca'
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
      ELSIF COALESCE(c->>'origem', '') NOT IN ('indicacao_jean', 'pedido_demonstracao')
            AND ml.contato_da_outra_marca(c->>'numero_hmac', v_neg) THEN
        v_rec := v_rec || jsonb_build_object('posicao', i, 'motivo', 'contato_da_outra_marca');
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
  -- Na RXSync e na AVX, para fora é sempre a equipe, nunca o nome do Jean (trava 101, DEC-333, DEC-462, DEC-496): a
  -- frase do manual de cada uma; só o negócio de outro nome (sem manual de marca) segue com o Jean.
  IF v_papel = 'prospeccao' AND NOT (p_briefing ? 'origem') THEN
    v_mot := CASE WHEN v_neg = 'avx' THEN 'a equipe da AVX, que cuida pessoalmente de cada projeto'
                  WHEN v_neg = 'rxsync' THEN 'a equipe da RXSync, que cuida pessoalmente da implantação'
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
COMMENT ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) IS 'O recado também pelo contato_id ou pelo nome do CRM (DEC-354, sql/141). Workflow 10: a ml.criar_missao com a mensagem do lote na fila; na prospecção, o negócio, o ritmo, o roteiro, as aberturas e quem não pode entrar fora; na secretária, a missão sempre aberta, sem contatos, e o recado do Jean a quem escreveu e a um número novo (DEC-080, DEC-097, DEC-099, DEC-103 a DEC-105, DEC-109, DEC-110, DEC-125, DEC-130); a prospecção de um negócio sem manual é recusada (DEC-164); a busca lembra até onde foi (DEC-167); a abertura não precisa dizer como sair (DEC-177); quem conversou no negócio nos 6 meses e a mesma empresa ficam de fora, e as empresas se ligam pela busca (DEC-181, DEC-188); os retornos e o retorno a frio (DEC-182, DEC-183); a origem pedido_demonstracao (DEC-272); quem já recebeu mensagem a frio dela, de uma lista, fica de fora (DEC-391); a indicação de quem decide pela ordem do Jean, no tipo_lote indicacao (DEC-465); a prospecção da AVX só com o avx.prospeccao ligado e só nos nichos da AVX, e o nicho da AVX só na AVX; na AVX, o pode dizer leva a equipe, nunca o Jean; a prospecção nova com a marca do negócio e o papel 4 (DEC-256, DEC-462, trava 140, trava 101). A prospecção de um negócio recusa (contato_da_outra_marca) quem já é contato do outro, salvo a pessoa que o Jean indica (DEC-496); o pode dizer da RXSync e da AVX leva "a equipe", nunca o Jean (trava 101).';
REVOKE ALL ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) FROM PUBLIC;
-- ---------- 1. Acerto único do "pode dizer" ----------
-- A missão da RXSync ou da AVX que ainda cita o Jean: o gatilho pode_dizer_sem_o_jean refaz o texto (ml.sem_o_jean).
UPDATE ml.missoes SET pode_dizer = pode_dizer
WHERE (marca IN ('rxsync', 'avx') OR (papel IS DISTINCT FROM 'orcamento' AND papel IS DISTINCT FROM 'secretaria' AND negocio IN ('rxsync', 'avx')))
  AND EXISTS (SELECT 1 FROM unnest(pode_dizer) u(p) WHERE ml.sem_o_jean(u.p, COALESCE(NULLIF(marca, ''), negocio)) IS DISTINCT FROM u.p);
-- A missão da AVX com a frase da RXSync (feita antes do sql/223): a frase da AVX.
UPDATE ml.missoes SET pode_dizer = array_replace(pode_dizer, 'a equipe da AVX, que cuida pessoalmente da implantação',
                                                 'a equipe da AVX, que cuida pessoalmente de cada projeto')
WHERE (marca = 'avx' OR negocio = 'avx') AND 'a equipe da AVX, que cuida pessoalmente da implantação' = ANY (pode_dizer);

-- ---------- 3. A pergunta que a resposta retida leva ----------
CREATE OR REPLACE FUNCTION ml.como_chegou_gravar(p_contato bigint, p_mensagem bigint, p_campos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  e jsonb; v_fonte text; v_perguntou boolean;
BEGIN
  IF p_mensagem IS NULL OR p_campos IS NULL OR jsonb_typeof(p_campos) <> 'object' THEN RETURN NULL; END IF;
  IF NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.id = p_mensagem AND m.contato_id = p_contato AND m.direcao = 'entrada') THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'nao_e_resposta');
  END IF;
  e := ml.como_chegou_da_conversa(p_contato);
  IF e IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale'); END IF;
  -- A pergunta que não saiu (DEC-475): a linha "perguntada" sai, e esta resposta vale como se ela não tivesse perguntado.
  IF (e->>'nao_saiu')::boolean IS TRUE THEN
    DELETE FROM ml.fonte_declarada WHERE contato_id = p_contato AND como = 'perguntou' AND fonte IS NULL;
  END IF;
  v_fonte := lower(btrim(COALESCE(p_campos->>'fonte', '')));
  IF v_fonte = '' OR v_fonte = 'prospeccao' OR NOT (v_fonte = ANY (ml.como_chegou_chaves())) THEN v_fonte := NULL; END IF;
  v_perguntou := (p_campos->>'perguntou') = 'true';
  IF (e->>'esperando')::boolean THEN
    -- A resposta à pergunta: a chave, ou "sem resposta" (não insiste).
    IF v_fonte IS NOT NULL THEN
      UPDATE ml.fonte_declarada SET fonte = v_fonte, respondida_em = now() WHERE contato_id = p_contato AND fonte IS NULL;
      RETURN jsonb_build_object('ok', true, 'gravou', 'respondeu');
    END IF;
    UPDATE ml.fonte_declarada SET como = 'sem_resposta' WHERE contato_id = p_contato AND fonte IS NULL AND como = 'perguntou';
    RETURN jsonb_build_object('ok', true, 'gravou', 'sem_resposta');
  END IF;
  IF v_fonte IS NOT NULL THEN
    INSERT INTO ml.fonte_declarada (contato_id, marca, fonte, como, respondida_em)
    VALUES (p_contato, e->>'marca', v_fonte, 'disse_sozinha', now()) ON CONFLICT (contato_id) DO NOTHING;
    RETURN jsonb_build_object('ok', true, 'gravou', 'disse_sozinha');
  END IF;
  IF v_perguntou AND (e->>'perguntar')::boolean THEN
    -- A pergunta só conta com a resposta que a leva na fila (DEC-476): o 21 grava a resposta (ml.gravar_resposta) e
    -- os sinais dela (ml.sinais_da_resposta, que troca pela fixa) antes, no mesmo comando; por isso a saída é deste
    -- contato, gravada agora (o now() é o da transação), depois da mensagem da pessoa, na fila e não a fixa. O teto de
    -- respostas e a resposta vazia não enfileiram nada; a fixa do "é IA?" não leva a pergunta.
    -- A resposta retida (pelo compromisso, por exemplo) também conta (DEC-496): se o Jean a soltar, a pergunta chega à
    -- pessoa, e sem a linha a resposta seguinte perguntaria de novo. Se ela não sair (descartada, ou a pessoa escreve
    -- antes), a ml.como_chegou_da_conversa a trata como a pergunta que não saiu.
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens s
                   WHERE s.contato_id = p_contato AND s.direcao = 'saida' AND s.id > p_mensagem AND s.criada_em = now()
                     AND s.estado IN ('na_fila', 'retida') AND s.tipo <> 'fixa') THEN
      RETURN jsonb_build_object('ok', true, 'gravou', 'nada', 'motivo', 'sem_resposta_na_fila');
    END IF;
    INSERT INTO ml.fonte_declarada (contato_id, marca, como, perguntada_em)
    VALUES (p_contato, e->>'marca', 'perguntou', now()) ON CONFLICT (contato_id) DO NOTHING;
    RETURN jsonb_build_object('ok', true, 'gravou', 'perguntada');
  END IF;
  RETURN jsonb_build_object('ok', true, 'gravou', 'nada');
END;
$fn$;
COMMENT ON FUNCTION ml.como_chegou_gravar(bigint, bigint, jsonb) IS 'A resposta retida que leva a pergunta também conta como perguntada: o Jean a solta e a pergunta não sai de novo (DEC-496). Workflow 21 ("Gravar a resposta"): confere de novo pela ml.como_chegou_da_conversa e grava só a chave da lista fechada; a fora da lista não grava; a pergunta que não saiu não conta, e a pergunta só conta com a resposta que a leva na fila, nunca no teto, na resposta vazia nem na fixa do "é IA?" (seção 3.23, DEC-453, DEC-475, DEC-476, trava 135).';
REVOKE ALL ON FUNCTION ml.como_chegou_gravar(bigint, bigint, jsonb) FROM PUBLIC;
