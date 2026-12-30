-- 322_relacao_e_etapa_em_codigo.sql — Ela lê da RXSync quem é cliente e a etapa em código, e nunca mais o nome da tela (DEC-578; travas
-- 132 e 162; ADR 0026 do saas-standards; o contrato é o rxsync-maria.v1.json, da RXSync).
-- Quem usa: o 97 (a ml.rxsync_resposta) e o 93 (a ml.parar_pela_situacao).
-- Pode rodar de novo: sim (CREATE OR REPLACE). Apaga dado: não. Muda dado: não. Nada sai no Merge.
-- Só entra depois do rxsync-sistema#590 no ar: sem os dois campos, a situação fica desconhecida e o 97 avisa.
-- O que é:
--   1. ml.situacao_da_clinica e ml.situacao_do_lead: o único lugar que traduz a resposta da RXSync (a relacao, o etapa_codigo e os fatos
--      do contrato) para as chaves que ela já usava. As regras dela não mudam de lugar.
--   2. O código que ela não conhece é "não sei": nada se afirma, o texto que depende da confirmação
--      não sai, o caso que ela perguntou para, e o 97 avisa.
--   3. A implantação parada continua valendo para quem já contratou e ainda não está no ar: os códigos não separam as duas etapas.
-- Funções recriadas a partir da última versão: estado_rxsync_resultado (282), guardar_situacao (279), caso_desmentido e
--   parar_pela_situacao (319).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A tradução ----------
CREATE OR REPLACE FUNCTION ml.situacao_da_clinica(p_corpo jsonb)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Nulo: "não sei" (o código novo, o par que não existe ou sem os códigos).
  SELECT CASE
    WHEN NOT COALESCE((rel = 'cliente' AND cod IN ('em_dia', 'atrasada', 'suspensa', 'pausada', 'congelada', 'saindo'))
                   OR (rel = 'lead' AND cod IN ('procurado', 'chegou', 'conversa', 'teste', 'fechando', 'perdido')), false) THEN NULL
    WHEN cod = 'saindo' OR p_corpo->'cancelamento_pedido' = 'true'::jsonb THEN 'cancelou'
    WHEN cod = 'perdido' THEN 'encerrada'
    -- Começou o cadastro e ainda não tem a conta.
    WHEN cod IN ('procurado', 'chegou', 'conversa') THEN 'aguardando_dados'
    -- O teste (e quem escolheu o plano ainda no teste): pelo dia em que acaba; sem o dia, a conta existe e o teste não começou.
    WHEN cod = 'teste' OR (cod = 'fechando' AND fim IS NOT NULL) THEN
      CASE WHEN fim < to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD') THEN 'teste_vencido' WHEN fim IS NOT NULL OR no_ar THEN 'em_teste' ELSE 'tem_conta' END
    -- A suspensa por atraso que nunca pagou é "fechando": o atraso de 10 dias, quando a RXSync suspende, diz o mesmo.
    WHEN cod IN ('suspensa', 'congelada') OR (cod = 'fechando' AND p_corpo->>'cobranca' = 'atrasada' AND atraso >= 10) THEN 'suspensa'
    WHEN no_ar THEN 'no_ar' ELSE 'em_implantacao' END
  FROM (SELECT p_corpo->>'relacao' AS rel, p_corpo->>'etapa_codigo' AS cod,
               CASE WHEN p_corpo->>'teste_fim' ~ '^\d{4}-\d{2}-\d{2}$' THEN p_corpo->>'teste_fim' END AS fim,
               COALESCE(p_corpo->>'no_ar_desde' ~ '^\d{4}-\d{2}-\d{2}$', false) AS no_ar,
               CASE WHEN p_corpo->>'cobranca_dias_atraso' ~ '^\d{1,5}$' THEN (p_corpo->>'cobranca_dias_atraso')::integer ELSE 0 END AS atraso) x;
