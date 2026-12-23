-- Teste: o sql/155 (DEC-370 e DEC-371). Dados inventados.
-- 1. Só um robô respondeu: a marca fica no contato e, na prospecção, os retornos dela param e o retorno da fila sai;
--    a mensagem que não é retorno e a missão que não é prospecção ficam como estavam.
-- 2. Dois contatos da mesma pessoa: o robô num para os retornos da relação que aponta para o outro.
-- 3. O soltar_mensagem não solta para quem já saiu: responde com o motivo.
BEGIN;
DO $t$
DECLARE
  pr bigint; ou bigint; k bigint; k2 bigint; k4 bigint; ps bigint; ps2 bigint; rel bigint; rel2 bigint; m1 bigint; m2 bigint; m3 bigint;
  v bigint; ka bigint; kb bigint;
  r jsonb;
  h1 text := encode(sha256('robo155-1'::bytea), 'hex');
  h2 text := encode(sha256('robo155-2'::bytea), 'hex');
  h3 text := encode(sha256('robo155-3'::bytea), 'hex');
  h4 text := encode(sha256('robo155-4'::bytea), 'hex');
  h5 text := encode(sha256('robo155-5'::bytea), 'hex');
BEGIN
  -- 1. Só um robô respondeu.
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'Prospecção inventada do teste 155.', 'teste', 'RXSync', false) RETURNING id INTO pr;
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('orcamento', 'exemplo', 'em_andamento', 'Orçamento inventado do teste 155.', 'teste', 'Jean', false) RETURNING id INTO ou;
  INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal)
  VALUES (h1, 'Clínica Inventada 155', 'empresa', 'pesquisa', 'teste', 'teste') RETURNING id INTO ps;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado, pessoa_id)
  VALUES (pr, 'empresa', 'Clínica Inventada 155', '5548988' || '155001', h1, 'pesquisa', 'teste', 'teste', true, 'respondeu', ps)
  RETURNING id INTO k;
  INSERT INTO ml.relacoes (pessoa_id, tipo, contato_id, retorno_em) VALUES (ps, 'venda_rxsync', k, now() + interval '2 days') RETURNING id INTO rel;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, retorno)
  VALUES (k, h1, 'saida', 'Oi, passando para retomar.', 'texto', 'na_fila', true) RETURNING id INTO m1;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado)
  VALUES (k, h1, 'saida', 'Resposta inventada na fila.', 'texto', 'na_fila') RETURNING id INTO m2;
  ASSERT (SELECT so_robo_em IS NULL FROM ml.contatos WHERE id = k), 'já nasceu marcado';
  ASSERT ml.marcar_so_robo(k), 'a primeira marca não voltou true';
  ASSERT (SELECT so_robo_em IS NOT NULL FROM ml.contatos WHERE id = k), 'a marca não ficou';
  ASSERT (SELECT retornos_parados AND retorno_em IS NULL FROM ml.relacoes WHERE id = rel), 'os retornos não pararam';
  ASSERT (SELECT estado = 'descartada' AND motivo = 'so_robo' FROM ml.mensagens WHERE id = m1), 'o retorno da fila não saiu';
  ASSERT (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = m2), 'a mensagem que não é retorno saiu da fila';
  ASSERT NOT ml.marcar_so_robo(k), 'a segunda marca voltou true';
  -- Fora da prospecção, só a marca.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (ou, 'empresa', 'Fornecedor Inventado 155', '5548988' || '155002', h2, 'pesquisa', 'teste', 'teste', true, 'respondeu')
  RETURNING id INTO k2;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, retorno)
  VALUES (k2, h2, 'saida', 'Oi, conseguiu ver o orçamento?', 'texto', 'na_fila', true) RETURNING id INTO v;
  ASSERT ml.marcar_so_robo(k2), 'a marca fora da prospecção';
  ASSERT (SELECT so_robo_em IS NOT NULL FROM ml.contatos WHERE id = k2), 'a marca fora da prospecção não ficou';
  ASSERT (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = v), 'mexeu na missão do Jean';

  -- 2. A relação do CRM é da pessoa: uma rodada nova (contato B, outra missão) para a mesma pessoa, com a relação ainda
  --    no contato A. O robô em B para a relação de A, tira o retorno da fila de A e segura os retornos dela.
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'Rodada nova inventada do teste 155.', 'teste', 'RXSync', false) RETURNING id INTO v;
  INSERT INTO ml.pessoas (numero_hmac, nome, tipo, origem, origem_detalhe, base_legal)
  VALUES (h5, 'Clínica Inventada 155d', 'empresa', 'pesquisa', 'teste', 'teste') RETURNING id INTO ps2;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado, pessoa_id)
  VALUES (pr, 'empresa', 'Clínica Inventada 155d', '5548988' || '155005', h5, 'pesquisa', 'teste', 'teste', false, 'respondeu', ps2)
  RETURNING id INTO ka;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado, pessoa_id)
  VALUES (v, 'empresa', 'Clínica Inventada 155d', '5548988' || '155005', h5, 'pesquisa', 'teste', 'teste', true, 'respondeu', ps2)
  RETURNING id INTO kb;
  INSERT INTO ml.relacoes (pessoa_id, tipo, contato_id, retorno_em) VALUES (ps2, ml.tipo_do_contato(kb), ka, now() - interval '1 hour') RETURNING id INTO rel2;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, retorno)
  VALUES (ka, h5, 'saida', 'Oi, passando para retomar.', 'texto', 'na_fila', true) RETURNING id INTO m3;
  ASSERT ml.marcar_so_robo(kb), 'a marca em B';
  ASSERT (SELECT retornos_parados AND retorno_em IS NULL FROM ml.relacoes WHERE id = rel2), 'a relação que aponta para A não parou';
  ASSERT (SELECT estado = 'descartada' AND motivo = 'so_robo' FROM ml.mensagens WHERE id = m3), 'o retorno da fila de A não saiu';
  ASSERT ml.so_robo_na_pessoa(ka) AND ml.so_robo_na_pessoa(kb) AND (SELECT so_robo_em IS NULL FROM ml.contatos WHERE id = ka), 'a pessoa não ficou marcada';
  -- A missão B acaba e a resposta do robô reabre a relação (o gatilho do sql/061): o retorno não volta a sair.
  UPDATE ml.contatos SET ativo = false WHERE id = kb;
  -- O número no ar e a missão de A com a janela inteira (como o testes/banco/57), para só a marca segurar.
  UPDATE ml.estado_geral SET numero_no_ar = true WHERE id;
  UPDATE ml.missoes SET janela = '{"dias":[1,2,3,4,5,6,7]}'::jsonb WHERE id = pr;
  DELETE FROM ml.mensagens WHERE id = m3;
  UPDATE ml.relacoes SET retornos_parados = false, retorno_em = now() - interval '1 hour', aberta = true WHERE id = rel2;
  ASSERT NOT ml.retorno_vale(rel2), 'o retorno_vale deixou sair para o robô';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) x WHERE x.relacao_id = rel2), 'o retornos_a_fazer escolheu o robô';
  -- Sem a marca, a mesma relação sai (o teste acima não passa por outro motivo).
  UPDATE ml.contatos SET so_robo_em = NULL WHERE id = kb;
  ASSERT ml.retorno_vale(rel2), 'sem a marca, o retorno não sai: o teste não prova nada';
  ASSERT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) x WHERE x.relacao_id = rel2), 'sem a marca, o retornos_a_fazer não escolhe';
  -- E a lista de quem ela não responde tira a mesma relação da escolha, e não só da saída (DEC-585).
  INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (h5, '5005');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) x WHERE x.relacao_id = rel2), 'o retornos_a_fazer escolheu quem está na lista de não responder';
  DELETE FROM ml.nao_responder WHERE numero_hmac = h5;
  UPDATE ml.contatos SET so_robo_em = now() WHERE id = kb;

  -- 3. O soltar_mensagem para quem já saiu, e o registro que o 17 procura pelo nome da ação.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (pr, 'empresa', 'Clínica Inventada 155c', '5548988' || '155004', h4, 'pesquisa', 'teste', 'teste', true, 'respondeu')
  RETURNING id INTO k4;
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, motivo)
  VALUES (k4, h4, 'saida', 'Resposta inventada retida.', 'texto', 'retida', 'preco_fora_da_tabela') RETURNING id INTO v;
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (h4);
  ASSERT ml.soltar_mensagem(pr, v)->>'motivo' = 'contato_bloqueado', 'soltou para o bloqueado: ' || ml.soltar_mensagem(pr, v)::text;
  DELETE FROM ml.bloqueios WHERE numero_hmac = h4;
  INSERT INTO ml.nao_responder (numero_hmac, final_numero) VALUES (h4, '5004');
  ASSERT ml.soltar_mensagem(pr, v)->>'motivo' = 'contato_nao_responder', 'soltou para o "não responder"';
  DELETE FROM ml.nao_responder WHERE numero_hmac = h4;
  UPDATE ml.contatos SET estado = 'saiu' WHERE id = k4;
  ASSERT ml.soltar_mensagem(pr, v)->>'motivo' = 'contato_saiu', 'soltou para quem saiu';
  ASSERT (SELECT estado = 'retida' FROM ml.mensagens WHERE id = v), 'a retida mudou de estado';
  PERFORM ml.esperar_o_pode('soltar_mensagem', jsonb_build_object('mensagem_id', v));
  r := ml.comando_ajustar_missao(pr, 'soltar_mensagem', ARRAY[v], '');
  ASSERT NOT (r->>'ok')::boolean AND r->>'motivo' = 'contato_saiu', 'o comando soltou: ' || r::text;
  ASSERT ml.resultado_do_comando(0, 'soltar_mensagem')->>'motivo' = 'contato_saiu'
     AND (ml.resultado_do_comando(0, 'soltar_mensagem')->>'feito')::boolean = false, 'o registro do soltar: ' || ml.resultado_do_comando(0, 'soltar_mensagem')::text;
  ASSERT ml.resultado_do_comando(0, 'pausar_missao')->>'feito' IS NULL, 'o soltar ficou anotado como pausar_missao';
END
$t$;
ROLLBACK;
