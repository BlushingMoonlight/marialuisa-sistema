-- Teste: o ml_leitura (o 18, a "Ler estado") lê o resumo e, com o "completo", o estado inteiro, pela
-- ml.ler_estado_do_projeto, e não roda as partes dela por fora (DEC-489, trava 9). Roda como o ml_leitura. Dados
-- inventados (os do 90_dados_para_leitura.sql).
DO $t$
DECLARE r jsonb;
BEGIN
  r := ml.ler_estado_do_projeto(NULL);
  ASSERT r->>'leitura' = 'resumo' AND r ? 'missoes_abertas' AND r ? 'escaladas' AND r ? 'gasto', 'o resumo: ' || left(r::text, 300);
  ASSERT r::text NOT LIKE '%3456-0301%' AND r::text NOT LIKE '%' || '5511' || '34560301' || '%', 'o resumo trouxe o telefone inteiro';
  r := ml.ler_estado_do_projeto('completo');
  ASSERT r ? 'missoes' AND r ? 'conversas' AND r ? 'empresa', 'o completo: ' || left(r::text, 300);
  BEGIN PERFORM ml.ler_estado_resumo(); ASSERT false, 'o ml_leitura rodou a ml.ler_estado_resumo por fora';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM ml.escaladas_para_o_projeto(10); ASSERT false, 'o ml_leitura rodou a ml.escaladas_para_o_projeto por fora';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END
$t$;
