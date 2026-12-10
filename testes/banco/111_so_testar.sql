-- Teste: o "só testar" (sql/106; DEC-303; trava 63). Pelo mesmo comando "trocar modelo", o Jean pede o teste do modelo
-- que o papel já usa: só o papel conta, o 80 roda o conjunto como numa troca, e a tabela de modelos nunca muda, passe ou
-- falhe; o aviso é o da troca com "teste" no fim (passou ou falhou, pelo WhatsApp e também por e-mail, DEC-341;
-- DEC-301); a "Ler estado" diz que foi só teste. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; t bigint; antes ml.modelos; depois ml.modelos;
  conjunto text := '{"papel": "supervisora", "casos": [{"id": "supervisora-01"}, {"id": "supervisora-02"}]}';
BEGIN
  SELECT * INTO antes FROM ml.modelos WHERE papel = 'supervisora';
  UPDATE ml.estado_geral SET ia_reserva = false;  -- com a reserva ligada, o teste da Anthropic espera, como a troca
  -- As recusas: a ação desconhecida, o papel, o conjunto e uma troca por vez.
  ASSERT ml.trocar_modelo('{"papel": "supervisora", "acao": "apagar"}')->>'motivo' = 'acao_invalida', 'a ação';
  ASSERT ml.trocar_modelo('{"papel": "gerente", "acao": "so_testar"}')->>'motivo' = 'papel_invalido', 'o papel';
  ASSERT ml.trocar_modelo('{"papel": "supervisora", "acao": "so_testar"}')->>'motivo' = 'sem_conjunto_de_testes', 'sem o conjunto';
  PERFORM ml.publicar_manual('testes_supervisora', conjunto, repeat('a', 40));
  PERFORM ml.publicar_manual('papel_supervisora', 'Manual de teste.', repeat('a', 40));

  -- O pedido: o modelo de hoje, sem olhar o que veio no pedido; o "nada_muda" não vale aqui.
  r := ml.trocar_modelo('{"papel": "supervisora", "acao": "so_testar", "empresa": "openai", "modelo": "gpt-6-luna", "esforco": "high"}');
  ASSERT (r->>'ok')::boolean AND (r->>'so_testar')::boolean AND r->>'modelo' = antes.modelo, 'o pedido: ' || r::text;
  t := (r->>'troca')::bigint;
  ASSERT (SELECT so_testar AND empresa = antes.empresa AND modelo = antes.modelo AND reserva IS NOT DISTINCT FROM antes.reserva
          AND esforco = antes.esforco FROM ml.trocas_modelo WHERE id = t), 'o teste não é o modelo de hoje';
  ASSERT ml.trocar_modelo('{"papel": "supervisora", "acao": "so_testar"}')->>'motivo' = 'troca_em_andamento', 'dois testes';
  ASSERT ml.trocar_modelo('{"papel": "supervisora", "empresa": "anthropic", "modelo": "claude-haiku-5-5"}')->>'motivo' = 'troca_em_andamento', 'teste e troca';
  ASSERT EXISTS (SELECT 1 FROM ml.comandos WHERE comando = 'trocar_modelo' AND feito), 'o comando anotado';

  -- O 80 roda como numa troca; o 06 usa o modelo de hoje.
  r := ml.troca_para_testar();
  ASSERT (r->>'troca')::bigint = t AND r->>'modelo' = antes.modelo, 'o teste para rodar: ' || r::text;
  ASSERT ml.modelo_da_troca(t, 'supervisora')->>'modelo' = antes.modelo, 'o modelo em teste';

  -- Falhou: nada muda, e o aviso vai por e-mail.
  r := ml.fechar_troca(t, '[{"id": "supervisora-01", "ok": true}]');
  ASSERT r->>'estado' = 'falhou' AND (r->>'passaram')::int = 1, 'o teste que falhou: ' || r::text;
  SELECT * INTO depois FROM ml.modelos WHERE papel = 'supervisora';
  ASSERT depois IS NOT DISTINCT FROM antes, 'a tabela mudou no teste que falhou';
  r := to_jsonb((SELECT detalhe FROM ml.trocas_a_avisar()));
  ASSERT r #>> '{}' = 'troca ' || t || ' supervisora falhou 1 de 2 teste', 'o aviso da falha: ' || r::text;
  ASSERT ml.canal_do_aviso('troca_modelo', r #>> '{}') = ml.canal_do_aviso() AND ml.aviso_nos_dois('troca_modelo', r #>> '{}'), 'o teste que falhou saiu dos dois canais (DEC-341)';
  ASSERT ml.aviso_nos_dois('troca_modelo', 'troca 9 maria falhou 0 de 6 (sem_resposta) teste'), 'o motivo e o teste';

  -- Passou: nada muda, nem quem mudou nem quando, e o aviso vai pelo WhatsApp com o número no ar.
  PERFORM ml.marcar_numero(true);
  t := (ml.trocar_modelo('{"papel": "supervisora", "acao": "so_testar"}')->>'troca')::bigint;
  PERFORM ml.troca_para_testar();
  r := ml.fechar_troca(t, '[{"id": "supervisora-01", "ok": true}, {"id": "supervisora-02", "ok": true}]');
  ASSERT r->>'estado' = 'passou' AND (r->>'passaram')::int = 2, 'o teste que passou: ' || r::text;
  SELECT * INTO depois FROM ml.modelos WHERE papel = 'supervisora';
  ASSERT depois IS NOT DISTINCT FROM antes, 'a tabela mudou no teste que passou';
  r := to_jsonb((SELECT detalhe FROM ml.trocas_a_avisar()));
  ASSERT r #>> '{}' = 'troca ' || t || ' supervisora passou 2 de 2 teste', 'o aviso do passou: ' || r::text;
  ASSERT ml.canal_do_aviso('troca_modelo', r #>> '{}') = 'whatsapp', 'o teste que passou saiu do WhatsApp';
  ASSERT (ml.cerca_resumo()->'ultima_troca'->>'so_testar')::boolean AND ml.cerca_resumo()->'ultima_troca'->>'estado' = 'passou',
    'a Ler estado sem o teste';

  -- A troca de verdade segue igual: sem o "so_testar" e mudando a tabela.
  t := (ml.trocar_modelo('{"papel": "supervisora", "empresa": "anthropic", "modelo": "claude-haiku-5-5", "esforco": "low"}')->>'troca')::bigint;
  ASSERT (SELECT NOT so_testar FROM ml.trocas_modelo WHERE id = t), 'a troca virou teste';
  PERFORM ml.troca_para_testar();
  PERFORM ml.fechar_troca(t, '[{"id": "supervisora-01", "ok": true}, {"id": "supervisora-02", "ok": true}]');
  ASSERT (SELECT modelo = 'claude-haiku-5-5' AND esforco = 'low' FROM ml.modelos WHERE papel = 'supervisora'), 'a troca não mudou a tabela';
  ASSERT (SELECT detalhe FROM ml.trocas_a_avisar()) = 'troca ' || t || ' supervisora passou 2 de 2', 'o aviso da troca';
  ASSERT NOT (ml.cerca_resumo()->'ultima_troca'->>'so_testar')::boolean, 'a Ler estado com a troca como teste';
END
$t$;
ROLLBACK;
