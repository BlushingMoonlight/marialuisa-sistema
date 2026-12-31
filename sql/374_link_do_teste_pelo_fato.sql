-- 374_link_do_teste_pelo_fato.sql — O link do teste e o endereço de cada marca saem do que ela publicou, e não mais de um texto aqui (DEC-633,
-- travado; travas 113, 160 e 165; ADR 0026 do documento Padrões da operação).
-- Quem usa: os gatilhos da ml.mensagens (o lead e o CRM da RXSync), a rotina dos retornos aprovados e a promessa que vira pendência.
-- Pode rodar de novo: sim. Apaga dado: não. Muda dado: não. Nada sai, nada entra na fila, nada é solto e nada liga.
-- O que é:
--   1. ml.tem_o_link(marca, texto): se o texto leva o link do teste, o fato link_teste da versão que vale ou de uma das guardadas (as 5 últimas).
--      Com ou sem https, www, .html e o que vem depois do "?"; nunca o de um endereço parecido.
--   2. As 6 funções que procuravam o link escrito nelas passam a perguntar a ela, e a ml.email_no_texto ignora o e-mail da casa pelo fato
--      endereco de cada marca.
-- Função recriada a partir da última versão: lead_pela_mensagem (180), abrir_retornos_fixos (328), crm_assunto (324), crm_pela_mensagem (342), crm_mostrou (342), crm_contar_o_mostrado (342), email_no_texto (276).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. O link do teste, como a marca publicou ----------
CREATE OR REPLACE FUNCTION ml.tem_o_link(p_marca text, p_texto text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- O link vira a forma da ml.links_do_texto (sem o https e o www); do publicado sai também o ".html", que o endereço aceita com e sem.
  SELECT EXISTS (
    SELECT 1
    FROM (SELECT rtrim(l, '*_~`') AS l FROM unnest(ml.links_do_texto(p_texto)) l) t,
      (SELECT DISTINCT regexp_replace((ml.links_do_texto(c.fatos->>'link_teste'))[1], '(\.html?)?/?$', '') AS l FROM ml.conhecimento c WHERE c.marca = p_marca) f
    WHERE f.l <> '' AND left(t.l, length(f.l)) = f.l AND substr(t.l, length(f.l) + 1) ~ '^(\.html?)?([^[:alnum:]_.-].*)?$');
$fn$;
COMMENT ON FUNCTION ml.tem_o_link(text, text) IS 'Se o texto leva o link do teste que a marca publicou (o fato link_teste), na versão que vale ou numa das guardadas (DEC-633). Sem o fato, nunca.';
REVOKE ALL ON FUNCTION ml.tem_o_link(text, text) FROM PUBLIC;

-- ---------- 2. Quem procurava o link escrito aqui ----------
CREATE OR REPLACE FUNCTION ml.lead_pela_mensagem()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF NEW.contato_id IS NULL OR NOT ml.touch_point_ligado('rxsync.lead') THEN RETURN NULL; END IF;
  IF NEW.direcao = 'entrada' AND TG_OP = 'INSERT' THEN
    PERFORM ml.enfileirar_lead(NEW.contato_id, 'respondeu', NEW.criada_em);
  ELSIF NEW.direcao = 'saida' AND NEW.estado = 'enviada' AND (TG_OP = 'INSERT' OR OLD.estado IS DISTINCT FROM 'enviada') THEN
    IF NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.contato_id = NEW.contato_id AND x.direcao = 'entrada' AND x.id <> NEW.id) THEN
      PERFORM ml.enfileirar_lead(NEW.contato_id, 'conversa_abriu', COALESCE(NEW.enviada_em, now()));
    END IF;
    IF ml.tem_o_link('rxsync', NEW.texto) THEN
      PERFORM ml.enfileirar_lead(NEW.contato_id, 'pediu_link', COALESCE(NEW.enviada_em, now()));
    END IF;
  END IF;
  RETURN NULL;
