-- 302_pos_venda_da_rxsync.sql — O pós-venda da RXSync pronto e desligado: a cobrança fala a língua do texto que o Jean aprova, e a
-- retenção é uma pergunta só (DEC-555; travas 84 e 85; seção 3.7 de docs/fluxo/negocios.md).
-- Quem usa: o 93 (a ml.api_trabalhar_eventos), o 61 (a ml.retomadas_a_fazer) e o 22 (a ml.reservar_envio).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: não.
-- NADA LIGA AQUI: o rxsync.cobranca e o rxsync.retencao continuam desligados, e com eles assim só ficam o id e o tipo do evento.
-- O que é:
--   1. A cobrança: o texto do conhecimento com {{primeiro_nome}}, {{vencimento}} e {{link_pagamento}}, só com "- aprovado: sim"; o
--      link só da fatura do Asaas; uma mensagem por cobrança, no dia útil seguinte ao do e-mail de atraso da RXSync e antes do dia
--      em que ela pode suspender; só com a RXSync dizendo agora que o atraso continua.
--   2. A retenção: uma pergunta só, uma vez em 30 dias; nunca a quem apagou a conta no teste.
--   3. As duas: nada com a conversa segurada, com o Jean (o recado das últimas 24 horas, o "precisa do Jean", a pergunta que
--      espera por ele) ou se a clínica escreveu depois; conferido antes de escrever e na hora de sair.
-- Funções recriadas a partir da última versão: detalhe_do_caso (280), api_evento_do_cliente (281), prazo_do_caso (282),
-- retomadas_a_fazer (293) e reservar_envio (294); a texto_da_cobranca (081) ganha o nome da pessoa.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.retomadas DROP CONSTRAINT IF EXISTS retomadas_motivo_check;
ALTER TABLE ml.retomadas ADD CONSTRAINT retomadas_motivo_check CHECK (motivo IN (
  'concluiu', 'respondeu', 'saiu', 'reuniao', 'prazo', 'tres_contatos', 'desligada', 'resolvido', 'sem_texto', 'sem_interesse', 'com_o_jean'));

