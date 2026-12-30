-- 343_tres_retornos_da_rxsync.sql — Na venda da RXSync, quem já conversou e parou recebe até 3 retornos, em cerca de duas semanas (DEC-603, trava 52).
-- Quem usa: o 61 (ml.retornos_a_fazer) e o 21 (ml.contexto_do_retorno, ml.gravar_retorno).
-- Pode rodar de novo: sim. Depende do 342. Apaga dado: não. Muda dado: a data do próximo retorno de quem já recebeu um, nunca para antes.
-- O que é: eram 1. Agora, só na venda da RXSync e só com quem já respondeu alguma vez (robô não conta), até 3: por volta de 2, 6 e 14 dias depois da
--   última conversa, com pelo menos 3 e 6 dias entre um e outro, em dia útil, sem feriado nem os dias parados. Quem nunca respondeu, a AVX e as outras
--   vendas continuam como estavam. Os limites por dia, a janela, a missão pausada e a prospecção pausada também: nada aqui os toca.
-- Param: a resposta, o não, o "agora não", o perdido, o teste que começou, o cliente, a conversa segurada ou pausada e a escalada aberta.
-- Funções recriadas a partir da última versão: retornos_maximos (201), agendar_retorno (315), retorno_vale e retorno_preso (331), contexto_do_retorno (052),
--   parar_pela_situacao (333), espera_o_dia (270).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.tem_tres_retornos(p_relacao bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((SELECT r.tipo = 'venda_rxsync' AND r.etapa IN ('conversando', 'interessado', 'lead', 'proposta_enviada') AND r.ultima_resposta_em IS NOT NULL
      AND EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id WHERE k.pessoa_id = r.pessoa_id AND k.marca = 'rxsync' AND m.direcao = 'entrada' AND m.automatica IS NULL)
      AND NOT ml.so_robo_na_pessoa(r.contato_id)
      -- Quem já recebeu os textos aprovados do link ou da conta depois da última resposta já teve os retornos dele (DEC-533).
      AND NOT EXISTS (SELECT 1 FROM ml.retomadas q JOIN ml.contatos k ON k.id = q.contato_id WHERE k.pessoa_id = r.pessoa_id AND q.marca = 'rxsync' AND q.passo > 0
                        AND q.texto_fixo ~ '^(link|conta)_' AND q.ultima_vez_em >= r.ultima_resposta_em)
    FROM ml.relacoes r WHERE r.id = p_relacao), false);
