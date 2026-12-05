-- Teste: a API dos negócios (sql/074; ADR 0014, DEC-256; travas 71 e 87). A marca vem da chave; o envelope, o tipo da
-- marca, o reenvio e o limite; com o touch point desligado fica só o id; o que não foi construído não liga; o "tudo" e
-- o "parar tudo" param; o pessoa.esquecer apaga só o que é daquela marca; o conhecimento e a consulta. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; mj bigint; k bigint; kj bigint; i integer;
  chave text := encode(sha256(convert_to('chave-inventada-de-teste', 'UTF8')), 'hex');
  chave_rx text := encode(sha256(convert_to('chave-inventada-da-rxsync', 'UTF8')), 'hex');
  chave_con text := encode(sha256(convert_to('chave-inventada-do-conhecimento', 'UTF8')), 'hex');
  tel text := '5511934560' || '981';
  h text := repeat('b', 64);
  ev jsonb;
  f_ev jsonb := '{"versao": 1, "evento_id": "0b7e1c2a-9d1f-4c55-8c1e-000000000001", "tipo": "formulario.enviado",
                  "ocorrido_em": "2026-12-04T15:00:00-03:00", "ref_externa": "CLI-000",
                  "pessoa": {"nome": "Pessoa Inventada"}, "dados": {"mensagem": "texto inventado"}}';
  arq text := E'# Conhecimento da Maria: teste\n\n## As respostas\n### Quanto custa\n- id: R-001\n- resposta: {{preco:essencial.mensal}} por mês\n### Como funciona\n- id: R-002\n- resposta: assim\n\n## O que ela nunca diz\n- nada\n';
