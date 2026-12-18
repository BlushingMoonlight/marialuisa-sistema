-- Dados inventados. Teste: a ordem da consulta do "Gravar a resposta" do workflow 21 (DEC-477, trava 135). Roda a
-- consulta de verdade, tirada do n8n/21 - Conversas - Responder.json, com os valores postos no texto como o n8n põe, e
-- não as funções uma a uma. 1. No plano (EXPLAIN VERBOSE), os passos do FROM rodam na ordem em que estão escritos, com o
-- plano normal (com 13 passos, o Postgres já usa o GEQO) e com outras sementes do GEQO. 2. O resultado: no caminho
-- normal, a pergunta de como a pessoa chegou conta; no teto de respostas, na resposta vazia e na fixa do "é IA?", não
-- conta (DEC-476), em todos esses planos (o que a ml.como_chegou_gravar grava na ml.fonte_declarada). Sem a dependência escrita na consulta, a ordem muda com os valores e com a
-- semente, e este teste falha.
\set consulta_21 `node -e "process.stdout.write(JSON.parse(require('fs').readFileSync('n8n/21 - Conversas - Responder.json', 'utf8')).nodes.find(n => n.name === 'Gravar a resposta').parameters.query)"`
BEGIN;
SELECT set_config('teste.consulta_21', :'consulta_21', true) IS NOT NULL AS consulta_lida;

-- Os valores no texto da consulta, como o n8n faz (DEC-235, DEC-466): cada $N vira um texto entre aspas.
CREATE FUNCTION pg_temp.com_valores(v text[]) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE q text := current_setting('teste.consulta_21'); i int;
BEGIN
  ASSERT array_length(v, 1) = 39, 'a consulta do 21 recebe 39 valores';
  ASSERT NOT EXISTS (SELECT 1 FROM unnest(v) x WHERE x LIKE '%$%' OR x LIKE '%\%'), 'valor de teste com $ ou barra';
  FOR i IN REVERSE 39..1 LOOP
    q := regexp_replace(q, '\$' || i || '(?![0-9])', quote_literal(v[i]), 'g');
  END LOOP;
  RETURN q;
END
$f$;

-- A ordem em que as funções do FROM rodam no plano: as folhas "Result" na ordem em que o Postgres as executa (a de
-- fora antes da de dentro), e cada função contada na primeira folha em que aparece (as seguintes só a citam).
CREATE FUNCTION pg_temp.ordem_no_plano(q text) RETURNS text[] LANGUAGE plpgsql AS $f$
DECLARE
  p jsonb; folhas text[]; r text[] := '{}'; f text; i int;
  passos text[] := ARRAY['saida_pela_ia', 'gravar_resposta', 'registrar_proposta', 'sinais_da_resposta', 'registrar_indicacao',
                         'reservar_horario', 'enfileirar_material', 'segurar_desmentido', 'anotar_retorno_pedido',
                         'marcar_so_robo', 'marcar_nao_e_comigo', 'mesma_pessoa_sugerir', 'como_chegou_gravar'];
BEGIN
  EXECUTE 'EXPLAIN (VERBOSE, COSTS OFF, FORMAT JSON) ' || q INTO p;
  WITH RECURSIVE n(no, caminho) AS (
    SELECT p->0->'Plan', ARRAY[]::int[]
    UNION ALL
    SELECT c.value, n.caminho || c.ord::int
    FROM n, jsonb_array_elements(n.no->'Plans') WITH ORDINALITY c(value, ord)
    WHERE COALESCE(c.value->>'Parent Relationship', '') NOT IN ('SubPlan', 'InitPlan'))
  SELECT array_agg(no::text ORDER BY caminho) INTO folhas FROM n
  WHERE no->>'Node Type' = 'Result'
    AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(COALESCE(no->'Plans', '[]')) k
                    WHERE COALESCE(k->>'Parent Relationship', '') NOT IN ('SubPlan', 'InitPlan'));
  FOR i IN 1..COALESCE(array_length(folhas, 1), 0) LOOP
    FOREACH f IN ARRAY passos LOOP
      IF NOT f = ANY (r) AND folhas[i] ~ ('\m' || f || '\M') THEN r := r || f; END IF;
    END LOOP;
  END LOOP;
  -- O esperado: as que estão no plano (o Postgres tira o passo cujo CASE já dá vazio), na ordem escrita.
  ASSERT r = ARRAY(SELECT x FROM unnest(passos) WITH ORDINALITY u(x, o) WHERE x = ANY (r) ORDER BY o),
    'a ordem no plano não é a escrita: ' || array_to_string(r, ' > ');
  RETURN r;
END
$f$;

