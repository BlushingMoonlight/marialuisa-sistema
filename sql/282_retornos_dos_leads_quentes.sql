-- 282_retornos_dos_leads_quentes.sql — Os retornos aprovados pelo Jean, em 1, 3 e 7 dias, a quem recebeu o link do teste ou criou
-- a conta e não conectou o WhatsApp (DEC-533; trava 165; seção 3.33 de docs/fluxo/negocios.md).
-- Quem usa: o 93, de minuto em minuto (a ml.textos_fixos_a_enfileirar); o 97 (a confirmação); o 22 (a ml.liberar_envio).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: não. Nada sai no Merge.
-- O que é: tudo só com o touch point `rxsync.retornos_fixos`, que nasce construído e desligado (trava 87).
--   1. O link do teste que ela mandou a quem já conversava: 1, 3 e 7 dias depois, até a pessoa criar a conta ou responder.
--   2. A conta sem o WhatsApp: depois do texto do sql/280, no 3º e no 7º dia, só com a RXSync confirmando.
--   3. O 7º dia é o último: os retornos do CRM esperam enquanto estes correm e acabam junto com eles.
--   4. Vale com o Merge, também desligado: o retorno do CRM que cai porque a situação o desmente (sql/279) volta no máximo 2 vezes.
--      Na 3ª, fica parado esperando o Jean, que é avisado na hora; nunca vira perdido nem feito. Uma data nova recomeça a conta.
--      A retomada que acaba assim vai ao resumo do dia.
-- Funções recriadas a partir da última versão: touch_point_da_retomada (094); do 279, caso_desmentido,
--   conferir_situacao e devolver_a_vez; fim_da_prospeccao_encerrada (202), retornos_presos_a_avisar (261) e
--   aviso_para_o_resumo (271); do 281, as outras.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, ordem)
VALUES ('rxsync.retornos_fixos', 'rxsync', 'mandar os retornos aprovados pelo Jean, em 1, 3 e 7 dias, a quem recebeu o link do teste ou não conectou o WhatsApp (DEC-533)', false, true, 39)
ON CONFLICT (nome) DO NOTHING;

ALTER TABLE ml.retomadas DROP CONSTRAINT IF EXISTS retomadas_gatilho_check;
ALTER TABLE ml.retomadas ADD CONSTRAINT retomadas_gatilho_check
  CHECK (gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido', 'ficha.concluida', 'chat.iniciado', 'onboarding.parado',
                     'teste.acabando', 'whatsapp.caiu', 'cliente.golive', 'cliente.cancelamento', 'cliente.parou', 'cobranca.atrasada', 'teste.abertura',
                     'texto.retorno'));
ALTER TABLE ml.retomadas DROP CONSTRAINT IF EXISTS retomadas_texto_fixo_check;
ALTER TABLE ml.retomadas ADD CONSTRAINT retomadas_texto_fixo_check
  CHECK (texto_fixo IN ('mini_teste', 'cadastro_parado', 'conta_sem_whatsapp', 'teste_acabando', 'abertura',
                        'link_1_dia', 'link_3_dia', 'link_7_dia', 'conta_3_dia', 'conta_7_dia'));

ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS retorno_quedas smallint NOT NULL DEFAULT 0;
ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS retorno_espera_jean_em timestamptz;
ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS retorno_espera_avisado_em timestamptz;
COMMENT ON COLUMN ml.relacoes.retorno_quedas IS 'Quantas vezes o retorno caiu porque a situação na RXSync o desmentia, desde a última palavra da pessoa ou data nova (DEC-533).';
COMMENT ON COLUMN ml.relacoes.retorno_espera_jean_em IS 'Desde quando o retorno espera o Jean, porque caiu 3 vezes: sem data, sem virar perdido nem feito; vazio: não espera (DEC-533, trava 165).';
COMMENT ON COLUMN ml.relacoes.retorno_espera_avisado_em IS 'Quando o Jean foi avisado de que o retorno espera por ele (DEC-533).';

-- ---------- 1. O que para um retorno ----------
CREATE OR REPLACE FUNCTION ml.respondeu_ao_texto(p_contato bigint, p_momento text, p_desde timestamptz)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.contatos c ON c.marca = k.marca AND (c.numero_hmac = k.numero_hmac OR c.pessoa_id = k.pessoa_id)
                   JOIN ml.mensagens m ON m.contato_id = c.id
                 WHERE k.id = p_contato AND m.direcao = 'entrada' AND m.automatica IS NULL AND m.criada_em >= p_desde
                   -- O "ok, obrigado" a quem acabou de mandar o link não diz se a pessoa conseguiu.
                   AND NOT (p_momento = 'link_1_dia' AND ml.so_cortesia(m.texto)))
      -- A pergunta no chat do site também é a pessoa falando.
      OR EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.contatos c ON c.marca = k.marca AND c.numero_hmac = k.numero_hmac
                   JOIN ml.retomadas r ON r.contato_id = c.id
                 WHERE k.id = p_contato AND r.gatilho = 'chat.iniciado' AND r.criada_em >= p_desde);
$fn$;
COMMENT ON FUNCTION ml.respondeu_ao_texto(bigint, text, timestamptz) IS 'Se a pessoa escreveu desde então, por qualquer número dela na marca: a resposta automática não conta, nem a cortesia logo depois do link (DEC-533, trava 165).';
REVOKE ALL ON FUNCTION ml.respondeu_ao_texto(bigint, text, timestamptz) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.ja_criou_a_conta(p_contato bigint)
RETURNS boolean
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
-- Em plpgsql: num banco novo, a ml.passos_do_lead só nasce no sql/283, depois deste arquivo.
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM ml.contatos k JOIN ml.contatos x ON x.marca = k.marca
      AND (x.numero_hmac = k.numero_hmac OR x.pessoa_id = k.pessoa_id OR lower(x.email) = lower(k.email))
    WHERE k.id = p_contato
      AND (x.ref_clinica IS NOT NULL OR x.ref_externa LIKE 'CLI-_%'
           OR EXISTS (SELECT 1 FROM ml.origens_do_contato o WHERE o.contato_id = x.id AND o.marca = 'rxsync' AND o.evento = 'ficha.concluida')
           OR EXISTS (SELECT 1 FROM ml.passos_do_lead p WHERE p.contato_id = x.id)
           OR EXISTS (SELECT 1 FROM ml.retomadas r WHERE r.contato_id = x.id AND ml.caso_de_cliente(r.gatilho))));
