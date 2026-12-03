-- 052_crm_retornos.sql — O acompanhamento depois da prospecção, os retornos e o fim deles.
--
-- Quem usa: o 61 (os retornos, com o 21 no modo retorno), o 20 (receber), o 21 (responder), o 22 (enviar), o 23
--   (lembrar) e o 10 (criar missão).
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS, DROP/ADD CONSTRAINT e CREATE OR REPLACE.
-- O que é: o acompanhamento e os retornos do CRM (DEC-182 a DEC-184, DEC-186, DEC-189, DEC-192; docs/fluxo/crm.md,
--   seções 3 e 4).
--   - A relação sabe se o acompanhamento dela está aberto e quando é o próximo retorno (relacoes.aberta, fim,
--     retornos_feitos, retorno_base_em, retorno_em, ultimo_retorno_em, retornos_parados, volta_em); a mensagem sabe se é
--     um retorno (mensagens.retorno); a missão, quantos retornos e se tem o retorno a frio (missoes.retornos,
--     retorno_a_frio); o "pausa os retornos" (estado_geral.retornos_pausados); o contato ganha o estado agora_nao.
--   - A cadência: o primeiro retorno 2 dias úteis depois da última mensagem (3 depois da proposta), o segundo 7 dias
--     depois, o fim 3 dias úteis depois do último; o "agora não" com data volta na data. Até 10 por dia.
--   - ml.retornos_a_fazer, ml.contexto_do_retorno, ml.gravar_retorno e ml.fim_dos_retornos, para o 61.
--   - O acompanhamento depois da missão: quem tem o acompanhamento aberto conversa como na missão (a
--     ml.gravar_acompanhamento), e não pela resposta curta da DEC-178; a ficha de passagem marca a reunião (o fim).
--   - O retorno a frio da prospecção, quando o Jean o liga (DEC-183), pelo lembrete de sempre (o 23).
--   - Cópias com o novo: a crm_conversa e a mover_etapa_pela_conversa do 051; a contato_depois_da_missao, a
--     contexto_da_resposta, a gravar_resposta e a liberar_envio do 050; a e_resposta do 009; a gravar_ficha do 028; a
--     contatos_para_lembrar do 011; a comando_criar_missao do 051; a fila_para_enviar do 048.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS aberta boolean NOT NULL DEFAULT false;
ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS fim text CHECK (fim IN ('ganho', 'reuniao_marcada', 'perdido', 'sem_resposta', 'fim_dos_retornos', 'agora_nao'));
ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS retornos_feitos smallint NOT NULL DEFAULT 0 CHECK (retornos_feitos BETWEEN 0 AND 10);
ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS retorno_base_em timestamptz;
ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS retorno_em timestamptz;
ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS ultimo_retorno_em timestamptz;
ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS retornos_parados boolean NOT NULL DEFAULT false;
ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS volta_em date;
CREATE INDEX IF NOT EXISTS relacoes_retorno ON ml.relacoes (retorno_em) WHERE aberta;
COMMENT ON COLUMN ml.relacoes.aberta IS 'O acompanhamento dela está aberto (DEC-184): ela conversa e faz os retornos, também depois da missão, até um fim.';
COMMENT ON COLUMN ml.relacoes.fim IS 'Como o acompanhamento acabou: ganho, reunião marcada, perdido, sem resposta, o fim dos retornos (do lead em diante, vai ao Jean) ou o "agora não" sem data.';
COMMENT ON COLUMN ml.relacoes.retornos_feitos IS 'Quantos retornos saíram desde a última conversa (DEC-182).';
COMMENT ON COLUMN ml.relacoes.retorno_base_em IS 'A última mensagem (dela ou da pessoa) de onde a cadência conta.';
COMMENT ON COLUMN ml.relacoes.retorno_em IS 'Quando vence o próximo retorno, ou o fim deles.';
COMMENT ON COLUMN ml.relacoes.ultimo_retorno_em IS 'Quando saiu o último retorno.';
COMMENT ON COLUMN ml.relacoes.retornos_parados IS 'O Jean parou os retornos a esta pessoa ("para de falar com a U", DEC-185); o número não é bloqueado.';
COMMENT ON COLUMN ml.relacoes.volta_em IS 'O "agora não" com data: o dia em que ela volta (DEC-189).';

ALTER TABLE ml.mensagens ADD COLUMN IF NOT EXISTS retorno boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ml.mensagens.retorno IS 'Um retorno dela (DEC-182): iniciativa dela, que espera a janela, o horário e o ritmo (travas 2 e 30), menos o "parar em" do ritmo; não é resposta, e velho só sai da fila.';

ALTER TABLE ml.missoes ADD COLUMN IF NOT EXISTS retornos smallint CHECK (retornos BETWEEN 0 AND 2);
ALTER TABLE ml.missoes ADD COLUMN IF NOT EXISTS retorno_a_frio boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ml.missoes.retornos IS 'Quantos retornos a quem respondeu e sumiu, pelo briefing (0, 1 ou 2); vazio é o padrão, 2 (DEC-182).';
COMMENT ON COLUMN ml.missoes.retorno_a_frio IS 'O Jean ligou o retorno a quem nunca respondeu: um só, de 3 a 5 dias úteis depois da abertura (DEC-183).';

ALTER TABLE ml.estado_geral ADD COLUMN IF NOT EXISTS retornos_pausados boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ml.estado_geral.retornos_pausados IS 'O "pausa os retornos" do Jean (DEC-185): nenhum retorno sai até ele voltar.';

ALTER TABLE ml.contatos DROP CONSTRAINT IF EXISTS contatos_estado_check;
ALTER TABLE ml.contatos ADD CONSTRAINT contatos_estado_check CHECK (estado IN ('a_contatar','contatado','respondeu',
  'proposta_recebida','quer_fechar','precisa_do_jean','sem_resposta','saiu','interessado','lead','sem_interesse','nao_atende',
  'agora_nao'));
COMMENT ON COLUMN ml.contatos.estado IS 'Onde a conversa está (orcamento.md, seção 4, com nao_atende, DEC-175; na prospecção, prospeccao.md, seção 6: frio, respondeu, interessado, lead, sem_interesse e agora_nao, DEC-189).';

-- Os dias úteis, de segunda a sexta, no horário de Brasília (sem os feriados).
CREATE OR REPLACE FUNCTION ml.somar_dias_uteis(p_quando timestamptz, p_dias integer)
RETURNS timestamptz
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v timestamptz := p_quando; n integer := 0;
BEGIN
  IF p_quando IS NULL THEN RETURN NULL; END IF;
  WHILE n < p_dias LOOP
    v := v + interval '1 day';
    IF extract(isodow FROM v AT TIME ZONE 'America/Sao_Paulo') < 6 THEN n := n + 1; END IF;
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.somar_dias_uteis(timestamptz, integer) IS 'Soma dias úteis (segunda a sexta, em Brasília, sem os feriados).';
REVOKE ALL ON FUNCTION ml.somar_dias_uteis(timestamptz, integer) FROM PUBLIC;

-- Quando vence o próximo retorno (DEC-182, DEC-186, DEC-189): o primeiro 2 dias úteis depois da última mensagem (3
-- depois da proposta; na data, no "agora não" com data); o segundo 7 dias depois dela; o fim 3 dias úteis depois do
-- A missão que vale para os retornos de uma relação (DEC-192): a do contato onde a conversa continua; sem ele, a de
-- origem. A mesma em todas as funções dos retornos.
CREATE OR REPLACE FUNCTION ml.missao_dos_retornos(p_relacao bigint)
RETURNS bigint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT k.missao_id FROM ml.contatos k WHERE k.id = r.contato_id), r.missao_origem_id)
  FROM ml.relacoes r WHERE r.id = p_relacao;
