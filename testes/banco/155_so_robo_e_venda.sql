-- Teste: o sql/155 (DEC-370 a DEC-372). Dados inventados.
-- 1. Só um robô respondeu: a marca fica no contato e, na prospecção, os retornos dela param e o retorno da fila sai;
--    a mensagem que não é retorno e a missão que não é prospecção ficam como estavam.
-- 2. A coisa do desconto: a escrita antes ("Setup com 50% off"), o número junto ("no 1º mês"), duas condições na
--    mesma frase e o "de jeito nenhum" e o "proibido" na negação.
-- 3. O soltar_mensagem não solta para quem já saiu: responde com o motivo.
BEGIN;
DO $t$
DECLARE
  pr bigint; ou bigint; k bigint; k2 bigint; k3 bigint; k4 bigint; ps bigint; rel bigint; m1 bigint; m2 bigint; v bigint;
  r jsonb;
  h1 text := encode(sha256('robo155-1'::bytea), 'hex');
  h2 text := encode(sha256('robo155-2'::bytea), 'hex');
  h3 text := encode(sha256('robo155-3'::bytea), 'hex');
  h4 text := encode(sha256('robo155-4'::bytea), 'hex');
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
  ASSERT NOT ml.so_robo_respondeu(k), 'já nasceu marcado';
  ASSERT ml.marcar_so_robo(k), 'a primeira marca não voltou true';
  ASSERT ml.so_robo_respondeu(k) AND (SELECT so_robo_em IS NOT NULL FROM ml.contatos WHERE id = k), 'a marca não ficou';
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
  ASSERT ml.so_robo_respondeu(k2), 'a marca fora da prospecção não ficou';
  ASSERT (SELECT estado = 'na_fila' FROM ml.mensagens WHERE id = v), 'mexeu na missão do Jean';

  -- 2. A coisa do desconto.
  -- A coisa escrita antes do desconto.
  ASSERT ml.condicao_autorizada('Consigo 50% de desconto no setup', 'Setup com 50% off'), 'a coisa antes não passou';
  ASSERT ml.condicao_autorizada('Na implantação, consigo 50% de desconto', 'Setup com 50% off'), 'a implantação não é o setup';
  ASSERT NOT ml.condicao_autorizada('Consigo 50% de desconto na mensalidade', 'Setup com 50% off'), 'a coisa antes: a mensalidade passou';
  ASSERT NOT ml.condicao_autorizada('Consigo 50% de desconto pra vocês', 'Setup com 50% off'), 'a coisa antes: o solto passou';
  -- O número junto da coisa.
  ASSERT ml.condicao_autorizada('Consigo 50% de desconto no primeiro mês', 'Pode dar 50% off no 1º mês'), 'o 1º mês não passou';
  ASSERT ml.condicao_autorizada('Consigo 50% de desconto na primeira mensalidade', 'Pode dar 50% off na 1ª mensalidade'), 'a 1ª mensalidade não passou';
  ASSERT NOT ml.condicao_autorizada('Consigo 50% de desconto na mensalidade', 'Pode dar 50% off no 1º mês'), 'o 1º mês virou a mensalidade';
  ASSERT NOT ml.condicao_autorizada('Consigo 50% de desconto nos 3 primeiros meses', 'Pode dar 50% off no 1º mês'), 'o 1º mês virou 3 meses';
  -- Duas condições na mesma frase: cada número com a sua coisa.
  ASSERT ml.condicao_autorizada('Consigo 10% de desconto na mensalidade', 'Pode dar 50% off no setup e 10% de desconto na mensalidade'), 'a segunda condição não passou';
  ASSERT ml.condicao_autorizada('Consigo 50% de desconto no setup', 'Pode dar 50% off no setup e 10% de desconto na mensalidade'), 'a primeira condição não passou';
  ASSERT NOT ml.condicao_autorizada('Consigo 10% de desconto no setup', 'Pode dar 50% off no setup e 10% de desconto na mensalidade'), 'o 10% no setup passou';
  ASSERT NOT ml.condicao_autorizada('Consigo 50% de desconto na mensalidade', 'Pode dar 50% off no setup e 10% de desconto na mensalidade'), 'o 50% na mensalidade passou';
  -- A negação nova.
  ASSERT NOT ml.condicao_autorizada('Consigo 30% de desconto', 'Desconto de 30% de jeito nenhum'), 'o "de jeito nenhum" autorizou';
  ASSERT NOT ml.condicao_autorizada('Consigo 30% de desconto', 'Desconto de 30% é proibido'), 'o "proibido" autorizou';
  ASSERT ml.condicao_autorizada('Consigo 30% de desconto', 'Pode dar desconto de 30%'), 'a condição sem negação mudou';
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes, pode_dizer)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'Conversa inventada do teste 155. R$ 199 de jeito nenhum, só R$ 249.',
          'teste', 'RXSync', false, ARRAY['É proibido fazer por R$ 189.', 'O plano fica R$ 259 no anual.'])
  RETURNING id INTO v;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (v, 'empresa', 'Clínica Inventada 155b', '5548988' || '155003', h3, 'pesquisa', 'teste', 'teste', true, 'respondeu')
  RETURNING id INTO k3;
  ASSERT ml.texto_autorizado(k3) NOT LIKE '%199%' AND ml.texto_autorizado(k3) NOT LIKE '%189%', 'a negação nova ficou: ' || ml.texto_autorizado(k3);
  ASSERT ml.texto_autorizado(k3) LIKE '%249%' AND ml.texto_autorizado(k3) LIKE '%259%', 'a frase que autoriza saiu: ' || ml.texto_autorizado(k3);

  -- 3. O soltar_mensagem para quem já saiu.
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
END
$t$;
ROLLBACK;