END
$fn$;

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
    -- Primeiro as poucas mensagens com o link no dia; só nelas as conferências, que são caras (DEC-584).
    WITH links AS MATERIALIZED (
      SELECT k.id, k.numero_hmac, k.pessoa_id, k.marca, m.enviada_em
      FROM ml.mensagens m JOIN ml.contatos k ON k.id = m.contato_id JOIN ml.missoes mi ON mi.id = k.missao_id
      WHERE m.direcao = 'saida' AND m.estado = 'enviada' AND m.enviada_em > GREATEST(v_ligado_em, now() - interval '1 day')
        AND k.marca = 'rxsync' AND ml.tem_o_link(k.marca, m.texto) AND k.numero IS NOT NULL AND k.ativo AND k.estado <> 'saiu'
        AND k.esquecido_em IS NULL AND k.apagado_em IS NULL AND mi.estado = 'em_andamento')
    SELECT DISTINCT ON (k.numero_hmac) k.id, k.enviada_em
    FROM links k
    WHERE EXISTS (SELECT 1 FROM ml.mensagens e JOIN ml.contatos c ON c.id = e.contato_id
                  WHERE c.numero_hmac = k.numero_hmac AND c.marca = k.marca AND e.direcao = 'entrada' AND e.automatica IS NULL AND e.criada_em <= k.enviada_em)
      AND NOT EXISTS (SELECT 1 FROM ml.retomadas r JOIN ml.contatos c ON c.id = r.contato_id
                      WHERE (c.numero_hmac = k.numero_hmac OR c.pessoa_id = k.pessoa_id) AND c.marca = k.marca AND r.gatilho = 'texto.retorno'
                        AND (r.passo > 0 OR r.estado IN ('esperando', 'ativa') OR r.evento_em >= k.enviada_em))
      AND NOT ml.so_responder_na_marca(k.id) AND NOT ml.respondeu_ao_texto(k.id, 'link_1_dia', k.enviada_em)
      AND ml.para_o_retorno_fixo(k.id, 'link_1_dia') IS NULL
    ORDER BY k.numero_hmac, k.enviada_em DESC
  LOOP
    INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado, texto_fixo, texto_fixo_em, detalhe)
    VALUES (x.id, 'rxsync', 'texto.retorno', x.enviada_em, x.enviada_em + interval '1 day', 'infinity', 'ativa', 'link_1_dia', x.enviada_em + interval '1 day',
            jsonb_build_object('de', 'link', 'base', x.enviada_em))
    ON CONFLICT DO NOTHING;
  END LOOP;
  -- O texto que saiu sem resposta abre o seguinte: o 3º e o 7º dia contam do link ou, na conta, do 1º texto que saiu (DEC-539), com
  -- pelo menos 2 e 4 dias desde o de antes.
  FOR x IN
    SELECT r.contato_id, r.texto_fixo_ref, m.enviada_em, b.base, n.proximo, n.de,
           CASE WHEN n.proximo LIKE '%\_7\_dia' THEN GREATEST(b.base + interval '7 days', m.enviada_em + interval '4 days')
                ELSE GREATEST(b.base + interval '3 days', m.enviada_em + interval '2 days') END AS em
    FROM ml.retomadas r JOIN ml.mensagens m ON m.id = r.texto_fixo_mensagem JOIN ml.contatos k ON k.id = r.contato_id
      JOIN (VALUES ('link_1_dia', 'link_3_dia', 'link'), ('link_3_dia', 'link_7_dia', 'link'),
                   ('conta_sem_whatsapp', 'conta_3_dia', 'conta'), ('conta_3_dia', 'conta_7_dia', 'conta')) n(antes, proximo, de) ON n.antes = r.texto_fixo
      CROSS JOIN LATERAL (SELECT CASE WHEN r.texto_fixo = 'conta_sem_whatsapp' THEN m.enviada_em ELSE COALESCE((r.detalhe->>'base')::timestamptz, r.evento_em) END AS base) b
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
  UPDATE ml.registro_tecnico SET resolvido_em = now() WHERE chave = 'retornos_aprovados' AND resolvido_em IS NULL;
