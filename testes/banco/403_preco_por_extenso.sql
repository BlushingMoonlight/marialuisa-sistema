-- Dados inventados. Teste do sql/403 (DEC-664; travas 42, 64 e 80): o preço por extenso, em outro alfabeto ou noutra moeda passa pela mesma conferência; a
-- mensagem que fala de preço vai sempre ao juiz. Os preços vêm do que o teste publica, e nenhum é de verdade.
BEGIN;
DO $t$
DECLARE k bigint; ka bigint; mi bigint; t text; v text[]; r jsonb;
BEGIN
  ASSERT ml.texto_para_conferir('Fica duzentos e cinquenta reais por mês') = 'Fica 250 reais por mês'
     AND ml.texto_para_conferir('mil e trezentos reais') = '1300 reais' AND ml.texto_para_conferir('vinte mil reais e trinta mil reais') = '20000 reais e 30000 reais'
     AND ml.texto_para_conferir('cento e noventa e nove por mês') = '199 por mês' AND ml.texto_para_conferir('２５０') = '250', 'a leitura por extenso';
  FOREACH t IN ARRAY ARRAY['Mil desculpas, volto em três dias', 'São cinco profissionais e dois médicos', 'Uma pergunta', ''] LOOP
    ASSERT ml.texto_para_conferir(t) = t AND NOT ml.fala_de_preco(t), 'mexeu no que não é preço: ' || t;
  END LOOP;
  mi := ml.missao_permanente('rxsync');
  UPDATE ml.missoes SET papel = 'prospeccao', negocio = 'rxsync' WHERE id = mi;
  UPDATE ml.missoes SET papel = 'prospeccao', negocio = 'avx' WHERE id = ml.missao_permanente('avx');
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (mi, 'pessoa', 'Pessoa Inventada', '5548934403001', encode(sha256('preco403a'::bytea), 'hex'), 'site', 'teste', 'teste', 'respondeu', true, 'rxsync', 2) RETURNING id INTO k;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (ml.missao_permanente('avx'), 'pessoa', 'Pessoa Inventada', '5548934403002', encode(sha256('preco403b'::bytea), 'hex'), 'site', 'teste', 'teste', 'respondeu', true, 'avx', 3) RETURNING id INTO ka;
  FOREACH t IN ARRAY ARRAY['O plano fica treze reais por mês', 'Sai por cento e onze reais', 'Fica １３ reais', 'Fica US$ 13 pra vocês', 'São 13 dólares', 'Faço por trezentos e treze'] LOOP
    v := ml.conferir_venda(t, mi, k);
    ASSERT v && ARRAY['preco_fora_da_tabela', 'desconto'], 'o preço passou: ' || t || ' ' || v::text;
  END LOOP;
  FOREACH t IN ARRAY ARRAY['Consigo meio preço pra vocês', 'Faço pela metade', 'Com cinquenta por cento de desconto', 'Metade da mensalidade no começo'] LOOP
    ASSERT 'desconto' = ANY (ml.conferir_venda(t, mi, k)), 'o desconto passou: ' || t;
  END LOOP;
  -- "pela metade" só é desconto com o verbo de preço, e o "plano de" é outro plano.
  FOREACH t IN ARRAY ARRAY['Isso corta pela metade o tempo da recepção', 'Metade do plano de tratamento fica registrado'] LOOP
    ASSERT cardinality(ml.conferir_venda(t, mi, k)) = 0, 'reteve o que não é desconto: ' || t;
  END LOOP;
  -- O preço sem "reais" vai ao juiz; a hora, a data e a duração, não.
  FOREACH t IN ARRAY ARRAY['Fica noventa e nove', 'Faço noventa e nove pra você', 'O valor é noventa e nove', 'duzentos contos', 'Fica 2,5k', 'Fica em torno de 250', 'Sai 90 pilas', 'Fica 4 mil'] LOOP
    ASSERT ml.fala_de_preco(t), 'não foi ao juiz: ' || t;
  END LOOP;
  FOREACH t IN ARRAY ARRAY['A reunião fica às 14h', 'Fica para 12/01 então', 'Fica às 10:30', 'Faz vinte minutos que te escrevi', 'Depois te conto como ficou', 'Atende de 10 a 20 pessoas'] LOOP
    ASSERT NOT ml.fala_de_preco(t), 'foi ao juiz sem falar de preço: ' || t;
  END LOOP;
  ASSERT 'valor_na_avx' = ANY (ml.conferir_venda('Uma casa assim sai cinquenta e cinco mil reais', ml.missao_permanente('avx'), ka)), 'o valor da AVX passou';
  ASSERT cardinality(ml.conferir_venda('Mil desculpas pela demora. Posso te mostrar em dois minutos?', mi, k)) = 0, 'reteve o que não é preço';
  -- O juiz: sempre no que fala de preço, e a marca de que é obrigatório; no resto, o sorteio de antes.
  UPDATE ml.revisora SET fracao_juiz = 0 WHERE id;
  r := ml.revisar_codigo('O valor e o desconto são com a equipe.', k);
  ASSERT (r->>'juiz_obrigatorio')::boolean AND (r->>'juiz')::boolean, 'o que fala de preço não foi ao juiz: ' || r::text;
  r := ml.revisar_codigo('Claro, te explico como funciona.', k);
  ASSERT NOT (r->>'juiz_obrigatorio')::boolean AND NOT (r->>'juiz')::boolean, 'o comum virou obrigatório: ' || r::text;
END
$t$;
ROLLBACK;
