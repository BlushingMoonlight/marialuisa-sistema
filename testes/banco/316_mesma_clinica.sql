-- Dados inventados. Teste do sql/316 (DEC-570, trava 162): "estes contatos são da mesma clínica?", pelo código, pela pessoa, pelo e-mail e
-- pela empresa; a rede com um código por unidade não é a mesma, e quem tem dois negócios fica em dúvida.
BEGIN;
DO $t$
DECLARE mp bigint; mx bigint; n int := 0; x record; ids jsonb := '{}'; a bigint; b bigint; e1 bigint; e2 bigint; e3 bigint; v text;
BEGIN
  mp := ml.missao_permanente('rxsync'); mx := ml.missao_permanente('avx');
  FOR x IN SELECT * FROM (VALUES
      -- nome, marca, código do contato, o começo do e-mail
      ('cod1', 'rxsync', 'CLI-ENSAIO-1', NULL), ('cod1b', 'rxsync', 'CLI-ENSAIO-1', NULL),
      ('mail1', 'rxsync', 'CLI-ENSAIO-2', 'dona'), ('mail2', 'rxsync', NULL, 'Dona'),
      ('solta1', 'rxsync', NULL, NULL), ('solta2', 'rxsync', 'teste-ensaio-9', NULL),
      ('rede1', 'rxsync', 'CLI-ENSAIO-3', NULL), ('rede2', 'rxsync', 'CLI-ENSAIO-4', NULL), ('rede3', 'rxsync', NULL, NULL),
      ('dois1', 'rxsync', 'CLI-ENSAIO-5', 'dois'), ('dois2', 'rxsync', 'CLI-ENSAIO-6', 'dois'), ('dois3', 'rxsync', NULL, 'dois'),
      ('jean1', 'rxsync', 'CLI-ENSAIO-7', NULL), ('jean2', 'rxsync', NULL, NULL),
      ('avx1', 'avx', NULL, 'dona')) t(nome, marca, ref, mail) LOOP
    n := n + 1;
    INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, ref_externa, marca, papel_negocio, email)
    VALUES (CASE x.marca WHEN 'avx' THEN mx ELSE mp END, 'pessoa', 'Inventada ' || x.nome, '55000' || (316000 + n), encode(sha256(('mc316' || x.nome)::bytea), 'hex'), 'site', 'ensaio', 'ensaio',
            'a_contatar', true, x.ref, x.marca, CASE x.marca WHEN 'avx' THEN 3 ELSE 2 END, lower(x.mail) || '@' || 'ensaio.exemplo') RETURNING id INTO a;
    ids := ids || jsonb_build_object(x.nome, a);
  END LOOP;
  -- A empresa da busca, em três unidades; e a que o Jean disse que é a mesma.
  INSERT INTO ml.empresas (nome, site_dominio) VALUES ('Rede Inventada', 'rede.ensaio.exemplo') RETURNING id INTO e1;
  UPDATE ml.pessoas SET empresa_id = e1, empresa_negocio = 'rxsync' WHERE id IN (SELECT pessoa_id FROM ml.contatos WHERE id IN ((ids->>'rede1')::bigint, (ids->>'rede2')::bigint, (ids->>'rede3')::bigint));
  ASSERT (ml.comando_atualizar_crm(jsonb_build_object('acao', 'mesma_empresa', 'negocio', 'rxsync',
    'pessoa_id', (SELECT pessoa_id FROM ml.contatos WHERE id = (ids->>'jean1')::bigint), 'outra_id', (SELECT pessoa_id FROM ml.contatos WHERE id = (ids->>'jean2')::bigint)))->>'ok')::boolean, 'o Jean não juntou as empresas';

  FOR x IN SELECT * FROM (VALUES
      ('cod1', 'cod1b', 'sim'), ('cod1', 'cod1', 'sim'), ('mail1', 'mail2', 'duvida'), ('jean1', 'jean2', 'sim'),
      -- Quem tem dois códigos: os dois, e o contato sem código, em dúvida.
      ('dois1', 'dois2', 'duvida'), ('dois1', 'dois3', 'duvida'), ('dois2', 'dois3', 'duvida'),
      -- A rede: cada unidade com o seu código é outra clínica; a sem código, só com a empresa em comum, dúvida.
      ('rede1', 'rede2', 'nao'), ('rede1', 'rede3', 'duvida'), ('rede2', 'rede3', 'duvida'),
      ('solta1', 'solta2', 'nao'), ('cod1', 'mail1', 'nao'), ('cod1', 'jean1', 'nao'),
      -- A marca: a AVX nunca se mistura.
      ('avx1', 'mail1', 'nao'), ('avx1', 'avx1', 'nao')) t(a, b, certo) LOOP
    a := (ids->>x.a)::bigint; b := (ids->>x.b)::bigint;
    v := ml.mesma_clinica(a, b);
    ASSERT v = x.certo, format('%s e %s: %s, esperado %s', x.a, x.b, v, x.certo);
    ASSERT ml.mesma_clinica(b, a) = v, format('%s e %s: os dois sentidos diferem', x.a, x.b);
    ASSERT COALESCE((SELECT c.certeza FROM ml.contatos_da_clinica(a) c WHERE c.contato_id = b), 'nao') = x.certo, format('a lista de %s sobre %s: %s', x.a, x.b, (SELECT jsonb_agg(to_jsonb(c)) FROM ml.contatos_da_clinica(a) c));
  END LOOP;
  -- O e-mail igual que já valia antes da DEC-661 continua valendo; com um dos dois digitado depois no site, é dúvida.
  UPDATE ml.contatos SET email_certo = true WHERE id = (ids->>'mail1')::bigint;
  ASSERT ml.mesma_clinica((ids->>'mail1')::bigint, (ids->>'mail2')::bigint) = 'duvida', 'o e-mail novo ganhou a certeza pelo e-mail';
  UPDATE ml.contatos SET email_certo = true WHERE id = (ids->>'mail2')::bigint;
  ASSERT ml.mesma_clinica((ids->>'mail1')::bigint, (ids->>'mail2')::bigint) = 'sim', 'a certeza de antes se perdeu';
  -- Duas palavras do Jean, em horas diferentes, cada uma sobre outra pessoa: as duas que ele não disse juntas seguem na dúvida.
  INSERT INTO ml.empresas (nome) VALUES ('Inventada das duas palavras') RETURNING id INTO e2;
  UPDATE ml.pessoas SET empresa_id = e2, empresa_negocio = 'rxsync' WHERE id IN (SELECT pessoa_id FROM ml.contatos WHERE id IN ((ids->>'solta1')::bigint, (ids->>'solta2')::bigint, (ids->>'jean2')::bigint));
  INSERT INTO ml.atividades (pessoa_id, quem, tipo, texto, quando)
  SELECT k.pessoa_id, 'jean', 'jean_contou', 'O Jean contou: é a mesma empresa de outra pessoa do CRM', now() - y.h
  FROM (VALUES ('solta1', interval '3 days'), ('jean2', interval '3 days'), ('solta2', interval '1 day')) y(nome, h) JOIN ml.contatos k ON k.id = (ids->>y.nome)::bigint;
  ASSERT ml.mesma_clinica((ids->>'solta1')::bigint, (ids->>'solta2')::bigint) = 'duvida', 'duas palavras diferentes do Jean viraram uma certeza';
  ASSERT ml.mesma_clinica((ids->>'solta1')::bigint, (ids->>'jean2')::bigint) = 'sim', 'a mesma palavra do Jean não juntou as duas';
  -- Outro contato da mesma pessoa (outra missão, o mesmo número) é a mesma clínica; o esquecido sai.
  a := (ids->>'cod1')::bigint;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  SELECT missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, false, marca, papel_negocio FROM ml.contatos WHERE id = a RETURNING id INTO b;
  ASSERT ml.mesma_clinica(a, b) = 'sim' AND (SELECT count(*) FROM ml.contatos_da_clinica(b)) = 3, 'o mesmo número noutra missão';
  UPDATE ml.contatos SET esquecido_em = now() WHERE id = b;
  ASSERT ml.mesma_clinica(a, b) = 'nao', 'o esquecido apareceu';
  ASSERT ml.mesma_clinica(NULL, a) = 'nao' AND ml.mesma_clinica(-1, -1) = 'nao', 'o contato que não existe';
END
$t$;
ROLLBACK;
