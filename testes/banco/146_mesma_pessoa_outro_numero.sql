-- Teste: a mesma pessoa com outro número (sql/146, DEC-356). Dados inventados.
-- A cliente que refaz o cadastro do site com outro número entra no contato que já existe só pelo e-mail com o mesmo
-- nome (decisão do Jean, 10/12), e a pessoa do CRM segue o número novo, sem contato novo: o número do contato passa a
-- ser o novo e o histórico fica. O e-mail com outro nome, o nome de uma palavra só (também com o mesmo e-mail), o nome
-- com a empresa sem o e-mail, outra marca, quem saiu e a lista do Jean não juntam.
BEGIN;
DO $t$
DECLARE
  r jsonb; k bigint; kd1 bigint; kd2 bigint; perm bigint;
  chave_rx text := encode(sha256(convert_to('chave-inventada-do-rxsync-145', 'UTF8')), 'hex');
  tel text[] := ARRAY['5548977145001', '5548977145002', '5548977145003', '5548977145004', '5548977145005', '5548977145006', '5548977145007', '5548977145008'];
  h text[] := ARRAY(SELECT encode(sha256(convert_to('mesma145' || i, 'UTF8')), 'hex') FROM generate_series(1, 8) i);
  agora text := to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  base jsonb;
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES ('rxsync', chave_rx, '{eventos}', 'rxsync eventos');
  UPDATE ml.estado_geral SET numero_no_ar = true, parado = false WHERE id;
  UPDATE ml.touch_points SET ligado = true WHERE marca = 'rxsync' AND nome <> 'rxsync.textos_fixos';
  base := jsonb_build_object('versao', 1, 'tipo', 'ficha.iniciada', 'ocorrido_em', agora,
            'origem', jsonb_build_object('canal', 'ficha', 'pagina', '/cadastro'));

  -- 1. O primeiro cadastro: contato novo, com o e-mail e a empresa.
  r := ml.api_receber_evento(chave_rx, base || jsonb_build_object('evento_id', '6a7e1c2a-9d1f-4c55-8c1e-000000145001',
         'pessoa', jsonb_build_object('nome', 'Cliente Inventada Sá', 'telefone', tel[1], 'email', 'Cliente.Inventada@exemplo.com.br'),
         'empresa', jsonb_build_object('nome', 'Clínica Exemplo Ltda.')), 400, h[1]);
  ASSERT (r->>'codigo')::int = 202, 'o primeiro: ' || r::text;
  PERFORM ml.api_trabalhar_eventos();
  SELECT id, missao_id INTO k, perm FROM ml.contatos WHERE numero_hmac = h[1];
  ASSERT k IS NOT NULL, 'o primeiro cadastro não criou o contato';
  ASSERT (SELECT email = 'cliente.inventada@exemplo.com.br' AND empresa_site = 'clinica exemplo ltda' FROM ml.contatos WHERE id = k),
    'o e-mail e a empresa do RXSync não ficaram: ' || (SELECT concat_ws(' / ', email, empresa_site) FROM ml.contatos WHERE id = k);
  -- A conversa de antes (mais de 7 dias, para a vez nova poder abrir).
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, enviada_em, criada_em)
  VALUES (k, h[1], 'saida', 'Uma mensagem inventada de antes.', 'enviada', now() - interval '10 days', now() - interval '10 days'),
         (k, h[1], 'entrada', 'Uma resposta inventada de antes.', 'recebida', NULL, now() - interval '10 days');

  -- 2a. O mesmo e-mail com outro nome (o e-mail da recepção, de outra pessoa): não junta.
  ASSERT ml.mesma_pessoa_outro_numero('rxsync', jsonb_build_object('pessoa', jsonb_build_object('nome', 'Outra Recepcionista',
           'email', 'cliente.inventada@exemplo.com.br')), h[2]) IS NULL, 'o e-mail sozinho juntou outra pessoa';
  -- 2b. O mesmo e-mail com um nome de uma palavra só: não junta (DEC-356).
  UPDATE ml.contatos SET nome = 'Cliente' WHERE id = k;
  ASSERT ml.mesma_pessoa_outro_numero('rxsync', jsonb_build_object('pessoa', jsonb_build_object('nome', 'Cliente',
           'email', 'cliente.inventada@exemplo.com.br')), h[2]) IS NULL, 'o nome de uma palavra juntou pelo e-mail';
  UPDATE ml.contatos SET nome = 'Cliente Inventada Sá' WHERE id = k;
  -- 2. O mesmo e-mail e o mesmo nome com outro número: o mesmo contato, com o número novo e o histórico.
  r := ml.api_receber_evento(chave_rx, base || jsonb_build_object('evento_id', '6a7e1c2a-9d1f-4c55-8c1e-000000145002',
         'pessoa', jsonb_build_object('nome', 'Cliente Inventada Sá', 'telefone', tel[2], 'email', 'cliente.inventada@exemplo.com.br')), 400, h[2]);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE numero_hmac = h[1]), 'o número antigo ficou num contato';
  ASSERT (SELECT count(*) FROM ml.contatos WHERE numero_hmac = h[2]) = 1, 'o número novo abriu contato novo';
  ASSERT (SELECT id FROM ml.contatos WHERE numero_hmac = h[2]) = k, 'o número novo não entrou no contato de antes';
  ASSERT (SELECT numero FROM ml.contatos WHERE id = k) = ml.normalizar_numero(tel[2]), 'o número do contato não mudou';
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE contato_id = k) = 2, 'o histórico se perdeu';
  ASSERT (SELECT count(*) FROM ml.origens_do_contato WHERE contato_id = k) = 2, 'a origem nova não entrou no contato';
  ASSERT (SELECT count(*) FROM ml.contatos WHERE missao_id = perm) = 1, 'abriu outra conversa na missão permanente';
  -- A pessoa do CRM seguiu o número novo: o "esquecer" e o "pare", que acham pelo número, a levam junto.
  ASSERT (SELECT p.numero_hmac FROM ml.pessoas p JOIN ml.contatos x ON x.pessoa_id = p.id WHERE x.id = k) = h[2], 'a pessoa do CRM ficou com o número antigo';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.pessoas WHERE numero_hmac = h[1]), 'ficou uma pessoa do CRM com o número antigo';

  -- 3. Sem e-mail, o mesmo nome e a mesma empresa: não junta (decisão do Jean, 10/12: só o e-mail com o nome), contato novo.
  r := ml.api_receber_evento(chave_rx, base || jsonb_build_object('evento_id', '6a7e1c2a-9d1f-4c55-8c1e-000000145003',
         'pessoa', jsonb_build_object('nome', 'cliente inventada sa', 'telefone', tel[3]),
         'empresa', jsonb_build_object('nome', 'CLINICA EXEMPLO LTDA')), 400, h[3]);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT id FROM ml.contatos WHERE numero_hmac = h[3]) <> k, 'o nome com a empresa juntou';
  ASSERT (SELECT numero_hmac FROM ml.contatos WHERE id = k) = h[2], 'o nome com a empresa tirou o número do contato';

  -- 4. O nome de uma palavra só, com a mesma empresa: não basta, contato novo.
  r := ml.api_receber_evento(chave_rx, base || jsonb_build_object('evento_id', '6a7e1c2a-9d1f-4c55-8c1e-000000145004',
         'pessoa', jsonb_build_object('nome', 'Cliente', 'telefone', tel[4]),
         'empresa', jsonb_build_object('nome', 'Clínica Exemplo Ltda.')), 400, h[4]);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT id FROM ml.contatos WHERE numero_hmac = h[4]) <> k, 'o nome de uma palavra juntou';
  ASSERT (SELECT numero_hmac FROM ml.contatos WHERE id = k) = h[2], 'o nome de uma palavra tirou o número do contato';

  -- 5. Duas pessoas diferentes com o mesmo nome e a mesma empresa: não junta, contato novo.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio, empresa_site)
  VALUES (perm, 'pessoa', 'Pessoa Dupla Inventada', tel[5], h[5], 'site', 'Inventado', 'Inventada', 'respondeu', true, 'rxsync', 2, 'empresa dupla')
  RETURNING id INTO kd1;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio, empresa_site)
  VALUES (perm, 'pessoa', 'Pessoa Dupla Inventada', tel[6], h[6], 'site', 'Inventado', 'Inventada', 'respondeu', true, 'rxsync', 2, 'empresa dupla')
  RETURNING id INTO kd2;
  ASSERT ml.mesma_pessoa_outro_numero('rxsync', jsonb_build_object('pessoa', jsonb_build_object('nome', 'Pessoa Dupla Inventada'),
           'empresa', jsonb_build_object('nome', 'Empresa Dupla')), h[7]) IS NULL, 'juntou com uma de duas pessoas';
  -- Com uma só, sem o e-mail, também não junta (decisão do Jean, 10/12).
  UPDATE ml.contatos SET empresa_site = 'outra empresa' WHERE id = kd2;
  ASSERT ml.mesma_pessoa_outro_numero('rxsync', jsonb_build_object('pessoa', jsonb_build_object('nome', 'Pessoa Dupla Inventada'),
           'empresa', jsonb_build_object('nome', 'Empresa Dupla')), h[7]) IS NULL, 'o nome com a empresa juntou sem o e-mail';
  -- Outra marca não junta.
  ASSERT ml.mesma_pessoa_outro_numero('avx', jsonb_build_object('pessoa', jsonb_build_object('nome', 'Pessoa Dupla Inventada'),
           'empresa', jsonb_build_object('nome', 'Empresa Dupla')), h[7]) IS NULL, 'juntou em outra marca';

  -- 6. Quem saiu, pelo mesmo e-mail: nunca junta (trava 1).
  UPDATE ml.contatos SET estado = 'saiu', email = 'saiu.inventada@exemplo.com.br' WHERE id = kd1;
  ASSERT ml.mesma_pessoa_outro_numero('rxsync', jsonb_build_object('pessoa', jsonb_build_object('nome', 'Pessoa Dupla Inventada', 'email', 'saiu.inventada@exemplo.com.br')), h[8]) IS NULL,
    'juntou com quem saiu';
  -- O número antigo na lista do Jean também não.
  UPDATE ml.contatos SET email = 'lista.inventada@exemplo.com.br' WHERE id = kd2;
  INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (h[6], '5006');
  ASSERT ml.mesma_pessoa_outro_numero('rxsync', jsonb_build_object('pessoa', jsonb_build_object('nome', 'Pessoa Dupla Inventada', 'email', 'lista.inventada@exemplo.com.br')), h[8]) IS NULL,
    'juntou com a lista do Jean';

  -- 7. O esquecer leva a empresa junto com o e-mail.
  UPDATE ml.contatos SET esquecido_em = now() WHERE id = kd2;
  ASSERT (SELECT email IS NULL AND empresa_site IS NULL FROM ml.contatos WHERE id = kd2), 'o esquecer deixou o e-mail ou a empresa';
END
$t$;
ROLLBACK;
