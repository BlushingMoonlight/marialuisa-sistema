-- 226_papel_mordomo.sql — O papel "mordomo" na tabela de modelos: o mordomo da demonstração do site da AVX (o workflow
-- 98) roda no Claude Haiku 5.5, e não mais no modelo da Maria (DEC-468; docs/fluxo/chat-site-avx.md, seção 1).
-- Quem usa: o 06, quando o 98 chama com o papel mordomo (a ml.modelo_do_papel e a ml.registrar_ia, de sempre).
-- Pode rodar de novo: sim. As restrições só são trocadas quando ainda não têm o mordomo, e a linha entra com
--   ON CONFLICT DO NOTHING (o que um PR depois mudar não volta).
-- Apaga dado: não.
--
-- O que é: o fluxo aprovado do chat do site (DEC-456) pôs o Sonnet na Maria e o Haiku no mordomo; o 98 chamava o 06
-- com o papel maria, e o mordomo saía no Sonnet. Aqui:
--   - a ml.modelos aceita o papel mordomo, com o Claude Haiku 5.5 (o modelo mais barato da tabela, o mesmo da
--     Pesquisadora e da Revisora), a reserva da OpenAI do mesmo porte (gpt-6-luna), o esforço baixo e sem Batch;
--   - o diário de bordo aceita o papel mordomo, para o gasto dele entrar no teto de verba de sempre (trava 62).
-- O que não muda: o mordomo não é um dos 6 papéis da empresa de agentes (DEC-204): não tem manual de papel nem conjunto
-- de testes, não entra no painel de TV e não muda pelo "trocar modelo" (a ml.trocar_modelo continua recusando
-- papel_invalido); o modelo dele só muda por um SQL novo, num PR travado. A fala curta (o teto de saída) fica no 06.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

DO $do$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'ml.modelos'::regclass AND conname = 'modelos_papel_check'
                   AND pg_get_constraintdef(oid) LIKE '%mordomo%') THEN
    ALTER TABLE ml.modelos DROP CONSTRAINT IF EXISTS modelos_papel_check;
    ALTER TABLE ml.modelos ADD CONSTRAINT modelos_papel_check
      CHECK (papel IN ('diretora', 'supervisora', 'pesquisadora', 'maria', 'revisora', 'analista', 'mordomo'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'ml.diario'::regclass AND conname = 'diario_papel_check'
                   AND pg_get_constraintdef(oid) LIKE '%mordomo%') THEN
    ALTER TABLE ml.diario DROP CONSTRAINT IF EXISTS diario_papel_check;
    ALTER TABLE ml.diario ADD CONSTRAINT diario_papel_check
      CHECK (papel IN ('diretora', 'supervisora', 'pesquisadora', 'maria', 'revisora', 'analista', 'n8n', 'mordomo'));
  END IF;
END
$do$;

COMMENT ON COLUMN ml.modelos.papel IS 'O papel: diretora, supervisora, pesquisadora, maria, revisora ou analista (DEC-204), ou o mordomo da demonstração do site da AVX (DEC-468, fora da empresa de agentes).';

INSERT INTO ml.modelos (papel, empresa, modelo, reserva, esforco, batch) VALUES
  ('mordomo', 'anthropic', 'claude-haiku-5-5', 'gpt-6-luna', 'low', false)
ON CONFLICT (papel) DO NOTHING;
