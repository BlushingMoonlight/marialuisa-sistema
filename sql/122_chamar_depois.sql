-- 122: quem só pediu a resposta e pede, na conversa, para ser chamado depois (DEC-327, trava 107).
-- O que é: o contato que só pediu a resposta (o chat do site sem a caixa, DEC-312, trava 95) não recebe nada por
-- iniciativa dela. Quando a própria pessoa pede, na conversa, para ser chamada depois ("pode me chamar amanhã às 15h"),
-- esse pedido explícito vale como pedido do titular para aquele retorno: um só, na hora pedida (sem hora, às 10h; fora
-- da janela, na próxima abertura dela). O contato continua só para responder para o resto (a retomada, as boas-vindas,
-- os outros retornos, a prospecção).
-- Quem usa: o workflow 21 (a "Gravar a resposta"), o 61 (os retornos) e o 22 (a fila).
-- Pode rodar de novo: sim (IF NOT EXISTS e CREATE OR REPLACE).
-- O que entra:
-- - ml.retornos_pedidos: o pedido, com a mensagem da pessoa que pediu e o retorno que o usou;
-- - ml.pede_para_chamar: a frase da pessoa tem o pedido (o verbo de chamar com o "me" ou com o dia, sem negação); a IA
--   sozinha não solta;
-- - ml.anotar_retorno_pedido: o 21 (a "Gravar a resposta") anota o pedido pelo campo chamar_em da IA;
-- - ml.so_responder_na_marca e ml.retorno_pedido_aberto: as conferências comuns;
-- - ml.agendar_retorno, ml.retornos_a_fazer e ml.retorno_vale (as do 061): o retorno de quem só pediu a resposta só
--   vence e só é escrito com o pedido dele vencido; sem o pedido, nada é escrito (antes, era escrito e caía na saída);
-- - ml.gravar_retorno (a do 052): o retorno escrito leva o pedido, um por pedido;
-- - ml.liberar_envio (a do 111): a quem só pediu a resposta, só passa o retorno ligado a um pedido válido dele.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE TABLE IF NOT EXISTS ml.retornos_pedidos (
  id           bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  contato_id   bigint      NOT NULL REFERENCES ml.contatos (id) ON DELETE CASCADE,
  entrada_id   bigint      NOT NULL REFERENCES ml.mensagens (id) ON DELETE CASCADE,
  pedido_em    timestamptz NOT NULL DEFAULT now(),
  para_em      timestamptz NOT NULL,
  com_hora     boolean     NOT NULL DEFAULT false,
  mensagem_id  bigint      REFERENCES ml.mensagens (id) ON DELETE SET NULL,
  usado_em     timestamptz,
  cancelado_em timestamptz
);
COMMENT ON TABLE ml.retornos_pedidos IS 'O retorno que a própria pessoa pediu na conversa, a quem só pediu a resposta (DEC-327, trava 107): um retorno, na hora pedida; o resto continua só para responder. Sai com o contato.';
COMMENT ON COLUMN ml.retornos_pedidos.id IS 'O número do pedido.';
COMMENT ON COLUMN ml.retornos_pedidos.contato_id IS 'O contato que pediu (o que só pediu a resposta).';
COMMENT ON COLUMN ml.retornos_pedidos.entrada_id IS 'A mensagem da pessoa que tem o pedido (a que o 21 respondia).';
COMMENT ON COLUMN ml.retornos_pedidos.pedido_em IS 'Quando o pedido foi anotado.';
COMMENT ON COLUMN ml.retornos_pedidos.para_em IS 'A hora pedida (sem hora, às 10h do dia, no horário de Brasília); fora da janela, o retorno sai na próxima abertura dela.';
COMMENT ON COLUMN ml.retornos_pedidos.com_hora IS 'A pessoa disse a hora (senão, as 10h do dia pedido).';
COMMENT ON COLUMN ml.retornos_pedidos.mensagem_id IS 'O retorno escrito por este pedido (a primeira parte); só ele passa na saída.';
COMMENT ON COLUMN ml.retornos_pedidos.usado_em IS 'Quando o retorno foi escrito.';
COMMENT ON COLUMN ml.retornos_pedidos.cancelado_em IS 'O pedido deixou de valer: a pessoa pediu outra data, ou a IA achou melhor não escrever.';
CREATE INDEX IF NOT EXISTS retornos_pedidos_contato ON ml.retornos_pedidos (contato_id) WHERE cancelado_em IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS retornos_pedidos_mensagem ON ml.retornos_pedidos (mensagem_id) WHERE mensagem_id IS NOT NULL;

