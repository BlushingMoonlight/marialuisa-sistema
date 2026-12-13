-- Teste: os parênteses na conferência da consulta livre e o tipo "consulta" na memória com o Jean (sql/189; DEC-404,
-- DEC-409; travas 100, 123). Dados inventados. A conferência recusa o ")" a mais que fechava o envelope do "Rodar a
-- consulta" do 56 antes do LIMIT 201 (também com o GROUP BY ... HAVING de fora) e o "(" que fica aberto; deixa passar os
-- parênteses equilibrados e os que ficam dentro de um texto entre aspas. A memória com o Jean aceita o tipo "consulta" e
-- não leva o texto dela à IA dos comandos.
BEGIN;
DO $t$
DECLARE
  r jsonb; q text; c jsonb;
  ruins text[] := ARRAY[
    -- O caso do revisor: fecha o envelope, junta a tabela com ela mesma e reabre para o envelope fechar.
    'select 1 as a from consulta.touch_points t1, consulta.touch_points t2) as q0) as r0, (select * from (select * from consulta.touch_points',
    -- O GROUP BY ... HAVING de fora do envelope, que não devolve linha.
    'select count(*) as n from consulta.touch_points) as q group by q.n having count(*) > 1000000 or (select 1 from (select 1 as x',
    'select count(*) from consulta.touch_points) as q, (select 1 as x',
    'select count(*) from consulta.touch_points where (ligado',
    'select count(*) from consulta.touch_points where ligado)',
    'select count(*) from consulta.touch_points where ((ligado)'];
  boas text[] := ARRAY[
    'select count(*) from consulta.touch_points where (ligado or not ligado) and ((nome <> ''x''))',
    'select count(*) from consulta.touch_points where nome <> '')'' and nome <> ''(('''];
BEGIN
  FOREACH q IN ARRAY ruins LOOP
    r := ml.conferir_consulta(q);
    ASSERT (r->>'ok')::boolean IS false, 'deixou passar: ' || q;
    ASSERT r->>'motivo' LIKE 'parênteses desequilibrados%', 'outro motivo (' || (r->>'motivo') || '): ' || q;
  END LOOP;
  FOREACH q IN ARRAY boas LOOP
    r := ml.conferir_consulta(q);
    ASSERT (r->>'ok')::boolean, 'recusou (' || COALESCE(r->>'motivo', '') || '): ' || q;
  END LOOP;

  -- O tipo "consulta" entra na memória com o Jean e, como a pesquisa, não leva o texto à IA dos comandos (trava 23).
  PERFORM ml.anotar_conversa_jean('maria', 'consulta', 'Resposta inventada de uma consulta: 3 contatos.', NULL);
  SELECT x INTO c FROM jsonb_array_elements(ml.conversa_com_jean(false)) x WHERE x->>'tipo' = 'consulta';
  ASSERT c IS NOT NULL, 'o tipo consulta não ficou na memória';
  ASSERT c->>'texto' IS NULL, 'o texto da consulta foi à IA dos comandos';
  SELECT x INTO c FROM jsonb_array_elements(ml.conversa_com_jean(true)) x WHERE x->>'tipo' = 'consulta';
  ASSERT c->>'texto' = 'Resposta inventada de uma consulta: 3 contatos.', 'a IA da leitura não recebeu o texto';
  BEGIN
    INSERT INTO ml.conversa_jean (quem, tipo, texto) VALUES ('maria', 'qualquer', 'x');
    ASSERT false, 'aceitou um tipo fora da lista';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
END
$t$;
ROLLBACK;
