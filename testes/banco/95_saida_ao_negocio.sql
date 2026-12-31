-- Teste: o pessoa.saiu de volta ao negócio de origem (sql/090, DEC-279, trava 93). Desligado, nada entra na fila; o
-- touch point não liga antes de construído. Ligado: o "pare" e o "esquecer" do Jean avisam só a marca de origem com o
-- código do negócio, uma vez; o contato sem código (a prospecção) não gera nada; o "pessoa.esquecer" do próprio
-- negócio não volta e tira da fila o que ainda ia para ele; o "pare" fica mesmo com a fila quebrada; o envelope leva
-- só o contrato; o reenvio dobra a espera; a resposta decide pela regra do sql/362 (DEC-629; o teste dela é o 362), e a
-- desistência é contada para o 94 avisar; a limpeza é por marca; o código e o HMAC saem quando termina, e o id sai em
-- 30 dias. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; e jsonb; mr bigint; ma bigint; k1 bigint; k2 bigint; k3 bigint; k4 bigint; s bigint; v text;
  h1 text := encode(sha256('saida95a'::bytea), 'hex'); h2 text := encode(sha256('saida95b'::bytea), 'hex');
  h3 text := encode(sha256('saida95c'::bytea), 'hex'); h4 text := encode(sha256('saida95d'::bytea), 'hex');
  tel1 text := '5511934' || '595' || '001'; tel2 text := '5511934' || '595' || '002';
  tel3 text := '5511934' || '595' || '003'; tel4 text := '5511934' || '595' || '004';
