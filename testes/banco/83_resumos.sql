-- Teste: o resumo do dia e o da semana (sql/079; DEC-262; seção 7.10). Desligados, nada sai e o resumo por missão
-- segue; ligados, o do dia sai nos dias úteis a partir das 17h50 e o da semana na sexta a partir das 17h40, uma vez por
-- dia; os números por marca, sem texto de conversa; as respostas do arquivo oficial com a revisão vencida; e, com o do
-- dia ligado, o resumo por missão para. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; m bigint; mp bigint; k1 bigint; k2 bigint; k3 bigint; n integer;
  -- Uma sexta e uma segunda, no horário de Brasília (04/12/2026 é uma sexta).
  sexta_1745 timestamptz := timestamp '2026-12-04 17:45' AT TIME ZONE 'America/Sao_Paulo';
  sexta_1755 timestamptz := timestamp '2026-12-04 17:55' AT TIME ZONE 'America/Sao_Paulo';
  segunda_1700 timestamptz := timestamp '2026-12-07 17:00' AT TIME ZONE 'America/Sao_Paulo';
  segunda_1800 timestamptz := timestamp '2026-12-07 18:00' AT TIME ZONE 'America/Sao_Paulo';
  sabado_1800 timestamptz := timestamp '2026-12-05 18:00' AT TIME ZONE 'America/Sao_Paulo';