-- A frase da pessoa tem o pedido de ser chamada, num destes dois jeitos, sem o "não" na frente ("não precisa me
-- chamar"); a pontuação separa ("agora não, me chama amanhã" pede):
-- - o verbo de chamar, ligar, procurar, escrever, retornar ou contatar com o "me" ou o "nos" antes, ou com o "comigo"
--   depois ("pode me chamar", "me liga", "fala comigo");
-- - o verbo de chamar, ligar, falar, conversar, retornar ou voltar com uma hora ou um dia depois, na mesma parte da frase
--   ("falamos amanhã", "conversamos semana que vem", "pode chamar às 15h").
-- O que só pede uma coisa ("me manda o link", "me fala o preço", "quero conversar sobre valores", "gostei da conversa")
-- não pede. A IA sozinha não solta: o servidor confere a frase.
CREATE OR REPLACE FUNCTION ml.pede_para_chamar(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH t AS (SELECT ' ' || regexp_replace(regexp_replace(translate(lower(COALESCE(p_texto, '')), 'áàâãéêíóôõúüç', 'aaaaeeiooouuc'),
                                                         '[,.;:!?]+', ' | ', 'g'), '[^a-z0-9|]+', ' ', 'g') || ' ' AS s)
  SELECT (t.s ~ ' (me|nos) (chama|chame|chamar|liga|ligue|ligar|procura|procure|procurar|escreve|escreva|escrever|retorna|retorne|retornar|contata|contate|contatar) '
          OR t.s ~ ' (chama|chame|chamar|liga|ligue|ligar|procura|procure|procurar|fala|fale|falar|escreve|escreva|escrever|retorna|retorne|retornar|conversa|converse|conversar) comigo '
          OR t.s ~ ' (chama|chame|chamar|liga|ligue|ligar|fala|fale|falar|falamos|conversa|converse|conversar|conversamos|retorna|retorne|retornar|volta|volte|voltar|voltamos) [^|]*(amanha|depois|semana|mes|segunda|terca|quarta|quinta|sexta|sabado|domingo|[0-9]{1,2} ?h[0-9]{0,2}|as [0-9]{1,2}|daqui) ')
     AND t.s !~ ' (nao|nem|nunca|jamais|sem) (precisa |precisam |e para |quero que |me |nos |mais |de |pra |para )*(me |nos )?(chama|chame|chamar|liga|ligue|ligar|procura|procure|procurar|fala|fale|falar|escreve|escreva|escrever|retorna|retorne|retornar|contata|contate|contatar|volta|volte|voltar|conversa|converse|conversar) '
  FROM t
$fn$;
COMMENT ON FUNCTION ml.pede_para_chamar(text) IS 'A frase da pessoa tem o pedido de ser chamada depois (o verbo de chamar com o "me", o "nos" ou o "comigo", ou com a hora ou o dia; sem o "não" na frente): a conferência do servidor, que a IA sozinha não solta (DEC-327, trava 107).';
REVOKE ALL ON FUNCTION ml.pede_para_chamar(text) FROM PUBLIC;

-- O contato (ou outro da mesma marca com o mesmo número) só pediu a resposta: a mesma conferência da ml.liberar_envio.
CREATE OR REPLACE FUNCTION ml.so_responder_na_marca(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (SELECT 1 FROM ml.contatos k LEFT JOIN ml.missoes mi ON mi.id = k.missao_id
                   JOIN ml.contatos x ON x.numero_hmac = k.numero_hmac AND x.so_responder
                                     AND x.esquecido_em IS NULL AND x.apagado_em IS NULL
                                     AND x.marca IS NOT DISTINCT FROM COALESCE(k.marca, mi.marca)
                 WHERE k.id = p_contato)
$fn$;
COMMENT ON FUNCTION ml.so_responder_na_marca(bigint) IS 'O número deste contato só pediu a resposta na marca (DEC-312, trava 95): a conferência da ml.liberar_envio, para o retorno (DEC-327).';
REVOKE ALL ON FUNCTION ml.so_responder_na_marca(bigint) FROM PUBLIC;

-- O pedido que ainda vale para escrever o retorno: não cancelado; sem retorno escrito (ou com o retorno que caiu por
-- velho na fila); até 7 dias depois da hora pedida; e a pessoa não voltou a escrever depois da hora pedida (aí a
-- conversa já voltou por ela).
CREATE OR REPLACE FUNCTION ml.retorno_pedido_aberto(p_contato bigint)
RETURNS bigint
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT p.id FROM ml.retornos_pedidos p
  WHERE p.contato_id = p_contato AND p.cancelado_em IS NULL AND p.para_em > now() - interval '7 days'
    AND (p.mensagem_id IS NULL OR EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.id = p.mensagem_id AND f.estado = 'descartada' AND f.motivo = 'retorno_velho'))
    AND NOT EXISTS (SELECT 1 FROM ml.mensagens e WHERE e.contato_id = p.contato_id AND e.direcao = 'entrada'
                      AND e.id > p.entrada_id AND e.criada_em > p.para_em)
  ORDER BY p.id DESC LIMIT 1
$fn$;
COMMENT ON FUNCTION ml.retorno_pedido_aberto(bigint) IS 'O pedido de retorno da pessoa que ainda vale para escrever (até 7 dias depois da hora pedida, sem retorno escrito, sem a pessoa ter voltado a escrever depois), ou nada (DEC-327, trava 107).';
REVOKE ALL ON FUNCTION ml.retorno_pedido_aberto(bigint) FROM PUBLIC;

-- O 21 anota o pedido (a "Gravar a resposta"): só a quem só pediu a resposta, só com a frase da pessoa que pede (a
-- mensagem respondida ou as dela da meia hora antes), e só de daqui a 5 minutos até 5 meses (os 6 meses da DEC-181).
-- AAAA-MM-DD é às 10h do dia (como a volta do "agora não", DEC-189); AAAA-MM-DDTHH:MM, na hora dita. Um pedido novo
-- troca o que ainda não saiu.
CREATE OR REPLACE FUNCTION ml.anotar_retorno_pedido(p_entrada bigint, p_contato bigint, p_quando text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE e ml.mensagens; v_q text := btrim(COALESCE(p_quando, '')); v_dia date; v_hora time; v_em timestamptz; v_id bigint;
BEGIN
  IF v_q = '' OR p_entrada IS NULL THEN RETURN NULL; END IF;
  IF NOT ml.so_responder_na_marca(p_contato) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_e_so_responder'); END IF;
  SELECT * INTO e FROM ml.mensagens WHERE id = p_entrada AND contato_id = p_contato AND direcao = 'entrada';
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'motivo', 'sem_a_mensagem'); END IF;
  IF NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = p_contato AND x.direcao = 'entrada' AND x.id <= e.id
                   AND x.criada_em >= e.criada_em - interval '30 minutes' AND ml.pede_para_chamar(x.texto)) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'sem_o_pedido_na_frase');
  END IF;
  IF v_q !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}([T ][0-9]{2}:[0-9]{2})?$' THEN RETURN jsonb_build_object('ok', false, 'motivo', 'data_invalida'); END IF;
  BEGIN
    v_dia := left(v_q, 10)::date;
    v_hora := CASE WHEN length(v_q) > 10 THEN substr(v_q, 12, 5)::time ELSE time '10:00' END;
  EXCEPTION WHEN others THEN RETURN jsonb_build_object('ok', false, 'motivo', 'data_invalida');
  END;
  v_em := (v_dia + v_hora) AT TIME ZONE 'America/Sao_Paulo';
  IF v_em < now() + interval '5 minutes' OR v_dia > (now() AT TIME ZONE 'America/Sao_Paulo')::date + 150 THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'fora_do_prazo');
  END IF;
  UPDATE ml.retornos_pedidos SET cancelado_em = now()
  WHERE contato_id = p_contato AND cancelado_em IS NULL
    AND (mensagem_id IS NULL OR EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.id = mensagem_id AND f.estado IN ('na_fila', 'descartada')));
  INSERT INTO ml.retornos_pedidos (contato_id, entrada_id, para_em, com_hora) VALUES (p_contato, e.id, v_em, length(v_q) > 10)
  RETURNING id INTO v_id;
  -- O "agora não" com o pedido volta no dia pedido (a volta da DEC-189, também no mesmo dia), e o acompanhamento do
  -- contato agenda o retorno na hora pedida.
  UPDATE ml.relacoes SET volta_em = v_dia, retornos_feitos = 0, ultimo_retorno_em = NULL
  WHERE contato_id = p_contato AND etapa = 'agora_nao' AND volta_em IS DISTINCT FROM v_dia;
  PERFORM ml.ajustar_acompanhamento(r.id) FROM ml.relacoes r WHERE r.contato_id = p_contato;
  RETURN jsonb_build_object('ok', true, 'pedido', v_id, 'para_em', v_em);
