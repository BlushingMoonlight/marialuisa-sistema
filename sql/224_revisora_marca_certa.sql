-- 224_revisora_marca_certa.sql — A Revisora com os casos da AVX: a regra marca_certa do juiz (DEC-463, trava 141).
-- O que é: uma regra dura nova na ml.revisora_regras (travada, trava 67), que o juiz da Revisora responde em toda
--   mensagem sorteada, das duas marcas: a mensagem fala só pela marca da conversa e nunca cita a outra marca (a RXSync
--   numa conversa da AVX, a AVX numa da RXSync, trava 82); na AVX, não promete atender uma cidade, prazo fora do Sul nem
--   parceria com outra empresa (docs/fluxo/prospeccao-avx.md, seção 7). O valor, o desconto e o claim fora da redação
--   fechada já são do código (ml.revisar_codigo: valor_na_avx, desconto, claim_proibido) e não mudam.
-- Quem usa: o 24 (ml.regras_do_juiz lê a tabela: a regra entra nas regras, nas duras e no esquema do juiz) e o 80, com o
--   conjunto testes/papeis/revisora.json.
-- Pode rodar de novo: sim (ON CONFLICT DO NOTHING; a ordem 12 é a próxima livre).
-- Apaga dado: não. Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

INSERT INTO ml.revisora_regras (regra, tipo, ordem, texto) VALUES
  ('marca_certa', 'dura', 12, 'Numa conversa da RXSync ou da AVX, a mensagem fala só pela marca desta conversa e nunca cita a outra: a RXSync numa conversa da AVX, a AVX numa da RXSync; na AVX, não promete cidade, prazo fora do Sul nem parceria com outra empresa. Fora delas (orçamento, secretária do Jean), sim.')
ON CONFLICT (regra) DO NOTHING;
