-- 061_crm_desde_o_primeiro_contato.sql — O CRM desde o primeiro contato da prospecção, o ritmo que vale os minutos
-- que o Jean deu e o aviso da abertura que ficou para a próxima janela.
--
-- Quem usa: o 22 (enviar), o 20 e o 21 (pelos gatilhos da ml.mensagens e da ml.contatos), o 61 (retornos) e a "Ler CRM".
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS, DROP/ADD CONSTRAINT, CREATE OR REPLACE e a carga só para quem
--   ainda não tem a relação.
-- O que é: as correções da análise da prospecção dos dentistas de Blumenau, a missão 5 (DEC-228, DEC-229).
--   - A relação do CRM nascia só no "interessado" (DEC-180): os contatos da missão 5 que não se interessaram ficaram
--     fora do CRM, e com eles os retornos a quem respondeu e sumiu (DEC-182), os 6 meses e o fim de cada um (DEC-184).
--     Agora, na prospecção, a relação nasce no primeiro contato: "contatado" quando a abertura sai e "conversando"
--     quando a pessoa responde (ml.ordem_da_etapa, ml.crm_conversa). Quem conversa recebe os 2 retornos da DEC-182;
--     quem nunca respondeu não recebe retorno dela (DEC-183) e chega ao fim, perdido sem resposta, 5 dias úteis depois
--     da última mensagem dela (ml.agendar_retorno, ml.retornos_maximos, ml.fim_dos_retornos). O "não tenho interesse"
--     e o "agora não" valem também nessas etapas (ml.mover_etapa_pela_conversa).
--   - A carga de uma vez só: os contatos das prospecções que já existem entram no CRM com a etapa do estado deles.
--   - O ritmo (trava 30): a abertura segurada pelo intervalo era olhada de novo só 5 minutos depois, e as aberturas
--     saíam de 12 em 12 minutos no lugar de 10 em 10; a 10ª da missão 5 passou do fim da janela. Agora o intervalo é
--     conferido a cada minuto, e a janela que acaba com aberturas na fila, antes do limite do dia, avisa o Jean uma
--     vez por dia (ml.avisar_abertura_adiada; o 22 manda o "abertura_adiada" ao 30). A resposta a quem escreveu e a
--     ordem do Jean vêm antes das aberturas na fila, para as que esperam o intervalo não ocuparem a leitura da rodada.
--   - Cópias com o novo: a ml.ordem_da_etapa do 051; a ml.crm_conversa, a ml.mover_etapa_pela_conversa, a
--     ml.ajustar_acompanhamento, a ml.agendar_retorno, a ml.retornos_a_fazer, a ml.retorno_vale e a
--     ml.fim_dos_retornos do 052; a ml.fila_para_enviar do 055.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.relacoes DROP CONSTRAINT IF EXISTS relacoes_etapa_check;
ALTER TABLE ml.relacoes ADD CONSTRAINT relacoes_etapa_check CHECK (etapa IN ('contatado', 'conversando', 'interessado',
  'lead', 'reuniao_marcada', 'reuniao_feita', 'proposta_enviada', 'negociacao', 'ganho', 'perdido', 'agora_nao'));
COMMENT ON COLUMN ml.relacoes.etapa IS 'A etapa do funil (crm.md, seção 2): na prospecção, desde o primeiro contato (contatado, conversando; DEC-228); vazia no tipo sem funil. A IA nunca rebaixa nem marca ganho.';
COMMENT ON TABLE  ml.relacoes IS 'A relação de uma pessoa com um tipo (DEC-191). Na venda, a oportunidade, que nasce no primeiro contato da prospecção (DEC-228) ou no interessado; no fornecedor, o histórico do que cotou, sem etapa. Sai 6 meses depois da última conversa (DEC-181).';

ALTER TABLE ml.missoes ADD COLUMN IF NOT EXISTS adiada_avisada_em timestamptz;
COMMENT ON COLUMN ml.missoes.adiada_avisada_em IS 'Quando o Jean foi avisado de que a janela acabou com aberturas na fila (DEC-229); uma vez por dia.';

-- Quantos retornos a relação pode receber: nenhum de quem nunca respondeu (DEC-183, DEC-228); o do briefing, ou 2.
CREATE OR REPLACE FUNCTION ml.retornos_maximos(p_relacao bigint)
RETURNS integer
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN r.etapa = 'contatado' THEN 0
              ELSE COALESCE((SELECT mi.retornos FROM ml.missoes mi WHERE mi.id = ml.missao_dos_retornos(r.id)), 2) END
  FROM ml.relacoes r WHERE r.id = p_relacao;
$fn$;
COMMENT ON FUNCTION ml.retornos_maximos(bigint) IS 'Quantos retornos a relação pode receber: nenhum no contatado (DEC-183, DEC-228); o do briefing, ou 2 (DEC-182).';
REVOKE ALL ON FUNCTION ml.retornos_maximos(bigint) FROM PUBLIC;