BEGIN
  mr := ml.missao_permanente('rxsync'); ma := ml.missao_permanente('avx');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mr, 'pessoa', 'Dona Inventada', tel1, h1, 'site', 'inventado', 'consentimento (teste)', 'respondeu', true, 'CLI-951', 'rxsync', 2)
  RETURNING id INTO k1;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (ma, 'pessoa', 'Dona Inventada', tel1, h1, 'site', 'inventado', 'consentimento (teste)', 'respondeu', false, 'avx-952', 'avx', 3)
  RETURNING id INTO k2;  -- o mesmo número na AVX (um contato ativo por número)
  -- Sem código do negócio: a prospecção.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (mr, 'pessoa', 'Seu Inventado', tel3, h3, 'pesquisa', 'inventado', 'legítimo interesse (teste)', 'respondeu', true, 'rxsync', 2)
  RETURNING id INTO k3;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mr, 'pessoa', 'Outra Inventada', tel2, h2, 'site', 'inventado', 'consentimento (teste)', 'respondeu', true, 'CLI-953', 'rxsync', 2)
  RETURNING id INTO k4;

  -- 1. Desligado (construído desde o sql/103, DEC-298, e nunca ligado por PR): o "pare" não põe nada na fila.
  ASSERT NOT (SELECT ligado FROM ml.touch_points WHERE nome = 'rxsync.saida'), 'a saída entrou ligada';
  -- A saída não construída não liga (como entrou no sql/090): o teste desfaz o construído só aqui.
  UPDATE ml.touch_points SET construido = false WHERE nome = 'rxsync.saida';
  ASSERT ml.mudar_touch_point('{"acao": "ligar", "nome": "rxsync.saida"}')->>'motivo' = 'ainda_nao_construido', 'a saída ligou antes de construída';
  UPDATE ml.touch_points SET construido = true WHERE nome = 'rxsync.saida';
  PERFORM ml.registrar_saida(h2);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.saidas_negocio), 'desligada, a saída guardou o pare';
  ASSERT ml.saidas_a_enviar('rxsync', 20) = '{"avisos": [], "desistiu": 0}'::jsonb, 'desligada, a saída mandou';

  -- 2. Ligada (o PR que liga marca como construída; o Jean liga): também com o "parar tudo" e sem o "tudo" da empresa.
  UPDATE ml.touch_points SET construido = true, ligado = true WHERE nome = 'rxsync.saida';
  -- A saída da AVX saiu (DEC-637): o teste a inventa, para conferir que uma marca não recebe o que é da outra.
  INSERT INTO ml.touch_points (nome, marca, o_que, ordem, ligado, construido) VALUES ('avx.saida', 'avx', 'uma saída inventada, para o teste ter duas marcas', 999, true, true)
  ON CONFLICT (nome) DO UPDATE SET ligado = true, construido = true;
  UPDATE ml.touch_points SET ligado = false WHERE nome IN ('rxsync.tudo', 'avx.tudo');
  UPDATE ml.estado_geral SET parado = true WHERE id;
  PERFORM ml.registrar_saida(h1);
  ASSERT (SELECT count(*) FROM ml.saidas_negocio) = 2, 'o pare não avisou as duas marcas de origem';
  ASSERT EXISTS (SELECT 1 FROM ml.saidas_negocio WHERE marca = 'rxsync' AND ref_externa = 'CLI-951' AND motivo = 'pare' AND telefone_hmac = h1),
         'faltou a RXSync';
  ASSERT EXISTS (SELECT 1 FROM ml.saidas_negocio WHERE marca = 'avx' AND ref_externa = 'avx-952' AND motivo = 'pare'), 'faltou a AVX';
  -- O "pare" de novo não repete (o bloqueio é um só), e o contato sem código não gera nada.
  PERFORM ml.registrar_saida(h1);
  PERFORM ml.registrar_saida(h3);
  ASSERT (SELECT count(*) FROM ml.saidas_negocio) = 2, 'repetiu ou avisou quem não veio do negócio';
  UPDATE ml.estado_geral SET parado = false WHERE id;

  -- 3. O envelope: só o contrato.
  r := ml.saidas_a_enviar('rxsync', 20)->'avisos';
  ASSERT jsonb_array_length(r) = 1, 'a leitura da RXSync: ' || r::text;
  e := r->0->'corpo';
  ASSERT (SELECT array_agg(k ORDER BY k) FROM jsonb_object_keys(e) k) = ARRAY['dados', 'evento_id', 'ocorrido_em', 'pessoa', 'ref_externa', 'tipo', 'versao'],
         'o envelope tem outros campos: ' || e::text;
  ASSERT e->>'tipo' = 'pessoa.saiu' AND (e->>'versao')::int = 1 AND e->>'ref_externa' = 'CLI-951'
         AND e->'pessoa' = jsonb_build_object('telefone_hmac', h1) AND e->'dados' = '{"motivo": "pare"}'::jsonb, 'o envelope: ' || e::text;
  ASSERT e->>'ocorrido_em' ~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}-03:00$', 'a data: ' || (e->>'ocorrido_em');
  ASSERT position(tel1 in e::text) = 0 AND position('Inventada' in e::text) = 0, 'o envelope levou o número ou o nome';
  ASSERT (e->>'evento_id')::uuid = (SELECT evento_id FROM ml.saidas_negocio WHERE marca = 'rxsync' AND ref_externa = 'CLI-951'), 'o evento_id';
  s := (r->0->>'id')::bigint;

  -- 4. A espera: a mesma rodada não pega de novo; sem resposta, reenvia com o mesmo evento_id depois da espera dobrada.
  ASSERT ml.saidas_a_enviar('rxsync', 20)->'avisos' = '[]'::jsonb, 'pegou de novo antes da espera';
  ASSERT ml.saida_resultado(s, 0, NULL) = 'reenvia', 'sem rede não reenviou';
  ASSERT ml.saida_resultado(s, 429, '{"erro": "limite"}') = 'reenvia' AND ml.saida_resultado(s, 503, '{"erro": "desligado"}') = 'reenvia' AND ml.saida_resultado(s, 404, NULL) = 'reenvia', 'o 429, o 503 ou o 404';
  ASSERT (SELECT proxima_em BETWEEN now() + interval '50 seconds' AND now() + interval '70 seconds' FROM ml.saidas_negocio WHERE id = s), 'a primeira espera não é 1 minuto';
  UPDATE ml.saidas_negocio SET proxima_em = now() - interval '1 second' WHERE id = s;
  r := ml.saidas_a_enviar('rxsync', 20)->'avisos';
  ASSERT (r->0->'corpo'->>'evento_id') = (e->>'evento_id'), 'o reenvio trocou o evento_id';
  ASSERT (SELECT tentativas = 2 AND proxima_em BETWEEN now() + interval '110 seconds' AND now() + interval '130 seconds' FROM ml.saidas_negocio WHERE id = s),
         'a segunda espera não é 2 minutos';
  UPDATE ml.saidas_negocio SET tentativas = 20, proxima_em = now() - interval '1 second' WHERE id = s;
  PERFORM ml.saidas_a_enviar('rxsync', 20);
  ASSERT (SELECT proxima_em <= now() + interval '24 hours' FROM ml.saidas_negocio WHERE id = s), 'a espera passou de 24 horas';

  -- 5. 2xx com o recebido entrega: o código e o HMAC saem; o mesmo resultado de novo não muda nada.
  ASSERT ml.saida_resultado(s, 202, '{"recebido": true}') = 'entregue', 'o 202 não entregou';
  ASSERT (SELECT estado = 'entregue' AND ref_externa IS NULL AND telefone_hmac IS NULL AND terminada_em IS NOT NULL AND ultimo_codigo = 202
          FROM ml.saidas_negocio WHERE id = s), 'a entregue guardou o código ou o HMAC';
  ASSERT ml.saida_resultado(s, 500, NULL) = 'nada', 'a entregue voltou a reenviar';

  -- 6. O erro do contrato é definitivo.
  r := ml.saidas_a_enviar('avx', 20)->'avisos';
  ASSERT jsonb_array_length(r) = 1 AND r->0->'corpo'->>'ref_externa' = 'avx-952', 'a leitura da AVX: ' || r::text;
  ASSERT ml.saida_resultado((r->0->>'id')::bigint, 400, '{"erro": "campo"}') = 'erro', 'o 400 do contrato não é erro definitivo';
  ASSERT (SELECT ref_externa IS NULL AND telefone_hmac IS NULL FROM ml.saidas_negocio WHERE id = (r->0->>'id')::bigint), 'o erro guardou o código';

  -- 7. O "esquecer" do Jean avisa a marca de origem; o recusado (o final que não bate) não avisa.
  r := ml.esquecer(jsonb_build_object('contato_id', k4, 'final', '0000'));
  ASSERT NOT COALESCE((r->>'ok')::boolean, false), 'o esquecer com o final errado passou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.saidas_negocio WHERE ref_externa = 'CLI-953'), 'o esquecer recusado avisou';
  r := ml.esquecer(jsonb_build_object('contato_id', k4, 'final', '5002'));
  ASSERT (r->>'ok')::boolean, 'o esquecer: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.saidas_negocio WHERE marca = 'rxsync' AND ref_externa = 'CLI-953' AND motivo = 'esquecer' AND telefone_hmac = h2),
         'o esquecer não avisou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE id = k4), 'o esquecer não apagou';

  -- 8. O "pessoa.esquecer" do próprio negócio não volta a ele.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mr, 'pessoa', 'Mais Uma Inventada', tel4, h4, 'site', 'inventado', 'consentimento (teste)', 'respondeu', true, 'CLI-954', 'rxsync', 2);
  v := ml.api_esquecer_pessoa('rxsync', 'CLI-954', NULL);
  ASSERT v = 'esquecido', 'o pessoa.esquecer: ' || v;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.saidas_negocio WHERE ref_externa = 'CLI-954'), 'o pessoa.esquecer voltou ao negócio';
  -- 8b. O "pare" ainda na fila (o webhook fora do ar) e depois o pessoa.esquecer do mesmo negócio: a pendente sai.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mr, 'pessoa', 'Mais Uma Inventada', tel4, h4, 'site', 'inventado', 'consentimento (teste)', 'respondeu', true, 'CLI-956', 'rxsync', 2);
  PERFORM ml.registrar_saida(h4);
  ASSERT EXISTS (SELECT 1 FROM ml.saidas_negocio WHERE ref_externa = 'CLI-956' AND estado = 'pendente'), 'o pare não entrou na fila';
  v := ml.api_esquecer_pessoa('rxsync', 'CLI-956', NULL);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.saidas_negocio WHERE ref_externa = 'CLI-956' OR telefone_hmac = h4),
         'o pessoa.esquecer deixou na fila o aviso ao próprio negócio';

  -- 8c. O "pare" nunca depende da fila (trava 1): com a fila quebrada, o bloqueio fica.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio)
  VALUES (mr, 'pessoa', 'Mais Uma Inventada', tel4, h4, 'site', 'inventado', 'consentimento (teste)', 'respondeu', true, 'CLI-957', 'rxsync', 2);
  DELETE FROM ml.bloqueios WHERE numero_hmac = h4;
  ALTER TABLE ml.saidas_negocio ADD CONSTRAINT teste95_quebrada CHECK (false) NOT VALID;
  PERFORM ml.registrar_saida(h4);
  ASSERT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = h4), 'a fila quebrada desfez o pare';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.saidas_negocio WHERE ref_externa = 'CLI-957'), 'a fila quebrada guardou o aviso';
  ALTER TABLE ml.saidas_negocio DROP CONSTRAINT teste95_quebrada;

  -- 9. Com a saída desligada, a pendente espera; 7 dias sem entregar, desiste e perde o código; 30 dias depois, sai.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.saida';
  ASSERT ml.saidas_a_enviar('rxsync', 20) = '{"avisos": [], "desistiu": 0}'::jsonb, 'desligada, mandou a pendente';
  UPDATE ml.saidas_negocio SET ocorrido_em = now() - interval '8 days' WHERE ref_externa = 'CLI-953';
  -- A desistência é só da marca, e a leitura conta quantas desistiu, para o 94 avisar pelo 01.
  ASSERT ml.saidas_a_enviar('avx', 20)->>'desistiu' = '0', 'a AVX desistiu da pendente da RXSync';
  ASSERT ml.saidas_a_enviar('rxsync', 20) = '{"avisos": [], "desistiu": 1}'::jsonb, 'a desistência de 7 dias não foi contada';
  ASSERT (SELECT estado = 'desistiu' AND ref_externa IS NULL AND telefone_hmac IS NULL FROM ml.saidas_negocio WHERE motivo = 'esquecer'),
         'não desistiu em 7 dias';
  ASSERT ml.saidas_a_enviar('rxsync', 20)->>'desistiu' = '0', 'contou a mesma desistência duas vezes';
  UPDATE ml.saidas_negocio SET terminada_em = now() - interval '31 days' WHERE estado <> 'pendente';
  PERFORM ml.saidas_a_enviar('avx', 20);
  ASSERT EXISTS (SELECT 1 FROM ml.saidas_negocio WHERE marca = 'rxsync'), 'a limpeza da AVX apagou a da RXSync';
  PERFORM ml.saidas_a_enviar('rxsync', 20);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.saidas_negocio), 'o id ficou mais de 30 dias';

  -- 10. A tabela não aceita a pendente sem o código nem a terminada com ele (trava 93).
  BEGIN
    INSERT INTO ml.saidas_negocio (marca, motivo, ref_externa, estado) VALUES ('rxsync', 'pare', 'CLI-955', 'entregue');
    RAISE EXCEPTION 'aceitou a entregue com o código';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
END
$t$;
ROLLBACK;
