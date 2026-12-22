-- 303_falha_so_de_conexao.sql — A rotina do GitHub que só não conseguiu se conectar ao n8n avisa o Jean depois de horas, e não em 45
-- minutos (DEC-556; trava 167).
-- Quem usa: o 34 (ml.vigiar_acoes).
-- Pode rodar de novo: sim.
-- Apaga dado: não.
-- O que é: o 34 roda dentro do n8n; se ele lê a falha, o n8n está no ar. A falha só de conexão (o passo "Testar a conexão com o n8n"
--   nas 4 máquinas do GitHub) não pede ação do Jean: vira alarme só com 2 horas de falha seguida, e a cópia, que roda uma vez por
--   dia, com 26 (a do dia seguinte também falhou). O detalhe leva "conexao", para o texto próprio do 30. A outra falha não muda.
-- Função recriada a partir da última versão: vigiar_acoes (285).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION ml.vigiar_acoes(p_acoes jsonb)
RETURNS TABLE (evento text, detalhe text)
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Cada rotina, com a última rodada e, se falhou, desde quando falha, quantas seguidas e se todas foram só de conexão. Não voltou:
  -- 45 minutos ou mais de falha (só de conexão, 2 horas, ou 26 na cópia) e, no vigia e na conferência do ar (que rodam várias
  -- vezes por dia), 2 falhas seguidas ou mais. A volta só da que já foi avisada (o 30 abre e fecha o alarme).
  SELECT CASE WHEN x.ok = 'true' THEN 'acao_voltou' ELSE 'acao_falhou' END,
         x.nome || CASE WHEN x.ok = 'false' AND x.conexao THEN ' conexao' ELSE '' END
  FROM (SELECT i->>'nome' AS nome, i->>'ok' AS ok, i->>'desde' AS desde, i->>'seguidas' AS seguidas, COALESCE(i->>'conexao' = 'true', false) AS conexao
        FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_acoes) = 'array' THEN p_acoes ELSE '[]'::jsonb END) i) x
  WHERE x.nome IN ('backup', 'publicar', 'vigiar', 'no-ar')
    AND CASE WHEN x.ok = 'true' THEN EXISTS (SELECT 1 FROM ml.alarmes a WHERE a.chave = 'acao:' || x.nome AND a.voltou_em IS NULL)
             WHEN x.ok = 'false' AND x.desde ~ '^20[0-9]{2}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
               THEN x.desde::timestamptz <= now() - CASE WHEN NOT x.conexao THEN interval '45 minutes'
                                                         WHEN x.nome = 'backup' THEN interval '26 hours' ELSE interval '2 hours' END
                    AND (x.nome NOT IN ('vigiar', 'no-ar') OR COALESCE(x.seguidas, '') ~ '^([2-9]|[1-9][0-9]{1,3})$')
                    AND NOT EXISTS (SELECT 1 FROM ml.alarmes a WHERE a.chave = 'acao:' || x.nome AND a.voltou_em IS NULL)
             ELSE false END;
$fn$;
COMMENT ON FUNCTION ml.vigiar_acoes(jsonb) IS 'Workflow 34 (DEC-536, DEC-556): a cópia, a publicação, o vigia e a conferência do ar que falharam e não voltaram em 45 minutos (só pela conexão, em 2 horas; a cópia, em 26), e as que voltaram depois de avisadas.';

REVOKE ALL ON FUNCTION ml.vigiar_acoes(jsonb) FROM PUBLIC;