END
$fn$;
COMMENT ON FUNCTION ml.ja_criou_a_conta(bigint) IS 'Se a pessoa já criou a conta na RXSync, por qualquer número ou pelo e-mail dela (DEC-533, trava 165).';
REVOKE ALL ON FUNCTION ml.ja_criou_a_conta(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.para_o_retorno_fixo(p_contato bigint, p_momento text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH rel AS (SELECT r.* FROM ml.contatos k JOIN ml.relacoes r ON r.pessoa_id = k.pessoa_id JOIN ml.tipos_crm t ON t.chave = r.tipo
               WHERE k.id = p_contato AND t.negocio = 'rxsync')
  SELECT CASE
    WHEN k.estado IN ('sem_interesse', 'nao_atende') OR EXISTS (SELECT 1 FROM rel WHERE etapa = 'perdido' OR parados_pelo_nao_em IS NOT NULL) THEN 'sem_interesse'
    -- A pessoa combinou outra data: vale a dela.
    WHEN ml.retorno_pedido_aberto(k.id) IS NOT NULL
      OR EXISTS (SELECT 1 FROM rel WHERE etapa = 'agora_nao' OR volta_em >= (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN 'resolvido'
    WHEN p_momento ~ '^link_' AND (ml.ja_criou_a_conta(k.id)
      OR EXISTS (SELECT 1 FROM rel WHERE etapa IN ('reuniao_marcada', 'reuniao_feita', 'ganho'))) THEN 'resolvido' END
  FROM ml.contatos k WHERE k.id = p_contato;
$fn$;
COMMENT ON FUNCTION ml.para_o_retorno_fixo(bigint, text) IS 'O que acaba com um retorno aprovado, fora a resposta: o não, a data que a pessoa combinou e, no link, a conta criada ou a reunião; vazio se nada (DEC-533, trava 165).';
REVOKE ALL ON FUNCTION ml.para_o_retorno_fixo(bigint, text) FROM PUBLIC;

-- O retorno que espera o Jean não tem data, venha a conta de onde vier; a palavra da pessoa e a data nova o soltam.
CREATE OR REPLACE FUNCTION ml.retorno_espera_o_jean()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.ultima_resposta_em IS DISTINCT FROM OLD.ultima_resposta_em OR (NEW.volta_em IS NOT NULL AND NEW.volta_em IS DISTINCT FROM OLD.volta_em) THEN
    NEW.retorno_quedas := 0; NEW.retorno_espera_jean_em := NULL; NEW.retorno_espera_avisado_em := NULL;
  END IF;
  IF NEW.retorno_espera_jean_em IS NOT NULL THEN NEW.retorno_em := NULL; END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.retorno_espera_o_jean() IS 'Gatilho da ml.relacoes (DEC-533, trava 165): o retorno que caiu 3 vezes fica sem data até a pessoa escrever ou haver data nova.';
REVOKE ALL ON FUNCTION ml.retorno_espera_o_jean() FROM PUBLIC;
DROP TRIGGER IF EXISTS zz_retorno_espera_o_jean ON ml.relacoes;
CREATE TRIGGER zz_retorno_espera_o_jean BEFORE UPDATE ON ml.relacoes FOR EACH ROW
  WHEN (OLD.retorno_quedas > 0 OR NEW.retorno_espera_jean_em IS NOT NULL) EXECUTE FUNCTION ml.retorno_espera_o_jean();

-- O que o Jean contou ou pediu desta relação (a etapa, a data, a volta dos retornos) também solta, mesmo com a data igual à
-- de antes; o próximo passo é dele, e não pede retorno dela.
CREATE OR REPLACE FUNCTION ml.jean_soltou_o_retorno()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.texto LIKE 'Próximo passo do Jean%' THEN RETURN NULL; END IF;
  IF NEW.texto LIKE '%os retornos voltam' THEN
    -- A ordem de voltar conta de agora, para nada sair na hora (trava 53); depois do 7º dia, ela também reabre o retorno.
    UPDATE ml.relacoes r SET retornos_feitos = 0, ultimo_retorno_em = NULL, retorno_base_em = now(), fim = CASE WHEN r.fim = 'fim_dos_retornos' THEN NULL ELSE r.fim END
    WHERE r.id = NEW.relacao_id AND (r.retorno_espera_jean_em IS NOT NULL
      OR EXISTS (SELECT 1 FROM ml.retomadas q JOIN ml.contatos k ON k.id = q.contato_id
                 WHERE k.pessoa_id = r.pessoa_id AND q.marca = 'rxsync' AND r.tipo = 'venda_rxsync' AND q.texto_fixo IN ('link_7_dia', 'conta_7_dia') AND q.passo > 0));
    IF NOT FOUND THEN
      UPDATE ml.relacoes SET retorno_quedas = 0 WHERE id = NEW.relacao_id AND retorno_quedas > 0;
      RETURN NULL;
    END IF;
  ELSIF NOT EXISTS (SELECT 1 FROM ml.relacoes WHERE id = NEW.relacao_id AND retorno_quedas > 0) THEN RETURN NULL;
  END IF;
  UPDATE ml.relacoes SET retorno_quedas = 0, retorno_espera_jean_em = NULL, retorno_espera_avisado_em = NULL WHERE id = NEW.relacao_id;
  PERFORM ml.ajustar_acompanhamento(NEW.relacao_id);
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.jean_soltou_o_retorno() IS 'Gatilho da ml.atividades (DEC-533, trava 165): a palavra do Jean sobre a relação zera as quedas do retorno e o solta.';
REVOKE ALL ON FUNCTION ml.jean_soltou_o_retorno() FROM PUBLIC;
DROP TRIGGER IF EXISTS jean_soltou_o_retorno ON ml.atividades;
CREATE TRIGGER jean_soltou_o_retorno AFTER INSERT ON ml.atividades FOR EACH ROW
  WHEN (NEW.tipo = 'jean_contou' AND NEW.relacao_id IS NOT NULL) EXECUTE FUNCTION ml.jean_soltou_o_retorno();

-- ---------- 2. Abrir os retornos, e os do CRM no lugar ----------
CREATE OR REPLACE FUNCTION ml.abrir_retornos_fixos()
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_ligado_em timestamptz; x record;
BEGIN
  SELECT mudado_em INTO v_ligado_em FROM ml.touch_points WHERE nome = 'rxsync.retornos_fixos' AND ligado AND construido;
  IF NOT FOUND THEN RETURN; END IF;
  -- O link do teste que saiu depois de ligar, a quem já tinha escrito a ela. Uma sequência por pessoa: a que já mandou um
  -- texto não abre outra.
  FOR x IN
    SELECT DISTINCT ON (k.numero_hmac) k.id, m.enviada_em
    FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE m.direcao = 'saida' AND m.estado = 'enviada' AND m.enviada_em > GREATEST(v_ligado_em, now() - interval '1 day')
      AND m.texto ~* '\mrxsync\.com\.br/contratar' AND k.marca = 'rxsync' AND k.numero IS NOT NULL AND k.ativo AND k.estado <> 'saiu'
      AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND mi.estado = 'em_andamento'
      AND EXISTS (SELECT 1 FROM ml.mensagens e JOIN ml.contatos c ON c.id = e.contato_id
                  WHERE c.numero_hmac = k.numero_hmac AND c.marca = k.marca AND e.direcao = 'entrada' AND e.automatica IS NULL AND e.criada_em <= m.enviada_em)
      AND NOT EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos c ON c.id = r.contato_id
                      WHERE (c.numero_hmac = k.numero_hmac OR c.pessoa_id = k.pessoa_id) AND c.marca = k.marca AND r.gatilho = 'texto.retorno'
                        AND (r.passo > 0 OR r.estado IN ('esperando', 'ativa') OR r.evento_em >= m.enviada_em))
      AND NOT ml.so_responder_na_marca(k.id) AND NOT ml.respondeu_ao_texto(k.id, 'link_1_dia', m.enviada_em)
      AND ml.para_o_retorno_fixo(k.id, 'link_1_dia') IS NULL
    ORDER BY k.numero_hmac, m.enviada_em DESC
  LOOP
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, texto_fixo, texto_fixo_em, detalhe)
    VALUES (x.id, 'rxsync', 'texto.retorno', x.enviada_em, x.enviada_em + interval '1 day', 'infinity', 'ativa', 'link_1_dia', x.enviada_em + interval '1 day',
            jsonb_build_object('de', 'link', 'base', x.enviada_em))
    ON CONFLICT DO NOTHING;
  END LOOP;
  -- O texto que saiu sem resposta abre o seguinte: o 3º e o 7º dia contam do começo, com pelo menos 2 e 4 dias desde o de antes.
  FOR x IN
    SELECT r.contato_id, r.texto_fixo_ref, m.enviada_em, b.base, n.proximo, n.de,
           CASE WHEN n.proximo LIKE '%\_7\_dia' THEN GREATEST(b.base + interval '7 days', m.enviada_em + interval '4 days')
                ELSE GREATEST(b.base + interval '3 days', m.enviada_em + interval '2 days') END AS em
    FROM ml.retomadas r JOIN ml.mensagens m ON m.id = r.texto_fixo_mensagem JOIN ml.contatos k ON k.id = r.contato_id
      JOIN (VALUES ('link_1_dia', 'link_3_dia', 'link'), ('link_3_dia', 'link_7_dia', 'link'),
                   ('conta_sem_whatsapp', 'conta_3_dia', 'conta'), ('conta_3_dia', 'conta_7_dia', 'conta')) n(antes, proximo, de) ON n.antes = r.texto_fixo
      CROSS JOIN LATERAL (SELECT COALESCE((r.detalhe->>'base')::timestamptz, r.evento_em) AS base) b
    WHERE r.marca = 'rxsync' AND r.passo > 0 AND r.estado = 'fim' AND r.motivo = 'tres_contatos' AND m.estado = 'enviada'
      AND m.enviada_em > GREATEST(v_ligado_em, now() - interval '10 days')
      AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
      AND NOT EXISTS (SELECT 1 FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id
                      WHERE (c.numero_hmac = k.numero_hmac OR c.pessoa_id = k.pessoa_id) AND c.marca = k.marca AND q.gatilho = 'texto.retorno'
                        AND (q.estado IN ('esperando', 'ativa') OR q.evento_em >= m.enviada_em
                             -- O texto que a pessoa já recebeu, ou um depois dele, não sai de novo.
                             OR (q.passo > 0 AND q.texto_fixo IN (n.proximo, n.de || '_7_dia'))))
      AND NOT ml.respondeu_ao_texto(k.id, n.proximo, m.enviada_em) AND ml.para_o_retorno_fixo(k.id, n.proximo) IS NULL
    ORDER BY r.id
  LOOP
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, texto_fixo, texto_fixo_em, texto_fixo_ref, detalhe)
    VALUES (x.contato_id, 'rxsync', 'texto.retorno', x.enviada_em, x.em, 'infinity', 'ativa', x.proximo, x.em, x.texto_fixo_ref,
            jsonb_build_object('de', x.de, 'base', x.base))
    ON CONFLICT DO NOTHING;
  END LOOP;
  -- Enquanto um retorno aprovado espera, o do CRM fica para depois dele: nunca os dois. Quem respondeu volta à conta de sempre.
  UPDATE ml.relacoes c SET retorno_em = r.texto_fixo_em + interval '10 days'
  FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id, ml.tipos_crm t
  WHERE r.gatilho = 'texto.retorno' AND r.estado IN ('esperando', 'ativa') AND c.pessoa_id = k.pessoa_id AND t.chave = c.tipo AND t.negocio = 'rxsync'
    AND c.aberta AND NOT c.retornos_parados AND c.retorno_em < r.texto_fixo_em + interval '2 days'
    AND NOT ml.respondeu_ao_texto(k.id, r.texto_fixo, r.evento_em) AND ml.para_o_retorno_fixo(k.id, r.texto_fixo) IS NULL;
  -- O 7º dia é o último: os retornos do CRM contam como feitos, e a data de sempre fecha a conversa, sem mais mensagem.
  FOR x IN
    SELECT DISTINCT c.id FROM ml.retomadas r JOIN ml.mensagens m ON m.id = r.texto_fixo_mensagem JOIN ml.contatos k ON k.id = r.contato_id
      JOIN ml.relacoes c ON c.pessoa_id = k.pessoa_id JOIN ml.tipos_crm t ON t.chave = c.tipo AND t.negocio = 'rxsync'
    WHERE r.texto_fixo IN ('link_7_dia', 'conta_7_dia') AND m.estado = 'enviada' AND m.enviada_em > now() - interval '30 days'
      AND c.aberta AND NOT c.retornos_parados AND c.retornos_feitos < ml.retornos_maximos(c.id)
      AND NOT ml.respondeu_ao_texto(k.id, r.texto_fixo, m.enviada_em)
      -- A data combinada e a ordem do Jean depois do 7º texto valem mais: ele fica com a relação.
      -- A data de antes do 7º texto já passou, e não segura nada.
      AND (c.volta_em IS NULL OR c.volta_em < (m.enviada_em AT TIME ZONE 'America/Sao_Paulo')::date) AND ml.retorno_pedido_aberto(k.id) IS NULL
      AND NOT EXISTS (SELECT 1 FROM ml.atividades a WHERE a.relacao_id = c.id AND a.tipo = 'jean_contou' AND a.quando >= m.enviada_em
                        AND a.texto NOT LIKE 'Próximo passo do Jean%')
  LOOP
    UPDATE ml.relacoes SET retornos_feitos = ml.retornos_maximos(id) WHERE id = x.id;
    PERFORM ml.agendar_retorno(x.id);
  END LOOP;
EXCEPTION WHEN others THEN
  -- Um erro aqui nunca segura os outros textos aprovados.
  RAISE WARNING 'retornos aprovados não abertos: %', SQLSTATE;
END
$fn$;
COMMENT ON FUNCTION ml.abrir_retornos_fixos() IS 'Chamada pela ml.textos_fixos_a_enfileirar (DEC-533, trava 165): abre o 1º, o 3º e o 7º dia de quem recebeu o link ou não conectou, só do que saiu depois de ligar; segura o retorno do CRM enquanto isso e o encerra no 7º dia.';
REVOKE ALL ON FUNCTION ml.abrir_retornos_fixos() FROM PUBLIC;

-- ---------- 3. As funções de antes, com os retornos ----------
CREATE OR REPLACE FUNCTION ml.touch_point_do_texto(p_momento text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_momento = 'abertura' THEN 'rxsync.teste_abertura' WHEN p_momento ~ '^(link|conta)_[137]_dia$' THEN 'rxsync.retornos_fixos' ELSE 'rxsync.textos_fixos' END;
$fn$;
COMMENT ON FUNCTION ml.touch_point_do_texto(text) IS 'O touch point de cada texto aprovado (DEC-531 a DEC-533).';
REVOKE ALL ON FUNCTION ml.touch_point_do_texto(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.touch_point_da_retomada(p_marca text, p_gatilho text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN ml.caso_de_cliente(p_gatilho) THEN ml.api_touch_point(p_marca, p_gatilho)
              WHEN p_marca = 'avx' AND p_gatilho = 'formulario.enviado' THEN 'avx.ficha'
              -- As entradas do site do RXSync (DEC-276): o touch point de cada uma.
              WHEN p_marca = 'rxsync' AND p_gatilho IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido') THEN ml.api_touch_point(p_marca, p_gatilho)
              -- O chat do site do RXSync (DEC-284): o rxsync.chat.
              WHEN p_marca = 'rxsync' AND p_gatilho = 'chat.iniciado' THEN 'rxsync.chat'
              -- Os retornos aprovados dos leads quentes (DEC-533): o deles, e nunca o <marca>.retomada.
              WHEN p_gatilho = 'texto.retorno' THEN 'rxsync.retornos_fixos'
              ELSE p_marca || '.retomada' END;
$fn$;

COMMENT ON FUNCTION ml.touch_point_da_retomada(text, text) IS 'O touch point que liga a vez: o <marca>.retomada na retomada; o avx.ficha na ficha da AVX (DEC-267); o rxsync.ficha, o rxsync.demonstracao e o rxsync.mini_teste nas entradas do RXSync (DEC-276); o rxsync.chat no chat do site (DEC-284); o do evento no caso da clínica (DEC-266, trava 87).';
REVOKE ALL ON FUNCTION ml.touch_point_da_retomada(text, text) FROM PUBLIC;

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
              ELSE interval '2 days' END;
$fn$;

COMMENT ON FUNCTION ml.prazo_do_caso(text) IS 'Até quando a retomada ou o caso da clínica vale, contado do evento (DEC-260, DEC-266); as boas-vindas do RXSync, 2 dias (DEC-276); o chat do site, 1 dia (DEC-284); o retorno aprovado, 10 dias do texto de antes (DEC-533).';
REVOKE ALL ON FUNCTION ml.prazo_do_caso(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.texto_aprovado_do_momento(p_momento text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE p_momento
    WHEN 'mini_teste' THEN 'Oi, boa tarde, aqui é a Maria, da RXSync. Vi que você fez o teste no site, me conta como foi?'
    WHEN 'cadastro_parado' THEN 'Oi [nome], boa tarde, aqui é a Maria, da RXSync. Vi que você começou o cadastro no nosso site e não chegou a terminar. Ficou alguma dúvida em que eu possa ajudar?'
    WHEN 'conta_sem_whatsapp' THEN 'Oi [nome], boa tarde, aqui é a Maria, da RXSync. Sua conta tá pronta e falta conectar o WhatsApp da clínica. Quer que eu te passe o passo a passo por aqui?'
    WHEN 'teste_acabando' THEN 'Oi [nome], boa tarde, aqui é a Maria, da RXSync. Seu teste vai até [data] e nada é cobrado sozinho. Como foi a assistente com os pacientes até aqui?'
    WHEN 'abertura' THEN 'Oi [nome], boa tarde, aqui é a Maria, da RXSync. A assistente já tá no ar. Manda um oi pro WhatsApp da clínica de um celular que não seja da equipe e me conta, ela respondeu?'
    WHEN 'link_1_dia' THEN 'Oi [nome], boa tarde, aqui é a Maria, da RXSync. Conseguiu criar a conta do teste? Se travou em alguma parte, me fala que eu te ajudo'
    WHEN 'link_3_dia' THEN 'Oi [nome], boa tarde, aqui é a Maria, da RXSync. O teste é de 7 dias, sem cartão, e só começa a contar quando a assistente entra no ar. Quer que eu te mande o link de novo?'
    WHEN 'conta_3_dia' THEN 'Oi [nome], boa tarde, aqui é a Maria, da RXSync. Se a agenda de vocês é no papel, dá pra mandar as fotos das páginas respondendo o e-mail da conta criada e a equipe lança. O que falta pra você conectar o WhatsApp?'
    WHEN 'link_7_dia' THEN 'Oi [nome], boa tarde, aqui é a Maria, da RXSync. Se não for a hora, sem problema. Quando quiser continuar é só me chamar por aqui'
    WHEN 'conta_7_dia' THEN 'Oi [nome], boa tarde, aqui é a Maria, da RXSync. Se não for a hora, sem problema. Quando quiser continuar é só me chamar por aqui'
  END;
$fn$;
COMMENT ON FUNCTION ml.texto_aprovado_do_momento(text) IS 'O texto que o Jean aprovou para cada momento, com o [nome] e a [data] (DEC-531, trava 163). Só muda por PR.';
REVOKE ALL ON FUNCTION ml.texto_aprovado_do_momento(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.resolve_o_texto(p_momento text, p_tipo text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((p_momento IN ('conta_sem_whatsapp', 'conta_3_dia', 'conta_7_dia') AND p_tipo IN ('cliente.golive', 'whatsapp.caiu', 'whatsapp.voltou', 'teste.acabando', 'cliente.pagou', 'cliente.cancelamento'))
               -- Qualquer aviso da clínica quer dizer que a conta existe: os retornos do link param (DEC-533).
               OR (p_momento ~ '^link_[137]_dia$' AND (ml.caso_de_cliente(p_tipo) OR p_tipo IN ('whatsapp.voltou', 'cliente.pagou')))
               OR (p_momento = 'abertura' AND p_tipo IN ('whatsapp.caiu', 'cliente.cancelamento'))
               OR (p_momento = 'teste_acabando' AND p_tipo IN ('cliente.pagou', 'cliente.cancelamento')), false);
$fn$;
COMMENT ON FUNCTION ml.resolve_o_texto(text, text) IS 'Se o evento da RXSync tira o motivo do texto aprovado: já criou a conta, já conectou, já pagou ou cancelou (DEC-531, trava 163).';
REVOKE ALL ON FUNCTION ml.resolve_o_texto(text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.estado_rxsync_resultado(p_retomada bigint, p_codigo integer, p_corpo jsonb)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; k ml.contatos; v text;
BEGIN
  SELECT * INTO r FROM ml.retomadas WHERE id = p_retomada FOR UPDATE;
  IF NOT FOUND OR r.estado_rxsync IS DISTINCT FROM 'esperando' THEN RETURN 'ignorado'; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = r.contato_id;
  v := CASE
    -- Só o papel 2 da RXSync (trava 82): outro contato nunca decide por aqui.
    WHEN k.id IS NULL OR k.marca IS DISTINCT FROM 'rxsync' OR k.papel_negocio IS DISTINCT FROM 2 THEN 'sem_resposta'
    -- A resposta certa: a clínica perguntada, por campos fixos e valores fixos. Nada do texto vira ordem.
    WHEN p_codigo = 200 AND jsonb_typeof(p_corpo) = 'object' AND p_corpo->>'tipo' = 'clinica' AND p_corpo->>'ref' = CASE WHEN r.texto_fixo IS NULL THEN k.ref_externa ELSE r.texto_fixo_ref END THEN
      -- Os textos aprovados (DEC-531): só segue o que a RXSync confirma agora.
      CASE WHEN r.texto_fixo IS NOT NULL AND (p_corpo->>'etapa' IN ('Cancelada', 'Dados apagados') OR p_corpo->'cancelamento_pedido' = 'true'::jsonb) THEN 'ja_saiu'
           WHEN r.texto_fixo IN ('conta_sem_whatsapp', 'conta_3_dia', 'conta_7_dia') AND (p_corpo->>'etapa' IN ('No ar', 'Suspensa', 'Congelada', 'Teste encerrado') OR p_corpo->'whatsapp_conectado' = 'true'::jsonb) THEN 'ja_voltou'
           WHEN r.texto_fixo IN ('conta_sem_whatsapp', 'conta_3_dia', 'conta_7_dia') AND NOT (p_corpo->>'etapa' IN ('Em teste', 'Em implantação') AND p_corpo->'whatsapp_conectado' = 'false'::jsonb) THEN 'sem_resposta'
           WHEN r.texto_fixo = 'abertura' AND p_corpo->'whatsapp_conectado' = 'false'::jsonb THEN 'fora_do_ar'
           WHEN r.texto_fixo = 'abertura' AND NOT COALESCE(p_corpo->>'etapa' IN ('Em teste', 'No ar') AND p_corpo->'whatsapp_conectado' = 'true'::jsonb, false) THEN 'sem_resposta'
           WHEN r.texto_fixo = 'teste_acabando' AND (p_corpo->>'etapa' <> 'Em teste' OR p_corpo->>'cobranca' <> 'sem_cobranca') THEN 'ja_tem'
           WHEN r.texto_fixo = 'teste_acabando' AND p_corpo->'whatsapp_conectado' = 'false'::jsonb THEN 'fora_do_ar'
           WHEN r.texto_fixo = 'teste_acabando' AND (p_corpo->>'etapa' IS NULL OR p_corpo->'whatsapp_conectado' IS DISTINCT FROM 'true'::jsonb) THEN 'sem_resposta'
           WHEN r.gatilho = 'teste.acabando' AND p_corpo->>'etapa' IN ('No ar', 'Aguardando dados', 'Em implantação') THEN 'ja_tem'
           WHEN r.gatilho = 'teste.acabando' AND p_corpo->>'etapa' IN ('Cancelada', 'Dados apagados') THEN 'ja_saiu'
           WHEN r.gatilho = 'cobranca.atrasada' AND p_corpo->>'cobranca' = 'em_dia' THEN 'ja_pagou'
           -- Só o booleano true; o texto "true", o nulo e o campo ausente seguem como hoje.
           WHEN r.gatilho = 'whatsapp.caiu' AND p_corpo->'whatsapp_conectado' = 'true'::jsonb THEN 'ja_voltou'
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
  ELSE
    UPDATE ml.retomadas SET estado_rxsync = v, proximo_em = LEAST(proximo_em, now()) WHERE id = r.id;
  END IF;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.estado_rxsync_resultado(bigint, integer, jsonb) IS 'Workflow 97 (DEC-439, DEC-441, trava 132): decide o caso pela resposta da RXSync, por campos e valores fixos; nunca guarda a resposta. O texto aprovado do fim do teste também para com o WhatsApp fora do ar (DEC-531).';
REVOKE ALL ON FUNCTION ml.estado_rxsync_resultado(bigint, integer, jsonb) FROM PUBLIC;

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
    -- Os retornos aprovados (DEC-533): o do link, só a quem ainda não tem conta; o da conta, só a quem falta conectar.
    WHEN p_gatilho = 'texto.retorno' AND p_detalhe->>'de' = 'link' THEN s.situacao <> 'sem_conta'
    WHEN p_gatilho = 'texto.retorno' THEN s.whatsapp IS TRUE OR s.situacao IN ('teste_vencido', 'suspensa', 'encerrada', 'cancelou')
    WHEN p_gatilho = 'whatsapp.caiu' THEN s.whatsapp IS TRUE OR s.situacao IN ('encerrada', 'cancelou')
    WHEN p_gatilho = 'cliente.golive' THEN s.situacao IN ('aguardando_dados', 'teste_vencido', 'suspensa', 'encerrada', 'cancelou')
    WHEN p_gatilho = 'cliente.parou' THEN s.em_uso IS TRUE OR s.situacao IN ('encerrada', 'cancelou')
    WHEN p_gatilho = 'cobranca.atrasada' THEN s.em_dia IS TRUE END
  FROM ml.situacoes_rxsync s
  WHERE s.contato_id = p_contato AND ml.situacao_vale(s.contato_id, s.consultada_em) AND ml.touch_point_ligado('rxsync.estado')), false);
$fn$;
COMMENT ON FUNCTION ml.caso_desmentido(text, jsonb, integer, bigint) IS 'Se a situação de agora desmente o motivo do caso (DEC-530, trava 162); desconhecida ou velha, não desmente nada.';
REVOKE ALL ON FUNCTION ml.caso_desmentido(text, jsonb, integer, bigint) FROM PUBLIC;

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
  IF FOUND AND r.texto_fixo IN ('conta_sem_whatsapp', 'conta_3_dia', 'conta_7_dia', 'teste_acabando') AND r.estado_rxsync = 'seguir' AND r.texto_fixo_perguntado_em > now() - interval '45 minutes' THEN
    RETURN CASE WHEN ml.caso_desmentido(CASE r.texto_fixo WHEN 'conta_sem_whatsapp' THEN 'onboarding.parado' WHEN 'teste_acabando' THEN 'teste.acabando' ELSE 'texto.retorno' END, '{}', 0, m.contato_id)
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

CREATE OR REPLACE FUNCTION ml.devolver_a_vez(p_mensagem bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE m ml.mensagens; r ml.retomadas; u record;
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
    -- O retorno não conta como feito: volta no próximo dia útil. Na 3ª queda sem palavra da pessoa nem data nova, fica parado
    -- esperando o Jean, que é avisado (a ml.retornos_presos_a_avisar): a pessoa não recebeu nada, e isso não é "sem resposta" (DEC-533).
    FOR u IN SELECT r2.id, r2.pessoa_id, k.missao_id, r2.retorno_quedas + 1 AS n FROM ml.relacoes r2 JOIN ml.contatos k ON k.id = r2.contato_id
             WHERE r2.contato_id = m.contato_id AND r2.aberta AND NOT r2.retornos_parados AND r2.retorno_em <= now() FOR UPDATE OF r2 LOOP
      UPDATE ml.relacoes SET retorno_quedas = u.n, retorno_em = ml.somar_dias_uteis(now(), 1),
        retorno_espera_jean_em = CASE WHEN u.n >= 3 THEN now() END, retorno_espera_avisado_em = NULL WHERE id = u.id;
      INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
      VALUES (u.pessoa_id, u.id, u.missao_id, 'ela', 'retorno', 'O retorno não saiu, porque a situação na RXSync o desmentia; '
              || CASE WHEN u.n < 3 THEN 'fica para o próximo dia útil' ELSE 'foi a 3ª vez, e ele espera o Jean' END);
    END LOOP;
  ELSIF m.iniciativa = 'retomada' THEN
    SELECT * INTO r FROM ml.retomadas x WHERE x.contato_id = m.contato_id AND x.passo > 0 AND x.ultima_vez_em <= m.criada_em
    ORDER BY x.ultima_vez_em DESC, x.id DESC LIMIT 1 FOR UPDATE;
    -- Na 3ª queda da retomada, a vez fica gasta, e o Jean sabe pelo resumo do dia (DEC-533).
    IF FOUND AND r.texto_fixo IS NULL AND r.detalhe->>'caiu_pelo_texto' = '2' THEN
      UPDATE ml.retomadas SET detalhe = detalhe || '{"caiu_pelo_texto": 3}' WHERE id = r.id;
    ELSIF FOUND AND r.texto_fixo IS NULL AND COALESCE((r.detalhe->>'caiu_pelo_texto')::integer, 0) < 2 AND (r.estado = 'ativa' OR (r.estado = 'fim' AND r.motivo = 'tres_contatos')) THEN
      BEGIN
        UPDATE ml.retomadas SET passo = passo - 1, detalhe = detalhe || jsonb_build_object('caiu_pelo_texto', COALESCE((detalhe->>'caiu_pelo_texto')::integer, 0) + 1), estado = 'ativa', motivo = NULL, acabou_em = NULL,
          proximo_em = CASE WHEN gatilho = 'whatsapp.caiu' THEN now() + interval '1 hour' ELSE ml.somar_dias_uteis(now(), 1) END
        WHERE id = r.id;
      -- Outra vez do contato já abriu: fica com ela.
      EXCEPTION WHEN unique_violation THEN NULL;
      END;
    END IF;
  END IF;
END
$fn$;
COMMENT ON FUNCTION ml.devolver_a_vez(bigint) IS 'A mensagem que a conferência do texto tirou da fila não conta: o retorno fica para o próximo dia útil, e a vez da retomada volta, dentro do prazo do caso (DEC-530); na 3ª queda, o retorno espera o Jean, e a retomada acaba (DEC-533).';
REVOKE ALL ON FUNCTION ml.devolver_a_vez(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.fim_da_prospeccao_encerrada(p_relacao bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.prospeccao_encerrada(r.id) AND r.retorno_base_em IS NOT NULL AND r.retorno_espera_jean_em IS NULL
         AND ml.somar_dias_uteis(r.retorno_base_em, CASE WHEN r.etapa = 'contatado' THEN 5
                                                         WHEN r.etapa = 'proposta_enviada' THEN 3 ELSE 2 END) <= now()
  FROM ml.relacoes r WHERE r.id = p_relacao;
$fn$;
COMMENT ON FUNCTION ml.fim_da_prospeccao_encerrada(bigint) IS 'Na prospecção encerrada, a relação já pode fechar: passou a janela de silêncio de sempre desde a última mensagem (5 dias úteis no contatado, 3 na proposta, 2 nas outras), sem esperar a data de um retorno que não vem mais (DEC-437).';
REVOKE ALL ON FUNCTION ml.fim_da_prospeccao_encerrada(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.retornos_presos_a_avisar()
RETURNS TABLE (contato_id bigint, missao_id bigint, motivo text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral;
BEGIN
  PERFORM ml.religar_relacoes();
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR g.retornos_pausados OR NOT g.numero_no_ar OR NOT ml.dentro_da_janela(ml.janela_padrao(), now()) THEN RETURN; END IF;
  RETURN QUERY
  WITH p AS (
    SELECT q.* FROM ml.retornos_presos() q JOIN ml.relacoes r ON r.id = q.relacao_id
    WHERE r.preso_avisado_de IS DISTINCT FROM r.retorno_em
    ORDER BY q.vencido_em, q.relacao_id LIMIT 5
  ), u AS (
    UPDATE ml.relacoes r SET preso_avisado_de = r.retorno_em FROM p WHERE r.id = p.relacao_id RETURNING r.id
  )
  SELECT p.contato_id, p.missao_id, p.motivo FROM p JOIN u ON u.id = p.relacao_id ORDER BY p.vencido_em, p.relacao_id;
  -- O retorno que caiu 3 vezes porque a situação na RXSync o desmentia espera o Jean (DEC-533): vai na hora.
  RETURN QUERY
  WITH u AS (
    UPDATE ml.relacoes r SET retorno_espera_avisado_em = now()
    FROM ml.contatos k WHERE k.id = r.contato_id AND r.aberta AND NOT r.retornos_parados AND r.retorno_espera_jean_em IS NOT NULL AND r.retorno_espera_avisado_em IS NULL
      AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
    RETURNING r.contato_id AS c, k.missao_id AS mi)
  SELECT u.c, u.mi, 'situacao_desmente'::text FROM u ORDER BY u.c;
  -- A retomada que acabou do mesmo jeito: uma linha no resumo do dia.
  RETURN QUERY
  WITH u AS (
    UPDATE ml.retomadas t SET detalhe = t.detalhe || '{"queda_avisada": true}'
    FROM ml.contatos k WHERE k.id = t.contato_id AND t.detalhe->>'caiu_pelo_texto' = '3' AND NOT t.detalhe ? 'queda_avisada'
      AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
    RETURNING t.contato_id AS c, k.missao_id AS mi)
  SELECT u.c, u.mi, 'retomada_desmentida'::text FROM u ORDER BY u.c;
END
$fn$;
COMMENT ON FUNCTION ml.retornos_presos_a_avisar() IS 'Workflow 61: religa a relação presa no contato antigo e devolve os retornos vencidos que não podem sair, com o motivo, para o 30 avisar o Jean uma vez por retorno, na janela padrão (DEC-512, trava 148).';
REVOKE ALL ON FUNCTION ml.retornos_presos_a_avisar() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.aviso_para_o_resumo(p_evento text, p_missao bigint, p_detalhe text)
RETURNS boolean
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_pref text; d jsonb; v_esc bigint;
BEGIN
  IF NOT ml.resumo_do_dia_ligado() THEN RETURN false; END IF;
  -- O alarme do sistema e o que vai pelos dois canais têm o caminho deles (DEC-300, DEC-341, DEC-514, DEC-519).
  IF ml.aviso_do_sistema(p_evento, p_detalhe) OR ml.aviso_nos_dois(p_evento, p_detalhe) THEN RETURN false; END IF;
  -- A preferência da missão manda (o "mudar avisos").
  v_pref := (SELECT ml.simplificar(p.preferencia) FROM ml.avisos_preferencias p WHERE p.missao_id = p_missao);
  IF p_evento IN ('quer_fechar', 'precisa_do_jean', 'mensagem_depois_do_parecer', 'parecer_pronto', 'lead', 'recado') THEN
    -- O "não me avise" segura e não vai a resumo nenhum (a ml.aviso_vai_agora); o "só no resumo" vai ao resumo.
    IF v_pref ~ '(nao (me )?avis|nao precisa (me )?avis|sem avis)' THEN RETURN false; END IF;
    IF v_pref ~ '(so (no |pelo |por )?resumo|apenas (no |pelo |por )?resumo)' THEN RETURN true; END IF;
  END IF;
  -- O "me avise na hora" da missão deixa na hora também o que iria ao resumo.
  IF v_pref ~ '\mna hora\M' AND v_pref !~ '\m(nao|nem|nada|sem|so|apenas)\M' THEN RETURN false; END IF;
  -- O retorno que caiu 3 vezes espera uma data do Jean (DEC-533): na hora.
  IF p_evento = 'fim_dos_retornos' AND p_detalhe ~ '"preso": ?"situacao_desmente"' THEN RETURN false; END IF;
  IF p_evento IN ('missao_parada', 'fim_dos_retornos', 'sem_receber', 'abertura_adiada', 'parecer_pronto', 'pergunta_crm',
                  'esquecido', 'parte_da_verba', 'frente_voltou') THEN RETURN true; END IF;
  -- O plano que já vale e a análise da Analista; o plano que espera o "pode" vai na hora.
  IF p_evento = 'plano' THEN RETURN COALESCE(p_detalhe, '') ~ '^plano [0-9]{1,9} semana [0-9]{1,4} valendo( |$)'; END IF;
  IF p_evento = 'analise' THEN RETURN COALESCE(p_detalhe, '') ~ '^analise [0-9]{1,9} frente [0-9]{1,9} '; END IF;
  -- As escaladas: só a que nasceu de resposta automática.
  IF p_evento IN ('escalada', 'contato_pausado') THEN
    RETURN ml.escalada_so_automatica(substring(p_detalhe FROM '^escalada ([0-9]{1,9}) ')::bigint);
  END IF;
  IF p_evento NOT IN ('contato_respondeu', 'pergunta_ao_jean', 'resposta_retida', 'escaladas_esperando', 'retomada') THEN RETURN false; END IF;
  -- Daqui em diante, o detalhe é o JSON do banco; o que não se lê vai na hora.
  BEGIN d := p_detalhe::jsonb; EXCEPTION WHEN OTHERS THEN RETURN false; END;
  IF jsonb_typeof(d) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
  IF p_evento = 'contato_respondeu' THEN
    -- Só com ela seguindo a conversa; quem ficou sem resposta vai na hora.
    RETURN COALESCE(d->>'contato', '') ~ '^[0-9]{1,18}$' AND COALESCE(d->>'parada', '') = '' AND COALESCE(d->>'sem_resposta', '') <> 'true';
  ELSIF p_evento = 'retomada' THEN
    -- A segunda novidade sobre um lead que já foi avisado (o lead novo é sempre na hora); o caso de cliente, na hora.
    RETURN COALESCE(d->>'gatilho', '') IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido', 'chat.iniciado', 'cliente.golive')
       AND EXISTS (SELECT 1 FROM ml.touch_points t WHERE t.nome = 'geral.lead_novo' AND t.ligado AND t.construido);
  ELSIF p_evento = 'escaladas_esperando' THEN
    RETURN jsonb_typeof(d->'escaladas') = 'array' AND jsonb_array_length(d->'escaladas') > 0
       AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(d->'escaladas') x
                       WHERE NOT ml.escalada_so_automatica(CASE WHEN x->>'esc' ~ '^[0-9]{1,18}$' THEN (x->>'esc')::bigint END));
  END IF;
  -- A retida que já teve o texto pronto ou a frase do roteiro no lugar não espera o Jean.
  IF p_evento = 'resposta_retida' AND (COALESCE(btrim(d->>'resposta_pronta'), '') <> '' OR COALESCE(btrim(d->>'frase_roteiro'), '') <> '') THEN RETURN true; END IF;
  v_esc := CASE WHEN COALESCE(d->>'escalada', '') ~ '^[0-9]{1,18}$' THEN (d->>'escalada')::bigint END;
  RETURN ml.escalada_so_automatica(v_esc);
END
$fn$;
COMMENT ON FUNCTION ml.aviso_para_o_resumo(text, bigint, text) IS 'Este aviso espera o resumo do dia (DEC-522, trava 155)? A regra inteira, num lugar só; o que ela não reconhece, ou não consegue ler, vai na hora. A tabela: docs/fluxo/negocios.md, seção 1.4.';

CREATE OR REPLACE FUNCTION ml.texto_fixo_da_vez()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_dias integer;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    -- A vez marcada nunca volta ao caminho da IA, venha a mudança de onde vier (o 97, por exemplo, solta a espera).
    IF NEW.texto_fixo IS NOT NULL THEN NEW.proximo_em := 'infinity'; END IF;
    -- O fim do teste vale até o último dia do teste, e não pelas 48 horas do caso, que o 61 fecha como 'fim' e 'prazo'.
    IF NEW.texto_fixo = 'teste_acabando' AND NEW.estado = 'fim' AND NEW.motivo = 'prazo' AND OLD.estado IN ('esperando', 'ativa')
       AND left(NEW.detalhe->>'termina_em', 10)::date >= (now() AT TIME ZONE 'America/Sao_Paulo')::date THEN
      NEW.estado := OLD.estado; NEW.motivo := OLD.motivo; NEW.acabou_em := OLD.acabou_em;
    END IF;
    -- O "ok, obrigado" ao link e a resposta automática não param os retornos aprovados (DEC-533), que o 61 pararia.
    IF NEW.gatilho = 'texto.retorno' AND NEW.motivo = 'respondeu' AND OLD.estado IN ('esperando', 'ativa')
       AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = NEW.contato_id AND m.direcao = 'entrada' AND m.criada_em >= NEW.evento_em)
       AND NOT ml.respondeu_ao_texto(NEW.contato_id, NEW.texto_fixo, NEW.evento_em) THEN
      NEW.estado := OLD.estado; NEW.motivo := OLD.motivo; NEW.acabou_em := OLD.acabou_em;
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.marca <> 'rxsync' THEN RETURN NEW; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = NEW.contato_id;
  -- O número da assistente da clínica: quem responde é ela. Só a resposta ao chat do site segue.
  IF NEW.gatilho <> 'chat.iniciado' AND EXISTS (SELECT 1 FROM ml.contatos x WHERE x.marca = NEW.marca AND x.numero_hmac = k.numero_hmac AND x.numero_da_assistente_em IS NOT NULL) THEN
    RETURN NULL;
  END IF;
  -- O teste de abertura já nasce marcado, com a hora dele (DEC-532).
  IF NEW.gatilho IN ('teste.abertura', 'texto.retorno') THEN RETURN NEW; END IF;
  -- Depois do último retorno da conta sem o WhatsApp, o aviso de que ela continua parada não abre mais nada (DEC-533); o do
  -- contrato já pago, sim.
  IF NEW.gatilho = 'onboarding.parado' AND COALESCE(NEW.detalhe->>'etapa', '') NOT IN ('em_implantacao', 'pago')
     AND EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos x ON x.id = r.contato_id
                 WHERE r.texto_fixo = 'conta_7_dia' AND r.passo > 0 AND r.marca = NEW.marca
                   AND (x.numero_hmac = k.numero_hmac OR r.texto_fixo_ref = k.ref_clinica)) THEN RETURN NULL; END IF;
  IF NOT ml.touch_point_ligado('rxsync.textos_fixos') THEN RETURN NEW; END IF;
  IF NEW.gatilho = 'ficha.concluida' THEN
    -- No lugar das boas-vindas, 1 hora depois do cadastro concluído.
    NEW.texto_fixo := 'conta_sem_whatsapp';
    NEW.comeca_em := NEW.evento_em + interval '1 hour';
  ELSIF NEW.gatilho = 'mini_teste.concluido' THEN
    -- Quem já criou a conta não recebe a pergunta do mini teste.
    IF EXISTS (SELECT 1 FROM ml.origens_do_contato o JOIN ml.contatos x ON x.id = o.contato_id
               WHERE o.marca = NEW.marca AND o.evento = 'ficha.concluida' AND x.numero_hmac = k.numero_hmac) THEN RETURN NULL; END IF;
    NEW.texto_fixo := 'mini_teste';
  ELSIF NEW.gatilho = 'ficha.iniciada' THEN
    NEW.texto_fixo := 'cadastro_parado';
  ELSIF NEW.gatilho = 'onboarding.parado' THEN
    IF NEW.detalhe->>'etapa' = 'conectar_whatsapp' THEN
      -- Quem concluiu pouco antes de o touch point ligar já recebeu, ou vai receber, as boas-vindas: um dos dois só.
      IF EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos x ON x.id = r.contato_id
                 WHERE r.gatilho = 'ficha.concluida' AND r.texto_fixo IS NULL AND r.marca = NEW.marca AND r.criada_em > now() - interval '7 days'
                   AND (r.passo > 0 OR r.estado IN ('esperando', 'ativa')) AND x.numero_hmac = k.numero_hmac) THEN RETURN NULL; END IF;
      -- O aviso da RXSync de que ela não conectou: vale no lugar da vez que ainda espera; se o texto já foi, nada.
      IF EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos x ON x.id = r.contato_id
                 WHERE r.texto_fixo = 'conta_sem_whatsapp' AND r.marca = NEW.marca AND r.passo > 0 AND r.criada_em > now() - interval '30 days'
                   AND (x.numero_hmac = k.numero_hmac OR x.ref_clinica = k.ref_clinica)) THEN RETURN NULL; END IF;
      UPDATE ml.retomadas r SET estado = 'parada', motivo = 'resolvido', acabou_em = now()
      FROM ml.contatos x
      WHERE x.id = r.contato_id AND r.texto_fixo = 'conta_sem_whatsapp' AND r.marca = NEW.marca AND r.estado IN ('esperando', 'ativa')
        AND (x.numero_hmac = k.numero_hmac OR x.ref_clinica = k.ref_clinica);
      NEW.texto_fixo := 'conta_sem_whatsapp';
    ELSE
      -- O aviso do 3º dia de quem já recebeu (ou vai receber) o texto da conta sem o WhatsApp não sai em dobro. O do
      -- contrato parado (15 dias ou mais) e o de quem parou antes de conectar seguem como antes.
      v_dias := CASE WHEN NEW.detalhe->>'dias_parado' ~ '^[0-9]{1,3}$' THEN (NEW.detalhe->>'dias_parado')::integer ELSE 0 END;
      IF v_dias < 15 AND EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos x ON x.id = r.contato_id
                                 WHERE r.texto_fixo = 'conta_sem_whatsapp' AND r.marca = NEW.marca AND r.criada_em > now() - interval '30 days'
                                   AND (x.numero_hmac = k.numero_hmac OR x.ref_clinica = k.ref_clinica)) THEN RETURN NULL; END IF;
      RETURN NEW;
    END IF;
  ELSIF NEW.gatilho = 'teste.acabando' AND NEW.detalhe->>'termina_em' ~ '^\d{4}-\d{2}-\d{2}' THEN
    NEW.texto_fixo := 'teste_acabando';
  ELSE
    RETURN NEW;
  END IF;
  NEW.texto_fixo_em := COALESCE(NEW.comeca_em, now());
  NEW.proximo_em := 'infinity';
  NEW.texto_fixo_ref := NULLIF(current_setting('ml.ref_da_clinica', true), '');
  -- A pergunta à RXSync sai na hora de mandar, e não agora.
  NEW.estado_rxsync := NULL;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.texto_fixo_da_vez() IS 'Gatilho da ml.retomadas (DEC-531, trava 163): com o rxsync.textos_fixos ligado, a vez que abre num dos quatro momentos manda o texto aprovado, fora do caminho da IA; as boas-vindas e o aviso repetido da conta parada não abrem. Nada abre, ligado ou não, para o número da assistente de uma clínica.';
REVOKE ALL ON FUNCTION ml.texto_fixo_da_vez() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.textos_fixos_a_enfileirar()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE g ml.estado_geral; x record; k ml.contatos; mi ml.missoes; v_txt text; v_msg bigint; v_motivo text; n integer := 0; v_hora boolean; v_data date;
BEGIN
  PERFORM ml.abrir_retornos_fixos();
  v_hora := ml.hora_do_texto_fixo(now());
  -- O que foi à fila e não saiu: desligado, sai da fila e acaba; fora do horário, sai da fila e espera o próximo dia útil.
  FOR x IN
    SELECT r.id, r.texto_fixo_mensagem AS msg, NOT ml.touch_point_ligado(ml.touch_point_do_texto(r.texto_fixo)) AS desligado
    FROM ml.retomadas r JOIN ml.mensagens m ON m.id = r.texto_fixo_mensagem
    WHERE m.estado = 'na_fila' AND m.tentou_em IS DISTINCT FROM 'infinity'::timestamptz
      AND (NOT v_hora OR NOT ml.touch_point_ligado(ml.touch_point_do_texto(r.texto_fixo)))
    ORDER BY r.id FOR UPDATE OF r, m SKIP LOCKED
  LOOP
    UPDATE ml.mensagens SET estado = 'descartada', motivo = CASE WHEN x.desligado THEN 'texto_desligado' ELSE 'espera_dia_util' END WHERE id = x.msg;
    IF x.desligado THEN
      UPDATE ml.retomadas SET estado = 'parada', motivo = 'desligada', acabou_em = now() WHERE id = x.id;
    ELSE
      BEGIN
        UPDATE ml.retomadas SET estado = 'ativa', motivo = NULL, acabou_em = NULL, passo = 0, texto_fixo_mensagem = NULL, estado_rxsync = NULL, texto_fixo_perguntado_em = NULL WHERE id = x.id;
      EXCEPTION WHEN unique_violation THEN NULL;  -- Outra vez da mesma pessoa abriu enquanto isso: a de agora vale.
      END;
    END IF;
  END LOOP;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  IF g.parado OR NOT g.numero_no_ar OR NOT v_hora THEN RETURN 0; END IF;
  FOR x IN SELECT r.* FROM ml.retomadas r
           WHERE r.texto_fixo IS NOT NULL AND r.estado IN ('esperando', 'ativa') AND r.passo = 0 AND r.texto_fixo_em <= now()
           ORDER BY r.texto_fixo_em, r.id LIMIT 200 FOR UPDATE SKIP LOCKED
  LOOP
    EXIT WHEN n >= 5;
    SELECT * INTO k FROM ml.contatos WHERE id = x.contato_id;
    SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
    v_data := CASE WHEN x.detalhe->>'termina_em' ~ '^\d{4}-\d{2}-\d{2}' THEN left(x.detalhe->>'termina_em', 10)::date END;
    v_motivo := CASE
      WHEN k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
        OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
        OR EXISTS (SELECT 1 FROM ml.nao_responder b WHERE b.numero_hmac = k.numero_hmac)
        -- Quem só pediu a resposta no chat do site (trava 95).
        OR ml.so_responder_na_marca(k.id) THEN 'saiu'
      -- O número passou a ser o da assistente da clínica.
      WHEN EXISTS (SELECT 1 FROM ml.contatos c WHERE c.marca = x.marca AND c.numero_hmac = k.numero_hmac AND c.numero_da_assistente_em IS NOT NULL) THEN 'resolvido'
      WHEN NOT ml.touch_point_ligado(ml.touch_point_do_texto(x.texto_fixo)) OR NOT ml.retomada_ligada(x.marca, x.gatilho) THEN 'desligada'
      -- A resposta em qualquer conversa dela na marca.
      WHEN x.gatilho = 'texto.retorno' THEN CASE WHEN ml.respondeu_ao_texto(k.id, x.texto_fixo, x.evento_em) THEN 'respondeu' ELSE ml.para_o_retorno_fixo(k.id, x.texto_fixo) END
      WHEN EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos c ON c.id = m.contato_id
                   WHERE c.numero_hmac = k.numero_hmac AND c.marca = x.marca AND m.direcao = 'entrada' AND m.automatica IS NULL
                     AND m.criada_em >= x.evento_em) THEN 'respondeu'
      -- O texto diz até quando vai o teste: depois do dia, ele não é mais verdade.
      WHEN x.texto_fixo = 'teste_acabando' AND (v_data IS NULL OR v_data < (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN 'prazo'
    END;
    IF v_motivo IS NOT NULL THEN
      UPDATE ml.retomadas SET estado = 'parada', motivo = v_motivo, acabou_em = now() WHERE id = x.id;
      CONTINUE;
    END IF;
    -- O que espera, sem perder a vez (o prazo de sempre acaba com ela).
    CONTINUE WHEN x.estado_rxsync IS NOT DISTINCT FROM 'esperando'
      OR NOT k.ativo OR k.pausado_em IS NOT NULL OR k.segurada_em IS NOT NULL OR mi.estado <> 'em_andamento' OR mi.pausada_pela IS NOT NULL
      OR NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now())
      OR ml.numero_tem_fila(k.id)
      -- O retorno também espera quem está com o Jean e a pausa de todos os retornos (DEC-533).
      OR (x.gatilho = 'texto.retorno' AND (g.retornos_pausados OR k.estado IN ('precisa_do_jean', 'quer_fechar')))
      -- A conversa da empresa com a frente parada: a mensagem ficaria presa na fila; aqui, o prazo da vez acaba com ela.
      OR (mi.da_empresa AND NOT ml.frente_trabalha(mi.frente_id))
      -- O Jean parou os retornos desta pessoa, ou ela espera uma resposta dele.
      OR EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo WHERE r.pessoa_id = k.pessoa_id AND t.negocio = x.marca
                   AND r.retornos_parados AND (r.parados_pela_assistente_em IS NULL OR r.parados_pelo_jean_em IS NOT NULL
                        OR r.parados_pelo_nao_em IS NOT NULL OR r.parados_por_robo_em IS NOT NULL))
      OR EXISTS (SELECT 1 FROM ml.escaladas s JOIN ml.contatos c ON c.id = s.contato_id WHERE c.numero_hmac = k.numero_hmac AND s.estado = 'esperando')
      -- A clínica com o WhatsApp fora do ar recebe o aviso da queda, não a pergunta do fim do teste.
      OR (x.texto_fixo IN ('teste_acabando', 'abertura') AND EXISTS (SELECT 1 FROM ml.retomadas q JOIN ml.contatos c ON c.id = q.contato_id
            WHERE c.numero_hmac = k.numero_hmac AND q.gatilho = 'whatsapp.caiu' AND q.estado IN ('esperando', 'ativa')))
      -- No meio de uma conversa, o texto espera 1 hora de silêncio; o teste de abertura, que é para já, 15 minutos.
      OR EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos c ON c.id = m.contato_id
                 WHERE c.numero_hmac = k.numero_hmac AND c.marca = x.marca AND m.estado <> 'descartada'
                   AND GREATEST(m.criada_em, m.enviada_em) > now() - CASE WHEN x.texto_fixo = 'abertura' THEN interval '15 minutes' ELSE interval '1 hour' END);
    -- A conta, a abertura e o fim do teste afirmam como a clínica está: só saem com a RXSync confirmando agora (a resposta vale 45
    -- minutos). Sem o rxsync.estado, ou sem resposta, o texto espera, e o prazo acaba com ele.
    IF x.texto_fixo IN ('conta_sem_whatsapp', 'conta_3_dia', 'conta_7_dia', 'teste_acabando', 'abertura')
       AND NOT (x.estado_rxsync IS NOT DISTINCT FROM 'seguir' AND x.texto_fixo_perguntado_em > now() - interval '45 minutes') THEN
      IF ml.touch_point_ligado('rxsync.estado') AND (x.texto_fixo_perguntado_em IS NULL OR x.texto_fixo_perguntado_em <= now() - interval '45 minutes') THEN
        UPDATE ml.retomadas SET estado_rxsync = 'esperando', texto_fixo_perguntado_em = now() WHERE id = x.id;
      END IF;
      CONTINUE;
    END IF;
    v_txt := ml.montar_texto_fixo(x.texto_fixo, k.nome, k.empresa_site, v_data, now());
    IF v_txt IS NULL THEN
      UPDATE ml.retomadas SET estado = 'parada', motivo = 'sem_texto', acabou_em = now() WHERE id = x.id;
      CONTINUE;
    END IF;
    v_msg := ml.enfileirar_resposta(k.id, v_txt, 'texto');
    PERFORM ml.marcar_iniciativa(v_msg, 'retomada');
    UPDATE ml.retomadas SET passo = 1, ultima_vez_em = now(), estado = 'fim', motivo = 'tres_contatos', acabou_em = now(), texto_fixo_mensagem = v_msg
    WHERE id = x.id;
    n := n + 1;
  END LOOP;
  RETURN n;
EXCEPTION WHEN others THEN
  -- Um erro aqui nunca segura os eventos nem o aviso do lead novo, que rodam no mesmo minuto.
  RAISE WARNING 'textos aprovados não enfileirados: %', SQLSTATE;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.textos_fixos_a_enfileirar() IS 'Workflow 93, de minuto em minuto (DEC-531, trava 163): põe na fila o texto aprovado de cada momento, um por vez aberta, no horário comercial de dia útil e com tudo o que segura a iniciativa dela; devolve quantos.';
REVOKE ALL ON FUNCTION ml.textos_fixos_a_enfileirar() FROM PUBLIC;
