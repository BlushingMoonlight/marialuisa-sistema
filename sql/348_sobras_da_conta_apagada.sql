-- O que é: as sobras da conta apagada no teste (DEC-609, travas 52, 157 e 163).
--   1. Os retornos que voltam (o "não" desfeito, o robô que era pessoa, a data pedida, a ordem do Jean) nunca voltam no número que passou a
--      ser o da assistente da clínica: a conferência fica na própria relação, e vale para qualquer caminho que os solte.
--   2. Quem apagou a conta no teste e não voltou vai a perdido, sem resposta, 30 dias depois da parada ou da última conversa, sem mensagem.
--   3. O aviso de que a conta velha foi apagada no teste não troca o código da conta mais nova da pessoa.
--   4. O teste da conta apagada não para de novo os retornos de quem voltou, e a conta velha apagada não para o texto da conta nova.
-- Quem usa: o 90 (os eventos da RXSync), o 61 (os retornos), o 05 (a resposta) e os comandos do Jean, pelas funções de sempre.
-- Pode rodar de novo: sim; recria funções e um gatilho, e põe o código em quem já estava parado pela conta apagada.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.contatos ADD COLUMN IF NOT EXISTS conta_apagada_ref text CHECK (conta_apagada_ref ~ '^CLI-[A-Za-z0-9_.:-]{1,56}$');
COMMENT ON COLUMN ml.contatos.conta_apagada_ref IS 'O código da última conta que a pessoa apagou no teste (DEC-609). Não sai quando ela volta: é por ele que o teste daquela conta deixa de contar.';
-- Quem já estava parado pela conta apagada (desde o sql/347): o código do contato ainda é o dela.
UPDATE ml.contatos k SET conta_apagada_ref = COALESCE(k.ref_clinica, k.ref_externa)
FROM ml.relacoes r WHERE r.contato_id = k.id AND r.parados_pela_conta_em IS NOT NULL AND k.conta_apagada_ref IS NULL AND COALESCE(k.ref_clinica, k.ref_externa) ~ '^CLI-[A-Za-z0-9_.:-]{1,56}$';

-- 1. O número da assistente da clínica: quem solta os retornos não os solta ali. Quando o número volta a ser da pessoa, a ml.anotar_a_clinica solta.
CREATE OR REPLACE FUNCTION ml.parada_da_assistente()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = NEW.contato_id AND k.marca = 'rxsync' AND ml.numero_e_da_assistente(k.numero_hmac)) THEN
    NEW.retornos_parados := true;
    NEW.parados_pela_assistente_em := COALESCE(NEW.parados_pela_assistente_em, now());
    INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
    VALUES (NEW.pessoa_id, NEW.id, ml.missao_dos_retornos(NEW.id), 'ela', 'retorno', 'Os retornos seguem parados: este número é o da assistente da clínica');
  END IF;
  RETURN NEW;
END
$fn$;
COMMENT ON FUNCTION ml.parada_da_assistente() IS 'Segura os retornos que alguém soltaria no número da assistente da clínica, venha a soltura de onde vier (DEC-609, trava 163).';
REVOKE ALL ON FUNCTION ml.parada_da_assistente() FROM PUBLIC;
-- Depois da marca_da_conta_apagada e antes do zz_relogio_parado_pelo_nao: os gatilhos rodam na ordem do nome.
DROP TRIGGER IF EXISTS parada_da_assistente ON ml.relacoes;
CREATE TRIGGER parada_da_assistente BEFORE UPDATE ON ml.relacoes FOR EACH ROW
  WHEN (OLD.retornos_parados AND NOT NEW.retornos_parados) EXECUTE FUNCTION ml.parada_da_assistente();

