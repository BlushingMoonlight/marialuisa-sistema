-- 087_mensagem_pedida.sql — A mensagem que o negócio pede (o tipo mensagem.pedido da API, seção 8.4 do plano), construída
-- e desligada: só o texto de um modelo do arquivo oficial da marca, só a quem já conversa com ela, na janela (DEC-274).
--
-- Quem usa: o workflow 93 (pela ml.api_trabalhar_eventos, que guarda o pedido e, a cada minuto, põe na fila o que pode
--   sair); o 22 manda, com as conferências de sempre (a conferência de saída, a de venda e a trava 35).
-- Pode rodar de novo: sim. CREATE TABLE IF NOT EXISTS e CREATE OR REPLACE; o UPDATE só marca os touch points construídos.
-- O que é:
--   - ml.mensagens_pedidas: o pedido guardado (a marca, o contato, o nome do modelo), até sair ou parar; apagado com 30 dias.
--   - ml.texto_do_modelo(marca, modelo): o texto da linha "- texto:" da seção "### <modelo>" dos modelos de mensagem do
--     arquivo atual da marca; nunca o de alto risco (a cobrança tem o caminho dela, trava 85) nem com marcador sobrando.
--   - ml.api_mensagem_pedida(evento): com o <marca>.mensagem_pedido ligado, guarda o pedido de quem já conversa com ela
--     na marca (o contato numa missão em andamento que já escreveu a ela), sem o "pare", sem a lista do Jean, sem o
--     mesmo modelo à mesma pessoa em 7 dias.
--   - ml.mensagens_pedidas_a_enfileirar(): a cada minuto, o pedido que pode sair vai à fila: na janela da missão e do
--     contato, com o contato ativo, sem nada dele na fila; o de mais de 2 dias, o desligado (o da mensagem pedida, o do
--     conhecimento, o "parar tudo") e o de quem saiu param.
--   - ml.api_trabalhar_eventos: a do 082, com o mensagem.pedido.
-- Apaga dado: não (só o pedido com mais de 30 dias, que esta tabela nova guarda).
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. O pedido guardado
-- ---------------------------------------------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS ml.mensagens_pedidas (
  id           bigserial PRIMARY KEY,
  marca        text NOT NULL REFERENCES ml.marcas (marca),
  contato_id   bigint NOT NULL REFERENCES ml.contatos (id) ON DELETE CASCADE,
  modelo       text NOT NULL CHECK (modelo ~ '^[a-z0-9][a-z0-9-]{0,39}$'),
  recebida_em  timestamptz NOT NULL DEFAULT now(),
  estado       text NOT NULL DEFAULT 'esperando' CHECK (estado IN ('esperando', 'na_fila', 'parada')),
  motivo       text CHECK (motivo IN ('prazo', 'desligada', 'saiu', 'sem_texto')),
  mensagem_id  bigint,
  acabou_em    timestamptz
);
CREATE UNIQUE INDEX IF NOT EXISTS mensagens_pedidas_uma_esperando ON ml.mensagens_pedidas (contato_id, modelo) WHERE estado = 'esperando';
CREATE INDEX IF NOT EXISTS mensagens_pedidas_esperando ON ml.mensagens_pedidas (id) WHERE estado = 'esperando';
COMMENT ON TABLE  ml.mensagens_pedidas IS 'A mensagem que o negócio pediu pela API (mensagem.pedido, DEC-274): o nome do modelo do arquivo oficial e a quem; nunca o texto do negócio. Apagada com 30 dias.';
COMMENT ON COLUMN ml.mensagens_pedidas.marca IS 'A marca que pediu (a da chave da API).';
COMMENT ON COLUMN ml.mensagens_pedidas.contato_id IS 'O contato da marca que já conversa com ela.';
COMMENT ON COLUMN ml.mensagens_pedidas.modelo IS 'O nome do modelo (a seção "### <modelo>" dos modelos de mensagem do arquivo da marca).';
COMMENT ON COLUMN ml.mensagens_pedidas.recebida_em IS 'Quando o pedido chegou; o de mais de 2 dias sem sair para (prazo).';
COMMENT ON COLUMN ml.mensagens_pedidas.estado IS 'esperando (a janela, o contato livre), na_fila (foi à fila do 22) ou parada.';
COMMENT ON COLUMN ml.mensagens_pedidas.motivo IS 'Por que parou: prazo (2 dias), desligada (o touch point desligou), saiu (o "pare", a lista do Jean, esquecido), sem_texto (o modelo saiu do arquivo).';
COMMENT ON COLUMN ml.mensagens_pedidas.mensagem_id IS 'A mensagem que foi à fila.';
COMMENT ON COLUMN ml.mensagens_pedidas.acabou_em IS 'Quando foi à fila ou parou.';
REVOKE ALL ON ml.mensagens_pedidas FROM PUBLIC;
REVOKE ALL ON SEQUENCE ml.mensagens_pedidas_id_seq FROM PUBLIC;

