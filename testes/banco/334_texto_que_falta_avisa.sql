-- Teste do sql/334 (DEC-579; travas 163 e 167): o texto aprovado que falta no que a RXSync publicou espera, sem mandar nada no lugar; o Jean é avisado uma
-- vez, e outra na volta, e então o texto sai; quem escreve continua atendido. Dados inventados.
BEGIN;
\ir textos_publicados.psql
CREATE OR REPLACE FUNCTION ml.hora_do_texto_fixo(p_quando timestamptz) RETURNS boolean LANGUAGE sql STABLE AS 'SELECT true';
CREATE FUNCTION pg_temp.avisos(p_ev text) RETURNS bigint LANGUAGE sql AS $f$ SELECT count(*) FROM ml.falhas_a_avisar WHERE evento = p_ev $f$;
CREATE FUNCTION pg_temp.saidas(p_k bigint) RETURNS bigint LANGUAGE sql AS $f$ SELECT count(*) FROM ml.mensagens WHERE contato_id = p_k AND direcao = 'saida' $f$;
DO $t$
DECLARE mi bigint; k bigint; r bigint; v_textos jsonb; v jsonb; caso text; n_msgs bigint; h text := encode(sha256('t334'::bytea), 'hex');
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.touch_points SET construido = true, ligado = false WHERE nome IN ('rxsync.textos_fixos', 'rxsync.teste_abertura', 'rxsync.retornos_fixos');
  UPDATE ml.touch_points SET construido = true, ligado = true WHERE nome IN ('rxsync.tudo', 'rxsync.mini_teste');
  DELETE FROM ml.alarmes; DELETE FROM ml.falhas_a_avisar;
  SELECT textos INTO v_textos FROM ml.conhecimento WHERE marca = 'rxsync' AND atual;
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel, papel_negocio, negocio, janela)
  VALUES ('em_andamento', 'Teste 334', 'clínicas', 'RXSync', false, 'rxsync', 'prospeccao', 2, 'rxsync', '{"faixas": [{"dias": [1, 2, 3, 4, 5, 6, 7], "inicio": "00:00", "fim": "23:59"}]}') RETURNING id INTO mi;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca)
  VALUES (mi, 'pessoa', 'Ana Inventada', '5548900000334', h, 'site', 'teste', 'teste', 'rxsync') RETURNING id INTO k;

  -- 1. Com tudo publicado, ou com a função desligada, nenhum aviso.
  PERFORM ml.vigiar_e_por_na_fila(); ASSERT pg_temp.avisos('textos_faltando') = 0, 'avisou com tudo publicado';
  -- Só as aberturas da prospecção, que não têm função para desligar, precisam estar publicadas.
  UPDATE ml.conhecimento SET textos = (SELECT jsonb_agg(x) FROM jsonb_array_elements(v_textos) x WHERE x->>'momento' LIKE 'oferta_direta%') WHERE marca = 'rxsync' AND atual;
  PERFORM ml.vigiar_e_por_na_fila(); ASSERT pg_temp.avisos('textos_faltando') = 0, 'avisou com a função desligada';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.textos_fixos';

  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, proximo_em, estado) VALUES (k, 'rxsync', 'mini_teste.concluido', now() - interval '1 minute', now() - interval '1 minute', now(), 'ativa') RETURNING id INTO r;
  UPDATE ml.retomadas SET texto_fixo = 'mini_teste', texto_fixo_em = now() - interval '1 minute' WHERE id = r;

  -- 2. Falta de cada jeito: sem os textos, sem este, com o marcador sem preço e sem publicação nenhuma. A vez espera, e nada vai à fila.
  FOREACH caso IN ARRAY ARRAY['sem textos', 'sem este', 'marcador', 'sem publicação'] LOOP
    UPDATE ml.conhecimento SET atual = (caso <> 'sem publicação'), textos = CASE caso WHEN 'sem este' THEN v_textos - 0
        WHEN 'marcador' THEN replace(v_textos::text, 'me conta como foi?', 'é {{preco:nao.existe}}, me conta?')::jsonb END
    WHERE id = (SELECT max(id) FROM ml.conhecimento WHERE marca = 'rxsync');
    ASSERT ml.textos_fixos_a_enfileirar() = 0, caso || ': enfileirou';
    ASSERT pg_temp.saidas(k) = 0, caso || ': saiu alguma coisa';
    ASSERT (SELECT estado = 'ativa' AND motivo IS NULL AND passo = 0 FROM ml.retomadas WHERE id = r), caso || ': a vez acabou calada: ' || (SELECT estado || ' ' || COALESCE(motivo, '') FROM ml.retomadas WHERE id = r);
    ASSERT 'mini_teste' = ANY (ml.textos_faltando()), caso || ': não viu que falta';
    PERFORM ml.vigiar_e_por_na_fila();
  END LOOP;
  -- Desde a DEC-626, só o registro técnico: uma linha, aberta uma vez, e nada ao Jean.
  ASSERT pg_temp.avisos('textos_faltando') = 0 AND (SELECT count(*) = 1 AND max(vezes) = 1 FROM ml.registro_tecnico WHERE chave = 'textos_faltando' AND resolvido_em IS NULL), 'o registro dos textos';
  -- Desligar a função não é a volta.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.textos_fixos'; PERFORM ml.vigiar_e_por_na_fila();
  ASSERT EXISTS (SELECT 1 FROM ml.registro_tecnico WHERE chave = 'textos_faltando' AND resolvido_em IS NULL), 'disse que voltou sem ter voltado';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.textos_fixos';

  -- 3. Quem escreve continua atendido: a mensagem entra e vai à IA.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca)
  VALUES (mi, 'pessoa', 'Bia Inventada', '5548900001334', encode(sha256('t334b'::bytea), 'hex'), 'site', 'teste', 'teste', 'rxsync');
  v := ml.receber_mensagem(encode(sha256('t334b'::bytea), 'hex'), encode(sha256('t334b'::bytea), 'hex'), false, 'quanto custa?', 'texto', '{}');
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE texto = 'quanto custa?' AND direcao = 'entrada' AND estado = 'recebida'), 'quem escreveu ficou de fora: ' || v::text;

  -- 4. A volta: o aviso, uma vez, e o texto sai inteiro.
  UPDATE ml.conhecimento SET atual = true, textos = v_textos WHERE id = (SELECT max(id) FROM ml.conhecimento WHERE marca = 'rxsync');
  PERFORM ml.vigiar_e_por_na_fila(); PERFORM ml.vigiar_e_por_na_fila();
  ASSERT pg_temp.avisos('textos_voltaram') = 0 AND NOT EXISTS (SELECT 1 FROM ml.registro_tecnico WHERE chave = 'textos_faltando' AND resolvido_em IS NULL) AND ml.textos_faltando() = '{}', 'a volta';
  ASSERT ml.textos_fixos_a_enfileirar() = 1, 'o texto não saiu na volta';
  ASSERT (SELECT texto LIKE 'Oi, % aqui é a Maria, da RXSync. Vi que você fez o teste no site, me conta como foi?' FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida'), 'o texto da volta';

  -- 5. A abertura da prospecção faz falta sempre: ela é da missão que o Jean manda, sem função para ligar.
  UPDATE ml.conhecimento SET textos = v_textos - 11 WHERE marca = 'rxsync' AND atual;
  ASSERT ml.textos_faltando() = '{oferta_direta_b}', 'a abertura que falta: ' || ml.textos_faltando()::text;
END
$t$;
-- 6. O sql/323 num banco com gente e sem publicação nenhuma: falha inteiro, e nada muda.
UPDATE ml.conhecimento SET atual = false WHERE marca = 'rxsync';
\set ON_ERROR_STOP off
SAVEPOINT s;
\o /dev/null
\i sql/323_textos_publicados.sql
SELECT 1;
\o
\set sem_publicacao :ERROR
ROLLBACK TO s;
\set ON_ERROR_STOP on
SELECT set_config('teste.sem_publicacao', :'sem_publicacao', true);
DO $$ BEGIN ASSERT current_setting('teste.sem_publicacao')::boolean, 'o sql/323 trocou a origem sem publicação nenhuma'; END $$;
ROLLBACK;
