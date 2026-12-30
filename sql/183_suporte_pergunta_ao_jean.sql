-- 183_suporte_pergunta_ao_jean.sql — No chat do suporte, o que ela não sabe vai ao Jean antes de qualquer resposta (DEC-400).
--
-- O que é: a decisão do Jean (11/12/2026, 15h16). No chat do "Fale com o suporte" (DEC-399), o que ela não sabe pelo
--   conhecimento vai ao Jean na hora, já na primeira resposta, e nada é dito à clínica sobre não saber; quando o Jean
--   responde ("libera a escalada"), ela responde como quem sabe (o mecanismo da DEC-259). Aqui: a pergunta sem mensagem
--   da pessoa (ml.perguntar_do_suporte); a ml.gravar_retomada (a do 134) sem nada na fila e sem a vez voltar sozinha;
--   a vez respondida pelo Jean vale de novo (ml.vez_do_suporte_respondida, ml.vez_do_suporte_do_contato e a
--   ml.contexto_da_retomada do 182); a marca suporte na ml.conhecimento_da_conversa (a do 182); e o aviso do chat diz
--   "suporte" (a entrada nova na CHECK de ml.leads_novos e a ml.anotar_lead_do_evento do 114).
-- Quem usa: o 21 (a ml.gravar_retomada, a ml.contexto_da_retomada e a ml.conhecimento_da_conversa), o 73 (a
--   ml.vez_do_suporte_do_contato), o 90 (a ml.anotar_lead_do_evento) e o 30 (o aviso).
-- Pode rodar de novo: sim (CREATE OR REPLACE e a CHECK apagada e refeita).
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- 5a. A entrada "suporte" na fila do aviso (os valores de antes ficam).
ALTER TABLE ml.leads_novos DROP CONSTRAINT IF EXISTS leads_novos_entrada_check;
ALTER TABLE ml.leads_novos ADD CONSTRAINT leads_novos_entrada_check
  CHECK (entrada IN ('cadastro', 'demonstracao', 'mini_teste', 'chat', 'formulario', 'whatsapp', 'indicacao', 'suporte'));
COMMENT ON COLUMN ml.leads_novos.entrada IS 'Por onde chegou: cadastro, demonstracao, mini_teste, chat, formulario, whatsapp, indicacao ou suporte (o chat do "Fale com o suporte", que o aviso chama de suporte, não de lead; DEC-400).';

-- 5b. A do 114, com uma mudança: o chat.iniciado do RXSync com a origem.canal "suporte" entra como "suporte".
CREATE OR REPLACE FUNCTION ml.anotar_lead_do_evento(p_marca text, p_tipo text, p_corpo jsonb, p_telefone_hmac text, p_ela_chama boolean)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_o jsonb := CASE WHEN jsonb_typeof(p_corpo->'origem') = 'object' THEN p_corpo->'origem' ELSE '{}' END;
        v_d jsonb := CASE WHEN jsonb_typeof(p_corpo->'dados') = 'object' THEN p_corpo->'dados' ELSE '{}' END;
        v_quando timestamptz; v_entrada text;
BEGIN
  BEGIN
    v_quando := (p_corpo->>'ocorrido_em')::timestamptz;
  EXCEPTION WHEN others THEN
    v_quando := NULL;
  END;
  IF v_quando < now() - interval '72 hours' THEN RETURN false; END IF;
  v_entrada := CASE WHEN p_marca = 'rxsync' AND p_tipo = 'chat.iniciado' AND v_o->>'canal' = 'suporte' THEN 'suporte'
                    ELSE ml.entrada_do_lead(p_marca, p_tipo) END;
  RETURN ml.anotar_lead_novo(p_marca, v_entrada,
    COALESCE(NULLIF(p_telefone_hmac, ''), NULLIF(p_corpo->>'ref_externa', ''), p_corpo->>'evento_id'),
    p_corpo->'pessoa'->>'nome', p_corpo->'pessoa'->>'telefone', p_corpo->'empresa'->>'nome',
    NULLIF(concat_ws(', ', ml.texto_curto(regexp_replace(COALESCE(v_o->>'canal', ''), '[^[:alnum:] _./-]', '', 'g'), 30),
                     'campanha ' || ml.texto_curto(regexp_replace(COALESCE(v_o->>'utm_source', ''), '[^[:alnum:] _./-]', '', 'g'), 30)), ''),
    COALESCE(ml.texto_curto(v_d->>'mensagem', 200), ml.texto_curto(v_d->>'duvida', 200), ml.texto_curto(v_d->>'assunto', 200),
             'especialidade ' || ml.texto_curto(v_d->>'especialidade', 60)),
    p_ela_chama);
