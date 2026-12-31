-- Teste: a ficha do site da AVX direto à Maria (sql/124, workflow 95; DEC-331, trava 108). Dados inventados.
-- Com o avx.site desligado, nada entra (503). Ligado: só o formulario.enviado com a base legal do pedido do titular
-- (400 no resto), pela mesma entrada dos eventos, com a marca avx. O contato fica só para responder, a vez abre com o
-- avx.ficha ligado, e a resposta sai como a resposta a um pedido, uma vez só, com os dois horários de reunião; a
-- iniciativa dela não sai. A entrada pela chave segue igual. O esquecer
-- que o negócio pede anota só a marca dele.
BEGIN;
DO $t$
DECLARE
  r jsonb; k bigint; ret bigint; m1 bigint; x record;
  chave_avx text := encode(sha256(convert_to('chave-inventada-da-avx-127', 'UTF8')), 'hex');
  tel text := '5548934' || '562' || '127';
  h text := encode(sha256('ficha127'::bytea), 'hex');
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  ev jsonb;
BEGIN
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('negocio_avx', 'MANUAL DO NEGÓCIO INVENTADO', repeat('a', 40)),
    ('vendas', 'MANUAL DE VENDAS INVENTADO', repeat('a', 40)), ('prospeccao', 'MANUAL DE PROSPECÇÃO INVENTADO', repeat('a', 40))
  ON CONFLICT (papel) DO NOTHING;
  ev := jsonb_build_object('versao', 1, 'evento_id', '7d7e1c2a-9d1f-4c55-8c1e-000000127001', 'tipo', 'formulario.enviado',
          'ocorrido_em', agora, 'pessoa', jsonb_build_object('nome', 'Morador Inventado', 'telefone', tel, 'email', 'MORADOR@exemplo.com.br', 'cidade', 'Cidade Exemplo (SC)'),
          'origem', jsonb_build_object('canal', 'formulario', 'pagina', '/contato/'),
          'consentimento', jsonb_build_object('whatsapp', true, 'base_legal', 'pedido_do_titular',
                                              'texto_versao', 'ficha-avx-2026-12-v1', 'marcado_em', agora),
          'dados', jsonb_build_object('assunto', 'Automação de um apartamento inventado'));

  -- 1. Os touch points: o avx.site construído e desligado; a prospecção da AVX voltou
  -- construída e desligada (DEC-461, o sql/222).
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'avx.site'), 'o avx.site';
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'avx.prospeccao'), 'a prospecção da AVX';

  -- 2. Desligado: 503, e nada entra.
  r := ml.site_avx_ficha(ev, 600, h);
  ASSERT (r->>'codigo')::int = 503 AND r->'corpo'->>'erro' = 'desligado', 'desligado: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.api_eventos), 'desligado guardou o evento';

  -- 3. Ligado: só a ficha, com a base legal do pedido do titular.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'avx.site';
  r := ml.site_avx_ficha(ev || '{"tipo": "ficha.iniciada"}', 600, h);
  ASSERT (r->>'codigo')::int = 400 AND r->'corpo'->>'campo' = 'tipo', 'o tipo: ' || r::text;
  r := ml.site_avx_ficha(jsonb_set(ev, '{consentimento,base_legal}', '"consentimento"'), 600, h);
  ASSERT (r->>'codigo')::int = 400 AND r->'corpo'->>'campo' = 'consentimento', 'a base legal: ' || r::text;
  r := ml.site_avx_ficha(ev - 'consentimento', 600, h);
  ASSERT (r->>'codigo')::int = 400, 'sem o consentimento: ' || r::text;
  r := ml.site_avx_ficha('[]'::jsonb, 600, h);
  ASSERT (r->>'codigo')::int = 400, 'o corpo que não é objeto: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.api_eventos), 'a ficha recusada guardou o evento';

  -- 4. A ficha certa entra com a marca avx; sem o avx.ficha, a vez não abre.
  r := ml.site_avx_ficha(ev, 600, h);
  ASSERT (r->>'codigo')::int = 202, 'a ficha não entrou: ' || r::text;
  ASSERT (SELECT marca FROM ml.api_eventos WHERE evento_id = '7d7e1c2a-9d1f-4c55-8c1e-000000127001') = 'avx', 'a marca';
  r := ml.site_avx_ficha(ev, 600, h);
  ASSERT (SELECT count(*) FROM ml.api_eventos) = 1, 'a mesma ficha entrou duas vezes: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retomadas), 'a vez abriu sem o avx.ficha';

  -- 5. Com o avx.ficha ligado: o contato só para responder, com a base legal do pedido, e a vez aberta.
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('avx.tudo', 'avx.ficha');
  r := ml.site_avx_ficha(ev || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127002"}', 600, h);
  ASSERT (r->>'codigo')::int = 202, 'a segunda ficha: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
  SELECT id INTO k FROM ml.contatos WHERE numero_hmac = h AND marca = 'avx';
  ASSERT (SELECT so_responder AND base_legal LIKE 'pedido do titular (art. 7º, V)%' AND email = 'morador@exemplo.com.br' FROM ml.contatos WHERE id = k),
    'o contato: ' || (SELECT row_to_json(c)::text FROM ml.contatos c WHERE id = k);
  SELECT id INTO ret FROM ml.retomadas WHERE contato_id = k AND gatilho = 'formulario.enviado' AND marca = 'avx';
  ASSERT ret IS NOT NULL, 'a vez da ficha não abriu';
  ASSERT (SELECT (detalhe->>'pedido')::boolean FROM ml.retomadas WHERE id = ret), 'a vez sem a marca do pedido';
  ASSERT ml.vezes_do_caso('avx', 'formulario.enviado') = 1, 'mais de uma vez';
  -- No CRM dela, sozinho (DEC-350, trava 109): a pessoa da ficha da AVX vira lead quente, com o número no contato.
  ASSERT (SELECT numero IS NOT NULL AND pessoa_id IS NOT NULL FROM ml.contatos WHERE id = k), 'a ficha da AVX sem o número ou fora do CRM';
  ASSERT (SELECT r2.etapa = 'lead' AND ml.temperatura(r2.etapa, r2.ultima_resposta_em) = 'quente'
          FROM ml.relacoes r2 JOIN ml.contatos c2 ON c2.pessoa_id = r2.pessoa_id WHERE c2.id = k LIMIT 1),
    'a ficha da AVX não está quente no CRM';
  -- Os dois horários de reunião vêm com a ficha.
  ASSERT jsonb_array_length(ml.horarios_para_oferecer(k)) = 2, 'os horários da ficha: ' || ml.horarios_para_oferecer(k)::text;

  -- 6. A resposta: sai como a resposta a um pedido, uma vez só.
  UPDATE ml.missoes SET janela = NULL WHERE permanente AND marca = 'avx';
  -- Na hora (DEC-350): o começo e a resposta na mesma rodada, sem a hora de espera de antes.
  ASSERT (SELECT proximo_em <= now() FROM ml.retomadas WHERE id = ret), 'a vez da resposta espera';
  ASSERT (SELECT count(*) FROM ml.retomadas_a_fazer(5) f WHERE f.acao = 'contato' AND f.retomada_id = ret) = 1, 'a vez da resposta';
  ASSERT (SELECT estado = 'fim' AND passo = 1 FROM ml.retomadas WHERE id = ret), 'a vez não ficou uma só';
  r := ml.gravar_retomada(ret, 'Oi, aqui é a Maria, da AVX. Uma resposta inventada.', 'respondeu');
  ASSERT (r->>'ok')::boolean AND (r->>'na_fila') IS NOT NULL, 'a resposta não entrou: ' || r::text;
  m1 := (r->>'na_fila')::bigint;
  ASSERT (SELECT chamada_em IS NOT NULL AND iniciativa IS NULL FROM ml.mensagens WHERE id = m1), 'a resposta não ficou como pedido';
  r := ml.liberar_envio(m1);
  ASSERT r->>'motivo' IS DISTINCT FROM 'so_responder', 'a resposta à ficha ficou presa: ' || r::text;
  r := ml.gravar_retomada(ret, 'Outra resposta inventada.', 'respondeu');
  ASSERT r->>'motivo' IN ('ja_saiu', 'nao_vale'), 'a resposta entrou duas vezes: ' || r::text;
  -- A iniciativa dela, para quem só pediu a resposta, não sai.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, iniciativa)
  VALUES (k, h, 'saida', 'Uma retomada inventada.', 'na_fila', 'retomada') RETURNING id INTO m1;
  ASSERT ml.liberar_envio(m1)->>'motivo' = 'so_responder', 'a iniciativa saiu a quem só pediu a resposta';

  -- 7. A entrada pela chave da AVX continua igual.
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('avx', chave_avx, '{eventos}', 'avx eventos');
  r := ml.api_receber_evento(chave_avx, ev || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127003"}', 600, h);
  ASSERT (r->>'codigo')::int = 202, 'a entrada pela chave: ' || r::text;
  r := ml.api_receber_evento(repeat('0', 64), ev || '{"evento_id": "7d7e1c2a-9d1f-4c55-8c1e-000000127004"}', 600, h);
  ASSERT (r->>'codigo')::int = 401, 'a chave errada: ' || r::text;

  -- 8. O esquecer que o negócio pede anota só a marca dele, com o número e o e-mail embaralhados, e apaga o contato.
  ASSERT ml.api_esquecer_pessoa('avx', NULL, h) = 'esquecido', 'o esquecer do negócio';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE id = k), 'o contato ficou depois do esquecer';
  ASSERT (SELECT count(*) = 2 AND bool_and(marca = 'avx') FROM ml.esquecidos WHERE numero_hmac IN (h, ml.marca_do_email('morador@exemplo.com.br'))), 'a marca do esquecer do negócio';
  ASSERT COALESCE(current_setting('ml.esquecer_marca', true), '') = '', 'a marca do esquecer ficou na transação';
END
$t$;
ROLLBACK;
