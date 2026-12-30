-- Teste: a ficha da AVX que vira concierge (sql/082; DEC-267; travas 75 e 87). Desligado, nada
-- abre; com o avx.ficha ligado (sem o avx.retomada), a vez abre, avisa o Jean com a cidade e faz um contato só, no tom
-- de concierge, com o manual de vendas e o do negócio e sem o de prospecção; a retomada da AVX saiu, e a vez é uma só (DEC-331); o pedido
-- de orçamento saiu, e a porta da API só guarda o id dele (DEC-615). Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; x record; k bigint; ret bigint;
  chave_avx text := encode(sha256(convert_to('chave-inventada-da-avx', 'UTF8')), 'hex');
  tel text := '5548934' || '562' || '981';
  h text := repeat('e', 64);
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  ev jsonb;
BEGIN
  -- Desde o sql/093 (DEC-283), as entradas do RXSync e a retomada nascem ligadas; o teste começa com elas desligadas.
  UPDATE ml.touch_points SET ligado = false WHERE nome IN ('rxsync.ficha', 'rxsync.demonstracao', 'rxsync.mini_teste', 'rxsync.retomada');
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('avx', chave_avx, '{eventos}', 'avx eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('negocio_avx', 'MANUAL DO NEGÓCIO INVENTADO', repeat('a', 40)),
    ('vendas', 'MANUAL DE VENDAS INVENTADO', repeat('a', 40)), ('prospeccao', 'MANUAL DE PROSPECÇÃO INVENTADO', repeat('a', 40))
  ON CONFLICT (papel) DO NOTHING;
  ev := jsonb_build_object('versao', 1, 'evento_id', '2b7e1c2a-9d1f-4c55-8c1e-000000000301', 'tipo', 'formulario.enviado',
          'ocorrido_em', agora, 'pessoa', jsonb_build_object('nome', 'Morador Inventado', 'telefone', tel, 'cidade', 'Cidade Exemplo (SC) 4899'),
          'origem', jsonb_build_object('canal', 'formulario', 'pagina', '/contato/'),
          'consentimento', jsonb_build_object('whatsapp', true, 'texto_versao', 'v1', 'marcado_em', agora));

  -- 1. Desligado: nada abre.
  r := ml.api_receber_evento(chave_avx, ev, 400, h);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas) AND NOT EXISTS (SELECT 1 FROM ml.contatos WHERE origem = 'site'), 'desligado abriu';
  ASSERT ml.touch_point_da_retomada('avx', 'formulario.enviado') = 'avx.ficha' AND ml.touch_point_da_retomada('rxsync', 'formulario.enviado') = 'rxsync.demonstracao', 'o touch point';
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'avx.ficha'), 'o avx.ficha construído e desligado';

  -- 2. O avx.ficha ligado, sem o avx.retomada: a vez abre, com a cidade limpa no detalhe.
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('avx.tudo', 'avx.ficha');
  r := ml.api_receber_evento(chave_avx, ev || '{"evento_id": "2b7e1c2a-9d1f-4c55-8c1e-000000000302"}', 400, h);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '2b7e1c2a-9d1f-4c55-8c1e-000000000302') = 'retomada_aberta', 'a vez abriu';
  SELECT id, contato_id INTO ret, k FROM ml.retomadas WHERE gatilho = 'formulario.enviado' AND marca = 'avx';
  ASSERT (SELECT detalhe->>'cidade' = 'Cidade Exemplo (SC)' FROM ml.retomadas WHERE id = ret), 'a cidade: ' || (SELECT detalhe::text FROM ml.retomadas WHERE id = ret);
  ASSERT ml.vezes_do_caso('avx', 'formulario.enviado') = 1 AND ml.vezes_do_caso('rxsync', 'formulario.enviado') = 1, 'as vezes sem a retomada';

  -- 3. O aviso do começo, com a cidade e o final do número; o contato na hora, na mesma rodada, um só (DEC-350).
  UPDATE ml.missoes SET janela = NULL WHERE permanente AND marca = 'avx';
  SELECT max(f.detalhe) FILTER (WHERE f.acao = 'aviso')::jsonb AS d, count(*) FILTER (WHERE f.acao = 'contato') AS c INTO x FROM ml.retomadas_a_fazer(5) f;
  ASSERT x.d->>'cidade' = 'Cidade Exemplo (SC)' AND x.d->>'final' = '2981' AND x.d->>'gatilho' = 'formulario.enviado'
         AND NOT (x.d::text LIKE '%' || tel || '%'), 'o aviso: ' || COALESCE(x.d::text, 'nada');
  ASSERT x.c = 1, 'o contato do concierge';
  UPDATE ml.retomadas SET proximo_em = now() - interval '1 minute' WHERE id = ret;
  ASSERT (SELECT count(*) FROM ml.retomadas_a_fazer(5) f WHERE f.acao = 'contato') = 0, 'o concierge escreveu de novo';
  ASSERT (SELECT estado = 'fim' AND passo = 1 FROM ml.retomadas WHERE id = ret), 'sem o avx.retomada, um contato só';

  -- 4. O contexto do concierge: o manual de vendas e o do negócio, sem o de prospecção; é o último.
  UPDATE ml.retomadas SET estado = 'ativa', motivo = NULL, acabou_em = NULL WHERE id = ret;
  r := ml.contexto_da_retomada(ret);
  ASSERT (r->>'ok')::boolean AND (r->'retomada'->>'concierge')::boolean AND (r->'retomada'->>'ultimo')::boolean
         AND r->'retomada'->'detalhe'->>'cidade' = 'Cidade Exemplo (SC)', 'o contexto: ' || r::text;
  ASSERT strpos(r->>'manual', 'MANUAL DE VENDAS') > 0 AND strpos(r->>'manual', 'MANUAL DO NEGÓCIO') > 0
         AND strpos(r->>'manual', 'MANUAL DE PROSPECÇÃO') = 0, 'os manuais do concierge';

  -- 5. A retomada da AVX saiu (DEC-331, trava 108): mesmo com o avx.retomada ligado à força, a ficha tem uma vez só.
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome = 'avx.retomada';
  ASSERT ml.vezes_do_caso('avx', 'formulario.enviado') = 1, 'as vezes com a retomada';
  r := ml.contexto_da_retomada(ret);
  ASSERT (r->'retomada'->>'ultimo')::boolean, 'a 1ª é a última, com a retomada';

  -- 6. O pedido de orçamento saiu (DEC-615): a porta ainda aceita o tipo, porque da v1 nada se tira (DEC-572), e fica só o id, sem o corpo.
  r := ml.api_receber_evento(chave_avx, jsonb_build_object('versao', 1, 'evento_id', '2b7e1c2a-9d1f-4c55-8c1e-000000000401', 'tipo', 'orcamento.pedido',
         'ocorrido_em', agora, 'ref_externa', 'OBRA-401', 'dados', jsonb_build_object('itens', jsonb_build_array(jsonb_build_object('descricao', 'Cabo inventado', 'quantidade', 4)))), 400, NULL);
  ASSERT r->'codigo' = '202', 'a porta recusou o que a v1 promete: ' || r::text;
  r := ml.api_trabalhar_eventos();
  ASSERT jsonb_array_length(r->'avisos') = 0 AND (SELECT estado <> 'a_trabalhar' AND corpo IS NULL FROM ml.api_eventos WHERE evento_id = '2b7e1c2a-9d1f-4c55-8c1e-000000000401'), 'o pedido de orçamento ainda é guardado';
END
$t$;
ROLLBACK;