EXCEPTION WHEN others THEN
  RAISE WARNING 'lead novo do evento não anotado: %', SQLSTATE;
  RETURN false;
END
$fn$;
COMMENT ON FUNCTION ml.anotar_lead_do_evento(text, text, jsonb, text, boolean) IS 'Workflow 90: o evento de lead (o cadastro, o pedido de demonstração, o mini teste, o chat, o formulário da AVX) vai à fila do aviso ao Jean, mesmo com o touch point da entrada desligado (DEC-272, trava 91); o chat do suporte entra como "suporte" (DEC-400); o evento com mais de 72 horas, não (DEC-315, trava 97).';
REVOKE ALL ON FUNCTION ml.anotar_lead_do_evento(text, text, jsonb, text, boolean) FROM PUBLIC;

-- 1. A pergunta ao Jean na vez do chat do suporte (a ml.perguntar_ao_jean do 076, sem a mensagem da pessoa: a frase é a
-- dúvida do chat). Uma por contato: com uma pergunta ou uma retida esperando, nada de novo (o aviso de antes vale); com
-- uma escalada que pausa (a LGPD, a Supervisora), nada. Quem saiu, foi bloqueado, esquecido ou apagado, nada.
CREATE OR REPLACE FUNCTION ml.perguntar_do_suporte(p_retomada bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; k ml.contatos; v_id bigint; v_frase text;
BEGIN
  SELECT * INTO r FROM ml.retomadas WHERE id = p_retomada;
  IF NOT FOUND OR r.gatilho <> 'chat.iniciado' THEN RETURN NULL; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = r.contato_id FOR UPDATE;
  IF NOT FOUND OR k.marca = 'jean' OR NOT ml.chat_de_suporte(k.id)
     OR k.estado = 'saiu' OR k.apagado_em IS NOT NULL OR k.esquecido_em IS NOT NULL
     OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac) THEN RETURN NULL; END IF;
  UPDATE ml.escaladas SET estado = 'usada', usada_em = now()
  WHERE contato_id = k.id AND estado = 'esperando' AND saida = 'perguntar' AND criada_em < now() - interval '14 days';
  IF EXISTS (SELECT 1 FROM ml.escaladas WHERE contato_id = k.id AND estado = 'esperando') THEN RETURN NULL; END IF;
  v_frase := ml.frase_limpa(r.detalhe->>'duvida', 300);
  INSERT INTO ml.escaladas (contato_id, mensagem_id, saida, tipo, frase, frase_pessoa)
  VALUES (k.id, NULL, 'perguntar', 'pergunta', 'Uma dúvida de suporte que o arquivo oficial não responde.', v_frase)
  RETURNING id INTO v_id;
  INSERT INTO ml.diario (papel, operacao, de_quem, para_quem, missao_id, apelido, resultado, resumo)
  VALUES ('maria', 'reter', 'maria', 'jean', k.missao_id, ml.apelido_do_contato(k.id), 'perguntar', 'pergunta');
  RETURN jsonb_build_object('evento', 'pergunta_ao_jean', 'missao_id', k.missao_id,
    'detalhe', jsonb_build_object('escalada', v_id, 'apelido', COALESCE(ml.apelido_do_contato(k.id), 'um contato'),
      'marca', (SELECT m.nome FROM ml.marcas m WHERE m.marca = k.marca), 'frase', COALESCE(v_frase, ''),
      'nome', CASE WHEN k.tipo = 'empresa' THEN left(COALESCE(ml.frase_limpa(k.nome, 60), ''), 60)
                   ELSE left(COALESCE(split_part(ml.frase_limpa(k.nome, 60), ' ', 1), ''), 30) END,
      'final', right(regexp_replace(COALESCE(k.numero, ''), '[^0-9]', '', 'g'), 4),
      'retido', '', 'motivo', '', 'suporte', true)::text);
END
$fn$;
COMMENT ON FUNCTION ml.perguntar_do_suporte(bigint) IS 'Workflow 21 (pela ml.gravar_retomada): na vez do chat do suporte, o que ela não sabe vira a pergunta ao Jean na hora, com a dúvida do chat como a frase da pessoa e a marca suporte no aviso; nada sai à clínica (DEC-400, DEC-259, trava 76).';
REVOKE ALL ON FUNCTION ml.perguntar_do_suporte(bigint) FROM PUBLIC;