-- ---------- 1. A cobrança ----------
CREATE OR REPLACE FUNCTION ml.link_de_pagamento_oficial(p_marca text, p_link text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A fatura do Asaas de produção, que é por onde a RXSync cobra; a do ambiente de testes (sandbox) não é cobrança de verdade.
  SELECT COALESCE(p_marca = 'rxsync' AND length(p_link) <= 200 AND p_link ~ '^https://(www\.)?asaas\.com/i/[A-Za-z0-9_-]{4,80}$', false);
$fn$;
COMMENT ON FUNCTION ml.link_de_pagamento_oficial(text, text) IS 'Se o link é o de uma cobrança de verdade da marca: a fatura do Asaas (DEC-555, trava 85).';
REVOKE ALL ON FUNCTION ml.link_de_pagamento_oficial(text, text) FROM PUBLIC;

DROP FUNCTION IF EXISTS ml.texto_da_cobranca(text, jsonb);
CREATE OR REPLACE FUNCTION ml.texto_da_cobranca(p_marca text, p_detalhe jsonb, p_nome text)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.conhecimento; v_secao text; v_txt text; v_nome text := ml.nome_no_texto_fixo(p_nome, NULL);
BEGIN
  IF NOT ml.link_de_pagamento_oficial(p_marca, p_detalhe->>'link_pagamento') OR COALESCE(p_detalhe->>'vencimento', '') !~ '^\d{4}-\d{2}-\d{2}$' THEN RETURN NULL; END IF;
  SELECT * INTO c FROM ml.conhecimento x WHERE x.marca = p_marca AND x.atual;
  IF NOT FOUND THEN RETURN NULL; END IF;
  v_secao := split_part(split_part(E'\n' || c.arquivo, E'\n## Os modelos de mensagem', 2), E'\n## ', 1);
  v_secao := split_part(split_part(v_secao, E'\n### cobranca-atrasada\n', 2), E'\n### ', 1);
  -- Só o de alto risco (muda por PR travado) e com o "sim" do Jean na linha dele.
  IF E'\n' || v_secao !~ '\n- risco: alto\s*(\n|$)' OR E'\n' || v_secao !~ '\n- aprovado: sim\M' THEN RETURN NULL; END IF;
  v_txt := btrim(substring(E'\n' || v_secao from '\n- texto: ([^\n]+)'));
  IF v_txt IS NULL OR strpos(v_txt, '{{link_pagamento}}') = 0 THEN RETURN NULL; END IF;
  -- Na dúvida sobre o nome, sem ele ("Oi, {{primeiro_nome}}." vira "Oi.").
  v_txt := CASE WHEN COALESCE(v_nome, '') = '' THEN regexp_replace(v_txt, ',? ?\{\{primeiro_nome\}\}', '', 'g') ELSE replace(v_txt, '{{primeiro_nome}}', v_nome) END;
  v_txt := replace(v_txt, '{{vencimento}}', to_char((p_detalhe->>'vencimento')::date, 'DD/MM'));
  v_txt := replace(v_txt, '{{link_pagamento}}', p_detalhe->>'link_pagamento');
  -- Nenhum outro marcador fica no texto.
  IF v_txt ~ '[{}]' THEN RETURN NULL; END IF;
  RETURN left(v_txt, 1000);
END
$fn$;
COMMENT ON FUNCTION ml.texto_da_cobranca(text, jsonb, text) IS 'A cobrança atrasada: só o texto do modelo de alto risco do conhecimento da marca com "- aprovado: sim", com o primeiro nome, o vencimento (dia/mês) e o link da fatura do Asaas, vindos do evento; senão, nulo, e nada sai (trava 85, DEC-555).';
REVOKE ALL ON FUNCTION ml.texto_da_cobranca(text, jsonb, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.dia_util_da_cobranca(p_dia date)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(extract(isodow FROM p_dia) < 6 AND NOT ml.feriado_nacional(p_dia) AND NOT ml.dia_sem_iniciativa(p_dia), false);
$fn$;
COMMENT ON FUNCTION ml.dia_util_da_cobranca(date) IS 'Se a cobrança pode sair no dia: de segunda a sexta, fora o feriado nacional e os dias sem iniciativa (DEC-555, trava 85).';
REVOKE ALL ON FUNCTION ml.dia_util_da_cobranca(date) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.dia_da_cobranca(p_evento_em timestamptz)
RETURNS timestamptz
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_dia date := (p_evento_em AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  IF v_dia IS NULL THEN RETURN NULL; END IF;
  FOR i IN 1..15 LOOP
    v_dia := v_dia + 1;
    EXIT WHEN ml.dia_util_da_cobranca(v_dia);
  END LOOP;
  RETURN (v_dia + time '08:00') AT TIME ZONE 'America/Sao_Paulo';
END
$fn$;
COMMENT ON FUNCTION ml.dia_da_cobranca(timestamptz) IS 'O dia da mensagem da cobrança: o dia útil seguinte ao do evento, que é o do e-mail de atraso da RXSync, para a clínica não receber os dois no mesmo dia (DEC-555).';
REVOKE ALL ON FUNCTION ml.dia_da_cobranca(timestamptz) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.prazo_do_caso(p_gatilho text)
RETURNS interval
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_gatilho = 'ficha.concluida' THEN interval '2 days'
              -- O chat do site: 1 dia (DEC-284). Depois disso, a resposta não sai: o Jean já tem a dúvida pelo lead novo.
              WHEN p_gatilho = 'chat.iniciado' THEN interval '1 day'
              -- O retorno aprovado (DEC-533): 10 dias, contados do texto de antes, para caber o fim de semana e o que espera o Jean.
              WHEN p_gatilho = 'texto.retorno' THEN interval '10 days'
              WHEN NOT ml.caso_de_cliente(p_gatilho) OR p_gatilho IN ('onboarding.parado', 'teste.abertura') THEN interval '5 days'
              WHEN p_gatilho = 'whatsapp.caiu' THEN interval '1 day'
              WHEN p_gatilho = 'cliente.golive' THEN interval '31 days'
              -- A cobrança (DEC-555): até o fim do 4º dia depois do e-mail de atraso; no 5º, a RXSync pode suspender.
              WHEN p_gatilho = 'cobranca.atrasada' THEN interval '4 days 12 hours'
              ELSE interval '2 days' END;
$fn$;

CREATE OR REPLACE FUNCTION ml.detalhe_do_caso(p_tipo text, p_dados jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE d jsonb := CASE WHEN jsonb_typeof(p_dados) = 'object' THEN p_dados ELSE '{}'::jsonb END; v jsonb := '{}'::jsonb;
  v_n text; v_x text;
BEGIN
  -- Os dias (parado, sem uso, de atraso): um número inteiro pequeno.
  FOREACH v_n IN ARRAY ARRAY['dias_parado', 'dias_sem_uso', 'dias'] LOOP
    IF (d->>v_n) ~ '^[0-9]{1,3}$' THEN v := v || jsonb_build_object(v_n, (d->>v_n)::integer); END IF;
  END LOOP;
  -- A etapa e o plano: o texto do cadastro do RXSync, sem acento e em minúsculas, só se estiver na lista fixa.
  v_x := lower(translate(btrim(COALESCE(d->>'etapa', '')), 'ãâáàçéêíóôõúÃÂÁÀÇÉÊÍÓÔÕÚ ', 'aaaaceeiooouaaaaceeiooou_'));
  IF v_x IN ('em_teste', 'aguardando_dados', 'em_implantacao', 'pago', 'conectar_whatsapp') THEN v := v || jsonb_build_object('etapa', v_x); END IF;
  v_x := lower(translate(btrim(COALESCE(d->>'plano', '')), 'ãâáàçéêíóôõúÃÂÁÀÇÉÊÍÓÔÕÚ ', 'aaaaceeiooouaaaaceeiooou_'));
  IF v_x IN ('essencial', 'gestao', 'enterprise') THEN v := v || jsonb_build_object('plano', v_x); END IF;
  -- O motivo escolhido numa lista: palavras curtas, sem número nem pontuação.
  IF (d->>'motivo_escolhido') ~ '^[a-z_]{1,40}$' THEN v := v || jsonb_build_object('motivo_escolhido', d->>'motivo_escolhido'); END IF;
  -- As datas: só a data, no formato do envelope.
  FOREACH v_n IN ARRAY ARRAY['termina_em', 'golive_em', 'caiu_em', 'conectado_em', 'pago_em'] LOOP
    IF (d->>v_n) ~ '^\d{4}-\d{2}-\d{2}' THEN
      BEGIN
        v := v || jsonb_build_object(v_n, ((d->>v_n)::timestamptz)::text);
      EXCEPTION WHEN others THEN NULL;
      END;
    END IF;
  END LOOP;
  -- O link de pagamento, só na cobrança: https, sem espaço, curto (o endereço é conferido com o conhecimento no envio).
  IF p_tipo = 'cobranca.atrasada' AND (d->>'link_pagamento') ~ '^https://[A-Za-z0-9.-]+\.[a-z]{2,}(/[A-Za-z0-9/_.~%-]*)?$'
     AND length(d->>'link_pagamento') <= 200 THEN
    v := v || jsonb_build_object('link_pagamento', d->>'link_pagamento');
  END IF;
  -- O vencimento da cobrança (DEC-555): o dia, sem a hora.
  IF p_tipo = 'cobranca.atrasada' AND (d->>'vencimento') ~ '^\d{4}-\d{2}-\d{2}$' THEN
    BEGIN
      v := v || jsonb_build_object('vencimento', to_char((d->>'vencimento')::date, 'YYYY-MM-DD'));
    EXCEPTION WHEN others THEN NULL;
    END;
  END IF;
  RETURN v;
END
$fn$;

-- ---------- 2. O que decide se o pós-venda sai ----------
CREATE OR REPLACE FUNCTION ml.pos_venda_decide(p_retomada bigint)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; k ml.contatos; s ml.situacoes_rxsync; v_ids bigint[];
BEGIN
  SELECT * INTO r FROM ml.retomadas WHERE id = p_retomada;
  IF NOT FOUND OR r.gatilho NOT IN ('cliente.cancelamento', 'cliente.parou', 'cobranca.atrasada') THEN RETURN 'vai'; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = r.contato_id;
  -- A mesma pessoa em qualquer contato dela na marca.
  SELECT array_agg(x.id) INTO v_ids FROM ml.contatos x WHERE x.id = k.id OR (x.numero_hmac = k.numero_hmac AND x.marca IS NOT DISTINCT FROM k.marca);
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac) OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
     OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.estado = 'saiu')
     OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL OR ml.so_responder_na_marca(k.id) THEN RETURN 'saiu'; END IF;
  IF EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = ANY (v_ids) AND m.direcao = 'entrada' AND m.criada_em >= r.evento_em) THEN RETURN 'respondeu'; END IF;
  -- A conversa está com o Jean: segurada, esperando por ele, ou com um recado dele das últimas 24 horas (também o que ele escreveu
  -- do aparelho e o que ainda está saindo).
  IF EXISTS (SELECT 1 FROM ml.contatos x WHERE x.id = ANY (v_ids) AND (x.segurada_em IS NOT NULL OR x.estado IN ('precisa_do_jean', 'quer_fechar')))
     OR EXISTS (SELECT 1 FROM ml.escaladas e WHERE e.contato_id = ANY (v_ids) AND e.estado = 'esperando')
     OR EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.lotes l ON l.id = m.lote_id
                WHERE m.contato_id = ANY (v_ids) AND m.direcao = 'saida' AND l.tipo = 'recado' AND NOT l.recusado
                  AND (m.estado = 'na_fila' OR (m.estado = 'enviada' AND m.enviada_em > now() - interval '24 hours'))) THEN RETURN 'com_o_jean'; END IF;
  SELECT * INTO s FROM ml.situacoes_rxsync x WHERE x.contato_id = k.id AND ml.touch_point_ligado('rxsync.estado') AND ml.situacao_vale(x.contato_id, x.consultada_em);
  IF r.gatilho = 'cobranca.atrasada' THEN
    -- No 5º dia depois do e-mail, a RXSync já pode ter suspendido: o texto não vale mais.
    IF (now() AT TIME ZONE 'America/Sao_Paulo')::date >= (r.evento_em AT TIME ZONE 'America/Sao_Paulo')::date + 5 THEN RETURN 'nao_cabe'; END IF;
    -- Só em dia útil, também quando a confirmação da RXSync atrasa ou a mensagem ficou na fila: no sábado e no feriado, espera.
    IF NOT ml.dia_util_da_cobranca((now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN RETURN 'espera'; END IF;
    -- Só com a RXSync dizendo agora, daquela clínica, que o atraso continua: sem o rxsync.estado ou sem a resposta, espera.
    IF s.contato_id IS NULL OR s.em_dia IS NULL OR ml.codigo_na_rxsync(k.id) IS DISTINCT FROM r.detalhe->>'ref' THEN RETURN 'espera'; END IF;
    IF s.em_dia THEN RETURN 'pagou'; END IF;
    IF s.situacao IN ('suspensa', 'cancelou', 'encerrada', 'teste_vencido') THEN RETURN 'nao_cabe'; END IF;
    RETURN 'vai';
  END IF;
  -- A retenção: uma pergunta só em 30 dias, do cancelamento ou da parada.
  IF EXISTS (SELECT 1 FROM ml.retomadas q WHERE q.contato_id = ANY (v_ids) AND q.id <> r.id AND q.gatilho IN ('cliente.cancelamento', 'cliente.parou')
               AND q.passo > 0 AND q.ultima_vez_em > now() - interval '30 days') THEN RETURN 'ja_perguntou'; END IF;
  -- Quem desistiu de cancelar.
  IF r.gatilho = 'cliente.cancelamento' AND s.situacao IS NOT NULL AND s.situacao NOT IN ('cancelou', 'encerrada') THEN RETURN 'nao_cabe'; END IF;
  RETURN 'vai';
END
$fn$;
COMMENT ON FUNCTION ml.pos_venda_decide(bigint) IS 'Se o caso do pós-venda (o cancelamento, a parada, a cobrança) pode sair agora: vai, espera (a cobrança fora do dia útil ou sem a confirmação da RXSync) ou por que não sai (saiu, respondeu, com_o_jean, pagou, nao_cabe, ja_perguntou); os outros casos, sempre vai (DEC-555, trava 85).';
REVOKE ALL ON FUNCTION ml.pos_venda_decide(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.pergunta_da_retencao(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Uma pergunta só, e nenhuma oferta nem pedido para ficar.
  SELECT COALESCE(length(p_texto) - length(replace(p_texto, '?', '')) = 1
    AND ml.simplificar(p_texto) !~ '(descont|gratis|gratuit|cortesia|bonus|promoc|oferta|oferec|condicao|condicoes|negoci|abat|isen[ct]|de graca|mais (um|1) mes|mes(es)? a mais|pausar|congelar|antes de cancelar|reconsider|repens|pensar melhor|mudar de ideia|fique com|ficar com a gente|continu(e|ar) com|desist)', false);
$fn$;
COMMENT ON FUNCTION ml.pergunta_da_retencao(text) IS 'Se o texto da retenção é uma pergunta só, sem oferta nem pedido para ficar (DEC-555, trava 85).';
REVOKE ALL ON FUNCTION ml.pergunta_da_retencao(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.pos_venda_ainda_vale(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; r ml.retomadas; v_raiz bigint; v text; v_texto text;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  -- Só a cobrança e a retenção que ainda não começaram a sair; o que o Jean soltou, sai como ele mandou.
  IF NOT FOUND OR COALESCE(m.iniciativa, '') NOT IN ('retomada', 'cobranca') OR m.contato_id IS NULL OR m.liberada_pelo_jean OR ml.continua_parte(p_mensagem) THEN RETURN true; END IF;
  v_raiz := COALESCE(m.parte_de, m.id);
  -- Primeiro a mensagem, e só depois a vez, como a ml.texto_fixo_ainda_vale.
  PERFORM 1 FROM ml.mensagens WHERE id = v_raiz OR parte_de = v_raiz ORDER BY id FOR UPDATE;
  IF NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE id = v_raiz AND estado = 'na_fila' AND tentou_em IS DISTINCT FROM 'infinity'::timestamptz) THEN RETURN true; END IF;
  SELECT * INTO r FROM ml.retomadas x WHERE x.contato_id = m.contato_id AND x.passo > 0 AND x.ultima_vez_em <= m.criada_em
    AND (m.iniciativa <> 'cobranca' OR x.gatilho = 'cobranca.atrasada')
  ORDER BY x.ultima_vez_em DESC, x.id DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND OR r.gatilho NOT IN ('cliente.cancelamento', 'cliente.parou', 'cobranca.atrasada') THEN RETURN true; END IF;
  v := ml.pos_venda_decide(r.id);
  IF v = 'vai' AND r.gatilho <> 'cobranca.atrasada' THEN
    SELECT string_agg(x.texto, ' ' ORDER BY x.id) INTO v_texto FROM ml.mensagens x WHERE x.id = v_raiz OR x.parte_de = v_raiz;
    IF NOT ml.pergunta_da_retencao(v_texto) THEN v := 'fora_da_regra'; END IF;
  END IF;
  IF v = 'vai' THEN RETURN true; END IF;
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'pos_venda_' || v WHERE (id = v_raiz OR parte_de = v_raiz) AND estado = 'na_fila';
  -- Não saiu, então a vez não se gasta: o 61 confere de novo, espera ou encerra pela regra. O texto fora da regra é escrito de novo
  -- uma vez só.
  IF v <> 'fora_da_regra' OR NOT r.detalhe ? 'refeita' THEN
    BEGIN
      UPDATE ml.retomadas SET passo = 0, estado = 'ativa', motivo = NULL, acabou_em = NULL, proximo_em = now(),
        detalhe = detalhe || CASE WHEN v = 'fora_da_regra' THEN '{"refeita": true}' ELSE '{}' END::jsonb WHERE id = r.id;
    EXCEPTION WHEN unique_violation THEN NULL;  -- Outro caso igual da clínica já abriu: vale o novo.
    END;
  END IF;
  RETURN false;
END
$fn$;
COMMENT ON FUNCTION ml.pos_venda_ainda_vale(bigint) IS 'Na hora de sair da fila, confere de novo a cobrança e a retenção (a ml.pos_venda_decide) e o texto da pergunta; o que não vale mais sai da fila, e a vez volta ao 61 (DEC-555, trava 85).';
REVOKE ALL ON FUNCTION ml.pos_venda_ainda_vale(bigint) FROM PUBLIC;

-- ---------- 3. O evento, a rodada e a hora de sair ----------
CREATE OR REPLACE FUNCTION ml.api_evento_do_cliente(e ml.api_eventos)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; v_missao bigint; v_tel text; v_num text; v_nome text; v_em timestamptz; v_comeca timestamptz;
  v_tipo text := e.tipo; v_det jsonb; v_id bigint; n integer; v_outro boolean := false;
BEGIN
  IF e.marca <> 'rxsync' THEN RETURN 'sem_trabalho_construido'; END IF;
  IF v_tipo = 'whatsapp.voltou' THEN
    WITH x AS (UPDATE ml.retomadas r SET estado = 'parada', motivo = 'resolvido', acabou_em = now()
               FROM ml.contatos c
               WHERE r.contato_id = c.id AND r.gatilho = 'whatsapp.caiu' AND r.estado IN ('esperando', 'ativa') AND c.marca = e.marca
                 AND ((e.ref_externa IS NOT NULL AND c.ref_externa = e.ref_externa) OR (e.telefone_hmac IS NOT NULL AND c.numero_hmac = e.telefone_hmac))
               RETURNING 1)
    SELECT count(*) INTO n FROM x;
    RETURN CASE WHEN n > 0 THEN 'caso_resolvido' ELSE 'sem_caso' END;
  END IF;
  -- O primeiro pagamento: a ml.anotar_a_clinica já parou o texto do fim do teste; nada mais sai (DEC-531).
  IF v_tipo = 'cliente.pagou' THEN RETURN 'registrado'; END IF;
  IF NOT ml.caso_de_cliente(v_tipo) THEN RETURN 'sem_trabalho_construido'; END IF;
  IF NOT ml.retomada_ligada(e.marca, v_tipo) THEN RETURN 'caso_desligado'; END IF;
  -- Quem apaga a conta no teste grátis não recebe pergunta nenhuma (DEC-555); a ml.anotar_a_clinica já parou os textos do teste.
  IF v_tipo = 'cliente.cancelamento' AND e.corpo->'dados'->'em_teste' = 'true'::jsonb THEN RETURN 'em_teste'; END IF;
  -- Só o WhatsApp que o dono deu para falar com a RXSync; nunca o número que a assistente da clínica atende (trava 84).
  -- O RXSync manda o aviso da clínica com o canal "cliente" e só com o WhatsApp do responsável pela conta (o
  -- rx_maria_telefone_dono do sql/135 de lá devolve nulo se for o da assistente), sem o "contato": esse canal vale como o
  -- dono (DEC-297). O "contato" que vier com outro valor continua fechando a porta.
  IF COALESCE(e.corpo->'dados'->>'contato', CASE WHEN e.corpo->'origem'->>'canal' = 'cliente' THEN 'dono' END)
     IS DISTINCT FROM 'dono' THEN RETURN 'sem_dono'; END IF;
  v_tel := e.corpo->'pessoa'->>'telefone';
  -- Sem telefone, só existe o número da assistente da clínica: nunca se escreve nele. O texto do fim do teste só vai à pessoa
  -- que já conversa com ela por outro número (DEC-531, trava 163).
  IF COALESCE(v_tel, '') = '' AND v_tipo = 'teste.acabando' AND ml.touch_point_ligado('rxsync.textos_fixos') THEN
    SELECT x.numero, x.numero_hmac INTO v_tel, e.telefone_hmac FROM ml.contatos x WHERE x.id = ml.outro_numero_da_pessoa(e.ref_externa);
    IF v_tel IS NULL THEN RETURN 'so_numero_da_assistente'; END IF;
    v_outro := true;
  END IF;
  -- O teste de abertura (DEC-532) de quem conectou o único número da conta: só pelo outro número em que a pessoa já conversa.
  IF COALESCE(v_tel, '') = '' AND v_tipo = 'cliente.golive' AND ml.touch_point_ligado('rxsync.teste_abertura') THEN
    IF ml.outro_numero_da_pessoa(e.ref_externa) IS NULL THEN RETURN 'so_numero_da_assistente'; END IF;
    -- Quem chegou pela prospecção agora é cliente: sem o papel 2, a RXSync nunca seria perguntada, e o texto esperaria à toa.
    INSERT INTO ml.passagens_de_papel (contato_id, marca, de, para)
    SELECT x.id, e.marca, 4, 2 FROM ml.contatos x WHERE x.id = ml.outro_numero_da_pessoa(e.ref_externa) AND x.papel_negocio = 4;
    UPDATE ml.contatos SET papel_negocio = 2 WHERE id = ml.outro_numero_da_pessoa(e.ref_externa) AND papel_negocio IS DISTINCT FROM 2;
    RETURN ml.abrir_teste_de_abertura(ml.outro_numero_da_pessoa(e.ref_externa), e);
  END IF;
  IF e.telefone_hmac IS NULL OR COALESCE(v_tel, '') = '' THEN RETURN 'sem_telefone'; END IF;
  -- O "pare" vale para todas as marcas, para sempre (trava 1), e a lista do Jean também.
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = e.telefone_hmac)
     OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = e.telefone_hmac AND x.estado = 'saiu') THEN RETURN 'saiu'; END IF;
  IF EXISTS (SELECT 1 FROM ml.nao_responder n2 WHERE n2.numero_hmac = e.telefone_hmac) THEN RETURN 'nao_responder'; END IF;
  v_num := ml.normalizar_numero(v_tel);
  IF v_num IS NULL THEN RETURN 'sem_telefone'; END IF;
  BEGIN
    v_em := LEAST((e.corpo->>'ocorrido_em')::timestamptz, now());
  EXCEPTION WHEN others THEN
    v_em := e.recebido_em;
  END;
  v_em := COALESCE(v_em, e.recebido_em);
  v_det := ml.detalhe_do_caso(v_tipo, e.corpo->'dados');
  -- O go-live conta do dia do go-live; os outros, do evento. O evento velho não abre nada.
  IF v_tipo = 'cliente.golive' THEN
    v_em := LEAST(COALESCE((v_det->>'golive_em')::timestamptz, v_em), now());
    IF v_em < now() - interval '25 days' THEN RETURN 'evento_velho'; END IF;
  ELSIF v_em < now() - interval '2 days' THEN RETURN 'evento_velho';
  END IF;
  IF v_tipo = 'cobranca.atrasada' THEN
    IF NOT ml.link_de_pagamento_oficial(e.marca, v_det->>'link_pagamento') THEN RETURN 'sem_link'; END IF;
    IF NOT v_det ? 'vencimento' THEN RETURN 'sem_vencimento'; END IF;
    -- Uma mensagem por cobrança (DEC-555): a cobrança é o link dela.
    IF EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos x ON x.id = r.contato_id
               WHERE r.marca = e.marca AND r.gatilho = v_tipo AND r.passo > 0 AND r.detalhe->>'link_pagamento' = v_det->>'link_pagamento') THEN
      RETURN 'cobranca_ja_avisada';
    END IF;
    -- De que clínica é: a situação perguntada à RXSync tem de ser a dela, e não a de outra do mesmo dono.
    v_det := v_det || jsonb_build_object('ref', e.ref_externa);
  END IF;
  -- A mesma clínica é a mesma pessoa na marca (trava 73): o contato numa missão em andamento, o ativo primeiro.
  SELECT x.* INTO k FROM ml.contatos x JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE x.marca = e.marca AND x.numero_hmac = e.telefone_hmac AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
    AND mi.estado = 'em_andamento'
  ORDER BY x.ativo DESC, x.id DESC LIMIT 1 FOR UPDATE;
  IF FOUND THEN
    -- Quem era lead vira cliente: o papel 2 e a origem de cliente (a conversa passa ao manual de clientes).
    UPDATE ml.contatos SET papel_negocio = 2, origem = 'cliente',
      base_legal = 'execução do contrato: a clínica é cliente da RXSync e deu este WhatsApp para falar com a RXSync (DEC-266)',
      -- Pelo outro número da pessoa, o código da clínica fica só na vez: no contato, o próximo aviso sem telefone marcaria
      -- o número dela como o da assistente (DEC-531).
      ref_externa = CASE WHEN v_outro THEN ref_externa ELSE COALESCE(ref_externa, e.ref_externa) END
    WHERE id = k.id;
    IF k.papel_negocio = 4 THEN INSERT INTO ml.passagens_de_papel (contato_id, marca, de, para) VALUES (k.id, e.marca, 4, 2); END IF;
    -- A origem de antes não se perde (DEC-010): fica nas origens do contato, com a base legal de antes.
    IF k.origem IS DISTINCT FROM 'cliente' THEN
      INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, consentimento, base_legal)
      VALUES (k.id, e.marca, e.tipo, 'cliente', false, left('antes de virar cliente: ' || COALESCE(k.origem, '') || '; ' || COALESCE(k.base_legal, ''), 300));
    END IF;
  ELSE
    v_missao := ml.missao_permanente(e.marca);
    v_nome := COALESCE(NULLIF(ml.frase_limpa(e.corpo->'pessoa'->>'nome', 200), ''), 'O dono de uma clínica cliente da RXSync');
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
    VALUES (v_missao, 'pessoa', left(v_nome, 200), v_num, e.telefone_hmac, 'cliente',
            left('A RXSync, pelo evento ' || v_tipo || ' de ' || to_char(e.recebido_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY'), 500),
            'execução do contrato: a clínica é cliente da RXSync e deu este WhatsApp para falar com a RXSync (DEC-266)',
            'a_contatar', NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = e.telefone_hmac AND x.ativo),
            e.ref_externa, e.marca, 2)
    RETURNING * INTO k;
  END IF;
  -- O ritmo de cada caso (seção 7.7): o check-in no 3º dia do go-live; os outros, na hora (sempre na janela).
  -- A cobrança (DEC-555): no dia útil seguinte ao do e-mail de atraso da RXSync, que sai junto com o evento.
  v_comeca := CASE WHEN v_tipo = 'cliente.golive' THEN v_em + interval '3 days'
                   WHEN v_tipo = 'cobranca.atrasada' THEN ml.dia_da_cobranca(v_em) ELSE now() END;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, detalhe)
  VALUES (k.id, k.marca, v_tipo, v_em, v_comeca, v_comeca, v_det)
  ON CONFLICT DO NOTHING
  RETURNING id INTO v_id;
  IF v_tipo = 'cliente.golive' THEN PERFORM ml.abrir_teste_de_abertura(k.id, e); END IF;
  RETURN CASE WHEN v_id IS NULL THEN 'caso_ja_aberto' ELSE 'caso_aberto' END;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.retomadas_a_fazer(p_limite integer)
RETURNS TABLE(retomada_id bigint, acao text, contato_id bigint, missao_id bigint, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; x record; v_txt text; v_fila bigint; v_porque text;
BEGIN
  -- A situação da clínica antes de cada vez (DEC-530, trava 162): pergunta, e para o caso que ela desmente.
  PERFORM ml.pedir_situacoes();
  PERFORM ml.parar_pela_situacao();
  PERFORM ml.preparar_os_checkins();
  -- O que para: quem saiu (o "pare" vale para todas as marcas, trava 1), foi esquecido, respondeu depois do evento (menos
  -- o check-in, que continua até o 30º dia), tem reunião (a retomada), passou do prazo, ou o touch point desligou.
  -- A clínica que quer cancelar ou parou de usar e respondeu: o Jean é avisado (a conversa fica na "Ler conversa").
  FOR x IN
    WITH u AS (
  UPDATE ml.retomadas r SET estado = CASE WHEN s.motivo IN ('prazo', 'tres_contatos') THEN 'fim' ELSE 'parada' END, motivo = s.motivo, acabou_em = now()
  FROM (SELECT r2.id, CASE
          WHEN k.id IS NULL OR k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
            OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
            OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN 'saiu'
          WHEN r2.gatilho <> 'cliente.golive'
            AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= r2.evento_em) THEN 'respondeu'
          WHEN NOT ml.caso_de_cliente(r2.gatilho)
            AND EXISTS (SELECT 1 FROM ml.reservas v WHERE v.contato_id = k.id AND (v.estado = 'confirmada' OR (v.estado = 'esperando' AND v.vence_em > now()))) THEN 'reuniao'
          -- O check-in do 30º dia espera o primeiro horário útil (DEC-545); os outros, o prazo de sempre.
          WHEN now() > ml.prazo_sem_os_dias_parados(r2.evento_em, ml.prazo_do_caso(r2.gatilho))
            AND NOT (r2.gatilho = 'cliente.golive' AND r2.passo = 1 AND now() <= COALESCE(ml.prazo_do_checkin(r2.id), '-infinity')) THEN 'prazo'
          -- A vez que já escreveu o que pode (o <marca>.retomada desligado depois da 1ª) acaba aqui (DEC-276).
          WHEN r2.passo >= ml.vezes_do_caso(r2.marca, r2.gatilho) THEN 'tres_contatos'
          WHEN NOT ml.retomada_ligada(r2.marca, r2.gatilho) THEN 'desligada'
        END AS motivo
        FROM ml.retomadas r2 LEFT JOIN ml.contatos k ON k.id = r2.contato_id
        WHERE r2.estado IN ('esperando', 'ativa')) s
  WHERE r.id = s.id AND s.motivo IS NOT NULL
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.motivo
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id
    WHERE (u.motivo = 'respondeu' AND u.gatilho IN ('cliente.cancelamento', 'cliente.parou'))
       -- A cobrança que não saiu, porque a clínica escreveu antes ou a RXSync não confirmou o atraso (DEC-555).
       OR (u.motivo IN ('respondeu', 'prazo') AND u.gatilho = 'cobranca.atrasada') ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, NULL, CASE WHEN x.gatilho = 'cobranca.atrasada' THEN false END)
                || CASE WHEN x.motivo = 'respondeu' THEN '{"respondeu": true, "porque": "respondeu"}' ELSE '{"porque": "sem_confirmar"}' END::jsonb)::text;
    RETURN NEXT;
  END LOOP;
  DELETE FROM ml.retomadas WHERE acabou_em < now() - interval '6 months';
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN; END IF;
  -- O contato da missão permanente que esperava a outra conversa do número acabar volta a ficar ativo quando o número
  -- fica livre (DEC-031): a outra conversa da permanente fica inativa depois de 7 dias sem mensagem (ml.limpar_permanente).
  UPDATE ml.contatos k SET ativo = true
  FROM ml.retomadas r, ml.missoes mi
  WHERE r.contato_id = k.id AND r.estado IN ('esperando', 'ativa') AND mi.id = k.missao_id AND mi.permanente AND NOT k.ativo
    AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id);
  -- O começo: o aviso ao Jean, na hora (fora da janela também; o contato espera a janela), nos casos que avisam. A vez
  -- que já foi no aviso do lead novo da mesma pessoa e marca (ou vai, com o lead ainda na fila) não avisa de novo: o
  -- Jean recebe um aviso por pessoa (DEC-285). A avisada_em fica marcada nos dois casos.
  FOR x IN
    WITH c AS (
      SELECT r.id FROM ml.retomadas r
      WHERE r.estado = 'esperando' AND r.comeca_em <= now() AND ml.retomada_ligada(r.marca, r.gatilho)
      ORDER BY r.id FOR UPDATE SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET estado = 'ativa',
        avisada_em = CASE WHEN r.gatilho IN ('onboarding.parado', 'teste.acabando', 'whatsapp.caiu', 'cliente.golive', 'cobranca.atrasada',
                                             'ficha.concluida', 'chat.iniciado')
                          THEN NULL ELSE now() END
      FROM c WHERE r.id = c.id
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.avisada_em
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero, k.ativo AS k_ativo
    FROM u JOIN ml.contatos k ON k.id = u.contato_id WHERE u.avisada_em IS NOT NULL AND NOT ml.vez_no_aviso_do_lead(u.id) ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    -- Quantas vezes ela vai escrever (1 só com a entrada; 3 com a retomada), para o aviso dizer o certo (DEC-276).
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, NOT x.k_ativo, NULL)
                || jsonb_build_object('vezes', ml.vezes_do_caso(x.marca, x.gatilho)))::text;
    -- O cancelamento e a parada a quem ela não vai escrever (DEC-555): o aviso diz por quê, e o caso acaba logo abaixo.
    v_porque := ml.pos_venda_decide(x.id);
    IF v_porque IN ('com_o_jean', 'ja_perguntou') THEN detalhe := (detalhe::jsonb || jsonb_build_object('porque', v_porque))::text; END IF;
    RETURN NEXT;
  END LOOP;
  -- O pós-venda que não deve sair (DEC-555, trava 85): a conversa está com o Jean, já houve a pergunta, a clínica pagou ou a
  -- situação mudou. O caso acaba; na cobrança, o Jean sabe que ela não saiu.
  FOR x IN
    WITH d AS MATERIALIZED (
      SELECT r.id, ml.pos_venda_decide(r.id) AS v FROM ml.retomadas r
      WHERE r.estado = 'ativa' AND r.passo = 0 AND r.proximo_em <= now() AND r.gatilho IN ('cliente.cancelamento', 'cliente.parou', 'cobranca.atrasada')
      ORDER BY r.id FOR UPDATE OF r SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET estado = 'parada', acabou_em = now(),
        motivo = CASE WHEN d.v IN ('respondeu', 'saiu', 'com_o_jean') THEN d.v ELSE 'resolvido' END
      FROM d WHERE r.id = d.id AND d.v NOT IN ('vai', 'espera')
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, d.v
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id
    WHERE u.gatilho = 'cobranca.atrasada' AND u.v IN ('com_o_jean', 'respondeu', 'nao_cabe') ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, false) || jsonb_build_object('porque', x.v))::text;
    RETURN NEXT;
  END LOOP;
  -- Nos dias sem iniciativa (DEC-521), só a mensagem à clínica espera: o Jean sabe no dia, uma vez por caso, do WhatsApp
  -- que caiu e não voltou em 1 hora e da mensalidade em aberto. O 97 já tem de ter dito que o caso continua (DEC-439).
  IF ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
    FOR x IN
      WITH u AS (
        UPDATE ml.retomadas r SET detalhe = r.detalhe || '{"avisado_no_dia_parado": true}'
        FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
        WHERE k.id = r.contato_id AND r.estado = 'ativa' AND r.passo < ml.vezes_do_caso(r.marca, r.gatilho)
          AND (r.gatilho = 'cobranca.atrasada' OR (r.gatilho = 'whatsapp.caiu' AND r.evento_em <= now() - interval '1 hour'))
          AND NOT r.detalhe ? 'avisado_no_dia_parado' AND r.estado_rxsync IS DISTINCT FROM 'esperando'
          AND ml.retomada_ligada(r.marca, r.gatilho) AND mi.estado = 'em_andamento'
          AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
        RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe
      )
      SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id ORDER BY u.id
    LOOP
      retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
      detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, NULL) || '{"dia_parado": true}')::text;
      RETURN NEXT;
    END LOOP;
  END IF;
  -- As vezes: na janela da missão e do contato, com o contato ativo (o número que conversa noutra marca espera), sem nada
  -- da pessoa na fila nem pausa; a vez conta no momento em que sai daqui. A cobrança vai à fila aqui, sem a IA.
  FOR x IN
    WITH c AS (
      SELECT r.id FROM ml.retomadas r
        JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
      WHERE r.estado = 'ativa' AND r.passo < ml.vezes_do_caso(r.marca, r.gatilho) AND r.proximo_em <= now()
        AND ml.retomada_ligada(r.marca, r.gatilho)
        -- O chat do site tem a vez dele, de minuto em minuto e fora da janela (ml.chats_a_fazer, o 93, DEC-284).
        AND r.gatilho <> 'chat.iniciado'
        -- Os dias sem iniciativa (DEC-521, trava 154): só a primeira vez de quem pediu o contato pelo formulário.
        AND (NOT ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date) OR (r.gatilho = 'formulario.enviado' AND r.passo = 0))
        -- O check-in não sai em feriado nacional nem com o WhatsApp da clínica fora do ar (DEC-545); os outros casos, como antes.
        AND NOT (r.gatilho = 'cliente.golive' AND (ml.feriado_nacional((now() AT TIME ZONE 'America/Sao_Paulo')::date) OR ml.whatsapp_da_clinica_fora(k.id)))
        AND k.ativo AND k.pausado_em IS NULL AND mi.estado = 'em_andamento' AND mi.pausada_pela IS NULL
        AND (r.marca <> 'rxsync' OR ml.situacao_pronta(k.id))
        -- O pós-venda (DEC-555): só com tudo conferido; a cobrança espera o dia útil e a RXSync confirmar o atraso.
        AND ml.pos_venda_decide(r.id) = 'vai'
        AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
        -- Nada da pessoa na fila, em qualquer contato dela na marca (DEC-285).
        AND NOT ml.numero_tem_fila(k.id)
        -- Uma vez por pessoa na rodada (o número dentro da marca, DEC-285): a outra fica para a próxima (a primeira põe
        -- algo na fila). A vez do chat não conta aqui (DEC-285, correção): ela não sai por esta lista, e antes podia
        -- segurar a vez de outra entrada da pessoa até acabar.
        AND NOT EXISTS (SELECT 1 FROM ml.retomadas r3 JOIN ml.contatos k3 ON k3.id = r3.contato_id
                        WHERE k3.numero_hmac = k.numero_hmac AND k3.marca IS NOT DISTINCT FROM k.marca
                          AND r3.id <> r.id AND r3.estado = 'ativa'
                          AND r3.proximo_em <= now() AND (r3.proximo_em, r3.id) < (r.proximo_em, r.id)
                          AND r3.passo < ml.vezes_do_caso(r3.marca, r3.gatilho) AND ml.retomada_ligada(r3.marca, r3.gatilho)
                          AND r3.gatilho <> 'chat.iniciado'
                          -- O check-in que espera o feriado passar ou o WhatsApp voltar não segura a vez de outro caso (DEC-545).
                          AND NOT (r3.gatilho = 'cliente.golive' AND (ml.feriado_nacional((now() AT TIME ZONE 'America/Sao_Paulo')::date) OR ml.whatsapp_da_clinica_fora(k3.id)))
                          -- Nem a cobrança que espera a confirmação (DEC-555).
                          AND ml.pos_venda_decide(r3.id) = 'vai')
      ORDER BY r.proximo_em, r.id LIMIT GREATEST(COALESCE(p_limite, 5), 0) FOR UPDATE OF r SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET passo = r.passo + 1, ultima_vez_em = now(),
        estado = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN 'fim' ELSE r.estado END,
        motivo = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN 'tres_contatos' END,
        acabou_em = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.marca, r.gatilho) THEN now() END,
        -- A retomada e o onboarding: o 2º no dia útil seguinte; o 3º, o último, no 4º dia depois do evento. O WhatsApp:
        -- o 2º 1 hora depois. O check-in: o 2º no 30º dia do go-live.
        proximo_em = CASE WHEN r.gatilho = 'whatsapp.caiu' THEN now() + interval '1 hour'
                          WHEN r.gatilho = 'cliente.golive' THEN r.evento_em + interval '30 days'
                          ELSE CASE r.passo + 1 WHEN 1 THEN ml.somar_dias_uteis(now(), 1)
                                                WHEN 2 THEN GREATEST(ml.somar_dias_uteis(now(), 1), r.evento_em + interval '3 days') END END
      FROM c WHERE r.id = c.id
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.passo
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero FROM u JOIN ml.contatos k ON k.id = u.contato_id ORDER BY u.id
  LOOP
    retomada_id := x.id; contato_id := x.contato_id; missao_id := x.k_missao;
    IF x.gatilho = 'cobranca.atrasada' THEN
      -- A cobrança: só o texto aprovado, sem a IA (trava 85); sem ele, nada sai e o Jean é avisado.
      v_txt := ml.texto_da_cobranca(x.marca, x.detalhe, x.k_nome);
      IF v_txt IS NULL THEN
        UPDATE ml.retomadas SET estado = 'parada', motivo = 'sem_texto', acabou_em = now() WHERE id = x.id;
      ELSE
        v_fila := ml.enfileirar_resposta(x.contato_id, v_txt, 'texto');
        PERFORM ml.marcar_iniciativa(v_fila, 'cobranca');
      END IF;
      -- O Jean já soube no dia parado: de novo, só se a cobrança não saiu (DEC-521).
      CONTINUE WHEN v_txt IS NOT NULL AND x.detalhe ? 'avisado_no_dia_parado';
      acao := 'aviso';
      detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, v_txt IS NOT NULL)::text;
      RETURN NEXT;
      CONTINUE;
    END IF;
    acao := 'contato'; detalhe := NULL;
    RETURN NEXT;
    -- O WhatsApp que não voltou depois da 2ª vez: o aviso ao Jean, junto.
    IF x.gatilho = 'whatsapp.caiu' AND x.passo >= 2 AND NOT x.detalhe ? 'avisado_no_dia_parado' THEN
      acao := 'aviso';
      detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, NULL)::text;
      RETURN NEXT;
    END IF;
  END LOOP;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.reservar_envio(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; g ml.estado_geral; k ml.contatos; mi ml.missoes; l ml.lotes; p ml.mensagens;
BEGIN
  IF NOT ml.antes_de_mandar(p_mensagem) THEN RETURN false; END IF;
  -- O texto aprovado só sai se ninguém escreveu desde que ele entrou na fila (DEC-540).
  IF NOT ml.texto_fixo_ainda_vale(p_mensagem) THEN RETURN false; END IF;
  -- E o check-in, se o WhatsApp da clínica não caiu nesse tempo (DEC-546).
  IF NOT ml.checkin_ainda_vale(p_mensagem) THEN RETURN false; END IF;
  -- E o pós-venda, se nada mudou: a clínica não pagou nem escreveu, e o Jean não entrou na conversa (DEC-555).
  IF NOT ml.pos_venda_ainda_vale(p_mensagem) THEN RETURN false; END IF;
  -- Na hora de mandar, confere de novo o que pode ter mudado desde a fila (DEC-145), sem refazer a janela nem o ritmo
  -- (a fila já fez, e a própria mensagem contaria no ritmo): o "parar tudo", o número, o bloqueio, a lista dos que ela
  -- não responde, quem saiu e a missão.
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar THEN RETURN false; END IF;
  IF EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = m.numero_hmac)
     OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = m.numero_hmac) THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'bloqueado' WHERE id = m.id AND estado = 'na_fila';
    RETURN false;
  END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF m.lote_id IS NOT NULL THEN SELECT * INTO l FROM ml.lotes WHERE id = m.lote_id; END IF;
  IF k.estado = 'saiu' THEN RETURN false; END IF;
  -- O contato pausado (DEC-241, trava 69): nada sai, nem a mensagem que tinha começado a sair antes da pausa e vai
  -- tentar de novo; só o recado do Jean.
  IF k.pausado_em IS NOT NULL AND COALESCE(l.tipo, '') <> 'recado' THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'contato_pausado' WHERE id = m.id AND estado = 'na_fila';
    RETURN false;
  END IF;
  -- A missão da empresa (DEC-242): só com a frente trabalhando (a cerca ligada, a frente ativa, sem o "parar tudo"),
  -- em qualquer estado da missão; o recado do Jean passa. Com a cerca pausada pelo Jean, passa também a resposta a quem
  -- escreveu, e só ela (DEC-518, trava 153).
  IF mi.da_empresa AND NOT ml.frente_trabalha(mi.frente_id) AND COALESCE(l.tipo, '') <> 'recado'
     AND NOT (ml.cerca_so_responde(mi.frente_id) AND ml.responde_a_quem_escreveu(m.id)) THEN RETURN false; END IF;
  IF mi.estado <> 'em_andamento' AND NOT (m.depois_da_missao AND mi.estado <> 'pausada')
     AND NOT (mi.estado = 'encerrada' AND COALESCE(l.tipo, '') = 'agradecimento')
     AND NOT (COALESCE(l.tipo, '') IN ('recado', 'agradecimento') AND mi.estado IN ('pausada', 'parecer_pronto')) THEN
    RETURN false;
  END IF;
  -- Os dias em que ela não toma a iniciativa (DEC-521, trava 154): a fila já segura, e aqui de novo.
  IF ml.espera_o_dia(m.id) THEN RETURN false; END IF;
  -- A parte 2 ou 3 só sai depois da 1; se a 1 não vai sair (retida, descartada), a irmã fica retida junto.
  IF m.parte_de IS NOT NULL THEN
    SELECT * INTO p FROM ml.mensagens WHERE id = m.parte_de;
    IF p.estado IN ('retida', 'descartada') THEN
      UPDATE ml.mensagens SET estado = 'retida', motivo = 'parte_retida' WHERE id = m.id AND estado = 'na_fila';
      RETURN false;
    END IF;
    IF p.estado <> 'enviada' THEN RETURN false; END IF;
  END IF;
  -- A cota de abordagens novas (DEC-418, trava 126): a primeira mensagem da empresa a um contato novo, por último,
  -- para contar só a que vai sair agora; fora da cota, espera na fila.
  IF mi.da_empresa AND COALESCE(l.tipo, '') = 'primeiro' AND m.parte_de IS NULL
     AND NOT EXISTS (SELECT 1 FROM ml.abordagens a WHERE a.mensagem_id = m.id) THEN
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE id = p_mensagem AND estado = 'na_fila'
                   AND tentou_em IS DISTINCT FROM 'infinity'::timestamptz) THEN
      RETURN false;
    END IF;
    IF NOT ml.contar_abordagem(m.id) THEN RETURN false; END IF;
  END IF;
  UPDATE ml.mensagens SET tentou_em = 'infinity', enviando_em = now()
  WHERE id = p_mensagem AND estado = 'na_fila' AND tentou_em IS DISTINCT FROM 'infinity'::timestamptz;
  RETURN FOUND;
END
$fn$;
