-- 194_empresa_sozinha.sql — A empresa de agentes trabalhando sozinha, como o Jean decidiu em 14/12/2026 (DEC-418,
-- trava 126; muda a DEC-218 e completa a DEC-210 e a DEC-242).
-- Quem usa: o 74 (a ml.bora_trabalhar), o 78 (a ml.lote_do_dia) e o 22 (a ml.reservar_envio).
-- Pode rodar de novo: sim. ALTER ... IF NOT EXISTS / DROP NOT NULL, CREATE TABLE IF NOT EXISTS, CREATE OR REPLACE.
-- Apaga dado: não.
--
-- O que é: em 3 partes.
--   1. Sem o teste de legítimo interesse na cerca: o nicho não precisa mais do teste em docs/juridico/ para entrar numa
--      frente. A ml.testes_li continua como a lista dos nichos da empresa (as frentes, os leads e as buscas apontam para
--      ela), com a versão e o documento do teste opcionais; o lead novo guarda a versão só se o nicho tiver uma. O
--      registro da origem de cada contato (art. 37: a origem, a data e a base legal) continua igual.
--   2. A cota de abordagens novas: no máximo 15 primeiras mensagens por dia (a um contato novo, da empresa), 5 em cada
--      um de 3 horários (manhã, das 8h às 12h; tarde, das 12h às 16h; fim da tarde, das 16h às 19h), só de segunda a
--      sexta. O banco conta na hora de reservar o envio (a ml.reservar_envio, antes de cada primeira mensagem); o que
--      não sai num horário fica na fila e não aumenta a cota do seguinte. As respostas, os retornos e os recados não
--      entram na conta.
--   3. A abertura por nicho: cada nicho usa só a abertura testada dele, a do roteiro do nicho que o Jean aprovou
--      (ml.roteiros, DEC-105) e que já saiu pelo menos uma vez numa prospecção; a ml.lote_do_dia usa a dela no lugar das
--      aberturas da cerca, e nicho sem abertura testada não recebe abordagem. A cerca não leva mais aberturas.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O nicho sem o teste de legítimo interesse ----------
ALTER TABLE ml.testes_li ALTER COLUMN versao DROP NOT NULL;
ALTER TABLE ml.testes_li ALTER COLUMN arquivo DROP NOT NULL;
ALTER TABLE ml.testes_li ADD COLUMN IF NOT EXISTS roteiro_nicho text CHECK (length(roteiro_nicho) BETWEEN 1 AND 120);
COMMENT ON TABLE  ml.testes_li IS 'Os nichos da empresa de agentes (as frentes, os leads e as buscas apontam para cá). Desde a DEC-418, o teste de legítimo interesse do nicho é opcional: o nicho entra pela cerca com a abertura testada dele.';
COMMENT ON COLUMN ml.testes_li.versao IS 'A versão do teste de legítimo interesse (AAAA-MM-vN), se o nicho tiver um; opcional desde a DEC-418.';
COMMENT ON COLUMN ml.testes_li.arquivo IS 'O documento do teste no repositório, se houver; opcional desde a DEC-418.';
COMMENT ON COLUMN ml.testes_li.roteiro_nicho IS 'O nicho do roteiro (ml.roteiros.nicho, como o Jean disse) cuja abertura testada o nicho usa (DEC-418); vazio, o roteiro de mesma chave.';
ALTER TABLE ml.leads ALTER COLUMN teste_versao DROP NOT NULL;
COMMENT ON COLUMN ml.leads.teste_versao IS 'A versão do teste de legítimo interesse do nicho na busca, se houver (opcional desde a DEC-418). A origem, a data e a base legal continuam no registro.';