CREATE OR REPLACE FUNCTION ml.texto_de_outra_conta(r ml.retomadas, p_tipo text, p_ref text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- O contato também é achado pelo telefone: a conta velha apagada não para o texto da conta nova.
  SELECT COALESCE(p_tipo = 'cliente.cancelamento'
    AND COALESCE(r.texto_fixo_ref, (SELECT COALESCE(k.ref_clinica, substring(k.ref_externa FROM '^CLI-.+$')) FROM ml.contatos k WHERE k.id = r.contato_id)) <> p_ref, false);
$fn$;
COMMENT ON FUNCTION ml.texto_de_outra_conta(ml.retomadas, text, text) IS 'A vez é de outra conta da pessoa, e não da que foi cancelada? (DEC-609, trava 163).';
REVOKE ALL ON FUNCTION ml.texto_de_outra_conta(ml.retomadas, text, text) FROM PUBLIC;

-- O aviso com o telefone devolve o número à pessoa, e só então os retornos.
CREATE OR REPLACE FUNCTION ml.anotar_a_clinica(e ml.api_eventos)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_ids bigint[]; v_outro bigint; v_rel record;
BEGIN
  IF e.marca <> 'rxsync' OR COALESCE(e.ref_externa, '') !~ '^CLI-.' OR e.corpo IS NULL OR e.tipo = 'mensagem.pedido'
     OR NOT (ml.caso_de_cliente(e.tipo) OR e.tipo IN ('whatsapp.voltou', 'cliente.pagou')) THEN RETURN; END IF;
  SELECT COALESCE(array_agg(x.id), '{}') INTO v_ids FROM ml.contatos x
  WHERE x.marca = e.marca AND (e.ref_externa IN (x.ref_clinica, x.ref_externa) OR x.numero_hmac = e.telefone_hmac
    OR EXISTS (SELECT 1 FROM ml.retomadas r WHERE r.contato_id = x.id AND r.texto_fixo_ref = e.ref_externa));
  -- Já conectou, já pagou ou cancelou: o texto que pergunta por isso para, também o que já está na fila.
  UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'caso_resolvido'
  FROM ml.retomadas r
  WHERE m.id = r.texto_fixo_mensagem AND m.estado = 'na_fila' AND m.tentou_em IS DISTINCT FROM 'infinity'::timestamptz
    AND r.contato_id = ANY (v_ids) AND ml.resolve_o_texto(r.texto_fixo, e.tipo) AND NOT ml.texto_de_outra_conta(r, e.tipo, e.ref_externa);
  UPDATE ml.retomadas r SET estado = 'parada', motivo = 'resolvido', acabou_em = now()
  WHERE r.contato_id = ANY (v_ids) AND ml.resolve_o_texto(r.texto_fixo, e.tipo) AND NOT ml.texto_de_outra_conta(r, e.tipo, e.ref_externa)
    AND (r.estado IN ('esperando', 'ativa')
      OR EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.id = r.texto_fixo_mensagem AND m.estado = 'descartada' AND m.motivo = 'caso_resolvido'));
  IF COALESCE(e.corpo->'pessoa'->>'telefone', '') = '' THEN
    -- O telefone nulo: os números que ela tem da conta são o da assistente. Quem já conversa por outro número fica de fora,
    -- porque o contato dele não leva o código da clínica.
    UPDATE ml.contatos SET numero_da_assistente_em = now()
    WHERE marca = e.marca AND numero_da_assistente_em IS NULL AND e.ref_externa IN (ref_clinica, ref_externa);
    UPDATE ml.retomadas r SET estado = 'parada', motivo = 'resolvido', acabou_em = now()
    FROM ml.contatos x
    WHERE x.id = r.contato_id AND x.marca = e.marca AND x.numero_da_assistente_em IS NOT NULL AND e.ref_externa IN (x.ref_clinica, x.ref_externa)
      AND r.estado IN ('esperando', 'ativa') AND r.gatilho <> 'chat.iniciado';
    -- Os retornos do CRM seguem pelo outro número em que a pessoa já conversa; sem ele, param, com a marca deste motivo.
    v_outro := ml.outro_numero_da_pessoa(e.ref_externa);
    -- O outro número pode ser de outra pessoa no CRM (achado pelo e-mail): aí os retornos desta param, e não trocam.
    UPDATE ml.relacoes r SET contato_id = COALESCE(o.id, r.contato_id),
      retornos_parados = r.retornos_parados OR o.id IS NULL,
      parados_pela_assistente_em = CASE WHEN o.id IS NULL AND NOT r.retornos_parados THEN now() ELSE r.parados_pela_assistente_em END
    FROM ml.contatos x LEFT JOIN ml.contatos o ON o.id = v_outro AND o.pessoa_id = x.pessoa_id
    WHERE x.id = r.contato_id AND r.pessoa_id = x.pessoa_id AND r.aberta AND x.marca = e.marca AND x.numero_da_assistente_em IS NOT NULL
      AND e.ref_externa IN (x.ref_clinica, x.ref_externa);
    -- A relação que aponta para este número por outra pessoa do CRM também para.
    UPDATE ml.relacoes r SET retornos_parados = true, parados_pela_assistente_em = now()
    FROM ml.contatos x
    WHERE x.id = r.contato_id AND r.pessoa_id IS DISTINCT FROM x.pessoa_id AND r.aberta AND NOT r.retornos_parados AND x.marca = e.marca
      AND x.numero_da_assistente_em IS NOT NULL AND e.ref_externa IN (x.ref_clinica, x.ref_externa);
    UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'numero_da_assistente'
    FROM ml.contatos x
    WHERE x.id = m.contato_id AND x.marca = e.marca AND x.numero_da_assistente_em IS NOT NULL AND e.ref_externa IN (x.ref_clinica, x.ref_externa)
      AND m.direcao = 'saida' AND m.estado = 'na_fila' AND (m.iniciativa IS NOT NULL OR m.retorno) AND m.tentou_em IS DISTINCT FROM 'infinity'::timestamptz;
  ELSE
    -- O aviso com este telefone diz que ele é o da pessoa.
    -- Primeiro o número volta a ser da pessoa; só depois os retornos voltam (a ml.parada_da_assistente os seguraria).
    UPDATE ml.contatos SET numero_da_assistente_em = NULL
    WHERE marca = e.marca AND numero_hmac = e.telefone_hmac AND numero_da_assistente_em IS NOT NULL;
    FOR v_rel IN
      UPDATE ml.relacoes r SET retornos_parados = num_nonnulls(r.parados_pelo_jean_em, r.parados_pelo_nao_em, r.parados_por_robo_em, r.parados_pela_conta_em) > 0,
        parados_pela_assistente_em = NULL,
        -- Sem a data, que o "não" tinha tirado, a contagem recomeça agora: nada sai na hora, pela conversa antiga.
        retorno_base_em = CASE WHEN r.retorno_em IS NULL THEN now() ELSE r.retorno_base_em END
      FROM ml.contatos x
      WHERE x.id = r.contato_id AND r.parados_pela_assistente_em IS NOT NULL AND x.marca = e.marca AND x.numero_hmac = e.telefone_hmac
      RETURNING r.id, r.aberta AND NOT r.retornos_parados AND r.retorno_em IS NULL AS sem_data
    LOOP
      IF v_rel.sem_data THEN PERFORM ml.agendar_retorno(v_rel.id); END IF;
    END LOOP;
  END IF;
END
$fn$;

-- 2. A conta apagada no teste.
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
  -- O código fica, também em quem não tem relação ou já estava parado: a soltura não o apaga.
  UPDATE ml.contatos k SET conta_apagada_ref = p_ref WHERE k.marca = 'rxsync' AND k.conta_apagada_ref IS DISTINCT FROM p_ref AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
    AND k.numero_hmac IN (SELECT x.numero_hmac FROM ml.contatos x WHERE x.id = ANY (v_ids));
  UPDATE ml.mensagens m SET estado = 'descartada', motivo = 'caso_resolvido'
  WHERE m.contato_id = ANY (v_ids) AND m.direcao = 'saida' AND m.estado = 'na_fila' AND NOT m.liberada_pelo_jean AND (m.iniciativa = 'retomada'
      OR (m.retorno AND NOT EXISTS (SELECT 1 FROM ml.relacoes r WHERE r.contato_id = m.contato_id AND r.aberta AND ml.data_do_retorno_escolhida(r.id)))) AND m.tentou_em IS DISTINCT FROM 'infinity'::timestamptz;
  UPDATE ml.retomadas r SET estado = 'parada', motivo = 'resolvido', acabou_em = now()
  WHERE r.contato_id = ANY (v_ids) AND r.marca = 'rxsync' AND r.estado IN ('esperando', 'ativa') AND r.gatilho <> 'chat.iniciado';
  GET DIAGNOSTICS n = ROW_COUNT;
  -- Os retornos da venda também, como quando a RXSync responde que a conta foi encerrada (a ml.parar_pela_situacao); a data que a pessoa ou o Jean escolheu fica.
  WITH u AS (UPDATE ml.relacoes r SET retornos_parados = true, parados_pela_conta_em = now(), retorno_em = NULL
             WHERE r.contato_id = ANY (v_ids) AND r.tipo = 'venda_rxsync' AND r.aberta AND NOT ml.data_do_retorno_escolhida(r.id)
               -- Também os que já estavam parados porque o teste começou ou pela resposta da RXSync; o que outro motivo parou, com marca ou sem, fica.
               AND (NOT r.retornos_parados OR (num_nonnulls(r.parados_pelo_jean_em, r.parados_pelo_nao_em, r.parados_por_robo_em, r.parados_pela_assistente_em, r.parados_pela_conta_em) = 0
                    AND (SELECT a.texto FROM ml.atividades a WHERE a.relacao_id = r.id AND (a.tipo = 'retorno' OR a.texto LIKE 'O Jean pediu: os retornos%') ORDER BY a.id DESC LIMIT 1) LIKE 'Os retornos pararam: %'))
             RETURNING r.id, r.pessoa_id)
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  SELECT u.pessoa_id, u.id, ml.missao_dos_retornos(u.id), 'ela', 'retorno', 'Os retornos pararam: a conta foi apagada no teste' FROM u;
  RETURN n;