-- 3. A vez do chat do suporte que o Jean respondeu: o chat do suporte mais novo da pessoa, com a pergunta liberada pelo
-- Jean depois do chat, sem nada que já saiu a ele, sem mensagem da pessoa depois (aí o 73 responde à mensagem dela),
-- dentro do prazo do chat, com as conferências da vez (o contato, a missão, o bloqueio, a lista do não, a fila).
CREATE OR REPLACE FUNCTION ml.vez_do_suporte_respondida(p_retomada bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT r.gatilho = 'chat.iniciado' AND r.estado = 'fim' AND r.passo > 0 AND ml.chat_de_suporte(k.id)
       AND now() <= r.evento_em + ml.prazo_do_caso(r.gatilho)
       AND ml.retomada_ligada(r.marca, r.gatilho)
       AND k.ativo AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pausado_em IS NULL
       AND mi.estado = 'em_andamento'
       AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
       AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
       AND EXISTS (SELECT 1 FROM ml.escaladas e WHERE e.contato_id = k.id AND e.estado = 'liberada' AND e.tipo = 'pergunta'
                     AND e.saida = 'perguntar' AND e.mensagem_id IS NULL AND e.criada_em >= r.evento_em)
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'saida' AND m.chamada_em = r.evento_em)
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= r.evento_em)
       AND NOT ml.numero_tem_fila(k.id)
       AND NOT EXISTS (SELECT 1 FROM ml.retomadas o WHERE o.contato_id = k.id AND o.gatilho = 'chat.iniciado'
                         AND (o.evento_em, o.id) > (r.evento_em, r.id))
    FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE r.id = p_retomada), false);
$fn$;
COMMENT ON FUNCTION ml.vez_do_suporte_respondida(bigint) IS 'Workflow 21 (pela ml.contexto_da_retomada e pela ml.gravar_retomada): a vez do chat do suporte que o Jean respondeu vale de novo, uma vez, para a resposta dele sair à clínica (DEC-400).';
REVOKE ALL ON FUNCTION ml.vez_do_suporte_respondida(bigint) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.vez_do_suporte_do_contato(p_contato bigint)
RETURNS bigint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT r.id FROM ml.retomadas r
  WHERE r.contato_id = p_contato AND r.gatilho = 'chat.iniciado' AND ml.vez_do_suporte_respondida(r.id)
  ORDER BY r.evento_em DESC, r.id DESC LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.vez_do_suporte_do_contato(bigint) IS 'Workflow 73: depois do "libera a escalada" sem mensagem da pessoa, a vez do chat do suporte para o 21 responder no modo "retomada" com a resposta do Jean (DEC-400); nada fora disso.';
REVOKE ALL ON FUNCTION ml.vez_do_suporte_do_contato(bigint) FROM PUBLIC;