$fn$;
COMMENT ON FUNCTION ml.situacao_da_clinica(jsonb) IS 'A situação da clínica, numa das chaves dela, pela relacao, pelo etapa_codigo e pelos fatos que a RXSync devolve (DEC-578, trava 162); nula: não sei. É o único lugar que lê os códigos da clínica.';
REVOKE ALL ON FUNCTION ml.situacao_da_clinica(jsonb) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.situacao_do_lead(p_corpo jsonb)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN rel = 'cliente' AND cod IN ('em_dia', 'atrasada', 'suspensa', 'pausada', 'congelada') THEN 'contratou'
    WHEN rel = 'cliente' AND cod = 'saindo' THEN 'cancelou'
    WHEN rel IS DISTINCT FROM 'lead' THEN NULL
    WHEN cod = 'fechando' THEN 'contratou'
    -- Do teste do lead só se sabe que a conta existe.
    WHEN cod = 'teste' THEN 'tem_conta'
    WHEN cod = 'perdido' AND conta = 'true'::jsonb THEN 'encerrada'
    WHEN cod IN ('procurado', 'chegou', 'conversa') AND conta = 'true'::jsonb THEN 'aguardando_dados'
    WHEN cod IN ('procurado', 'chegou', 'conversa', 'perdido') AND conta = 'false'::jsonb THEN 'sem_conta' END
  FROM (SELECT p_corpo->>'relacao' AS rel, p_corpo->>'etapa_codigo' AS cod, p_corpo->'tem_conta' AS conta) x;
$fn$;
COMMENT ON FUNCTION ml.situacao_do_lead(jsonb) IS 'A situação do lead, numa das chaves dela, pela relacao, pelo etapa_codigo e pelo tem_conta que a RXSync devolve (DEC-578, trava 162); nula: não sei.';
REVOKE ALL ON FUNCTION ml.situacao_do_lead(jsonb) FROM PUBLIC;

-- ---------- 2. Quem decide pela resposta ----------
ALTER TABLE ml.retomadas DROP CONSTRAINT IF EXISTS retomadas_motivo_check;
ALTER TABLE ml.retomadas ADD CONSTRAINT retomadas_motivo_check CHECK (motivo IN (
  'concluiu', 'respondeu', 'saiu', 'reuniao', 'prazo', 'tres_contatos', 'desligada', 'resolvido', 'sem_texto', 'sem_interesse', 'com_o_jean', 'nao_sei'));

