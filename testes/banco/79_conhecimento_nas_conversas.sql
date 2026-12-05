-- Teste: o conhecimento oficial nas conversas (sql/075; DEC-252, DEC-258; travas 69, 80, 82 e 87). Desligado, nada
-- muda; ligado, o arquivo da marca do contato com os preços no lugar dos marcadores e sem os modelos de mensagem; a
-- conferência de saída (preço, link, marcador e as iscas de outra marca); a passagem do lead ao papel da marca; e o
-- interessado quente da RXSync seguindo com o link. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; ma bigint; mj bigint; k bigint; ka bigint; kj bigint;
  h text := repeat('c', 64);
  arq text := E'# Conhecimento da Maria: RXSync\n\n## A marca\n- link oficial: https://rxsync.exemplo.com.br/contratar\n\n'
    || E'## As respostas\n### Quanto custa\n- id: R-001\n- resposta: {{preco:essencial.mensal}} por mês, ou {{preco:gestao.mensal}}\n\n'
    || E'## O que ela nunca diz\n- garante\n\n## Os modelos de mensagem\n### cobranca-atrasada\n- texto: TEXTO-DO-MODELO\n';
BEGIN
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'em_andamento', 'teste', 'teste', 'RXSync', true) RETURNING id INTO m;
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'avx', 'em_andamento', 'teste', 'teste', 'AVX', true) RETURNING id INTO ma;
  INSERT INTO ml.missoes (papel, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('orcamento', 'em_andamento', 'teste', 'teste', 'Jean', true) RETURNING id INTO mj;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (m, 'empresa', 'Clínica Inventada', '5511934560' || '982', h, 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (ma, 'empresa', 'Arquitetura Inventada', '5511934560' || '983', repeat('d', 64), 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO ka;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (mj, 'empresa', 'Madeireira Inventada', '5511934560' || '984', repeat('e', 64), 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO kj;
  INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas)
  VALUES ('rxsync', 'abc1234', arq, '{"essencial.mensal": 197, "gestao.mensal": 1297.9}', 1);

  -- Construído, mas desligado: nada muda.
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'rxsync.conhecimento'), 'construído e desligado';
  ASSERT (SELECT construido AND NOT ligado FROM ml.touch_points WHERE nome = 'avx.conhecimento'), 'o da AVX também';
  ASSERT ml.conhecimento_da_conversa(k) IS NULL, 'desligado, sem conhecimento';
  ASSERT ml.conferir_saida(k, 'custa R$ 999 na AVX')->>'motivo' = 'desligado', 'desligado, a saída não muda';

  -- Ligado: o arquivo da marca do contato, com os preços e sem os modelos de mensagem.
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.conhecimento';
  r := ml.conhecimento_da_conversa(k);
  ASSERT r->>'marca' = 'rxsync' AND (r->>'papel')::int = 4, 'a marca e o papel: ' || r::text;
  ASSERT strpos(r->>'texto', 'R$ 197 por mês') > 0 AND strpos(r->>'texto', 'R$ 1.297,90') > 0, 'os preços: ' || (r->>'texto');
  ASSERT strpos(r->>'texto', '{{') = 0, 'nenhum marcador';
  ASSERT strpos(r->>'texto', 'TEXTO-DO-MODELO') = 0 AND strpos(r->>'texto', 'O que ela nunca diz') > 0, 'sem os modelos, com o que ela nunca diz';
  ASSERT r->'manual' = 'null'::jsonb, 'no papel 4, o manual é o da missão';
  -- A AVX, desligada e sem arquivo, não recebe nada; o Jean nunca.
  ASSERT ml.conhecimento_da_conversa(ka) IS NULL, 'a AVX desligada';
  ASSERT ml.conhecimento_da_conversa(kj) IS NULL, 'o papel 1 nunca';
  -- O "tudo" da marca e o "parar tudo" desligam.
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'rxsync.tudo';
  ASSERT ml.conhecimento_da_conversa(k) IS NULL, 'o rxsync.tudo desligado';
  UPDATE ml.touch_points SET ligado = true WHERE nome = 'rxsync.tudo';

  -- A conferência de saída (trava 80).
  ASSERT (ml.conferir_saida(k, 'o Essencial sai por R$ 197 por mês')->>'ok')::boolean, 'o preço da tabela';
  ASSERT (ml.conferir_saida(k, 'fica R$1.297,90 no Gestão')->>'ok')::boolean, 'o preço com centavos';
  r := ml.conferir_saida(k, 'sai por R$ 150 por mês');
  ASSERT NOT (r->>'ok')::boolean AND r->'problemas' ? 'preco_fora_da_tabela', 'o preço inventado: ' || r::text;
  ASSERT ml.conferir_saida(k, 'fica 150 reais')->'problemas' ? 'preco_fora_da_tabela', 'o preço em reais por extenso';
  ASSERT (ml.conferir_saida(k, 'o link é https://rxsync.exemplo.com.br/contratar')->>'ok')::boolean, 'o link do arquivo';
  ASSERT (ml.conferir_saida(k, 'entra em rxsync.exemplo.com.br/contratar?plano=1.')->>'ok')::boolean, 'o link do arquivo com parâmetro';
  ASSERT ml.conferir_saida(k, 'entra em https://outro-site.exemplo.com/pagar')->'problemas' ? 'link_fora_do_arquivo', 'o link de fora';
  ASSERT ml.conferir_saida(k, 'o preço é {{preco:essencial.mensal}}')->'problemas' ? 'marcador', 'o marcador que sobrou';
  -- As iscas: a outra marca do Jean numa conversa da RXSync.
  ASSERT ml.conferir_saida(k, 'a AVX também faz automação')->'problemas' ? 'outra_marca', 'a isca da AVX';
  ASSERT (ml.conferir_saida(k, 'o Jean confirma com você')->>'ok')::boolean, 'o Jean não é outra marca';
  ASSERT (ml.conferir_saida(k, '')->>'ok')::boolean, 'a resposta vazia';

  -- A passagem do lead ao papel da marca (seção 2 do plano).
  UPDATE ml.contatos SET estado = 'lead' WHERE id = k;
  ASSERT (SELECT papel_negocio = 2 FROM ml.contatos WHERE id = k), 'o lead da RXSync passa ao papel 2';
  ASSERT (SELECT count(*) = 1 FROM ml.passagens_de_papel WHERE contato_id = k AND de = 4 AND para = 2), 'a passagem anotada';
  r := ml.conhecimento_da_conversa(k);
  ASSERT (r->>'papel')::int = 2, 'o papel 2 no conhecimento';
  UPDATE ml.contatos SET estado = 'lead' WHERE id = ka;
  ASSERT (SELECT papel_negocio = 4 FROM ml.contatos WHERE id = ka), 'na AVX desligada, o papel não muda';

  -- O interessado quente da RXSync (DEC-252): segue com a Maria e o link, sem pausar.
  r := ml.decidir_supervisao(k, NULL, '{"saida": "escalar", "tipo": "interessado_quente", "motivo": "quer contratar"}', ARRAY['interessado_quente', 'preco']);
  ASSERT r->>'caminho' = 'seguir' AND strpos(r->>'orientacao', 'link oficial') > 0, 'o interessado quente segue: ' || r::text;
  ASSERT (SELECT pausado_em IS NULL FROM ml.contatos WHERE id = k), 'nada pausa';
  ASSERT EXISTS (SELECT 1 FROM ml.diario WHERE resumo = 'interessado_quente_link'), 'o diário anota';
  -- Com o desconto junto, continua escalando.
  r := ml.decidir_supervisao(k, NULL, '{"saida": "escalar", "tipo": "interessado_quente"}', ARRAY['interessado_quente', 'desconto_ou_pagamento']);
  ASSERT r->>'caminho' IS DISTINCT FROM 'seguir', 'com o desconto, escala: ' || r::text;
END
$t$;
ROLLBACK;

-- Na AVX, o interessado quente continua escalando, mesmo com o conhecimento dela ligado (DEC-213).
BEGIN;
DO $t$
DECLARE r jsonb; ma bigint; ka bigint;
BEGIN
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'avx', 'em_andamento', 'teste', 'teste', 'AVX', true) RETURNING id INTO ma;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado)
  VALUES (ma, 'empresa', 'Arquitetura Inventada', '5511934560' || '985', repeat('f', 64), 'pesquisa', 'teste', 'teste', 'respondeu') RETURNING id INTO ka;
  UPDATE ml.touch_points SET ligado = true WHERE nome IN ('avx.conhecimento', 'rxsync.conhecimento');
  r := ml.decidir_supervisao(ka, NULL, '{"saida": "escalar", "tipo": "interessado_quente"}', ARRAY['interessado_quente']);
  ASSERT r->>'caminho' IS DISTINCT FROM 'seguir', 'na AVX, escala: ' || r::text;
END
$t$;
ROLLBACK;
