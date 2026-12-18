-- Teste: as visões da consulta livre (sql/187; DEC-404, DEC-408; travas 120 e 122). Dados inventados. As visões trazem
-- os números e o nome, nunca o texto, o número inteiro (só o DDD), o HMAC nem o e-mail; o contato esquecido, o apagado
-- e o do número esquecido não aparecem; o ml_consulta só lê as visões; o geral.consulta_livre nasce desligado.
BEGIN;
DO $t$
DECLARE
  k1 bigint; k2 bigint; k3 bigint; k4 bigint; mr bigint; n integer; r record;
  h1 text := encode(sha256('consulta187a'::bytea), 'hex'); h2 text := encode(sha256('consulta187b'::bytea), 'hex');
  h3 text := encode(sha256('consulta187c'::bytea), 'hex'); h4 text := encode(sha256('consulta187d'::bytea), 'hex');
  tel1 text := '5547934' || '187' || '001'; tel2 text := '5547934' || '187' || '002';
  tel3 text := '5547934' || '187' || '003'; tel4 text := '5547934' || '187' || '004';
BEGIN
  mr := ml.missao_permanente('rxsync');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (mr, 'pessoa', 'Dona Inventada', tel1, h1, 'site', 'inventado', 'consentimento (teste)', 'contatado', true, 'rxsync', 2)
  RETURNING id INTO k1;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio, esquecido_em)
  VALUES (mr, 'pessoa', 'Seu Esquecido', tel2, h2, 'site', 'inventado', 'consentimento (teste)', 'contatado', true, 'rxsync', 2, now())
  RETURNING id INTO k2;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio, apagado_em)
  VALUES (mr, 'pessoa', 'Seu Apagado', tel3, h3, 'site', 'inventado', 'consentimento (teste)', 'contatado', true, 'rxsync', 2, now())
  RETURNING id INTO k3;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (mr, 'pessoa', 'Dona Do Numero Esquecido', tel4, h4, 'site', 'inventado', 'consentimento (teste)', 'saiu', true, 'rxsync', 2)
  RETURNING id INTO k4;
  INSERT INTO ml.esquecidos (numero_hmac, marca) VALUES (h4, 'rxsync');

  -- A primeira dela, e uma resposta depois: respondeu.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em, enviada_em)
  VALUES (k1, h1, 'saida', 'Oi, tudo bem?', 'enviada', now() - interval '2 hours', now() - interval '2 hours');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k1, h1, 'entrada', 'texto secreto do contato', 'recebida', now() - interval '1 hour');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k2, h2, 'entrada', 'oi', 'recebida', now() - interval '1 hour');

  -- 1. O contato vivo aparece, com o nome, o DDD e o "respondeu"; o esquecido, o apagado e o do número esquecido, não.
  SELECT * INTO r FROM consulta.contatos WHERE id = k1;
  ASSERT r.nome = 'Dona Inventada' AND r.ddd = '47' AND r.respondeu AND NOT r.saiu AND NOT r.so_robo, 'o contato vivo: ' || row_to_json(r)::text;
  ASSERT r.ultima_resposta_em IS NOT NULL AND r.criado_em IS NOT NULL, 'as datas do contato';
  ASSERT NOT EXISTS (SELECT 1 FROM consulta.contatos WHERE id IN (k2, k3, k4)), 'o esquecido, o apagado ou o do número esquecido aparece';
  ASSERT (SELECT count(*) FROM consulta.mensagens WHERE contato = k1) = 2, 'as mensagens do contato vivo';
  ASSERT NOT EXISTS (SELECT 1 FROM consulta.mensagens WHERE contato IN (k2, k3, k4)), 'mensagem do esquecido aparece';

  -- 2. Nenhuma visão traz texto, número inteiro, HMAC, e-mail ou CNPJ (trava 122): nem a coluna, nem o valor.
  SELECT count(*) INTO n FROM information_schema.columns
  WHERE table_schema = 'consulta' AND column_name IN ('texto', 'numero', 'numero_hmac', 'lid_hmac', 'email', 'cnpj', 'ref_externa', 'proximo_passo', 'place_id');
  ASSERT n = 0, n || ' coluna(s) proibida(s) nas visões';
  ASSERT NOT EXISTS (SELECT 1 FROM consulta.contatos c WHERE row_to_json(c)::text LIKE '%' || tel1 || '%' OR row_to_json(c)::text LIKE '%' || h1 || '%'), 'o número ou o HMAC aparece';
  ASSERT NOT EXISTS (SELECT 1 FROM consulta.mensagens m WHERE row_to_json(m)::text LIKE '%secreto%'), 'o texto da conversa aparece';

  -- 3. Só visões no esquema consulta, todas com security_barrier.
  SELECT count(*) INTO n FROM pg_class c JOIN pg_namespace s ON s.oid = c.relnamespace WHERE s.nspname = 'consulta' AND c.relkind <> 'v';
  ASSERT n = 0, n || ' objeto(s) que não são visão no consulta';
  SELECT count(*) INTO n FROM pg_class c JOIN pg_namespace s ON s.oid = c.relnamespace
  WHERE s.nspname = 'consulta' AND c.relkind = 'v' AND NOT COALESCE(c.reloptions @> ARRAY['security_barrier=true'], false);
  ASSERT n = 0, n || ' visão(ões) sem security_barrier';
  ASSERT (SELECT count(*) FROM pg_views WHERE schemaname = 'consulta') = 12, 'as 12 visões da seção 3.2 (a 12ª, consulta.como_chegou, do sql/233)';

  -- 4. O ml_consulta: SELECT em toda visão do consulta, e nada no ml nem no public (trava 120).
  SELECT count(*) INTO n FROM pg_class c JOIN pg_namespace s ON s.oid = c.relnamespace
  WHERE s.nspname = 'consulta' AND c.relkind = 'v' AND NOT has_table_privilege('ml_consulta', c.oid, 'SELECT');
  ASSERT n = 0, n || ' visão(ões) sem o SELECT do ml_consulta';
  SELECT count(*) INTO n FROM pg_class c JOIN pg_namespace s ON s.oid = c.relnamespace
  WHERE s.nspname = 'consulta' AND c.relkind = 'v' AND has_table_privilege('ml_consulta', c.oid, 'INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER');
  ASSERT n = 0, n || ' visão(ões) que o ml_consulta grava';
  ASSERT NOT has_table_privilege('ml_n8n', 'consulta.contatos', 'SELECT') OR NOT has_table_privilege('public', 'consulta.contatos', 'SELECT'), 'o PUBLIC lê a visão';
  ASSERT NOT has_schema_privilege('ml_consulta', 'ml', 'USAGE'), 'o ml_consulta usa o esquema ml';
  ASSERT NOT has_schema_privilege('ml_consulta', 'public', 'CREATE'), 'o ml_consulta cria no public';
  ASSERT NOT has_schema_privilege('ml_consulta', 'consulta', 'CREATE'), 'o ml_consulta cria no consulta';
  ASSERT NOT has_database_privilege('ml_consulta', current_database(), 'TEMP'), 'o ml_consulta cria tabela temporária';
  ASSERT NOT has_database_privilege('ml_consulta', current_database(), 'CREATE'), 'o ml_consulta cria esquema';

  -- 5. O touch point nasce desligado (trava 87); a ferramenta saiu com o 56, e o sql/189 o marca construído, ainda
  -- desligado: só o Jean liga (docs/fluxo/conversa.md, seção 3.7).
  ASSERT (SELECT NOT ligado AND construido FROM ml.touch_points WHERE nome = 'geral.consulta_livre'), 'o geral.consulta_livre não está desligado e construído';
END
$t$;
ROLLBACK;