CREATE OR REPLACE FUNCTION ml.estado_rxsync_resultado(p_retomada bigint, p_codigo integer, p_corpo jsonb)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; k ml.contatos; v text; v_sit text := ml.situacao_da_clinica(p_corpo);
BEGIN
  SELECT * INTO r FROM ml.retomadas WHERE id = p_retomada FOR UPDATE;
  IF NOT FOUND OR r.estado_rxsync IS DISTINCT FROM 'esperando' THEN RETURN 'ignorado'; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = r.contato_id;
  v := CASE
    -- Só o papel 2 da RXSync (trava 82): outro contato nunca decide por aqui.
    WHEN k.id IS NULL OR k.marca IS DISTINCT FROM 'rxsync' OR k.papel_negocio IS DISTINCT FROM 2 THEN 'sem_resposta'
    -- A resposta certa: a clínica perguntada, por campos fixos e valores fixos. Nada do texto vira ordem.
    WHEN p_codigo = 200 AND jsonb_typeof(p_corpo) = 'object' AND p_corpo->>'tipo' = 'clinica' AND p_corpo->>'ref' = CASE WHEN r.texto_fixo IS NULL THEN k.ref_externa ELSE r.texto_fixo_ref END THEN
      CASE WHEN r.gatilho = 'cobranca.atrasada' AND p_corpo->>'cobranca' = 'em_dia' THEN 'ja_pagou'
           -- Só o booleano true; o texto "true", o nulo e o campo ausente seguem como hoje.
           WHEN r.gatilho = 'whatsapp.caiu' AND p_corpo->'whatsapp_conectado' = 'true'::jsonb THEN 'ja_voltou'
           -- O código que ela não conhece, ou sem os códigos (DEC-578): não é um "pode mandar", e o 97 para com erro e avisa.
           WHEN v_sit IS NULL THEN 'erro'
           -- Os textos aprovados (DEC-531): só segue o que a RXSync confirma agora.
           WHEN r.texto_fixo IS NOT NULL AND v_sit IN ('encerrada', 'cancelou') THEN 'ja_saiu'
           WHEN r.texto_fixo IN ('conta_sem_whatsapp', 'conta_3_dia', 'conta_7_dia') AND (v_sit IN ('no_ar', 'suspensa', 'teste_vencido') OR p_corpo->'whatsapp_conectado' = 'true'::jsonb) THEN 'ja_voltou'
           WHEN r.texto_fixo IN ('conta_sem_whatsapp', 'conta_3_dia', 'conta_7_dia') AND NOT COALESCE(v_sit IN ('tem_conta', 'em_teste', 'em_implantacao') AND p_corpo->'whatsapp_conectado' = 'false'::jsonb, false) THEN 'sem_resposta'
           WHEN r.texto_fixo = 'abertura' AND p_corpo->'whatsapp_conectado' = 'false'::jsonb THEN 'fora_do_ar'
           WHEN r.texto_fixo = 'abertura' AND NOT COALESCE(v_sit IN ('em_teste', 'no_ar') AND p_corpo->'whatsapp_conectado' = 'true'::jsonb, false) THEN 'sem_resposta'
           WHEN r.texto_fixo = 'teste_acabando' AND (v_sit <> 'em_teste' OR p_corpo->>'cobranca' <> 'sem_cobranca') THEN 'ja_tem'
           WHEN r.texto_fixo = 'teste_acabando' AND p_corpo->'whatsapp_conectado' = 'false'::jsonb THEN 'fora_do_ar'
           WHEN r.texto_fixo = 'teste_acabando' AND p_corpo->'whatsapp_conectado' IS DISTINCT FROM 'true'::jsonb THEN 'sem_resposta'
           WHEN r.gatilho = 'teste.acabando' AND v_sit IN ('encerrada', 'cancelou') THEN 'ja_saiu'
           WHEN r.gatilho = 'teste.acabando' AND (p_corpo->>'relacao' = 'cliente' OR v_sit IN ('no_ar', 'em_implantacao', 'aguardando_dados')) THEN 'ja_tem'
           ELSE 'seguir' END
    -- O 429, o 5xx (menos o 503) e a falta de resposta: de novo no minuto seguinte, até os 15 minutos.
    WHEN COALESCE(p_codigo, 0) = 0 OR p_codigo = 429 OR (p_codigo >= 500 AND p_codigo <> 503) THEN 'esperando'
    -- O 404 (a RXSync não conhece ou não é da Maria) e o 503 (desligada): segue como hoje, sem supor nada.
    WHEN p_codigo IN (404, 503) THEN 'sem_resposta'
    -- O 400, o 401 e a resposta fora do contrato: segue como hoje, e o 97 para com erro.
    ELSE 'erro' END;
  IF v = 'esperando' THEN RETURN 'tentar_de_novo'; END IF;
  IF v IN ('ja_tem', 'ja_saiu', 'ja_pagou', 'ja_voltou', 'fora_do_ar') THEN
    UPDATE ml.retomadas SET estado_rxsync = v, estado = 'parada', motivo = 'resolvido', acabou_em = now() WHERE id = r.id;
  ELSIF v = 'erro' AND r.texto_fixo IS NULL AND p_codigo = 200 AND p_corpo->>'etapa_codigo' IS NOT NULL AND v_sit IS NULL THEN
    -- A RXSync respondeu com um código que ela não conhece: não é o caso de escrever sem saber (DEC-578). O 97 avisa.
    UPDATE ml.retomadas SET estado_rxsync = v, estado = 'parada', motivo = 'nao_sei', acabou_em = now() WHERE id = r.id;
  ELSE
    UPDATE ml.retomadas SET estado_rxsync = v, proximo_em = LEAST(proximo_em, now()) WHERE id = r.id;
  END IF;
  RETURN v;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.guardar_situacao(p_contato bigint, p_ref text, p_codigo integer, p_corpo jsonb)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE s ml.situacoes_rxsync; v_sit text; v_ok boolean; v_clinica boolean := p_ref LIKE 'CLI-%';
