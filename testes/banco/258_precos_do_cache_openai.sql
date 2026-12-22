-- Dados inventados. Teste: os preços da OpenAI (sql/258; DEC-509, trava 62). A leitura do cache pelo preço da tabela, a
-- escrita a 1,25x a entrada, a entrada, a saída e o minuto do áudio como antes; as reservas continuam as mesmas.
BEGIN;
DO $t$
DECLARE v_preco jsonb := (SELECT precos FROM ml.ia_config WHERE id); d ml.diario;
BEGIN
  ASSERT v_preco -> 'gpt-6.2-sol' = '{"provedor": "openai", "entrada": 2, "saida": 10, "cache_leitura": 0.1}', 'o preço do Sol';
  ASSERT v_preco -> 'gpt-6-luna' = '{"provedor": "openai", "entrada": 0.1, "saida": 0.5, "cache_leitura": 0.01}', 'o preço do Luna';
  ASSERT ml.custo_da_resposta(v_preco -> 'gpt-6.2-sol', 1000000, 1000000, 1000000, 1000000) = 2 + 10 + 0.1 + 2.5, 'a conta do Sol';
  ASSERT ml.custo_da_resposta(v_preco -> 'gpt-6-luna', 1000000, 1000000, 1000000, 1000000) = 0.1 + 0.5 + 0.01 + 0.125, 'a conta do Luna';
  -- A linha do 06, com a leitura e a escrita à parte.
  PERFORM ml.registrar_ia('maria', 'chat', 'gpt-6.2-sol', 1000000::bigint, 0::bigint, 1000000::bigint, 1000000::bigint, 'ok', NULL::bigint, NULL::bigint, NULL::text);
  SELECT * INTO d FROM ml.diario WHERE operacao = 'chat' ORDER BY id DESC LIMIT 1;
  ASSERT d.custo_usd = 2 + 0.1 + 2.5 AND d.tokens_cache_escrita = 1000000, 'a linha do diário: ' || row_to_json(d)::text;
  -- O áudio: um minuto custa US$ 0,0045 e entra no diário.
  PERFORM ml.registrar_transcricao(60, NULL, 'ok');
  SELECT * INTO d FROM ml.diario WHERE operacao = 'transcrever' ORDER BY id DESC LIMIT 1;
  ASSERT d.custo_usd = 0.0045 AND d.modelo = 'gpt-transcribe', 'o minuto do áudio: ' || row_to_json(d)::text;
  -- As reservas: o Sol nos papéis do Sonnet e do Opus, o Luna nos do Haiku.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.modelos WHERE empresa = 'anthropic'
    AND reserva IS DISTINCT FROM CASE WHEN modelo LIKE 'claude-haiku-%' THEN 'gpt-6-luna' ELSE 'gpt-6.2-sol' END), 'uma reserva mudou';
END
$t$;
ROLLBACK;
