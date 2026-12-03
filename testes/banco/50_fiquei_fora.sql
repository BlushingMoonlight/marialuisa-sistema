-- Teste: ela percebe, na volta, que ficou fora do ar (DEC-172). A primeira rodada e a rodada de minuto em minuto não
-- avisam; 15 minutos ou mais sem rodar avisam, uma vez, com o começo e o fim. Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb;
BEGIN
  DELETE FROM ml.estado_workflows WHERE workflow = 22;
  ASSERT ml.ver_se_fiquei_fora()->>'avisar' = 'false', 'a primeira rodada avisou';
  UPDATE ml.estado_workflows SET atualizado_em = now() - interval '2 minutes' WHERE workflow = 22 AND chave = 'ultima_rodada';
  ASSERT ml.ver_se_fiquei_fora()->>'avisar' = 'false', 'a rodada normal avisou';
  UPDATE ml.estado_workflows SET atualizado_em = now() - interval '85 minutes' WHERE workflow = 22 AND chave = 'ultima_rodada';
  r := ml.ver_se_fiquei_fora();
  ASSERT r->>'avisar' = 'true' AND r->>'de' ~ '^[0-9]{1,2}h[0-9]{2}$' AND r->>'ate' ~ '^[0-9]{1,2}h[0-9]{2}$' AND r ? 'na_fila', 'o buraco: ' || r::text;
  ASSERT r->>'de' = to_char((now() - interval '85 minutes') AT TIME ZONE 'America/Sao_Paulo', 'FMHH24"h"MI'), 'o começo em Brasília: ' || r::text;
  -- Avisa uma vez: a rodada seguinte já é normal.
  ASSERT r->>'desde' ~ '^[0-9]{1,2}$' AND (r->>'dias')::int >= 0, 'o dia: ' || r::text;
  ASSERT ml.ver_se_fiquei_fora()->>'avisar' = 'false', 'avisou duas vezes';
END
$t$;
ROLLBACK;
