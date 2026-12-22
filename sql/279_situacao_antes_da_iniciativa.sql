-- 279_situacao_antes_da_iniciativa.sql — Antes de toda retomada, retorno, check-in e lembrete da RXSync, a Maria confere a
-- situação da clínica agora, e a mensagem não diz o que a situação desmente (DEC-530, trava 162; seção 3.31 de
-- docs/fluxo/negocios.md).
--
-- Quem usa: o 97 (a ml.rxsync_a_consultar e a ml.rxsync_resposta), o 61 (a ml.retomadas_a_fazer e a ml.retornos_a_fazer), o
--   22 (a ml.liberar_envio, a ml.separar_abertura e a ml.aviso_da_retida) e o 21 (a ml.situacao_para_a_ia).
-- Pode rodar de novo: sim. IF NOT EXISTS e CREATE OR REPLACE.
--
-- O que é: tudo só com o touch point `rxsync.estado` ligado; desligado, nada muda.
--   1. A ml.situacoes_rxsync: por contato, a última situação que a RXSync disse, numa chave fixa, por até 45 minutos. A
--      resposta da RXSync nunca é guardada.
--   2. Quem ela pergunta: o contato da RXSync com código e uma iniciativa vencida (a vez da retomada, o caso da clínica, o
--      check-in, o retorno do CRM) ou uma mensagem por iniciativa dela na hora de sair. Espera no máximo 15 minutos.
--   3. O caso que a situação desmente para; o retorno de quem já contratou ou já cancelou para.
--   4. A conferência do texto na hora de sair: a frase que afirma uma situação só sai se a RXSync a confirmou agora (ou se o
--      aviso dela tem menos de 2 horas). Sem código, sem resposta ou velha: nenhuma afirmação sai.
--   A resposta a quem escreveu, o recado do Jean e a mensagem que ele soltou não passam por aqui.
-- Muda dado: nada na aplicação. Nada é apagado.
-- Funções recriadas a partir da última versão: retomadas_a_fazer, retornos_a_fazer e liberar_envio (270), separar_abertura
--   (135) e aviso_da_retida (134).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. A situação por contato ----------
CREATE TABLE IF NOT EXISTS ml.situacoes_rxsync (
  contato_id    bigint      PRIMARY KEY REFERENCES ml.contatos ON DELETE CASCADE,
  pedida_em     timestamptz NOT NULL DEFAULT now(),
  consultada_em timestamptz,
  situacao      text        CHECK (situacao IN ('sem_conta', 'aguardando_dados', 'tem_conta', 'em_teste', 'teste_vencido', 'em_implantacao',
                                                'no_ar', 'contratou', 'suspensa', 'encerrada', 'cancelou')),
  whatsapp      boolean,
  em_dia        boolean,
  em_uso        boolean
);
COMMENT ON TABLE  ml.situacoes_rxsync IS 'A situação da clínica ou do lead na RXSync, perguntada antes da iniciativa dela (DEC-530, trava 162): só chaves fixas, nunca a resposta. Vale 45 minutos.';
COMMENT ON COLUMN ml.situacoes_rxsync.contato_id IS 'O contato; sai junto com ele.';
COMMENT ON COLUMN ml.situacoes_rxsync.pedida_em IS 'Quando a pergunta entrou na fila do 97; sem resposta em 15 minutos, a situação é desconhecida.';
COMMENT ON COLUMN ml.situacoes_rxsync.consultada_em IS 'Quando a RXSync respondeu (também o 404 e o erro, com a situação vazia); vazio enquanto espera.';
COMMENT ON COLUMN ml.situacoes_rxsync.situacao IS 'A situação, numa chave fixa; vazia: desconhecida, e nada se afirma sobre ela.';
COMMENT ON COLUMN ml.situacoes_rxsync.whatsapp IS 'O WhatsApp da clínica está conectado; vazio: não se sabe.';
COMMENT ON COLUMN ml.situacoes_rxsync.em_dia IS 'A cobrança está em dia; vazio: não se sabe.';
COMMENT ON COLUMN ml.situacoes_rxsync.em_uso IS 'A clínica recebeu mensagem nos últimos 14 dias; vazio: não se sabe.';

-- ---------- 2. De quem se pergunta ----------
CREATE OR REPLACE FUNCTION ml.contato_da_rxsync(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT COALESCE(k.marca, mi.marca, mi.negocio, k.negocio_interesse) = 'rxsync'
                   FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id WHERE k.id = p_contato), false);
$fn$;
COMMENT ON FUNCTION ml.contato_da_rxsync(bigint) IS 'Se o contato é da marca RXSync, em qualquer papel (DEC-530).';
REVOKE ALL ON FUNCTION ml.contato_da_rxsync(bigint) FROM PUBLIC;

-- O código da clínica vem antes do código do lead: quem fez o mini teste e depois o cadastro é a clínica. O mais novo que a
-- RXSync mandou para o número fica na ref_clinica (DEC-531); a ref_externa guarda o primeiro. Em plpgsql porque a coluna é
-- do sql/280, que num banco novo entra depois deste.
CREATE OR REPLACE FUNCTION ml.codigo_na_rxsync(p_contato bigint)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NOT ml.contato_da_rxsync(p_contato) THEN RETURN NULL; END IF;
  RETURN (SELECT c.ref FROM (
      SELECT u.ref, CASE WHEN u.novo THEN 1 WHEN u.ref LIKE 'CLI-%' THEN 2 ELSE 3 END AS ordem, x.id <> k.id AS outro, x.id
      FROM ml.contatos k JOIN ml.contatos x ON x.id = k.id OR (x.numero_hmac = k.numero_hmac AND x.marca = 'rxsync' AND x.esquecido_em IS NULL AND x.apagado_em IS NULL)
        CROSS JOIN LATERAL (VALUES (x.ref_clinica, true), (x.ref_externa, false)) u(ref, novo)
      WHERE k.id = p_contato) c
    WHERE c.ref ~ '^[A-Za-z0-9._-]{1,80}$'
    ORDER BY c.ordem, c.outro, c.id DESC LIMIT 1);
END
$fn$;
COMMENT ON FUNCTION ml.codigo_na_rxsync(bigint) IS 'O código do contato na RXSync: o da clínica antes do código do lead, o mais novo primeiro; vazio sem código (DEC-530).';
REVOKE ALL ON FUNCTION ml.codigo_na_rxsync(bigint) FROM PUBLIC;

-- A situação vale por 45 minutos e só para o que aconteceu antes dela: a consulta anterior ao evento de um caso (a segunda queda
-- em meia hora) não diz nada sobre ele.
CREATE OR REPLACE FUNCTION ml.situacao_vale(p_contato bigint, p_consultada_em timestamptz)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_consultada_em > now() - interval '45 minutes', false)
     AND NOT EXISTS (SELECT 1 FROM ml.retomadas r WHERE r.contato_id = p_contato AND r.marca = 'rxsync' AND r.evento_em > p_consultada_em);
