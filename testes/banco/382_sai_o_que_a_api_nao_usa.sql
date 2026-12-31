-- Teste do sql/382 e do sql/383 (DEC-637; travas 71, 87, 108 e 174): nada do banco cita o que saiu; os três tipos sem uso voltam 403 para a RXSync e a
-- AVX, sem gravar nada, e continuam valendo na marca de teste, que é a lista do contrato; o telefone ruim é sempre 400; as chaves dos eventos ficam,
-- as velhas não abrem nada, e a prova do GitHub publica; o contato antigo sem conversa sai na limpeza de sempre. Dados inventados.
BEGIN;
\ir textos_publicados.psql
DO $t$
DECLARE r jsonb; v text; m text; n bigint; k bigint; p bigint; citam text;
  c_rx text := encode(sha256(convert_to('chave-inventada-rx-382', 'UTF8')), 'hex');
  c_avx text := encode(sha256(convert_to('chave-inventada-avx-382', 'UTF8')), 'hex');
  c_teste text := encode(sha256(convert_to('chave-inventada-teste-382', 'UTF8')), 'hex');
  h text := encode(sha256('sem-uso-382'::bytea), 'hex');
  ev jsonb := '{"versao": 1, "ocorrido_em": "2026-12-30T10:00:00-03:00", "ref_externa": "CLI-382", "pessoa": {"nome": "Pessoa Inventada"}, "dados": {"modelo": "indicacao-mes-ganho"}}';