-- 2. A vez escrita pela IA (a do 134), com o chat do suporte.
CREATE OR REPLACE FUNCTION ml.gravar_retomada(p_retomada bigint, p_texto text, p_estado text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; v_texto text := NULLIF(btrim(COALESCE(p_texto, '')), ''); v_fila bigint; v_chat boolean; v_jean boolean;
        v_pedido boolean; v_suporte boolean; v_p jsonb;
BEGIN
  SELECT * INTO r FROM ml.retomadas WHERE id = p_retomada FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale'); END IF;
  v_chat := r.gatilho = 'chat.iniciado';
  v_suporte := v_chat AND ml.chat_de_suporte(r.contato_id);
  -- A resposta à ficha do site da AVX (DEC-331, trava 108): a pessoa pediu; sai uma vez, como a resposta do chat.
  v_pedido := v_chat OR (r.marca = 'avx' AND r.gatilho = 'formulario.enviado' AND COALESCE(r.detalhe->>'pedido', '') = 'true');
  -- A resposta deste chat já entrou (um 21 atrasado e a volta, ao mesmo tempo): nada entra de novo (DEC-287).
  IF v_pedido AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = r.contato_id AND m.direcao = 'saida' AND m.chamada_em = r.evento_em) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'ja_saiu');
  END IF;
  -- A vez do chat do suporte que o Jean respondeu vale de novo, uma vez (DEC-400).
  IF NOT ml.retomada_vale(p_retomada) AND NOT (v_suporte AND ml.vez_do_suporte_respondida(p_retomada)) THEN
    -- A vez já não vale: a dúvida sai.
    IF v_chat AND r.detalhe ? 'duvida' THEN UPDATE ml.retomadas SET detalhe = detalhe - 'duvida' WHERE id = r.id; END IF;
    RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale');
  END IF;
  -- Ela responde sozinha, pelo conhecimento (DEC-346). Quando ela marca que depende da equipe, a dúvida fica até 7 dias,
  -- para a conversa seguir (DEC-287).
  v_jean := v_chat AND lower(btrim(COALESCE(p_estado, ''))) = 'precisa_do_jean';
  -- O chat do suporte (DEC-400): o que ela não sabe vai ao Jean na hora, e nada sai à clínica (nem o texto que a IA
  -- tenha escrito). A resposta do Jean que não bastou sai (usada), e a pergunta nova vale. A vez não volta sozinha
  -- (a chat_tentativas no máximo): quem a chama de novo é o 73, com a resposta do Jean. A dúvida fica, para essa vez.
  IF v_suporte AND v_jean THEN
    UPDATE ml.escaladas SET estado = 'usada', usada_em = now()
    WHERE contato_id = r.contato_id AND estado = 'liberada' AND tipo IN ('pergunta', 'retida');
    UPDATE ml.retomadas SET chat_tentativas = 2 WHERE id = r.id;
    v_p := ml.perguntar_do_suporte(r.id);
    RETURN jsonb_build_object('ok', true, 'na_fila', NULL, 'pergunta', v_p IS NOT NULL, 'aviso', v_p->>'evento',
                              'missao_id', v_p->'missao_id', 'detalhe', v_p->>'detalhe');
  END IF;
  -- Longa demais: nada entra e a dúvida fica, para a vez voltar (DEC-287).
  IF length(v_texto) > 1500 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_longa'); END IF;
  -- Ela respondeu (ou não valia escrever): a dúvida sai, e fica só o que ela respondeu na conversa. Quando ela não
  -- sabe, a dúvida fica até 7 dias (DEC-287).
  IF v_chat AND NOT v_jean AND r.detalhe ? 'duvida' THEN UPDATE ml.retomadas SET detalhe = detalhe - 'duvida' WHERE id = r.id; END IF;
  IF v_texto IS NULL THEN RETURN jsonb_build_object('ok', true, 'na_fila', NULL); END IF;
  v_fila := ml.enfileirar_resposta(r.contato_id, v_texto, 'texto');
  IF v_pedido THEN
    PERFORM ml.marcar_chamada(v_fila, r.evento_em);
  ELSE
    PERFORM ml.marcar_iniciativa(v_fila, 'retomada');
  END IF;
  RETURN jsonb_build_object('ok', true, 'na_fila', v_fila, 'missao_id', (SELECT k.missao_id FROM ml.contatos k WHERE k.id = r.contato_id));
END
$fn$;
COMMENT ON FUNCTION ml.gravar_retomada(bigint, text, text) IS 'Workflow 21, no modo "retomada": grava a vez escrita pela IA; o chat do site e a ficha do site da AVX são resposta a um pedido (DEC-284, DEC-331), e ela responde sozinha, sem a apresentação fixa do "vou confirmar" (DEC-346); no chat do suporte, o que ela não sabe vira a pergunta ao Jean, com o aviso, e nada sai à clínica até a resposta dele (DEC-400).';
REVOKE ALL ON FUNCTION ml.gravar_retomada(bigint, text, text) FROM PUBLIC;

