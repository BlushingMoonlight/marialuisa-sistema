-- Teste do sql/323 (DEC-579; travas 151, 163, 164 e 165): os textos aprovados saem do que a RXSync publicou, byte a byte iguais aos de hoje; a troca da origem não
-- põe nada na fila nem muda dado nenhum; um byte diferente, ou um texto a menos, e o arquivo inteiro falha; sem o texto, nada sai; a versão sem um dos
-- textos não entra. Dados inventados.
BEGIN;
-- 1. Os textos de antes, das funções de antes (o sql/265 e o sql/282), e uma prospecção com aberturas por sair, pausada e em andamento.
INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, abertura_b, objecoes) SELECT 'rxsync', n, 1, 'Oi! Pergunta velha A?', 'Oi! Pergunta velha B?', 'Nada.'
FROM unnest(ARRAY['clínicas odontológicas', 'profissionais de saúde que atendem sozinhos']) n;
\i sql/206_aberturas_dentistas_psicologas.sql
\i sql/265_oferta_direta_rxsync.sql
\i sql/282_retornos_dos_leads_quentes.sql
CREATE TEMP TABLE de_antes AS SELECT m, CASE WHEN m LIKE 'oferta\_direta\__' THEN ml.oferta_direta_texto(right(m, 1)) ELSE ml.texto_aprovado_do_momento(m) END AS texto FROM unnest(ml.momentos_da_marca('rxsync')) m;
DO $$
DECLARE mi bigint; l bigint; k bigint; i int; e text; ro bigint;
BEGIN
  SELECT max(id) INTO ro FROM ml.roteiros WHERE negocio = 'rxsync' AND aprovada_em IS NOT NULL;
  ASSERT ro IS NOT NULL, 'o roteiro com a oferta direta não nasceu';
  PERFORM ml.marcar_numero(true);
  FOREACH e IN ARRAY ARRAY['em_andamento', 'pausada'] LOOP
    INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel, papel_negocio, negocio, roteiro_id)
    VALUES (e, 'Teste 323', 'clínicas', 'RXSync', false, 'rxsync', 'prospeccao', 4, 'rxsync', ro) RETURNING id INTO mi;
    INSERT INTO ml.lotes (missao_id, tipo, liberado) VALUES (mi, 'primeiro', true) RETURNING id INTO l;
    FOR i IN 1..6 LOOP
      INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, versao)
      VALUES (mi, 'empresa', 'Teste323 ' || i, '5548' || (900000300 + i + length(e) * 10), encode(sha256(('t323' || e || i)::bytea), 'hex'), 'pesquisa', 'teste', 'teste', 'a') RETURNING id INTO k;
      -- Os três primeiros com a abertura na fila, retida ou segurada; os outros, sem mensagem nenhuma: são os que uma troca errada chamaria.
      IF i <= 3 THEN
        INSERT INTO ml.mensagens (contato_id, numero_hmac, lote_id, direcao, texto, estado, motivo)
        SELECT k, numero_hmac, l, 'saida', ml.oferta_direta_texto('b'), CASE i WHEN 1 THEN 'na_fila' ELSE 'retida' END, CASE i WHEN 2 THEN 'segurada' WHEN 3 THEN 'preco_fora_da_tabela' END FROM ml.contatos WHERE id = k;
      END IF;
    END LOOP;
  END LOOP;
  INSERT INTO ml.frentes (negocio, nicho, cidade) VALUES ('rxsync', 'dentistas', 'Cidade Exemplo');
END $$;
\ir textos_publicados.psql

