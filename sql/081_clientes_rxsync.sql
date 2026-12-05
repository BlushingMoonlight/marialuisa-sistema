-- 081_clientes_rxsync.sql — As clínicas do RXSync depois da ficha, do lado da Maria (seção 7.7 do plano
-- docs/planos/maria-funcionaria.md, o lado dela do PR 17; DEC-266; travas 84, 85 e 87). Tudo desligado: cada caso só
-- anda com o touch point dele ligado (rxsync.onboarding, rxsync.teste_acabando, rxsync.whatsapp_caiu, rxsync.checkin,
-- rxsync.retencao, rxsync.cobranca) e com o rxsync.conhecimento ligado. O RXSync ainda não manda estes eventos (o PR
-- 17 de lá); quando mandar, eles chegam desligados e ficam só com o id.
--
-- Quem usa: o 93 (ml.api_trabalhar_eventos, que chama a ml.api_evento_do_cliente), o 61 (ml.retomadas_a_fazer, que
--   também traz os casos das clínicas) e o 21 no modo "retomada" (ml.contexto_da_retomada e ml.gravar_retomada).
-- Pode rodar de novo: sim. ADD COLUMN IF NOT EXISTS, DROP CONSTRAINT IF EXISTS antes de cada ADD CONSTRAINT, DROP INDEX
--   IF EXISTS antes do índice novo e CREATE OR REPLACE.
-- O que é:
--   - ml.retomadas ganha os casos das clínicas: o gatilho aceita os 7 eventos da seção 7.7, o detalhe guarda só os campos
--     fixos de cada evento (nunca texto da clínica nem dado de paciente, trava 84), e a vez guarda quando saiu a última.
--     Uma aberta por contato e por gatilho (a da ficha continua uma por contato, pela ml.abrir_retomada).
--   - ml.caso_de_cliente, ml.touch_point_da_retomada, ml.detalhe_do_caso: o que é caso de clínica, o touch point de
--     cada um e os campos que ficam.
--   - ml.api_evento_do_cliente: o evento vira o caso, só para o WhatsApp do dono (o evento diz "dados.contato":
--     "dono"; sem isso, nada, trava 84), no contato da clínica na marca (a mesma pessoa, trava 73) ou na missão
--     permanente, com a origem "cliente" e a base legal do contrato. O whatsapp.voltou fecha o caso da queda.
--   - ml.texto_da_cobranca: o texto do modelo "cobranca-atrasada" do conhecimento da marca, com o link e os dias do
--     evento; o link só com o endereço de um link do próprio arquivo (o oficial). Sem o texto, nada sai (trava 85).
--   - ml.retomadas_a_fazer (a do 077): o ritmo e o prazo de cada caso; a cobrança vai à fila sem a IA, pelo texto
--     aprovado; os avisos ao Jean (o cancelamento, o "parou de usar", a cobrança e o WhatsApp que não voltou).
--   - ml.retomada_vale e ml.contexto_da_retomada (as do 077): o caso da clínica com o manual de clientes.
--   - ml.conhecimento_da_conversa (a do 075): na conversa com a clínica cliente, o manual de clientes no lugar do de
--     vendas.
--   - ml.api_trabalhar_eventos (a do 077) e ml.resumo_do_dia (a do 079): os eventos das clínicas e a contagem das
--     retomadas sem os casos das clínicas.
-- Muda dado: só marca como construídos (e desligados) os 6 touch points das clínicas. Nada é apagado.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. Os casos das clínicas na tabela da retomada
-- ---------------------------------------------------------------------------------------------------------------

ALTER TABLE ml.retomadas DROP CONSTRAINT IF EXISTS retomadas_gatilho_check;
ALTER TABLE ml.retomadas ADD CONSTRAINT retomadas_gatilho_check CHECK (gatilho IN (
  'ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido',
  'onboarding.parado', 'teste.acabando', 'whatsapp.caiu', 'cliente.golive', 'cliente.cancelamento', 'cliente.parou',
  'cobranca.atrasada'));
ALTER TABLE ml.retomadas DROP CONSTRAINT IF EXISTS retomadas_motivo_check;
ALTER TABLE ml.retomadas ADD CONSTRAINT retomadas_motivo_check CHECK (motivo IN (
  'concluiu', 'respondeu', 'saiu', 'reuniao', 'prazo', 'tres_contatos', 'desligada', 'resolvido', 'sem_texto'));
ALTER TABLE ml.retomadas ADD COLUMN IF NOT EXISTS detalhe jsonb NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE ml.retomadas ADD COLUMN IF NOT EXISTS ultima_vez_em timestamptz;
DROP INDEX IF EXISTS ml.retomadas_uma_aberta;
CREATE UNIQUE INDEX IF NOT EXISTS retomadas_uma_aberta_por_gatilho ON ml.retomadas (contato_id, gatilho)
  WHERE estado IN ('esperando', 'ativa');
