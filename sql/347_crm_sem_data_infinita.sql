-- 347_crm_sem_data_infinita.sql — O texto aprovado que espera a vez vai ao CRM da RXSync com o dia dele, e a conta apagada no teste para tudo (DEC-608).
-- O que é: o texto aprovado espera com o proximo_em em "infinity", e a ml.crm_proxima mandava isso como o dia da próxima ação. A RXSync recusava (400,
--   dados.proxima.em), o fato se perdia e o 63 parava com o aviso. Agora vai o primeiro dia em que o texto pode sair. E o cancelamento
--   no teste para as vezes, os retornos e a fila da clínica; a conta nova ou o interesse escrito depois devolve os retornos.
-- Quem usa: o 63 (ml.crm_corpo, pela ml.crm_proxima), o 93 (ml.api_evento_do_cliente e o gatilho conta_nova_solta) e o 21 (ml.parar_pelo_nao).
-- Pode rodar de novo: sim. Depende do 342, do 302, do 273 e do 315. Apaga dado: não. Muda dado: o fato que a RXSync recusou por isto volta à fila, uma vez. Nenhuma mensagem sai.
-- Funções recriadas a partir da última versão: crm_proxima (342), api_evento_do_cliente (302), parar_pelo_nao (273), juntar_campos_da_relacao (315).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.relacoes ADD COLUMN IF NOT EXISTS parados_pela_conta_em timestamptz;
COMMENT ON COLUMN ml.relacoes.parados_pela_conta_em IS 'Quando os retornos pararam porque a clínica apagou a conta no teste (DEC-608): voltam com a conta nova, com o interesse que a pessoa escreve depois, com o dia em que ela pede para ser chamada, com o "agora não" com data que o Jean conta ou com o "voltar retornos" dele. O Jean marcar só a data do próximo retorno não solta: a ml.marcar_o_retorno recusa com os retornos parados.';
ALTER TABLE ml.crm_estado ADD COLUMN IF NOT EXISTS recusados_devolvidos_em timestamptz;
COMMENT ON COLUMN ml.crm_estado.recusados_devolvidos_em IS 'Quando os fatos que a RXSync tinha recusado voltaram à fila (DEC-608): uma vez só, mesmo que o sql/347 rode de novo.';

-- O primeiro momento, de p_quando em diante, em que um texto aprovado pode sair: a regra é a da ml.hora_do_texto_fixo (dia útil, das 8h às 18h).
CREATE OR REPLACE FUNCTION ml.primeira_hora_do_texto(p_quando timestamptz)
RETURNS timestamptz
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v timestamptz := p_quando;
BEGIN
  IF NOT COALESCE(isfinite(p_quando), false) THEN RETURN NULL; END IF;
  FOR i IN 1..480 LOOP   -- 20 dias, hora a hora
    IF ml.hora_do_texto_fixo(v) THEN RETURN v; END IF;
    v := date_trunc('hour', p_quando) + make_interval(hours => i);
  END LOOP;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.primeira_hora_do_texto(timestamptz) IS 'O primeiro momento em que um texto aprovado pode sair, a partir de p_quando (DEC-608): para dizer à RXSync o dia certo.';
