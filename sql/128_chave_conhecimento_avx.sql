-- 128: a chave do conhecimento da AVX, agora do repositório do site (DEC-340).
-- O que é: o SHA-256 da chave nova do conhecimento da AVX (nunca a chave), só para `conhecimento`. Quem a usa é a Action
-- "Publicar na Maria" do repositório do site da AVX (avxautomacao), que manda o maria/conhecimento.md ao 91. O Jean
-- gerou a chave no Bitwarden e calculou o SHA-256 no terminal do Postgres; a chave nunca passou por conversa, PR ou
-- repositório e fica só no Bitwarden e no segredo do GitHub do avxautomacao. Não havia chave da AVX antes (a leitura do
-- Jean de 09/12/2026 deu 0 linhas): nenhuma chave antiga para dar o prazo de 7 dias, e nenhuma chave dos eventos da AVX
-- para revogar. A chave nova não pode eventos nem consulta.
-- Quem usa: o 91, pela ml.api_chave.
-- Pode rodar de novo: sim (ON CONFLICT DO NOTHING).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES
  ('avx', '0c7d19e08f0cb0f89c13ea3c837ab78aede50a4dcc39ffeb73663abaaee7e583', ARRAY['conhecimento'], 'avx conhecimento site 2026-12')
ON CONFLICT (chave_hash) DO NOTHING;