BEGIN
  SELECT * INTO s FROM ml.situacoes_rxsync WHERE contato_id = p_contato FOR UPDATE;
  -- A resposta nova sempre grava por cima da guardada.
  IF NOT FOUND THEN RETURN 'ignorado'; END IF;
  -- O código mudou no meio (chegou um cadastro novo): a resposta é de outro, e a pergunta sai de novo.
  IF ml.codigo_na_rxsync(p_contato) IS DISTINCT FROM p_ref THEN RETURN 'ignorado'; END IF;
  -- O 429, o 5xx (menos o 503) e a falta de resposta: de novo no minuto seguinte, até os 15 minutos.
  IF COALESCE(p_codigo, 0) = 0 OR p_codigo = 429 OR (p_codigo >= 500 AND p_codigo <> 503) THEN RETURN 'tentar_de_novo'; END IF;
  v_ok := COALESCE(p_codigo = 200 AND jsonb_typeof(p_corpo) = 'object' AND p_corpo->>'ref' = p_ref
                   AND p_corpo->>'tipo' = CASE WHEN v_clinica THEN 'clinica' ELSE 'lead' END, false);
  IF v_ok AND v_clinica THEN
    v_sit := ml.situacao_da_clinica(p_corpo);
  ELSIF v_ok THEN
    v_sit := ml.situacao_do_lead(p_corpo);
  END IF;
  UPDATE ml.situacoes_rxsync SET consultada_em = now(), situacao = v_sit,
    whatsapp = CASE WHEN v_ok AND v_clinica AND jsonb_typeof(p_corpo->'whatsapp_conectado') = 'boolean' THEN (p_corpo->>'whatsapp_conectado')::boolean END,
    em_dia = CASE WHEN v_ok AND v_clinica AND p_corpo->>'cobranca' IN ('em_dia', 'atrasada') THEN p_corpo->>'cobranca' = 'em_dia' END,
    em_uso = CASE WHEN v_ok AND v_clinica AND p_corpo->>'ultima_mensagem_ha_dias' ~ '^\d{1,5}$' THEN (p_corpo->>'ultima_mensagem_ha_dias')::integer < 14 END
  WHERE contato_id = p_contato;
  RETURN CASE WHEN v_sit IS NOT NULL THEN 'guardada' WHEN p_codigo IN (404, 503) THEN 'sem_resposta' ELSE 'erro' END;
END
$fn$;

-- ---------- 3. O caso desmentido e a parada ----------
CREATE OR REPLACE FUNCTION ml.caso_desmentido(p_gatilho text, p_detalhe jsonb, p_feitos integer, p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT CASE
    WHEN p_gatilho = 'ficha.iniciada' THEN s.situacao NOT IN ('sem_conta', 'aguardando_dados') OR ml.concluiu_o_cadastro(p_contato)
    WHEN p_gatilho IN ('mini_teste.concluido', 'formulario.enviado') THEN p_feitos > 0 AND s.situacao NOT IN ('sem_conta', 'aguardando_dados')
    WHEN p_gatilho = 'ficha.concluida' THEN s.situacao IN ('teste_vencido', 'suspensa', 'encerrada', 'cancelou')
    -- A conta que falta conectar o WhatsApp está em teste e continua valendo; só a conexão, ou a saída, a desmente.
    -- O aviso dela chega sem a etapa (a "conectar" não está na lista da ml.detalhe_do_caso) ou com a "em_teste".
    WHEN p_gatilho = 'onboarding.parado' AND COALESCE(p_detalhe->>'etapa', '') NOT IN ('aguardando_dados', 'em_implantacao') THEN s.whatsapp IS TRUE OR s.situacao IN ('encerrada', 'cancelou')
    -- Os códigos não separam quem ainda preenche os dados de quem já está em implantação (DEC-578): as duas são a implantação parada.
    WHEN p_gatilho = 'onboarding.parado' THEN s.situacao NOT IN ('sem_conta', 'aguardando_dados', 'tem_conta', 'em_implantacao')
    WHEN p_gatilho = 'teste.acabando' THEN s.situacao IN ('aguardando_dados', 'em_implantacao', 'no_ar', 'contratou', 'encerrada', 'cancelou')
    -- Os retornos aprovados (DEC-533): o do link, só a quem ainda não tem conta; o da conta, só a quem falta conectar.
    WHEN p_gatilho = 'texto.retorno' AND p_detalhe->>'de' = 'link' THEN s.situacao <> 'sem_conta'
    WHEN p_gatilho = 'texto.retorno' THEN s.whatsapp IS TRUE OR s.situacao IN ('teste_vencido', 'suspensa', 'encerrada', 'cancelou')
    WHEN p_gatilho = 'whatsapp.caiu' THEN s.whatsapp IS TRUE OR s.situacao IN ('encerrada', 'cancelou')
    WHEN p_gatilho = 'cliente.golive' THEN s.situacao IN ('aguardando_dados', 'teste_vencido', 'suspensa', 'encerrada', 'cancelou')
    WHEN p_gatilho = 'cliente.parou' THEN s.em_uso IS TRUE OR s.situacao IN ('encerrada', 'cancelou')
    WHEN p_gatilho = 'cobranca.atrasada' THEN s.em_dia IS TRUE END
  FROM ml.situacoes_rxsync s
  WHERE s.contato_id = p_contato AND ml.situacao_vale(s.contato_id, s.consultada_em) AND ml.touch_point_ligado('rxsync.estado')), false)
    -- O cadastro já concluído, também por outro número da clínica, desmente o parado mesmo sem a resposta da RXSync (DEC-574).
    OR (p_gatilho = 'ficha.iniciada' AND ml.touch_point_ligado('rxsync.estado') AND ml.concluiu_o_cadastro(p_contato));
