-- Dados inventados. Teste do sql/318 (DEC-573; trava 42): o preço de tabela é só o que a RXSync publicou. Mudou a tabela, o preço velho não
-- passa; sem publicação, nenhum preço passa, a resposta pronta de preço some e o manual não leva valor; o que o Jean combinou continua valendo.
BEGIN;
DO $t$
DECLARE mi bigint; k bigint; ro bigint; v text; r jsonb;
BEGIN
  -- Uma tabela inventada, diferente da de hoje.
  UPDATE ml.conhecimento SET atual = false WHERE atual;
  INSERT INTO ml.conhecimento (marca, commit_git, arquivo, precos, respostas, fatos) SELECT 'rxsync', 'abc3181', 'inventado',
    '{"essencial.mensal": 317, "essencial.parcelado": 285.5, "gestao.mensal": 641, "implantacao": 1050}', 0, c.fatos FROM ml.conhecimento c WHERE c.commit_git = 'abc3180';
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a, abertura_b, objecoes, quando_chamar, pesquisa, motivo)
  VALUES ('rxsync', 'nicho 318', 1, 'Oi, quer testar?', 'Oi, quer testar? Depois é R$ 299 por mês', 'nada', 'sempre', 't', 't') RETURNING id INTO ro;
  INSERT INTO ml.missoes (papel, negocio, marca, objetivo, publico, em_nome_de, aprovar_antes, estado, roteiro_id)
  VALUES ('prospeccao', 'rxsync', 'rxsync', 'clinicas do 318', 'clinicas', 'a RXSync', false, 'em_andamento', ro) RETURNING id INTO mi;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero_hmac, marca, origem, origem_detalhe, base_legal, estado)
  VALUES (mi, 'empresa', 'Clínica Inventada 318', encode(sha256('teste318'::bytea), 'hex'), 'rxsync', 'pesquisa', 't', 't', 'respondeu') RETURNING id INTO k;
  PERFORM ml.publicar_manual('negocio_rxsync', 'O Essencial é {{preco:essencial.mensal}} por mês e o anual à vista, {{preco:essencial.avista}}.', repeat('a', 40));

  FOREACH v IN ARRAY ARRAY['O Essencial é R$ 317 por mês', 'No anual fica 12x de R$ 285,50', 'O anual dá R$ 3.426 no total', 'A implantação é R$ 1.050'] LOOP
    ASSERT ml.conferir_venda(v, mi, k) = '{}' AND ml.conferir_venda(v, mi, NULL) = '{}', 'barrou o publicado: ' || v;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['O Essencial é R$ 299 por mês', 'O Gestão é R$ 599 por mês', 'Fica 12x de R$ 269,10', 'A implantação é R$ 999', 'Depois é R$ 299 por mês, sem fidelidade'] LOOP
    ASSERT ml.conferir_venda(v, mi, k) @> ARRAY['preco_fora_da_tabela'] AND ml.conferir_venda(v, mi, NULL) @> ARRAY['preco_fora_da_tabela'], 'o preço velho passou: ' || v;
  END LOOP;
  ASSERT ml.valores_fora_da_tabela('Fica R$ 299 por mês', k) = '{299}' AND ml.valores_fora_da_tabela('Fica R$ 317 por mês', k) = '{}', 'a oferta fora da tabela';
  ASSERT ml.fatos_da_marca('rxsync')->>'preco' ~ 'R\$ 317 por mês.*R\$ 641', 'a resposta pronta';
  ASSERT ml.ler_manual('negocio_rxsync') = 'O Essencial é R$ 317 por mês e o anual à vista, (sem valor agora, veja com a equipe).', ml.ler_manual('negocio_rxsync');

  -- Sem publicação: nenhum preço, e nenhum erro.
  UPDATE ml.conhecimento SET atual = false WHERE atual;
  FOREACH v IN ARRAY ARRAY['O Essencial é R$ 317 por mês', 'O Essencial é R$ 299 por mês', 'O Gestão fica 599'] LOOP
    ASSERT ml.conferir_venda(v, mi, k) @> ARRAY['preco_fora_da_tabela'], 'sem publicação, passou: ' || v;
  END LOOP;
  ASSERT ml.conferir_venda('São 7 dias grátis, sem cartão. Quer testar?', mi, k) = '{}', 'sem publicação, barrou o que não é preço';
  ASSERT ml.fatos_da_marca('rxsync') = '{}' AND ml.fatos_da_marca('avx') = '{}', 'os fatos sem publicação (DEC-631)';
  ASSERT ml.ler_manual('negocio_rxsync') !~ 'R\$|\{\{', 'o manual sem publicação: ' || ml.ler_manual('negocio_rxsync');
  -- O que o Jean combinou com este contato vale do mesmo jeito.
  r := ml.comando_preco_combinado(jsonb_build_object('acao', 'preco_combinado', 'contato_id', k::text, 'valor', '250', 'plano', 'gestao', 'inclui', 'tudo do Gestão'));
  ASSERT (r->>'ok')::boolean AND ml.conferir_venda('Pra vocês fica R$ 250 por mês', mi, k) = '{}', 'o combinado sem publicação: ' || r::text;
END
$t$;
ROLLBACK;