END
$fn$;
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
    -- A que já fechou só perde a marca: ela reabre quando a pessoa escreve.
    RETURNING rl.id, rl.pessoa_id, rl.retornos_parados OR NOT rl.aberta AS parados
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

CREATE OR REPLACE FUNCTION ml.ja_passou_da_venda(p_relacao bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.relacoes r JOIN ml.contatos k ON k.pessoa_id = r.pessoa_id AND k.marca = 'rxsync'
      LEFT JOIN ml.crm_pessoas p ON p.numero_hmac = k.numero_hmac LEFT JOIN ml.situacoes_rxsync s ON s.contato_id = k.id
    WHERE r.id = p_relacao AND r.tipo = 'venda_rxsync'
      AND (p.relacao = 'cliente' OR s.situacao IN ('em_implantacao', 'no_ar', 'contratou', 'suspensa')
        -- O teste da conta que ela apagou (DEC-609) não conta, no passado nem no futuro; o de outra conta, sim.
        OR (p.teste_fim IS NOT NULL AND NOT EXISTS (SELECT 1 FROM ml.contatos y WHERE y.pessoa_id = r.pessoa_id AND y.marca = 'rxsync'
              AND y.conta_apagada_ref = COALESCE(p.cliente_id, k.ref_clinica, substring(k.ref_externa FROM '^CLI-.+$'), y.conta_apagada_ref)))
        -- A situação é a do código do contato: se é o da conta apagada, só vale a que a RXSync disse depois da parada.
        OR (s.situacao = 'em_teste' AND (k.conta_apagada_ref IS NULL OR COALESCE(k.ref_clinica, k.ref_externa) IS DISTINCT FROM k.conta_apagada_ref OR s.consultada_em > r.parados_pela_conta_em))));
$fn$;

CREATE OR REPLACE FUNCTION ml.fim_da_conta_apagada(p_relacao bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT r.aberta AND r.tipo = 'venda_rxsync' AND r.retornos_parados
      -- 30 dias da parada; se ela escreveu depois, da última conversa.
      AND GREATEST(r.parados_pela_conta_em, r.ultima_conversa_em) <= now() - interval '30 days'
      AND r.etapa IN ('contatado', 'conversando', 'interessado', 'lead', 'proposta_enviada', 'agora_nao')
      -- O que o Jean parou é dele, e a data que alguém marcou vale.
      AND r.parados_pelo_jean_em IS NULL AND NOT ml.data_do_retorno_escolhida(r.id)
      AND ml.fim_que_nao_fecha(r.id) IS NULL AND NOT ml.velha_espera_o_jean(k.id)
      AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.pausado_em IS NULL AND k.segurada_em IS NULL
      AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pessoa_id = r.pessoa_id
      AND mi.estado <> 'pausada'
      -- O recado que o Jean marcou para ela, por qualquer número.
      AND NOT EXISTS (SELECT 1 FROM ml.recados_agendados g JOIN ml.contatos o ON o.id = g.contato_id WHERE (o.pessoa_id = r.pessoa_id OR o.numero_hmac = k.numero_hmac) AND g.estado IN ('esperando', 'na_fila'))
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
    FROM ml.relacoes r JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE r.id = p_relacao AND r.parados_pela_conta_em IS NOT NULL), false);
$fn$;
COMMENT ON FUNCTION ml.fim_da_conta_apagada(bigint) IS 'A venda de quem apagou a conta no teste e não voltou em 30 dias pode ir a perdido? (DEC-609, trava 157).';
REVOKE ALL ON FUNCTION ml.fim_da_conta_apagada(bigint) FROM PUBLIC;
CREATE OR REPLACE FUNCTION ml.retornos_a_fazer(p_limite integer)
RETURNS TABLE(relacao_id bigint, acao text, contato_id bigint, missao_id bigint)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; v_hoje integer; v_resta integer;
BEGIN
  UPDATE ml.mensagens SET estado = 'descartada', motivo = 'retorno_velho'
  WHERE retorno AND estado = 'na_fila' AND criada_em < now() - interval '20 hours'
    -- o da missão pausada espera a volta, e o que já espera o "pode" do Jean espera por ele (DEC-560)
    AND lote_id IS NULL AND NOT EXISTS (SELECT 1 FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
                                        WHERE k.id = ml.mensagens.contato_id AND (mi.estado = 'pausada' OR (mi.estado <> 'encerrada' AND mi.pausada_pela IS NOT NULL)));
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
      AND NOT ml.pediu_silencio(k.numero_hmac)
      -- Só um robô respondeu, neste contato ou em outro da pessoa (DEC-370): nada mais a frio.
      AND NOT ml.so_robo_na_pessoa(k.id)
      -- O número numa outra missão aberta: a conversa é a dela, e o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id)
      -- Algo dela ainda na fila: o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
  )
  (SELECT c.id, 'fim'::text, c.kid, c.mid FROM c WHERE c.acabou ORDER BY c.id)
  UNION ALL
  -- Só um robô respondeu (DEC-607): nenhum retorno, só o fim, no mesmo prazo.
  (SELECT r.id, 'fim'::text, r.contato_id, ml.missao_dos_retornos(r.id) FROM ml.relacoes r WHERE r.aberta AND (ml.fim_do_robo(r.id) OR ml.fim_da_conta_apagada(r.id)) ORDER BY r.id)
  UNION ALL
  (SELECT c.id, 'retorno'::text, c.kid, c.mid FROM c WHERE NOT c.acabou AND c.na_janela AND c.pode AND ml.situacao_pronta(c.kid)
     -- O retido na dúvida da clínica espera o Jean: nenhum outro é escrito no lugar (DEC-574).
     AND NOT ml.espera_a_duvida(c.kid)
     -- Os dias sem iniciativa (DEC-521, trava 154): o que venceu espera o próximo dia, com o mesmo limite de 10.
     AND NOT ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date)
   ORDER BY ml.ordem_da_etapa(c.etapa) DESC, c.ultima_resposta_em DESC NULLS LAST, c.id
   LIMIT v_resta);
END
$fn$;

