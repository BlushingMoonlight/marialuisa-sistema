-- Teste: o ml_leitura (o 18, a "Ler o manual") lê o detalhe das instruções do Projeto pela ml.ler_o_manual, uma seção
-- por vez, e não lê outro manual, a tabela dos manuais nem publica nada (DEC-334, travas 9 e 11). Roda como o
-- ml_leitura. Dados inventados (os do 90_dados_para_leitura.sql).
DO $t$
DECLARE r jsonb;
BEGIN
  -- Sem a seção: a lista dos títulos, sem o cabeçalho.
  r := ml.ler_o_manual(NULL);
  ASSERT (r->>'ok')::boolean AND jsonb_array_length(r->'secoes') = 4, 'a lista das seções: ' || left(r::text, 300);
  ASSERT r->'secoes'->>0 = '1. O briefing, antes de tudo', 'o primeiro título';
  ASSERT ml.ler_o_manual('  ')->'secoes' IS NOT NULL, 'o vazio não deu a lista';
  -- Pelo número: o 1 não pega o 11, o 4.1 e o "10." com o ponto.
  r := ml.ler_o_manual('1');
  ASSERT r->>'secao' = '1. O briefing, antes de tudo' AND r->>'texto' LIKE '## 1. O briefing%Pergunte só o que falta.', 'a seção 1: ' || left(r::text, 300);
  ASSERT r->>'texto' NOT LIKE '%4.1%', 'a seção 1 levou a seguinte';
  ASSERT ml.ler_o_manual('11')->>'secao' = '11. A secretária', 'a seção 11';
  ASSERT ml.ler_o_manual('4.1')->>'secao' = '4.1 Os comandos do dia a dia', 'a seção 4.1';
  ASSERT ml.ler_o_manual('10.')->>'secao' = '10. A prospecção', 'a seção 10 com o ponto';
  -- Por um pedaço do título, sem diferença de maiúscula.
  ASSERT ml.ler_o_manual('A PROSPECÇÃO')->>'texto' LIKE '%A pesquisa do nicho.%', 'pelo título';
  -- O inteiro, com "tudo".
  ASSERT ml.ler_o_manual('tudo')->>'texto' LIKE '# O detalhe%O recado.%', 'o detalhe inteiro';
  -- O que não existe, e o pedido longo demais.
  r := ml.ler_o_manual('teste_outro_manual');
  ASSERT r->>'motivo' = 'secao_nao_achada' AND r::text NOT LIKE '%Texto que a leitura não mostra%', 'leu outro manual: ' || left(r::text, 300);
  ASSERT ml.ler_o_manual(repeat('x', 200))->>'motivo' = 'secao_invalida', 'o pedido longo';
  -- Nada além disso: nem a ler_manual (qualquer manual), nem a tabela, nem publicar.
  BEGIN PERFORM ml.ler_manual('teste_outro_manual'); ASSERT false, 'o ml_leitura leu um manual pela ler_manual';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM 1 FROM ml.manuais LIMIT 1; ASSERT false, 'o ml_leitura leu ml.manuais';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM ml.publicar_manual('projeto_detalhe', 'x', repeat('b', 40)); ASSERT false, 'o ml_leitura publicou um manual';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END
$t$;