$fn$;
COMMENT ON FUNCTION ml.situacao_vale(bigint, timestamptz) IS 'Se a situação consultada nessa hora ainda vale: até 45 minutos, e depois do evento mais novo do contato (DEC-530).';
REVOKE ALL ON FUNCTION ml.situacao_vale(bigint, timestamptz) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.pedir_situacao(p_contato bigint)
RETURNS void
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  INSERT INTO ml.situacoes_rxsync AS s (contato_id)
  SELECT p_contato WHERE ml.touch_point_ligado('rxsync.estado') AND ml.codigo_na_rxsync(p_contato) IS NOT NULL
  ON CONFLICT (contato_id) DO UPDATE SET pedida_em = now(), consultada_em = NULL, situacao = NULL, whatsapp = NULL, em_dia = NULL, em_uso = NULL
  -- A pergunta que ficou sem resposta há mais de 1 hora, ou de antes de um evento novo, começa de novo.
  WHERE CASE WHEN s.consultada_em IS NOT NULL THEN NOT ml.situacao_vale(s.contato_id, s.consultada_em)
             ELSE s.pedida_em <= now() - interval '1 hour'
               OR EXISTS (SELECT 1 FROM ml.retomadas r WHERE r.contato_id = s.contato_id AND r.marca = 'rxsync' AND r.evento_em > s.pedida_em) END;
$fn$;
COMMENT ON FUNCTION ml.pedir_situacao(bigint) IS 'Põe a pergunta da situação na fila do 97, se não há uma resposta de até 45 minutos (DEC-530).';
REVOKE ALL ON FUNCTION ml.pedir_situacao(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.situacao_pronta(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT NOT ml.touch_point_ligado('rxsync.estado') OR ml.codigo_na_rxsync(p_contato) IS NULL
      OR EXISTS (SELECT 1 FROM ml.situacoes_rxsync s WHERE s.contato_id = p_contato
                   AND CASE WHEN s.consultada_em IS NULL THEN s.pedida_em <= now() - interval '15 minutes'
                            ELSE ml.situacao_vale(s.contato_id, s.consultada_em) END);
$fn$;
COMMENT ON FUNCTION ml.situacao_pronta(bigint) IS 'Se a iniciativa pode seguir: a RXSync respondeu há até 45 minutos, passaram 15 minutos sem resposta (desconhecida), não há código ou o rxsync.estado está desligado (DEC-530).';
REVOKE ALL ON FUNCTION ml.situacao_pronta(bigint) FROM PUBLIC;

-- As iniciativas vencidas, ou que vencem em 10 minutos, na janela: a pergunta sai antes da rodada do 61.
CREATE OR REPLACE FUNCTION ml.pedir_situacoes()
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record;
BEGIN
  IF NOT ml.touch_point_ligado('rxsync.estado') THEN RETURN; END IF;
  FOR x IN
    SELECT k.id FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE r.marca = 'rxsync' AND r.estado IN ('esperando', 'ativa') AND r.gatilho <> 'chat.iniciado'
      AND (r.proximo_em <= now() + interval '10 minutes' OR r.estado_rxsync = 'esperando')
      AND ml.retomada_ligada(r.marca, r.gatilho) AND k.ativo AND k.pausado_em IS NULL AND mi.estado = 'em_andamento' AND mi.pausada_pela IS NULL
      AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
    UNION
    SELECT k.id FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos AND t.negocio = 'rxsync'
      JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE r.aberta AND NOT r.retornos_parados AND r.retorno_em <= now() + interval '10 minutes'
      AND r.retornos_feitos < ml.retornos_maximos(r.id)
      AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      AND k.pausado_em IS NULL AND mi.estado <> 'pausada' AND mi.pausada_pela IS NULL
      AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
    ORDER BY 1
  LOOP
    PERFORM ml.pedir_situacao(x.id);
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.pedir_situacoes() IS 'As perguntas das iniciativas da RXSync que vencem agora: a retomada, o caso da clínica, o check-in e o retorno do CRM (DEC-530).';
REVOKE ALL ON FUNCTION ml.pedir_situacoes() FROM PUBLIC;

-- ---------- 3. O 97: a lista e a resposta ----------
CREATE OR REPLACE FUNCTION ml.rxsync_a_consultar()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v jsonb; v2 jsonb;
BEGIN
  PERFORM ml.pedir_situacoes();
  -- Os três casos da DEC-439 e da DEC-441 primeiro, pela porta deles; a resposta serve às duas.
  v := ml.estados_a_consultar();
  IF NOT ml.touch_point_ligado('rxsync.estado') THEN RETURN v; END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', 's' || x.contato_id, 'corpo', jsonb_build_object(
           'tipo', CASE WHEN x.ref LIKE 'CLI-%' THEN 'clinica' ELSE 'lead' END, 'ref', x.ref)) ORDER BY x.contato_id), '[]'::jsonb) INTO v2
  FROM (SELECT DISTINCT ON (q.ref) q.* FROM (
          SELECT s.contato_id, s.pedida_em, ml.codigo_na_rxsync(s.contato_id) AS ref FROM ml.situacoes_rxsync s
          WHERE s.consultada_em IS NULL AND s.pedida_em > now() - interval '15 minutes'
            AND NOT EXISTS (SELECT 1 FROM ml.retomadas r WHERE r.contato_id = s.contato_id AND r.estado_rxsync = 'esperando' AND r.estado IN ('esperando', 'ativa'))
          ORDER BY s.pedida_em, s.contato_id LIMIT 20) q
        WHERE q.ref IS NOT NULL AND NOT v @> jsonb_build_array(jsonb_build_object('corpo', jsonb_build_object('ref', q.ref)))
        ORDER BY q.ref, q.pedida_em LIMIT 10) x;
  RETURN v || v2;
END
$fn$;
COMMENT ON FUNCTION ml.rxsync_a_consultar() IS 'Workflow 97 (DEC-439, DEC-530): as perguntas da vez, com o corpo pronto (só tipo e ref): os três casos da ml.estados_a_consultar e, com o id "s" e o contato, a situação antes da iniciativa; vazia com o rxsync.estado desligado.';
REVOKE ALL ON FUNCTION ml.rxsync_a_consultar() FROM PUBLIC;