-- A retomada do site continua uma só aberta por contato, no banco (trava 75).
CREATE UNIQUE INDEX IF NOT EXISTS retomadas_site_uma_aberta ON ml.retomadas (contato_id)
  WHERE estado IN ('esperando', 'ativa') AND gatilho IN ('ficha.iniciada', 'formulario.enviado', 'mini_teste.concluido');
COMMENT ON TABLE  ml.retomadas IS 'A retomada de quem parou no meio (seção 7.6 do plano, trava 75, DEC-260) e os casos das clínicas clientes do RXSync (seção 7.7, travas 84 e 85, DEC-266): cada um com o seu ritmo e o seu prazo; para na resposta (menos o check-in), no "pare", no prazo e com o touch point desligado.';
COMMENT ON COLUMN ml.retomadas.gatilho IS 'O evento que abriu: a ficha iniciada, o formulário ou o mini teste (a retomada); o onboarding parado, o teste acabando, o WhatsApp que caiu, o go-live (o check-in), o cancelamento, o "parou de usar" ou a cobrança atrasada (os casos das clínicas, DEC-266).';
COMMENT ON COLUMN ml.retomadas.motivo IS 'Por que acabou: concluiu, respondeu, saiu, reuniao, prazo, tres_contatos (as vezes do caso acabaram), desligada, resolvido (o WhatsApp voltou) ou sem_texto (a cobrança sem o texto aprovado).';
COMMENT ON COLUMN ml.retomadas.detalhe IS 'Os campos fixos do evento da clínica (a etapa, os dias, a data do fim do teste, o motivo escolhido numa lista, o link de pagamento); nunca o texto da clínica nem dado de paciente (trava 84, DEC-266). Vazio na retomada.';
COMMENT ON COLUMN ml.retomadas.ultima_vez_em IS 'Quando a última vez saiu (o check-in do 30º dia não para porque a clínica respondeu ao do 3º).';

ALTER TABLE ml.contatos DROP CONSTRAINT IF EXISTS contatos_origem_check;
ALTER TABLE ml.contatos ADD CONSTRAINT contatos_origem_check
  CHECK (origem IN ('pesquisa','indicacao_jean','convite_pesquisa','convite_jean','procurou_o_jean','indicacao_terceiro',
                    'indicacao_empresa','site','cliente'));
COMMENT ON COLUMN ml.contatos.origem IS 'De onde veio: pesquisa, indicacao_jean, convite_pesquisa, convite_jean, procurou_o_jean (escreveu para o número dela, na secretária), indicacao_terceiro (escreveu dizendo que alguém indicou, DEC-141), indicacao_empresa (a empresa da prospecção indicou quem decide; só recebe com o ok do Jean ao lote, DEC-196), site (deixou o telefone no site de uma marca, pelo evento da API, DEC-260) ou cliente (o dono de uma clínica cliente do RXSync, pelo evento da API, DEC-266). Fora a indicacao_empresa, nunca de uma conversa (travas 9, 21 e 55).';

-- Os touch points dos casos ficam construídos, e desligados: cada um liga pelo Jean, um por vez (seção 10 do plano).
-- O rxsync.indicacao não: o programa de indicação é do PR 17c.
UPDATE ml.touch_points SET construido = true
WHERE nome IN ('rxsync.onboarding', 'rxsync.teste_acabando', 'rxsync.whatsapp_caiu', 'rxsync.checkin', 'rxsync.retencao', 'rxsync.cobranca')
  AND NOT construido;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. O que é caso de clínica, o touch point e os campos que ficam
