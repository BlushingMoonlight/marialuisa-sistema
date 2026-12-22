-- Dados inventados. Teste: o sql/286 (DEC-523; trava 42): o que é oferta do Jean e o que é prazo a confirmar.
BEGIN;
DO $t$
DECLARE v text; mi bigint; k bigint;
BEGIN
  INSERT INTO ml.missoes (papel, negocio, marca, objetivo, publico, em_nome_de, aprovar_antes, estado)
  VALUES ('prospeccao', 'rxsync', 'rxsync', 'clinicas do 286', 'clinicas', 'a RXSync', false, 'em_andamento') RETURNING id INTO mi;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero_hmac, marca, origem, origem_detalhe, base_legal, estado)
  VALUES (mi, 'empresa', 'Clínica Inventada', encode(sha256('teste286'::bytea), 'hex'), 'rxsync', 'pesquisa', 't', 't', 'respondeu') RETURNING id INTO k;
  FOREACH v IN ARRAY ARRAY['Pra sua clínica fica R$ 250', 'Na sua clínica fica R$ 250 por mês', 'Para a clínica fica R$ 250', 'Pra clínica sai por R$ 250', 'Sem multa fica R$ 250', 'Fica R$ 250, sem multa'] LOOP
    ASSERT ml.valores_fora_da_tabela(v, k) = '{250}', 'a oferta não foi vista: ' || v || ' ' || ml.valores_fora_da_tabela(v, k)::text;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['A concorrente faz por R$ 180', 'Um implante sai por R$ 2.000', 'O aluguel de vocês fica R$ 4.000', 'A multa fica R$ 500', 'A clínica cobra R$ 350 por mês do convênio',
      'Uma secretária custa uns R$ 3.000', 'O anúncio de vocês fica R$ 400'] LOOP
    ASSERT ml.valores_fora_da_tabela(v, k) = '{}', 'contou como oferta: ' || v || ' ' || ml.valores_fora_da_tabela(v, k)::text;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['Fica R$ 250 no mês que vem', 'Fica R$ 250 na semana que vem', 'No Natal fica R$ 250', 'Fica R$ 250 só na Black Friday', 'Fica R$ 250, garanto só agora', 'No trimestre fica R$ 250'] LOOP
    ASSERT ml.validade_no_texto(v, '2026-12-22') IS NULL AND ml.fala_de_prazo(v), 'o prazo a confirmar não foi visto: ' || v;
  END LOOP;
  FOREACH v IN ARRAY ARRAY['Fica R$ 250 por mês', 'De 14/01 até a volta do Carnaval fica R$ 250', 'De 08/03 até 26/03 fica R$ 250 o período todo'] LOOP
    ASSERT NOT ml.fala_de_prazo(v), 'viu prazo onde não há: ' || v;
  END LOOP;
END
$t$;
ROLLBACK;