-- A resposta é dado: só campos fixos com valores fixos viram chave nossa; o texto dela nunca é guardado (trava 132).
CREATE OR REPLACE FUNCTION ml.guardar_situacao(p_contato bigint, p_ref text, p_codigo integer, p_corpo jsonb)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE s ml.situacoes_rxsync; v_sit text; v_ok boolean; v_hoje text := to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD'); v_clinica boolean := p_ref LIKE 'CLI-%';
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
    v_sit := CASE
      WHEN p_corpo->>'etapa' IN ('Cancelada', 'Dados apagados') OR p_corpo->'cancelamento_pedido' = 'true'::jsonb THEN 'cancelou'
      WHEN p_corpo->>'etapa' = 'Teste encerrado' THEN 'teste_vencido'
      WHEN p_corpo->>'etapa' = 'Em teste' AND p_corpo->>'teste_fim' ~ '^\d{4}-\d{2}-\d{2}$' AND p_corpo->>'teste_fim' < v_hoje THEN 'teste_vencido'
      WHEN p_corpo->>'etapa' = 'Em teste' THEN 'em_teste'
      WHEN p_corpo->>'etapa' = 'No ar' THEN 'no_ar'
      WHEN p_corpo->>'etapa' = 'Em implantação' THEN 'em_implantacao'
      WHEN p_corpo->>'etapa' = 'Aguardando dados' THEN 'aguardando_dados'
      WHEN p_corpo->>'etapa' IN ('Suspensa', 'Congelada') THEN 'suspensa' END;
  ELSIF v_ok THEN
    -- O "teste" do lead junta o teste em curso, o congelado e o que espera os dados: aqui só se sabe que a conta existe.
    v_sit := CASE
      WHEN p_corpo->>'etapa' = 'contratou' THEN 'contratou'
      WHEN p_corpo->>'etapa' = 'teste' THEN 'tem_conta'
      WHEN p_corpo->>'etapa' = 'encerrado' AND p_corpo->'tem_conta' = 'true'::jsonb THEN 'encerrada'
      WHEN p_corpo->>'etapa' IN ('sem_resposta', 'conversa', 'encerrado') AND p_corpo->'tem_conta' = 'false'::jsonb THEN 'sem_conta' END;
  END IF;
  UPDATE ml.situacoes_rxsync SET consultada_em = now(), situacao = v_sit,
    whatsapp = CASE WHEN v_ok AND v_clinica AND jsonb_typeof(p_corpo->'whatsapp_conectado') = 'boolean' THEN (p_corpo->>'whatsapp_conectado')::boolean END,
    em_dia = CASE WHEN v_ok AND v_clinica AND p_corpo->>'cobranca' IN ('em_dia', 'atrasada') THEN p_corpo->>'cobranca' = 'em_dia' END,
    em_uso = CASE WHEN v_ok AND v_clinica AND p_corpo->>'ultima_mensagem_ha_dias' ~ '^\d{1,5}$' THEN (p_corpo->>'ultima_mensagem_ha_dias')::integer < 14 END
  WHERE contato_id = p_contato;
  RETURN CASE WHEN v_sit IS NOT NULL THEN 'guardada' WHEN v_ok OR p_codigo IN (404, 503) THEN 'sem_resposta' ELSE 'erro' END;
END
$fn$;
COMMENT ON FUNCTION ml.guardar_situacao(bigint, text, integer, jsonb) IS 'A resposta da RXSync vira uma chave fixa na ml.situacoes_rxsync (DEC-530): só do código perguntado; 404, 503 e fora do contrato ficam desconhecidos; 429, 5xx e sem resposta tentam de novo.';
REVOKE ALL ON FUNCTION ml.guardar_situacao(bigint, text, integer, jsonb) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.rxsync_resposta(p_id text, p_ref text, p_codigo integer, p_corpo jsonb)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v text; x record;
BEGIN
  IF COALESCE(p_id, '') !~ '^s?[0-9]{1,18}$' THEN RETURN 'ignorado'; END IF;
  IF p_id LIKE 's%' THEN
    v := ml.guardar_situacao(substr(p_id, 2)::bigint, p_ref, p_codigo, p_corpo);
  ELSE
    v := ml.estado_rxsync_resultado(p_id::bigint, p_codigo, p_corpo);
  END IF;
  -- A mesma resposta serve aos outros contatos com o mesmo código, também os já respondidos: a nova vale mais.
  FOR x IN SELECT s.contato_id FROM ml.situacoes_rxsync s WHERE ml.codigo_na_rxsync(s.contato_id) = p_ref AND (p_id <> 's' || s.contato_id) ORDER BY 1 LOOP
    PERFORM ml.guardar_situacao(x.contato_id, p_ref, p_codigo, p_corpo);
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.rxsync_resposta(text, text, integer, jsonb) IS 'Workflow 97 (DEC-439, DEC-530): a resposta de uma pergunta; o id "s" é o da situação, e o número, o do caso (ml.estado_rxsync_resultado).';
REVOKE ALL ON FUNCTION ml.rxsync_resposta(text, text, integer, jsonb) FROM PUBLIC;

-- ---------- 4. O que a situação desmente ----------
CREATE OR REPLACE FUNCTION ml.concluiu_o_cadastro(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.contatos x ON x.numero_hmac = k.numero_hmac
                   JOIN ml.origens_do_contato o ON o.contato_id = x.id AND o.marca = 'rxsync' AND o.evento = 'ficha.concluida'
                 WHERE k.id = p_contato);
$fn$;
COMMENT ON FUNCTION ml.concluiu_o_cadastro(bigint) IS 'Se a RXSync já avisou que esta pessoa concluiu o cadastro (o evento ficha.concluida); isso não envelhece (DEC-530).';
REVOKE ALL ON FUNCTION ml.concluiu_o_cadastro(bigint) FROM PUBLIC;

-- p_feitos: quantas mensagens deste caso já saíram antes desta. Quem pediu a demonstração ou fez o mini teste recebe a
-- primeira mesmo com conta (o site prometeu o contato); a segunda e a terceira, não.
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
    WHEN p_gatilho = 'onboarding.parado' THEN s.situacao NOT IN ('sem_conta', 'aguardando_dados', 'tem_conta', p_detalhe->>'etapa')
    WHEN p_gatilho = 'teste.acabando' THEN s.situacao IN ('aguardando_dados', 'em_implantacao', 'no_ar', 'contratou', 'encerrada', 'cancelou')
    WHEN p_gatilho = 'whatsapp.caiu' THEN s.whatsapp IS TRUE OR s.situacao IN ('encerrada', 'cancelou')
    WHEN p_gatilho = 'cliente.golive' THEN s.situacao IN ('aguardando_dados', 'teste_vencido', 'suspensa', 'encerrada', 'cancelou')
    WHEN p_gatilho = 'cliente.parou' THEN s.em_uso IS TRUE OR s.situacao IN ('encerrada', 'cancelou')
    WHEN p_gatilho = 'cobranca.atrasada' THEN s.em_dia IS TRUE END
  FROM ml.situacoes_rxsync s
  WHERE s.contato_id = p_contato AND ml.situacao_vale(s.contato_id, s.consultada_em) AND ml.touch_point_ligado('rxsync.estado')), false);
$fn$;
COMMENT ON FUNCTION ml.caso_desmentido(text, jsonb, integer, bigint) IS 'Se a situação de agora desmente o motivo do caso (DEC-530, trava 162); desconhecida ou velha, não desmente nada.';
REVOKE ALL ON FUNCTION ml.caso_desmentido(text, jsonb, integer, bigint) FROM PUBLIC;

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
  FROM ml.situacoes_rxsync s
  WHERE s.contato_id = r.contato_id AND r.marca = 'rxsync' AND r.estado IN ('esperando', 'ativa') AND r.proximo_em <= now()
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
         CASE WHEN u.situacao IN ('encerrada', 'cancelou') THEN 'Os retornos pararam: a RXSync diz que a conta foi encerrada' ELSE 'Os retornos pararam: a RXSync diz que já é cliente' END
  FROM u JOIN ml.contatos k ON k.id = u.contato_id;
