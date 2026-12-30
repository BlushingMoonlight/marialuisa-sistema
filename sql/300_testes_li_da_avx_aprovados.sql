-- 300_testes_li_da_avx_aprovados.sql — A versão aprovada dos testes de legítimo interesse da AVX (DEC-553; DEC-218).
-- O que é: a ml.testes_li ganha a data da aprovação do Jean (aprovado_em), e os nichos da prospecção da AVX ficam com a
--   versão e o documento que ele aprovou: design de interiores e construtoras (2026-12-v1), até aqui sem versão, e
--   escritórios de arquitetura (da 2026-12-v2 para a 2026-12-v3, a do documento desde a DEC-464).
-- Quem usa: a busca de leads (ml.leads_da_busca), que copia a versão para o registro de cada lead novo (LGPD, art. 37).
-- Pode rodar de novo: sim (ADD COLUMN IF NOT EXISTS; cada UPDATE só acha a linha ainda sem a versão nova).
-- Apaga dado: não. Muda dado: até três linhas da ml.testes_li, e nenhuma outra tabela.
-- Só registra: não liga, não solta, não retoma e não agenda nada. A versão não é condição de nenhuma trava desde a
--   DEC-418; a prospecção fria continua pausada até o Jean mandar (o teste testes/banco/300 confere).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

ALTER TABLE ml.testes_li ADD COLUMN IF NOT EXISTS aprovado_em date;
COMMENT ON COLUMN ml.testes_li.aprovado_em IS 'O dia em que o Jean aprovou a versão gravada (DEC-553); vazio quando a data só está no documento ou o nicho não tem teste. Não liga nem solta nada.';

-- Os dois testes que o Jean aprovou, com os textos da prospecção da AVX, em 22/12/2026 (saas-standards#88, item 24).
UPDATE ml.testes_li SET versao = '2026-12-v1', arquivo = 'docs/juridico/legitimo-interesse-design-de-interiores.md', aprovado_em = '2026-12-22'
WHERE nicho = 'escritorios_de_design_de_interiores' AND negocio = 'avx' AND versao IS NULL;
UPDATE ml.testes_li SET versao = '2026-12-v1', arquivo = 'docs/juridico/legitimo-interesse-construtoras.md', aprovado_em = '2026-12-22'
WHERE nicho = 'construtoras_e_incorporadoras' AND negocio = 'avx' AND versao IS NULL;

-- O de arquitetura: a versão do documento, aprovada em 17/12/2026 (DEC-464). O nicho antigo "arquitetura", só dos leads
-- antigos (DEC-462), fica na versão que valia para eles.
UPDATE ml.testes_li SET versao = '2026-12-v3', aprovado_em = '2026-12-17'
WHERE nicho = 'escritorios_de_arquitetura' AND negocio = 'avx' AND versao = '2026-12-v2';