BEGIN
  -- 1. Construídos e desligados: nada sai.
  ASSERT (SELECT bool_and(construido AND NOT ligado) FROM ml.touch_points WHERE nome IN ('geral.resumo_dia', 'geral.resumo_semana')), 'os touch points';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.resumos_a_mandar(sexta_1755)), 'desligado saiu';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.resumos), 'desligado gravou';
  -- 2. Os dados: a RXSync com um telefone do site, uma retomada, uma pergunta que espera e uma mensagem segurada; a AVX
  --    com uma reserva; e uma missão do Jean pausada com mensagem na fila.
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, em_nome_de, aprovar_antes, marca)
  VALUES ('secretaria', 'em_andamento', 'teste', 'teste', 'Jean', false, 'rxsync') RETURNING id INTO m;
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('orcamento', 'pausada', 'teste', 'teste', 'Jean', false) RETURNING id INTO mp;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, marca)
  VALUES (m, 'pessoa', 'Pessoa Inventada', '5511934560' || '981', repeat('a', 64), 'pesquisa', 'teste', 'teste', true, 'rxsync') RETURNING id INTO k1;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, marca)
  VALUES (m, 'pessoa', 'Outra Inventada', '5511934560' || '982', repeat('b', 64), 'pesquisa', 'teste', 'teste', true, 'avx') RETURNING id INTO k2;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (mp, 'empresa', 'Fornecedor Inventado', '5511934560' || '983', repeat('c', 64), 'pesquisa', 'teste', 'teste', true) RETURNING id INTO k3;
  INSERT INTO ml.origens_do_contato (contato_id, marca, evento, consentimento, base_legal, em)
  VALUES (k1, 'rxsync', 'ficha.iniciada', true, 'teste', sexta_1745 - interval '3 hours'),
         (k1, 'rxsync', 'formulario.enviado', true, 'teste', sexta_1745 - interval '2 hours');
  INSERT INTO ml.retomadas (contato_id, marca, gatilho, evento_em, comeca_em, criada_em)
  VALUES (k1, 'rxsync', 'ficha.iniciada', sexta_1745 - interval '3 hours', sexta_1745, sexta_1745 - interval '3 hours');
  INSERT INTO ml.escaladas (contato_id, saida, tipo, frase_pessoa, criada_em)
  VALUES (k1, 'perguntar', 'pergunta', 'tem integração com a agenda inventada', sexta_1745 - interval '2 days');
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, estado, criada_em)
  VALUES (k1, repeat('a', 64), 'saida', 'texto inventado', 'retida', sexta_1745 - interval '1 hour'),
         (k1, repeat('a', 64), 'saida', 'texto inventado', 'retida', sexta_1745 - interval '1 hour'),
         (k3, repeat('c', 64), 'saida', 'texto inventado', 'na_fila', sexta_1745 - interval '1 day');
  UPDATE ml.mensagens SET motivo = 'parte_retida' WHERE id = (SELECT max(id) FROM ml.mensagens WHERE contato_id = k1 AND estado = 'retida');
  INSERT INTO ml.reservas (contato_id, missao_id, inicio, fim, conferida, estado, criada_em, vence_em)
  VALUES (k2, m, sexta_1745 + interval '3 days', sexta_1745 + interval '3 days 1 hour', true, 'esperando', sexta_1745 - interval '1 hour', sexta_1745 + interval '2 days');
  r := ml.resumo_do_dia(date '2026-12-04');
  ASSERT r->>'dia' = '2026-12-04' AND jsonb_array_length(r->'marcas') >= 3, 'as marcas: ' || r::text;
  ASSERT r->'marcas'->0->>'marca' = 'rxsync' AND (r->'marcas'->0->'site'->>'ficha.iniciada')::int = 1 AND (r->'marcas'->0->>'site_total')::int = 1
     AND (r->'marcas'->0->>'retomadas')::int = 1 AND (r->'marcas'->0->>'perguntas')::int = 1 AND (r->'marcas'->0->>'seguradas')::int = 1,
     'a RXSync: ' || (r->'marcas'->0)::text;
  ASSERT r->'marcas'->1->>'marca' = 'avx' AND (r->'marcas'->1->>'reunioes')::int = 1 AND (r->'marcas'->1->>'perguntas')::int = 0, 'a AVX: ' || (r->'marcas'->1)::text;
  ASSERT ((SELECT e FROM jsonb_array_elements(r->'marcas') e WHERE e->>'marca' = 'jean')->>'pausadas')::int = 1, 'o Jean: ' || r::text;
  ASSERT r::text NOT LIKE '%inventad%', 'texto de conversa no resumo';
  -- O dia seguinte não conta o de hoje (menos a pergunta que ainda espera).
  r := ml.resumo_do_dia(date '2026-12-05');
  ASSERT (r->'marcas'->0->>'retomadas')::int = 0 AND (r->'marcas'->0->'site') = '{}'::jsonb AND (r->'marcas'->0->>'perguntas')::int = 1, 'o sábado: ' || r::text;
  -- 3. A semana: a pergunta conta como chamada e como sem resposta; as respostas vencidas do arquivo oficial.
  UPDATE ml.conhecimento SET atual = false WHERE marca = 'rxsync' AND atual; INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas) VALUES ('rxsync', 'abc1234',
    E'# Conhecimento da Maria: RXSync\n\n## As respostas\n### Integração com agenda\n- id: R-001\n- resposta: inventada\n- revisar em: 2026-11-01\n\n'
    || E'### Teste grátis\n- id: R-002\n- resposta: inventada\n- revisar em: 2027-03-01\n\n### Data errada\n- id: R-003\n- revisar em: 2026-02-30\n\n'
    || E'## O que ela nunca diz\n### Não é resposta\n- revisar em: 2020-01-01\n', '{}', 3);
  r := ml.resumo_da_semana(date '2026-12-04');
  ASSERT (r->>'chamou')::int = 1 AND (r->>'sem_resposta')::int = 1 AND (r->>'oficiais')::int = 0, 'a semana: ' || r::text;
  ASSERT (r->'vencidas'->>'total')::int = 2 AND r->'vencidas'->'lista'->0->>'id' = 'R-001'
     AND r->'vencidas'->'lista'->0->>'assunto' = 'Integração com agenda' AND r->'vencidas'->'lista'->1->>'id' = 'R-003', 'as vencidas: ' || (r->'vencidas')::text;
  ASSERT jsonb_array_length(ml.frases_da_semana(date '2026-12-04')) = 1, 'as frases';
  -- 4. Ligados: na sexta às 17h45 sai só o da semana; às 17h55, o do dia; de novo, nada.
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('geral.resumo_dia', 'geral.resumo_semana');
  ASSERT (SELECT array_agg(tipo) FROM ml.resumos_a_mandar(sexta_1745)) = ARRAY['resumo_semana'], 'sexta 17h45';
  ASSERT (SELECT array_agg(tipo) FROM ml.resumos_a_mandar(sexta_1755)) = ARRAY['resumo_dia'], 'sexta 17h55';
  -- Os dois saíram (o 30 anotou): de novo, nada; o que não saiu volta, e está no 326 (DEC-582).
  INSERT INTO ml.avisos (evento, canal, enviado_em) VALUES ('resumo_semana', 'whatsapp', sexta_1755), ('resumo_dia', 'whatsapp', sexta_1755);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.resumos_a_mandar(sexta_1755 + interval '10 minutes')), 'repetiu';
  -- Sábado e antes da hora: nada; segunda às 18h, o do dia.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.resumos_a_mandar(sabado_1800)), 'no sábado';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.resumos_a_mandar(segunda_1700)), 'antes da hora';
  ASSERT (SELECT array_agg(tipo) FROM ml.resumos_a_mandar(segunda_1800)) = ARRAY['resumo_dia'], 'segunda 18h';
  ASSERT (SELECT count(*) FROM ml.resumos) = 3, 'as linhas';
  -- 5. O "parar tudo" segura.
  DELETE FROM ml.resumos;
  UPDATE ml.estado_geral SET parado = true WHERE id;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.resumos_a_mandar(sexta_1755)), 'o parar tudo não segurou';
  UPDATE ml.estado_geral SET parado = false WHERE id;
  -- 6. O resumo por missão: com o do dia ligado, nenhum; desligado, volta.
  INSERT INTO ml.avisos_preferencias (missao_id, preferencia) VALUES (mp, 'resumo às ' || extract(hour FROM now() AT TIME ZONE 'America/Sao_Paulo')::int || 'h');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes_para_resumo()), 'o por missão com o do dia ligado';
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'geral.resumo_dia';
  ASSERT EXISTS (SELECT 1 FROM ml.missoes_para_resumo() WHERE missao_id = mp), 'o por missão desligado';
  -- O "só no resumo": desligado, segura o "quer fechar"; com o do dia ligado, avisa na hora; o "não me avise" segura sempre.
  UPDATE ml.avisos_preferencias SET preferencia = 'resumo às 18h, só no resumo' WHERE missao_id = mp;
  ASSERT NOT ml.aviso_vai_agora('quer_fechar', mp), 'só no resumo desligado';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'geral.resumo_dia';
  ASSERT ml.aviso_vai_agora('quer_fechar', mp), 'só no resumo com o do dia ligado segurou';
  UPDATE ml.avisos_preferencias SET preferencia = 'não me avise' WHERE missao_id = mp;
  ASSERT NOT ml.aviso_vai_agora('quer_fechar', mp), 'não me avise';
  -- O "parar tudo" não religa o resumo por missão.
  UPDATE ml.avisos_preferencias SET preferencia = 'resumo às ' || extract(hour FROM now() AT TIME ZONE 'America/Sao_Paulo')::int || 'h' WHERE missao_id = mp;
  UPDATE ml.estado_geral SET parado = true WHERE id;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.missoes_para_resumo()), 'o parar tudo religou o por missão';
  UPDATE ml.estado_geral SET parado = false WHERE id;
  -- O arquivo com o fim de linha do Windows e a seção das respostas vazia.
  UPDATE ml.conhecimento SET atual = false;
  INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas) VALUES ('avx', 'abc1235',
    E'# Conhecimento\r\n\r\n## As respostas\r\n### Prazo\r\n- id: R-001\r\n- revisar em: 2026-01-01\r\n', '{}', 1),
    ('rxsync', 'abc1236', E'# Conhecimento\n\n## As respostas\n## Os modelos de mensagem\n### cobranca\n- revisar em: 2020-01-01\n', '{}', 0);
  r := ml.respostas_vencidas(date '2026-12-04');
  ASSERT (r->>'total')::int = 1 AND r->'lista'->0->>'marca' = 'avx' AND r->'lista'->0->>'assunto' = 'Prazo', 'o recorte: ' || r::text;
END
$t$;
ROLLBACK;