EXCEPTION WHEN others THEN
  -- Um erro aqui nunca segura os outros textos aprovados. Fica no registro técnico, que o Projeto lê (DEC-584), e se resolve na rodada que der certo.
  INSERT INTO ml.registro_tecnico (chave, evento, detalhe) VALUES ('retornos_aprovados', 'falha', 'Os retornos aprovados não abriram (' || SQLSTATE || ')')
  ON CONFLICT (chave) WHERE resolvido_em IS NULL DO UPDATE SET detalhe = EXCLUDED.detalhe, vezes = ml.registro_tecnico.vezes + 1, ultima_em = now();
  RAISE WARNING 'retornos aprovados não abertos: %', SQLSTATE;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.crm_assunto(p_mensagem bigint)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN ml.tem_o_link('rxsync', m.texto) THEN 'link'
    WHEN NOT EXISTS (SELECT 1 FROM ml.mensagens x WHERE x.numero_hmac = m.numero_hmac AND x.contato_id IS NOT NULL AND x.id < m.id AND (x.direcao = 'entrada' OR x.estado = 'enviada')) THEN 'abertura'
    WHEN g.gatilho = 'teste.acabando' THEN 'fim_do_teste'
    WHEN g.gatilho IN ('onboarding.parado', 'whatsapp.caiu') THEN 'configuracao'
    WHEN g.gatilho IN ('teste.abertura', 'cliente.golive') THEN 'teste'
    WHEN m.retorno OR m.iniciativa IS NOT NULL THEN 'retorno'
    WHEN m.texto ~ 'R\$ ?[0-9]' THEN 'preco'
    WHEN ml.responde_a_quem_escreveu(m.id) THEN 'duvida'
    ELSE 'outro' END
  FROM ml.mensagens m
    LEFT JOIN LATERAL (SELECT r.gatilho FROM ml.retomadas r WHERE m.iniciativa = 'retomada' AND r.contato_id = m.contato_id ORDER BY r.id DESC LIMIT 1) g ON true
  WHERE m.id = p_mensagem;
$fn$;

CREATE OR REPLACE FUNCTION ml.crm_pela_mensagem()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_n integer; v_max integer; v_assunto text;
BEGIN
  IF NEW.contato_id IS NULL OR NOT ml.crm_ligado('veio') THEN RETURN NULL; END IF;
  IF NEW.direcao = 'entrada' AND TG_OP = 'INSERT' THEN
    -- Espera até 5 minutos, para o 21 ver se quem respondeu foi um robô; sai antes, quando ela responde ou a marca chega (abaixo).
    PERFORM ml.crm_anotar(NEW.contato_id, 'respondeu', NEW.criada_em, NEW.id, NULL, NULL, NULL, interval '5 minutes');
  ELSIF NEW.direcao = 'saida' AND NEW.estado = 'enviada' AND (TG_OP = 'INSERT' OR OLD.estado IS DISTINCT FROM 'enviada')
        AND NEW.parte_de IS NULL AND NEW.tipo <> 'confirmacao_saida' THEN
    IF ml.responde_a_quem_escreveu(NEW.id) THEN PERFORM ml.crm_soltar_a_resposta(NEW.contato_id); END IF;
    BEGIN
      v_assunto := ml.crm_assunto(NEW.id); v_n := ml.crm_tentativa(NEW.id);
      IF v_n IS NOT NULL THEN
        v_max := GREATEST(v_n, CASE WHEN NEW.iniciativa = 'retomada' THEN 3
          ELSE 1 + COALESCE((SELECT ml.retornos_maximos(r.id) FROM ml.relacoes r WHERE r.contato_id = NEW.contato_id ORDER BY r.id DESC LIMIT 1), 0) END);
      END IF;
    EXCEPTION WHEN others THEN
      RAISE WARNING 'o assunto para o CRM da RXSync falhou (%) (DEC-580)', SQLSTATE; v_assunto := 'outro';
    END;
    PERFORM ml.crm_anotar(NEW.contato_id, 'escreveu', COALESCE(NEW.enviada_em, now()), NEW.id, v_assunto, v_n, v_max);
  ELSIF NEW.direcao = 'entrada' AND TG_OP = 'UPDATE' AND NEW.automatica IS NOT NULL AND OLD.automatica IS NULL THEN
    PERFORM ml.crm_soltar_a_resposta(NEW.contato_id);
  ELSIF NEW.direcao = 'saida' AND NEW.estado = 'enviada' AND TG_OP = 'UPDATE' AND OLD.estado IS DISTINCT FROM 'enviada' AND NEW.parte_de IS NOT NULL
        AND (NEW.texto ~ 'R\$ ?[0-9]' OR ml.tem_o_link('rxsync', NEW.texto))
        AND NOT EXISTS (SELECT 1 FROM ml.crm_fila f WHERE f.mensagem_id = NEW.parte_de AND f.estado = 'pendente' AND f.corpo IS NULL) THEN
    -- O preço ou o link num balão que saiu depois de o fato da primeira parte já ter ido.
    PERFORM ml.crm_anotar(NEW.contato_id, 'escreveu', COALESCE(NEW.enviada_em, now()), NEW.id, CASE WHEN ml.tem_o_link('rxsync', NEW.texto) THEN 'link' ELSE 'preco' END);
  END IF;
  RETURN NULL;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.crm_mostrou(p_mensagem bigint)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT (SELECT jsonb_agg(c.x ORDER BY c.x DESC) FROM (SELECT 'preco' AS x WHERE t.texto ~ 'R\$ ?[0-9]' UNION ALL SELECT 'link' WHERE ml.tem_o_link('rxsync', t.texto)) c)
  FROM (SELECT string_agg(m.texto, ' ') AS texto FROM ml.mensagens m WHERE m.id = p_mensagem OR (m.parte_de = p_mensagem AND m.estado = 'enviada')) t;
