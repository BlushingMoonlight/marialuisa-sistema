-- 092_painel.sql. O que é: a leitura do painel de TV e a entrada da TV (DEC-282; o fluxo em `docs/fluxo/painel.md`,
-- DEC-281; trava 70). Quem usa: o workflow 84 ("Empresa - Painel de TV"), chamado pela página do `marialuisa-painel`,
-- que entra depois de o Jean aprovar o protótipo (Q-133). Nasce desligado: o touch point `geral.painel` entra
-- "a construir", e tudo responde "desligado" até a página existir e o Jean ligar pelo 81.
--   - ml.painel_codigos: o código de 6 dígitos que vai ao WhatsApp do Jean, guardado só como SHA-256;
--   - ml.painel_aparelhos: o aparelho lembrado (a lembrança muda a cada uso), só o SHA-256, um por vez;
--   - ml.painel_sessoes: a sessão de 12 horas, só o SHA-256;
--   - ml.painel_pedido(acao, hash): a única função que o 84 chama: "codigo", "entrar", "renovar" e "ler".
-- O n8n faz o SHA-256 do que chega (o código, a lembrança e a sessão nunca chegam ao banco em texto); o banco sorteia o
-- que sai e devolve uma vez só. A leitura devolve só números (trava 70).
-- Pode rodar de novo: `IF NOT EXISTS`, `CREATE OR REPLACE`, `ON CONFLICT DO NOTHING` e `GRANT`.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

INSERT INTO ml.touch_points (nome, marca, o_que, ligado, construido, comando, ordem) VALUES
  ('geral.painel', NULL, 'o painel de TV (DEC-219, DEC-281): a leitura dos totais e a entrada da TV', false, false, NULL, 7)
ON CONFLICT (nome) DO NOTHING;

CREATE TABLE IF NOT EXISTS ml.painel_codigos (
  id         bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  hash       text        NOT NULL CHECK (hash ~ '^[0-9a-f]{64}$'),
  erros      smallint    NOT NULL DEFAULT 0 CHECK (erros BETWEEN 0 AND 5),
  criado_em  timestamptz NOT NULL DEFAULT now(),
  vence_em   timestamptz NOT NULL,
  usado_em   timestamptz,
  anulado    boolean     NOT NULL DEFAULT false
);
COMMENT ON TABLE  ml.painel_codigos IS 'Cada código de entrada da TV (DEC-282): 6 dígitos ao WhatsApp do Jean, 10 minutos, uma vez, até 5 erros.';
COMMENT ON COLUMN ml.painel_codigos.id IS 'O número do pedido.';
COMMENT ON COLUMN ml.painel_codigos.hash IS 'O SHA-256 do código, sem o código em texto. Com 6 dígitos, o SHA-256 não esconde o código de quem lê o banco: o que protege são os 10 minutos, o uso único e os 5 erros.';
COMMENT ON COLUMN ml.painel_codigos.erros IS 'Quantas vezes erraram este código; no 5º, ele é anulado.';
COMMENT ON COLUMN ml.painel_codigos.criado_em IS 'Quando foi pedido (conta os limites: 1 por minuto, 3 por hora, 10 por dia).';
COMMENT ON COLUMN ml.painel_codigos.vence_em IS 'Quando vence (10 minutos).';
COMMENT ON COLUMN ml.painel_codigos.usado_em IS 'Quando entrou com ele.';
COMMENT ON COLUMN ml.painel_codigos.anulado IS 'Anulado por 5 erros ou por um código novo.';