CREATE OR REPLACE FUNCTION ml.fim_dos_retornos(p_relacao bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.relacoes; v_encerrada boolean; v_fica text; v_robo boolean; v_conta boolean;
BEGIN
  SELECT * INTO r FROM ml.relacoes WHERE id = p_relacao FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false); END IF;
  v_encerrada := ml.prospeccao_encerrada(r.id);
  -- Na prospecção encerrada, não espera a data de um retorno que não vem mais, só a janela de silêncio (DEC-437).
  -- Quem só teve a resposta de um robô não recebe retorno: fecha no prazo de quem recebeu e não respondeu (DEC-607).
  v_robo := ml.fim_do_robo(r.id);
  -- Quem apagou a conta no teste e não voltou também não recebe retorno: fecha 30 dias depois (DEC-609).
  v_conta := ml.fim_da_conta_apagada(r.id);
  IF NOT r.aberta OR (NOT v_robo AND NOT v_conta AND ((r.retorno_em > now() AND NOT ml.fim_da_prospeccao_encerrada(r.id))
     OR r.retornos_feitos < ml.retornos_maximos(r.id))) THEN
    RETURN jsonb_build_object('ok', false);
  END IF;
  -- Quem já está em teste, quem é cliente e quem o Jean pegou para si não viram perdido em nenhuma etapa (DEC-602).
  IF r.tipo = 'venda_rxsync' THEN v_fica := ml.fim_que_nao_fecha(r.id); END IF;
  IF r.etapa IN ('contatado', 'conversando', 'interessado', 'agora_nao') AND COALESCE(v_fica, '') NOT IN ('cliente', 'do_jean') THEN
    UPDATE ml.relacoes SET etapa = 'perdido', motivo_perda = 'sem_resposta', etapa_por = 'ela', aberta = false,
      fim = 'sem_resposta', retorno_em = NULL, atualizada_em = now() WHERE id = r.id;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
    VALUES (r.pessoa_id, r.id, ml.missao_dos_retornos(r.id), 'ela', 'fim',
            CASE WHEN v_robo THEN 'Fim: perdido, sem resposta, só um robô respondeu' WHEN v_conta THEN 'Fim: perdido, sem resposta, apagou a conta no teste e não voltou' WHEN r.etapa = 'contatado' THEN 'Fim: perdido, sem resposta à abertura' ELSE 'Fim dos retornos: perdido, sem resposta' END
            || CASE WHEN v_encerrada THEN ' (a missão acabou)' ELSE '' END);
    RETURN jsonb_build_object('ok', true, 'aviso', NULL);
  END IF;
  -- A venda da RXSync é toda dela (DEC-602): do lead em diante, também é ela que fecha, sem aviso ao Jean.
  IF r.tipo = 'venda_rxsync' THEN
    IF v_fica = 'texto_por_vir' THEN RETURN jsonb_build_object('ok', false); END IF;
    IF v_fica IS NULL THEN
      UPDATE ml.relacoes SET antes_do_fim = jsonb_build_object('etapa', r.etapa, 'etapa_por', r.etapa_por, 'em', now()), etapa = 'perdido', motivo_perda = 'sem_resposta', etapa_por = 'ela',
        aberta = false, fim = 'sem_resposta', retorno_em = NULL, atualizada_em = now() WHERE id = r.id;
    ELSE UPDATE ml.relacoes SET aberta = false, fim = 'fim_dos_retornos', retorno_em = NULL WHERE id = r.id; END IF;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
    VALUES (r.pessoa_id, r.id, ml.missao_dos_retornos(r.id), 'ela', 'fim', 'Fim dos retornos (era ' || replace(r.etapa, '_', ' ') || CASE WHEN v_encerrada THEN ', a missão acabou' ELSE '' END || '): '
      || CASE v_fica WHEN 'cliente' THEN 'a etapa fica, o teste começou ou já é cliente' WHEN 'do_jean' THEN 'a etapa fica, a conversa está com o Jean' WHEN 'reuniao' THEN 'a etapa fica, por causa da reunião' WHEN 'preco' THEN 'a etapa fica, com o preço combinado' WHEN 'espera_o_jean' THEN 'a etapa fica, a conversa espera o Jean' ELSE 'perdido, sem resposta' || CASE WHEN v_robo THEN ', só um robô respondeu' WHEN v_conta THEN ', apagou a conta no teste e não voltou' ELSE '' END END);
    RETURN jsonb_build_object('ok', true, 'aviso', NULL);
  END IF;
  UPDATE ml.relacoes SET aberta = false, fim = 'fim_dos_retornos', retorno_em = NULL WHERE id = r.id;
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  VALUES (r.pessoa_id, r.id, ml.missao_dos_retornos(r.id), 'ela', 'fim',
          'Fim dos retornos (' || replace(r.etapa, '_', ' ') || CASE WHEN v_encerrada THEN ', a missão acabou' ELSE '' END
          || '): o próximo passo é do Jean');
  RETURN jsonb_build_object('ok', true, 'aviso', 'fim_dos_retornos', 'missao_id', ml.missao_dos_retornos(r.id),
                            'missao_encerrada', v_encerrada);
END
$fn$;

-- 4. A situação da conta apagada não para quem voltou, e o "voltar retornos" diz quando não pode.
CREATE OR REPLACE FUNCTION ml.parar_pela_situacao()
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  -- O teste começou ou já é cliente, pelo CRM da RXSync (DEC-603): os retornos da venda param, menos a data que a pessoa ou o Jean escolheu.
  WITH u AS (UPDATE ml.relacoes r SET retornos_parados = true, retorno_em = NULL
             WHERE r.tipo = 'venda_rxsync' AND r.aberta AND NOT r.retornos_parados AND r.retorno_em <= now() AND NOT ml.data_do_retorno_escolhida(r.id) AND ml.ja_passou_da_venda(r.id)
             RETURNING r.id, r.pessoa_id)
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  SELECT u.pessoa_id, u.id, ml.missao_dos_retornos(u.id), 'ela', 'retorno', 'Os retornos pararam: o teste começou, ou já é cliente' FROM u;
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
      -- A conta que ela apagou no teste e já deixou para trás ao voltar (DEC-609) não para os retornos de novo, por qualquer número dela.
      AND NOT (s.situacao IN ('encerrada', 'cancelou') AND EXISTS (SELECT 1 FROM ml.contatos x WHERE x.pessoa_id = r.pessoa_id AND x.marca = 'rxsync' AND x.conta_apagada_ref = ml.codigo_na_rxsync(r.contato_id)))
    RETURNING r.id, r.pessoa_id, r.contato_id, s.situacao)
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  SELECT u.pessoa_id, u.id, k.missao_id, 'ela', 'retorno',
         CASE WHEN u.situacao IN ('encerrada', 'cancelou') THEN 'Os retornos pararam: a RXSync diz que a conta foi encerrada' ELSE 'Os retornos pararam: a RXSync diz que já é cliente ou que está fechando' END
  FROM u JOIN ml.contatos k ON k.id = u.contato_id;
  -- E o que segue valendo espera a clínica voltar do recesso (DEC-589).
  PERFORM ml.esperar_a_clinica_voltar();