-- A chave de um nicho: minúsculas, sem acento, só letras e "_" (a forma da ml.testes_li.nicho).
CREATE OR REPLACE FUNCTION ml.chave_do_nicho(p text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN length(k) BETWEEN 2 AND 40 THEN k END
  FROM (SELECT btrim(left(btrim(regexp_replace(
           translate(lower(btrim(COALESCE(p, ''))), 'áàâãäéèêëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc'),
           '[^a-z]+', '_', 'g'), '_'), 40), '_') AS k) x;
$fn$;
COMMENT ON FUNCTION ml.chave_do_nicho(text) IS 'A chave do nicho (DEC-418): minúsculas, sem acento, só letras e "_", até 40 letras; "Psicólogas" vira psicologas.';
REVOKE ALL ON FUNCTION ml.chave_do_nicho(text) FROM PUBLIC;

-- ---------- 3. A abertura testada de um nicho ----------
-- O roteiro do nicho no negócio dele (a última versão, a que vale, DEC-105), só se ele já saiu: alguma primeira
-- mensagem com ele foi enviada numa prospecção. As duas aberturas (a A e, se houver, a B) passam pela ml.abertura_vale.
-- Devolve o roteiro (para a missão) ou nada: sem abertura testada, o nicho não recebe abordagem.
CREATE OR REPLACE FUNCTION ml.abertura_do_nicho(p_nicho text)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE t ml.testes_li; ro ml.roteiros;
BEGIN
  SELECT * INTO t FROM ml.testes_li WHERE nicho = p_nicho;
  IF NOT FOUND THEN RETURN NULL; END IF;
  SELECT r.* INTO ro FROM ml.roteiros r
  WHERE r.negocio = t.negocio
    AND (CASE WHEN t.roteiro_nicho IS NOT NULL THEN r.nicho = t.roteiro_nicho ELSE ml.chave_do_nicho(r.nicho) = t.nicho END)
  ORDER BY r.id DESC LIMIT 1;
  IF NOT FOUND THEN RETURN NULL; END IF;
  -- Testada: a versão que vale já saiu pelo menos uma vez, numa primeira mensagem enviada.
  IF NOT EXISTS (SELECT 1 FROM ml.missoes mi JOIN ml.lotes l ON l.missao_id = mi.id AND l.tipo = 'primeiro'
                 JOIN ml.mensagens m ON m.lote_id = l.id AND m.estado = 'enviada'
                 WHERE mi.roteiro_id = ro.id) THEN
    RETURN NULL;
  END IF;
  IF ml.abertura_vale(ro.abertura_a) IS NOT NULL OR (ro.abertura_b IS NOT NULL AND ml.abertura_vale(ro.abertura_b) IS NOT NULL) THEN
    RETURN NULL;
  END IF;
  RETURN jsonb_build_object('roteiro_id', ro.id, 'nicho', ro.nicho, 'versao', ro.versao,
    'abertura_a', ro.abertura_a, 'abertura_b', ro.abertura_b, 'objecoes', ro.objecoes, 'quando_chamar', ro.quando_chamar);
END
$fn$;
COMMENT ON FUNCTION ml.abertura_do_nicho(text) IS 'A abertura testada do nicho (DEC-418, trava 126): o roteiro que vale do nicho, no negócio dele, só se já saiu numa primeira mensagem e as aberturas passam na ml.abertura_vale; senão, nada (o nicho não recebe abordagem). Uma abertura de um nicho nunca vai a outro.';
REVOKE ALL ON FUNCTION ml.abertura_do_nicho(text) FROM PUBLIC;

-- ---------- 2. A cota de abordagens novas ----------
CREATE TABLE IF NOT EXISTS ml.abordagens (
  mensagem_id bigint      PRIMARY KEY,
  dia         date        NOT NULL,
  horario     text        NOT NULL CHECK (horario IN ('manha', 'tarde', 'fim_da_tarde')),
  contada_em  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS abordagens_dia ON ml.abordagens (dia, horario);
COMMENT ON TABLE  ml.abordagens IS 'Cada primeira mensagem da empresa a um contato novo, contada na hora de reservar o envio (DEC-418, trava 126): no máximo 5 por horário, 15 por dia. Só números, sem texto nem contato.';
COMMENT ON COLUMN ml.abordagens.mensagem_id IS 'A mensagem (a primeira, do lote primeiro de uma missão da empresa); a mesma mensagem conta uma vez só.';
COMMENT ON COLUMN ml.abordagens.dia IS 'O dia de Brasília.';
COMMENT ON COLUMN ml.abordagens.horario IS 'O horário do dia: manha (8h às 12h), tarde (12h às 16h) ou fim_da_tarde (16h às 19h).';
COMMENT ON COLUMN ml.abordagens.contada_em IS 'Quando foi contada.';

-- O horário de abordagem da hora de Brasília: só de segunda a sexta, das 8h às 19h, a janela padrão da cerca
-- (DEC-263) partida em 3; fora disso, nada (nenhuma abordagem nova).
CREATE OR REPLACE FUNCTION ml.horario_de_abordagem(p_quando timestamptz)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN extract(isodow FROM l) NOT BETWEEN 1 AND 5 THEN NULL
    WHEN l::time >= time '08:00' AND l::time < time '12:00' THEN 'manha'
    WHEN l::time >= time '12:00' AND l::time < time '16:00' THEN 'tarde'
    WHEN l::time >= time '16:00' AND l::time < time '19:00' THEN 'fim_da_tarde'
  END
  FROM (SELECT p_quando AT TIME ZONE 'America/Sao_Paulo' AS l) x;
$fn$;
COMMENT ON FUNCTION ml.horario_de_abordagem(timestamptz) IS 'O horário de abordagem (DEC-418): manha (8h às 12h), tarde (12h às 16h) ou fim_da_tarde (16h às 19h), de segunda a sexta, pela hora de Brasília; fora disso, nada.';
REVOKE ALL ON FUNCTION ml.horario_de_abordagem(timestamptz) FROM PUBLIC;

-- A cota: 5 por horário (15 por dia). Conta e guarda a mensagem, se couber; a mesma mensagem tentada de novo não conta
-- duas vezes. Uma trava por transação deixa a conta certa com dois envios ao mesmo tempo.
CREATE OR REPLACE FUNCTION ml.contar_abordagem(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_hor text := ml.horario_de_abordagem(now()); v_dia date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
BEGIN
  -- Fora dos horários (noite, sábado, domingo), nenhuma abordagem sai, nem a que já foi contada e voltou à fila.
  IF v_hor IS NULL THEN RETURN false; END IF;
  PERFORM pg_advisory_xact_lock(hashtext('ml.abordagens'));
  -- Conferido depois da trava: duas rodadas do 22 com a mesma mensagem não contam duas vezes nem dão erro.
  IF EXISTS (SELECT 1 FROM ml.abordagens WHERE mensagem_id = p_mensagem) THEN RETURN true; END IF;
  IF (SELECT count(*) FROM ml.abordagens WHERE dia = v_dia AND horario = v_hor) >= 5 THEN RETURN false; END IF;
  INSERT INTO ml.abordagens (mensagem_id, dia, horario) VALUES (p_mensagem, v_dia, v_hor) ON CONFLICT (mensagem_id) DO NOTHING;
  RETURN true;
END
$fn$;
COMMENT ON FUNCTION ml.contar_abordagem(bigint) IS 'A cota de abordagens novas (DEC-418, trava 126): a primeira mensagem da empresa sai só se o horário de agora (manhã, tarde ou fim da tarde, nos dias úteis) tem menos de 5; conta a mensagem uma vez. O que sobra num horário não passa ao seguinte.';
REVOKE ALL ON FUNCTION ml.contar_abordagem(bigint) FROM PUBLIC;

-- O horário de agora já não tem cota (ou não é horário de abordagem)? A ml.liberar_envio pergunta antes de liberar a
-- primeira mensagem da empresa: sem cota, ela volta ao fim da fila (o 22 marca a tentativa) e não prende as outras.
CREATE OR REPLACE FUNCTION ml.cota_do_horario_cheia()
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.horario_de_abordagem(now()) IS NULL
      OR (SELECT count(*) FROM ml.abordagens a WHERE a.dia = (now() AT TIME ZONE 'America/Sao_Paulo')::date
            AND a.horario = ml.horario_de_abordagem(now())) >= 5;
$fn$;
COMMENT ON FUNCTION ml.cota_do_horario_cheia() IS 'Sem cota de abordagem agora (DEC-418, trava 126): fora dos horários dos dias úteis ou com as 5 do horário já contadas.';
REVOKE ALL ON FUNCTION ml.cota_do_horario_cheia() FROM PUBLIC;

-- Quantas abordagens novas cabem ainda hoje (15 menos as contadas): o lote do dia não põe na fila mais do que isso; a
-- cota de cada horário fica na hora de mandar (a ml.contar_abordagem).
CREATE OR REPLACE FUNCTION ml.abordagens_livres_hoje()
RETURNS integer
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT GREATEST(0, 15 - (SELECT count(*) FROM ml.abordagens a
                            WHERE a.dia = (now() AT TIME ZONE 'America/Sao_Paulo')::date))::integer;
$fn$;
COMMENT ON FUNCTION ml.abordagens_livres_hoje() IS 'As abordagens novas que ainda cabem hoje (DEC-418): 15 menos as contadas hoje; o lote do dia não enche a fila além disso, e cada horário só manda 5 (ml.contar_abordagem).';
REVOKE ALL ON FUNCTION ml.abordagens_livres_hoje() FROM PUBLIC;

-- A ml.reservar_envio do sql/071, com a cota: a primeira mensagem da empresa (o lote primeiro, a parte 1) só é
-- reservada se a ml.contar_abordagem deixar; senão, fica na fila para o próximo horário com cota. O resto é igual.
CREATE OR REPLACE FUNCTION ml.reservar_envio(p_mensagem bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; g ml.estado_geral; k ml.contatos; mi ml.missoes; l ml.lotes; p ml.mensagens;
BEGIN
  IF NOT ml.antes_de_mandar(p_mensagem) THEN RETURN false; END IF;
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
  -- em qualquer estado da missão; o recado do Jean passa.
  IF mi.da_empresa AND NOT ml.frente_trabalha(mi.frente_id) AND COALESCE(l.tipo, '') <> 'recado' THEN RETURN false; END IF;
  IF mi.estado <> 'em_andamento' AND NOT (m.depois_da_missao AND mi.estado <> 'pausada')
     AND NOT (mi.estado = 'encerrada' AND COALESCE(l.tipo, '') = 'agradecimento')
     AND NOT (COALESCE(l.tipo, '') IN ('recado', 'agradecimento') AND mi.estado IN ('pausada', 'parecer_pronto')) THEN
    RETURN false;
  END IF;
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
COMMENT ON FUNCTION ml.reservar_envio(bigint) IS 'Workflow 22: reserva a mensagem para o envio, conferindo de novo o parar tudo, o número, o bloqueio, a lista, a missão e a parte 1 (DEC-145); a resposta depois da missão não espera a missão (DEC-178). O contato pausado não recebe nada, menos o recado do Jean (DEC-241). A missão da empresa só manda com a frente trabalhando, em qualquer estado, menos o recado do Jean (DEC-242), e a primeira mensagem dela só dentro da cota de abordagens novas, 5 por horário e 15 por dia, nos dias úteis (DEC-418, trava 126).';
REVOKE ALL ON FUNCTION ml.reservar_envio(bigint) FROM PUBLIC;

-- ---------- A cerca sem o teste e sem as aberturas (a do sql/124, com a DEC-418) ----------
CREATE OR REPLACE FUNCTION ml.bora_trabalhar(p jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_acao text := COALESCE(p->>'acao', '');
  v_cmd  text := CASE WHEN p->>'acao' = 'mudar_verba_meta' THEN 'mudar_verba_meta' ELSE 'bora_trabalhar' END;
  c      ml.cerca;
  v      ml.verba;
  ce     jsonb := p->'cerca';
  f      jsonb;
  v_neg  text;
  v_nic  text;
  v_cid  text;
  v_mot  text;
  v_ab   jsonb := '{}';
  v_negs text[] := '{}';
  v_ids  bigint[] := '{}';
  v_id   bigint;
  v_mes  numeric;
  v_dia  numeric;
  v_jan  jsonb;
  a      jsonb;
  v_reg  text;
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id FOR UPDATE;
  SELECT * INTO v FROM ml.verba WHERE id;

  IF v_acao = 'ligar' THEN
    IF jsonb_typeof(ce) IS DISTINCT FROM 'object' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_incompleta'); END IF;
    -- A região (DEC-304): "Brasil" ou uma UF. Com ela, as frentes do Jean são opcionais e a Diretora escolhe as cidades
    -- e os nichos dentro dela; sem ela, como antes, de 1 a 10 frentes.
    v_reg := CASE WHEN jsonb_typeof(ce->'regiao') = 'string' THEN ml.regiao_normal(ce->>'regiao') END;
    IF COALESCE(jsonb_typeof(ce->'regiao'), 'null') <> 'null' AND v_reg IS NULL THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'regiao_invalida');
    END IF;
    IF COALESCE(jsonb_typeof(ce->'frentes'), 'array') <> 'array'
       OR jsonb_array_length(COALESCE(ce->'frentes', '[]')) > 10
       OR (v_reg IS NULL AND jsonb_array_length(COALESCE(ce->'frentes', '[]')) = 0) THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_incompleta');
    END IF;
    IF (SELECT parado FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'parar_tudo_ligado'); END IF;
    IF NOT (SELECT numero_no_ar FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'numero_fora'); END IF;
    -- As frentes: o nicho e a cidade. Sem o teste de legítimo interesse (DEC-418): o nicho é o da lista dos nichos ou,
    -- novo, o de um roteiro da RXSync que o Jean aprovou (ml.roteiros, pela chave do nicho); sem nenhum dos dois, não
    -- há abertura do nicho, e a cerca recusa.
    FOR f IN SELECT * FROM jsonb_array_elements(COALESCE(ce->'frentes', '[]')) LOOP
      v_nic := ml.chave_do_nicho(f->>'nicho');
      v_cid := btrim(COALESCE(f->>'cidade', ''));
      SELECT t.negocio INTO v_neg FROM ml.testes_li t WHERE t.nicho = v_nic;
      IF v_neg IS NULL AND EXISTS (SELECT 1 FROM ml.roteiros r WHERE r.negocio = 'rxsync' AND ml.chave_do_nicho(r.nicho) = v_nic) THEN
        v_neg := 'rxsync';
      END IF;
      IF v_nic IS NULL OR v_neg IS NULL THEN RETURN ml.recusar_comando(v_cmd, NULL, 'nicho_sem_abertura'); END IF;
      IF v_neg IS DISTINCT FROM lower(btrim(COALESCE(f->>'negocio', v_neg))) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'negocio_do_nicho'); END IF;
      -- A AVX ficou só com o site (DEC-331, trava 108): ela não prospecta para a AVX.
      IF v_neg = 'avx' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'avx_so_site'); END IF;
      IF v_cid !~ '^[[:alpha:]][[:alpha:] .''-]{1,79}$' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cidade_invalida'); END IF;
      IF NOT v_neg = ANY (v_negs) THEN v_negs := v_negs || v_neg; END IF;
    END LOOP;
    -- Com a região, o negócio da cerca é a RXSync, o único que a empresa prospecta (DEC-331, DEC-418).
    IF v_reg IS NOT NULL AND NOT 'rxsync' = ANY (v_negs) THEN v_negs := v_negs || 'rxsync'::text; END IF;
    IF cardinality(v_negs) = 0 THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_incompleta'); END IF;
    -- A verba e o teto do dia, dentro dos tetos da ml.verba (DEC-206, DEC-238).
    v_mes := CASE WHEN (ce->>'verba_mes') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (ce->>'verba_mes')::numeric END;
    v_dia := CASE WHEN (ce->>'teto_dia') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (ce->>'teto_dia')::numeric END;
    IF v_mes IS NULL OR v_mes <= 0 OR v_mes > v.teto_mes_reais THEN RETURN ml.recusar_comando(v_cmd, NULL, 'verba_fora_do_teto'); END IF;
    IF v_dia IS NULL OR v_dia <= 0 OR v_dia > COALESCE(v.teto_dia_reais, v_mes) OR v_dia > v_mes THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'teto_dia_fora');
    END IF;
    -- A janela da cerca: a que o Jean aprovou ou, sem ela, a padrão (DEC-263); uma faixa (início e fim) ou as faixas.
    -- Sem a janela do Jean, a da empresa: a padrão só nos dias úteis, das 8h às 19h (DEC-263, DEC-418), sem o sábado.
    v_jan := CASE WHEN jsonb_typeof(ce->'janela') IS NULL OR jsonb_typeof(ce->'janela') = 'null'
                  THEN '{"faixas": [{"dias": [1, 2, 3, 4, 5], "inicio": "08:00", "fim": "19:00"}]}'::jsonb ELSE ce->'janela' END;
    IF NOT ml.janela_valida(v_jan) OR NOT ((v_jan ? 'inicio' AND v_jan ? 'fim') OR v_jan ? 'faixas') THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'janela_invalida');
    END IF;
    -- As aberturas não vêm mais na cerca (DEC-418): cada nicho usa a abertura testada dele (ml.abertura_do_nicho), no
    -- lote do dia. O manual do negócio continua publicado.
    FOREACH v_neg IN ARRAY v_negs LOOP
      IF ml.ler_manual('negocio_' || v_neg) IS NULL THEN RETURN ml.recusar_comando(v_cmd, NULL, 'sem_manual'); END IF;
      -- A chave do negócio fica na cerca (a Diretora lê dela os negócios da cerca), sem abertura nenhuma.
      v_ab := v_ab || jsonb_build_object(v_neg, '[]'::jsonb);
    END LOOP;
    -- Grava: as frentes da cerca nova (a freada continua freada: só o "retoma a frente" a solta), as de fora saem. A
    -- freada que sai guarda o freio e volta freada: duas cercas seguidas não soltam freio nenhum (trava 61).
    FOR f IN SELECT * FROM jsonb_array_elements(COALESCE(ce->'frentes', '[]')) LOOP
      v_nic := ml.chave_do_nicho(f->>'nicho');
      v_cid := btrim(f->>'cidade');
      -- O nicho novo entra na lista, ligado ao roteiro dele (o mais novo com a mesma chave), sem teste (DEC-418).
      INSERT INTO ml.testes_li (nicho, negocio, termo, roteiro_nicho)
      SELECT v_nic, 'rxsync', CASE WHEN r.nicho ~ '^[^[:cntrl:]<>]{2,60}$' THEN r.nicho END, r.nicho
      FROM ml.roteiros r WHERE r.negocio = 'rxsync' AND ml.chave_do_nicho(r.nicho) = v_nic
      ORDER BY r.id DESC LIMIT 1
      ON CONFLICT (nicho) DO NOTHING;
      -- A mesma cidade escrita com outra maiúscula é a mesma frente.
      v_cid := COALESCE((SELECT x.cidade FROM ml.frentes x WHERE x.nicho = v_nic AND lower(x.cidade) = lower(v_cid) LIMIT 1), v_cid);
      INSERT INTO ml.frentes (negocio, nicho, cidade)
      VALUES ((SELECT t.negocio FROM ml.testes_li t WHERE t.nicho = v_nic), v_nic, v_cid)
      ON CONFLICT (nicho, cidade) DO UPDATE SET estado = CASE WHEN ml.frentes.estado <> 'fora' THEN ml.frentes.estado
                                                              WHEN ml.frentes.freio IS NULL THEN 'ativa' ELSE 'freada' END
      RETURNING id INTO v_id;
      v_ids := v_ids || v_id;
    END LOOP;
    -- As frentes que a Diretora escolheu ficam, se continuam na região e num negócio da cerca.
    UPDATE ml.frentes SET estado = 'fora' WHERE NOT (id = ANY (v_ids)) AND estado <> 'fora'
      AND NOT (v_reg IS NOT NULL AND origem = 'diretora' AND negocio = ANY (v_negs) AND (v_reg = 'Brasil' OR uf = v_reg));
    UPDATE ml.cerca SET estado = 'ligada', pausada_por = NULL, versao = versao + 1, verba_mes_reais = v_mes,
      teto_dia_reais = v_dia, janela = v_jan, aberturas = v_ab, regiao = v_reg, primeira_em = COALESCE(primeira_em, now()),
      aprovada_em = now(), mudou_em = now()
    WHERE id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    -- O Projeto mostra ao Jean os nichos da cerca que ainda não têm abertura testada: eles não recebem abordagem.
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'versao', c.versao + 1, 'regiao', v_reg, 'frentes', to_jsonb(v_ids),
      'nichos_sem_abertura', COALESCE((SELECT jsonb_agg(DISTINCT x.nicho) FROM ml.frentes x
                                       WHERE x.id = ANY (v_ids) AND ml.abertura_do_nicho(x.nicho) IS NULL), '[]'::jsonb));
  END IF;

  IF v_acao = 'pausar' THEN
    IF c.estado <> 'ligada' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_nao_ligada'); END IF;
    UPDATE ml.cerca SET estado = 'pausada', pausada_por = 'jean', mudou_em = now() WHERE id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao);
  END IF;

  IF v_acao = 'retomar' THEN
    IF c.estado <> 'pausada' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'cerca_nao_pausada'); END IF;
    IF (SELECT parado FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'parar_tudo_ligado'); END IF;
    UPDATE ml.cerca SET estado = 'ligada', pausada_por = NULL, mudou_em = now() WHERE id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao,
      'frentes_freadas', (SELECT count(*) FROM ml.frentes WHERE estado = 'freada'));
  END IF;

  IF v_acao = 'retomar_frente' THEN
    v_id := CASE WHEN (p->>'frente') ~ '^[0-9]{1,18}$' THEN (p->>'frente')::bigint END;
    IF NOT EXISTS (SELECT 1 FROM ml.frentes WHERE id = v_id AND estado = 'freada') THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'frente_nao_freada');
    END IF;
    IF NOT (SELECT numero_no_ar FROM ml.estado_geral WHERE id) THEN RETURN ml.recusar_comando(v_cmd, NULL, 'numero_fora'); END IF;
    UPDATE ml.frentes SET estado = 'ativa', freio = NULL, retomada_em = now() WHERE id = v_id;
    PERFORM ml.ajustar_missoes_da_empresa();
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'frente', v_id, 'cerca', (SELECT estado FROM ml.cerca WHERE id));
  END IF;

  IF v_acao = 'mudar_verba_meta' THEN
    IF c.estado = 'sem_cerca' THEN RETURN ml.recusar_comando(v_cmd, NULL, 'sem_cerca'); END IF;
    v_mes := COALESCE(CASE WHEN (p->>'verba_mes') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (p->>'verba_mes')::numeric END, c.verba_mes_reais);
    v_dia := COALESCE(CASE WHEN (p->>'teto_dia') ~ '^[0-9]{1,4}([.][0-9]{1,2})?$' THEN (p->>'teto_dia')::numeric END, c.teto_dia_reais);
    IF (p ? 'verba_mes' AND COALESCE(p->>'verba_mes', '') !~ '^[0-9]{1,4}([.][0-9]{1,2})?$')
       OR v_mes <= 0 OR v_mes > v.teto_mes_reais THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'verba_fora_do_teto');
    END IF;
    IF (p ? 'teto_dia' AND COALESCE(p->>'teto_dia', '') !~ '^[0-9]{1,4}([.][0-9]{1,2})?$')
       OR v_dia <= 0 OR v_dia > COALESCE(v.teto_dia_reais, v_mes) OR v_dia > v_mes THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'teto_dia_fora');
    END IF;
    IF (p ? 'amostra_minima' AND NOT (COALESCE(p->>'amostra_minima', '') ~ '^[0-9]{2,3}$' AND (p->>'amostra_minima')::int BETWEEN 20 AND 200))
       OR (p ? 'resultados_meta' AND NOT (COALESCE(p->>'resultados_meta', '') ~ '^[0-9]{1,2}$' AND (p->>'resultados_meta')::int BETWEEN 1 AND 20)) THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'meta_invalida');
    END IF;
    IF NOT (p ? 'verba_mes' OR p ? 'teto_dia' OR p ? 'amostra_minima' OR p ? 'resultados_meta') THEN
      RETURN ml.recusar_comando(v_cmd, NULL, 'nada_para_mudar');
    END IF;
    -- A meta de uma frente só (DEC-288): o número de uma frente da cerca (ativa ou freada) e a amostra ou os resultados.
    IF p ? 'frente' THEN
      v_id := CASE WHEN (p->>'frente') ~ '^[0-9]{1,18}$' THEN (p->>'frente')::bigint END;
      IF NOT EXISTS (SELECT 1 FROM ml.frentes WHERE id = v_id AND estado <> 'fora') THEN
        RETURN ml.recusar_comando(v_cmd, NULL, 'frente_invalida');
      END IF;
      IF NOT (p ? 'amostra_minima' OR p ? 'resultados_meta') THEN
        RETURN ml.recusar_comando(v_cmd, NULL, 'frente_sem_meta');
      END IF;
    END IF;
    -- A verba e o teto são da cerca. A meta sem frente muda a da cerca (o começo de cada frente nova) e a de todas as
    -- frentes da cerca; com a frente, só a dela. Cada frente mudada guarda quem pôs (o Jean) e quando.
    UPDATE ml.cerca SET verba_mes_reais = v_mes, teto_dia_reais = v_dia,
      amostra_minima = CASE WHEN v_id IS NULL THEN COALESCE((p->>'amostra_minima')::int, amostra_minima) ELSE amostra_minima END,
      resultados_meta = CASE WHEN v_id IS NULL THEN COALESCE((p->>'resultados_meta')::int, resultados_meta) ELSE resultados_meta END,
      mudou_em = now()
    WHERE id;
    IF p ? 'amostra_minima' OR p ? 'resultados_meta' THEN
      UPDATE ml.frentes SET amostra_minima = COALESCE((p->>'amostra_minima')::int, amostra_minima),
        resultados_meta = COALESCE((p->>'resultados_meta')::int, resultados_meta), meta_por = 'jean', meta_em = now()
      WHERE estado <> 'fora' AND (v_id IS NULL OR id = v_id);
    END IF;
    PERFORM ml.anotar_comando(v_cmd, NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'verba_mes', v_mes, 'teto_dia', v_dia,
      'frentes', CASE WHEN p ? 'amostra_minima' OR p ? 'resultados_meta' THEN
        (SELECT count(*) FROM ml.frentes WHERE estado <> 'fora' AND (v_id IS NULL OR id = v_id)) ELSE 0 END);
  END IF;

  RETURN ml.recusar_comando(v_cmd, NULL, 'acao_invalida');