-- 3b. A vez do chat (a do 182), com a vez do suporte que o Jean respondeu.
CREATE OR REPLACE FUNCTION ml.contexto_da_retomada(p_retomada bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; k ml.contatos; mi ml.missoes; g ml.estado_geral; v_manual text;
BEGIN
  -- A vez do chat do suporte que o Jean respondeu (DEC-400) vale de novo, uma vez, para a resposta dele sair.
  IF NOT ml.retomada_vale(p_retomada) AND NOT ml.vez_do_suporte_respondida(p_retomada) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale'); END IF;
  SELECT * INTO r FROM ml.retomadas WHERE id = p_retomada;
  SELECT * INTO k FROM ml.contatos WHERE id = r.contato_id;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  -- O caso da clínica cliente: o manual de clientes e o do negócio, sem o de prospecção nem o de vendas (DEC-266).
  -- O chat que veio do "Fale com o suporte" (DEC-399): a clínica cliente pedindo suporte, com o manual de clientes.
  IF ml.caso_de_cliente(r.gatilho) OR (r.gatilho = 'chat.iniciado' AND ml.chat_de_suporte(k.id)) THEN
    v_manual := COALESCE(ml.ler_manual('clientes_' || r.marca), '');
    IF btrim(v_manual) = '' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
    v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || r.marca), '');
  -- A ficha da AVX (concierge, DEC-267): o de vendas e o do negócio, sem o de prospecção (a pessoa pediu o contato).
  -- As boas-vindas do RXSync (DEC-276): o manual de clientes e o do negócio (a pessoa acabou de virar cliente).
  ELSIF r.marca = 'rxsync' AND r.gatilho = 'ficha.concluida' THEN
    v_manual := COALESCE(ml.ler_manual('clientes_' || r.marca), '');
    IF btrim(v_manual) = '' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
    v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || r.marca), '');
  -- As entradas do RXSync, como a ficha da AVX: a pessoa pediu o contato, sem o manual de prospecção (DEC-276).
  ELSIF (r.marca = 'avx' AND r.gatilho = 'formulario.enviado') OR r.marca = 'rxsync' THEN
    v_manual := COALESCE(ml.ler_manual('vendas'), '') || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || r.marca), '');
  ELSE
    v_manual := COALESCE(ml.ler_manual('prospeccao'), '') || COALESCE(E'\n\n' || ml.ler_manual('vendas'), '')
             || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || r.marca), '');
  END IF;
  IF btrim(v_manual) = '' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
  RETURN jsonb_build_object('ok', true, 'retomada_id', r.id, 'contato_id', k.id, 'missao_id', mi.id,
    'reserva', g.ia_reserva, 'parada', g.ia_parada, 'papel', 'prospeccao', 'negocio', r.marca,
    'depois_da_missao', false, 'ja_respondeu_depois', false, 'missao_encerrada', false,
    'retomada', jsonb_build_object('numero', r.passo, 'ultimo', r.passo >= ml.vezes_do_caso(r.marca, r.gatilho), 'gatilho', r.gatilho,
      'marca', (SELECT m.nome FROM ml.marcas m WHERE m.marca = r.marca), 'quando', ml.horario_falado(r.evento_em),
      'cliente', ml.caso_de_cliente(r.gatilho), 'detalhe', r.detalhe - 'duvida',
      'concierge', r.marca = 'avx' AND r.gatilho = 'formulario.enviado',
      -- As entradas do site do RXSync e as boas-vindas (DEC-276).
      'entrada', r.marca = 'rxsync' AND r.gatilho IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido'),
      -- O chat do site do RXSync (DEC-284): a dúvida (texto de terceiro, que o 21 põe no bloco marcado) e o atraso (a
      -- resposta sai mais de 10 minutos depois de a pessoa perguntar: a fila do RXSync tenta até 7 dias).
      'chat', r.gatilho = 'chat.iniciado',
      -- O chat do suporte (DEC-399): quem escreve é uma clínica cliente pedindo suporte, não um lead.
      'suporte', r.gatilho = 'chat.iniciado' AND ml.chat_de_suporte(k.id),
      'duvida', CASE WHEN r.gatilho = 'chat.iniciado' THEN COALESCE(r.detalhe->>'duvida', '') END,
      'atrasado', r.gatilho = 'chat.iniciado' AND r.evento_em < now() - interval '10 minutes',
      -- A indicação no check-in do 30º dia só com o programa no ar (o rxsync.indicacao, seção 7.14).
      'indicacao', ml.touch_point_ligado(r.marca || '.indicacao')),
    'manual', v_manual,
    'briefing', jsonb_build_object('objetivo', mi.objetivo, 'publico', mi.publico, 'tom', mi.tom, 'em_nome_de', mi.em_nome_de,
      'pode_dizer', to_jsonb(mi.pode_dizer)),
    'contato', jsonb_strip_nulls(jsonb_build_object('tipo', k.tipo, 'nome', k.nome, 'estado', k.estado, 'versao', k.versao)),
    'conversa', COALESCE((SELECT jsonb_agg(jsonb_build_object('de', CASE x.direcao WHEN 'entrada' THEN 'contato' ELSE 'voce' END,
        'quando', to_char(x.criada_em AT TIME ZONE 'America/Sao_Paulo', 'DD/MM HH24:MI'), 'tipo', x.tipo, 'texto', x.texto,
        'em', CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END, 'saiu', true)
        ORDER BY COALESCE(CASE WHEN x.direcao = 'entrada' THEN x.criada_em ELSE x.enviada_em END, x.criada_em), x.id)
      FROM (SELECT * FROM ml.mensagens WHERE contato_id = k.id AND texto IS NOT NULL
              AND (direcao = 'entrada' OR estado = 'enviada')
            ORDER BY criada_em DESC, id DESC LIMIT 60) x), '[]'::jsonb));