CREATE TABLE IF NOT EXISTS ml.painel_aparelhos (
  id          bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  hash        text        NOT NULL UNIQUE CHECK (hash ~ '^[0-9a-f]{64}$'),
  criado_em   timestamptz NOT NULL DEFAULT now(),
  usado_em    timestamptz NOT NULL DEFAULT now(),
  anterior    text        CHECK (anterior ~ '^[0-9a-f]{64}$'),
  vence_em    timestamptz NOT NULL,
  encerrado_em timestamptz
);
COMMENT ON TABLE  ml.painel_aparelhos IS 'O aparelho lembrado da TV (DEC-282): um por vez; 30 dias sem uso e 90 no máximo.';
COMMENT ON COLUMN ml.painel_aparelhos.id IS 'O número do aparelho.';
COMMENT ON COLUMN ml.painel_aparelhos.hash IS 'O SHA-256 da lembrança de agora; muda a cada uso.';
COMMENT ON COLUMN ml.painel_aparelhos.criado_em IS 'Quando a TV entrou com o código.';
COMMENT ON COLUMN ml.painel_aparelhos.usado_em IS 'O último uso da lembrança (30 dias sem uso, e ela vence).';
COMMENT ON COLUMN ml.painel_aparelhos.anterior IS 'O SHA-256 da lembrança de antes: vale 2 minutos depois da troca (a resposta que se perdeu); usada depois, encerra o aparelho.';
COMMENT ON COLUMN ml.painel_aparelhos.vence_em IS 'O fim (90 dias depois da entrada).';
COMMENT ON COLUMN ml.painel_aparelhos.encerrado_em IS 'Quando outra entrada o encerrou.';

CREATE TABLE IF NOT EXISTS ml.painel_sessoes (
  id          bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  aparelho_id bigint      NOT NULL REFERENCES ml.painel_aparelhos ON DELETE CASCADE,
  hash        text        NOT NULL UNIQUE CHECK (hash ~ '^[0-9a-f]{64}$'),
  criada_em   timestamptz NOT NULL DEFAULT now(),
  vence_em    timestamptz NOT NULL,
  encerrada_em timestamptz
);
COMMENT ON TABLE  ml.painel_sessoes IS 'A sessão da TV (DEC-282): 12 horas, uma por aparelho.';
COMMENT ON COLUMN ml.painel_sessoes.id IS 'O número da sessão.';
COMMENT ON COLUMN ml.painel_sessoes.aparelho_id IS 'O aparelho da sessão.';
COMMENT ON COLUMN ml.painel_sessoes.hash IS 'O SHA-256 da sessão.';
COMMENT ON COLUMN ml.painel_sessoes.criada_em IS 'Quando começou.';
COMMENT ON COLUMN ml.painel_sessoes.vence_em IS 'Quando vence (12 horas).';
COMMENT ON COLUMN ml.painel_sessoes.encerrada_em IS 'Quando foi encerrada (uma renovação ou outra entrada).';

-- Dois uuid sorteados (244 bits ao acaso), em hexadecimal (o gen_random_uuid usa o sorteio forte do Postgres).
CREATE OR REPLACE FUNCTION ml.painel_sortear()
RETURNS text
LANGUAGE sql VOLATILE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT encode(uuid_send(gen_random_uuid()) || uuid_send(gen_random_uuid()), 'hex');
$fn$;
COMMENT ON FUNCTION ml.painel_sortear() IS 'A sessão e a lembrança da TV: dois uuid sorteados, 244 bits ao acaso (DEC-282).';
REVOKE ALL ON FUNCTION ml.painel_sortear() FROM PUBLIC;