END
$fn$;
COMMENT ON FUNCTION ml.parar_pela_situacao() IS 'Para os casos vencidos que a situação de agora desmente e os retornos de quem já contratou ou já cancelou, sem mensagem (DEC-530, trava 162).';
REVOKE ALL ON FUNCTION ml.parar_pela_situacao() FROM PUBLIC;

-- O aviso da própria RXSync há menos de 2 horas também é situação de agora.
CREATE OR REPLACE FUNCTION ml.aviso_recente_da_rxsync(p_contato bigint, p_gatilhos text[])
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.retomadas r WHERE r.contato_id = p_contato AND r.marca = 'rxsync' AND r.gatilho = ANY (p_gatilhos)
                   AND r.evento_em > now() - interval '2 hours' AND r.motivo IS DISTINCT FROM 'resolvido');
$fn$;
COMMENT ON FUNCTION ml.aviso_recente_da_rxsync(bigint, text[]) IS 'Se a RXSync avisou um destes casos há menos de 2 horas, sem que ele tenha se resolvido (DEC-530).';
REVOKE ALL ON FUNCTION ml.aviso_recente_da_rxsync(bigint, text[]) FROM PUBLIC;

-- O que cada texto afirma da clínica com quem ela fala, frase por frase: cadastro, acabando, acabou, whatsapp, no_ar, sem_plano,
-- cancelou. Só o que já aconteceu ("você ainda não contratou", "vi que você cancelou"). Não conta: a explicação do produto ("o
-- teste termina em 7 dias"), o que não precisa ser feito, o que é de um paciente, o que vem depois de "quando" e "se" e a
-- pergunta que não afirma ("seu teste já acabou?").
CREATE OR REPLACE FUNCTION ml.afirma_da_clinica(p_texto text)
RETURNS text[]
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v text[] := '{}'; v_frase text; f text; v_viu boolean;
  -- "vi que", "notei que": quem escreve diz que olhou.
  c_viu   constant text := '(vi|vimos|notei|notamos|percebi|percebemos|reparei|reparamos|soube|soubemos|consta|parece) (aqui |agora )?que';
  c_voce  constant text := '(voce|voces|vc|vcs|a clinica|sua clinica)';
  c_cad   constant text := '(cadastro|ficha|formulario|implantacao)';
BEGIN
  FOR v_frase IN SELECT x[1] FROM regexp_matches(ml.simplificar(COALESCE(p_texto, '')), '[^.!?;\n]+[.!?;\n]*', 'g') x LOOP
    -- A condição sai, até a vírgula; sem vírgula, até o fim da frase.
    f := regexp_replace(v_frase, '(^|[^a-z])(quando|se|caso|sempre que|enquanto|mesmo que) [^,:]*', ' , ', 'g');
    f := ' ' || btrim(regexp_replace(f, '[^a-z0-9,?]+', ' ', 'g')) || ' ';
    v_viu := f ~ (' ' || c_viu || ' ');
    -- A pergunta simples não afirma; a que vem depois de "vi que" ou de uma vírgula, sim ("você não terminou, posso ajudar?").
    CONTINUE WHEN f ~ '\?' AND NOT v_viu AND f !~ '[a-z0-9] ?,[^,?]*\?';
    f := regexp_replace(regexp_replace(f, '[,?]+', ' ', 'g'), ' +', ' ', 'g');
    f := replace(f, ' mini teste ', ' minitest ');
    IF f ~ (' (nao|nem) ([a-z]+ )?(terminou|terminaram|concluiu|concluiram|finalizou|finalizaram|completou|completaram) ([a-z]+ ){0,2}' || c_cad || ' ')
       OR f ~ (' (o|a|seu|sua|teu|tua) ' || c_cad || ' ([a-z]+ ){0,2}(ficou|esta|ta|continua|parou) ([a-z]+ ){0,2}(parad[oa]|incomplet[oa]|pela metade|no meio|pendente) ')
       OR f ~ (' ' || c_cad || ' ([a-z]+ ){0,3}nao (foi|esta|ta|ficou) ([a-z]+ )?(concluid[oa]|finalizad[oa]|terminad[oa]|complet[oa]|pront[oa]) ')
       OR f ~ (' (comecou|comecaram|iniciou|iniciaram|abriu) ([a-z]+ ){0,3}' || c_cad || ' ([a-z]+ ){0,8}(nao|parou|pararam|sem) ')
       OR (f ~ (' ' || c_cad || ' ') AND f ~ ' nao ([a-z]+ )?(chegou|chegaram|conseguiu|conseguiram) ([a-z]+ ){0,2}(terminar|concluir|finalizar|completar) ')
       OR f ~ (' ' || c_cad || ' ([a-z]+ ){0,3}(em aberto|sem terminar|sem concluir) ')
       OR f ~ (' (parou|pararam|deixou|deixaram) ([a-z]+ ){0,3}' || c_cad || ' ')
       OR (f ~ (' (faltou|falta|faltando) ([a-z]+ ){0,4}' || c_cad || ' ') AND f !~ ' nao (faltou|falta|esta faltando|ta faltando) ') THEN v := v || 'cadastro'::text; END IF;
    IF f ~ ' (seu|teu) teste ([a-z]+ )?vai ate '
       OR f ~ ' (seu|teu) teste ([a-z0-9]+ ){0,4}(acaba|termina|vence|expira|acabando|terminando|vencendo) '
       OR f ~ ' o teste ([a-z]+ ){0,3}(esta|ta) (acabando|terminando|vencendo|quase no fim) '
       OR f ~ ' o teste ([a-z]+ ){0,3}(acaba|termina|vence|expira) ([a-z]+ )?(hoje|amanha|segunda|terca|quarta|quinta|sexta|sabado|domingo) '
       OR f ~ ' (falta|faltam|resta|restam) ([a-z0-9]+ ){0,4}(seu|teu) teste ' THEN v := v || 'acabando'::text; END IF;
    IF f ~ ' (o|seu|teu) teste ([a-z]+ ){0,3}(acabou|terminou|venceu|expirou|encerrou) ' THEN v := v || 'acabou'::text; END IF;
    IF f ~ ' (o|a|seu|sua) (whatsapp|conexao|numero) ([a-z]+ ){0,4}(caiu|desconectou|desconectad[oa]|(esta|ta|ficou) fora do ar) '
       OR f ~ (' (whatsapp|numero|' || c_voce || '|que) ([a-z]+ ){0,3}nao ([a-z]+ ){0,2}(conectou|conectaram|conectad[oa]|reconectou|reconectaram) ')
       OR (f ~ ' (faltou|falta|faltando) ([a-z]+ ){0,2}(conectar|reconectar) ' AND f !~ ' nao (faltou|falta) ')
       OR f ~ ' (clinica|voces?|whatsapp|assistente) ([a-z]+ ){0,2}(esta|ta|ficou|continua) sem (conexao|o whatsapp|whatsapp) ' THEN v := v || 'whatsapp'::text; END IF;
    IF f ~ ' (sua assistente|assistente da clinica|assistente de voces|sua clinica|a clinica|voces?) ([a-z]+ )?(esta|estao|ta|tao|continua|ficou|entrou|entraram) ([a-z]+ ){0,2}(no ar|funcionando) '
       OR f ~ ' assistente ja (esta|ta|entrou) ([a-z]+ )?(no ar|funcionando) ' THEN v := v || 'no_ar'::text; END IF;
    IF f !~ ' (quem|gente|clinicas) ' AND (f ~ (' ' || c_voce || ' ([a-z]+ ){0,2}nao ([a-z]+ )?(contratou|contrataram|assinou|assinaram) ')
       OR (v_viu AND f ~ ' que ([a-z]+ )?nao ([a-z]+ )?(contratou|contrataram|assinou|assinaram) ')) THEN v := v || 'sem_plano'::text; END IF;
    IF f !~ ' (cancelou|cancelaram) ([a-z]+ )?(consulta|consultas|horario|agendamento|sessao|atendimento) '
       AND (f ~ (' ' || c_voce || ' ([a-z]+ ){0,2}(cancelou|cancelaram) ') OR (v_viu AND f ~ ' que (ja )?(cancelou|cancelaram) ')
            OR f ~ ' (sua|a) (conta|assinatura) ([a-z]+ ){0,2}cancelada ' OR f ~ ' (seu|o) plano ([a-z]+ ){0,2}cancelado ') THEN v := v || 'cancelou'::text; END IF;
  END LOOP;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.afirma_da_clinica(text) IS 'As situações que o texto afirma da clínica com quem ela fala (DEC-530): só o que já aconteceu; a explicação do produto, a condição e a pergunta não contam.';
REVOKE ALL ON FUNCTION ml.afirma_da_clinica(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.texto_desdiz_a_situacao(p_texto text, p_contato bigint)
RETURNS boolean
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE s ml.situacoes_rxsync; a text; v_ok boolean;
BEGIN
  IF NOT ml.touch_point_ligado('rxsync.estado') OR NOT ml.contato_da_rxsync(p_contato) THEN RETURN false; END IF;
  SELECT * INTO s FROM ml.situacoes_rxsync x WHERE x.contato_id = p_contato AND ml.situacao_vale(x.contato_id, x.consultada_em);
  FOREACH a IN ARRAY ml.afirma_da_clinica(p_texto) LOOP
    -- Confirmada agora; desconhecida, só o que a RXSync avisou há menos de 2 horas.
    v_ok := CASE a
      WHEN 'cadastro' THEN COALESCE(s.situacao IN ('sem_conta', 'aguardando_dados', 'tem_conta'), ml.aviso_recente_da_rxsync(p_contato, ARRAY['ficha.iniciada', 'onboarding.parado']))
                           AND NOT (ml.concluiu_o_cadastro(p_contato) AND ml.simplificar(p_texto) ~ '(cadastro|ficha)')
      WHEN 'acabando' THEN COALESCE(s.situacao = 'em_teste', ml.aviso_recente_da_rxsync(p_contato, ARRAY['teste.acabando']))
      WHEN 'acabou' THEN COALESCE(s.situacao = 'teste_vencido', false)
      WHEN 'whatsapp' THEN CASE WHEN s.situacao IS NULL THEN ml.aviso_recente_da_rxsync(p_contato, ARRAY['whatsapp.caiu', 'onboarding.parado']) ELSE COALESCE(NOT s.whatsapp, false) END
      WHEN 'no_ar' THEN COALESCE(s.situacao IN ('no_ar', 'em_teste') AND s.whatsapp IS NOT FALSE, ml.aviso_recente_da_rxsync(p_contato, ARRAY['cliente.golive']))
      WHEN 'sem_plano' THEN COALESCE(s.situacao NOT IN ('em_implantacao', 'no_ar', 'contratou'), false)
      WHEN 'cancelou' THEN COALESCE(s.situacao = 'cancelou', ml.aviso_recente_da_rxsync(p_contato, ARRAY['cliente.cancelamento'])) END;
    IF NOT v_ok THEN RETURN true; END IF;
  END LOOP;
  RETURN false;
END
$fn$;
COMMENT ON FUNCTION ml.texto_desdiz_a_situacao(text, bigint) IS 'Se o texto afirma uma situação da clínica que a RXSync não confirmou agora (DEC-530, trava 162); desconhecida ou velha, nenhuma afirmação passa.';
REVOKE ALL ON FUNCTION ml.texto_desdiz_a_situacao(text, bigint) FROM PUBLIC;

-- ---------- 5. A mensagem na hora de sair ----------
CREATE OR REPLACE FUNCTION ml.iniciativa_na_rxsync(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT m.direcao = 'saida' AND m.tipo = 'texto' AND NOT m.liberada_pelo_jean AND NOT ml.continua_parte(m.id)
                     AND ml.contato_da_rxsync(m.contato_id)
                     AND CASE WHEN m.lote_id IS NOT NULL THEN l.tipo IN ('primeiro', 'retomada')
                              -- Sem marca nenhuma, é o lembrete quando ela já escreveu antes e a pessoa não.
                              ELSE m.iniciativa IS NOT NULL OR m.retorno OR (NOT ml.responde_a_quem_escreveu(m.id)
                                AND EXISTS (SELECT 1 FROM ml.mensagens a WHERE a.contato_id = m.contato_id AND a.direcao = 'saida' AND a.estado = 'enviada' AND a.id < m.id)) END
                   FROM ml.mensagens m LEFT JOIN ml.lotes l ON l.id = m.lote_id WHERE m.id = p_mensagem), false);
$fn$;
COMMENT ON FUNCTION ml.iniciativa_na_rxsync(bigint) IS 'Se a mensagem é iniciativa dela com um contato da RXSync: a retomada, o caso, o retorno, o lembrete e o lote; nunca a resposta, o recado nem o que o Jean soltou (DEC-530).';
REVOKE ALL ON FUNCTION ml.iniciativa_na_rxsync(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.conferir_situacao(p_mensagem bigint)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; r ml.retomadas; v_texto text;
BEGIN
  IF NOT ml.touch_point_ligado('rxsync.estado') OR NOT ml.iniciativa_na_rxsync(p_mensagem) THEN RETURN 'ok'; END IF;
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  -- O texto aprovado (DEC-531) que já saiu com a RXSync confirmando há até 45 minutos: vale a confirmação dele, que é pelo
  -- código da clínica da vez, e só uma situação mais nova o desmente.
  SELECT * INTO r FROM ml.retomadas x WHERE x.texto_fixo_mensagem = COALESCE(m.parte_de, m.id);
  IF FOUND AND r.texto_fixo IN ('conta_sem_whatsapp', 'teste_acabando') AND r.estado_rxsync = 'seguir' AND r.texto_fixo_perguntado_em > now() - interval '45 minutes' THEN
    RETURN CASE WHEN ml.caso_desmentido(CASE r.texto_fixo WHEN 'conta_sem_whatsapp' THEN 'onboarding.parado' ELSE 'teste.acabando' END, '{}', 0, m.contato_id)
                THEN 'desmente' ELSE 'ok' END;
  END IF;
  PERFORM ml.pedir_situacao(m.contato_id);
  IF NOT ml.situacao_pronta(m.contato_id) THEN RETURN 'esperar'; END IF;
  IF m.iniciativa IN ('retomada', 'cobranca') THEN
    SELECT * INTO r FROM ml.retomadas x WHERE x.contato_id = m.contato_id AND x.passo > 0 AND x.ultima_vez_em <= m.criada_em
    ORDER BY x.ultima_vez_em DESC, x.id DESC LIMIT 1;
    IF FOUND AND ml.caso_desmentido(r.gatilho, r.detalhe, r.passo - 1, m.contato_id) THEN RETURN 'desmente'; END IF;
  END IF;
  -- As partes são conferidas juntas, como a pessoa lê.
  SELECT string_agg(x.texto, ' ' ORDER BY x.id) INTO v_texto FROM ml.mensagens x
  WHERE x.id = COALESCE(m.parte_de, m.id) OR x.parte_de = COALESCE(m.parte_de, m.id);
  RETURN CASE WHEN ml.texto_desdiz_a_situacao(v_texto, m.contato_id) THEN 'texto' ELSE 'ok' END;
END
$fn$;
COMMENT ON FUNCTION ml.conferir_situacao(bigint) IS 'Na hora de sair (DEC-530, trava 162): ok, esperar (a pergunta à RXSync, no máximo 15 minutos), desmente (o motivo do caso acabou) ou texto (a mensagem afirma o que a situação não confirma).';
REVOKE ALL ON FUNCTION ml.conferir_situacao(bigint) FROM PUBLIC;

-- A mensagem que caiu pelo texto não gasta a vez: ela escreve outra depois, com a situação certa.
CREATE OR REPLACE FUNCTION ml.devolver_a_vez(p_mensagem bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; r ml.retomadas;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  -- O texto aprovado (DEC-531) espera 1 hora e pergunta de novo, no caminho dele: a hora mora na texto_fixo_em, nunca no
  -- proximo_em, que é o do caminho da IA.
  SELECT * INTO r FROM ml.retomadas x WHERE x.texto_fixo_mensagem = COALESCE(m.parte_de, m.id) FOR UPDATE;
  IF FOUND THEN
    BEGIN
      UPDATE ml.retomadas SET passo = 0, estado = 'ativa', motivo = NULL, acabou_em = NULL, texto_fixo_mensagem = NULL,
        texto_fixo_em = now() + interval '1 hour', texto_fixo_perguntado_em = NULL, estado_rxsync = NULL
      WHERE id = r.id AND estado = 'fim' AND motivo = 'tres_contatos';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    RETURN;
  END IF;
  IF m.retorno THEN
    -- O retorno não conta como feito; o próximo dia útil, para não escrever o mesmo a cada meia hora.
    WITH u AS (
      UPDATE ml.relacoes x SET retorno_em = ml.somar_dias_uteis(now(), 1)
      WHERE x.contato_id = m.contato_id AND x.aberta AND NOT x.retornos_parados AND x.retorno_em <= now() RETURNING x.id, x.pessoa_id)
    INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
    SELECT u.pessoa_id, u.id, k.missao_id, 'ela', 'retorno', 'O retorno não saiu, porque a situação na RXSync o desmentia; fica para o próximo dia útil'
    FROM u JOIN ml.contatos k ON k.id = m.contato_id;
  ELSIF m.iniciativa = 'retomada' THEN
    SELECT * INTO r FROM ml.retomadas x WHERE x.contato_id = m.contato_id AND x.passo > 0 AND x.ultima_vez_em <= m.criada_em
    ORDER BY x.ultima_vez_em DESC, x.id DESC LIMIT 1 FOR UPDATE;
    IF FOUND AND r.texto_fixo IS NULL AND (r.estado = 'ativa' OR (r.estado = 'fim' AND r.motivo = 'tres_contatos')) THEN
      BEGIN
        UPDATE ml.retomadas SET passo = passo - 1, estado = 'ativa', motivo = NULL, acabou_em = NULL,
          proximo_em = CASE WHEN gatilho = 'whatsapp.caiu' THEN now() + interval '1 hour' ELSE ml.somar_dias_uteis(now(), 1) END
        WHERE id = r.id;
      -- Outra vez do contato já abriu: fica com ela.
      EXCEPTION WHEN unique_violation THEN NULL;
      END;
    END IF;
  END IF;
END
$fn$;
COMMENT ON FUNCTION ml.devolver_a_vez(bigint) IS 'A mensagem que a conferência do texto tirou da fila não conta: o retorno fica para o próximo dia útil, e a vez da retomada volta, dentro do prazo do caso (DEC-530).';
REVOKE ALL ON FUNCTION ml.devolver_a_vez(bigint) FROM PUBLIC;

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
  -- O que nunca pode sair, com o motivo (a ml.motivo_de_descarte, a mesma do comando do Jean; DEC-512).
  v_descartar := ml.motivo_de_descarte(m.id);
  SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF m.lote_id IS NOT NULL THEN SELECT * INTO l FROM ml.lotes WHERE id = m.lote_id; END IF;
  IF v_descartar IS NOT NULL THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = v_descartar WHERE id = m.id;
    RETURN jsonb_build_object('liberar', false, 'motivo', v_descartar);
  END IF;
  -- Fica na fila (trava 7, a pausa e o horário).
  IF m.lote_id IS NOT NULL AND NOT l.liberado THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'lote_nao_liberado'); END IF;
  -- A cerca pausada pelo Jean (DEC-518, trava 153): a abertura, o retorno e o resto que é iniciativa dela esperam na
  -- fila; a resposta a quem escreveu e o recado do Jean seguem.
  IF mi.da_empresa AND ml.cerca_so_responde(mi.frente_id) AND COALESCE(l.tipo, '') <> 'recado'
     AND NOT ml.responde_a_quem_escreveu(m.id) THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'cerca_pausada');
  END IF;
  -- Quem escreveu antes de a abertura sair e já teve resposta dela (na pausa, isso leva dias): a abertura não sai mais.
  IF mi.da_empresa AND COALESCE(l.tipo, '') = 'primeiro' AND m.parte_de IS NULL
     AND EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = k.id AND s.id > m.id AND s.estado IN ('na_fila', 'enviada')
                   AND ml.responde_a_quem_escreveu(s.id)) THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'ja_em_conversa' WHERE id = m.id;
    RETURN jsonb_build_object('liberar', false, 'motivo', 'ja_em_conversa');
  END IF;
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
  -- Os dias em que ela não toma a iniciativa (DEC-521, trava 154): fica na fila até o próximo dia.
  IF ml.espera_o_dia(m.id) THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'dia_sem_iniciativa'); END IF;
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
  -- A situação da clínica agora (DEC-530, trava 162), por último, para perguntar só do que vai sair. A que a IA escreveu e a
  -- situação desmente só sai da fila; a do lote, que o Jean aprovou, fica retida com o aviso (a ml.separar_abertura).
  v_descartar := ml.conferir_situacao(m.id);
  IF v_descartar = 'esperar' THEN RETURN jsonb_build_object('liberar', false, 'motivo', 'conferindo_situacao'); END IF;
  IF v_descartar IN ('desmente', 'texto') AND m.lote_id IS NULL THEN
    UPDATE ml.mensagens SET estado = 'descartada', motivo = 'situacao_desmente'
    WHERE (id = COALESCE(m.parte_de, m.id) OR parte_de = COALESCE(m.parte_de, m.id)) AND estado = 'na_fila';
    -- A que caiu pelo texto não gasta a vez.
    IF v_descartar = 'texto' THEN PERFORM ml.devolver_a_vez(m.id); END IF;
    RETURN jsonb_build_object('liberar', false, 'motivo', 'situacao_desmente');
  END IF;
  RETURN jsonb_build_object('liberar', true, 'motivo', NULL);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.separar_abertura(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; v_tipo text; v_b text[]; i integer;
BEGIN
  SELECT x.* INTO m FROM ml.mensagens x JOIN ml.lotes l ON l.id = x.lote_id
  WHERE x.id = p_mensagem AND x.estado = 'na_fila' AND x.direcao = 'saida' AND x.parte_de IS NULL AND NOT x.retorno
    AND x.tipo = 'texto' AND l.tipo IN ('primeiro', 'retomada', 'recado');
  IF NOT FOUND THEN RETURN false; END IF;
  SELECT l.tipo INTO v_tipo FROM ml.lotes l WHERE l.id = m.lote_id;
  IF EXISTS (SELECT 1 FROM ml.mensagens p WHERE p.parte_de = m.id) THEN RETURN false; END IF;
  -- A rodada que o Jean aprovou e a situação da clínica desmente fica retida, com o aviso e o "pode" (DEC-530).
  IF v_tipo IN ('primeiro', 'retomada') AND NOT m.liberada_pelo_jean AND ml.texto_desdiz_a_situacao(m.texto, m.contato_id) THEN
    UPDATE ml.mensagens SET estado = 'retida', motivo = 'situacao_desmente' WHERE id = m.id;
    RETURN true;
  END IF;
  v_b := ml.baloes_do_texto(m.texto);
  -- Para fora, um nome só e a marca no feminino, na primeira mensagem e na rodada nova (o recado é o texto do Jean).
  IF v_tipo IN ('primeiro', 'retomada') THEN
    v_b := ARRAY(SELECT ml.nome_e_marca(b) FROM unnest(v_b) WITH ORDINALITY u(b, o) ORDER BY o);
  END IF;
  IF cardinality(v_b) < 2 THEN
    -- Um balão só: sai como veio, com o nome e a marca acertados (o verdadeiro faz a fila ler o texto de novo).
    IF v_tipo IN ('primeiro', 'retomada') AND cardinality(v_b) = 1 AND v_b[1] IS DISTINCT FROM btrim(m.texto) THEN
      UPDATE ml.mensagens SET texto = v_b[1], texto_aprovado = COALESCE(m.texto_aprovado, m.texto) WHERE id = m.id;
      RETURN true;
    END IF;
    RETURN false;
  END IF;
  UPDATE ml.mensagens SET texto = v_b[1], texto_aprovado = COALESCE(m.texto_aprovado, m.texto) WHERE id = m.id;
  FOR i IN 2 .. COALESCE(cardinality(v_b), 0) LOOP
    INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, tipo, estado, parte_de, depois_da_missao)
    VALUES (m.contato_id, m.numero_hmac, m.lote_id, 'saida', v_b[i], m.tipo, 'na_fila', m.id, m.depois_da_missao);
  END LOOP;
  RETURN true;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.aviso_da_retida(p_mensagem bigint, p_motivo text)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; k ml.contatos; v_cab bigint; v_txt text; v_msg text; v_pode boolean := false;
