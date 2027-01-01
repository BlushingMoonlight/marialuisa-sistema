-- Teste: outro número é outro contato, também com o mesmo e-mail e o mesmo nome; quem junta é o Jean (sql/146, sql/401, DEC-661). Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; k bigint; kd1 bigint; perm bigint;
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

  -- 2. O mesmo e-mail e o mesmo nome com outro número (DEC-661): o contato de antes não muda, e o número novo é outro contato. A que estava na fila sai
  -- para o número de antes.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES (k, h[1], 'saida', 'Uma inventada na fila.', 'na_fila');
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.mesma_pessoa';
  r := ml.api_receber_evento(chave_rx, base || jsonb_build_object('evento_id', '6a7e1c2a-9d1f-4c55-8c1e-000000145002',
         'pessoa', jsonb_build_object('nome', 'Cliente Inventada Sá', 'telefone', tel[2], 'email', 'cliente.inventada@exemplo.com.br')), 400, h[2]);
  r := ml.api_trabalhar_eventos();
  ASSERT (SELECT numero_hmac = h[1] AND numero = ml.normalizar_numero(tel[1]) FROM ml.contatos WHERE id = k), 'o número do contato mudou sem o Jean';
  SELECT id INTO kd1 FROM ml.contatos WHERE numero_hmac = h[2];
  ASSERT kd1 IS NOT NULL AND kd1 <> k, 'o número novo não virou outro contato';
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE contato_id = k) = 3 AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = kd1), 'a conversa de antes passou ao número novo';
  ASSERT (SELECT p.numero_hmac FROM ml.pessoas p JOIN ml.contatos x ON x.pessoa_id = p.id WHERE x.id = k) = h[1], 'a pessoa do CRM mudou de número';
  ASSERT NOT ml.contexto_da_resposta(NULL, kd1)::text LIKE '%Uma resposta inventada de antes%', 'a IA leu a conversa de antes no número novo';
  -- O Jean recebe a sugestão, com os finais; só o "é a mesma" junta.
  ASSERT (SELECT count(*) FROM ml.mesma_pessoa_sugestoes WHERE numero_novo_hmac = h[2] AND estado = 'aberta') = 1
      OR (ml.mesma_pessoa_do_site()->'avisos'->0->>'evento') = 'mesma_pessoa', 'o Jean não recebeu a sugestão';
  ASSERT to_regprocedure('ml.mesma_pessoa_outro_numero(text, jsonb, text)') IS NULL, 'a junção automática continua no banco';

  -- 3. O esquecer leva a empresa junto com o e-mail.
  UPDATE ml.contatos SET esquecido_em = now() WHERE id = k;
  ASSERT (SELECT email IS NULL AND empresa_site IS NULL FROM ml.contatos WHERE id = k), 'o esquecer deixou o e-mail ou a empresa';
END
$t$;
ROLLBACK;
