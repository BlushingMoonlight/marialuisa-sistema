-- Teste: o "trocar modelo" (sql/073; DEC-205, DEC-244; trava 63). O comando confere o papel, a empresa, o modelo com
-- preço, a reserva, o esforço, o conjunto de testes publicado e uma troca por vez, e nunca muda a tabela; o 73 pega a
-- troca com o conjunto, o manual e, na Revisora, as regras do juiz; o 06 só usa o modelo em teste naquela troca; a
-- tabela muda só com todos os casos certos; senão, fica o anterior; o Jean sabe só os números. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; t bigint; antes ml.modelos;
  conjunto text := '{"papel": "revisora", "casos": [{"id": "revisora-01"}, {"id": "revisora-02"}]}';
BEGIN
  SELECT * INTO antes FROM ml.modelos WHERE papel = 'revisora';
  -- As recusas do comando, cada uma com o motivo fixo.
  ASSERT ml.trocar_modelo('{"papel": "gerente", "empresa": "anthropic", "modelo": "claude-sonnet-5-5"}')->>'motivo' = 'papel_invalido', 'o papel';
  ASSERT ml.trocar_modelo('{"papel": "revisora", "empresa": "google", "modelo": "claude-sonnet-5-5"}')->>'motivo' = 'empresa_invalida', 'a empresa';
  ASSERT ml.trocar_modelo('{"papel": "revisora", "empresa": "anthropic", "modelo": "modelo-sem-preco"}')->>'motivo' = 'modelo_sem_preco', 'o preço';
  ASSERT ml.trocar_modelo('{"papel": "revisora", "empresa": "openai", "modelo": "gpt-6-luna"}')->>'motivo' = 'empresa_invalida', 'a OpenAI não escreve mais (DEC-687)';
  ASSERT ml.trocar_modelo('{"papel": "revisora", "empresa": "anthropic", "modelo": "gpt-6-luna"}')->>'motivo' = 'modelo_sem_preco', 'a empresa do modelo';
  ASSERT ml.trocar_modelo('{"papel": "revisora", "empresa": "anthropic", "modelo": "claude-sonnet-5-5", "reserva": "gpt-6-luna"}')->>'motivo' = 'reserva_sem_preco', 'a reserva da OpenAI';
  ASSERT ml.trocar_modelo('{"papel": "revisora", "empresa": "anthropic", "modelo": "claude-sonnet-5-5", "reserva": "claude-sonnet-5-5"}')->>'motivo' = 'reserva_sem_preco', 'a reserva igual ao modelo';
  ASSERT ml.trocar_modelo('{"papel": "revisora", "empresa": "anthropic", "modelo": "claude-sonnet-5-5", "esforco": "max"}')->>'motivo' = 'esforco_invalido', 'o esforço';
  ASSERT ml.trocar_modelo(jsonb_build_object('papel', 'revisora', 'empresa', antes.empresa, 'modelo', antes.modelo))->>'motivo' = 'nada_muda', 'nada muda';
  ASSERT ml.trocar_modelo('{"papel": "revisora", "empresa": "anthropic", "modelo": "claude-sonnet-5-5"}')->>'motivo' = 'sem_conjunto_de_testes', 'sem o conjunto';
  PERFORM ml.publicar_manual('testes_revisora', conjunto, repeat('a', 40));
  PERFORM ml.publicar_manual('testes_maria', '{"papel": "maria", "casos": [{"id": "maria-01"}]}', repeat('a', 40));
  PERFORM ml.publicar_manual('papel_revisora', 'Manual de teste.', repeat('a', 40));

  -- O pedido: anotado, sem mudar a tabela; um por vez.
  r := ml.trocar_modelo('{"papel": "revisora", "empresa": "anthropic", "modelo": "CLAUDE-SONNET-5-5", "esforco": "low"}');
  ASSERT (r->>'ok')::boolean, 'o pedido: ' || r::text;
  t := (r->>'troca')::bigint;
  ASSERT (SELECT reserva = antes.reserva AND estado = 'pedida' FROM ml.trocas_modelo WHERE id = t), 'a reserva de hoje fica';
  ASSERT (SELECT modelo = antes.modelo FROM ml.modelos WHERE papel = 'revisora'), 'o comando mudou a tabela';
  ASSERT ml.trocar_modelo('{"papel": "maria", "empresa": "anthropic", "modelo": "claude-opus-5-6"}')->>'motivo' = 'troca_em_andamento', 'duas trocas';
  ASSERT EXISTS (SELECT 1 FROM ml.comandos WHERE comando = 'trocar_modelo' AND feito), 'o comando anotado';

  -- Fora do teste, o 06 usa a tabela; com a reserva ligada, a troca da Anthropic espera.
  ASSERT ml.modelo_da_troca(t, 'revisora') IS NULL, 'o modelo em teste antes do teste';
  UPDATE ml.estado_geral SET ia_reserva = true;
  ASSERT ml.troca_para_testar() IS NULL, 'testou com a reserva';
  ASSERT (SELECT estado FROM ml.trocas_modelo WHERE id = t) = 'pedida', 'a troca com a reserva';
  UPDATE ml.estado_geral SET ia_reserva = false;
  r := ml.troca_para_testar();
  ASSERT (r->>'troca')::bigint = t AND r->>'modelo' = 'claude-sonnet-5-5' AND jsonb_array_length(r->'conjunto'->'casos') = 2 AND r->>'manual' = 'Manual de teste.', 'a troca para testar: ' || r::text;
  ASSERT ml.troca_para_testar() IS NULL, 'testou duas vezes';
  ASSERT ml.modelo_da_troca(t, 'revisora')->>'modelo' = 'claude-sonnet-5-5', 'o modelo em teste';
  ASSERT ml.modelo_da_troca(t, 'maria') IS NULL, 'o modelo em teste em outro papel';

  -- Um caso errado (ou que faltou): fica o anterior.
  r := ml.fechar_troca(t, '[{"id": "revisora-01", "ok": true}, {"id": "outro", "ok": true}]');
  ASSERT r->>'estado' = 'falhou' AND (r->>'passaram')::int = 1, 'a troca com caso faltando: ' || r::text;
  ASSERT (SELECT modelo = antes.modelo FROM ml.modelos WHERE papel = 'revisora'), 'a tabela mudou com caso errado';
  ASSERT (SELECT falharam = '["revisora-02"]' FROM ml.trocas_modelo WHERE id = t), 'os casos que falharam';
  ASSERT (SELECT detalhe FROM ml.trocas_a_avisar()) = 'troca ' || t || ' revisora falhou 1 de 2', 'o aviso da falha';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.trocas_a_avisar()), 'o aviso duas vezes';
  ASSERT ml.fechar_troca(t, '[]')->>'motivo' = 'troca_nao_testando', 'fechou duas vezes';

  -- A reserva respondeu: falha com o motivo, e o Jean sabe que não foi o modelo.
  t := (ml.trocar_modelo('{"papel": "revisora", "empresa": "anthropic", "modelo": "claude-sonnet-5-5"}')->>'troca')::bigint;
  PERFORM ml.troca_para_testar();
  -- O conjunto publicado no meio do teste não muda o que vale: fecha contra os casos lidos no começo.
  PERFORM ml.publicar_manual('testes_revisora', '{"papel": "revisora", "casos": [{"id": "revisora-01"}]}', repeat('a', 40));
  r := ml.fechar_troca(t, '[{"id": "revisora-01", "ok": true}]', 'respondeu_a_reserva');
  ASSERT r->>'estado' = 'falhou' AND (r->>'casos')::int = 2, 'o conjunto trocado no meio: ' || r::text;
  ASSERT (SELECT detalhe FROM ml.trocas_a_avisar()) = 'troca ' || t || ' revisora falhou 1 de 2 (respondeu_a_reserva)', 'o motivo da reserva';
  PERFORM ml.publicar_manual('testes_revisora', conjunto, repeat('a', 40));

  -- Todos os casos certos: a tabela muda, pelo Jean.
  t := (ml.trocar_modelo('{"papel": "revisora", "empresa": "anthropic", "modelo": "claude-sonnet-5-5"}')->>'troca')::bigint;
  PERFORM ml.troca_para_testar();
  r := ml.fechar_troca(t, '[{"id": "revisora-01", "ok": true}, {"id": "revisora-02", "ok": true}, {"id": "revisora-02", "ok": true}]');
  ASSERT r->>'estado' = 'passou' AND (r->>'passaram')::int = 2, 'a troca certa: ' || r::text;
  ASSERT (SELECT modelo = 'claude-sonnet-5-5' AND mudou_por = 'jean' FROM ml.modelos WHERE papel = 'revisora'), 'a tabela não mudou';
  ASSERT (SELECT detalhe FROM ml.trocas_a_avisar()) = 'troca ' || t || ' revisora passou 2 de 2', 'o aviso do passou';
  ASSERT ml.ler_estado()->'ultima_troca'->>'estado' = 'passou'
     AND ml.ler_estado()->'modelos' @> '[{"papel": "revisora", "modelo": "claude-sonnet-5-5"}]', 'a Ler estado sem a troca';

  -- Para o modelo que era a reserva: ela vira outro, e nunca fica igual ao modelo (DEC-687).
  ASSERT (SELECT reserva = 'claude-sonnet-5-6' FROM ml.modelos WHERE papel = 'revisora'), 'a reserva de antes';
  t := (ml.trocar_modelo('{"papel": "revisora", "empresa": "anthropic", "modelo": "claude-sonnet-5-6"}')->>'troca')::bigint;
  ASSERT (SELECT reserva = 'claude-sonnet-5-5' FROM ml.trocas_modelo WHERE id = t), 'a reserva não mudou com o modelo';
  PERFORM ml.troca_para_testar();
  PERFORM ml.fechar_troca(t, '[{"id": "revisora-01", "ok": true}, {"id": "revisora-02", "ok": true}]');
  ASSERT (SELECT modelo = 'claude-sonnet-5-6' AND reserva = 'claude-sonnet-5-5' FROM ml.modelos WHERE papel = 'revisora'), 'a troca com a reserva nova';

  -- A troca presa em testando por mais de 2 horas falha; o conjunto que não é JSON também.
  t := (ml.trocar_modelo('{"papel": "revisora", "empresa": "anthropic", "modelo": "claude-opus-5-5"}')->>'troca')::bigint;
  PERFORM ml.troca_para_testar();
  UPDATE ml.trocas_modelo SET testada_em = now() - interval '3 hours' WHERE id = t;
  ASSERT ml.troca_para_testar() IS NULL, 'testou a troca presa';
  ASSERT (SELECT estado = 'falhou' AND motivo = 'sem_resposta' FROM ml.trocas_modelo WHERE id = t), 'a troca presa';
  PERFORM ml.publicar_manual('testes_revisora', 'não é JSON', repeat('a', 40));
  t := (ml.trocar_modelo('{"papel": "revisora", "empresa": "anthropic", "modelo": "claude-opus-5-5"}')->>'troca')::bigint;
  ASSERT ml.troca_para_testar() IS NULL, 'testou o conjunto inválido';
  ASSERT (SELECT estado = 'falhou' AND motivo = 'conjunto_invalido' FROM ml.trocas_modelo WHERE id = t), 'o conjunto inválido';

  -- A troca que espera a reserva desligar por 3 dias falha e solta a vez.
  t := (ml.trocar_modelo('{"papel": "revisora", "empresa": "anthropic", "modelo": "claude-opus-5-5"}')->>'troca')::bigint;
  UPDATE ml.trocas_modelo SET pedida_em = now() - interval '4 days' WHERE id = t;
  UPDATE ml.estado_geral SET ia_reserva = true;
  ASSERT ml.troca_para_testar() IS NULL, 'testou com a reserva ligada';
  ASSERT (SELECT estado = 'falhou' AND motivo = 'reserva_ligada' FROM ml.trocas_modelo WHERE id = t), 'a troca parada pela reserva';
  UPDATE ml.estado_geral SET ia_reserva = false;

  -- A Revisora leva as regras do juiz.
  PERFORM ml.publicar_manual('testes_revisora', conjunto, repeat('a', 40));
  t := (ml.trocar_modelo('{"papel": "revisora", "empresa": "anthropic", "modelo": "claude-opus-5-5"}')->>'troca')::bigint;
  r := ml.troca_para_testar();
  ASSERT jsonb_typeof(r->'juiz'->'esquema') = 'object' AND jsonb_array_length(r->'juiz'->'regras') > 0, 'o juiz da Revisora';
END
$t$;
ROLLBACK;