-- Os touch points ficam construídos, e desligados: cada marca liga o dela pelo Jean.
UPDATE ml.touch_points SET construido = true WHERE nome IN ('rxsync.mensagem_pedido', 'avx.mensagem_pedido') AND NOT construido;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. O texto do modelo
-- ---------------------------------------------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION ml.texto_do_modelo(p_marca text, p_modelo text)
RETURNS text
LANGUAGE plpgsql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.conhecimento; v_secao text; v_txt text;
BEGIN
  IF p_modelo IS NULL OR p_modelo !~ '^[a-z0-9][a-z0-9-]{0,39}$' THEN RETURN NULL; END IF;
  SELECT * INTO c FROM ml.conhecimento x WHERE x.marca = p_marca AND x.atual;
  IF NOT FOUND THEN RETURN NULL; END IF;
  v_secao := split_part(split_part(E'\n' || c.arquivo, E'\n## Os modelos de mensagem', 2), E'\n## ', 1);
  -- A seção com esse nome exato (o fim da linha logo depois do nome), uma vez só: o nome repetido no arquivo não sai.
  IF (length(v_secao || E'\n') - length(replace(v_secao || E'\n', E'\n### ' || p_modelo || E'\n', ''))) / length(E'\n### ' || p_modelo || E'\n') <> 1 THEN
    RETURN NULL;
  END IF;
  v_secao := split_part(split_part(v_secao || E'\n', E'\n### ' || p_modelo || E'\n', 2), E'\n### ', 1);
  -- O de alto risco (a cobrança) tem o caminho dele, com o link conferido (trava 85): nunca por aqui.
  IF v_secao ~* '(^|\n)- risco:\s*alto' THEN RETURN NULL; END IF;
  v_txt := btrim(substring(E'\n' || v_secao from '\n- texto: ([^\n]+)'));
  -- Nenhum marcador: o pedido não leva nada para dentro do texto.
  IF v_txt IS NULL OR v_txt = '' OR v_txt ~ '\{\{' THEN RETURN NULL; END IF;
  RETURN left(v_txt, 1000);