BEGIN
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem;
  IF NOT FOUND THEN RETURN p_motivo; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = m.contato_id;
  v_cab := COALESCE(m.parte_de, m.id);
  SELECT string_agg(x.texto, ' / ' ORDER BY x.id) INTO v_msg FROM ml.mensagens x WHERE x.id = v_cab OR x.parte_de = v_cab;
  -- O motivo em palavras de gente (DEC-346).
  v_txt := CASE p_motivo
    WHEN 'preco_fora_da_tabela' THEN 'porque citava um preço que não está na tabela nem no que você disse'
    WHEN 'desconto' THEN 'porque oferecia um desconto ou uma condição que você não disse'
    WHEN 'valor_na_avx' THEN 'porque dizia um valor da AVX'
    WHEN 'comissao_por_escrito' THEN 'porque falava de comissão por escrito'
    WHEN 'claim_proibido' THEN 'porque tinha uma frase que a marca não diz'
    WHEN 'promessa_de_resultado' THEN 'porque prometia um resultado com número'
    WHEN 'numero_sem_fonte' THEN 'porque citava um número sem fonte'
    WHEN 'fechar_ou_pagar' THEN 'porque falava de fechar ou de pagamento'
    WHEN 'se_diz_humana' THEN 'porque dizia que eu sou uma pessoa, e isso eu não digo'
    WHEN 'emoji' THEN 'porque tinha emoji'
    WHEN 'dado_do_jean' THEN 'porque tinha um dado seu'
    WHEN 'cnpj_ou_cpf' THEN 'porque tinha um CPF ou um CNPJ'
    WHEN 'cita_o_jean' THEN 'porque citava o seu nome numa conversa da marca'
    WHEN 'marcador' THEN 'porque tinha um campo por preencher'
    WHEN 'link_fora_do_arquivo' THEN 'porque tinha um link que não está no conhecimento'
    WHEN 'outra_marca' THEN 'porque falava de outra marca'
    WHEN 'nome_fora_do_dado' THEN 'porque tinha um nome que não está na conversa'
    WHEN 'nome_fora_do_em_nome_de' THEN 'porque tinha um nome que não está na conversa'
    WHEN 'data_fora_do_dado' THEN 'porque tinha uma data que não confere'
    WHEN 'apresentacao_repetida' THEN 'porque eu me apresentaria duas vezes'
    WHEN 'resposta_velha' THEN 'porque era o resto de uma resposta antiga'
    WHEN 'iniciativa_velha' THEN 'porque ficou mais de um dia na fila'
    WHEN 'chamada_velha' THEN 'porque ficou mais de um dia na fila'
    WHEN 'situacao_desmente' THEN 'porque falava da situação da clínica, e a RXSync não confirma isso agora'
    ELSE 'porque a conferência segurou (' || COALESCE(p_motivo, 'sem motivo') || ')' END;
  -- O "pode" solta o que pode sair: não o "sou uma pessoa" nem o emoji (os limites ficam), nem o que já ficou velho.
  IF NOT ml.nao_se_solta(p_motivo)
     AND NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE (x.id = v_cab OR x.parte_de = v_cab) AND x.estado = 'retida' AND ml.nao_se_solta(x.motivo))
     AND EXISTS (SELECT 1 FROM ml.mensagens x WHERE (x.id = v_cab OR x.parte_de = v_cab) AND x.estado = 'retida') THEN
    v_pode := ml.esperar_o_pode('soltar_mensagem', jsonb_build_object('missao_id', k.missao_id::text, 'mensagem_id', v_cab::text));
  END IF;
  RETURN 'para ' || COALESCE(ml.texto_do_aviso(k.nome, 80), 'um contato') || ', ' || v_txt
    || '. A mensagem era esta, ' || COALESCE(ml.texto_do_aviso(v_msg, 300), '(vazia)')
    || CASE WHEN v_pode THEN '. Se puder sair assim, me responda pode'
            WHEN ml.nao_se_solta(p_motivo) THEN '. Essa não sai assim'
            ELSE '. Pelo Projeto, ela sai com o comando de pausa, a ação soltar_mensagem, mensagem ' || v_cab END;
