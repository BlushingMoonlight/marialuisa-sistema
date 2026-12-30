-- 281_teste_de_abertura.sql — Quem acabou de conectar o WhatsApp recebe o pedido de testar a assistente, e o Jean sabe na hora
-- se ela não respondeu (DEC-532; trava 164; seção 3.32 de docs/fluxo/negocios.md).
-- Quem usa: o 93 (o go-live e a ml.textos_fixos_a_enfileirar), o 97 (a confirmação), o 21 (a ml.travou_na_abertura) e o 31
--   (a conta no resumo do dia).
-- Pode rodar de novo: sim.
-- Apaga dado: não. Muda dado de produção: não. Nada sai no Merge.
-- O que é: tudo só com o touch point `rxsync.teste_abertura`, que nasce construído e desligado (trava 87).
--   1. O cliente.golive abre a vez teste.abertura, 15 minutos depois de conectar, com o texto aprovado pelo Jean e as regras do
--      sql/280: sem a IA, uma vez, dia útil das 8h às 18h, só com a RXSync confirmando que está no ar.
--   2. A conta com um número só: a vez abre apenas pelo outro número em que a pessoa já conversa; senão, conta no resumo.
--   3. Quem responde que a assistente não respondeu vira o aviso "ajuda_no_teste" (o do sql/284), também com um "não" sozinho.
--   4. O resumo do dia diz quantas mensagens não saíram porque a clínica só tem o número da assistente.
-- Funções recriadas a partir da última versão: caso_de_cliente (081), prazo_do_caso (094), resumo_do_dia (205) e, do 280,
--   texto_aprovado_do_momento, resolve_o_texto, api_touch_point, estado_rxsync_resultado, api_evento_do_cliente,
--   texto_fixo_da_vez, textos_fixos_a_enfileirar e outro_numero_da_pessoa.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, ordem)
VALUES ('rxsync.teste_abertura', 'rxsync', 'pedir a quem acabou de conectar o WhatsApp que teste a assistente, com o texto aprovado pelo Jean (DEC-532)', false, true, 39)
ON CONFLICT (nome) DO NOTHING;

ALTER TABLE ml.retomadas DROP CONSTRAINT IF EXISTS retomadas_gatilho_check;
ALTER TABLE ml.retomadas ADD CONSTRAINT retomadas_gatilho_check
  CHECK (gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido', 'ficha.concluida', 'chat.iniciado', 'onboarding.parado',
                     'teste.acabando', 'whatsapp.caiu', 'cliente.golive', 'cliente.cancelamento', 'cliente.parou', 'cobranca.atrasada', 'teste.abertura'));
ALTER TABLE ml.retomadas DROP CONSTRAINT IF EXISTS retomadas_texto_fixo_check;
ALTER TABLE ml.retomadas ADD CONSTRAINT retomadas_texto_fixo_check
  CHECK (texto_fixo IN ('mini_teste', 'cadastro_parado', 'conta_sem_whatsapp', 'teste_acabando', 'abertura'));