$fn$;
COMMENT ON FUNCTION ml.missao_dos_retornos(bigint) IS 'A missão cujos retornos, janela e ritmo valem para a relação: a do contato da conversa, ou a de origem (DEC-192).';
REVOKE ALL ON FUNCTION ml.missao_dos_retornos(bigint) FROM PUBLIC;

-- último. O briefing pode pedir menos retornos.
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
COMMENT ON FUNCTION ml.agendar_retorno(bigint) IS 'Calcula quando vence o próximo retorno, ou o fim deles (DEC-182, DEC-186, DEC-189).';
REVOKE ALL ON FUNCTION ml.agendar_retorno(bigint) FROM PUBLIC;

-- Abre ou fecha o acompanhamento pela etapa (DEC-184): aberto no interessado, no lead, na proposta enviada e no "agora
-- não" com data, nos tipos com retornos; fechado no ganho, na reunião marcada e no perdido (os fins); na reunião
-- feita e na negociação, o passo é do Jean.
CREATE OR REPLACE FUNCTION ml.ajustar_acompanhamento(p_relacao bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  UPDATE ml.relacoes r SET
    aberta = (r.etapa IN ('interessado', 'lead', 'proposta_enviada') OR (r.etapa = 'agora_nao' AND r.volta_em IS NOT NULL))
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
COMMENT ON FUNCTION ml.ajustar_acompanhamento(bigint) IS 'Abre ou fecha o acompanhamento dela pela etapa, e agenda o retorno (DEC-184).';
REVOKE ALL ON FUNCTION ml.ajustar_acompanhamento(bigint) FROM PUBLIC;

-- O horário aceito na ficha de passagem é a reunião marcada (DEC-137, DEC-184), menos se a relação já está à frente
-- ou se o Jean decidiu.
CREATE OR REPLACE FUNCTION ml.marcar_reuniao_pela_ficha(p_contato bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; r ml.relacoes;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF k.pessoa_id IS NULL THEN RETURN; END IF;
  SELECT * INTO r FROM ml.relacoes WHERE pessoa_id = k.pessoa_id AND tipo = ml.tipo_do_contato(k.id) FOR UPDATE;
  IF NOT FOUND OR r.etapa = 'ganho' OR ml.ordem_da_etapa(r.etapa) >= ml.ordem_da_etapa('reuniao_marcada')
     OR (r.etapa_por = 'jean' AND r.etapa IN ('perdido', 'agora_nao')) THEN
    RETURN;
  END IF;
  UPDATE ml.relacoes SET etapa = 'reuniao_marcada', motivo_perda = NULL, etapa_por = 'ela', contato_id = k.id,
    atualizada_em = now(), fim = NULL
  WHERE id = r.id;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  VALUES (k.pessoa_id, r.id, k.missao_id, 'ela', 'etapa', 'Etapa: reunião marcada, pela ficha de passagem');
  PERFORM ml.ajustar_acompanhamento(r.id);
END
$fn$;
COMMENT ON FUNCTION ml.marcar_reuniao_pela_ficha(bigint) IS 'A ficha de passagem marca a reunião no CRM: o fim do acompanhamento dela (DEC-184).';
REVOKE ALL ON FUNCTION ml.marcar_reuniao_pela_ficha(bigint) FROM PUBLIC;

-- O acompanhamento aberto de um contato: a relação de venda aberta cuja conversa continua neste contato.
CREATE OR REPLACE FUNCTION ml.acompanhamento_aberto(p_contato bigint)
RETURNS bigint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT r.id FROM ml.relacoes r JOIN ml.contatos k ON k.pessoa_id = r.pessoa_id
  WHERE k.id = p_contato AND r.aberta AND r.tipo = ml.tipo_do_contato(k.id) AND r.contato_id = k.id
  LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.acompanhamento_aberto(bigint) IS 'A relação com o acompanhamento aberto cuja conversa continua neste contato, ou nada (DEC-184).';
REVOKE ALL ON FUNCTION ml.acompanhamento_aberto(bigint) FROM PUBLIC;

-- Anota a data do "agora não" (DEC-189), quando a conversa ou o Jean dão uma, e reabre o acompanhamento até ela.
CREATE OR REPLACE FUNCTION ml.anotar_volta(p_contato bigint, p_data text)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_data date; v_rel bigint;
BEGIN
  IF btrim(COALESCE(p_data, '')) !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RETURN; END IF;
  BEGIN v_data := btrim(p_data)::date; EXCEPTION WHEN others THEN RETURN; END;
  -- Até 5 meses: a relação sai 6 meses depois da última conversa (DEC-181), e a volta e os retornos cabem antes.
  IF v_data <= (now() AT TIME ZONE 'America/Sao_Paulo')::date OR v_data > (now() AT TIME ZONE 'America/Sao_Paulo')::date + 150 THEN RETURN; END IF;
  SELECT r.id INTO v_rel FROM ml.relacoes r JOIN ml.contatos k ON k.pessoa_id = r.pessoa_id
  WHERE k.id = p_contato AND r.tipo = ml.tipo_do_contato(k.id) AND r.etapa = 'agora_nao';
  IF v_rel IS NULL THEN RETURN; END IF;
  UPDATE ml.relacoes SET volta_em = v_data, retornos_feitos = 0, ultimo_retorno_em = NULL WHERE id = v_rel;
  PERFORM ml.ajustar_acompanhamento(v_rel);
END
$fn$;
COMMENT ON FUNCTION ml.anotar_volta(bigint, text) IS 'O "agora não" com data (AAAA-MM-DD, de amanhã a 5 meses, para caber nos 6 meses da DEC-181): ela volta na data (DEC-189).';
REVOKE ALL ON FUNCTION ml.anotar_volta(bigint, text) FROM PUBLIC;

-- O estado da conversa no acompanhamento depois da missão: a mesma lista da prospecção, sem rebaixar (DEC-104).
CREATE OR REPLACE FUNCTION ml.aplicar_estado_de_venda(p_contato bigint, p_estado text, p_prazo text)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_neg text; v_aviso text;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  v_neg := (SELECT t.negocio FROM ml.tipos_crm t WHERE t.chave = ml.tipo_do_contato(k.id));
  IF p_estado IS NULL OR p_estado = k.estado
     OR p_estado NOT IN ('respondeu', 'interessado', 'lead', 'sem_interesse', 'precisa_do_jean', 'agora_nao')
     OR (k.estado IN ('quer_fechar', 'precisa_do_jean', 'lead') AND p_estado IN ('respondeu', 'interessado', 'sem_interesse', 'agora_nao'))
     OR (k.estado = 'interessado' AND p_estado = 'respondeu') THEN
    IF p_estado = 'agora_nao' AND k.estado = 'agora_nao' THEN PERFORM ml.anotar_volta(k.id, p_prazo); END IF;
    RETURN NULL;
  END IF;
  UPDATE ml.contatos SET estado = p_estado WHERE id = k.id;
  IF p_estado IN ('precisa_do_jean', 'lead') THEN v_aviso := p_estado; END IF;
  IF p_estado IN ('interessado', 'lead') AND v_neg IS NOT NULL THEN
    DELETE FROM ml.sem_interesse WHERE numero_hmac = k.numero_hmac AND negocio = v_neg;
  END IF;
  IF p_estado = 'sem_interesse' AND v_neg IS NOT NULL THEN
    INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate) VALUES (k.numero_hmac, v_neg, now() + interval '6 months')
    ON CONFLICT (numero_hmac, negocio) DO UPDATE SET ate = EXCLUDED.ate;
  END IF;
  IF p_estado = 'agora_nao' THEN PERFORM ml.anotar_volta(k.id, p_prazo); END IF;
  RETURN v_aviso;
END
$fn$;
COMMENT ON FUNCTION ml.aplicar_estado_de_venda(bigint, text, text) IS 'O estado que a IA deu, no acompanhamento depois da missão: a lista da prospecção (com o agora não e a data), sem rebaixar; diz o aviso (DEC-184).';
REVOKE ALL ON FUNCTION ml.aplicar_estado_de_venda(bigint, text, text) FROM PUBLIC;

-- A resposta no acompanhamento depois da missão (DEC-184): conversa como na missão, com a marca que deixa sair com a
-- missão encerrada; o estado e a etapa andam; o lead e o "quer falar com o Jean" avisam.
CREATE OR REPLACE FUNCTION ml.gravar_acompanhamento(p_mensagem bigint, p_contato bigint, p_texto text, p_prazo text, p_estado text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k       ml.contatos;
  v_texto text := NULLIF(btrim(COALESCE(p_texto, '')), '');
  v_fila  bigint;
  v_aviso text;
  v_teto  boolean := false;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  IF NOT FOUND OR k.estado = 'saiu' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'fora_de_missao'); END IF;
  IF EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'entrada' AND x.id > p_mensagem
             AND NOT ml.tratada_pela_fixa(x.id)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'mais_nova');
  END IF;
  UPDATE ml.mensagens SET estado = 'recebida' WHERE id = p_mensagem AND contato_id = k.id AND estado = 'sem_resposta_ia';
  IF length(v_texto) > 4000 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_longa'); END IF;
  IF v_texto IS NOT NULL AND ml.passou_do_teto(k.id) THEN
    v_texto := NULL;
    v_teto := true;
  END IF;
  IF v_texto IS NOT NULL THEN
    v_fila := ml.enfileirar_resposta(k.id, v_texto, 'texto');
    UPDATE ml.mensagens SET depois_da_missao = true WHERE id = v_fila OR parte_de = v_fila;
  END IF;
  v_aviso := ml.aplicar_estado_de_venda(k.id, p_estado, p_prazo);
  IF v_teto AND v_aviso IS NULL AND ml.avisar_teto(k.id) THEN v_aviso := 'teto_de_respostas'; END IF;
  RETURN jsonb_build_object('ok', true, 'missao_id', k.missao_id, 'na_fila', v_fila, 'aviso', v_aviso,
                            'depois_da_missao', true, 'acompanhamento', true);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_acompanhamento(bigint, bigint, text, text, text) IS 'Workflow 21: a resposta no acompanhamento depois da missão, como na missão: a fila com a marca, o estado e a etapa, os avisos (DEC-184).';
