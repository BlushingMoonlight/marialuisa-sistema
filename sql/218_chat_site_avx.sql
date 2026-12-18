-- 218_chat_site_avx.sql — O chat da Maria no site da AVX e o mordomo da demonstração: o banco (docs/fluxo/chat-site-avx.md,
-- DEC-456, DEC-458; travas 136 e 137). A primeira parte da construção (seção 8, passo 1): só o banco; o workflow 98 vem no
-- PR seguinte e chama estas funções.
-- Quem usa: o 98 (a ml.chat_site_mensagem, a ml.chat_site_historico, a ml.chat_site_conferir_acoes, a
-- ml.chat_site_resposta, a ml.chat_site_falhou e a ml.chat_site_contato); o 02 (a ml.chat_site_limpar); o resumo do dia
-- (a ml.chat_site_do_dia), quando o PR de cada um as ligar.
-- Os touch points avx.chat_site e avx.mordomo_demo nascem desligados e não construídos (trava 87): desligado, nenhuma
-- função grava nada, e a ml.chat_site_mensagem devolve só "desligado".
-- Apaga dado: toda conversa, com ou sem contato, 24 horas depois da última mensagem (a com contato já foi à conversa
-- da pessoa na marca AVX, onde o "pare" e o esquecer valem); o dia da conta, depois de 90 dias (a ml.chat_site_limpar).
-- Pode rodar de novo: sim (IF NOT EXISTS, CREATE OR REPLACE, ON CONFLICT DO NOTHING).
-- O que é:
-- - os touch points avx.chat_site e avx.mordomo_demo (desligados, não construídos);
-- - ml.chat_site_conversas: a conversa, com o id sorteado pelo banco, as contagens, a vez (uma mensagem por vez), o hash
--   do endereço e, quando a pessoa deu o contato, o hash dele e o evento;
-- - ml.chat_site_mensagens: as mensagens, a da pessoa já sem o telefone e o e-mail ("[contato recebido]");
-- - ml.chat_site_dia: a conta do dia (as conversas, o gasto do chat e o aviso técnico, uma vez por dia);
-- - as funções que o 98 chama, com os limites do mini teste da RXSync (rxsync-sistema DEC-135) e os da DEC-456.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- ---------- 1. Os touch points, desligados e não construídos (trava 87) ----------
INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, ordem)
VALUES ('avx.chat_site', 'avx', 'a Maria conversando no site da AVX, em qualquer página e no simulador (docs/fluxo/chat-site-avx.md, DEC-456)', false, false, 97),
       ('avx.mordomo_demo', 'avx', 'o mordomo da demonstração do app no site da AVX, só na casa da demonstração (DEC-456)', false, false, 98)
ON CONFLICT (nome) DO NOTHING;

-- ---------- 2. Os limites (DEC-456; o resto igual ao mini teste da RXSync) ----------
CREATE OR REPLACE FUNCTION ml.chat_site_limites()
RETURNS jsonb
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object(
    'mensagens', 20,       -- por conversa, a Maria e o mordomo somados
    'chamadas', 23,        -- por conversa: 20 mais 3 novas tentativas
    'horas', 6,            -- a vida da conversa
    'por_endereco', 8,     -- conversas por hash do endereço em 24 horas
    'por_contato', 3,      -- conversas com o mesmo contato em 24 horas
    'por_dia', 300,        -- conversas no dia, no total
    'letras', 500,         -- a mensagem da pessoa
    'turnos', 10,          -- o histórico que vai à IA
    'vez_minutos', 2);     -- uma mensagem por vez: a vez some sozinha depois disto, se o 98 cair no meio
$fn$;
COMMENT ON FUNCTION ml.chat_site_limites() IS 'Os limites do chat do site da AVX (DEC-456, trava 136): 20 mensagens e 23 chamadas por conversa, 6 horas, 8 conversas por endereço e 3 por contato em 24 horas, 300 por dia, 500 letras, 10 turnos à IA.';
REVOKE ALL ON FUNCTION ml.chat_site_limites() FROM PUBLIC;