CREATE OR REPLACE FUNCTION ml.touch_point_do_texto(p_momento text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_momento = 'abertura' THEN 'rxsync.teste_abertura' ELSE 'rxsync.textos_fixos' END;
$fn$;
COMMENT ON FUNCTION ml.touch_point_do_texto(text) IS 'O touch point de cada texto aprovado (DEC-531, DEC-532).';
REVOKE ALL ON FUNCTION ml.touch_point_do_texto(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.abrir_teste_de_abertura(p_contato bigint, e ml.api_eventos)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_em timestamptz; v_id bigint;
BEGIN
  IF NOT ml.touch_point_ligado('rxsync.teste_abertura') THEN RETURN 'caso_desligado'; END IF;
  BEGIN
    v_em := LEAST(COALESCE((e.corpo->'dados'->>'conectado_em')::timestamptz, (e.corpo->>'ocorrido_em')::timestamptz, e.recebido_em), now());
  EXCEPTION WHEN others THEN
    v_em := e.recebido_em;
  END;
  -- "A assistente já tá no ar" é para quem acabou de conectar: o aviso atrasado não abre nada.
  IF v_em < now() - interval '1 day' THEN RETURN 'evento_velho'; END IF;
  IF EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos x ON x.id = r.contato_id, ml.contatos k
             WHERE k.id = p_contato AND r.gatilho = 'teste.abertura' AND r.criada_em > now() - interval '30 days'
               AND ((x.numero_hmac = k.numero_hmac AND x.marca = k.marca) OR r.texto_fixo_ref = e.ref_externa)) THEN RETURN 'caso_ja_aberto'; END IF;
  -- Nasce ativa: o aviso do começo, do 61, não existe para ela.
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, texto_fixo, texto_fixo_em, texto_fixo_ref)
  SELECT k.id, k.marca, 'teste.abertura', v_em, v_em + interval '15 minutes', 'infinity', 'ativa', 'abertura', v_em + interval '15 minutes',
         CASE WHEN e.ref_externa LIKE 'CLI-_%' THEN e.ref_externa END
  FROM ml.contatos k WHERE k.id = p_contato
  ON CONFLICT DO NOTHING RETURNING id INTO v_id;
  RETURN CASE WHEN v_id IS NULL THEN 'caso_ja_aberto' ELSE 'caso_aberto' END;
END
$fn$;
COMMENT ON FUNCTION ml.abrir_teste_de_abertura(bigint, ml.api_eventos) IS 'O go-live da clínica abre o texto do teste de abertura, 15 minutos depois de conectar, só com o rxsync.teste_abertura ligado (DEC-532, trava 164).';
REVOKE ALL ON FUNCTION ml.abrir_teste_de_abertura(bigint, ml.api_eventos) FROM PUBLIC;

-- A resposta à pergunta "ela respondeu?": um "não" sozinho só quer dizer isso logo depois do texto.
CREATE OR REPLACE FUNCTION ml.travou_na_abertura(p_contato bigint, p_mensagem bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT t !~ '\m(ainda )?nao (testei|testamos|mandei|mandamos|fiz|fizemos|tentei|vi|olhei|tive tempo|deu tempo|consegui (testar|mandar|ver)|pude|posso agora|to podendo)\M'
       -- Quem não respondeu foi outra pessoa, e não a assistente: só quando ela é o sujeito colado ao "não" ("a paciente não
       -- respondeu"). Se antes a pessoa conta como testou ("mandei do celular da minha esposa e não respondeu"), avisa.
       AND NOT (t ~ '\m(pacientes?|clientes?|medic[oa]s?|dentistas?|doutora?|dra?|soci[oa]s?|secretari[oa]s?|recepcionistas?|recepcao|marido|esposa|filh[oa]|fornecedor\w*|convenio|laboratorio|voce|vc|voces|vcs)( (ainda|tambem|hoje|ontem|ja|so))* nao\M'
                AND split_part(regexp_replace(t, '\m(nao|sem (resposta|retorno))\M', '|'), '|', 1) !~ '\m(mandei|mandou|mandamos|mandaram|mandar|pedi|pediu|pedimos|usei|usou|usamos|testei|testou|testamos|celular|numero|assistente|robo|bot|ia)\M')
       AND (t ~ '^((ainda|infelizmente|oi|ola|entao|ih|poxa|e|ela) )*(nao|nada|negativo|nadinha|necas)( (ainda|nao|infelizmente|viu|ela))*$'
            OR t ~ ('\m(nao (me |nos )?(respondeu|responde|respondia|retornou|falou nada|disse nada|chegou (nada|resposta)|veio (nada|resposta)|apareceu nada|(ta|esta) respondendo|aconteceu nada|(obtive|tive|recebi|houve|teve|deu|tivemos|recebemos) (nenhuma |uma )?(resposta|retorno))'
                 || '|(sem|nenhuma|zero) (resposta|retorno)|ninguem respondeu|nada de resposta|(ficou|ta|esta|continua|segue) (muda|mudo|quieta|quieto|calada|calado|em silencio))\M'))
    -- Sem acento nem pontuação, com o "não" de quem digita rápido.
    FROM (SELECT regexp_replace(btrim(regexp_replace(ml.texto_plano(e.texto), '[^a-z0-9]+', ' ', 'g')), '\m(naum|nn|num|naao|nao+|n)\M', 'nao', 'g') AS t FROM ml.mensagens e
          WHERE e.id = p_mensagem AND e.contato_id = p_contato AND e.direcao = 'entrada' AND e.automatica IS NULL AND e.texto IS NOT NULL
            AND EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.mensagens m ON m.id = r.texto_fixo_mensagem
                        WHERE r.contato_id = p_contato AND r.texto_fixo = 'abertura' AND m.estado = 'enviada' AND m.enviada_em <= e.criada_em
                          AND m.enviada_em > e.criada_em - interval '3 days')
            -- O "não" sozinho responde ao texto só enquanto ela não perguntou outra coisa depois.
            AND (length(btrim(e.texto)) > 25 OR NOT EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.mensagens m ON m.id = r.texto_fixo_mensagem
                   JOIN ml.mensagens o ON o.contato_id = p_contato AND o.direcao = 'saida' AND o.estado = 'enviada' AND o.id > m.id AND o.id < e.id
                   WHERE r.contato_id = p_contato AND r.texto_fixo = 'abertura') OR ml.texto_plano(e.texto) ~ '\m(respond|resposta|retorno|mud[ao]\M|quiet)')) x), false);