REVOKE ALL ON FUNCTION ml.gravar_acompanhamento(bigint, bigint, text, text, text) FROM PUBLIC;

-- A vez de cada retorno: o que pode sair agora e o que acabou (DEC-182, DEC-192). Antes, o retorno que ficou mais de
-- 20 horas na fila sai dela (a fila o trataria como resposta velha); ele volta na rodada seguinte.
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
           r.retornos_feitos >= COALESCE(mi.retornos, 2) AS acabou,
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
COMMENT ON FUNCTION ml.retornos_a_fazer(integer) IS 'Workflow 61: os retornos que podem sair agora (na janela da missão de origem e no horário da empresa, até 10 por dia, os mais quentes primeiro) e os que acabaram; nada com o "parar tudo" ou o "pausa os retornos" (DEC-182, DEC-185, DEC-192, trava 52).';
REVOKE ALL ON FUNCTION ml.retornos_a_fazer(integer) FROM PUBLIC;

-- Confere, na hora de escrever e de gravar, que o retorno ainda vale (a mesma regra da ml.retornos_a_fazer).
CREATE OR REPLACE FUNCTION ml.retorno_vale(p_relacao bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos
      JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id, ml.estado_geral g
    WHERE g.id AND r.id = p_relacao AND r.aberta AND r.retorno_em <= now() AND NOT r.retornos_parados
      AND r.retornos_feitos < COALESCE(mi.retornos, 2)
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
COMMENT ON FUNCTION ml.retorno_vale(bigint) IS 'O retorno ainda pode sair agora (as mesmas travas da ml.retornos_a_fazer, trava 52).';
REVOKE ALL ON FUNCTION ml.retorno_vale(bigint) FROM PUBLIC;

-- O que a IA precisa para escrever o retorno: o manual da prospecção (com o de vendas e o do negócio), o briefing, o
-- roteiro, a conversa (texto de terceiro) e qual retorno é este.
CREATE OR REPLACE FUNCTION ml.contexto_do_retorno(p_relacao bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.relacoes; k ml.contatos; mi ml.missoes; g ml.estado_geral; v_manual text; v_neg text; v_prev integer;
BEGIN
  IF NOT ml.retorno_vale(p_relacao) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale'); END IF;
  SELECT * INTO r FROM ml.relacoes WHERE id = p_relacao;
  SELECT * INTO k FROM ml.contatos WHERE id = r.contato_id;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  v_neg := (SELECT t.negocio FROM ml.tipos_crm t WHERE t.chave = r.tipo);
  v_prev := COALESCE(mi.retornos, 2);
  v_manual := COALESCE(ml.ler_manual(CASE WHEN mi.papel = 'secretaria' THEN 'prospeccao' ELSE mi.papel END), '')
           || COALESCE(E'\n\n' || ml.ler_manual('vendas'), '')
           || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || regexp_replace(COALESCE(v_neg, ''), '[^a-z0-9_]', '_', 'g')), '');
  IF btrim(v_manual) = '' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
  -- O mesmo formato da ml.contexto_da_resposta, para o 21 (modo retorno) montar o pedido como sempre, com a prospecção.
  RETURN jsonb_build_object('ok', true, 'relacao_id', r.id, 'contato_id', k.id, 'missao_id', mi.id,
    'reserva', g.ia_reserva, 'parada', g.ia_parada, 'papel', 'prospeccao', 'negocio', v_neg,
    'depois_da_missao', false, 'ja_respondeu_depois', false, 'missao_encerrada', mi.estado = 'encerrada',
    'retorno', jsonb_build_object('numero', r.retornos_feitos + 1, 'ultimo', r.retornos_feitos + 1 >= v_prev, 'etapa', r.etapa,
      'motivo', CASE WHEN r.etapa = 'proposta_enviada' AND r.retornos_feitos = 0 THEN 'proposta'
                     WHEN r.etapa = 'agora_nao' AND r.retornos_feitos = 0 THEN 'agora_nao' ELSE 'sumiu' END),
    'manual', v_manual,
    'roteiro', (SELECT jsonb_build_object('nicho', ro.nicho, 'versao', ro.versao, 'objecoes', ro.objecoes, 'quando_chamar', ro.quando_chamar,
                  'abertura', CASE WHEN k.versao = 'b' THEN ro.abertura_b ELSE ro.abertura_a END)
                FROM ml.roteiros ro WHERE ro.id = mi.roteiro_id),
    'briefing', jsonb_build_object('objetivo', mi.objetivo, 'publico', mi.publico, 'tom', mi.tom, 'em_nome_de', mi.em_nome_de,
      'pode_dizer', to_jsonb(mi.pode_dizer)),
    'contato', jsonb_strip_nulls(jsonb_build_object('tipo', k.tipo, 'nome', k.nome, 'estado', k.estado, 'versao', k.versao, 'negocio_interesse', k.negocio_interesse)),
    'conversa', COALESCE((SELECT jsonb_agg(jsonb_build_object('de', CASE x.direcao WHEN 'entrada' THEN 'contato' ELSE 'voce' END,
        'quando', to_char(x.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM HH24:MI'), 'tipo', x.tipo, 'texto', x.texto,
        'em', CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END, 'saiu', true)
        ORDER BY COALESCE(CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END, x.criada_em), x.id)
      FROM (SELECT * FROM ml.mensagens WHERE contato_id = k.id AND texto IS NOT NULL
              AND (direcao = 'entrada' OR estado = 'enviada')
            ORDER BY criada_em DESC, id DESC LIMIT 60) x), '[]'::jsonb));
END
$fn$;
COMMENT ON FUNCTION ml.contexto_do_retorno(bigint) IS 'Workflow 21 (modo retorno): o manual, o briefing, o roteiro e a conversa (texto de terceiro) para a IA escrever o retorno; nada, se ele já não vale (DEC-182).';
REVOKE ALL ON FUNCTION ml.contexto_do_retorno(bigint) FROM PUBLIC;

-- Grava o retorno que a IA escreveu: na fila, marcado como retorno (e como depois da missão, se a missão acabou), para
-- sair pelas travas de sempre na janela. Vazio: a IA achou que não valia, e conta como feito.
CREATE OR REPLACE FUNCTION ml.gravar_retorno(p_relacao bigint, p_texto text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.relacoes; k ml.contatos; mi ml.missoes; v_texto text := NULLIF(btrim(COALESCE(p_texto, '')), ''); v_fila bigint;
BEGIN
  SELECT * INTO r FROM ml.relacoes WHERE id = p_relacao FOR UPDATE;
  IF NOT FOUND OR NOT ml.retorno_vale(p_relacao) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale'); END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = r.contato_id;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF length(v_texto) > 1500 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_longa'); END IF;
  IF v_texto IS NULL THEN
    UPDATE ml.relacoes SET retornos_feitos = retornos_feitos + 1, ultimo_retorno_em = now() WHERE id = r.id;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
    VALUES (r.pessoa_id, r.id, mi.id, 'ela', 'retorno', 'Retorno ' || (r.retornos_feitos + 1) || ': achou melhor não escrever');
    PERFORM ml.agendar_retorno(r.id);
    RETURN jsonb_build_object('ok', true, 'na_fila', NULL);
  END IF;
  v_fila := ml.enfileirar_resposta(k.id, v_texto, 'texto');
  UPDATE ml.mensagens SET retorno = true, depois_da_missao = (NOT k.ativo OR mi.estado <> 'em_andamento')
  WHERE id = v_fila OR parte_de = v_fila;
  RETURN jsonb_build_object('ok', true, 'na_fila', v_fila, 'missao_id', mi.id);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_retorno(bigint, text) IS 'Workflow 61: o retorno na fila, marcado, que sai pelas travas de sempre; vazio conta como feito (DEC-182, trava 52).';
REVOKE ALL ON FUNCTION ml.gravar_retorno(bigint, text) FROM PUBLIC;

-- O fim dos retornos (DEC-182): antes do lead, a oportunidade fica perdida, sem resposta; do lead em diante, o
-- acompanhamento fecha e o Jean é avisado (a IA não rebaixa um lead).
CREATE OR REPLACE FUNCTION ml.fim_dos_retornos(p_relacao bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.relacoes;
BEGIN
  SELECT * INTO r FROM ml.relacoes WHERE id = p_relacao FOR UPDATE;
  IF NOT FOUND OR NOT r.aberta OR r.retorno_em > now()
     OR r.retornos_feitos < COALESCE((SELECT mi.retornos FROM ml.missoes mi WHERE mi.id = ml.missao_dos_retornos(r.id)), 2) THEN
    RETURN jsonb_build_object('ok', false);
  END IF;
  IF r.etapa IN ('interessado', 'agora_nao') THEN
    UPDATE ml.relacoes SET etapa = 'perdido', motivo_perda = 'sem_resposta', etapa_por = 'ela', aberta = false,
      fim = 'sem_resposta', retorno_em = NULL, atualizada_em = now() WHERE id = r.id;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
    VALUES (r.pessoa_id, r.id, ml.missao_dos_retornos(r.id), 'ela', 'fim', 'Fim dos retornos: perdido, sem resposta');
    RETURN jsonb_build_object('ok', true, 'aviso', NULL);
  END IF;
  UPDATE ml.relacoes SET aberta = false, fim = 'fim_dos_retornos', retorno_em = NULL WHERE id = r.id;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  VALUES (r.pessoa_id, r.id, ml.missao_dos_retornos(r.id), 'ela', 'fim', 'Fim dos retornos (' || replace(r.etapa, '_', ' ') || '): o próximo passo é do Jean');
  RETURN jsonb_build_object('ok', true, 'aviso', 'fim_dos_retornos', 'missao_id', ml.missao_dos_retornos(r.id));
END
$fn$;
COMMENT ON FUNCTION ml.fim_dos_retornos(bigint) IS 'Workflow 61: o fim dos retornos; antes do lead, perdido sem resposta; do lead em diante, o aviso ao Jean (DEC-182, DEC-187).';
REVOKE ALL ON FUNCTION ml.fim_dos_retornos(bigint) FROM PUBLIC;

-- A mesma ml.crm_conversa do 051, com a contagem dos retornos e a base da cadência (DEC-182).
CREATE OR REPLACE FUNCTION ml.crm_conversa()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_p bigint; v_quando timestamptz := now(); v_tipo text; v_rel bigint; v_volta boolean;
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
      etapa = CASE WHEN NEW.direcao = 'entrada' AND etapa = 'perdido' AND fim = 'sem_resposta' AND etapa_por = 'ela' THEN 'interessado' ELSE etapa END,
      motivo_perda = CASE WHEN NEW.direcao = 'entrada' AND etapa = 'perdido' AND fim = 'sem_resposta' AND etapa_por = 'ela' THEN NULL ELSE motivo_perda END,
      fim = CASE WHEN NEW.direcao = 'entrada' AND (fim = 'fim_dos_retornos' OR (etapa = 'perdido' AND fim = 'sem_resposta' AND etapa_por = 'ela')) THEN NULL ELSE fim END
    WHERE pessoa_id = v_p AND tipo = v_tipo
    RETURNING id INTO v_rel;
    IF v_volta THEN
      UPDATE ml.relacoes SET atualizada_em = now() WHERE id = v_rel;
      INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
      VALUES (v_p, v_rel, k.missao_id, 'pessoa', 'etapa', 'Etapa: interessado, voltou a escrever depois do fim');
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
COMMENT ON FUNCTION ml.crm_conversa() IS 'Gatilho da ml.mensagens: a última conversa da pessoa e da relação; a pessoa escreveu, os retornos voltam a zero; o retorno que saiu conta (DEC-181, DEC-182).';
REVOKE ALL ON FUNCTION ml.crm_conversa() FROM PUBLIC;

-- A mesma ml.mover_etapa_pela_conversa do 051, com o "agora não" (só no interessado) e o acompanhamento que abre ou
-- fecha com a etapa (DEC-184, DEC-189).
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
      IF NOT (r.etapa IN ('interessado', 'agora_nao')) THEN RETURN NULL; END IF;
    -- O "agora não" pela conversa só no interessado (DEC-189): do lead em diante, a IA não rebaixa (DEC-104).
    ELSIF v_etapa = 'agora_nao' THEN
      IF r.etapa <> 'interessado' THEN RETURN NULL; END IF;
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
COMMENT ON FUNCTION ml.mover_etapa_pela_conversa(bigint, text) IS 'A etapa pela conversa: nasce no interessado, só anda para a frente, o não e o não atende só perdem o interessado, o agora não só no interessado; o acompanhamento abre ou fecha (DEC-104, DEC-180, DEC-184, DEC-189).';
REVOKE ALL ON FUNCTION ml.mover_etapa_pela_conversa(bigint, text) FROM PUBLIC;

-- A mesma ml.contato_depois_da_missao do 050: o contato do acompanhamento aberto vem primeiro, também depois dos 6
-- meses da missão (DEC-184).
CREATE OR REPLACE FUNCTION ml.contato_depois_da_missao(p_hmac text)
RETURNS bigint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT k.id FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE k.numero_hmac = p_hmac AND NOT k.ativo AND mi.papel <> 'secretaria' AND k.tipo <> 'grupo'
    AND k.estado <> 'saiu' AND k.apagado_em IS NULL AND k.esquecido_em IS NULL
    -- Os 6 meses da missão, ou o acompanhamento aberto, que segue a conversa até um fim (DEC-184).
    AND (mi.estado <> 'encerrada' OR mi.encerrada_em > now() - interval '6 months' OR ml.acompanhamento_aberto(k.id) IS NOT NULL)
    AND EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.direcao = 'saida' AND s.estado = 'enviada')
    AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = p_hmac)
  ORDER BY (ml.acompanhamento_aberto(k.id) IS NOT NULL) DESC, COALESCE(mi.encerrada_em, now()) DESC, k.id DESC LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.contato_depois_da_missao(text) IS 'O contato de uma missão que já acabou para este número (a mais recente, e o acompanhamento aberto primeiro), a quem ela respondeu antes (DEC-178, DEC-184).';