-- ---------- 3. As tabelas ----------
CREATE TABLE IF NOT EXISTS ml.chat_site_conversas (
  id            uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  aberta_em     timestamptz NOT NULL DEFAULT now(),
  ultima_em     timestamptz NOT NULL DEFAULT now(),
  modo          text        NOT NULL CHECK (modo IN ('maria', 'mordomo')),
  mensagens     smallint    NOT NULL DEFAULT 0 CHECK (mensagens BETWEEN 0 AND 20),
  chamadas      smallint    NOT NULL DEFAULT 0 CHECK (chamadas BETWEEN 0 AND 23),
  vez_ate       timestamptz,
  vez_mensagem  bigint,
  endereco_hash text        NOT NULL CHECK (endereco_hash ~ '^[0-9a-f]{64}$'),
  contato_hash  text        CHECK (contato_hash ~ '^[0-9a-f]{64}$'),
  contato_em    timestamptz,
  evento_id     uuid,
  CHECK ((contato_hash IS NULL) = (contato_em IS NULL))
);
CREATE INDEX IF NOT EXISTS chat_site_conversas_endereco ON ml.chat_site_conversas (endereco_hash, aberta_em);
CREATE INDEX IF NOT EXISTS chat_site_conversas_contato ON ml.chat_site_conversas (contato_hash, contato_em) WHERE contato_hash IS NOT NULL;
CREATE INDEX IF NOT EXISTS chat_site_conversas_ultima ON ml.chat_site_conversas (ultima_em);
COMMENT ON TABLE  ml.chat_site_conversas IS 'O chat do site da AVX (DEC-456, DEC-458, trava 136): uma linha por conversa, com o id sorteado pelo banco. Sai 24 horas depois da última mensagem, com ou sem contato.';
COMMENT ON COLUMN ml.chat_site_conversas.id IS 'O id da conversa, sorteado pelo banco (o site só guarda e devolve; nunca escolhe).';
COMMENT ON COLUMN ml.chat_site_conversas.aberta_em IS 'Quando abriu; a conversa vive até 6 horas.';
COMMENT ON COLUMN ml.chat_site_conversas.ultima_em IS 'A última mensagem; a limpeza conta daqui.';
COMMENT ON COLUMN ml.chat_site_conversas.modo IS 'O modo da primeira mensagem: maria (o chat e o simulador) ou mordomo (a demonstração do app).';
COMMENT ON COLUMN ml.chat_site_conversas.mensagens IS 'As mensagens da pessoa que contam, a Maria e o mordomo somados (até 20); a chamada que falhou devolve a mensagem.';
COMMENT ON COLUMN ml.chat_site_conversas.chamadas IS 'As chamadas à IA reservadas (até 23); a que falhou continua contando.';
COMMENT ON COLUMN ml.chat_site_conversas.vez_ate IS 'Uma mensagem por vez: até quando a vez desta mensagem segura a conversa; vazia quando ninguém espera.';
COMMENT ON COLUMN ml.chat_site_conversas.vez_mensagem IS 'A mensagem da pessoa dona da vez: só a resposta ou a falha dela solta a vez (a resposta atrasada não solta a vez de outra).';
COMMENT ON COLUMN ml.chat_site_conversas.endereco_hash IS 'O HMAC do IP do último salto, feito pelo 98 com a chave do servidor; nunca o IP.';
COMMENT ON COLUMN ml.chat_site_conversas.contato_hash IS 'O HMAC do contato que a pessoa deu (o telefone na forma única, ou o e-mail), feito pelo 98; nunca o contato.';
COMMENT ON COLUMN ml.chat_site_conversas.contato_em IS 'Quando o contato virou o formulario.enviado da AVX.';
COMMENT ON COLUMN ml.chat_site_conversas.evento_id IS 'O evento formulario.enviado que o contato gerou (ml.api_eventos), para ligar a conversa à pessoa.';
REVOKE ALL ON ml.chat_site_conversas FROM PUBLIC;

CREATE TABLE IF NOT EXISTS ml.chat_site_mensagens (
  id          bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  conversa_id uuid        NOT NULL REFERENCES ml.chat_site_conversas ON DELETE CASCADE,
  em          timestamptz NOT NULL DEFAULT now(),
  quem        text        NOT NULL CHECK (quem IN ('pessoa', 'maria', 'mordomo')),
  texto       text        NOT NULL CHECK (length(texto) BETWEEN 1 AND 2000),
  contexto    jsonb       CHECK (contexto IS NULL OR (jsonb_typeof(contexto) = 'object' AND octet_length(contexto::text) <= 4096)),
  acoes       jsonb       CHECK (acoes IS NULL OR jsonb_typeof(acoes) = 'array'),
  CHECK (quem = 'mordomo' OR acoes IS NULL),
  CHECK (quem = 'pessoa' OR contexto IS NULL)
);
CREATE INDEX IF NOT EXISTS chat_site_mensagens_conversa ON ml.chat_site_mensagens (conversa_id, id);
COMMENT ON TABLE  ml.chat_site_mensagens IS 'As mensagens do chat do site da AVX (trava 136): a da pessoa é texto de terceiro e já chega sem o telefone e o e-mail ("[contato recebido]"); a fala dela e a do mordomo, depois da conferência de saída.';
COMMENT ON COLUMN ml.chat_site_mensagens.conversa_id IS 'A conversa; sai com ela.';
COMMENT ON COLUMN ml.chat_site_mensagens.em IS 'Quando foi gravada.';
COMMENT ON COLUMN ml.chat_site_mensagens.quem IS 'pessoa (texto de terceiro), maria ou mordomo.';
COMMENT ON COLUMN ml.chat_site_mensagens.texto IS 'O texto: o da pessoa já sem o contato, até 500 letras na entrada; a fala, até 2.000.';
COMMENT ON COLUMN ml.chat_site_mensagens.contexto IS 'Na mensagem da pessoa: o contexto curto do simulador (os ambientes e os itens do catálogo) ou o retrato da casa da demonstração, como dado; até 4 KB.';
COMMENT ON COLUMN ml.chat_site_mensagens.acoes IS 'Na fala do mordomo: as ações que passaram na lista fechada (trava 137).';
REVOKE ALL ON ml.chat_site_mensagens FROM PUBLIC;

