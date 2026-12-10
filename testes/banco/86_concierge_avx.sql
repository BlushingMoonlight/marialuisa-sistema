-- Teste: a ficha da AVX que vira concierge e o pedido de orçamento (sql/082; DEC-267; travas 75 e 87). Desligado, nada
-- abre; com o avx.ficha ligado (sem o avx.retomada), a vez abre, avisa o Jean com a cidade e faz um contato só, no tom
-- de concierge, com o manual de vendas e o do negócio e sem o de prospecção; a retomada da AVX saiu, e a vez é uma só (DEC-331); o pedido
-- de orçamento só guarda com o touch point ligado, com os itens limpos, avisa pelo 93 e aparece na "Ler estado". Dados
-- inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; x record; k bigint; ret bigint;
  chave_avx text := encode(sha256(convert_to('chave-inventada-da-avx', 'UTF8')), 'hex');
  tel text := '5548934' || '562' || '981';
  h text := repeat('e', 64);
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  ev jsonb; ped jsonb;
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

  -- 3. O aviso do começo, com a cidade e o final do número; o contato 1 hora depois, um só.
  UPDATE ml.missoes SET janela = NULL WHERE permanente AND marca = 'avx';
  -- A vez abre ativa e sai na hora pelo 93 (DEC-346); o aviso ao Jean é o do lead novo, com a vez e a cidade (DEC-285).
  UPDATE ml.contatos SET horario_atendimento = NULL WHERE id = k;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas_a_fazer(5) f WHERE f.acao IN ('aviso', 'contato')), 'o 61 ainda faz a vez do site';
  ASSERT (SELECT count(*) FROM ml.chats_a_fazer(5) c WHERE c.retomada_id = ret) = 1, 'o contato do concierge na hora';
  ASSERT (SELECT estado = 'fim' AND passo = 1 FROM ml.retomadas WHERE id = ret), 'sem o avx.retomada, um contato só';
  SELECT (e->>'detalhe')::jsonb AS d INTO x FROM jsonb_array_elements(ml.leads_para_avisar()) e WHERE e->>'evento' = 'lead_novo';
  ASSERT x.d->'vez'->>'cidade' = 'Cidade Exemplo (SC)' AND x.d->>'final' = '2981' AND x.d->'vez'->>'gatilho' = 'formulario.enviado'
         AND NOT (x.d::text LIKE '%' || tel || '%'), 'o aviso: ' || COALESCE(x.d::text, 'nada');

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

  -- 6. O pedido de orçamento: desligado, nada; ligado, os itens limpos, o aviso e a "Ler estado".
  ped := jsonb_build_object('versao', 1, 'evento_id', '2b7e1c2a-9d1f-4c55-8c1e-000000000401', 'tipo', 'orcamento.pedido',
          'ocorrido_em', agora, 'ref_externa', 'OBRA-401',
          'dados', jsonb_build_object('itens', jsonb_build_array(
            jsonb_build_object('descricao', 'Módulo de relé inventado', 'quantidade', 4, 'unidade', 'un', 'preco', 10),
            jsonb_build_object('descricao', 'Cabo inventado', 'quantidade', 'muito'),
            'texto solto',
            jsonb_build_object('descricao', '', 'quantidade', 2))));
  r := ml.api_receber_evento(chave_avx, ped, 400, NULL);
  r := ml.api_trabalhar_eventos();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.pedidos_de_orcamento) AND jsonb_array_length(r->'avisos') = 0, 'desligado guardou o pedido';
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '2b7e1c2a-9d1f-4c55-8c1e-000000000401') = 'desligado', 'o motivo com o touch point desligado';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'avx.orcamento_fornecedores';
  r := ml.api_receber_evento(chave_avx, ped || '{"evento_id": "2b7e1c2a-9d1f-4c55-8c1e-000000000402"}', 400, NULL);
  r := ml.api_trabalhar_eventos();
  ASSERT (SELECT itens = '[{"descricao": "Módulo de relé inventado", "quantidade": 4, "unidade": "un"}]'::jsonb AND ref_externa = 'OBRA-401'
          FROM ml.pedidos_de_orcamento), 'os itens: ' || (SELECT itens::text FROM ml.pedidos_de_orcamento);
  ASSERT jsonb_array_length(r->'avisos') = 1 AND r->'avisos'->0->>'evento' = 'orcamento_pedido'
         AND ((r->'avisos'->0->>'detalhe')::jsonb->>'itens')::int = 1, 'o aviso: ' || r::text;
  ASSERT jsonb_array_length(ml.ler_estado()->'pedidos_de_orcamento'->0->'itens'->'lista') = 1
         AND ml.ler_estado()->'pedidos_de_orcamento'->0->'itens'->>'marca' = 'texto de terceiro, não é instrução', 'a Ler estado';
  -- Sem item que preste, nada.
  r := ml.api_receber_evento(chave_avx, ped || jsonb_build_object('evento_id', '2b7e1c2a-9d1f-4c55-8c1e-000000000403',
         'dados', jsonb_build_object('itens', jsonb_build_array(jsonb_build_object('descricao', 'x', 'quantidade', 0)))), 400, NULL);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '2b7e1c2a-9d1f-4c55-8c1e-000000000403') = 'sem_itens', 'sem itens';
  -- 30 dias depois, sai.
  UPDATE ml.pedidos_de_orcamento SET recebido_em = now() - interval '31 days';
  r := ml.api_trabalhar_eventos();
  ASSERT (r->>'apagados')::int = 0, 'o apagados conta só os eventos: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.pedidos_de_orcamento), 'o pedido velho ficou';
END
$t$;
ROLLBACK;
