-- Dados inventados. Teste do sql/405 (DEC-665; trava 42): o dia de uma data não é preço, e o preço com barra continua retido.
BEGIN;
DO $t$
DECLARE k bigint; mi bigint; t text; v text[];
BEGIN
  mi := ml.missao_permanente('rxsync');
  UPDATE ml.missoes SET papel = 'prospeccao', negocio = 'rxsync' WHERE id = mi;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, estado, ativo, marca, papel_negocio)
  VALUES (mi, 'pessoa', 'Pessoa Inventada', '5548934405001', encode(sha256('preco405a'::bytea), 'hex'), 'site', 'teste', 'teste', 'respondeu', true, 'rxsync', 2) RETURNING id INTO k;
  FOREACH t IN ARRAY ARRAY['Fica para 12/01', 'A reunião fica para 12/01/2027, pode ser?', 'Deixo para 05/02 então'] LOOP
    v := ml.conferir_venda(t, mi, k);
    ASSERT cardinality(v) = 0, 'a data virou preço: ' || t || ' ' || v::text;
  END LOOP;
  FOREACH t IN ARRAY ARRAY['Fica 99/mês', 'Fica R$ 13/12', 'Fica R$13/mês', 'Até 12/01 fica 13 reais'] LOOP
    ASSERT 'preco_fora_da_tabela' = ANY (ml.conferir_venda(t, mi, k)), 'o preço com barra passou: ' || t;
  END LOOP;
END
$t$;
ROLLBACK;