-- 2. A fotografia do banco inteiro, linha por linha, antes e depois da troca.
CREATE FUNCTION pg_temp.foto() RETURNS TABLE (tabela text, linhas bigint, resumo text) LANGUAGE plpgsql AS $f$
DECLARE t record;
BEGIN
  FOR t IN SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'ml' AND c.relkind = 'r' ORDER BY 1 LOOP
    RETURN QUERY EXECUTE format('SELECT %L::text, count(*), md5(COALESCE(string_agg(x::text, E''\n'' ORDER BY x::text), '''')) FROM ml.%I x', t.relname, t.relname);
  END LOOP;
END $f$;
CREATE TEMP TABLE foto_antes AS SELECT * FROM pg_temp.foto();

-- 3. Um byte diferente, um texto a menos ou outro preço: o arquivo falha inteiro.
CREATE TEMP TABLE bom AS SELECT textos, precos FROM ml.conhecimento WHERE marca = 'rxsync' AND atual;
CREATE TEMP TABLE falhas (caso text, falhou boolean);
\set ON_ERROR_STOP off
SAVEPOINT s;
UPDATE ml.conhecimento SET textos = replace(textos::text, 'me conta como foi?', 'me conta como foi ?')::jsonb WHERE marca = 'rxsync' AND atual;
\o /dev/null
\i sql/323_textos_publicados.sql
SELECT 1;
\o
\set um_byte :ERROR
ROLLBACK TO s;
UPDATE ml.conhecimento SET textos = textos - 4 WHERE marca = 'rxsync' AND atual;
\o /dev/null
\i sql/323_textos_publicados.sql
SELECT 1;
\o
\set um_a_menos :ERROR
ROLLBACK TO s;
UPDATE ml.conhecimento SET precos = '{"essencial.mensal": 300}' WHERE marca = 'rxsync' AND atual;
\o /dev/null
\i sql/323_textos_publicados.sql
SELECT 1;
\o
\set outro_preco :ERROR
ROLLBACK TO s;
\set ON_ERROR_STOP on
INSERT INTO falhas VALUES ('um byte', :'um_byte'), ('um a menos', :'um_a_menos'), ('outro preço', :'outro_preco');
DO $$ BEGIN
  ASSERT (SELECT bool_and(falhou) FROM falhas), 'passou: ' || (SELECT string_agg(caso, ', ') FROM falhas WHERE NOT falhou);
  ASSERT (SELECT provolatile = 'i' FROM pg_proc WHERE oid = 'ml.oferta_direta_texto(text)'::regprocedure), 'a falha deixou a função trocada';
END $$;

-- 4. A troca de verdade.
\i sql/323_textos_publicados.sql
DO $$
DECLARE x record; v_msgs bigint; r jsonb; ro ml.roteiros; v_q text; k bigint; vz bigint;
  c_chave text := encode(sha256(convert_to('chave-inventada-323', 'UTF8')), 'hex');
  v_corpo jsonb := jsonb_build_object('versao_modelo', 1, 'commit', 'abc3231', 'arquivo', E'# Conhecimento\n\n## As respostas\n### O que é?\n- id: R-001\n- resposta: Uma coisa inventada.\n') || (SELECT jsonb_build_object('textos', textos, 'precos', precos) FROM bom);
BEGIN
  -- Byte a byte.
  ASSERT (SELECT count(*) FROM de_antes) = 12, 'faltou momento';
  FOR x IN SELECT a.m, a.texto, CASE WHEN a.m LIKE 'oferta\_direta\__' THEN ml.oferta_direta_texto(right(a.m, 1)) ELSE ml.texto_aprovado_do_momento(a.m) END AS novo FROM de_antes a LOOP
    ASSERT convert_to(x.novo, 'UTF8') = convert_to(x.texto, 'UTF8'), x.m || ' mudou: ' || COALESCE(x.novo, '(nada)');
  END LOOP;
  -- Nada entrou na fila e nenhuma linha de nenhuma tabela mudou.
  SELECT string_agg(COALESCE(a.tabela, d.tabela), ', ') INTO v_q FROM foto_antes a FULL JOIN pg_temp.foto() d ON d.tabela = a.tabela WHERE a.resumo IS DISTINCT FROM d.resumo OR a.linhas IS DISTINCT FROM d.linhas;
  ASSERT v_q IS NULL, 'a troca da origem mudou: ' || v_q;
  -- As aberturas valem como valiam, e só elas.
  SELECT * INTO ro FROM ml.roteiros WHERE negocio = 'rxsync' AND aprovada_em IS NOT NULL ORDER BY id DESC LIMIT 1;
  ASSERT ml.abertura_vale(ro.abertura_a) IS NULL AND ml.abertura_vale(ro.abertura_b) IS NULL AND ml.abertura_vale(replace(ro.abertura_a, 'Oi, bom dia!', 'Oi, boa tarde!')) IS NULL, 'a abertura aprovada caiu';
  ASSERT ml.abertura_vale(replace(ro.abertura_a, 'configurar', 'montar')) IS NOT NULL, 'a abertura mudada passou';

  -- A publicação de cada Merge da RXSync: a mesma, e com um texto novo. Nada vai à fila nem muda o que já está nela.
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', c_chave, '{conhecimento}', 'teste 323');
  SELECT count(*) INTO v_msgs FROM ml.mensagens; SELECT md5(string_agg(m::text, '' ORDER BY id)) INTO v_q FROM ml.mensagens m;
  r := ml.api_publicar_conhecimento(c_chave, v_corpo, 500); ASSERT r->>'codigo' = '200', 'a mesma versão: ' || r;
  r := ml.api_publicar_conhecimento(c_chave, jsonb_set(v_corpo, '{textos}', (v_corpo->'textos') - 3), 500);
  ASSERT r->'corpo' = '{"erro": "textos", "motivo": "faltando", "momento": "conta_3_dia"}', 'a versão sem um texto: ' || r;
  r := ml.api_publicar_conhecimento(c_chave, v_corpo - 'textos', 500); ASSERT r->'corpo'->>'motivo' = 'faltando', 'a versão sem os textos entrou: ' || r;
  r := ml.api_publicar_conhecimento(c_chave, replace(v_corpo::text, 'Quer testar?', 'Vamos testar?')::jsonb || '{"commit": "abc3232"}', 500); ASSERT r->>'codigo' = '200', 'o texto novo: ' || r;
  ASSERT (SELECT count(*) FROM ml.mensagens) = v_msgs AND (SELECT md5(string_agg(m::text, '' ORDER BY id)) FROM ml.mensagens m) = v_q, 'publicar mexeu na fila';
  -- Mudou o texto da abertura: o roteiro de antes deixa de valer, e nenhuma abordagem nova sai com ele.
  ASSERT ml.abertura_vale(ro.abertura_a) IS NOT NULL AND ml.abertura_do_nicho('dentistas') IS NULL, 'o roteiro velho continuou valendo';

  -- Sem o texto: a vez acaba com o motivo, e nada vai à fila.
  UPDATE ml.conhecimento SET textos = NULL WHERE marca = 'rxsync' AND atual;
  ASSERT ml.texto_aprovado_do_momento('mini_teste') IS NULL AND ml.montar_texto_fixo('mini_teste', 'Ana', '', NULL, now()) IS NULL AND ml.oferta_direta_texto('a') IS NULL, 'inventou texto';
  ASSERT ml.oferta_direta(NULL) IS NULL AND ml.oferta_direta('') IS NULL AND ml.abertura_vale('') IS NOT NULL, 'o vazio passou por oferta aprovada';
END $$;
ROLLBACK;