$fn$;
COMMENT ON FUNCTION ml.travou_na_abertura(bigint, bigint) IS 'Workflow 21 (DEC-532, trava 164): a pessoa disse que a assistente não respondeu ao teste de abertura? Até 3 dias depois do texto; "não testei ainda" não conta.';
REVOKE ALL ON FUNCTION ml.travou_na_abertura(bigint, bigint) FROM PUBLIC;

-- ---------- As funções de antes, com o teste de abertura ----------
CREATE OR REPLACE FUNCTION ml.outro_numero_da_pessoa(p_ref text)
RETURNS bigint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT x.id FROM ml.contatos x JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE x.marca = 'rxsync' AND x.numero IS NOT NULL AND x.numero_da_assistente_em IS NULL AND x.estado <> 'saiu' AND x.ativo
    AND x.esquecido_em IS NULL AND x.apagado_em IS NULL AND mi.estado = 'em_andamento'
    AND EXISTS (SELECT 1 FROM ml.contatos k WHERE k.marca = 'rxsync' AND p_ref IN (k.ref_clinica, k.ref_externa) AND k.numero_hmac <> x.numero_hmac
                  AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND (k.pessoa_id = x.pessoa_id OR lower(k.email) = lower(x.email)))
    AND NOT EXISTS (SELECT 1 FROM ml.contatos n WHERE n.marca = 'rxsync' AND n.numero_hmac = x.numero_hmac AND n.numero_da_assistente_em IS NOT NULL)
    AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = x.id AND m.direcao = 'entrada' AND m.automatica IS NULL)
    -- Numa prospecção com a frente parada, nada por iniciativa dela sairia por esse número: é como não ter outro.
    AND NOT (mi.da_empresa AND NOT ml.frente_trabalha(mi.frente_id))
    -- O que um contato da conta pediu vale para todos: o "pare", o "não responde", a conversa segurada ou pausada, o esquecido
    -- e quem só pediu a resposta (trava 95), por qualquer número dela.
    AND NOT EXISTS (
      SELECT 1 FROM ml.contatos k
      WHERE (p_ref IN (k.ref_clinica, k.ref_externa) OR k.numero_hmac = x.numero_hmac OR k.pessoa_id = x.pessoa_id OR lower(k.email) = lower(x.email)
             OR k.pessoa_id IN (SELECT y.pessoa_id FROM ml.contatos y WHERE y.marca = 'rxsync' AND p_ref IN (y.ref_clinica, y.ref_externa)))
        AND (k.estado = 'saiu' OR k.segurada_em IS NOT NULL OR k.pausado_em IS NOT NULL OR k.so_responder OR k.esquecido_em IS NOT NULL
             OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
             OR EXISTS (SELECT 1 FROM ml.nao_responder b WHERE b.numero_hmac = k.numero_hmac)))
  ORDER BY x.id DESC LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.outro_numero_da_pessoa(text) IS 'O contato por onde a pessoa da conta já conversa com ela, fora do número da assistente da clínica; vazio se não há (DEC-531, trava 163).';
