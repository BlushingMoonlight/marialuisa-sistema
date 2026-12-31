-- Teste do sql/370 (DEC-631; travas 42, 80 e 152): o que ela diz de cada marca sai do que a marca publicou. O marcador do manual vira o fato; o que
-- falta ou não existe vira o aviso, que nunca sai; sem o fato, a resposta pronta não sai; a publicação sem um obrigatório é recusada e a de antes
-- segue valendo; e o próprio arquivo não entra sem as duas marcas em dia. Dados inventados.
BEGIN;
\set confere `awk '/^DO [$]do[$]/{p=1} p; p&&/^[$]do[$];/{exit}' sql/370_fatos_pela_api.sql`
SELECT set_config('teste.confere', :'confere', true) \g /dev/null
DO $t$
DECLARE r jsonb; v text; m text; f text; x record; v_id bigint; v_msgs bigint; mi bigint; ma bigint; k bigint; ka bigint; msg bigint; cv uuid;
  h text := encode(sha256('t370'::bytea), 'hex'); ha text := encode(sha256('t370a'::bytea), 'hex');
  c_rx text := encode(sha256(convert_to('chave-inventada-370-rx', 'UTF8')), 'hex'); c_avx text := encode(sha256(convert_to('chave-inventada-370-avx', 'UTF8')), 'hex');
  c_falta CONSTANT text := '(sem esta informação agora, veja com a equipe)';
  v_arq CONSTANT text := E'# Conhecimento\n\nO site é https://avxautomacao.com.br\n\n## As respostas\n### O que é?\n- id: R-001\n- resposta: Uma coisa inventada.\n';
  v_corpo jsonb; v_fatos jsonb; v_textos jsonb;
  entra CONSTANT text := 'INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES ($1, $2, ''entrada'', $3, ''recebida'') RETURNING id';
