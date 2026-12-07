-- Teste: o aviso de lead, de "precisa de você" e de "quer fechar" com de quem é (sql/115; DEC-316, trava 98). O 21
-- (ml.aviso_de_negocio) e o 72 (ml.com_quem_do_aviso em volta da ml.decidir_supervisao) mandam ao 30 a marca, o nome
-- (o primeiro nome da pessoa ou a empresa), o final do número e a última frase da pessoa, limpa; com o touch point dos
-- avisos de negócio ligado ou não; a marca vazia do contato cai na da missão; outro aviso e o que já tem detalhe passam
-- como vieram. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; d jsonb; m bigint; mj bigint; k bigint; ke bigint; kj bigint; msg bigint; msg2 bigint; msg3 bigint; ev text;
  entra CONSTANT text := 'INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES ($1, $2, ''entrada'', $3, ''recebida'') RETURNING id';
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'RXSync', true) RETURNING id INTO m;
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('orcamento', 'em_andamento', 'teste', 'teste', 'Jean', true) RETURNING id INTO mj;
  -- A pessoa da RXSync com a marca no contato; a empresa sem marca no contato (vale a da missão); o orçamento do Jean.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca)
  VALUES (m, 'pessoa', 'Ana Inventada da Silva', '5548988' || '776655', repeat('a', 64), 'pesquisa', 'teste', 'teste', 'respondeu', 'rxsync') RETURNING id INTO k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (m, 'empresa', 'Clínica Inventada Ltda', '5548988' || '771234', repeat('b', 64), 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO ke;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (mj, 'empresa', 'Madeireira Inventada', '5548988' || '779876', repeat('c', 64), 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO kj;
  EXECUTE entra INTO msg USING k, repeat('a', 64), 'quero contratar, me manda o link? meu e-mail é ana@exemplo.com';
  EXECUTE entra INTO msg2 USING ke, repeat('b', 64), 'podemos fechar hoje';
  EXECUTE entra INTO msg3 USING kj, repeat('c', 64), 'quero falar com o responsável';

  -- 1. O 21, com o touch point dos avisos de negócio desligado: os três avisos levam de quem é.
  ASSERT NOT ml.touch_point_ligado('geral.avisos_de_negocio'), 'o touch point começa desligado';
  FOREACH ev IN ARRAY ARRAY['lead', 'quer_fechar', 'precisa_do_jean'] LOOP
    r := ml.aviso_de_negocio(jsonb_build_object('ok', true, 'aviso', ev), k, msg);
    ASSERT r->>'aviso' = ev AND (r->>'ok')::boolean, ev || ', o aviso fica: ' || r::text;
    d := (r->>'detalhe')::jsonb;
    ASSERT d->>'nome' = 'Ana', ev || ' sem o nome: ' || r::text;
    ASSERT d->>'marca' = 'RXSync', ev || ' sem a marca: ' || r::text;
    ASSERT d->>'final' = '6655', ev || ' sem o final: ' || r::text;
    ASSERT strpos(d->>'frase', 'quero contratar') > 0, ev || ' sem a frase: ' || r::text;
    ASSERT strpos(d->>'frase', '@') = 0 AND strpos(r::text, '776655') = 0, ev || ' com o e-mail ou o número inteiro: ' || r::text;
  END LOOP;

  -- 2. A empresa: o nome da empresa inteiro, e a marca vazia no contato cai na da missão.
  d := (ml.aviso_de_negocio('{"ok": true, "aviso": "quer_fechar"}', ke, msg2)->>'detalhe')::jsonb;
  ASSERT d->>'nome' = 'Clínica Inventada Ltda' AND d->>'marca' = 'RXSync' AND d->>'final' = '1234'
     AND d->>'frase' = 'podemos fechar hoje', 'a empresa, com a marca da missão: ' || d::text;
  -- O orçamento do Jean: sem marca de negócio, a marca vazia (o 30 começa pelo nome); o resto vai.
  d := (ml.aviso_de_negocio('{"ok": true, "aviso": "precisa_do_jean"}', kj, msg3)->>'detalhe')::jsonb;
  ASSERT d->>'marca' = '' AND d->>'nome' = 'Madeireira Inventada' AND d->>'final' = '9876'
     AND d->>'frase' = 'quero falar com o responsável', 'o orçamento do Jean: ' || d::text;
  -- Sem a mensagem (o lembrete), a última frase da pessoa.
  ASSERT (ml.aviso_de_negocio('{"ok": true, "aviso": "lead"}', k, NULL)->>'detalhe')::jsonb->>'frase' LIKE 'quero contratar%', 'sem a mensagem, a última frase';

  -- 3. O que passa como veio: outro aviso, nenhum aviso, o que já tem detalhe e o contato que não existe.
  ASSERT ml.aviso_de_negocio('{"ok": true, "aviso": "teto_de_respostas"}', k, msg) = '{"ok": true, "aviso": "teto_de_respostas"}'::jsonb, 'outro aviso';
  ASSERT ml.aviso_de_negocio('{"ok": true}', k, msg) = '{"ok": true}'::jsonb, 'sem aviso';
  ASSERT ml.com_quem_do_aviso('{"evento": "lead", "detalhe": "x"}', k, msg)->>'detalhe' = 'x', 'o detalhe que já veio';
  ASSERT ml.com_quem_do_aviso('{"evento": "lead"}', -1, NULL) = '{"evento": "lead"}'::jsonb, 'o contato que não existe';
  ASSERT ml.com_quem_do_aviso(NULL, k, msg) IS NULL, 'nada';

  -- 4. Com o touch point ligado: o "precisa do Jean" de negócio vira a pergunta ao Jean (DEC-259), com quem é; o lead
  --    e o quer fechar seguem com quem é; no orçamento do Jean, o "precisa do Jean" fica e leva quem é.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';
  r := ml.aviso_de_negocio('{"ok": true, "aviso": "precisa_do_jean"}', k, msg);
  ASSERT r->>'aviso' = 'pergunta_ao_jean' AND (r->>'detalhe')::jsonb->>'nome' = 'Ana', 'a pergunta ao Jean: ' || r::text;
  r := ml.aviso_de_negocio('{"ok": true, "aviso": "lead"}', k, msg);
  ASSERT r->>'aviso' = 'lead' AND (r->>'detalhe')::jsonb->>'nome' = 'Ana' AND (r->>'detalhe')::jsonb->>'final' = '6655', 'o lead ligado: ' || r::text;
  r := ml.aviso_de_negocio('{"ok": true, "aviso": "precisa_do_jean"}', kj, msg3);
  ASSERT r->>'aviso' = 'precisa_do_jean' AND (r->>'detalhe')::jsonb->>'nome' = 'Madeireira Inventada', 'o orçamento do Jean ligado: ' || r::text;
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'geral.avisos_de_negocio';

  -- 5. O 72: o lead que a Supervisora deixa seguir (RXSync, conhecimento ligado) vai ao 30 com quem é.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.conhecimento';
  r := ml.com_quem_do_aviso(ml.decidir_supervisao(k, msg, '{"saida": "resolver", "tipo": "interessado_quente", "orientacao": "x"}'::jsonb,
                                                 ARRAY['interessado_quente']), k, msg);
  ASSERT r->>'evento' = 'lead' AND (r->>'avisar')::boolean, 'o lead do 72: ' || r::text;
  d := (r->>'detalhe')::jsonb;
  ASSERT d->>'nome' = 'Ana' AND d->>'marca' = 'RXSync' AND d->>'final' = '6655' AND strpos(d->>'frase', 'quero contratar') > 0, 'o lead do 72 com quem é: ' || r::text;
  -- O mesmo lead de novo não avisa (o estado não mudou), e o evento vazio passa como veio.
  r := ml.com_quem_do_aviso(ml.decidir_supervisao(k, msg, '{"saida": "resolver", "tipo": "interessado_quente", "orientacao": "x"}'::jsonb,
                                                 ARRAY['interessado_quente']), k, msg);
  ASSERT r->>'evento' = '' AND r->'detalhe' IS NULL, 'sem aviso, sem detalhe: ' || r::text;
END
$t$;
ROLLBACK;