REVOKE ALL ON FUNCTION ml.contato_depois_da_missao(text) FROM PUBLIC;

-- A mesma ml.contexto_da_resposta do 050, com o acompanhamento depois da missão (DEC-184).
CREATE OR REPLACE FUNCTION ml.contexto_da_resposta(p_mensagem bigint, p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  m  ml.mensagens;
  k  ml.contatos;
  mi ml.missoes;
  g  ml.estado_geral;
  v_manual text;
  v_depois boolean := false;
  v_acomp  boolean := false;
BEGIN
  IF p_mensagem IS NOT NULL THEN
    SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem AND direcao = 'entrada';
    IF NOT FOUND OR m.estado NOT IN ('recebida', 'sem_resposta_ia') THEN RETURN jsonb_build_object('ok', false, 'motivo', 'mensagem_invalida'); END IF;
    IF EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = m.contato_id AND x.direcao = 'entrada' AND x.id > m.id
               AND NOT ml.tratada_pela_fixa(x.id)) THEN
      RETURN jsonb_build_object('ok', false, 'motivo', 'mais_nova');                    -- a mais nova responde pelas duas
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    v_depois := m.depois_da_missao;
    -- O acompanhamento aberto (DEC-184): a conversa segue como na missão, com o manual dela.
    v_acomp := v_depois AND ml.acompanhamento_aberto(k.id) IS NOT NULL;
  ELSE
    SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
    IF NOT FOUND OR k.estado <> 'contatado' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_lembrar'); END IF;
  END IF;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- Quem volta depois da missão (DEC-178) responde fora dela: a conversa é a da missão, e as regras do 21 são outras.
  IF k.estado = 'saiu' OR (NOT v_depois AND (NOT k.ativo OR mi.estado <> 'em_andamento')) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_de_missao');
  END IF;
  v_manual := ml.ler_manual(mi.papel);
  IF v_manual IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
  -- Na prospecção, a base de vendas e o manual do negócio vão junto (DEC-128), quando existem.
  IF mi.papel = 'prospeccao' THEN
    v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('vendas'), '')
             || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || regexp_replace(COALESCE(mi.negocio, ''), '[^a-z0-9_]', '_', 'g')), '');
  -- Na secretária, quem chegou por indicação para a AVX ou o RXSync (DEC-141): o manual de vendas e o do negócio.
  ELSIF mi.papel = 'secretaria' AND k.negocio_interesse IS NOT NULL THEN
    v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('vendas'), '')
             || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || k.negocio_interesse), '');
  END IF;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  RETURN jsonb_build_object(
    'ok', true, 'contato_id', k.id, 'missao_id', mi.id, 'reserva', g.ia_reserva, 'parada', g.ia_parada,
    'papel', mi.papel, 'negocio', mi.negocio,
    -- Depois da missão (DEC-178): se ela já respondeu uma vez a quem voltou, a próxima só passa ao Jean.
    'depois_da_missao', v_depois AND NOT v_acomp,
    'ja_respondeu_depois', v_depois AND NOT v_acomp AND ml.ja_respondeu_depois(k.id),
    -- O acompanhamento depois da missão (DEC-184): ela conversa como na missão, até um fim.
    'acompanhamento', v_acomp,
    'missao_encerrada', mi.estado = 'encerrada',
    -- O roteiro do nicho (prospecção), aprovado pelo Jean: a abertura que este contato recebeu, as objeções e quando
    -- chamar o Jean (DEC-105). Nunca vem de uma conversa.
    'roteiro', (SELECT jsonb_build_object('nicho', ro.nicho, 'versao', ro.versao, 'objecoes', ro.objecoes,
                  'quando_chamar', ro.quando_chamar, 'abertura', CASE WHEN k.versao = 'b' THEN ro.abertura_b ELSE ro.abertura_a END)
                FROM ml.roteiros ro WHERE ro.id = mi.roteiro_id),
    'manual', v_manual,
    'briefing', jsonb_build_object('objetivo', mi.objetivo, 'publico', mi.publico, 'faixa', mi.faixa,
      'prazo_decisao', mi.prazo_decisao, 'prazo_entrega', mi.prazo_entrega, 'tom', mi.tom, 'em_nome_de', mi.em_nome_de,
      'pode_dizer', to_jsonb(mi.pode_dizer)),
    -- O negócio de quem chegou por indicação (avx ou rxsync, um valor fixo) vai no contato (DEC-141).
    'contato', jsonb_strip_nulls(jsonb_build_object('tipo', k.tipo, 'nome', k.nome, 'estado', k.estado, 'versao', k.versao, 'negocio_interesse', k.negocio_interesse)),
    -- Quem volta (DEC-140): na secretária, as conversas anteriores deste número noutras missões, nos 6 meses de guarda
    -- (ml.historico_do_numero). Texto de terceiro, como a conversa.
    'antes', CASE WHEN mi.papel = 'secretaria' THEN ml.historico_do_numero(k.numero_hmac, k.id) END,
    -- A ordem dos planos da RXSync (DEC-132), calculada aqui e não pela IA: com o teste de abertura rodando (o roteiro
    -- tem a abertura B), do maior para o menor para todos; sem ele, pelo número do contato, par do maior para o menor e
    -- ímpar do menor para o maior. A ordem que cada contato ouviu se refaz depois pelo número e pelo roteiro.
    'ordem_planos', CASE WHEN (mi.papel = 'prospeccao' AND mi.negocio = 'rxsync') OR k.negocio_interesse = 'rxsync' THEN
      CASE WHEN EXISTS (SELECT 1 FROM ml.roteiros ro WHERE ro.id = mi.roteiro_id AND ro.abertura_b IS NOT NULL) OR k.id % 2 = 0
           THEN 'do maior para o menor (o Gestão Inteligente primeiro)' ELSE 'do menor para o maior (o Essencial primeiro)' END END,
    'conversa', COALESCE((SELECT jsonb_agg(jsonb_build_object('de', CASE x.direcao WHEN 'entrada' THEN 'contato' ELSE 'voce' END,
        'quando', to_char(x.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM HH24:MI'), 'tipo', x.tipo, 'texto', x.texto,
        -- O momento exato (DEC-139): quando chegou, ou quando saiu (a dela; vazio na que ainda não saiu), para o 21 dizer
        -- o dia da semana, o ano e o tempo entre uma e outra. A conversa vai na ordem em que as mensagens chegaram e saíram.
        'em', CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END,
        'saiu', x.direcao = 'entrada' OR x.estado = 'enviada')
        ORDER BY COALESCE(CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END, x.criada_em), x.id)
      FROM (SELECT * FROM ml.mensagens WHERE contato_id = k.id AND texto IS NOT NULL
              AND (direcao = 'entrada' OR estado IN ('enviada', 'na_fila'))
            ORDER BY criada_em DESC, id DESC LIMIT 60) x), '[]'::jsonb));
END
$fn$;
COMMENT ON FUNCTION ml.contexto_da_resposta(bigint, bigint) IS 'Workflow 21: o manual, o briefing, o roteiro e a conversa para a IA responder; quem volta depois da missão, ou o acompanhamento aberto (DEC-139, DEC-140, DEC-178, DEC-184).';
REVOKE ALL ON FUNCTION ml.contexto_da_resposta(bigint, bigint) FROM PUBLIC;

-- A mesma ml.gravar_resposta do 050, com o "agora não" e a data dele na prospecção, e o acompanhamento depois da
-- missão (DEC-184, DEC-189).
CREATE OR REPLACE FUNCTION ml.gravar_resposta(p_mensagem bigint, p_contato bigint, p_texto text, p_preco text,
                                              p_prazo text, p_condicoes text, p_estado text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k        ml.contatos;
  mi       ml.missoes;
  v_preco  numeric;
  v_prazo  date;
  v_cond   text := NULLIF(left(btrim(COALESCE(p_condicoes, '')), 200), '');
  v_texto  text := NULLIF(btrim(COALESCE(p_texto, '')), '');
  v_aviso  text;
  v_fila   bigint;
  v_teto   boolean := false;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  -- Quem volta depois da missão (DEC-178): só a resposta curta e, se a pessoa trouxe algo novo, o aviso ao Jean. Nada
  -- de preço, estado, recado nem ficha: a missão acabou.
  IF FOUND AND p_mensagem IS NOT NULL AND k.estado <> 'saiu'
     AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.id = p_mensagem AND e.contato_id = k.id AND e.direcao = 'entrada' AND e.depois_da_missao) THEN
    -- O acompanhamento aberto, ou quem volta mostrando interesse num negócio, segue como na missão (DEC-184).
    IF ml.acompanhamento_aberto(k.id) IS NOT NULL
       OR (p_estado IN ('interessado', 'lead') AND COALESCE((SELECT t.funil FROM ml.tipos_crm t WHERE t.chave = ml.tipo_do_contato(k.id)), false)) THEN
      RETURN ml.gravar_acompanhamento(p_mensagem, k.id, p_texto, p_prazo, p_estado);
    END IF;
    RETURN ml.gravar_depois_da_missao(p_mensagem, k.id, p_texto, p_estado);
  END IF;
  IF NOT FOUND OR NOT k.ativo OR k.estado = 'saiu' OR mi.estado <> 'em_andamento' THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_de_missao');
  END IF;
  -- O lembrete (sem a mensagem) só vale para quem nunca escreveu: se o contato escreveu enquanto a IA pensava, o
  -- lembrete não entra, e a mensagem dele é respondida pelo caminho de sempre (DEC-093).
  IF p_mensagem IS NULL AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada') THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'contato_escreveu');
  END IF;
  -- Chegou outra mensagem enquanto a IA respondia: vale só a resposta à mais nova (DEC-083).
  IF p_mensagem IS NOT NULL AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = k.id AND x.direcao = 'entrada' AND x.id > p_mensagem
                                     AND NOT ml.tratada_pela_fixa(x.id)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'mais_nova');
  END IF;
  IF p_mensagem IS NOT NULL THEN
    UPDATE ml.mensagens SET estado = 'recebida' WHERE id = p_mensagem AND contato_id = k.id AND estado = 'sem_resposta_ia';
  END IF;
  IF length(v_texto) > 4000 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_longa'); END IF;
  -- O teto de respostas (DEC-115), de novo aqui: a resposta que a IA escreveu enquanto o contato passava do teto não sai.
  -- O aviso do teto vai no fim, só se não houver outro (o "quer fechar" vem antes, e o do teto sai na vez seguinte).
  IF v_texto IS NOT NULL AND ml.passou_do_teto(k.id) THEN
    v_texto := NULL;
    v_teto := true;
  END IF;
  IF v_texto IS NOT NULL THEN v_fila := ml.enfileirar_resposta(k.id, v_texto, 'texto'); END IF;

  -- Os campos (trava 10): só o que veio certo; o resto fica como estava.
  IF replace(btrim(COALESCE(p_preco, '')), ',', '.') ~ '^[0-9]{1,12}(\.[0-9]{1,2})?$' THEN
    v_preco := replace(btrim(p_preco), ',', '.')::numeric;
  END IF;
  IF btrim(COALESCE(p_prazo, '')) ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN
    BEGIN v_prazo := btrim(p_prazo)::date; EXCEPTION WHEN others THEN v_prazo := NULL; END;
  END IF;
  -- Na prospecção, o prazo é a data do "agora não" (DEC-189), e não vai aos campos; o preço e as condições, sim.
  IF mi.papel = 'prospeccao' THEN v_prazo := NULL; END IF;
  IF p_mensagem IS NOT NULL AND (v_preco IS NOT NULL OR v_prazo IS NOT NULL OR v_cond IS NOT NULL) THEN
    INSERT INTO ml.campos_extraidos (contato_id, preco, prazo, condicoes) VALUES (k.id, v_preco, v_prazo, v_cond)
    ON CONFLICT (contato_id) DO UPDATE SET preco = COALESCE(EXCLUDED.preco, ml.campos_extraidos.preco),
      prazo = COALESCE(EXCLUDED.prazo, ml.campos_extraidos.prazo),
      condicoes = COALESCE(EXCLUDED.condicoes, ml.campos_extraidos.condicoes), atualizado_em = now();
  END IF;

  -- O estado, de uma lista fixa por papel; a IA nunca marca "saiu" nem "sem resposta" e nunca rebaixa: "quer fechar",
  -- "precisa do Jean" e "lead" só o Jean tira, e "proposta recebida" e "interessado" não voltam a "respondeu".
  IF p_mensagem IS NOT NULL AND p_estado <> k.estado
     AND ((mi.papel = 'prospeccao' AND p_estado IN ('respondeu', 'interessado', 'lead', 'sem_interesse', 'precisa_do_jean', 'agora_nao'))
          OR (mi.papel = 'secretaria' AND p_estado IN ('respondeu', 'precisa_do_jean'))
          -- Na secretária, quem chegou por indicação para um negócio também vira lead (DEC-141).
          OR (mi.papel = 'secretaria' AND p_estado = 'lead' AND k.negocio_interesse IS NOT NULL)
          OR (mi.papel = 'orcamento' AND p_estado IN ('respondeu', 'proposta_recebida', 'quer_fechar', 'precisa_do_jean')))
     AND NOT (k.estado IN ('quer_fechar', 'precisa_do_jean', 'lead') AND p_estado IN ('respondeu', 'proposta_recebida', 'interessado', 'sem_interesse', 'agora_nao'))
     AND NOT (k.estado IN ('proposta_recebida', 'interessado') AND p_estado = 'respondeu') THEN
    UPDATE ml.contatos SET estado = p_estado WHERE id = k.id;
    IF p_estado IN ('quer_fechar', 'precisa_do_jean', 'lead') THEN v_aviso := p_estado; END IF;
    -- Mudou de ideia (interessado ou lead depois de dizer não): sai da lista do não.
    IF p_estado IN ('interessado', 'lead') AND mi.negocio IS NOT NULL THEN
      DELETE FROM ml.sem_interesse WHERE numero_hmac = k.numero_hmac AND negocio = mi.negocio;
    END IF;
    -- "Não tenho interesse" não volta numa prospecção do mesmo negócio por 6 meses (DEC-103).
    IF p_estado = 'sem_interesse' AND mi.negocio IS NOT NULL THEN
      INSERT INTO ml.sem_interesse (numero_hmac, negocio, ate) VALUES (k.numero_hmac, mi.negocio, now() + interval '6 months')
      ON CONFLICT (numero_hmac, negocio) DO UPDATE SET ate = EXCLUDED.ate;
    END IF;
  END IF;
  -- O "agora não" com a data que a pessoa deu (DEC-189): ela volta na data.
  IF p_mensagem IS NOT NULL AND mi.papel = 'prospeccao' AND p_estado = 'agora_nao' THEN PERFORM ml.anotar_volta(k.id, p_prazo); END IF;
  IF v_teto AND v_aviso IS NULL AND ml.avisar_teto(k.id) THEN v_aviso := 'teto_de_respostas'; END IF;
  RETURN jsonb_build_object('ok', true, 'missao_id', mi.id, 'na_fila', v_fila, 'aviso', v_aviso);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_resposta(bigint, bigint, text, text, text, text, text) IS 'Workflow 21 e 23: a resposta na fila, os campos certos, o estado de uma lista por papel (na prospecção, com o agora não e a data), os avisos; quem volta depois da missão, ou o acompanhamento aberto (DEC-083, DEC-103, DEC-115, DEC-178, DEC-184, DEC-189).';
