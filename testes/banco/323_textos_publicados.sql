-- Teste do sql/323 (DEC-579; travas 151, 163, 164 e 165): os textos aprovados saem do que a RXSync publicou; publicar não põe nada na fila nem muda o
-- que já está nela; a versão sem um dos textos não entra; sem o texto, nada sai. Dados inventados.
BEGIN;
\ir textos_publicados.psql
DO $$
DECLARE mi bigint; k bigint; v_msgs bigint; r jsonb; v_q text;
  c_chave text := encode(sha256(convert_to('chave-inventada-323', 'UTF8')), 'hex');
  v_corpo jsonb := jsonb_build_object('versao_modelo', 1, 'commit', 'abc3231', 'arquivo', E'# Conhecimento\n\n## As respostas\n### O que é?\n- id: R-001\n- resposta: Uma coisa inventada.\n')
    || (SELECT jsonb_build_object('textos', textos, 'precos', precos, 'fatos', fatos) FROM ml.conhecimento WHERE marca = 'rxsync' AND atual);
BEGIN
  -- Os 12 momentos da RXSync têm texto.
  ASSERT (SELECT count(*) = 12 AND bool_and(CASE WHEN m LIKE 'oferta\_direta\__' THEN ml.oferta_direta_texto(right(m, 1)) ELSE ml.texto_aprovado_do_momento(m) END <> '') FROM unnest(ml.momentos_da_marca('rxsync')) m), 'faltou texto';
  -- Uma abertura por sair.
  INSERT INTO ml.missoes (estado, objetivo, publico, em_nome_de, aprovar_antes, marca, papel, papel_negocio, negocio)
  VALUES ('em_andamento', 'Teste 323', 'clínicas', 'RXSync', false, 'rxsync', 'prospeccao', 4, 'rxsync') RETURNING id INTO mi;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, versao)
  VALUES (mi, 'empresa', 'Teste323', '5548' || 900000301, encode(sha256('t323'::bytea), 'hex'), 'pesquisa', 'teste', 'teste', 'a') RETURNING id INTO k;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) SELECT k, numero_hmac, 'saida', ml.oferta_direta_texto('b'), 'na_fila' FROM ml.contatos WHERE id = k;

  -- A publicação de cada Merge da RXSync: a mesma, e com um texto novo. Nada vai à fila nem muda o que já está nela.
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', c_chave, '{conhecimento}', 'teste 323');
  SELECT count(*) INTO v_msgs FROM ml.mensagens; SELECT md5(string_agg(m::text, '' ORDER BY id)) INTO v_q FROM ml.mensagens m;
  r := ml.api_publicar_conhecimento(c_chave, v_corpo, 500); ASSERT r->>'codigo' = '200', 'a mesma versão: ' || r;
  r := ml.api_publicar_conhecimento(c_chave, jsonb_set(v_corpo, '{textos}', (v_corpo->'textos') - 3), 500);
  ASSERT r->'corpo' = '{"erro": "textos", "motivo": "faltando", "momento": "conta_3_dia"}', 'a versão sem um texto: ' || r;
  r := ml.api_publicar_conhecimento(c_chave, v_corpo - 'textos', 500); ASSERT r->'corpo'->>'motivo' = 'faltando', 'a versão sem os textos entrou: ' || r;
  r := ml.api_publicar_conhecimento(c_chave, replace(v_corpo::text, 'Quer testar?', 'Vamos testar?')::jsonb || '{"commit": "abc3232"}', 500); ASSERT r->>'codigo' = '200', 'o texto novo: ' || r;
  ASSERT (SELECT count(*) FROM ml.mensagens) = v_msgs AND (SELECT md5(string_agg(m::text, '' ORDER BY id)) FROM ml.mensagens m) = v_q, 'publicar mexeu na fila';
  ASSERT ml.oferta_direta_texto('a') LIKE '%Vamos testar?', 'o texto novo não vale';

  -- Sem o texto: a vez acaba com o motivo, e nada vai à fila.
  UPDATE ml.conhecimento SET textos = NULL WHERE marca = 'rxsync' AND atual;
  ASSERT ml.texto_aprovado_do_momento('mini_teste') IS NULL AND ml.montar_texto_fixo('mini_teste', 'Ana', '', NULL, now()) IS NULL AND ml.oferta_direta_texto('a') IS NULL, 'inventou texto';
END $$;
ROLLBACK;