END
$fn$;

CREATE OR REPLACE FUNCTION ml.comando_atualizar_crm(p_pedido jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_acao   text := lower(btrim(COALESCE(p_pedido->>'acao', '')));
  v_tipo   text;
  v_ids    bigint[];
  v_pes    ml.pessoas;
  v_outra  ml.pessoas;
  r        ml.relacoes;
  v_etapa  text;
  v_motivo text;
  v_data   timestamptz;
  v_txt    text;
  v_rec    text;
  v_emp    bigint;
  v_vel    bigint;
  v_lista  text[];
  v_falta  text;
  v_n      integer;
  v_certo  boolean;
  v_dtxt   text;
  -- Acha uma pessoa pelo id que o Jean escolheu ou pelo nome e o final; devolve os ids achados.
BEGIN
  IF v_acao NOT IN ('etapa', 'proximo_passo', 'nota', 'parar_retornos', 'voltar_retornos', 'pausar_todos', 'voltar_todos',
                    'mesma_empresa', 'mudar_retorno') THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'acao_invalida');
  END IF;

  -- Todos os retornos param ou voltam (DEC-185): sem pessoa.
  IF v_acao IN ('pausar_todos', 'voltar_todos') THEN
    UPDATE ml.estado_geral SET retornos_pausados = (v_acao = 'pausar_todos');
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao);
  END IF;

  -- O tipo, se o Jean disse o negócio.
  IF NULLIF(btrim(COALESCE(p_pedido->>'negocio', '')), '') IS NOT NULL THEN
    v_tipo := ml.tipo_pelo_nome(p_pedido->>'negocio');
    IF v_tipo IS NULL THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'negocio_invalido'); END IF;
  END IF;

  -- A pessoa: pelo id escolhido, ou pelo nome (e o final do número).
  IF COALESCE(p_pedido->>'pessoa_id', '') ~ '^[0-9]{1,18}$' THEN
    v_ids := ARRAY(SELECT id FROM ml.pessoas WHERE id = (p_pedido->>'pessoa_id')::bigint);
    v_certo := true;
  ELSE
    SELECT array_agg(a.id), bool_and(a.certo) INTO v_ids, v_certo
    FROM ml.achar_pessoas(p_pedido->>'pessoa', NULLIF(regexp_replace(COALESCE(p_pedido->>'final', ''), '\D', '', 'g'), ''), v_tipo) a;
    v_ids := COALESCE(v_ids, '{}');
  END IF;
  IF cardinality(v_ids) = 0 THEN
    PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'pessoa_nao_achada');
    RETURN jsonb_build_object('ok', false, 'motivo', 'pessoa_nao_achada', 'acao', v_acao, 'candidatos', '[]'::jsonb);
  ELSIF cardinality(v_ids) > 1 OR NOT v_certo THEN
    -- Mais de uma, ou uma só por um pedaço do nome: não grava e pergunta qual.
    PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'qual_pessoa');
    RETURN jsonb_build_object('ok', false, 'motivo', 'qual_pessoa', 'acao', v_acao, 'candidatos', ml.candidatos_crm(v_ids[1:5]));
  END IF;
  SELECT * INTO v_pes FROM ml.pessoas WHERE id = v_ids[1] FOR UPDATE;

  -- A nota é da pessoa, não da relação.
  IF v_acao = 'nota' THEN
    v_rec := ml.anotar_nota(v_pes.id, 'jean', p_pedido->>'nota');
    IF v_rec = 'ja_era' THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
      RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'ja_era', true);
    END IF;
    IF v_rec IS NOT NULL THEN RETURN ml.recusar_comando('atualizar_crm', NULL, v_rec); END IF;
    INSERT INTO ml.atividades (pessoa_id, quem, tipo, texto) VALUES (v_pes.id, 'jean', 'jean_contou', 'O Jean anotou uma nota');
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  -- "A A e a B são a mesma empresa" (DEC-188: o Jean dá a certeza).
  IF v_acao = 'mesma_empresa' THEN
    IF COALESCE(p_pedido->>'outra_id', '') ~ '^[0-9]{1,18}$' THEN
      v_ids := ARRAY(SELECT id FROM ml.pessoas WHERE id = (p_pedido->>'outra_id')::bigint);
      v_certo := true;
    ELSE
      SELECT array_agg(a.id), bool_and(a.certo) INTO v_ids, v_certo
      FROM ml.achar_pessoas(p_pedido->>'outra', NULLIF(regexp_replace(COALESCE(p_pedido->>'outra_final', ''), '\D', '', 'g'), ''), NULL) a
      WHERE a.id <> v_pes.id;
      v_ids := COALESCE(v_ids, '{}');
    END IF;
    v_ids := array_remove(v_ids, v_pes.id);
    IF cardinality(v_ids) = 0 THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'outra_nao_achada');
      RETURN jsonb_build_object('ok', false, 'motivo', 'outra_nao_achada', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'candidatos', '[]'::jsonb);
    ELSIF cardinality(v_ids) > 1 OR NOT v_certo THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'qual_outra');
      RETURN jsonb_build_object('ok', false, 'motivo', 'qual_outra', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'candidatos', ml.candidatos_crm(v_ids[1:5]));
    END IF;
    SELECT * INTO v_outra FROM ml.pessoas WHERE id = v_ids[1] FOR UPDATE;
    IF v_pes.empresa_id IS NOT NULL AND v_pes.empresa_id = v_outra.empresa_id THEN
      -- Já eram, pela busca ou por outra palavra: agora com a do Jean sobre estas duas, que tira a dúvida da ml.mesma_clinica (DEC-574). As
      -- duas linhas vão juntas, na mesma hora: é assim que a palavra vale para o par.
      INSERT INTO ml.atividades (pessoa_id, quem, tipo, texto)
      SELECT u.id, 'jean', 'jean_contou', 'O Jean contou: é a mesma empresa de outra pessoa do CRM' FROM unnest(ARRAY[v_pes.id, v_outra.id]) u(id)
      WHERE NOT EXISTS (SELECT 1 FROM ml.atividades a JOIN ml.atividades b ON b.quando = a.quando
                        WHERE a.pessoa_id = v_pes.id AND b.pessoa_id = v_outra.id AND a.quem = 'jean' AND b.quem = 'jean'
                          AND a.texto = 'O Jean contou: é a mesma empresa de outra pessoa do CRM' AND b.texto = a.texto);
      PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
      RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'outra', left(v_outra.nome, 80), 'ja_era', true);
    END IF;
    v_emp := COALESCE(v_pes.empresa_id, v_outra.empresa_id);
    IF v_emp IS NULL THEN
      INSERT INTO ml.empresas (nome) VALUES (left(COALESCE(NULLIF(btrim(p_pedido->>'empresa'), ''), v_pes.nome), 200)) RETURNING id INTO v_emp;
    END IF;
    -- As duas empresas viram uma: quem estava na outra vem para esta, e a outra sai, deixando o CNPJ, o site e o lugar
    -- que esta não tinha.
    v_vel := CASE WHEN v_outra.empresa_id IS DISTINCT FROM v_emp THEN v_outra.empresa_id
                  WHEN v_pes.empresa_id IS DISTINCT FROM v_emp THEN v_pes.empresa_id END;
    IF v_vel IS NOT NULL THEN
      UPDATE ml.pessoas SET empresa_id = v_emp WHERE empresa_id = v_vel;
      WITH velha AS (DELETE FROM ml.empresas WHERE id = v_vel RETURNING cnpj, site_dominio, place_id)
      UPDATE ml.empresas e SET cnpj = COALESCE(e.cnpj, velha.cnpj), site_dominio = COALESCE(e.site_dominio, velha.site_dominio),
        place_id = COALESCE(e.place_id, velha.place_id)
      FROM velha WHERE e.id = v_emp;
    END IF;
    -- O negócio que o Jean disse vai junto (DEC-393); sem ele, o que a empresa já tinha, e senão vazio.
    UPDATE ml.pessoas SET empresa_id = v_emp,
      empresa_negocio = COALESCE(CASE WHEN p_pedido->>'negocio' IN ('avx', 'rxsync') THEN p_pedido->>'negocio' END,
                                 v_pes.empresa_negocio, v_outra.empresa_negocio)
    WHERE id IN (v_pes.id, v_outra.id);
    INSERT INTO ml.atividades (pessoa_id, quem, tipo, texto) VALUES
      (v_pes.id, 'jean', 'jean_contou', 'O Jean contou: é a mesma empresa de outra pessoa do CRM'),
      (v_outra.id, 'jean', 'jean_contou', 'O Jean contou: é a mesma empresa de outra pessoa do CRM');
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'outra', left(v_outra.nome, 80));
  END IF;

  -- A relação: a do tipo que o Jean disse; senão, a única de venda (ou a única que houver).
  IF v_tipo IS NULL THEN
    v_lista := ARRAY(SELECT r2.tipo FROM ml.relacoes r2 JOIN ml.tipos_crm t ON t.chave = r2.tipo
                     WHERE r2.pessoa_id = v_pes.id AND (t.funil OR v_acao IN ('parar_retornos', 'voltar_retornos', 'proximo_passo')) ORDER BY r2.id);
    IF cardinality(v_lista) > 1 AND v_acao IN ('parar_retornos', 'voltar_retornos', 'mudar_retorno') THEN
      v_lista := ARRAY(SELECT r2.tipo FROM ml.relacoes r2 JOIN ml.tipos_crm t ON t.chave = r2.tipo
                       WHERE r2.pessoa_id = v_pes.id AND t.retornos ORDER BY r2.id);
    END IF;
    IF cardinality(v_lista) = 0 THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'sem_relacao');
      RETURN jsonb_build_object('ok', false, 'motivo', 'sem_relacao', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
    ELSIF cardinality(v_lista) > 1 AND v_acao NOT IN ('parar_retornos', 'voltar_retornos') THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'qual_negocio');
      RETURN jsonb_build_object('ok', false, 'motivo', 'qual_negocio', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80),
        'candidatos', ml.candidatos_crm(ARRAY[v_pes.id]));
    END IF;
  ELSE
    v_lista := ARRAY[v_tipo];
  END IF;

  -- Parar ou voltar os retornos de uma pessoa: em todas as relações dela com retornos (ou na do negócio dito). Não
  -- bloqueia o número: se ela escrever, ela responde.
  IF v_acao IN ('parar_retornos', 'voltar_retornos') THEN
    -- A marca do Jean (DEC-385): o "parar" grava a data em parados_pelo_jean_em, que o robô nunca tira; o "voltar" tira
    -- a marca dele e a do robô.
    UPDATE ml.relacoes SET retornos_parados = (v_acao = 'parar_retornos'),
           parados_pelo_jean_em = CASE WHEN v_acao = 'parar_retornos' THEN now() END,
           parados_por_robo_em = CASE WHEN v_acao = 'parar_retornos' THEN parados_por_robo_em END
    WHERE pessoa_id = v_pes.id AND tipo = ANY (v_lista);
    GET DIAGNOSTICS v_n = ROW_COUNT;
    IF v_n = 0 THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'sem_relacao');
      RETURN jsonb_build_object('ok', false, 'motivo', 'sem_relacao', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
    END IF;
    FOR r IN SELECT * FROM ml.relacoes WHERE pessoa_id = v_pes.id AND tipo = ANY (v_lista) LOOP
      PERFORM ml.ajustar_acompanhamento(r.id);
      INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto)
      VALUES (v_pes.id, r.id, 'jean', 'jean_contou', CASE WHEN v_acao = 'parar_retornos' THEN 'O Jean pediu: os retornos param' ELSE 'O Jean pediu: os retornos voltam' END);
    END LOOP;
    -- No número da assistente da clínica, nada volta (DEC-609): o Jean sabe na resposta.
    IF v_acao = 'voltar_retornos' AND NOT EXISTS (SELECT 1 FROM ml.relacoes x WHERE x.pessoa_id = v_pes.id AND x.tipo = ANY (v_lista) AND NOT x.retornos_parados)
       AND EXISTS (SELECT 1 FROM ml.relacoes x WHERE x.pessoa_id = v_pes.id AND x.tipo = ANY (v_lista) AND x.parados_pela_assistente_em IS NOT NULL) THEN
      PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'numero_da_assistente');
      RETURN jsonb_build_object('ok', false, 'motivo', 'numero_da_assistente', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
    END IF;
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  SELECT * INTO r FROM ml.relacoes WHERE pessoa_id = v_pes.id AND tipo = v_lista[1] FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM ml.anotar_comando('atualizar_crm', NULL, false, 'sem_relacao');
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_relacao', 'acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  -- A data do próximo retorno (DEC-569).
  IF v_acao = 'mudar_retorno' THEN
    RETURN ml.marcar_o_retorno(r.id, p_pedido->>'data') || jsonb_build_object('acao', v_acao, 'pessoa', left(v_pes.nome, 80));
  END IF;

  -- O próximo passo do Jean (até 120 letras) e, se ele disse, a data.
  IF v_acao = 'proximo_passo' THEN
    v_txt := btrim(regexp_replace(COALESCE(p_pedido->>'passo', ''), '\s+', ' ', 'g'));
    IF v_txt = '' THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'sem_passo'); END IF;
    IF length(v_txt) > 120 THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'passo_longo'); END IF;
    IF ml.nota_sensivel(v_txt) THEN RETURN ml.recusar_comando('atualizar_crm', NULL, 'nota_sensivel'); END IF;
    v_dtxt := NULLIF(btrim(COALESCE(p_pedido->>'data', '')), '');
    v_data := ml.data_do_jean(v_dtxt);
    -- A data que veio e não vale (ou já passou) não some calada: ela pergunta de novo.
    IF v_dtxt IS NOT NULL AND (v_data IS NULL OR (v_data AT TIME ZONE 'America/Sao_Paulo')::date < (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
      RETURN ml.recusar_comando('atualizar_crm', NULL, 'data_invalida');
    END IF;
    UPDATE ml.relacoes SET proximo_passo = v_txt, proximo_passo_em = (v_data AT TIME ZONE 'America/Sao_Paulo')::date WHERE id = r.id;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto) VALUES (v_pes.id, r.id, 'jean', 'jean_contou', left('Próximo passo do Jean: ' || v_txt, 200));
    PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
    RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'tipo', r.tipo,
      'data', to_char(v_data AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD'));
  END IF;

  -- A etapa (DEC-185): só nos tipos com funil.
  IF NOT (SELECT funil FROM ml.tipos_crm WHERE chave = r.tipo) THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'sem_funil');
  END IF;
  v_etapa := lower(btrim(COALESCE(p_pedido->>'etapa', '')));
  IF v_etapa NOT IN ('interessado', 'lead', 'reuniao_marcada', 'reuniao_feita', 'proposta_enviada', 'negociacao', 'ganho', 'perdido', 'agora_nao') THEN
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'etapa_invalida');
  END IF;
  IF v_etapa = 'perdido' THEN
    v_motivo := lower(btrim(COALESCE(p_pedido->>'motivo', '')));
    IF v_motivo NOT IN ('sem_interesse', 'sem_resposta', 'sem_decisao', 'preco', 'ja_tem_outro', 'sem_orcamento', 'nao_decide',
                        'nao_atende', 'pediu_para_sair', 'outro') THEN
      v_motivo := 'outro';
    END IF;
  END IF;
  v_dtxt := NULLIF(btrim(COALESCE(p_pedido->>'data', '')), '');
  v_data := ml.data_do_jean(v_dtxt);
  IF v_dtxt IS NOT NULL AND v_etapa IN ('reuniao_marcada', 'agora_nao')
     AND (v_data IS NULL OR (v_data AT TIME ZONE 'America/Sao_Paulo')::date < (now() AT TIME ZONE 'America/Sao_Paulo')::date) THEN
    -- A data que veio e não vale, ou a reunião no passado: não grava calado (o Jean diz de novo).
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'data_invalida');
  END IF;
  IF v_data IS NOT NULL AND v_etapa = 'agora_nao'
     AND ((v_data AT TIME ZONE 'America/Sao_Paulo')::date <= (now() AT TIME ZONE 'America/Sao_Paulo')::date
          OR (v_data AT TIME ZONE 'America/Sao_Paulo')::date > (now() AT TIME ZONE 'America/Sao_Paulo')::date + 150) THEN
    -- Até 5 meses, como a da conversa (DEC-181, DEC-189).
    RETURN ml.recusar_comando('atualizar_crm', NULL, 'data_invalida');
  END IF;

  UPDATE ml.relacoes SET etapa = v_etapa, motivo_perda = v_motivo, etapa_por = 'jean', atualizada_em = now(),
    -- O fim que veio do fim dos retornos sai: a etapa nova é do Jean.
    fim = NULL,
    reuniao_em = CASE WHEN v_etapa = 'reuniao_marcada' THEN COALESCE(v_data, reuniao_em) ELSE reuniao_em END,
    volta_em = CASE WHEN v_etapa = 'agora_nao' THEN (v_data AT TIME ZONE 'America/Sao_Paulo')::date END,
    -- A etapa dada pelo Jean recomeça a contagem dos retornos a partir de agora (DEC-186: a proposta enviada; o "agora
    -- não" com data, até a volta): reabrir uma relação parada nunca faz um retorno ou o fim sair na hora (trava 53).
    -- A data que ele tinha marcado para o retorno sai junto (DEC-569): vale a etapa nova.
    retorno_base_em = now(), retornos_feitos = 0, ultimo_retorno_em = NULL, retorno_marcado_em = NULL, retorno_marcado_no = NULL
  WHERE id = r.id;
  PERFORM ml.ajustar_acompanhamento(r.id);
  INSERT INTO ml.atividades (pessoa_id, relacao_id, quem, tipo, texto)
  VALUES (v_pes.id, r.id, 'jean', 'jean_contou', 'O Jean contou: ' || CASE v_etapa
      WHEN 'interessado' THEN 'interessado' WHEN 'lead' THEN 'lead' WHEN 'reuniao_marcada' THEN 'reunião marcada'
      WHEN 'reuniao_feita' THEN 'reunião feita' WHEN 'proposta_enviada' THEN 'proposta enviada' WHEN 'negociacao' THEN 'negociação'
      WHEN 'ganho' THEN 'fechou' WHEN 'perdido' THEN 'perdido (' || replace(v_motivo, '_', ' ') || ')' ELSE 'agora não' END
      || CASE WHEN v_data IS NOT NULL AND v_etapa IN ('reuniao_marcada', 'agora_nao') THEN ', ' || to_char(v_data AT TIME ZONE 'America/Sao_Paulo', 'DD/MM') ELSE '' END);
  PERFORM ml.anotar_comando('atualizar_crm', NULL, true, NULL);
  RETURN jsonb_build_object('ok', true, 'acao', v_acao, 'pessoa', left(v_pes.nome, 80), 'tipo', r.tipo, 'etapa', v_etapa,
    'data', CASE WHEN v_etapa IN ('reuniao_marcada', 'agora_nao') THEN to_char(v_data AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD') END);
END
$fn$;

-- 3. O código da conta mais nova.
CREATE OR REPLACE FUNCTION ml.api_trabalhar_eventos()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.api_eventos; v_motivo text; v_feitos integer := 0; v_jean integer := 0; v_apagados integer;
  v_avisos jsonb := '[]'; v_pedido bigint; v_pedidas integer; v_origem bigint;
BEGIN
  FOR e IN SELECT * FROM ml.api_eventos WHERE estado = 'a_trabalhar' ORDER BY id LIMIT 50 FOR UPDATE SKIP LOCKED LOOP
    -- O aviso da clínica sem telefone, o fim do teste resolvido e o número que voltou a ser da pessoa (DEC-531, trava 163).
    PERFORM ml.anotar_a_clinica(e);
    -- O código da clínica deste evento, para a vez que ele abrir (o gatilho zz_texto_fixo lê daqui).
    PERFORM set_config('ml.ref_da_clinica', CASE WHEN e.marca = 'rxsync' AND e.ref_externa LIKE 'CLI-_%' THEN e.ref_externa ELSE '' END, true);
    IF e.tipo = 'pessoa.esquecer' THEN
      v_motivo := ml.api_esquecer_pessoa(e.marca, e.ref_externa, e.telefone_hmac);
    -- O CRM da RXSync (DEC-581): antes da marca de teste, que não tem CRM.
    ELSIF e.marca = 'rxsync' AND e.tipo IN ('crm.mudou', 'crm.saiu') THEN
      v_motivo := ml.crm_evento(e);
    ELSIF e.marca = 'teste' THEN
      v_motivo := 'registrado';
    -- O chat do site do RXSync entra pelo mesmo caminho da pessoa (DEC-284).
    ELSIF e.tipo IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido', 'chat.iniciado') THEN
      v_origem := COALESCE((SELECT max(o.id) FROM ml.origens_do_contato o), 0);
      v_motivo := ml.api_evento_da_pessoa(e);
      -- A conversa do site da AVX que gerou este evento liga ao contato, na mesma transação (DEC-506, trava 147). Um
      -- erro aqui não para a fila: a conversa fica sem vínculo e sai na limpeza de 24 horas.
      IF e.marca = 'avx' AND e.tipo = 'formulario.enviado' THEN
        BEGIN
          PERFORM ml.chat_site_ligar(e, v_origem);
        EXCEPTION WHEN others THEN
          RAISE WARNING 'conversa do site não ligada: %', SQLSTATE;
        END;
      END IF;
    ELSIF ml.caso_de_cliente(e.tipo) OR e.tipo IN ('whatsapp.voltou', 'cliente.pagou') THEN
      v_motivo := ml.api_evento_do_cliente(e);
    ELSIF e.tipo = 'orcamento.pedido' THEN
      v_pedido := ml.api_evento_do_orcamento(e);
      v_motivo := CASE WHEN v_pedido IS NOT NULL THEN 'pedido_guardado'
        WHEN e.marca <> 'avx' OR NOT ml.touch_point_ligado('avx.orcamento_fornecedores') THEN 'desligado' ELSE 'sem_itens' END;
      IF v_pedido IS NOT NULL THEN
        v_avisos := v_avisos || jsonb_build_object('evento', 'orcamento_pedido', 'detalhe', (SELECT jsonb_build_object('marca', m.nome,
          'pedido_id', p.id, 'itens', jsonb_array_length(p.itens)) FROM ml.pedidos_de_orcamento p JOIN ml.marcas m ON m.marca = p.marca WHERE p.id = v_pedido)::text);
      END IF;
    ELSIF e.tipo = 'mensagem.pedido' THEN
      -- A mensagem que o negócio pede (DEC-274): só o nome de um modelo do arquivo oficial, a quem já conversa com ela.
      v_motivo := ml.api_mensagem_pedida(e);
    ELSE
      v_motivo := 'sem_trabalho_construido';
    END IF;
    -- O código da clínica fica no contato: quem fez o mini teste antes guarda, na ref_externa, o código do lead (DEC-531).
    IF e.marca = 'rxsync' AND e.ref_externa LIKE 'CLI-_%' AND e.telefone_hmac IS NOT NULL AND e.tipo <> 'pessoa.esquecer' THEN
      -- A conta velha apagada no teste não toma o lugar da mais nova (DEC-609): o código dela só entra em quem não tem nenhum.
      UPDATE ml.contatos SET ref_clinica = e.ref_externa
      WHERE NOT (e.tipo = 'cliente.cancelamento' AND e.corpo->'dados'->'em_teste' IS NOT DISTINCT FROM 'true'::jsonb AND ref_clinica IS NOT NULL)
        AND marca = e.marca AND numero_hmac = e.telefone_hmac AND ref_clinica IS DISTINCT FROM e.ref_externa AND esquecido_em IS NULL AND apagado_em IS NULL;
    END IF;
    UPDATE ml.api_eventos SET estado = CASE WHEN v_motivo = 'esquecer_recusado' THEN 'precisa_do_jean' ELSE 'trabalhado' END,
      motivo = v_motivo, trabalhado_em = now(), corpo = NULL,
      -- O esquecer recusado guarda quem é, para o Jean refazer; o resto perde o que identifica a pessoa.
      ref_externa = CASE WHEN v_motivo = 'esquecer_recusado' THEN e.ref_externa END,
      telefone_hmac = CASE WHEN v_motivo = 'esquecer_recusado' THEN e.telefone_hmac END
    WHERE id = e.id;
    IF v_motivo = 'esquecer_recusado' THEN v_jean := v_jean + 1; ELSE v_feitos := v_feitos + 1; END IF;
  END LOOP;
  -- O que a pessoa disse no chat do site sobre ser chamada (DEC-506): a dúvida e a preferência avisam o Jean.
  BEGIN
    v_avisos := v_avisos || ml.chat_site_avisos();
  EXCEPTION WHEN others THEN
    RAISE WARNING 'avisos do chat do site não montados: %', SQLSTATE;
  END;
  PERFORM set_config('ml.ref_da_clinica', '', true);
  -- As mensagens pedidas que podem sair agora vão à fila (DEC-274); um erro aqui não desfaz os eventos da rodada.
  BEGIN
    v_pedidas := ml.mensagens_pedidas_a_enfileirar();
  EXCEPTION WHEN others THEN
    RAISE WARNING 'mensagens pedidas não enfileiradas: %', SQLSTATE;
    v_pedidas := NULL;
  END;
  DELETE FROM ml.api_eventos WHERE recebido_em < now() - interval '30 days';
  GET DIAGNOSTICS v_apagados = ROW_COUNT;
  -- Depois da contagem: o apagados conta só os eventos.
  DELETE FROM ml.pedidos_de_orcamento WHERE recebido_em < now() - interval '30 days';
  RETURN jsonb_build_object('trabalhados', v_feitos, 'precisa_do_jean', v_jean, 'apagados', v_apagados, 'avisos', v_avisos,
    'mensagens_pedidas', v_pedidas);
END
$fn$;