REVOKE ALL ON FUNCTION ml.gravar_resposta(bigint, bigint, text, text, text, text, text) FROM PUBLIC;

-- A mesma ml.liberar_envio do 050: o retorno espera a janela, o horário e o ritmo; o "parar em" do ritmo não o
-- segura (DEC-182, DEC-184).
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
  -- A janela e o horário limitam só a iniciativa dela; a resposta a quem escreveu e a ordem do Jean (o recado, o
  -- agradecimento) saem na hora (DEC-093, DEC-097).
  IF NOT ml.sai_na_hora(m.id)
     AND (NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now())) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'fora_do_horario');                                       -- trava 2
  END IF;
  -- O ritmo da prospecção, o que o Jean mandou no briefing (trava 30, DEC-101): só a iniciativa dela.
  IF mi.papel = 'prospeccao' AND NOT ml.sai_na_hora(m.id) THEN
    v_descartar := ml.ritmo_segura(mi.id);
    -- O retorno (DEC-182) segue o ritmo (o por dia e o intervalo), mas o "parar em" do ritmo só para as aberturas: o
    -- acompanhamento de quem se interessou precisa chegar a um fim (DEC-184).
    IF v_descartar = 'ritmo_parou' AND m.retorno THEN v_descartar := NULL; END IF;
    IF v_descartar IS NOT NULL THEN RETURN jsonb_build_object('liberar', false, 'motivo', v_descartar); END IF;
  END IF;
  RETURN jsonb_build_object('liberar', true, 'motivo', NULL);
