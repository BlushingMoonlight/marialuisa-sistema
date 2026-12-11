-- 176_frio_uma_vez.sql — Quem já recebeu mensagem a frio da Maria, em qualquer missão, nunca recebe outra (DEC-391,
-- trava 51; decisão do Jean de 11/12/2026).
-- O que é: o controle fica no CRM dela, na tabela ml.crm_frio (só o número embaralhado e a data da primeira mensagem a
-- frio, como o bloqueio). O gatilho frio_enviado marca o número quando a primeira mensagem de uma conversa a frio sai
-- (a prospecção, com o contato vindo de uma lista, de uma indicação ou nomeado pelo Jean); as que já saíram entram aqui.
-- A ml.recebeu_frio responde; a ml.comando_criar_missao (sobre a do sql/141) deixa de fora o contato de uma lista
-- (origem pesquisa) que já recebeu, com o motivo ja_recebeu_a_frio, e a ml.nao_incomodar (sobre a do sql/156), que
-- vale na indicação e no lote da empresa, também. A pessoa que o Jean nomeia segue livre (DEC-342).
-- Quem usa: o 10 e o 78 (a criação da missão e o lote), o 21 (a indicação) e o 22 (o envio, pelo gatilho).
-- Apaga dado: não. Grava: os números que já receberam mensagem a frio (o que já saiu entra uma vez).
-- Pode rodar de novo: sim (IF NOT EXISTS, CREATE OR REPLACE e ON CONFLICT DO NOTHING).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE TABLE IF NOT EXISTS ml.crm_frio (
  numero_hmac text        PRIMARY KEY CHECK (numero_hmac ~ '^[0-9a-f]{64}$'),
  primeira_em timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE ml.crm_frio IS 'O CRM da Maria: os números que já receberam mensagem a frio dela, em qualquer missão; nunca recebem outra de uma lista nem por iniciativa dela (DEC-391, trava 51). Só o número embaralhado, como o bloqueio; não sai na limpeza.';
COMMENT ON COLUMN ml.crm_frio.numero_hmac IS 'O número, embaralhado (HMAC).';
COMMENT ON COLUMN ml.crm_frio.primeira_em IS 'Quando saiu a primeira mensagem a frio a este número.';
REVOKE ALL ON ml.crm_frio FROM PUBLIC;

-- A conversa a frio: a prospecção, com o contato vindo de uma lista, de uma indicação ou nomeado pelo Jean (quem
-- escreveu primeiro, o site e o cliente não contam).
CREATE OR REPLACE FUNCTION ml.contato_a_frio(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
                 WHERE k.id = p_contato AND mi.papel = 'prospeccao' AND NOT mi.permanente
                   AND k.origem IN ('pesquisa', 'indicacao_jean', 'indicacao_empresa'));
$fn$;
COMMENT ON FUNCTION ml.contato_a_frio(bigint) IS 'A conversa é a frio: a prospecção (fora da permanente do site), com o contato de uma lista, de uma indicação ou nomeado pelo Jean (DEC-391).';
REVOKE ALL ON FUNCTION ml.contato_a_frio(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.recebeu_frio(p_hmac text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p_hmac IS NOT NULL AND EXISTS (SELECT 1 FROM ml.crm_frio f WHERE f.numero_hmac = p_hmac);
$fn$;
COMMENT ON FUNCTION ml.recebeu_frio(text) IS 'O número já recebeu mensagem a frio da Maria, em qualquer missão (DEC-391, trava 51).';
REVOKE ALL ON FUNCTION ml.recebeu_frio(text) FROM PUBLIC;

-- O gatilho: a mensagem dela que sai numa conversa a frio marca o número.
CREATE OR REPLACE FUNCTION ml.frio_enviado()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.direcao = 'saida' AND NEW.estado = 'enviada' AND NEW.numero_hmac ~ '^[0-9a-f]{64}$' AND ml.contato_a_frio(NEW.contato_id) THEN
    INSERT INTO ml.crm_frio (numero_hmac, primeira_em) VALUES (NEW.numero_hmac, COALESCE(NEW.enviada_em, now()))
    ON CONFLICT (numero_hmac) DO NOTHING;
  END IF;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.frio_enviado() IS 'Gatilho da ml.mensagens: a mensagem dela enviada numa conversa a frio marca o número no CRM (ml.crm_frio, DEC-391).';
REVOKE ALL ON FUNCTION ml.frio_enviado() FROM PUBLIC;
DROP TRIGGER IF EXISTS frio_enviado ON ml.mensagens;
CREATE TRIGGER frio_enviado AFTER INSERT OR UPDATE OF estado ON ml.mensagens FOR EACH ROW EXECUTE FUNCTION ml.frio_enviado();

-- O que já saiu entra uma vez.
INSERT INTO ml.crm_frio (numero_hmac, primeira_em)
SELECT m.numero_hmac, min(COALESCE(m.enviada_em, m.criada_em)) FROM ml.mensagens m
WHERE m.direcao = 'saida' AND m.estado = 'enviada' AND m.numero_hmac ~ '^[0-9a-f]{64}$' AND ml.contato_a_frio(m.contato_id)
GROUP BY m.numero_hmac
ON CONFLICT (numero_hmac) DO NOTHING;

-- A ml.nao_incomodar do sql/156, com quem já recebeu mensagem a frio (vale na indicação e no lote da empresa).
CREATE OR REPLACE FUNCTION ml.nao_incomodar(p_hmac text, p_negocio text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p_hmac IS NOT NULL AND (
    -- A relação de venda do negócio que chegou a lead, ou passou dele (o perdido e o "agora não" ficam de fora).
    EXISTS (SELECT 1 FROM ml.pessoas p JOIN ml.relacoes r ON r.pessoa_id = p.id JOIN ml.tipos_crm t ON t.chave = r.tipo
            WHERE p.numero_hmac = p_hmac AND (p_negocio IS NULL OR t.negocio = p_negocio)
              AND r.etapa IN ('lead', 'reuniao_marcada', 'reuniao_feita', 'proposta_enviada', 'negociacao', 'ganho'))
    -- O cadastro concluído no site do negócio.
    OR EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.origens_do_contato o ON o.contato_id = k.id
               WHERE k.numero_hmac = p_hmac AND o.evento = 'ficha.concluida' AND (p_negocio IS NULL OR o.marca = p_negocio))
    -- Uma conversa com ela nas últimas 2 semanas, no negócio.
    OR EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
               WHERE k.numero_hmac = p_hmac AND m.criada_em > now() - interval '14 days'
                 AND (m.direcao = 'entrada' OR m.estado IN ('na_fila', 'enviada'))
                 AND (p_negocio IS NULL OR k.marca = p_negocio OR mi.negocio = p_negocio OR k.negocio_interesse = p_negocio))
    -- Só um robô respondeu (DEC-374): por um contato com este número ou da pessoa dele no CRM, em qualquer negócio.
    OR EXISTS (SELECT 1 FROM ml.contatos k WHERE k.numero_hmac = p_hmac AND ml.so_robo_na_pessoa(k.id))
    OR EXISTS (SELECT 1 FROM ml.pessoas p JOIN ml.contatos k ON k.pessoa_id = p.id
               WHERE p.numero_hmac = p_hmac AND k.so_robo_em IS NOT NULL)
    -- Já recebeu mensagem a frio dela, em qualquer missão (DEC-391): nunca outra por iniciativa dela.
    OR ml.recebeu_frio(p_hmac));
$fn$;
COMMENT ON FUNCTION ml.nao_incomodar(text, text) IS 'Não incomodar (DEC-364, DEC-374): no negócio, a pessoa já é lead (ou passou dele), terminou o cadastro no site ou conversou com ela nas últimas 2 semanas; e, em qualquer negócio, quem só respondeu robô ou já recebeu mensagem a frio dela (DEC-391); vale só no que ela faz por iniciativa própria, nunca na missão do Jean.';
REVOKE ALL ON FUNCTION ml.nao_incomodar(text, text) FROM PUBLIC;

-- A ml.comando_criar_missao do sql/141, com quem já recebeu mensagem a frio, vindo de uma lista, de fora.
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
      retorno_a_frio = v_papel = 'prospeccao' AND COALESCE((p_briefing->>'retorno_a_frio')::boolean, false)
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
  RETURN r || jsonb_build_object('na_fila', n) || v_quem;
END
$fn$;
COMMENT ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) IS 'O recado também pelo contato_id ou pelo nome do CRM (DEC-354, sql/141). Workflow 10: a ml.criar_missao com a mensagem do lote na fila; na prospecção, o negócio, o ritmo, o roteiro, as aberturas e quem não pode entrar fora; na secretária, a missão sempre aberta, sem contatos, e o recado do Jean a quem escreveu e a um número novo (DEC-080, DEC-097, DEC-099, DEC-103 a DEC-105, DEC-109, DEC-110, DEC-125, DEC-130); a prospecção de um negócio sem manual é recusada (DEC-164); a busca lembra até onde foi (DEC-167); a abertura não precisa dizer como sair (DEC-177); quem conversou no negócio nos 6 meses e a mesma empresa ficam de fora, e as empresas se ligam pela busca (DEC-181, DEC-188); os retornos e o retorno a frio (DEC-182, DEC-183); a origem pedido_demonstracao (DEC-272); quem já recebeu mensagem a frio dela, de uma lista, fica de fora (DEC-391).';
REVOKE ALL ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) FROM PUBLIC;