$fn$;
COMMENT ON FUNCTION ml.tem_tres_retornos(bigint) IS 'Se a relação tem direito a até 3 retornos (DEC-603, trava 52): a venda da RXSync, com uma pessoa que já respondeu, antes da reunião e fora do "agora não", e sem os textos aprovados do link ou da conta no lugar deles.';
REVOKE ALL ON FUNCTION ml.tem_tres_retornos(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.dia_de_retorno(p_quando timestamptz)
RETURNS timestamptz
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v timestamp := p_quando AT TIME ZONE 'America/Sao_Paulo';
BEGIN
  IF p_quando IS NULL OR p_quando IN ('infinity', '-infinity') THEN RETURN p_quando; END IF;
  FOR i IN 1..15 LOOP
    EXIT WHEN extract(isodow FROM v) < 6 AND NOT ml.feriado_nacional(v::date) AND NOT ml.dia_sem_iniciativa(v::date);
    v := v + interval '1 day';
  END LOOP;
  RETURN v AT TIME ZONE 'America/Sao_Paulo';
END
$fn$;
COMMENT ON FUNCTION ml.dia_de_retorno(timestamptz) IS 'O mesmo horário, no próximo dia útil que não é feriado nem um dos dias parados (DEC-603): nunca antes.';
REVOKE ALL ON FUNCTION ml.dia_de_retorno(timestamptz) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.hoje_tem_retorno()
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$ SELECT ml.dia_de_retorno(now()) = now() $fn$;
COMMENT ON FUNCTION ml.hoje_tem_retorno() IS 'Se hoje é dia útil, sem feriado nem dia parado: o dia em que o retorno da venda da RXSync pode sair (DEC-603).';
REVOKE ALL ON FUNCTION ml.hoje_tem_retorno() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.espera_o_dia(p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- O retorno da venda da RXSync que ficou na fila espera também o fim de semana e o feriado passarem (DEC-603), menos o que a pessoa ou o Jean marcou
  -- ou soltou e a parte que continua uma mensagem que já saiu.
  SELECT EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id JOIN ml.relacoes r ON r.pessoa_id = k.pessoa_id AND r.tipo = 'venda_rxsync'
      WHERE m.id = p_mensagem AND m.direcao = 'saida' AND m.retorno AND k.marca = 'rxsync' AND NOT ml.hoje_tem_retorno() AND NOT m.liberada_pelo_jean
        AND NOT ml.data_do_retorno_escolhida(r.id) AND NOT ml.continua_parte(m.id))
    OR ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date) AND COALESCE((
    SELECT m.direcao = 'saida'
       -- O recado do Jean, o agradecimento e a resposta a quem escreveu saem; a iniciativa marcada e o retorno, nunca.
       AND (m.iniciativa IS NOT NULL OR m.retorno OR NOT ml.sai_na_hora(m.id))
       -- A parte que continua uma mensagem que já saiu não fica pela metade.
       AND NOT ml.continua_parte(m.id)
       -- A primeira mensagem a quem acabou de pedir o contato pelo formulário do site é a resposta a um pedido.
       AND NOT (COALESCE(m.iniciativa, '') = 'retomada' AND EXISTS (
             SELECT 1 FROM ml.retomadas r WHERE r.contato_id = m.contato_id AND r.gatilho = 'formulario.enviado' AND r.passo = 1
               AND r.ultima_vez_em > now() - interval '1 day'))
    FROM ml.mensagens m WHERE m.id = p_mensagem), false);
$fn$;
COMMENT ON FUNCTION ml.espera_o_dia(bigint) IS 'Se a mensagem espera o dia: a iniciativa dela em 24, 25 e 31/12 e 1º/01 (DEC-521, trava 154) e, na venda da RXSync, o retorno em fim de semana e feriado (DEC-603, trava 52).';

CREATE OR REPLACE FUNCTION ml.retornos_maximos(p_relacao bigint)
RETURNS integer
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN r.etapa = 'contatado' THEN 0
              -- Na prospecção, a missão encerrada só responde (DEC-434): nenhum retorno depois do fim, nem o combinado com
              -- quem tem a conversa aberta. Sem retorno, a relação chega ao fim (a ml.fim_dos_retornos); se a pessoa
              -- escrever, ela responde (DEC-178).
              WHEN EXISTS (SELECT 1 FROM ml.missoes mi WHERE mi.id = ml.missao_dos_retornos(r.id)
                           AND mi.papel = 'prospeccao' AND mi.estado = 'encerrada') THEN 0
              WHEN r.etapa = 'lead' AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = r.contato_id AND m.direcao = 'entrada') THEN 0
              -- Depois do "não é comigo", o pedido de encaminhamento foi o único (DEC-364): quem indicou alguém não recebe retorno.
              WHEN EXISTS (SELECT 1 FROM ml.indicacoes i WHERE i.de_contato = r.contato_id) THEN 0
              -- A venda da RXSync, com quem já respondeu: até 3 (DEC-603); com o briefing sem retorno, nenhum.
              WHEN COALESCE((SELECT mi.retornos FROM ml.missoes mi WHERE mi.id = ml.missao_dos_retornos(r.id)), 1) > 0 AND ml.tem_tres_retornos(r.id) THEN
                -- O que pode ter saído (o envio incerto) depois da última resposta gasta uma vez: nunca mais de 3.
                3 - LEAST(2, (SELECT count(*) FROM ml.mensagens f WHERE f.contato_id = r.contato_id AND f.retorno AND f.parte_de IS NULL AND f.estado = 'retida' AND f.motivo = 'envio_incerto' AND f.criada_em > r.ultima_resposta_em))::integer
              -- Sem resposta, um retorno só (DEC-364), mesmo com o briefing pedindo 2.
              ELSE LEAST(COALESCE((SELECT mi.retornos FROM ml.missoes mi WHERE mi.id = ml.missao_dos_retornos(r.id)), 1), 1) END
  FROM ml.relacoes r WHERE r.id = p_relacao;