END
$fn$;
COMMENT ON FUNCTION ml.bora_trabalhar(jsonb) IS 'Workflow 74: o "bora trabalhar" (ligar a cerca aprovada, com a região no lugar das cidades, DEC-304, pausar, retomar, retomar uma frente freada) e o "mudar verba e meta" (a verba e o teto da cerca; a meta de uma frente ou, sem frente, a de partida e a de todas; DEC-210, DEC-211, DEC-222, DEC-288; travas 60 e 61). Nunca manda mensagem; a AVX não entra na cerca, que só aceita a RXSync (DEC-331, trava 108). Desde a DEC-418, sem o teste de legítimo interesse e sem as aberturas na cerca: o nicho é o da lista ou o de um roteiro da RXSync, e cada nicho usa a abertura testada dele (trava 126).';
REVOKE ALL ON FUNCTION ml.bora_trabalhar(jsonb) FROM PUBLIC;

-- ---------- O lote do dia com a abertura do nicho e a cota (a do sql/162, com a DEC-418) ----------
CREATE OR REPLACE FUNCTION ml.lote_do_dia(p_frente bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c      ml.cerca;
  f      ml.frentes;
  t      ml.trabalho_dia;
  pf     jsonb;
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  v_ab   jsonb;
  v_txt  text;
  v_ids  bigint[];
  v_cont jsonb;
  v_brf  jsonb;
  r      jsonb;
  v_mis  bigint;
  v_cota integer;
  v_rot  jsonb;
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id;
  SELECT * INTO f FROM ml.frentes WHERE id = p_frente;
  SELECT * INTO t FROM ml.trabalho_dia WHERE dia = v_hoje AND frente_id = p_frente FOR UPDATE;
  pf := ml.plano_da_frente(p_frente);
  v_cota := COALESCE((pf->>'contatos_dia')::integer, 0);
  -- Conferido de novo aqui, na mesma transação do lote: nada sai fora da cerca (trava 60).
  IF NOT FOUND OR t.lote_em IS NOT NULL OR NOT ml.frente_abre_lote(p_frente) OR v_cota = 0
     OR NOT ml.dentro_da_janela(c.janela, now()) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_da_cerca');
  END IF;
  -- A verba da cerca de novo: entre a lista do dia e o lote, a pesquisa (o 70) gastou.
  IF (ml.gasto_da_empresa()->>'hoje')::numeric >= c.teto_dia_reais OR (ml.gasto_da_empresa()->>'mes')::numeric >= c.verba_mes_reais THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'verba_da_cerca');
  END IF;
  -- A cota de abordagens novas (DEC-418, trava 126): o lote não põe na fila mais do que ainda cabe hoje (15 menos as
  -- que já saíram), contando as primeiras mensagens da empresa que já esperam na fila, de todas as frentes.
  v_cota := LEAST(v_cota, ml.abordagens_livres_hoje()
                  - (SELECT count(*) FROM ml.mensagens x JOIN ml.lotes lo ON lo.id = x.lote_id AND lo.tipo = 'primeiro'
                     JOIN ml.missoes mi ON mi.id = lo.missao_id
                     WHERE mi.da_empresa AND mi.estado <> 'encerrada' AND x.estado = 'na_fila' AND x.parte_de IS NULL)::integer);
  IF v_cota <= 0 THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'cota_do_dia' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'cota_do_dia');
  END IF;
  -- O teto de contatos por dia é da frente: a primeira mensagem que ainda espera na fila das missões dela sai da cota
  -- de hoje. Conta a mensagem na fila, não o estado do contato: a retida pela Revisora ou descartada não enche a fila.
  v_cota := v_cota - (SELECT count(DISTINCT x.contato_id) FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id
                      JOIN ml.missoes mi ON mi.id = k.missao_id
                      WHERE mi.frente_id = p_frente AND mi.estado <> 'encerrada' AND x.direcao = 'saida'
                        AND x.estado = 'na_fila' AND k.estado = 'a_contatar');
  IF v_cota <= 0 THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'fila_cheia' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'fila_cheia');
  END IF;
  -- A abertura do nicho (DEC-418, trava 126): só a testada do nicho desta frente, nunca a de outro nicho nem a da cerca;
  -- sem ela, o nicho não recebe abordagem.
  v_rot := ml.abertura_do_nicho(f.nicho);
  v_ab := CASE WHEN v_rot IS NULL THEN NULL
               ELSE jsonb_build_array(v_rot->>'abertura_a')
                    || CASE WHEN v_rot->>'abertura_b' IS NOT NULL THEN jsonb_build_array(v_rot->>'abertura_b') ELSE '[]'::jsonb END END;
  IF jsonb_typeof(v_ab) IS DISTINCT FROM 'array' OR jsonb_array_length(v_ab) = 0 THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'sem_abertura' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_abertura');
  END IF;
  -- A abertura da vez: a A do roteiro, com a B para metade do lote, como na prospecção (DEC-105); a que a Analista
  -- escolheu (DEC-280), se for uma das duas do nicho, vai para todo o lote depois.
  v_txt := v_rot->>'abertura_a';
  IF ml.abertura_vale(v_txt) IS NOT NULL THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = 'abertura_invalida' WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', 'abertura_invalida');
  END IF;
  -- Não incomodar (DEC-364): quem, desde a pesquisa, virou lead, terminou o cadastro ou conversou com ela nas últimas
  -- 2 semanas no negócio fica de fora, marcado como usado para não voltar no lote de amanhã.
  UPDATE ml.leads l SET usado_em = now()
  WHERE l.negocio = f.negocio AND l.nicho = f.nicho AND l.cidade = f.cidade AND l.estado IN ('com_ficha', 'sem_ficha')
    AND l.usado_em IS NULL AND ml.nao_incomodar(l.numero_hmac, f.negocio);
  SELECT array_agg(l.id ORDER BY l.id),
         jsonb_agg(jsonb_build_object('tipo', 'empresa', 'nome', l.nome, 'numero', l.numero, 'numero_hmac', l.numero_hmac,
           'origem', 'pesquisa',
           'origem_detalhe', 'Google Maps, busca de ' || to_char(l.buscado_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY')
                             || COALESCE(', teste de legítimo interesse ' || l.teste_versao, ''),
           'base_legal', 'Legítimo interesse (art. 7º, IX, da LGPD)') ORDER BY l.id)
    INTO v_ids, v_cont
  FROM (SELECT * FROM ml.leads l WHERE l.negocio = f.negocio AND l.nicho = f.nicho AND l.cidade = f.cidade
          AND l.estado IN ('com_ficha', 'sem_ficha') AND l.usado_em IS NULL
        ORDER BY l.id LIMIT v_cota FOR UPDATE SKIP LOCKED) l;
  IF v_ids IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_lead'); END IF;
  -- O roteiro do nicho inteiro, igual ao que vale: a missão usa a versão testada, sem criar outra.
  v_brf := jsonb_build_object('papel', 'prospeccao', 'negocio', f.negocio,
    'roteiro', jsonb_strip_nulls(jsonb_build_object('nicho', v_rot->>'nicho', 'abertura_b', v_rot->>'abertura_b',
                                                    'objecoes', v_rot->>'objecoes', 'quando_chamar', v_rot->>'quando_chamar')),
    'objetivo', 'Frente ' || f.id || ' do bora trabalhar', 'publico', f.nicho || ' em ' || f.cidade,
    'em_nome_de', CASE f.negocio WHEN 'rxsync' THEN 'RXSync' ELSE 'AVX' END, 'aprovar_antes', false,
    'janela', c.janela, 'ritmo_prospeccao', jsonb_build_object('por_dia', v_cota), 'retornos', 1,
    'pular_recusados', true, 'apelido', 'Empresa, frente ' || f.id || ', ' || to_char(v_hoje, 'DD/MM'));
  r := ml.comando_criar_missao(v_brf, v_cont, v_txt);
  -- O lead que foi para o lote não vai de novo, entrando ou ficando de fora pelas conferências dos contatos; numa recusa
  -- do sistema (sem manual, briefing), ele fica livre para o lote de amanhã.
  IF COALESCE((r->>'ok')::boolean, false) OR r->>'motivo' IN ('contato_recusado', 'sem_contatos') THEN
    UPDATE ml.leads SET usado_em = now() WHERE id = ANY (v_ids);
  END IF;
  IF NOT COALESCE((r->>'ok')::boolean, false) THEN
    UPDATE ml.trabalho_dia SET lote_em = now(), resultado = left(COALESCE(r->>'motivo', 'recusado'), 40)
    WHERE dia = v_hoje AND frente_id = p_frente;
    RETURN jsonb_build_object('ok', false, 'motivo', r->>'motivo', 'frente', p_frente);
  END IF;
  v_mis := (r->>'missao_id')::bigint;
  UPDATE ml.missoes SET da_empresa = true, frente_id = p_frente WHERE id = v_mis;
  -- A escolha da Analista, se é uma das aberturas deste nicho e o roteiro tem as duas: todo o lote com ela.
  IF f.abertura_escolhida IS NOT NULL AND v_ab ? f.abertura_escolhida AND jsonb_array_length(v_ab) = 2 THEN
    UPDATE ml.mensagens x SET texto = f.abertura_escolhida
    FROM ml.lotes lo WHERE lo.id = x.lote_id AND lo.missao_id = v_mis AND lo.tipo = 'primeiro' AND x.parte_de IS NULL
      AND x.estado = 'na_fila';
    UPDATE ml.contatos k SET versao = CASE WHEN f.abertura_escolhida = v_rot->>'abertura_a' THEN 'a' ELSE 'b' END
    WHERE k.missao_id = v_mis;
  END IF;
  UPDATE ml.leads l SET missao_id = v_mis
  WHERE l.id = ANY (v_ids) AND EXISTS (SELECT 1 FROM ml.contatos k WHERE k.missao_id = v_mis AND k.numero_hmac = l.numero_hmac);
  UPDATE ml.trabalho_dia SET lote_em = now(), missao_id = v_mis, contatos = COALESCE((r->>'na_fila')::integer, 0), resultado = 'ok'
  WHERE dia = v_hoje AND frente_id = p_frente;
  RETURN jsonb_build_object('ok', true, 'frente', p_frente, 'missao_id', v_mis, 'na_fila', COALESCE((r->>'na_fila')::integer, 0));
END
$fn$;
COMMENT ON FUNCTION ml.lote_do_dia(bigint) IS 'Workflow 78: o lote do dia de uma frente, conferido de novo com a cerca, pela ml.comando_criar_missao (as mesmas conferências do 10), com a abertura testada do nicho da frente (o roteiro dele, a A e a B; a escolha da Analista, se for uma das duas) e a missão marcada da empresa, sem quem a regra de não incomodar deixa de fora, e só até a cota de abordagens novas que ainda cabe hoje (DEC-210, DEC-243, DEC-280, DEC-364, DEC-418; travas 60 e 126).';
REVOKE ALL ON FUNCTION ml.lote_do_dia(bigint) FROM PUBLIC;

-- ---------- A Analista escolhe entre as aberturas do nicho da frente ----------
-- As aberturas de uma frente: a A e a B da abertura testada do nicho dela (DEC-418), no lugar das da cerca.
CREATE OR REPLACE FUNCTION ml.aberturas_do_nicho(p_nicho text)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN r IS NULL THEN '[]'::jsonb
              ELSE jsonb_build_array(r->>'abertura_a')
                   || CASE WHEN r->>'abertura_b' IS NOT NULL THEN jsonb_build_array(r->>'abertura_b') ELSE '[]'::jsonb END END
  FROM (SELECT ml.abertura_do_nicho(p_nicho) AS r) x;
$fn$;
COMMENT ON FUNCTION ml.aberturas_do_nicho(text) IS 'As aberturas testadas do nicho, a A e a B (DEC-418): as que a Analista pode escolher para uma frente dele; sem abertura testada, nenhuma.';
REVOKE ALL ON FUNCTION ml.aberturas_do_nicho(text) FROM PUBLIC;

-- A ml.analise_a_pedir e a ml.gravar_analise do sql/097, com as aberturas do nicho da frente no lugar das da cerca.
CREATE OR REPLACE FUNCTION ml.analise_a_pedir()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE a ml.analises; f ml.frentes; c ml.cerca; v_ab jsonb; v_conv jsonb := '[]'; k record; v_ap text; v_msgs jsonb;
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id;
  IF c.estado IS DISTINCT FROM 'ligada' OR COALESCE((SELECT parado FROM ml.estado_geral WHERE id), false) THEN
    RETURN jsonb_build_object('motivo', 'cerca_nao_ligada');
  END IF;
  IF EXISTS (SELECT 1 FROM ml.analises WHERE estado = 'pedido') THEN RETURN jsonb_build_object('motivo', 'pedido_aberto'); END IF;
  -- A Analista só roda com o conjunto de testes dela publicado: o modelo dela passou nele (o 80, DEC-244).
  IF ml.ler_manual('testes_analista') IS NULL THEN RETURN jsonb_build_object('motivo', 'sem_conjunto'); END IF;
  SELECT * INTO a FROM ml.analises WHERE estado = 'sinal' ORDER BY id LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('motivo', 'sem_sinal'); END IF;
  SELECT * INTO f FROM ml.frentes WHERE id = a.frente_id;
  v_ab := COALESCE(ml.aberturas_do_nicho(f.nicho), '[]');
  -- As conversas: das 2 janelas, primeiro as que responderam (até 7), depois as outras, até 10.
  FOR k IN SELECT x.contato_id, x.respondeu
           FROM (SELECT y.*, row_number() OVER (ORDER BY y.primeira_em DESC, y.contato_id DESC) AS n
                 FROM ml.contatos_medidos(a.frente_id, NULL) y) x
           WHERE x.n <= 50 AND NOT x.saiu
           ORDER BY x.respondeu DESC, x.n LIMIT 20 LOOP
    EXIT WHEN jsonb_array_length(v_conv) >= 10;
    CONTINUE WHEN k.respondeu AND (SELECT count(*) FROM jsonb_array_elements(v_conv) e WHERE (e->>'respondeu')::boolean) >= 7;
    v_ap := ml.apelido_do_contato(k.contato_id);
    CONTINUE WHEN v_ap IS NULL;
    SELECT COALESCE(jsonb_agg(jsonb_build_object('de', CASE WHEN m.direcao = 'entrada' THEN 'contato' ELSE 'maria' END,
                                                 'texto', ml.tirar_nome(ml.frase_limpa(m.texto, 300),
                                                   (SELECT x.nome FROM ml.contatos x WHERE x.id = k.contato_id), v_ap)) ORDER BY m.id), '[]')
      INTO v_msgs
    FROM (SELECT * FROM ml.mensagens m WHERE m.contato_id = k.contato_id
            AND (m.direcao = 'entrada' OR (m.direcao = 'saida' AND m.estado = 'enviada'))
          ORDER BY m.id DESC LIMIT 8) m;
    v_conv := v_conv || jsonb_build_object('apelido', v_ap, 'respondeu', k.respondeu, 'mensagens', v_msgs);
  END LOOP;
  RETURN jsonb_build_object('analise', a.id, 'caso', jsonb_build_object(
    'sinal', a.sinal, 'frente', f.id, 'negocio', f.negocio, 'nicho', f.nicho, 'cidade', f.cidade,
    'base', (a.numeros->'base'->>'contatos')::integer, 'janelas_com_sinal', 2, 'numeros', a.numeros,
    'amostra_minima', COALESCE(f.amostra_minima, c.amostra_minima), 'resultados_meta', COALESCE(f.resultados_meta, c.resultados_meta),
    'aberturas', (SELECT COALESCE(jsonb_agg(jsonb_build_object('numero', o.i, 'texto', o.t) ORDER BY o.i), '[]')
                  FROM jsonb_array_elements_text(v_ab) WITH ORDINALITY o(t, i)),
    'abertura_escolhida', (SELECT o.i FROM jsonb_array_elements_text(v_ab) WITH ORDINALITY o(t, i) WHERE o.t = f.abertura_escolhida LIMIT 1),
    'linha_do_plano', ml.plano_da_frente(f.id),
    'previsao_da_diretora', (SELECT p.previsao FROM ml.planos p WHERE p.estado = 'valendo'),
    'analises_anteriores', (SELECT COALESCE(jsonb_agg(jsonb_build_object('sinal', x.sinal, 'estado', x.estado,
                              'mudanca', x.mudanca->>'tipo', 'motivo', x.motivo) ORDER BY x.id DESC), '[]')
                            FROM (SELECT * FROM ml.analises x WHERE x.frente_id = f.id AND x.id <> a.id ORDER BY x.id DESC LIMIT 3) x),
    'conversas', v_conv));
END
$fn$;
COMMENT ON FUNCTION ml.analise_a_pedir() IS 'Workflow 83: o sinal mais velho, com a conta, a meta da frente (DEC-288), as aberturas aprovadas, o plano e a previsão da Diretora e de 5 a 10 conversas pelo apelido (texto de terceiro); só com a cerca ligada.';
REVOKE ALL ON FUNCTION ml.analise_a_pedir() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.gravar_analise(p_analise bigint, p_resposta jsonb, p_ok boolean)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  a      ml.analises;
  f      ml.frentes;
  c      ml.cerca;
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  v_mot  text;
  m      jsonb;
  v_tipo text;
  v_ab   jsonb;
  v_n    integer;
  v_conf date;
  v_tudo text;
  v_causa text; v_sust text; v_met text; v_contra text; v_det text;
  v_antes jsonb;
  v_est  text;
BEGIN
  SELECT * INTO a FROM ml.analises WHERE id = p_analise AND estado = 'pedido' FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'analise_nao_pedida'); END IF;
  IF NOT COALESCE(p_ok, false) OR jsonb_typeof(p_resposta) IS DISTINCT FROM 'object' THEN
    UPDATE ml.analises SET estado = 'falhou', motivo = 'sem_resposta', feita_em = now() WHERE id = p_analise;
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_resposta');
  END IF;
  SELECT * INTO f FROM ml.frentes WHERE id = a.frente_id FOR UPDATE;
  SELECT * INTO c FROM ml.cerca WHERE id;
  v_causa := ml.frase_limpa(p_resposta->>'causa', 400);
  v_sust := ml.frase_limpa(p_resposta->>'sustenta', 600);
  v_met := ml.frase_limpa(p_resposta->>'metrica', 200);
  v_contra := ml.frase_limpa(p_resposta->>'contrapeso', 200);
  <<conferir>>
  BEGIN
    IF v_causa IS NULL OR v_sust IS NULL THEN v_mot := 'sem_causa'; EXIT conferir; END IF;
    IF v_met IS NULL OR v_contra IS NULL THEN v_mot := 'sem_contrapeso'; EXIT conferir; END IF;
    BEGIN
      v_conf := CASE WHEN (p_resposta->>'conferir_em') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN (p_resposta->>'conferir_em')::date END;
    EXCEPTION WHEN others THEN
      v_conf := NULL;
    END;
    IF v_conf IS NULL OR v_conf < v_hoje + 7 OR v_conf > v_hoje + 30 THEN v_mot := 'data_invalida'; EXIT conferir; END IF;
    IF jsonb_typeof(p_resposta->'mudancas') IS DISTINCT FROM 'array' THEN v_mot := 'sem_mudancas'; EXIT conferir; END IF;
    IF jsonb_array_length(p_resposta->'mudancas') > 1 THEN v_mot := 'mudancas_demais'; EXIT conferir; END IF;
    m := p_resposta->'mudancas'->0;
    IF m IS NOT NULL THEN
      IF jsonb_typeof(m) IS DISTINCT FROM 'object' THEN v_mot := 'mudanca_invalida'; EXIT conferir; END IF;
      v_tipo := m->>'tipo';
      IF v_tipo IS NULL OR v_tipo NOT IN ('escolher_abertura', 'pausar_frente', 'proposta_ao_jean') THEN
        v_mot := 'tipo_nao_permitido'; EXIT conferir;
      END IF;
      v_det := ml.frase_limpa(m->>'detalhe', 600);
      IF v_det IS NULL THEN v_mot := 'sem_detalhe'; EXIT conferir; END IF;
      -- Mudança de dado só com a base na amostra mínima, na frente ativa e com a cerca ligada.
      IF v_tipo <> 'proposta_ao_jean' THEN
        IF (a.numeros->'base'->>'contatos')::integer < COALESCE(f.amostra_minima, c.amostra_minima) THEN v_mot := 'sem_base'; EXIT conferir; END IF;
        IF f.estado <> 'ativa' OR c.estado IS DISTINCT FROM 'ligada' THEN v_mot := 'frente_parada'; EXIT conferir; END IF;
      END IF;
      IF v_tipo = 'escolher_abertura' THEN
        -- O número é da lista da cerca de quando ela foi pedida; o Jean aprovou outra no meio, recusa.
        IF a.cerca_versao IS DISTINCT FROM c.versao THEN v_mot := 'cerca_mudou'; EXIT conferir; END IF;
        v_ab := ml.aberturas_do_nicho(f.nicho);
        v_n := CASE WHEN (m->>'abertura') ~ '^[0-9]{1,2}$' THEN (m->>'abertura')::integer END;
        IF jsonb_typeof(v_ab) IS DISTINCT FROM 'array' OR v_n IS NULL OR v_n < 1 OR v_n > jsonb_array_length(v_ab)
           OR jsonb_array_length(v_ab) < 2 THEN
          v_mot := 'abertura_invalida'; EXIT conferir;
        END IF;
        IF f.abertura_escolhida IS NOT DISTINCT FROM (v_ab ->> (v_n - 1)) THEN v_mot := 'abertura_repetida'; EXIT conferir; END IF;
      ELSIF v_tipo = 'pausar_frente' THEN
        IF f.pausada_analista_em IS NOT NULL THEN v_mot := 'ja_pausada'; EXIT conferir; END IF;
        IF v_conf > v_hoje + 14 THEN v_mot := 'pausa_longa'; EXIT conferir; END IF;
      END IF;
    END IF;
    -- Nenhum nome de contato da frente, nenhuma mensagem de contato copiada (trava 66; o texto é de terceiro).
    v_tudo := lower(concat_ws(' ', v_causa, v_sust, v_met, v_contra, v_det));
    IF EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
               WHERE mi.frente_id = f.id AND length(btrim(k.nome)) >= 4 AND position(lower(btrim(k.nome)) IN v_tudo) > 0) THEN
      v_mot := 'cita_contato'; EXIT conferir;
    END IF;
    IF EXISTS (SELECT 1 FROM ml.mensagens x JOIN ml.contatos k ON k.id = x.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
               WHERE mi.frente_id = f.id AND x.direcao = 'entrada' AND length(ml.frase_limpa(x.texto, 300)) >= 30
                 AND position(lower(ml.frase_limpa(x.texto, 300)) IN v_tudo) > 0) THEN
      v_mot := 'copiou_conversa'; EXIT conferir;
    END IF;
  END;
  IF v_mot IS NOT NULL THEN
    UPDATE ml.analises SET estado = 'recusada', motivo = v_mot, feita_em = now() WHERE id = p_analise;
    RETURN jsonb_build_object('ok', false, 'motivo', v_mot, 'analise', p_analise);
  END IF;
  -- As taxas das 2 janelas, para a volta atrás.
  v_antes := jsonb_build_object(
    'respostas', round(((a.numeros->'janela_1'->>'respostas')::numeric + (a.numeros->'janela_2'->>'respostas')::numeric)
                       / GREATEST(1, (a.numeros->'janela_1'->>'contatos')::numeric + (a.numeros->'janela_2'->>'contatos')::numeric), 3),
    'saidas', round(((a.numeros->'janela_1'->>'saidas')::numeric + (a.numeros->'janela_2'->>'saidas')::numeric)
                    / GREATEST(1, (a.numeros->'janela_1'->>'contatos')::numeric + (a.numeros->'janela_2'->>'contatos')::numeric), 3));
  IF v_tipo = 'escolher_abertura' THEN
    v_antes := v_antes || jsonb_build_object('abertura', f.abertura_escolhida);
    UPDATE ml.frentes SET abertura_escolhida = v_ab ->> (v_n - 1) WHERE id = f.id;
    v_est := 'aplicada';
  ELSIF v_tipo = 'pausar_frente' THEN
    UPDATE ml.frentes SET pausada_analista_em = now(), pausada_ate = v_conf WHERE id = f.id;
    v_est := 'aplicada';
  ELSIF v_tipo = 'proposta_ao_jean' THEN
    v_est := 'proposta';
  ELSE
    v_est := 'sem_mudanca';
  END IF;
  UPDATE ml.analises SET estado = v_est, causa = v_causa, sustenta = v_sust, metrica = v_met, contrapeso = v_contra,
    conferir_em = CASE WHEN v_est = 'aplicada' THEN v_conf END, antes = v_antes, feita_em = now(),
    mudanca = CASE WHEN v_tipo IS NOT NULL THEN jsonb_strip_nulls(jsonb_build_object('tipo', v_tipo,
                'abertura', CASE WHEN v_tipo = 'escolher_abertura' THEN v_n END, 'detalhe', v_det)) END
  WHERE id = p_analise;
  RETURN jsonb_build_object('ok', true, 'analise', p_analise, 'estado', v_est);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_analise(bigint, jsonb, boolean) IS 'Workflow 83: confere a análise (uma mudança, dos 4 tipos, com a métrica, o contrapeso e a data; sem nome de contato nem mensagem copiada; a mudança de dado só com a base na amostra mínima da frente, DEC-288) e aplica a mudança permitida ou guarda a proposta ao Jean (DEC-280, trava 66).';