BEGIN
  ASSERT cardinality(ml.fatos_obrigatorios('rxsync')) = 18 AND cardinality(ml.fatos_obrigatorios('avx')) = 13 AND ml.fatos_obrigatorios('teste') = '{}' AND cardinality(ml.momentos_da_marca('avx')) = 6, 'as listas';
  SELECT fatos, textos INTO v_fatos, v_textos FROM ml.conhecimento WHERE marca = 'avx' AND atual;

  -- 1. O manual com os marcadores.
  PERFORM ml.publicar_manual('negocio_avx', 'Garantia: {{fato:garantia}}. Internet: {{fato:sem_internet}}. Abertura: {{texto:arquitetura_a}} Atende: {{fato:onde_atende}}.', repeat('a', 40));
  ASSERT ml.ler_manual('negocio_avx') = 'Garantia: 5 anos de garantia com check-ups anuais inclusos. Internet: processamento 100% local, a casa funciona com ou sem internet. '
     || 'Abertura: Abertura inventada para arquitetura, versão a Atende: Atende das 8h às 18h na Cidade Inventada.', 'os marcadores, com o traço longo em vírgula: ' || ml.ler_manual('negocio_avx');
  PERFORM ml.publicar_manual('negocio_rxsync', 'Essencial: {{fato:oferta_essencial}}. Só o preço: {{preco:gestao.mensal}}.', repeat('a', 40));
  ASSERT ml.ler_manual('negocio_rxsync') = 'Essencial: R$ 299 por mês, oferta inventada. Só o preço: R$ 599.', 'o preço dentro do fato: ' || ml.ler_manual('negocio_rxsync');
  -- O marcador desconhecido, o fato da outra marca e o manual que não é de negócio: o aviso, nunca as chaves nem o fato alheio.
  ASSERT ml.com_os_fatos('avx', 'a {{fato:nao_existe}} b {{texto:nada}} c {{fato:}} d {{fato:oferta_essencial}}') = format('a %1$s b %1$s c %1$s d %1$s', c_falta), 'o marcador desconhecido';
  ASSERT ml.com_os_fatos('avx', '{{preco:essencial.mensal}}') = '(sem valor agora, veja com a equipe)' AND ml.com_os_fatos(NULL, '{{fato:site}}') = c_falta
     AND ml.com_os_fatos('avx', 'sem marcador') = 'sem marcador' AND ml.com_os_fatos('avx', NULL) IS NULL, 'os outros casos da troca';
  PERFORM ml.publicar_manual('teste_fatos', 'x {{fato:site}} {{link_pagamento}}', repeat('a', 40));
  ASSERT ml.ler_manual('teste_fatos') = 'x ' || c_falta || ' {{link_pagamento}}' AND ml.ler_manual('nao_existe') IS NULL, 'o manual que não é de negócio';
  -- Só o traço entre espaços vira vírgula; o do intervalo fica.
  UPDATE ml.conhecimento SET fatos = fatos || '{"garantia": "das 8h–18h — todo dia"}' WHERE marca = 'avx' AND atual;
  ASSERT ml.fato_publicado('avx', 'garantia') = 'das 8h–18h, todo dia', 'o traço: ' || ml.fato_publicado('avx', 'garantia');
  UPDATE ml.conhecimento SET fatos = v_fatos WHERE marca = 'avx' AND atual;

  -- 2. As conversas, e o aviso que nunca sai.
  PERFORM ml.marcar_numero(true);
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';
  INSERT INTO ml.missoes (papel, negocio, marca, estado, objetivo, publico, em_nome_de, aprovar_antes) VALUES ('prospeccao', 'rxsync', 'rxsync', 'em_andamento', 'teste 370', 'teste', 'a RXSync', true) RETURNING id INTO mi;
  INSERT INTO ml.missoes (papel, negocio, marca, estado, objetivo, publico, em_nome_de, aprovar_antes) VALUES ('prospeccao', 'avx', 'avx', 'em_andamento', 'teste 370', 'teste', 'a AVX', true) RETURNING id INTO ma;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
  VALUES (mi, 'empresa', 'Clínica Inventada 370', '5511934563' || '701', h, 'site', 'teste', 'teste', 'respondeu', 'rxsync', 4) RETURNING id INTO k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
  VALUES (ma, 'empresa', 'Estúdio Inventado 370', '5511934563' || '702', ha, 'pesquisa', 'teste', 'teste', 'respondeu', 'avx', 3) RETURNING id INTO ka;
  FOREACH v IN ARRAY ARRAY['A garantia é ' || c_falta, 'Sobre isso estou SEM ESTA  INFORMACAO agora', 'O plano é (sem valor agora, veja com a equipe)'] LOOP
    ASSERT ml.tem_marcador(v) AND ml.conferir_resposta_na_saida(k, v, '')->'problemas' ? 'marcador' AND ml.conferir_resposta_na_saida(ka, v, '')->'problemas' ? 'marcador', 'o aviso passou: ' || v;
    ASSERT ml.chat_site_conferir_saida(gen_random_uuid(), v)->'problemas' ? 'marcador', 'o aviso passou no chat do site: ' || v;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['Não tenho essa informação agora, vou ver com a equipe', 'Sem problema, agora vejo com a equipe', 'A casa funciona com ou sem internet'] LOOP
    ASSERT NOT ml.tem_marcador(v), 'reteve o que é certo: ' || v;
  END LOOP;

  -- 3. A hora que veio de um fato publicado passa; a que não veio de lugar nenhum, não.
  UPDATE ml.touch_points SET construido = true, ligado = true WHERE nome IN ('avx.tudo', 'avx.conhecimento');
  ASSERT (ml.conferir_conhecimento_na_saida(ka, 'A equipe atende das 8h às 18h', '')->>'ok')::boolean, 'a hora do fato: ' || ml.conferir_conhecimento_na_saida(ka, 'A equipe atende das 8h às 18h', '')::text;
  ASSERT ml.conferir_conhecimento_na_saida(ka, 'A equipe atende das 7h às 21h', '')->'problemas' ? 'data_fora_do_dado', 'a hora inventada';

  -- 4. A resposta pronta e o juiz: o que a marca publicou, e nada quando falta.
  EXECUTE entra INTO msg USING k, h, 'de onde veio meu número?';
  ASSERT ml.origem_que_o_banco_tem(k) IS NULL OR ml.resposta_pronta(k, msg) IS NULL OR ml.resposta_pronta(k, msg) !~ 'https?:', 'a origem';
  INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, telefone_hmac, estado) VALUES ('rxsync', gen_random_uuid(), 'mini_teste.concluido', repeat('d', 64), h, 'guardado');
  ASSERT ml.resposta_pronta(k, msg) = 'Foi pelo teste que você fez no site da RXSync, rxsync.com.br', 'com o endereço: ' || COALESCE(ml.resposta_pronta(k, msg), 'nada');
  UPDATE ml.conhecimento SET fatos = fatos - 'endereco' WHERE marca = 'rxsync' AND atual;
  ASSERT ml.resposta_pronta(k, msg) = 'Foi pelo teste que você fez no site da RXSync', 'sem o endereço: ' || COALESCE(ml.resposta_pronta(k, msg), 'nada');
  EXECUTE entra INTO msg USING k, h, 'quanto custa?';
  ASSERT ml.resposta_pronta(k, msg) = 'O Essencial é R$ 299 por mês e o Gestão é R$ 599 por mês, os dois sem fidelidade. Antes tem 7 dias grátis, sem cartão', 'o preço: ' || COALESCE(ml.resposta_pronta(k, msg), 'nada');
  ASSERT (SELECT count(*) FROM jsonb_object_keys(ml.fatos_da_marca('rxsync'))) = 5 AND (SELECT count(*) FROM jsonb_object_keys(ml.fatos_da_marca('avx'))) = 4
     AND jsonb_array_length(ml.permitido_para_o_juiz(k)->'fatos') = 5, 'os 5 fatos do juiz, e só eles';
  -- A versão antiga, de antes dos fatos: nada inventado, e nada quebra.
  UPDATE ml.conhecimento SET fatos = NULL WHERE marca IN ('rxsync', 'avx') AND atual;
  ASSERT ml.resposta_pronta(k, msg) IS NULL AND ml.fatos_da_marca('rxsync') = '{}' AND ml.fatos_da_marca('avx') = '{}', 'sem os fatos, saiu resposta pronta';
  ASSERT ml.ler_manual('negocio_rxsync') = 'Essencial: ' || c_falta || '. Só o preço: R$ 599.' AND ml.permitido_para_o_juiz(k)->'fatos' = '[]', 'o manual na versão antiga: ' || ml.ler_manual('negocio_rxsync');
  r := ml.registrar_retida(k, msg, 'revisora_reteve', '', 'x', 'nao_inventa', 'x');
  ASSERT r->>'espera' = '' AND EXISTS (SELECT 1 FROM ml.escaladas WHERE contato_id = k AND tipo = 'retida' AND estado = 'esperando'), 'sem o fato, a pergunta vai ao Jean: ' || r::text;

  -- 5. O arquivo do SQL não entra sem as duas marcas em dia, e diz o que falta.
  BEGIN EXECUTE current_setting('teste.confere'); ASSERT false, 'o SQL entrou sem os fatos';
  EXCEPTION WHEN raise_exception THEN
    ASSERT SQLERRM LIKE 'falta na publicação que vale: rxsync: site, %conexao, texto %oferta_direta_b. avx: site, %cidades_da_prospeccao. Nada mudou.%', 'a mensagem: ' || SQLERRM; END;
  UPDATE ml.conhecimento c SET fatos = j.f, textos = COALESCE(c.textos, '[]') FROM (SELECT v_fatos - 'garantia' AS f) j WHERE c.marca = 'avx' AND c.atual;
  BEGIN EXECUTE current_setting('teste.confere'); ASSERT false, 'o SQL entrou sem um fato';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM LIKE '% avx: garantia. Nada mudou.%', 'a mensagem de um só: ' || SQLERRM; END;
  UPDATE ml.conhecimento SET atual = false WHERE marca = 'avx';
  BEGIN EXECUTE current_setting('teste.confere'); ASSERT false, 'o SQL entrou sem a publicação da AVX';
  EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM LIKE '% avx: site, %texto construtoras_b. Nada mudou.%', 'a mensagem sem a publicação: ' || SQLERRM; END;

  -- 6. A porta: completa entra; sem um, é recusada, e a de antes segue valendo.
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('avx', c_avx, '{conhecimento}', 'teste 370'), ('rxsync', c_rx, '{conhecimento}', 'teste 370');
  v_corpo := jsonb_build_object('versao_modelo', 1, 'commit', 'abc3701', 'arquivo', v_arq, 'precos', '{}'::jsonb, 'textos', v_textos, 'fatos', v_fatos);
  SELECT count(*) INTO v_msgs FROM ml.mensagens;
  r := ml.api_publicar_conhecimento(c_avx, v_corpo, 500);
  ASSERT r->'corpo' = '{"publicado": true, "respostas": 1, "textos": 6, "fatos": 14}' AND ml.fato_publicado('avx', 'mordomo') LIKE 'Você é o Mordomo,%', 'a completa da AVX: ' || r::text;
  -- O texto do Mordomo é opcional na porta (DEC-641): a publicação sem ele entra, e só ele falta.
  r := ml.api_publicar_conhecimento(c_avx, v_corpo || jsonb_build_object('fatos', v_fatos - 'mordomo'), 500);
  ASSERT r->'corpo'->>'fatos' = '13' AND ml.fato_publicado('avx', 'mordomo') IS NULL, 'sem o texto do Mordomo: ' || r::text;
  r := ml.api_publicar_conhecimento(c_avx, v_corpo, 500);
  SELECT id INTO v_id FROM ml.conhecimento WHERE marca = 'avx' AND atual;
  FOREACH f IN ARRAY ml.fatos_obrigatorios('avx') LOOP
    r := ml.api_publicar_conhecimento(c_avx, v_corpo || jsonb_build_object('fatos', v_fatos - f), 500);
    ASSERT r = jsonb_build_object('codigo', 400, 'corpo', jsonb_build_object('erro', 'fatos', 'motivo', 'faltando', 'chave', f)), 'sem ' || f || ': ' || r;
  END LOOP;
  FOR x IN SELECT * FROM (VALUES ('sem fatos', v_corpo - 'fatos', 'fatos', 'faltando'), ('fatos vazios', v_corpo || '{"fatos": {}}', 'fatos', 'faltando'),
      ('sem uma abertura', v_corpo || jsonb_build_object('textos', v_textos - 5), 'textos', 'faltando'), ('sem os textos', v_corpo - 'textos', 'textos', 'faltando'),
      ('fato vazio', v_corpo || jsonb_build_object('fatos', v_fatos || '{"garantia": ""}'), 'fatos', 'formato'),
      ('fato que pede outro', v_corpo || jsonb_build_object('fatos', v_fatos || '{"garantia": "{{fato:site}}"}'), 'fatos', 'marcador')) z(nome, corpo, erro, motivo) LOOP
    r := ml.api_publicar_conhecimento(c_avx, x.corpo, 500);
    ASSERT r->>'codigo' = '400' AND r->'corpo'->>'erro' = x.erro AND r->'corpo'->>'motivo' = x.motivo, x.nome || ': ' || r;
  END LOOP;
  ASSERT (SELECT id FROM ml.conhecimento WHERE marca = 'avx' AND atual) = v_id AND ml.fato_publicado('avx', 'garantia') LIKE '5 anos%', 'a recusada trocou a versão';
  -- O fato a mais entra (só se acrescenta), e a versão nova vale na hora.
  r := ml.api_publicar_conhecimento(c_avx, v_corpo || jsonb_build_object('commit', 'abc3702', 'fatos', v_fatos || '{"garantia": "6 anos inventados", "outro_fato": "Um a mais"}'), 500);
  ASSERT r->>'codigo' = '200' AND ml.ler_manual('negocio_avx') LIKE 'Garantia: 6 anos inventados.%', 'a versão nova: ' || r;
  -- A RXSync, sem um dos 18.
  r := ml.api_publicar_conhecimento(c_rx, v_corpo || jsonb_build_object('fatos', '{"site": "x"}'::jsonb), 500);
  ASSERT r->'corpo'->>'motivo' = 'faltando', 'a RXSync incompleta: ' || r;
  ASSERT (SELECT count(*) FROM ml.mensagens) = v_msgs, 'publicar pôs mensagem na fila';
END
$t$;
ROLLBACK;
