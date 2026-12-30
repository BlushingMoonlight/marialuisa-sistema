-- 258_precos_do_cache_openai.sql — O preço da leitura do cache nos dois modelos da OpenAI (DEC-509, travado; trava 62).
--
-- O que é: a ml.ia_config contava a leitura do cache do gpt-6.2-sol e do gpt-6-luna pelo preço cheio da entrada. O da
--   tabela da OpenAI (conferida em 21/12/2026), por milhão de tokens: US$ 0,10 no gpt-6.2-sol e US$ 0,01 no gpt-6-luna.
--   A escrita no cache, 1,25x a entrada, já sai da ml.custo_da_resposta (DEC-330); o 06 passa a mandar os tokens dela.
--   Os modelos não mudam (já são os atuais), nem o preço do gpt-transcribe (US$ 0,0045 o minuto, sql/068).
-- Quem usa: a ml.somar_uso e a ml.registrar_ia, chamadas pelo 06 quando a OpenAI responde; o teto do dia e o do mês.
-- Pode rodar de novo: sim. Só muda o preço que ainda é o antigo.
-- Apaga dado: não. O gasto já gravado no diário não é refeito.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

UPDATE ml.ia_config
SET precos = jsonb_set(precos, '{gpt-6.2-sol,cache_leitura}', '0.1'::jsonb)
WHERE id AND (precos #>> '{gpt-6.2-sol,cache_leitura}')::numeric = 2;

UPDATE ml.ia_config
SET precos = jsonb_set(precos, '{gpt-6-luna,cache_leitura}', '0.01'::jsonb)
WHERE id AND (precos #>> '{gpt-6-luna,cache_leitura}')::numeric = 0.1;