CREATE TABLE IF NOT EXISTS ml.chat_site_dia (
  dia         date        PRIMARY KEY,
  conversas   integer     NOT NULL DEFAULT 0 CHECK (conversas >= 0),
  com_contato integer     NOT NULL DEFAULT 0 CHECK (com_contato >= 0),
  gasto_reais numeric     NOT NULL DEFAULT 0 CHECK (gasto_reais >= 0),
  avisado_em  timestamptz
);
COMMENT ON TABLE  ml.chat_site_dia IS 'A conta do dia do chat do site da AVX (dia de Brasília; DEC-456): as conversas, as que deram contato, o gasto do chat e o aviso técnico, uma vez por dia. Só números.';
COMMENT ON COLUMN ml.chat_site_dia.dia IS 'O dia de Brasília.';
COMMENT ON COLUMN ml.chat_site_dia.conversas IS 'As conversas abertas no dia (o teto é 300).';
COMMENT ON COLUMN ml.chat_site_dia.com_contato IS 'As conversas do dia em que a pessoa deixou o contato (o resumo do dia).';
COMMENT ON COLUMN ml.chat_site_dia.gasto_reais IS 'O gasto do chat com a IA no dia, em reais, somado pelo 98 a cada chamada; para na metade do teto do dia (R$ 20).';
COMMENT ON COLUMN ml.chat_site_dia.avisado_em IS 'Quando saiu o aviso técnico do dia (o teto das conversas ou a parte da verba); uma vez por dia.';
REVOKE ALL ON ml.chat_site_dia FROM PUBLIC;