END
$fn$;

COMMENT ON FUNCTION ml.contexto_da_retomada(bigint) IS 'Workflow 21, no modo "retomada": o manual, o briefing, a conversa (texto de terceiro) e a vez (o número, se é a última, o gatilho e quando); no caso da clínica cliente, o manual de clientes e os campos fixos do evento; na ficha da AVX, o concierge; nas entradas do RXSync e nas boas-vindas, a entrada (DEC-276); no chat do site, a dúvida e o atraso (DEC-284); no chat do suporte, o manual de clientes (DEC-399), e a vez que o Jean respondeu vale de novo (DEC-400); nada, se a vez já não vale (DEC-260, DEC-266, DEC-267).';
REVOKE ALL ON FUNCTION ml.contexto_da_retomada(bigint) FROM PUBLIC;

-- 4. O conhecimento da conversa (a do 182), com a marca do suporte.
CREATE OR REPLACE FUNCTION ml.conhecimento_da_conversa(p_contato bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; c ml.conhecimento; v_txt text; v_manual text; p record; v_ini integer; v_resto text;
BEGIN
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR k.papel_negocio NOT IN (2, 3, 4) OR k.marca IN ('jean') THEN RETURN NULL; END IF;
  IF NOT ml.touch_point_ligado(k.marca || '.conhecimento') THEN RETURN NULL; END IF;
  SELECT * INTO c FROM ml.conhecimento x WHERE x.marca = k.marca AND x.atual;
  IF NOT FOUND THEN RETURN NULL; END IF;
  v_txt := E'\n' || c.arquivo;
  -- Sem a seção dos modelos de mensagem (até a próxima "## " ou o fim).
  v_ini := strpos(v_txt, E'\n## Os modelos de mensagem');
  IF v_ini > 0 THEN
    v_resto := substr(v_txt, v_ini + 1);
    v_txt := left(v_txt, v_ini - 1) || COALESCE(substr(v_resto, NULLIF(strpos(v_resto, E'\n## '), 0)), '');
  END IF;
  -- O preço da tabela no lugar de cada marcador (o 91 já recusou marcador sem preço).
  FOR p IN SELECT x.key, x.value FROM jsonb_each(c.precos) x LOOP
    v_txt := replace(v_txt, '{{preco:' || p.key || '}}', ml.preco_em_reais((p.value #>> '{}')::numeric));
  END LOOP;
  -- Nos papéis 2 e 3, o manual é o do negócio, com o de vendas; o da missão (a prospecção) não vai.
  -- Com a clínica cliente (DEC-266) e com quem chegou pelo chat do suporte (DEC-399), o manual de clientes no lugar do de vendas.
  IF k.papel_negocio IN (2, 3) THEN
    v_manual := ml.ler_manual('negocio_' || k.marca);
    IF v_manual IS NOT NULL THEN
      v_manual := v_manual || COALESCE(E'\n\n' || CASE WHEN k.origem = 'cliente' OR ml.chat_de_suporte(k.id) THEN ml.ler_manual('clientes_' || k.marca)
                                                      ELSE ml.ler_manual('vendas') END, '');
    END IF;
  END IF;
  RETURN jsonb_build_object('marca', k.marca, 'nome', (SELECT m.nome FROM ml.marcas m WHERE m.marca = k.marca),
    -- O chat do suporte (DEC-400): o 21 troca a regra do que ela não sabe (nada à clínica; a pergunta ao Jean).
    'suporte', k.papel_negocio IN (2, 3) AND ml.chat_de_suporte(k.id),
    'papel', k.papel_negocio, 'commit', c.commit_git, 'texto', btrim(v_txt, E'\n'), 'manual', v_manual);
END
$fn$;
COMMENT ON FUNCTION ml.conhecimento_da_conversa(bigint) IS 'Workflow 21: o conhecimento oficial da marca do contato (os preços da tabela no lugar dos marcadores, sem os modelos de mensagem) e, nos papéis 2 e 3, o manual do negócio com o de vendas ou, com a clínica cliente e com quem chegou pelo chat do suporte (DEC-399), o de clientes, e a marca suporte (DEC-400); nada com o <marca>.conhecimento desligado, sem arquivo ou no papel 1 (travas 82 e 87, DEC-258, DEC-266).';
REVOKE ALL ON FUNCTION ml.conhecimento_da_conversa(bigint) FROM PUBLIC;