END
$fn$;
COMMENT ON FUNCTION ml.anotar_retorno_pedido(bigint, bigint, text) IS 'Workflow 21: o pedido da pessoa que só pediu a resposta para ser chamada depois (o chamar_em da IA, conferido pela frase dela), um retorno na hora pedida (sem hora, às 10h; de daqui a 5 minutos até 5 meses); o pedido novo troca o que ainda não saiu (DEC-327, trava 107).';
REVOKE ALL ON FUNCTION ml.anotar_retorno_pedido(bigint, bigint, text) FROM PUBLIC;

-- A do 061, com o pedido: o retorno de quem só pediu a resposta vence na hora pedida.
CREATE OR REPLACE FUNCTION ml.agendar_retorno(p_relacao bigint)
RETURNS timestamptz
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
  ELSIF r.etapa = 'contatado' THEN
    v := ml.somar_dias_uteis(r.retorno_base_em, 5);
  ELSIF r.etapa = 'agora_nao' AND r.retornos_feitos = 0 AND r.volta_em IS NOT NULL THEN
    v := GREATEST((r.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo', r.retorno_base_em);
  ELSIF r.retornos_feitos = 0 AND v_prev > 0 THEN
    v := ml.somar_dias_uteis(r.retorno_base_em, CASE WHEN r.etapa = 'proposta_enviada' THEN 3 ELSE 2 END);
  ELSIF r.retornos_feitos = 1 AND v_prev >= 2 THEN
    -- 7 dias depois da última mensagem dela, e nunca menos de 5 dias depois do primeiro retorno (o do "agora não" e o da
    -- proposta saem bem depois da base).
    v := GREATEST(r.retorno_base_em + interval '7 days', COALESCE(r.ultimo_retorno_em, r.retorno_base_em) + interval '5 days');
  ELSE
    v := ml.somar_dias_uteis(COALESCE(r.ultimo_retorno_em, r.retorno_base_em), 3);
  END IF;
  UPDATE ml.relacoes SET retorno_em = v WHERE id = p_relacao;
  RETURN v;
END
$fn$;
COMMENT ON FUNCTION ml.agendar_retorno(bigint) IS 'Calcula quando vence o próximo retorno, ou o fim deles; no contatado, o fim 5 dias úteis depois da última mensagem dela; o retorno que a pessoa que só pediu a resposta pediu, na hora pedida (DEC-182, DEC-186, DEC-189, DEC-228, DEC-327).';
REVOKE ALL ON FUNCTION ml.agendar_retorno(bigint) FROM PUBLIC;

-- A do 061, com o "só responder": o retorno de quem só pediu a resposta só sai com o pedido dele vencido (trava 107).
CREATE OR REPLACE FUNCTION ml.retornos_a_fazer(p_limite integer)
RETURNS TABLE (relacao_id bigint, acao text, contato_id bigint, missao_id bigint)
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
    WHERE r.aberta AND r.retorno_em <= now() AND NOT r.retornos_parados
      -- Quem espera o Jean (precisa do Jean, quer fechar) não recebe retorno: o silêncio é dele.
      AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pessoa_id = r.pessoa_id
      AND mi.estado <> 'pausada'
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      -- O número numa outra missão aberta: a conversa é a dela, e o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id)
      -- Algo dela ainda na fila: o retorno espera.
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
  )
  (SELECT c.id, 'fim'::text, c.kid, c.mid FROM c WHERE c.acabou ORDER BY c.id)
  UNION ALL
  (SELECT c.id, 'retorno'::text, c.kid, c.mid FROM c WHERE NOT c.acabou AND c.na_janela AND c.pode
   ORDER BY ml.ordem_da_etapa(c.etapa) DESC, c.ultima_resposta_em DESC NULLS LAST, c.id
   LIMIT v_resta);
