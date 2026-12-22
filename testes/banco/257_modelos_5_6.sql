-- Dados inventados. Teste: a geração 5.6 (sql/257; DEC-508, trava 63). Nenhum papel ficou no Sonnet 5.5 nem no Opus
-- 5.5; a Haiku 5.5 ficou; a reserva, o esforço e o Batch não mudaram; os preços da 5.6 iguais aos da 5.5 e os da 5.5
-- continuam (o Batch que volta com a 5.5 soma certo); o "trocar modelo" aceita a 5.6.
BEGIN;
DO $t$
DECLARE v_preco jsonb := (SELECT precos FROM ml.ia_config WHERE id); r jsonb;
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM ml.modelos WHERE modelo IN ('claude-sonnet-5-5', 'claude-opus-5-5')), 'ficou papel na 5.5';
  ASSERT (SELECT modelo FROM ml.modelos WHERE papel = 'maria') = 'claude-sonnet-5-6', 'a Maria';
  ASSERT (SELECT count(*) FROM ml.modelos WHERE modelo = 'claude-opus-5-6' AND papel IN ('diretora', 'supervisora', 'analista')) = 3, 'o Opus';
  ASSERT (SELECT count(*) FROM ml.modelos WHERE modelo = 'claude-haiku-5-5' AND papel IN ('pesquisadora', 'revisora', 'mordomo')) = 3, 'a Haiku ficou';
  ASSERT (SELECT batch AND esforco = 'medium' AND reserva = 'gpt-6.2-sol' FROM ml.modelos WHERE papel = 'diretora'), 'o resto da Diretora mudou';
  ASSERT (SELECT NOT batch AND esforco = 'low' AND reserva = 'gpt-6.2-sol' FROM ml.modelos WHERE papel = 'maria'), 'o resto da Maria mudou';
  ASSERT v_preco -> 'claude-opus-5-6' = v_preco -> 'claude-opus-5-5', 'o preço do Opus 5.6';
  ASSERT v_preco -> 'claude-sonnet-5-6' = v_preco -> 'claude-sonnet-5-5', 'o preço do Sonnet 5.6';
  -- A conta: 1 milhão de escrita no cache do Opus 5.6 custa 5 dólares (1,25x a entrada de 4).
  ASSERT ml.custo_da_resposta(v_preco -> 'claude-opus-5-6', 0, 0, 0, 1000000) = 5, 'a escrita no cache do Opus 5.6';
  ASSERT ml.custo_da_resposta(v_preco -> 'claude-sonnet-5-6', 1000000, 1000000, 1000000, 1000000) = 2 + 10 + 0.1 + 2.5, 'a conta do Sonnet 5.6';
  -- O "trocar modelo" aceita a 5.6 (tem preço): a recusa é outra, nunca modelo_sem_preco.
  r := ml.trocar_modelo('{"papel": "supervisora", "empresa": "anthropic", "modelo": "claude-sonnet-5-6"}');
  ASSERT COALESCE(r->>'motivo', '') <> 'modelo_sem_preco', 'o trocar modelo recusou a 5.6: ' || r::text;
END
$t$;
ROLLBACK;