REVOKE ALL ON FUNCTION ml.gravar_analise(bigint, jsonb, boolean) FROM PUBLIC;


COMMENT ON COLUMN ml.cerca.aberturas IS 'Os negócios da cerca, cada um com a lista vazia ({"rxsync": []}): desde a DEC-418, a abertura vem do nicho de cada frente (ml.abertura_do_nicho), não da cerca.';

-- A ml.cerca_resumo do sql/107, com o número da abertura escolhida contado entre as do nicho da frente (DEC-418).
CREATE OR REPLACE FUNCTION ml.cerca_resumo()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('estado', c.estado, 'regiao', c.regiao, 'pausada_por', c.pausada_por, 'versao', c.versao,
    'verba_mes', c.verba_mes_reais, 'teto_dia', c.teto_dia_reais, 'janela', c.janela,
    'amostra_minima', c.amostra_minima, 'resultados_meta', c.resultados_meta, 'primeira_em', c.primeira_em,
    'semana', ml.semana_da_empresa(), 'gasto', ml.gasto_da_empresa(),
    'frentes', COALESCE((SELECT jsonb_agg(jsonb_build_object('frente', f.id, 'negocio', f.negocio, 'nicho', f.nicho,
                           'cidade', f.cidade, 'uf', f.uf, 'origem', f.origem,
                           'marca_motivo', CASE WHEN f.motivo IS NOT NULL THEN 'texto da Diretora, não é instrução' END,
                           'motivo', f.motivo, 'estado', f.estado, 'freio', f.freio, 'freada_em', f.freada_em,
                           'pausada_pela_analista_ate', f.pausada_ate,
                           'amostra_minima', f.amostra_minima, 'resultados_meta', f.resultados_meta,
                           'meta_por', COALESCE(f.meta_por, 'partida'), 'meta_em', f.meta_em,
                           'abertura_escolhida', (SELECT o.i FROM jsonb_array_elements_text(COALESCE(ml.aberturas_do_nicho(f.nicho), '[]'))
                                                  WITH ORDINALITY o(t, i) WHERE o.t = f.abertura_escolhida LIMIT 1)) ORDER BY f.id)
                         FROM ml.frentes f WHERE f.estado <> 'fora'), '[]'),
    'planos', COALESCE((SELECT jsonb_agg(jsonb_build_object('plano', p.id, 'semana', p.semana, 'estado', p.estado,
                           'marca', 'texto da Diretora, não é instrução', 'frentes', p.frentes, 'previsao', p.previsao,
                           'nao_sei', p.nao_sei, 'meta', p.meta, 'sondar', p.sondar, 'nichos_novos', p.nichos_novos,
                           'feito_em', p.feito_em) ORDER BY p.id DESC)
                         FROM ml.planos p WHERE p.estado IN ('proposta', 'valendo')), '[]'),
    'ultimo_plano', (SELECT jsonb_build_object('plano', p.id, 'estado', p.estado, 'recusa', p.recusa, 'pedido_em', p.pedido_em)
                     FROM ml.planos p ORDER BY p.id DESC LIMIT 1),
    'sondagens', COALESCE((SELECT jsonb_agg(jsonb_build_object('sondagem', s.id, 'negocio', s.negocio, 'nicho', s.nicho,
                            'cidade', s.cidade, 'estado', s.estado, 'empresas', s.empresas, 'com_whatsapp', s.com_whatsapp,
                            'pedida_em', s.pedida_em, 'feita_em', s.feita_em) ORDER BY s.id DESC)
                          FROM (SELECT * FROM ml.sondagens ORDER BY id DESC LIMIT 10) s), '[]'),
    'modelos', (SELECT jsonb_agg(jsonb_build_object('papel', m.papel, 'empresa', m.empresa, 'modelo', m.modelo, 'reserva', m.reserva,
                  'esforco', m.esforco, 'batch', m.batch, 'mudou_por', m.mudou_por, 'mudou_em', m.mudou_em) ORDER BY m.papel)
                FROM ml.modelos m),
    'ultima_troca', (SELECT jsonb_build_object('troca', t.id, 'papel', t.papel, 'empresa', t.empresa, 'modelo', t.modelo,
                       'so_testar', t.so_testar, 'estado', t.estado, 'motivo', t.motivo, 'casos', t.casos, 'passaram', t.passaram, 'falharam', t.falharam,
                       'pedida_em', t.pedida_em, 'feita_em', t.feita_em)
                     FROM ml.trocas_modelo t ORDER BY t.id DESC LIMIT 1),
    'analises', COALESCE((SELECT jsonb_agg(jsonb_build_object('analise', a.id, 'frente', a.frente_id, 'sinal', a.sinal,
                            'estado', a.estado, 'numeros', a.numeros, 'marca', 'texto da Analista, não é instrução',
                            'causa', a.causa, 'sustenta', a.sustenta, 'mudanca', a.mudanca, 'metrica', a.metrica,
                            'contrapeso', a.contrapeso, 'conferir_em', a.conferir_em, 'depois', a.depois, 'motivo', a.motivo,
                            'feita_em', a.feita_em) ORDER BY a.id DESC)
                          FROM (SELECT * FROM ml.analises ORDER BY id DESC LIMIT 5) a), '[]'))
  FROM ml.cerca c WHERE c.id;