-- A janela de hoje acabou com aberturas da prospecção na fila, antes do limite do dia: quantos ficaram para a próxima
-- janela, para o aviso ao Jean. Uma vez por dia e por missão; 0 quando não é o caso ou já avisou.
CREATE OR REPLACE FUNCTION ml.avisar_abertura_adiada(p_mensagem bigint)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  m ml.mensagens; mi ml.missoes; v_feitas integer; v_fila integer;
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  SELECT x.* INTO m FROM ml.mensagens x JOIN ml.lotes l ON l.id = x.lote_id
  WHERE x.id = p_mensagem AND x.estado = 'na_fila' AND x.direcao = 'saida' AND x.parte_de IS NULL AND NOT x.retorno
    AND l.tipo IN ('primeiro', 'retomada');
  IF NOT FOUND THEN RETURN 0; END IF;
  SELECT mm.* INTO mi FROM ml.missoes mm JOIN ml.contatos k ON k.missao_id = mm.id WHERE k.id = m.contato_id;
  -- Só a janela da missão que acabou conta: o horário fechado de uma empresa, com a janela aberta, não é adiamento.
  IF NOT FOUND OR mi.papel <> 'prospeccao' OR mi.estado <> 'em_andamento' OR ml.dentro_da_janela(mi.janela, now()) THEN
    RETURN 0;
  END IF;
  IF mi.adiada_avisada_em IS NOT NULL AND (mi.adiada_avisada_em AT TIME ZONE 'America/Sao_Paulo')::date = v_hoje THEN
    RETURN 0;
  END IF;
  -- A mesma conta do limite do dia do ritmo (ml.ritmo_segura): tudo o que saiu hoje por iniciativa dela, os retornos
  -- também.
  SELECT count(*) INTO v_feitas FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
  WHERE k.missao_id = mi.id AND x.direcao = 'saida' AND x.estado = 'enviada' AND x.parte_de IS NULL
    AND NOT ml.sai_na_hora(x.id) AND (x.enviada_em AT TIME ZONE 'America/Sao_Paulo')::date = v_hoje;
  -- Nenhuma saiu hoje (a janela ainda não abriu, ou o dia não tem janela) ou o limite do dia já foi: não é adiamento.
  IF v_feitas = 0 THEN RETURN 0; END IF;
  IF jsonb_typeof(mi.ritmo_prospeccao) = 'object' AND mi.ritmo_prospeccao ? 'por_dia'
     AND v_feitas >= (mi.ritmo_prospeccao->>'por_dia')::int THEN
    RETURN 0;
  END IF;
  -- O número do aviso é o que ficou para a próxima janela: as aberturas liberadas na fila, até o limite do dia (o resto
  -- sai nos dias seguintes, no mesmo ritmo).
  SELECT count(DISTINCT x.contato_id) INTO v_fila FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
    JOIN ml.lotes l ON l.id = x.lote_id
  WHERE k.missao_id = mi.id AND x.estado = 'na_fila' AND x.direcao = 'saida' AND x.parte_de IS NULL AND NOT x.retorno
    AND l.tipo IN ('primeiro', 'retomada') AND l.liberado
    AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
    AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac);
  IF jsonb_typeof(mi.ritmo_prospeccao) = 'object' AND mi.ritmo_prospeccao ? 'por_dia' THEN
    v_fila := LEAST(v_fila, (mi.ritmo_prospeccao->>'por_dia')::int);
  END IF;
  IF v_fila = 0 THEN RETURN 0; END IF;
  UPDATE ml.missoes SET adiada_avisada_em = now() WHERE id = mi.id;
  RETURN v_fila;