DO $t$
DECLARE
  base text[] := ARRAY['', '', '', '', '', '', 'respondeu', '', '', 'false', 'false', 'false', 'false', '', '', '', '', '', '', '',
                       '', '', '', '', '', '', '', '', '', '', '', '', '', 'false', '', 'false', 'false', '',
                       '{"fonte": "", "perguntou": true}'];
  v text[]; r record; prx bigint; k bigint[]; kk bigint; m bigint; i int; o text[]; plano text;
  planos text[] := ARRAY['normal', '0', '0.2', '0.4', '0.6', '0.8', '1'];
  h text[] := ARRAY(SELECT encode(sha256(convert_to('ordem21-' || n, 'UTF8')), 'hex') FROM generate_series(1, 4) n);
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('rxsync.como_chegou', 'rxsync.tudo');
  prx := ml.missao_permanente('rxsync');
  ASSERT ml.touch_point_ligado('rxsync.como_chegou'), 'o touch point não ligou para o teste';

  FOREACH plano IN ARRAY planos LOOP
    IF plano <> 'normal' THEN
      PERFORM set_config('geqo_threshold', '2', true), set_config('geqo_seed', plano, true);
    END IF;

    -- 1. A ordem no plano, com todos os passos possíveis (só o plano: nada roda).
    v := base; v[1] := '1'; v[2] := '2'; v[3] := 'Claro. Como você chegou até a gente?'; v[13] := 'true';
    v[26] := 'Ana Inventada'; v[32] := '2026-12-20 10:00'; v[33] := '7'; v[35] := 'amanhã'; v[36] := 'true'; v[37] := 'true';
    v[38] := '{"nome": "Ana Inventada"}';
    o := pg_temp.ordem_no_plano(pg_temp.com_valores(v));
    ASSERT o[1:2] = ARRAY['saida_pela_ia', 'gravar_resposta'] AND 'sinais_da_resposta' = ANY (o) AND o[array_length(o, 1)] = 'como_chegou_gravar',
      plano || ': faltou um passo no plano: ' || array_to_string(o, ' > ');
    v[26] := '';  -- o "não é comigo" sem ninguém indicado entra no plano
    o := pg_temp.ordem_no_plano(pg_temp.com_valores(v));
    ASSERT 'marcar_nao_e_comigo' = ANY (o), plano || ': o "não é comigo" saiu do plano';

    -- 2. O resultado, com a consulta rodando; tudo desfeito no fim de cada plano.
    BEGIN
      k := '{}';
      FOR i IN 1..4 LOOP
        INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio)
        VALUES (prx, 'pessoa', 'Pessoa Inventada ' || i, '55489882350' || lpad(i::text, 2, '0'), h[i], 'site', 'teste', 'teste', 'rxsync', 2)
        RETURNING id INTO kk;
        k := k || kk;
        INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, consentimento, base_legal)
        VALUES (kk, 'rxsync', 'formulario.enviado', 'formulario', true, 'teste');
        INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (kk, h[i], 'entrada', 'Oi', 'recebida');
      END LOOP;

      -- 2a. O caminho normal: a resposta com a pergunta vai para a fila, e a pergunta conta.
      INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[1], h[1], 'entrada', 'Quero saber mais', 'recebida') RETURNING id INTO m;
      v := base; v[1] := m::text; v[2] := k[1]::text; v[3] := 'Claro. Como você chegou até a gente?';
      EXECUTE pg_temp.com_valores(v) INTO r;
      ASSERT r.g->>'ok' IS NULL OR (r.g->>'ok')::boolean, plano || ': a resposta falhou: ' || r.g::text;
      ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k[1] AND direcao = 'saida' AND estado = 'na_fila' AND tipo <> 'fixa'),
        plano || ': a resposta não foi para a fila';
      ASSERT EXISTS (SELECT 1 FROM ml.fonte_declarada WHERE contato_id = k[1] AND como = 'perguntou' AND fonte IS NULL),
        plano || ': o caminho normal não contou a pergunta';

      -- 2b. O teto de respostas: nada vai para a fila; a pergunta não conta.
      FOR i IN 1..20 LOOP
        INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[2], h[2], 'saida', 'Resposta inventada', 'enviada');
      END LOOP;
      INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[2], h[2], 'entrada', 'Quero saber mais', 'recebida') RETURNING id INTO m;
      ASSERT ml.passou_do_teto(k[2]), 'o teto não valeu no teste';
      v := base; v[1] := m::text; v[2] := k[2]::text; v[3] := 'Claro. Como você chegou até a gente?';
      EXECUTE pg_temp.com_valores(v) INTO r;
      ASSERT NOT EXISTS (SELECT 1 FROM ml.fonte_declarada WHERE contato_id = k[2]),
        plano || ': no teto, a pergunta contou';

      -- 2c. A IA devolveu texto vazio: nada na fila; a pergunta não conta.
      INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[3], h[3], 'entrada', 'Quero saber mais', 'recebida') RETURNING id INTO m;
      v := base; v[1] := m::text; v[2] := k[3]::text; v[3] := '   ';
      EXECUTE pg_temp.com_valores(v) INTO r;
      ASSERT NOT EXISTS (SELECT 1 FROM ml.fonte_declarada WHERE contato_id = k[3]),
        plano || ': com a resposta vazia, a pergunta contou';

      -- 2d. A fixa do "é IA?": a ml.sinais_da_resposta troca a resposta pela fixa antes da ml.como_chegou_gravar; não
      -- conta. Com o "não é comigo" e o retorno pedido juntos, como no plano do item 1.
      INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k[4], h[4], 'entrada', 'Você é um robô?', 'recebida') RETURNING id INTO m;
      v := base; v[1] := m::text; v[2] := k[4]::text; v[3] := 'Sou a assistente.' || E'\n\n' || 'Como você chegou até a gente?';
      v[13] := 'true'; v[32] := '2026-12-20 10:00'; v[33] := '999999999'; v[35] := 'amanhã'; v[36] := 'false';
      v[38] := '{"nome": "Ana Inventada"}';
      EXECUTE pg_temp.com_valores(v) INTO r;
      ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k[4] AND direcao = 'saida' AND tipo = 'fixa' AND estado = 'na_fila'),
        plano || ': a resposta não foi trocada pela fixa';
      ASSERT NOT EXISTS (SELECT 1 FROM ml.fonte_declarada WHERE contato_id = k[4]),
        plano || ': com a fixa do "é IA?", a pergunta contou';

      RAISE EXCEPTION 'desfazer';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM <> 'desfazer' THEN RAISE; END IF;
    END;
  END LOOP;
END;
$t$;
ROLLBACK;