BEGIN
  INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES
    ('teste', chave, '{eventos,consulta}', 'teste eventos'), ('rxsync', chave_rx, '{eventos}', 'rxsync eventos'),
    ('teste', chave_con, '{conhecimento}', 'teste conhecimento');

  -- A marca e o papel: a prospecção é do negócio (papel 4); o resto, do Jean (papel 1); o contato segue a missão.
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'RXSync', true) RETURNING id INTO m;
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('orcamento', 'em_andamento', 'teste', 'teste', 'Jean', true) RETURNING id INTO mj;
  ASSERT (SELECT marca = 'rxsync' AND papel_negocio = 4 FROM ml.missoes WHERE id = m), 'a prospecção da RXSync';
  ASSERT (SELECT marca = 'jean' AND papel_negocio = 1 FROM ml.missoes WHERE id = mj), 'o orçamento do Jean';
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ref_externa)
  VALUES (m, 'empresa', 'Clínica Inventada', tel, h, 'pesquisa', 'teste', 'teste', 'CLI-000') RETURNING id INTO k;
  ASSERT (SELECT marca = 'rxsync' AND papel_negocio = 4 FROM ml.contatos WHERE id = k), 'o contato segue a missão';

  -- A chave e o envelope.
  ASSERT ml.api_receber_evento(repeat('0', 64), f_ev, 300, '')->'codigo' = '401', 'a chave que não existe';
  ASSERT ml.api_receber_evento(chave_con, f_ev, 300, '')->'codigo' = '401', 'a chave do conhecimento não manda evento';
  r := ml.api_receber_evento(chave, f_ev || '{"marca": "avx"}', 300, '');
  ASSERT r->'codigo' = '400' AND r->'corpo'->>'campo' = 'marca', 'a marca no corpo: ' || r::text;
  ASSERT ml.api_receber_evento(chave, f_ev, 20000, '')->'corpo'->>'campo' = 'tamanho', 'o tamanho';
  ASSERT ml.api_receber_evento(chave, f_ev || '{"tipo": "outro.tipo"}', 300, '')->'corpo'->>'campo' = 'tipo', 'o tipo';
  ASSERT ml.api_receber_evento(chave, f_ev || '{"versao": 2}', 300, '')->'corpo'->>'campo' = 'versao', 'a versão';
  ASSERT ml.api_receber_evento(chave, f_ev || '{"evento_id": "x"}', 300, '')->'corpo'->>'campo' = 'evento_id', 'o id';
  ASSERT ml.api_receber_evento(chave, f_ev || '{"ocorrido_em": "ontem"}', 300, '')->'corpo'->>'campo' = 'ocorrido_em', 'a hora';
  ASSERT ml.api_receber_evento(chave, f_ev || jsonb_build_object('pessoa', jsonb_build_object('telefone', tel)), 300, '')->'corpo'->>'campo' = 'pessoa.telefone', 'o telefone sem HMAC';
  ASSERT ml.api_receber_evento(chave_rx, f_ev || '{"tipo": "orcamento.pedido"}', 300, '')->'codigo' = '403', 'o tipo que não é da marca';

  -- Desligado: 202, e fica só o id.
  r := ml.api_receber_evento(chave, f_ev, 300, '');
  ASSERT r->'codigo' = '202' AND r->'corpo'->>'duplicado' = 'false', 'recebido: ' || r::text;
  ASSERT (SELECT estado = 'guardado' AND corpo IS NULL AND ref_externa IS NULL AND motivo = 'desligado'
          FROM ml.api_eventos WHERE marca = 'teste' AND tipo = 'formulario.enviado'), 'desligado, só o id';
  ASSERT ml.api_receber_evento(chave, f_ev, 300, '')->'codigo' = '200', 'o reenvio igual';
  ASSERT ml.api_receber_evento(chave, f_ev || '{"dados": {"mensagem": "outro"}}', 300, '')->'codigo' = '409', 'o mesmo id com outro conteúdo';

  -- O painel: o que não foi construído não liga; o de antes do plano tem o comando dele.
  ASSERT ml.mudar_touch_point('{"acao": "ligar", "nome": "rxsync.indicacao"}')->>'motivo' = 'ainda_nao_construido', 'a indicação ainda não existe';
  ASSERT ml.mudar_touch_point('{"acao": "ligar", "nome": "rxsync.prospeccao"}')->>'comando' = 'bora trabalhar', 'o comando próprio';
  ASSERT ml.mudar_touch_point('{"acao": "ligar", "nome": "nada.disso"}')->>'motivo' = 'nome_invalido', 'o nome';
  ASSERT ml.mudar_touch_point('{"acao": "trocar", "nome": "teste.eventos"}')->>'motivo' = 'acao_invalida', 'a ação';
  ASSERT ml.mudar_touch_point('{"acao": "desligar", "nome": "teste.eventos"}')->>'motivo' = 'nada_muda', 'nada muda';
  r := ml.mudar_touch_point('{"acao": "ver"}');
  ASSERT jsonb_array_length(r->'touch_points') >= 30 AND r->'touch_points'->0->>'nome' = 'geral.parar_tudo', 'o painel: ' || left(r::text, 200);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.touch_points WHERE construido AND ligado AND nome NOT LIKE '%.tudo' AND nome <> 'geral.lead_novo'
                      AND nome NOT IN ('rxsync.ficha', 'rxsync.demonstracao', 'rxsync.mini_teste', 'rxsync.retomada')),
         'só o "tudo", o lead novo (sempre ligado, DEC-272) e as entradas do RXSync com a retomada (o PR 12, DEC-283) nascem ligados';

  -- Ligado: guarda inteiro e o 93 registra; o "tudo" e o "parar tudo" param.
  r := ml.mudar_touch_point('{"acao": "ligar", "nome": "TESTE.eventos"}');
  ASSERT (r->>'ok')::boolean AND (r->>'age_agora')::boolean, 'ligar: ' || r::text;
  ASSERT (SELECT para FROM ml.touch_points_registro WHERE nome = 'teste.eventos' ORDER BY id DESC LIMIT 1), 'o registro';
  ev := f_ev || '{"evento_id": "0b7e1c2a-9d1f-4c55-8c1e-000000000002"}';
  ASSERT ml.api_receber_evento(chave, ev, 300, '')->'codigo' = '202', 'ligado';
  ASSERT (SELECT estado = 'a_trabalhar' AND corpo->'dados'->>'mensagem' = 'texto inventado' FROM ml.api_eventos
          WHERE evento_id = '0b7e1c2a-9d1f-4c55-8c1e-000000000002'), 'ligado, inteiro';
  r := ml.api_trabalhar_eventos();
  ASSERT (r->>'trabalhados')::int = 1, 'o 93: ' || r::text;
  ASSERT (SELECT estado = 'trabalhado' AND motivo = 'registrado' AND corpo IS NULL FROM ml.api_eventos
          WHERE evento_id = '0b7e1c2a-9d1f-4c55-8c1e-000000000002'), 'o corpo sai no fim';
  PERFORM ml.mudar_touch_point('{"acao": "desligar", "nome": "teste.tudo"}');
  ASSERT NOT ml.touch_point_ligado('teste.eventos'), 'o "tudo" desligado para a função';
  PERFORM ml.mudar_touch_point('{"acao": "ligar", "nome": "teste.tudo"}');
  UPDATE ml.estado_geral SET parado = true;
  ASSERT NOT ml.touch_point_ligado('teste.eventos'), 'o "parar tudo" para a função';
  UPDATE ml.estado_geral SET parado = false;
  ASSERT ml.touch_point_ligado('teste.eventos'), 'de volta';

  -- O limite: 60 por minuto por marca.
  FOR i IN 3..60 LOOP
    PERFORM ml.api_receber_evento(chave, f_ev || jsonb_build_object('evento_id', '0b7e1c2a-9d1f-4c55-8c1e-' || lpad(i::text, 12, '0')), 300, '');
  END LOOP;
  r := ml.api_receber_evento(chave, f_ev || '{"evento_id": "0b7e1c2a-9d1f-4c55-8c1e-000000000099"}', 300, '');
  ASSERT r->'codigo' = '429' AND r->'corpo'->>'tente_depois_min' = '1', 'o limite: ' || r::text;
  ASSERT ml.api_receber_evento(chave_rx, f_ev, 300, '')->'codigo' = '202', 'o limite é por marca';
  DELETE FROM ml.api_eventos WHERE marca = 'teste';

  -- A consulta: só na marca da chave, sem o texto.
  ASSERT ml.api_consultar(chave, '{"ref_externa": "CLI-000"}', 30, '')->'corpo'->>'achou' = 'false', 'a RXSync não aparece para a marca de teste';
  UPDATE ml.missoes SET marca = 'teste' WHERE id = m;
  UPDATE ml.contatos SET marca = 'teste' WHERE id = k;
  r := ml.api_consultar(chave, '{"ref_externa": "CLI-000"}', 30, '');
  ASSERT r->'corpo'->>'achou' = 'true' AND r->'corpo'->>'papel' = 'teste' AND NOT r->'corpo' ? 'texto', 'achou: ' || r::text;
  r := ml.api_consultar(chave, jsonb_build_object('telefone', tel), 30, h);
  ASSERT r->'corpo'->>'achou' = 'true', 'pelo telefone';
  ASSERT ml.api_consultar(chave, '{"ref_externa": "CLI-000", "marca": "rxsync"}', 30, '')->'corpo'->>'campo' = 'marca', 'a marca na consulta';
  ASSERT ml.api_consultar(chave, '{}', 30, '')->'codigo' = '400', 'sem ninguém';
  ASSERT ml.api_consultar(chave_rx, '{"ref_externa": "CLI-000"}', 30, '')->'codigo' = '401', 'a chave sem consulta';

  -- O pessoa.esquecer: sempre ligado; só esta marca conhece o número, e sai tudo.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k, h, 'entrada', 'oi inventado', 'texto', 'recebida');
  PERFORM ml.mudar_touch_point('{"acao": "desligar", "nome": "teste.eventos"}');
  r := ml.api_receber_evento(chave, '{"versao": 1, "evento_id": "0b7e1c2a-9d1f-4c55-8c1e-0000000000aa", "tipo": "pessoa.esquecer",
                                      "ocorrido_em": "2026-12-04T15:00:00Z", "ref_externa": "CLI-000"}', 200, '');
  ASSERT r->'codigo' = '202', 'o esquecer: ' || r::text;
  ASSERT (SELECT estado = 'a_trabalhar' AND corpo IS NULL AND ref_externa = 'CLI-000' FROM ml.api_eventos WHERE tipo = 'pessoa.esquecer'), 'o esquecer está sempre ligado, sem o corpo';
  r := ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo = 'esquecido' AND ref_externa IS NULL FROM ml.api_eventos WHERE tipo = 'pessoa.esquecer'), 'esquecido: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE id = k) AND NOT EXISTS (SELECT 1 FROM ml.mensagens WHERE numero_hmac = h), 'a conversa saiu';

  -- O mesmo número em outra marca: sai só o desta.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ref_externa)
  VALUES (m, 'empresa', 'Clínica Inventada', tel, h, 'pesquisa', 'teste', 'teste', 'CLI-001') RETURNING id INTO k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (mj, 'empresa', 'Fornecedor Inventado', tel, h, 'pesquisa', 'teste', 'teste', false) RETURNING id INTO kj;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k, h, 'entrada', 'da marca de teste', 'texto', 'recebida'),
    (kj, h, 'entrada', 'do Jean', 'texto', 'recebida');
  -- O CRM da marca (a relação de venda dela e a linha do tempo) sai; o do Jean fica.
  INSERT INTO ml.tipos_crm (chave, nome, negocio, funil, retornos, fica_de_fora) VALUES ('venda_teste', 'Venda de teste', 'teste', true, false, false)
  ON CONFLICT ON CONSTRAINT tipos_crm_pkey DO NOTHING;
  INSERT INTO ml.relacoes (pessoa_id, tipo, contato_id) SELECT pessoa_id, 'venda_teste', k FROM ml.contatos WHERE id = k;
  INSERT INTO ml.atividades (pessoa_id, missao_id, quem, tipo, texto) SELECT pessoa_id, m, 'ela', 'etapa', 'inventado' FROM ml.contatos WHERE id = k;
  INSERT INTO ml.atividades (pessoa_id, missao_id, quem, tipo, texto) SELECT pessoa_id, mj, 'ela', 'cotou', 'do Jean' FROM ml.contatos WHERE id = kj;
  PERFORM ml.api_receber_evento(chave, jsonb_build_object('versao', 1, 'evento_id', '0b7e1c2a-9d1f-4c55-8c1e-0000000000bb', 'tipo', 'pessoa.esquecer',
                                                  'ocorrido_em', '2026-12-04T15:00:00Z', 'pessoa', jsonb_build_object('telefone', tel)), 200, h);
  PERFORM ml.api_trabalhar_eventos();
  ASSERT (SELECT motivo FROM ml.api_eventos WHERE evento_id = '0b7e1c2a-9d1f-4c55-8c1e-0000000000bb') = 'esquecido_na_marca', 'só na marca';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos WHERE id = k), 'o contato da marca saiu';
  ASSERT EXISTS (SELECT 1 FROM ml.contatos WHERE id = kj) AND EXISTS (SELECT 1 FROM ml.mensagens WHERE contato_id = kj), 'o do Jean ficou';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.relacoes WHERE tipo = 'venda_teste') AND NOT EXISTS (SELECT 1 FROM ml.atividades WHERE missao_id = m), 'o CRM da marca saiu';
  ASSERT EXISTS (SELECT 1 FROM ml.atividades WHERE missao_id = mj), 'o CRM do Jean ficou';

  -- O painel na leitura do Projeto.
  ASSERT jsonb_array_length(ml.ler_estado()->'empresa'->'painel'->'touch_points') >= 30, 'o painel na Ler estado';

  -- O conhecimento: os marcadores, nada de R$, um assunto por resposta; a versão de antes fica.
  ASSERT ml.api_publicar_conhecimento(chave, '{}', 10)->'codigo' = '401', 'a chave dos eventos não publica';
  r := ml.api_publicar_conhecimento(chave_con, jsonb_build_object('versao_modelo', 1, 'commit', 'abc1234', 'arquivo', arq, 'precos', '{"essencial.mensal": 0}'::jsonb), 400);
  ASSERT r->'codigo' = '200' AND (r->'corpo'->>'respostas')::int = 2, 'publicado: ' || r::text;
  ASSERT ml.api_publicar_conhecimento(chave_con, jsonb_build_object('versao_modelo', 1, 'commit', 'abc1235', 'arquivo', arq, 'precos', '{}'::jsonb), 400)->'corpo'->>'motivo' = 'marcador_sem_preco', 'o marcador';
  ASSERT ml.api_publicar_conhecimento(chave_con, jsonb_build_object('versao_modelo', 1, 'commit', 'abc1235', 'arquivo', replace(arq, '{{preco:essencial.mensal}}', 'R$ 0'), 'precos', '{}'::jsonb), 400)->'corpo'->>'motivo' = 'preco_ou_desconto_no_texto', 'o R$';
  ASSERT ml.api_publicar_conhecimento(chave_con, jsonb_build_object('versao_modelo', 1, 'commit', 'abc1235', 'arquivo', replace(arq, 'Como funciona', 'Quanto custa'), 'precos', '{"essencial.mensal": 0}'::jsonb), 400)->'corpo'->>'motivo' = 'assunto_repetido', 'o assunto repetido';
  ASSERT ml.api_publicar_conhecimento(chave_con, jsonb_build_object('versao_modelo', 1, 'commit', 'abc1236', 'arquivo', arq, 'precos', '{"essencial.mensal": 0}'::jsonb, 'marca', 'avx'), 400)->'corpo'->>'campo' = 'marca', 'a marca no corpo';
  PERFORM ml.api_publicar_conhecimento(chave_con, jsonb_build_object('versao_modelo', 1, 'commit', 'abc1237', 'arquivo', arq, 'precos', '{"essencial.mensal": 0}'::jsonb), 400);
  -- O modelo inteiro da seção 9 do plano: as seções depois de "As respostas" não contam, e "desconto" pode estar em
  -- "O que ela nunca diz".
  r := ml.api_publicar_conhecimento(chave_con, jsonb_build_object('versao_modelo', 1, 'commit', 'abc1238', 'precos', '{"essencial.mensal": 0}'::jsonb,
    'arquivo', replace(arq, E'## O que ela nunca diz\n- nada\n', E'## Os modelos de mensagem\n### cobranca-atrasada\n- risco: alto\n- texto: inventado\n## O que ela nunca diz\n- desconto\n')), 400);
  ASSERT r->'codigo' = '200' AND (r->'corpo'->>'respostas')::int = 2, 'o modelo inteiro: ' || r::text;
  ASSERT ml.api_publicar_conhecimento(chave_con, jsonb_build_object('versao_modelo', 1, 'commit', 'abc1239', 'precos', '{"essencial.mensal": 0}'::jsonb,
    'arquivo', arq || E'## O que ela nunca diz\n- nada\nR$ 10\n'), 400)->'corpo'->>'motivo' = 'secao_repetida', 'a seção repetida';
  ASSERT (SELECT count(*) FROM ml.conhecimento WHERE marca = 'teste') = 3 AND (SELECT commit_git FROM ml.conhecimento WHERE marca = 'teste' AND atual) = 'abc1238', 'a de antes fica';
END
$t$;
ROLLBACK;