END
$fn$;
COMMENT ON FUNCTION ml.texto_do_modelo(text, text) IS 'A mensagem pedida (DEC-274): só o texto da linha "- texto:" do modelo com esse nome no arquivo atual da marca; nulo no de alto risco (a cobrança, trava 85), com marcador ou sem o modelo.';
REVOKE ALL ON FUNCTION ml.texto_do_modelo(text, text) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. O pedido que chega
-- ---------------------------------------------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION ml.api_mensagem_pedida(e ml.api_eventos)
RETURNS text
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE k ml.contatos; v_modelo text := e.corpo->'dados'->>'modelo'; v_em timestamptz; v_id bigint;
BEGIN
  -- O texto vem do arquivo oficial: os dois ligados, o da mensagem pedida e o do conhecimento da marca (trava 87).
  IF NOT ml.touch_point_ligado(e.marca || '.mensagem_pedido') OR NOT ml.touch_point_ligado(e.marca || '.conhecimento') THEN
    RETURN 'desligado';
  END IF;
  IF v_modelo IS NULL OR v_modelo !~ '^[a-z0-9][a-z0-9-]{0,39}$' THEN RETURN 'sem_modelo'; END IF;
  IF ml.texto_do_modelo(e.marca, v_modelo) IS NULL THEN RETURN 'modelo_sem_texto'; END IF;
  BEGIN
    v_em := LEAST((e.corpo->>'ocorrido_em')::timestamptz, now());
  EXCEPTION WHEN others THEN
    v_em := e.recebido_em;
  END;
  IF COALESCE(v_em, e.recebido_em) < now() - interval '2 days' THEN RETURN 'evento_velho'; END IF;
  IF e.ref_externa IS NULL AND e.telefone_hmac IS NULL THEN RETURN 'sem_pessoa'; END IF;
  -- Só quem já conversa com ela na marca: o contato numa missão em andamento que já escreveu a ela. Nunca cria contato.
  SELECT x.* INTO k FROM ml.contatos x JOIN ml.missoes mi ON mi.id = x.missao_id
  WHERE x.marca = e.marca AND x.esquecido_em IS NULL AND x.apagado_em IS NULL AND mi.estado = 'em_andamento'
    AND ((e.ref_externa IS NOT NULL AND x.ref_externa = e.ref_externa) OR (e.telefone_hmac IS NOT NULL AND x.numero_hmac = e.telefone_hmac))
    AND EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = x.id AND m.direcao = 'entrada')
  ORDER BY x.ativo DESC, x.id DESC LIMIT 1;
  IF NOT FOUND THEN RETURN 'sem_conversa'; END IF;
  -- O "pare" vale para todas as marcas, para sempre (trava 1), e a lista do Jean também.
  IF k.estado = 'saiu' OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
     OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.estado = 'saiu') THEN RETURN 'saiu'; END IF;
  IF EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac) THEN RETURN 'nao_responder'; END IF;
  -- O mesmo modelo à mesma pessoa, uma vez em 7 dias.
  IF EXISTS (SELECT 1 FROM ml.mensagens_pedidas p WHERE p.contato_id = k.id AND p.modelo = v_modelo
               AND p.recebida_em > now() - interval '7 days' AND p.estado <> 'parada') THEN RETURN 'repetida'; END IF;
  INSERT INTO ml.mensagens_pedidas (marca, contato_id, modelo) VALUES (e.marca, k.id, v_modelo)
  ON CONFLICT DO NOTHING RETURNING id INTO v_id;
  RETURN CASE WHEN v_id IS NULL THEN 'repetida' ELSE 'mensagem_guardada' END;
