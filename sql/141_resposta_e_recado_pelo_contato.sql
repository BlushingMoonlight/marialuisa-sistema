-- 141_resposta_e_recado_pelo_contato.sql — O aviso ao Jean de que o contato respondeu, pelo servidor, e o recado a um
-- contato que já está no banco sem o Jean digitar o número.
--
-- O que é: a pendência do #202 e o pedido do orquestrador de 10/12/2026 (DEC-353 e DEC-354, trava 110).
--   - ml.respostas_para_avisar: a cada minuto (o 93), quem respondeu à Maria depois de pelo menos 1 hora sem escrever
--     vira um aviso "contato_respondeu" ao Jean, uma vez por resposta, com a marca, o primeiro nome, o final do número e
--     o número do contato no banco; nunca o texto (DEC-353). Sem conferência agendada no Projeto.
--   - ml.contato_do_recado e a ml.comando_criar_missao (sobre a do sql/086): o recado do Jean ("criar missão" com o
--     tipo_lote "recado" e sem a origem) aceita o contato pelo contato_id ou pelo nome do CRM, no lugar do número; vira
--     o recado na missão do contato, com as travas de sempre (DEC-354).
-- Quem usa: o 93 (o aviso da resposta, pelo 30) e o 10 (o recado, pelo Projeto ou pelo 17).
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS e CREATE OR REPLACE.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O aviso de que o contato respondeu (DEC-353) ----------
ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS resposta_avisada_em timestamptz;
COMMENT ON COLUMN ml.contatos.resposta_avisada_em IS 'Quando o Jean foi avisado da última resposta deste contato (DEC-353): a mesma resposta não avisa de novo.';

-- A resposta que avisa: a primeira mensagem do contato depois de uma mensagem dela que saiu, quando ele não escrevia
-- havia pelo menos 1 hora (a conversa que segue não avisa a cada mensagem), chegada nos últimos 30 minutos (ligar não
-- avisa o passado). Uma vez por resposta: a marca fica no contato antes de ir ao 30 (se o 30 falhar, a falha do 93
-- avisa pelo workflow de erros, e a resposta não volta). Quem saiu, foi esquecido ou apagado, e a lista do não, nunca.
CREATE OR REPLACE FUNCTION ml.respostas_para_avisar()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record; v jsonb := '[]';
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('respostas_para_avisar'));
  FOR x IN
    SELECT k.id, k.missao_id, k.marca, k.nome, k.numero, min(m.criada_em) AS em
    FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
    WHERE m.direcao = 'entrada' AND m.criada_em > now() - interval '30 minutes'
      AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      AND (k.resposta_avisada_em IS NULL OR k.resposta_avisada_em < m.criada_em)
      AND EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.estado = 'enviada'
                  AND s.criada_em < m.criada_em)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada' AND e.id <> m.id
                      AND e.criada_em < m.criada_em AND e.criada_em > m.criada_em - interval '1 hour')
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
    GROUP BY k.id, k.missao_id, k.marca, k.nome, k.numero
    ORDER BY k.id
    LIMIT 20
  LOOP
    UPDATE ml.contatos SET resposta_avisada_em = now() WHERE id = x.id;
    v := v || jsonb_build_array(jsonb_build_object('evento', 'contato_respondeu', 'contato_id', x.id, 'missao_id', x.missao_id,
      'detalhe', jsonb_strip_nulls(jsonb_build_object(
        'marca', CASE x.marca WHEN 'rxsync' THEN 'RXSync' WHEN 'avx' THEN 'AVX' END,
        'nome', ml.texto_curto(substring(regexp_replace(COALESCE(x.nome, ''), '[^[:alpha:] ''-]', ' ', 'g') from '([[:alpha:]''-]+)'), 40),
        'final', NULLIF(right(regexp_replace(COALESCE(x.numero, ''), '[^0-9]', '', 'g'), 4), ''),
        'contato', x.id))::text));
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.respostas_para_avisar() IS 'Workflow 93: quem respondeu à Maria depois de pelo menos 1 hora sem escrever, nos últimos 30 minutos, vai ao 30 como "contato_respondeu", uma vez por resposta, com a marca, o primeiro nome, o final do número e o contato; nunca o texto nem quem saiu (DEC-353, trava 110).';
REVOKE ALL ON FUNCTION ml.respostas_para_avisar() FROM PUBLIC;