END
$fn$;

-- ---------- 6. O 61: pergunta, para e espera ----------
CREATE OR REPLACE FUNCTION ml.retomadas_a_fazer(p_limite integer)
RETURNS TABLE(retomada_id bigint, acao text, contato_id bigint, missao_id bigint, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; x record; v_txt text; v_fila bigint;
BEGIN
  -- A situação da clínica antes de cada vez (DEC-530, trava 162): pergunta, e para o caso que ela desmente.
  PERFORM ml.pedir_situacoes();
  PERFORM ml.parar_pela_situacao();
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
          WHEN now() > ml.prazo_sem_os_dias_parados(r2.evento_em, ml.prazo_do_caso(r2.gatilho)) THEN 'prazo'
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
    WHERE u.motivo = 'respondeu' AND u.gatilho IN ('cliente.cancelamento', 'cliente.parou') ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    detalhe := (ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, NULL, NULL) || '{"respondeu": true}')::text;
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
        AND k.ativo AND k.pausado_em IS NULL AND mi.estado = 'em_andamento' AND mi.pausada_pela IS NULL
        AND (r.marca <> 'rxsync' OR ml.situacao_pronta(k.id))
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
                          AND r3.gatilho <> 'chat.iniciado')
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
      v_txt := ml.texto_da_cobranca(x.marca, x.detalhe);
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

