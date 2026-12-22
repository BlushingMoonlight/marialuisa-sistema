-- 257_modelos_5_6.sql — A geração 5.6 da Anthropic (DEC-508, travado; trava 63): o Sonnet 5.5 vira Sonnet 5.6 e o
-- Opus 5.5 vira Opus 5.6 em todo papel da tabela de modelos; a Haiku 5.5 fica (não há Haiku 5.6).
--
-- O que é: o preço dos dois modelos novos na ml.ia_config (a tabela de preços da Anthropic, conferida em 21/12/2026,
--   igual à da 5.5: o Opus 5.6 a US$ 4 a entrada, US$ 20 a saída e US$ 0,20 a leitura do cache; o Sonnet 5.6 a US$ 2,
--   US$ 10 e US$ 0,10; a escrita no cache, 1,25x a entrada, sai da conta da ml.custo_da_resposta, DEC-330), e a troca
--   na ml.modelos, com o esforço, a reserva, o Batch e o papel iguais. O preço da 5.5 fica: as respostas e os lotes do
--   Batch que ainda voltarem com a 5.5 continuam somados certos no teto (trava 62).
-- Quem usa: o 06 e os papéis da empresa leem o modelo pela ml.modelo_do_papel; o "trocar modelo" (ml.trocar_modelo)
--   passa a aceitar os modelos 5.6, que têm preço; a ml.somar_uso e a ml.registrar_ia(_lote) somam o gasto deles.
-- Pode rodar de novo: sim. O preço só entra se ainda não existe; a troca só pega a linha que ainda está na 5.5.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- O preço antes da troca: o gatilho ml.modelos_conferir recusa o modelo sem preço.
UPDATE ml.ia_config
SET precos = precos || '{"claude-opus-5-6": {"provedor": "claude", "entrada": 4, "saida": 20, "cache_leitura": 0.2}}'::jsonb
WHERE id AND NOT precos ? 'claude-opus-5-6';

UPDATE ml.ia_config
SET precos = precos || '{"claude-sonnet-5-6": {"provedor": "claude", "entrada": 2, "saida": 10, "cache_leitura": 0.1}}'::jsonb
WHERE id AND NOT precos ? 'claude-sonnet-5-6';

-- A troca: só o modelo muda; a reserva, o esforço e o Batch ficam. A Haiku (a Pesquisadora, a Revisora e o mordomo)
-- não entra.
UPDATE ml.modelos
SET modelo = CASE modelo WHEN 'claude-sonnet-5-5' THEN 'claude-sonnet-5-6' ELSE 'claude-opus-5-6' END,
    mudou_por = 'pr'
WHERE empresa = 'anthropic' AND modelo IN ('claude-sonnet-5-5', 'claude-opus-5-5');