-- ---------- 2. O recado a um contato que já está no banco (DEC-354) ----------
-- O contato do recado pelo contato_id ou pelo nome do CRM (um contato só, sem o número). Nada, quando o pedido traz o
-- número (o recado avulso de antes, DEC-125). O nome que serve a mais de uma pessoa volta com as opções (o contato, o
-- nome e a marca; nunca o telefone), e o Jean escolhe. Quem saiu, a lista do não, o esquecido e o apagado são recusados.
CREATE OR REPLACE FUNCTION ml.contato_do_recado(p_contatos jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c jsonb; k ml.contatos; k2 ml.contatos; v_nome text; v_ops jsonb;
BEGIN
  IF jsonb_typeof(p_contatos) IS DISTINCT FROM 'array' OR jsonb_array_length(p_contatos) <> 1 THEN RETURN NULL; END IF;
  c := p_contatos->0;
  IF jsonb_typeof(c) IS DISTINCT FROM 'object' OR COALESCE(btrim(c->>'numero'), '') <> '' THEN RETURN NULL; END IF;
  IF COALESCE(c->>'contato_id', '') ~ '^[0-9]{1,18}$' THEN
    SELECT * INTO k FROM ml.contatos WHERE id = (c->>'contato_id')::bigint;
    IF NOT FOUND THEN RETURN ml.recusar_comando('criar_missao', NULL, 'contato_nao_existe'); END IF;
  ELSIF length(btrim(COALESCE(c->>'nome', ''))) >= 3 THEN
    v_nome := ml.simplificar(btrim(c->>'nome'));
    -- O nome igual primeiro; senão, o que contém o nome. Só as pessoas com um contato que ainda vale.
    WITH p AS (
      SELECT p.id, p.nome, (ml.simplificar(p.nome) = v_nome) AS igual FROM ml.pessoas p
      WHERE ml.simplificar(p.nome) LIKE '%' || replace(replace(v_nome, '%', ''), '_', '') || '%'
        AND EXISTS (SELECT 1 FROM ml.contatos x WHERE x.pessoa_id = p.id AND x.esquecido_em IS NULL AND x.apagado_em IS NULL)
    ), q AS (SELECT * FROM p WHERE igual OR NOT EXISTS (SELECT 1 FROM p WHERE igual))
    SELECT jsonb_agg(jsonb_build_object('contato_id', (SELECT x.id FROM ml.contatos x WHERE x.pessoa_id = q.id
                       AND x.esquecido_em IS NULL AND x.apagado_em IS NULL ORDER BY x.ativo DESC, x.id DESC LIMIT 1),
                     'nome', left(q.nome, 80),
                     'marca', (SELECT x.marca FROM ml.contatos x WHERE x.pessoa_id = q.id AND x.esquecido_em IS NULL
                               AND x.apagado_em IS NULL ORDER BY x.ativo DESC, x.id DESC LIMIT 1)) ORDER BY q.id)
    INTO v_ops FROM q;
    IF v_ops IS NULL THEN RETURN ml.recusar_comando('criar_missao', NULL, 'contato_nao_existe'); END IF;
    -- Só o nome igual escolhe sozinho; o que só contém o nome volta como opções, mesmo quando é uma pessoa só, para o
    -- recado nunca ir a quem o Jean não escolheu.
    IF jsonb_array_length(v_ops) > 1 OR NOT EXISTS (SELECT 1 FROM ml.pessoas p0 WHERE p0.id IN
         (SELECT x.pessoa_id FROM ml.contatos x WHERE x.id = (v_ops->0->>'contato_id')::bigint) AND ml.simplificar(p0.nome) = v_nome) THEN
      RETURN ml.recusar_comando('criar_missao', NULL, 'nome_ambiguo')
             || jsonb_build_object('opcoes', (SELECT jsonb_agg(o) FROM (SELECT o FROM jsonb_array_elements(v_ops) o LIMIT 5) z));
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = (v_ops->0->>'contato_id')::bigint;
  ELSE
    RETURN NULL;
  END IF;
  IF k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
     OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
     OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN
    RETURN ml.recusar_comando('criar_missao', k.missao_id, 'contato_nao_pode');
  END IF;
  -- O contato que já não está ativo: o recado vai à conversa ativa do mesmo número, se houver; senão, só à secretária
  -- aberta, que o comando reabre (DEC-114). Só na mesma marca: o recado não muda de papel (trava 82). O resto (a missão encerrada) é recusado.
  IF NOT k.ativo THEN
    SELECT x.* INTO k2 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo
      AND x.marca IS NOT DISTINCT FROM k.marca ORDER BY x.id DESC LIMIT 1;
    IF FOUND THEN
      k := k2;
    ELSIF NOT EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = k.missao_id AND mi.papel = 'secretaria' AND mi.estado <> 'encerrada') THEN
      RETURN ml.recusar_comando('criar_missao', k.missao_id, 'contato_noutra_conversa');
    END IF;
  END IF;
  RETURN jsonb_build_object('ok', true, 'missao_id', k.missao_id, 'contato_id', k.id,
    'nome', left(COALESCE(ml.nome_no_crm(k.pessoa_id), k.nome, ''), 80));
END
$fn$;
COMMENT ON FUNCTION ml.contato_do_recado(jsonb) IS 'O 10: o contato do recado do Jean pelo contato_id ou pelo nome do CRM, sem o número (DEC-354, trava 110); o nome ambíguo volta com as opções, sem telefone; quem saiu, a lista do não, o esquecido e o apagado são recusados; nada, quando o pedido traz o número.';
REVOKE ALL ON FUNCTION ml.contato_do_recado(jsonb) FROM PUBLIC;

-- A do sql/086, com o recado pelo contato.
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
COMMENT ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) IS 'O recado também pelo contato_id ou pelo nome do CRM (DEC-354, sql/141). Workflow 10: a ml.criar_missao com a mensagem do lote na fila; na prospecção, o negócio, o ritmo, o roteiro, as aberturas e quem não pode entrar fora; na secretária, a missão sempre aberta, sem contatos, e o recado do Jean a quem escreveu e a um número novo (DEC-080, DEC-097, DEC-099, DEC-103 a DEC-105, DEC-109, DEC-110, DEC-125, DEC-130); a prospecção de um negócio sem manual é recusada (DEC-164); a busca lembra até onde foi (DEC-167); a abertura não precisa dizer como sair (DEC-177); quem conversou no negócio nos 6 meses e a mesma empresa ficam de fora, e as empresas se ligam pela busca (DEC-181, DEC-188); os retornos e o retorno a frio (DEC-182, DEC-183); a origem pedido_demonstracao (DEC-272).';
REVOKE ALL ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) FROM PUBLIC;