END
$fn$;
COMMENT ON FUNCTION ml.api_mensagem_pedida(ml.api_eventos) IS 'Workflow 93: o mensagem.pedido (DEC-274), com o <marca>.mensagem_pedido ligado: guarda o nome do modelo para quem já conversa com ela na marca, sem o "pare", sem a lista do Jean e sem repetir o modelo em 7 dias; nunca cria contato nem leva texto do negócio.';
REVOKE ALL ON FUNCTION ml.api_mensagem_pedida(ml.api_eventos) FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. O pedido que sai
-- ---------------------------------------------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION ml.mensagens_pedidas_a_enfileirar()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE g ml.estado_geral; p ml.mensagens_pedidas; k ml.contatos; mi ml.missoes; v_txt text; v_motivo text; n integer := 0;
BEGIN
  SELECT * INTO g FROM ml.estado_geral WHERE id;
  FOR p IN SELECT * FROM ml.mensagens_pedidas WHERE estado = 'esperando' ORDER BY id LIMIT 20 FOR UPDATE SKIP LOCKED LOOP
    SELECT * INTO k FROM ml.contatos WHERE id = p.contato_id;
    SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
    v_txt := ml.texto_do_modelo(p.marca, p.modelo);
    v_motivo := CASE
      WHEN k.estado = 'saiu' OR k.esquecido_em IS NOT NULL OR k.apagado_em IS NOT NULL
        OR EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
        OR EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.estado = 'saiu')
        OR EXISTS (SELECT 1 FROM ml.nao_responder x WHERE x.numero_hmac = k.numero_hmac) THEN 'saiu'
      -- O desligado para (também o "parar tudo" e o "tudo" da empresa, que desligam os touch points dela).
      WHEN NOT ml.touch_point_ligado(p.marca || '.mensagem_pedido') OR NOT ml.touch_point_ligado(p.marca || '.conhecimento') THEN 'desligada'
      WHEN v_txt IS NULL THEN 'sem_texto'
      WHEN p.recebida_em < now() - interval '2 days' THEN 'prazo'
    END;
    IF v_motivo IS NOT NULL THEN
      UPDATE ml.mensagens_pedidas SET estado = 'parada', motivo = v_motivo, acabou_em = now() WHERE id = p.id;
      CONTINUE;
    END IF;
    -- Espera: o número fora do ar, a janela da missão e do contato, o contato ativo e livre, nada dele na
    -- fila (nem os balões de um envio saindo). O que ela faz porque o negócio pediu é iniciativa dela (DEC-026).
    CONTINUE WHEN NOT g.numero_no_ar OR NOT k.ativo OR k.pausado_em IS NOT NULL OR mi.estado <> 'em_andamento'
      OR NOT ml.dentro_da_janela(mi.janela, now()) OR NOT ml.dentro_da_janela(k.horario_atendimento, now())
      OR EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila');
    UPDATE ml.mensagens_pedidas SET estado = 'na_fila', acabou_em = now(),
      mensagem_id = ml.enfileirar_resposta(k.id, v_txt, 'texto') WHERE id = p.id;
    n := n + 1;
  END LOOP;
  DELETE FROM ml.mensagens_pedidas WHERE recebida_em < now() - interval '30 days';
  RETURN n;
END
$fn$;
COMMENT ON FUNCTION ml.mensagens_pedidas_a_enfileirar() IS 'Workflow 93, a cada minuto: a mensagem pedida (DEC-274) vai à fila na janela da missão e do contato, com o contato ativo e livre; a de mais de 2 dias, a do touch point desligado, a sem o modelo e a de quem saiu param; o 22 manda com as conferências de sempre.';
REVOKE ALL ON FUNCTION ml.mensagens_pedidas_a_enfileirar() FROM PUBLIC;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. A ml.api_trabalhar_eventos do 082, com o mensagem.pedido
-- ---------------------------------------------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION ml.api_trabalhar_eventos()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.api_eventos; v_motivo text; v_feitos integer := 0; v_jean integer := 0; v_apagados integer;
  v_avisos jsonb := '[]'; v_pedido bigint; v_pedidas integer;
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
    UPDATE ml.api_eventos SET estado = CASE WHEN v_motivo = 'esquecer_recusado' THEN 'precisa_do_jean' ELSE 'trabalhado' END,
      motivo = v_motivo, trabalhado_em = now(), corpo = NULL,
      -- O esquecer recusado guarda quem é, para o Jean refazer; o resto perde o que identifica a pessoa.
      ref_externa = CASE WHEN v_motivo = 'esquecer_recusado' THEN e.ref_externa END,
      telefone_hmac = CASE WHEN v_motivo = 'esquecer_recusado' THEN e.telefone_hmac END
    WHERE id = e.id;
    IF v_motivo = 'esquecer_recusado' THEN v_jean := v_jean + 1; ELSE v_feitos := v_feitos + 1; END IF;
  END LOOP;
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
COMMENT ON FUNCTION ml.api_trabalhar_eventos() IS 'Workflow 93: trabalha os eventos guardados inteiros: o pessoa.esquecer; com o <marca>.retomada ligado, a ficha, o formulário e o mini teste (ml.api_evento_da_pessoa, DEC-260); e os eventos das clínicas clientes do RXSync (ml.api_evento_do_cliente, DEC-266); o pedido de orçamento da AVX, guardado e avisado ao Jean pelo 93 (DEC-267); a mensagem pedida, guardada e posta na fila na janela (DEC-274); tira o corpo no fim e apaga o evento com mais de 30 dias (DEC-256).';
REVOKE ALL ON FUNCTION ml.api_trabalhar_eventos() FROM PUBLIC;