REVOKE ALL ON FUNCTION ml.outro_numero_da_pessoa(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.caso_de_cliente(p_gatilho text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_gatilho IN ('onboarding.parado', 'teste.acabando', 'whatsapp.caiu', 'cliente.golive', 'cliente.cancelamento',
                                'cliente.parou', 'cobranca.atrasada', 'teste.abertura'), false);
$fn$;
COMMENT ON FUNCTION ml.caso_de_cliente(text) IS 'Se o gatilho é um caso de clínica cliente do RXSync (seção 7.7, DEC-266), e não a retomada do site.';
REVOKE ALL ON FUNCTION ml.caso_de_cliente(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.prazo_do_caso(p_gatilho text)
RETURNS interval
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN p_gatilho = 'ficha.concluida' THEN interval '2 days'
              -- O chat do site: 1 dia (DEC-284). Depois disso, a resposta não sai: o Jean já tem a dúvida pelo lead novo.
              WHEN p_gatilho = 'chat.iniciado' THEN interval '1 day'
              WHEN NOT ml.caso_de_cliente(p_gatilho) OR p_gatilho IN ('onboarding.parado', 'teste.abertura') THEN interval '5 days'
              WHEN p_gatilho = 'whatsapp.caiu' THEN interval '1 day'
              WHEN p_gatilho = 'cliente.golive' THEN interval '31 days'
              ELSE interval '2 days' END;
$fn$;

COMMENT ON FUNCTION ml.prazo_do_caso(text) IS 'Até quando a retomada ou o caso da clínica vale, contado do evento (DEC-260, DEC-266); as boas-vindas do RXSync, 2 dias (DEC-276); o chat do site, 1 dia (DEC-284).';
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
  END;
$fn$;
COMMENT ON FUNCTION ml.texto_aprovado_do_momento(text) IS 'O texto que o Jean aprovou para cada momento, com o [nome] e a [data] (DEC-531, trava 163). Só muda por PR.';
REVOKE ALL ON FUNCTION ml.texto_aprovado_do_momento(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.resolve_o_texto(p_momento text, p_tipo text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((p_momento = 'conta_sem_whatsapp' AND p_tipo IN ('cliente.golive', 'whatsapp.caiu', 'whatsapp.voltou', 'teste.acabando', 'cliente.pagou', 'cliente.cancelamento'))
               OR (p_momento = 'abertura' AND p_tipo IN ('whatsapp.caiu', 'cliente.cancelamento'))
               OR (p_momento = 'teste_acabando' AND p_tipo IN ('cliente.pagou', 'cliente.cancelamento')), false);
$fn$;
COMMENT ON FUNCTION ml.resolve_o_texto(text, text) IS 'Se o evento da RXSync tira o motivo do texto aprovado: já conectou, já pagou ou cancelou (DEC-531, trava 163).';
REVOKE ALL ON FUNCTION ml.resolve_o_texto(text, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.api_touch_point(p_marca text, p_tipo text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN p_tipo IN ('pessoa.esquecer', 'contato.importacao') THEN NULL
    WHEN p_marca = 'teste' THEN 'teste.eventos'
    WHEN p_tipo = 'mensagem.pedido' THEN p_marca || '.mensagem_pedido'
    WHEN p_marca = 'avx' THEN CASE p_tipo WHEN 'formulario.enviado' THEN 'avx.ficha' WHEN 'orcamento.pedido' THEN 'avx.orcamento_fornecedores' END
    WHEN p_marca = 'rxsync' THEN CASE p_tipo
      WHEN 'ficha.iniciada' THEN 'rxsync.ficha' WHEN 'ficha.concluida' THEN 'rxsync.ficha'
      WHEN 'formulario.enviado' THEN 'rxsync.demonstracao' WHEN 'mini_teste.concluido' THEN 'rxsync.mini_teste'
      WHEN 'chat.iniciado' THEN 'rxsync.chat' WHEN 'onboarding.parado' THEN 'rxsync.onboarding'
      WHEN 'teste.acabando' THEN 'rxsync.teste_acabando' WHEN 'whatsapp.caiu' THEN 'rxsync.whatsapp_caiu'
      WHEN 'whatsapp.voltou' THEN 'rxsync.whatsapp_caiu' WHEN 'cliente.golive' THEN 'rxsync.checkin'
      WHEN 'cliente.cancelamento' THEN 'rxsync.retencao' WHEN 'cliente.parou' THEN 'rxsync.retencao'
      WHEN 'cobranca.atrasada' THEN 'rxsync.cobranca'
      -- O primeiro pagamento só para o texto do fim do teste (DEC-531).
      WHEN 'cliente.pagou' THEN 'rxsync.textos_fixos'
      -- O teste de abertura (DEC-532): a vez que ela mesma abre no go-live; nenhum evento chega com este tipo.
      WHEN 'teste.abertura' THEN 'rxsync.teste_abertura' END
  END;
$fn$;
REVOKE ALL ON FUNCTION ml.api_touch_point(text, text) FROM PUBLIC;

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
           WHEN r.texto_fixo = 'conta_sem_whatsapp' AND (p_corpo->>'etapa' IN ('No ar', 'Suspensa', 'Congelada', 'Teste encerrado') OR p_corpo->'whatsapp_conectado' = 'true'::jsonb) THEN 'ja_voltou'
           WHEN r.texto_fixo = 'conta_sem_whatsapp' AND NOT (p_corpo->>'etapa' IN ('Em teste', 'Em implantação') AND p_corpo->'whatsapp_conectado' = 'false'::jsonb) THEN 'sem_resposta'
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
  IF v_tipo = 'cobranca.atrasada' AND NOT v_det ? 'link_pagamento' THEN RETURN 'sem_link'; END IF;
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
  v_comeca := CASE WHEN v_tipo = 'cliente.golive' THEN v_em + interval '3 days' ELSE now() END;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, detalhe)
  VALUES (k.id, k.marca, v_tipo, v_em, v_comeca, v_comeca, v_det)
  ON CONFLICT DO NOTHING
  RETURNING id INTO v_id;
  IF v_tipo = 'cliente.golive' THEN PERFORM ml.abrir_teste_de_abertura(k.id, e); END IF;
  RETURN CASE WHEN v_id IS NULL THEN 'caso_ja_aberto' ELSE 'caso_aberto' END;
END
$fn$;
REVOKE ALL ON FUNCTION ml.api_evento_do_cliente(ml.api_eventos) FROM PUBLIC;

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
    RETURN NEW;
  END IF;
  IF NEW.marca <> 'rxsync' THEN RETURN NEW; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = NEW.contato_id;
  -- O número da assistente da clínica: quem responde é ela. Só a resposta ao chat do site segue.
  IF NEW.gatilho <> 'chat.iniciado' AND EXISTS (SELECT 1 FROM ml.contatos x WHERE x.marca = NEW.marca AND x.numero_hmac = k.numero_hmac AND x.numero_da_assistente_em IS NOT NULL) THEN
    RETURN NULL;
  END IF;
  -- O teste de abertura já nasce marcado, com a hora dele (DEC-532).
  IF NEW.gatilho = 'teste.abertura' THEN RETURN NEW; END IF;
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
    IF x.texto_fixo IN ('conta_sem_whatsapp', 'teste_acabando', 'abertura')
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

CREATE OR REPLACE FUNCTION ml.resumo_do_dia(p_dia date)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH dia AS (
    SELECT (p_dia::timestamp AT TIME ZONE 'America/Sao_Paulo') AS de,
           ((p_dia + 1)::timestamp AT TIME ZONE 'America/Sao_Paulo') AS ate),
  site AS (
    SELECT o.marca, o.evento, count(DISTINCT o.contato_id) AS n
    FROM ml.origens_do_contato o, dia d WHERE o.em >= d.de AND o.em < d.ate GROUP BY o.marca, o.evento),
  -- Cada pessoa conta uma vez no total, mesmo que tenha passado pela ficha e pelo formulário no mesmo dia.
  site_total AS (
    SELECT o.marca, count(DISTINCT o.contato_id) AS n
    FROM ml.origens_do_contato o, dia d WHERE o.em >= d.de AND o.em < d.ate GROUP BY o.marca),
  -- A empresa abordada pela primeira vez hoje: a primeira mensagem dela a esse contato saiu hoje.
  abordados AS (
    SELECT ml.marca_do_contato(m.contato_id) AS marca, count(DISTINCT m.contato_id) AS n
    FROM ml.mensagens m, dia d
    WHERE m.direcao = 'saida' AND m.estado = 'enviada' AND m.enviada_em >= d.de AND m.enviada_em < d.ate AND m.lote_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens a WHERE a.contato_id = m.contato_id AND a.direcao = 'saida'
                      AND a.estado = 'enviada' AND a.enviada_em < d.de)
    GROUP BY 1),
  retomadas AS (
    SELECT r.marca, count(*) AS n FROM ml.retomadas r, dia d WHERE r.criada_em >= d.de AND r.criada_em < d.ate
      AND NOT ml.caso_de_cliente(r.gatilho) AND r.gatilho NOT IN ('ficha.concluida', 'chat.iniciado') GROUP BY 1),  -- as boas-vindas e o chat não são retomada (DEC-276, DEC-284)
  -- Os casos das clínicas que pararam hoje pela resposta da RXSync (Q-163, DEC-441): só o número.
  parados_pelo_estado AS (
    SELECT r.marca, count(*) AS n FROM ml.retomadas r, dia d WHERE r.acabou_em >= d.de AND r.acabou_em < d.ate
      AND r.estado_rxsync IN ('ja_tem', 'ja_saiu', 'ja_pagou', 'ja_voltou') GROUP BY 1),
  -- As clínicas que só têm o número da assistente (DEC-531, DEC-532): o texto não saiu, e só a conta vai ao Jean.
  so_assistente AS (
    SELECT e.marca, count(*) AS n FROM ml.api_eventos e, dia d
    WHERE e.motivo = 'so_numero_da_assistente' AND e.trabalhado_em >= d.de AND e.trabalhado_em < d.ate GROUP BY 1),
  reunioes AS (
    SELECT ml.marca_do_contato(r.contato_id) AS marca, count(*) AS n
    FROM ml.reservas r, dia d WHERE r.criada_em >= d.de AND r.criada_em < d.ate AND r.estado IN ('esperando', 'confirmada')
    GROUP BY 1),
  -- As perguntas que esperam o Jean agora, de qualquer dia.
  perguntas AS (
    SELECT ml.marca_do_contato(e.contato_id) AS marca, count(*) AS n
    FROM ml.escaladas e WHERE e.tipo = 'pergunta' AND e.estado = 'esperando' GROUP BY 1),
  seguradas AS (
    SELECT ml.marca_do_contato(m.contato_id) AS marca, count(*) AS n
    FROM ml.mensagens m, dia d
    -- Só o que a conferência segurou: sem as partes que seguiram a primeira e sem a falha de envio.
    WHERE m.direcao = 'saida' AND m.estado = 'retida' AND m.contato_id IS NOT NULL AND m.criada_em >= d.de AND m.criada_em < d.ate
      AND COALESCE(m.motivo, '') NOT IN ('parte_retida', 'falha_no_envio', 'envio_incerto')
    GROUP BY 1),
  pausadas AS (
    SELECT COALESCE(mi.marca, f.negocio, 'jean') AS marca, count(*) AS n
    FROM ml.missoes mi LEFT JOIN ml.frentes f ON f.id = mi.frente_id
    WHERE mi.estado = 'pausada'
      AND EXISTS (SELECT 1 FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
                  WHERE k.missao_id = mi.id AND m.estado = 'na_fila')
    GROUP BY 1)
  SELECT jsonb_build_object(
    'dia', to_char(p_dia, 'YYYY-MM-DD'),
    'marcas', COALESCE((
      SELECT jsonb_agg(x.o ORDER BY x.ordem, x.o->>'marca') FROM (
        SELECT CASE mc.marca WHEN 'rxsync' THEN 1 WHEN 'avx' THEN 2 ELSE 3 END AS ordem,
          jsonb_build_object(
            'marca', mc.marca,
            'site', COALESCE((SELECT jsonb_object_agg(s.evento, s.n) FROM site s WHERE s.marca = mc.marca), '{}'::jsonb),
            'site_total', COALESCE((SELECT n FROM site_total WHERE marca = mc.marca), 0),
            'abordados', COALESCE((SELECT n FROM abordados WHERE marca = mc.marca), 0),
            'retomadas', COALESCE((SELECT n FROM retomadas WHERE marca = mc.marca), 0),
            'parados_pelo_estado', COALESCE((SELECT n FROM parados_pelo_estado WHERE marca = mc.marca), 0),
            'so_assistente', COALESCE((SELECT n FROM so_assistente WHERE marca = mc.marca), 0),
            'reunioes', COALESCE((SELECT n FROM reunioes WHERE marca = mc.marca), 0),
            'perguntas', COALESCE((SELECT n FROM perguntas WHERE marca = mc.marca), 0),
            'seguradas', COALESCE((SELECT n FROM seguradas WHERE marca = mc.marca), 0),
            'pausadas', COALESCE((SELECT n FROM pausadas WHERE marca = mc.marca), 0)) AS o
        FROM ml.marcas mc) x), '[]'::jsonb),
    -- As frentes da empresa que andaram hoje: alguma mensagem saiu numa missão dela (o relatório do 78 continua).
    'frentes', (SELECT count(DISTINCT mi.frente_id) FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id
                JOIN ml.missoes mi ON mi.id = k.missao_id, dia d
                WHERE mi.frente_id IS NOT NULL AND m.direcao = 'saida' AND m.estado = 'enviada'
                  AND m.enviada_em >= d.de AND m.enviada_em < d.ate));
$fn$;

COMMENT ON FUNCTION ml.resumo_do_dia(date) IS 'O resumo do dia (seção 7.10, DEC-262): por marca, só números (o site e onde, as abordadas, as retomadas, os casos das clínicas parados pela resposta da RXSync (DEC-441), as reuniões, as perguntas que esperam o Jean, as seguradas, as pausadas com mensagem esperando) e as frentes que andaram; nunca texto de conversa. As boas-vindas e o chat não contam como retomada (DEC-276, DEC-284).';
REVOKE ALL ON FUNCTION ml.resumo_do_dia(date) FROM PUBLIC;