END
$fn$;
COMMENT ON FUNCTION ml.liberar_envio(bigint) IS 'As travas na hora de enviar: o parar tudo, o número, o bloqueio, a lista do não responder, o lote, a missão, a janela e o horário (menos para a resposta e a ordem do Jean) e o ritmo da prospecção (o retorno também, menos o parar em) (DEC-093, DEC-097, DEC-101, DEC-178, DEC-182).';
REVOKE ALL ON FUNCTION ml.liberar_envio(bigint) FROM PUBLIC;

-- A mesma ml.e_resposta do 009: o retorno não é resposta, é iniciativa dela (DEC-182).
CREATE OR REPLACE FUNCTION ml.e_resposta(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT m.lote_id IS NULL AND m.direcao = 'saida' AND NOT m.retorno
                     AND EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = m.contato_id AND e.direcao = 'entrada'
                                   AND e.id < m.id)
                   FROM ml.mensagens m WHERE m.id = p_mensagem), false);
$fn$;
COMMENT ON FUNCTION ml.e_resposta(bigint) IS 'A mensagem é resposta a quem escreveu (sai na hora); o retorno não é (DEC-093, DEC-182).';
REVOKE ALL ON FUNCTION ml.e_resposta(bigint) FROM PUBLIC;

-- A mesma ml.gravar_ficha do 028: também no acompanhamento, e a reunião marcada no CRM (DEC-184).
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
BEGIN
  t := ARRAY(SELECT NULLIF(left(btrim(regexp_replace(COALESCE(x, ''), '\s+', ' ', 'g')), 200), '')
             FROM unnest(ARRAY[p_dor, p_orcamento, p_quem_decide, p_objecoes, p_proximo_passo]) WITH ORDINALITY u(x, o) ORDER BY o);
  IF p_contato IS NULL OR p_estado IS DISTINCT FROM 'lead' OR t[5] IS NULL THEN RETURN NULL; END IF;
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
    -- O mesmo próximo passo: atualiza em silêncio. Outro horário: o Jean precisa saber, e o aviso vai de novo.
    IF (SELECT lower(proximo_passo) FROM ml.fichas_passagem WHERE id = v_id) = lower(t[5]) THEN
      UPDATE ml.fichas_passagem SET dor = COALESCE(t[1], dor), orcamento = COALESCE(t[2], orcamento),
        quem_decide = COALESCE(t[3], quem_decide), objecoes = COALESCE(t[4], objecoes) WHERE id = v_id;
      RETURN NULL;
    END IF;
    UPDATE ml.fichas_passagem SET dor = COALESCE(t[1], dor), orcamento = COALESCE(t[2], orcamento),
      quem_decide = COALESCE(t[3], quem_decide), objecoes = COALESCE(t[4], objecoes), proximo_passo = t[5] WHERE id = v_id;
    SELECT ARRAY[f.dor, f.orcamento, f.quem_decide, f.objecoes, t[5]] INTO t FROM ml.fichas_passagem f WHERE f.id = v_id;
    RETURN jsonb_build_object('aviso', CASE WHEN mi.papel = 'secretaria' THEN 'ficha_secretaria' ELSE 'ficha_de_passagem' END, 'missao_id', mi.id, 'detalhe',
      'o horário mudou. A dor, ' || COALESCE(t[1], 'não sei') || '. O orçamento, ' || COALESCE(t[2], 'não sei') || '. Quem decide, '
      || COALESCE(t[3], 'não sei') || '. As objeções, ' || COALESCE(t[4], 'nenhuma') || '. O próximo passo, ' || t[5]);
  END IF;
  INSERT INTO ml.fichas_passagem (missao_id, contato_id, dor, orcamento, quem_decide, objecoes, proximo_passo)
  VALUES (mi.id, k.id, t[1], t[2], t[3], t[4], t[5]);
  RETURN jsonb_build_object('aviso', CASE WHEN mi.papel = 'secretaria' THEN 'ficha_secretaria' ELSE 'ficha_de_passagem' END, 'missao_id', mi.id, 'detalhe',
    'a dor, ' || COALESCE(t[1], 'não sei') || '. O orçamento, ' || COALESCE(t[2], 'não sei') || '. Quem decide, '
    || COALESCE(t[3], 'não sei') || '. As objeções, ' || COALESCE(t[4], 'nenhuma') || '. O próximo passo, ' || t[5]);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_ficha(bigint, text, text, text, text, text, text) IS 'Workflow 21: a ficha de passagem quando o lead aceita um horário (na prospecção, na indicação e no acompanhamento), com a reunião marcada no CRM (DEC-137, DEC-141, DEC-184).';