END
$fn$;
COMMENT ON FUNCTION ml.avisar_abertura_adiada(bigint) IS 'Workflow 22: a janela de hoje acabou com aberturas na fila, antes do limite do dia; devolve quantas saem na próxima janela (até o limite do dia), uma vez por dia e por missão, para o aviso "abertura_adiada" (DEC-229).';
REVOKE ALL ON FUNCTION ml.avisar_abertura_adiada(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.ordem_da_etapa(p_etapa text)
RETURNS integer
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE p_etapa WHEN 'contatado' THEN -2 WHEN 'conversando' THEN -1 WHEN 'interessado' THEN 1 WHEN 'lead' THEN 2 WHEN 'reuniao_marcada' THEN 3 WHEN 'reuniao_feita' THEN 4
                      WHEN 'proposta_enviada' THEN 5 WHEN 'negociacao' THEN 6 WHEN 'ganho' THEN 7 ELSE 0 END
$fn$;

CREATE OR REPLACE FUNCTION ml.crm_conversa()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_p bigint; v_quando timestamptz := now(); v_tipo text; v_rel bigint; v_volta boolean; v_nova bigint; v_etapa text;
BEGIN
  IF NEW.contato_id IS NULL THEN RETURN NULL; END IF;
  IF NOT ((TG_OP = 'INSERT' AND NEW.direcao = 'entrada')
          OR (NEW.direcao = 'saida' AND NEW.estado = 'enviada' AND (TG_OP = 'INSERT' OR OLD.estado IS DISTINCT FROM 'enviada'))) THEN
    RETURN NULL;
  END IF;
  IF NEW.direcao = 'saida' THEN v_quando := COALESCE(NEW.enviada_em, now()); END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = NEW.contato_id;
  IF NOT FOUND OR k.tipo = 'grupo' OR k.esquecido_em IS NOT NULL THEN RETURN NULL; END IF;
  v_p := k.pessoa_id;
  IF v_p IS NULL THEN
    v_p := ml.achar_pessoa(k.numero_hmac, k.lid_hmac, k.nome, k.tipo, k.origem, k.origem_detalhe, k.base_legal);
    IF v_p IS NULL THEN RETURN NULL; END IF;
    UPDATE ml.contatos SET pessoa_id = v_p WHERE id = k.id;
  END IF;
  UPDATE ml.pessoas SET primeira_conversa_em = COALESCE(primeira_conversa_em, v_quando),
    ultima_conversa_em = GREATEST(COALESCE(ultima_conversa_em, v_quando), v_quando)
  WHERE id = v_p;
  v_tipo := ml.tipo_do_contato(k.id);
  IF v_tipo IS NOT NULL THEN
    -- Na prospecção, a relação nasce no primeiro contato (DEC-228): a abertura que saiu é "contatado"; a primeira
    -- resposta, "conversando". Assim os 6 meses, os retornos e o fim valem para todo contato da missão.
    IF NOT NEW.retorno AND (SELECT mi.papel FROM ml.missoes mi WHERE mi.id = k.missao_id) = 'prospeccao'
       AND COALESCE((SELECT t.funil FROM ml.tipos_crm t WHERE t.chave = v_tipo), false) THEN
      IF NOT EXISTS (SELECT 1 FROM ml.relacoes WHERE pessoa_id = v_p AND tipo = v_tipo) THEN
        INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id, missao_origem_id, ultima_conversa_em, retorno_base_em)
        VALUES (v_p, v_tipo, CASE WHEN NEW.direcao = 'entrada' THEN 'conversando' ELSE 'contatado' END, k.id, k.missao_id,
                v_quando, v_quando)
        ON CONFLICT (pessoa_id, tipo) DO NOTHING
        RETURNING id, etapa INTO v_nova, v_etapa;
      ELSIF NEW.direcao = 'entrada' THEN
        UPDATE ml.relacoes SET etapa = 'conversando', atualizada_em = now()
        WHERE pessoa_id = v_p AND tipo = v_tipo AND etapa = 'contatado'
        RETURNING id, etapa INTO v_nova, v_etapa;
      END IF;
      IF v_nova IS NOT NULL THEN
        INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
        VALUES (v_p, v_nova, k.missao_id, CASE WHEN NEW.direcao = 'entrada' THEN 'pessoa' ELSE 'ela' END, 'etapa',
                'Etapa: ' || v_etapa || CASE WHEN NEW.direcao = 'entrada' THEN ', respondeu' ELSE ', a abertura saiu' END);
      END IF;
    END IF;
    v_volta := NEW.direcao = 'entrada' AND EXISTS (SELECT 1 FROM ml.relacoes WHERE pessoa_id = v_p AND tipo = v_tipo
                 AND etapa = 'perdido' AND fim = 'sem_resposta' AND etapa_por = 'ela');
    UPDATE ml.relacoes SET ultima_conversa_em = GREATEST(COALESCE(ultima_conversa_em, v_quando), v_quando),
      ultima_resposta_em = CASE WHEN NEW.direcao = 'entrada' THEN v_quando ELSE ultima_resposta_em END,
      -- Os retornos (DEC-182): a pessoa escreveu, a contagem volta a zero (e o fim dos retornos de um lead reabre); o
      -- retorno que saiu conta; a mensagem de sempre dela é a nova base da cadência.
      -- O retorno conta uma vez, mesmo quando sai em partes (só a primeira parte conta).
      retornos_feitos = CASE WHEN NEW.direcao = 'entrada' THEN 0 WHEN NEW.retorno AND NEW.parte_de IS NULL THEN retornos_feitos + 1 ELSE retornos_feitos END,
      ultimo_retorno_em = CASE WHEN NEW.direcao = 'entrada' THEN NULL WHEN NEW.retorno AND NEW.parte_de IS NULL THEN v_quando ELSE ultimo_retorno_em END,
      retorno_base_em = CASE WHEN NEW.retorno THEN retorno_base_em ELSE GREATEST(COALESCE(retorno_base_em, v_quando), v_quando) END,
      -- Quem a cadência deu como perdido sem resposta e volta a escrever volta a ser interessado (só o perdido dela;
      -- o do Jean fica).
      -- Volta à etapa de antes do fim: interessado, se já tinha sido; senão, conversando (DEC-228).
      etapa = CASE WHEN NEW.direcao = 'entrada' AND etapa = 'perdido' AND fim = 'sem_resposta' AND etapa_por = 'ela' THEN
                CASE WHEN EXISTS (SELECT 1 FROM ml.atividades a WHERE a.relacao_id = ml.relacoes.id AND a.tipo = 'etapa'
                                    AND a.texto LIKE 'Etapa: interessado%'
                                  UNION ALL SELECT 1 FROM ml.atividades a WHERE a.relacao_id = ml.relacoes.id
                                    AND a.tipo = 'jean_contou' AND a.texto LIKE 'O Jean contou: interessado%') THEN 'interessado' ELSE 'conversando' END
              ELSE etapa END,
      motivo_perda = CASE WHEN NEW.direcao = 'entrada' AND etapa = 'perdido' AND fim = 'sem_resposta' AND etapa_por = 'ela' THEN NULL ELSE motivo_perda END,
      fim = CASE WHEN NEW.direcao = 'entrada' AND (fim = 'fim_dos_retornos' OR (etapa = 'perdido' AND fim = 'sem_resposta' AND etapa_por = 'ela')) THEN NULL ELSE fim END
    WHERE pessoa_id = v_p AND tipo = v_tipo
    RETURNING id INTO v_rel;
    IF v_volta THEN
      UPDATE ml.relacoes SET atualizada_em = now() WHERE id = v_rel;
      INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
      SELECT v_p, v_rel, k.missao_id, 'pessoa', 'etapa', 'Etapa: ' || r.etapa || ', voltou a escrever depois do fim'
      FROM ml.relacoes r WHERE r.id = v_rel;
    END IF;
    IF v_rel IS NOT NULL THEN
      INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
      SELECT v_p, v_rel, k.missao_id, 'ela', 'retorno', 'Retorno ' || r.retornos_feitos || ' enviado'
      FROM ml.relacoes r WHERE r.id = v_rel AND NEW.retorno AND NEW.parte_de IS NULL;
      PERFORM ml.ajustar_acompanhamento(v_rel);
    END IF;
  END IF;
  RETURN NULL;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.mover_etapa_pela_conversa(p_contato bigint, p_estado text)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; r ml.relacoes; v_tipo text; v_etapa text; v_motivo text; v_rel bigint;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF k.pessoa_id IS NULL THEN RETURN NULL; END IF;
  v_tipo := ml.tipo_do_contato(k.id);
  IF v_tipo IS NULL OR NOT COALESCE((SELECT funil FROM ml.tipos_crm WHERE chave = v_tipo), false) THEN RETURN NULL; END IF;
  v_etapa := CASE p_estado WHEN 'interessado' THEN 'interessado' WHEN 'lead' THEN 'lead'
                           WHEN 'sem_interesse' THEN 'perdido' WHEN 'nao_atende' THEN 'perdido' WHEN 'agora_nao' THEN 'agora_nao' END;
  v_motivo := CASE p_estado WHEN 'sem_interesse' THEN 'sem_interesse' WHEN 'nao_atende' THEN 'nao_atende' END;
  IF v_etapa IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO r FROM ml.relacoes WHERE pessoa_id = k.pessoa_id AND tipo = v_tipo FOR UPDATE;
  IF NOT FOUND THEN
    IF v_etapa IN ('perdido', 'agora_nao') THEN RETURN NULL; END IF;
    INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, contato_id, missao_origem_id, ultima_conversa_em)
    VALUES (k.pessoa_id, v_tipo, v_etapa, k.id, k.missao_id, now()) RETURNING id INTO v_rel;
  ELSE
    -- O ganho e o que o Jean decidiu (o perdido, o "agora não") só mudam por frase dele.
    IF r.etapa = 'ganho' OR (r.etapa_por = 'jean' AND r.etapa IN ('perdido', 'agora_nao')) THEN RETURN NULL; END IF;
    IF v_etapa = 'perdido' THEN
      IF NOT (r.etapa IN ('contatado', 'conversando', 'interessado', 'agora_nao')) THEN RETURN NULL; END IF;
    -- O "agora não" pela conversa só no interessado (DEC-189): do lead em diante, a IA não rebaixa (DEC-104).
    ELSIF v_etapa = 'agora_nao' THEN
      IF r.etapa NOT IN ('contatado', 'conversando', 'interessado') THEN RETURN NULL; END IF;
    ELSIF NOT (r.etapa IN ('perdido', 'agora_nao') OR ml.ordem_da_etapa(r.etapa) < ml.ordem_da_etapa(v_etapa)) THEN
      RETURN NULL;
    END IF;
    UPDATE ml.relacoes SET etapa = v_etapa, motivo_perda = v_motivo, etapa_por = 'ela', contato_id = k.id,
      missao_origem_id = k.missao_id, atualizada_em = now(),
      fim = NULL, volta_em = CASE WHEN v_etapa = 'agora_nao' THEN volta_em END
    WHERE id = r.id;
    v_rel := r.id;
  END IF;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  VALUES (k.pessoa_id, v_rel, k.missao_id, 'ela', 'etapa',
          'Etapa: ' || replace(v_etapa, '_', ' ') || COALESCE(' (' || replace(v_motivo, '_', ' ') || ')', '') || ', pela conversa');
  -- O acompanhamento abre ou fecha com a etapa (DEC-184).
  PERFORM ml.ajustar_acompanhamento(v_rel);
  RETURN v_rel;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.ajustar_acompanhamento(p_relacao bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  UPDATE ml.relacoes r SET
    aberta = (r.etapa IN ('contatado', 'conversando', 'interessado', 'lead', 'proposta_enviada') OR (r.etapa = 'agora_nao' AND r.volta_em IS NOT NULL))
             AND r.fim IS DISTINCT FROM 'fim_dos_retornos'
             AND COALESCE((SELECT t.retornos FROM ml.tipos_crm t WHERE t.chave = r.tipo), false),
    fim = CASE WHEN r.etapa IN ('ganho', 'reuniao_marcada') THEN r.etapa
               WHEN r.fim = 'fim_dos_retornos' AND r.etapa IN ('lead', 'proposta_enviada') THEN 'fim_dos_retornos'
               WHEN r.etapa = 'perdido' THEN CASE WHEN r.fim = 'sem_resposta' THEN 'sem_resposta' ELSE 'perdido' END
               WHEN r.etapa = 'agora_nao' AND r.volta_em IS NULL THEN 'agora_nao' END,
    retorno_base_em = COALESCE(r.retorno_base_em, r.ultima_conversa_em, now())
  WHERE r.id = p_relacao;
  PERFORM ml.agendar_retorno(p_relacao);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.agendar_retorno(p_relacao bigint)
RETURNS timestamptz
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.relacoes; v_prev integer; v timestamptz;
BEGIN
  SELECT * INTO r FROM ml.relacoes WHERE id = p_relacao;
  IF NOT FOUND THEN RETURN NULL; END IF;
  v_prev := COALESCE((SELECT retornos FROM ml.missoes WHERE id = ml.missao_dos_retornos(r.id)), 2);
  IF NOT r.aberta OR r.retorno_base_em IS NULL THEN
    v := NULL;
  -- Quem nunca respondeu à abertura não recebe retorno dela (DEC-183; o retorno a frio é o lembrete do 23): o fim
  -- vem 5 dias úteis depois da última mensagem dela (DEC-228).
  ELSIF r.etapa = 'contatado' THEN
    v := ml.somar_dias_uteis(r.retorno_base_em, 5);
  ELSIF r.etapa = 'agora_nao' AND r.retornos_feitos = 0 AND r.volta_em IS NOT NULL THEN
    v := GREATEST((r.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo', r.retorno_base_em);
  ELSIF r.retornos_feitos = 0 AND v_prev > 0 THEN
    v := ml.somar_dias_uteis(r.retorno_base_em, CASE WHEN r.etapa = 'proposta_enviada' THEN 3 ELSE 2 END);
  ELSIF r.retornos_feitos = 1 AND v_prev >= 2 THEN
    -- 7 dias depois da última mensagem dela, e nunca menos de 5 dias depois do primeiro retorno (o do "agora não" e o da
    -- proposta saem bem depois da base).
    v := GREATEST(r.retorno_base_em + interval '7 days', COALESCE(r.ultimo_retorno_em, r.retorno_base_em) + interval '5 days');
  ELSE
    v := ml.somar_dias_uteis(COALESCE(r.ultimo_retorno_em, r.retorno_base_em), 3);
  END IF;
  UPDATE ml.relacoes SET retorno_em = v WHERE id = p_relacao;
  RETURN v;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.retornos_a_fazer(p_limite integer)
RETURNS TABLE (relacao_id bigint, acao text, contato_id bigint, missao_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; v_hoje integer; v_resta integer;
BEGIN
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'retorno_velho'
  WHERE retorno AND estado = 'na_fila' AND criada_em < now() - interval '20 hours';
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR g.retornos_pausados OR NOT g.numero_no_ar THEN RETURN; END IF;
  v_hoje := (SELECT count(*) FROM ml.mensagens m WHERE m.retorno AND m.parte_de IS NULL AND m.estado IN ('na_fila', 'enviada')
             AND (m.criada_em AT TIME ZONE 'America/Sao_Paulo')::date = (now() AT TIME ZONE 'America/Sao_Paulo')::date);
  v_resta := LEAST(GREATEST(COALESCE(p_limite, 10), 0), GREATEST(10 - v_hoje, 0));
  RETURN QUERY
  WITH c AS (
    SELECT r.id, k.id AS kid, k.missao_id AS mid, r.etapa, r.ultima_resposta_em,
           r.retornos_feitos >= ml.retornos_maximos(r.id) AS acabou,
           ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now()) AS na_janela
    FROM ml.relacoes r
    JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos
    JOIN ml.contatos k ON k.id = r.contato_id
    JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE r.aberta AND r.retorno_em <= now() AND NOT r.retornos_parados
      -- Quem espera o Jean (precisa do Jean, quer fechar) não recebe retorno: o silêncio é dele.
      AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pessoa_id = r.pessoa_id
      AND mi.estado <> 'pausada'
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      -- O número numa outra missão aberta: a conversa é a dela, e o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id)
      -- Algo dela ainda na fila: o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
  )
  (SELECT c.id, 'fim'::text, c.kid, c.mid FROM c WHERE c.acabou ORDER BY c.id)
  UNION ALL
  (SELECT c.id, 'retorno'::text, c.kid, c.mid FROM c WHERE NOT c.acabou AND c.na_janela
   ORDER BY ml.ordem_da_etapa(c.etapa) DESC, c.ultima_resposta_em DESC NULLS LAST, c.id
   LIMIT v_resta);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.retorno_vale(p_relacao bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos
      JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id, ml.estado_geral g
    WHERE g.id AND r.id = p_relacao AND r.aberta AND r.retorno_em <= now() AND NOT r.retornos_parados
      AND r.retornos_feitos < ml.retornos_maximos(r.id)
      AND NOT g.parado AND NOT g.retornos_pausados AND g.numero_no_ar
      AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pessoa_id = r.pessoa_id AND mi.estado <> 'pausada'
      AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
      AND (SELECT count(*) FROM ml.mensagens m WHERE m.retorno AND m.parte_de IS NULL AND m.estado IN ('na_fila', 'enviada')
           AND (m.criada_em AT TIME ZONE 'America/Sao_Paulo')::date = (now() AT TIME ZONE 'America/Sao_Paulo')::date) < 10);
$fn$;

CREATE OR REPLACE FUNCTION ml.fim_dos_retornos(p_relacao bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.relacoes;
BEGIN
  SELECT * INTO r FROM ml.relacoes WHERE id = p_relacao FOR UPDATE;
  IF NOT FOUND OR NOT r.aberta OR r.retorno_em > now()
     OR r.retornos_feitos < ml.retornos_maximos(r.id) THEN
    RETURN jsonb_build_object('ok', false);
  END IF;
  IF r.etapa IN ('contatado', 'conversando', 'interessado', 'agora_nao') THEN
    UPDATE ml.relacoes SET etapa = 'perdido', motivo_perda = 'sem_resposta', etapa_por = 'ela', aberta = false,
      fim = 'sem_resposta', retorno_em = NULL, atualizada_em = now() WHERE id = r.id;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
    VALUES (r.pessoa_id, r.id, ml.missao_dos_retornos(r.id), 'ela', 'fim',
            CASE WHEN r.etapa = 'contatado' THEN 'Fim: perdido, sem resposta à abertura' ELSE 'Fim dos retornos: perdido, sem resposta' END);
    RETURN jsonb_build_object('ok', true, 'aviso', NULL);
  END IF;
  UPDATE ml.relacoes SET aberta = false, fim = 'fim_dos_retornos', retorno_em = NULL WHERE id = r.id;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  VALUES (r.pessoa_id, r.id, ml.missao_dos_retornos(r.id), 'ela', 'fim', 'Fim dos retornos (' || replace(r.etapa, '_', ' ') || '): o próximo passo é do Jean');
  RETURN jsonb_build_object('ok', true, 'aviso', 'fim_dos_retornos', 'missao_id', ml.missao_dos_retornos(r.id));
END
$fn$;

CREATE OR REPLACE FUNCTION ml.fila_para_enviar(p_limite integer, p_dados_jean text[])
RETURNS TABLE (mensagem_id bigint, acao text, destino text, texto text, motivo text, missao_id bigint, contato_id bigint,
               entrada_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE
  v_velha  timestamptz;
  v_retomada timestamptz;
  m   ml.mensagens;
  k   ml.contatos;
  g   ml.estado_geral;
  r   jsonb;
  cs  jsonb;
  n   integer := 0;
  v_texto text;
  v_venda text[];
  v_frio bigint[] := '{}';
  v_parte text;
  v_sem  integer;
BEGIN
  PERFORM ml.fechar_encerradas();
  -- Com o "parar tudo" ou o número fora, nada sai (travas 12 e 13): nem olha a fila.
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- Fica de fora o que já se sabe que espera (o lote sem aprovação, a missão parada), para não ocupar a vez de quem
  -- pode sair. O que espera pelo horário volta para o fim da fila (tentou_em), e a vez passa (DEC-083).
  FOR m IN SELECT x.* FROM ml.mensagens x
             JOIN ml.contatos kk ON kk.id = x.contato_id
             JOIN ml.missoes mm ON mm.id = kk.missao_id
             LEFT JOIN ml.lotes ll ON ll.id = x.lote_id
           WHERE x.estado = 'na_fila' AND x.direcao = 'saida'
             AND (x.tentou_em IS NULL OR x.tentou_em < now() - interval '5 minutes')
             -- A resposta dela espera o tempo de uma pessoa (DEC-173).
             AND (x.sai_depois_de IS NULL OR x.sai_depois_de <= now())
             AND (mm.estado IN ('em_andamento', 'encerrada') OR kk.estado = 'saiu' OR NOT kk.ativo
                  OR (ll.tipo IN ('recado', 'agradecimento') AND mm.estado IN ('pausada', 'parecer_pronto')))
             AND (ll.id IS NULL OR ll.liberado OR ll.recusado)
             -- Nada do mesmo contato enquanto outra mensagem dele está sendo enviada (o "digitando..." e o envio levam
             -- até uns 25 segundos) ou espera a nova tentativa depois de uma falha (5 minutos): assim a ordem não troca
             -- (DEC-093).
             AND NOT EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = x.contato_id AND y.id <> x.id
                               AND y.estado = 'na_fila' AND y.enviando_em > now() - interval '5 minutes')
           -- Da mais velha para a mais nova (o 22 manda uma de cada vez, nesta ordem, DEC-097); a que nunca foi olhada vem
           -- antes da que já esperou o horário, para a ordem do Jean não ficar atrás das que esperam.
           -- A parte 2 ou 3 cuja primeira já saiu vem na frente (DEC-195): ela continua uma conversa e não pode ficar
           -- atrás das aberturas que esperam o ritmo.
           -- A resposta a quem escreveu e a ordem do Jean (o que sai na hora) vêm antes da iniciativa dela (DEC-229): a
           -- abertura que espera o intervalo não ganha mais o tentou_em e, com 50 ou mais na fila, ocuparia toda a
           -- leitura da rodada.
           ORDER BY (x.parte_de IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = x.parte_de AND p.estado = 'enviada')) DESC, ml.sai_na_hora(x.id) DESC, (x.tentou_em IS NULL) DESC, x.criada_em, x.id LIMIT GREATEST(p_limite, 1) * 10
           FOR UPDATE OF x SKIP LOCKED LOOP
    EXIT WHEN n >= p_limite;
    -- Uma mensagem a frio por prospecção em cada rodada: o intervalo do ritmo vale entre elas (trava 30).
    -- A parte que continua uma mensagem não é uma a frio nova: não ocupa a vez da missão nem espera por ela.
    CONTINUE WHEN m.contato_id IS NOT NULL AND m.parte_de IS NULL AND NOT ml.sai_na_hora(m.id)
      AND (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id) = ANY (v_frio);
    r := ml.liberar_envio(m.id);
    IF NOT (r->>'liberar')::boolean THEN
      -- O intervalo do ritmo é conferido de novo a cada minuto (DEC-229): marcar a tentativa daria mais 5 minutos de
      -- espera, e as aberturas sairiam de 12 em 12 minutos no lugar de 10 em 10.
      IF r->>'motivo' IS DISTINCT FROM 'intervalo' THEN
        UPDATE ml.mensagens SET tentou_em = now() WHERE id = m.id AND estado = 'na_fila';
      END IF;
      -- A janela de hoje acabou com aberturas na fila, antes do limite do dia: o Jean é avisado, uma vez por dia (DEC-229).
      IF r->>'motivo' = 'fora_do_horario' THEN
        v_sem := ml.avisar_abertura_adiada(m.id);
        IF v_sem > 0 THEN
          RETURN QUERY SELECT m.id, 'abertura_adiada'::text, NULL::text, NULL::text, v_sem::text,
            (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id), m.contato_id, NULL::bigint;
        END IF;
      END IF;
      -- A missão acabou (encerrada, ou parada pelo ritmo) com alguém sem a primeira mensagem: o Jean é avisado, uma vez
      -- por missão (DEC-195).
      IF r->>'motivo' IN ('missao_encerrada', 'ritmo_parou') THEN
        v_sem := ml.avisar_sem_receber(m.id);
        IF v_sem > 0 THEN
          RETURN QUERY SELECT m.id, 'sem_receber'::text, NULL::text, NULL::text, v_sem::text,
            (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id), m.contato_id, NULL::bigint;
        END IF;
      END IF;
      CONTINUE;
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    n := n + 1;
    IF m.parte_de IS NULL AND NOT ml.sai_na_hora(m.id) AND (SELECT papel FROM ml.missoes WHERE id = k.missao_id) = 'prospeccao' THEN
      v_frio := v_frio || k.missao_id;
    END IF;
    -- O retorno (DEC-182) não envelhece como a resposta: o de mais de 20 horas, ou escrito antes de a missão ser retomada,
    -- só sai da fila, e o 61 escreve outro na vez seguinte.
    IF m.retorno THEN
      IF m.criada_em < GREATEST(now() - interval '20 hours', (SELECT mi.retomada_em FROM ml.missoes mi WHERE mi.id = k.missao_id)) THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'retorno_velho' WHERE (id = m.id OR parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de) AND estado = 'na_fila';
        CONTINUE;
      END IF;
    ELSE
      -- O lembrete (sem mensagem do contato antes) espera a janela, mas não depois de o contato escrever nem depois de 7 dias
      -- (DEC-145).
      IF m.lote_id IS NULL AND m.tipo = 'texto'
         AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
         AND (EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id > m.id)
              OR m.criada_em < now() - interval '7 days') THEN
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'lembrete_velho' WHERE id = m.id;
        CONTINUE;
      END IF;
      -- Só a resposta a quem escreveu envelhece; o lembrete dela espera a janela (DEC-145). Velha é a de mais de 24
      -- horas, ou a escrita antes de a missão ser retomada de uma pausa: a conversa pode ter andado (DEC-176).
      v_retomada := (SELECT mi.retomada_em FROM ml.missoes mi WHERE mi.id = k.missao_id);
      v_velha := GREATEST(now() - interval '24 hours', v_retomada);
      -- A parte de uma resposta cuja primeira já saiu, velha só pela retomada (menos de 24 horas), sai inteira, como na
      -- DEC-173: o contato não fica com meia resposta.
      IF m.lote_id IS NULL AND m.tipo = 'texto' AND m.criada_em < v_velha
         AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada' AND e.id < m.id)
         AND NOT (m.parte_de IS NOT NULL AND m.criada_em >= now() - interval '24 hours'
                  AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada')) THEN
        -- Escrita antes da retomada, com uma resposta nova escrita depois dela (a retomada do 05 respondeu antes): a velha
        -- só sai da fila (DEC-176).
        IF v_retomada IS NOT NULL AND m.criada_em < v_retomada
           AND EXISTS (SELECT 1 FROM ml.mensagens y WHERE y.contato_id = m.contato_id AND y.estado = 'na_fila' AND y.direcao = 'saida'
                         AND y.lote_id IS NULL AND y.tipo = 'texto' AND y.criada_em >= v_retomada) THEN
          UPDATE ml.mensagens SET estado = 'descartada', motivo = 'substituida'
          WHERE contato_id = m.contato_id AND estado = 'na_fila' AND direcao = 'saida' AND lote_id IS NULL AND tipo = 'texto'
            AND criada_em < v_retomada
            AND NOT EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de AND p.estado = 'enviada');
          CONTINUE;
        END IF;
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha' WHERE id = m.id;
        -- As outras respostas velhas do mesmo contato saem junto: uma só volta ao 21 (DEC-145).
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
        WHERE contato_id = m.contato_id AND estado = 'na_fila' AND lote_id IS NULL AND tipo = 'texto' AND id <> m.id
          AND criada_em < v_velha AND NOT retorno
          -- menos a parte de uma resposta cuja primeira já saiu, com menos de 24 horas: essa sai inteira (DEC-176).
          AND NOT (parte_de IS NOT NULL AND criada_em >= now() - interval '24 hours'
                   AND EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = ml.mensagens.parte_de AND p.estado = 'enviada'));
        -- A parte 2 ou 3 de uma resposta separada (DEC-127) só sai junto: a primeira é que volta ao 21, uma vez.
        UPDATE ml.mensagens SET estado = 'descartada', motivo = 'resposta_velha'
        WHERE contato_id = m.contato_id AND estado = 'na_fila' AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
        -- A parte velha cuja primeira já saiu: não sai sozinha, e o Jean é avisado (o contato ficou com metade da resposta).
        IF m.parte_de IS NOT NULL THEN
          IF EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.id = m.parte_de AND p.estado = 'enviada') THEN
            RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, 'resposta_velha'::text, k.missao_id, k.id, NULL::bigint;
          END IF;
          CONTINUE;
        END IF;
        RETURN QUERY SELECT m.id, 'reescrever'::text, NULL::text, NULL::text, NULL::text, k.missao_id, k.id,
          (SELECT max(e.id) FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada');
        CONTINUE;
      END IF;
    END IF;
    -- Duas mensagens seguidas só com um intervalo de pessoa entre elas (DEC-195): a parte 2 ou 3 espera a anterior sair
    -- e o tempo de escrever (sem ocupar a vez); a segunda da abertura, se a pessoa já respondeu à primeira, não sai.
    v_parte := ml.parte_pode_sair(m.id);
    IF v_parte = 'esperar' THEN n := n - 1; CONTINUE; END IF;
    IF v_parte IS NOT NULL THEN
      UPDATE ml.mensagens SET estado = 'descartada', motivo = v_parte WHERE id = m.id AND estado = 'na_fila';
      CONTINUE;
    END IF;
    -- Sem dois-pontos, travessão, meia-risca, aspas angulares nem reticências (DEC-098): o texto que sai é o limpo, e
    -- é ele que fica gravado.
    v_texto := ml.limpar_sinais(m.texto);
    -- O guia de tom (DEC-127), só na resposta da IA (fora de lote, do tipo texto): o texto do Jean sai como ele aprovou.
    IF m.lote_id IS NULL AND m.tipo = 'texto' THEN v_texto := ml.limpar_tom(v_texto); END IF;
    IF COALESCE(btrim(v_texto), '') = '' THEN                                   -- só sinais: não sai mensagem vazia
      UPDATE ml.mensagens SET estado = 'descartada', motivo = 'vazia' WHERE id = m.id;
      CONTINUE;
    END IF;
    IF v_texto IS DISTINCT FROM m.texto THEN
      UPDATE ml.mensagens SET texto = v_texto WHERE id = m.id;
      m.texto := v_texto;
    END IF;
    -- A abertura da prospecção em duas mensagens (DEC-195): com uma quebra de linha, a apresentação sai agora e a
    -- pergunta fica na fila, como a parte 2, para sair depois de um intervalo de pessoa.
    IF ml.separar_abertura(m.id) THEN
      SELECT x.texto INTO m.texto FROM ml.mensagens x WHERE x.id = m.id;
    END IF;
    cs := ml.conferir_saida(m.texto, k.missao_id, p_dados_jean);
    -- A resposta separada (DEC-127) também é conferida inteira: o que a conferência pegaria na frase toda não escapa por
    -- estar partido entre duas mensagens.
    -- Só as partes que saem ou já saíram contam; a resposta fixa ("é IA?") não passa por aqui.
    IF (cs->>'ok')::boolean AND m.tipo = 'texto' AND (m.parte_de IS NOT NULL OR EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id)) THEN
      cs := ml.conferir_saida((SELECT string_agg(ml.limpar_sinais(p.texto), ' ' ORDER BY p.id) FROM ml.mensagens p
                                WHERE (p.id = COALESCE(m.parte_de, m.id) OR p.parte_de = COALESCE(m.parte_de, m.id))
                                  AND p.estado IN ('na_fila', 'enviada')),
                              k.missao_id, p_dados_jean);
    END IF;
    -- A conferência de venda (DEC-131, DEC-133, trava 42): na prospecção, o preço fora da tabela da RXSync, o desconto,
    -- o valor da AVX, a comissão por escrito e os claims proibidos também retêm.
    v_venda := ml.conferir_venda(m.texto, k.missao_id, k.id);
    IF cardinality(v_venda) > 0 THEN
      cs := jsonb_build_object('ok', false, 'motivos', COALESCE(cs->'motivos', '[]'::jsonb) || to_jsonb(v_venda));
    END IF;
    IF NOT (cs->>'ok')::boolean THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = cs->'motivos'->>0 WHERE id = m.id;
      -- As outras partes da mesma resposta (DEC-127) não saem sem ela: ficam retidas também.
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'parte_retida'
      WHERE contato_id = m.contato_id AND estado = 'na_fila' AND id <> m.id
        AND (parte_de = COALESCE(m.parte_de, m.id) OR id = m.parte_de);
      RETURN QUERY SELECT m.id, 'retida'::text, NULL::text, NULL::text, (cs->'motivos'->>0), k.missao_id, k.id, NULL::bigint;
      CONTINUE;
    END IF;
    UPDATE ml.mensagens SET tentativas = tentativas + 1, tentou_em = now(), enviando_em = now() WHERE id = m.id;
    RETURN QUERY SELECT m.id, 'enviar'::text, k.numero, m.texto, NULL::text, k.missao_id, k.id, NULL::bigint;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.ordem_da_etapa(text) IS 'A ordem das etapas do funil (-2 contatado, -1 conversando, 1 interessado a 7 ganho; 0 o perdido e o agora não; DEC-228).';