CREATE OR REPLACE FUNCTION ml.retornos_a_fazer(p_limite integer)
RETURNS TABLE(relacao_id bigint, acao text, contato_id bigint, missao_id bigint)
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
  -- A situação da clínica antes do retorno (DEC-530, trava 162).
  PERFORM ml.pedir_situacoes();
  PERFORM ml.parar_pela_situacao();
  v_hoje := (SELECT count(*) FROM ml.mensagens m WHERE m.retorno AND m.parte_de IS NULL AND m.estado IN ('na_fila', 'enviada')
             AND (m.criada_em AT TIME ZONE 'America/Sao_Paulo')::date = (now() AT TIME ZONE 'America/Sao_Paulo')::date);
  v_resta := LEAST(GREATEST(COALESCE(p_limite, 10), 0), GREATEST(10 - v_hoje, 0));
  RETURN QUERY
  WITH c AS (
    SELECT r.id, k.id AS kid, k.missao_id AS mid, r.etapa, r.ultima_resposta_em,
           r.retornos_feitos >= ml.retornos_maximos(r.id) AS acabou,
           ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now()) AS na_janela,
           -- Quem só pediu a resposta (DEC-312, DEC-327): só o retorno que a pessoa pediu, vencido.
           (NOT ml.so_responder_na_marca(k.id)
            OR EXISTS (SELECT 1 FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(k.id) AND p.para_em <= now())) AS pode
    FROM ml.relacoes r
    JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos
    JOIN ml.contatos k ON k.id = r.contato_id
    JOIN ml.missoes mi ON mi.id = k.missao_id
    -- Na prospecção encerrada (DEC-434, DEC-437), o fim não espera a data de um retorno que não vem mais: vem depois da
    -- janela de silêncio de sempre, contada da última mensagem (trava 52).
    WHERE r.aberta AND (r.retorno_em <= now() OR ml.fim_da_prospeccao_encerrada(r.id)) AND NOT r.retornos_parados
      -- Quem espera o Jean (precisa do Jean, quer fechar) não recebe retorno: o silêncio é dele.
      AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pessoa_id = r.pessoa_id
      AND mi.estado <> 'pausada' AND mi.pausada_pela IS NULL
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      -- Só um robô respondeu, neste contato ou em outro da pessoa (DEC-370): nada mais a frio.
      AND NOT ml.so_robo_na_pessoa(k.id)
      -- O número numa outra missão aberta: a conversa é a dela, e o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id)
      -- Algo dela ainda na fila: o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
  )
  (SELECT c.id, 'fim'::text, c.kid, c.mid FROM c WHERE c.acabou ORDER BY c.id)
  UNION ALL
  (SELECT c.id, 'retorno'::text, c.kid, c.mid FROM c WHERE NOT c.acabou AND c.na_janela AND c.pode AND ml.situacao_pronta(c.kid)
     -- Os dias sem iniciativa (DEC-521, trava 154): o que venceu espera o próximo dia, com o mesmo limite de 10.
     AND NOT ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date)
   ORDER BY ml.ordem_da_etapa(c.etapa) DESC, c.ultima_resposta_em DESC NULLS LAST, c.id
   LIMIT v_resta);