CREATE OR REPLACE FUNCTION ml.painel_sha(p text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT encode(sha256(convert_to(p, 'UTF8')), 'hex');
$fn$;
COMMENT ON FUNCTION ml.painel_sha(text) IS 'O SHA-256 em hexadecimal, o mesmo que o n8n faz no que chega (DEC-282).';
REVOKE ALL ON FUNCTION ml.painel_sha(text) FROM PUBLIC;

-- Uma entrada nova: a sessão de 12 horas e a lembrança, devolvidas uma vez só.
CREATE OR REPLACE FUNCTION ml.painel_abrir(p_aparelho bigint)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_sessao text := ml.painel_sortear();
  v_lembranca text := ml.painel_sortear();
BEGIN
  UPDATE ml.painel_sessoes SET encerrada_em = now() WHERE aparelho_id = p_aparelho AND encerrada_em IS NULL;
  UPDATE ml.painel_aparelhos SET anterior = hash, hash = ml.painel_sha(v_lembranca), usado_em = now() WHERE id = p_aparelho;
  INSERT INTO ml.painel_sessoes (aparelho_id, hash, vence_em) VALUES (p_aparelho, ml.painel_sha(v_sessao), now() + interval '12 hours');
  RETURN jsonb_build_object('ok', true, 'sessao', v_sessao, 'lembranca', v_lembranca);
END
$fn$;
COMMENT ON FUNCTION ml.painel_abrir(bigint) IS 'A sessão nova e a lembrança nova do aparelho; a sessão de antes acaba (DEC-282).';
REVOKE ALL ON FUNCTION ml.painel_abrir(bigint) FROM PUBLIC;

-- Os números da TV (seção 3 do fluxo): só contagens, a hora e o nome curto de cada marca (trava 70).
CREATE OR REPLACE FUNCTION ml.painel_numeros()
RETURNS jsonb
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  WITH t AS (SELECT ml.totais_do_painel() AS j),
  hora AS (SELECT g.papel, count(*) AS n FROM ml.diario g WHERE g.em >= now() - interval '1 hour' GROUP BY g.papel)
  SELECT jsonb_build_object(
    'em', (SELECT j->>'em' FROM t),
    -- O que espera o Jean (seção 3 do fluxo): as conversas escaladas, os lotes a aprovar, o plano da Diretora a decidir
    -- e as frentes freadas, que só ele retoma. As propostas da Analista viram PR e não entram.
    'esperam', jsonb_build_object(
      'conversas', COALESCE((SELECT sum((m->>'esperam_o_jean')::int) FROM t, jsonb_array_elements(t.j->'marcas') m), 0),
      'lotes', (SELECT count(*) FROM ml.lotes l JOIN ml.missoes mi ON mi.id = l.missao_id
                WHERE NOT l.liberado AND NOT l.recusado AND l.decidido_em IS NULL AND mi.estado <> 'encerrada'),
      'plano', (SELECT count(*) FROM ml.planos p WHERE p.estado = 'proposta' AND p.decidido_em IS NULL),
      'frentes_freadas', (SELECT count(*) FROM ml.frentes f WHERE f.estado = 'freada')),
    'empresa', jsonb_build_object(
      'cerca', (SELECT c.estado FROM ml.cerca c WHERE c.id),
      'frentes_ativas', (SELECT count(*) FROM ml.frentes f WHERE f.estado = 'ativa'),
      'frentes_freadas', (SELECT count(*) FROM ml.frentes f WHERE f.estado = 'freada'),
      'papeis', (SELECT jsonb_object_agg(p.papel, jsonb_build_object(
          'passos', COALESCE((SELECT (j->'funcoes'->p.papel->>'passos')::int FROM t), 0),
          'contatos', COALESCE((SELECT (j->'funcoes'->p.papel->>'contatos')::int FROM t), 0),
          'ultima_hora', COALESCE((SELECT h.n FROM hora h WHERE h.papel = p.papel), 0)))
        FROM unnest(ARRAY['diretora', 'supervisora', 'pesquisadora', 'maria', 'revisora', 'analista']) AS p(papel))),
    -- Os 4 números de cada negócio: os abordados hoje, os leads dos 30 dias, as reuniões dos próximos 7 dias e, na
    -- RXSync, as clínicas em acompanhamento; na AVX, os pedidos de orçamento dos 30 dias.
    'marcas', COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'marca', m->>'marca',
        'abordados_hoje', COALESCE((m->'hoje'->>'abordados')::int, 0),
        'leads_30_dias', COALESCE((SELECT sum(v::int) FROM jsonb_each_text(m->'leads_30_dias') AS e(k, v)), 0),
        'reunioes_proximos_7_dias', COALESCE((m->>'reunioes_proximos_7_dias')::int, 0),
        'quarto', CASE m->>'marca'
          WHEN 'rxsync' THEN COALESCE((SELECT sum(v::int) FROM jsonb_each_text(m->'clinicas') AS e(k, v)), 0)
          ELSE COALESCE((m->>'pedidos_de_orcamento_30_dias')::int, 0) END) ORDER BY o)
      FROM t, jsonb_array_elements(t.j->'marcas') WITH ORDINALITY AS a(m, o)), '[]'::jsonb),
    'verba', jsonb_build_object(
      'gasto_mes', floor(COALESCE((ml.gasto_da_empresa()->>'mes')::numeric, 0))::int,
      'verba_mes', floor(COALESCE((SELECT c.verba_mes_reais FROM ml.cerca c WHERE c.id), 0))::int));