-- ---------- 4. As peças ----------
CREATE OR REPLACE FUNCTION ml.chat_site_ligado(p_modo text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT ml.touch_point_ligado('avx.chat_site')
     AND (p_modo = 'maria' OR (p_modo = 'mordomo' AND ml.touch_point_ligado('avx.mordomo_demo')));
$fn$;
COMMENT ON FUNCTION ml.chat_site_ligado(text) IS 'Se o modo pode agir: a Maria com o avx.chat_site; o mordomo com o avx.chat_site e o avx.mordomo_demo (trava 87, travas 136 e 137).';
REVOKE ALL ON FUNCTION ml.chat_site_ligado(text) FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chat_site_hoje()
RETURNS date
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT (now() AT TIME ZONE 'America/Sao_Paulo')::date;
$fn$;
COMMENT ON FUNCTION ml.chat_site_hoje() IS 'O dia de Brasília, para a conta do dia do chat do site.';
REVOKE ALL ON FUNCTION ml.chat_site_hoje() FROM PUBLIC;

-- O contato por regra fixa (trava 136): o e-mail e o telefone saem do texto antes de gravar e antes do histórico, e no
-- lugar fica "[contato recebido]". Volta o texto limpo e, à parte, o primeiro e-mail e o primeiro telefone que viram um
-- número de verdade (a forma única da ml.normalizar_numero). Nunca pelo que a IA escreveu.
CREATE OR REPLACE FUNCTION ml.chat_site_tirar_contato(p_texto text)
RETURNS jsonb
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_t text := COALESCE(p_texto, '');
  v_email text; v_tel text; m text[]; v_dig text;
  c_marca constant text := '[contato recebido]';
BEGIN
  v_email := lower(substring(v_t from '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}'));
  v_t := regexp_replace(v_t, '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}', c_marca, 'g');
  -- O telefone: a sequência inteira de dígitos com os separadores de sempre (espaço, ponto, traço, parênteses, o + na
  -- frente), sem teto de tamanho, para nunca cortar um número espaçado no meio. Com 10 dígitos ou mais, a sequência
  -- inteira sai do texto (também o número longo que não é telefone, ou dois colados); só a sequência inteira com 10 a
  -- 13 dígitos (com o DDD, com ou sem o 55) e na forma única é o telefone.
  FOR m IN SELECT regexp_matches(v_t, '(?:[+(][+( ]*)?[0-9][0-9 ().-]*[0-9]', 'g') LOOP
    v_dig := regexp_replace(m[1], '[^0-9]', '', 'g');
    IF length(v_dig) >= 10 THEN
      v_t := replace(v_t, m[1], c_marca);
      IF v_tel IS NULL AND length(v_dig) <= 13 THEN v_tel := ml.normalizar_numero(v_dig); END IF;
    END IF;
  END LOOP;
  RETURN jsonb_build_object('texto', v_t, 'telefone', v_tel, 'email', CASE WHEN length(v_email) <= 160 THEN v_email END);
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_tirar_contato(text) IS 'O contato por regra fixa (trava 136): troca o e-mail e toda sequência de 10 dígitos ou mais por "[contato recebido]" e devolve à parte o primeiro e-mail e o primeiro telefone na forma única.';
REVOKE ALL ON FUNCTION ml.chat_site_tirar_contato(text) FROM PUBLIC;

-- O aviso técnico do dia, uma vez por dia (seção 6 do fluxo): true só na primeira vez; a linha do dia já está travada.
CREATE OR REPLACE FUNCTION ml.chat_site_avisar_hoje()
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  UPDATE ml.chat_site_dia SET avisado_em = now() WHERE dia = ml.chat_site_hoje() AND avisado_em IS NULL;
  RETURN FOUND;
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_avisar_hoje() IS 'O aviso técnico do chat do site (o teto das conversas ou a parte da verba): true uma vez por dia.';
REVOKE ALL ON FUNCTION ml.chat_site_avisar_hoje() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chat_site_limite(p_codigo text, p_avisar boolean DEFAULT false)
RETURNS jsonb
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('resultado', 'limite', 'codigo', p_codigo, 'avisar', COALESCE(p_avisar, false));
$fn$;
COMMENT ON FUNCTION ml.chat_site_limite(text, boolean) IS 'A resposta de limite: só o código (conversa, ocupada, pessoa, dia ou verba), sem texto; avisar só quando o aviso técnico do dia sai.';
REVOKE ALL ON FUNCTION ml.chat_site_limite(text, boolean) FROM PUBLIC;

-- ---------- 5. A mensagem da pessoa (o 98, antes da IA) ----------
-- Confere o touch point, os campos e os limites com a trava no banco; abre a conversa (id sorteado aqui) ou reserva a vez
-- na que existe; tira o contato do texto e grava a mensagem já limpa. Desligado: nada grava.
CREATE OR REPLACE FUNCTION ml.chat_site_mensagem(p_conversa uuid, p_modo text, p_texto text, p_contexto jsonb, p_endereco_hash text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  l jsonb := ml.chat_site_limites();
  v_hoje date := ml.chat_site_hoje();
  v_texto text; c ml.chat_site_conversas; d ml.chat_site_dia; x jsonb; v_msg bigint; v_teto numeric;
BEGIN
  -- Sem o touch point do modo, nada grava nem chama a IA (travas 87, 136 e 137).
  IF NOT ml.chat_site_ligado(p_modo) THEN RETURN jsonb_build_object('resultado', 'desligado'); END IF;
  -- Os campos: o modo, o texto (até 500 letras, sem os controles), o contexto curto e o hash do endereço.
  v_texto := btrim(regexp_replace(regexp_replace(COALESCE(p_texto, ''), E'\r\n?', E'\n', 'g'), E'[\\x01-\\x09\\x0B-\\x1F\\x7F]', ' ', 'g'));
  IF v_texto = '' OR length(v_texto) > (l->>'letras')::int THEN RETURN jsonb_build_object('resultado', 'erro', 'campo', 'texto'); END IF;
  IF p_contexto IS NOT NULL AND (jsonb_typeof(p_contexto) <> 'object' OR octet_length(p_contexto::text) > 4096) THEN
    RETURN jsonb_build_object('resultado', 'erro', 'campo', 'contexto');
  END IF;
  IF COALESCE(p_endereco_hash, '') !~ '^[0-9a-f]{64}$' THEN RETURN jsonb_build_object('resultado', 'erro', 'campo', 'endereco'); END IF;

  -- A linha do dia, travada: duas conversas ao mesmo tempo não passam do teto nem avisam duas vezes.
  INSERT INTO ml.chat_site_dia (dia) VALUES (v_hoje) ON CONFLICT (dia) DO NOTHING;
  SELECT * INTO d FROM ml.chat_site_dia WHERE dia = v_hoje FOR UPDATE;

  IF p_conversa IS NULL THEN
    -- Conversa nova: 8 por endereço em 24 horas e 300 no dia.
    IF (SELECT count(*) FROM ml.chat_site_conversas
        WHERE endereco_hash = p_endereco_hash AND aberta_em > now() - interval '24 hours') >= (l->>'por_endereco')::int THEN
      RETURN ml.chat_site_limite('pessoa');
    END IF;
    IF d.conversas >= (l->>'por_dia')::int THEN RETURN ml.chat_site_limite('dia', ml.chat_site_avisar_hoje()); END IF;
  ELSE
    SELECT * INTO c FROM ml.chat_site_conversas WHERE id = p_conversa FOR UPDATE;
    IF NOT FOUND OR c.aberta_em < now() - make_interval(hours => (l->>'horas')::int) THEN RETURN ml.chat_site_limite('conversa'); END IF;
    IF c.mensagens >= (l->>'mensagens')::int OR c.chamadas >= (l->>'chamadas')::int THEN RETURN ml.chat_site_limite('conversa'); END IF;
    IF c.vez_ate > now() THEN RETURN ml.chat_site_limite('ocupada'); END IF;
  END IF;

  -- O dinheiro: o teto de verba de sempre (trava 62) e a parte do chat no dia, a metade do teto do dia (DEC-456).
  x := ml.verba_conta();
  IF x->>'corta' IS NOT NULL THEN RETURN ml.chat_site_limite('verba'); END IF;
  v_teto := COALESCE((x->>'teto_dia')::numeric, 40) / 2;
  IF d.gasto_reais >= v_teto THEN RETURN ml.chat_site_limite('verba', ml.chat_site_avisar_hoje()); END IF;

  IF p_conversa IS NULL THEN
    INSERT INTO ml.chat_site_conversas (modo, endereco_hash) VALUES (p_modo, p_endereco_hash) RETURNING * INTO c;
    UPDATE ml.chat_site_dia SET conversas = conversas + 1 WHERE dia = v_hoje;
  END IF;
  -- A vez desta mensagem: uma por vez; a mensagem e a chamada contam já.
  UPDATE ml.chat_site_conversas
  SET mensagens = mensagens + 1, chamadas = chamadas + 1, ultima_em = now(),
      vez_ate = now() + make_interval(mins => (l->>'vez_minutos')::int)
  WHERE id = c.id RETURNING * INTO c;

  -- O contato sai do texto antes de gravar (trava 136); vai à parte, para o 98.
  x := ml.chat_site_tirar_contato(v_texto);
  INSERT INTO ml.chat_site_mensagens (conversa_id, quem, texto, contexto)
  VALUES (c.id, 'pessoa', left(x->>'texto', 2000), p_contexto) RETURNING id INTO v_msg;
  UPDATE ml.chat_site_conversas SET vez_mensagem = v_msg WHERE id = c.id;

  RETURN jsonb_build_object('resultado', 'ok', 'conversa', c.id, 'mensagem', v_msg, 'texto', left(x->>'texto', 2000),
    'contato', CASE WHEN x->>'telefone' IS NOT NULL OR x->>'email' IS NOT NULL
                    THEN jsonb_strip_nulls(jsonb_build_object('telefone', x->>'telefone', 'email', x->>'email')) END,
    'restam', (l->>'mensagens')::int - c.mensagens);
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_mensagem(uuid, text, text, jsonb, text) IS 'Workflow 98, antes da IA: o touch point do modo, os campos e os limites com trava (DEC-456, trava 136); abre a conversa (id sorteado aqui) ou reserva a vez; grava a mensagem já sem o contato e devolve o contato achado à parte. Desligado: nada grava.';
REVOKE ALL ON FUNCTION ml.chat_site_mensagem(uuid, text, text, jsonb, text) FROM PUBLIC;

-- ---------- 6. O histórico que vai à IA ----------
CREATE OR REPLACE FUNCTION ml.chat_site_historico(p_conversa uuid)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT COALESCE(jsonb_agg(jsonb_build_object('quem', h.quem, 'texto', h.texto) ORDER BY h.id), '[]'::jsonb)
  FROM (SELECT m.id, m.quem, m.texto FROM ml.chat_site_mensagens m
        JOIN ml.chat_site_conversas c ON c.id = m.conversa_id
        WHERE m.conversa_id = p_conversa AND c.aberta_em > now() - make_interval(hours => (ml.chat_site_limites()->>'horas')::int)
        ORDER BY m.id DESC LIMIT 2 * (ml.chat_site_limites()->>'turnos')::int) h;
$fn$;
COMMENT ON FUNCTION ml.chat_site_historico(uuid) IS 'Workflow 98: os últimos 10 turnos da conversa, lidos do banco (o site nunca manda o histórico); a mensagem da pessoa é texto de terceiro e já está sem o contato (trava 136).';
REVOKE ALL ON FUNCTION ml.chat_site_historico(uuid) FROM PUBLIC;

-- ---------- 7. A lista fechada das ações do mordomo (DEC-456, trava 137) ----------
-- luz e cortina (0 a 100), clima (desligado ou 18 a 28 graus), musica (desligado ou volume 0 a 100), cada uma num
-- cômodo da demonstração, e cena (só as cenas da demonstração). Os cômodos e as cenas vêm do retrato da casa da
-- demonstração, pelo 98 (só chaves curtas); a lista final sai com a planta, no PR do site. O que não bate sai.
CREATE OR REPLACE FUNCTION ml.chat_site_conferir_acoes(p_acoes jsonb, p_comodos text[], p_cenas text[])
RETURNS jsonb
LANGUAGE plpgsql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  a jsonb; v_ok jsonb := '[]'; v_recusadas int := 0; v_tipo text; v_com text; v_val jsonb; v_n numeric; v_bom boolean;
  v_comodos text[] := ARRAY(SELECT x FROM unnest(COALESCE(p_comodos, '{}')) x WHERE x ~ '^[a-z0-9_]{1,30}$' LIMIT 20);
  v_cenas text[] := ARRAY(SELECT x FROM unnest(COALESCE(p_cenas, '{}')) x WHERE x ~ '^[a-z0-9_]{1,30}$' LIMIT 20);
BEGIN
  IF jsonb_typeof(p_acoes) IS DISTINCT FROM 'array' THEN
    RETURN jsonb_build_object('acoes', '[]'::jsonb, 'recusadas', CASE WHEN p_acoes IS NULL OR p_acoes = 'null' THEN 0 ELSE 1 END);
  END IF;
  FOR a IN SELECT e FROM jsonb_array_elements(p_acoes) e LOOP
    v_bom := false;
    IF jsonb_typeof(a) = 'object' AND jsonb_array_length(v_ok) < 10 THEN
      v_tipo := a->>'tipo'; v_com := a->>'comodo'; v_val := a->'valor';
      v_n := CASE WHEN jsonb_typeof(v_val) = 'number' AND (v_val::text) ~ '^[0-9]{1,3}$' THEN (v_val::text)::numeric END;
      IF v_tipo IN ('luz', 'cortina', 'clima', 'musica')
         AND NOT EXISTS (SELECT 1 FROM jsonb_object_keys(a) k WHERE k NOT IN ('tipo', 'comodo', 'valor'))
         AND v_com = ANY (v_comodos) THEN
        v_bom := CASE v_tipo
          WHEN 'luz' THEN v_n BETWEEN 0 AND 100
          WHEN 'cortina' THEN v_n BETWEEN 0 AND 100
          WHEN 'clima' THEN v_n BETWEEN 18 AND 28 OR v_val = '"desligado"'::jsonb
          WHEN 'musica' THEN v_n BETWEEN 0 AND 100 OR v_val = '"desligado"'::jsonb END;
      ELSIF v_tipo = 'cena'
         AND NOT EXISTS (SELECT 1 FROM jsonb_object_keys(a) k WHERE k NOT IN ('tipo', 'valor'))
         AND jsonb_typeof(v_val) = 'string' AND (v_val #>> '{}') = ANY (v_cenas) THEN
        v_bom := true;
      END IF;
    END IF;
    IF COALESCE(v_bom, false) THEN
      v_ok := v_ok || jsonb_build_array(CASE WHEN v_tipo = 'cena' THEN jsonb_build_object('tipo', 'cena', 'valor', v_val)
                                             ELSE jsonb_build_object('tipo', v_tipo, 'comodo', v_com, 'valor', v_val) END);
    ELSE
      v_recusadas := v_recusadas + 1;
    END IF;
  END LOOP;
  RETURN jsonb_build_object('acoes', v_ok, 'recusadas', v_recusadas);
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_conferir_acoes(jsonb, text[], text[]) IS 'Workflow 98: a lista fechada das ações do mordomo (DEC-456, trava 137): luz, cortina, clima, musica nos cômodos da demonstração e cena nas cenas dela, com as faixas; o que não bate sai (até 10 ações).';
REVOKE ALL ON FUNCTION ml.chat_site_conferir_acoes(jsonb, text[], text[]) FROM PUBLIC;

-- ---------- 8. A resposta e a chamada que não deu resposta ----------
-- O gasto da chamada entra na parte do chat no dia (a ml.verba_conta, do diário, continua sendo a conta do teto).
CREATE OR REPLACE FUNCTION ml.chat_site_somar_gasto(p_custo_reais numeric)
RETURNS void
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  IF COALESCE(p_custo_reais, 0) <= 0 THEN RETURN; END IF;
  INSERT INTO ml.chat_site_dia (dia, gasto_reais) VALUES (ml.chat_site_hoje(), least(p_custo_reais, 1000))
  ON CONFLICT (dia) DO UPDATE SET gasto_reais = ml.chat_site_dia.gasto_reais + EXCLUDED.gasto_reais;
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_somar_gasto(numeric) IS 'Soma o gasto de uma chamada do chat do site na conta do dia (a parte do chat, DEC-456).';
REVOKE ALL ON FUNCTION ml.chat_site_somar_gasto(numeric) FROM PUBLIC;

-- A fala que passou pela conferência de saída: grava a fala (e, no mordomo, só as ações que passam na lista fechada,
-- conferidas de novo aqui), soma o gasto e solta a vez.
CREATE OR REPLACE FUNCTION ml.chat_site_resposta(p_conversa uuid, p_mensagem bigint, p_modo text, p_fala text, p_acoes jsonb, p_comodos text[], p_cenas text[], p_custo_reais numeric)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE c ml.chat_site_conversas; v_fala text; a jsonb;
BEGIN
  PERFORM ml.chat_site_somar_gasto(p_custo_reais);
  SELECT * INTO c FROM ml.chat_site_conversas WHERE id = p_conversa FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('resultado', 'erro', 'campo', 'conversa'); END IF;
  -- Só a resposta da mensagem dona da vez grava e solta a vez; a atrasada (a vez passou para outra mensagem) não.
  IF c.vez_mensagem IS DISTINCT FROM p_mensagem THEN RETURN jsonb_build_object('resultado', 'sem_vez'); END IF;
  UPDATE ml.chat_site_conversas SET vez_ate = NULL, vez_mensagem = NULL, ultima_em = now() WHERE id = c.id;
  IF NOT ml.chat_site_ligado(p_modo) THEN RETURN jsonb_build_object('resultado', 'desligado'); END IF;
  v_fala := left(btrim(COALESCE(p_fala, '')), 2000);
  IF v_fala = '' THEN RETURN jsonb_build_object('resultado', 'erro', 'campo', 'fala'); END IF;
  a := CASE WHEN p_modo = 'mordomo' THEN ml.chat_site_conferir_acoes(p_acoes, p_comodos, p_cenas) END;
  INSERT INTO ml.chat_site_mensagens (conversa_id, quem, texto, acoes)
  VALUES (c.id, p_modo, v_fala, a->'acoes');
  RETURN jsonb_build_object('resultado', 'ok', 'fala', v_fala, 'acoes', COALESCE(a->'acoes', '[]'::jsonb),
    'recusadas', COALESCE((a->>'recusadas')::int, 0));
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_resposta(uuid, bigint, text, text, jsonb, text[], text[], numeric) IS 'Workflow 98, depois da conferência de saída: soma o gasto do chat no dia e, só se a vez ainda é da mensagem, grava a fala (no mordomo, só as ações da lista fechada, trava 137) e solta a vez.';
REVOKE ALL ON FUNCTION ml.chat_site_resposta(uuid, bigint, text, text, jsonb, text[], text[], numeric) FROM PUBLIC;

-- A chamada que falhou ou que a conferência de saída segurou: devolve a mensagem (a chamada continua contando, como no
-- mini teste), soma o gasto e solta a vez. Nada da fala é gravado.
CREATE OR REPLACE FUNCTION ml.chat_site_falhou(p_conversa uuid, p_mensagem bigint, p_custo_reais numeric)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
BEGIN
  PERFORM ml.chat_site_somar_gasto(p_custo_reais);
  UPDATE ml.chat_site_conversas SET mensagens = greatest(mensagens - 1, 0), vez_ate = NULL, vez_mensagem = NULL, ultima_em = now()
  WHERE id = p_conversa AND vez_mensagem = p_mensagem;
  RETURN jsonb_build_object('resultado', CASE WHEN FOUND THEN 'ok' ELSE 'sem_vez' END);
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_falhou(uuid, bigint, numeric) IS 'Workflow 98: a chamada que falhou ou foi segurada soma o gasto e, só se a vez ainda é da mensagem, devolve a mensagem (a chamada conta) e solta a vez (DEC-456).';
REVOKE ALL ON FUNCTION ml.chat_site_falhou(uuid, bigint, numeric) FROM PUBLIC;

-- ---------- 9. O contato vira o formulario.enviado da AVX (seção 3 do fluxo; travas 95 e 136) ----------
-- O 98 manda o contato que a ml.chat_site_mensagem achou, o HMAC do telefone (como o 95) e o HMAC do contato (o
-- telefone na forma única, ou o e-mail) para o limite de 3 conversas por contato em 24 horas, e a versão da Política
-- que o chat mostrou. Vira o mesmo evento da ficha do site, com a entrada "chat do site" e a base legal do pedido do
-- titular, pela mesma porta (ml.api_receber_evento_da_marca): o aviso do lead novo e a resposta uma vez seguem o
-- caminho de sempre (seção 3.8 do negocios.md). Uma vez por conversa. A frase que vai ao aviso é a última da pessoa, já
-- sem o contato.
CREATE OR REPLACE FUNCTION ml.chat_site_contato(p_conversa uuid, p_telefone text, p_email text, p_telefone_hmac text,
                                                p_contato_hash text, p_politica_versao text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  c ml.chat_site_conversas; v_tel text; v_email text; v_frase text; v_corpo jsonb; v_id uuid := gen_random_uuid(); r jsonb;
BEGIN
  IF NOT ml.chat_site_ligado('maria') THEN RETURN jsonb_build_object('resultado', 'desligado'); END IF;
  SELECT * INTO c FROM ml.chat_site_conversas WHERE id = p_conversa FOR UPDATE;
  IF NOT FOUND OR c.aberta_em < now() - make_interval(hours => (ml.chat_site_limites()->>'horas')::int) THEN
    RETURN ml.chat_site_limite('conversa');
  END IF;
  IF c.contato_em IS NOT NULL THEN RETURN jsonb_build_object('resultado', 'ja_recebido', 'evento_id', c.evento_id); END IF;
  -- O contato, de novo pela regra fixa: o telefone na forma única, o e-mail no formato; ao menos um.
  v_tel := CASE WHEN COALESCE(p_telefone, '') <> '' THEN ml.normalizar_numero(regexp_replace(p_telefone, '[^0-9]', '', 'g')) END;
  IF COALESCE(p_telefone, '') <> '' AND (v_tel IS NULL OR v_tel <> p_telefone) THEN RETURN jsonb_build_object('resultado', 'erro', 'campo', 'telefone'); END IF;
  v_email := NULLIF(lower(btrim(COALESCE(p_email, ''))), '');
  IF v_email IS NOT NULL AND (length(v_email) > 160 OR v_email !~ '^[a-z0-9._%+-]+@[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}$') THEN
    RETURN jsonb_build_object('resultado', 'erro', 'campo', 'email');
  END IF;
  IF v_tel IS NULL AND v_email IS NULL THEN RETURN jsonb_build_object('resultado', 'erro', 'campo', 'contato'); END IF;
  IF COALESCE(p_contato_hash, '') !~ '^[0-9a-f]{64}$' THEN RETURN jsonb_build_object('resultado', 'erro', 'campo', 'contato_hash'); END IF;
  IF COALESCE(p_politica_versao, '') !~ '^\d{4}-\d{2}-v\d{1,3}$' THEN RETURN jsonb_build_object('resultado', 'erro', 'campo', 'politica'); END IF;
  -- 3 conversas por contato em 24 horas, com a trava pelo hash do contato (duas conversas ao mesmo tempo não passam).
  PERFORM pg_advisory_xact_lock(hashtextextended('chat_site_contato:' || p_contato_hash, 0));
  IF (SELECT count(*) FROM ml.chat_site_conversas
      WHERE contato_hash = p_contato_hash AND contato_em > now() - interval '24 hours') >= (ml.chat_site_limites()->>'por_contato')::int THEN
    RETURN ml.chat_site_limite('pessoa');
  END IF;
  SELECT m.texto INTO v_frase FROM ml.chat_site_mensagens m WHERE m.conversa_id = c.id AND m.quem = 'pessoa' ORDER BY m.id DESC LIMIT 1;
  v_corpo := jsonb_build_object(
    'versao', 1, 'evento_id', v_id, 'tipo', 'formulario.enviado',
    'ocorrido_em', to_char(now() AT TIME ZONE 'America/Sao_Paulo', 'YYYY-MM-DD"T"HH24:MI:SS') || '-03:00',
    'pessoa', jsonb_strip_nulls(jsonb_build_object('telefone', v_tel, 'email', v_email)),
    'origem', jsonb_build_object('canal', 'chat do site'),
    'consentimento', jsonb_build_object('base_legal', 'pedido_do_titular', 'texto_versao', p_politica_versao),
    'dados', jsonb_strip_nulls(jsonb_build_object('formulario', 'chat-site', 'mensagem', ml.texto_curto(v_frase, 200))));
  r := ml.api_receber_evento_da_marca('avx', v_corpo, octet_length(v_corpo::text), CASE WHEN v_tel IS NOT NULL THEN p_telefone_hmac END);
  IF COALESCE((r->>'codigo')::int, 0) NOT IN (200, 202) THEN
    RETURN jsonb_build_object('resultado', 'erro', 'campo', 'evento', 'codigo', (r->>'codigo')::int);
  END IF;
  UPDATE ml.chat_site_conversas SET contato_hash = p_contato_hash, contato_em = now(), evento_id = v_id WHERE id = c.id;
  UPDATE ml.chat_site_dia SET com_contato = com_contato + 1 WHERE dia = ml.chat_site_hoje();
  RETURN jsonb_build_object('resultado', 'ok', 'evento_id', v_id);
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_contato(uuid, text, text, text, text, text) IS 'Workflow 98: o contato achado por regra fixa vira o formulario.enviado da AVX, entrada "chat do site", base legal do pedido do titular, com a versão da Política (travas 95 e 136); uma vez por conversa, 3 conversas por contato em 24 horas.';
REVOKE ALL ON FUNCTION ml.chat_site_contato(uuid, text, text, text, text, text) FROM PUBLIC;

-- ---------- 10. A limpeza e o resumo ----------
CREATE OR REPLACE FUNCTION ml.chat_site_limpar()
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE v_sem int; v_com int;
BEGIN
  -- Toda conversa, 24 horas depois da última mensagem (DEC-456, DEC-458, trava 136). A com contato não fica aqui: ela
  -- vai à conversa da pessoa na marca AVX (Q-179), onde o "pare" e o esquecer valem.
  WITH x AS (DELETE FROM ml.chat_site_conversas WHERE ultima_em < now() - interval '24 hours' RETURNING contato_em)
  SELECT count(*) FILTER (WHERE contato_em IS NULL), count(*) FILTER (WHERE contato_em IS NOT NULL) INTO v_sem, v_com FROM x;
  DELETE FROM ml.chat_site_dia WHERE dia < ml.chat_site_hoje() - 90;
  RETURN jsonb_build_object('sem_contato', v_sem, 'com_contato', v_com);
END
$fn$;
COMMENT ON FUNCTION ml.chat_site_limpar() IS 'Workflow 02: apaga toda conversa do chat do site, com ou sem contato, 24 horas depois da última mensagem, e a conta do dia depois de 90 dias (DEC-456, DEC-458, trava 136).';
REVOKE ALL ON FUNCTION ml.chat_site_limpar() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.chat_site_do_dia(p_dia date)
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT jsonb_build_object('conversas', COALESCE(d.conversas, 0), 'com_contato', COALESCE(d.com_contato, 0))
  FROM (SELECT p_dia AS dia) x LEFT JOIN ml.chat_site_dia d ON d.dia = x.dia;
$fn$;
COMMENT ON FUNCTION ml.chat_site_do_dia(date) IS 'O resumo do dia (DEC-262): as conversas no site e quantas deixaram o contato; só números.';
REVOKE ALL ON FUNCTION ml.chat_site_do_dia(date) FROM PUBLIC;