REVOKE ALL ON FUNCTION ml.gravar_ficha(bigint, text, text, text, text, text, text) FROM PUBLIC;

-- A mesma ml.contatos_para_lembrar do 011, com o retorno a frio da prospecção, quando o Jean o liga (DEC-183).
CREATE OR REPLACE FUNCTION ml.contatos_para_lembrar()
RETURNS TABLE (contato_id bigint)
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT k.id FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE k.ativo AND k.estado = 'contatado' AND mi.estado = 'em_andamento'
    -- A prospecção só com o retorno a frio que o Jean ligou na missão (DEC-183).
    AND (mi.papel = 'orcamento' OR (mi.papel = 'prospeccao' AND mi.retorno_a_frio))
    AND (mi.prazo_decisao IS NULL OR mi.prazo_decisao >= (now() AT TIME ZONE 'America/Sao_Paulo')::date)
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = k.id AND e.direcao = 'entrada')
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
    AND (SELECT count(*) FROM ml.mensagens s WHERE s.contato_id = k.id AND s.estado = 'enviada') = 1
    -- No orçamento, entre 2 e 3 dias depois; na prospecção, de 3 a 5 dias úteis depois da abertura (DEC-183). O 23, uma
    -- vez por dia, pergunta à IA uma vez só; se ela não quis lembrar, fica assim.
    AND CASE WHEN mi.papel = 'orcamento' THEN
          (SELECT max(s.enviada_em) FROM ml.mensagens s WHERE s.contato_id = k.id AND s.estado = 'enviada')
          BETWEEN now() - interval '3 days' AND now() - interval '2 days'
        ELSE
          (SELECT ml.somar_dias_uteis(max(s.enviada_em), 3) <= now() AND ml.somar_dias_uteis(max(s.enviada_em), 5) > now()
           FROM ml.mensagens s WHERE s.contato_id = k.id AND s.estado = 'enviada')
          AND NOT EXISTS (SELECT 1 FROM ml.mensagens d WHERE d.contato_id = k.id AND d.direcao = 'saida' AND d.lote_id IS NULL
                            AND d.estado = 'descartada' AND d.motivo = 'lembrete_velho')
        END
  ORDER BY k.id;