$fn$;

CREATE OR REPLACE FUNCTION ml.parar_pela_situacao()
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NOT ml.touch_point_ligado('rxsync.estado') THEN RETURN; END IF;
  UPDATE ml.retomadas r SET estado = 'parada', motivo = 'resolvido', acabou_em = now(),
    estado_rxsync = CASE WHEN s.situacao IN ('encerrada', 'cancelou') THEN 'ja_saiu' WHEN r.gatilho = 'cobranca.atrasada' THEN 'ja_pagou'
                         WHEN r.gatilho = 'whatsapp.caiu' THEN 'ja_voltou' ELSE 'ja_tem' END
  -- Sem a pergunta à RXSync (o contato sem código), ainda vale o cadastro concluído noutro número da clínica (DEC-574).
  FROM ml.retomadas q LEFT JOIN ml.situacoes_rxsync s ON s.contato_id = q.contato_id
  WHERE q.id = r.id AND r.marca = 'rxsync' AND r.estado IN ('esperando', 'ativa') AND r.proximo_em <= now()
    AND ml.caso_desmentido(r.gatilho, r.detalhe, r.passo, r.contato_id);
  -- O retorno do CRM é a conversa da venda: quem já contratou ou já cancelou não recebe; o que a pessoa pediu, sim.
  WITH u AS (
    UPDATE ml.relacoes r SET retornos_parados = true, retorno_em = NULL
    FROM ml.situacoes_rxsync s, ml.tipos_crm t
    WHERE s.contato_id = r.contato_id AND t.chave = r.tipo AND t.retornos AND t.negocio = 'rxsync'
      AND r.aberta AND NOT r.retornos_parados AND r.retorno_em <= now()
      AND ml.situacao_vale(s.contato_id, s.consultada_em) AND s.situacao IN ('em_implantacao', 'no_ar', 'contratou', 'suspensa', 'encerrada', 'cancelou')
      AND ml.retorno_pedido_aberto(r.contato_id) IS NULL
    RETURNING r.id, r.pessoa_id, r.contato_id, s.situacao)
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  SELECT u.pessoa_id, u.id, k.missao_id, 'ela', 'retorno',
         CASE WHEN u.situacao IN ('encerrada', 'cancelou') THEN 'Os retornos pararam: a RXSync diz que a conta foi encerrada' ELSE 'Os retornos pararam: a RXSync diz que já é cliente ou que está fechando' END
  FROM u JOIN ml.contatos k ON k.id = u.contato_id;
END
$fn$;