$fn$;

CREATE OR REPLACE FUNCTION ml.crm_contar_o_mostrado()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE x record; n integer := 0;
BEGIN
  UPDATE ml.crm_estado SET mostrado_em = now() WHERE id AND contrato_novo AND mostrado_em IS NULL;
  IF NOT FOUND THEN RETURN 0; END IF;
  FOR x IN SELECT DISTINCT ON (p.id) p.id, m.contato_id, m.enviada_em, m.texto FROM ml.crm_pessoas p JOIN ml.contatos k ON k.numero_hmac = p.numero_hmac AND k.marca = 'rxsync'
             JOIN ml.mensagens m ON m.contato_id = k.id AND m.direcao = 'saida' AND m.estado = 'enviada' AND (m.texto ~ 'R\$ ?[0-9]' OR ml.tem_o_link('rxsync', m.texto))
           WHERE p.estado = 'registrada' AND ml.crm_ligado(p.quem) AND m.enviada_em > now() - interval '5 months'
             AND NOT EXISTS (SELECT 1 FROM ml.crm_fila f WHERE f.pessoa_id = p.id AND f.assunto IN ('preco', 'link')) ORDER BY p.id, m.id DESC LOOP
    IF ml.crm_anotar(x.contato_id, 'escreveu', x.enviada_em, NULL, CASE WHEN ml.tem_o_link('rxsync', x.texto) THEN 'link' ELSE 'preco' END, NULL, NULL, '0', true) IS NOT NULL THEN n := n + 1; END IF;
  END LOOP;
  -- E quem está marcado como do Jean sem precisar dele (o fim dos retornos de antes): volta a ser dela.
  PERFORM ml.crm_anotar(p.contato_id, 'resolvido', now()) FROM ml.crm_pessoas p WHERE p.estado = 'registrada' AND p.dono = 'jean' AND p.contato_id IS NOT NULL
    AND (p.acao_id = p.passada_acao_id OR p.precisa_jean = 'retornos_acabaram') AND ml.crm_precisa_jean(p.id) IS NULL;
  RETURN n;
END
$fn$;

CREATE OR REPLACE FUNCTION ml.email_no_texto(p_texto text)
RETURNS text
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT lower(x[1]) FROM regexp_matches(COALESCE(p_texto, ''), '([A-Za-z0-9][A-Za-z0-9._%+-]{0,63}@(?:[A-Za-z0-9-]{1,63}\.)+[A-Za-z]{2,24})', 'g') WITH ORDINALITY AS t(x, n)
  WHERE length(x[1]) <= 200 AND NOT EXISTS (SELECT 1 FROM ml.conhecimento c
      WHERE split_part(lower(x[1]), '@', 2) = regexp_replace(lower(btrim(c.fatos->>'endereco')), '^(https?://)?(www\.)?|[/?#].*$', '', 'g'))
  ORDER BY n DESC LIMIT 1;
$fn$;
COMMENT ON FUNCTION ml.email_no_texto(text) IS 'O último endereço de e-mail escrito num texto, ou vazio; nunca o da própria marca, pelo fato endereco que cada uma publicou (DEC-527, DEC-633).';

-- ---------- 3. O link que vale é reconhecido ----------
DO $do$
BEGIN
  IF EXISTS (SELECT 1 FROM ml.conhecimento WHERE marca = 'rxsync' AND atual) AND NOT ml.tem_o_link('rxsync', ml.fato_publicado('rxsync', 'link_teste')) THEN
    RAISE EXCEPTION 'o link do teste que a RXSync publicou (o fato link_teste) não é um link que dê para reconhecer. Nada mudou.';
  END IF;
END
$do$;