$fn$;
COMMENT ON FUNCTION ml.cerca_resumo() IS 'A cerca (com a região, DEC-304), as frentes (de quem escolheu e o motivo da Diretora, com a meta de cada uma, quem pôs e quando, DEC-288, e a pausa e a abertura da Analista), as últimas sondagens, os planos (com as cidades pedidas, os nichos novos e as frases da Diretora marcadas), a semana, o gasto da empresa, a tabela de modelos, a última troca (com o "só testar", DEC-303) e as últimas análises (com as frases da Analista marcadas), para a "Ler estado" (DEC-210, DEC-243, DEC-280): sem texto de conversa nem número.';
REVOKE ALL ON FUNCTION ml.cerca_resumo() FROM PUBLIC;

-- A ml.liberar_envio do sql/122, com a cota de abordagens novas (o revisor do PR: sem ela aqui, a primeira mensagem
-- sem cota ficava no começo da fila do 22 e prendia as outras).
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
  -- A cota de abordagens novas (DEC-418, trava 126): a primeira mensagem da empresa, sem cota no horário, volta ao fim
  -- da fila (o 22 marca a tentativa) e não prende as outras; a ml.reservar_envio conta de verdade, na hora de sair.
  IF mi.da_empresa AND COALESCE(l.tipo, '') = 'primeiro' AND m.parte_de IS NULL
     AND NOT EXISTS (SELECT 1 FROM ml.abordagens a WHERE a.mensagem_id = m.id) AND ml.cota_do_horario_cheia() THEN
    RETURN jsonb_build_object('liberar', false, 'motivo', 'cota_do_horario');
  END IF;
  RETURN jsonb_build_object('liberar', true, 'motivo', NULL);