-- ---------------------------------------------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION ml.caso_de_cliente(p_gatilho text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(p_gatilho IN ('onboarding.parado', 'teste.acabando', 'whatsapp.caiu', 'cliente.golive', 'cliente.cancelamento',
                                'cliente.parou', 'cobranca.atrasada'), false);
$fn$;
COMMENT ON FUNCTION ml.caso_de_cliente(text) IS 'Se o gatilho é um caso de clínica cliente do RXSync (seção 7.7, DEC-266), e não a retomada do site.';
REVOKE ALL ON FUNCTION ml.caso_de_cliente(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.touch_point_da_retomada(p_marca text, p_gatilho text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN ml.caso_de_cliente(p_gatilho) THEN ml.api_touch_point(p_marca, p_gatilho) ELSE p_marca || '.retomada' END;
$fn$;
COMMENT ON FUNCTION ml.touch_point_da_retomada(text, text) IS 'O touch point que liga a vez: o <marca>.retomada na retomada; o do evento no caso da clínica (DEC-266, trava 87).';
REVOKE ALL ON FUNCTION ml.touch_point_da_retomada(text, text) FROM PUBLIC;

-- Os dois ligados: o do caso e o conhecimento da marca (a conversa da clínica usa o manual de clientes por ele).
CREATE OR REPLACE FUNCTION ml.retomada_ligada(p_marca text, p_gatilho text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.touch_point_ligado(ml.touch_point_da_retomada(p_marca, p_gatilho))
         AND (NOT ml.caso_de_cliente(p_gatilho) OR ml.touch_point_ligado(p_marca || '.conhecimento'));
$fn$;
COMMENT ON FUNCTION ml.retomada_ligada(text, text) IS 'Se a vez pode andar: o touch point dela ligado e, no caso da clínica, também o <marca>.conhecimento (DEC-266).';
REVOKE ALL ON FUNCTION ml.retomada_ligada(text, text) FROM PUBLIC;

-- Só os campos fixos de cada evento, conferidos: nenhum texto livre da clínica, nenhum dado de paciente (trava 84).
CREATE OR REPLACE FUNCTION ml.detalhe_do_caso(p_tipo text, p_dados jsonb)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE d jsonb := CASE WHEN jsonb_typeof(p_dados) = 'object' THEN p_dados ELSE '{}'::jsonb END; v jsonb := '{}'::jsonb;
  v_n text;
BEGIN
  -- Os dias (parado, sem uso, de atraso): um número inteiro pequeno.
  FOREACH v_n IN ARRAY ARRAY['dias_parado', 'dias_sem_uso', 'dias'] LOOP
    IF (d->>v_n) ~ '^[0-9]{1,3}$' THEN v := v || jsonb_build_object(v_n, (d->>v_n)::integer); END IF;
  END LOOP;
  -- A etapa do onboarding, o plano e o motivo escolhido numa lista: palavras curtas, sem número nem pontuação.
  FOREACH v_n IN ARRAY ARRAY['etapa', 'plano', 'motivo_escolhido'] LOOP
    IF (d->>v_n) ~ '^[a-z_]{1,40}$' THEN v := v || jsonb_build_object(v_n, d->>v_n); END IF;
  END LOOP;
  -- As datas: só a data, no formato do envelope.
  FOREACH v_n IN ARRAY ARRAY['termina_em', 'golive_em', 'caiu_em'] LOOP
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
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.detalhe_do_caso(text, jsonb) IS 'Os campos fixos do evento da clínica que ficam no caso: os dias, a etapa, o plano, o motivo escolhido, as datas e o link de pagamento; o resto do "dados" nunca entra (trava 84, DEC-266).';
REVOKE ALL ON FUNCTION ml.detalhe_do_caso(text, jsonb) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. A abertura (a retomada, como no 077, e o caso da clínica)
-- ---------------------------------------------------------------------------------------------------------------

-- A do 077: na retomada, uma aberta por contato (a que já está aberta vale); o índice novo é por gatilho.
-- A ficha concluída para só a retomada do site, nunca um caso da clínica (o onboarding, a cobrança, o check-in).
CREATE OR REPLACE FUNCTION ml.parar_retomada(p_contato bigint, p_motivo text)
RETURNS integer
LANGUAGE sql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH x AS (UPDATE ml.retomadas SET estado = 'parada', motivo = p_motivo, acabou_em = now()
             WHERE contato_id = p_contato AND estado IN ('esperando', 'ativa') AND NOT ml.caso_de_cliente(gatilho) RETURNING 1)
  SELECT count(*)::integer FROM x;
$fn$;
COMMENT ON FUNCTION ml.parar_retomada(bigint, text) IS 'Para a retomada do site aberta do contato (a ficha concluída, DEC-260); os casos das clínicas continuam (DEC-266).';
REVOKE ALL ON FUNCTION ml.parar_retomada(bigint, text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.abrir_retomada(p_contato bigint, p_gatilho text, p_evento_em timestamptz)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_em timestamptz := LEAST(COALESCE(p_evento_em, now()), now()); v_comeca timestamptz; v_id bigint;
BEGIN
  IF ml.caso_de_cliente(p_gatilho) THEN RETURN NULL; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato;
  IF NOT FOUND OR k.marca NOT IN ('rxsync', 'avx') OR k.numero IS NULL THEN RETURN NULL; END IF;
  -- O evento velho (mais de 5 dias) não abre nada: o prazo já passou.
  IF v_em < now() - interval '5 days' THEN RETURN NULL; END IF;
  SELECT id INTO v_id FROM ml.retomadas WHERE contato_id = k.id AND estado IN ('esperando', 'ativa') AND NOT ml.caso_de_cliente(gatilho);
  IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  v_comeca := CASE WHEN p_gatilho = 'ficha.iniciada' THEN v_em + interval '30 minutes' ELSE v_em END;
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em)
  VALUES (k.id, k.marca, p_gatilho, v_em, v_comeca, v_comeca + interval '1 hour')
  ON CONFLICT DO NOTHING
  RETURNING id INTO v_id;
  RETURN v_id;
END
$fn$;
COMMENT ON FUNCTION ml.abrir_retomada(bigint, text, timestamptz) IS 'O 93: abre a retomada do contato pelo evento do site (seção 7.6, trava 75, DEC-260); a que já está aberta vale; nunca um caso de clínica (DEC-266).';
REVOKE ALL ON FUNCTION ml.abrir_retomada(bigint, text, timestamptz) FROM PUBLIC;

-- O evento da clínica cliente: o caso, no contato do dono (trava 84). O whatsapp.voltou fecha a queda.
CREATE OR REPLACE FUNCTION ml.api_evento_do_cliente(e ml.api_eventos)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; v_missao bigint; v_tel text; v_num text; v_nome text; v_em timestamptz; v_comeca timestamptz;
  v_tipo text := e.tipo; v_det jsonb; v_id bigint; n integer;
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
  IF NOT ml.caso_de_cliente(v_tipo) THEN RETURN 'sem_trabalho_construido'; END IF;
  IF NOT ml.retomada_ligada(e.marca, v_tipo) THEN RETURN 'caso_desligado'; END IF;
  -- Só o WhatsApp que o dono deu para falar com a RXSync; nunca o número que a assistente da clínica atende (trava 84).
  IF e.corpo->'dados'->>'contato' IS DISTINCT FROM 'dono' THEN RETURN 'sem_dono'; END IF;
  v_tel := e.corpo->'pessoa'->>'telefone';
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
      ref_externa = COALESCE(ref_externa, e.ref_externa)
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
  RETURN CASE WHEN v_id IS NULL THEN 'caso_ja_aberto' ELSE 'caso_aberto' END;
END
$fn$;
COMMENT ON FUNCTION ml.api_evento_do_cliente(ml.api_eventos) IS 'Workflow 93: o evento da clínica cliente do RXSync vira o caso (seção 7.7, DEC-266), só com o touch point dele e o rxsync.conhecimento ligados, só para o WhatsApp do dono (trava 84), com os campos fixos; o whatsapp.voltou fecha a queda.';
REVOKE ALL ON FUNCTION ml.api_evento_do_cliente(ml.api_eventos) FROM PUBLIC;

-- A do 077, com os eventos das clínicas.
CREATE OR REPLACE FUNCTION ml.api_trabalhar_eventos()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.api_eventos; v_motivo text; v_feitos integer := 0; v_jean integer := 0; v_apagados integer;
BEGIN
  FOR e IN SELECT * FROM ml.api_eventos WHERE estado = 'a_trabalhar' ORDER BY id LIMIT 50 FOR UPDATE SKIP LOCKED LOOP
    IF e.tipo = 'pessoa.esquecer' THEN
      v_motivo := ml.api_esquecer_pessoa(e.marca, e.ref_externa, e.telefone_hmac);
    ELSIF e.marca = 'teste' THEN
      v_motivo := 'registrado';
    ELSIF e.tipo IN ('ficha.iniciada', 'ficha.concluida', 'formulario.enviado', 'mini_teste.concluido') THEN
      v_motivo := ml.api_evento_da_pessoa(e);
    ELSIF ml.caso_de_cliente(e.tipo) OR e.tipo = 'whatsapp.voltou' THEN
      v_motivo := ml.api_evento_do_cliente(e);
    ELSE
      v_motivo := 'sem_trabalho_construido';
    END IF;
    UPDATE ml.api_eventos SET estado = CASE WHEN v_motivo = 'esquecer_recusado' THEN 'precisa_do_jean' ELSE 'trabalhado' END,
      motivo = v_motivo, trabalhado_em = now(), corpo = NULL,
      -- O esquecer recusado guarda quem é, para o Jean refazer; o resto perde o que identifica a pessoa.
      ref_externa = CASE WHEN v_motivo = 'esquecer_recusado' THEN e.ref_externa END,
      telefone_hmac = CASE WHEN v_motivo = 'esquecer_recusado' THEN e.telefone_hmac END
    WHERE id = e.id;
    IF v_motivo = 'esquecer_recusado' THEN v_jean := v_jean + 1; ELSE v_feitos := v_feitos + 1; END IF;
  END LOOP;
  DELETE FROM ml.api_eventos WHERE recebido_em < now() - interval '30 days';
  GET DIAGNOSTICS v_apagados = ROW_COUNT;
  RETURN jsonb_build_object('trabalhados', v_feitos, 'precisa_do_jean', v_jean, 'apagados', v_apagados);
END
$fn$;
COMMENT ON FUNCTION ml.api_trabalhar_eventos() IS 'Workflow 93: trabalha os eventos guardados inteiros: o pessoa.esquecer; com o <marca>.retomada ligado, a ficha, o formulário e o mini teste (ml.api_evento_da_pessoa, DEC-260); e os eventos das clínicas clientes do RXSync (ml.api_evento_do_cliente, DEC-266); tira o corpo no fim e apaga o evento com mais de 30 dias (DEC-256).';
REVOKE ALL ON FUNCTION ml.api_trabalhar_eventos() FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. A cobrança: só o texto aprovado (trava 85)
-- ---------------------------------------------------------------------------------------------------------------

-- O texto do modelo "cobranca-atrasada" do conhecimento atual da marca (a linha "- texto:"), com {{link}} e {{dias}}
-- trocados pelos do evento. O link só sai com o endereço (o domínio) de um link do próprio arquivo: o oficial.
CREATE OR REPLACE FUNCTION ml.texto_da_cobranca(p_marca text, p_detalhe jsonb)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.conhecimento; v_secao text; v_txt text; v_link text := p_detalhe->>'link_pagamento'; v_host text;
BEGIN
  SELECT * INTO c FROM ml.conhecimento x WHERE x.marca = p_marca AND x.atual;
  IF NOT FOUND OR v_link IS NULL THEN RETURN NULL; END IF;
  v_secao := split_part(split_part(E'\n' || c.arquivo, E'\n## Os modelos de mensagem', 2), E'\n## ', 1);
  v_secao := split_part(split_part(v_secao, E'\n### cobranca-atrasada', 2), E'\n### ', 1);
  -- O modelo precisa estar marcado alto risco (só muda por PR travado, com o ok do Jean).
  IF v_secao !~ '\n- risco: alto\s*(\n|$)' THEN RETURN NULL; END IF;
  v_txt := btrim(substring(v_secao from '\n- texto: ([^\n]+)'));
  IF v_txt IS NULL OR v_txt = '' OR strpos(v_txt, '{{link}}') = 0 THEN RETURN NULL; END IF;
  -- O endereço do link é o da linha "- link:" da própria seção (o pagamento oficial), e não qualquer link do arquivo.
  v_host := lower(substring(v_link from '^https://(?:www\.)?([^/?#]+)'));
  IF v_host IS NULL OR v_host IS DISTINCT FROM lower(substring(v_secao from '\n- link: https://(?:www\.)?([^/?#\s]+)')) THEN
    RETURN NULL;
  END IF;
  v_txt := replace(v_txt, '{{link}}', v_link);
  IF strpos(v_txt, '{{dias}}') > 0 THEN
    IF NOT p_detalhe ? 'dias' THEN RETURN NULL; END IF;
    v_txt := replace(v_txt, '{{dias}}', p_detalhe->>'dias');
  END IF;
  -- Nenhum outro marcador fica no texto.
  IF v_txt ~ '\{\{' THEN RETURN NULL; END IF;
  RETURN left(v_txt, 1000);
END
$fn$;
COMMENT ON FUNCTION ml.texto_da_cobranca(text, jsonb) IS 'A cobrança atrasada: só o texto do modelo de alto risco do conhecimento da marca, com o link e os dias do evento; o link só com o endereço da linha "- link:" da seção; senão, nulo e nada sai (trava 85, DEC-266).';
REVOKE ALL ON FUNCTION ml.texto_da_cobranca(text, jsonb) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. O 61: o ritmo, o prazo e os avisos de cada caso
-- ---------------------------------------------------------------------------------------------------------------

-- Quantas vezes cada caso tem e até quando vale (seção 7.7): a retomada e o onboarding, 3 vezes em 5 dias; o WhatsApp
-- que caiu, 2 (na queda e 1 hora depois) em 1 dia; o check-in, 2 (o 3º e o 30º dia) em 31 dias; os outros, 1 em 2 dias.
CREATE OR REPLACE FUNCTION ml.vezes_do_caso(p_gatilho text)
RETURNS smallint
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT (CASE WHEN NOT ml.caso_de_cliente(p_gatilho) OR p_gatilho = 'onboarding.parado' THEN 3
               WHEN p_gatilho IN ('whatsapp.caiu', 'cliente.golive') THEN 2 ELSE 1 END)::smallint;
$fn$;
COMMENT ON FUNCTION ml.vezes_do_caso(text) IS 'Quantas vezes a retomada ou o caso da clínica pode escrever (DEC-260, DEC-266).';
REVOKE ALL ON FUNCTION ml.vezes_do_caso(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.prazo_do_caso(p_gatilho text)
RETURNS interval
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE WHEN NOT ml.caso_de_cliente(p_gatilho) OR p_gatilho = 'onboarding.parado' THEN interval '5 days'
              WHEN p_gatilho = 'whatsapp.caiu' THEN interval '1 day'
              WHEN p_gatilho = 'cliente.golive' THEN interval '31 days'
              ELSE interval '2 days' END;
$fn$;
COMMENT ON FUNCTION ml.prazo_do_caso(text) IS 'Até quando a retomada ou o caso da clínica vale, contado do evento (DEC-260, DEC-266).';
REVOKE ALL ON FUNCTION ml.prazo_do_caso(text) FROM PUBLIC;

-- A do 077, com os casos das clínicas. O aviso ao Jean no começo: a retomada, o cancelamento e o "parou de usar"; a
-- cobrança, quando vai à fila (ou quando não pode ir, sem o texto); o WhatsApp que caiu, quando não voltou depois da
-- 2ª vez. Os outros casos começam sem aviso e entram no resumo do dia.
CREATE OR REPLACE FUNCTION ml.retomadas_a_fazer(p_limite integer)
RETURNS TABLE (retomada_id bigint, acao text, contato_id bigint, missao_id bigint, detalhe text)
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
#variable_conflict use_column
DECLARE g ml.estado_geral; x record; v_txt text; v_fila bigint;
BEGIN
  -- O que para: quem saiu (o "pare" vale para todas as marcas, trava 1), foi esquecido, respondeu depois do evento (menos
  -- o check-in, que continua até o 30º dia), tem reunião (a retomada), passou do prazo, ou o touch point desligou.
  -- A clínica que quer cancelar ou parou de usar e respondeu: o Jean é avisado (a conversa fica na "Ler conversa").
  FOR x IN
    WITH u AS (
  UPDATE ml.retomadas r SET estado = CASE WHEN s.motivo = 'prazo' THEN 'fim' ELSE 'parada' END, motivo = s.motivo, acabou_em = now()
  FROM (SELECT r2.id, CASE
          WHEN k.id IS NULL OR k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
            OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
            OR EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN 'saiu'
          WHEN r2.gatilho <> 'cliente.golive'
            AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada' AND m.criada_em >= r2.evento_em) THEN 'respondeu'
          WHEN NOT ml.caso_de_cliente(r2.gatilho)
            AND EXISTS (SELECT 1 FROM ml.reservas v WHERE v.contato_id = k.id AND (v.estado = 'confirmada' OR (v.estado = 'esperando' AND v.vence_em > now()))) THEN 'reuniao'
          WHEN now() > r2.evento_em + ml.prazo_do_caso(r2.gatilho) THEN 'prazo'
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
  -- O começo: o aviso ao Jean, na hora (fora da janela também; o contato espera a janela), nos casos que avisam.
  FOR x IN
    WITH c AS (
      SELECT r.id FROM ml.retomadas r
      WHERE r.estado = 'esperando' AND r.comeca_em <= now() AND ml.retomada_ligada(r.marca, r.gatilho)
      ORDER BY r.id FOR UPDATE SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET estado = 'ativa',
        avisada_em = CASE WHEN r.gatilho IN ('onboarding.parado', 'teste.acabando', 'whatsapp.caiu', 'cliente.golive', 'cobranca.atrasada')
                          THEN NULL ELSE now() END
      FROM c WHERE r.id = c.id
      RETURNING r.id, r.contato_id, r.marca, r.gatilho, r.detalhe, r.avisada_em
    )
    SELECT u.*, k.missao_id AS k_missao, k.nome AS k_nome, k.numero AS k_numero, k.ativo AS k_ativo
    FROM u JOIN ml.contatos k ON k.id = u.contato_id WHERE u.avisada_em IS NOT NULL ORDER BY u.id
  LOOP
    retomada_id := x.id; acao := 'aviso'; contato_id := x.contato_id; missao_id := x.k_missao;
    detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, NOT x.k_ativo, NULL)::text;
    RETURN NEXT;
  END LOOP;
  -- As vezes: na janela da missão e do contato, com o contato ativo (o número que conversa noutra marca espera), sem nada
  -- dele na fila nem pausa; a vez conta no momento em que sai daqui. A cobrança vai à fila aqui, sem a IA.
  FOR x IN
    WITH c AS (
      SELECT r.id FROM ml.retomadas r
        JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
      WHERE r.estado = 'ativa' AND r.passo < ml.vezes_do_caso(r.gatilho) AND r.proximo_em <= now()
        AND ml.retomada_ligada(r.marca, r.gatilho)
        AND k.ativo AND k.pausado_em IS NULL AND mi.estado = 'em_andamento'
        AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
        AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
        -- Uma vez por contato na rodada: a outra fica para a próxima (a primeira põe algo na fila).
        AND NOT EXISTS (SELECT 1 FROM ml.retomadas r3 WHERE r3.contato_id = r.contato_id AND r3.id <> r.id AND r3.estado = 'ativa'
                          AND r3.proximo_em <= now() AND (r3.proximo_em, r3.id) < (r.proximo_em, r.id)
                          AND r3.passo < ml.vezes_do_caso(r3.gatilho) AND ml.retomada_ligada(r3.marca, r3.gatilho))
      ORDER BY r.proximo_em, r.id LIMIT GREATEST(COALESCE(p_limite, 5), 0) FOR UPDATE OF r SKIP LOCKED
    ), u AS (
      UPDATE ml.retomadas r SET passo = r.passo + 1, ultima_vez_em = now(),
        estado = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.gatilho) THEN 'fim' ELSE r.estado END,
        motivo = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.gatilho) THEN 'tres_contatos' END,
        acabou_em = CASE WHEN r.passo + 1 >= ml.vezes_do_caso(r.gatilho) THEN now() END,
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
      END IF;
      acao := 'aviso';
      detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, v_txt IS NOT NULL)::text;
      RETURN NEXT;
      CONTINUE;
    END IF;
    acao := 'contato'; detalhe := NULL;
    RETURN NEXT;
    -- O WhatsApp que não voltou depois da 2ª vez: o aviso ao Jean, junto.
    IF x.gatilho = 'whatsapp.caiu' AND x.passo >= 2 THEN
      acao := 'aviso';
      detalhe := ml.detalhe_do_aviso(x.marca, x.gatilho, x.detalhe, x.k_nome, x.k_numero, false, NULL)::text;
      RETURN NEXT;
    END IF;
  END LOOP;
END
$fn$;
COMMENT ON FUNCTION ml.retomadas_a_fazer(integer) IS 'Workflow 61: para a retomada ou o caso que deve parar (sempre); com o touch point ligado, os avisos ao Jean e as vezes que saem agora, na janela: a retomada (até 3 em 5 dias, trava 75, DEC-260) e os casos das clínicas (seção 7.7, DEC-266), com a cobrança na fila pelo texto aprovado (trava 85).';
REVOKE ALL ON FUNCTION ml.retomadas_a_fazer(integer) FROM PUBLIC;

-- O detalhe do aviso ao Jean (o 30, evento "retomada"): de quem é (o primeiro nome e o final do número), o que houve e
-- os campos fixos; nunca o número inteiro nem texto da clínica.
CREATE OR REPLACE FUNCTION ml.detalhe_do_aviso(p_marca text, p_gatilho text, p_detalhe jsonb, p_nome text, p_numero text,
                                               p_espera boolean, p_cobranca_saiu boolean)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_strip_nulls(jsonb_build_object('marca', (SELECT m.nome FROM ml.marcas m WHERE m.marca = p_marca), 'gatilho', p_gatilho,
    'nome', left(COALESCE(split_part(ml.frase_limpa(p_nome, 60), ' ', 1), ''), 30),
    'final', right(regexp_replace(COALESCE(p_numero, ''), '[^0-9]', '', 'g'), 4),
    'espera', p_espera, 'cobranca_saiu', p_cobranca_saiu,
    'dias', p_detalhe->'dias', 'dias_sem_uso', p_detalhe->'dias_sem_uso', 'motivo_escolhido', p_detalhe->'motivo_escolhido'));
$fn$;
COMMENT ON FUNCTION ml.detalhe_do_aviso(text, text, jsonb, text, text, boolean, boolean) IS 'O detalhe do aviso da retomada e do caso da clínica ao Jean: o primeiro nome, o final do número, o gatilho e os campos fixos (DEC-260, DEC-266).';
REVOKE ALL ON FUNCTION ml.detalhe_do_aviso(text, text, jsonb, text, text, boolean, boolean) FROM PUBLIC;

-- A do 077: o touch point de cada caso; o check-in não para pela resposta ao 3º dia; a cobrança nunca vai à IA.
CREATE OR REPLACE FUNCTION ml.retomada_vale(p_retomada bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE((
    SELECT r.passo > 0 AND (r.estado = 'ativa' OR (r.estado = 'fim' AND r.motivo = 'tres_contatos'))
       AND r.gatilho <> 'cobranca.atrasada'
       AND COALESCE(r.acabou_em, now()) > now() - interval '2 hours'
       AND k.ativo AND k.estado <> 'saiu' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pausado_em IS NULL
       AND mi.estado = 'em_andamento' AND ml.retomada_ligada(r.marca, r.gatilho)
       -- No check-in, a resposta ao 3º dia não para o 30º: conta só a resposta depois da vez de agora.
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = k.id AND m.direcao = 'entrada'
                         AND m.criada_em >= CASE WHEN r.gatilho = 'cliente.golive' THEN COALESCE(r.ultima_vez_em, r.evento_em) ELSE r.evento_em END)
       AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
    FROM ml.retomadas r JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
    WHERE r.id = p_retomada), false);
$fn$;
COMMENT ON FUNCTION ml.retomada_vale(bigint) IS 'Se a vez da retomada ou do caso da clínica ainda vale para escrever: contada há pouco, sem resposta da pessoa (no check-in, depois da vez de agora), nada na fila, o contato ativo e o touch point ligado; nunca a cobrança, que não passa pela IA (DEC-260, DEC-266).';
REVOKE ALL ON FUNCTION ml.retomada_vale(bigint) FROM PUBLIC;

-- A do 077: o caso da clínica com o manual de clientes.
CREATE OR REPLACE FUNCTION ml.contexto_da_retomada(p_retomada bigint)
RETURNS jsonb
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.retomadas; k ml.contatos; mi ml.missoes; g ml.estado_geral; v_manual text;
BEGIN
  IF NOT ml.retomada_vale(p_retomada) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale'); END IF;
  SELECT * INTO r FROM ml.retomadas WHERE id = p_retomada;
  SELECT * INTO k FROM ml.contatos WHERE id = r.contato_id;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  -- O caso da clínica cliente: o manual de clientes e o do negócio, sem o de prospecção nem o de vendas (DEC-266).
  IF ml.caso_de_cliente(r.gatilho) THEN
    v_manual := COALESCE(ml.ler_manual('clientes_' || r.marca), '');
    IF btrim(v_manual) = '' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
    v_manual := v_manual || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || r.marca), '');
  ELSE
    v_manual := COALESCE(ml.ler_manual('prospeccao'), '') || COALESCE(E'\n\n' || ml.ler_manual('vendas'), '')
             || COALESCE(E'\n\n' || ml.ler_manual('negocio_' || r.marca), '');
  END IF;
  IF btrim(v_manual) = '' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_manual'); END IF;
  RETURN jsonb_build_object('ok', true, 'retomada_id', r.id, 'contato_id', k.id, 'missao_id', mi.id,
    'reserva', g.ia_reserva, 'parada', g.ia_parada, 'papel', 'prospeccao', 'negocio', r.marca,
    'depois_da_missao', false, 'ja_respondeu_depois', false, 'missao_encerrada', false,
    'retomada', jsonb_build_object('numero', r.passo, 'ultimo', r.passo >= ml.vezes_do_caso(r.gatilho), 'gatilho', r.gatilho,
      'marca', (SELECT m.nome FROM ml.marcas m WHERE m.marca = r.marca), 'quando', ml.horario_falado(r.evento_em),
      'cliente', ml.caso_de_cliente(r.gatilho), 'detalhe', r.detalhe,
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
COMMENT ON FUNCTION ml.contexto_da_retomada(bigint) IS 'Workflow 21, no modo "retomada": o manual, o briefing, a conversa (texto de terceiro) e a vez (o número, se é a última, o gatilho e quando); no caso da clínica cliente, o manual de clientes e os campos fixos do evento; nada, se a vez já não vale (DEC-260, DEC-266).';
REVOKE ALL ON FUNCTION ml.contexto_da_retomada(bigint) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 6. A conversa com a clínica cliente e o resumo
-- ---------------------------------------------------------------------------------------------------------------

-- A do 075: com a clínica cliente, o manual de clientes.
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
  -- Com a clínica cliente (DEC-266), o manual de clientes no lugar do de vendas.
  IF k.papel_negocio IN (2, 3) THEN
    v_manual := ml.ler_manual('negocio_' || k.marca);
    IF v_manual IS NOT NULL THEN
      v_manual := v_manual || COALESCE(E'\n\n' || CASE WHEN k.origem = 'cliente' THEN ml.ler_manual('clientes_' || k.marca)
                                                      ELSE ml.ler_manual('vendas') END, '');
    END IF;
  END IF;
  RETURN jsonb_build_object('marca', k.marca, 'nome', (SELECT m.nome FROM ml.marcas m WHERE m.marca = k.marca),
    'papel', k.papel_negocio, 'commit', c.commit_git, 'texto', btrim(v_txt, E'\n'), 'manual', v_manual);
END
$fn$;
COMMENT ON FUNCTION ml.conhecimento_da_conversa(bigint) IS 'Workflow 21: o conhecimento oficial da marca do contato (os preços da tabela no lugar dos marcadores, sem os modelos de mensagem) e, nos papéis 2 e 3, o manual do negócio com o de vendas ou, com a clínica cliente, o de clientes; nada com o <marca>.conhecimento desligado, sem arquivo ou no papel 1 (travas 82 e 87, DEC-258, DEC-266).';
REVOKE ALL ON FUNCTION ml.conhecimento_da_conversa(bigint) FROM PUBLIC;

-- A do 079: as retomadas contadas sem os casos das clínicas.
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
      AND NOT ml.caso_de_cliente(r.gatilho) GROUP BY 1),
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
COMMENT ON FUNCTION ml.resumo_do_dia(date) IS 'O resumo do dia (seção 7.10, DEC-262): por marca, só números (o site e onde, as abordadas, as retomadas, as reuniões, as perguntas que esperam o Jean, as seguradas, as pausadas com mensagem esperando) e as frentes que andaram; nunca texto de conversa.';
REVOKE ALL ON FUNCTION ml.resumo_do_dia(date) FROM PUBLIC;
