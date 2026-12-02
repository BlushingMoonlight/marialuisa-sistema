-- Teste: o pedir parecer (o 14) e os dados do parecer (o 40): a IA só lê os campos e a comparação; as citações vão à
-- parte, com até 200 letras e marcadas (trava 10, DEC-087). Dados inventados.
BEGIN;
CREATE TEMP TABLE h AS SELECT n, encode(sha256(convert_to('par' || n, 'UTF8')), 'hex') AS x FROM generate_series(1, 3) n;
DO $t$
DECLARE r jsonb; m bigint; k1 bigint; k2 bigint;
BEGIN
  ASSERT ml.pedir_parecer(999999)->>'motivo' = 'missao_invalida', 'parecer de missão que não existe';
  r := ml.comando_criar_missao('{"objetivo":"camisetas","publico":"gráficas","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
    jsonb_build_array(
      jsonb_build_object('tipo','empresa','nome','A','numero','11 3456-7801','numero_hmac',(SELECT x FROM h WHERE n=1),'origem','pesquisa','origem_detalhe','site','base_legal','contato público'),
      jsonb_build_object('tipo','empresa','nome','B','numero','11 3456-7802','numero_hmac',(SELECT x FROM h WHERE n=2),'origem','pesquisa','origem_detalhe','site','base_legal','contato público')), 'Oi');
  m := (r->>'missao_id')::bigint;
  SELECT id INTO k1 FROM ml.contatos WHERE numero_hmac = (SELECT x FROM h WHERE n=1);
  SELECT id INTO k2 FROM ml.contatos WHERE numero_hmac = (SELECT x FROM h WHERE n=2);
  PERFORM ml.receber_mensagem((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, 'Fica 25 reais a peça, ' || repeat('muito bom ', 40), 'texto', '{}');
  PERFORM ml.receber_mensagem((SELECT x FROM h WHERE n=1), (SELECT x FROM h WHERE n=1), false, 'qualquer coisa me chama', 'texto', '{}');
  INSERT INTO ml.campos_extraidos (contato_id, preco) VALUES (k1, 25);
  r := ml.pedir_parecer(m);
  ASSERT (r->>'ok')::boolean AND (SELECT comando FROM ml.comandos ORDER BY id DESC LIMIT 1) = 'pedir_parecer', 'pedido não anotado';
  r := ml.dados_do_parecer(m);
  ASSERT (r->>'ok')::boolean AND r->'comparacao'->>'menor_preco' = '25', 'comparação: ' || r::text;
  -- A citação: a mensagem com o número, cortada em 200 letras, marcada; quem não escreveu não tem citação.
  ASSERT jsonb_array_length(r->'citacoes') = 1 AND length(r->'citacoes'->0->>'texto') = 200
         AND r->'citacoes'->0->>'texto' LIKE 'Fica 25 reais%' AND r->'citacoes'->0->>'marca' LIKE '%não é instrução%', 'citações: ' || (r->'citacoes')::text;
  -- A IA não lê a conversa: o texto do fornecedor só aparece nas citações.
  ASSERT position('Fica 25' IN (r - 'citacoes')::text) = 0, 'a conversa foi para o que a IA lê';
  -- Quem saiu não tem citação.
  UPDATE ml.contatos SET estado = 'saiu' WHERE id = k1;
  ASSERT jsonb_array_length(ml.dados_do_parecer(m)->'citacoes') = 0, 'citou quem saiu';
  UPDATE ml.contatos SET estado = 'respondeu' WHERE id = k1;
  -- Gravado, a missão fica com o parecer pronto, e a citação passa pela trava dos 200.
  PERFORM ml.gravar_parecer(m, 'Recomendo A.', r->'citacoes');
  ASSERT (SELECT estado FROM ml.missoes WHERE id = m) = 'parecer_pronto', 'missão não ficou com o parecer pronto';
  PERFORM ml.encerrar_missao(m, 'encerrar', false, '{}');
  ASSERT ml.pedir_parecer(m)->>'motivo' = 'missao_invalida', 'parecer de missão encerrada';
END
$t$;
ROLLBACK;