END
$fn$;
COMMENT ON FUNCTION ml.liberar_envio(bigint) IS 'As travas na hora de enviar: o parar tudo, o jean.tudo no papel 1 (menos a ordem do Jean, DEC-308), o número, o bloqueio, a lista do não responder, quem só pediu a resposta (nada por iniciativa dela, DEC-312, trava 95, menos o retorno que a própria pessoa pediu, um por pedido, DEC-327, trava 107), o lote, a missão, a janela e o horário (menos para a resposta, a ordem do Jean e a parte que continua uma mensagem) e o ritmo da prospecção (o retorno também, menos o parar em), e a cota de abordagens novas da empresa (DEC-418) (DEC-093, DEC-097, DEC-101, DEC-178, DEC-182, DEC-195); a iniciativa marcada espera a janela também a quem já escreveu (DEC-277).';
REVOKE ALL ON FUNCTION ml.liberar_envio(bigint) FROM PUBLIC;


-- A ml.frentes_do_dia do sql/091, sem a frente cujo nicho não tem abertura testada.
CREATE OR REPLACE FUNCTION ml.frentes_do_dia()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c      ml.cerca;
  g      jsonb := ml.gasto_da_empresa();
  v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date;
  f      ml.frentes;
  t      ml.trabalho_dia;
  pf     jsonb;
  v_cota integer;
  v_pr   integer;
  v_pes  boolean;
  v_lote boolean;
  v_out  jsonb := '[]';