$fn$;
COMMENT ON FUNCTION ml.retornos_maximos(bigint) IS 'Quantos retornos a relação pode receber: nenhum no contatado (DEC-183, DEC-228), no lead do site que ainda não respondeu (DEC-350) e em quem já recebeu o pedido de encaminhamento; nenhum depois do fim da missão de prospecção (DEC-434); até 3 na venda da RXSync, com quem já respondeu (DEC-603); nas outras, o do briefing, no máximo 1 (DEC-182, DEC-364).';

CREATE OR REPLACE FUNCTION ml.agendar_retorno(p_relacao bigint)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.relacoes; v_prev integer; v timestamptz; v_pedido timestamptz;
BEGIN
  SELECT * INTO r FROM ml.relacoes WHERE id = p_relacao;
  IF NOT FOUND THEN RETURN NULL; END IF;
  v_prev := COALESCE((SELECT retornos FROM ml.missoes WHERE id = ml.missao_dos_retornos(r.id)), 2);
  v_pedido := (SELECT p.para_em FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(r.contato_id));
  IF NOT r.aberta OR r.retorno_base_em IS NULL THEN
    v := NULL;
  -- O retorno que a pessoa pediu, a quem só pediu a resposta (DEC-327): na hora pedida.
  ELSIF v_pedido IS NOT NULL THEN
    v := v_pedido;
  -- Quem nunca respondeu à abertura não recebe retorno dela (DEC-183; o retorno a frio é o lembrete do 23): o fim
  -- vem 5 dias úteis depois da última mensagem dela (DEC-228).
  -- O lead que chegou pelo site e ainda não respondeu (DEC-350, trava 109): como o contatado, sem retorno do CRM; a
  -- vez da entrada é a mensagem dela, e o fim vem 5 dias úteis depois.
  ELSIF r.etapa = 'contatado' OR (r.etapa = 'lead' AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = r.contato_id AND m.direcao = 'entrada')) THEN
    v := ml.somar_dias_uteis(r.retorno_base_em, 5);
  ELSIF r.etapa = 'agora_nao' AND r.retornos_feitos = 0 AND r.volta_em IS NOT NULL THEN
    v := GREATEST((r.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo', r.retorno_base_em);
  ELSIF r.etapa = 'lead' AND r.retornos_feitos = 0 AND v_prev > 0 AND (r.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo' > r.retorno_base_em THEN
    v := (r.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo';
  ELSIF r.retornos_feitos = 0 AND v_prev > 0 THEN
    v := ml.somar_dias_uteis(r.retorno_base_em, CASE WHEN r.etapa = 'proposta_enviada' THEN 3 ELSE 2 END);
  -- O 2º e o 3º da venda da RXSync (DEC-603): 6 e 14 dias depois da última conversa, com 3 e 6 dias, no mínimo, depois do anterior.
  ELSIF r.retornos_feitos IN (1, 2) AND r.retornos_feitos < ml.retornos_maximos(r.id) THEN
    v := GREATEST(r.retorno_base_em + CASE r.retornos_feitos WHEN 1 THEN interval '6 days' ELSE interval '14 days' END,
                  COALESCE(r.ultimo_retorno_em, r.retorno_base_em) + CASE r.retornos_feitos WHEN 1 THEN interval '3 days' ELSE interval '6 days' END);
  ELSIF r.retornos_feitos = 1 AND v_prev >= 2 THEN
    -- 7 dias depois da última mensagem dela, e nunca menos de 5 dias depois do primeiro retorno (o do "agora não" e o da
    -- proposta saem bem depois da base).
    v := GREATEST(r.retorno_base_em + interval '7 days', COALESCE(r.ultimo_retorno_em, r.retorno_base_em) + interval '5 days');
  ELSE
    v := ml.somar_dias_uteis(COALESCE(r.ultimo_retorno_em, r.retorno_base_em), 3);
  END IF;
  -- A data que o Jean marcou (DEC-569): vale ela. Se ela e a pessoa se falaram depois de ele marcar, o retorno também espera o
  -- intervalo da regra, e nunca sai antes da data dele. O que a própria pessoa pediu fica na hora pedida.
  IF v IS NOT NULL AND v_pedido IS NULL AND r.retorno_marcado_em IS NOT NULL AND r.retornos_feitos < ml.retornos_maximos(r.id) THEN
    v := CASE WHEN r.retorno_base_em > r.retorno_marcado_no THEN GREATEST(v, r.retorno_marcado_em) ELSE r.retorno_marcado_em END;
  END IF;
  -- O 2º e o 3º, em dia útil, sem feriado. O 1º fica na data de sempre, e no feriado a ml.retorno_vale o segura.
  IF v_pedido IS NULL AND r.retorno_marcado_em IS NULL AND r.retornos_feitos IN (1, 2) AND r.retornos_feitos < ml.retornos_maximos(r.id) THEN v := ml.dia_de_retorno(v); END IF;
  UPDATE ml.relacoes SET retorno_em = v WHERE id = p_relacao;
  RETURN v;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.retorno_vale(p_relacao bigint)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos
      JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id, ml.estado_geral g
    WHERE g.id AND r.id = p_relacao AND r.aberta AND r.retorno_em <= now() AND NOT r.retornos_parados
      AND r.retornos_feitos < ml.retornos_maximos(r.id)
      -- Na venda da RXSync (DEC-603): só em dia útil, sem feriado, e só enquanto é venda, menos na data que a pessoa ou o Jean escolheu.
      AND (r.tipo <> 'venda_rxsync' OR ((ml.data_do_retorno_escolhida(r.id) OR (ml.hoje_tem_retorno() AND NOT ml.ja_passou_da_venda(r.id)))
        -- Nunca com a conversa segurada, uma escalada aberta ou uma reunião por vir.
        AND k.segurada_em IS NULL AND k.pausado_em IS NULL AND (r.reuniao_em IS NULL OR r.reuniao_em <= now())
        AND NOT EXISTS (SELECT 1 FROM ml.escaladas e WHERE e.contato_id = k.id AND e.estado = 'esperando')
        -- Nunca junto de um texto aprovado que ainda vai sair (DEC-533).
        AND NOT EXISTS (SELECT 1 FROM ml.retomadas q WHERE q.contato_id = k.id AND q.gatilho = 'texto.retorno' AND q.estado IN ('esperando', 'ativa'))
        -- O retorno que pode ter saído (o envio incerto) vale como saído por 6 dias: nunca dois seguidos.
        AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.retorno AND f.estado = 'retida' AND f.motivo = 'envio_incerto'
                          AND COALESCE(f.enviando_em, f.criada_em) > now() - interval '6 days')))
      AND NOT g.parado AND NOT g.retornos_pausados AND g.numero_no_ar
      AND NOT ml.dia_sem_iniciativa((now() AT TIME ZONE 'America/Sao_Paulo')::date)   -- DEC-521, trava 154
      AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pessoa_id = r.pessoa_id AND mi.estado <> 'pausada' AND mi.pausada_pela IS NULL
      AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
      AND NOT ml.pediu_silencio(k.numero_hmac)
      -- Só um robô respondeu, neste contato ou em outro da pessoa (DEC-370): nada mais a frio.
      AND NOT ml.so_robo_na_pessoa(k.id)
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
      AND (SELECT count(*) FROM ml.mensagens m WHERE m.retorno AND m.parte_de IS NULL AND m.estado IN ('na_fila', 'enviada')
           AND (m.criada_em AT TIME ZONE 'America/Sao_Paulo')::date = (now() AT TIME ZONE 'America/Sao_Paulo')::date) < 10
      -- Quem só pediu a resposta (DEC-312, DEC-327): só o retorno que a pessoa pediu, vencido.
      AND (NOT ml.so_responder_na_marca(k.id)
           OR EXISTS (SELECT 1 FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(k.id) AND p.para_em <= now())));
$fn$;

CREATE OR REPLACE FUNCTION ml.retorno_preso(p_relacao bigint)
RETURNS text
LANGUAGE sql
STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN k.segurada_em IS NOT NULL THEN 'conversa_segurada'
    WHEN k.pausado_em IS NOT NULL THEN 'contato_pausado'
    WHEN ml.so_responder_na_marca(k.id)
         AND NOT EXISTS (SELECT 1 FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(k.id)) THEN 'so_responder'
    WHEN mi.estado <> 'encerrada' AND mi.pausada_pela IS NOT NULL THEN CASE mi.pausada_pela WHEN 'freio' THEN 'frente_freada' ELSE 'cerca_pausada' END
    WHEN mi.estado = 'pausada' THEN 'missao_pausada'
    WHEN EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id) THEN 'outra_conversa' END
  FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos
    JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
  WHERE r.id = p_relacao AND r.aberta AND r.retorno_em <= now() AND NOT r.retornos_parados
    -- O 2º e o 3º da venda da RXSync esperam calados (DEC-603): o Jean não é avisado deles.
    AND NOT (r.tipo = 'venda_rxsync' AND r.retornos_feitos > 0)
    AND (r.retornos_feitos < ml.retornos_maximos(r.id)
         -- O contato antigo segurado ou pausado cuja relação a ml.religar_relacoes não leva ao contato de agora: a missão
         -- dele acabou (nenhum retorno por ela), mas a pessoa está noutra do mesmo negócio, e o Jean precisa saber.
         OR (NOT k.ativo AND (k.segurada_em IS NOT NULL OR k.pausado_em IS NOT NULL) AND r.etapa <> 'contatado' AND r.retornos_feitos = 0
             AND EXISTS (SELECT 1 FROM ml.contatos a WHERE a.numero_hmac = k.numero_hmac AND a.ativo AND a.id <> k.id AND a.pessoa_id = r.pessoa_id
                           AND a.estado <> 'saiu' AND a.esquecido_em IS NULL AND a.apagado_em IS NULL AND ml.tipo_do_contato(a.id) = r.tipo)))
    AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL
    AND NOT ml.pediu_silencio(k.numero_hmac)
    AND NOT ml.so_robo_na_pessoa(k.id)
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila');
$fn$;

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
    'retorno', jsonb_build_object('numero', r.retornos_feitos + 1, 'ultimo', r.retornos_feitos + 1 >= CASE WHEN ml.tem_tres_retornos(r.id) THEN ml.retornos_maximos(r.id) ELSE v_prev END,
      'de', CASE WHEN ml.tem_tres_retornos(r.id) THEN 3 END, 'etapa', r.etapa,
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
    RETURNING r.id, r.pessoa_id, r.contato_id, s.situacao)
  INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
  SELECT u.pessoa_id, u.id, k.missao_id, 'ela', 'retorno',
         CASE WHEN u.situacao IN ('encerrada', 'cancelou') THEN 'Os retornos pararam: a RXSync diz que a conta foi encerrada' ELSE 'Os retornos pararam: a RXSync diz que já é cliente ou que está fechando' END
  FROM u JOIN ml.contatos k ON k.id = u.contato_id;
  -- E o que segue valendo espera a clínica voltar do recesso (DEC-589).
  PERFORM ml.esperar_a_clinica_voltar();
END
$fn$;

-- Quem já estava aberto entra a partir do próximo que já teria: a data nova nunca vem antes da que estava marcada.
DO $do$
DECLARE x record; v timestamptz;
BEGIN
  FOR x IN SELECT r.id, r.retorno_em FROM ml.relacoes r WHERE r.tipo = 'venda_rxsync' AND r.aberta AND NOT r.retornos_parados AND r.retorno_em IS NOT NULL AND r.retorno_marcado_em IS NULL
             AND r.retornos_feitos IN (1, 2) AND ml.tem_tres_retornos(r.id) ORDER BY r.id FOR UPDATE LOOP
    v := ml.agendar_retorno(x.id);
    UPDATE ml.relacoes SET retorno_em = ml.dia_de_retorno(GREATEST(v, x.retorno_em)) WHERE id = x.id AND retorno_em IS DISTINCT FROM ml.dia_de_retorno(GREATEST(v, x.retorno_em));
  END LOOP;
END
$do$;