BEGIN
  -- 1. O banco inteiro, por nome e por pedaço: as funções, as tabelas, as colunas, as visões e os comentários.
  SELECT string_agg(DISTINCT x, ', ') INTO citam FROM (
    SELECT p.proname::text AS x FROM pg_proc p WHERE p.pronamespace IN ('ml'::regnamespace, 'consulta'::regnamespace)
      AND (p.proname ~ 'pedida_|mensagens_pedidas|importa|texto_do_modelo|api_consultar'
        OR p.prosrc ~ 'mensagens?_pedid|mensagem\.pedido|contato\.importacao|orcamento\.pedido|orcamento_fornecedores|guardar_ate|aviso_ia|api_consultar|texto_do_modelo|''pedida'', ''cobranca''|''avxautomacao''')
    UNION ALL SELECT c.relname || '.' || a.attname FROM pg_attribute a JOIN pg_class c ON c.oid = a.attrelid WHERE c.relnamespace = 'ml'::regnamespace AND NOT a.attisdropped
      AND (c.relname LIKE 'mensagens_pedidas%' OR a.attname = 'guardar_ate')
    UNION ALL SELECT 'comentário: ' || d.description FROM pg_description d WHERE d.description ~ 'mensagem\.pedido|mensagens_pedidas|contato\.importacao|guardar_ate|api_consultar|mensagem_pedido'
      AND (d.objoid IN (SELECT oid FROM pg_class WHERE relnamespace IN ('ml'::regnamespace, 'consulta'::regnamespace)) OR d.objoid IN (SELECT oid FROM pg_proc WHERE pronamespace = 'ml'::regnamespace))
    UNION ALL SELECT 'na lista do Jean: ' || (x->>'nome') FROM jsonb_array_elements(ml.painel_touch_points()->'touch_points') x
      WHERE x->>'nome' ~ 'mensagem_pedido|aviso_ia' OR x->>'nome' IN ('avx.retomada', 'avx.saida')) y;
  ASSERT citam IS NULL, 'ainda no banco: ' || citam;
  -- As linhas dos seis ficam, e não ligam nem pelo comando.
  FOREACH v IN ARRAY ARRAY['rxsync.mensagem_pedido', 'avx.mensagem_pedido', 'rxsync.aviso_ia', 'avx.aviso_ia', 'avx.retomada', 'avx.saida'] LOOP
    ASSERT (SELECT NOT ligado AND NOT construido AND aposentado FROM ml.touch_points WHERE nome = v) AND ml.mudar_touch_point(jsonb_build_object('acao', 'ligar', 'nome', v))->>'motivo' = 'ainda_nao_construido', v || ' ligou';
  END LOOP;
  -- O nome montado (a marca mais o fim) dá desligado, nunca nulo.
  ASSERT ml.touch_point_ligado('avx' || '.retomada') IS FALSE AND ml.saida_ligada('avx') IS FALSE AND ml.repositorio_da_marca('avx') = 'avxautomacao-website', 'os nomes montados';

  -- 2. A porta: 403 nas duas marcas, sem gravar; a marca de teste ainda recebe.
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', c_rx, '{eventos}', 'rx 382'), ('avx', c_avx, '{eventos}', 'avx 382'), ('teste', c_teste, '{eventos}', 'teste 382');
  SELECT count(*) INTO n FROM ml.api_eventos;
  FOREACH v IN ARRAY ARRAY['mensagem.pedido', 'contato.importacao', 'orcamento.pedido'] LOOP
    FOREACH m IN ARRAY ARRAY[c_rx, c_avx] LOOP
      r := ml.api_receber_evento(m, ev || jsonb_build_object('tipo', v, 'evento_id', gen_random_uuid()), 300, '');
      ASSERT r = '{"codigo": 403, "corpo": {"erro": "tipo_nao_permitido"}}'::jsonb, v || ': ' || r;
    END LOOP;
    ASSERT ml.api_receber_evento(c_teste, ev || jsonb_build_object('tipo', v, 'evento_id', gen_random_uuid()), 300, '')->>'codigo' = '202', v || ', na marca de teste';
  END LOOP;
  ASSERT (SELECT count(*) FROM ml.api_eventos WHERE marca <> 'teste') + 3 = (SELECT count(*) FROM ml.api_eventos) AND (SELECT count(*) FROM ml.api_eventos) = n + 3, 'uma recusa gravou';
  r := ml.api_trabalhar_eventos(); ASSERT NOT r ? 'mensagens_pedidas' AND r ? 'avisos' AND r->>'precisa_do_jean' = '0', 'o 93: ' || r;
  r := ml.api_receber_evento(c_avx, ev || jsonb_build_object('tipo', 'formulario.enviado', 'evento_id', gen_random_uuid(), 'pessoa', '{"telefone": "123"}'::jsonb), 300, '');
  ASSERT r->>'codigo' = '400' AND r->'corpo'->>'campo' = 'pessoa.telefone', 'o telefone ruim: ' || r;
  -- O pessoa.esquecer continua nas duas (a porta da LGPD).
  FOREACH m IN ARRAY ARRAY[c_rx, c_avx] LOOP
    ASSERT ml.api_receber_evento(m, ev || jsonb_build_object('tipo', 'pessoa.esquecer', 'evento_id', gen_random_uuid()), 300, '')->>'codigo' = '202', 'o esquecer saiu da porta';
  END LOOP;

  -- 3. As chaves: a dos eventos da RXSync (sql/112) igual; a passagem da prova de cada marca.
  ASSERT (SELECT pode = '{eventos}' AND vale_ate IS NULL FROM ml.marcas_chaves WHERE rotulo = 'rxsync eventos 2026-12'), 'a chave dos eventos mudou';
  ASSERT (SELECT array_agg(marca || ' ' || rotulo ORDER BY marca) = ARRAY['avx prova do github', 'rxsync prova do github'] FROM ml.marcas_chaves WHERE rotulo = 'prova do github' AND pode = '{conhecimento}'), 'a passagem da prova';
  -- A linha antiga que ficou não abre a porta dos eventos.
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', repeat('a', 64), '{consulta}', 'velha da consulta'), ('rxsync', repeat('b', 64), '{conhecimento}', 'velha do conhecimento');
  FOREACH v IN ARRAY ARRAY[repeat('a', 64), repeat('b', 64)] LOOP
    ASSERT ml.api_receber_evento(v, ev || jsonb_build_object('tipo', 'pessoa.esquecer', 'evento_id', gen_random_uuid()), 300, '')->>'codigo' = '401', 'a chave velha abriu a porta';
  END LOOP;
  r := ml.api_publicar_conhecimento_github('{"conferida": true, "repository": "BlushingMoonlight/avxautomacao-website", "repository_owner_id": "223376636", "ref": "refs/heads/main", "ref_type": "branch", "event_name": "push",
    "job_workflow_ref": "BlushingMoonlight/avxautomacao-website/.github/workflows/maria.yml@refs/heads/main", "workflow_ref": "BlushingMoonlight/avxautomacao-website/.github/workflows/maria.yml@refs/heads/main"}',
    (SELECT jsonb_build_object('versao_modelo', 1, 'commit', 'abc3820', 'arquivo', E'# Conhecimento\n\n## As respostas\n### O que é?\n- id: R-001\n- resposta: Uma coisa inventada.\n',
      'precos', '{}'::jsonb, 'textos', textos, 'fatos', fatos) FROM ml.conhecimento WHERE marca = 'avx' AND atual), 400);
  ASSERT r->>'codigo' = '200', 'a prova parou de publicar: ' || r;

  -- 4. A limpeza da missão permanente: o contato do site de 7 meses sem conversa sai; o de 5 fica.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, marca, papel_negocio, ativo)
  VALUES (ml.missao_permanente('avx'), 'pessoa', 'Pessoa Inventada', '5548934' || '382001', h, 'site', 'teste', 'teste', 'avx', 3, false) RETURNING id INTO k;
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, canal, consentimento, base_legal, em) VALUES (k, 'avx', 'formulario.enviado', 'formulario', true, 'teste', now() - interval '5 months');
  PERFORM ml.limpeza_diaria(); PERFORM ml.limpar_permanente(); ASSERT EXISTS (SELECT 1 FROM ml.contatos WHERE id = k), 'saiu antes dos 6 meses';
  UPDATE ml.origens_do_contato SET em = now() - interval '7 months' WHERE contato_id = k;
  PERFORM ml.limpar_permanente(); ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE id = k), 'ficou depois dos 6 meses';
END
$t$;
ROLLBACK;