COMMENT ON FUNCTION ml.crm_conversa() IS 'Gatilho da ml.mensagens: a última conversa da pessoa e da relação; na prospecção, a relação nasce no primeiro contato (contatado, conversando); a pessoa escreveu, os retornos voltam a zero; o retorno que saiu conta (DEC-181, DEC-182, DEC-228).';
COMMENT ON FUNCTION ml.mover_etapa_pela_conversa(bigint, text) IS 'A etapa pela conversa: só anda para a frente; o não e o não atende perdem o contatado, o conversando e o interessado; o agora não também só antes do lead; o acompanhamento abre ou fecha (DEC-104, DEC-180, DEC-184, DEC-189, DEC-228).';
COMMENT ON FUNCTION ml.ajustar_acompanhamento(bigint) IS 'Abre ou fecha o acompanhamento dela pela etapa, e agenda o retorno ou o fim (DEC-184, DEC-228).';
COMMENT ON FUNCTION ml.agendar_retorno(bigint) IS 'Calcula quando vence o próximo retorno, ou o fim deles; no contatado, o fim 5 dias úteis depois da última mensagem dela (DEC-182, DEC-186, DEC-189, DEC-228).';
COMMENT ON FUNCTION ml.retornos_a_fazer(integer) IS 'Workflow 61: os retornos que podem sair agora (na janela da missão de origem e no horário da empresa, até 10 por dia, os mais quentes primeiro) e os que acabaram; nada com o "parar tudo" ou o "pausa os retornos" (DEC-182, DEC-185, DEC-192, DEC-228, trava 52).';
COMMENT ON FUNCTION ml.retorno_vale(bigint) IS 'O retorno ainda pode sair agora (as mesmas travas da ml.retornos_a_fazer, trava 52; nenhum no contatado, DEC-228).';
COMMENT ON FUNCTION ml.fim_dos_retornos(bigint) IS 'Workflow 61: o fim dos retornos; antes do lead (o contatado e o conversando também), perdido sem resposta; do lead em diante, o aviso ao Jean (DEC-182, DEC-187, DEC-228).';
COMMENT ON FUNCTION ml.fila_para_enviar(integer, text[]) IS 'Workflow 22: o que sai agora, com as conferências; a parte 2 ou 3 só depois da anterior e de um intervalo de pessoa, e a abertura da prospecção em duas; o intervalo do ritmo conferido a cada minuto e a janela que acaba com aberturas na fila avisam o Jean (abertura_adiada, DEC-229); a missão que acabou com alguém sem a primeira mensagem avisa o Jean (sem_receber); a resposta velha volta ao 21 uma vez por contato, e o lembrete espera a janela até 7 dias (DEC-145, DEC-176, DEC-195); a resposta da IA espera o tempo de pessoa (DEC-173). O retorno velho só sai da fila (DEC-182).';
REVOKE ALL ON FUNCTION ml.ordem_da_etapa(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.crm_conversa() FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.mover_etapa_pela_conversa(bigint, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.ajustar_acompanhamento(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.agendar_retorno(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.retornos_a_fazer(integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.retorno_vale(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.fim_dos_retornos(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.fila_para_enviar(integer, text[]) FROM PUBLIC;

-- A carga de uma vez só (DEC-228): os contatos das prospecções que já existem, que receberam a abertura e ainda não
-- têm a relação, entram no CRM com a etapa do estado deles; quem saiu, está bloqueado, está na lista dos que ela não
-- responde ou foi esquecido fica de fora. A cadência dos retornos conta a partir da carga, não da última mensagem.
DO $carga$
DECLARE c record; v_rel bigint;
BEGIN
  FOR c IN
    SELECT DISTINCT ON (k.pessoa_id, ml.tipo_do_contato(k.id)) k.id AS kid, k.pessoa_id, ml.tipo_do_contato(k.id) AS tipo,
           k.missao_id, k.estado,
           (SELECT max(x.enviada_em) FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'saida'
              AND x.estado = 'enviada' AND NOT x.retorno) AS ultima_dela,
           (SELECT max(x.criada_em) FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'entrada') AS ultima_resposta
    FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE mi.papel = 'prospeccao' AND k.pessoa_id IS NOT NULL AND k.tipo <> 'grupo' AND k.estado <> 'saiu'
      AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'saida' AND x.estado = 'enviada')
    ORDER BY k.pessoa_id, ml.tipo_do_contato(k.id), k.id DESC
  LOOP
    CONTINUE WHEN c.tipo IS NULL OR NOT COALESCE((SELECT t.funil FROM ml.tipos_crm t WHERE t.chave = c.tipo), false)
      OR EXISTS (SELECT 1 FROM ml.relacoes r WHERE r.pessoa_id = c.pessoa_id AND r.tipo = c.tipo);
    INSERT INTO ml.relacoes (pessoa_id, tipo, etapa, motivo_perda, contato_id, missao_origem_id, ultima_conversa_em,
                             ultima_resposta_em, retorno_base_em)
    VALUES (c.pessoa_id, c.tipo,
            CASE c.estado WHEN 'interessado' THEN 'interessado' WHEN 'lead' THEN 'lead' WHEN 'agora_nao' THEN 'agora_nao'
                          WHEN 'sem_interesse' THEN 'perdido' WHEN 'nao_atende' THEN 'perdido'
                          ELSE CASE WHEN c.ultima_resposta IS NOT NULL THEN 'conversando' ELSE 'contatado' END END,
            CASE c.estado WHEN 'sem_interesse' THEN 'sem_interesse' WHEN 'nao_atende' THEN 'nao_atende' END,
            -- A cadência começa agora (DEC-228): a conversa antiga não ganha retorno logo depois do Merge.
            c.kid, c.missao_id, GREATEST(c.ultima_dela, c.ultima_resposta), c.ultima_resposta, now())
    RETURNING id INTO v_rel;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
    SELECT c.pessoa_id, v_rel, c.missao_id, 'ela', 'etapa', 'Etapa: ' || replace(r.etapa, '_', ' ') || ', na entrada da missão no CRM'
    FROM ml.relacoes r WHERE r.id = v_rel;
    PERFORM ml.ajustar_acompanhamento(v_rel);
  END LOOP;
END
$carga$;
