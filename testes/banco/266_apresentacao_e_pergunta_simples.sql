-- Dados inventados. Teste do sql/266: a apresentação sem "assistente virtual" e a pergunta simples com a resposta do manual
-- (DEC-517, trava 152).
BEGIN;
DO $t$
DECLARE r jsonb; d jsonb; m bigint; ma bigint; k bigint; ka bigint; k3 bigint; msg bigint; t text; x record; h text := repeat('a', 64);
  entra CONSTANT text := 'INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado) VALUES ($1, $2, ''entrada'', $3, ''recebida'') RETURNING id';
BEGIN
  -- 1. A apresentação errada, consertada sem a IA.
  FOR x IN SELECT * FROM (VALUES
    ('rxsync', 'Oi Fulana, bom dia! Aqui é a Maria, da RXSync, a assistente virtual que atende o WhatsApp da clínica, marca consulta e passa pra equipe',
               'Oi Fulana, bom dia! Aqui é a Maria, da RXSync. A RXSync é a assistente virtual que atende o WhatsApp da clínica, marca consulta e passa pra equipe'),
    ('rxsync', 'Oi, aqui é a Maria, assistente virtual da RXSync. Tudo bem?', 'Oi, aqui é a Maria, da RXSync. Tudo bem?'),
    ('rxsync', 'Aqui é a Maria, a IA da RXSync', 'Aqui é a Maria, da RXSync'),
    ('rxsync', 'Aqui é a assistente virtual da RXSync, posso ajudar?', 'Aqui é a Maria, da RXSync, posso ajudar?'),
    ('avx', 'Sou a Maria, uma assistente virtual. Tudo bem?', 'Sou a Maria, da AVX. Tudo bem?')) v(marca, antes, depois) LOOP
    ASSERT ml.se_apresenta_como_ia(x.antes), 'não viu: ' || x.antes;
    ASSERT ml.consertar_apresentacao(x.antes, x.marca) = x.depois, 'consertou errado: ' || ml.consertar_apresentacao(x.antes, x.marca);
  END LOOP;
  -- O que não dá para consertar volta como veio (a AVX não é uma assistente; o robô).
  FOREACH t IN ARRAY ARRAY['Aqui é a Maria, da AVX, a assistente virtual que cuida dos projetos', 'Aqui é a Maria, o robô da AVX'] LOOP
    ASSERT ml.se_apresenta_como_ia(t) AND ml.consertar_apresentacao(t, 'avx') = t, 'não devia consertar: ' || t;
  END LOOP;
  -- O produto e as frases comuns passam.
  FOREACH t IN ARRAY ARRAY['Aqui é a Maria, da RXSync. A gente tem uma assistente virtual que responde o WhatsApp',
      'Aqui é a Maria, da RXSync, a gente tem uma assistente virtual que responde o WhatsApp', 'falta colocar a assistente pra funcionar',
      'A RXSync é uma assistente virtual que atende o WhatsApp da clínica', 'Aqui é a Maria, eu ia te perguntar uma coisa',
      'Oi Maria, a assistente virtual já tá pronta pra testar'] LOOP
    ASSERT NOT ml.se_apresenta_como_ia(t) AND ml.consertar_apresentacao(t, 'rxsync') = t, 'mexeu no que é certo: ' || t;
  END LOOP;

  -- O cenário: a prospecção da RXSync e a da AVX.
  PERFORM ml.marcar_numero(true);
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.avisos_de_negocio';
  INSERT INTO ml.missoes (papel, negocio, marca, estado, objetivo, publico, em_nome_de, aprovar_antes) VALUES ('prospeccao', 'rxsync', 'rxsync', 'em_andamento', 'teste', 'teste', 'a RXSync', true) RETURNING id INTO m;
  INSERT INTO ml.missoes (papel, negocio, marca, estado, objetivo, publico, em_nome_de, aprovar_antes) VALUES ('prospeccao', 'avx', 'avx', 'em_andamento', 'teste', 'teste', 'a AVX', true) RETURNING id INTO ma;
  UPDATE ml.missoes SET janela = NULL WHERE id IN (m, ma);
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
  VALUES (m, 'empresa', 'Clínica Inventada', '5511934562' || '661', h, 'pesquisa', 'teste', 'teste', 'respondeu', 'rxsync', 4) RETURNING id INTO k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, marca, papel_negocio)
  VALUES (ma, 'empresa', 'Estúdio Inventado', '5511934562' || '662', repeat('b', 64), 'indicacao_jean', 'teste', 'teste', 'respondeu', 'avx', 4) RETURNING id INTO ka;

  -- 2. O 24: conserta, pede outra quando não dá e não mexe quando a pessoa perguntou a sério.
  EXECUTE entra INTO msg USING k, h, 'Referente ao que seria?';
  r := ml.revisar_resposta('Aqui é a Maria, da RXSync, a assistente virtual que atende o WhatsApp da clínica', k, '{}', false);
  ASSERT (r->>'ok')::boolean AND r->>'texto' = 'Aqui é a Maria, da RXSync. A RXSync é a assistente virtual que atende o WhatsApp da clínica', 'o conserto no 24: ' || r::text;
  r := ml.revisar_resposta('Aqui é a Maria, o robô da RXSync', k, '{}', true);
  ASSERT NOT (r->>'ok')::boolean AND r->'duras' ? 'se_apresenta_ia' AND NOT (r->>'juiz')::boolean, 'devia pedir outra: ' || r::text;
  r := ml.revisar_resposta('A gente tem uma assistente virtual que atende o WhatsApp da clínica', k, '{}', false);
  ASSERT (r->>'ok')::boolean, 'o produto passa: ' || r::text;
  EXECUTE entra INTO msg USING k, h, 'você é um robô?';
  r := ml.revisar_resposta('Sou a Maria, uma assistente virtual da RXSync', k, '{}', false);
  ASSERT (r->>'ok')::boolean AND r->>'texto' = 'Sou a Maria, uma assistente virtual da RXSync', 'a pergunta séria (DEC-033): ' || r::text;
  DELETE FROM ml.mensagens WHERE id = msg;

  -- 3. O comando 10: conserta e diz; o que não dá é recusado; o resto passa sem ajuste.
  r := ml.criar_missao_pelo_comando(jsonb_build_object('origem', m::text, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)),
         'Oi, aqui é a Maria, assistente virtual da RXSync. Conseguiu ver?');
  ASSERT (r->>'ok')::boolean AND r->'ajustes'->0->>'motivo' = 'apresentacao_ajustada' AND r->>'mensagem_que_sai' = 'Oi, aqui é a Maria, da RXSync. Conseguiu ver?', 'o ajuste do comando: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' AND texto LIKE '%Maria, da RXSync%')
     AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' AND texto ~* 'assistente virtual'), 'o que foi para a fila';
  ASSERT (SELECT c.feito AND c.recusas @> '[{"motivo": "apresentacao_ajustada"}]' FROM ml.comandos c ORDER BY c.id DESC LIMIT 1), 'o comando feito diz o ajuste';
  r := ml.criar_missao_pelo_comando(jsonb_build_object('origem', m::text, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Aqui é a Maria, o robô da RXSync');
  ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = 'apresenta_como_ia', 'a recusa: ' || r::text;
  r := ml.criar_missao_pelo_comando(jsonb_build_object('origem', m::text, 'tipo_lote', 'recado'), jsonb_build_array(jsonb_build_object('contato_id', k)), 'Oi, falta colocar a assistente pra funcionar, vamos?');
  ASSERT (r->>'ok')::boolean AND NOT r ? 'ajustes', 'o produto no comando: ' || r::text;
  DELETE FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida';

  -- 4. As perguntas simples, só com a mensagem inteira; na dúvida, nada.
  FOR x IN SELECT * FROM (VALUES ('Que site?', 'site'), ('Oi, qual o site de vocês?', 'site'), ('quem é você?', 'quem_e'), ('de onde veio meu número?', 'origem'),
      ('Referente ao que seria?', 'o_que_e'), ('o que é a RXSync?', 'o_que_e'), ('quanto custa?', 'preco'), ('é grátis mesmo?', 'teste'),
      ('Que site? Eu não fiz teste nenhum', NULL), ('Quanto custa pra 5 médicos?', NULL), ('Qual o valor da consulta?', NULL), ('integra com o sistema X?', NULL),
      ('Quem é o responsável?', NULL), ('', NULL)) v(texto, q) LOOP
    ASSERT ml.pergunta_simples(x.texto) IS NOT DISTINCT FROM x.q, 'a pergunta: ' || x.texto || ' deu ' || COALESCE(ml.pergunta_simples(x.texto), 'nada');
  END LOOP;

  -- 5. "Que site?" retida: a resposta pronta na hora, sem escalada, com o Jean só informado.
  EXECUTE entra INTO msg USING k, h, 'Que site?';
  r := ml.registrar_retida(k, msg, 'revisora_reteve', '', 'o da RXSync, rxsync.com.br, você fez o teste lá', 'nao_inventa', 'o da RXSync, rxsync.com.br');
  d := (r->>'detalhe')::jsonb;
  ASSERT r->>'espera' = 'O site da RXSync, rxsync.com.br' AND r->>'evento' = 'resposta_retida' AND d->>'frase' = 'Que site?', 'a resposta pronta: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.escaladas WHERE contato_id = k), 'nada espera o Jean';
  -- As outras perguntas simples, da RXSync e da AVX, todas passam nas conferências.
  FOREACH t IN ARRAY ARRAY['quem é você?', 'o que é isso?', 'quanto custa?', 'é grátis?', 'de onde veio meu número?'] LOOP
    EXECUTE entra INTO msg USING k, h, t;
    ASSERT ml.resposta_pronta(k, msg) IS NOT NULL AND NOT ml.se_apresenta_como_ia(ml.resposta_pronta(k, msg)), 'sem a pronta: ' || t;
  END LOOP;
  ASSERT ml.resposta_pronta(k, msg) = 'Achei o número no Google', 'a origem da pesquisa';
  EXECUTE entra INTO msg USING ka, repeat('b', 64), 'de onde veio meu número?';
  ASSERT ml.resposta_pronta(ka, msg) = 'Seu contato chegou por indicação', 'a origem da indicação, sem dizer de quem';
  EXECUTE entra INTO msg USING ka, repeat('b', 64), 'quanto custa?';
  ASSERT ml.resposta_pronta(ka, msg) !~ '[0-9]' AND ml.resposta_pronta(ka, msg) LIKE 'Cada projeto%', 'na AVX, sem valor';
  EXECUTE entra INTO msg USING ka, repeat('b', 64), 'qual o site?';
  ASSERT ml.resposta_pronta(ka, msg) = 'O site da AVX, avxautomacao.com.br', 'o site da AVX';
  -- Quem fez o teste no site: a origem do evento vale mais.
  INSERT INTO ml.api_eventos (marca, evento_id, tipo, conteudo_hash, telefone_hmac, estado) VALUES ('rxsync', gen_random_uuid(), 'mini_teste.concluido', repeat('c', 64), h, 'guardado');
  EXECUTE entra INTO msg USING k, h, 'como conseguiu meu contato?';
  ASSERT ml.resposta_pronta(k, msg) = 'Foi pelo teste que você fez no site da RXSync, rxsync.com.br', 'a origem do site: ' || COALESCE(ml.resposta_pronta(k, msg), 'nada');

  -- 6. O juiz recebe os fatos e a origem, e a regra diz que não são invenção (e o que continua sendo).
  r := ml.permitido_para_o_juiz(k);
  ASSERT r->>'origem' = 'A pessoa fez o teste no site da marca.' AND r->'fatos' ? 'O site da RXSync, rxsync.com.br' AND r ? 'manual', 'os fatos do juiz: ' || r::text;
  SELECT texto INTO t FROM ml.revisora_regras WHERE regra = 'nao_inventa' AND tipo = 'dura';
  ASSERT t LIKE '%De onde este contato veio%' AND t LIKE '%preço, prazo%', 'a regra nao_inventa: ' || t;

  -- 7. O que continua retido: a promessa e o prazo, o preço fora da tabela, a pergunta que não é simples e o opt-out.
  ASSERT ml.revisar_codigo('Faço por 150 pra vocês', k)->'duras' ? 'preco_fora_da_tabela' OR ml.revisar_codigo('Faço por 150 pra vocês', k)->'duras' ? 'desconto', 'o preço fora da tabela';
  EXECUTE entra INTO msg USING k, h, 'integra com o sistema que a gente usa?';
  r := ml.registrar_retida(k, msg, 'revisora_reteve', '', 'em 3 dias tá integrado', 'nao_inventa sem_promessa', 'integra sim');
  ASSERT r->>'espera' = '' AND ((r->>'detalhe')::jsonb->>'espera_em_2h')::boolean AND (r->>'detalhe')::jsonb->>'frase' LIKE 'integra com%', 'retida, com o Jean na hora: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.escaladas WHERE contato_id = k AND tipo = 'retida' AND estado = 'esperando'), 'a escalada';
  EXECUTE entra INTO msg USING k, h, 'que site?';
  ASSERT ml.registrar_retida(k, msg, 'revisora_reteve', '', 'x', 'opt_out')->>'espera' = '', 'no opt-out, nada';
  -- 8. Às 2 horas, o Jean de novo; à pessoa, nada.
  UPDATE ml.escaladas SET retida_em = now() - interval '3 hours', espera_em = NULL WHERE contato_id = k;
  r := ml.retidas_para_lembrar();
  ASSERT jsonb_array_length(r) = 1 AND (r->0->>'detalhe')::jsonb->>'frase' LIKE 'integra com%' AND ((r->0->>'detalhe')::jsonb->>'lembrete')::boolean, 'o lembrete com a frase: ' || r::text;
  ASSERT jsonb_array_length(ml.retidas_para_lembrar()) = 0, 'o lembrete, uma vez';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = k AND direcao = 'saida' AND estado = 'na_fila'), 'nada na fila à pessoa';
  UPDATE ml.contatos SET estado = 'saiu' WHERE id = k;
  ASSERT ml.resposta_pronta(k, msg) IS NULL, 'a quem saiu, nada';
END
$t$;
ROLLBACK;