END
$fn$;
COMMENT ON FUNCTION ml.retornos_a_fazer(integer) IS 'Workflow 61: os retornos que podem sair agora (na janela da missão de origem e no horário da empresa, até 10 por dia, os mais quentes primeiro) e os que acabaram; nada com o "parar tudo" ou o "pausa os retornos"; a quem só pediu a resposta, só o retorno que a pessoa pediu, vencido (DEC-182, DEC-185, DEC-192, DEC-228, DEC-327, travas 52 e 107).';
REVOKE ALL ON FUNCTION ml.retornos_a_fazer(integer) FROM PUBLIC;

-- A do 061, com o "só responder" (trava 107).
CREATE OR REPLACE FUNCTION ml.retorno_vale(p_relacao bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT EXISTS (
    SELECT 1 FROM ml.relacoes r JOIN ml.tipos_crm t ON t.chave = r.tipo AND t.retornos
      JOIN ml.contatos k ON k.id = r.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id, ml.estado_geral g
    WHERE g.id AND r.id = p_relacao AND r.aberta AND r.retorno_em <= now() AND NOT r.retornos_parados
      AND r.retornos_feitos < ml.retornos_maximos(r.id)
      AND NOT g.parado AND NOT g.retornos_pausados AND g.numero_no_ar
      AND k.estado NOT IN ('saiu', 'precisa_do_jean', 'quer_fechar') AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND k.pessoa_id = r.pessoa_id AND mi.estado <> 'pausada'
      AND ml.dentro_da_janela(mi.janela, now()) AND ml.dentro_da_janela(k.horario_atendimento, now())
      AND NOT EXISTS (SELECT 1 FROM ml.bloqueios b WHERE b.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.nao_responder n WHERE n.numero_hmac = k.numero_hmac)
      AND NOT EXISTS (SELECT 1 FROM ml.contatos x WHERE x.numero_hmac = k.numero_hmac AND x.ativo AND x.id <> k.id)
      AND NOT EXISTS (SELECT 1 FROM ml.mensagens f WHERE f.contato_id = k.id AND f.estado = 'na_fila')
      AND (SELECT count(*) FROM ml.mensagens m WHERE m.retorno AND m.parte_de IS NULL AND m.estado IN ('na_fila', 'enviada')
           AND (m.criada_em AT TIME ZONE 'America/Sao_Paulo')::date = (now() AT TIME ZONE 'America/Sao_Paulo')::date) < 10
      -- Quem só pediu a resposta (DEC-312, DEC-327): só o retorno que a pessoa pediu, vencido.
      AND (NOT ml.so_responder_na_marca(k.id)
           OR EXISTS (SELECT 1 FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(k.id) AND p.para_em <= now())));
$fn$;
COMMENT ON FUNCTION ml.retorno_vale(bigint) IS 'O retorno ainda pode sair agora (as mesmas travas da ml.retornos_a_fazer, trava 52; nenhum no contatado, DEC-228; a quem só pediu a resposta, só o que a pessoa pediu, DEC-327, trava 107).';
REVOKE ALL ON FUNCTION ml.retorno_vale(bigint) FROM PUBLIC;

-- A do 052, com o pedido: o retorno de quem só pediu a resposta leva o pedido (um retorno por pedido); se a IA achar
-- melhor não escrever, o pedido acaba.
CREATE OR REPLACE FUNCTION ml.gravar_retorno(p_relacao bigint, p_texto text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE r ml.relacoes; k ml.contatos; mi ml.missoes; v_texto text := NULLIF(btrim(COALESCE(p_texto, '')), ''); v_fila bigint; v_pedido bigint;
BEGIN
  SELECT * INTO r FROM ml.relacoes WHERE id = p_relacao FOR UPDATE;
  IF NOT FOUND OR NOT ml.retorno_vale(p_relacao) THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_vale'); END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = r.contato_id;
  SELECT * INTO mi FROM ml.missoes WHERE id = k.missao_id;
  IF length(v_texto) > 1500 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'resposta_longa'); END IF;
  IF ml.so_responder_na_marca(k.id) THEN
    SELECT p.id INTO v_pedido FROM ml.retornos_pedidos p WHERE p.id = ml.retorno_pedido_aberto(k.id) AND p.para_em <= now() FOR UPDATE;
  END IF;
  IF v_texto IS NULL THEN
    UPDATE ml.relacoes SET retornos_feitos = retornos_feitos + 1, ultimo_retorno_em = now() WHERE id = r.id;
    INSERT INTO ml.atividades (pessoa_id, relacao_id, missao_id, quem, tipo, texto)
    VALUES (r.pessoa_id, r.id, mi.id, 'ela', 'retorno', 'Retorno ' || (r.retornos_feitos + 1) || ': achou melhor não escrever');
    UPDATE ml.retornos_pedidos SET cancelado_em = now() WHERE id = v_pedido;
    PERFORM ml.agendar_retorno(r.id);
    RETURN jsonb_build_object('ok', true, 'na_fila', NULL);
  END IF;
  v_fila := ml.enfileirar_resposta(k.id, v_texto, 'texto');
  UPDATE ml.mensagens SET retorno = true, depois_da_missao = (NOT k.ativo OR mi.estado <> 'em_andamento')
  WHERE id = v_fila OR parte_de = v_fila;
  UPDATE ml.retornos_pedidos SET mensagem_id = v_fila, usado_em = now() WHERE id = v_pedido;
  RETURN jsonb_build_object('ok', true, 'na_fila', v_fila, 'missao_id', mi.id, 'pedido', v_pedido);
END
$fn$;
COMMENT ON FUNCTION ml.gravar_retorno(bigint, text) IS 'Workflow 61: o retorno na fila, marcado, que sai pelas travas de sempre; vazio conta como feito; a quem só pediu a resposta, o retorno leva o pedido da pessoa, um por pedido (DEC-182, DEC-327, travas 52 e 107).';
REVOKE ALL ON FUNCTION ml.gravar_retorno(bigint, text) FROM PUBLIC;

-- A do 111, com o retorno pedido: a quem só pediu a resposta, passa só o retorno ligado a um pedido válido da pessoa.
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
  RETURN jsonb_build_object('liberar', true, 'motivo', NULL);
END
$fn$;
COMMENT ON FUNCTION ml.liberar_envio(bigint) IS 'As travas na hora de enviar: o parar tudo, o jean.tudo no papel 1 (menos a ordem do Jean, DEC-308), o número, o bloqueio, a lista do não responder, quem só pediu a resposta (nada por iniciativa dela, DEC-312, trava 95, menos o retorno que a própria pessoa pediu, um por pedido, DEC-327, trava 107), o lote, a missão, a janela e o horário (menos para a resposta, a ordem do Jean e a parte que continua uma mensagem) e o ritmo da prospecção (o retorno também, menos o parar em) (DEC-093, DEC-097, DEC-101, DEC-178, DEC-182, DEC-195); a iniciativa marcada espera a janela também a quem já escreveu (DEC-277).';
REVOKE ALL ON FUNCTION ml.liberar_envio(bigint) FROM PUBLIC;