REVOKE ALL ON FUNCTION ml.primeira_hora_do_texto(timestamptz) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.crm_proxima(p_pessoa bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE p ml.crm_pessoas; r ml.relacoes; v_hoje date := (now() AT TIME ZONE 'America/Sao_Paulo')::date; v_em timestamptz; v_gat text; v_jean text := ml.crm_precisa_jean(p_pessoa);
BEGIN
  SELECT * INTO p FROM ml.crm_pessoas WHERE id = p_pessoa;
  IF v_jean IS NOT NULL THEN RETURN jsonb_build_object('acao', 'responder', 'dono', 'jean', 'em', v_hoje); END IF;
  SELECT x.* INTO r FROM ml.relacoes x JOIN ml.contatos k ON k.id = x.contato_id WHERE k.numero_hmac = p.numero_hmac AND x.tipo = 'venda_rxsync' ORDER BY x.id DESC LIMIT 1;
  -- O texto aprovado espera a vez com o proximo_em em 'infinity': o dia dele é o primeiro em que ele pode sair. A RXSync recusa o
  -- que não é dia (DEC-608).
  SELECT CASE WHEN isfinite(t.proximo_em) THEN t.proximo_em ELSE ml.primeira_hora_do_texto(GREATEST(t.texto_fixo_em, CASE WHEN t.texto_fixo_em IS NOT NULL THEN now() END)) END, t.gatilho INTO v_em, v_gat FROM ml.retomadas t JOIN ml.contatos k ON k.id = t.contato_id
  WHERE k.numero_hmac = p.numero_hmac AND t.marca = 'rxsync' AND t.estado IN ('esperando', 'ativa') AND t.proximo_em IS NOT NULL ORDER BY t.id DESC LIMIT 1;
  IF r.aberta AND NOT r.retornos_parados AND isfinite(r.retorno_em) AND r.retornos_feitos < ml.retornos_maximos(r.id) AND (v_em IS NULL OR r.retorno_em < v_em) THEN
    RETURN jsonb_build_object('acao', CASE WHEN r.etapa = 'agora_nao' OR r.volta_em IS NOT NULL THEN 'voltar_a_falar' ELSE 'retorno' END, 'dono', 'maria',
                              'em', GREATEST((r.retorno_em AT TIME ZONE 'America/Sao_Paulo')::date, v_hoje));
  END IF;
  IF v_em IS NOT NULL THEN
    RETURN jsonb_build_object('acao', CASE WHEN v_gat = 'onboarding.parado' THEN 'ajudar_a_configurar' ELSE 'retorno' END, 'dono', 'maria', 'em', GREATEST((v_em AT TIME ZONE 'America/Sao_Paulo')::date, v_hoje));
  END IF;
  -- Quem ela procurou e ainda não respondeu: nenhuma outra mensagem vai, só o dia de encerrar.
  IF r.aberta AND r.etapa = 'contatado' AND isfinite(r.retorno_em) THEN
    RETURN jsonb_build_object('acao', 'outra', 'dono', 'maria', 'em', GREATEST((r.retorno_em AT TIME ZONE 'America/Sao_Paulo')::date, v_hoje));
  END IF;
  RETURN NULL;
END
$fn$;

-- O número que passou a ser o da assistente da clínica (DEC-531): com a relação já parada, a ml.anotar_a_clinica marca só o contato, e é ele que diz.
CREATE OR REPLACE FUNCTION ml.numero_e_da_assistente(p_hmac text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = p_hmac AND x.marca = 'rxsync' AND x.numero_da_assistente_em IS NOT NULL) $fn$;
COMMENT ON FUNCTION ml.numero_e_da_assistente(text) IS 'Se este número é hoje o da assistente de uma clínica da RXSync, em qualquer contato dele (DEC-531, DEC-608).';
REVOKE ALL ON FUNCTION ml.numero_e_da_assistente(text) FROM PUBLIC;

-- A parada da conta apagada sai sozinha quando alguém devolve os retornos, e com a data de voltar a falar (a volta_em: o dia que a pessoa pede ou o "agora
-- não" com data que o Jean conta), se nada mais os segura.
CREATE OR REPLACE FUNCTION ml.marca_da_conta_apagada()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.volta_em IS NOT NULL AND NEW.volta_em IS DISTINCT FROM OLD.volta_em AND num_nonnulls(NEW.parados_pelo_jean_em, NEW.parados_pelo_nao_em, NEW.parados_por_robo_em, NEW.parados_pela_assistente_em) = 0
     AND NOT ml.numero_e_da_assistente((SELECT k.numero_hmac FROM ml.contatos k WHERE k.id = NEW.contato_id)) THEN
    NEW.retornos_parados := false;
  END IF;
  IF NOT NEW.retornos_parados THEN NEW.parados_pela_conta_em := NULL; END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.marca_da_conta_apagada() IS 'Gatilho da ml.relacoes (DEC-608): a marca da conta apagada sai com os retornos de volta e com a data de voltar a falar, menos no número da assistente da clínica.';
REVOKE ALL ON FUNCTION ml.marca_da_conta_apagada() FROM PUBLIC;
DROP TRIGGER IF EXISTS marca_da_conta_apagada ON ml.relacoes;
CREATE TRIGGER marca_da_conta_apagada BEFORE UPDATE ON ml.relacoes FOR EACH ROW WHEN (NEW.parados_pela_conta_em IS NOT NULL) EXECUTE FUNCTION ml.marca_da_conta_apagada();

-- O que devolve os retornos: a conta nova ou o interesse escrito, sempre depois da parada. Quem pediu para sair nunca volta, e a parada do Jean, a do "não",
-- a do robô e a do número da assistente continuam segurando.
CREATE OR REPLACE FUNCTION ml.soltar_a_conta_apagada(p_hmac text, p_quando timestamptz, p_porque text)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r record; n integer := 0;
BEGIN
  IF p_hmac IS NULL OR p_quando IS NULL OR ml.pediu_silencio(p_hmac) OR ml.numero_e_da_assistente(p_hmac) OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = p_hmac AND x.estado = 'saiu') THEN RETURN 0; END IF;
  FOR r IN
    UPDATE ml.relacoes rl SET parados_pela_conta_em = NULL,
      retornos_parados = num_nonnulls(rl.parados_pelo_jean_em, rl.parados_pelo_nao_em, rl.parados_por_robo_em, rl.parados_pela_assistente_em) > 0,
      -- A contagem recomeça daqui: o retorno nunca sai na hora, pela conversa antiga.
      retorno_base_em = GREATEST(rl.retorno_base_em, p_quando), retornos_feitos = 0, ultimo_retorno_em = NULL
    WHERE rl.tipo = 'venda_rxsync' AND rl.retornos_parados AND rl.parados_pela_conta_em < p_quando
      AND rl.pessoa_id IN (SELECT x.pessoa_id FROM ml.contatos x WHERE x.numero_hmac = p_hmac AND x.marca = 'rxsync' AND x.pessoa_id IS NOT NULL)
      -- O retorno vai ao contato da relação, que pode ser outro número da pessoa.
      AND NOT ml.numero_e_da_assistente((SELECT k.numero_hmac FROM ml.contatos k WHERE k.id = rl.contato_id))
    RETURNING rl.id, rl.pessoa_id, rl.retornos_parados AS parados
  LOOP
    CONTINUE WHEN r.parados;
    PERFORM ml.agendar_retorno(r.id);
    INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
    VALUES (r.pessoa_id, r.id, ml.missao_dos_retornos(r.id), 'pessoa', 'retorno', 'Os retornos voltaram: ' || p_porque);
    n := n + 1;
  END LOOP;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.soltar_a_conta_apagada(text, timestamptz, text) IS 'Devolve os retornos que só a conta apagada no teste segurava (DEC-608, trava 163), com a conta nova ou o interesse escrito depois dela; nunca de quem pediu para sair, no número da assistente da clínica nem o que o Jean parou.';
REVOKE ALL ON FUNCTION ml.soltar_a_conta_apagada(text, timestamptz, text) FROM PUBLIC;

-- A conta nova: o cadastro concluído depois da parada, pela hora em que ele aconteceu na RXSync.
CREATE OR REPLACE FUNCTION ml.conta_nova_solta()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  PERFORM ml.soltar_a_conta_apagada(OLD.telefone_hmac, LEAST((OLD.corpo->>'ocorrido_em')::timestamptz, OLD.recebido_em), 'a pessoa criou outra conta');
  RETURN NULL;
EXCEPTION WHEN others THEN
  -- Uma falha aqui não desfaz a rodada dos eventos.
  RAISE WARNING 'os retornos da conta nova não voltaram: %', SQLSTATE;
  RETURN NULL;
END
$fn$;
COMMENT ON FUNCTION ml.conta_nova_solta() IS 'Gatilho da ml.api_eventos (DEC-608): a ficha.concluida trabalhada devolve os retornos que a conta apagada tinha parado.';
REVOKE ALL ON FUNCTION ml.conta_nova_solta() FROM PUBLIC;
DROP TRIGGER IF EXISTS conta_nova_solta ON ml.api_eventos;
CREATE TRIGGER conta_nova_solta AFTER UPDATE OF estado ON ml.api_eventos FOR EACH ROW
  WHEN (OLD.estado = 'a_trabalhar' AND NEW.estado = 'trabalhado' AND OLD.marca = 'rxsync' AND OLD.tipo = 'ficha.concluida' AND OLD.telefone_hmac IS NOT NULL) EXECUTE FUNCTION ml.conta_nova_solta();

CREATE OR REPLACE FUNCTION ml.parar_pelo_nao(p_contato bigint, p_estado text)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_tipo text; v_contatos bigint[]; r record;
BEGIN
  IF COALESCE(p_estado, '') NOT IN ('sem_interesse', 'nao_atende', 'saiu', 'interessado', 'lead') THEN RETURN; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND THEN RETURN; END IF;
  v_tipo := ml.tipo_do_contato(k.id);
  IF p_estado IN ('sem_interesse', 'nao_atende', 'saiu') THEN
    -- A saída vale para todos os negócios (trava 1); o "não", para o negócio da conversa.
    -- Pelo gatilho do estado, a data do "não" de antes fica (a volta que se desfaz, DEC-523); o "não" dito agora, na
    -- ml.gravar_resposta, leva a data de agora.
    UPDATE ml.relacoes SET retornos_parados = true, parados_por_robo_em = NULL, retorno_em = NULL,
      parados_pelo_nao_em = CASE WHEN retornos_parados AND pg_trigger_depth() > 0 THEN COALESCE(parados_pelo_nao_em, now()) ELSE now() END
    WHERE (contato_id = k.id OR (k.pessoa_id IS NOT NULL AND pessoa_id = k.pessoa_id)) AND (tipo = v_tipo OR p_estado = 'saiu');
    v_contatos := ARRAY(SELECT x.id FROM ml.contatos x
                        WHERE x.id = k.id OR ((x.numero_hmac = k.numero_hmac OR x.pessoa_id = k.pessoa_id)
                                              AND (x.marca IS NOT DISTINCT FROM k.marca OR p_estado = 'saiu')));
    UPDATE ml.retornos_pedidos SET cancelado_em = now() WHERE contato_id = ANY (v_contatos) AND cancelado_em IS NULL AND mensagem_id IS NULL;
    UPDATE ml.mensagens SET estado = 'descartada', motivo = p_estado
    WHERE contato_id = ANY (v_contatos) AND direcao = 'saida' AND estado IN ('na_fila', 'retida') AND (retorno OR iniciativa = 'retomada');
    -- A retomada do site; o caso de cliente (o WhatsApp que caiu, a cobrança) não é retorno de venda, e o chat é a resposta a
    -- quem chamou.
    UPDATE ml.retomadas SET estado = 'parada', motivo = CASE WHEN p_estado = 'saiu' THEN 'saiu' ELSE 'sem_interesse' END, acabou_em = now()
    WHERE contato_id = ANY (v_contatos) AND estado IN ('esperando', 'ativa') AND NOT ml.caso_de_cliente(gatilho) AND gatilho <> 'chat.iniciado';
    RETURN;
  END IF;
  -- O lead que tinha pedido uma data e agora quer ver: a data sai, e o relógio segue o de sempre.
  FOR r IN UPDATE ml.relacoes SET volta_em = NULL
           WHERE (contato_id = k.id OR (k.pessoa_id IS NOT NULL AND pessoa_id = k.pessoa_id)) AND tipo = v_tipo
             AND etapa = 'lead' AND volta_em IS NOT NULL
           RETURNING id LOOP
    PERFORM ml.agendar_retorno(r.id);
  END LOOP;
  -- A parada do Jean e a do número da assistente da clínica (DEC-531, a coluna do sql/280) ficam: só sai a marca do "não".
  FOR r IN UPDATE ml.relacoes SET retornos_parados = (parados_pelo_jean_em IS NOT NULL OR parados_pela_assistente_em IS NOT NULL), parados_pelo_nao_em = NULL
           WHERE (contato_id = k.id OR (k.pessoa_id IS NOT NULL AND pessoa_id = k.pessoa_id)) AND tipo = v_tipo
             AND parados_pelo_nao_em IS NOT NULL
           RETURNING id, retornos_parados AS parados LOOP
    IF NOT r.parados THEN PERFORM ml.agendar_retorno(r.id); END IF;
  END LOOP;
  -- Quem apagou a conta no teste e escreveu depois, com interesse (DEC-608): os retornos voltam.
  IF v_tipo = 'venda_rxsync' THEN
    BEGIN
      PERFORM ml.soltar_a_conta_apagada(k.numero_hmac, (SELECT max(m.criada_em) FROM ml.mensagens m JOIN ml.contatos x ON x.id = m.contato_id
        WHERE x.numero_hmac = k.numero_hmac AND x.marca = 'rxsync' AND m.direcao = 'entrada' AND m.automatica IS NULL), 'a pessoa mostrou interesse de novo');
    EXCEPTION WHEN others THEN
      -- Uma falha aqui não desfaz a gravação da resposta.
      RAISE WARNING 'os retornos do interesse de novo não voltaram: %', SQLSTATE;
    END;
  END IF;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.juntar_campos_da_relacao(p_fica bigint, p_sai ml.relacoes)
 RETURNS void
 LANGUAGE sql
 SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  UPDATE ml.relacoes r SET
    contato_id = COALESCE(r.contato_id, p_sai.contato_id),
    missao_origem_id = COALESCE(r.missao_origem_id, p_sai.missao_origem_id),
    retorno_em = CASE WHEN r.retorno_em IS NULL OR (r.retorno_marcado_em IS NULL AND p_sai.retorno_marcado_em > r.retorno_em) THEN p_sai.retorno_em ELSE r.retorno_em END,
    -- A data que o Jean marcou vem junto, se a que fica não tem outra (DEC-569).
    retorno_marcado_em = COALESCE(r.retorno_marcado_em, p_sai.retorno_marcado_em),
    retorno_marcado_no = CASE WHEN r.retorno_marcado_em IS NULL THEN p_sai.retorno_marcado_no ELSE r.retorno_marcado_no END,
    -- A base e a contagem vêm também da que sai parada pelo robô (que tirou a data do retorno), quando a que fica não tem
    -- base: sem ela, o retorno não voltaria quando uma pessoa responde (DEC-385).
    retorno_base_em = CASE WHEN r.retorno_em IS NULL AND (p_sai.retorno_em IS NOT NULL OR (p_sai.parados_por_robo_em IS NOT NULL AND r.retorno_base_em IS NULL))
                           THEN p_sai.retorno_base_em ELSE r.retorno_base_em END,
    retornos_feitos = CASE WHEN r.retorno_em IS NULL AND (p_sai.retorno_em IS NOT NULL OR (p_sai.parados_por_robo_em IS NOT NULL AND r.retorno_base_em IS NULL))
                           THEN p_sai.retornos_feitos ELSE r.retornos_feitos END,
    -- O "parar os retornos" do Jean (DEC-185) sempre vence, de qualquer uma das duas.
    retornos_parados = r.retornos_parados OR p_sai.retornos_parados,
    -- As duas marcas do parado vêm junto (DEC-385): a do Jean, de qualquer uma das duas, vence; a data do robô só fica
    -- quando o robô é o único motivo do parado (o parado sem marca nenhuma, de antes da data, segura a relação).
    parados_pelo_jean_em = GREATEST(CASE WHEN r.retornos_parados THEN r.parados_pelo_jean_em END,
                                    CASE WHEN p_sai.retornos_parados THEN p_sai.parados_pelo_jean_em END),
    parados_por_robo_em = CASE WHEN (r.retornos_parados AND (r.parados_por_robo_em IS NULL OR r.parados_pelo_jean_em IS NOT NULL))
                                 OR (p_sai.retornos_parados AND p_sai.parados_pelo_jean_em IS NOT NULL)
                                 OR (p_sai.retornos_parados AND p_sai.parados_por_robo_em IS NULL) THEN NULL
                               ELSE GREATEST(r.parados_por_robo_em, p_sai.parados_por_robo_em) END,
    parados_pelo_nao_em = GREATEST(CASE WHEN r.retornos_parados THEN r.parados_pelo_nao_em END,
                                   CASE WHEN p_sai.retornos_parados THEN p_sai.parados_pelo_nao_em END),
    -- A da conta apagada (DEC-608) só vem quando é o único motivo do parado: outro motivo, com marca ou sem, segura a relação.
    parados_pela_conta_em = CASE WHEN (r.retornos_parados AND r.parados_pela_conta_em IS NULL) OR (p_sai.retornos_parados AND p_sai.parados_pela_conta_em IS NULL) THEN NULL
                                 ELSE GREATEST(r.parados_pela_conta_em, p_sai.parados_pela_conta_em) END,
    ultimo_retorno_em = GREATEST(r.ultimo_retorno_em, p_sai.ultimo_retorno_em),
    proximo_passo = CASE WHEN r.proximo_passo IS NULL THEN p_sai.proximo_passo ELSE r.proximo_passo END,
    proximo_passo_em = CASE WHEN r.proximo_passo IS NULL AND p_sai.proximo_passo IS NOT NULL THEN p_sai.proximo_passo_em ELSE r.proximo_passo_em END,
    volta_em = COALESCE(r.volta_em, p_sai.volta_em),
    reuniao_em = COALESCE(r.reuniao_em, p_sai.reuniao_em)
  WHERE r.id = p_fica;
$fn$;

CREATE OR REPLACE FUNCTION ml.parar_pela_conta_apagada(p_ref text)
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_ids bigint[]; n integer;
BEGIN
  IF COALESCE(p_ref, '') !~ '^CLI-.' THEN RETURN 0; END IF;
  -- Só pelo código da clínica: a mesma pessoa pode ter outra conta. O chat do site é a resposta a quem perguntou.
  v_ids := ARRAY(SELECT x.id FROM ml.contatos x WHERE x.marca = 'rxsync' AND p_ref = COALESCE(x.ref_clinica, x.ref_externa));
  UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'caso_resolvido'
  WHERE m.contato_id = ANY (v_ids) AND m.direcao = 'saida' AND m.estado = 'na_fila' AND NOT m.liberada_pelo_jean AND (m.iniciativa = 'retomada'
      OR (m.retorno AND NOT EXISTS (SELECT 1 FROM ml.relacoes r WHERE r.contato_id = m.contato_id AND r.aberta AND ml.data_do_retorno_escolhida(r.id)))) AND m.tentou_em IS DISTINCT FROM 'infinity'::timestamptz;
  UPDATE ml.retomadas r SET estado = 'parada', motivo = 'resolvido', acabou_em = now()
  WHERE r.contato_id = ANY (v_ids) AND r.marca = 'rxsync' AND r.estado IN ('esperando', 'ativa') AND r.gatilho <> 'chat.iniciado';
  GET DIAGNOSTICS n = ROW_COUNT;
  -- Os retornos da venda também, como quando a RXSync responde que a conta foi encerrada (a ml.parar_pela_situacao); a data que a pessoa ou o Jean escolheu fica.
  WITH u AS (UPDATE ml.relacoes r SET retornos_parados = true, parados_pela_conta_em = now(), retorno_em = NULL
             WHERE r.contato_id = ANY (v_ids) AND r.tipo = 'venda_rxsync' AND r.aberta AND NOT r.retornos_parados AND NOT ml.data_do_retorno_escolhida(r.id) RETURNING r.id, r.pessoa_id)
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  SELECT u.pessoa_id, u.id, ml.missao_dos_retornos(u.id), 'ela', 'retorno', 'Os retornos pararam: a conta foi apagada no teste' FROM u;
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.parar_pela_conta_apagada(text) IS 'A clínica apagou a conta no teste (DEC-608): as vezes abertas e os retornos da venda param, e o que estava na fila por iniciativa dela sai, sem depender da consulta do estado; o chat do site segue.';
REVOKE ALL ON FUNCTION ml.parar_pela_conta_apagada(text) FROM PUBLIC;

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
  -- Apagou a conta no teste (DEC-608): o que ainda ia sair por ela para, também o da fila, sem esperar a RXSync dizer como a conta está.
  IF v_tipo = 'cliente.cancelamento' AND e.corpo->'dados'->'em_teste' = 'true'::jsonb THEN PERFORM ml.parar_pela_conta_apagada(e.ref_externa); END IF;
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

-- O que a RXSync recusou desde que o CRM ligou volta à fila, uma vez só, com outro id: agora vai com o dia certo. O 400 de depois da aplicação não volta.
WITH v AS (UPDATE ml.crm_estado SET recusados_devolvidos_em = now() WHERE id AND recusados_devolvidos_em IS NULL RETURNING 1)
UPDATE ml.crm_fila f SET estado = 'pendente', corpo = NULL, evento_id = gen_random_uuid(), tentativas = 0, proxima_em = now(), terminada_em = NULL, ultimo_codigo = NULL
FROM ml.crm_pessoas p, v
WHERE p.id = f.pessoa_id AND p.estado = 'registrada' AND f.estado = 'erro' AND f.tipo = 'crm.atividade' AND f.ultimo_codigo = 400 AND f.terminada_em >= '2026-12-23 00:00-03';