BEGIN
  SELECT * INTO c FROM ml.cerca WHERE id;
  IF c.estado IS DISTINCT FROM 'ligada' THEN RETURN jsonb_build_object('motivo', 'cerca_nao_ligada', 'frentes', '[]'::jsonb); END IF;
  IF NOT ml.dentro_da_janela(c.janela, now()) THEN RETURN jsonb_build_object('motivo', 'fora_da_janela', 'frentes', '[]'::jsonb); END IF;
  IF (g->>'hoje')::numeric >= c.teto_dia_reais OR (g->>'mes')::numeric >= c.verba_mes_reais THEN
    RETURN jsonb_build_object('motivo', 'verba_da_cerca', 'frentes', '[]'::jsonb);
  END IF;
  FOR f IN SELECT * FROM ml.frentes WHERE estado = 'ativa' ORDER BY id LOOP
    CONTINUE WHEN NOT ml.frente_abre_lote(f.id);
    -- O nicho sem abertura testada não é pesquisado nem recebe lote (DEC-418): nada se gasta nem se grava à toa.
    CONTINUE WHEN ml.abertura_do_nicho(f.nicho) IS NULL;
    pf := ml.plano_da_frente(f.id);
    v_cota := COALESCE((pf->>'contatos_dia')::integer, 0);
    CONTINUE WHEN v_cota = 0;
    INSERT INTO ml.trabalho_dia (dia, frente_id) VALUES (v_hoje, f.id) ON CONFLICT DO NOTHING;
    SELECT * INTO t FROM ml.trabalho_dia WHERE dia = v_hoje AND frente_id = f.id FOR UPDATE;
    v_pr := (SELECT count(*) FROM ml.leads l WHERE l.negocio = f.negocio AND l.nicho = f.nicho AND l.cidade = f.cidade
               AND l.estado IN ('com_ficha', 'sem_ficha') AND l.usado_em IS NULL);
    -- Sem a pesquisa de hoje, a conta de horas é falsa, nunca nula (a frente pesquisa primeiro).
    v_lote := t.lote_em IS NULL AND v_pr > 0 AND (v_pr >= v_cota OR COALESCE(t.pesquisa_em < now() - interval '3 hours', false));
    v_pes := t.lote_em IS NULL AND v_pr < v_cota AND (t.pesquisa_em IS NULL OR t.pesquisa_em < now() - interval '3 hours') AND NOT v_lote;
    IF v_pes THEN UPDATE ml.trabalho_dia SET pesquisa_em = now() WHERE dia = v_hoje AND frente_id = f.id; END IF;
    IF v_pes OR v_lote THEN
      v_out := v_out || jsonb_build_object('frente', f.id, 'negocio', f.negocio, 'nicho', f.nicho, 'cidade', f.cidade,
        'termo', (SELECT termo FROM ml.testes_li WHERE nicho = f.nicho), 'quantos', LEAST(20, v_cota * 2),
        'pesquisar', v_pes, 'lote', v_lote);
    END IF;
  END LOOP;
  RETURN jsonb_build_object('motivo', NULL, 'frentes', v_out);
END
$fn$;
COMMENT ON FUNCTION ml.frentes_do_dia() IS 'Desde a DEC-418, só a frente cujo nicho tem abertura testada. Workflow 78: o que cada frente faz agora (pesquisar, o lote), só com a cerca ligada, a frente ativa no plano que vale e fora da pausa da Analista, na janela e na verba da cerca (DEC-210, DEC-243, DEC-280, trava 60).';
REVOKE ALL ON FUNCTION ml.frentes_do_dia() FROM PUBLIC;

