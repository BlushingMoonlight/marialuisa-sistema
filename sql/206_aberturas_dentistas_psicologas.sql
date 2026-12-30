-- 206_aberturas_dentistas_psicologas.sql — Os nichos "dentistas" e "psicólogas" ligados ao roteiro que o Jean aprovou e
-- que já saiu numa prospecção (DEC-442; completa a DEC-418, trava 126).
--
-- Quem usa: o 74 (a ml.bora_trabalhar acha o negócio do nicho na lista dos nichos), o 78 (a ml.lote_do_dia, pela
--   ml.abertura_do_nicho) e a busca da Diretora e da Analista (o termo).
-- Pode rodar de novo: sim. INSERT ... ON CONFLICT; o nicho que já está na lista só ganha o roteiro se ainda não tiver um.
--
-- O que é: em 16/12/2026, o "bora trabalhar" do Jean (dentistas e psicólogas, RXSync) foi recusado com
--   `nicho_sem_abertura`: os roteiros que ele aprovou e que saíram nas prospecções de 14/12/2026 têm outro nome de nicho
--   ("clínicas odontológicas" e "profissionais de saúde que atendem sozinhos"), e a cerca procura o nicho pela chave
--   (ml.testes_li ou um roteiro da RXSync de mesma chave). Aqui, cada nicho entra na lista dos nichos apontando para o
--   roteiro dele (ml.testes_li.roteiro_nicho, do sql/194). A abertura é a do roteiro, a mesma linha da ml.roteiros que
--   as missões usaram: nenhum texto é escrito nem copiado aqui, e nenhuma palavra muda.
--   - dentistas → o roteiro "clínicas odontológicas" (a prospecção dos dentistas);
--   - psicologas → o roteiro "profissionais de saúde que atendem sozinhos" (a prospecção das psicólogas).
--   Um nicho nunca pega a abertura de outro: cada um aponta para um roteiro só (trava 126).
--   Sem o roteiro no banco (o banco de teste, vazio), nada entra.
-- Muda dado: duas linhas na ml.testes_li. Nada é apagado.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

INSERT INTO ml.testes_li (nicho, negocio, termo, roteiro_nicho)
SELECT n.nicho, 'rxsync', n.termo, r.nicho
FROM (VALUES ('dentistas', 'dentistas', 'clínicas odontológicas'),
             ('psicologas', 'psicólogas', 'profissionais de saúde que atendem sozinhos')) n(nicho, termo, roteiro)
CROSS JOIN LATERAL (
  SELECT ro.nicho FROM ml.roteiros ro
  WHERE ro.negocio = 'rxsync' AND ml.chave_do_nicho(ro.nicho) = ml.chave_do_nicho(n.roteiro)
  ORDER BY ro.id DESC LIMIT 1
) r
ON CONFLICT (nicho) DO UPDATE SET roteiro_nicho = EXCLUDED.roteiro_nicho
  WHERE ml.testes_li.roteiro_nicho IS NULL AND ml.testes_li.negocio = 'rxsync';