$fn$;
COMMENT ON FUNCTION ml.contatos_para_lembrar() IS 'Workflow 23: o orçamento, 2 a 3 dias depois da primeira mensagem sem resposta; a prospecção com o retorno a frio ligado, de 3 a 5 dias úteis depois (DEC-031, DEC-104, DEC-183).';
REVOKE ALL ON FUNCTION ml.contatos_para_lembrar() FROM PUBLIC;

-- A mesma ml.comando_criar_missao do 051, com os retornos e o retorno a frio do briefing (DEC-182, DEC-183).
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
        WHEN COALESCE(c->>'origem', '') <> 'indicacao_jean'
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
  RETURN r || jsonb_build_object('na_fila', n);
END
$fn$;
COMMENT ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) IS 'Workflow 10: a ml.criar_missao com a mensagem do lote na fila; na prospecção, o negócio, o ritmo, o roteiro, as aberturas e quem não pode entrar fora; na secretária, a missão sempre aberta, sem contatos, e o recado do Jean a quem escreveu e a um número novo (DEC-080, DEC-097, DEC-099, DEC-103 a DEC-105, DEC-109, DEC-110, DEC-125, DEC-130); a prospecção de um negócio sem manual é recusada (DEC-164); a busca lembra até onde foi (DEC-167); a abertura não precisa dizer como sair (DEC-177); quem conversou no negócio nos 6 meses e a mesma empresa ficam de fora, e as empresas se ligam pela busca (DEC-181, DEC-188); os retornos e o retorno a frio (DEC-182, DEC-183).';
REVOKE ALL ON FUNCTION ml.comando_criar_missao(jsonb, jsonb, text) FROM PUBLIC;

-- A mesma ml.fila_para_enviar do 048: o retorno não envelhece como a resposta (DEC-182).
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
           ORDER BY (x.tentou_em IS NULL) DESC, x.criada_em, x.id LIMIT GREATEST(p_limite, 1) * 10
           FOR UPDATE OF x SKIP LOCKED LOOP
    EXIT WHEN n >= p_limite;
    -- Uma mensagem a frio por prospecção em cada rodada: o intervalo do ritmo vale entre elas (trava 30).
    CONTINUE WHEN m.contato_id IS NOT NULL AND NOT ml.sai_na_hora(m.id)
      AND (SELECT kk.missao_id FROM ml.contatos kk WHERE kk.id = m.contato_id) = ANY (v_frio);
    r := ml.liberar_envio(m.id);
    IF NOT (r->>'liberar')::boolean THEN
      UPDATE ml.mensagens SET tentou_em = now() WHERE id = m.id AND estado = 'na_fila';
      CONTINUE;
    END IF;
    SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
    n := n + 1;
    IF NOT ml.sai_na_hora(m.id) AND (SELECT papel FROM ml.missoes WHERE id = k.missao_id) = 'prospeccao' THEN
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
COMMENT ON FUNCTION ml.fila_para_enviar(integer, text[]) IS 'Workflow 22: o que sai agora, com as conferências; a resposta velha (mais de 24 horas, ou escrita antes de a missão ser retomada de uma pausa) volta ao 21 uma vez por contato, ou só sai da fila se já há uma nova, e o lembrete espera a janela até 7 dias (DEC-145, DEC-176); a resposta da IA espera o tempo de pessoa (sai_depois_de, DEC-173). O retorno velho só sai da fila (DEC-182).';
REVOKE ALL ON FUNCTION ml.fila_para_enviar(integer, text[]) FROM PUBLIC;

-- As relações que já existiam (as da carga do 051): as com conversa nos últimos 14 dias entram no acompanhamento agora,
-- com a cadência contada da última conversa; as mais antigas ficam como estão até a pessoa escrever ou o Jean contar, e
-- a limpeza dos 6 meses as fecha (DEC-181). Assim ninguém recebe um retorno meses depois de ter parado de falar.
SELECT ml.ajustar_acompanhamento(r.id) FROM ml.relacoes r
WHERE NOT r.aberta AND r.fim IS NULL AND COALESCE(r.ultima_conversa_em, r.criada_em) >= now() - interval '14 days';