END
$fn$;

-- ---------- 7. O que a IA lê ----------
CREATE OR REPLACE FUNCTION ml.situacao_para_a_ia(p_contato bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_contato IS NULL OR NOT ml.touch_point_ligado('rxsync.estado') OR NOT ml.contato_da_rxsync(p_contato) THEN NULL
    ELSE jsonb_strip_nulls(jsonb_build_object(
      'situacao', COALESCE((SELECT s.situacao FROM ml.situacoes_rxsync s WHERE s.contato_id = p_contato AND ml.situacao_vale(s.contato_id, s.consultada_em)), 'desconhecida'),
      'whatsapp', (SELECT s.whatsapp FROM ml.situacoes_rxsync s WHERE s.contato_id = p_contato AND ml.situacao_vale(s.contato_id, s.consultada_em) AND s.situacao IS NOT NULL),
      'cadastro_concluido', CASE WHEN ml.concluiu_o_cadastro(p_contato) THEN true END,
      'aviso_recente', CASE WHEN ml.aviso_recente_da_rxsync(p_contato, ARRAY['ficha.iniciada', 'onboarding.parado', 'teste.acabando', 'whatsapp.caiu', 'cliente.golive', 'cliente.cancelamento', 'cliente.parou']) THEN true END)) END;
$fn$;
COMMENT ON FUNCTION ml.situacao_para_a_ia(bigint) IS 'A situação do contato da RXSync para o 21, na iniciativa dela: só chaves fixas nossas, nunca a resposta da RXSync; vazio fora da RXSync ou com o rxsync.estado desligado (DEC-530).';
REVOKE ALL ON FUNCTION ml.situacao_para_a_ia(bigint) FROM PUBLIC;