$fn$;
COMMENT ON FUNCTION ml.painel_numeros() IS 'Os números da TV (DEC-282, trava 70): o que espera o Jean, a empresa, cada negócio e a verba em reais inteiros; nunca texto, nome nem número de telefone.';
REVOKE ALL ON FUNCTION ml.painel_numeros() FROM PUBLIC;

-- A única porta do 84. p_hash é o SHA-256 que o n8n fez do que chegou (o código, a lembrança ou a sessão).
-- Respostas: {"ok": true, ...} ou {"ok": false, "motivo": "desligado" | "espere" | "nao_confere"}. A página nunca sabe
-- se o código errou, venceu ou foi anulado.
CREATE OR REPLACE FUNCTION ml.painel_pedido(p_acao text, p_hash text)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  v_cod ml.painel_codigos;
  v_ap bigint;
  v_n integer;
  v_codigo text;
BEGIN
  -- Só o geral.painel ligado e construído: o "parar tudo" não apaga a TV, que só mostra (e mostra a empresa parada).
  IF NOT COALESCE((SELECT t.ligado AND t.construido FROM ml.touch_points t WHERE t.nome = 'geral.painel'), false) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'desligado');
  END IF;
  IF p_acao NOT IN ('codigo', 'entrar', 'renovar', 'ler') THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'nao_confere');
  END IF;
  IF p_acao <> 'codigo' AND (p_hash IS NULL OR p_hash !~ '^[0-9a-f]{64}$') THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'nao_confere');
  END IF;
  -- Um pedido por vez: os limites e o "um aparelho por vez" não correm em paralelo.
  PERFORM pg_advisory_xact_lock(hashtext('ml.painel'));
  -- A limpeza, fora da leitura (que não grava nada): o que venceu há mais de um dia sai.
  IF p_acao <> 'ler' THEN
    DELETE FROM ml.painel_codigos WHERE criado_em < now() - interval '1 day';
    DELETE FROM ml.painel_aparelhos WHERE COALESCE(encerrado_em, vence_em) < now() - interval '1 day'
      OR usado_em < now() - interval '31 days';
    DELETE FROM ml.painel_sessoes WHERE COALESCE(encerrada_em, vence_em) < now() - interval '1 day';
  END IF;

  IF p_acao = 'codigo' THEN
    SELECT count(*) INTO v_n FROM ml.painel_codigos WHERE criado_em > now() - interval '1 minute';
    IF v_n >= 1 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'espere'); END IF;
    SELECT count(*) INTO v_n FROM ml.painel_codigos WHERE criado_em > now() - interval '1 hour';
    IF v_n >= 3 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'espere'); END IF;
    SELECT count(*) INTO v_n FROM ml.painel_codigos WHERE criado_em > now() - interval '1 day';
    IF v_n >= 10 THEN RETURN jsonb_build_object('ok', false, 'motivo', 'espere'); END IF;
    UPDATE ml.painel_codigos SET anulado = true WHERE usado_em IS NULL AND NOT anulado;
    v_codigo := lpad(((('x' || substr(encode(uuid_send(gen_random_uuid()), 'hex'), 1, 8))::bit(32)::bigint) % 1000000)::text, 6, '0');
    INSERT INTO ml.painel_codigos (hash, vence_em) VALUES (ml.painel_sha(v_codigo), now() + interval '10 minutes');
    -- O código volta só para o 84 mandar ao WhatsApp do Jean; o 84 nunca o devolve à página.
    RETURN jsonb_build_object('ok', true, 'codigo', v_codigo);
  END IF;

  IF p_acao = 'entrar' THEN
    SELECT * INTO v_cod FROM ml.painel_codigos
    WHERE usado_em IS NULL AND NOT anulado AND vence_em > now() ORDER BY id DESC LIMIT 1;
    IF v_cod.id IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_confere'); END IF;
    IF v_cod.hash <> p_hash THEN
      UPDATE ml.painel_codigos SET erros = erros + 1, anulado = (erros + 1 >= 5) WHERE id = v_cod.id;
      RETURN jsonb_build_object('ok', false, 'motivo', 'nao_confere');
    END IF;
    UPDATE ml.painel_codigos SET usado_em = now() WHERE id = v_cod.id;
    -- Um aparelho por vez: a entrada nova encerra o de antes e as sessões dele.
    UPDATE ml.painel_sessoes SET encerrada_em = now() WHERE encerrada_em IS NULL;
    UPDATE ml.painel_aparelhos SET encerrado_em = now() WHERE encerrado_em IS NULL;
    INSERT INTO ml.painel_aparelhos (hash, vence_em) VALUES (ml.painel_sha(ml.painel_sortear()), now() + interval '90 days')
    RETURNING id INTO v_ap;
    RETURN ml.painel_abrir(v_ap);
  END IF;

  IF p_acao = 'renovar' THEN
    SELECT a.id INTO v_ap FROM ml.painel_aparelhos a
    WHERE a.hash = p_hash AND a.encerrado_em IS NULL AND a.vence_em > now() AND a.usado_em > now() - interval '30 days';
    IF v_ap IS NOT NULL THEN RETURN ml.painel_abrir(v_ap); END IF;
    -- A lembrança de antes: a resposta da troca se perdeu (2 minutos) ou alguém a copiou (depois disso, o aparelho acaba).
    SELECT a.id INTO v_ap FROM ml.painel_aparelhos a WHERE a.anterior = p_hash AND a.encerrado_em IS NULL AND a.vence_em > now();
    IF v_ap IS NULL THEN RETURN jsonb_build_object('ok', false, 'motivo', 'nao_confere'); END IF;
    IF (SELECT usado_em FROM ml.painel_aparelhos WHERE id = v_ap) > now() - interval '2 minutes' THEN
      RETURN ml.painel_abrir(v_ap);
    END IF;
    UPDATE ml.painel_sessoes SET encerrada_em = now() WHERE aparelho_id = v_ap AND encerrada_em IS NULL;
    UPDATE ml.painel_aparelhos SET encerrado_em = now() WHERE id = v_ap;
    RETURN jsonb_build_object('ok', false, 'motivo', 'nao_confere');
  END IF;

  -- ler
  IF NOT EXISTS (SELECT 1 FROM ml.painel_sessoes s JOIN ml.painel_aparelhos a ON a.id = s.aparelho_id
                 WHERE s.hash = p_hash AND s.encerrada_em IS NULL AND s.vence_em > now()
                   AND a.encerrado_em IS NULL AND a.vence_em > now()) THEN
    RETURN jsonb_build_object('ok', false, 'motivo', 'nao_confere');
  END IF;
  RETURN jsonb_build_object('ok', true, 'numeros', ml.painel_numeros());
END
$fn$;
COMMENT ON FUNCTION ml.painel_pedido(text, text) IS 'A única porta do painel de TV (DEC-282, trava 70): pedir o código, entrar, renovar e ler; desligada sem o geral.painel.';
REVOKE ALL ON FUNCTION ml.painel_pedido(text, text) FROM PUBLIC;

-- O usuário do painel executa só a porta e os totais (trava 70); sem ele, nada a conceder. O PR da página dá a ele o
-- CONNECT no banco e roda de novo este GRANT.
DO $do$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ml_painel') THEN
    EXECUTE 'GRANT USAGE ON SCHEMA ml TO ml_painel';
    EXECUTE 'GRANT EXECUTE ON FUNCTION ml.painel_pedido(text, text) TO ml_painel';
    EXECUTE 'GRANT EXECUTE ON FUNCTION ml.totais_do_painel() TO ml_painel';
  END IF;
END
$do$;
